/** Live trigger behavior tests, separate from cross-runtime numerical parity. */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
import {inspectFieldSkillDefinition} from './field_support.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const output=path.join(root,'builds/field-skills-probe.js');
await buildBundle(path.join(root,'simulation/test_field_probe.ts'),output,'global','FieldProbe');
const sandbox={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),sandbox);const api=sandbox.FieldProbe;
let checks=0;const check=(ok,label)=>{checks++;assert.ok(ok,label);};
const same=(a,b,label)=>{checks++;assert.deepEqual(JSON.parse(JSON.stringify(a)),b,label);};
const alt=(condition,modifier=1000,precondition='')=>({condition,precondition,baseDuration:10000,durationScaling:1,
  effects:[{type:27,target:1,modifier,scaling:1}]});
const def=(alternatives)=>({wisdomCheck:1,rarity:1,alternatives});
const or=api.compiledSequence(def([alt('phase==0&order==1@phase==2&order>=5')]),[
  {state:{pos:100},self:{rank:5}},{state:{pos:1700},self:{rank:1}},{state:{pos:1800},self:{rank:5}}]);
same(or.map(x=>x.active),[false,false,true],'OR dynamic predicates remain attached to their own phase regions');
const latch=api.compiledSequence(def([alt('phase>=2',2000,'phase==1&order<=3')]),[
  {state:{pos:500},self:{rank:2}},{state:{pos:1700},self:{rank:8}}]);
same(latch.map(x=>x.active),[false,true],'An earlier actual rank condition is remembered after rank changes');
same(api.compiledSequence(def([alt('phase>=2',2000,'phase==1&order<=3')]),[
  {state:{pos:500},self:{rank:8}},{state:{pos:1700},self:{rank:2}}]).map(x=>x.active),[false,false],'Later rank cannot retroactively satisfy a missed precondition');
const alternatives=api.compiledSequence(def([alt('order==1',3000),alt('order>=2',1000)]),[{self:{rank:4}}]);
check(alternatives[0].effects[0].modifier===.1,'The second viable alternative supplies its actual effect value');
const narrow=api.compiledSequence(def([alt('remain_distance==200')]),[{state:{pos:2199.8}},{state:{pos:2201.2}}]);
same(narrow.map(x=>x.active),[false,false],'Remaining-distance equality checks the actual integer position, not a past skipped window');
check(!inspectFieldSkillDefinition({...def([alt('always==1')]),wisdomCheck:undefined}).supported,'Future data without an activation-lottery flag fails closed');
check(!inspectFieldSkillDefinition(def([{...alt('phase==2'),effects:[{type:29,target:1,modifier:-30000}]}])).supported,'Late Rushed-probability mutation is rejected');
check(!inspectFieldSkillDefinition(def([{...alt('phase==2'),effects:[{type:6,target:1,modifier:0}]}])).supported,'Late Runaway cannot bypass pre-race coefficients');
check(!inspectFieldSkillDefinition(def([alt('future_unknown_condition==1')]),new Set(['always'])).supported,'Unknown future predicates fail closed');
check(!inspectFieldSkillDefinition(def([{...alt('always==1'),effects:[{type:99,target:1,modifier:1000}]}])).supported,'Unknown effects fail closed');

const source=JSON.parse(fs.readFileSync(path.join(root,'tests/field_golden.json'))).cases[1].request;
const shooting=structuredClone(source);shooting.roster.forEach(r=>r.skills=['900011']);
const result=api.run_field(shooting);check(!result.error,`Shooting Star is accepted: ${result.error}`);
let activations=0;
for(let i=0;i<result.trace.skills.length;i++)for(const skill of result.trace.skills[i])if(skill.id==='900011') {
  activations++;const frame=Math.round(skill.start/result.metadata.step)-1;
  check(result.trace.rank[i][frame]<result.trace.rank[i][frame-1],'Shooting Star follows an actual negative rank change');
  check(result.trace.p[i][frame]>=1600,'Shooting Star occurs in the late-race');
  check(result.trace.rank[i][frame]<=5,'Shooting Star satisfies actual front-half rank');
  check(skill.end>skill.start,'Shooting Star produces a timed speed/acceleration effect');
}
check(activations>0,'The regression scenario actually activates Shooting Star');

const gold=structuredClone(source);gold.roster.forEach(r=>{r.strategy=1;r.skills=['910071','201261','202051'];});
const forced=api.run_field(gold);check(!forced.error,`Random-gold field race runs: ${forced.error}`);
let pairs=0;
for(const skills of forced.trace.skills) {
  const unique=skills.find(s=>s.id==='910071'),bonus=skills.find(s=>s.id==='201261');
  if(unique&&bonus){pairs++;check(unique.start===bonus.start,'564 activates an otherwise wrong-strategy gold at the same time');}
  check(!skills.some(s=>s.id==='202051'),'Random gold excludes permanent Runaway passive on a non-Front build');
  check(skills.filter(s=>s.id==='201261').length<=1,'Forced gold is not activated again by its pending trigger');
}
check(pairs>0,'Random gold dispatch is exercised, not merely marked supported');

const snapshots=[{id:0,gate:1,rank:2,pos:410,lane:.2,speed:20,targetSpeed:20,strategy:2,effectiveStrategy:2,finished:false,visionMeters:20},
 {id:1,gate:2,rank:1,pos:411,lane:.8,speed:20,targetSpeed:20,strategy:2,effectiveStrategy:2,finished:false},
 {id:2,gate:3,rank:3,pos:409,lane:.25,speed:20,targetSpeed:20,strategy:2,effectiveStrategy:2,finished:false}];
const runners=snapshots.map(s=>({id:s.id,laneSpeed:0,passExtensions:[],context:{self:{...s,pos:s.pos-20},field:snapshots,sideTime:10},
  solver:{accumulatetime:{t:20},activateCount:[0,0,0],activateCountHeal:0,isOnFinalStraight:()=>false}}));
const timer={t:-2};runners[0].passExtensions=[{timer,count:2}];
api.fieldMechanics.refreshContexts(runners,snapshots,{distance:2400,laneMax:15000,corners:[]},1/15);
check(runners[0].context.frontNearTime===0,'A close out-of-lane rank neighbor does not count a different nearby runner');
check(runners[0].context.maxMidSideTime<=1/15+1e-10,'Mid-race side blocking excludes early-race contact');
check(runners[0].context.behindWideTime>0,'Wide rear pressure counts the qualifying adjacent-ranked runner');
const nearSnapshots=[
  {...snapshots[0],rank:1,pos:10,lane:0},
  {...snapshots[1],rank:2,pos:7.5,lane:Math.fround(.0556)},
  {...snapshots[2],rank:3,pos:6,lane:0}
];
const nearRunners=nearSnapshots.map((s,i)=>({...runners[i],passExtensions:[],context:{self:s,field:nearSnapshots}}));
const tickNear=()=>api.fieldMechanics.refreshContexts(nearRunners,nearSnapshots,{distance:2400,laneMax:15000,corners:[]},1/15);
tickNear();
check(nearRunners[0].context.behindNearTime>0&&nearRunners[1].context.frontNearTime>0,'Adjacent-ranked opponents qualify at both inclusive narrow boundaries');
nearSnapshots[1].pos=10;
tickNear();
check(nearRunners[0].context.behindNearTime>1/15,'Level positions preserve near-lane contact');
nearSnapshots[1].lane=.16;
tickNear();
check(nearRunners[0].context.behindWideTime===0,'A qualifying third-place runner cannot replace the second-place runner in the wide rear timer');
const moved=snapshots.map(s=>({...s,pos:s.pos+1,rank:s.id===0?1:s.id===1?2:3}));
api.fieldMechanics.refreshContexts(runners,moved,{distance:2400,laneMax:15000,corners:[]},1/15);
check(Math.abs(timer.t-(-4.4))<1e-10,'Each actual pass adds one base second scaled by course km');
const movedAgain=moved.map(s=>({...s,pos:s.pos+1}));
runners[0].context.self.rank=2;
runners[0].context.field=runners[0].context.field.map(s=>({...s,rank:s.id===0?2:s.id===1?1:3}));
api.fieldMechanics.refreshContexts(runners,movedAgain,{distance:2400,laneMax:15000,corners:[]},1/15);
check(Math.abs(timer.t-(-4.4))<1e-10,'Duration rule4 stops after three pass extensions');
check(runners[0].context.orderUpTotal===1,'Repassing the same rival before six seconds does not count a second completed overtake');
const checkRear=(time,seconds)=>api.compiledSequence('201662',[{state:{pos:220,accumulatetime:{t:time}},context:{behindNearTime:seconds}}])[0].active;
check(!checkRear(9.999,3.2)&&!checkRear(10,2.999)&&checkRear(10,3),'See Ya Later! requires both ten elapsed seconds and three seconds of adjacent rear pressure');
nearSnapshots[1].lane=0;
const swapped=nearSnapshots.map((s,i)=>({...s,rank:i===0?2:i===1?1:3}));
api.fieldMechanics.refreshContexts(nearRunners,swapped,{distance:2400,laneMax:15000,corners:[]},1/15);
check(nearRunners[0].context.nearBehind.id===1,'The end-of-tick observer uses the previous ordering at updated positions');
api.fieldMechanics.refreshContexts(nearRunners,swapped,{distance:2400,laneMax:15000,corners:[]},1/15);
check(nearRunners[0].context.behindNearTime===0,'A rank change resets sustained pressure at the next observer tick');
const line=nearSnapshots.map((s,i)=>({...s,rank:i+1,pos:10-i/2,lane:0}));
const observers=line.map((s,i)=>({...runners[i],passExtensions:[],context:{self:s,field:line}}));
const course={distance:2400,laneMax:15000,corners:[]};
api.fieldMechanics.refreshContexts(observers,line,course,1/15);
const newFollower=line.map((s,i)=>({...s,rank:i===1?3:i===2?2:1,pos:i===2?9.75:s.pos}));
api.fieldMechanics.refreshContexts(observers,newFollower,course,1/15);
api.fieldMechanics.refreshContexts(observers,newFollower,course,1/15);
check(observers[0].context.nearBehind.id===2&&observers[0].context.behindNearTime>=.2,
  'Swapping adjacent followers preserves continuous pressure when the owner keeps rank and contact');
console.log(`PASS ${checks} field skill behavior checks; ${activations} actual Shooting Star activations, ${pairs} forced-gold pairs.`);
