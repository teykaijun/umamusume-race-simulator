/** Field-only trigger compilation: branch-local regions, persistent preconditions,
 * and every data alternative. Never mutates the pinned parser or skill tables.
 * Runtime condition meanings: pinned mechanics research doc and the original
 * GameTora condition viewer, https://gametora.com/umamusume/skill-condition-viewer.
 */
import {Conditions,immediate} from '../third_party/umalator/uma-skill-tools/ActivationConditions';
import {getParser} from '../third_party/umalator/uma-skill-tools/ConditionParser';
import {ImmediatePolicy,RandomPolicy,StraightRandomPolicy,AllCornerRandomPolicy} from '../third_party/umalator/uma-skill-tools/ActivationSamplePolicy';
import {CourseHelpers} from '../third_party/umalator/uma-skill-tools/CourseData';
import {Region,RegionList} from '../third_party/umalator/uma-skill-tools/Region';
import {levelScalingCoef} from '../third_party/umalator/uma-skill-tools/RaceSolverBuilder';
import {Perspective} from '../third_party/umalator/uma-skill-tools/RaceSolver';
import {activatedParamSkills} from './field_scaling';
import {FIELD_LIVE_CONDITIONS} from './field_support.mjs';

const comparators:any={filterEq:(a:number,b:number)=>a===b,filterNeq:(a:number,b:number)=>a!==b,
  filterLt:(a:number,b:number)=>a<b,filterLte:(a:number,b:number)=>a<=b,
  filterGt:(a:number,b:number)=>a>b,filterGte:(a:number,b:number)=>a>=b};
export function liveCondition(get:(state:any,argument:number)=>number,argument=(v:number)=>v) {
  return immediate(Object.fromEntries(Object.entries(comparators).map(([name,op]:[string,any])=>
    [name,(regions:any,value:number)=>[regions,(state:any)=>op(get(state,value),argument(value))]])));
}
const frontStyle=(v:number)=>v===5?1:v;
export function createFieldParser(context:any,numUmas:number,source:any={},gateFrame=(gate:number)=>gate) {
  const c=context,other=()=>c.field.filter((s:any)=>s.id!==c.self.id);
  const enemy=(s:any)=>!(source.team_id>0&&s.teamId>0&&s.teamId===source.team_id);
  const mapping:any={
    // Field state already has the actual time and the phase at skill-check time.
    // The reference's estimated minimum-distance/time gate and phase-ID fudge
    // are only necessary in its single-runner approximation.
    accumulatetime:liveCondition(s=>s.accumulatetime.t),
    // Global capture hp-percent-truncation-boundary: 100281 fires during the
    // 70.x% interval. The skill compares integer HP percent in both regions.
    hp_per:liveCondition(s=>Math.trunc(100*s.hp.hpRatioRemaining())),
    is_abroad:liveCondition(s=>Number(s.course.raceTrackId>=10200)),
    activate_count_param_skill:liveCondition(s=>activatedParamSkills(s)),
    is_popularity_top_character_activate_advantage_skill:liveCondition((_s,v)=>c.field.some((r:any)=>r.popularity===1&&r.advantageousEffects?.length&&(v===-1||r.advantageousEffects.includes(v)))?v:0),
    fan_count:liveCondition(()=>source.fan_count??0),
    is_goodstart:liveCondition(s=>Number(s.startDelay<=.05)),
    succession_skill_count:liveCondition(()=>(source.skills||[]).filter((id:string)=>id.startsWith('9')&&id.length===6).length),
    is_used_skill_id_with_detail_one:liveCondition((_s,value)=>c.alternativeHistory?.[String(value)]?.has(0)?value:-1),
    phase:liveCondition(s=>c.skillPhase??s.phase),
    remain_distance:liveCondition(s=>s.course.distance-Math.floor(s.pos)),
    order:liveCondition(()=>c.self.rank),order_rate:liveCondition(()=>c.self.rank,v=>Math.round(numUmas*v/100)),
    blocked_front:liveCondition(()=>c.front?1:0),blocked_front_continuetime:liveCondition(()=>c.frontTime||0),
    blocked_side_continuetime:liveCondition(()=>c.sideTime||0),blocked_all_continuetime:liveCondition(()=>c.allTime||0),
    change_order_onetime:liveCondition(()=>c.orderChange||0),
    change_order_up_end_after:liveCondition(()=>c.latePasses||0),
    change_order_up_middle:liveCondition(()=>c.midPasses||0),
    change_order_up_finalcorner_after:liveCondition(()=>c.finalCornerPasses||0),
    bashin_diff_behind:liveCondition(()=>c.behind?Math.max(0,c.self.pos-c.behind.pos)/2.5:Infinity),
    bashin_diff_infront:liveCondition(()=>c.ahead?Math.max(0,c.ahead.pos-c.self.pos)/2.5:Infinity),
    distance_diff_top:liveCondition(()=>Math.floor(c.distanceToLeader||0)),
    distance_diff_top_float:liveCondition(()=>10*(c.distanceToLeader||0)),
    distance_diff_rate:liveCondition(()=>c.fieldSpread>0?100*(c.distanceToLeader||0)/c.fieldSpread:0),
    near_count:liveCondition(()=>other().filter((s:any)=>Math.abs(s.pos-c.self.pos)<3&&Math.abs(s.lane-c.self.lane)<3/18).length),
    infront_near_lane_time:liveCondition(()=>c.frontNearTime||0),
    behind_near_lane_time:liveCondition(()=>c.behindNearTime||0),
    behind_near_lane_time_set1:liveCondition(()=>c.behindWideTime||0),
    is_surrounded:liveCondition(()=>c.surrounded?1:0),
    is_behind_in:liveCondition(()=>c.behind&&c.behind.lane<c.self.lane?1:0),
    is_overtake:liveCondition(()=>(c.targets?.length||c.target)?1:0),
    overtake_target_time:liveCondition(()=>c.targetTime||0),
    overtake_target_no_order_up_time:liveCondition(()=>c.pursuitTime||0),
    is_move_lane:liveCondition(()=>c.moveDirection||0),
    lane_type:liveCondition(()=>c.self.lane<=.2?0:c.self.lane<=.4?1:c.self.lane<=.6?2:3),
    is_temptation:liveCondition(s=>s.isRushed?1:0),
    temptation_count:liveCondition(s=>s.hasBeenRushed||s.isRushed?1:0),
    temptation_count_behind:liveCondition(()=>other().filter((s:any)=>s.isRushed&&s.pos<c.self.pos).length),
    temptation_count_infront:liveCondition(()=>other().filter((s:any)=>s.isRushed&&s.pos>c.self.pos).length),
    temptation_opponent_count_behind:liveCondition(()=>other().filter((s:any)=>enemy(s)&&s.isRushed&&s.pos<c.self.pos).length),
    temptation_opponent_count_infront:liveCondition(()=>other().filter((s:any)=>enemy(s)&&s.isRushed&&s.pos>c.self.pos).length),
    running_style_count_same:liveCondition(()=>other().filter((s:any)=>frontStyle(s.strategy)===frontStyle(c.self.strategy)).length+1),
    running_style_count_same_rate:liveCondition(()=>100*(other().filter((s:any)=>frontStyle(s.strategy)===frontStyle(c.self.strategy)).length+1)/numUmas),
    running_style_equal_popularity_one:liveCondition(()=>c.field.some((s:any)=>s.popularity===1&&frontStyle(s.strategy)===frontStyle(c.self.strategy))?1:0),
    same_skill_horse_count:liveCondition(()=>c.field.filter((s:any)=>s.skillIds?.includes(c.currentSkillId)).length),
    popularity:liveCondition(()=>source.popularity??1),
    post_number:liveCondition(()=>gateFrame(c.self.gate)),
    compete_fight_count:liveCondition(()=>c.competitionCount||0),
    is_other_character_activate_advantage_skill:liveCondition((_s,value)=>other().some((s:any)=>s.advantageousEffects?.includes(value))?value:-1),
    is_activate_any_skill:liveCondition(s=>(s.activateCount||[]).reduce((a:number,b:number)=>a+b,0)>(c.activationCountAtFrameStart||0)?1:0),
    is_activate_heal_skill:liveCondition(s=>(s.activateCountHeal||0)>(c.healCountAtFrameStart||0)?1:0),
    visiblehorse:liveCondition(()=>c.visibleIds?.length||0)
  };
  mapping.is_activate_other_skill_detail=liveCondition(()=>c.alternativeHistory?.[c.currentSkillId]?.size?1:0);
  mapping.is_exist_skill_id=liveCondition((_state,value)=>c.field.some((s:any)=>s.skillIds?.includes(String(value)))?value:-1);
  // Furlongs count 200m intervals back from the finish (last600–400m is3).
  mapping.furlong=liveCondition(s=>Math.ceil(Math.max(0,s.course.distance-s.pos)/200));
  mapping.is_run_at_full_speed=liveCondition(s=>s.jpThrottleStart!=null&&s.hp.hasRemainingHp()?1:0);
  mapping.run_at_full_speed_random=liveCondition(s=>{
    if (s.jpThrottleStart==null || !s.hp.hasRemainingHp()) return 0;
    const positions=s.jpThrottleSkillPositions??=new Map();
    if (!positions.has(c.currentSkillId))
      positions.set(c.currentSkillId,s.jpThrottleStart+s.gorosiRng.random()*(s.course.distance-s.jpThrottleStart));
    return s.pos>=positions.get(c.currentSkillId)?1:0;
  });
  mapping.near_infront_count=liveCondition(()=>other().filter((s:any)=>s.pos>c.self.pos&&s.pos-c.self.pos<3&&Math.abs(s.lane-c.self.lane)<3/18).length);
  mapping.corner=liveCondition(s=>{
    const corners=s.course.corners||[],index=corners.findIndex((corner:any)=>s.pos>=corner.start&&s.pos<corner.start+corner.length);
    return index<0?0:((index-corners.length)%4+8)%4+1;
  });
  mapping.activate_count_all=liveCondition(s=>(s.activateCount||[]).reduce((a:number,b:number)=>a+b,0));
  mapping.activate_count_start=liveCondition(s=>s.activateCount?.[0]||0);
  mapping.activate_count_middle=liveCondition(s=>s.activateCount?.[1]||0);
  mapping.activate_count_end_after=liveCondition(s=>s.activateCount?.[2]||0);
  mapping.activate_count_heal=liveCondition(s=>s.activateCountHeal||0);
  mapping.activate_count_later_half=liveCondition(s=>s.activateCountLaterHalf||0);
  // corner_random refers to the last traversal of the numbered corner. Keep
  // every branch, without the reference's first-corner-only skill-ID shortcut.
  mapping.corner_random={...Conditions.corner_random,filterEq:(regions:any,num:number,course:any)=>{
    const corner=course.corners[course.corners.length+num-5];
    return corner?regions.rmap((r:any)=>r.intersect(new Region(corner.start,corner.start+corner.length))):new RegionList();
  }};
  mapping.phase_corner_random={...Conditions.phase_corner_random,filterEq:(regions:any,phase:any,course:any)=>{
    const bounds=new Region(CourseHelpers.phaseStart(course.distance,phase),CourseHelpers.phaseEnd(course.distance,phase));
    return regions.rmap((r:any)=>course.corners.map((corner:any)=>r.intersect(new Region(corner.start,corner.start+corner.length)).intersect(bounds)));
  }};
  for(const [name,strategy] of [['nige',1],['senko',2],['sashi',3],['oikomi',4]] as const) {
    mapping[`running_style_count_${name}_otherself`]=liveCondition(()=>other().filter((s:any)=>frontStyle(s.strategy)===strategy).length);
    mapping[`running_style_temptation_count_${name}`]=liveCondition(()=>c.field.filter((s:any)=>s.isRushed&&frontStyle(s.strategy)===strategy).length);
    mapping[`running_style_temptation_opponent_count_${name}`]=liveCondition(()=>other().filter((s:any)=>enemy(s)&&s.isRushed&&frontStyle(s.strategy)===strategy).length);
  }
  for(const rate of [20,40,50,70,80]) {
    mapping[`order_rate_in${rate}_continue`]=liveCondition(()=>c.alwaysInside?.[rate]===false?0:1);
    mapping[`order_rate_out${rate}_continue`]=liveCondition(()=>c.alwaysOutside?.[rate]===false?0:1);
  }
  if(FIELD_LIVE_CONDITIONS.some((key:string)=>!mapping[key]))throw new Error('Field condition audit/parser mismatch.');
  return getParser({...Conditions,...mapping});
}

type Branch={regions:any,predicate:(state:any)=>boolean,triggers:any[]};
type Plan={branches:Branch[],triggers:any[]};
// The published all-corner rule retains up to four chronological 10m windows.
// The paired model deliberately keeps only the first; a live field must retain
// later opportunities when another condition fails at an earlier window.
function allCornerWindows(regions:any,rng:any):any[] {
  const candidates=regions.slice().sort((a:any,b:any)=>a.start-b.start),windows:any[]=[];
  while(windows.length<4&&candidates.length) {
    const index=rng.uniform(candidates.length),corner=candidates[index];
    const range=corner.end-corner.start-10;
    const start=corner.start+(range>0?rng.uniform(range):0);
    windows.push(new Region(start,Math.min(start+10,corner.end)));
    if(start+20<=corner.end)candidates.splice(index,1,new Region(start+10,corner.end));
    else candidates.splice(index,1);
    candidates.splice(0,index);
  }
  return windows;
}
function compilePlan(text:string,parser:any,whole:any,course:any,horse:any,race:any,rng:any,randomWindows:Map<string,any[]>):Plan {
  const expression=text||'always==1';
  const branches=expression.split('@').map(part=>{
    let regions=whole;const predicates:any[]=[],windows:any[][]=[];
    for(const term of part.split('&')) {
      const op=parser.parse(parser.tokenize(term));
      const [bounds,predicate]=op.apply(whole,course,horse,race);
      predicates.push(predicate);
      if([RandomPolicy,StraightRandomPolicy,AllCornerRandomPolicy].includes(op.samplePolicy)) {
        // Random positions are drawn before racing from the random condition's
        // own domain, not from intersections with other activation conditions.
        if(!randomWindows.has(term))randomWindows.set(term,!bounds.length?[]:op.samplePolicy===AllCornerRandomPolicy?
          allCornerWindows(bounds,rng):op.samplePolicy.sample(bounds,1,rng));
        windows.push(randomWindows.get(term)!);
      } else regions=regions.rmap((r:any)=>bounds.map((bound:any)=>r.intersect(bound)));
    }
    let triggers=regions;
    for(const selected of windows)triggers=triggers.rmap((r:any)=>selected.map((bound:any)=>r.intersect(bound)));
    return {regions,predicate:(state:any)=>predicates.every(predicate=>predicate(state)),triggers};
  });
  return {branches,triggers:branches.flatMap(branch=>branch.triggers)};
}
const within=(regions:any[],pos:number,previous=pos)=>regions.some(r=>pos>=r.start&&pos<r.end||previous<r.start&&pos>=r.end);
export function planMatches(plan:Plan,state:any,previous=state.pos):boolean {
  // A15Hz step can cross a1m equality window. Treat crossing its entry as a
  // sampled event, rather than silently dropping it because both ends were skipped.
  return plan.branches.some(branch=>within(branch.triggers,state.pos,previous)&&branch.predicate(state));
}

export function compileFieldSkill(args:any) {
  const {id,definition,level,horse,race,course,context,rng,ensureRuntime}=args;
  const parser=createFieldParser(context,race.numUmas,args.source,args.gateFrame);
  const whole=new RegionList();whole.push(new Region(0,course.distance+1));
  const randomWindows=new Map<string,any[]>();
  let normalReady=(_state:any)=>true,normalCanRepeat=false;
  context.alternativeHistory??={};
  const activated:Set<number>=context.alternativeHistory[id]??=new Set<number>();
  const plans=definition.alternatives.map((alternative:any,index:number)=>({
    index,alternative,condition:compilePlan(alternative.condition,parser,whole,course,horse,{...race,skillId:id},rng,randomWindows),
    stage:/\bis_activate_other_skill_detail\b/.test((alternative.precondition||'')+'&'+alternative.condition),
    precondition:alternative.precondition?compilePlan(alternative.precondition,parser,whole,course,horse,{...race,skillId:id},rng,randomWindows):null,
    latched:!alternative.precondition,preconditionMetAt:null as any
  }));
  const effects:any[]=[];
  const select=(selected:any)=>{
    context.currentSkillId=id;context.alternativeIndex=selected.index;
    const expanded=selected.alternative.effects.flatMap((effect:any)=>effect.type===32?[1,2,3,4,5].map(type=>({...effect,type})):effect);
    effects.splice(0,effects.length,...expanded.map((effect:any)=>({
      type:effect.type,target:effect.target,rawModifier:effect.modifier,
      modifier:effect.modifier/10000*levelScalingCoef(effect.type===48?31:effect.type,level),
      baseDuration:Math.max(0,selected.alternative.baseDuration)/10000,
      durationScaling:selected.alternative.durationScaling||1,valueScaling:effect.scaling||1,
      alternativeIndex:selected.index,condition:selected.alternative.condition,
      targetValue:effect.targetValue,additionalActivate:effect.additionalActivate,
      unflattened:args.region==='jp'||definition.unflattened===true,
      permanent:selected.alternative.baseDuration===-1
    })));
  };
  const capture=(selected:any,state:any,forcedBy:string|null=null)=>{
    context.activationContext={distance:state.pos,rank:context.self.rank,order_change:context.orderChange||0,
      phase:context.skillPhase??state.phase,alternative_index:selected.index,condition:selected.alternative.condition,
      precondition:selected.alternative.precondition||'',precondition_met_at:selected.preconditionMetAt,forced_by:forcedBy};
    const condition=selected.alternative.condition;
    if(!forcedBy)for(const [name,neighbor,seconds,direction] of [
      ['infront_near_lane_time',context.nearAhead,context.frontNearTime,1],
      ['behind_near_lane_time',context.nearBehind,context.behindNearTime,-1],
      ['behind_near_lane_time_set1',context.nearBehind,context.behindWideTime,-1]] as const){
      if(neighbor&&new RegExp('\\b'+name+'\\b').test(condition)){
        context.activationContext.proximity={condition:name,runner_id:neighbor.id,gate:neighbor.gate,seconds,
          gap_m:Math.max(0,(neighbor.pos-context.self.pos)*direction),lateral_m:Math.abs(neighbor.lane-context.self.lane)*11.25};
      }
    }
  };
  const skill={skillId:id,perspective:Perspective.Self,rarity:definition.rarity>=3&&definition.rarity<=5?3:definition.rarity,
    regions:whole,samplePolicy:ImmediatePolicy,effects,
    extraCondition:(state:any)=>{
      ensureRuntime(state);context.currentSkillId=id;
      for(const plan of plans)if(!plan.latched&&planMatches(plan.precondition,state,context.previousPosition??state.pos)) {
        plan.latched=true;plan.preconditionMetAt={time:state.accumulatetime.t,distance:state.pos,rank:context.self.rank,phase:context.skillPhase??state.phase};
      }
      const selected=plans.find((plan:any)=>(plan.stage?!activated.has(plan.index)&&activated.size>0:normalReady(state))&&
        plan.latched&&planMatches(plan.condition,state,context.previousPosition??state.pos));
      if(!selected)return false;
      select(selected);
      capture(selected,state);
      return true;
    }};
  select(plans[0]); // Supplies race-start stat greens to the builder's Asitame hook.
  // Exposed only to the field runtime (including forced random-gold activation).
  return {skill,plans,effects,definition,id,level,
    hasPendingStage:()=>plans.some((p:any)=>p.stage&&!activated.has(p.index)),
    canRepeat:()=>normalCanRepeat,
    cooldownReady:(state:any)=>normalReady(state),
    markActivated:(state:any,cooldown:number,readyAfterEffect?:(state:any)=>boolean)=>{
      activated.add(context.alternativeIndex);
      if(!plans[context.alternativeIndex].stage) {
        const readyAt=cooldown>0?state.accumulatetime.t+cooldown:Infinity;
        normalCanRepeat=Number.isFinite(readyAt);
        normalReady=readyAfterEffect??(s=>s.accumulatetime.t+1e-10>=readyAt);
      }
    },force:(state:any,forcedBy:string|null=null)=>{
    ensureRuntime(state);
    // Forced activation bypasses dynamic triggers. Match the reference builder's
    // first statically viable alternative, falling back to its first data record.
    const selected=plans.find((p:any)=>p.condition.branches.some((b:any)=>b.regions.length))||plans[0];
    select(selected);capture(selected,state,forcedBy);return skill;
  }};
}
