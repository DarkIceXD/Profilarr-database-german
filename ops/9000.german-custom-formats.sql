-- @operation: export
-- @entity: batch
-- @name: German audio preferences and release group exceptions

-- Use the languages reported by the application, including after import.
-- German DL means German + original, which is not necessarily English.
-- The upstream German DL regex also matches ML and DUAL. Never score it
-- as evidence of English, or mistake the DL in WEB-DL for a second track.
INSERT INTO custom_formats (name, description) VALUES
    ('DE - German + English', 'Requires both German and English audio. Additional tracks are allowed.'),
    ('DE - German only', 'German audio with no other reported language.'),
    ('DE - English only', 'English audio with no other reported language.'),
    ('DE - Banned Groups', 'Upstream group and language exclusions, except the German groups listed in op 9000.'),
    ('DE - Banned Dual Audio Groups', 'Preserve the upstream dual audio group filter unless German audio is present.');

INSERT INTO custom_format_tags (custom_format_name, tag_name) VALUES
    ('DE - German + English', 'Language'),
    ('DE - German only', 'Language'),
    ('DE - English only', 'Language'),
    ('DE - Banned Groups', 'Banned'),
    ('DE - Banned Dual Audio Groups', 'Banned');

-- A negated "except" rules out any other track. Also require the named
-- language so an empty language list cannot match either single-language CF.
-- Profilarr's preview evaluates "except" as absence of the named language.
-- Explicitly exclude the opposite language too, so DE+EN never stacks.
INSERT INTO custom_format_conditions (custom_format_name, name, type, negate, required) VALUES
    ('DE - German + English', 'German', 'language', 0, 1),
    ('DE - German + English', 'English', 'language', 0, 1),
    ('DE - German only', 'German', 'language', 0, 1),
    ('DE - German only', 'No English', 'language', 1, 1),
    ('DE - German only', 'No other language', 'language', 1, 1),
    ('DE - English only', 'English', 'language', 0, 1),
    ('DE - English only', 'No German', 'language', 1, 1),
    ('DE - English only', 'No other language', 'language', 1, 1),
    ('DE - Banned Dual Audio Groups', 'No German', 'language', 1, 1);

INSERT INTO condition_languages (custom_format_name, condition_name, language_name, except_language) VALUES
    ('DE - German + English', 'German', 'German', 0),
    ('DE - German + English', 'English', 'English', 0),
    ('DE - German only', 'German', 'German', 0),
    ('DE - German only', 'No English', 'English', 0),
    ('DE - German only', 'No other language', 'German', 1),
    ('DE - English only', 'English', 'English', 0),
    ('DE - English only', 'No German', 'German', 0),
    ('DE - English only', 'No other language', 'English', 1),
    ('DE - Banned Dual Audio Groups', 'No German', 'German', 0);

-- Both parsers can count subtitle labels as audio. Avoid upgrading based
-- on "German.Subbed", "English.Subs" or OmU (original with subtitles).
INSERT INTO regular_expressions (name, pattern, description) VALUES
    ('DE - German subtitles', '(?i)(?<![a-z0-9])(?:(?:german|ger|deu|de)[ ._-]*(?:subs?|subbed|omu)|omu)(?![a-z0-9])',
     'German subtitle labels and original audio with subtitles (OmU).'),
    ('DE - English subtitles', '(?i)(?<![a-z0-9])(?:english|eng|en)[ ._-]*(?:subs?|subbed)(?![a-z0-9])',
     'English subtitle labels.');

-- The upstream disc regex exempts German DL titles. Keep explicit disc
-- markers and upscales out of the new fallback even if the app parses
-- the release as an encode or the marker precedes the resolution.
INSERT INTO regular_expressions (name, pattern, description) VALUES
    ('DE - Disc or upscale', '(?i)(?<![a-z0-9])(?:BDMV|ISO|(?:UHD|BD)[ ._-]?(?:25|50|66|100)|BR[ ._-]?DIS[KC]|(?:COMPLETE|FULL)[ ._-]?(?:UHD[ ._-]?)?BLU[ ._-]?RAY|UP[ ._-]?SCALED?)(?![a-z0-9])',
     'Explicit full-disc and upscale labels on HEVC fallback candidates.');

INSERT INTO custom_format_conditions (custom_format_name, name, type, negate, required) VALUES
    ('DE - German + English', 'No German subtitle label', 'release_title', 1, 1),
    ('DE - German + English', 'No English subtitle label', 'release_title', 1, 1),
    ('DE - English only', 'No English subtitle label', 'release_title', 1, 1),
    ('DE - German only', 'No German subtitle label', 'release_title', 1, 1);

INSERT INTO condition_patterns (custom_format_name, condition_name, regular_expression_name) VALUES
    ('DE - German + English', 'No German subtitle label', 'DE - German subtitles'),
    ('DE - German + English', 'No English subtitle label', 'DE - English subtitles'),
    ('DE - English only', 'No English subtitle label', 'DE - English subtitles'),
    ('DE - German only', 'No German subtitle label', 'DE - German subtitles');

-- The first two lists are ORs of group patterns. Keep the unrelated groups
-- and all their original regexes. CLASSiCALHD is in the general ban list.
-- The other five appear in TRaSH's German WEB, Blu-ray or remux tiers.
-- See https://github.com/TRaSH-Guides/Guides/tree/master/docs/json/radarr/cf
-- The dual-audio list also has a required title pattern. Keep it separate.
INSERT INTO custom_format_conditions (custom_format_name, name, type, arr_type, negate, required)
SELECT CASE WHEN custom_format_name = 'Banned Dual Audio Groups'
            THEN 'DE - Banned Dual Audio Groups' ELSE 'DE - Banned Groups' END,
       name, type, arr_type, negate, required
FROM custom_format_conditions
WHERE custom_format_name IN ('Banned Groups', 'Banned Language Groups', 'Banned Dual Audio Groups')
  AND name NOT IN ('CLASSiCALHD', 'MAMA', 'NIMA4K', 'pmHD', 'TvR', 'VECTOR');

INSERT INTO condition_patterns (custom_format_name, condition_name, regular_expression_name)
SELECT CASE WHEN custom_format_name = 'Banned Dual Audio Groups'
            THEN 'DE - Banned Dual Audio Groups' ELSE 'DE - Banned Groups' END,
       condition_name, regular_expression_name
FROM condition_patterns
WHERE custom_format_name IN ('Banned Groups', 'Banned Language Groups', 'Banned Dual Audio Groups')
  AND condition_name NOT IN ('CLASSiCALHD', 'MAMA', 'NIMA4K', 'pmHD', 'TvR', 'VECTOR');

-- Standalone tests have no movie/series metadata to resolve "Original".
-- Use explicit languages here. In the apps also try German.DL on both
-- an English original and a French original. Only the former gets DE+EN.
INSERT INTO custom_format_tests (custom_format_name, title, type, should_match, description) VALUES
    ('DE - German + English', 'Example.2024.German.English.1080p.WEB-DL.H.264-TvR', 'movie', 1, 'Both audio languages'),
    ('DE - German + English', 'Example.S01E01.German.1080p.WEB-DL.H.264-TvR', 'series', 0, 'WEB-DL is a source'),
    ('DE - German + English', 'Example.2024.German.English.Subs.1080p.WEB-DL.H.264-TvR', 'movie', 0, 'English subtitle label'),
    ('DE - German only', 'Example.S01E01.German.1080p.WEB-DL.H.264-pmHD', 'series', 1, 'Only German'),
    ('DE - German only', 'Example.2024.German.Subbed.1080p.WEB-DL.H.264-TvR', 'movie', 0, 'German subtitle label'),
    ('DE - German only', 'Example.2024.German.English.1080p.WEB-DL.H.264-TvR', 'movie', 0, 'No stacking with dual audio'),
    ('DE - English only', 'Example.2024.English.1080p.WEB-DL.H.264-NTb', 'movie', 1, 'English fallback'),
    ('DE - English only', 'Example.S01E01.English.German.1080p.WEB-DL.H.264-TvR', 'series', 0, 'No stacking with dual audio'),
    ('DE - Banned Groups', 'Example.2024.German.DL.1080p.WEB-DL.H.264-CLASSiCALHD', 'movie', 0, 'General list exception'),
    ('DE - Banned Groups', 'Example.S01E01.German.DL.1080p.WEB-DL.H.264-VECTOR', 'series', 0, 'Language list exception'),
    ('DE - Banned Groups', 'Example.2024.German.DL.1080p.WEB-DL.H.264-YTS', 'movie', 1, 'Unrelated ban remains'),
    ('DE - Banned Dual Audio Groups', 'Example.S01E01.German.English.Dual.Audio.1080p.WEB-DL.H.264-C76', 'series', 0, 'German audio present'),
    ('DE - Banned Dual Audio Groups', 'Example.2024.English.Dual.Audio.1080p.WEB-DL.H.264-C76', 'movie', 1, 'No German audio');
