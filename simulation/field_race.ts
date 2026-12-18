/** Shared-field experiment built on the pinned single-runner equations.
 * Historical primary sources, not a claim of current official Global parity:
 * https://threadreaderapp.com/thread/1381189027873710083.html (position keeping)
 * https://threadreaderapp.com/thread/1401489761466945536.html (lane integration)
 * https://threadreaderapp.com/thread/1408254815092674568.html (passing lanes)
 * https://threadreaderapp.com/thread/1399300679122886657.html (lane units/gates)
 * All cross-runner reads use a frozen tick snapshot; no solver prototype changes.
 */
import {RaceSolverBuilder} from '../third_party/umalator/uma-skill-tools/RaceSolverBuilder';
import {RaceSolver,Perspective,PosKeepMode,PositionKeepState} from '../third_party/umalator/uma-skill-tools/RaceSolver';
import {Conditions,immediate} from '../third_party/umalator/uma-skill-tools/ActivationConditions';
import {getParser} from '../third_party/umalator/uma-skill-tools/ConditionParser';
import {Region} from '../third_party/umalator/uma-skill-tools/Region';
import {Rule30CARng} from '../third_party/umalator/uma-skill-tools/Random';
import {uniqueSkillForUma} from '../third_party/umalator/components/HorseDefTypes';
import skillData from '../third_party/umalator/uma-skill-tools/data/skill_data.json';
import {FIELD_LIVE_CONDITIONS,inspectFieldSkillDefinition} from './field_support.mjs';
import {createFieldParser,compileFieldSkill} from './field_triggers';
import {applyFieldScaling} from './field_scaling';
import {spotStruggles, spotDuration, FieldDuels, onDuelStraight} from './field_competitions';
import {fieldCooldown,fieldDefinition,FIELD_COOLDOWN_PROVENANCE,JP_FIELD_PROVENANCE} from './field_cooldowns.mjs';
import {selectFieldTargets,applyFieldSpecialEffect,fieldVision,isFieldVisible,configureFieldRushed,updateFieldRushed,prepareFieldHorse} from './field_effects';
import {jpSkillModifier} from './jp_anniversary';
import {trafficCourse,laneLimit,courseTravel} from './course_traffic';
import stalls from '../data/starting-stalls.json';
declare const BRIDGE_REGION:string;
const region=BRIDGE_REGION;
const definition=(id:string)=>fieldDefinition(id,(skillData as any)[id],region);

// The Global practice recordings use this float32 increment throughout the race.
export const FIELD_STEP=region==='global'?Math.fround(.0666):1/15;
export const HORSE_WIDTH=1/stalls.columns_per_width;
export function fieldPhaseAt(distance:number,length:number):number {return distance<length/6?0:distance<length*2/3?1:distance<length*5/6?2:3;}
/** The original reverse-engineering source rolls each learned skill before racing:
 * https://threadreaderapp.com/thread/1377997077532135429.html .
 * Pin outcomes to IDs so earlier/later trigger order cannot move one skill's roll
 * onto another skill. This RNG is not claimed to match the official sequence.
 */
export function fieldWisdomEligibility(ids:string[],definitions:any,wisdom:number,rng:any,enabled:boolean) {
  const chance=Math.max(100-9000/wisdom,20)*.01,eligible=new Map<string,boolean>();
  for(const id of ids.slice().sort((a,b)=>Number(a)-Number(b)))
    eligible.set(id,!enabled||definitions[id]?.wisdomCheck===0||rng.random()<=chance);
  return eligible;
}
// Current pinned master data supersedes the historical nine-family list:
// Maestro has 500 s, while 37 available Global definitions have 30 s base cooldowns.
export function fieldRepeatCooldown(id:string,definition:any,length:number,alternativeIndex=0):number {
  const base=fieldCooldown(id,definition,alternativeIndex,region);
  return base===null?Infinity:base*length/1000;
}
const METERS_PER_WIDTH=stalls.reference_width_m;
const sideBlockWidth=Math.fround(.1111110970377922);
const frontBlockWidth=Math.fround(.0416666716337204);
const clamp=(v:number,a:number,b:number)=>Math.max(a,Math.min(b,v));
const moveToward=(v:number,target:number,amount:number)=>v<target?Math.min(v+amount,target):Math.max(v-amount,target);
const paceNames=['Normal','Pace up','Pace down','Speed up','Overtake','Pace up EX'];
export type FieldSnapshot=any;
type Context=any;
type Runner=any;

export function fieldSkillSupport(id:string) {return inspectFieldSkillDefinition(definition(id),new Set(Object.keys(Conditions)),BRIDGE_REGION);}
export {inspectFieldSkillDefinition};
export function fieldSeed(seed:number,id:number,gate:number):number {
  let h=(seed^Math.imul(id+1,0x9e3779b1)^Math.imul(gate,0x85ebca6b))>>>0;
  h=Math.imul(h^(h>>>16),0x7feb352d);h=Math.imul(h^(h>>>15),0x846ca68b);
  return (h^(h>>>16))>>>0;
}

export function findNeighbors(self:FieldSnapshot,field:FieldSnapshot[],maxLane:number) {
  let front:FieldSnapshot|null=null,innerBlocker:FieldSnapshot|null=null,inside=false,outside=false,nearest=Infinity;
  let insideSpace=self.lane,outsideSpace=maxLane-self.lane;
  for(const other of field) {
    if(other.id===self.id||other.finished)continue;
    const gap=Math.fround(Math.fround(other.pos)-Math.fround(self.pos));
    const side=Math.fround(Math.fround(other.lane)-Math.fround(self.lane));
    if(gap>0&&gap<2&&gap<nearest&&Math.abs(side)<=Math.fround((1-Math.fround(Math.fround(.6)*gap/2))*frontBlockWidth)){
      front=other;nearest=gap;
    }
    if(Math.abs(gap)<Math.fround(1.05)) {
      if(side<0){insideSpace=Math.min(insideSpace,-side);if(-side<sideBlockWidth){inside=true;innerBlocker=other;}}
      if(side>0){outsideSpace=Math.min(outsideSpace,side);if(side<sideBlockWidth)outside=true;}
    }
  }
  return {front,inside,outside,insideSpace,outsideSpace,innerBlocker};
}

/** 2021 lateral integrator: normalized course widths, per second, not per frame. */
export function integrateLane(lane:number,target:number,currentSpeed:number,power:number,rank:number,
  phase:number,beforeCorner:boolean,maxLane:number,skillModifier:number,dt:number,blocked:boolean) {
  target=clamp(target,0,maxLane);
  if(Math.abs(target-lane)<1e-12)return {lane,speed:0};
  let targetSpeed=.02*(.3+.001*clamp(power,1,2000));
  if(phase<2&&beforeCorner)targetSpeed*=1+.05*lane/maxLane;
  if(phase>=2)targetSpeed*=1+.01*(rank-1);
  const speed=moveToward(currentSpeed,targetSpeed,.03*dt);
  // A side block stops displacement, not lateral acceleration. Resetting this
  // every frame made a trapped runner repeatedly start moving from rest.
  if(blocked)return {lane,speed};
  const actual=clamp(speed+skillModifier,0,.6)*(target<lane?1+lane:1);
  const next=moveToward(lane,target,actual*dt);
  return {lane:next,speed:Math.abs(next-target)<1e-12?0:speed};
}

function makeParser(context:Context,numUmas:number) {
  return createFieldParser(context,numUmas,{},gate=>gateFrame(gate,numUmas));
}
export function gateFrame(gate:number,count:number):number {
  if(count<=8)return gate;
  if(count<=16){const singles=16-count;return gate<=singles?gate:singles+Math.ceil((gate-singles)/2);}
  const doubles=24-count;return gate<=doubles*2?Math.ceil(gate/2):doubles+Math.ceil((gate-doubles*2)/3);
}

const baseStyle=(strategy:number)=>strategy===5?1:strategy;
function startLane(gate:number,track:number,count:number) {
  const rule=stalls.tracks[track]??stalls.default;
  const divider=count>=(rule.minimum_field??1)&&gate>=(rule.first_outer_gate??1)?rule.extra_columns:0;
  return (gate-1+divider)*HORSE_WIDTH;
}

/** Section handover and restoration described in GlobalSim's FIELD-MECHANICS.
 * Keep race-local memory and resolve one pacemaker for the whole frame. */
export class FieldPacemaker {
  section=0;
  count=0;
  incumbent=-1;
  handedOver=false;

  select(field:FieldSnapshot[],distance:number):FieldSnapshot {
    const active=field.filter(s=>!s.finished).sort((a,b)=>a.rank-b.rank);
    if(!active.length)return field[0];
    const leader=active[0],style=Math.min(...active.map(s=>baseStyle(s.strategy)));
    const forward=active.filter(s=>baseStyle(s.strategy)===style),candidate=forward[0];
    const section=1+Math.floor(leader.pos/(distance/24));
    let selected=active.find(s=>s.id===this.incumbent)??candidate;
    if(section>this.section&&section<=10) {
      const initial=this.section===0;
      this.section=section;
      if(!initial&&baseStyle(leader.strategy)>style)this.count++;
      const nearby=active.filter(s=>leader.pos-s.pos<=10);
      if((this.handedOver||style>1)&&leader.pos-candidate.pos>10){
        const nearestStyle=Math.min(...nearby.map(s=>baseStyle(s.strategy)));
        selected=nearby.find(s=>baseStyle(s.strategy)===nearestStyle)!;
        this.handedOver=true;
        this.count=baseStyle(leader.strategy)>style?1:0;
      }else if(this.count>=2&&baseStyle(leader.strategy)>style){
        selected=leader;
        this.handedOver=true;
        this.count=0;
      }else if(!this.handedOver)selected=candidate;
    }else if(this.handedOver){
      const returning=forward.filter(s=>s.rank<selected.rank);
      if(returning.length){
        selected=returning[returning.length-1];
        this.handedOver=false;
        this.count=0;
      }
    }
    this.incumbent=selected.id;
    return selected;
  }
}

function updatePace(r:Runner,course:any,enabled:boolean,time:number) {
  const s=r.solver,c=r.context,old=s.positionKeepState;
  const sectionLength=Math.floor(course.distance/24);
  if(!enabled||(s.startDash&&region!=='global')) {s.positionKeepState=PositionKeepState.None;return;}
  if(old===PositionKeepState.None&&s.pos>=10*sectionLength)return;
  const pacer=c.pacemaker??new FieldPacemaker().select(c.field,course.distance),isPacer=pacer.id===r.id;
  const frontStrategy=baseStyle(s.posKeepStrategy)===1;
  const inverted=c.field.some(other=>!other.finished&&other.rank<c.self.rank&&baseStyle(other.strategy)>baseStyle(s.horse.strategy));
  const ex=frontStrategy?inverted:pacer.rank<c.self.rank&&baseStyle(pacer.strategy)>baseStyle(s.horse.strategy);
  const behind=pacer.pos-c.self.pos;
  const factor=Math.max(1,.0008*(course.distance-1000)+1);
  // Preserve the pinned community model's corrected chaser minimum of3m;
  // the early2021 thread instead printed3*factor. This remains version-sensitive.
  const min=s.posKeepStrategy===2?3:[0,0,3,6.5,7.5][s.posKeepStrategy]*factor;
  const max=([0,0,5,7,8][s.posKeepStrategy]||8)*factor;
  const activeSpeed=s.activeTargetSpeedSkills.some((a:any)=>a.modifier>0)||s.activeCurrentSpeedSkills.some((a:any)=>a.modifier>0);
  const firstFront=c.field.filter(other=>!other.finished&&baseStyle(other.strategy)===1).sort((a,b)=>a.rank-b.rank)[0];
  const below=c.field.find(other=>other.rank===c.self.rank+1);
  const lead=below?c.self.pos-below.pos:0;
  const soloFront=c.field.filter(other=>!other.finished&&other.strategy===1).length===1;
  const threshold=s.posKeepStrategy===5?17.5:soloFront&&baseStyle(s.horse.strategy)===1?12.5:4.5;
  if(old!==PositionKeepState.None) {
    const expired=c.self.pos>=r.paceExitPos;
    const exited=(old===PositionKeepState.SpeedUp&&lead>=threshold)||
      (old===PositionKeepState.Overtake&&c.self.rank===1&&lead>=(s.posKeepStrategy===5?27.5:10))||
      (old===PositionKeepState.PaceUp&&behind<=r.paceExitGap)||
      (old===PositionKeepState.PaceDown&&(isPacer||behind>=r.paceExitGap||activeSpeed))||
      (old===5&&!inverted);
    if(expired||exited){s.positionKeepState=PositionKeepState.None;r.nextPaceCheck=time+3;}
  } else if(time+1e-10>=r.nextPaceCheck) {
    r.nextPaceCheck=time+2;
    const roll=(base:number)=>s.isRushed||r.rng.random()<clamp(base*Math.log10(.1*s.horse.wisdom),0,1);
    if(ex&&!(frontStrategy&&s.isRushed))s.positionKeepState=5;
    else if(frontStrategy) {
      if(c.self.rank===1||firstFront?.id===r.id||s.isRushed){
        if((below||s.isRushed)&&lead<threshold&&roll(.2))s.positionKeepState=PositionKeepState.SpeedUp;
      }else if(roll(.2))s.positionKeepState=PositionKeepState.Overtake;
    } else if(behind>max&&roll(.15))s.positionKeepState=PositionKeepState.PaceUp;
    else if(!isPacer&&behind<min&&!activeSpeed)s.positionKeepState=PositionKeepState.PaceDown;
    if(s.positionKeepState!==PositionKeepState.None) {
      r.paceExitPos=c.self.pos+sectionLength*(s.horse.strategy===5?3:1);
      const exitMax=s.positionKeepState===PositionKeepState.PaceDown&&s.phase===1?(min+max)/2:max;
      if([PositionKeepState.PaceDown,PositionKeepState.PaceUp].includes(s.positionKeepState))
        r.paceExitGap=min+r.rng.random()*(exitMax-min);
      if(s.positionKeepState===PositionKeepState.PaceDown)r.paceDownCoef=s.phase===1?.945:.915;
    }
  }
}

function chooseTargets(c:Context,course:any,contacts?:Map<number,ReturnType<typeof findNeighbors>>):FieldSnapshot[] {
  const self=c.self;
  function catchable(other:FieldSnapshot) {
    if(other.id===self.id||other.finished)return false;
    if(c.front?.id===other.id)return true;
    const gap=other.pos-self.pos,closing=self.speed-other.speed;
    if(gap<1||gap>20||closing<=0||gap/closing>15)return false;
    const blocked=contacts?.get(other.id)??findNeighbors(other,c.field,course.laneMax/10000);
    return self.targetSpeed>(blocked.front?other.speed:other.targetSpeed);
  }
  // Retain an acquired rival while catchable. A new rival must enter the vision cone.
  const targets:FieldSnapshot[]=[];
  const acquired=new Set<number>();
  for(const prior of c.targets||[]) {
    const other=c.field.find((x:FieldSnapshot)=>x.id===prior.id);
    if(other&&catchable(other)){targets.push(other);acquired.add(other.id);}
  }
  const visible=c.visible??c.field.filter((o:FieldSnapshot)=>isFieldVisible(self,o,self.visionMeters??20));
  for(const other of visible)if(!acquired.has(other.id)&&catchable(other)){
    targets.push(other);acquired.add(other.id);
  }
  if(c.front&&!acquired.has(c.front.id))targets.push(c.front);
  return targets;
}
function chooseTarget(c:Context,course:any):FieldSnapshot|null {return chooseTargets(c,course)[0]||null;}

function passingLane(r:Runner,maxLane:number,phase:number):number {
  const c=r.context,self=c.self,lane=self.lane;
  const visible=c.visible??c.field.filter((o:FieldSnapshot)=>isFieldVisible(self,o,self.visionMeters??20));
  const targets=c.targets??(c.target?[c.target]:[]);
  const reachable=(route:number)=>route===lane||(route<lane?!c.inside&&lane-route<=c.insideSpace:!c.outside&&route-lane<=c.outsideSpace);
  const room=(route:number)=>route<lane
    ? lane-route<=c.insideSpace-(c.insideSpace<lane?sideBlockWidth:0)
    : route-lane<=c.outsideSpace-(c.outsideSpace<maxLane-lane?sideBlockWidth:0);
  let best=lane,lowest=Infinity,origin=-Infinity,bestDirection=0;
  function consider(route:number,end:number,start:number,direction:number) {
    if(route<0||route>maxLane||!reachable(route))return;
    if(visible.some((o:FieldSnapshot)=>o.pos>=self.pos&&o.pos<=end&&Math.abs(o.lane-route)<=.04444444924592972))return;
    const cost=Math.abs(route-lane)*(route<lane?(phase===0?100:phase===1?1:1.15):1);
    if(cost<lowest||(cost===lowest&&start>origin&&(route-lane)*direction>0&&(best-lane)*bestDirection>0&&room(route)&&!room(best))){
      best=route;lowest=cost;origin=start;bestDirection=direction;
    }
  }
  let nearest=Infinity;
  for(const target of targets){
    nearest=Math.min(nearest,target.pos);
    for(const dir of [-1,1]){
      let edge=target;
      while(true){
        let next=edge;
        for(const o of c.field){
          const side=dir*(o.lane-edge.lane);
          if(o.id!==self.id&&!o.finished&&o.pos>=edge.pos&&o.pos-edge.pos<=3&&side>0&&side<2*HORSE_WIDTH&&dir*(o.lane-next.lane)>0)next=o;
        }
        if(next===edge)break;
        edge=next;
      }
      consider(edge.lane+dir*.055555559694767,edge.pos+.5,target.pos,dir);
    }
  }
  consider(phase<2&&!c.inside&&lane>HORSE_WIDTH?lane-HORSE_WIDTH:lane,nearest+3,-Infinity,0);
  const fixed=r.solver?.activeChangeLaneSkills?.at(-1)?.modifier??0;
  const outward=r.finalLane>=0?r.finalLane:fixed;
  return best>=lane&&outward>best&&outward<=maxLane&&reachable(outward)?outward:best;
}

function updateLane(r:Runner,course:any,dt:number,time:number,enabled:boolean) {
  const s=r.solver,c=r.context,self=c.self,maxLane=c.maxLane??course.laneMax/10000;
  if(!enabled||s.startDelayAccumulator>0){s.laneChangeSpeed=0;return;}
  const firstCorner=r.trafficProfile?.firstMove??course.corners[0]?.start??0;
  const allowed=s.phase>=2||self.pos<firstCorner-200||self.pos>firstCorner;
  const lastRemaining=s.targetLane-self.lane,canIn=!c.inside&&self.lane>.0001,canOut=!c.outside&&self.lane<maxLane;
  const hasTarget=Boolean(c.target);
  const expired=!hasTarget&&r.holdUntil>=0&&time>=r.holdUntil;
  if(hasTarget)r.holdUntil=time+1.5;
  if(expired)r.holdUntil=-1;
  let target=s.targetLane;
  if(r.trafficProfile?.automatic!==false&&(hasTarget||expired||r.forceLaneSearch||
     Math.abs(lastRemaining)<1/36||!(lastRemaining>0?canOut:canIn))){
    r.forceLaneSearch=false;
    const finalCorner=course.corners[course.corners.length-1];
    if(r.finalLane<0&&finalCorner&&self.pos>=finalCorner.start)
      r.finalLane=clamp(clamp(self.lane/.1,0,1)*.5+r.rng.random()*.1,0,maxLane);
    const fixed=s.activeChangeLaneSkills.at(-1)?.modifier??0;
    target=self.lane;
    if(allowed&&(hasTarget||time<r.holdUntil))target=passingLane(r,maxLane,s.phase);
    else if(fixed)target=moveToward(self.lane,fixed,.05);
    else if(s.hp.hasRemainingHp()){
      if(s.positionKeepState===PositionKeepState.PaceDown)target=.18;
      else if(r.finalLane>=0)target=r.finalLane>self.lane&&canOut?Math.min(self.lane+.05,r.finalLane):self.lane;
      else if(s.phase<2&&canIn)target=self.lane-.05;
      else if(s.phase===1&&c.innerBlocker&&self.lane-c.innerBlocker.lane<sideBlockWidth-1/72)
        target=Math.min(self.lane+.05,c.innerBlocker.lane+sideBlockWidth);
    }
  }
  target=clamp(target,0,maxLane);
  const blocked=target<self.lane?!canIn:target>self.lane?!canOut:false;
  const modifier=s.activeLaneMovementSkills.reduce((sum:number,a:any)=>sum+a.modifier,0);
  const next=integrateLane(self.lane,target,r.laneSpeed,s.horse.power,self.rank,s.phase,
    self.pos<=firstCorner,maxLane,modifier,dt,blocked);
  r.laneSpeed=next.speed;s.currentLane=next.lane;s.targetLane=target;
  // The speed-skill bonus observes real displacement on the preceding tick.
  s.laneChangeSpeed=next.lane!==self.lane?next.speed||Math.abs(next.lane-self.lane)/dt:0;
}

/** JP retains its previous crossing constraint pending equivalent replay evidence. */
function enforceJpCrossingConstraint(runners:Runner[],dt:number) {
  const order=runners.slice().sort((a,b)=>b.context.self.pos-a.context.self.pos||a.gate-b.gate);
  for(let i=0;i<order.length;i++) {
    const r=order[i],s=r.solver,before=r.context.self;
    if(r.finish>=0||s.pos<=before.pos)continue;
    for(let j=0;j<i;j++) {
      const ahead=order[j],prior=ahead.context.self;
      if(ahead.finish>=0||prior.pos<=before.pos)continue;
      if(s.pos<ahead.solver.pos||Math.abs(s.currentLane-ahead.solver.currentLane)>.75*HORSE_WIDTH)continue;
      const prevented=s.pos-Math.max(before.pos,ahead.solver.pos-.001);
      if(prevented<=0)continue;
      const travelled=s.pos-before.pos,oldSpeed=s.currentSpeed;
      s.pos-=prevented;
      r.actualSpeed*=Math.max(0,(travelled-prevented)/travelled);
      s.currentSpeed=Math.min(oldSpeed,r.actualSpeed);
      if (s.jpThrottleSpeed) s.jpThrottleSpeed=Math.min(s.jpThrottleSpeed,s.currentSpeed);
      r.context.front=prior;
      s.hp.hp=Math.min(s.hp.maxHp,s.hp.hp+(s.hp.hpPerSecond(s,oldSpeed)-s.hp.hpPerSecond(s,s.currentSpeed))*dt);
    }
  }
}

function trafficSpeed(state:any,blocker:FieldSnapshot|null,position:number) {
  const minimum=state.startDash?3:Math.min(state.minSpeed,blocker?.minSpeed??state.minSpeed);
  const cap=blocker?Math.max(minimum,blocker.speed*(.988+.012*clamp((blocker.pos-position)/2,0,1))):30;
  state.currentSpeed=clamp(state.currentSpeed,minimum,cap);
  return clamp(state.currentSpeed+state.modifiers.currentSpeed.acc+state.modifiers.currentSpeed.err,minimum,cap);
}

/** The field has at most 18 entries. The captured comparison sort uses stable
 * insertion below 17, and one median-of-three partition for larger fields.
 * Its equal-key exchanges determine which adjacent bodies can be separated. */
function resolveFieldOverlaps(runners:Runner[],maxLane:number) {
  const active=runners.filter(r=>r.finish<0);
  const key=(r:Runner)=>Math.trunc(r.solver.currentLane);
  const cmp=(a:Runner,b:Runner)=>key(a)-key(b);
  if(active.length<=16)active.sort(cmp);
  else{
    const last=active.length-1,middle=Math.floor(last/2);
    const swap=(a:number,b:number)=>{[active[a],active[b]]=[active[b],active[a]];};
    if(cmp(active[0],active[middle])>0)swap(0,middle);
    if(cmp(active[0],active[last])>0)swap(0,last);
    if(cmp(active[middle],active[last])>0)swap(middle,last);
    const pivot=key(active[middle]);
    swap(middle,last-1);
    let left=0,right=last-1;
    while(left<right){
      do{left++;}while(key(active[left])<pivot);
      do{right--;}while(key(active[right])>pivot);
      if(left>=right)break;
      swap(left,right);
    }
    swap(left,last-1);
    active.splice(0,left,...active.slice(0,left).sort(cmp));
    active.splice(left+1,active.length-left-1,...active.slice(left+1).sort(cmp));
  }
  if(active.length)active[0].forceLaneSearch=false;
  for(let i=1;i<active.length;i++){
    const r=active[i],s=r.solver,previous=active[i-1].solver;
    if(Math.abs(s.pos-previous.pos)<.4&&Math.abs(s.currentLane-previous.currentLane)<.4*HORSE_WIDTH){
      s.currentLane=Math.min(r.context?.maxLane??maxLane,previous.currentLane+.4*HORSE_WIDTH);
      r.forceLaneSearch=true;
    }
  }
}

function snapshot(runners:Runner[]):FieldSnapshot[] {
  const states=runners.map(r=>({id:r.id,gate:r.gate,pos:r.solver.pos,lane:r.solver.currentLane,
    speed:r.actualSpeed,targetSpeed:r.solver.targetSpeed+r.solver.activeCurrentSpeedSkills.reduce(
      (sum:number,e:any)=>sum+(e.naturalDeceleration?0:e.modifier),0),
    minSpeed:r.solver.startDash?3:r.solver.minSpeed,strategy:r.solver.horse.strategy,
    effectiveStrategy:r.solver.posKeepStrategy,rank:0,finished:r.finish>=0,
    hpRatio:r.solver.hp.hpRatioRemaining(), finalStraight:onDuelStraight(r.solver.course,r.solver.pos),
    spotStarted:r.solver.leadCompetitionStart!==null, spotActive:r.solver.leadCompetition,
    spotExpires:r.spotExpires??0, duelStarted:r.solver.competeFightStart!==null, duelActive:r.solver.competeFight,
    visionMeters:fieldVision(r,r.solver.accumulatetime.t),isRushed:r.solver.isRushed,
    skillIds:r.source?.skills||[],teamId:r.source?.team_id,team_id:r.source?.team_id,popularity:r.source?.popularity??1,
    recoveredNow:r.advantageousEffects?.includes(9)||false,advantageousEffects:(r.advantageousEffects||[]).slice()}));
  const order=states.slice().sort((a,b)=>{
    const af=runners.find(r=>r.id===a.id)!.finish,bf=runners.find(r=>r.id===b.id)!.finish;
    if(af>=0||bf>=0)return af>=0&&bf>=0?af-bf||a.gate-b.gate:af>=0?-1:1;
    return b.pos-a.pos||a.gate-b.gate;
  });
  order.forEach((s,i)=>s.rank=i+1);
  return states.map(s=>Object.freeze(s));
}
function fireAdditionalEffects(r:Runner,kind:number,count:number,exceptId='') {
  const s=r.solver;
  for(const extra of r.additionalEffects||[]) {
    if(extra.effect.additionalActivate!==kind||extra.id===exceptId||extra.timer.t>=0)continue;
    const max=kind===3?2:3,added=Math.min(count,max-extra.count);
    if(added<=0)continue;
    extra.count+=added;
    const callback=s.onSkillActivate,before=new Set(s.usedSkills);
    s.onSkillActivate=()=>{};
    try {r.originalActivate({skillId:extra.id,perspective:Perspective.Other,rarity:1,effects:[{...extra.effect,
      modifier:extra.effect.modifier*added,baseDuration:-extra.timer.t/(s.course.distance/1000),durationScaling:1,valueScaling:1}]});}
    finally{s.onSkillActivate=callback;s.usedSkills=before;}
  }
}
function refreshContexts(runners:Runner[],states:FieldSnapshot[],course:any,dt:number) {
  const contacts=new Map<number,ReturnType<typeof findNeighbors>>();
  const byId=new Map(states.map(s=>[s.id,s]));
  const byRank=states.slice().sort((a,b)=>a.rank-b.rank);
  for(const r of runners){
    const self=byId.get(r.id)!;
    r.context.maxLane=r.trafficProfile?laneLimit(r.trafficProfile,self.pos):course.laneMax/10000;
    contacts.set(r.id,findNeighbors(self,states,r.context.maxLane));
  }
  for(const r of runners) {
    const c=r.context,previous=c.self,previousField=c.field;
    c.previousPosition=previous.pos;
    c.self=byId.get(r.id)!;c.field=states;
    Object.assign(c,contacts.get(r.id));
    c.visible=states.filter(x=>isFieldVisible(c.self,x,c.self.visionMeters));
    c.targets=chooseTargets(c,course,contacts);c.target=c.targets[0]||null;
    c.frontTime=c.front?(c.frontTime||0)+dt:0;
    c.sideTime=c.inside||c.outside?(c.sideTime||0)+dt:0;
    c.allTime=c.front&&(c.inside||c.outside)?(c.allTime||0)+dt:0;
    c.moving=r.laneSpeed>0;c.moveDirection=c.self.lane<previous.lane?1:c.self.lane>previous.lane?2:0;
    c.rushed=r.solver.isRushed;
    const changed=dt>0?c.self.rank-previous.rank:0;
    // Net rank gain registers one pass against the new adjacent rival. Repassing
    // that same rival inside six seconds still changes rank, but adds no pass event.
    const passed=changed<0?byRank[c.self.rank]:undefined;
    const now=r.solver.accumulatetime.t;
    const gained=passed&&now>=(c.passCooldowns?.get(passed.id)??-Infinity)?1:0;
    if(gained){c.passCooldowns??=new Map();c.passCooldowns.set(passed.id,now+6);}
    c.orderChange=changed;c.orderUpTotal=(c.orderUpTotal||0)+gained;
    c.midPasses=(c.midPasses||0)+(previous.pos>=course.distance/6&&previous.pos<course.distance*2/3?gained:0);
    c.latePasses=(c.latePasses||0)+(previous.pos>=course.distance*2/3?gained:0);
    const corners=course.corners||[],finalCorner=corners[corners.length-1];
    c.finalCornerPasses=(c.finalCornerPasses||0)+(finalCorner&&previous.pos>=finalCorner.start?gained:0);
    c.lateCornerPasses=(c.lateCornerPasses||0)+(previous.pos>=course.distance*2/3&&corners.some((x:any)=>previous.pos>=x.start&&previous.pos<x.start+x.length)?gained:0);
    c.midSideTime=c.self.pos>=course.distance/6&&c.self.pos<course.distance*2/3&&(c.inside||c.outside)?(c.midSideTime||0)+dt:0;
    c.maxMidSideTime=Math.max(c.maxMidSideTime||0,c.midSideTime);
    const peers=states.filter(x=>x.id!==r.id&&!x.finished);
    c.ahead=byRank[c.self.rank-2];
    c.behind=byRank[c.self.rank];
    c.distanceToLeader=Math.max(0,...states.map(x=>x.pos-c.self.pos));
    c.fieldSpread=Math.max(...states.map(x=>x.pos))-Math.min(...states.map(x=>x.pos));
    if(c.self.pos<course.distance*2/3)c.maxEarlyLead=Math.max(c.maxEarlyLead||0,c.self.pos-Math.max(...peers.map(x=>x.pos)));
    // The observer samples after movement but before the new order is published.
    // Resolve the prior order's neighbors at their updated positions for this tick.
    const ownerRank=previous.rank;
    function observedNeighbor(offset:number){
      const adjacent=previousField.find((x:FieldSnapshot)=>x.rank===ownerRank+offset);
      return adjacent&&byId.get(adjacent.id);
    }
    c.nearAhead=observedNeighbor(-1);c.nearBehind=observedNeighbor(1);
    const near=(front:boolean,width:number,length:number)=>{
      const neighbor=front?c.nearAhead:c.nearBehind;
      if(!neighbor)return false;
      const gap=Math.max(0,(neighbor.pos-c.self.pos)*(front?1:-1));
      return gap<=length&&Math.abs(neighbor.lane-c.self.lane)<=width;
    };
    const narrowWidth=Math.fround(.0556);
    if(r.observerDt!==0)for(const [key,yes] of [['frontNearTime',near(true,narrowWidth,2.5)],['behindNearTime',near(false,narrowWidth,2.5)],['behindWideTime',near(false,Math.fround(.15),5)]])
      c[key as string]=!c.previousRankChanged&&yes?(c[key as string]||0)+(r.observerDt??dt):0;
    c.previousRankChanged=Boolean(changed);
    const surroundNear=(dir:number)=>peers.some(x=>(x.pos-c.self.pos)*dir>0&&(x.pos-c.self.pos)*dir<3&&Math.abs(x.lane-c.self.lane)<1.5*HORSE_WIDTH);
    c.surrounded=surroundNear(1)&&surroundNear(-1)&&peers.some(x=>Math.abs(x.pos-c.self.pos)<1.5&&x.lane>c.self.lane&&x.lane-c.self.lane<3*HORSE_WIDTH);
    c.visibleIds=c.visible.map((x:FieldSnapshot)=>x.id);
    c.pursuitTime=c.target&&gained===0?(c.pursuitTime||0)+dt:0;
    c.alwaysInside??={};c.alwaysOutside??={};
    if(r.solver.accumulatetime.t>=5)for(const rate of [20,40,50,70,80]) {
      const threshold=Math.round(states.length*rate/100);
      c.alwaysInside[rate]=(c.alwaysInside[rate]!==false)&&c.self.rank<=threshold;
      c.alwaysOutside[rate]=(c.alwaysOutside[rate]!==false)&&c.self.rank>=threshold;
    }
    c.activationCountAtFrameStart=r.solver.activateCount.reduce((a:number,b:number)=>a+b,0);
    c.healCountAtFrameStart=r.solver.activateCountHeal;
    // Duration rule4 extends only already-active effects when an actual pass occurs.
    if(gained)for(const extension of r.passExtensions||[]) {
      if(extension.timer.t>=0)continue;
      const added=Math.min(gained,3-extension.count),extra=added*course.distance/1000;
      extension.timer.t-=extra;
      extension.count+=added;
      if(extension.activation)extension.activation.end+=extra;
    }
    if(gained)fireAdditionalEffects(r,1,gained);
  }
  for(const r of runners)r.context.targetTime=runners.some(other=>other.context.self.rank>r.context.self.rank&&other.context.targets?.some((target:any)=>target.id===r.id))?(r.context.targetTime||0)+dt:0;
}

export function runFieldRace(request:any,prepared:any,label:(id:string)=>string,reverseUpdates=false) {
  const n=request.roster.length,course=prepared.course,dt=FIELD_STEP;
  const trafficProfile=region==='global'?trafficCourse(String(request.course.upstream_id??request.course.id)):undefined;
  if(n<2||n>18)throw new Error('Field mode needs 2–18 entrants.');
  const canonical=request.roster.map((runner:any,index:number)=>({runner,index})).sort((a:any,b:any)=>a.runner.id-b.runner.id);
  const gates=new Set<number>(),runners:Runner[]=[],events:any[]=[{time:0,runner:'Field',text:'Shared-field race started'}];
  const queued:any[]=[];
  const initialStates=canonical.map(({runner,index}:any,position:number)=>({id:runner.id,gate:runner.gate??position+1,
    pos:0,lane:startLane(runner.gate??position+1,course.raceTrackId,n),speed:3,targetSpeed:0,strategy:runner.strategy+1,
    effectiveStrategy:runner.strategy+1,rank:runner.gate??position+1,finished:false,skillIds:runner.skills,
    teamId:runner.team_id,team_id:runner.team_id,popularity:runner.popularity??1,visionMeters:20,advantageousEffects:[]}));
  function applyRecipient(r:Runner,skill:any) {
    const state=r.solver,normal:any[]=[];
    const time=state.accumulatetime.t;
    for(const effect of skill.effects) {
      const duration=effect.permanent?-1:effect.baseDuration*course.distance/1000;
      if(!applyFieldSpecialEffect(r,{...effect,duration,skillId:skill.skillId},time))normal.push(effect);
      if(effect.modifier>0&&!([13,29].includes(effect.type)))r.advantageousEffects.push(effect.type);
    }
    const before=new Set(state.usedSkills),callback=state.onSkillActivate;
    state.onSkillActivate=()=>{};
    try {r.originalActivate({...skill,perspective:Perspective.Other,effects:normal});}
    finally {state.onSkillActivate=callback;state.usedSkills=before;}
  }
  function flushReceived() {
    queued.sort((a,b)=>a.owner-b.owner||Number(a.skill.skillId)-Number(b.skill.skillId)||a.target-b.target);
    for(const delivery of queued) {
      const recipient=runners.find(r=>r.id===delivery.target);
      if(recipient&&recipient.finish<0) {
        if(delivery.forceId) {
          const compiled=recipient.compiled.get(delivery.forceId),s=recipient.solver;
          if(compiled&&!s.usedSkills.has(delivery.forceId)) {
            const forced=compiled.force(s,delivery.ownerSkill);s.activateSkill({...compiled.skill,effects:forced.effects});
            s.pendingRemoval.add(delivery.forceId);
          }
        } else applyRecipient(recipient,delivery.skill);
      }
    }
    queued.length=0;
  }
  function installRuntime(r:Runner,state:any) {
    r.solver=state;if(r.originalActivate)return;
    const lotteryDefinitions=Object.fromEntries(r.source.skills.map((id:string)=>[id,definition(id)]));
    r.witEligible=fieldWisdomEligibility(r.source.skills,lotteryDefinitions,state.horse.rawWisdom,state.wisdomRollRng,prepared.options.skillWisdomCheck);
    state.shouldSkipWisdomCheck=(skill:any)=>!prepared.options.skillWisdomCheck||lotteryDefinitions[skill.skillId]?.wisdomCheck===0;
    const originalWisdomCheck=state.checkWisdomForSkill.bind(state);
    state.checkWisdomForSkill=(skill:any)=>r.witEligible.has(skill.skillId)?r.witEligible.get(skill.skillId):originalWisdomCheck(skill);
    const originalUpdatePhase=state.updatePhase.bind(state);let updatedSkillPhase=0;
    state.updatePhase=()=>{
      // Preserve the pre-transition phase for skills while physics still uses
      // the solver's 0–2 strategy phases. Skill phase3 is a distinct final sixth.
      r.context.skillPhase=updatedSkillPhase;
    };
    const originalProcess=state.processSkillActivations.bind(state);
    r.repeatSkills=new Map();
    state.processSkillActivations=()=>{
      for(const [id,repeat] of r.repeatSkills)if(repeat.ready(state)&&!state.pendingSkills.some((p:any)=>p.skillId===id)) {
        state.pendingSkills.push(repeat.skill);r.repeatSkills.delete(id);
      }
      state.pendingSkills.sort((a:any,b:any)=>Number(b.skillId)-Number(a.skillId));
      originalProcess();
      originalUpdatePhase();updatedSkillPhase=fieldPhaseAt(state.pos,course.distance);
    };
    r.originalActivate=state.activateSkill.bind(state);
    state.activateSkill=(skill:any)=>{
      const compiled=r.compiled?.get(skill.skillId);
      if(!compiled){r.originalActivate(skill);return;}
      const c=r.context;c.currentSkillId=skill.skillId;
      const effects=applyFieldScaling(skill.effects,{solver:state,context:c,runner:r,request,course,
        definition:compiled.definition,alternativeIndex:c.alternativeIndex});
      const durationFactor=course.distance/1000*(skill.rarity===6?state.modifiers.specialSkillDurationScaling:1);
      const detailDuration=Math.max(0,...effects.map((e:any)=>e.baseDuration*durationFactor));
      const detailTimer=detailDuration>0?state.getNewTimer(-detailDuration):null;
      const normal:any[]=[],randomCounts:number[]=[];
      const witAdjustments:any[]=[];
      for(const scaled of effects) {
        const effect = region==='jp' ? {...scaled,jpWitAdjusted:true,
          modifier:jpSkillModifier(scaled.modifier,scaled.type,skill.rarity,state)} : scaled;
        if (effect.modifier!==scaled.modifier) witAdjustments.push({type:effect.type,base:scaled.modifier,
          adjusted:effect.modifier,displayed_wit:state.horse.displayedWit});
        if(effect.additionalActivate) {
          (r.additionalEffects??=[]).push({id:skill.skillId,effect,count:0,
            timer:state.getNewTimer(-effect.baseDuration*durationFactor)});
          continue;
        }
        if(effect.type===41) {
          const forcedId=String(effect.condition.match(/\bis_exist_skill_id==([0-9]+)/)?.[1]||'');
          if(!forcedId)throw new Error('Forced shared skill is missing its reviewed ID.');
          for(const target of request.roster)if(target.skills.includes(forcedId))queued.push({owner:r.id,target:target.id,forceId:forcedId,ownerSkill:skill.skillId,skill:{skillId:skill.skillId}});
          continue;
        }
        const targets=effect.target===1?[r]:selectFieldTargets(r,effect.target,runners,
          {condition:effect.condition,time:state.accumulatetime.t,effect,horseLane:HORSE_WIDTH,rankThreshold:effect.targetValue});
        for(const target of targets) {
          if(target.id!==r.id){queued.push({owner:r.id,target:target.id,skill:{...skill,effects:[effect]}});continue;}
          const duration=effect.permanent?-1:effect.baseDuration*durationFactor;
          if(effect.type===37){randomCounts.push(effect.modifier);continue;}
          if(!applyFieldSpecialEffect(r,{...effect,duration,skillId:skill.skillId},state.accumulatetime.t))normal.push(effect);
          if(effect.modifier>0&&!([13,29].includes(effect.type)))r.advantageousEffects.push(effect.type);
        }
      }
      const timedBefore=new Set([...state.activeTargetSpeedSkills,...state.activeCurrentSpeedSkills,...state.activeAccelSkills,...state.activeLaneMovementSkills,...state.activeChangeLaneSkills]);
      if (witAdjustments.length) c.activationContext.jp_wit_effects=witAdjustments;
      r.originalActivate({...skill,effects:normal});
      const activation=r.skills[r.skills.length-1];
      if(activation?.id===skill.skillId) {
        activation._timers=[...state.activeTargetSpeedSkills,...state.activeCurrentSpeedSkills,...state.activeAccelSkills,...state.activeLaneMovementSkills,...state.activeChangeLaneSkills]
          .filter((a:any)=>a.skillId===skill.skillId&&!timedBefore.has(a)).map((a:any)=>a.durationTimer);
        // A debuff's receivers can all be other runners. Its caster still has
        // a running detail and a recorded duration (e.g. Global skill 201012).
        if(!activation._timers.length && detailTimer)activation.end=activation.start+detailDuration;
        if(effects.some((e:any)=>e.permanent&&[8,48].includes(e.type)))activation.end=Infinity;
      }
      fireAdditionalEffects(r,2,1,skill.skillId);fireAdditionalEffects(r,3,1,skill.skillId);
      const cooldown=fieldRepeatCooldown(skill.skillId,(skillData as any)[skill.skillId],course.distance,c.alternativeIndex);
      // The Global client starts a detail's cooldown when the running effect
      // expires. Its actual timer also accounts for extensions from overtakes.
      let cooldownStart:number|null=region==='global'&&detailTimer?null:state.accumulatetime.t;
      const ready=(s:any)=>{
        if(cooldownStart===null&&detailTimer.t>=0)cooldownStart=s.accumulatetime.t;
        return cooldown>0&&cooldownStart!==null&&s.accumulatetime.t+1e-10>=cooldownStart+cooldown;
      };
      compiled.markActivated(state,cooldown,ready);
      if(compiled.hasPendingStage()||compiled.canRepeat())r.repeatSkills.set(skill.skillId,
        {ready:(s:any)=>compiled.cooldownReady(s)||compiled.hasPendingStage(),skill:{...skill,trigger:new Region(0,course.distance+1)}});
      if(detailTimer&&effects.some((e:any)=>e.durationScaling===4))r.passExtensions.push({
        timer:detailTimer,count:0,activation:activation?.id===skill.skillId&&!activation._timers.length?activation:undefined});
      if(normal.some(e=>e.durationScaling===4))for(const active of [...state.activeTargetSpeedSkills,...state.activeCurrentSpeedSkills,...state.activeAccelSkills,...state.activeLaneMovementSkills,...state.activeChangeLaneSkills])
        if(!timedBefore.has(active)&&active.skillId===skill.skillId)r.passExtensions.push({timer:active.durationTimer,count:0});
      for(const count of randomCounts) {
        // Forced activation may select a learned gold whose normal Wit check or
        // trigger failed earlier, so the pool cannot be only pending skills.
        const candidates=Array.from(r.compiled.values()).map((entry:any)=>entry.skill).filter((p:any)=>p.skillId!==skill.skillId&&!state.usedSkills.has(p.skillId)&&!state.pendingRemoval.has(p.skillId)&&
          [2,6].includes(r.compiled.get(p.skillId)?.definition.rarity)&&!r.compiled.get(p.skillId).definition.tags?.some((tag:number)=>tag>=601&&tag<=615)&&r.compiled.get(p.skillId).definition.alternatives.every((a:any)=>a.baseDuration>=0&&a.effects.every((e:any)=>e.type>5&&![32,37,41].includes(e.type))));
        for(let i=candidates.length-1;i>0;i--){const j=state.gorosiRng.uniform(i+1);[candidates[i],candidates[j]]=[candidates[j],candidates[i]];}
        for(const candidate of candidates.slice(0,count)) {
          const forced=r.compiled.get(candidate.skillId).force(state,skill.skillId);
          state.activateSkill({...candidate,effects:forced.effects});state.pendingRemoval.add(candidate.skillId);
        }
      }
    };
  }
  for(let position=0;position<n;position++) {
    const {runner,index}=canonical[position],horse=prepared.horses[index];
    const gate=runner.gate??position+1;
    if(!Number.isInteger(gate)||gate<1||gate>n||gates.has(gate))throw new Error('Field gates must be distinct integers 1–N.');
    gates.add(gate);
    for(const id of runner.skills) {
      const audit=fieldSkillSupport(id);
      if(!audit.supported)throw new Error(`${label(id)} (${id}): ${audit.errors.join(' ')}`);
    }
    const lane=startLane(gate,course.raceTrackId,n);
    const context:Context={self:{...initialStates[position],lane},field:initialStates,front:null,inside:false,outside:false,insideSpace:lane,outsideSpace:course.laneMax/10000-lane,
      target:null,frontTime:0,sideTime:0,allTime:0,targetTime:0,moving:false,rushed:false};
    const r:Runner={id:runner.id,index,gate,solver:null,context,rng:new Rule30CARng(fieldSeed(request.seed,runner.id,gate)^0x51ed270b),
      finish:-1,actualSpeed:3,laneSpeed:0,finalLane:-1,holdUntil:-1,nextPaceCheck:0,paceExitPos:0,paceExitGap:0,skills:[],lastPace:'Normal',source:runner,team_id:runner.team_id,compiled:new Map(),passExtensions:[],advantageousEffects:[],
      trafficProfile,previousTravelPosition:0,previousTravelLane:lane};
    const source=prepareFieldHorse(horse.update('skills',(sk:any)=>Array.from(sk.values())).toJS(),runner.skills.map((id:string)=>definition(id)));
    const builder=new RaceSolverBuilder(1).seed(fieldSeed(request.seed,runner.id,gate)).course(course)
      .horse(source).mood(source.mood).ground(prepared.race.groundCondition).weather(prepared.race.weather)
      .season(prepared.race.season).time(prepared.race.time).grade(prepared.race.grade).popularity(runner.popularity??1)
      .numUmas(n).order(1,n).mode('compare').posKeepMode(PosKeepMode.None)
      .skillWisdomCheck(prepared.options.skillWisdomCheck).rushedKakari(false)
      .competeFight(false).leadCompetition(false).laneMovement(false);
    builder.jpThrottleEnabled=prepared.options.jpThrottleUpper;
    builder.jpContestFactor=prepared.options.jpContestFactor;
    builder._parser=createFieldParser(context,n,runner,gate=>gateFrame(gate,n));
    const unique=uniqueSkillForUma(horse.outfitId,horse.starCount);
    builder._extraSkillHooks.push((data:any[],baseHorse:any)=>{
      for(const id of source.skills.slice().sort((a:string,b:string)=>Number(b)-Number(a))) {
        const compiled=compileFieldSkill({id,definition:definition(id),region,level:id===unique?horse.uniqueLv:1,
          horse:baseHorse,race:builder._raceParams,course,context,rng:r.rng,source:runner,gateFrame:(g:number)=>gateFrame(g,n),
          ensureRuntime:(state:any)=>installRuntime(r,state)});
        r.compiled.set(id,compiled);data.push(compiled.skill);
      }
    });
    builder.onSkillActivate((s:any,id:string,perspective?:number)=>{
      if(perspective===Perspective.Other)return;
      if(id==='asitame'||id==='staminasyoubu') {
        events.push({time:s.accumulatetime.t,runner:runner.name,runner_id:r.id,position:s.pos,...(id==='asitame'?s.reserve.release:s.jpContest),
          text:id==='asitame'?'Power Release':'Stamina Contest'});
        return;
      }
      const activation_context={...r.context.activationContext,wit_eligible:r.witEligible?.get(id)??true,
        cooldown_base:fieldCooldown(id,(skillData as any)[id],r.context.alternativeIndex,region)};
      r.skills.push({id,name:label(id),start:s.accumulatetime.t,end:s.accumulatetime.t,position:s.pos,activation_context,open:true});
      events.push({time:s.accumulatetime.t,runner:runner.name,text:label(id)+' activated',skill_id:id,runner_id:runner.id,activation_context});
    });
    builder.onSkillDeactivate((s:any,id:string,perspective?:number)=>{
      if(perspective===Perspective.Other)return;
      for(const active of r.skills.filter(entry=>entry.id===id&&entry.open))
        if(active._timers?.length&&active._timers.every((timer:any)=>timer.t>=-1e-10)) {
          active.end=s.accumulatetime.t;active.open=false;
        }
    });
    const s:any=builder.build().next().value;installRuntime(r,s);
    if(trafficProfile?.automatic){
      const styleCoefficient=[0,.02,.01,.01,.03][s.horse.strategy]??0;
      // Keep this gate draw independent of the existing skill and pacing rolls.
      const trafficRng=new Rule30CARng(fieldSeed(request.seed,runner.id,gate)^0x21d35a67);
      const inwardBonus=styleCoefficient?styleCoefficient+trafficRng.random()*.1:0;
      const updateSpeed=s.updateTargetSpeed.bind(s);
      s.updateTargetSpeed=()=>{
        updateSpeed();
        if(s.phase===0&&r.context.self.lane>=Math.fround(.12)&&r.context.inside&&s.hp.hasRemainingHp())
          s.targetSpeed+=inwardBonus;
      };
    }
    if(region==='jp' && course.distance>2100) {
      // Constructor already applied gate Stamina bonuses to horse.rawStamina.
      // Passing them again here would count the same green a second time.
      builder.withStaminaSyoubu();
      const contest:any[]=[];
      builder._extraSkillHooks[builder._extraSkillHooks.length-1](contest,s.horse,course);
      for(const generated of contest)
        s.spurtBonuses.push({...generated,trigger:generated.regions[0]});
    }
    configureFieldRushed(r,prepared.options.rushedKakari!==false);
    const rushedUpdate=s.updateRushedState.bind(s);s.updateRushedState=(tickDt:number)=>updateFieldRushed(r,s.accumulatetime.t,()=>rushedUpdate(tickDt));
    // Competition membership is resolved for the whole field before stepping.
    s.updateCompeteFight=()=>{};
    s.updateLeadCompetition=()=>{};
    s.currentLane=lane;s.targetLane=lane;s.laneChangeSpeed=0;
    s.tickConditions=()=>{}; // No sampled synthetic blocking/overtake conditions.
    s.applyPositionKeepStates=()=>updatePace(r,course,prepared.options.posKeepMode!==PosKeepMode.None,s.accumulatetime.t);
    s.updatePositionKeepCoefficient=()=>{s.posKeepSpeedCoef=[1,1.04,r.paceDownCoef??.915,1.04,1.05,2][s.positionKeepState];};
    s.applyLaneMovement=()=>updateLane(r,course,dt,s.accumulatetime.t,prepared.options.laneMovement);
    s.laneMovementEnabled=true;
    const tick=s.hp.tick.bind(s.hp);
    // Resolve the recorded front-block speed cap before charging travel HP.
    s.hp.tick=(state:any,tickDt:number)=>{
      const previous=r.context.self,rawVelocity=state.currentSpeed+state.modifiers.currentSpeed.acc+state.modifiers.currentSpeed.err;
      const travel=state.pos-previous.pos;
      let velocity=rawVelocity;
      const blocker=r.context.front;
      if(region==='global'){
        velocity=trafficSpeed(state,blocker,previous.pos);
        let distance=rawVelocity>0?travel*(velocity/rawVelocity):0;
        if(trafficProfile){
          distance=courseTravel(trafficProfile.metric,course.distance,r.previousTravelPosition,r.previousTravelLane,
            previous.pos,state.currentLane,distance);
          r.previousTravelPosition=previous.pos;r.previousTravelLane=state.currentLane;
        }
        state.pos=previous.pos+distance;
      }else if(blocker&&Math.abs(state.currentLane-blocker.lane)<=(1-.6*(blocker.pos-previous.pos)/2)*.75*HORSE_WIDTH) {
        const cap=Math.max(state.minSpeed,blocker.speed*(.988+.012*clamp((blocker.pos-previous.pos)/2,0,1)));
        velocity=Math.min(velocity,cap);
        if(rawVelocity>0)state.pos=previous.pos+travel*(velocity/rawVelocity);
        state.currentSpeed=Math.min(state.currentSpeed,velocity);
        if (state.jpThrottleSpeed) state.jpThrottleSpeed=Math.min(state.jpThrottleSpeed,state.currentSpeed);
      }
      r.actualSpeed=Math.max(0,velocity);
      r.observerDt=tickDt;
      tick(state,tickDt);
    };
    runners.push(r);
  }
  flushReceived();
  const trace:any={t:[],p:[],v:[],hp:[],lane:[],skills:[],max_hp:[],pace:[],blocked_by:[],overtake_target:[],rank:[]};
  for(let i=0;i<n;i++)for(const key of ['t','p','v','hp','lane','pace','blocked_by','overtake_target','rank'])trace[key][i]=[];
  function record(states:FieldSnapshot[],time:number) {
    for(const r of runners) {
      const i=r.index,s=r.solver,c=r.context;
      if(trace.t[i].length&&r.finish>=0&&trace.t[i][trace.t[i].length-1]===r.finish)continue;
      trace.t[i].push(r.finish>=0?r.finish:time);trace.p[i].push(Math.min(s.pos,course.distance));
      trace.v[i].push(r.actualSpeed);trace.hp[i].push(s.hp.hp);trace.lane[i].push(s.currentLane*METERS_PER_WIDTH);
      const pace=r.finish>=0?'Finished':paceNames[s.positionKeepState];trace.pace[i].push(pace);
      trace.blocked_by[i].push(c.front?.id??-1);trace.overtake_target[i].push(c.target?.id??-1);
      trace.rank[i].push(states.find(state=>state.id===r.id)!.rank);
      if(pace!==r.lastPace){events.push({time:r.finish>=0?r.finish:time,runner:request.roster[i].name,runner_id:r.id,text:pace});r.lastPace=pace;}
    }
  }
  let states=snapshot(runners);refreshContexts(runners,states,course,0);record(states,0);
  const fieldDuels=new FieldDuels();
  const pacemaker=new FieldPacemaker();
  let frame=0,time=0;
  while(runners.some(r=>r.finish<0)) {
    if(++frame>Math.ceil(900/dt))throw new Error('Field race exceeded the 15-minute simulation limit.');
    // Snapshot once, then allow any update order. No peer solver is read/written.
    states=snapshot(runners);refreshContexts(runners,states,course,frame===1?0:dt);
    const pacer=pacemaker.select(states,course.distance);
    for(const r of runners)r.context.pacemaker=pacer;
    const frameTime=time;
    time=region==='global'?Math.fround(time+dt):frame*dt;
    const spot=prepared.options.fieldSpotStruggle===false?new Set<number>():spotStruggles(states,course.distance,frameTime);
    // Replay captures keep finishers moving. Project their last observed speed for
    // duel proximity only; the recorded finish, HP and replay stop at the line.
    const duelStates=states.map((state,i)=>state.finished
      ? {...state,pos:course.distance+state.speed*(frameTime-runners[i].finish)} : state);
    const duel=prepared.options.competeFight===false?new Set<number>():fieldDuels.step(duelStates,frameTime);
    for(const r of runners) {
      const s=r.solver;
      s.leadCompetition=spot.has(r.id);
      s.competeFight=duel.has(r.id);
      if(s.leadCompetition && s.leadCompetitionStart===null) {
        s.leadCompetitionStart=s.pos;
        r.spotExpires=frameTime+spotDuration(s.horse.guts,s.horse.strategyAptitude);
        events.push({time:frameTime,runner:r.source.name,runner_id:r.id,position:s.pos,text:'Spot Struggle'});
      }
      if(s.competeFight && s.competeFightStart===null) {
        const pos=duelStates[runners.indexOf(r)].pos;
        s.competeFightStart=pos;
        r.context.competitionCount=(r.context.competitionCount||0)+1;
        events.push({time:frameTime,runner:r.source.name,runner_id:r.id,position:pos,text:'Dueling'});
      }
    }
    for(const r of (reverseUpdates?runners.slice().reverse():runners)) {
      if(r.finish>=0)continue;
      r.advantageousEffects=[];r.observerDt=0;r.solver.step(dt,time);
      if (r.solver.jpThrottleStartTime!=null&&!r.throttleReported) {
        r.throttleReported=true;
        events.push({time:r.solver.jpThrottleStartTime,position:r.solver.jpThrottleStart,runner:r.source.name,runner_id:r.id,text:'Full Throttle (upper estimate)'});
      }
    }
    flushReceived();
    if(region==='jp')enforceJpCrossingConstraint(runners,dt);
    if(prepared.options.laneMovement)resolveFieldOverlaps(runners,course.laneMax/10000);
    for(const r of runners) {
      if(r.finish>=0)continue;
      const previous=r.context.self.pos;
      if(r.solver.pos>=course.distance) {
        const fraction=clamp((course.distance-previous)/(r.solver.pos-previous),0,1);
        r.finish=frameTime+fraction*(time-frameTime);
        events.push({time:r.finish,runner:request.roster[r.index].name,runner_id:r.id,text:'Field finish'});
      }
    }
    record(snapshot(runners),time);
  }
  const results=runners.map(r=>{
    const runner=request.roster[r.index],s=r.solver;
    for(const entry of r.skills){
      if(entry.open&&entry._timers?.some((timer:any)=>timer.t<0))entry.end=r.finish;
      entry.end=Math.max(entry.start,Math.min(r.finish,entry.end));
      delete entry.open;delete entry._timers;
    }
    trace.skills[r.index]=r.skills;trace.max_hp[r.index]=s.hp.maxHp;
    return {...runner,index:r.index,gate:r.gate,finish_time:r.finish,raw_hp:s.hp.hp,energy:Math.max(0,s.hp.hp/s.hp.maxHp),
      distance:course.distance,skill_activations:r.skills.length,speed:0,source:runner,
      stats:Object.fromEntries(['speed','stamina','power','guts','wisdom'].map(k=>[k,runner[k]]))};
  }).sort((a,b)=>a.finish_time-b.finish_time||a.gate-b.gate);
  results.forEach((r:any,index)=>{r.position=index+1;r.place=index+1;r.gap=r.finish_time-results[0].finish_time;});
  events.sort((a,b)=>a.time-b.time||(a.runner_id??-1)-(b.runner_id??-1));
  const warnings=[...prepared.metadata.warnings,
    'Field interaction rules are a documented experimental model; historical 2021 sources and later adjustments are not proof of exact current Global behavior.',
    'Spot Struggle and Dueling use published replay measurements. Pacemaker handovers use the observed Global section and ten-metre rules. The field reads positions at each tick boundary.',
    'Power Release charges during eligible position-keeping frames. Its Global replay model also supplies the JP charge rules.',
    ...(region==='jp'?[`Stamina Contest uses the selected power factor (${prepared.options.jpContestFactor??1}×). Its live Power-dependent probabilities remain unknown.`]:[]),
    'Pace changes, gate spacing and passing lanes use reconstructed race rules. Blocking and lane choices can differ from live races.',
    region==='global'?'Travel uses measured Global course widths and lane-dependent path lengths. Lanes and skill starts can diverge from a recorded race.':
    'JP travel uses race distance and normalized lane coordinates. Lane-dependent course travel has been verified only on Global.',
    region==='jp'?'JP skill timing combines the archived master and December public records. Five older Career-dependent strengths use fixed estimates.':
    `Cooldowns for all ${FIELD_COOLDOWN_PROVENANCE.reviewed_count} bundled Global skills were verified against the December Global game master.`];
  const metadata={...prepared.metadata,mode:'field',step:dt,num_umas:n,lane_units:'meters',lane_width:METERS_PER_WIDTH/18,
    max_lane:course.laneMax/10000*METERS_PER_WIDTH,course_width:METERS_PER_WIDTH,field_model:'regional-field-v8',
    comparison:'Shared-field race; entrants interact through measured simulation positions',rank_assumption:null,num_umas_assumption:null,
    live_conditions:FIELD_LIVE_CONDITIONS,cooldown_source:region==='jp'?JP_FIELD_PROVENANCE:FIELD_COOLDOWN_PROVENANCE,warnings,limitations:warnings,
    visual_note:'All displayed lateral positions, rank, blocking and pace statuses come from the field trace. The 3D track shape remains illustrative.'};
  return {trace,results,events,metadata,bashin:0};
}

// Exported for focused source tests; absent from the public native bridge API.
export const fieldMechanics={makeParser,updatePace,chooseTarget,passingLane,refreshContexts,trafficSpeed,resolveFieldOverlaps,updateLane};
