# Shared-field race mechanics

Research and implementation review: 29 October 2026. Target: Global / English. See [v0.6.0 skill coverage](SKILL-COVERAGE.md) for the later skill, vision and dueling work.

The old visual race was a paired Umalator comparison: two builds and a model
pacer, sampled opponent conditions, and separate display strips. It could not
answer how a runner would react when an actual opponent occupied its path.
The new field mode simulates the selected runners together. The existing
paired comparison remains available for controlled stat and skill comparisons.

## Evidence and limits

The implementation is a community reconstruction. No current official Global
solver or official reference traces were obtained. Historical reverse engineering
provides concrete formulas, but it does not prove that every formula is unchanged
in today's Global release. Regional skill data and compile flags remain separate.

The primary sources consulted are:

| Source | What it establishes | Limit |
| --- | --- | --- |
| [Original position-keeping investigation, @umamusu_reveng](https://threadreaderapp.com/thread/1381189027873710083.html) | Different pace states, style-dependent gaps, Wit checks, cooldowns, distance-limited states, and speed-skill escape from Pace Down. | Published in 2021. |
| [Original target-speed investigation, @umamusu_reveng](https://threadreaderapp.com/thread/1378365854144897029.html) | Position keeping modifies target speed; the position-keep interval covers ten of twenty-four sections. | Historical coefficients are not a current Global specification. |
| [Lane movement investigation, KAK_ENG](https://threadreaderapp.com/thread/1401489761466945536.html) | Lateral velocity, acceleration, Power and late-race rank factors, inward movement and elapsed-time scaling. | Normalized course-width units; metric conversion is uncertain. |
| [Passing-lane investigation, KAK_ENG](https://threadreaderapp.com/thread/1408254815092674568.html) | Candidate lanes around a pack, side clearance, phase-weighted choice and a restricted area before the first corner. | Historical client research; current server details may differ. |
| [Lane units and blocking, KAK_ENG](https://threadreaderapp.com/thread/1399300679122886657.html) | One runner width is 1/18 of a normalized course width; front and side checks use different distance thresholds. | The author explicitly did not establish a reliable width-to-meter conversion. |
| [Overtake-target investigation, Umamusume School](https://umamusumeschool.com/overtake/) | A slower runner within 1–20 m and a 15-second catch horizon can be a target; a front blocker is a special case. | Published in 2022; visibility and updated eligibility need further official-replay validation. |
| [Position-keep investigation, Umamusume School](https://umamusumeschool.com/position_keep/) | Later early/middle Pace Down coefficients, solo-front thresholds and Runaway duration adjustments. | Historical 2022–2023 reconstruction; newer Pace Up EX and current Global pacemaker behavior are not reproduced. |
| [Pinned Umalator source](https://github.com/TheCing/uma-tools/tree/5ce95905fef753a33f7519b5559a86e92f5d56cc) | Existing stat, skill, HP, phase, slope and spurt calculations reused by this app. | A simulator implementation, not the official game. |

The Global balance announcements at [July 1, 2026](https://umamusume.com/news/100082/)
and [November 2025](https://umamusume.com/news/100040/) could not be retrieved
directly during this review (HTTP 403). Search quotations were not treated as
verified numerical specifications. Newer pacemaker selection, dueling, visibility
and other version-dependent behavior must not be described as exact Global parity.

## Calculation and replay contract

Every selected field member has its own stats, skills, HP and seeded random
stream. Each tick begins with a shared snapshot of positions and speeds.
Interaction decisions use that snapshot, avoiding an advantage from updating one
runner earlier in a loop. Recorded ranks, pace states, blockers, passing targets
and lateral coordinates feed the replay. Camera changes and animation do not
make runners pass or change the finishing order.

Field and paired skills have separate coverage checks. Spatial conditions use the
simulated field. Version 0.6.0 implements the triggers, targets and scaling rules
used by the bundled available Global skill definitions. Unknown future mechanics
are rejected through the same audit after data-only updates. They are not silently
removed or replaced with a random successful trigger.

The sample opponents are examples, not estimates of a real competitive lobby.
Replace their stats, strategies and learned skills before interpreting a race as
a test against a particular field. Replaying the same inputs and seed repeats the
same simulated race; it does not reproduce the official game's random seed.

The displayed oval remains illustrative. Exact track path length by lane,
server-specific vision and targeting, and current Global-only interaction
changes remain limitations. Test results establish implementation behavior and
cross-runtime agreement, not equivalence to an official race replay.

## Explicit engineering approximations

Pacemaker selection uses strategy priority and actual distance. Passing targets
use a reconstructed vision cone, active vision effects and the nearest qualifying
runner. The speed cap behind a body, mid-race pack-spacing rule, and a
discrete non-penetration correction are engineering approximations. The correction
prevents a fast follower crossing a body between ticks and adjusts its travel and
stamina cost; it is not a verified copy of the game's collision implementation.
The display convention uses 11.25 m per normalized width. Dueling uses published
inferred proximity rules when enabled; lead competition remains disabled. These gaps matter when interpreting
closely matched builds or skills that depend on traffic.

The v0.5.0 baseline source suite passed 179,563 focused field checks and 1,557 public
bridge/catalog/update checks. Four complete 2/9/12/18-runner scenarios produce
identical native QuickJS and Node/V8 output (1,930,584 native checks, maximum
numerical difference zero on this Windows host). Tests include reversed solver
iteration, stable runner identities, actual leader-only skill activation,
recovery, pace states, lane bounds, collision constraints and reachable finish
events. This verifies this model's implementation, not official race equivalence.
