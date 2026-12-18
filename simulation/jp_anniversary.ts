/** JP fifth-anniversary race rules. See docs/JP-ANNIVERSARY-MECHANICS.md. */
const witByPhase = [
  [], [.26,.23,.19,.16], [.21,.21,.21,.21], [.19,.18,.23,.24], [.15,.17,.25,.27], [.26,.23,.19,.16]
];

export function jpWitFactor(displayedWit:number, style:number, position:number, distance:number):number {
  const wit = Math.floor(displayedWit + 1e-8);
  const steps = (start:number, end:number, width:number) =>
    Math.floor(Math.max(0, Math.min(wit,end) - start) / width);
  const scale = .02*steps(1201,1401,20) + .06*steps(1401,1601,20)
    + .01*steps(1601,2001,20) + .01*steps(2001,3101,100);
  const phase = position < distance/6 ? 0 : position < 2*distance/3 ? 1 : position < 5*distance/6 ? 2 : 3;
  return 1 + scale * witByPhase[style][phase];
}

export function jpSkillModifier(modifier:number, type:number, rarity:number, owner:any):number {
  if (!owner || modifier <= 0 || (type !== 22 && type !== 27) || ![2,3,6].includes(rarity)) return modifier;
  return modifier * jpWitFactor(owner.horse.displayedWit, owner.horse.strategy, owner.pos, owner.course.distance);
}

/** Since October 2024 JP, a speed debuff cannot itself prevent Stamina
 * Contest at maximum spurt speed. Current-speed effects do not enter the
 * ordinary speed controller. Only adverse target-speed components need undoing. */
export function reachedMaxSpurt(s:any, ignoreUphill=false):boolean {
  const penalties = (s.activeTargetSpeedSkills || []).reduce((sum:number,e:any) => sum + Math.min(0,e.modifier),0);
  const uphillLoss = ignoreUphill && s.hillIdx>=0 && s.slopePer>0 ? s.slopePer/10000*200/s.horse.power : 0;
  return s.fullSpurt && s.currentSpeed - penalties + uphillLoss + 1e-9 >= s.jpMaxSpurtSpeed;
}

/** Additional speed accumulates independently of standard skills. The unknown
 * Speed-dependent ceiling is deliberately omitted only in the upper scenario. */
export function advanceFullThrottle(s:any, dt:number):number {
  if (!s.jpThrottleEnabled || !s.isLastSpurt || !s.hp.hasRemainingHp()) return 0;
  if (s.jpThrottleStart == null) {
    if (Math.floor(s.horse.displayedSpeed + 1e-8) <= 2000 || !reachedMaxSpurt(s,true)) return 0;
    s.jpThrottleStart = s.pos;
    s.jpThrottleStartTime = s.accumulatetime.t;
  }
  const baseAccel = s.baseAccel[s.slopePer > 0 ? 5 : 2];
  // Type 48 increases only this acceleration, for its active duration.
  const time = s.accumulatetime.t;
  s.jpThrottleEffects = (s.jpThrottleEffects || []).filter((effect:any) => time + 1e-9 < effect.end);
  const extra = s.jpThrottleEffects.reduce((sum:number,effect:any) => sum + effect.accel, 0);
  return s.jpThrottleSpeed + dt * Math.max(0, .068*baseAccel / (s.course.distance/1000)**1.5 + extra);
}
