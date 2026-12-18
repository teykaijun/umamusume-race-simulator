# Calculation fidelity and interpretation

The current field model has a [comparison with recorded Global races](RECORDED-RACE-COMPARISON.md) and a [separate Power Release audit](POWER-RELEASE.md). Use the versioned results when interpreting differences between runners.

Version 0.8.0 has two calculation modes: a regional shared-field race and the existing paired build comparison. The field mode simulates actual entrants with pace control, blocking, lateral movement and the mechanics used by the bundled Global skills. It uses historical mechanics research and community stat/HP/skill equations, not Cygames' closed-source game. See [the activation and track audit](ACTIVATION-TRACK-AUDIT.md), [skill coverage](SKILL-COVERAGE.md), the [field mechanics study](FIELD-RACE-MECHANICS.md) and [Global fidelity audit](GLOBAL-FIDELITY-AUDIT.md) for evidence and unresolved gaps.

## Which engine runs

Both Windows and Android run bundled JavaScript compiled from **TheCing/uma-tools commit `57afc500ac3522d8f781506a21ebf860d07b830f`**. The upstream comparison entry point is `umalator/compare.ts::runComparison`; the solver, HP policies, stat adjustments, skill conditions and regional course/skill datasets are vendored in `third_party/umalator`. Checked build-time patches under `simulation/patches` correct opponent-facing Wisdom, Global skill-lottery exemptions and Rushed recovery timing. `simulation/course_corrections.mjs` removes the reviewed Tokyo dirt special event incorrectly exported as a fifth corner. These corrections preserve the original source files.

The app invokes that code in QuickJS-NG through a Godot native extension. It does not translate race formulas into GDScript. `scripts/race_engine.gd` sends validated inputs, receives the trace, and plays it back. A missing bundle, missing runtime, invalid input or unsupported selected skill produces an error; there is no fallback simplified simulator.

Global and JP use separate engine bundles and data packs. The bundler redirects the Global skill/course data and sets the upstream Global compile flag. The lottery-flag correction applies to Global data; the opponent-Wisdom and timer corrections apply to both profiles. The December Global snapshot includes 986 available skills and 118 available outfits. See the [December review](DECEMBER-2026-RACE-UPDATE.md) for current coverage, sources, race-mechanic changes and verification.

## Inputs passed through

| In-game input | Handling |
| --- | --- |
| Speed, Stamina, Power, Guts, Wit/Wisdom | Raw integer stats, 1–3000; upstream applies its above-1200 adjustment and mood internally. |
| Strategy | Front Runner, Pace Chaser, Late Surger, End Closer or Fugitive/Runaway. |
| Aptitudes | Separate distance, surface and strategy grades, S through G. |
| Mood | Five levels, internally -2 through +2. |
| Outfit, stars, unique level | Explicit outfit ID, 1–5 stars and level 1–6. Own unique must match outfit and star variant. Minimum stars are enforced where the source supplies base-rarity metadata. |
| Learned skills | Exact skill IDs; native/inherited uniques and gold/white versions remain distinct. Incompatible skill groups are rejected. |
| Course | Reference course ID with distance, surface, direction, straights, corners and slopes. |
| Race conditions | Ground, weather, season and time passed to the upstream comparison. |
| Randomness | Explicit seed; matched randomness defaults on. A batch calls upstream once with its requested sample count, preserving its sampling method. |

Selecting an outfit in the editor equips its native unique. The adapter itself does not add unselected skills. Outfit-restricted evolutions are checked against their owner. The shared-field engine applies the native Runaway skill before constructing strategy coefficients and HP; the paired reference still requires selecting Runaway strategy directly. Training wins, fan count, team and popularity are additional saved field inputs. No training history is inferred from a build's five stats.

Each entry represents one trained build, so only one learned version per upgrade family is allowed, including debuffs. The upstream interface deliberately supports duplicate debuffs for aggregate modeling; this is not permission to equip both a white and gold version on the same trained Uma. Version 0.2.2 corrects the looser interpretation in 0.2.1. Debuffs from different families remain allowed. This rule follows the pinned skill-group metadata and [upstream selection code](https://github.com/TheCing/uma-tools/blob/efd88ea4fd063e3765c489dc441356d28317d193/components/SkillList.tsx#L571).

## Shared-field mode

For v0.8.1 the JP picker covers 2,213 definitions and 276 outfits. The [JP catalog audit](JP-RACE-UPDATE-2026-12.md) names the five remaining acquired skills and accounts for the former timing gaps. The following versioned notes describe earlier releases.

Version 0.7.0 adds shared Japanese races, stage-specific triggers, omitted JP effect metadata and corrections to excessive traffic blocking. All 1,861 bundled JP definitions execute, including four isolated NPC fixtures. Timing/lottery metadata is verified against archived data for 1,813; 48 later records and five fixed Career strengths remain explicitly uncertain. [The regional audit](REGIONAL-TRAFFIC-AUDIT.md) records the sources, per-skill notes and comparison with a read-only copy of the saved lobby. Current Global Pace Up EX, mid-race Pace Down exits and final-corner spreading use reviewed shared rules. Exact pacemaker selection and official replay parity remain unverified.

Version 0.6.1 corrects timing defects inherited from paired assumptions: random
corner/OR windows, elapsed-time gates, phase and remaining-distance boundaries,
and activation-order-dependent Wit rolls. It recovers current cooldowns for 706
definitions from the pinned Global master database. Six supplemental definitions
have no master cooldown row and retain unverified single-activation behavior.
See [the independent activation and track audit](ACTIVATION-TRACK-AUDIT.md).

Each field entrant is simulated independently within a common position snapshot. Supported rank, blocking and passing predicates use that snapshot rather than the paired comparison's rank range or synthetic opponent events. The replay displays recorded positions and states. Explicit seeds make the local model reproducible, not equivalent to the official game's random seed.

Field and paired eligibility are audited separately. The shared field evaluates the passing/traffic histories, alternatives, persistent preconditions, recipient selection and scaling rules used by the 986 available Global definitions in this snapshot. A skill can be mechanically supported while its required outfit is still unavailable in the source data. Unknown future mechanics fail visibly after a data update. Existing learned skills are retained, not silently removed.

Historical rules do not establish current Global pacemaker selection, newer Pace Up EX, every collision interaction or curved-path distance. Vision and optional shared-field dueling use published reconstructed rules; field Spot Struggle and Dueling use measured proximity and exit rules. The track is still illustrative. Example opponents must be edited to match a meaningful test lobby. Both Global and Japanese profiles support shared races; the newer regional audit records remaining data and mechanics limits.

## Paired-comparison assumptions

- This is a paired comparison using the reference pacer/position-keep model. Supported assumed field sizes are 9, 12 and 18. An assumed field size of 9 does not create nine fully simulated competitors.
- Rank-dependent skills use a user-selected assumed placing range, shared by both builds. They are not evaluated from a complete field's live standings.
- Some blocking, overtaking, nearby-runner, crowding, lane and opponent-dependent conditions are sampled, assumed, or treated as no-ops by upstream. Catalog notes and result warnings identify affected skills where detected.
- Position keep is approximate and may be disabled. Optional lead competition and late-race dueling are estimates. Dueling uses upstream probabilities with 100% eligibility when enabled, rather than physical pack detection.
- The pinned comparison builder assumes **G1 and popularity 1**. The interface states these fixed assumptions, and the adapter rejects other values instead of appearing to honor ignored settings.
- Unsupported condition names, effect types, effect scaling and duration scaling fail validation. Skills with partially unsupported alternatives are conservatively disabled, even if a particular course might not use that alternative.
- Unknown effect targets, allied-team targets and specified-character targets are blocked. The two-build model cannot establish their recipients. Global skills without an explicit activation-lottery flag are also blocked.
- Skills marked supported can still rely on upstream approximations or contain upstream bugs. Support means the engine can represent the effect/condition, not proof of official-game accuracy.
- The catalog cannot determine every legal training combination, inherited build requirement or current server rule. Enter the actual skills and values your trained Uma has.

## Reading the result

The v0.4.0 skill descriptions distinguish a start-delay multiplier from a fixed delay, stat effects from timed speed effects, and random HP costs from their encoded raw modifier. For example, Concentration multiplies the starting delay by 0.4; You're Not the Boss of Me! sets a delay of 0.085 seconds; Nothing Ventured's reference distribution is 0%, 2% or 4% maximum-HP cost, not a 100% loss. These descriptions document the implemented source semantics. Approximate recipient eligibility, duration scaling and lane effects are labelled, and the shared checks run in both the catalog and the native adapter.

A batch's ahead percentage is the fraction of sampled paired comparisons favoring a build. It is not that Uma's predicted win rate against an actual Champions Meeting lobby. Positive margin favors B, negative favors A; one length (bashin) equals 2.5 m. Mean and median describe this sampled model. P05 and P95 describe its sampled margin distribution, not a confidence interval for the official game. Exact ties are counted separately.

Both modes calculate at 15 Hz. Paired finish times are observed at solver-step boundaries; two times can round to the same frame while the reference margin resolves an advantage. Use the margin for close paired comparisons. Field finish times interpolate the last step's travelled distance. Stamina survival and full-spurt batch rates come from the paired reference statistics.

To test an upgrade, duplicate your build and change only the proposed stat or skill. Hold the seed, course and assumptions fixed. Use repeated samples, inspect the margin distribution, and repeat across plausible rank assumptions for your strategy. In-game races remain the validation source for behavior this model approximates.

## Visual replay

The 3D course follows source section boundaries, distance, direction, start/finish and grade. Bend radii and venue scenery are reconstructed rather than surveyed. Repeated-lap display elevations are reconciled to keep overlapping roads and rails aligned; this does not change source grades in the solver. Runners follow distance, speed, energy and skill events from the returned trace. In field mode, all runners share the recorded lateral coordinates and the same world scale. Paired replays retain separate display strips so identical comparison builds do not overlap. Skill event timestamps are observed directly from the solver's activation clock. Instant effects such as recovery receive a brief visual flash rather than an invented lasting effect. New activation announcements are separate from ongoing effect labels. Camera, animation, pause and playback speed never feed back into the solver.

The replay samples the precomputed trace on each rendered frame; rendering speed does not change the 15 Hz simulation. Procedural posture and secondary motion are illustrative; a final-section effort pose does not establish the precise onset of final spurt. See [animation research](ANIMATION-RESEARCH.md) for the references and visual limitations.

## Validation

The December 2026 release checks are described in the [December review](DECEMBER-2026-RACE-UPDATE.md). The historical v0.7.0 tests include 3,032,755 native field checks (Global and JP), 221,358 native paired checks with zero maximum numerical discrepancy, 3,742 focused regional checks, and desktop/touch JP starts. Older counts below remain historical baselines. See the regional audit for current evidence and packaging results.

The counts below are the v0.6.0 baseline. They establish execution and
cross-runtime consistency, not exact skill conditions. The v0.6.1 audit adds
independent trigger-boundary, master cooldown, course-data and geometry checks;
current logs and the evidence are linked in [the audit](ACTIVATION-TRACK-AUDIT.md).

The v0.6.0 skill census completes races for all **712 available Global definitions**, with zero execution failures. **706 are normally selectable**; six retain source-data outfit/NPC restrictions and are tested with isolated in-memory outfit fixtures. The finite representative races activate 461 definitions. This is a compilation/execution census, not a claim that every trigger activated. Focused regressions separately check actual trigger transitions, effect recipients and scaling boundaries. See [the coverage audit](SKILL-COVERAGE.md) for the restrictions. Logs are in `builds/test-reports`; the per-skill report is `builds/skill-coverage/execution-v0.6.0.json`.

The shared-field suite passes 227,176 source checks and 3,105 public bridge/catalog/update checks. Five complete fixtures cover 2/9/12/18-runner fields and additional live skill families. They pass **2,425,755 native checks with zero maximum numerical difference** on this Windows host. Separate suites pass 66 scaling, 87 effect, 59 independent effect-integration and 62 live-skill checks. These include actual Shooting Star rank-change activation and forced-gold behavior. The fixtures also check update-order independence, positional trace integrity, recorded pace/blocking, finish events and playback. Desktop and touch field interfaces each pass 57 checks.

Automated fixtures run the corrected engine in Node/V8, then compare native QuickJS/Godot output against those fixtures. Fourteen scenarios cover both regions, speed and recovery skills, native unique levels, stats above 1200, heavy dirt, Runaway strategy, aptitudes, alternate settings, and the reviewed corrections. Checks include distance, speed, HP and lane arrays, skill events, final results, batch margins and playback behavior. These test runtime/adapter consistency; they do not establish agreement with Cygames.

The paired native suite reports **221,342 checks with maximum numerical difference 0 on this Windows host**, unchanged by the new field implementation. The original eight unmodified-upstream fixtures are preserved separately. **126 unmodified-source checks** include the original 122 comparisons and four controls distinguishing intentional corrections. **1,595 mechanics/data checks** exercise independent published-formula expectations, all available Global lottery flags, and controls that reproduce the earlier defects. The three-second Rushed recovery boundaries are tested at 15, 30 and 60 steps per second. These tests validate the implementation against the cited evidence, not a complete official game specification.

A provenance check verifies all 31 original vendored source files against recorded hashes. The 234 adapter/catalog/data-pack regressions cover skills, deterministic replay, stat and unique-level effects, malformed inputs, regional availability, outfit restrictions and correction metadata. The native runtime passes 42 checks, and persistence/catalog storage passes 151. The 19 autosave checks use two fresh processes and verify the final typed value, hidden runners, unknown skills, backup recovery and visible save failure without touching personal saves. Desktop reference UI passes 180 checks and touch reference UI 185; animation passes 255 and world rendering/playback 4,272. Local runs write their logs to `builds/test-reports`.

The skill update service passes 210 deterministic network, compatibility, integrity, scheduling and rollback checks. The maintainer updater passes 20 guard checks. The native cache/solver integration passes 21 checks, including a synthetic new skill, changed effect magnitude, unchanged prior replay, restart, corruption and interrupted-save recovery. These synthetic cases are test fixtures, not newly released official skills. Full native catalog rows match generated Node rows for both regions.

The v0.6.0 Windows executable passes native startup and all 2,425,755 field checks using its embedded resources, with zero numerical discrepancy. Android package checks verify its signature, ARM64/ARMv7 libraries, Internet permission, source-matching simulation/catalog/native hashes and 16 KiB alignment. Physical Android execution was not tested during this validation; Android on-device numerical and performance parity is not claimed. Twenty final screenshots show the native application, four actual Shooting Star activations and restored saved values. The touch layout was rendered on Windows.

## Updating and auditing

The app checks the fixed public community repository daily while open, with a manual **Skill data → Check now** action. It resolves an immutable commit, verifies all 29 fixed source-input Git blob hashes against the bundled baseline, and downloads only regional JSON tables. This includes the skill-data generator whose pre-applied scenario multiplier the field adapter normalizes, and the master snapshot plus its extraction and normalization tools. Changed engine/course/encoding/master inputs, missing tree entries or truncated trees prevent automatic activation and require a new app release. Data from different commits or regions is never mixed.

The native bridge validates the entire bounded schema, rejects unknown fields and unsafe condition syntax, and builds the same catalog used by the UI. Data changes become active only after validation and a verified atomic cache replacement. Unsupported definitions remain disabled. A running comparison or batch defers installation. Each replay and batch captures its exact data pack; results record the separate engine and data revisions. Cached packs are revalidated after restart and work offline. Corrupt caches fall back to bundled data with a visible error; **Use bundled data** removes this feature's cache and turns off automatic checking without changing saved builds.

No executable code, formula implementation, patch or course geometry is downloaded by this feature. New rules need an explicitly reviewed app build. This compatibility boundary prevents silently treating an unfamiliar data format as a supported skill; it does not prove that upstream's existing formulas match the official game.

The engine bundles, Global redirects, catalog, vendored source, provenance and fixtures must identify their source revision and local patch set. Keep the unmodified baseline distinct from corrected-model fixtures. Rebuild both profiles, regenerate catalogs and intentionally reviewed fixtures, rerun tests, then rebuild both native packages. Patches refuse unreviewed source hashes; bundle and release manifests prevent packaging stale generated code. The source archive includes the adapter, patches, original upstream source, native runtime source, dependency lockfiles and build scripts. See [BUILDING.md](BUILDING.md).
