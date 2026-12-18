/** Test-only access to the actual bundled solver. No production observer or adapter. */
import {run} from './reference_direct';
import {RaceSolver,Perspective} from '../third_party/umalator/uma-skill-tools/RaceSolver';
import {RaceSolverBuilder,buildBaseStats,buildAdjustedStats} from '../third_party/umalator/uma-skill-tools/RaceSolverBuilder';
import {CourseHelpers} from '../third_party/umalator/uma-skill-tools/CourseData';
import {GameHpPolicy} from '../third_party/umalator/uma-skill-tools/HpPolicy';
import {Rule30CARng} from '../third_party/umalator/uma-skill-tools/Random';
import data from '../third_party/umalator/uma-skill-tools/data/skill_data.json';

const horse={speed:1000,stamina:1000,power:1000,guts:600,wisdom:1000,mood:0,
  strategy:'Nige',distanceAptitude:'A',surfaceAptitude:'A',strategyAptitude:'A'};
export function chance(rawWisdom:number,roll:number,originWisdom?:number) {
  return RaceSolver.prototype.checkWisdomForSkill.call({horse:{rawWisdom},wisdomRollRng:{random:()=>roll}},
    {perspective:originWisdom===undefined?Perspective.Self:Perspective.Other,originWisdom});
}
export function skips(id:string,enabled=true) {
  const s=data[id];
  return RaceSolver.prototype.shouldSkipWisdomCheck.call({skillWisdomCheck:enabled},
    {skillId:id,rarity:s?.rarity>=3&&s?.rarity<=5?3:s?.rarity??1,effects:s?.alternatives[0].effects??[{type:21}]});
}
export function stats(overrides:any,courseId:number,ground=1) {
  const base=buildBaseStats({...horse,...overrides},overrides.mood??0);
  const course=CourseHelpers.getCourse(courseId);
  const adjusted=buildAdjustedStats(base,course,ground);
  const hp=new GameHpPolicy(course,ground,new Rule30CARng(1));hp.init(adjusted);
  return {base,adjusted,hp:hp.maxHp,earlyDrain:hp.hpPerSecond({phase:0,positionKeepState:0},20),lateDrain:hp.hpPerSecond({phase:2,positionKeepState:0},20)};
}
export function spurtRecoveryPlan() {
  const builder=new RaceSolverBuilder(1).seed(11).course(10606).horse(horse).ground(1).mode('compare');
  const s:any=builder.build().next().value;
  s.pos=s.course.distance*.7;
  s.phase=2;
  s.hp.hp=1;
  s.updateLastSpurtState();
  const first={spurt:!!s.isLastSpurt,transition:s.lastSpurtTransition};
  s.pos=s.course.distance-59;
  s.updateLastSpurtState();
  const beforeRecovery=!!s.isLastSpurt;
  s.activateSkill({skillId:'test-recovery',perspective:Perspective.Self,rarity:1,
    effects:[{type:9,modifier:1,baseDuration:-1}]});
  return {first,beforeRecovery,afterRecovery:!!s.isLastSpurt};
}
export function openingHp() {
  const s:any=new RaceSolverBuilder(1).seed(11).course(10606).horse(horse).ground(1).mode('compare').build().next().value;
  const dt=Math.fround(.0666);
  s.startDelayAccumulator=.09;
  const initial=s.hp.hp;
  s.step(dt);
  const held={pos:s.pos,speed:s.currentSpeed,hp:s.hp.hp};
  s.step(dt);
  const released={pos:s.pos,speed:s.currentSpeed,loss:initial-s.hp.hp};
  const rate=(overrides:any)=>{
    const hp=s.hp;hp.hp=100;
    hp.tick({phase:0,startDash:true,currentSpeed:4,positionKeepState:0,...overrides},1);
    return 100-hp.hp;
  };
  const costs=[rate({}),rate({positionKeepState:2}),rate({positionKeepState:2,isRushed:true}),
    rate({isDownhillMode:true}),rate({currentSpeed:17})];
  s.hp.hp=.01;
  s.hp.tick({phase:0,currentSpeed:20,positionKeepState:0},1);
  const exhausted=s.hp.hp;
  s.hp.recover(-1);
  const costAtZero=s.hp.hp;
  s.hp.recover(.055);
  return {initial,held,released,costs,exhausted,costAtZero,recoveredFraction:s.hp.hp/s.hp.maxHp};
}
export function lotteryProbe(request:any,roll:number) {
  const original=RaceSolver.prototype.checkWisdomForSkill;
  const observations:any[]=[];
  RaceSolver.prototype.checkWisdomForSkill=function(skill) {
    const accepted=original.call({horse:this.horse,wisdomRollRng:{random:()=>roll}},skill);
    observations.push({id:skill.skillId,perspective:skill.perspective,origin:skill.originWisdom,raw:this.horse.rawWisdom,accepted});
    return accepted;
  };
  try {run(request,1);} finally {RaceSolver.prototype.checkWisdomForSkill=original;}
  return observations;
}
export function duration(courseId:number,id:string) {
  let observed:any;
  const builder=new RaceSolverBuilder(1).seed(11).course(courseId).horse(horse).ground(1).mode('compare')
    .skillWisdomCheck(false).rushedKakari(false).competeFight(false).leadCompetition(false).laneMovement(false)
    .addSkillAtPosition(id,100).onSkillActivate((solver,skillId)=>{
      if(skillId!==id) return;
      const active=solver.activeTargetSpeedSkills.find(s=>s.skillId===id);
      if(active) observed={duration:-active.durationTimer.t,modifier:active.modifier};
    });
  const solver=builder.build().next().value;
  for(let i=0;i<5000&&!observed;i++)solver.step(1/15);
  return observed;
}
export function rushedTimeline(dt:number,rolls:number[]) {
  const checks:number[]=[];
  const state:any={rushedSection:-1,isRushed:true,hasBeenRushed:true,rushedTimer:{t:0},rushedMaxDuration:12,
    endRushedState(){this.isRushed=false;},rushedRng:{random(){checks.push(state.rushedTimer.t);return rolls[checks.length-1]??1;}}};
  for(let frame=0;frame<1000&&state.isRushed;frame++){
    state.rushedTimer.t+=dt;
    RaceSolver.prototype.updateRushedState.call(state,dt);
  }
  return {checks,end:state.rushedTimer.t,active:state.isRushed};
}
