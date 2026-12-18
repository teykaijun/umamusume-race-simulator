# Build grades and career ratings

The app displays career evaluation, independently of the race solver. Cygames confirms that Hall of Fame rating comes from the trainee's final parameters and learned skills, and that the grade follows that rating: [official FAQ](https://support.umamusume.jp/faq/) (question 殿堂入りウマ娘のランクは何をもとに算出されていますか).

## Calculated estimate

The estimate adds stat points, the matching selected native unique's level bonus, and learned-skill points. A native unique is counted once, at 120 per level for one/two stars or 170 for three or more. Skill upgrades in the same family contribute only their highest value. Negative values remain negative. Raw displayed stats are used; race mood and the race engine's above-1200 transformation do not enter this display.

This is explicitly an estimate. The simulator records three race-relevant aptitude grades, rather than the full distance/style aptitude sheet needed by career skill evaluation. It uses the entered distance grade for every distance-tagged skill and the entered strategy grade for every style-tagged skill, once per category. Coefficients are 1.1 for S/A, 0.9 for B/C, 0.8 for D/E/F and 0.7 for G. Skill multiplication uses single-precision steps and half-up rounding; exact live-game midpoint handling remains unverified. Missing rating metadata is omitted with a partial-estimate notice. The stat lookup ends at 2,500; higher input stats are capped only in the rating estimate and disclosed. No race inputs are capped or altered by this display.

The original tool authors describe their scoring independently: [UmaTools rating system](https://beta.daftuyda.moe/guides/rating-system), [Maximum Rating tool's scoring notes](https://umax-tools.com/scoring.html). Their tool descriptions are community research, not Cygames' proprietary implementation. Different source snapshots or unavailable aptitude details can change a result.

## Recorded in-game value

Open the rating row in BUILDS and enter the number shown by the real game's Uma profile. The app identifies this as an in-game rating entered by the player. It does not independently authenticate that entry. The grade uses the recorded server's thresholds, even when that Uma is loaded into a scenario with another server profile.

The optional `game_rating`, `game_rating_region` and `game_rating_signature` fields persist in autosaves, scenarios and individual builds. The signature is a consistency check over stats, outfit, stars, unique level, three aptitude grades and the sorted learned-skill IDs. It is not an authenticity proof. Changing those fields clears an old entered value; changes to name, mood, selected race strategy, team, fans or other situational skill inputs preserve it. Old files default to the calculated estimate. An unknown grade beyond the bundled Global scale is displayed as unavailable rather than inventing a tier.

## Source data and regeneration

`data/build-rating.json` contains factual numeric tables and provenance. `tools/export-build-rating-data.py` generates it from:

- Global uses the installed December master with SHA-256 `730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d`. It supplies rating points for all 986 available skills and 98 grade thresholds. The 986 skill IDs also occur in the [December 2 published snapshot](https://github.com/TheCing/uma-tools/blob/57afc500ac3522d8f781506a21ebf860d07b830f/umalator-global/global-master-snapshot.json).
- JP uses `SimpleSandman/UmaMusumeMetaMasterMDB@b5f50b5ddd80206022014bae4335e45ba8166b1e`, SHA-256 `46363929ab097edf164d78a1e8f8d212dbf8c440a7c44431079198ca167002cb`, for 1,813 rows and 98 thresholds. Version 0.8.0 added two evolution rows. Version 0.8.1 adds the remaining 48 older entries and 350 newly bundled skills. All 2,213 JP definitions now have point rows. Supplemental aptitude flags use the restrictions in the Japanese skill text. [December rating and skill sources](JP-RACE-UPDATE-2026-12.md)
- The original author's public `https://beta.daftuyda.moe/js/rating-shared.js`, SHA-256 `d84e0331cfc8f1761fb2cb6c51ca6934dd4d088ec20bb4ac4866b6aaca19bd79`: factual stat-point rates through 2,500 and JP grade minima through LS24. Its first 98 JP boundaries are required to match the JP master exactly. Global retains its own master boundaries, which differ at upper US grades.

The fetched JavaScript is reference material only; its code and badge images are not shipped or executed by the app. Place it at `.tools/research-rating/rating-shared.js`, with the master snapshots at the paths specified by the exporter, then run `python tools/export-build-rating-data.py`. All input hashes are checked before writing tables. Independent fixture values include 100 → 66, 600 → 1,143, 1,200 → 3,841 and 1,500 → 6,773.

The rating tables are bundled separately from compatible skill-data downloads. New skills without reviewed rating rows remain visibly partial until an app/table update; player-entered ratings remain available. Tests compare the complete native race trace before and after adding rating metadata, as well as persistence, invalidation, numeric boundaries and desktop/touch layouts.
