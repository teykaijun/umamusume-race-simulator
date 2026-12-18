import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
import {applyJpBalance,jpBalanceRows} from './jp_balance.mjs';
const at = relative => fileURLToPath(new URL(relative, import.meta.url));
const output=at('../builds/regional-field-probe.js');
await buildBundle(at('./test_regional_probe.ts'),output,'jp','Probe');
const ctx={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),ctx);const api=ctx.Probe;
const old=JSON.parse(fs.readFileSync(at('../third_party/umalator/uma-skill-tools/data/skill_data.json'),'utf8'));
const {skills:raw}=applyJpBalance({skills:structuredClone(old)});
const catalog=JSON.parse(fs.readFileSync(at('../data/catalog_jp.json'),'utf8'));
let count=0;const check=(x,msg)=>{count++;assert.ok(x,msg);};
for(const s of catalog.skills) {
  check(s.field_supported,'JP field coverage '+s.id+': '+s.field_support_note);
  check(api.inspectFieldCooldown(s.id,raw[s.id],'jp').compatible,'JP metadata matches '+s.id);
}
check(api.info().modes.includes('field'),'JP exposes actual field mode');
// December data covers the former 48 missing timing rows and preserves the
// data-only install contract when a future definition uses the same skill ID.
const newData=JSON.parse(fs.readFileSync(at('./jp_december_data.json'),'utf8'));
const ratings=JSON.parse(fs.readFileSync(at('../data/build-rating.json'),'utf8')).profiles.jp;
check(catalog.skills.length===2213&&catalog.outfits.length===276,'Current December JP inventory');
check(catalog.skills.every(s=>s.field_cooldown_verified&&ratings.skills[s.id]),'Every bundled JP entry has audited cooldowns and a rating row');
for(const [id,row] of Object.entries(newData.skills)) {
  const future=structuredClone(row.definition);future.alternatives[0].effects[0].modifier++;
  const updated=applyJpBalance({skills:{[id]:future}}).skills[id];
  check(updated===future&&!api.inspectFieldCooldown(id,updated,'jp').compatible,'Updated definition needs timing review '+id);
}
const lookup=id=>catalog.skills.find(s=>s.id===id);
check(lookup('91101351').evolution_parent_id==='901351'&&!lookup('91101351').evolution_outfit_id,'Special inherited upgrade belongs to the inherited family and works on another outfit');
const favoriteCondition=raw['113401211'].alternatives[0].condition.split('&').find(term=>term.startsWith('is_popularity_top'));
const racing={self:{id:0},field:[{id:0,popularity:4,advantageousEffects:[27]},{id:1,popularity:1,advantageousEffects:[]}]};
check(!api.evaluateLive(favoriteCondition,racing),'A non-favorite cannot trigger the signed favorite condition');
racing.field[1].advantageousEffects=[27];
check(api.evaluateLive(favoriteCondition,racing),'The JP parser preserves -1 for any favorable activation by the race favorite');
const newlyAdded=catalog.outfits.find(o=>o.id==='113202');
check(newlyAdded.unique_skill_id==='111321'&&newlyAdded.awakenings.includes('203111'),'Added trainee carries her native unique and awakening data');
const maestro=frames=>api.compiledSequence(raw['200351'],frames).map(f=>f.active);
check(JSON.stringify(maestro([{state:{pos:100},context:{skillPhase:0}},{state:{pos:240},context:{skillPhase:1}}]))===JSON.stringify([false,false]),'JP Maestro waits for midrace and a corner');
for(const rate of [32,34,35,36,37,41,42]) {
  const source={fan_count:146738,legendary_inn:1,team_rank_s:1,performance_levels:30};
  const args={runner:{source},context:{distanceToLeader:20},solver:{course:{distanceType:3,distance:2500,raceTrackId:10005}},rawModifier:2500};
  const mult=api.fieldValueMultiplier(rate,args);
  const expected={32:1.2,34:1.8,35:5500/3500,36:6500/4500,37:1.2,41:1.2,42:1.2};
  check(Math.abs(mult-expected[rate])<1e-10,'High Career, race or distance tier '+rate);
  Object.assign(source,{fan_count:146737,legendary_inn:0,team_rank_s:0,performance_levels:29});
  args.solver.course.distanceType=4; args.context.distanceToLeader=19.9999;
  check(api.fieldValueMultiplier(rate,args)===1,'Low Career, gap or distance tier '+rate);
}
const base={id:0,name:'Example',strategy:2,speed:1300,stamina:1100,power:1300,guts:900,wisdom:1000,mood:2,
 distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:[]};
const course=catalog.courses[0];
const run=(a,b)=>api.run_field({roster:[{...base,id:0,skills:a},{...base,id:1,skills:b}],course:{...course,race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition:'Good',seed:12345});
// The November JP changes affect real gate, rank-history and distance conditions.
// Keep a raw pre-update control to exercise archived update packs and reject
// unreviewed future definitions even if they reuse the same numeric IDs.
for(const [id,row] of Object.entries(jpBalanceRows)) {
  check(JSON.stringify(api.inspectFieldCooldown(id,raw[id],'jp').base_cooldowns)===JSON.stringify(row.cooldowns),'Current JP cooldowns '+id);
  check(api.fieldDefinition(id,raw[id],'jp').wisdomCheck===row.wisdom_check,'Current JP lottery '+id);
  if(old[id])check(!api.inspectFieldCooldown(id,old[id],'jp').compatible,'Superseded JP metadata must fail its field signature '+id);
  const next=structuredClone(raw[id]);next.alternatives[0].effects[0].modifier++;
  const future=applyJpBalance({skills:{[id]:next}}).skills[id];
  check(future===next&&!api.inspectFieldCooldown(id,future,'jp').compatible,'Future data survives and requires metadata review '+id);
}
for(const id of ['100261','900261']) {
  const runUnique=(rank,keptHalf)=>api.compiledSequence(raw[id],[{
    state:{pos:2200,startDelay:.12},self:{rank},context:{alwaysInside:{20:false,50:keptHalf}}
  }])[0];
  const strong=runUnique(3,true),normal=runUnique(3,false);
  check(strong.active&&strong.effects[0].rawModifier===(id==='100261'?4500:2500),'Top half history still gets top-three bonus after a bad start '+id);
  check(normal.active&&normal.effects[0].rawModifier===(id==='100261'?3500:1500),'Final-straight fallback without top-half history '+id);
  check(!runUnique(4,true).active,'Fourth place is outside both alternatives '+id);
}
const jpCourse=(track,dist)=>catalog.courses.find(c=>c.track_id===track&&c.distance===dist&&c.surface==='Turf');
const tokyo=jpCourse(10006,2400),nakayama=jpCourse(10005,2500),otherMedium=jpCourse(10006,2000);
function recorded(id,course,style,owner=id.slice(0,6),seed=12345,rivalStyle=0) {
  const roster=Array.from({length:9},(_,i)=>({...base,id:i,strategy:i===0?style:rivalStyle,speed:i===0?1200:1250,
    power:1100,guts:800,outfit_id:i===0?owner:'',skills:i===0?[id]:[]}));
  const result=api.run_field({roster,course:{...course,race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition:'Good',seed});
  check(!result.error,'JP field execution '+id+': '+result.error);
  return result.events.filter(e=>e.skill_id===id).map(e=>e.activation_context);
}
const gate=recorded('102601111',tokyo,0),fallback=recorded('102601111',otherMedium,0);
check(gate.length===1&&gate[0].distance===0&&gate[0].alternative_index===0,'Clock Up strongest branch only at Tokyo 2400 start');
check(fallback.length===1&&fallback[0].distance===0&&fallback[0].alternative_index===1,'Clock Up uses its standard acceleration on other courses');
check(!recorded('102601111',tokyo,2).length,'Clock Up requires Front Runner');
// A single Front Runner among End Closers supplies the front-half condition
// for the follow-up. A crowded all-Front field exercises the other outcome.
const cure=recorded('102601211',tokyo,0,'102601',19,3);
check(cure.length===2&&cure[0].distance>=384&&cure[0].distance<=432&&cure[0].alternative_index===0,'Recovery fires inside the 16–18% window');
check(cure[1].alternative_index===1&&cure[1].rank<=5&&cure[1].phase===1,'Speed follows the recovery in a qualifying midrace position');
const crowded=recorded('102601211',tokyo,0,'102601',19);
check(crowded[0]?.alternative_index===0&&crowded.slice(1).every(e=>e.rank<=5),'Recovery persists even when midrace traffic changes follow-up eligibility');
check(!recorded('102601211',nakayama,0).length,'A long race cannot trigger the medium-distance recovery or its dependent speed');
const outputSkill=recorded('102601311',tokyo,0);
check(outputSkill.length===2&&outputSkill[0].phase===1&&outputSkill[1].phase===2,'New Bourbon evolution triggers speed and its Tokyo 2400 late acceleration');
check(recorded('102601311',otherMedium,0).length===1,'Elsewhere the new Bourbon evolution cannot apply its course-specific follow-up');
const dream=recorded('111901121',nakayama,3);
check(dream.length===2&&dream[0].distance===0&&dream[1].precondition_met_at.distance>=1500,'Dream Journey stats activate at the start and acceleration waits for its recorded late gate');
check(!recorded('111901121',tokyo,3).length&&!recorded('111901121',nakayama,0).length,'Dream Journey requires both the course and End Closer');
function compareDream(track,seed) {
  const build={...base,strategy:3,outfit_id:'111901',skills:['111901121'],wisdom:1};
  const result=api.run_once({roster:[build,{...base,id:1}],seed,condition:'Good',
    course:{...track,race_options:{simulation_mode:'comparison',skill_wisdom_check:true}}});
  check(!result.error,'JP paired Dream Journey execution: '+result.error);
  return result.trace.skills[0].filter(s=>s.id==='111901121');
}
for(const seed of [11,27,12345]) {
  const pair=compareDream(nakayama,seed);
  check(pair.length===2&&pair[0].start===0&&pair[0].end===0,'Race-start stat event is instantaneous in the paired trace');
  check(pair[1].position>=1500&&Math.abs(pair[1].end-pair[1].start-2.25)<1/15,'The paired acceleration has its own scaled duration and inherits the successful gate activation');
}
check(!compareDream(tokyo,11).length,'JP paired solver cannot award a follow-up to a course-ineligible entry');
const forced=run(['201632'],['201631']);
check(!forced.error,'Connection and Sympathy run: '+forced.error);
check(forced.events.some(e=>e.runner_id===1&&e.skill_id==='201631'&&e.activation_context.forced_by==='201632'),'Connection actually forces another runner Sympathy without its five-runner condition');
const noSympathy=run(['201632'],[]);
check(!noSympathy.error&&!noSympathy.events.some(e=>e.skill_id==='201632'),'Connection fails when no runner learned Sympathy');
const effective=api.fieldDefinition('203781',raw['203781'],'jp');
const greenDefinition=structuredClone(effective);greenDefinition.alternatives[0].condition='always==1';
const green=api.compiledSequence(greenDefinition,[{state:{pos:0}}])[0];
check(green.active&&green.effects.length===5&&green.effects.every(e=>e.modifier===20),'All-stat effect expands to five independent +20 stat changes');
// The actual native field confirms the permanent all-stat skill executes too.
const allStats=run(['203781'],[]);check(!allStats.error,'All-stat green runs: '+allStats.error);
const ordinary=run([],[]);
check(Math.abs(allStats.trace.max_hp[0]-ordinary.trace.max_hp[0]-16)<1e-9,'All-stat Stamina bonus changes initial HP by its independent 0.8 coefficient');
const furlong=api.compiledSequence({rarity:1,alternatives:[{condition:'furlong==3',baseDuration:10000,effects:[{type:27,target:1,modifier:1000}]}]},
 [{state:{pos:1799}},{state:{pos:1800}},{state:{pos:1999.9}},{state:{pos:2000}}]);
check(!furlong[0].active&&furlong[1].active&&furlong[2].active&&!furlong[3].active,'Furlong3 covers remaining600m down to400m, with explicit boundaries');
const stageDef={rarity:1,wisdomCheck:1,alternatives:[
 {condition:'phase==1',baseDuration:10000,effects:[{type:27,target:1,modifier:1000}]},
 {condition:'phase==2&is_activate_other_skill_detail==1',baseDuration:10000,effects:[{type:31,target:1,modifier:1000}]}]};
const sequence=api.compiledSequence(stageDef,[{state:{pos:500},commit:true},{state:{pos:600}},{state:{pos:1700},commit:true},{state:{pos:1750}}]);
check(sequence[0].active&&!sequence[1].active&&sequence[2].active&&!sequence[3].active,'Each stage activates once and later stage bypasses first-stage cooldown');
check(sequence[2].activation_context.alternative_index===1,'Later stage records its actual alternative');
const args={solver:{horse:{speed:1800},usedSkills:new Set()},context:{distanceToLeader:20,maxMidSideTime:4,maxEarlyLead:12},runner:{source:{arc_potential:20}},request:{roster:[]}};
check(api.fieldValueMultiplier(20,args)===3,'Measured longest side block sets value tier');
check(api.fieldValueMultiplier(22,args)===2&&api.fieldValueMultiplier(23,args)===3,'Final Speed scaling uses actual stat');
check(api.fieldValueMultiplier(24,args)===1.2&&api.fieldValueMultiplier(25,args)===1.4,'Entered LArc level and recorded lead determine strength');
check(api.controlledPace({strategy:1,otherStrategy:3,gap:2}).state===5,'Front runner behind a later strategy uses Pace Up EX');
const lane=api.integrateLane(.2,.8,.02,1200,1,0,false,1.5,0,1/15,true);
check(lane.lane===.2&&lane.speed>.02,'Side block preserves growing lateral acceleration');
const runner=(id,pos,lane)=>({id,gate:id+1,finish:-1,holdUntil:5,solver:{pos,currentLane:lane,targetLane:lane}});
const overlap=[runner(0,100,.2),runner(1,100.1,.205)];api.fieldMechanics.resolveFieldOverlaps(overlap,1.5);
check(overlap[1].solver.currentLane>=overlap[0].solver.currentLane+.4/18-1e-12,'Outside overlapping runner is displaced laterally');
check(overlap[0].solver.pos===100&&overlap[1].solver.pos===100.1,'Overlap response does not invent forward progress');
const visible={self:{id:0,pos:100,lane:.2,rank:5},field:[{id:0,pos:100,lane:.2,rank:5},{id:1,pos:102,lane:.2,rank:4}]};
check(api.evaluateLive('near_infront_count==1',visible),'Nearby ahead predicate reads measured field');
const stateArgs={self:{id:0,pos:0,lane:0,rank:1},field:[{id:1,pos:0,lane:.2,rank:2,skillIds:['201631']}]};
check(api.evaluateLive('is_exist_skill_id==201631',stateArgs),'Skill existence reads all learned skill IDs');
const changed=structuredClone(raw['203781']);changed.alternatives[0].effects[0].modifier++;
check(!api.inspectFieldCooldown('203781',changed,'jp').compatible,'Future changed JP definition cannot reuse old metadata');
if(process.argv.includes('--write-golden')) {
  const fixturePath = at('../tests/field_golden.json');
  const fixture=JSON.parse(fs.readFileSync(fixturePath,'utf8'));
  fixture.cases=fixture.cases.filter(c=>c.request.course.region!=='jp');
  const requests=[{name:'jp-two-connection',request:{roster:[{...base,id:0,skills:['201632']},{...base,id:1,skills:['201631']}],
    course:{...course,race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition:'Good',seed:12345}}];
  const learned=[['920681','200352'],['203781'],['103102111'],['101331'],['105102111'],['110211'],['201632'],['201631'],['203061']];
  const roster=learned.map((skills,i)=>{
    const out={...base,id:i,name:'JP Example '+(i+1),strategy:i%4,team_id:i<3?1:i<6?2:0,skills,speed:1100+i*40,arc_potential:20};
    const own=skills.map(id=>catalog.skills.find(s=>s.id===id)).find(s=>s.unique||s.evolution);
    if(own)out.outfit_id=own.evolution?own.id.slice(0,6):catalog.outfits.find(o=>o.unique_skill_id===own.id).id;
    return out;
  });
  requests.push({name:'jp-nine-stages-greens-allies',request:{roster,course:{...course,race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition:'Good',seed:24680}});
  for(const item of requests) {
    const once=api.run_field(item.request);check(!once.error,'Native JP fixture '+item.name+': '+once.error);
    fixture.cases.push({...item,once:JSON.parse(JSON.stringify(once))});
  }
  fs.writeFileSync(fixturePath,JSON.stringify(fixture,null,2)+'\n');
}
// Published JP skill coefficients use the original strategy, phase at activation,
// displayed Wit after mood and green skills, and no 1,200+ stat halving.
const near=(value,expected,msg)=>check(Math.abs(value-expected)<1e-10,msg);
for(const [wit,baseFactor] of [[1200,0],[1220,0],[1221,.02],[1401,.2],[1421,.26],[1601,.8],[2001,1],[2101,1.01],[3101,1.11]]) {
  near(api.jpWitFactor(wit,2,0,2400),1+.21*baseFactor,'JP Wit breakpoint '+wit);
}
for(const [style,coefficients] of [[1,[.26,.23,.19,.16]],[2,[.21,.21,.21,.21]],[3,[.19,.18,.23,.24]],[4,[.15,.17,.25,.27]],[5,[.26,.23,.19,.16]]]) {
  for(const [i,pos] of [0,400,1600,2000].entries())
    near(api.jpWitFactor(2001,style,pos,2400),1+coefficients[i],'JP style/phase '+style+'/'+i);
}
const owner={horse:{displayedWit:1601,strategy:2},pos:1000,course:{distance:2400}};
for(const type of [22,27])for(const rarity of [2,3,6])
  near(api.jpSkillModifier(.35,type,rarity,owner),.4088,'Wit qualifying speed effect '+type+'/'+rarity);
for(const [type,rarity,modifier] of [[27,1,.15],[21,2,.35],[31,6,.4],[9,3,.055],[27,2,-.15]])
  near(api.jpSkillModifier(modifier,type,rarity,owner),modifier,'No Wit scaling '+type+'/'+rarity+'/'+modifier);

const throttleState={jpThrottleEnabled:true,isLastSpurt:true,fullSpurt:true,jpMaxSpurtSpeed:24,
  currentSpeed:24,pos:1800,horse:{displayedSpeed:2200},hp:{hasRemainingHp:()=>true},accumulatetime:{t:90},
  course:{distance:2400},baseAccel:[0,0,.5,0,0,.32],slopePer:0,jpThrottleSpeed:0};
const expectedAccel=.068*.5/2.4**1.5;
near(api.advanceFullThrottle(throttleState,1),expectedAccel,'Uncapped neutral-ground growth rate');
throttleState.jpThrottleSpeed=expectedAccel;
api.applyFieldSpecialEffect({solver:throttleState},{type:48,modifier:.4,duration:2},90);
near(api.advanceFullThrottle(throttleState,1),expectedAccel*2+.04,'Full-Throttle-specific acceleration adds one tenth of its value');
throttleState.accumulatetime.t=92;
near(api.advanceFullThrottle(throttleState,1),expectedAccel*2,'Type 48 expires at its own duration');
near(api.advanceFullThrottle({...throttleState,hp:{hasRemainingHp:()=>false}},1),0,'No extra speed with depleted HP');
for(const overrides of [{currentSpeed:23.99},{fullSpurt:false},{jpThrottleEnabled:false},{horse:{displayedSpeed:2000}}])
  near(api.advanceFullThrottle({...throttleState,...overrides,jpThrottleStart:null},1),0,'Full-Throttle entry rejects '+Object.keys(overrides)[0]);
const fullOnly={rarity:1,alternatives:[{condition:'run_at_full_speed_random==1',baseDuration:10000,effects:[{type:48,target:1,modifier:4000}]}]};
const state={jpThrottleStart:1800,hp:{hasRemainingHp:()=>true},gorosiRng:{random:()=>.5}};
const windows=api.compiledSequence(fullOnly,[{state:{pos:1700}},{state:{...state,pos:1800}},{state:{pos:2099}},{state:{pos:2100}}],{course:{distance:2400}});
check(!windows[0].active&&!windows[1].active&&!windows[2].active&&windows[3].active,'Random Full-Throttle stage waits for a seeded distance drawn after entry');

const jpRace=(mode,speed,upper,stamina=2700,mood=0)=>{
  const high={...base,name:'JP high-speed build',strategy:0,speed,stamina,power:1600,guts:1350,wisdom:1700,mood};
  const opts={simulation_mode:mode,jp_full_throttle_upper:upper,rushed:false};
  const request={course:{...tokyo,race_options:opts},roster:[high,{...high,id:1,speed:1000}],condition:'Good',seed:105};
  const result=mode==='field'?api.run_field(request):api.run_once(request);
  check(!result.error,'JP anniversary run '+mode+': '+result.error);
  return {runner:result.results.find(r=>r.id===0),events:result.events.filter(e=>e.text==='Full Throttle (upper estimate)')};
};
check(api.reachedMaxSpurt({...throttleState,currentSpeed:23.8,activeTargetSpeedSkills:[{modifier:-.2}]}),'Target-speed debuff cannot suppress the JP mechanic at the corrected speed');
const slopeEntry={...throttleState,horse:{...throttleState.horse,power:1000},hillIdx:1,slopePer:10000,currentSpeed:23.8};
check(api.reachedMaxSpurt(slopeEntry,true)&&!api.reachedMaxSpurt(slopeEntry),'Published slope observation permits Full Throttle before Stamina Contest');
for(const upper of [false,true]) {
  const build={...base,speed:2350,stamina:2700,power:1900,guts:1600,wisdom:1700,mood:0,strategy:0,skills:['204222']};
  const request={roster:[build,{...build,id:1,speed:1000,skills:[]}],course:{...tokyo,race_options:{simulation_mode:'field',jp_full_throttle_upper:upper,skill_wisdom_check:false,rushed:false}},seed:105,condition:'Good'};
  const result=api.run_field(request);
  check(!result.error,'One More Push executes through JP shared racing');
  const skill=result.events.find(e=>e.skill_id==='204222'),entry=result.events.find(e=>e.text==='Full Throttle (upper estimate)');
  check(upper ? skill&&entry&&skill.time>entry.time&&skill.activation_context.distance>entry.position : !skill&&!entry,
    'One More Push checks the random distance after the actual Full-Throttle entry');
}
for(const withGreen of [false,true]) {
  const entry={...base,strategy:1,wisdom:1541,mood:0,strategy_aptitude:'G',skills:withGreen?['201531','200331']:['200331']};
  const result=api.run_field({roster:[entry,{...base,id:1}],course:{...tokyo,race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition:'Good',seed:12345});
  const effects=result.events?.find(e=>e.skill_id==='200331')?.activation_context.jp_wit_effects;
  check(effects?.length===1&&effects[0].displayed_wit===(withGreen?1601:1541),'Live JP skill uses its owner’s Wit including the activated green, before strategy aptitude');
  near(effects[0].adjusted,effects[0].base*(1+.21*(withGreen?.8:.62)),'Gold target-speed effect gets exactly one bonus at activation');
}
for(const mode of ['field','comparison']) {
  const off=jpRace(mode,2300,false),on=jpRace(mode,2300,true);
  check(!off.events.length&&on.events.length===1&&on.events[0].position>1600,'One qualifying Full-Throttle event after the spurt '+mode);
  check(on.runner.finish_time<off.runner.finish_time&&on.runner.raw_hp<off.runner.raw_hp,'Full Throttle contributes to race time and HP '+mode);
  check(!jpRace(mode,2000,true).events.length&&!jpRace(mode,2001,true,2700,-1).events.length,'Threshold includes mood '+mode);
  check(!jpRace(mode,2300,true,1).events.length,'Low stamina prevents a maximum spurt '+mode);
  const contest=[];
  for(const factor of ['low','reference','high']) {
    const entry={...base,speed:1700,stamina:2400,power:1400,mood:0,name:'Contest'};
    const opts={simulation_mode:mode,jp_stamina_contest_factor:factor,rushed:false};
    const request={course:{...tokyo,race_options:opts},roster:[entry,{...entry,id:1,name:'Opponent'}],condition:'Good',seed:105};
    const result=mode==='field'?api.run_field(request):api.run_once(request);
    const event=result.events?.find(e=>e.text==='Stamina Contest'&&e.runner==='Contest');
    check(!!event,'Stamina Contest event in '+mode+' at '+factor);
    near(event.target_speed_bonus,Math.sqrt(1200)*.0085*{low:.95,reference:1,high:1.02}[factor],'Stamina Contest magnitude '+mode+'/'+factor);
    contest.push(event);
  }
  check(contest.every(e=>e.time===contest[0].time),'Stamina Contest sensitivity changes only the magnitude on its activation tick '+mode);
}
console.log('PASS '+count+' JP regional, traffic and anniversary checks');
