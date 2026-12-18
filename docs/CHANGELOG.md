# Release notes

## Unreleased

- **Rushed lottery matches the game:** the chance is compared with an integer draw from 0–99, so a fractional chance acts as its ceiling (for example 13.26% at 600 Wit behaves as 14%). Applies to shared races and paired comparisons in both regions. See the [December 2026 mechanics check](MECHANICS-VERIFICATION-2026-12.md), which also lists the open data and JP gaps.
- **Redesigned replay visuals.** Runners are new original anime-style characters built from smooth swept and ellipsoid geometry: a two-band cel shader with tinted shadows, rim light, a hair highlight ring and distance-limited outlines; drawn faces with gradient irises, highlights, brows, blush and blinking; five hairstyles, horse ears (some with an ear cover), a flowing tail, racing-silk jersey patterns (hoops, sash, chevrons, braces, panels), pleated skirts, knee socks, shoes and a back number cloth. No Cygames models, textures or character designs are used. [Visual design notes](ANIMATION-RESEARCH.md#v09-visual-redesign)
- Stronger running posture: more forward lean that grows into the final section, a fuller arm pump, ears that pin back with effort and droop with fatigue, and hair and tail that stream back with speed. An active skill now shows a gold light column as well as the ground ring.
- New venue look: gradient sky with cel clouds, broadcast-style turf mowing stripes and harrowed dirt, chunky white rails with a hedge, a second inner/outer course, red-and-white distance poles, a goal post, a three-tier grandstand with a crowd, a big infield screen and brighter scenery. Linear tonemapping with mild glow keeps colours saturated.
- **New renderers.** Windows now uses Forward+ (Vulkan, falling back to Direct3D 12) and Android uses the Mobile renderer (Vulkan). Either falls back to Compatibility (OpenGL 3.3 / OpenGL ES 3.0) automatically on devices without working Vulkan, so older hardware keeps running. Custom shaders convert their sRGB colours for linear lighting, and the scene's light and saturation are tuned per renderer so all three look alike. Toon shading on runners now follows the sun direction properly.
- **VRoid / VRM characters.** Each runner can use a VRM 0.x or 1.0 character (for example exported from VRoid Studio) instead of the built-in runner: **Builds → Look**. A CC0 VRoid sample runner is bundled, and **Import VRM file…** copies your own model into app storage. Models are animated by the app's own deterministic running gait, retargeted onto the humanoid skeleton, and get horse ears and a tail in their hair colour. Hair spring bones and MToon toon materials come from the bundled [godot-vrm](https://github.com/V-Sekai/godot-vrm) addon (MIT). The choice is saved with setups, scenarios and Uma builds, never affects race results, and falls back to the built-in runner if a model is missing. See [Character models](CHARACTER-MODELS.md).
- The broadcast camera in shared-field races follows the selected runner and the runners within 9 m of them, like a TV tracking shot, instead of shrinking the whole strung-out field to fit.

## 0.8.4 — Responsive calculations and cancellation, 2026-12-19

- Calculate single races on a worker thread so the app keeps drawing while the simulator loads, instead of stalling the UI (and risking an Android "not responding" prompt).
- Add **Cancel calculation** to the race and paired-comparison progress dialogs. Closing the app during a calculation now interrupts it instead of waiting for it to finish.
- Scale the native time limit for paired comparisons with the sample count (120 s + 2 s per sample, up to one hour), so 1,000-sample batches on slower phones are no longer cut off after 60 s. Single races allow 180 s.
- The native runtime gains a thread-safe `cancel()` method; Windows and Android libraries are rebuilt.
- Missing or damaged starting-stall or rating tables now show a clear message instead of causing a script error.

## 0.8.3 — Field traffic and pressure skills, 2026-12-10

- Correct passing-target acquisition and retention, side clearance, the final-corner route and cooldown searches. A runner can take an open inside path around a pack.
- Apply the Global blocker speed cap on its sampled tick. Calculate lane-dependent travel and width changes from measurements for all 119 bundled Global courses.
- Separate rank changes from counted passes. Observe the adjacent-ranked runner for sustained front and rear pressure, and show the measured contact in Results → Skill activations.
- Compare the same 79 Global recordings in both releases across 20 simulator seeds per field. See [recorded traffic and skill results](RECORDED-RACE-COMPARISON.md).

## 0.8.2 — Global race replay review, 2026-12-10

- Use the recorded Global tick interval in shared races. Show opening speed at the gate, apply the start-dash stamina cost, allow opening Pace Down and stop HP at zero.
- Correct whole-percent HP checks and the distance and lane limits for skills such as See Ya Later! and Slipstream. Track timed effects applied to opponents in the caster’s activation history. In Global shared fields the cooldown begins after the effect ends.
- Keep duel groups independent, check partners across the finish line and disable Dueling on cornerless courses. Spot Struggle now checks contact on either side of the runner.
- Place runners in the same stalls before and after the starting gate opens. Keep displayed positions unique when a runner finishes between replay samples.
- Finish dispatching button input before changing screens so tapping Skill activations in the Android results view can safely replace the results panel.
- Compare simulated movement, learned-skill starts and competition starts against timestamped Global observations. [Measurements and limitations](RECORDED-RACE-COMPARISON.md)

## 0.8.1 — Recorded race comparison and regional mechanics, 2026-12-05

- Compare the field simulator with recorded Global practice races. Report finish-time error, predicted winners, starting lanes and exclusions. [Recorded race comparison](RECORDED-RACE-COMPARISON.md)
- Correct starting lanes, pacemaker handovers, passing-lane preference, Spot Struggle entry, Pace Down and race-grade checks. Field grade saves with the scenario. Paired comparisons retain G1.
- Accumulate a runner’s Power reserve while racing, apply interruptions and penalties, and release it on an affordable spurt. A runner can finish without spurting. [Power Release evidence](POWER-RELEASE.md)
- Add 350 JP skills and 32 outfits, fill the 48 former timing gaps and apply measured JP Wit scaling. Advanced settings expose Full-Throttle and Stamina Contest estimates when comparing JP builds. [JP skill coverage](JP-RACE-UPDATE-2026-12.md) · [JP anniversary mechanics](JP-ANNIVERSARY-MECHANICS.md)

## 0.8.0 — Global Grandmasters and regional race updates, 2026-12-05

- Update Global from 712 to 986 available skills and from 105 to 118 outfits. All 236 outfit evolutions have parent-skill mappings. Selecting an evolution replaces its base skill in the picker. Setup validation detects incompatible combinations from imported builds.
- Restore Grandmasters skill-count scaling, conditional follow-up effects, current cooldowns and rating points from the Global master. Apply the English title correction for Twin Turbo's evolution.
- Apply the November 30 JP Mihono Bourbon rebalance and the reviewed new JP evolutions for Bourbon and Dream Journey.
- Add Spot Struggle to shared races. Use each duel pair's own contact time, start eligibility and separation to determine when Dueling begins and ends.
- Resolve Power Release on the runner's actual spurt. Apply Stamina Contest to eligible JP shared races and update its long-distance coefficient. Race mechanics use separate bookkeeping from learned skills.

See the [December review](DECEMBER-2026-RACE-UPDATE.md) for sources, regional coverage and remaining approximations.

## 0.7.4 — Build grades and ratings, 2026-11-02

- Show career grade and rating in the build editor, Uma library, imports/scenario previews and pre-race/finished standings. Keep live passing/pace labels visible during racing.
- Add a clearly labelled estimate with a stats/native-unique/learned-skills breakdown. Use pinned regional master values and separately documented stat/JP extended-grade tables. Disclose missing skill rows, the incomplete aptitude sheet and high-stat table limits.
- Accept a player-entered in-game rating, preserve its source server and derive its grade. Save it in current setups, individual Uma files and scenarios, bound to the matching stats/skills/outfit/aptitudes; clear stale values after edits.
- Keep old files compatible and test numeric fixtures, threshold boundaries, JSON persistence, copy/load behavior and native race-trace independence.

The simulator bundles remain unchanged from v0.7.0. A calculated estimate does not establish the official career score. Android file-provider behavior remains unverified on a physical device.

## 0.7.3 — Reusable individual Uma builds, 2026-11-02

- Add Saved Uma builds beside the runner selector in BUILDS. Save named JSON copies once and reuse them across race scenarios without re-entering stats and skills.
- Restore the runner's name, outfit, stars, unique level, raw stats, strategy, three aptitudes, mood, learned skill IDs and every skill-detail input. Keep the destination slot identity, race settings and other entrants.
- Preview before loading and verify a recovery copy of the replaced Uma first. Preserve unknown skill IDs and warn when the source profile or data revision differs. Team/popularity are restored and remain editable for the current field.
- Include independent file export/import and portable JSON text, with shared verified writes, backups, UTF-8 BOM handling, size checks and strict document-format validation.
- Test cross-scenario reuse, cross-profile notices, copy independence, reserve restoration, restart persistence, failed writes and source-file preservation, alongside scenario and desktop/touch regressions.

The simulation bundles are unchanged from v0.7.0. Android package and touch-layout checks do not substitute for physical-device file-provider testing.

## 0.7.2 — Saved race scenarios, 2026-11-02

- Add a persistent Scenarios button with named JSON copies, an on-device library, file export/import and a copy/paste JSON view.
- Include every active and reserve build, learned skill ID, conditional skill input, race option, course ID, server, seed and comparison count. Repeated names create separate files.
- Preview imports before applying them. Preserve and verify a separate recovery scenario before loading, then refresh the track, runner controls and current autosave together. Invalid files or failed recovery saves leave the working setup unchanged.
- Accept existing setup.json files and preserve unknown skills for review. Record the source data revision and explain when loading uses different installed data.

Scenario, autosave/restart and desktop/touch app checks cover persistence and interaction. Simulation bundles are unchanged from v0.7.0. Native Android file-provider behavior remains untested on a physical phone; private named saves and portable JSON text do not depend on a file provider.

## 0.7.1 — Race phase markers, 2026-11-01

- Add labelled EARLY, MID and LATE sections to the race progress bar, with visible boundary ticks at one-sixth and two-thirds of the course.
- Highlight the leader's current section and use Early Race, Mid Race and Late Race in the HUD. Tooltips show course-specific metre ranges. Replay and pause use the recorded distance.
- Fit the markers into desktop and touch layouts. Late Race is a distance section and does not claim that a runner has entered her actual stamina-dependent final spurt.

Desktop and touch application checks pass. Six native screenshots show the section transitions. Simulation bundles are unchanged from v0.7.0; its skill execution evidence is reused only after matching the bundle hashes.

## 0.7.0 — Japanese skills and shared-field traffic, 2026-11-01

- Enable Japanese Start race, with all 1,861 bundled definitions exercised in complete races. Keep player ownership restrictions; four NPC-only records use isolated test fixtures.
- Review omitted JP cooldown/lottery/effect metadata against 1,813 archived master rows. Flag 48 absent rows and five fixed Career strengths. Changed definitions need a fresh metadata review.
- Implement staged skills, all-stat bonuses, forced Sympathy, rank targets, ally effects, extra on-pass/on-skill effects, numbered corners, activation-count equality and additional live strength rules. Add saved L'Arc Global Potential input when relevant.
- Fix blocked runners losing lateral acceleration, nearest-target-only lane search, the wrong fallback search interval, missing overlap displacement and delayed final-corner spreading.
- Add reconstructed Pace Up EX and mid-race Pace Down exit changes shared by Global, retaining explicit limits for unknown current pacemaker and newer race systems.
- Add JP native/UI fixtures, a complete regional execution census, twelve native review screenshots and reproducible traffic comparisons using synthetic controls and a read-only copy of the user's saved lobby.

Native source-mode validation: 3,032,755 field and 221,358 paired checks pass with zero maximum numerical discrepancy. Desktop/touch, setup recovery, geometry, animation and update checks pass. Official race parity remains unverified; see [the current regional audit](REGIONAL-TRAFFIC-AUDIT.md).

## 0.6.1 — Activation timing and course verification, 2026-10-30

- Correct shared-race random corner/OR windows, actual elapsed-time checks, phase transitions, remaining-distance boundaries and pre-race Wit eligibility. Preserve paired calculations apart from the explicitly recorded Tokyo dirt course correction.
- Recover cooldowns for 706 definitions from the pinned Global master database and implement repeat activation. Use current skill-specific values, including Maestro's 500-second base cooldown. Six supplemental definitions have explicitly unknown cooldowns and retain single activation. New or changed definitions require review before shared-race use.
- Retain unused learned golds after failed normal Wit checks for skills that force another skill to activate. Record the forcing skill separately.
- Add Results → Skill activations with frozen time, distance, section, rank, order change and matched-condition evidence. Distinguish new activations from ongoing/overlapping effects.
- Replace the fixed 1,200m visual oval with course-dependent sections, correct handedness, source-aligned start/finish, graded surfaces and a straight Niigata 1,000m course. Bend shapes and venue scenery remain reconstructed.
- Correct Tokyo dirt 2,400m's special event90 incorrectly exported as a fifth corner. Flag unresolved overlapping sections on Ooi dirt 1,800m in setup and results.
- Pin the master database alongside the data generator for automatic-update compatibility, so hidden cooldown changes cannot silently pass as safe skill JSON updates.

This release corrects the earlier implication that successful execution of 712 definitions established their accuracy. See [the evidence and remaining limits](ACTIVATION-TRACK-AUDIT.md).

Validation: the 712-definition execution census has zero failures and 458 activations in its finite scenarios. Independent timing/cooldown/course regressions, complete native fixtures, desktop/touch controls and geometry checks pass. Eighteen native screenshots use normal Wit checks. Both exports and Android package verification pass. The host's Application Control blocks launch of the final Windows EXE, so packaged Windows startup/parity remains unverified; native source-mode parity passes. Physical Android execution remains untested.

## 0.6.0 — Global skill mechanics and autosave, 2026-10-30

- Implement the missing field mechanics used by the 712 bundled available Global skill definitions: signed rank changes, passing and blocking history, persistent preconditions, alternative triggers, opponent selection, vision, Runaway, Rushed probability/deadlines, outward lane movement and random-gold activation.
- Apply scenario strength from saved training wins, fans, teams and displayed stats; use actual activated greens, leader gap, HP and side-blocking history. Correct the scenario exporter's pre-applied maximum multiplier before evaluating actual inputs.
- Keep field and paired support separate. Preserve paired numerical behavior; guide field-only skills to Start race. Retain unknown IDs and reject unfamiliar future mechanics rather than inventing an effect.
- Save edits automatically, including the final uncommitted numeric input, race settings, selected runner and inactive reserve roster. Verify temporary writes, retain a valid backup and recover it visibly after primary-save corruption.
- Add a persistent save indicator, selected-runner navigation, conditional Skill details and an aggregated setup review with an Edit runner action.
- Add actual close/reopen tests, targeted trigger/effect/scaling regressions and an execution census that distinguishes activation, failed conditions and source-data outfit restrictions.
- Keep the newest race-radio event visible in the compact touch layout.

Validation: all 712 available Global definitions complete nine-runner execution checks with zero failures; 706 are normally selectable and six retain source-data outfit/NPC restrictions. The representative scenarios activate 461 definitions; focused tests separately verify trigger and effect behavior. The five native field fixtures pass 2,425,755 checks with zero numerical discrepancy, including in the packaged Windows executable. All 221,342 paired checks remain unchanged and pass. Fresh-process autosave/restart, desktop/touch interfaces, animations and data-update checks pass. Both platform exports and Android signature, data/native hash and alignment checks pass. Twenty final screenshots show the running application, actual Shooting Star activation and restored saves.

Current official-game parity is unverified. Coverage applies to this community data snapshot; matching outfits, stars, skill families and actual activation conditions still matter. Physical Android execution remains untested. See [the coverage audit](SKILL-COVERAGE.md).

## 0.5.0 — shared-field races, 2026-10-28

- Add an editable Global field of 2, 9, 12 or 18 entrants. Each runner uses its own stats, skills, stamina and random stream, and reacts to a shared snapshot of actual opponents.
- Add pace-up, pace-down, front-runner speed-up and overtaking states; physical front/side blocking; passing-lane selection; and lateral acceleration. Record these states and positions for the replay instead of manufacturing visual overtakes.
- Evaluate supported rank, blocking, passing and moving-lane skill conditions against the field. Mark unimplemented field triggers, targeting and scaling as comparison-only, with the same checks for downloaded data. Preserve selected skills and reject unsupported setups visibly.
- Keep the original paired comparison and its numerical fixtures for controlled two-build tests. JP remains a paired comparison profile.
- Add standings for every entrant, selectable runner focus, recorded pace/traffic status, shared-scale characters and desktop/touch layout fixes. Existing two-build saves remain two-build saves; additional sample opponents are explicitly labelled and editable.
- Add deterministic field scenarios, iteration-order checks, actual rank/recovery skill activations, native cross-runtime fixtures and field-interface tests. Research sources and unresolved behavior are recorded in [the mechanics study](FIELD-RACE-MECHANICS.md).

This is a substantial change from the old two-build visualization, but it is still a community reconstruction. Current Global pacemaker changes, Pace Up EX, complete vision/targeting, dueling, lead competition and exact curved-path distance remain unverified or unimplemented. Test agreement is not proof of official-game parity. Physical Android execution remains untested.

Validation: 179,563 focused field source checks, 1,557 field bridge/catalog/update checks, and 1,930,584 native field checks pass. The packaged Windows executable repeats the complete native field suite with zero numerical discrepancy. All 221,342 paired reference checks remain unchanged and pass. Desktop/touch field UI checks, saved setups, animations, camera playback, the update service and data-cache tests also pass. Both platforms export successfully; Windows startup and Android signature, embedded-data/native hashes and 16 KiB alignment checks pass. Fresh review media contains 28 screenshots and a six-second native motion clip; the phone layout is rendered on Windows.

## 0.4.0 — compatible skill-data updates, 2026-10-25

- Check the Global community data source daily while the app is open, with a manual check, visible source/check dates and an automatic-check toggle.
- Download compatible JSON-only skill, name, metadata, outfit and availability updates. Verify all 21 fixed engine inputs against the immutable Git tree before native data validation; changed solver, condition or course code requires a new app version.
- Apply the picker catalog and simulator data together, defer changes during an active comparison, and retain the original data with prior result/replay snapshots.
- Cache validated updates for offline use and provide a restore-bundled-data action that disables automatic checking until re-enabled.
- Correct descriptions for start-delay multipliers, instantaneous effects, lane movement, random recovery and duration scaling. Surface sampled rank, opponent eligibility, blocking and lane assumptions consistently between catalog and runtime validation.
- Add a repeatable maintainer updater with immutable revision staging, Git blob and SHA-256 checks, reviewed patch guards, regression tests and rollback on failed validation. It never rewrites numerical fixtures automatically.
- Normalize the existing vendor snapshot to its exact Git blob bytes. The previous Windows checkout changed line endings in 24 files; all text and parsed data remain identical at the same revision, and all three calculation corrections are preserved.

The current upstream head remains `5ce95905fef753a33f7519b5559a86e92f5d56cc`, published 2026-10-12. Its Global data still has 712 available skills and 105 available outfits. This release does not invent missing official releases or claim that an upstream freshness check proves official-game completeness.

The guarded maintainer update passed 31 vendor checks, 234 bridge checks, 126 unmodified-source checks, 1,595 mechanics checks and 221,342 native reference checks with zero numerical discrepancy. A reviewed metadata-only fixture migration added data-revision tracking and clearer warnings; numerical traces and results remained identical. The updater's failed-validation rollback restored all 39 covered files byte-for-byte, and 15 focused integrity/path/delta checks passed.

The application checks passed 179 desktop and 184 touch assertions, 204 update-service checks and 21 native-backed data-store checks. Real HTTPS discovery also verified the immutable Git tree and five Global JSON files. Both releases exported; the v0.4.0 Windows EXE passed startup and packaged-data checks normally, with no security policy changes. Android signature, ABI, alignment, Internet permission and required resources passed static checks. Physical Android execution remains untested.

## 0.3.0 — animation and race presentation, 2026-10-25

- Replace the rigid sinusoidal leg swing with distinct contact, toe-off, recovery and reach poses, coordinated arms and shoulder/hip counterrotation.
- Refine the original character proportions and facial details, with moving hair, ears and tails and smaller floating runner numbers.
- Give the venue continuous turf, restrained mowing variation, slimmer rails and a calmer stadium palette.
- Reframe broadcast, chase and overview cameras around the visible controls on desktop and touch layouts.
- Sample the existing race trace each render frame instead of gating display updates at 30 Hz. Race calculations and recorded results are unchanged.
- Record short actual motion previews alongside the screenshot set, and document the primary production references in [animation research](ANIMATION-RESEARCH.md).

The visual effort pose is illustrative, not evidence of exact in-game final-spurt timing. Simulation code and data retain the v0.2.3 corrections. Physical Android testing remains outstanding.

Validation: 255 runner-pose checks, 4,272 camera framing/pause/seek checks, and 165 desktop plus 169 touch application checks passed. The calculation source and bundle manifest remains unchanged. Rendered reviews corrected excessive brightness and refined the hair/tail silhouette before release.

Both platforms exported successfully. Windows Application Control blocked the new executable before startup, including an authorized retry; its hash still matches the export receipt. Final screenshots and motion previews use the frozen source through the installed official Godot runtime, not a verified launch of that EXE. Android package, signature and ABI checks passed. No security policy was changed.

## 0.2.4 — screen review update, 2026-10-24

- Give stars and unique-skill level separate full-width controls so their labels and values are readable on desktop and touch layouts.
- Show LEVEL for runners within the live distance display's 0.1 m resolution instead of showing two LEAD labels. Calculation, ordering and final results are unchanged.
- Use Wit for the English stat label.
- Capture the repaired outfit/unique controls as well as stats, skills, three race cameras, results and accuracy notes from the actual exported application.

Passed 166 rendered touch and 162 desktop interface checks. Simulation bundles, patches, course data and skill data are unchanged from v0.2.3; their integrity hashes were verified. Physical Android execution remains untested.

## 0.2.3 — Global calculation audit, 2026-10-24

- Correct opponent-facing skills to use their owner's Wisdom before strategy aptitude, matching the owner's own lottery input. Low strategy aptitude no longer incorrectly reduces a debuff's activation probability.
- Honor the explicit Global skill-lottery flag. This corrects Super Lucky Seven, Lucky Seven, You're Not the Boss of Me!, and Racing Spirit: Mood.
- Correct Rushed recovery timing to use the actual solver step, restoring recovery checks skipped by a 0.017-second boundary window in the 1/15-second simulation.
- Refresh original upstream data to `5ce95905fef753a33f7519b5559a86e92f5d56cc`. Six additional Global native/inherited unique IDs are listed available; native versions whose outfits are still unavailable remain restricted.
- Preserve upstream files and record local calculation corrections as checked build-time patches with independent regression checks.
- Document official Global explanations, original reverse-engineering evidence, concrete source defects, and the remaining full-field accuracy gaps in [the Global fidelity audit](GLOBAL-FIDELITY-AUDIT.md).

This release intentionally differs from unmodified Umalator in the corrected cases. It does not establish exact agreement with the official game. Live opponent rank, blocking, passing, targeting and some race mechanics remain approximations.

## 0.2.2 — visual review update, 2026-10-24

- Correct the v0.2.1 interpretation of debuff stacking: an individual build cannot learn both the base and upgraded versions of one skill family. Different debuff families remain compatible. Existing conflicting saved selections are flagged for correction rather than silently changed.
- Block clicks into the editor behind open dialogs, keep keyboard focus inside dialogs, and let Escape close a skill search even while its search box has focus.
- Preserve exact comparison counts such as 75 instead of rounding to the nearest ten, and display the full saved build name in its editor.
- Visibly disable setup actions during race playback and calculation.
- Reject mismatched course identifiers, surface or direction, invalid stat values, and outfit star counts below the known source rarity before running a comparison.
- Add reproducible screenshots from the running application, including Windows desktop and a phone-sized touch layout. Captures use labelled example builds and never load or save personal setups.
- Require matching export versions, runtime input hashes and binary hashes before packaging a release, preventing an old executable from being relabelled as a new build.

The pinned Umalator formulas and regional datasets remain unchanged. The phone-sized screenshots are rendered on Windows; they are not evidence of physical Android testing.

## 0.2.1 — review update, 2026-10-08

This release keeps the same pinned Umalator mechanics and data. It corrects the adapter, build editor, replay and release checks rather than changing the underlying race formulas.

### Build entry and results

- Allowed shared-group debuff combinations based on upstream aggregate-debuff support. This was too permissive for individual learned builds and is corrected in 0.2.2.
- Display a lower-star build correctly after switching away from an outfit with a higher minimum rarity.
- Freeze the exact setup used when a comparison starts, and prevent setup changes during preparation or background comparison.
- Align field-size choices with the reference engine's supported assumptions: 9, 12 and 18. Keep rank bounds within the selected field.
- Clear unavailable outfits when changing regional profiles, with a visible notice.
- Reopen the latest batch through Results instead of showing an older single race.
- Keep completed batch results and their original settings available while another comparison runs or fails. Reopened results retain their original regional profile.
- Keep long build names and course labels within the desktop and phone result dialogs.

### Replay and validation

- Use observed solver activation times for skill events. Recovery effects no longer inherit an absolute activation time as their duration.
- Keep a finished runner ahead of an unfinished runner at the interpolated finish line.
- Reject duplicate build identities, mismatched course/profile/distance data, and malformed simulation options.
- Label replay sections by distance without claiming a fixed final-spurt start time.

### Native runtime and releases

- Allow valid runtime initialization even if a script's final value cannot be converted to text.
- Check export logs for script errors, including when the engine process exits successfully.
- Check native source/build hashes before exporting so updated code cannot silently ship with old native libraries.

See [ACCURACY.md](ACCURACY.md) for reference-model limitations and validation. Android packaging is verified; physical-device testing remains outstanding.

## 0.2.0

Replaced the prototype race model with the pinned community Umalator engine, real Global/JP skill and course data, two-build comparisons, and native Windows/Android playback.
