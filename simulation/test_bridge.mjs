import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {inspectSkillDefinition,describeAlternative,isAssumedCondition} from './skill_semantics.mjs';
import {validateDataPack} from './skill_data_pack.mjs';
const here=path.dirname(fileURLToPath(import.meta.url));
const root=path.resolve(here,'..');
const golden=[];
let checks=0;
function check(value,message){checks++;assert.ok(value,message);}
const bundlePaths={};
for(const region of ['global','jp']){
 bundlePaths[region]=path.join(here,`umalator_${region}.js`);
 if(process.argv.includes('--build-source')){
  bundlePaths[region]=path.join(root,'builds',`bridge-review-${region}.js`);
  const {buildBundle}=await import('./build.mjs');
  await buildBundle(path.join(here,'bridge.ts'),bundlePaths[region],region);
 }
}
function load(region){const context={console};vm.runInNewContext(fs.readFileSync(bundlePaths[region],'utf8'),context);return context.UmalatorBridge;}
function snapshot(result){return JSON.parse(JSON.stringify(result));}
const provenance=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator-provenance.json'),'utf8'));
const knownConditions=new Set(['always','phase_random']);
const example={rarity:1,wisdomCheck:1,alternatives:[{baseDuration:30000,condition:'always==1',precondition:'',effects:[{type:27,target:1,modifier:1500,scaling:1}]}]};
for(const [kind,value] of [['type',999],['target',11],['target',22],['target',999],['scaling',99]]){
 const skill=structuredClone(example);skill.alternatives[0].effects[0][kind]=value;
 check(inspectSkillDefinition(skill,knownConditions).errors.length>0,`Unknown or unsupported ${kind} ${value} cannot silently simulate`);
}
for(const scaling of [4,6,99]){
 const skill=structuredClone(example);skill.alternatives[0].durationScaling=scaling;
 check(inspectSkillDefinition(skill,knownConditions).errors.length>0,`Duration rule ${scaling} cannot fall back to1x`);
}
for(const name of ['blocked_front_continuetime','blocked_side_continuetime','order','order_rate','popularity','is_move_lane'])check(isAssumedCondition(name),`${name} must not be labeled exact`);
const conditionSource=fs.readFileSync(path.join(root,'third_party/umalator/uma-skill-tools/ActivationConditions.ts'),'utf8');
const conditionDefinitions=[...conditionSource.slice(conditionSource.indexOf('export const Conditions:')).matchAll(/^\t([a-zA-Z_][\w]*):\s*([^\r\n]*)/gm)];
for(const definition of conditionDefinitions.filter(match=>/noop/.test(match[2])&&match[1]!=='always'))
 check(isAssumedCondition(definition[1]),`Every source noop predicate must stay labeled approximate: ${definition[1]}`);
check(!isAssumedCondition('is_finalcorner')&&!isAssumedCondition('always'),'Actual geometry and always predicates are not mislabeled as field assumptions');
const read=file=>JSON.parse(fs.readFileSync(path.join(root,file),'utf8'));
const currentGlobal=read('third_party/umalator/umalator-global/skill_data.json');
check(describeAlternative(currentGlobal['202031'].alternatives[0]).includes('0% / 2% / 4%'),'Nothing Ventured displays its actual reference cost outcomes, not100%');
check(!describeAlternative(currentGlobal['202031'].alternatives[0]).includes('100%'),'Unscaled raw cost must not be shown as actual cost');
check(describeAlternative(currentGlobal['200431'].alternatives[0]).includes('×0.4'),'Concentration multiplies start delay');
check(describeAlternative(currentGlobal['202141'].alternatives[0]).includes('Set start delay to 0.085 s'),'Set-delay effect is not additive');
check(!describeAlternative(currentGlobal['202141'].alternatives[0]).includes('-0.0001'),'Instant effects do not show sentinel negative duration');
check(describeAlternative(currentGlobal['200332'].alternatives[0]).includes('course distance in km'),'Timed skill duration states its course scaling');
const base={id:0,name:'Build A',color:'#55ddd4',hair:'#87684d',strategy:1,speed:1200,stamina:1000,power:1100,guts:600,wisdom:1000,mood:2,distance_aptitude:'S',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:[]};
for(const region of ['global','jp']){
 const bridge=load(region),catalog=JSON.parse(fs.readFileSync(path.join(root,`data/catalog_${region}.json`),'utf8'));
 const course=catalog.courses.find(c=>c.track_name==='Tokyo'&&c.distance===2400&&c.surface==='Turf');
 check(!!course,'Tokyo 2400 course exists');
 const request={roster:[base,{...base,id:1,name:'Build B',speed:1100}],course,condition:'Good',seed:12345,count:12};
 const directory=region==='global'?'umalator-global/':'',dataDirectory=region==='global'?directory:'uma-skill-tools/data/';
 const pack={schema_version:1,region,source_revision:provenance.commit,engine_revision:provenance.commit,
  skills:read(`third_party/umalator/${dataDirectory}skill_data.json`),names:read(`third_party/umalator/${dataDirectory}skillnames.json`),
  meta:read(`third_party/umalator/${directory}skill_meta.json`),outfits:read(`third_party/umalator/${directory}umas.json`),
  unavailable:region==='global'?read('third_party/umalator/umalator-global/not-in-game.json'):{skills:[],outfits:[]}};
 check(Object.keys(validateDataPack(pack,region,provenance.commit).skills).length===catalog.skills.length,'Current regional snapshot and reviewed balance changes pass strict JSON validation');
 const invalidMutations=[
  p=>p.code='alert(1)',p=>p.courses={},p=>p.schema_version=2,p=>p.region=region==='global'?'jp':'global',
  p=>p.engine_revision='0'.repeat(40),p=>p.source_revision='main',p=>p.skills['200332'].alternatives[0].effects[0].formula='arbitrary',
  p=>p.skills['200332'].alternatives[0].condition='always==1;globalThis.x=1',p=>delete p.meta['200332'],
  p=>p.skills['200332'].alternatives[0].effects[0].modifier='1500',p=>p.names['200332']=['x'.repeat(513)],
  p=>p.skills['200332'].alternatives[0].effects.push(...Array(13).fill({type:27,target:1,modifier:1})),
  p=>p.unavailable.skills=['200332','200332']];
 for(const mutate of invalidMutations){
  const badPack=structuredClone(pack);mutate(badPack);
  check(!load(region).install_data_pack(badPack).ok,'Malformed data pack is rejected before installation');
 }
 const installed=load(region),installedCatalog=snapshot(installed.install_data_pack(pack));
 check(installedCatalog.ok,installedCatalog.error);
 check(installedCatalog.catalog.skills.length===catalog.skills.length,'Runtime-generated catalog contains the exact installed records');
 check(JSON.stringify(installedCatalog.catalog.skills)===JSON.stringify(catalog.skills),'Runtime and bundled catalog skills match; regenerate catalogs after semantics edits');
 check(JSON.stringify(installedCatalog.catalog.courses)===JSON.stringify(catalog.courses),'Runtime and bundled course rows match');
 const modified=structuredClone(pack);modified.source_revision='1'.repeat(40);
 modified.skills['777001']=structuredClone(modified.skills['200332']);modified.skills['777001'].wisdomCheck=0;
 modified.skills['777001'].alternatives[0].effects[0].modifier=4500;
 modified.names['777001']=['Data pack speed skill'];modified.meta['777001']={groupId:'77700',iconId:'20011',baseCost:100,order:1};
 modified.skills['777002']=structuredClone(modified.skills['777001']);modified.skills['777002'].alternatives[0].effects[0].type=999;
 modified.names['777002']=['Future effect'];modified.meta['777002']={groupId:'77701',iconId:'20011',baseCost:100,order:2};
 modified.outfits['1001'].outfits['100199']='[Data pack outfit]';
 const newBridge=load(region),newCatalog=snapshot(newBridge.install_data_pack(modified));
 check(newCatalog.ok,newCatalog.error);
 check(newCatalog.catalog.skills.find(s=>s.id==='777001').supported,'Known mechanics in newly installed skill are usable');
 check(!newCatalog.catalog.skills.find(s=>s.id==='777002').supported,'New unknown effect remains visible but unsupported');
 const invalidAfterInstall=structuredClone(pack);invalidAfterInstall.code='no';
 check(!newBridge.install_data_pack(invalidAfterInstall).ok&&newBridge.info().data_revision==='1'.repeat(40),'Failed install preserves previously validated data revision');
 modified.skills['777001'].alternatives[0].effects[0].modifier=-99999;
 const newRequest=structuredClone(request);newRequest.roster[0].skills=['777001'];newRequest.roster[0].outfit_id='100199';
 const newRun=snapshot(newBridge.run_once(newRequest));check(!newRun.error,newRun.error);
 check(newRun.events.some(e=>e.text==='Data pack speed skill activated'),'Imported solver, skill-family map and event names all use the new data');
 check(newRun.bashin<0,'Caller mutation cannot change the installed speed effect into a slowdown');
 check(newRun.metadata.data_revision==='1'.repeat(40)&&newRun.metadata.commit===provenance.commit,'Data and engine revisions remain distinct');
 check(!newBridge.install_data_pack(pack).ok,'Data cannot change in a runtime after comparison has begun');
 newRequest.roster[0].skills=['777002'];
 check(/Unsupported effects/.test(newBridge.run_once(newRequest).error),'Unsupported installed effect is rejected by native comparison gate');
 if(region==='global'){
  const guaranteed=structuredClone(request);guaranteed.roster[0].skills=['777001'];guaranteed.roster[0].wisdom=1;
  for(const seed of [2,5,17]){
   guaranteed.seed=seed;
   check(newBridge.run_once(guaranteed).trace.skills[0].some(s=>s.id==='777001'),'Global lottery patch reads installed skill flag through the shared JSON object');
  }
 }
 const once=snapshot(bridge.run_once(request));
 check(!once.error,once.error);
 check(once.results.length===2,'Two actual results');
 check(once.trace.t[0].length>1000,'Real 15Hz trace');
 check(once.bashin<0,'More speed improves matching build');
 check(once.results[0].id===0,'Margin agrees with result order');
 check(once.results.every(r=>Number.isFinite(r.finish_time)&&r.finish_time>0),'Finite finish times');
 assert.deepEqual(once,snapshot(bridge.run_once(request)));checks++;
 const batch=snapshot(bridge.run_batch(request));
 check(!batch.error,batch.error);
 check(batch.summary.sample_count===12&&batch.summary.margins.length===12,'Real comparison samples');
 check(batch.rows.reduce((s,r)=>s+r.wins,0)+batch.summary.ties===12,'Comparison counts partition trials');
 check(batch.rows.every(r=>r.mean_time>0&&Number.isFinite(r.mean_time)),'Actual measured mean times');
 const skillRequest=structuredClone(request);
 skillRequest.roster[0].skills=['200332','200352']; // Corner Adept and Corner Recovery.
 const skillRun=snapshot(bridge.run_once(skillRequest));
 check(!skillRun.error,skillRun.error);
 check(skillRun.trace.skills[0].length>0,'Actual selected skills activate');
 const recovery=skillRun.trace.skills[0].find(s=>s.id==='200352');
 check(!!recovery,'Regression fixture activates recovery');
 check(recovery.end===recovery.start,'Instant recovery must not use absolute activation time as duration');
 const recoveredFrame=skillRun.trace.hp[0].findIndex((hp,i)=>i>0&&hp>skillRun.trace.hp[0][i-1]);
 check(recoveredFrame>=0&&Math.abs(recovery.start-skillRun.trace.t[0][recoveredFrame])<1e-10,'Recovery event time matches the actual HP gain frame');
 const bad=structuredClone(request);bad.roster[0].skills=['missing'];
 check(!!bridge.run_once(bad).error,'Unknown skill is rejected');
 bad.roster[0].skills=['202051'];
 check(!!bridge.run_once(bad).error,'Unimplemented effect is rejected');
 if(region==='global'){bad.roster[0].skills=['100631'];check(/not available/.test(bridge.run_once(bad).error),'Unavailable Global skill rejected before ownership validation');}
 const wrongGrade=structuredClone(request);wrongGrade.course.race_options={grade:200};
 check(!!bridge.run_once(wrongGrade).error,'Ignored grade override rejected');
 const fractional=structuredClone(request);fractional.roster[0].mood=0.5;
 check(!!bridge.run_once(fractional).error,'Fractional enum rejected');
 const coercedAptitude=structuredClone(request);coercedAptitude.roster[0].surface_aptitude=['A'];
 check(/Invalid surface_aptitude/.test(bridge.run_once(coercedAptitude).error),'Array aptitude must not pass string coercion and reach malformed source physics');
 const wrongUnique=structuredClone(request);wrongUnique.roster[0].skills=['100011'];
 check(!!bridge.run_once(wrongUnique).error,'Native unique/outfit mismatch rejected');
 wrongUnique.roster[0].outfit_id='100101';wrongUnique.roster[0].star_count=2;
 check(!!bridge.run_once(wrongUnique).error,'Native unique/star mismatch rejected');
 const duplicate=structuredClone(request);duplicate.roster[0].skills=['200332','200331'];
 check(!!bridge.run_once(duplicate).error,'Mutually exclusive skill versions rejected');
 const debuffUpgrade=structuredClone(request);debuffUpgrade.roster[0].skills=['201011','201012'];
 check(/mutually exclusive/.test(bridge.run_once(debuffUpgrade).error),'A single build cannot stack gold and white versions of the same debuff');
 debuffUpgrade.roster[0].skills=['201012','201082'];
 check(!bridge.run_once(debuffUpgrade).error,'Distinct debuff families remain valid on one build');
 const evolutionCase=structuredClone(request);
 const specialWeek=evolutionCase.roster[0];
 specialWeek.outfit_id='100101';
 for(const parent of ['201351','201352']){
   specialWeek.skills=[parent,'100101111'];
   for(const run of [bridge.run_once,bridge.run_field]){
     check(/mutually exclusive/.test(run(evolutionCase).error),'Gourmand or its white version cannot stack with the Special Week evolution in either mode');
   }
 }
 specialWeek.outfit_id='100201';specialWeek.skills=['100101111'];
 check(/different outfit/.test(bridge.run_field(evolutionCase).error),'Outfit-specific evolution rejects another costume');
 specialWeek.outfit_id='100101';evolutionCase.course.race_options={skill_wisdom_check:false};
 const evolutionRace=bridge.run_field(evolutionCase);
 check(!evolutionRace.error,evolutionRace.error);
 check(evolutionRace.trace.skills[0].some(s=>s.id==='100101111')&&!evolutionRace.trace.skills[0].some(s=>s.id==='201351'),'Only the learned evolved ID fires in the shared race');
 const indexed=new Map(catalog.skills.map(skill=>[skill.id,skill]));
 const conditionalEffects=['100531','110211','110351','900531','910211','910351'];
 const goddessSkills=['210261','210262','210271','210272','210281','210282'];
 for(const id of [...conditionalEffects,...goddessSkills]){
   const skill=indexed.get(id);
   check(skill.field_supported&&!skill.comparison_supported,'Catalog directs live follow-up and skill-count bonuses to the shared field: '+id);
   const solo=structuredClone(request);
   solo.roster[0].skills=[id];
   if(skill.unique)solo.roster[0].outfit_id=catalog.outfits.find(o=>o.unique_skill_id===id).id;
   const reason=conditionalEffects.includes(id)?/follow-up/:/scaling/;
   check(reason.test(bridge.run_once(solo).error)&&reason.test(bridge.run_batch(solo).error),'Single and batch comparison both explain unsupported behavior: '+id);
 }
 for(const evolved of catalog.skills.filter(s=>s.available&&s.evolution)){
   const parent=indexed.get(evolved.evolution_parent_id);
   check(parent&&parent.group_id===evolved.group_id,'Every available evolution uses its verified learned family: '+evolved.id);
 }
 if(region==='global'){
   const turbo=indexed.get('106601111');
   check(turbo.name==='10000000% OUTPUT!'&&turbo.search.includes('1000% output!'),'The official title correction retains the old search alias');
   check(catalog.skills.filter(s=>s.evolution&&s.available).length===236,'236 released Global evolutions');
 }
 const wrongOutfitType=structuredClone(request);wrongOutfitType.roster[0].outfit_id=100101;
 check(/Outfit ID/.test(bridge.run_once(wrongOutfitType).error),'Non-string outfit IDs are not silently coerced');
 if(region==='global'){
  const insufficientStars=structuredClone(request);insufficientStars.roster[0].outfit_id='100101';insufficientStars.roster[0].star_count=2;
  check(/stars for this outfit/.test(bridge.run_once(insufficientStars).error),'Known natural three-star outfit rejects two stars even without a unique equipped');
 }
 const duplicatedId=structuredClone(request);duplicatedId.roster[1].id=duplicatedId.roster[0].id;
 check(!!bridge.run_once(duplicatedId).error,'Duplicate build IDs cannot corrupt mapped final states');
 const incorrectCourse=structuredClone(request);incorrectCourse.course.distance+=200;
 check(!!bridge.run_once(incorrectCourse).error,'Visual distance must agree with source course physics');
 incorrectCourse.course={id:'999999',region};
 check(/Course not found/.test(bridge.run_once(incorrectCourse).error),'Unknown course returns actionable validation error');
 incorrectCourse.course={...course,region:region==='jp'?'global':'jp'};
 check(!!bridge.run_once(incorrectCourse).error,'Course cannot use the wrong region bundle');
 for(const patch of [{id:'999999'},{surface:'Dirt'},{clockwise:!course.clockwise}]){
  incorrectCourse.course={...course,...patch};
  check(!!bridge.run_once(incorrectCourse).error,'Displayed course identity, surface and direction must match simulated data');
 }
 incorrectCourse.course={upstream_id:[course.id],region};
 check(/Course ID/.test(bridge.run_once(incorrectCourse).error),'Array course ID is not coerced into a valid physics course');
 for(const race_options of [{rushed:'false'},{position_keep:'none'},[]]){
  const invalidOptions=structuredClone(request);invalidOptions.course.race_options=race_options;
  check(!!bridge.run_once(invalidOptions).error,'Malformed option cannot silently select another model');
 }
 for(const condition of ['Yielding','Soft','Heavy']){
  const wet=snapshot(bridge.run_once({...request,condition}));check(!wet.error,wet.error);check(wet.results.length===2,'Each supported ground condition completes');
 }
 // Historical scenarios are retained; unmodified numerical baselines live in upstream_reference_golden.json.
 golden.push({name:`${region}-baseline`,request,once,batch});
 golden.push({name:`${region}-skills`,request:skillRequest,once:skillRun});
 const uniqueRequest=structuredClone(request);
 uniqueRequest.roster=[{...base,outfit_id:'100101',skills:['100011'],unique_level:1,speed:1800,power:1500},
  {...base,id:1,name:'Build B',outfit_id:'100101',skills:['100011'],unique_level:6,speed:1800,power:1500}];
 const uniqueRun=snapshot(bridge.run_once(uniqueRequest));
 check(!uniqueRun.error,uniqueRun.error);
 check(uniqueRun.trace.skills.every(sk=>sk.some(s=>s.id==='100011')),'Selected matching unique activates for both builds');
 check(uniqueRun.bashin>0,'Own unique level reaches upstream scaling; level6 improves over level1');
 golden.push({name:`${region}-unique-high-stats`,request:uniqueRequest,once:uniqueRun});
 const dirt=structuredClone(request);
 dirt.course=catalog.courses.find(c=>c.distance===1200&&c.surface==='Dirt');
 dirt.course.race_options={weather:3,season:4,time:3,num_umas:18,order_min:2,order_max:15,position_keep:'off',skill_wisdom_check:false,rushed:false,sync_rng:false,lead_competition:true,dueling:true,lane_movement:false};
 dirt.condition='Heavy';dirt.roster[0].strategy=4;dirt.roster[1].strategy=3;
 dirt.roster[1].surface_aptitude='B';
 const dirtRun=snapshot(bridge.run_once(dirt));check(!dirtRun.error,dirtRun.error);
 golden.push({name:`${region}-dirt-runaway-options`,request:dirt,once:dirtRun});
 const debuff=structuredClone(request);
 debuff.course=catalog.courses.find(c=>c.track_name==='Chukyo'&&c.distance===1200&&c.surface==='Turf');
 debuff.course.race_options={position_keep:'off',rushed:false,lane_movement:false};
 debuff.roster[0].strategy_aptitude='G';debuff.roster[0].skills=['201012'];
 const debuffRun=snapshot(bridge.run_once(debuff));check(!debuffRun.error,debuffRun.error);
 check(debuffRun.metadata.patches.includes('opponent-base-wisdom-v1'),'Recorded opponent-wisdom correction');
 golden.push({name:`${region}-corrected-debuff-wisdom`,corrected:true,request:debuff,once:debuffRun});
 if(region==='global'){
  for(const [id,seed,expected] of [['201562',5,false],['202141',2,true],['210141',2,false]]){
   const flags=structuredClone(request);flags.roster[0].skills=[id];flags.roster[0].wisdom=100;flags.seed=seed;
   const flagRun=snapshot(bridge.run_once(flags));check(!flagRun.error,flagRun.error);
   check(flagRun.trace.skills[0].some(s=>s.id===id)===expected,`${id}: data-driven lottery result, with independent baseline control`);
   check(flagRun.metadata.patches.includes('global-activation-flags-v1'),'Recorded Global activation-flag correction');
   golden.push({name:`global-corrected-activation-${id}`,corrected:true,request:flags,once:flagRun});
  }
  const rushed=structuredClone(request);rushed.roster[0].wisdom=100;rushed.seed=4;
  rushed.course.race_options={position_keep:'off',lane_movement:false};
  const rushedRun=snapshot(bridge.run_once(rushed));check(!rushedRun.error,rushedRun.error);
  check(rushedRun.metadata.patches.includes('rushed-interval-timestep-v1'),'Recorded frame-rate correction');
  golden.push({name:'global-corrected-rushed-recovery',corrected:true,request:rushed,once:rushedRun});
 }
}
if(process.argv.includes('--write-golden')){
 const provenance=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator-provenance.json'),'utf8'));
 fs.writeFileSync(path.join(root,'tests/reference_golden.json'),JSON.stringify({source:'TheCing/uma-tools',commit:provenance.commit,generated_by:process.version,cases:golden}));
 console.log('Wrote cross-runtime golden fixture');
}
console.log(`PASS: ${checks} reference bridge checks`);
