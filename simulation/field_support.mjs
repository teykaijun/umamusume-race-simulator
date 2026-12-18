/** Field-mode coverage: live predicates and effect dispatch, independently of paired approximations. */
import {conditionKeys,isAssumedCondition} from './skill_semantics.mjs';

export const FIELD_LIVE_CONDITIONS=Object.freeze([
  'order','order_rate','blocked_front','blocked_front_continuetime','blocked_side_continuetime','blocked_all_continuetime',
  'is_abroad','fan_count','is_goodstart','succession_skill_count','is_used_skill_id_with_detail_one',
  'activate_count_param_skill','is_popularity_top_character_activate_advantage_skill',
  'change_order_onetime','change_order_up_end_after','change_order_up_middle','change_order_up_finalcorner_after',
  'bashin_diff_behind','bashin_diff_infront','distance_diff_top','distance_diff_top_float','distance_diff_rate',
  'near_count','infront_near_lane_time','behind_near_lane_time','behind_near_lane_time_set1','is_surrounded','is_behind_in',
  'is_overtake','overtake_target_time','overtake_target_no_order_up_time','is_move_lane','lane_type',
  'is_temptation','temptation_count','temptation_count_behind','temptation_count_infront',
  'temptation_opponent_count_behind','temptation_opponent_count_infront','running_style_count_same','running_style_count_same_rate',
  'running_style_equal_popularity_one','same_skill_horse_count','popularity','post_number','compete_fight_count',
  'is_other_character_activate_advantage_skill','is_activate_any_skill','is_activate_heal_skill','visiblehorse',
  'is_activate_other_skill_detail','is_exist_skill_id','furlong','near_infront_count','is_run_at_full_speed','run_at_full_speed_random',
  ...['nige','senko','sashi','oikomi'].flatMap(style=>[
    `running_style_count_${style}_otherself`,`running_style_temptation_count_${style}`,`running_style_temptation_opponent_count_${style}`]),
  ...[20,40,50,70,80].flatMap(rate=>[`order_rate_in${rate}_continue`,`order_rate_out${rate}_continue`])
]);
const live=new Set(FIELD_LIVE_CONDITIONS);
const effects=new Set([0,1,2,3,4,5,6,8,9,10,13,14,21,22,27,28,29,31,32,35,37,41,42,48]);
const targets=new Set([1,2,4,7,9,10,11,18,19,20,21,23]);
export function inspectFieldSkillDefinition(skill,knownConditions,region='global') {
  const errors=[],used=new Set();
  if(!skill||!Array.isArray(skill.alternatives)||!skill.alternatives.length)
    return {supported:false,errors:['Missing skill alternatives.'],live_conditions:[]};
  if(skill.wisdomCheck!==0&&skill.wisdomCheck!==1)errors.push('Missing explicit Global activation-lottery flag.');
  for(const alt of skill.alternatives) {
    if(!alt||typeof alt.condition!=='string'||!Array.isArray(alt.effects)||!Number.isInteger(alt.baseDuration)||alt.baseDuration< -1) {
      errors.push('Malformed field skill alternative.');continue;
    }
    for(const key of conditionKeys((alt.precondition||'')+'&'+alt.condition)) {
      if(region!=='jp'&&['is_run_at_full_speed','run_at_full_speed_random'].includes(key))errors.push('Full Throttle requires the Japanese profile.');
      if(live.has(key))used.add(key);
      else if(key==='is_activate_other_skill_detail')errors.push('Repeated stages of one skill need explicit cooldown metadata.');
      else if(isAssumedCondition(key)||knownConditions&&!knownConditions.has(key))errors.push(`Field condition ${key} is not implemented; sampling is disabled.`);
    }
    if(![0,1,2,3,4,5,7,undefined].includes(alt.durationScaling))errors.push(`Field duration rule ${alt.durationScaling} is not implemented.`);
    for(const effect of alt.effects) {
      if(region!=='jp'&&effect.type===48)errors.push('Full-Throttle acceleration requires the Japanese profile.');
      if(!effects.has(effect.type))errors.push(`Field effect ${effect.type} is not implemented.`);
      if(!targets.has(effect.target))errors.push(`Field target ${effect.target} is not implemented.`);
      if(![0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,19,20,22,23,24,25,undefined].includes(effect.scaling)&&
        !(region==='jp'&&[32,34,35,36,37,41,42].includes(effect.scaling)))errors.push(`Field value rule ${effect.scaling} is not implemented.`);
      if(effect.target===7&&!Number.isInteger(effect.targetValue))errors.push('Rank-target effect needs reviewed target metadata.');
      if(!Number.isInteger(effect.modifier))errors.push('Invalid field effect modifier.');
      if(effect.type===6&&(effect.target!==1||alt.baseDuration!==-1||alt.precondition||!['running_style==1','always==1'].includes(alt.condition.replace(/\s/g,''))))
        errors.push('Runaway must be a permanent self effect at the starting gate.');
      if(effect.type===29&&(effect.target!==1||alt.baseDuration!==-1||alt.precondition||alt.condition.replace(/\s/g,'')!=='always==1'))
        errors.push('Rushed probability changes must occur before the starting-gate lottery.');
      if([18,21].includes(effect.target)&&!/running_style_(?:temptation_opponent_count|count)_(?:nige|senko|sashi|oikomi)/.test(alt.condition))
        errors.push('Strategy target needs an explicit strategy predicate.');
    }
  }
  return {supported:errors.length===0,errors:[...new Set(errors)],live_conditions:[...used]};
}
