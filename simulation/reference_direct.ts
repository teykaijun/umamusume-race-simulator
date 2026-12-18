/** Test-only independent invocation: no production bridge, no cleanup hooks. */
import {Map} from 'immutable';
import {HorseState,SkillSet} from '../third_party/umalator/components/HorseDefTypes';
import {runComparison} from '../third_party/umalator/umalator/compare';
import {CourseHelpers} from '../third_party/umalator/uma-skill-tools/CourseData';
import {PosKeepMode} from '../third_party/umalator/uma-skill-tools/RaceSolver';
import {RaceSolverBuilder} from '../third_party/umalator/uma-skill-tools/RaceSolverBuilder';
export function run(request:any,count:number){
 const horses=request.roster.map((r:any)=>new HorseState({speed:r.speed,stamina:r.stamina,power:r.power,guts:r.guts,wisdom:r.wisdom,
  strategy:['Nige','Senkou','Sasi','Oikomi','Oonige'][r.strategy],mood:r.mood,distanceAptitude:r.distance_aptitude,
  surfaceAptitude:r.surface_aptitude,strategyAptitude:r.strategy_aptitude,outfitId:r.outfit_id||'',starCount:r.star_count||3,
  uniqueLv:r.unique_level||1,skills:SkillSet(r.skills),forcedSkillPositions:Map()}));
 const r=request.course.race_options||{};
 return runComparison(count,CourseHelpers.getCourse(Number(request.course.upstream_id)),{
  groundCondition:['Good','Yielding','Soft','Heavy'].indexOf(request.condition)+1,weather:r.weather??1,
  season:r.season??1,time:r.time??2,mood:2,grade:100,popularity:1,skillId:'',numUmas:r.num_umas??9,orderRange:[r.order_min??1,r.order_max??(r.num_umas??9)]
 } as any,horses[0],horses[1],null,{
  seed:request.seed,mode:'compare',posKeepMode:r.position_keep==='off'?PosKeepMode.None:PosKeepMode.Approximate,pacemakerCount:1,
  syncRng:r.sync_rng!==false,skillWisdomCheck:r.skill_wisdom_check!==false,rushedKakari:r.rushed!==false,
  leadCompetition:r.lead_competition===true,competeFight:r.dueling===true,laneMovement:r.lane_movement!==false,
  duelingRates:{runaway:100,frontRunner:100,paceChaser:100,lateSurger:100,endCloser:100}
 });
}

/** Test observer through the builder callback API, independent of production's solver wrapper. */
export function activationTimes(request:any){
 const original=RaceSolverBuilder.prototype.onSkillActivate;
 const times:any[][]=[[],[]];
 let build=0;
 RaceSolverBuilder.prototype.onSkillActivate=function(callback:any){
  const index=build++;
  return original.call(this,(solver:any,id:string,perspective:number)=>{
   if(index<2&&perspective===1&&id!=='asitame'&&id!=='staminasyoubu') times[index].push({id,time:solver.accumulatetime.t,position:solver.pos});
   callback(solver,id,perspective);
  });
 };
 try {run(request,1);} finally {RaceSolverBuilder.prototype.onSkillActivate=original;}
 return times;
}
