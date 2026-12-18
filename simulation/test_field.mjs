import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
import {inspectFieldSkillDefinition,FIELD_LIVE_CONDITIONS} from './field_support.mjs';
const here=path.dirname(fileURLToPath(import.meta.url)),root=path.resolve(here,'..');
const output=path.join(root,'builds/field-probe.js');
await buildBundle(path.join(here,'test_field_probe.ts'),output,'global','FieldProbe');
const context={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),context);const api=context.FieldProbe;
// Follow the same pacemaker across several observed order changes. A runner
// passing between section checks must not silently replace her.
const pacer=new api.FieldPacemaker();
const pick=(positions,styles)=>{
  const field=positions.map((pos,id)=>({id,pos,strategy:styles[id],rank:1+positions.filter(p=>p>pos).length}));
  return pacer.select(field,2400).id;
};
assert.equal(pick([1,0,0],[1,5,3]),0);
assert.equal(pick([55,57,59],[1,5,3]),0);
assert.equal(pick([98,99,101],[1,5,3]),1);
assert.equal(pick([199,198,201],[1,5,3]),2);
assert.equal(pick([210,202,205],[1,5,3]),0);
let checks=0;function check(ok,message){checks++;assert.ok(ok,message);}function equal(a,b,message){checks++;assert.deepEqual(JSON.parse(JSON.stringify(a)),JSON.parse(JSON.stringify(b)),message);}
const snap=(id,pos,lane,speed=20)=>({id,gate:id+1,pos,lane,speed,targetSpeed:speed,strategy:2,effectiveStrategy:2,rank:id+1,finished:false});
check(api.controlledPace({pos:0,gap:0,startDash:true,strategy:2,otherStrategy:1}).state===2,'A chaser level with the pacemaker can pace down on the first moving tick');
const me=snap(0,100,.2),front=snap(1,101,.2),side=snap(2,100,.28);
check(api.findNeighbors(me,[me,front,side],1.5).front.id===1,'A real nearby forward body blocks');
check(api.findNeighbors(me,[me,snap(1,102,.2)],1.5).front===null,'2m is outside strict front-block bound');
check(api.findNeighbors(me,[me,snap(1,101,.3)],1.5).front===null,'A different lane does not front-block');
check(api.findNeighbors(me,[me,side],1.5).outside,'Nearby outer runner side-blocks');
check(!api.findNeighbors(me,[me,snap(1,101.0501,.28)],1.5).outside,'More than1.05m is outside strict side-block bound');
for(const dt of [1/15,1/30,1/60]) {
  const one=api.integrateLane(.2,.8,0,1200,1,0,false,1.5,0,dt,false);
  check(Math.abs(one.lane-.2-.03*dt*dt)<1e-12,'Lane displacement includes both acceleration and elapsed time');
  equal(api.integrateLane(.2,.8,0,1200,1,0,false,1.5,0,dt,true),{lane:.2,speed:.03*dt},'Side body stops displacement while lateral acceleration continues');
}
let at=.2,speed=0;for(let i=0;i<15;i++){const v=api.integrateLane(at,.8,speed,1200,1,0,false,1.5,0,1/15,false);at=v.lane;speed=v.speed;}
check(at>.214&&at<.218,'One second of acceleration travels about.016 normalized widths, not15times farther');
const left=api.integrateLane(.5,0,.03,1200,1,0,false,1.5,0,1/15,false);
check(Math.abs(left.lane-(.5-.03*1.5/15))<1e-12,'Inward movement uses1+lane multiplier');
check(api.controlledPace({gap:1}).state===2,'Chaser close behind actual pacer enters pace down');
check(api.controlledPace({gap:30}).state===1,'Chaser far behind actual pacer enters pace up');
check(api.controlledPace({gap:1,buff:true}).state===0,'Positive speed skill prevents pace down');
check(api.controlledPace({gap:1,state:2,buff:true}).state===0,'Positive speed skill exits pace down');
check(api.controlledPace({gap:1,pos:1000}).state===0,'Position keep ends at10/24of2400m');
for(const count of [9,12,18])check(api.gateFrame(count,count)===8,'Outside gate maps to frame8');
const live={self:{rank:4,gate:4},front:front,frontTime:1.25,sideTime:0,target:front,targetTime:2,moving:true};
check(api.evaluateLive('order==4',live)&&!api.evaluateLive('order==1',live),'Rank conditions use actualrank, not broad assumptions');
check(api.evaluateLive('order_rate<=50',live)&&!api.evaluateLive('order_rate<=30',live),'Rank percentage thresholds round from fieldsize');
check(api.evaluateLive('blocked_front_continuetime>=1',live),'Blocking duration predicate reads elapsed contacttime');
check(!api.evaluateLive('blocked_side_continuetime>=1',live),'Missing side-block cannot randomly satisfy duration');
check(api.evaluateLive('is_overtake==1',live),'Passing predicate uses a real target');
const targetContext={self:{...me,speed:21,targetSpeed:22},field:[{...me,speed:21,targetSpeed:22},snap(1,110,.25,20)],front:null};
check(api.fieldMechanics.chooseTarget(targetContext,{distance:2400,corners:[],laneMax:15000})?.id===1,'A10m target catchable in10s qualifies under published15s horizon');
check(api.fieldMechanics.chooseTarget(targetContext,{distance:2400,corners:[{start:250,length:100}],laneMax:15000})?.id===1,'First-corner lane restriction does not erase the actual passing target');
targetContext.field[1]={...targetContext.field[1],pos:116};
check(api.fieldMechanics.chooseTarget(targetContext,{distance:2400,corners:[],laneMax:15000})===null,'A16s catch is outside15s horizon');
targetContext.field[1]={...targetContext.field[1],pos:110,targetSpeed:23};
check(api.fieldMechanics.chooseTarget(targetContext,{distance:2400,corners:[],laneMax:15000})===null,'A faster desired-speed runner is not a passingtarget');
const wideVision={...targetContext,self:{...me,speed:24,targetSpeed:24,visionMeters:35},field:[me,snap(1,121,.2,20)]};
check(api.fieldMechanics.chooseTarget(wideVision,{laneMax:15000})===null,'Extra vision cannot extend the 20 m acquisition radius');
const retained=snap(1,110,.7,20);
const looking={...wideVision,field:[me,retained]};
check(api.fieldMechanics.chooseTarget(looking,{laneMax:15000})===null,'A new passing rival must enter the vision cone');
looking.targets=[retained];
check(api.fieldMechanics.chooseTarget(looking,{laneMax:15000})?.id===1,'A catchable rival remains acquired after leaving the cone');
const blocker=snap(1,101,.2,16);
const speedState={startDash:false,currentSpeed:22,minSpeed:13,modifiers:{currentSpeed:{acc:1,err:0}}};
const capped=api.fieldMechanics.trafficSpeed(speedState,blocker,100);
check(Math.abs(capped-16*.994)<1e-9&&speedState.currentSpeed===capped,'A sampled front block caps both physical speed and a current-speed buff');
check(api.fieldMechanics.trafficSpeed({...speedState,currentSpeed:22},null,101)===23,'An open route releases the block on the next sample');
const insideBlock=api.findNeighbors(me,[me,snap(2,101.1,.14)],1.5);
check(!insideBlock.inside&&!insideBlock.innerBlocker,'An inside runner beyond side-contact distance cannot enforce lateral spacing');
const closeMe=snap(0,788.2689819335938,.02591502107679844),closeRival=snap(1,789.5291137695313,0);
check(api.findNeighbors(closeMe,[closeMe,closeRival],1.5).front?.id===1,'Recorded float32 boundary is inside the tapered block');
const laneRunner={id:0,laneSpeed:.03,holdUntil:-1,finalLane:-1,rng:{random:()=>0},context:{self:me,field:[me],...insideBlock},
  solver:{targetLane:me.lane,currentLane:me.lane,phase:1,horse:{power:1200},activeChangeLaneSkills:[],activeLaneMovementSkills:[],
    startDelayAccumulator:0,positionKeepState:0,hp:{hasRemainingHp:()=>true}}};
const laneCourse={distance:1200,laneMax:15000,corners:[{start:400,length:100}]};
api.fieldMechanics.updateLane(laneRunner,laneCourse,1/15,4,true);
check(laneRunner.solver.targetLane<me.lane,'An open middle-leg corridor permits an inward move');
const actualInside=snap(2,100,.14);
Object.assign(laneRunner.context,api.findNeighbors(me,[me,actualInside],1.5));
laneRunner.solver.targetLane=me.lane;
api.fieldMechanics.updateLane(laneRunner,laneCourse,1/15,5,true);
check(laneRunner.solver.targetLane>me.lane,'An actual side blocker makes the middle-leg runner seek outside clearance');
const packLead=snap(1,104,.2),rightBody=snap(2,104,.2+1/18),rear=snap(0,100,.2);
const pack={context:{self:rear,field:[rear,packLead,rightBody],front:packLead,target:packLead,targets:[packLead],inside:false,outside:false,
  insideSpace:.2,outsideSpace:1.3},finalLane:.5};
check(api.fieldMechanics.passingLane(pack,1.5,2)<rear.lane,'A chosen inside pass survives the final-corner outward preference');
const straight=api.trafficCourse('10301'),nakayama=api.trafficCourse('10504');
check(!straight.automatic&&straight.firstMove===30,'Niigata straight 1000 m carries the recorded lane-search override');
check(api.laneLimit(nakayama,874.99)===1.2&&api.laneLimit(nakayama,875)===.7&&api.laneLimit(nakayama,1450)===1,'Nakayama 2000 m changes width at both measured boundaries');
const track=api.trafficCourse('10606').metric;
check(Math.abs(api.courseTravel(track,2400,99,0,100,0,1)-1)<.004,'One metre down the Tokyo 2400 m opening straight uses roughly one metre of travel');
check(api.courseTravel(track,2400,400,.8,401,.8,1)<api.courseTravel(track,2400,400,0,401,0,1),'The outer Tokyo bend consumes more distance for the same gain');
check(api.courseTravel(track,2400,99,.2,100,.3,1)<.8,'Crossing over one metre of track consumes part of the travel budget');
const baseSkill={wisdomCheck:1,alternatives:[{condition:'order==1',precondition:'',baseDuration:10000,effects:[{type:27,target:1,modifier:1000}]}]};
check(inspectFieldSkillDefinition(baseSkill).supported,'Live rank skill is field eligible');
const branchSkill=structuredClone(baseSkill);branchSkill.alternatives[0].condition='phase==0&order==1@phase==2&order>=5';
check(inspectFieldSkillDefinition(branchSkill).supported,'Live OR branches are compiled with branch-local regions');
for(const key of ['near_count','blocked_all_continuetime','is_other_character_activate_advantage_skill','change_order_onetime','overtake_target_time']) {
  const skill=structuredClone(baseSkill);skill.alternatives[0].condition=key+'==1';check(inspectFieldSkillDefinition(skill).supported,`${key} has a live field implementation`);
}
for(const key of ['order','is_badstart','lastspurt','activate_count_all']) {
  const skill=structuredClone(baseSkill);skill.alternatives[0].precondition=key+'==1';check(inspectFieldSkillDefinition(skill).supported,'Dynamic preconditions have persistent field latches');
}
const catalog=JSON.parse(fs.readFileSync(path.join(root,'data/catalog_global.json'),'utf8'));
const base={id:0,name:'Field A',color:'#55ddd4',hair:'#87684d',strategy:1,speed:1200,stamina:1100,power:1100,guts:600,wisdom:1000,mood:2,
  distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:[]};
const course=distance=>catalog.courses.find(c=>c.distance===distance&&c.surface==='Turf');
const cases=[];
for(const [name,n,distance,condition,seed] of [['two',2,1200,'Good',13579],['nine',9,2400,'Soft',24680],['twelve-live-skills',12,2400,'Yielding',86420],['eighteen',18,1600,'Heavy',111],['nine-live-skill-families',9,2400,'Good',24680]]) {
  const request={roster:Array.from({length:n},(_,i)=>({...base,id:i,name:`Runner${i+1}`,strategy:i%4,speed:950+i*17,power:850+i*12,wisdom:600+i*13,
    skills:n===9||n===12?['900201','200352']:[]})),
    course:{...(n===12?catalog.courses.find(c=>c.track_name==='Tokyo'&&c.distance===2400&&c.surface==='Turf'):course(distance)),race_options:{simulation_mode:'field',skill_wisdom_check:false}},condition,seed};
  if(name==='nine-live-skill-families') {
    const chosen=[['202051','201522','202161','200352'],['910071','201261','201532'],
      ['900011','201542','201162'],['900011','201552','200352'],['201522','201012','210011'],
      ['900531','201532','200352'],['910341','201542','201442'],['900011','201552','202362'],
      ['900251','201522','200352']];
    request.roster.forEach((r,i)=>{r.skills=chosen[i];r.training_wins=25;r.fan_count=180000;r.team_id=i<3?1:i<6?2:0;r.popularity=i+1;});
  }
  const original=JSON.stringify(request),once=api.run_field(request);check(!once.error,`${name} simulates: ${once.error}`);
  equal(api.run_field(request),once,'Repeated field seed is deterministic');
  equal(api.run_once(request),once,'run_once field dispatch equalsrun_field');
  check(JSON.stringify(request)===original,'Field simulation does not mutate request');
  check(once.results.length===n,'Every enteredrunner finishes');
  check(once.events.every(e=>e.time<=Math.max(...once.results.map(r=>r.finish_time))+1e-9),'All race events are reachable before the final finish timestamp');
  equal(once.results.map(r=>r.place),Array.from({length:n},(_,i)=>i+1),'Results have complete distinct places');
  check(once.metadata.step===Math.fround(.0666)&&once.metadata.mode==='field','Global field uses the recorded clock step');
  for(let i=0;i<n;i++) {
    const t=once.trace.t[i],p=once.trace.p[i];
    check(t.length===p.length&&t[0]===0&&p[0]===0,'Trace records actualgateframezero');
    check(once.trace.v[i][0]===3&&p.every((d,f)=>d>0||once.trace.v[i][f]===3),'Initial and held-gate frames retain 3 m/s');
    check(t.slice(1,-1).every((v,f)=>v===Math.fround(t[f]+Math.fround(.0666))),'Global replay timestamps use the observed accumulated float32 clock');
    check(once.trace.hp[i].every(hp=>hp>=0&&hp<=once.trace.max_hp[i]),'Movement and traffic corrections keep HP within its bounds');
    for(const key of ['v','hp','lane','pace','blocked_by','overtake_target','rank'])check(once.trace[key][i].length===t.length,'Everytracechannelhasmatchinglength');
    for(let f=1;f<t.length;f++) {
      check(t[f]>t[f-1]&&p[f]>=p[f-1],'Forward monotonic distance/time');
      check(Number.isFinite(once.trace.v[i][f])&&once.trace.v[i][f]>=0,'Finite nonnegative physicalspeed');
      check(once.trace.lane[i][f]>=0&&once.trace.lane[i][f]<=once.metadata.max_lane,'Lateral position remains inside track');
    }
    check(p.at(-1)===distance,'Terminaldistanceisexactfinish');
  }
  const forward=api.reverseField(request,false),reverse=api.reverseField(request,true);
  equal(reverse,forward,'Reversing solver iteration does not change any field output');
  const reordered={...request,roster:request.roster.slice().reverse()},other=api.run_field(reordered);
  equal(other.results.map(r=>[r.id,r.finish_time]),once.results.map(r=>[r.id,r.finish_time]),'Reordering request array preserves stable gate/ID streams');
  if((n===9||n===12)&&name!=='nine-live-skill-families') {
    const activations=once.trace.skills.flatMap((skills,i)=>skills.filter(s=>s.id==='900201').map(s=>({i,...s})));
    check(activations.length>0&&activations.length<n,'Only actual leader candidates can fire rank1 skill');
    for(const activation of activations) {
      const f=Math.max(0,once.trace.t[activation.i].findIndex(time=>time>=activation.start)-1);
      check(once.trace.rank[activation.i][f]===1,'Angling and Scheming activation reads previous snapshot actual rank1');
    }
    check(once.trace.skills.flat().some(s=>s.id==='200352'),'Actual recovery skill still activates infield');
  }
  if(name==='nine-live-skill-families'){check(once.trace.skills.flat().some(s=>s.id==='900011'),'New native fixture includes actual Shooting Star');check(once.trace.skills.flat().some(s=>s.id==='910071'),'New native fixture includes actual random-gold dispatch');}
  cases.push({name,request,once:JSON.parse(JSON.stringify(once))});
}
const interaction=cases[1].once;
check(interaction.trace.pace.flat().some(x=>x==='Pace down'),'Fullfieldproducesphysicalpacedown');
check(interaction.trace.pace.flat().some(x=>x==='Pace up'),'Fullfieldproducesphysicalpaceup');
check(interaction.trace.blocked_by.flat().some(x=>x>=0),'Fullfieldhasrealblockers');
check(interaction.trace.overtake_target.flat().some(x=>x>=0),'Fullfieldhasrealpassingtargets');
if(process.argv.includes('--write-golden'))fs.writeFileSync(path.join(root,'tests/field_golden.json'),JSON.stringify({schema:1,cases},null,2)+'\n');
console.log(`PASS ${checks} field checks; ${cases.length} complete field scenarios.`);
