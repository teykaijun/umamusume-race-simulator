/** Independent timing/condition boundaries from original research and master data.
 * https://threadreaderapp.com/thread/1379341304778289153.html (per-corner triggers)
 * https://threadreaderapp.com/thread/1377997077532135429.html (pre-race lottery)
 * KuromiAK's pinned mechanics notes: all-corner windows, phase order, floor distance.
 * Deliberately tests small controlled states instead of blessing old golden traces.
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const output=path.join(root,'builds/field-trigger-audit-probe.js');
await buildBundle(path.join(root,'simulation/test_field_probe.ts'),output,'global','AuditProbe');
const sandbox={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),sandbox);const api=sandbox.AuditProbe;
let checks=0;const check=(ok,label)=>{checks++;assert.ok(ok,label);};
const same=(a,b,label)=>{checks++;assert.deepEqual(JSON.parse(JSON.stringify(a)),JSON.parse(JSON.stringify(b)),label);};
const alt=(condition,precondition='')=>({condition,precondition,baseDuration:10000,durationScaling:1,effects:[{type:27,target:1,modifier:1000,scaling:1}]});
const def=(condition,precondition='')=>({wisdomCheck:1,rarity:1,alternatives:[alt(condition,precondition)]});
const course={distance:2400,corners:[{start:400,length:200},{start:600,length:200},{start:1600,length:200},{start:1800,length:200}],
 straights:[{start:0,end:400},{start:800,end:1600},{start:2000,end:2400}],slopes:[],distanceType:3};
const fixed={course,rng:{uniform:()=>0}};

// Global hp-percent-truncation-boundary, runner 9. The client starts 100281
// at 27.172909 s; its later HP sample still reads 1082 of its initial 1541.
const akebono=api.compiledSequence('100281',[1099,1082,1078].map(hp=>({
  state:{pos:548,hp:{hpRatioRemaining:()=>hp/1541}},self:{rank:4}
})),{...fixed,course:{...course,distance:1000},id:'100281'});
same(akebono.map(check=>check.active),[false,true,true],'A live HP-gated unique accepts the 70.x% interval and rejects 71.x%');

// One sampled window per numbered-corner clause; failing a rank condition in
// the first corner must not delete the later OR opportunities.
const corners=api.compiledSequence(def('corner_random==1&order==1@corner_random==2&order==1@corner_random==3&order==1@corner_random==4&order==1'),[
 {state:{pos:400},self:{rank:5}},{state:{pos:600},self:{rank:1}},{state:{pos:1600},self:{rank:1}},{state:{pos:1800},self:{rank:1}}],{...fixed,id:'200351'});
same(corners.map(x=>x.active),[false,true,true,true],'Every numbered-corner OR clause retains its own trigger, including IDs formerly hardcoded to the first corner');
same(corners[0].plans[0].triggers.map(r=>r.start),[400,600,1600,1800],'A controlled draw places one window in each numbered corner');
const laps={...course,corners:[{start:50,length:50},{start:100,length:50},...course.corners]};
const lastLap=api.compiledSequence(def('corner_random==3'),[{state:{pos:50}},{state:{pos:1600}}],{...fixed,course:laps});
same(lastLap.map(x=>x.active),[false,true],'Numbered-corner random trigger belongs to the final traversal');

// The four all-corner draws may occupy successive subsegments of one corner.
const all=api.compiledSequence(def('all_corner_random==1&order==1'),[
 {state:{pos:400},self:{rank:5}},{state:{pos:410},self:{rank:1}}],fixed);
same(all[0].plans[0].triggers.map(r=>[r.start,r.end]),[[400,410],[410,420],[420,430],[430,440]],'All-corner keeps all four published 10m trigger windows');
same(all.map(x=>x.active),[false,true],'Later all-corner window can meet a rank condition missed at the first');

// Other conditions must not move an already-randomized window to a favorable
// position. The draw at0–10m is missed before the five-second condition is met.
const timedRandom=api.compiledSequence(def('phase_random==0&accumulatetime>=5'),[
 {state:{pos:0,accumulatetime:{t:0}}},{state:{pos:85,accumulatetime:{t:5}}}],fixed);
same(timedRandom.map(x=>x.active),[false,false],'Elapsed time does not relocate a pre-race random trigger');
const blockedClock=api.compiledSequence(def('accumulatetime>=10&order==1'),[
 {state:{pos:10,accumulatetime:{t:9.999}}},{state:{pos:11,accumulatetime:{t:10}}}],fixed);
same(blockedClock.map(x=>x.active),[false,true],'Elapsed-time condition uses actual time even when blocking leaves the runner far behind the estimate');

const phaseCourse={...course,corners:[{start:1450,length:150}]};
const boundary=api.compiledSequence(def('phase==1&corner==0'),[
 {state:{pos:1600.5,phase:1}},{state:{pos:1602,phase:2}}],{...fixed,course:phaseCourse});
same(boundary.map(x=>x.active),[true,false],'At a shared corner/phase boundary, skills see the prior phase for one check without a ten-metre fudge');
same([399,400,1599,1600,1999,2000].map(p=>api.fieldPhaseAt(p,2400)),[0,1,1,2,2,3],'Skill phase3 is the final sixth, distinct from physics phase2');
const third=api.compiledSequence(def('phase==3'),[{state:{pos:2001,phase:2}},{state:{pos:2002,phase:3}}],fixed);
same(third.map(x=>x.active),[false,true],'Phase3 obeys the actual check phase rather than a distance-only approximation');
same(api.compiledSequence(def('remain_distance>=399'),[{state:{pos:2001.999}},{state:{pos:2002}}],fixed).map(x=>x.active),[true,false],'Remaining distance is course distance minus floor(position), including the final fractional metre');
same(api.compiledSequence(def('remain_distance==200'),[{state:{pos:2200.999}},{state:{pos:2201}}],fixed).map(x=>x.active),[true,false],'Exact remaining distance does not activate after the integer window has ended');

const eligibility=(ids)=>{const rolls=[.2,.9];return api.fieldWisdomEligibility(ids,{'10':{wisdomCheck:1},'20':{wisdomCheck:1},'30':{wisdomCheck:0}},300,{random:()=>rolls.shift()},true);};
const first=eligibility(['30','20','10']),second=eligibility(['10','30','20']);
same([...first.entries()],[['10',true],['20',false],['30',true]],'Pre-race lottery uses explicit source flags and the base-Wit probability');
same([...first.entries()],[...second.entries()],'Learned-skill input order cannot reassign Wit rolls');
const rollsBefore=[...first.entries()];first.get('20');first.get('10');same([...first.entries()],rollsBefore,'Trigger order reads cached eligibility without rerolling');

const latch=api.compiledSequence(def('phase>=2','phase==1&order<=3'),[
 {state:{pos:500,phase:1,accumulatetime:{t:27}},self:{rank:2}},{state:{pos:1700,phase:2,accumulatetime:{t:90}},self:{rank:7}}],fixed);
const details=latch[1].activation_context;
same(details.precondition_met_at,{time:27,distance:500,rank:2,phase:1},'Activation audit records when a persistent precondition was actually met');
check(details.distance===1700&&details.rank===7&&details.phase===2&&details.alternative_index===0,'Activation audit captures actual trigger distance, rank, phase and alternative');

const skillData=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator/umalator-global/skill_data.json')));
check(api.fieldRepeatCooldown('200331',skillData['200331'],2400)===72,'Current master Professor of Curvature cooldown is exactly72seconds on2400m');
check(api.fieldRepeatCooldown('200351',skillData['200351'],2400)===1200,'Current master Maestro has500s base cooldown, superseding the historical30s rule');
const repeatRequest=JSON.parse(fs.readFileSync(path.join(root,'tests/field_golden.json'))).cases[1].request;
repeatRequest.seed=1;repeatRequest.roster=repeatRequest.roster.slice(0,2).map(r=>({...r,skills:['200331'],speed:500,power:500,stamina:1200}));
const missedWindow=api.run_field(repeatRequest);
same(missedWindow.trace.skills.map(list=>list.length),[1,1],'A corner window 75 seconds after the first activation still falls inside the post-effect cooldown');
repeatRequest.seed=80;
const repeated=api.run_field(repeatRequest);check(!repeated.error,repeated.error||'Repeat-activation field scenario completes');
const activations=repeated.trace.skills.find(list=>list.filter(skill=>skill.id==='200331').length>1);
check(activations?.length>=2,'A later sampled corner can activate Professor of Curvature again after cooldown');
check(activations[1].start-activations[0].end>=72-1e-9,'Professor of Curvature waits its full 72-second cooldown after its previous effect ends');
check(activations[1].position>activations[0].position&&activations[1].activation_context.cooldown_base===30,'The second activation has its own measured position and source cooldown');

// 564 may force a learned gold even after its normal activation lottery failed.
// Keeping only pending skills incorrectly erases failed starting-gate golds.
const forceRequest=structuredClone(repeatRequest);forceRequest.seed=1;forceRequest.course.race_options.skill_wisdom_check=true;
forceRequest.roster=forceRequest.roster.map(r=>({...r,skills:['910071','200431'],wisdom:300}));
const forced=api.run_field(forceRequest);check(!forced.error,forced.error||'Forced failed-lottery gold scenario completes');
const lateGold=forced.trace.skills.flat().find(skill=>skill.id==='200431'&&skill.activation_context.forced_by==='910071'&&skill.activation_context.wit_eligible===false);
check(lateGold?.start>0,'564 preserves the forced-activation exception for a Wit-failed Concentration');
check(forced.events.some(event=>event.skill_id==='200431'&&event.activation_context?.forced_by==='910071'),'The event log explains forced activation instead of falsely presenting an ordinary trigger');
console.log(`PASS ${checks} independent field trigger-audit checks.`);
