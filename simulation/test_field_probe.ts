import {Map as ImmMap} from 'immutable';
import {HorseState,SkillSet} from '../third_party/umalator/components/HorseDefTypes';
import {CourseHelpers} from '../third_party/umalator/uma-skill-tools/CourseData';
import {Region,RegionList} from '../third_party/umalator/uma-skill-tools/Region';
import {fieldMechanics,runFieldRace} from './field_race';
import {compileFieldSkill} from './field_triggers';
import {buildBaseStats} from '../third_party/umalator/uma-skill-tools/RaceSolverBuilder';
import {Rule30CARng} from '../third_party/umalator/uma-skill-tools/Random';
import skillData from '../third_party/umalator/uma-skill-tools/data/skill_data.json';
declare const BRIDGE_REGION:string;
export * from './field_race';
export * from './course_traffic';
export * from './bridge';
export function compiledSequence(definition:any,frames:any[],options:any={}) {
  const context:any={self:{id:0,rank:1,gate:1,lane:.1,strategy:2},field:[],...options.context};context.field=[context.self,...(options.peers||[])];
  const course=options.course||CourseHelpers.getCourse(10606),horse=buildBaseStats({speed:1200,stamina:1200,power:1200,guts:600,wisdom:1000,
    strategy:'Senkou',distanceAptitude:'A',surfaceAptitude:'A',strategyAptitude:'A',mood:0},0);
  const compiled=compileFieldSkill({id:options.id||'299999',definition:typeof definition==='string'?(skillData as any)[definition]:definition,
    level:1,horse,course,race:{numUmas:9,groundCondition:1,weather:1,season:1,time:2,grade:100,mood:0,popularity:1},
    context,rng:options.rng||new Rule30CARng(options.seed??1234),source:options.source||{},ensureRuntime:()=>{}});
  const state:any={pos:0,phase:0,course,usedSkills:new Set(),startDelay:.05,activateCount:[0,0,0],activateCountHeal:0,
    accumulatetime:{t:0},hp:{hp:1000,maxHp:2000,hpRatioRemaining:()=>.5},isLastSpurt:false,randomLot:0};
  return frames.map(frame=>{
    context.previousPosition=state.pos;Object.assign(state,frame.state||{});Object.assign(context.self,frame.self||{});Object.assign(context,frame.context||{});
    if(frame.state?.phase===undefined&&frame.context?.skillPhase===undefined)
      state.phase=state.pos<course.distance/6?0:state.pos<course.distance*2/3?1:state.pos<course.distance*5/6?2:3;
    const active=compiled.skill.extraCondition(state);
    if(active&&frame.commit)compiled.markActivated(state,frame.cooldown??Infinity);
    return {active,effects:active?compiled.effects.map((e:any)=>({...e})):[],latched:compiled.plans.map((p:any)=>p.latched),
      plans:compiled.plans.map((p:any)=>({triggers:p.condition.triggers})),activation_context:context.activationContext};
  });
}
export function controlledPace(scenario:any) {
  const solver={positionKeepState:scenario.state??0,pos:scenario.pos??300,startDash:scenario.startDash??false,horse:{strategy:scenario.strategy??2,wisdom:1000},
    posKeepStrategy:scenario.strategy??2,isRushed:scenario.rushed??false,activeTargetSpeedSkills:scenario.buff?[{modifier:.3}]:[],activeCurrentSpeedSkills:[]};
  const self={id:1,gate:2,pos:solver.pos,lane:.2,speed:20,targetSpeed:20,strategy:solver.horse.strategy,effectiveStrategy:solver.horse.strategy,rank:2,finished:false};
  const other={...self,id:0,gate:1,pos:solver.pos+(scenario.gap??1),strategy:scenario.otherStrategy??1,effectiveStrategy:scenario.otherStrategy??1,rank:1};
  const runner:any={id:1,solver,context:{self,field:[other,self]},rng:{random:()=>0},nextPaceCheck:0,paceExitPos:500,paceExitGap:10};
  fieldMechanics.updatePace(runner,{distance:2400},true,10);
  return {state:solver.positionKeepState,nextCheck:runner.nextPaceCheck,exitPos:runner.paceExitPos};
}
export function evaluateLive(condition:string,context:any) {
  const parser=fieldMechanics.makeParser(context,9),regions=new RegionList();regions.push(new Region(0,2400));
  const result=parser.parse(parser.tokenize(condition)).apply(regions,{distance:2400},{},{numUmas:9});
  return result[1]({isRushed:false});
}
export function reverseField(request:any,reverse:boolean) {
  const strategies=['Nige','Senkou','Sasi','Oikomi','Oonige'];
  const horses=request.roster.map((r:any)=>new HorseState({...r,outfitId:r.outfit_id||'',starCount:r.star_count??3,uniqueLv:r.unique_level??1,
    strategy:strategies[r.strategy],distanceAptitude:r.distance_aptitude,surfaceAptitude:r.surface_aptitude,strategyAptitude:r.strategy_aptitude,
    skills:SkillSet(r.skills),forcedSkillPositions:ImmMap()}));
  const options=request.course.race_options||{};
  return runFieldRace(request,{course:CourseHelpers.getCourse(Number(request.course.id)),horses,
    race:{groundCondition:['Good','Yielding','Soft','Heavy'].indexOf(request.condition)+1,weather:1,season:1,time:2,grade:100},
    options:{posKeepMode:options.position_keep==='off'?0:1,skillWisdomCheck:false,rushedKakari:options.rushed!==false,laneMovement:options.lane_movement!==false},
    metadata:{region:BRIDGE_REGION,warnings:[]}},id=>id,reverse);
}
