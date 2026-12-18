/** Executed after verification of the vendored module's file hash. */
export function patchAnniversary(file, text, replace) {
  function edit(before, after) { text = replace(text,before,after,file); }
  if (file.endsWith('/RaceSolverBuilder.ts')) {
    edit('rawStamina: horseDesc.stamina * motivCoef,',
      'displayedWit: horseDesc.wisdom * motivCoef, displayedSpeed: horseDesc.speed * motivCoef,\n\t\trawStamina: horseDesc.stamina * motivCoef,');
    edit('rawStamina: baseStats.rawStamina,',
      'displayedWit: baseStats.displayedWit, displayedSpeed: baseStats.displayedSpeed,\n\t\trawStamina: baseStats.rawStamina,');
    edit('horse,\n\t\t\t\tcourse: this._course,', 'horse,\n\t\t\t\tjpThrottleEnabled: this.jpThrottleEnabled, jpContestFactor: this.jpContestFactor,\n\t\t\t\tcourse: this._course,');
    const start=text.indexOf('\twithStaminaSyoubu() {');
    const end=text.indexOf('\n\taddSkill(',start);
    if(start<0||end<0)throw new Error('Re-audit the JP Stamina Contest builder.');
    edit(text.slice(start,end),`	withStaminaSyoubu() {
		this._extraSkillHooks.push((skills, horse, course) => {
			if (course.distance <= 2100) return;
			const regions = new RegionList();
			regions.push(new Region(CourseHelpers.phaseStart(course.distance, 2), course.distance));
			skills.push({skillId:'staminasyoubu', perspective:Perspective.Self, rarity:SkillRarity.White,
				regions, samplePolicy:ImmediatePolicy,
				extraCondition:s => s.horse.rawStamina > 1200 && reachedMaxSpurt(s),
				effects:[{type:SkillType.TargetSpeed,baseDuration:9999,modifier:0}]});
		});
		return this;
	}
`);
    text="import {reachedMaxSpurt} from '../../../simulation/jp_anniversary';\n"+text;
  } else if (file.endsWith('/compare.ts')) {
    edit('compare.horse(uma2_);','compare.horse(uma2_);\n\tstandard.jpThrottleEnabled = compare.jpThrottleEnabled = options.jpThrottleUpper === true;\n\tstandard.jpContestFactor = compare.jpContestFactor = options.jpContestFactor;');
    edit('const s2 = b.next(retry).value as RaceSolver;', 'const s2 = b.next(retry).value as RaceSolver;\n\t\ts1.jpOther = s2; s2.jpOther = s1;');
  } else if (file.endsWith('/RaceSolver.ts')) {
    edit("import { strict as assert } from 'node:assert';",
      "import { strict as assert } from 'node:assert';\nimport {jpSkillModifier,advanceFullThrottle} from '../../../simulation/jp_anniversary';");
    edit('this.horse = Object.assign({}, params.horse);',
      'this.horse = Object.assign({}, params.horse);\n\t\tthis.jpThrottleSpeed = 0;\n\t\tthis.jpThrottleEnabled = params.jpThrottleEnabled === true;\n\t\tthis.jpContestFactor=params.jpContestFactor ?? 1;');
    edit('this.lastSpurtSpeed = lastSpurtSpeed(this.horse, this.course);',
      'this.lastSpurtSpeed = lastSpurtSpeed(this.horse, this.course);\n\t\tthis.jpMaxSpurtSpeed = this.lastSpurtSpeed;');
    edit('let modifier = ef.modifier;',
      `let modifier = ef.jpWitAdjusted ? ef.modifier : jpSkillModifier(ef.modifier, ef.type, s.rarity, s.perspective === Perspective.Other ? this.jpOther : this);
			if (s.skillId === 'staminasyoubu') {
				const distance = this.course.distance;
				const coef = distance <= 2200 ? 0.5 : distance <= 2400 ? 1 : distance <= 2600 ? 1.5 : 1.8;
				modifier = Math.sqrt(this.horse.rawStamina-1200) * .0085 * coef * this.jpContestFactor;
				this.jpContest = {position:this.pos,time:this.accumulatetime.t,target_speed_bonus:modifier,power_factor:this.jpContestFactor};
			}`);
    edit('this.horse.speed = Math.max(this.horse.speed + modifier, 1);',
      'this.horse.speed = Math.max(this.horse.speed + modifier, 1);\n\t\t\t\tthis.horse.displayedSpeed += modifier;');
    edit('this.horse.wisdom = Math.max(this.horse.wisdom + modifier, 1);',
      'this.horse.wisdom = Math.max(this.horse.wisdom + modifier, 1);\n\t\t\t\tthis.horse.displayedWit += modifier;');
    // Expose total speed to distance integration, HP, traffic and replays. The
    // normal acceleration controller must only update its own component.
    edit('this.updateHills();\n\t\tthis.updatePhase();',
      'this.currentSpeed -= this.jpThrottleSpeed;\n\t\tthis.updateHills();\n\t\tthis.updatePhase();');
    edit('this.currentSpeed = newSpeed;',
      'this.currentSpeed = newSpeed;\n\t\tthis.jpThrottleSpeed = advanceFullThrottle(this, dt);\n\t\tthis.currentSpeed += this.jpThrottleSpeed;');
  }
  return text;
}
