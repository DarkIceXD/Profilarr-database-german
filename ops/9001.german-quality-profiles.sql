-- @operation: export
-- @entity: batch
-- @name: Add German variants of the v2 quality profiles

-- Snapshot the pairs once, before inserting anything. Renamed and new v2
-- profiles follow automatically. Existing German profiles and their child
-- rows are left alone, even if a matching source profile exists.
CREATE TEMP TABLE de_profiles_9001 AS
SELECT src.name AS source_name, 'DE - ' || src.name AS name
FROM quality_profiles src
WHERE src.name NOT LIKE 'DE - %'
  AND NOT EXISTS (
      SELECT 1 FROM quality_profiles existing
      WHERE existing.name = 'DE - ' || src.name COLLATE NOCASE
  )
ORDER BY src.id;

-- Upstream scores a release with one main format (200k to 982k) plus
-- smaller tier and feature adjustments. Give that main format 2M extra.
-- This preserves the 200k floor even for dual audio with no qualifying
-- quality (e.g. ordinary HDTV). Keep upgrades open through the dual tier.
--
--                           Language    Main    Normal total incl. quality
--   English only                4M       2M          6.2M to <7M
--   German only                 5M       2M          7.2M to <8M
--   German + English            6M       2M          8.2M to <9M
--
-- Releases missing either component stay below 6.2M. Recheck these bands
-- if upstream changes the minimum or starts stacking main formats.
-- A hard exclusion outweighs even the highest tier. Do not scale soft
-- adjustments, so small distinctions such as repack levels still work.
INSERT INTO quality_profiles
    (name, description, upgrades_allowed, minimum_custom_format_score,
     upgrade_until_score, upgrade_score_increment)
SELECT de.name,
       'Prefers German + English, then German only, then English only. '
       || 'Language takes priority over quality within the enabled group. '
       || 'German DL gets the top score when the app identifies English as the second language.'
       || COALESCE(char(10) || char(10) || src.description, ''),
       src.upgrades_allowed, src.minimum_custom_format_score + 6000000,
       src.upgrade_until_score + 8000000, src.upgrade_score_increment
FROM de_profiles_9001 de
JOIN quality_profiles src ON src.name = de.source_name;

-- Preserve the enabled and disabled qualities, group order, member order,
-- cutoff and tags. Group names are scoped to a profile in schema 1.1.0.
INSERT INTO quality_profile_tags (quality_profile_name, tag_name)
SELECT de.name, t.tag_name FROM quality_profile_tags t
JOIN de_profiles_9001 de ON de.source_name = t.quality_profile_name;

INSERT INTO quality_groups (quality_profile_name, name)
SELECT de.name, g.name FROM quality_groups g
JOIN de_profiles_9001 de ON de.source_name = g.quality_profile_name;

INSERT INTO quality_group_members (quality_profile_name, quality_group_name, quality_name, position)
SELECT de.name, m.quality_group_name, m.quality_name, m.position FROM quality_group_members m
JOIN de_profiles_9001 de ON de.source_name = m.quality_profile_name;

INSERT INTO quality_profile_qualities
    (quality_profile_name, quality_name, quality_group_name, position, enabled, upgrade_until)
SELECT de.name, q.quality_name, q.quality_group_name, q.position, q.enabled, q.upgrade_until
FROM quality_profile_qualities q
JOIN de_profiles_9001 de ON de.source_name = q.quality_profile_name;

-- Radarr must allow either language. Sonarr uses the custom formats alone.
INSERT INTO quality_profile_languages (quality_profile_name, language_name, type)
SELECT name, 'Any', 'simple' FROM de_profiles_9001;

-- All copied profiles score both group lists identically for each app.
-- Their replacement is a single union, so omit the second score.
INSERT INTO quality_profile_custom_formats (quality_profile_name, custom_format_name, arr_type, score)
SELECT de.name,
       CASE WHEN s.custom_format_name IN ('Banned Groups', 'Banned Dual Audio Groups')
            THEN 'DE - ' || s.custom_format_name ELSE s.custom_format_name END,
       s.arr_type,
       CASE WHEN s.score <= -999999 THEN -10000000
            WHEN s.score >= base.minimum_custom_format_score THEN s.score + 2000000
            ELSE s.score END
FROM quality_profile_custom_formats s
JOIN quality_profiles base ON base.name = s.quality_profile_name
JOIN de_profiles_9001 de ON de.source_name = base.name
WHERE s.custom_format_name NOT IN ('German DL', 'Not Original or English', 'Banned Language Groups');

WITH language_scores(format, score) AS (
    VALUES ('DE - German + English', 6000000),
           ('DE - German only', 5000000),
           ('DE - English only', 4000000)
)
INSERT INTO quality_profile_custom_formats (quality_profile_name, custom_format_name, arr_type, score)
SELECT de.name, l.format, 'all', l.score
FROM de_profiles_9001 de CROSS JOIN language_scores l;

-- Only German HEVC releases need the extra base score. Identify the main
-- formats by source and resolution so a WEB-DL cannot pick up a Blu-ray
-- score. The existing 2160p WEB-DL format already works without a tier.
CREATE TEMP TABLE de_formats_9001 AS
WITH apps(arr_type) AS (VALUES ('radarr'), ('sonarr'))
SELECT DISTINCT s.quality_profile_name, a.arr_type, r.resolution, src.source,
       s.custom_format_name, s.score
FROM quality_profile_custom_formats s
JOIN de_profiles_9001 de ON de.name = s.quality_profile_name
JOIN apps a ON s.arr_type IN (a.arr_type, 'all')
JOIN condition_resolutions r ON r.custom_format_name = s.custom_format_name
JOIN condition_sources src ON src.custom_format_name = s.custom_format_name
JOIN custom_format_conditions rc ON rc.custom_format_name = r.custom_format_name
    AND rc.name = r.condition_name AND rc.negate = 0 AND rc.arr_type IN (a.arr_type, 'all')
JOIN custom_format_conditions sc ON sc.custom_format_name = src.custom_format_name
    AND sc.name = src.condition_name AND sc.negate = 0 AND sc.arr_type IN (a.arr_type, 'all')
-- Radarr also scores the Balanced groups as 1080p bonuses in Efficient.
-- Exclude them from fallback matching without using a bonus as a base.
WHERE (s.score >= 2000000 OR (s.score > 0 AND s.custom_format_name LIKE '1080p Balanced Tier %'))
  AND ((r.resolution = '2160p' AND src.source = 'bluray')
    OR (r.resolution = '1080p' AND src.source IN ('bluray', 'web_dl')));

-- Use separate formats where the native group lists differ. In particular,
-- 2160p Quality and Remux share tiers, and 2160p Efficient inherits the
-- 1080p Efficient tiers. Follow those scores even after a profile rename.
-- Reserve 20k below the lowest matching tier for audio and source bonuses.
CREATE TEMP TABLE de_fallbacks_9001 AS
SELECT quality_profile_name, arr_type, resolution, source,
       CASE
         WHEN resolution = '1080p' AND source = 'web_dl' THEN 'DE - 1080p HEVC WEB-DL'
         WHEN resolution = '1080p' THEN 'DE - 1080p HEVC Bluray'
         WHEN MAX(custom_format_name LIKE '2160p Quality Tier %') THEN 'DE - 2160p German Bluray'
         WHEN MAX(custom_format_name LIKE '2160p Efficient % Tier %') THEN 'DE - 2160p HEVC Bluray (Efficient)'
         ELSE 'DE - 2160p HEVC Bluray (Balanced)'
       END AS format_name,
       MIN(score) FILTER (WHERE score >= 2000000 AND custom_format_name LIKE '% Tier %') - 20000 AS fallback_score
FROM de_formats_9001
GROUP BY quality_profile_name, arr_type, resolution, source
HAVING MAX(custom_format_name LIKE '2160p % Tier %')
    OR MAX(custom_format_name LIKE '1080p Efficient % Tier %');

INSERT INTO custom_formats (name, description)
SELECT DISTINCT format_name,
       'German HEVC fallback for ' || resolution ||
       CASE source WHEN 'web_dl' THEN ' WEB-DL' ELSE ' Blu-ray' END ||
       ' releases without a matching Dictionarry group tier.'
FROM de_fallbacks_9001;

INSERT INTO custom_format_tags (custom_format_name, tag_name)
SELECT DISTINCT format_name, resolution FROM de_fallbacks_9001;

INSERT INTO custom_format_conditions (custom_format_name, name, type, negate, required)
SELECT format_name, 'German', 'language', 0, 1 FROM de_fallbacks_9001
UNION SELECT format_name, resolution, 'resolution', 0, 1 FROM de_fallbacks_9001
UNION SELECT format_name, source, 'source', 0, 1 FROM de_fallbacks_9001;

INSERT INTO condition_languages (custom_format_name, condition_name, language_name, except_language)
SELECT DISTINCT format_name, 'German', 'German', 0 FROM de_fallbacks_9001;
INSERT INTO condition_resolutions (custom_format_name, condition_name, resolution)
SELECT DISTINCT format_name, resolution, resolution FROM de_fallbacks_9001;
INSERT INTO condition_sources (custom_format_name, condition_name, source)
SELECT DISTINCT format_name, source, source FROM de_fallbacks_9001;

-- An Arr release can match multiple formats. Exclude every group with a
-- native base score on the same app, source and resolution. Include group
-- aliases checked in the title (e.g. HONE and QxR) as well as parsed groups.
-- Use the upstream regex references so new tier members follow automatically.
CREATE TEMP TABLE de_patterns_9001 AS
WITH native AS (
    SELECT f.format_name, f.arr_type, c.type, p.regular_expression_name AS pattern
    FROM de_fallbacks_9001 f
    JOIN de_formats_9001 m USING (quality_profile_name, arr_type, resolution, source)
    JOIN custom_format_conditions c ON c.custom_format_name = m.custom_format_name
        AND c.arr_type IN (f.arr_type, 'all') AND c.negate = 0
    JOIN condition_patterns p ON p.custom_format_name = c.custom_format_name AND p.condition_name = c.name
    WHERE c.type = 'release_group'
       OR (c.type = 'release_title' AND EXISTS (
           SELECT 1 FROM regular_expression_tags t
           WHERE t.regular_expression_name = p.regular_expression_name AND t.tag_name = 'Release Group'
       ))
), rules(label, pattern, negate) AS (
    VALUES ('HEVC', 'HEVC', 0), ('Not AVC', 'AVC', 1),
           ('Not Remux', 'Remux', 1), ('Not ProRes', 'ProRes', 1),
           ('Not a disc or upscale', 'DE - Disc or upscale', 1)
)
SELECT format_name, CASE type WHEN 'release_group' THEN 'Group - ' ELSE 'Title - ' END || pattern AS label,
       type, pattern, 1 AS negate,
       CASE WHEN COUNT(DISTINCT arr_type) = 2 THEN 'all' ELSE MIN(arr_type) END AS arr_type
FROM native GROUP BY format_name, type, pattern
UNION ALL
SELECT DISTINCT f.format_name, r.label, 'release_title', r.pattern, r.negate, 'all'
FROM de_fallbacks_9001 f CROSS JOIN rules r;

INSERT INTO custom_format_conditions (custom_format_name, name, type, arr_type, negate, required)
SELECT format_name, label, type, arr_type, negate, 1 FROM de_patterns_9001;
INSERT INTO condition_patterns (custom_format_name, condition_name, regular_expression_name)
SELECT format_name, label, pattern FROM de_patterns_9001;
INSERT INTO quality_profile_custom_formats (quality_profile_name, custom_format_name, arr_type, score)
SELECT quality_profile_name, format_name, arr_type, fallback_score FROM de_fallbacks_9001;

-- Check the two paths independently. A German tag alone cannot override
-- source, codec or native group matching.
WITH tests(format, title, type, expected, reason) AS (
    VALUES
    ('DE - 2160p German Bluray', 'Example.2024.German.DL.2160p.UHD.BluRay.x265-NIMA4K', 'movie', 1, 'German encode'),
    ('DE - 2160p German Bluray', 'Example.2024.German.DL.2160p.BluRay.x265-ZeroTwo', 'movie', 1, 'Unranked encode'),
    ('DE - 2160p German Bluray', 'Example.2024.German.DL.2160p.UHD.BluRay.REMUX.HEVC-NIMA4K', 'movie', 0, 'Use the normal remux score'),
    ('DE - 2160p German Bluray', 'Example.2024.German.DL.2160p.COMPLETE.UHD.BluRay.HEVC-ZeroTwo', 'movie', 0, 'Full disc'),
    ('DE - 2160p German Bluray', 'Example.S01E01.German.DL.Upscale.2160p.UHD.BluRay.HEVC-ZeroTwo', 'series', 0, 'Upscale before resolution'),
    ('DE - 2160p German Bluray', 'Example.S01E01.German.2160p.BluRay.x265-WATCHABLE', 'series', 0, 'Already in a quality tier'),
    ('DE - 2160p German Bluray', 'Example.2024.English.2160p.BluRay.x265-ZeroTwo', 'movie', 0, 'No German audio'),
    ('DE - 1080p HEVC WEB-DL', 'Example.S01E01.German.1080p.WEB-DL.HEVC-ZeroTwo', 'series', 1, 'Unranked German WEB-DL'),
    ('DE - 1080p HEVC WEB-DL', 'Example.2024.German.DL.1080p.WEB-DL.HEVC-NTb', 'movie', 0, 'Use the native WEB-DL score'),
    ('DE - 1080p HEVC WEB-DL', 'Example.2024.German.DL.1080p.WEBRip.x265-ZeroTwo', 'movie', 0, 'No WEBRip fallback'),
    ('DE - 1080p HEVC Bluray', 'Example.S01E01.German.1080p.BluRay.x265-ZeroTwo', 'series', 1, 'Unranked German Blu-ray'),
    ('DE - 1080p HEVC Bluray', 'Example.2024.German.DL.1080p.BluRay.x265-hallowed', 'movie', 0, 'No stacking with a Balanced group bonus'),
    ('DE - 1080p HEVC Bluray', 'Example.2024.German.DL.1080p.BluRay.x265-HONE', 'movie', 0, 'Already in a HEVC tier')
)
INSERT INTO custom_format_tests (custom_format_name, title, type, should_match, description)
SELECT * FROM tests WHERE format IN (SELECT format_name FROM de_fallbacks_9001);

DROP TABLE temp.de_patterns_9001;
DROP TABLE temp.de_fallbacks_9001;
DROP TABLE temp.de_formats_9001;
DROP TABLE temp.de_profiles_9001;
