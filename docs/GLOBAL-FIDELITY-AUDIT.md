# Global race fidelity audit

Reviewed 2026-10-24 for the **Global / English** server. This audit concerns the trained-build comparison, not Career race bonuses.

**2026-10-30 update (v0.6.1):** the [activation and track audit](ACTIVATION-TRACK-AUDIT.md) supersedes earlier shared-field timing assumptions. It corrects corner windows, time/phase checks, pre-race Wit eligibility, repeat cooldowns, course rendering and Tokyo dirt course data, and identifies unresolved records. Successful execution of all skill definitions does not certify their accuracy.

**2026-10-28 update (v0.5.0):** Global now also has a shared-field calculation path. Actual entrants determine spatial blocking, passing opportunities, supported live skill conditions and pace states. The original paired comparison and its limitations below remain unchanged. This is a substantial interaction-model addition, not certification of current official Global parity. See [field mechanics, primary sources and remaining limits](FIELD-RACE-MECHANICS.md).

**2026-10-25 update (v0.4.0):** the public upstream remains at the same October snapshot. Compatible skill data can now be checked and installed automatically without downloading executable code; see [calculation fidelity and update limits](ACCURACY.md). The skill catalog and adapter share validation for effects, targets, conditions and scaling. Corrected descriptions distinguish start-delay multiplication from setting a delay, instantaneous/stat effects from timed effects, and random HP costs from raw encoded values. Allied-team and specified-character targets are blocked because this model cannot identify their recipients. All 39 current no-op predicates other than `always` are covered by approximation-label regressions. These changes clarify or reject unsupported behavior; they do not add an official full-field race implementation.

## What the evidence establishes

No complete, current official Global race implementation or reproducible official test suite was obtained in this review. Published game explanations, extracted skill data, original reverse-engineering research and simulator implementations provide different levels of evidence. Agreement between two runtimes executing the same simulator establishes portability; it cannot establish agreement with the game.

The current [official English in-game Help](https://webview.games.umamusume.com/umamusume/contents/v/index.html#/help?p=3), Career pages “Trainee Parameters” and “Attribute Limits”, confirms that Power affects acceleration and positioning, Power of at least 1,200 enables charging, Guts affects Spot Struggle and Dueling, and Wit affects skill activation and Rushed. It distinguishes reduced training gains above 1,200 from a smaller in-race effect; it does not publish that race coefficient. Read on 2026-10-24 through the Help site's public `faq_index` endpoint, group `10001`, pages `5`, `34` and `8`.

The original [skill investigation by @umamusu_reveng](https://threadreaderapp.com/thread/1377997077532135429.html) identifies a per-skill lottery flag, a Wisdom-based activation probability, and duration scaling by course length. It also places the lottery before the race. This is historical reverse-engineering evidence from 2021, not a Cygames specification or proof that every detail remains unchanged on Global.

The same researcher's [HP investigation](https://threadreaderapp.com/thread/1377247489250619393.html) describes stamina-derived HP and speed-dependent expenditure, with additional state, ground and late-race Guts modifiers. Their [stat investigation](https://threadreaderapp.com/thread/1379081985126068225.html) distinguishes raw, mood-adjusted and strategy-adjusted stats. These distinctions matter when selecting the input to a formula.

[KAK_ENG's lane and blocking research](https://threadreaderapp.com/user/kak_eng) describes spatial checks involving actual runner positions. It supports the need for a field simulation; it does not justify substituting a random trigger and calling that exact blocking.

## How the current calculation works

The app supplies raw stats, mood, three aptitudes, strategy, outfit, unique level, selected skill IDs and a reference course to the community engine. Its solver advances in 1/15-second steps. Stat adjustments feed target speed, acceleration and HP. Race phase, slopes, remaining energy and skills alter those quantities. The replay reads the resulting trace; animation and camera movement do not change the race.

For example, the implemented baseline HP model is:

`maximum HP = course distance + 0.8 × strategy coefficient × adjusted stamina`

For skills that require the lottery, the implemented probability is:

`max(100 − 9000 / base Wisdom, 20)%`

Here “base Wisdom” means the engine's value before strategy aptitude and green-skill adjustments, including its mood and over-cap preprocessing. A 1000-Wisdom runner at Normal mood has a 91% lottery chance, before testing the skill's actual trigger conditions. This is not a 91% chance that every learned skill will visibly activate: some do not use the lottery, and a successful lottery does not guarantee that the trigger occurs.

## Audit findings and corrections

| Finding | Consequence | Treatment in v0.2.3 |
| --- | --- | --- |
| Opponent-facing skills received their owner's strategy-adjusted Wisdom instead of the owner's base Wisdom. | With 1000 Wisdom and Normal mood, G strategy aptitude could turn a debuff's 91% lottery into the 20% floor. | Pass the owner's base Wisdom to opponent-facing skills. The correction changes the probability input, not targeting eligibility. |
| The solver inferred lottery exemptions from effect type and rarity even though Global data has an explicit `wisdomCheck` flag. | Some guaranteed effects could fail; some lottery-based skills always passed. | Use the Global flag for known skills. Keep other profiles and synthetic effects explicitly separate. |
| Rushed recovery checked a 0.017-second crossing window while the solver advances by 1/15 second. | Accumulated floating-point time crossed the six- and nine-second boundaries outside that window, skipping recovery opportunities. | Check crossings using the actual simulation step. Retain the source's recovery probability and maximum duration. |
| The bundled Global availability snapshot lagged upstream. | Six native/inherited unique IDs were unavailable even though the newer source lists them. | Refresh the pinned source and catalog to the audited October snapshot. Availability is still a snapshot, not a live server check. |
| Rank, proximity, passing and several blocking conditions are sampled or assumed. | Skills can activate without the actual field situation that their description requires. | Retain explicit limitations. This audit does not convert the two-build engine into a complete field simulator. |

The four selectable Global lottery exceptions found were:

- `201561` Super Lucky Seven and `201562` Lucky Seven: their data requires the lottery despite their stat effects.
- `202141` You're Not the Boss of Me!: its data bypasses the lottery despite its white rarity.
- `210141` Racing Spirit: Mood: its data requires the lottery despite its stat effect.

Runaway (`202051`) also has an explicit exemption, but its strategy-changing effect remains unavailable in this app's skill catalog. Selecting the separate Runaway strategy remains an assumption, not a simulation of acquiring or activating that skill.

The Rushed timing correction restores the source's intended repeated checks. The original [Rushed investigation](https://threadreaderapp.com/thread/1380522212411645956.html) describes a recovery lottery every three seconds and a maximum duration. It also notes uncertainty in how the game reports the duration; this correction does not establish exact correspondence with a displayed in-game timer or hidden random sequence.

The original upstream files remain intact. Corrections are applied through checked build-time patches, recorded separately from the upstream revision and tested against an unmodified baseline. The app must consequently be described as **Umalator with documented corrections**, rather than byte-for-byte reproduction of all upstream behavior.

The new base revision is [TheCing/uma-tools `5ce95905fef753a33f7519b5559a86e92f5d56cc`](https://github.com/TheCing/uma-tools/tree/5ce95905fef753a33f7519b5559a86e92f5d56cc). The [upstream changes since the previous pin](https://github.com/TheCing/uma-tools/compare/efd88ea4fd063e3765c489dc441356d28317d193...5ce95905fef753a33f7519b5559a86e92f5d56cc) update Global data, not the underlying solver. Merely adopting that revision would not fix the full-field limitation.

The source now lists 712 available Global skill records and 105 available outfits. It still marks outfits `100802`, `100902` and `104701` unavailable, so their newly listed native uniques remain blocked by outfit validation. The corresponding inherited versions can be used. This inconsistent upstream availability is recorded rather than silently overridden.

## Remaining gaps that matter for trained builds

1. **Actual opponents and live rank.** Assumed ranks cannot reproduce all rank-gated uniques, overtakes, nearby opponents, debuff recipients, dueling or congestion.
2. **Lane decisions and blocking.** The illustrative display lanes are unrelated to physical collision or a runner's extra distance around a real bend.
3. **Randomness and event order.** The source performs some skill checks when a trigger is reached; historical research places the lottery before the race. Seed matching to the game, cooldowns and repeated triggers are not established.
4. **Rule and data versions.** Global availability and race changes need their own dated evidence. A JP change or a training-cap announcement is insufficient evidence for a Global race coefficient.
5. **Stamina edge cases.** Recovery during the final leg, low-HP spurt decisions and special state interactions need recorded-race checks beyond internal consistency tests.

Specific code-review risks remain in the pinned source: `RaceSolverBuilder` simplifies non-self effect targets and represents Fully Charged as a synthetic skill with approximate behavior; `processSkillActivations` performs the lottery at trigger time; and the late-heal spurt recalculation uses a full late-leg distance and a potentially previously reduced speed cap. These are observations about this implementation, not proof of the correct current Global replacement rules. They need isolated tests against game observations before further changes.

An independent Global-focused simulator, [Torena](https://github.com/jalbarrang/torena-sim/blob/main/docs/mechanics/capture-findings.md), publishes comparisons against recorded races and still reports residual errors in HP and pack movement. Its results demonstrate a useful validation method, not an accuracy score for this app. Its findings cover a limited course sample and must not be generalized to all races.

## What would establish better in-game accuracy

For this release, 1,584 mechanics/data checks pass, including controls that reproduce the old errors; 115 adapter checks and 126 unmodified-source checks also pass. The corrected model matches between Node/V8 and native QuickJS in 221,314 checks with zero observed numerical difference across 14 fixtures. The original upstream outputs are retained separately. None of these counts is an official-game accuracy percentage.

Maintain two separate test groups: independent tests of evidenced mechanics and comparisons against real Global races. For recorded races, capture the game/date, complete entrants, gates, stats, skills, aptitudes, mood, course and conditions. Measure finish-time distributions, skill activation frequency/timing and, when available, position, speed, HP and spurt transitions.

Use a held-out set of races and courses. A single matching finish time can conceal compensating errors. Without the game's hidden random state, compare repeated outcome distributions rather than expecting one chosen seed to reproduce one recording. A diagnostic replay with recorded events forced is useful for isolating errors, but its close match is not predictive performance.

The next substantial engine improvement is a separately tested full-field model with live skill conditions and spatial interactions. That work requires new inputs and field-state handling as well as formulas. Until validated, this app remains most useful for controlled relative build comparisons under stated assumptions, not exact Champions Meeting win probabilities.
