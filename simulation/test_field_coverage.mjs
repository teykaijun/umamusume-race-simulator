/** Execute every bundled available Global definition through the public API.
 * Setup exclusions are tested separately with an in-memory test-only outfit pack;
 * production data and availability are never edited. Execution is not a claim
 * that every conditional skill activates in this finite set of race scenarios.
 * node simulation/test_field_coverage.mjs [--output builds/...json]
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {Worker,isMainThread,parentPort,workerData} from 'node:worker_threads';
import {buildBundle} from './build.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const read=file=>JSON.parse(fs.readFileSync(path.join(root,file),'utf8'));
const region=process.argv.includes('--region')?process.argv[process.argv.indexOf('--region')+1]:'global';
if(!['global','jp'].includes(region))throw Error('Choose --region global or jp.');
const bundle=fs.readFileSync(path.join(root,`simulation/umalator_${region}.js`),'utf8');
const load=()=>{const ctx={console};vm.runInNewContext(bundle,ctx);return ctx.UmalatorBridge;};
const catalog=read(`data/catalog_${region}.json`),baseline=read(`data/skill-update-baseline_${region}.json`);
const available=catalog.skills.filter(s=>s.available).sort((a,b)=>Number(a.id)-Number(b.id));
const jobsAt=process.argv.indexOf('--jobs');
const jobs=jobsAt<0?1:Number(process.argv[jobsAt+1]);
if(!Number.isInteger(jobs)||jobs<1||jobs>16)throw new Error('Choose 1–16 census workers.');
const assigned=workerData?available.filter((_,i)=>i%jobs===workerData.index):available;
const uniqueId=(outfit,stars)=>String(10000*(1+9*Number(stars>2))+10000*(Number(outfit.slice(-2))-1)+Number(outfit.slice(1,-2))*10+1);
const outfits=[];
for(const character of Object.values(baseline.outfits))for(const [id,raw] of Object.entries(character.outfits))
  for(const stars of [1,2,3,4,5])if(stars>=(typeof raw==='object'?raw.rarity:1))
    outfits.push({id,stars,skill:uniqueId(id,stars),available:!baseline.unavailable.outfits.includes(id)});
const testPack={schema_version:1,region,source_revision:baseline.revision,engine_revision:baseline.engine_revision,
  skills:baseline.skills,names:baseline.names,meta:baseline.meta,outfits:structuredClone(baseline.outfits),
  unavailable:{skills:baseline.unavailable.skills.slice(),outfits:[]}};
const exclusions=[];
for(const skill of available.filter(s=>s.unique)) {
  let outfit=outfits.find(o=>o.skill===skill.id);
  if(!outfit) {
    if(region==='jp'&&Number(skill.id)>=1000000) {
      // Legendary NPC-only skills cannot be represented by a legal six-digit
      // player outfit. Exercise their effects through the internal test probe;
      // public ownership validation must still reject them for player builds.
      outfit={id:'',stars:3,skill:skill.id,available:false,synthetic:true,internal:true};outfits.push(outfit);
    } else {
    // Two available NPC unique records have no selectable outfit. Construct only
    // the structural test identity required by the public unique-equipping rule.
    const id=Number(skill.id),character=String(1000+Math.floor((id%10000)/10));
    const suffix=String(Math.floor((id-100000)/10000)+1).padStart(2,'0');
    const outfitId=character+suffix;
    if(!testPack.outfits[character])testPack.outfits[character]={name:['Coverage fixture'],outfits:{}};
    testPack.outfits[character].outfits[outfitId]='Test-only NPC identity';
    outfit={id:outfitId,stars:3,skill:skill.id,available:false,synthetic:true};outfits.push(outfit);
    }
  }
  if(!outfit.available)exclusions.push({id:skill.id,name:skill.name,outfit:outfit.id,
    reason:outfit.synthetic?'No selectable outfit exists for this unique record.':'Matching outfit is unavailable in the committed snapshot.',
    test_override:outfit.internal?'Internal field probe for NPC-only skill; public API must reject player equip.':outfit.synthetic?'Synthetic in-memory outfit identity only.':'In-memory outfit availability only.'});
}
const normal=load(),fixture=load(),installed=fixture.install_data_pack(testPack);
if(!installed.ok)throw new Error(`Coverage test pack: ${installed.error}`);
const excludedIds=new Set(exclusions.map(s=>s.id));
let npcProbe=null;
if((!isMainThread||jobs===1)&&assigned.some(skill=>outfits.some(o=>o.internal&&o.skill===skill.id))) {
  const output=path.join(root,'builds',`coverage-jp-npc-probe-${workerData?.index??0}.js`);
  await buildBundle(path.join(root,'simulation/test_field_probe.ts'),output,'jp','NPCProbe');
  const ctx={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),ctx);npcProbe=ctx.NPCProbe;
}
const base={name:'Coverage',color:'#55ddd4',hair:'#87684d',strategy:1,speed:1150,stamina:1000,power:1100,
  guts:600,wisdom:700,mood:2,distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',
  outfit_id:'',star_count:3,unique_level:1,skills:[],team_id:0,training_wins:30,fan_count:180000,popularity:1};
function courseFor(definition) {
  const condition=definition.alternatives.map(a=>(a.precondition||'')+'&'+a.condition).join('@');
  const want={};for(const key of ['distance_type','ground_type','track_id','rotation']) {
    const match=condition.match(new RegExp(`\\b${key}==([0-9]+)`));if(match)want[key]=Number(match[1]);
  }
  return catalog.courses.find(c=>(!want.distance_type||c.distance_type===want.distance_type)&&
    (!want.ground_type||(['','Turf','Dirt'][want.ground_type]===c.surface))&&
    (!want.track_id||c.track_id===want.track_id)&&(!want.rotation||c.turn===want.rotation))||catalog.courses[0];
}
const rows=[],started=Date.now();
if(isMainThread&&jobs>1) {
  const shards=await Promise.all(Array.from({length:jobs},(_,index)=>new Promise((resolve,reject)=>{
    const worker=new Worker(new URL(import.meta.url),{workerData:{index},argv:process.argv.slice(2)});
    let shard;
    worker.once('message',message=>{shard=message;});
    worker.once('error',reject);
    worker.once('exit',code=>code===0&&shard?resolve(shard):reject(new Error('Coverage worker failed: '+index)));
  })));
  const hash=createHash('sha256').update(bundle).digest('hex');
  for(const shard of shards) {
    if(shard.hash!==hash)throw new Error('A bundle changed during the census.');
    rows.push(...shard.rows);
  }
  rows.sort((a,b)=>Number(a.id)-Number(b.id));
  if(rows.length!==available.length||!rows.every((r,i)=>r.id===available[i].id))throw new Error('Incomplete census.');
} else for(const skill of assigned) {
  const definition=baseline.skills[skill.id],condition=definition.alternatives.map(a=>a.condition).join('@');
  const style=Number(condition.match(/\brunning_style==([1-5])/)?.[1]||2)-1;
  const owner={...base,id:0,strategy:style,skills:[skill.id]};
  if(skill.unique){const outfit=outfits.find(o=>o.skill===skill.id);owner.outfit_id=outfit.id;owner.star_count=outfit.stars;}
  if(skill.evolution)owner.outfit_id=skill.evolution_outfit_id;
  const peers=Array.from({length:8},(_,i)=>({...base,id:i+1,name:`Peer ${i+1}`,strategy:i%4,
    speed:950+i*55,stamina:850+i*35,wisdom:300+i*60,popularity:i+2,skills:[]}));
  const request={roster:[owner,...peers],course:{...courseFor(definition),race_options:{simulation_mode:'field',skill_wisdom_check:false,
    ...(region==='jp'&&skill.field_required_features.includes('jp_full_throttle_upper')?{jp_full_throttle_upper:true}:{})}},
    condition:'Good',seed:23456+Number(skill.id)};
  const row={id:skill.id,name:skill.name,declared_supported:!!skill.field_supported,
    setup_mode:excludedIds.has(skill.id)?'test-only-outfit-pack':'production',course:request.course.id,seed:request.seed,
    public_setup_error:'',error:'',activations:0,finished:0};
  try {
    if(excludedIds.has(skill.id)) {
      const rejected=normal.run_field(request);row.public_setup_error=rejected.error||'';
      if(!row.public_setup_error)throw new Error('Expected production outfit restriction was not enforced.');
    }
    const result=outfits.find(o=>o.skill===skill.id)?.internal?npcProbe.reverseField(request,false):(excludedIds.has(skill.id)?fixture:normal).run_field(request);
    if(result.error)throw new Error(result.error);
    row.finished=result.results.length;
    if(row.finished!==9||result.results.some(r=>!Number.isFinite(r.finish_time)))throw new Error('Non-finite or incomplete race result.');
    row.activations=(result.trace.skills?.[0]||[]).filter(s=>String(s.id??s.skill_id??s.skillId)===skill.id).length;
    // Event representation is the canonical fallback for instant/green skills.
    const events=(result.events||[]).filter(e=>e.runner_id===0&&String(e.skill_id??e.id)===skill.id);
    if(events.length>row.activations)row.activations=events.length;
  } catch(error){row.error=String(error.message||error);console.log(`FAIL ${skill.id}: ${row.error}`);}
  rows.push(row);
  if(rows.length%50===0&&isMainThread)console.log(`Coverage ${rows.length}/${available.length}: ${rows.filter(r=>r.error).length} failures, ${((Date.now()-started)/1000).toFixed(1)}s`);
}
if (!isMainThread) {
  parentPort.postMessage({rows,hash:createHash('sha256').update(bundle).digest('hex')});
} else {
const report={schema:1,generated_at:new Date().toISOString(),bundle_sha256:createHash('sha256').update(bundle).digest('hex'),
  region,revision:catalog.metadata.revision,elapsed_seconds:(Date.now()-started)/1000,
  limits:'A completed race checks definition compilation/execution, not guaranteed activation. Separate focused tests assert mechanics and trigger transitions. Test-only outfit overrides do not change shipping availability.',
  counts:{available:rows.length,declared_supported:rows.filter(r=>r.declared_supported).length,
    normally_selectable:rows.length-exclusions.length,outfit_exclusions:exclusions.length,
    completed:rows.filter(r=>!r.error).length,activated:rows.filter(r=>r.activations>0).length,
    activation_events:rows.reduce((n,r)=>n+r.activations,0),failed:rows.filter(r=>r.error).length},
  outfit_exclusions:exclusions,failures:rows.filter(r=>r.error),skills:rows};
const arg=process.argv.indexOf('--output'),output=path.resolve(root,arg>=0?process.argv[arg+1]:'builds/skill-coverage/execution-v0.6.0.json');
if(!output.startsWith(root+path.sep))throw new Error('Coverage report must remain in workspace.');
fs.mkdirSync(path.dirname(output),{recursive:true});fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify(report.counts,null,2));
if(report.counts.failed||report.counts.declared_supported!==report.counts.available)process.exitCode=1;
}
