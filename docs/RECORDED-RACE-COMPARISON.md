# How closely do the simulated races match the game?

The December 5, 2026 comparison uses GlobalSim’s public set of 84 recorded Global race fixtures, pinned to the November 3 revision. Each fixture supplies the entrants, their skills, course conditions, seed and observed finish times. Five Career races depend on training-only adjustments. The trained-Uma field simulator was compared on the other 79 races, covering 950 runners and 46 distinct courses. [Original observations](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy) · [Fixture selection and measurement scope](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/docs/ACCURACY.md)

## December 10 lane changes, blocking and overtakes

Version 0.8.3 and the frozen 0.8.2 Global bundle raced the same 79 trained fields, using the entrants, gates, skills, conditions and seed from each recording. Each version also ran 19 further seeds per field, for 1,580 simulations per version. The 79 recorded seeds are distinct. The simulator uses its own random streams. A given seed identifies a reproducible Studio run, and a live race can still produce different rolls and encounters. [Global recordings](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy)

The revised field checks whether a slower rival can be caught within 15 seconds, follows the edges of her group, and searches visible corridors while a passing opportunity is active. A nearby side blocker can stop sideways displacement while lateral speed builds. An inward pass stays open in the final corner when the runner also has an outward preference. In Global, a sampled front blocker limits speed for that tick. The earlier end-of-tick constraint could hold a runner behind a rival even after the route opened. Counted overtakes now use net rank improvement and a six-second repeat limit per rival. [Community passing research](https://umamusumeschool.com/overtake/) · [Global field reconstruction](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/docs/FIELD-MECHANICS.md)

All 119 bundled Global courses have measured lane-search markers and widths. Nakayama turf 2,000 m narrows at 875 m and widens at 1,450 m. Niigata’s straight 1,000 m has a special lane-search rule. The field estimates physical travel from per-segment longitudinal and lateral measurements. Running wide on a bend or crossing lanes can spend part of a tick’s speed without gaining the same progress toward the finish. The replay still depicts a simplified course. Measurements and event rules are compiled into the offline app. [Course measurements](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/data/course_geometry)

| Traffic in the recorded-seed runs | Recorded Global | 0.8.2 | 0.8.3 |
|---|---:|---:|---:|
| Sampled front contacts inferred from position and lane | 3,113 | 803 | 3,302 |
| Same front blocker for the same runner at that sample | 3,113 | 24 | 55 |
| Net pairwise changes of order between observations | 9,331 | 9,522 | 8,731 |
| Same pair crossing in the same direction and interval | 9,331 | 455 | 473 |
| Runner lane movements of at least half a horse lane | 11,468 | 10,482 | 10,814 |
| Same runner moving in the same direction and interval | 11,468 | 3,619 | 4,593 |

As a separate geometry check, the exported profiles were compared with direct two-dimensional path samples at 97 positions and three lanes on each of the 119 courses. The largest difference in one tick’s forward gain across those 34,629 controlled movements was 0.00070 m or less. This tests the compact travel representation. The live-race errors below also include the choice of route, opponent and speed.

The traffic table uses 88,883 runner observations in both releases, ending before 95% of each recording’s first finish time. Sparse observations can hide a move and return within one interval. The front contact column is a geometric inference. Across the full comparable trajectories, mean lateral error fell from 1.31 m to 0.95 m, while longitudinal error rose from 5.44 m to 5.66 m. Mean absolute finish-time error rose from 0.480 s to 0.497 s. The recorded winner matched in 34 of 79 fields, up from 29. The 20-seed winner probability Brier score improved from 0.739 to 0.697. Exact passing order remains difficult to reproduce.

### See Ya Later! and related skills

See Ya Later! and Playtime’s Over! use the same trigger. After ten race seconds, the runner needs three continuous seconds with her adjacent-ranked follower within 2.5 m longitudinally and about 0.626 m sideways. Slipstream checks the adjacent runner ahead. The timers sample movement before publishing the new rank order and reset on a rank change or broken contact. The nearby runner can change while pressure continues if the owner keeps her rank and the next neighbor stays within both limits. Wit eligibility and cooldowns still apply. Results → Skill activations includes the observed neighbor’s gate, longitudinal gap, lane separation and pressure time for a natural activation. [Global skill records](https://github.com/TheCing/uma-tools/blob/57afc500ac3522d8f781506a21ebf860d07b830f/umalator-global/skill_data.json) · [Near-lane observers in the Global reconstruction](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/src/race_solver.rs)

| Skill | Recorded users who activated | Same users found, 0.8.2 → 0.8.3 | Starts matched within 3 s, 0.8.2 → 0.8.3 |
|---|---:|---:|---:|
| See Ya Later! | 290 | 111 → 184 | 12 → 21 |
| Playtime’s Over! | 37 | 7 → 22 | 2 → 3 |
| Slipstream | 32 | 13 → 16 | 0 → 1 |
| No Stopping Me! | 51 | 24 → 26 | 8 → 8 |
| Nimble Navigator | 86 | 27 → 32 | 10 → 10 |

Of 525 entrants with See Ya Later!, the recordings show 302 starts across 290 runners. On the recorded seeds, Studio’s total went from 189 to 316. Correctly identified users rose from 38% to 63%, and extra predicted users rose from 78 to 123. For the 73 starts where **both** versions and the recording had the same runner and activation count, mean timing error improved from 26.24 s to 25.23 s. Only 21 of all 302 starts matched the new version within three seconds.

Averaged across the 20 seeds per field, the two versions predicted 185.2 and 311.3 starts respectively. Correctly identified users averaged 115.3 and 185.3, and starts within three seconds averaged 9.9 and 21.8. The same 79 game recordings serve as the reference for each seed. These repeated simulations measure sensitivity to Studio’s random draws.

One Hanshin turf 1,200 m recording illustrates the range. Gate 10 activated at 32.37 s in-game, 32.10 s in 0.8.2 and 32.17 s in 0.8.3. Gates 3 and 6 also activated in-game at 27.24 s and 35.30 s. Both simulator versions missed those two starts. [Hanshin recording](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy/pacemaker-restores-nearest-forward-runner-practice-10901.json.gz)

The JSON reports retain fixture identifiers, hashes, per-race traffic counts and the individual near-lane skill times for the recorded seeds. Their separate all-seed totals count each run against the same observation. [0.8.2 measurements](../builds/build-reports/traffic-global-v0.8.2.json) · [0.8.3 measurements](../builds/build-reports/traffic-global-v0.8.3.json)

## December 10 replay review for 0.8.2

Version 0.8.2 also compares recorded positions, speed, lanes, skill starts and competition partners with the previous release on the same trained fields. It samples Studio at the recording's timestamps, interpolates between Studio frames and stops at the earlier of the two finish times for each runner. This gives 111,517 runner observations for v0.8.1 and 111,731 for v0.8.2. Opening HP is measured separately, from each runner's own gate release through six consecutive moving ticks. All 950 runners had the required uninterrupted opening frames.

| Measurement | v0.8.1 | v0.8.2 |
| --- | ---: | ---: |
| Opening speeds matching the recording | 0 / 950 | 950 / 950 |
| Mean absolute error in HP spent over the first six moving ticks | 5.24 HP | 0.28 HP |
| Runners with negative HP in the simulator | 305 / 950 | 0 / 950 |
| Mean absolute speed error before the finish | 0.442 m/s | 0.407 m/s |
| Mean absolute distance error before the finish | 5.45 m | 5.44 m |
| Mean absolute lateral error as a fraction of the reference width | 11.91% | 11.63% |
| Mean absolute finish-time error | 0.495 s | 0.480 s |
| Same winner as the recording at the supplied seed | 32 / 79 | 29 / 79 |
| Winner probability score across 20 seeds per field, lower is better | 0.747 | 0.739 |

The updated field matched 8,271 of the 9,968 recorded learned-skill starts to the correct runner and skill ID. It generated 9,728 starts. Repeated starts count individually. For runner/skill pairs with the same number of occurrences, mean absolute timing error was 10.07 seconds over 8,224 starts, compared with 9.98 seconds previously. Different random rolls, positions and sampled skill windows still matter. See Ya Later! reached 189 starts in Studio against 302 recorded. That skill requires a nearby follower for three continuous seconds. In the baseline, 160 of the 196 runners who activated it only in the recording never had that contact in the simulated trajectory.

Hishi Akebono’s YUMMY☆SPEED! illustrates a trigger that can be checked directly. In the recorded HP-boundary case, the skill fired at 27.173 s and the following HP sample was still 1,082 of 1,541, or 70.21%. Studio now compares the integer HP percentage, so this satisfies the 70% requirement. Global repeatable skills also wait through their effect duration before the cooldown starts. On Tokyo 2,400 m, Professor of Curvature’s 30-second base cooldown becomes 72 seconds after the first effect ends. [Recorded boundary case](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy/hp-percent-truncation-boundary.json.gz) · [Independent skill-condition implementation](https://github.com/mee1080/umasim/blob/38c8759a5d4a24f9485d6c36d15eb5edbf7b66bc/race/src/commonMain/kotlin/io/github/mee1080/umasim/race/calc2/SkillChecker.kt#L67)

The 75 fields that include competition events recorded 335 Dueling starts. The updated simulator generated 343 and matched 193 by runner. Timing error for matching duel starts fell from 2.58 to 2.08 seconds. The other four fields supply no competition-event observations. A recorded Niigata 1,000 m straight race and a Tokyo 1,600 m race with a duel recorded across the finish line informed the competition regressions. A finisher's speed beyond the line is estimated for duel contact. [Field evidence and reconstruction](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/docs/FIELD-MECHANICS.md)

The 28 G1 fields illustrate the sampling limits. Mean finish-time error improved from 0.519 to 0.487 seconds, while winner matches fell from 11 to 9 and the 20-seed probability score worsened from 0.812 to 0.851. The runner-by-runner measurements are from Global. These captures cannot validate JP-only mechanics or establish odds for an individual user's saved field. [v0.8.1 opening and frame measurements](../builds/build-reports/opening-hp-baseline-v0.8.1.json) · [v0.8.2 comparison](../builds/build-reports/live-global-v0.8.2.json)

## December 10 release checks

Every bundled skill definition completed its shared-field execution test. The selected test scenarios produced activations for 706 of 986 Global definitions and 1,715 of 2,213 JP definitions. Separate regressions exercise specific starts, missed opportunities and cooldown expiry. Paired and field outputs were also compared between the desktop executable and the JavaScript reference fixtures. The Android 14 emulator preserved a nine-runner setup on upgrade and completed the Tokyo 2,400 m replay. Physical Android hardware was untested.

## What the comparison measures

The first run uses each recorded numeric seed with Uma Race Studio’s own random-number streams. Finish-time error is the average absolute difference for individual runners. The winner check compares the actual first-place runner with the simulator's first-place runner. Exact finish order can be sensitive to a small difference in speed or timing.

Each field is also simulated on 20 reproducible seeds. The report lists how often each entrant won. Its multiclass Brier score sums the squared differences between each entrant’s predicted probability and the recorded outcome, then averages across races. A lower score is better. The equal-chance baseline assigns each runner a probability of one divided by the field size. This is a selected regression sample with one observed result per distinct field. It cannot establish how often a particular saved build will win in live Champions Meetings. The December simulator also uses newer skill data than the captures.

## December 5 measured changes

| Across the same 79 fields | v0.8.0 | v0.8.1 |
| --- | ---: | ---: |
| Starting positions matching the recording | 0 / 950 | 950 / 950 |
| Winners matching on the recorded numeric seed | 29 / 79 | 32 / 79 |
| Mean absolute finish-time error per runner | 0.492 s | 0.495 s |
| Mean signed finish-time error (negative means early) | −0.103 s | −0.096 s |
| Mean predicted probability of the observed winner, 20 seeds per field | 31.4% | 34.1% |
| Multiclass Brier score, 20 seeds per field | 0.786 | 0.747 |

The equal-chance Brier score was 0.910. Results varied by subset. On the 28 G1 fields, single-seed winner matches rose from 9 to 11, while mean absolute time error grew from 0.503 to 0.519 seconds and Brier score rose from 0.796 to 0.812. Averaging across all fields hides those differences.

| Running style | Actual wins in 79 races | v0.8.1 wins across 1,580 runs | Actual win share | Simulated win share |
| --- | ---: | ---: | ---: | ---: |
| Front Runner | 17 | 262 | 21.5% | 16.6% |
| Pace Chaser | 30 | 689 | 38.0% | 43.6% |
| Late Surger | 15 | 322 | 19.0% | 20.4% |
| End Closer | 15 | 281 | 19.0% | 17.8% |
| Runaway | 2 | 26 | 2.5% | 1.6% |

Pace Chasers won more often in the simulator than in this selected collection, and ordinary Front Runners won less often. These figures describe the captured builds and fields. A separate held-out collection with repeated identical lobbies is needed to measure live win probabilities for a specific build.

Starting coordinates now distinguish the innermost gate, outer-stall spacers and venue-specific layouts. The old release placed all 950 runners outside the recorded starting position. The updated simulator matched all 950 within 0.00011 normalized course widths, the precision of the recordings. This checks the opening frame. Passing, blocking, stamina and skill timing determine where each runner goes next. [Published grid definitions](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/data/starting_grids.json)

Shared races now retain a pacemaker across frames. Handover uses race sections, relative positions and running styles. The field keeps the Pace Down coefficient from the moment the runner enters that state, and ends Pace Down when she becomes pacemaker. The revised passing search checks a path past the nearest target and accounts for the measured cost of moving inward. The simulator samples all opponents at a common tick boundary, which can differ from the live order of updates. [Field mechanics from Global practice races](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/docs/FIELD-MECHANICS.md) · [Independent replay reconstruction](https://github.com/kachi-dev/uma-race-simulator/blob/83b3ae13f54fceecbc69e45347176986e3cf074a/docs/race_mech_diffs.md)

Race grade now travels with the shared scenario. For example, G1 Averseness can trigger on G1 and stays dormant on G3. The comparison uses the recorded grade with v0.8.1. For the v0.8.0 baseline the simulator’s fixed G1 assumption is retained. Each report also gives a separate result for fields that were actually G1.

## Reproduction

Download the pinned `tests/fixtures/accuracy` directory from the source above. Run the following from the project folder, replacing the fixture directory with your local copy. The tool uses the release’s public field entry point and reports individual inputs it cannot represent. It records each fixture and simulator bundle’s SHA-256. The fixture files remain separate from the app.

```powershell
node tools/compare-captured-races.mjs path/to/fixtures/accuracy builds/comparison.json --samples 20 --jobs 6
```

The [Power Release audit](POWER-RELEASE.md) examines the subset exposing spurt results and power events. [Japanese race assumptions](JP-ANNIVERSARY-MECHANICS.md) describes which measurements apply to the Japanese profile.

## December 5 release checks

All 986 bundled Global definitions and all 2,213 bundled JP definitions completed a nine-runner field test. In the chosen scenarios 698 Global definitions and 1,710 JP definitions activated. Two Global and four JP records required special test setups. The documented skill coverage measures execution and separately counts actual activations.

The packaged Windows executable reproduced all 14 paired and seven shared-field reference fixtures. The final Android APK installed over the previous setup on an Android 14 emulator with host graphics, preserved the saved setup and completed a nine-runner Tokyo 2,400 m race through the results screen. Physical Android hardware was untested.
