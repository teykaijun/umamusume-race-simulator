import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';

const at = path => fileURLToPath(new URL(path, import.meta.url));
const output = at('../builds/competition-probe.js');
await buildBundle(at('field_competitions.ts'), output, 'global', 'Probe');
const ctx = {};
vm.runInNewContext(fs.readFileSync(output, 'utf8'), ctx);
const {spotStruggles, spotDuration, FieldDuels, onDuelStraight} = ctx.Probe;
const powerContext = {};
await buildBundle(at('power_release.ts'), output, 'global', 'Probe');
vm.runInNewContext(fs.readFileSync(output,'utf8'), powerContext);
const {PowerReserve, qualifyingPower} = powerContext.Probe;
const near=(a,b)=>assert.ok(Math.abs(a-b)<1e-5,`${a} vs ${b}`);
near(qualifyingPower(1201,0,0),1201);
near(qualifyingPower(1400,2,40),1492);
near(qualifyingPower(1180,0,40),1220);
let elapsed=0;
function ticks(reserve,frames,pace=0,rushed=false,struggle=false,pos=100,spurt=false) {
  for(let i=0;i<frames;i++) reserve.tick(1/15,elapsed+=1/15,pos,pace,rushed,struggle,spurt);
}
const charged=new PowerReserve(1400,2,2000,3);
ticks(charged,14);
near(charged.bank,0);
ticks(charged,1);
near(charged.bank,4.2*.75);
ticks(charged,30,2);
near(charged.bank,(4.2+2*6.7)*.75);
ticks(charged,60,0,true,true);
const penalized=(4.2+2*6.7)*.75*.8*.95;
near(charged.bank,penalized);
ticks(charged,36);
near(charged.bank,penalized);
ticks(charged,1);
near(charged.bank,penalized+4.2*.75);
ticks(charged,30,0,false,false,830); // 10 × floor(2000/24)
near(charged.bank,penalized+4.2*.75);
ticks(charged,1,0,false,false,1350,true);
near(charged.release.duration,charged.bank*Math.sqrt(2000)*.875/1450);
near(charged.acceleration,Math.sqrt(200*130)*.001*.9*.8*.98);
ticks(charged,30,0,false,false,1400,true);
near(charged.acceleration,0);
const tooShort=new PowerReserve(1400,1,1200,1);
ticks(tooShort,15);
ticks(tooShort,1,0,false,false,801,true);
assert.equal(tooShort.release,undefined,'A bank below 0.2 seconds gives no release');
for(const [power,style,distance,bucket,gain,durationFactor,accelFactor] of [
  [1201,5,1200,1,1,.45,1], [1300,4,1600,2,.7,1,.75], [1500,3,3200,4,1,.8,1]
]) {
  const reserve=new PowerReserve(power,style,distance,bucket);
  ticks(reserve,150);
  ticks(reserve,1,0,false,false,distance*2/3,true);
  near(reserve.release.duration,42*gain*Math.sqrt(distance)*durationFactor/1450);
  near(reserve.acceleration,Math.sqrt((power-1200)*130)*.001*accelFactor);
}
const runner = (id, overrides = {}) => ({id, gate:id+1, rank:id+1, strategy:1, pos:599-id, lane:.1,
  speed:20, finalStraight:true, hpRatio:.5, ...overrides});
const members = set => [...set].sort();
const spot = (field, time=0) => members(spotStruggles(field,2400,time));
assert.deepEqual(spot([runner(0,{pos:603}),runner(1,{pos:599.5})]),[0,1]);
assert.deepEqual(spot([runner(0,{pos:602}),runner(1,{pos:601})]),[]);
assert.deepEqual(spot([runner(0,{pos:149}),runner(1,{pos:148})]),[]);
assert.deepEqual(spot([runner(0,{pos:155,strategy:5}),runner(1,{pos:137}),runner(2,{pos:136})]),[1,2]);
assert.deepEqual(spot([runner(0),runner(1,{strategy:5})]),[]);
assert.deepEqual(spot([runner(0),runner(1,{lane:.4})]),[]);
assert.deepEqual(spot([runner(0),runner(1,{pos:590}),runner(2,{pos:589})]),[]);
assert.deepEqual(spot([runner(0,{spotStarted:true}),runner(1),runner(2)]),[]);
assert.deepEqual(spot([runner(0,{strategy:2}),runner(1),runner(2)]),[]);
assert.deepEqual(spot([runner(0,{pos:602}),runner(1,{pos:601}),runner(2,{pos:599})]),[0,2]);
const active = (id, opts) => runner(id,{spotStarted:true,spotActive:true,spotExpires:12,...opts});
assert.deepEqual(spot([active(0,{pos:610}),active(1,{pos:604})]),[]);
assert.deepEqual(spot([active(0,{pos:610}),active(1,{pos:609}),active(2,{pos:604})]),[0,1,2]);
assert.deepEqual(spot([active(0,{pos:610}),active(1,{pos:609}),active(2,{pos:603.999})]),[0,1]);
assert.deepEqual(spot([active(0,{}),active(1,{spotExpires:4})],4),[0]);
assert.deepEqual(spot([active(0,{pos:610}),active(1,{pos:604,spotExpires:4})],4),[]);
assert.deepEqual(spot([active(0,{pos:599,spotExpires:4}),active(1,{pos:598}),active(2,{pos:590})],4),[1]);
assert.deepEqual(spot([active(0,{pos:801}),active(1,{pos:800})]),[]);
assert.equal(spotDuration(1200,1),Math.sqrt(840000)*.012);
assert.equal(spotDuration(1200,7),spotDuration(1200,1)*.1);

const a=runner(0), b=runner(1);
let duels=new FieldDuels();
const duel=(field,time=0)=>members(duels.step(field,time));
const reset=()=>{duels=new FieldDuels();};
assert.deepEqual(duel([a,b]),[]);
assert.deepEqual(duel([a,{...b,hpRatio:.14,speed:21}],2),[]);
assert.deepEqual(duel([a,b],2.1),[0,1]);
reset();
assert.deepEqual(duel([a,b,runner(2,{lane:1})]),[]);
assert.deepEqual(duel([a,{...b,lane:1},runner(2)],1.5),[]);
assert.deepEqual(duel([a,{...b,lane:1},runner(2)],2.1),[]);
assert.deepEqual(duel([a,{...b,lane:1},runner(2)],3.5),[0,2]);
const old=(id,opts)=>runner(id,{duelStarted:true,duelActive:true,...opts});
reset();
duel([a,b]); duel([a,b],2);
assert.deepEqual(duel([old(0,{pos:605}),old(1,{pos:600})]),[0,1]);
assert.deepEqual(duel([old(0,{pos:605.001}),old(1,{pos:600})]),[]);
assert.deepEqual(duel([old(0,{hpRatio:.049}),old(1,{})]),[1]);
assert.deepEqual(duel([old(0,{duelActive:false}),old(1,{})]),[1]);
assert.deepEqual(duel([old(0,{duelActive:false}),b],10),[]);

// Two simultaneous groups cannot extend one another's duel through separation.
reset();
const grouped=[a,b,runner(2,{pos:585,rank:2}),runner(3,{pos:586})];
duel(grouped); assert.deepEqual(duel(grouped,2),[0,1,2,3]);
assert.deepEqual(duel([old(0,{pos:605}),old(1,{pos:590}),old(2,{pos:604}),old(3,{pos:589})],3),[]);

// The longest-standing eligible peer is selected before checking her history.
// The corner-side runner can be invited, but cannot initiate her own duel.
reset();
const opening=[a,b,runner(2,{pos:598,hpRatio:.14,rank:2}),runner(3,{pos:580,finalStraight:false})];
duel(opening); assert.deepEqual(duel(opening,2),[0,1]);
const later=[old(0,{pos:599,duelActive:false}),old(1,{pos:610,duelActive:false}),opening[2],runner(3,{pos:597,finalStraight:false})];
duel(later,3);
later[2]={...later[2],hpRatio:.5};
assert.deepEqual(duel(later,5),[]);

reset();
duel([a,b]);
assert.deepEqual(duel([{...a,pos:1602.906,finished:true,finalStraight:false,speed:25.68},
  {...b,pos:1599.928,speed:25.32}],2),[0,1]);
reset();
duel([a,b]);
assert.deepEqual(duel([{...a,finished:true,finalStraight:false},{...b,finished:true,finalStraight:false}],2),[]);

const straightOnly={corners:[],straights:[{start:0,end:649.9},{start:650,end:1000}]};
assert.equal(onDuelStraight(straightOnly,800),false,'Niigata turf 1000 m never opens duel entry');
const curved={corners:[{start:825,length:250}],straights:[{start:1075,end:1600}]};
assert.equal(onDuelStraight(curved,1075),true);
assert.equal(onDuelStraight(curved,1600),false);

for (const region of ['global','jp']) {
  const runtime={console};
  await buildBundle(at('bridge.ts'),output,region);
  vm.runInNewContext(fs.readFileSync(output,'utf8'),runtime);
  const bridge=runtime.UmalatorBridge;
  const base={name:'Front',speed:1200,stamina:1600,power:1600,guts:900,wisdom:600,
    mood:0,strategy:0,distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',skills:[]};
  const courses=JSON.parse(fs.readFileSync(at('../data/catalog_'+region+'.json'))).courses;
  const run=(distance,options={},stats={})=>{
    const course=courses.find(c=>c.distance===distance&&c.surface==='Turf');
    const result=bridge.run_field({course:{...course,race_options:{simulation_mode:'field',rushed:false,...options}},
      roster:[{...base,...stats,id:0},{...base,...stats,id:1}],seed:10,condition:'Good'});
    assert.equal(result.error,undefined);
    return result;
  };
  const race=run(2500);
  const notices=(r,text)=>r.events.filter(e=>e.text===text);
  for (const mode of ['field','comparison']) {
    const straight={course:{...courses.find(c=>c.id==='10301'),race_options:{simulation_mode:mode,
      rushed:false,dueling:true,lane_movement:false}},roster:[{...base,id:0},{...base,id:1}],seed:10,condition:'Good'};
    const enabled=bridge.run_once(straight);
    straight.course.race_options.dueling=false;
    const disabled=bridge.run_once(straight);
    assert.equal(enabled.error,undefined);
    assert.equal(notices(enabled,'Dueling').length,0);
    assert.deepEqual(enabled.results,disabled.results,'Cornerless Niigata ignores the Dueling option in '+mode);
  }
  assert.equal(notices(race,'Spot Struggle').length,2);
  assert.equal(notices(run(2500,{field_spot_struggle:false}),'Spot Struggle').length,0);
  assert.equal(notices(race,'Power Release').length,2);
  for (const event of notices(race,'Power Release')) {
    near(event.acceleration,Math.sqrt(400*130)*.001*.98);
    near(event.duration,event.stored*50*.8/1450);
  }
  const noSpot=run(2500,{field_spot_struggle:false});
  near(notices(noSpot,'Power Release')[0].acceleration,Math.sqrt(400*130)*.001);
  const course=courses.find(c=>c.distance===2500&&c.surface==='Turf');
  for(const mode of ['field','comparison']) for(const [track,expected] of [['Good',2],['Soft',0]]) {
    const request={roster:[0,1].map(id=>({...base,id,power:1170,skills:['200152']})),
      course:{...course,race_options:{simulation_mode:mode,rushed:false,field_spot_struggle:false,lead_competition:false}},condition:track,seed:10};
    const result=mode==='field'?bridge.run_field(request):bridge.run_once(request);
    assert.equal(result.error,undefined);
    assert.equal(notices(result,'Power Release').length,expected,'Only activated gate Power counts in '+mode);
    if(expected) near(notices(result,'Power Release')[0].acceleration,Math.sqrt(10*130)*.001);
  }
  assert.equal(race.trace.skills.flat().length,0);
  assert.equal(notices(race,'Stamina Contest').length,region==='jp'?2:0);
  assert.equal(notices(run(2000),'Stamina Contest').length,0);
  assert.equal(notices(run(2500,{},{power:1200,stamina:1200}),'Power Release').length,0);
  const delayed=run(2500,{},{stamina:450,power:1500});
  assert.ok(notices(delayed,'Power Release').some(e=>e.position>2500*2/3+15));
  assert.equal(notices(run(3200,{},{stamina:1,guts:1}),'Power Release').length,0,
    'Absent affordable spurt must never release at 60 m remaining');
}
console.log('PASS: shared and regional competition boundaries, spurt timing, events, and skill accounting');
