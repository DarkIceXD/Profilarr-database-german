# Profilarr German Database

This fork of the [Dictionarry database](https://github.com/Dictionarry-Hub/database) adds German audio preferences to Radarr and Sonarr. Choose a profile starting with `DE -` to prefer **German and English together**, then **German only**, with **English only** as a fallback. The original profiles remain available under their usual names.

## Get started

1. In [Profilarr 2.0.0 or later](https://v2.dictionarry.dev/), add this repository as a database.

   ```text
   https://github.com/DarkIceXD/Profilarr-database-german
   ```

2. Connect Radarr or Sonarr and sync a German profile, such as `DE - 1080p Balanced`, along with its custom formats.
3. Assign the profile to a movie or series. In an interactive search, check the detected languages and matched custom formats to see how each release scored.

In Radarr, leave the profile language set to **Any** so English-only releases can qualify as a fallback. Both apps use custom formats to rank audio languages.

## Choose a profile

Each German profile keeps the quality groups, their order, and the upgrade cutoff of its Dictionarry counterpart. Pick a resolution and a variant to form the profile name, for example `DE - 2160p Remux`.

| Resolution | Available variants |
| --- | --- |
| 720p | Quality |
| 1080p | Balanced, Compact, Efficient, Quality, Quality HDR, Remux |
| 2160p | Balanced, Efficient, Quality, Remux |

## How audio affects ranking

Within the same enabled quality group, audio preference takes priority over quality scores. A release must still meet the profile’s minimum score and pass its exclusion rules.

| Preference | Matched custom format | Audio reported by Radarr or Sonarr |
| --- | --- | --- |
| 1 | `DE - German + English` | Both languages, with or without additional tracks |
| 2 | `DE - German only` | German and no other language |
| 3 | `DE - English only` | English and no other language |

For example, `German.DL` can mean German plus the film’s original language. If Radarr reports German and French, the release matches none of the three formats. If it reports German and English, the release gets the top language score. The `DL` in `WEB-DL` describes the source and says nothing about audio.

The [language rules](ops/9000.german-custom-formats.sql) also check for subtitle labels such as `German.Subbed`, `English.Subs`, and `OmU` to avoid awarding audio points for subtitles.

## Other changes for German releases

- **Release groups.** The German profiles exempt `CLASSiCALHD`, `MAMA`, `NIMA4K`, `pmHD`, `TvR`, and `VECTOR` from the general and language group bans. The separate dual-audio group ban applies only when German audio is absent.
- **HEVC encodes.** Depending on the profile, German HEVC releases from unranked groups can earn a [fallback score](ops/9001.german-quality-profiles.sql) for 1080p WEB-DL, 1080p Blu-ray, or 2160p Blu-ray. This fallback excludes remuxes, full discs, and upscales.

## Report a problem

[Open an issue in this repository](https://github.com/DarkIceXD/Profilarr-database-german/issues) for incorrect matches or scores. Include the app, profile name, full release title, detected languages, and what you expected to happen. A screenshot of the interactive search helps diagnose the match.

For bugs in Profilarr itself, use the [Profilarr issue tracker](https://github.com/Dictionarry-Hub/profilarr/issues).
