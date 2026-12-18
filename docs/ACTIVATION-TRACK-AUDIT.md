# Activation and track audit — v0.6.1

This review found actual defects in v0.6.0. The earlier 712-skill census proved
that definitions could execute, not that every condition and timing rule was
correct. A reproducible local race and matching runtimes are also not proof of
agreement with the official game.

## Confirmed corrections

| Area | Previous behavior | Correction |
| --- | --- | --- |
| Corner triggers | Paired-model sampling could collapse alternative corner triggers into one window, including a hardcoded first-corner shortcut. | Shared races retain independent random-condition windows, last-pass numbered corners and all four applicable all-corner windows. |
| Time requirements | The upstream time predicate also imposed an estimated minimum distance. | Shared races check actual elapsed time, including slow or blocked runners. |
| Phase and remaining distance | Paired-model phase offsets and a remaining-distance boundary shortcut leaked into live checks. | Shared races use the phase at skill-check time and integer remaining distance, with explicit boundary tests. |
| Wit lottery | Eligibility was drawn when a skill reached its trigger. | Each learned skill's normal eligibility is decided before racing and retained; later trigger order cannot reassign its draw. Official random sequences are unknown. |
| Repeat activation | Every skill was removed permanently after its first use. | Shared races enforce the selected alternative's cooldown from the pinned Global master database before allowing another valid trigger. |
| Random-gold skills | The pool contained only pending skills, excluding a learned gold whose earlier Wit check failed. | Eligible unused learned gold skills remain selectable by the forcing skill. The review records the forcing skill separately from normal conditions. |
| Effect labels | A longer effect could reappear after a shorter overlapping effect, looking like a new activation. | New activation announcements and ongoing effects are distinct; simultaneous effects remain represented. |
| Track rendering | Every course used the same 1,200m display oval, with incorrect handedness and unrelated corner boundaries. | Course-specific sections, handedness, start/finish and a straight-only Niigata 1,000m route follow the course data. Bend shapes and venue scenery remain reconstructed. |

## Current data takes precedence over historical research

The pinned Global `docs/master.mdb` supplies `float_cooldown_time_1/2`, omitted by
the ordinary skill JSON exporter. The audit independently compares condition,
precondition, effects, duration, rarity and activation-lottery flags for **706
available definitions** before accepting their cooldowns. Twenty definitions use
a 30-second base cooldown. Swinging Maestro uses 500 seconds in this snapshot;
the older research describing its 30-second cooldown is not applied to this data.
Actual cooldown is base seconds multiplied by course distance in kilometers.

Six supplemental definitions are absent from this master database:
`100471`, `900471`, `110081`, `910081`, `110091`, `910091`. They retain explicitly
unverified single-activation behavior. These are a different set from the six
outfit/NPC availability restrictions listed in the v0.6.0 coverage report.

The reviewed sidecar stores full definition signatures. A new or changed
definition cannot silently reuse an old cooldown: it remains visible after a
data update but is unavailable in shared races until reviewed. Paired support is
checked separately. The automatic updater also pins the master database's Git
blob, preventing a cooldown-only change from passing unnoticed.

## Course data correction and unresolved records

Tokyo dirt 2,400m (10613) had a fifth exported “corner” from 2,348m to 2,848m,
overlapping its 1,900–2,400m finishing straight. The original course-event asset
identifies the first four corners as 1, 2, 3 and 4, but the extra event as **90**.
The upstream exporter discarded this distinction. A guarded local correction
excludes that special event from both the simulator and display catalog, while
leaving vendored files untouched. It is recorded as `tokyo-dirt-corner90-v1` in
results. JRA's independently published 501.6m dirt finishing straight supports
the interpretation; the game's rounded 500m interval is retained.

Ooi dirt 1,800m (11102) still has conflicting source corner/straight intervals:
300–301m, 600–650m and 1,100–1,100.23m. No unsupported replacement is invented.
The course editor and results flag this conflict; skill timing within those
overlaps remains unverified. Rendering follows the corner interval there.

The source gives distance intervals, not surveyed XY coordinates. The scene is
therefore a reconstruction, not an exact official-game track model. Camera and
track geometry do not feed back into race calculations. Repeated-lap elevation
surfaces are reconciled visually so overlapping roads and rails do not hide the
runners; source grade data remains unchanged in the solver.

## Inspecting a race

After a race, open **Results → Skill activations**. Filter by runner to see the
recorded time, distance, course section, rank and order change. **Show exact
trigger rule** exposes the matched condition and earlier requirement. The saved
event also includes the matched alternative, precondition evidence, Wit
eligibility and any forcing skill. These records are frozen with the result.

An effect can remain active after the runner leaves the section where it
triggered. **Activated** marks a new event; **Active** describes an ongoing
effect. Switching cameras or replay speed never changes these timestamps.

The new review captures use the normal Wit lottery. The v0.6.0 Shooting Star
gallery used a deliberately controlled, lottery-disabled regression scenario;
it was not a representative activation-frequency sample.

## Evidence

- [Original activation and pre-race lottery investigation](https://threadreaderapp.com/thread/1377997077532135429.html).
- [Original per-corner trigger investigation](https://threadreaderapp.com/thread/1379341304778289153.html); its historical cooldown examples are superseded by the pinned current data where they differ.
- [Pinned mechanics notes](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/docs/Uma%20Musume%20Race%20Mechanics.md).
- [Pinned Global master database](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/docs/master.mdb), SHA-256 `950b9b2c80e49e86da9c3bffec80ea76b1887201bb07f2e3bb86a9fea24384dd`.
- [Original Tokyo dirt course-event asset](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/umalator-global/courseeventparams/10613.json).
- [JRA Tokyo course specifications](https://www.jra.go.jp/facilities/race/tokyo/course/index.html).

## Validation of this release

The final execution census completes all 712 available Global definitions with
zero failures; 458 activate in its finite scenarios. The 706 normally selectable
records and six isolated outfit/NPC fixtures are recorded separately in
`builds/skill-coverage/execution-v0.6.1.json`. This is execution coverage, not proof
that every trigger matches the game. The six unverified cooldown records listed
above are a separate category.

Independent checks pass for 26 trigger-boundary cases, 723 cooldown/data cases,
256 course-correction cases, 59 effect-integration cases and 62 live-skill cases.
The full field scenarios pass 227,266 source checks. Windows native QuickJS
matches the reviewed fixtures in 2,429,725 field checks and 221,358 paired checks,
with zero maximum numerical discrepancy. Original vendor hashes and unmodified
reference fixtures remain verified.

Desktop and touch UI checks pass (181/186 paired, 61 field and 14 activation-report
checks per layout). Presentation checks pass for 255 runner cases, 4,272 world
cases and 9,150 source-course geometry cases. Fresh-process autosave and backup
checks pass without using personal saves. Update/cache suites pass 24 maintainer,
216 native service and 21 data-store checks.

The [18-screen review gallery](../builds/verification-v0.6.1/review.html) records
actual native application renders with normal Wit checks enabled. Its manifests
include full race inputs and events. Tokyo examples include Straightaway Adept
at 6.667s / 113.45m on a straight, Swinging Maestro at 18.933s / 342.38m in corner
1, and inherited Shooting Star at 111.600s / 2,245.98m after gaining a place.
Niigata 1,000m contains no corners and no Maestro activation.

Both platform exports succeeded. Android signature, required resources, embedded
source/native hashes and alignment checks pass. Windows Application Control
blocks launching the final exported executable on this host; its unchanged hash
matches the export receipt, but packaged startup/parity could not be confirmed.
The source-mode native checks above are distinct from that missing packaged run.
Physical Android execution remains untested. No security policy was changed.

Published research and extracted data are stronger evidence than tests that only
compare this simulator with itself. They still do not provide the proprietary
current Global engine or establish exact pack movement, collision decisions,
Pace Up EX, curved-path distance or official random-state equivalence.
