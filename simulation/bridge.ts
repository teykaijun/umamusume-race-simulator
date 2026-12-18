/** Native adapter plus explicitly recorded, reviewed build-time corrections. GPL-3.0-or-later. */
import {Map as ImmMap} from 'immutable';
import {HorseState, SkillSet, uniqueSkillForUma} from '../third_party/umalator/components/HorseDefTypes';
import {runComparison} from '../third_party/umalator/umalator/compare';
import {CourseHelpers} from '../third_party/umalator/uma-skill-tools/CourseData';
import {RaceSolver, PosKeepMode, Perspective} from '../third_party/umalator/uma-skill-tools/RaceSolver';
import {Conditions} from '../third_party/umalator/uma-skill-tools/ActivationConditions';
import skillData from '../third_party/umalator/uma-skill-tools/data/skill_data.json';
import skillNames from '../third_party/umalator/uma-skill-tools/data/skillnames.json';
import skillMeta from '../third_party/umalator/skill_meta.json';
import unavailable from '../third_party/umalator/umalator-global/not-in-game.json';
import umas from '../third_party/umalator/umas.json';
import courseData from '../third_party/umalator/uma-skill-tools/data/course_data.json';
import provenance from '../third_party/umalator-provenance.json';
import {inspectSkillDefinition} from './skill_semantics.mjs';
import {validateDataPack,replaceRecordContents} from './skill_data_pack.mjs';
import {buildCatalog} from './catalog_builder.mjs';
import trackNames from '../third_party/umalator/umalator-global/tracknames.json';
import {runFieldRace} from './field_race';
import {inspectFieldSkillDefinition} from './field_support.mjs';
import {inspectFieldCooldown,fieldDefinition,fieldMetadataNotes} from './field_cooldowns.mjs';
import {courseWarnings} from './course_corrections.mjs';
import {displaySkillName,evolutionRecord,learnedGroup} from './skill_evolutions.mjs';
declare const BRIDGE_REGION: string;
declare const BRIDGE_PATCHES: string[];
const COMMIT = provenance.commit;
const strategies = ['Nige','Senkou','Sasi','Oikomi','Oonige'];
let outfitDefinitions = new Map(Object.values(umas).flatMap((uma:any)=>Object.entries(uma.outfits)));
const knownConditions = new Set(Object.keys(Conditions));
let dataRevision=COMMIT;
let comparisonStarted=false;
type Request = {roster:any[],course:any,condition:string,seed:number,count?:number,region?:string};
function label(id:string):string {
  const names = (skillNames as any)[id];
  return displaySkillName(BRIDGE_REGION,id,names ? names[1] || names[0] || id : id);
}
function finite(value:any, min:number,max:number,name:string):number {
  if(typeof value!=='number'||!Number.isInteger(value)||value<min||value>max) throw new Error(`Invalid ${name}: expected an integer ${min}–${max}.`);
  return value;
}
function inspectSkills(roster:any[],field=false):string[] {
  const warnings=new Set<string>();
  for(const runner of roster) {
   if(!Array.isArray(runner.skills)||runner.skills.length>100) throw new Error('Choose at most 100 valid skill IDs per build.');
   const outfit=runner.outfit_id??'';
   if(typeof outfit!=='string') throw new Error('Outfit ID must be a string.');
   if(outfit && (!outfitDefinitions.has(outfit)||(BRIDGE_REGION==='global'&&unavailable.outfits.includes(outfit)))) throw new Error(`Outfit ${outfit} is unavailable in this profile.`);
   const outfitData:any=outfitDefinitions.get(outfit);
   const minimumStars=outfitData&&typeof outfitData==='object'?Math.max(1,outfitData.rarity||1):1;
   finite(runner.star_count??3,minimumStars,5,'stars for this outfit');
   const seenIds=new Set<string>(),seenGroups=new Set<string>();
   for(const id of runner.skills) {
    if(typeof id!=='string'||seenIds.has(id)) throw new Error('Selected skills must be distinct string IDs.');
    seenIds.add(id);
    const skill=(skillData as any)[id];
    if(!skill || !(skillMeta as any)[id]) throw new Error(`Unknown ${BRIDGE_REGION} skill: ${id}.`);
    if(BRIDGE_REGION==='global' && unavailable.skills.includes(id)) throw new Error(`${label(id)} (${id}) is not available in the pinned Global profile.`);
    const group=learnedGroup(BRIDGE_REGION,id,skillMeta);
    // Each row is one equipped build. Upstream's fake-group debuff exception models
    // multiple copies; it must not let an individual learn base and upgraded versions together.
    if(seenGroups.has(group)) throw new Error(`Selected skills include mutually exclusive versions of ${label(id)}. Choose one learned version per skill family.`);
    seenGroups.add(group);
    if(skill.rarity>=3&&skill.rarity<=5&&id!==uniqueSkillForUma(outfit,runner.star_count??3)) throw new Error(`${label(id)} does not match the selected outfit and star count. Use its inherited version or matching outfit.`);
    if(skill.rarity===6) {
      const reviewed=evolutionRecord(BRIDGE_REGION,id);
      const owner=reviewed ? reviewed[1] : (id.startsWith('4')||id==='92111091'?'':id.slice(0,6));
      if(owner && outfit!==owner) throw new Error(`${label(id)} is an evolution for a different outfit.`);
    }
    const cooldownAudit=inspectFieldCooldown(id,skill,BRIDGE_REGION);
    const comparisonSkill=cooldownAudit.compatible?fieldDefinition(id,skill,BRIDGE_REGION):skill;
    const audit=inspectSkillDefinition(comparisonSkill,knownConditions,{requireWisdomFlag:BRIDGE_REGION==='global'});
    if(field) {
      if(!cooldownAudit.compatible)throw new Error(`${runner.name}: ${label(id)} (${id}): ${cooldownAudit.error}`);
      const fieldAudit=inspectFieldSkillDefinition(comparisonSkill,knownConditions,BRIDGE_REGION);
      for(const note of fieldMetadataNotes(id,BRIDGE_REGION))warnings.add(`${label(id)}: ${note}`);
      if(!cooldownAudit.verified)warnings.add(`${label(id)}: cooldown is absent from the pinned master database; this supplemental definition currently activates at most once.`);
      if(!fieldAudit.supported) throw new Error(`${runner.name}: ${label(id)} (${id}) is not supported in field races. ${fieldAudit.errors.join(' ')} It remains available in paired comparison if supported there.`);
    } else {
      if(audit.errors.length) throw new Error(`${label(id)} (${id}): ${audit.errors.join(' ')} This skill may be available in a shared field race; paired comparison cannot model it.`);
      for(const note of audit.notes) warnings.add(`${label(id)}: ${note}`);
    }
   }
  }
  return [...warnings];
}
function prepare(request:Request,field=false) {
  if(!request || !Array.isArray(request.roster)||(field?(request.roster.length<2||request.roster.length>18):request.roster.length!==2))
    throw new Error(field?'Choose 2 to 18 actual runners for a field race.':'Choose exactly two builds for a reference comparison.');
  if(!request.course || typeof request.course!=='object'||Array.isArray(request.course)) throw new Error('Choose a valid course.');
  if(request.course.region!==BRIDGE_REGION) throw new Error('Course region does not match the loaded reference profile.');
  const courseKey=request.course.upstream_id??request.course.id;
  if((typeof courseKey!=='string'&&typeof courseKey!=='number')||!/^\d+$/.test(String(courseKey))) throw new Error('Course ID must be a numeric identifier.');
  if(request.course.id!==undefined&&request.course.upstream_id!==undefined&&String(request.course.id)!==String(request.course.upstream_id)) throw new Error('Displayed course ID does not match its reference course. Reload the course.');
  const courseId=Number(courseKey);
  if(!Number.isInteger(courseId)||!Object.prototype.hasOwnProperty.call(courseData,String(courseId))) throw new Error('Course not found in the selected regional data.');
  const course=CourseHelpers.getCourse(courseId);
  if(request.course.distance!==undefined&&request.course.distance!==course.distance) throw new Error('Course distance does not match the reference data. Reload the course.');
  if(request.course.surface!==undefined&&request.course.surface!==(course.surface===1?'Turf':'Dirt')) throw new Error('Course surface does not match the reference data. Reload the course.');
  if(request.course.clockwise!==undefined&&request.course.clockwise!==(course.turn===1)) throw new Error('Course direction does not match the reference data. Reload the course.');
  const runnerIds=new Set<number>();
  for(const runner of request.roster) {
    if(!runner||typeof runner!=='object'||Array.isArray(runner)) throw new Error('Both builds must be valid objects.');
    const id=finite(runner.id,0,2147483647,'build ID');
    if(runnerIds.has(id)) throw new Error('Build IDs must be distinct.');
    runnerIds.add(id);
    if(field&&(typeof runner.name!=='string'||runner.name.length<1||runner.name.length>64)) throw new Error('Each runner needs a name of 1 to 64 characters.');
    if(field) {
      finite(runner.training_wins??0,0,999,'training wins');
      finite(runner.fan_count??0,0,1000000000,'fan count');
      finite(runner.team_id??0,0,18,'team');
      finite(runner.popularity??1,1,18,'popularity');
      finite(runner.arc_potential??0,0,100,'Global Potential level');
      for(const key of ['legendary_inn','team_rank_s'])finite(runner[key]??0,0,1,key);
      finite(runner.performance_levels??0,0,999,'Total performance level');
    }
  }
  const warnings=inspectSkills(request.roster,field);
  warnings.push(...courseWarnings(course));
  const horses=request.roster.map((r,index)=>{
    const stats:any={};
    for(const key of ['speed','stamina','power','guts','wisdom']) stats[key]=finite(r[key],1,3000,key);
    for(const key of ['distance_aptitude','surface_aptitude','strategy_aptitude'])
      if(typeof r[key]!=='string'||!/^([SABCDEFG])$/.test(r[key])) throw new Error(`Invalid ${key}: choose S, A, B, C, D, E, F or G.`);
    return new HorseState({...stats, outfitId:String(r.outfit_id||''),starCount:finite(r.star_count??3,1,5,'stars'),
      uniqueLv:finite(r.unique_level??1,1,6,'unique level'),strategy:strategies[finite(r.strategy,0,4,'strategy')],
      distanceAptitude:r.distance_aptitude,surfaceAptitude:r.surface_aptitude,strategyAptitude:r.strategy_aptitude,
      mood:finite(r.mood,-2,2,'mood'),skills:SkillSet(r.skills||[]),forcedSkillPositions:ImmMap()});
  });
  const extra=request.course.race_options||{};
  if(typeof extra!=='object'||Array.isArray(extra)) throw new Error('Race options must be an object.');
  if(extra.simulation_mode!==undefined&&!['comparison','field'].includes(extra.simulation_mode)) throw new Error('Choose field race or paired comparison.');
  for(const key of ['sync_rng','skill_wisdom_check','rushed','lead_competition','field_spot_struggle','dueling','lane_movement','jp_full_throttle_upper'])
    if(extra[key]!==undefined&&typeof extra[key]!=='boolean') throw new Error(`${key} must be true or false.`);
  if(extra.position_keep!==undefined&&!['off','approximate'].includes(extra.position_keep)) throw new Error('Position keeping must be approximate or off.');
  const contestFactors = {low:.95, reference:1, high:1.02};
  const contestSetting = extra.jp_stamina_contest_factor ?? 'reference';
  if (typeof contestSetting !== 'string'||!Object.prototype.hasOwnProperty.call(contestFactors,contestSetting))
    throw new Error('JP Stamina Contest must use the low, reference or high power factor.');
  const numberOfUmas=field?request.roster.length:finite(extra.num_umas??9,2,18,'field-size assumption');
  if(!field&&![9,12,18].includes(numberOfUmas)) throw new Error('Field-size assumption must be 9, 12 or 18.');
  // A field contains actual runners. Pair-comparison rank assumptions never filter its skills.
  const min=field?1:finite(extra.order_min??1,1,numberOfUmas,'rank minimum');
  const max=field?numberOfUmas:finite(extra.order_max??numberOfUmas,min,numberOfUmas,'rank maximum');
  const ground=['Good','Yielding','Soft','Heavy'].indexOf(request.condition)+1;
  if(ground<1) throw new Error('Unknown track condition.');
  const grades:Record<number,string>={100:'G1',200:'G2',300:'G3',400:'Open',700:'Pre-Open',800:'Maiden',900:'Debut',999:'Daily'};
  const grade=finite(extra.grade??100,100,999,'race grade');
  if(!grades[grade])throw new Error('Unrecognized race grade.');
  if((!field&&grade!==100)||(extra.popularity??1)!==1)throw new Error('The reference comparison assumes G1 and popularity 1.');
  const race={mood:2 as const,groundCondition:ground,weather:finite(extra.weather??1,1,4,'weather'),season:finite(extra.season??1,1,5,'season'),
    time:finite(extra.time??2,0,4,'time'),grade,popularity:1,skillId:'',numUmas:numberOfUmas,orderRange:[min,max]};
  const options={seed:finite(request.seed,0,4294967295,'seed'),mode:'compare',
    posKeepMode:extra.position_keep==='off'?PosKeepMode.None:PosKeepMode.Approximate,pacemakerCount:1,
    syncRng:extra.sync_rng!==false,skillWisdomCheck:extra.skill_wisdom_check!==false,rushedKakari:extra.rushed!==false,
    fieldSpotStruggle:extra.field_spot_struggle!==false,
    jpThrottleUpper:BRIDGE_REGION==='jp'&&extra.jp_full_throttle_upper===true,
    jpContestFactor:BRIDGE_REGION==='jp'?contestFactors[contestSetting]:1,
    leadCompetition:extra.lead_competition===true,
    competeFight:course.corners.length>0 && course.straights.length>0 && (field?extra.dueling!==false:extra.dueling===true),
    laneMovement:extra.lane_movement!==false,
    duelingRates:{runaway:100,frontRunner:100,paceChaser:100,lateSurger:100,endCloser:100}};
  if(options.competeFight&&!field) warnings.push('Dueling uses the reference engine’s probabilistic model with 100% eligibility; this is not an actual pack simulation.');
  if (BRIDGE_REGION==='jp' && (request.roster.some(r=>r.speed*(1+.02*r.mood)>2000) || options.jpThrottleUpper ||
      request.roster.some(r=>r.skills.some((id:string)=>(skillData as any)[id]?.alternatives?.some((a:any)=>
        /run_at_full_speed/.test((a.precondition||'')+'&'+a.condition)||a.effects?.some((e:any)=>e.type===48)))))) {
    warnings.push(options.jpThrottleUpper ?
      'JP Full Throttle uses estimated acceleration with no Speed-dependent ceiling. Treat this as the upper estimate for that speed contribution.' :
      'JP Full Throttle is off. Its extra speed and dependent skill stages require the Full-Throttle upper estimate in Simulation settings.');
  }
  const metadata={provider:'TheCing/uma-tools',commit:COMMIT,data_revision:dataRevision,patches:BRIDGE_PATCHES,region:BRIDGE_REGION,step:1/15,course_id:String(courseId),course_distance:course.distance,
    comparison:'Two builds with the reference pacer model',warnings,rank_assumption:[min,max],num_umas_assumption:numberOfUmas,
    limitations:['Rank-dependent skills use the configured range, not live finishing order.','Opponent/blocking/lane predicates can be sampled.','Results use a pinned community model with listed corrections, not an official full-field simulation.'],
    grade_assumption:grades[grade],popularity_assumption:1,
    visual_note:'Replay corner/straight intervals, direction and slopes follow course data; bend shapes and venue are reconstructed. Paired lanes are separate display strips. Skill timestamps come from activation callbacks; instantaneous effects flash briefly.',
    unique_level_note:'Outfit-matching selected unique skills use the supplied unique level; no skills are added implicitly.'};
  return {course,horses,race,options,metadata};
}
function calculate(request:Request,count:number) {
  const prepared=prepare(request);
  comparisonStarted=true;
  const finishes:any[]=[];
  const cleanup=RaceSolver.prototype.cleanup;
  const activate=RaceSolver.prototype.activateSkill;
  const activations=new WeakMap<RaceSolver,Map<string,number[]>>();
  // Observe clocks before activation. Nested random-gold activations stay independent.
  RaceSolver.prototype.activateSkill=function(skill){
    if(skill.perspective===Perspective.Self&&skill.skillId!=='asitame'&&skill.skillId!=='staminasyoubu') {
      if(!activations.has(this)) activations.set(this,new Map());
      const skills=activations.get(this)!;
      if(!skills.has(skill.skillId)) skills.set(skill.skillId,[]);
      skills.get(skill.skillId)!.push(this.accumulatetime.t);
    }
    return activate.call(this,skill);
  };
  // Observe final states before upstream cleanup. No state, RNG or solver order is changed.
  RaceSolver.prototype.cleanup=function(){
    finishes.push({time:this.accumulatetime.t,pos:this.pos,hp:(this.hp as any).hp,maxHp:(this.hp as any).maxHp,activations:activations.get(this),powerRelease:(this as any).reserve?.release,
      throttleStart:(this as any).jpThrottleStart,throttleTime:(this as any).jpThrottleStartTime,staminaContest:(this as any).jpContest});
    return cleanup.call(this);
  };
  let output:any;
  try {output=runComparison(count,prepared.course,prepared.race as any,prepared.horses[0],prepared.horses[1],null,prepared.options);}
  finally {RaceSolver.prototype.cleanup=cleanup;RaceSolver.prototype.activateSkill=activate;}
  return {...prepared,output,finishes};
}
function runOnce(request:Request) {
  const calc=calculate(request,1), raw=calc.output.runData.minrun;
  const finish=[calc.finishes[1],calc.finishes[0]];
  const events:any[]=[{time:0,runner:'Comparison',text:'Reference comparison started'}];
  const skills:any[][]=[[],[]];
  for (const [i,r] of finish.entries()) if (r.throttleTime != null)
    events.push({time:r.throttleTime,position:r.throttleStart,runner:request.roster[i].name,text:'Full Throttle (upper estimate)'});
  for (const [i,r] of finish.entries()) if (r.staminaContest)
    events.push({...r.staminaContest,runner:request.roster[i].name,text:'Stamina Contest'});
  for (let i=0;i<2;i++) if (finish[i].powerRelease)
    events.push({...finish[i].powerRelease,runner:request.roster[i].name,runner_id:request.roster[i].id,text:'Power Release'});
  for(let i=0;i<2;i++) raw.sk[i].forEach((activations:any[],id:string)=>{
    for(const [index,activation] of activations.entries()) {
      const start=finish[i].activations?.get(id)?.[index];
      if(!Number.isFinite(start)) throw new Error(`Missing reference activation timestamp for ${id}.`);
      // Upstream only rewrites [2] from absolute start time to duration on deactivation.
      // Recovery/green/start effects have no deactivation record; their visual duration is zero.
      const duration=activation[1]<0?0:Math.max(0,activation[2]);
      const entry={id,name:label(id),start,end:start+duration,position:activation[0]};
      skills[i].push(entry);
      events.push({time:start,runner:request.roster[i].name,text:label(id)+' activated',skill_id:id});
    }
  });
  const results=request.roster.map((runner,i)=>({...runner,finish_time:finish[i].time,raw_hp:finish[i].hp,
    energy:Math.max(0,finish[i].hp/finish[i].maxHp),distance:calc.course.distance,skill_activations:skills[i].length,
    index:i,speed:0,source:runner,stats:Object.fromEntries(['speed','stamina','power','guts','wisdom'].map(k=>[k,runner[k]]))}));
  // Reference margin resolves finishes occurring within the same 1/15s frame.
  const margin=calc.output.results[0];
  results.sort((a,b)=>Math.abs(margin)<1e-10?a.index-b.index:(margin>0?b.index-a.index:a.index-b.index));
  results.forEach((r,i)=>{r.position=i+1;r.place=i+1;r.gap=r.finish_time-results[0].finish_time;});
  for(const r of results) events.push({time:r.finish_time,runner:r.name,text:'Comparison finish'});
  events.sort((a,b)=>a.time-b.time);
  return {trace:{t:raw.t,p:raw.p,v:raw.v,hp:raw.hp,lane:raw.currentLane,skills,max_hp:finish.map(f=>f.maxHp)},
    results,events,metadata:calc.metadata,bashin:margin,stamina:calc.output.staminaStats};
}
function runBatch(request:Request) {
  const count=finite(request.count??50,1,1000,'sample count');
  const calc=calculate(request,count), margins:number[]=calc.output.results;
  const ties=margins.filter(v=>Math.abs(v)<1e-10).length;
  const rows=request.roster.map((r,i)=>{
    const wins=margins.filter(v=>i===0?v< -1e-10:v>1e-10).length;
    const times=calc.finishes.filter((_,idx)=>idx%2===(i===0?1:0)).map(f=>f.time);
    const stats=calc.output.staminaStats[i===0?'uma1':'uma2'];
    return {id:r.id,name:r.name,color:r.color,wins,ties,win_rate:wins/count,tie_rate:ties/count,races:count,
      mean_time:times.reduce((a,b)=>a+b,0)/times.length,stamina_survival_rate:stats.staminaSurvivalRate/100,full_spurt_rate:stats.fullSpurtRate/100};
  });
  const mean=margins.reduce((a,b)=>a+b,0)/count;
  return {rows,summary:{samples:count,sample_count:count,warnings:calc.metadata.warnings,seed:request.seed,mean_margin:mean,median_margin:count%2?margins[(count-1)/2]:(margins[count/2-1]+margins[count/2])/2,
    min_margin:margins[0],max_margin:margins[count-1],p05:margins[Math.floor((count-1)*.05)],p95:margins[Math.floor((count-1)*.95)],ties,
    direction:'Positive horse-length margin favors Build B; 1 length = 2.5m.',margins},metadata:calc.metadata};
}
function safe(fn:()=>any) {try{return fn();}catch(error){return {error:String((error as any)?.message||error),metadata:{commit:COMMIT,region:BRIDGE_REGION}};}}
function fieldOnce(request:Request) {
  const prepared=prepare(request,true);
  comparisonStarted=true;
  return runFieldRace(request,prepared,label);
}
export function run_once(request:Request){return safe(()=>request?.course?.race_options?.simulation_mode==='field'?fieldOnce(request):runOnce(request));}
export function run_field(request:Request){return safe(()=>fieldOnce(request));}
export function run_batch(request:Request){return safe(()=>runBatch(request));}
export function info(){return {commit:COMMIT,data_revision:dataRevision,region:BRIDGE_REGION,api:3,modes:['comparison','field']};}
export function install_data_pack(input:any){
  try {
    if(comparisonStarted)throw new Error('Install skill data before starting a comparison in a fresh runtime.');
    const pack=validateDataPack(input,BRIDGE_REGION,COMMIT);
    const catalog=buildCatalog({region:BRIDGE_REGION,revision:pack.source_revision,skills:pack.skills,names:pack.names,meta:pack.meta,
      outfits:pack.outfits,courses:courseData,tracks:trackNames,unavailable:pack.unavailable,knownConditions,
      globalLiveSource:`Validated data-only snapshot ${pack.source_revision}`});
    // Build everything before the commit point. Imported JSON identities are shared
    // with the solver, SkillSet and the Global activation-flag patch.
    const nextOutfits=new Map(Object.values(pack.outfits).flatMap((uma:any)=>Object.entries(uma.outfits)));
    for(const [destination,source] of [[skillData,pack.skills],[skillNames,pack.names],[skillMeta,pack.meta],[umas,pack.outfits],[unavailable,pack.unavailable]])
      replaceRecordContents(destination,source);
    outfitDefinitions=nextOutfits;
    dataRevision=pack.source_revision;
    catalog.metadata.engine_revision=COMMIT;
    catalog.metadata.data_only=true;
    return {ok:true,catalog};
  }catch(error){return {ok:false,error:String((error as any)?.message||error)};}
}
