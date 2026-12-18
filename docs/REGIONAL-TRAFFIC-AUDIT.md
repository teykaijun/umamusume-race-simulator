# JP skill and shared-race traffic review — v0.7.0

Reviewed 1 November 2026. Both Global and Japanese profiles now support **Start
race**. Regional skill definitions remain separate; selecting Japanese does not
equip JP-only skills on Global builds. The paired comparison retains its original
limitations. This is a reconstruction of published rules and extracted data;
official current-server parity remains unverified.

## JP skills

All **1,861 bundled JP definitions** complete nine-runner execution checks, with
zero failures. 1,404 activate in the finite scenarios, producing 1,462 events.
This proves execution in those scenarios, not that every condition matches the
official game. 1,857 definitions have a normal player setup path. Four NPC-only
records use isolated fixtures: two synthetic outfit identities and two internal
NPC races; the public player-equipping restrictions remain enforced.

The previous catalog had 63 unsupported JP definitions and rejected every JP
shared race. New shared-field implementations include:

- Separate stages of one learned skill, with stage history and individual
  activation evidence. A later stage does not wait for the first stage's long
  repeat cooldown, and cannot activate before its earlier requirement.
- All-five-stat effects (type32), actual ally recipients, specified rank targets,
  forced Sympathy activation (type41), and the source evolved-duration effect.
- Live numbered-corner comparisons, activation-count equality, remaining
  furlongs, nearby runners ahead and existence of another learned skill.
- Metadata and supported dynamic strength rules omitted by the JP exporter,
  including actual greens, side-block duration, Speed, leader gap, greatest
  early/middle lead, team stats and entered L'Arc Global Potential levels.
- Additional effects applied on passes or other skill activations while their
  parent effect remains active. They use their own documented activation limits.

The public archived JP master database has 1,813 corresponding rows. Conditions,
preconditions, timing and rarity are cross-checked before accepting its lottery
flags, cooldowns and omitted effect metadata. Full original definition signatures
are retained; new or changed definitions cannot inherit this metadata silently.
The source is `SimpleSandman/UmaMusumeMetaMasterMDB`, archived revision
`b5f50b5ddd80206022014bae4335e45ba8166b1e` (30 September 2026), file
`master/master.mdb`, Git blob `baf42e15330783d9fed876a74f6ba2ab64758c42`, SHA-256
`46363929ab097edf164d78a1e8f8d212dbf8c440a7c44431079198ca167002cb`.

**Remaining data limits:** 48 later definitions have no row in that archive.
They retain the reference lottery convention and a single activation per stage;
their cooldowns and exemptions are explicitly unverified. Five Career strength
rules (26, 27, 28, 30 and31) retain the pinned exporter's fixed values. These
notes appear beside affected skills and in results; they are not presented as
verified dynamic effects. `simulation/field_jp_data.json` records every affected
ID. New data remains readable, but unfamiliar shared-field metadata needs an app
update. JP's upstream dataset supplies no comprehensive release whitelist.

## Mechanics shared with Global

Version differences are reviewed per mechanic. This release does not simply
apply every modern JP behavior to Global.

| Mechanic | Review and current behavior |
| --- | --- |
| Pace Up EX | Published mechanics research explicitly lists it as available in Global. It now has priority when the reconstructed pacemaker/strategy ordering meets the condition; target speed coefficient2.0, with live exit. |
| Mid-race Pace Down | The existing0.945 coefficient is retained. Its exit gap now samples through the midpoint of the min/max gap window, rather than the full earlier window. |
| Solo front runner | The existing12.5m threshold is retained; ordinary multi-front threshold4.5m, Runaway17.5m. |
| Extra outside lane | Spreading begins at the final corner, following the post-first-anniversary rule. The previous final-straight-only timing was obsolete. |
| Stats over1200, Rushed, recovery/spurt recalculation and dueling | The existing equations and explicitly reconstructed shared-field implementations remain; their presence alone does not certify current Global equivalence. |
| Pacemaker selection and newer mid-race systems | Exact current selection remains unverified. Lead competition is still disabled in the field model. Newer repositioning, stamina-keep and secure-lead systems are not claimed as complete. |

The official Global July2026 balance notice exists, but direct retrieval returned
HTTP403. Its wording is not treated as a numerical specification. The parameter
values above come from published mechanics research, with remaining uncertainty
identified explicitly.

## Blocking and passing corrections

The old field model contained several independent restrictions which could keep
runners in a queue too long:

1. A side block reset lateral velocity to zero every frame. Published lane
   research says the runner continues accelerating sideways while displacement
   is blocked. She now retains that velocity and can move when space opens.
2. Passing candidates came only from the nearest target. The engine now checks
   the inner/outer edges of every catchable visible target's pack.
3. The fallback clear-path check used the rearmost runner's position, rather than
   the furthest passing target plus3m. The corrected interval checks the path
   actually being considered.
4. Extra outward spreading started at the final straight instead of the final
   corner. It now gives the pack the earlier published opportunity to spread.
5. Almost coincident runners received a longitudinal clamp without the game's
   researched lateral overlap response. Within0.4m and0.4 horse lane, the outside
   runner is now displaced outward and its lane target is reconsidered.

Actual front/side block bounds, the front-block speed cap and the discrete
anti-tunneling safeguard remain. No strategy receives a new arbitrary speed
bonus, guaranteed pass or prescribed win rate. Decisions use frozen snapshots,
and reversed update order still produces identical race outputs.

## Recorded comparisons

A read-only copy of the user's saved nine-runner Global setup (Hanshin2,200m,
course10808) was run on the original v0.6.1 bundle and final v0.7.0 bundle with
the saved seed plus 23 variations. The original save was not edited. Reports
contain runner IDs rather than names.

| Strategy | Mean blocked seconds, v0.6.1 | Mean blocked seconds, v0.7.0 |
| --- | ---: | ---: |
| Front Runner | 4.73 | 0.14 |
| Pace Chaser | 12.96 | 0.76 |
| Late Surger | 5.20 | 0.47 |
| End Closer | 3.41 | 1.04 |

This establishes a reduction of excessive blocking in that local model. It does
not establish agreement with official replay timings. The winner distribution
also changes, and is recorded rather than calibrated to a desired result. In
separate synthetic controls, stronger backlines win and stronger front runners
win. Equal-stat controls do not imply equal strategy win probabilities.

Evidence: `builds/saved-setup-traffic-v0.7.0.json`,
`builds/traffic-before-v0.7.0.json` and `builds/traffic-after-v0.7.0.json`.

## Validation and review

- 3,742 focused JP metadata, stage, skill-effect and traffic checks.
- 227,020 complete Global field checks and 6,884 public regional bridge/catalog/
  update checks; independent effects, scaling and timing suites also pass.
- 3,032,755 native field checks, including the new JP fixtures, and 221,358 paired
  native checks, with zero maximum numerical discrepancy.
- Desktop/touch UI:181/186 paired, 66 field and 14 activation-review checks per
  layout. The JP UI test actually starts a race and records forced Sympathy.
- Fresh-process persistence, backup recovery, native update/cache suites and
  course/animation checks pass. All tests isolate personal saves.
- The Windows executable passes startup and repeats all 3,032,755 native field
  checks using its embedded resources. Both platform exports pass; Android
  signature, identity, SDKs, native libraries and required resources are checked.
  Physical Android execution remains untested.
- [Twelve native screenshots](../builds/regional-review-v0.7.0/review.html), with
  normal Wit checks enabled. Touch layout is rendered on Windows.

The engine source remains TheCing/uma-tools `5ce95905` (12 October2026), verified
as that repository's current head on1 November2026. The supplemental alpha123
repository has a newer26 October revision; it is not silently merged into this
release. Community snapshot coverage is not a claim that every skill in today's
official JP client has been obtained.

## Primary evidence

- [JP master-data archive](https://github.com/SimpleSandman/UmaMusumeMetaMasterMDB/blob/b5f50b5ddd80206022014bae4335e45ba8166b1e/master/master.mdb).
- [Pinned race-mechanics research](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/docs/Uma%20Musume%20Race%20Mechanics.md).
- [Researcher's mechanics reference with Global annotations](https://github.com/jalbarrang/torena-sim/blob/e8d6c84ed7f0dcfaade953f28496181403d657ad/docs/race-mechanics/chapters/08-position-keeping.md).
- [Original lateral movement investigation](https://threadreaderapp.com/thread/1401489761466945536.html).
- [Original passing-lane investigation](https://threadreaderapp.com/thread/1408254815092674568.html).
- [Original blocking investigation](https://threadreaderapp.com/thread/1399300679122886657.html).
- [Independent extracted all-stat effect](https://xn--gck1f423k.xn--1bvt37a.tools/skills/203781).
- [Independent extracted Connection effect](https://xn--gck1f423k.xn--1bvt37a.tools/skills/201632).
- [Official Global balance notice](https://umamusume.com/news/100082/), direct retrieval unavailable during this review.
