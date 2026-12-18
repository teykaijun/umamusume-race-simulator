# December 2026 race mechanics review

This is the v0.8.0 review. The v0.8.1 follow-up includes [recorded-race comparisons](RECORDED-RACE-COMPARISON.md), [Power Release measurements](POWER-RELEASE.md), [updated JP skill coverage](JP-RACE-UPDATE-2026-12.md) and [JP anniversary mechanics](JP-ANNIVERSARY-MECHANICS.md).

Reviewed December 5 for the Global English and Japanese profiles. Version 0.8.0 includes the Global Grandmasters skill release. The December announcement covers training and skill evolution. Comparing the October and December Global masters found identical values across all 121 course rows, 11 course-stat bonus rows, the mood and aptitude tables, and race environments and conditions. We found no announced change there to the universal speed, HP or lane formulas. A runner's entered final stats and learned skills carry the results of training into a simulated race. [Cygames update announcement](https://umamusume.com/news/1201/) · [Grandmasters announcement](https://umamusume.com/news/1195/)

## Global builds

The December 2 TheCing release and independent December 4 alpha123 export agree on 986 available skill IDs. This adds 274 to the October set. The profile now has 118 available outfits. Numeric conditions, effect magnitudes, durations, Wit flags and cooldowns were checked against the installed December Global master. Extracted facts ship with the app. The project does not redistribute the master database. [TheCing snapshot](https://github.com/TheCing/uma-tools/tree/57afc500ac3522d8f781506a21ebf860d07b830f) · [Independent export](https://github.com/alpha123/uma-tools/commit/b6d960efaf4119f968c3bd0ebd987bb5654f6c3c)

All 236 released outfit evolutions have learned-family relationships. For example, Mr. C.B.'s Soaring Steps replaces Beautiful Form. Select the matching outfit and choose the version on the trained Uma's skill sheet. Search accepts the parent's name. Future data updates use the same ownership and family checks. Twin Turbo's corrected English title is searchable using its previous spelling. [Cygames title correction](https://umamusume.com/news/100125/)

Six skill variants have follow-up effects omitted by the generic exporter. Four Grandmasters definitions also need learned-skill scaling. In a shared race, Wisdom of the Sun gives 0.385 m/s with ten learned skills and 0.42 m/s at twenty or more, when its trigger succeeds. The complete selected build determines the bonus. [Original Grandmasters investigation](https://umamusumelabo.com/ikusei/grandmasters-firstguide)

## JP builds

The regional review covers the November 30 Mihono Bourbon balance change and the December 1 alternative evolution for Dream Journey. It updates Bourbon's native and inherited unique, two existing evolutions and one new evolution. The updated skill stages retain their own course, position and activation-history requirements. The December 4 maintenance notice did not announce a general race-physics change. [Bourbon announcement](https://umamusume.jp/news/detail?id=3580) · [Dream Journey announcement](https://umamusume.jp/news/detail?id=3581) · [December 4 notice](https://umamusume.jp/news/detail?id=3590)

Version 0.8.0 had 1,863 bundled JP definitions. Independent older JP exports contain 102 additional skill IDs and 23 additional outfit IDs. None of those IDs appears in the archived master used for cooldown and ownership checks. [Per-skill JP audit and snapshot comparison](JP-RACE-UPDATE-2026-12.md) The per-skill execution census only covers bundled records. Version 0.8.0 lacked independently verified cooldowns and rating rows for 48 bundled definitions. Version 0.8.1 recovered all 48, added 350 JP definitions and 32 outfits, and identified five further learned skills with outstanding mechanics. Five earlier Career-dependent strengths retain fixed estimates. [Current JP catalog and remaining skill rules](JP-RACE-UPDATE-2026-12.md)

## Race behavior

| Mechanic | What 0.8.0 simulates |
| --- | --- |
| Spot Struggle, both servers | Front Runners and Runaways each have one opportunity per style. Once the leader reaches 150 m, runners close to the leader of their style can enter together. Guts and strategy aptitude set the duration. Distance, lane separation and the section limit can end it early. Target speed and HP cost change together. |
| Dueling, both servers | Each pair needs two continuous seconds of proximity on the final straight. HP, speed difference and rank are checked at entry. Runners who drop below 5% HP or become separated from all current and former duelers lose the bonus. |
| Power Release, both servers | A runner with qualifying Power receives the reference acceleration estimate when her own spurt begins. A delayed spurt delays the bonus. It has its own race event and contributes zero learned-skill activations. |
| Stamina Contest, JP | Requires a course longer than 2,100 m, adjusted displayed Stamina above 1,200, an active spurt and reaching spurt speed. The field counts activated starting Stamina bonuses once. Both simulation modes now use long-distance factors of 1.5 at 2,401–2,600 m and 1.8 above 2,600 m. |

Spot Struggle and Dueling use measurements from actual Global replays. Applying those interaction measurements to JP is an assumption. Shared-race options allow either competition to be turned off for controlled comparisons. The replay's race feed reports the start of each mechanic. Paired comparisons retain their separate opponent model for competitions. [Spot Struggle measurements](https://uma.moe/research/spot-struggle) · [Dueling measurements](https://uma.moe/research/dueling)

Power Release's stored-power amount and three-second duration are reference estimates. Stamina Contest uses a fixed power-dependent factor of 1 in the magnitude estimate. The JP distance coefficients are community measurements. Exact pacemaker selection, conserved-power accumulation, JP repositioning, securing the lead, and fifth-anniversary full-throttle spurt and Wit scaling are still open fidelity gaps. Field execution tests establish that a skill can run under a supplied setup. Matching the official distribution of winners would require live replay comparisons across courses and fields. [Regional mechanics in the reference engine](https://github.com/TheCing/uma-tools/blob/57afc500ac3522d8f781506a21ebf860d07b830f/umalator/compare.ts) · [JP long-distance study](https://note.com/shimahokke_uma/n/nc01b6625280d)

## Verification

| Shared-field test on the release bundles | Global | JP |
| --- | ---: | ---: |
| Definitions run in nine-runner races | 986 | 1,863 |
| Execution failures | 0 | 0 |
| Definitions activating in the chosen scenarios | 701 | 1,403 |
| Definitions requiring a test-only outfit or NPC setup | 2 | 4 |

Focused tests cover the 150 m and section cutoffs, field position, aptitude duration, continuous contact with the same duel opponent, HP and separation exits, delayed spurts, regional Stamina Contest eligibility, evolution ownership, and course-dependent skill stages. The packaged Windows executable also reproduced seven complete field fixtures, with 3,031,748 numerical and structural checks and zero reported discrepancy. The Android APK passed signature, manifest, payload and alignment verification. Physical Android gameplay remains untested.
