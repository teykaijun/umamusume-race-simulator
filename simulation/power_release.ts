// Numeric rules from kachi-dev/uma-race-simulator, revision 83b3ae13.
// The Global replay reference uses single-precision timers. Rounding matters
// at whole-second charge boundaries and when the recovery cooldown expires.
const f32 = Math.fround;
const chargeByStyle = [0, 1, .75, 1, .7, 1];
const durationByDistance = [0, .45, 1, .875, .8];
const accelByStyle = [
  [], [0, 1, 1, 1, 1], [0, .7, .8, .9, .9],
  [0, .75, .7, .875, 1], [0, .7, .75, .86, .9], [0, 1, 1, 1, 1]
];

export function qualifyingPower(raw: number, mood: number, gateBonus: number) {
  const excess = Math.max(0, raw - 1200) / 2;
  const coefficient = f32((10000 + mood * 200) * f32(.0001));
  const base = Math.min(2000, Math.max(1, f32((raw - excess) * coefficient)));
  return f32(f32(base + excess) + gateBonus);
}

export class PowerReserve {
  bank = 0;
  private bankTime = 0;
  private cooldown = 0;
  private outputFactor = 1;
  private rushed = false;
  private struggling = false;
  private spent = false;
  private remaining = 0;
  acceleration = 0;
  release?: {time: number, position: number, stored: number, duration: number, acceleration: number};
  private cutoff: number;

  constructor(private power: number, private style: number, private distance: number, private distanceType: number) {
    this.cutoff = 10 * Math.floor(distance / 24);
  }

  tick(step: number, time: number, position: number, paceMode: number, rushed: boolean, struggle: boolean, spurt: boolean) {
    const dt = f32(step);
    if (!this.spent) {
      if (struggle && !this.struggling) {
        this.bank = f32(this.bank * f32(.95));
        this.outputFactor = f32(this.outputFactor * f32(.98));
      }
      this.struggling = struggle;
      if (spurt) {
        this.spent = true;
        const duration = f32(f32(f32(this.bank * f32(Math.sqrt(this.distance))) *
          f32(durationByDistance[this.distanceType])) / 1450);
        if (duration >= f32(.2)) {
          const base = f32(f32(Math.sqrt(f32((this.power - 1200) * 130))) * f32(.001));
          this.acceleration = f32(f32(base * f32(accelByStyle[this.style][this.distanceType])) * this.outputFactor);
          this.remaining = f32(duration + dt);
          this.release = {time, position, stored: this.bank, duration, acceleration: this.acceleration};
        }
      } else {
        if (rushed && !this.rushed) {
          this.bank = f32(this.bank * f32(.8));
          this.outputFactor = f32(this.outputFactor * f32(.8));
        }
        this.rushed = rushed;
        // PositionKeepState.None = 0, PaceDown = 2 in the pinned solver.
        if (rushed || struggle || (paceMode !== 0 && paceMode !== 2)) {
          this.bankTime = 0;
          this.cooldown = 1.5;
        } else {
          if (this.cooldown > 0) this.cooldown = f32(this.cooldown - dt);
          if (this.cooldown > 0 || position >= this.cutoff) return false;
          this.bankTime = f32(this.bankTime + dt);
          if (this.bankTime >= 1) {
            this.bankTime = f32(this.bankTime - 1);
            const gain = f32(f32(paceMode === 2 ? 6.7 : 4.2) * f32(chargeByStyle[this.style]));
            this.bank = f32(this.bank + gain);
          }
        }
      }
    }
    if (this.remaining > 0) {
      this.remaining = f32(this.remaining - dt);
      if (this.remaining <= 0) this.acceleration = 0;
    }
    return this.release?.time === time;
  }
}
