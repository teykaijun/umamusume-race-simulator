/** Shared catalog/runtime coverage of the pinned solver, not an official-game specification. */
export const effectNames = Object.freeze({0:'No direct effect',1:'Speed',2:'Stamina',3:'Power',4:'Guts',5:'Wit',6:'Runaway strategy',8:'Vision',9:'Recovery',10:'Start delay',13:'Rushed duration',14:'Start delay',21:'Current speed',22:'Current speed with natural deceleration',27:'Target speed',28:'Lane movement modifier',29:'Rushed chance',31:'Acceleration',32:'All five stats',35:'Outward lane change',37:'Activate random gold/evolved skills',41:'Force the specified learned skill',42:'Evolved skill duration'});
// This is the paired reference solver's coverage; display names must not enable
// field-only effects in a solver which cannot execute them.
const effects = new Set([0,1,2,3,4,5,9,10,14,21,22,27,28,31,35,37,42]);
const targets = new Set([1,2,4,7,9,10,18,19,20,21,23]);
const durationRules = new Set([1,2,3,5,7]);
const valueRules = new Set([1,8,9]);
const timedEffects = new Set([8,21,22,27,28,31,35,48]);
export const conditionKeys = text => [...String(text).matchAll(/\b([a-zA-Z_]\w*)\s*(?:==|!=|>=|<=|>|<)/g)].map(match=>match[1]);
export const isAssumedCondition = name => /order|blocked|near_|overtake|surrounded|lane_|move_lane|distance_diff|bashin_diff|behind_in|temptation|running_style_count|same_skill_horse|visiblehorse|popularity/.test(name);
const rule = value => value === undefined || value === 0 ? 1 : value;
const unique = values => [...new Set(values)];

export function inspectSkillDefinition(skill, knownConditions, options={}) {
  const errors=[], notes=[], conditions=[], unknownEffects=[], unknownScaling=[], unknownDuration=[], unknownTargets=[];
  if(!skill || !Array.isArray(skill.alternatives) || !skill.alternatives.length)
    return {errors:['Missing skill alternatives.'],notes,conditions,sampledConditions:[],unsupportedConditions:[],unsupportedEffects:[],unsupportedScaling:[],unsupportedDurationScaling:[],unsupportedTargets:[],approximate:false};
  for(const alternative of skill.alternatives) {
    if(!alternative || typeof alternative.condition!=='string' || (alternative.precondition!==undefined&&typeof alternative.precondition!=='string') || !Array.isArray(alternative.effects)) {
      errors.push('Malformed skill alternative.');continue;
    }
    conditions.push(...conditionKeys((alternative.precondition||'')+'&'+alternative.condition));
    if(!Number.isInteger(alternative.baseDuration)||alternative.baseDuration < -1) errors.push('Invalid base duration.');
    const duration=rule(alternative.durationScaling);
    if(!durationRules.has(duration)) unknownDuration.push(duration);
    if([2,5].includes(duration)) notes.push(duration===2?'Duration uses an assumed gap to the leader, not a measured field gap.':'Duration assumes no blocking; actual blocked time is not simulated.');
    for(const effect of alternative.effects) {
      if(!effect||typeof effect!=='object'){errors.push('Malformed skill effect.');continue;}
      if(!effects.has(effect.type)) unknownEffects.push(effect.type);
      if(!Number.isInteger(effect.modifier)) errors.push('Invalid effect modifier.');
      if(effect.additionalActivate) errors.push('The follow-up effect needs live race events in shared-field mode.');
      if(!targets.has(effect.target)) unknownTargets.push(effect.target);
      else if(effect.target!==1&&effect.target!==2) notes.push('Opponent eligibility uses the two-build approximation; live position, vision and field membership are not checked.');
      if(!valueRules.has(rule(effect.scaling))) unknownScaling.push(effect.scaling);
      if([28,35].includes(effect.type)) notes.push('Lane effects use the reference lane model, not physical blocking or exact path length.');
      if(effect.type===35) notes.push('Outward lane change uses a fixed reference destination; its data modifier is not simulated as a distance.');
      if(effect.type===42) notes.push('Duration extension applies to evolved skills in this model; other awakened skills are not covered.');
    }
  }
  const allConditions=unique(conditions), unsupportedConditions=allConditions.filter(name=>!knownConditions.has(name));
  const sampledConditions=allConditions.filter(isAssumedCondition);
  if(unsupportedConditions.length)errors.push(`Unsupported conditions: ${unsupportedConditions.join(', ')}.`);
  const unsupportedEffects=unique(unknownEffects),unsupportedScaling=unique(unknownScaling),unsupportedDurationScaling=unique(unknownDuration),unsupportedTargets=unique(unknownTargets);
  for(const [name,values] of [['effects',unsupportedEffects],['effect scaling',unsupportedScaling],['duration scaling',unsupportedDurationScaling],['targets',unsupportedTargets]])
    if(values.length)errors.push(`Unsupported ${name}: ${values.join(', ')}.`);
  if(options.requireWisdomFlag&&skill.wisdomCheck!==0&&skill.wisdomCheck!==1)errors.push('Missing explicit Global activation-lottery flag.');
  if(sampledConditions.length)notes.push(`Reference engine samples or assumes: ${sampledConditions.join(', ')}.`);
  return {errors:unique(errors),notes:unique(notes),conditions:allConditions,sampledConditions,unsupportedConditions,unsupportedEffects,unsupportedScaling,unsupportedDurationScaling,unsupportedTargets,approximate:notes.length>0};
}

const tidy = value => Number(value.toFixed(4)).toString();
const signed = value => `${value>0?'+':''}${tidy(value)}`;
const targetNames = {2:'all runners',4:'runners in view',7:'runners ahead of a rank threshold',9:'runners ahead',10:'runners behind',11:'allies',18:'runners of the targeted strategy',19:'Rushed runners ahead',20:'Rushed runners behind',21:'Rushed runners of the targeted strategy',22:'a specified Umamusume',23:'runners that used recovery'};
export function describeEffect(effect,options={}) {
  const scaling=rule(effect.scaling);
  const scenarioExport=!options.unflattened&&/^2100[1-8][12]$/.test(String(options.skillId||''))&&scaling>=3&&![8,9].includes(scaling)?1.2:1;
  const value=effect.modifier/10000/scenarioExport;
  let text;
  if([8,9].includes(scaling)&&effect.type===9) {
    const magnitude=Math.abs(value)*100;
    text=`${value<0?'HP cost':'Recovery'} ${tidy(magnitude*0)}% / ${tidy(magnitude*.02)}% / ${tidy(magnitude*.04)}% maximum HP (reference chances 60% / 30% / 10%)`;
  } else if(effect.type===0)text='No direct effect';
  else if(effect.type===6)text='Use Runaway when running as a Front Runner';
  else if(effect.type===8)text=`Vision ${signed(value)} m`;
  else if(effect.type===9)text=`${value<0?'HP cost':'Recovery'} ${tidy(Math.abs(value)*100)}% maximum HP`;
  else if(effect.type===10)text=`Start delay ×${tidy(value)}`;
  else if(effect.type===13)text=`Keep a Rushed target Rushed for ${tidy(value)} s from activation`;
  else if(effect.type===14)text=`Set start delay to ${tidy(value)} s`;
  else if(effect.type===29)text=`Rushed chance ${signed(value)} percentage points`;
  else if(effect.type===35)text='Move to an outside lane (approximate destination)';
  else if(effect.type===37)text=`Activate up to ${tidy(value)} random gold/evolved skill${value===1?'':'s'}`;
  else if(effect.type===32)text=`All five stats ${signed(value)}`;
  else if(effect.type===41)text='Activate the specified learned skill for its owners, bypassing its normal trigger';
  else if(effect.type===42)text=`Evolved skill duration ×${tidy(value)}`;
  else if([21,22,27].includes(effect.type))text=`${effectNames[effect.type]} ${signed(value)} m/s`;
  else if(effect.type===31)text=`Acceleration ${signed(value)} m/s²`;
  else if(effect.type===28)text=`Lane movement modifier ${signed(value)} (reference lane units)`;
  else if(effect.type===48)text=`Full-Throttle acceleration ${signed(value/10)} m/s² (JP upper estimate)`;
  else text=`${effectNames[effect.type]||`Effect ${effect.type}`} ${signed(value)}`;
  const scalingNames={2:'learned skill count',3:'team Speed',4:'team Stamina',5:'team Power',6:'team Guts',7:'team Wit',
    10:'training wins',11:'runners passed on late-race corners',12:'fan count',13:'highest displayed stat',14:'green skills activated'};
  if(scalingNames[scaling])text+=` × multiplier from ${scalingNames[scaling]}`;
  else if(scaling!==1&&!(effect.type===9&&[8,9].includes(scaling)))text+=` (value scaling rule ${scaling})`;
  if(effect.target!==1)text+=` — ${targetNames[effect.target]||`target ${effect.target}`}`;
  if(effect.additionalActivate)text+=` (applied on ${effect.additionalActivate===1?'each pass':'another skill activation'} while active, up to ${effect.additionalActivate===3?2:3} times)`;
  return text;
}

export function describeAlternative(alternative,options={}) {
  const hasTimed=alternative.baseDuration>0&&alternative.effects.some(effect=>timedEffects.has(effect.type));
  let text=alternative.effects.map(effect=>describeEffect(effect,options)).join('; ')||'No direct effect';
  if(hasTimed) {
    text+=`. Base duration ${tidy(Math.max(0,alternative.baseDuration)/10000)} s × course distance in km`;
    const duration=rule(alternative.durationScaling);
    if([3,7].includes(duration))text+=' × remaining-HP multiplier at activation';
    else if(duration===2)text+=options.field?' × measured leader-gap multiplier':' × assumed leader-gap multiplier';
    else if(duration===4)text+='; each pass while active adds 1 base second (maximum 3 extensions)';
    else if(duration===5)text+=options.field?' × longest mid-race side-blocking multiplier':' × assumed blocking multiplier';
    else if(duration!==1)text+=` × unsupported duration rule ${duration}`;
  } else if(!alternative.effects.some(effect=>effect.type===13))text+='. Instantaneous or race-start effect';
  return text+'.';
}
