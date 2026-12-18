/** Reviewed build-time corrections. Vendored source files remain byte-identical. */
import {createHash} from 'node:crypto';
import {patchAnniversary} from './jp-anniversary.mjs';

const sourceHashes = {
  'uma-skill-tools/ConditionParser.ts': '5f600e0ba73024e49a7a7fb7576c7a5f4d01564dd3919d1d9f8fd35477a94f33',
  'uma-skill-tools/HpPolicy.ts': '3cdc35776ad98ea6a32af50d895bb4158e61812511c5d9158ca1945cbf19a32c',
  'umalator/compare.ts': '42226a7064702148988558fa0e7c30f4f3e8f79edcc3abd732ff9cdd5d5899ee',
  'uma-skill-tools/RaceSolverBuilder.ts': '7b1a92febb9c277b0d0ab9095e290f4d3dac5dfc848e60879c259aaf8b06cebc',
  // Canonical Git blob bytes (LF); the previous checkout hash used CRLF only.
  'uma-skill-tools/RaceSolver.ts': '64a6eef6f41f5754ff7afe9e6be26b33c4e3d8beed8c6466ab5e1c9904a9094e'
};
export function patchIds(region) {
  return ['opponent-base-wisdom-v1', 'rushed-interval-timestep-v1', 'rushed-integer-roll-v1', 'tokyo-dirt-corner90-v1', 'spurt-mechanics-v1', 'conserved-power-v1', ...(region === 'global' ? ['global-activation-flags-v1','global-movement-hp-v1'] : ['jp-stamina-contest-distance-v1','jp-november-december-skills-v1','jp-anniversary-wit-and-spurt-v1'])];
}
function replaceExactlyOnce(text, before, after, file) {
  if (text.split(before).length !== 2) throw new Error(`Reviewed patch no longer matches ${file}. Re-audit before building.`);
  return text.replace(before, after);
}
export function applyReviewedPatches(file, bytes, region) {
  if (!(file in sourceHashes)) return undefined;
  const actual = createHash('sha256').update(bytes).digest('hex');
  if (actual !== sourceHashes[file]) throw new Error(`Unreviewed source hash for ${file}. Refusing to apply mechanics patches.`);
  let text = bytes.toString('utf8').replaceAll('\r\n', '\n');
  if (region === 'jp') text = patchAnniversary(file, text, replaceExactlyOnce);
  if(file.endsWith('ConditionParser.ts')){
    if(region!=='jp')return text;
    // December uses the signed sentinel -1 to request any advantageous
    // activation from the favorite. Leave a lone minus sign invalid.
    text=replaceExactlyOnce(text,"\t\t\tif ('0'.charCodeAt(0) <= c && c <= '9'.charCodeAt(0)) {",
      "\t\t\tconst negative = s[i] === '-' && s.charCodeAt(i+1) >= 48 && s.charCodeAt(i+1) <= 57;\n\t\t\tif (negative) c = s.charCodeAt(++i);\n\t\t\tif ('0'.charCodeAt(0) <= c && c <= '9'.charCodeAt(0)) {",file);
    return replaceExactlyOnce(text,'yield new IntValue<ConditionT,OperatorT>(n);','yield new IntValue<ConditionT,OperatorT>(negative ? -n : n);',file);
  }
  if (file.endsWith('HpPolicy.ts')) {
    if(region==='global'){
      // Global practice captures show a constant start-dash drain, including
      // a full charge on the first partly released tick. Normal drain resumes
      // on the tick after the dash ends. HP costs and recovery share a zero floor.
      text=replaceExactlyOnce(text,'this.hp -= this.hpPerSecond(state, state.currentSpeed) * dt;',
        `const rate = state.startDash
          ? 20 * this.getStatusModifier(state) * this.groundModifier
          : this.hpPerSecond(state, state.currentSpeed);
        this.hp = Math.max(0, this.hp - rate * dt);`,file);
      text=replaceExactlyOnce(text,'Math.min(this.maxHp, this.hp + this.maxHp * modifier)',
        'Math.max(0, Math.min(this.maxHp, this.hp + this.maxHp * modifier))',file);
      // Simultaneous pace-down and rushing/competition use the higher-priority
      // state rate. Downhill and ground still apply to that selected rate.
      text=replaceExactlyOnce(text,'if (state.positionKeepState === PositionKeepState.PaceDown)',
        'if (!state.isRushed && !state.leadCompetition && state.positionKeepState === PositionKeepState.PaceDown)',file);
    }
    text=replaceExactlyOnce(text,'const maxDist = this.distance - CourseHelpers.phaseStart(this.distance, 2);\n\t\tconst s = (maxDist - 60) / maxSpeed;',
      'const remainDistance = Math.max(0, this.distance - 60 - state.pos);\n\t\tconst s = remainDistance / maxSpeed;',file);
    text=replaceExactlyOnce(text,'if (this.hp >= hpNeeded) {',
      'if (this.hp < this.hpPerSecond(lastleg, baseTargetSpeed2) * (remainDistance / baseTargetSpeed2)) return [-2, maxSpeed] as [number, number];\n\t\tif (this.hp >= hpNeeded) {',file);
    return replaceExactlyOnce(text,'const remainDistance = this.distance - 60 - state.pos;','',file);
  } else if (file === 'umalator/compare.ts') {
    text=replaceExactlyOnce(text,'standard.withAsiwotameru();\n\tcompare.withAsiwotameru();','// Power Release is computed by each solver after gate skills.',file);
    for (const index of [1, 2]) text = replaceExactlyOnce(text,
      `const uma${index}Wisdom = uma${index}AdjustedStats.wisdom;`,
      `const uma${index}Wisdom = uma${index}BaseStats.rawWisdom;`, file);
    if (region==='jp') {
      // Close instant stages immediately. Otherwise the timed second stage's
      // deactivation would get paired with the first stage's recovery or green.
      text=replaceExactlyOnce(text,'function getActivator(skillSet) {\n\t\treturn function (s, id, persp) {',
        'function getActivator(skillSet) {\n\t\treturn function (s, id, persp, effects) {',file);
      text=replaceExactlyOnce(text,'skillSet.get(id).push([s.pos, -1, s.accumulatetime.t,',
        'const instant = effects && !effects.some(ef => [21,22,27,28,31,35].includes(ef.type));\n\t\t\t\tskillSet.get(id).push([s.pos, instant ? -2 : -1, s.accumulatetime.t,',file);
    }
  } else if (file.endsWith('RaceSolverBuilder.ts')) {
    text=replaceExactlyOnce(text,'const redo: boolean = yield new RaceSolver({','const redo: boolean = yield new RaceSolver({\n\t\t\t\tenteredPower: this._horse.power,\n\t\t\t\tenteredMood: this._horse.mood,',file);
    if (region==='jp') {
      // A secondary stage may specify activation history in its precondition.
      // The builder uses preconditions for distance bounds only. Prior use is
      // monotonic, so rechecking it on the trigger also enforces course gating.
      text=replaceExactlyOnce(text,'!/is_activate_other_skill_detail|is_used_skill_id/.test(skill.condition)',
        "!/is_activate_other_skill_detail|is_used_skill_id/.test((skill.precondition || '') + '&' + skill.condition)",file);
      text=replaceExactlyOnce(text,'[regions, extraCondition] = op.apply(full, course, horse, extra);',
        `[regions, extraCondition] = op.apply(full, course, horse, extra);
			if (/\\bis_activate_other_skill_detail==1(?:&|$)/.test(skill.precondition || '')) {
				const triggerCondition = extraCondition;
				extraCondition = state => state.usedSkills.has(skillId) && triggerCondition(state);
			}`,file);
      text=replaceExactlyOnce(text,'triggers.push({\n\t\t\t\tskillId: skillId,',
        "triggers.push({\n\t\t\t\tfollowsActivation: /\\bis_activate_other_skill_detail==1\\b/.test((skill.precondition || '') + '&' + skill.condition),\n\t\t\t\tskillId: skillId,",file);
      text=replaceExactlyOnce(text,'originWisdom: this._skills[skillIndices[sdi]]?.originWisdom',
        'followsActivation: sd.followsActivation,\n\t\t\t\toriginWisdom: this._skills[skillIndices[sdi]]?.originWisdom',file);
    }
  } else {
    text="import {qualifyingPower, PowerReserve} from '../../../simulation/power_release';\n"+text;
    text=replaceExactlyOnce(text,'constructor(params: {','constructor(params: {\n\t\tenteredPower?: number,\n\t\tenteredMood?: number,',file);
    text=replaceExactlyOnce(text,'\tstep(dt: number) {',`\treserve?: PowerReserve;
  prepareReserve?: () => void;
  step(dt: number) {
    if (this.prepareReserve) {
      this.prepareReserve();
      this.prepareReserve = undefined;
    }`,file);
    if(region==='global'){
      // A shared-field replay supplies its observed float32 clock. The paired
      // reference continues to advance its own clock with the caller's step.
      text=replaceExactlyOnce(text,'export interface RaceState {','export interface RaceState {\n\treadonly startDash: boolean',file);
      text=replaceExactlyOnce(text,'step(dt: number) {','step(dt: number, fieldTime?: number) {',file);
      text=replaceExactlyOnce(text,'this.timers.forEach(tm => tm.t += dt);',
        'this.timers.forEach(tm => tm.t += dt);\n\t\tif (fieldTime !== undefined) this.accumulatetime.t = fieldTime;',file);
    }
    // Initializing on the first tick includes gate greens received from other
    // entrants after their constructors run. Exclude the surface adjustment.
    text=replaceExactlyOnce(text,'this.initHills();',`if (params.enteredPower !== undefined) {
      this.prepareReserve = () => {
        const gateBonus = this.horse.power - params.horse.power;
        const power = qualifyingPower(params.enteredPower, params.enteredMood || 0, gateBonus);
        if (power > 1200) this.reserve = new PowerReserve(power, this.horse.strategy, this.course.distance, this.course.distanceType);
      };
    }
    this.initHills();`,file);
    text=replaceExactlyOnce(text,'this.accel += this.modifiers.accel.acc + this.modifiers.accel.err;',
      'this.accel += this.modifiers.accel.acc + this.modifiers.accel.err + (this.reserve?.acceleration || 0);',file);
    // -1 is the upstream immediate-spurt plan. -2 is explicitly unaffordable.
    // A later recovery may supply enough HP for another valid plan.
    text=replaceExactlyOnce(text,'if (this.pos >= this.lastSpurtTransition) {',
      'if (this.lastSpurtTransition !== -2 && this.pos >= this.lastSpurtTransition) {',file);
    // These reference pseudo-skills represent race mechanics. Resolve them on
    // the actual spurt tick, outside the learned-skill lottery and counters.
    text=replaceExactlyOnce(text,'\tpendingSkills: PendingSkill[]','\tspurtBonuses: PendingSkill[]\n\tpendingSkills: PendingSkill[]',file);
    text=replaceExactlyOnce(text,'this.pendingSkills = params.skills.slice();',
      "const isSpurtBonus = (s: PendingSkill) => s.skillId === 'asitame' || s.skillId === 'staminasyoubu';\n\t\tthis.spurtBonuses = params.skills.filter(isSpurtBonus);\n\t\tthis.pendingSkills = params.skills.filter(s => !isSpurtBonus(s));",file);
    text=replaceExactlyOnce(text,'this.updateLastSpurtState();\n\t\tthis.updateTargetSpeed();',
      `this.updateLastSpurtState();
		if (this.reserve?.tick(dt, this.accumulatetime.t, this.pos, this.positionKeepState, this.isRushed, this.leadCompetition, this.isLastSpurt)) {
			this.onSkillActivate(this, 'asitame', Perspective.Self);
		}
		if (this.isLastSpurt && this.hp.hasRemainingHp()) {
			for (let i = this.spurtBonuses.length - 1; i >= 0; --i) {
				const bonus = this.spurtBonuses[i];
				if (!bonus.extraCondition(this)) continue;
				this.activateSkill(bonus);
				this.spurtBonuses.splice(i, 1);
			}
		}
		this.updateTargetSpeed();`,file);
    text=replaceExactlyOnce(text,'if (s.perspective == Perspective.Self) {\n\t\t\t++this.activateCount',
      "if (s.skillId === 'asitame' || s.skillId === 'staminasyoubu') {\n\t\t\tthis.onSkillActivate(this, s.skillId, s.perspective);\n\t\t\treturn;\n\t\t}\n\t\tif (s.perspective == Perspective.Self) {\n\t\t\t++this.activateCount",file);
    text = replaceExactlyOnce(text, 'updateRushedState() {', 'updateRushedState(dt: number) {', file);
    // The game's Rushed lottery compares the percentage with one integer draw
    // from 0-99 (kachi-dev/uma-race-simulator temptation.rs), not a real number.
    text = replaceExactlyOnce(text, 'if (this.rushedRng.random() < finalRushedChance) {',
      'if (finalRushedChance * 100 > this.rushedRng.uniform(100)) {', file);
    text = replaceExactlyOnce(text, 'this.updateRushedState();', 'this.updateRushedState(dt);', file);
    text = replaceExactlyOnce(text, 'Math.floor((this.rushedTimer.t - 0.017) / 3)',
      'Math.floor((this.rushedTimer.t - dt) / 3)', file);
    if (region === 'jp') {
      text=replaceExactlyOnce(text,"import { strict as assert } from 'node:assert';",
        "import { strict as assert } from 'node:assert';\nimport activationFlagData from './data/skill_data.json';",file);
      text=replaceExactlyOnce(text,'\n\t\t// Green skills\n',
        '\n\t\tif (skill.followsActivation && this.usedSkills.has(skill.skillId)) return true;\n\t\tconst flag = activationFlagData[skill.skillId]?.wisdomCheck;\n\t\tif (flag === 0 || flag === 1) return flag === 0;\n\n\t\t// Green skills\n',file);
      return replaceExactlyOnce(text,'this.usedSkills.add(s.skillId);\n\t\tthis.onSkillActivate(this, s.skillId, s.perspective);',
        'this.usedSkills.add(s.skillId);\n\t\tthis.onSkillActivate(this, s.skillId, s.perspective, s.effects);',file);
    }
    text = replaceExactlyOnce(text, "import { strict as assert } from 'node:assert';",
      "import { strict as assert } from 'node:assert';\nimport activationFlagData from './data/skill_data.json';", file);
    text = replaceExactlyOnce(text, '\n\t\t// Green skills\n', `
\t\t// Global master-data activation lottery flag, rather than a rarity/effect heuristic.
\t\t// JP and synthetic mechanics retain the pinned behavior until separately reviewed.
\t\tconst flag = activationFlagData[skill.skillId]?.wisdomCheck;
\t\tif (flag === 0) return true;
\t\tif (flag === 1) return false;

\t\t// Green skills
`, file);
  }
  return text;
}
