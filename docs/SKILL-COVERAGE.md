# Global skill support and saved setups — v0.6.0

**v0.7.0 update:** Both regions now support shared races. All 1,861 bundled JP definitions pass execution checks, with four NPC-only fixtures kept separate. Archived metadata covers 1,813; 48 absent rows and five fixed Career strengths are flagged. The [regional and traffic audit](REGIONAL-TRAFFIC-AUDIT.md) supersedes older regional-scope and timing statements below. Execution coverage does not certify official-game accuracy.


**Corrected by v0.6.1:** the census below establishes execution coverage, not
condition accuracy. A later independent review found and corrected timing,
random-trigger, lottery and cooldown defects. See [the activation and course
audit](ACTIVATION-TRACK-AUDIT.md) for current behavior and explicitly unknown
cooldowns. Save behavior described here remains current.

The shared-field engine now implements the mechanics used by the bundled Global
skill definitions. This replaces the old 382-of-712 field eligibility boundary.
The scope is the pinned community dataset, not every future release or proof of
an exact match to the proprietary game. Availability, matching outfit/stars and
one learned version per skill family are still checked independently.

## What changed

Skills now retain every alternative and persistent precondition. An OR branch is
evaluated only in its own applicable course region. Rank changes, passes, gaps,
nearby runners, continuous blocking, Rushed opponents and target history come from
the shared field. Shooting Star's `change_order_onetime` condition uses an actual
rank change instead of blocking the race at setup.

Opponent effects select recipients from the same frame snapshot. The field
tracks vision changes, allied teams, strategy targets, recovery events, outward
lane effects and random-gold activation. Runaway is prepared before strategy
coefficients and HP are constructed. Restraint changes the single pre-race Rushed
lottery; Frenzied effects control the Rushed end deadline.

Duration and strength can depend on measured gaps, current HP, the longest
mid-race side block, passes while active, activated greens, training wins, fans,
team base stats and the highest displayed stat. The upstream exporter already
applied a maximum 1.2 multiplier to scenario skill records. Field activation
removes that export convention before applying the actual input-dependent tier.

The paired comparison remains the pinned reference model with its existing
corrections. Its numerical behavior is preserved. Skills that require the shared
field are labelled **Shared race only**, and the setup review directs users to
**Start race**. The catalog has separate `field_supported` and
`comparison_supported` fields; a display name never enables an unimplemented
effect. Unfamiliar future conditions/effects from data-only updates remain blocked.
The updater also pins the skill-data generator's Git blob as its 22nd protected
input, so a changed export multiplier cannot silently invalidate normalization.

## Inputs that affect skills

The build editor shows Skill details when relevant. Enter training wins and fan
count from the trained build. Their default is zero, which is a real low-tier
input rather than an assumed maximum. Team 0 means free-for-all; Unity counts
only the owner's base stat. Positive matching team numbers group allies for
Unity and prevent allied debuffs. Popularity defaults to 1 and can be edited for
skills that require it; enter the whole field's ranks for favorite-strategy checks.

Shared-race dueling is an explicit setting. Disabling it prevents skills requiring
dueling from meeting their trigger. Existing saved choices are retained. A skill
being supported does not mean it will activate on a course, strategy, seed or
field that fails its conditions.

## Persistence

Edits save automatically after a short idle interval. Pending numeric text is
committed before changing runner, starting a calculation, backgrounding the app
or closing it. A persistent status indicates saving, saved or failure. The save
includes the roster, inactive reserve runners, selected runner/tab, course,
conditions, seed, assumptions, sample count and skill-specific inputs.

Writes use a verified same-directory temporary file and replacement, with a
previous valid backup. Loading recovers a valid backup if the primary is damaged;
unreadable content is preserved as `.corrupt` before a later successful write.
Unknown skill IDs and unavailable outfits are retained for review. They are not
silently removed by a catalog change. Two-process restart tests use isolated data
folders and never read or overwrite personal setups.

## Research and remaining limits

Primary research reviewed for this change:

- [KuromiAK's mechanics notes in the pinned source](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/docs/Uma%20Musume%20Race%20Mechanics.md): conditions, target selection, vision, value/duration rules and dueling.
- [GameTora's condition viewer](https://gametora.com/umamusume/skill-condition-viewer): signed rank changes, lane direction and target-history meanings.
- [Umamusume School's special skill research](https://umamusumeschool.com/skill_special_conditions/): scenario thresholds and Rushed effects.
- [Rene's Firelight analysis](https://umamusumelabo.com/chara_support/inarione-alternative): the late-corner passing multiplier.
- [Pinned data generator](https://github.com/TheCing/uma-tools/blob/5ce95905fef753a33f7519b5559a86e92f5d56cc/uma-skill-tools/tools/make_skill_data.pl): scenario export normalization.

These sources describe historical/reconstructed behavior. Current Global
pacemaker changes, Pace Up EX, exact collision decisions, lane-dependent curved
distance and official random sequences remain unverified. The track rendering is
illustrative. Definitions that are available while their matching outfits are
still marked unavailable remain subject to that source-data restriction; test
coverage must distinguish them from mechanical execution failures.

## Release validation

All **712 available Global definitions** completed individual nine-runner race
execution checks with **zero failures**. Of these, **706 are normally selectable**.
Four uniques have unavailable matching outfits in the source snapshot, and two
NPC uniques have no selectable outfit. Their mechanics were tested using isolated
in-memory outfit fixtures; production availability was not changed.

| Restricted definition | Source-data restriction |
| --- | --- |
| Raise My Soul's Blade! (100471) | Outfit 104701 unavailable |
| Shine On, Tomakomai! ☆ (100991) | Outfit 109901 unavailable |
| Into High Gear! (110081) | Outfit 100802 unavailable |
| Queen's Lumination (110091) | Outfit 100902 unavailable |
| Ruler of Japan (300131) | NPC unique, no selectable outfit |
| Indomitable (300141) | NPC unique, no selectable outfit |

The finite representative races observed **461 skill activations**. A completed
race verifies compilation and execution, not that every trigger was met. Focused
tests separately exercise effect/scaling thresholds, persistent preconditions,
rank changes and actual state changes. The rendered review race recorded four
real Shooting Star activations.

The five native field fixtures pass **2,425,755 checks with zero numerical
discrepancy**, repeated in the packaged Windows executable. The **221,342 paired
checks** remain unchanged. Fresh-process tests verify autosave/restart, the final
typed value, hidden roster entries, unknown skills, corrupt-save recovery and
visible write failure. Android package integrity was checked; physical Android
execution was not tested.

The machine-readable census is `builds/skill-coverage/execution-v0.6.0.json`;
test logs are in `builds/test-reports`. None of these tests is an official-game
replay comparison.
