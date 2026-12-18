# Power Release in a trained Uma race

Uma Race Studio tracks the power each runner conserves during her own race. Both the shared field and paired comparison use that reserve when her last spurt starts. The Global model follows Kachi's public implementation, whose author reports frame comparisons against 1,838 in-game races. The same model is used on JP. The JP duration and accumulation rules still need independent replay verification. [Global reference implementation](https://github.com/kachi-dev/uma-race-simulator/blob/83b3ae13f54fceecbc69e45347176986e3cf074a/src/sim/physics/conserve_power.rs) · [Reference validation and scope](https://github.com/kachi-dev/uma-race-simulator/tree/83b3ae13f54fceecbc69e45347176986e3cf074a#accuracy)

The threshold is strictly above 1,200. The calculation halves the excess above 1,200, applies mood to the resulting base, then adds the other half and any Power granted or removed by actual gate skills. For example, 1,400 entered Power with Great mood and a successful +40 Power green yields 1,492 qualifying Power. Ground effects on normal acceleration are handled separately. [Reference stat calculation](https://github.com/kachi-dev/uma-race-simulator/blob/83b3ae13f54fceecbc69e45347176986e3cf074a/src/sim/physics/stats.rs)

| Stage | Race behavior |
| --- | --- |
| Store power | Each whole eligible second earns 4.2 units at normal pace or 6.7 in Pace Down, multiplied by the runner's style coefficient. Accumulation stops at ten times the whole-metre length of one twenty-fourth of the course. At 2,000 m the cutoff is 830 m. |
| Interrupt storage | Rushing, Spot Struggle, and other active position-keeping modes clear the partial second and impose a 1.5-second cooldown. Entering Spot Struggle multiplies the existing bank by 0.95 and eventual acceleration by 0.98. Entering a rush multiplies both by 0.8. |
| Release | At spurt entry the duration is stored units × √course metres × distance-type coefficient ÷ 1,450. Durations below 0.2 s produce no release. Acceleration is √((qualifying Power − 1,200) × 130) × 0.001 × style/distance coefficient × activity factor, in m/s². |
| Insufficient stamina | A runner who cannot afford the remaining baseline pace gets no spurt plan. A later recovery can fund a new plan. |

The same 1,400-Power Front Runner can therefore get different durations in two races. During a 2,000 m race, ten uninterrupted seconds of normal pace store 42 units. If that is the entire reserve at spurt entry and she avoided Spot Struggle and rushing, it gives about 1.13 s at 0.161 m/s². [Race parameters](https://github.com/kachi-dev/uma-race-simulator/blob/83b3ae13f54fceecbc69e45347176986e3cf074a/data/race_paramdefine.json) · [Spurt eligibility](https://github.com/kachi-dev/uma-race-simulator/blob/83b3ae13f54fceecbc69e45347176986e3cf074a/src/sim/physics/last_spurt.rs)

## Checks against observed races

To repeat the counts, run `python tools/check-observed-power.py <fixture-directory>` with the public fixture directory from the pinned revision below.

We checked 13 distinct Global multiplayer replay hashes with recorded last-spurt distances, gate skills, and mechanic events. Among 192 runners, 54 exceeded the Power threshold after their actual gate bonuses. All 53 who also began a spurt had a recorded Power Release. The other qualifying runner entered with 1,227 Power and 438 Stamina, finished without a spurt, and had no release. Every runner below or at the threshold finished without a release. [Public replay fixtures at the reviewed revision](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy) · [No-spurt example](https://github.com/daftuyda/GlobalSim/blob/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy/competition-runaway-before-front-group-16.json.gz)

Six releases had a distance sample on the event frame. Each runner was 1.36–1.65 m past her reported spurt start on that sample, consistent with one simulation step of movement. Those observations cover eligibility and onset. These replays do not directly report the bank, boost strength or duration. The strength and duration calculations above use the public Global model. Field traffic, server differences, skill behavior and spurt planning can change how much power an individual simulator runner stores.
