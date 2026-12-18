# Race mechanics and skill data check, December 2026

Checked 18 December 2026 against current community references for the Global and Japanese versions.

**Bottom line:**
- The Global race constants match current Global behaviour.
- One rounding rule was wrong and is now fixed (the Rushed lottery).
- Global skill data is missing the newest character.
- The skill-data source is no longer maintained.
- The JP mid-race repositioning system is still not modelled.

## Sources

- **Kachi's Global simulator** (MIT), <https://github.com/kachi-dev/uma-race-simulator>, HEAD of 7 December 2026. Its author reports frame-exact agreement with 1,838 recorded Global races. We used its `data/race_paramdefine.json` and its `src/sim/ai/*.rs` files.
- **GameTora Race Mechanics Handbook**, <https://gametora.com/umamusume/race-mechanics>, and its character and skill data.
- **KuromiAK's Race Mechanics document**, <https://docs.google.com/document/d/15VzW9W2tXBBTibBRbZ8IVpW6HaMX8H0RP03kq6Az7Xg>.
- **TheCing and alpha123 uma-tools repositories**, including their commit history.

## Constants that match the current Global game (unchanged)

- **Spot Struggle:**
  - starts at 150 m;
  - entry within 3.75 m and 0.165 lane;
  - stays active within 5 m and 0.416 lane;
  - ends at section 9;
  - duration `√(700·Guts)·0.012·aptitude`;
  - speed `(500·Guts)^0.6·1e-4`;
  - HP multipliers 1.4 / 3.5 / 3.6 / 7.7.
- **Dueling:**
  - within 3 m and 0.25 lane for 2 s, with a speed gap of 0.6 m/s or less;
  - HP 15% to start and 5% to continue;
  - top 50% of the field;
  - speed `(200·G)^0.708`, acceleration `(160·G)^0.59`.
- **Power Release** (`simulation/power_release.ts`): charge, style and distance coefficients, the 1450 divisor, penalties and the 1.5 s cooldown.
- **Position keeping:**
  - Pace Down 0.915, and 0.945 in mid-race with a halved exit band;
  - Pace Up Ex ×2;
  - Speed Up 1.04, Overtake 1.05;
  - Runaway lead targets 17.5 / 27.5 m.
- **Blocking, HP, phase and spurt terms:** blocking limits, HP strategy coefficients, phase speed coefficients and the last-spurt Guts term.
- **Which server has what:**
  - Global has Spot Struggle and Dueling (November 2025) and Power Release (July 2026).
  - Global does not have Stamina Contest, mid-race repositioning or Secure the Lead. The community Global parameter files contain no blocks for them.
  - No source we found describes changes to the race formulas in the December 2026 Global update. We could not open Cygames' Global notices (HTTP 403), so this point is unconfirmed.

## Fixed in this change

**Rushed lottery rounding (both servers, both race modes).**
- **What the game does:** it draws one integer from 0–99 and starts a rush when the percentage chance is greater than that integer (`lot_temptation` in Kachi's `src/sim/ai/temptation.rs`). In effect, a fractional chance is rounded **up**.
  - At 1,200 Wit the chance is 9.74%, which acts as 10%.
  - At 600 Wit it is 13.26%, which acts as 14%.
- **What we did before:** compared the chance with a continuous random number. That slightly understated Rushed.
- **The fix:**
  - The shared-field model (`simulation/field_effects.ts`) uses the integer draw.
  - The paired comparison solver uses it too, through the hash-guarded build patch `rushed-integer-roll-v1` (`simulation/patches/global-fidelity.mjs`).
  - Both still use one RNG draw, so the random sequences of other mechanics are unchanged.
  - None of the stored test races fell on a rounding boundary. The fixtures changed only in the patch list in their metadata.

## Open findings (not changed)

1. **Global skill data is behind the game.**
   - GameTora lists Daiichi Ruby (outfit 108501) as released on Global on 14 December 2026.
   - The bundled Global catalog lacks:
     - the outfit;
     - her inherited unique;
     - *Dignified* (202541) and *Pressure* (202542).
   - Her unique and evolution skills exist in the catalog but are marked unavailable.
   - No community master-data snapshot from after 14 December was available yet, so we did not add data by hand. Refresh the catalog with `simulation/catalog_builder.mjs` once a source has the new master data.
2. **The skill-data source is now an unmaintained archive.**
   - TheCing/uma-tools posted a farewell page on 17 November 2026 and was revived as an unmaintained archive on 24 November.
   - The in-app updater (`scripts/skill_update_service.gd`) only reads that repository.
   - A second validated source should be added: alpha123/uma-tools, or Kachi's master database.
3. **The JP mid-race system is not modelled.**
   - The missing parts are Repositioning (位置取り調整), Secure the Lead (リード確保) and Stamina Keep (持久力温存). They have been in the JP game since August 2023 and run in sections 11–15.
   - Their parameters are documented, but the trigger probabilities are estimates even in the community references. See `JP-ANNIVERSARY-MECHANICS.md`.
4. **Mid-race Pace Down in the paired comparison.**
   - The upstream paired solver always uses 0.915 and the full exit band.
   - The shared-field mode already uses 0.945 and the halved band in mid-race.
   - Porting this to the paired solver needs its own reviewed patch.
5. **JP Stamina Contest random factor.**
   - The game draws the factor from a weighted table with an expected value of about 0.987.
   - The default fixed 1.00 slightly overstates the bonus.
6. **Spot Struggle start condition.**
   - Kachi's code allows a struggle to start if *any* member is still in the first quarter of the race.
   - This repository follows uma.moe's replay measurements, which apply the check per member.
   - The two community sources disagree, so it is left as is.

These are reconstructions from community research. The engine is still not Cygames' own race code.
