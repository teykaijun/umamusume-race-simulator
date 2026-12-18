/** Run Uma Race Studio against published GlobalSim official practice fixtures.
 * node tools/compare-captured-races.mjs fixtures-dir report.json [--samples 8]
 * [--bundle path] [--legacy-grade]. Read only. No game client is required.
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {gunzipSync} from 'node:zlib';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {Worker, isMainThread, workerData, parentPort} from 'node:worker_threads';

const root=fileURLToPath(new URL('../',import.meta.url));
const [directory, output,...args]=process.argv.slice(2);
if (!directory || !output) throw Error('Supply the captured-fixture directory and a report filename.');
const arg=(flag,fallback)=>args.includes(flag)?args[args.indexOf(flag)+1]:fallback;
const samples=Number(arg('--samples',1)), jobs=Number(arg('--jobs',1));
if (![samples,jobs].every(Number.isInteger)||samples<1||samples>1000||jobs<1||jobs>16) throw Error('Use 1–1000 samples and 1–16 workers.');
const legacyGrade=args.includes('--legacy-grade');
const nearSkills=new Set(['201662','201661','201651','200491','200492']);
const hash=data=>createHash('sha256').update(data).digest('hex');
const bundle=fs.readFileSync(arg('--bundle',path.join(root,'simulation/umalator_global.js')));
const catalog=JSON.parse(fs.readFileSync(path.join(root,'data/catalog_global.json')));
const ctx={}; vm.runInNewContext(bundle.toString(),ctx);
const grades={g1:100,g2:200,g3:300,op:400,preop:700,maiden:800,debut:900,daily:999};
const styles=['Nige','Senkou','Sasi','Oikomi','Oonige'];
function enumIndex(list,value,start=0) {
  const i=list.indexOf(value);
  if(i<0)throw Error('Unrecognized capture value '+value);
  return i+start;
}
function scenario(input) {
  if(input.singleMode)throw Error('Career-only stat adjustments');
  if(input.horses.some(h=>h.teamRank))throw Error('Nonzero team-rank bonus');
  if(!grades[input.grade])throw Error('Unknown race grade');
  const course=catalog.courses.find(c=>Number(c.id)===input.courseId);
  if(!course)throw Error('Course unavailable: '+input.courseId);
  const roster=input.horses.map((h,id)=>{
    const unique=h.skills.filter(s=>s.isUnique);
    if(unique.length>1 || h.skills.some(s=>!s.isUnique&&s.level!==1))throw Error('Unrepresented skill level');
    const sid=unique[0]?.skillId;
    const outfit=sid&&catalog.outfits.find(o=>o.available&&Number(o.character_id)===h.charaId&&
      (o.unique_skill_id===sid||o.low_star_unique_skill_id===sid));
    if(sid&&!outfit)throw Error('Unique/outfit unavailable: '+sid);
    const {speed,stamina,power,guts,wisdom,mood,popularity}=h;
    return {id,name:'Runner '+(id+1),gate:h.gateIndex+1,strategy:enumIndex(styles,h.strategy),
      speed,stamina,power,guts,wisdom,mood,popularity,distance_aptitude:h.distanceAptitude,
      surface_aptitude:h.surfaceAptitude,strategy_aptitude:h.strategyAptitude,outfit_id:outfit?.id||'',
      star_count:outfit&&outfit.low_star_unique_skill_id===sid?Math.max(1,outfit.rarity):3,
      unique_level:unique[0]?.level??1,skills:h.skills.map(s=>s.skillId),
      fan_count:h.fans,training_wins:h.careerWins,team_id:h.teamId};
  });
  return {roster,course:{...course,race_options:{simulation_mode:'field',grade:legacyGrade?100:grades[input.grade],
    weather:enumIndex(['sunny','cloudy','rainy','snowy'],input.weather,1),
    season:enumIndex(['spring','summer','autumn','winter','sakura'],input.season,1),
    time:enumIndex(['none','morning','midday','evening','night'],input.time)}},
    condition:['Good','Yielding','Soft','Heavy'][enumIndex(['good','yielding','soft','heavy'],input.groundCondition)],seed:input.seed>>>0};
}
// Align each runner to her own first movement rather than assuming the same
// gate RNG. The capture must include every clock tick from zero to the end of
// the window. HP observations are integers, so a sub-point error is expected.
function compareOpeningHp(expected,trace,length){
  const frames=expected.frames,dt=Math.fround(.0666);
  const dashLimit=.85*(20-(length-2000)/1000);
  const counts={runners:0,compared:0,excluded_sparse_or_short:0,excluded_dash_ended:0,
    negative_hp_traces:0,absolute_error_hp:0};
  for(let i=0;i<trace.p.length;i++){
    counts.runners++;
    if(trace.hp[i].some(value=>value<0))counts.negative_hp_traces++;
    const first=frames.findIndex(([,field])=>field[i][0]>0);
    const end=first+5;
    const simFirst=trace.p[i].findIndex(pos=>pos>0);
    if(first<1||simFirst<1||end>=frames.length||simFirst+5>=trace.hp[i].length ||
      frames[0][0]!==0||frames.slice(1,end+1).some(([time],k)=>time!==Math.fround(frames[k][0]+dt))){
      counts.excluded_sparse_or_short++;
      continue;
    }
    if(frames.slice(first,end+1).some(([,field])=>field[i][1]+.01>=dashLimit) ||
      trace.v[i].slice(simFirst,simFirst+6).some(v=>v>=dashLimit)){
      counts.excluded_dash_ended++;
      continue;
    }
    const recordedLoss=frames[first-1][1][i][2]-frames[end][1][i][2];
    const simulatedLoss=trace.hp[i][simFirst-1]-trace.hp[i][simFirst+5];
    counts.absolute_error_hp+=Math.abs(recordedLoss-simulatedLoss);
    counts.compared++;
  }
  return counts;
}
// A recording can skip ticks. Interpolate the Studio trace at the observed clock
// and stop comparing a runner as soon as either version crosses the line.
function nearestFront(positions,lanes,index){
  let nearest=null,nearestGap=2;
  for(let j=0;j<positions.length;j++){
    if(positions[j]===null)continue;
    const gap=positions[j]-positions[index];
    if(gap>0&&gap<nearestGap&&Math.abs(lanes[j]-lanes[index])<=(1-.6*gap/2)*.0416666716337204){
      nearest=j;nearestGap=gap;
    }
  }
  return nearest;
}
function compareTraffic(previous,actual,model,counts){
  for(let i=0;i<actual.p.length;i++){
    if(actual.p[i]===null)continue;
    const a=nearestFront(actual.p,actual.lane,i),b=nearestFront(model.p,model.lane,i);
    counts.observed_front_contacts+=Number(a!==null);
    counts.simulated_front_contacts+=Number(b!==null);
    counts.matching_front_contacts+=Number(a!==null&&a===b);
    if(!previous||previous[0].p[i]===null)continue;
    const laneMove=(now,last)=>{
      const change=now.lane[i]-last.lane[i];
      return Math.abs(change)>=1/36?Math.sign(change):0;
    };
    const observedMove=laneMove(actual,previous[0]),simulatedMove=laneMove(model,previous[1]);
    counts.observed_lane_moves+=Number(observedMove!==0);
    counts.simulated_lane_moves+=Number(simulatedMove!==0);
    counts.matching_lane_moves+=Number(observedMove!==0&&observedMove===simulatedMove);
    // Both releases are sampled on the recording's clock, including its gaps.
    // Count net crossings only when both endpoints resolve the pair's order.
    for(let j=0;j<i;j++){
      if(actual.p[j]===null||previous[0].p[j]===null)continue;
      const crossing=(now,last)=>{
        const old=last.p[i]-last.p[j],next=now.p[i]-now.p[j];
        return old*next<0?Math.sign(next):0;
      };
      const observed=crossing(actual,previous[0]),simulated=crossing(model,previous[1]);
      counts.observed_crossings+=Number(observed!==0);
      counts.simulated_crossings+=Number(simulated!==0);
      counts.matching_crossings+=Number(observed!==0&&observed===simulated);
    }
  }
}
function compareFrames(expected, race, finishes) {
  const tr=race.trace;
  const cursor=finishes.map(()=>0);
  const sums={samples:0,distance_m:0,speed_mps:0,lane_widths:0,opening_speeds_matched:0};
  const traffic={observed_front_contacts:0,simulated_front_contacts:0,matching_front_contacts:0,
    observed_crossings:0,simulated_crossings:0,matching_crossings:0,
    observed_lane_moves:0,simulated_lane_moves:0,matching_lane_moves:0,runner_samples:0};
  const trafficEnd=.95*Math.min(...expected.finish);
  let previous=null;
  for(const [time,field] of expected.frames){
    if(field.length!==finishes.length)throw Error('Incomplete recorded field frame');
    const rows=()=>({p:Array(field.length).fill(null),lane:Array(field.length).fill(null)});
    const actual=rows(),model=rows();
    for(let i=0;i<field.length;i++){
      if(time>=Math.min(finishes[i],expected.finish[i]))continue;
      const times=tr.t[i];
      while(cursor[i]+1<times.length && times[cursor[i]+1]<=time)cursor[i]++;
      const a=cursor[i],b=Math.min(a+1,times.length-1);
      if(time<times[a]-1e-7 || time>times[b]+1e-7)throw Error('Recorded time is outside the simulated trace');
      const weight=b===a?0:(time-times[a])/(times[b]-times[a]);
      const sample=values=>values[i][a]+(values[i][b]-values[i][a])*weight;
      const [position,speed,,lane]=field[i];
      const simulatedSpeed=sample(tr.v);
      if(time===0)sums.opening_speeds_matched+=Number(Math.abs(simulatedSpeed-speed)<0.005);
      sums.samples++;
      actual.p[i]=position;actual.lane[i]=lane;
      model.p[i]=sample(tr.p);model.lane[i]=sample(tr.lane)/race.metadata.course_width;
      sums.distance_m+=Math.abs(model.p[i]-position);
      sums.speed_mps+=Math.abs(simulatedSpeed-speed);
      sums.lane_widths+=Math.abs(model.lane[i]-lane);
    }
    if(time<trafficEnd){
      traffic.runner_samples+=actual.p.filter(p=>p!==null).length;
      compareTraffic(previous,actual,model,traffic);
      previous=[actual,model];
    }
  }
  sums.traffic=traffic;
  return sums;
}

function compareEvents(observed,simulated,byId){
  const groups=new Map();
  for(const [side,list] of [observed,simulated].entries()){
    for(const [runner,id,time] of list){
      const key=runner+'/'+id;
      if(!groups.has(key))groups.set(key,[[],[]]);
      groups.get(key)[side].push(time);
    }
  }
  let matched=0,timed=0,error_s=0;
  for(const [actual,model] of groups.values()){
    matched+=Math.min(actual.length,model.length);
    // With a missing repeat we cannot identify which occurrence was missed.
    if(actual.length!==model.length)continue;
    actual.sort((a,b)=>a-b);model.sort((a,b)=>a-b);
    timed+=actual.length;
    actual.forEach((time,i)=>error_s+=Math.abs(time-model[i]));
  }
  if(byId){
    for(const [key,[actual,model]] of groups){
      const id=key.slice(key.indexOf('/')+1);
      const counts=byId[id]??={observed:0,simulated:0,matched:0,observed_owners:0,simulated_owners:0,matched_owners:0,
        matched_within_3s:0,equal_count_timed:0,absolute_timing_error_s:0};
      counts.observed+=actual.length;
      counts.simulated+=model.length;
      counts.matched+=Math.min(actual.length,model.length);
      counts.observed_owners+=Number(actual.length>0);
      counts.simulated_owners+=Number(model.length>0);
      counts.matched_owners+=Number(actual.length>0&&model.length>0);
      actual.sort((a,b)=>a-b);model.sort((a,b)=>a-b);
      if(actual.length===model.length){
        counts.equal_count_timed+=actual.length;
        actual.forEach((time,i)=>counts.absolute_timing_error_s+=Math.abs(time-model[i]));
      }
      // Chronological, one-to-one matches within the same runner and skill.
      let i=0,j=0;
      while(i<actual.length&&j<model.length){
        if(actual[i]<model[j]-3)i++;
        else if(model[j]<actual[i]-3)j++;
        else {counts.matched_within_3s++;i++;j++;}
      }
    }
  }
  return {fields:1,observed:observed.length,simulated:simulated.length,matched,timed,error_s};
}

function compareStarts(expected,race,byId){
  const starts={};
  if(expected.skillStarts){
    const simulated=race.trace.skills.flatMap((skills,i)=>skills.map(s=>[i,s.id,s.start]));
    starts.learned_skills=compareEvents(expected.skillStarts,simulated,byId);
  }
  if(expected.mechanicEvents){
    for(const [kind,name] of [[4,'Spot Struggle'],[5,'Dueling'],[6,'Power Release']]){
      const observed=expected.mechanicEvents.filter(e=>e[0]===kind).map(([,i,t])=>[i,name,t]);
      const simulated=race.events.filter(e=>e.text===name && e.skill_id===undefined).map(e=>[e.runner_id,name,e.time]);
      starts[name]=compareEvents(observed,simulated);
    }
  }
  return starts;
}

function summarizeTraces(rows){
  const sums={samples:0,distance_m:0,speed_mps:0,lane_widths:0,opening_speeds_matched:0};
  const events={},openingHp={},traffic={};
  for(const row of rows){
    for(const key of Object.keys(sums))sums[key]+=row.frames[key];
    for(const [key,value] of Object.entries(row.frames.opening_hp))openingHp[key]=(openingHp[key]??0)+value;
    for(const [key,value] of Object.entries(row.frames.traffic))traffic[key]=(traffic[key]??0)+value;
    for(const [name,counts] of Object.entries(row.starts)){
      const group=events[name]??={};
      for(const [key,n] of Object.entries(counts))group[key]=(group[key]??0)+n;
    }
  }
  for(const group of Object.values(events)){
    group.mean_absolute_timing_error_s=group.timed?group.error_s/group.timed:null;
    delete group.error_s;
  }
  openingHp.mean_absolute_six_tick_hp_error=openingHp.compared?openingHp.absolute_error_hp/openingHp.compared:null;
  return {runner_frames:sums.samples,opening_speeds_matched:sums.opening_speeds_matched,opening_hp:openingHp,traffic,
    mean_absolute_distance_error_m:sums.samples?sums.distance_m/sums.samples:null,
    mean_absolute_speed_error_mps:sums.samples?sums.speed_mps/sums.samples:null,
    mean_absolute_lane_error_in_course_widths:sums.samples?sums.lane_widths/sums.samples:null,starts:events};
}

function evaluate(file) {
  const bytes=fs.readFileSync(path.join(directory,file));
  const {input,expected}=JSON.parse(gunzipSync(bytes));
  const info={file,sha256:hash(bytes),course_id:input.courseId,grade:input.grade,seed:input.seed,runners:input.horses.length};
  const observed=expected.finish;
  if(!Array.isArray(observed)||observed.length!==input.horses.length||observed.some(t=>!Number.isFinite(t)||t<=0))
    throw Error('Missing official finish observations in '+file);
  const winner=observed.indexOf(Math.min(...observed));
  if(observed.filter(t=>t===observed[winner]).length>1)return {...info,excluded:'Tied observed winner'};
  let request;
  try{request=scenario(input);}catch(e){return {...info,excluded:e.message};}
  const wins=Array(observed.length).fill(0);
  const skills={},repeatedSkills={};
  const trainedOwners=Object.fromEntries([...nearSkills].map(id=>[id,input.horses.filter(h=>h.skills.some(s=>String(s.skillId)===id)).length]));
  const recordedNear=(expected.skillStarts||[]).filter(e=>nearSkills.has(String(e[1])));
  let seedTimes,frames,starts,nearEvents,matchingGateLanes=0;
  for(let sample=0;sample<samples;sample++){
    const seed=(input.seed+Math.imul(sample,0x9e3779b9))>>>0;
    const race=ctx.UmalatorBridge.run_field({...request,seed});
    if(race.error)return {...info,excluded:race.error};
    if(race.results.length!==wins.length||race.results.some(r=>!Number.isFinite(r.finish_time)))throw Error('Invalid result for '+file);
    wins[race.results[0].id]++;
    const simulatedNear=race.trace.skills.flatMap((list,i)=>list.filter(s=>nearSkills.has(s.id)).map(s=>[i,s.id,s.start]));
    for(const list of race.trace.skills)for(const s of list){
      const p=s.activation_context?.proximity;
      if(!p||s.activation_context.forced_by)continue;
      if(s.id==='201662'||s.id==='201661'||s.id==='201651'){
        if(s.start<10||p.seconds<3||p.gap_m>2.5||p.lateral_m>Math.fround(.0556)*11.25)
          throw Error('Invalid natural proximity activation in '+file+' for '+s.id);
      }
    }
    if(expected.skillStarts)compareEvents(recordedNear,simulatedNear,repeatedSkills);
    if(sample===0){
      nearEvents={observed:recordedNear,simulated:simulatedNear};
      seedTimes=Array(wins.length);
      for(const r of race.results)seedTimes[r.id]=r.finish_time;
      frames=compareFrames(expected,race,seedTimes);
      frames.opening_hp=compareOpeningHp(expected,race.trace,request.course.distance);
      starts=compareStarts(expected,race,skills);
      const opening=expected.frames[0];
      if(opening[0]!==0||opening[1].length!==wins.length)throw Error('Missing opening frame in '+file);
      for(let i=0;i<wins.length;i++){
        const observedLane=opening[1][i][3];
        const simulatedLane=race.trace.lane[i][0]/race.metadata.course_width;
        matchingGateLanes+=Number(Math.abs(simulatedLane-observedLane)<=.00011);
      }
    }
  }
  return {...info,observed_winner:winner,seed_winner:seedTimes.indexOf(Math.min(...seedTimes)),win_counts:wins,
    strategies:input.horses.map(h=>h.strategy==='Nige'&&h.skills.some(s=>s.skillId==='202051')?'Oonige':h.strategy),
    matching_gate_lanes:matchingGateLanes,observed_times:observed,simulated_times:seedTimes,frames,starts,skills,
    near_lane_events:nearEvents,repeatedSkills,trainedOwners};
}
if(!isMainThread){
  parentPort.postMessage(workerData.map(evaluate));
}else{
  const files=fs.readdirSync(directory).filter(f=>f.endsWith('.json.gz')).sort();
  if(!files.length)throw Error('No compressed official fixtures found.');
  const rows=jobs===1?files.map(evaluate):(await Promise.all(Array.from({length:jobs},(_,i)=>new Promise((resolve,reject)=>{
    const w=new Worker(new URL(import.meta.url),{workerData:files.filter((_,j)=>j%jobs===i),argv:process.argv.slice(2)});
    let records;
    w.once('message',message=>{records=message;});w.once('error',reject);
    w.once('exit',code=>!code&&records?resolve(records):reject(Error('Comparison worker failed: '+code)));
  })))).flat().sort((a,b)=>a.file.localeCompare(b.file));
  function summary(rows){
    let same=0,err=0,bias=0,n=0,brier=0,uniform=0,winningProbability=0;
    const byStyle=Object.fromEntries(styles.map(style=>[style,{starts:0,observed_wins:0,simulated_wins:0}]));
    for(const row of rows){
      same+=Number(row.observed_winner===row.seed_winner);
      for(let i=0;i<row.runners;i++){
        const d=row.simulated_times[i]-row.observed_times[i];err+=Math.abs(d);bias+=d;n++;
        const style=byStyle[row.strategies[i]];
        style.starts++;style.observed_wins+=Number(i===row.observed_winner);style.simulated_wins+=row.win_counts[i];
        brier+=(row.win_counts[i]/samples-Number(i===row.observed_winner))**2;
      }
      uniform+=1-1/row.runners;winningProbability+=row.win_counts[row.observed_winner]/samples;
    }
    return {races:rows.length,runners:n,courses:new Set(rows.map(r=>r.course_id)).size,seed_winner_matches:same,
      matching_gate_lanes:rows.reduce((n,row)=>n+row.matching_gate_lanes,0),
      mean_absolute_finish_error_s:n?err/n:null,mean_signed_finish_error_s:n?bias/n:null,
      mean_simulated_probability_of_observed_winner:rows.length?winningProbability/rows.length:null,
      multiclass_brier:rows.length?brier/rows.length:null,uniform_brier:rows.length?uniform/rows.length:null,
      by_style:byStyle,...summarizeTraces(rows)};
  }
  const compared=rows.filter(r=>!r.excluded);
  const skills={},repeatedSkills={},trainedOwners={};
  function addSkillCounts(total,field){
    for(const [id,counts] of Object.entries(field)){
      const overall=total[id]??={};
      for(const [key,n] of Object.entries(counts))overall[key]=(overall[key]??0)+n;
    }
  }
  for(const row of compared){
    addSkillCounts(skills,row.skills);addSkillCounts(repeatedSkills,row.repeatedSkills);
    for(const [id,n] of Object.entries(row.trainedOwners))trainedOwners[id]=(trainedOwners[id]??0)+n;
    // Retain the per-field audit for the near-lane skill families in this review.
    row.near_lane_skills=Object.fromEntries(Object.entries(row.skills).filter(([id])=>
      nearSkills.has(id)));
    delete row.skills;delete row.repeatedSkills;delete row.trainedOwners;
  }
  const report={source:'https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy',
    bundle_sha256:hash(bundle),samples_per_field:samples,legacy_g1_override:legacyGrade,
    captures:rows.length,excluded_count:rows.length-compared.length,summary:summary(compared),g1:summary(compared.filter(r=>r.grade==='g1')),skills,
    near_lane_skill_owners:trainedOwners,near_lane_skills_all_seeds:repeatedSkills,rows};
  fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');
  console.log(JSON.stringify({captures:rows.length,excluded:report.excluded_count,...report.summary}));
}
