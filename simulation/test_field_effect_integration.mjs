/** Independent twin-pack controls: same seed/trigger/data except one effect's
 * value. This tests solver wiring, queued recipients and team immunity, not only
 * support flags. Synthetic IDs/data stay in isolated VM contexts.
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const output=path.join(root,'builds/field-effect-integration.js');
const baseline=JSON.parse(fs.readFileSync(path.join(root,'data/skill-update-baseline_global.json'),'utf8'));
const catalog=JSON.parse(fs.readFileSync(path.join(root,'data/catalog_global.json'),'utf8'));
const clone=v=>JSON.parse(JSON.stringify(v));
let checks=0;
const check=(ok,label)=>{checks++;assert.ok(ok,label);};
const near=(a,b,tolerance,label)=>check(Math.abs(a-b)<=tolerance,`${label}: ${a} vs ${b}`);
const course=catalog.courses.find(c=>c.track_name==='Tokyo'&&c.distance===2400&&c.surface==='Turf');
const base={name:'Effects fixture',color:'#55ddd4',hair:'#87684d',strategy:0,speed:1200,stamina:1000,power:1100,
  guts:600,wisdom:1000,mood:0,distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',
  outfit_id:'',star_count:3,unique_level:1,skills:[],team_id:0};
const request={roster:[{...base,id:0,strategy:2},{...base,id:1},{...base,id:2}],
  course:{...course,race_options:{simulation_mode:'field',skill_wisdom_check:false,rushed:false}},condition:'Good',seed:12345};
const definition=(condition,effects,baseDuration=30000)=>({rarity:1,wisdomCheck:0,
  alternatives:[{condition,precondition:'',baseDuration,durationScaling:1,effects:effects.map(e=>({scaling:1,...e}))}]});
async function run(additions,request,mutator=null) {
  const pack={schema_version:1,region:'global',source_revision:'e'.repeat(40),engine_revision:baseline.engine_revision,
    skills:clone(baseline.skills),names:clone(baseline.names),meta:clone(baseline.meta),
    outfits:clone(baseline.outfits),unavailable:clone(baseline.unavailable)};
  for(const [id,skill] of Object.entries(additions)){
    pack.skills[id]=clone(skill);pack.names[id]=['Controlled '+id];pack.meta[id]={groupId:id,iconId:'20011',baseCost:100,order:1};
  }
  if(mutator)mutator(pack);
  const fixtures=Object.fromEntries(Object.keys(additions).map(id=>[id,pack.skills[id]]));
  await buildBundle(path.join(root,'simulation/bridge.ts'),output,'global','UmalatorBridge',{testOnlyCooldownDefinitions:fixtures});
  const code=fs.readFileSync(output,'utf8');
  const context={console};vm.runInNewContext(code,context);const api=context.UmalatorBridge;
  const installed=api.install_data_pack(pack);check(installed.ok,installed.error||'Fixture pack accepted');
  const result=clone(api.run_field(clone(request)));check(!result.error,result.error||'Field race completed');
  return result;
}
function activation(result,id,runner=0) {
  const found=result.events.find(e=>e.runner_id===runner&&e.skill_id===id);
  check(!!found,`Fixture ${id} activates for runner${runner}`);return found.time;
}
function valueAfter(result,channel,index,time,offset=0) {
  const frame=result.trace.t[index].findIndex(t=>t>=time-1e-7)+offset;
  check(frame>=0&&frame<result.trace[channel][index].length,'Sample exists after effect');
  return result.trace[channel][index][frame];
}
const hpId='777101',speedId='777102';
const hpDef=definition('distance_rate>=30&running_style_count_nige_otherself>=1',[{type:9,target:18,modifier:-100}]);
const hpRequest=clone(request);hpRequest.roster[0].skills=[hpId];
const hp=await run({[hpId]:hpDef},hpRequest),hpControl=await run({[hpId]:hpDef},hpRequest,p=>p.skills[hpId].alternatives[0].effects[0].modifier=0);
const hpAt=activation(hp,hpId);
for(const i of [1,2])near(valueAfter(hpControl,'hp',i,hpAt)-valueAfter(hp,'hp',i,hpAt),hp.trace.max_hp[i]*.01,.01,'Actual enemy recipient loses1% maxHP');
near(valueAfter(hpControl,'hp',0,hpAt),valueAfter(hp,'hp',0,hpAt),1e-8,'Owner does not receive opponent HP debuff');
check(hp.trace.skills[1].length===0&&hp.trace.skills[2].length===0,'Received debuff is not counted as target-owned skill');
const teamRequest=clone(hpRequest);teamRequest.roster[0].team_id=2;teamRequest.roster[1].team_id=2;teamRequest.roster[2].team_id=3;
const team=await run({[hpId]:hpDef},teamRequest),teamControl=await run({[hpId]:hpDef},teamRequest,p=>p.skills[hpId].alternatives[0].effects[0].modifier=0);
const teamAt=activation(team,hpId);
near(valueAfter(teamControl,'hp',1,teamAt),valueAfter(team,'hp',1,teamAt),1e-8,'Allied runner immune to queued HP debuff');
near(valueAfter(teamControl,'hp',2,teamAt)-valueAfter(team,'hp',2,teamAt),team.trace.max_hp[2]*.01,.01,'Different positive team remains enemy');
const speedDef=definition('distance_rate>=30&running_style_count_nige_otherself>=1',[{type:21,target:18,modifier:-2500}]);
const speedRequest=clone(request);speedRequest.roster[0].skills=[speedId];
const speed=await run({[speedId]:speedDef},speedRequest),speedControl=await run({[speedId]:speedDef},speedRequest,p=>p.skills[speedId].alternatives[0].effects[0].modifier=0);
const speedAt=activation(speed,speedId);
const casterTrace=speed.trace.skills[0].find(skill=>skill.id===speedId);
near(casterTrace.end-casterTrace.start,3*course.distance/1000,1e-6,'The caster timeline includes the full duration of an opponents-only speed debuff');
for(const i of [1,2])near(valueAfter(speedControl,'v',i,speedAt,1)-valueAfter(speed,'v',i,speedAt,1),.25,.00001,'Queued current-speed debuff affects actual velocity');
const runawayRequest=clone(request);runawayRequest.roster[0].strategy=0;runawayRequest.roster[0].skills=['202051'];
const runaway=await run({},runawayRequest),plainRequest=clone(runawayRequest);plainRequest.roster[0].skills=[];
const plain=await run({},plainRequest);activation(runaway,'202051');
near(plain.trace.max_hp[0],2400+.8*.95*1000,1e-8,'Front-runner stamina coefficient');
near(runaway.trace.max_hp[0],2400+.8*.86*1000,1e-8,'Runaway changed stamina coefficient before HP initialization');
check(runaway.trace.v[0].some((v,i)=>Math.abs(v-(plain.trace.v[0][i]??v))>.1),'Runaway changes actual speed/pacing');
const healId='777110',catchId='777111';
const healDef=definition('distance_rate>=30',[{type:9,target:1,modifier:500}],0);
const catchDef=definition('distance_rate>=20&is_other_character_activate_advantage_skill==9',[{type:21,target:23,modifier:-2500}]);
const recoveryRequest=clone(request);recoveryRequest.roster[0].skills=[catchId];recoveryRequest.roster[1].skills=[healId];
const recovery=await run({[healId]:healDef,[catchId]:catchDef},recoveryRequest);
const recoveryControl=await run({[healId]:healDef,[catchId]:catchDef},recoveryRequest,p=>p.skills[catchId].alternatives[0].effects[0].modifier=0);
const healAt=activation(recovery,healId,1),catchAt=activation(recovery,catchId);
check(catchAt>=healAt&&catchAt-healAt<=1/15+1e-6,'Target23 responds only after actual recovery pulse');
near(valueAfter(recoveryControl,'v',1,catchAt,1)-valueAfter(recovery,'v',1,catchAt,1),.25,.00001,'Healing runner receives target23 debuff');
near(valueAfter(recoveryControl,'v',2,catchAt,1),valueAfter(recovery,'v',2,catchAt,1),1e-8,'Non-healing runner is not target23 recipient');
check(!recovery.trace.skills[1].some(s=>s.id===catchId),'Received recovery-trigger debuff does not create false activation');
console.log(`PASS: ${checks} independent field-effect integration checks`);
