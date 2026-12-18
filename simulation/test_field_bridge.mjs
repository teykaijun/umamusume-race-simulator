/** Public field API boundaries, catalog consistency and data-only update coverage. */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {inspectFieldSkillDefinition} from './field_support.mjs';
import {inspectFieldCooldown,fieldDefinition} from './field_cooldowns.mjs';

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const read=file=>JSON.parse(fs.readFileSync(path.join(root,file),'utf8'));
let checks=0;
const check=(ok,message)=>{checks++;assert.ok(ok,message);};
const load=region=>{const ctx={console};vm.runInNewContext(fs.readFileSync(path.join(root,`simulation/umalator_${region}.js`),'utf8'),ctx);return ctx.UmalatorBridge;};
const clone=value=>JSON.parse(JSON.stringify(value));
const base={id:0,name:'Test A',color:'#55ddd4',hair:'#87684d',strategy:1,speed:1200,stamina:1000,power:1100,guts:600,wisdom:1000,mood:2,distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:[]};
for(const region of ['global','jp']) {
  const bridge=load(region),catalog=read(`data/catalog_${region}.json`);
  const request={roster:[base,{...base,id:1,name:'Test B',strategy:0}],course:{...catalog.courses[0],race_options:{simulation_mode:'field'}},condition:'Good',seed:1729};
  check(bridge.info().modes.includes('field'),'API advertises shared field');
  const field=clone(bridge.run_once(request));
  check(!field.error,field.error||'Field dispatch');
  check(field.metadata.mode==='field','Metadata identifies field calculation');
  check(field.results.length===2&&field.trace.p.length===2,'Actual field roster is authoritative');
  check(field.metadata.data_revision===bridge.info().data_revision,'Replay records data revision');
  const direct=clone(bridge.run_field(request));
  check(JSON.stringify(direct)===JSON.stringify(field),'Explicit field API and run_once dispatch agree');
  const rankAssumptions=clone(request);
  rankAssumptions.course.race_options={simulation_mode:'field',num_umas:18,order_min:18,order_max:18};
  const live=clone(bridge.run_field(rankAssumptions));
  check(!live.error&&JSON.stringify(live.trace)===JSON.stringify(field.trace),'Legacy rank/field-size assumptions do not override actual field');
  for(const mutate of [r=>r.roster=[],r=>r.roster=[base],r=>r.roster=Array.from({length:19},(_,i)=>({...base,id:i})),r=>r.roster[1].id=0,r=>r.roster[1].speed=NaN,r=>r.roster[0].skills=['not-a-skill'],r=>r.roster[0].name='',r=>r.course.region=region==='global'?'jp':'global',r=>r.course.race_options.simulation_mode='invalid',r=>r.seed=-1,r=>r.roster[0].team_id=-1,r=>r.roster[0].fan_count=1.5,r=>r.roster[0].training_wins=1000,r=>r.roster[0].popularity=0]) {
    const invalid=clone(request);mutate(invalid);
    check(!!bridge.run_field(invalid).error,'Malformed field request fails visibly');
  }
  const pair=clone(request);pair.course.race_options={simulation_mode:'comparison'};
  const original=clone(pair);delete original.course.race_options.simulation_mode;
  check(JSON.stringify(bridge.run_once(pair))===JSON.stringify(bridge.run_once(original)),'Explicit comparison preserves legacy output');
  const tooMany=clone(pair);tooMany.roster.push({...base,id:2,name:'Test C'});
  check(!!bridge.run_once(tooMany).error,'Comparison never silently drops extra runners');
  const baseline=read(`data/skill-update-baseline_${region}.json`),skills=baseline.skills;
  for(const entry of catalog.skills) {
    const cooldown=inspectFieldCooldown(entry.id,skills[entry.id],region);
    const audit=inspectFieldSkillDefinition(cooldown.compatible?fieldDefinition(entry.id,skills[entry.id],region):skills[entry.id],undefined,region);
    check(entry.field_supported===(audit.supported&&entry.available&&cooldown.compatible),`Catalog and field gate agree for ${region}:${entry.id}`);
    check(entry.supported===(entry.comparison_supported||entry.field_supported),`Mode union for ${entry.id}`);
  }
  const available=catalog.skills.filter(s=>s.available);
  check(available.every(s=>s.field_supported),'Every bundled available Global definition has field coverage');
  const fieldOnly=available.find(s=>!s.comparison_supported&&!s.unique&&!s.evolution);
  check(!!fieldOnly,'Field-only mechanics remain distinguished from paired solver coverage');
  const supported=clone(request);supported.roster[0].skills=[fieldOnly.id];
  check(!bridge.run_field(supported).error,'Field-only skill executes through public API');
  supported.course.race_options.simulation_mode='comparison';
  check(!!bridge.run_once(supported).error,'Paired comparison does not silently ignore field-only effects');
  const pack={schema_version:1,region,source_revision:baseline.revision,engine_revision:baseline.engine_revision,skills:baseline.skills,names:baseline.names,meta:baseline.meta,outfits:baseline.outfits,unavailable:baseline.unavailable};
  const updated=load(region),installed=clone(updated.install_data_pack(pack));
  check(installed.ok,'Existing validated data pack installs with field mode');
  const installedSkill=installed.catalog.skills.find(s=>s.id===fieldOnly.id);
  check(installedSkill.field_supported&&!installedSkill.comparison_supported,'Downloaded catalog retains mode-specific eligibility');
  check(JSON.stringify(updated.run_field(request))===JSON.stringify(field),'Equivalent data pack reproduces bundled field trace');
  check(!updated.install_data_pack(pack).ok,'Active field runtime cannot change its skill data');
  // Data-only updates can introduce unknown mechanics. They must remain visibly
  // unsupported without weakening the full coverage of the current snapshot.
  for(const mutation of [s=>s.alternatives[0].effects[0].type=999,
    s=>s.alternatives[0].effects[0].scaling=999,
    s=>s.alternatives[0].durationScaling=6,
    s=>s.alternatives[0].condition='unreviewed_future_condition==1']) {
    const future=clone(pack),id='777001';future.source_revision='1'.repeat(40);
    future.skills[id]=clone(future.skills['200332']);mutation(future.skills[id]);
    future.meta[id]={groupId:'77700',iconId:'20011',baseCost:100,order:1};future.names[id]=['Future test skill'];
    const runtime=load(region),installation=clone(runtime.install_data_pack(future));
    check(installation.ok,installation.error||'Future data remains readable');
    check(!installation.catalog.skills.find(s=>s.id===id).field_supported,'Unknown future mechanic is not whitelisted');
    const invalid=clone(request);invalid.roster[0].skills=[id];
    check(!!runtime.run_field(invalid).error,'Unknown future mechanic fails before an invalid result');
  }
  // A new definition may use familiar formulas while its omitted cooldown is
  // unknown. Keep the data readable and paired mode available, but never apply
  // the previous field timing to a new or changed definition silently.
  for(const id of ['777001','200332']) {
    const changed=clone(pack);changed.source_revision='2'.repeat(40);
    changed.skills[id]=clone(changed.skills['200332']);
    changed.skills[id].alternatives[0].effects[0].modifier=1700;
    changed.names[id]=['Cooldown review example'];
    changed.meta[id]={groupId:id==='777001'?'77700':'20033',iconId:'20011',baseCost:100,order:1};
    const runtime=load(region),installation=clone(runtime.install_data_pack(changed));
    check(installation.ok,'New data remains readable without silently approving field timing');
    const entry=installation.catalog.skills.find(s=>s.id===id);
    check(entry.comparison_supported&&!entry.field_supported&&/cooldown|metadata/.test(entry.field_support_note),'Catalog distinguishes reviewed formulas from unreviewed field timing metadata');
    const unsafe=clone(request);unsafe.roster[0].skills=[id];
    check(/cooldown|metadata/.test(runtime.run_field(unsafe).error),'Unreviewed timing metadata is rejected before a field result exists');
    unsafe.course.race_options.simulation_mode='comparison';
    check(!runtime.run_once(unsafe).error,'Paired compatibility remains available for familiar data-only formulas');
  }
}
console.log(`PASS: ${checks} field bridge/catalog/update checks`);
