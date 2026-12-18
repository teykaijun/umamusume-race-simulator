import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
import {applyReviewedPatches,patchIds} from './patches/global-fidelity.mjs';
const here=path.dirname(fileURLToPath(import.meta.url)),root=path.resolve(here,'..');
let checks=0;
const check=(ok,message)=>{checks++;assert.ok(ok,message);};
const near=(actual,expected,message)=>check(Math.abs(actual-expected)<1e-10,`${message}: ${actual} vs ${expected}`);
// Isolate actual effect application from condition sampling. Expectations below
// are explicit units/operators, not comparisons against another adapter output.
const effectEntry=path.join(root,'builds','skill-effect-probe.ts');
fs.writeFileSync(effectEntry,`import {RaceSolver} from '../third_party/umalator/uma-skill-tools/RaceSolver';
export function apply(type,modifier,scaling=1,roll=.5){
 const state:any={startDelay:.25,course:{distance:2400},pos:100,phase:1,activateCount:[0,0,0,0],activateCountLaterHalf:0,
  modifiers:{specialSkillDurationScaling:1},randomRolls:new Map(),usedSkills:new Set(),rng:{random:()=>roll},
  hp:{recover:value=>state.recovered=value},onSkillActivate(){}};
 RaceSolver.prototype.activateSkill.call(state,{skillId:'effect-probe',perspective:1,rarity:1,
  effects:[{type,modifier,baseDuration:0,durationScaling:1,valueScaling:scaling}]});
 return {startDelay:state.startDelay,recovered:state.recovered,roll:state.randomRolls.get('effect-probe')};
}`);
const effectOutput=path.join(root,'builds','skill-effect-probe.js');
await buildBundle(effectEntry,effectOutput,'global','EffectProbe');
const effectContext={console};vm.runInNewContext(fs.readFileSync(effectOutput,'utf8'),effectContext);
const effects=effectContext.EffectProbe;
near(effects.apply(10,.4).startDelay,.1,'Multiply-start-delay uses ×0.4, not +0.4');
near(effects.apply(14,.085).startDelay,.085,'Set-start-delay replaces the old delay');
near(effects.apply(9,.055).recovered,.055,'Recovery0.055 means5.5% of maximum HP');
for(const scaling of [8,9])for(const [roll,expected] of [[.599999,0],[.6,-.02],[.899999,-.02],[.9,-.04]])
 near(effects.apply(9,-1,scaling,roll).recovered,expected,'Random-cost rule produces0/2/4% costs at the60/90% boundaries');
const source='umalator/compare.ts',bytes=fs.readFileSync(path.join(root,'third_party/umalator',source));
assert.throws(()=>applyReviewedPatches(source,Buffer.concat([bytes,Buffer.from('\n')]),'global'),/Unreviewed source hash/);checks++;
const base={id:0,name:'A',color:'#55dddd',hair:'#885544',strategy:0,speed:1000,stamina:1000,power:1000,guts:600,
  wisdom:1000,mood:0,distance_aptitude:'A',surface_aptitude:'A',strategy_aptitude:'A',outfit_id:'',star_count:3,unique_level:1,skills:['201012']};
for(const region of ['global','jp']) {
  const probes={};
  for(const patched of [false,true]) {
    const output=path.join(root,'builds',`mechanics_${region}_${patched}.js`);
    await buildBundle(path.join(here,'mechanics_probe.ts'),output,region,'Probe',{patches:patched});
    const context={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),context);probes[patched]=context.Probe;
  }
  const p=probes.true,u=probes.false;
  if(region==='global'){
    const h=p.openingHp(),dt=Math.fround(.0666);
    near(h.held.pos,0,'Gate delay holds position');
    near(h.held.speed,3,'Held gate speed is 3 m/s');
    near(h.held.hp,h.initial,'Held gate spends no HP');
    near(h.released.pos,h.released.speed*(2*dt-.09),'Release advances only the open fraction of the tick');
    near(h.released.loss,20*dt,'First moving tick pays the complete start-dash charge');
    h.costs.forEach((rate,i)=>near(rate,[20,12,32,8,20][i],'Dash charge selects the active state, independent of speed'));
    near(h.exhausted,0,'Ongoing travel leaves exhausted HP at zero');
    near(h.costAtZero,0,'A skill cost cannot take HP below zero');
    near(h.recoveredFraction,.055,'Healing after exhaustion restores the stated fraction of maximum HP');
  }
  const recovery=p.spurtRecoveryPlan();
  check(!recovery.first.spurt&&recovery.first.transition===-2,'Insufficient HP for even the baseline finish yields no spurt');
  check(!recovery.beforeRecovery&&recovery.afterRecovery,'The last 60m cannot trigger a rejected spurt until recovery funds it');
  check(u.spurtRecoveryPlan().beforeRecovery,'Unmodified solver released a rejected spurt at 60m remaining');
  for(const dt of [1/15,1/30,1/60]) {
    for(const [rolls,expected] of [[[.8,.1],6],[[.8,.8,.1],9],[[1,1,1,1],12]]) {
      const rushed=p.rushedTimeline(dt,rolls);
      check(!rushed.active&&rushed.end>=expected-1e-8&&rushed.end<=expected+dt+1e-8,'Rushed exit occurs on the first frame crossing the intended3s interval');
      for(let index=0;index<Math.min(3,expected/3);index++) {
        check(rushed.checks[index]>=(index+1)*3-1e-8&&rushed.checks[index]<=(index+1)*3+dt+1e-8,'Every3/6/9s recovery chance is visited once');
      }
    }
  }
  check(u.rushedTimeline(1/15,[.8,.1]).end>11,'Unmodified15Hz solver demonstrably misses6s recovery chance');
  const catalog=JSON.parse(fs.readFileSync(path.join(root,`data/catalog_${region}.json`),'utf8'));
  const sprint=catalog.courses.find(c=>c.track_name==='Chukyo'&&c.distance===1200&&c.surface==='Turf');
  const request={roster:[base,{...base,id:1,name:'B',skills:[]}],course:{...sprint,race_options:{position_keep:'off',rushed:false,dueling:false,lane_movement:false}},condition:'Good',seed:12345};
  for(const aptitude of ['A','G']) {
    request.roster[0]={...base,strategy_aptitude:aptitude};
    const other=p.lotteryProbe(request,0.5).filter(x=>x.id==='201012'&&x.perspective===2);
    check(other.length>0,`${region}: actual debuff reaches opponent-facing lottery`);
    check(other.every(x=>x.origin===1000&&x.accepted),`${region}: owner wisdom1000 gives91% chance regardless of A/G style aptitude`);
    if(aptitude==='G')check(u.lotteryProbe(request,0.5).some(x=>x.id==='201012'&&x.perspective===2&&x.origin===100&&!x.accepted),'Unmodified source reproduces erroneous G-aptitude20% threshold');
  }
  for(const mood of [-2,2]) {
    request.roster[0]={...base,wisdom:1400,mood,strategy_aptitude:'G'};
    const other=p.lotteryProbe(request,0.5).filter(x=>x.id==='201012'&&x.perspective===2);
    const expected=mood===2?1352:1248;
    check(other.length>0&&other.every(x=>x.origin===expected),'Opponent origin uses half-overcap base wisdom and owner mood exactly once');
  }
  // Published 2021 reverse-engineering examples, independently specified expected percentages.
  for(const [wisdom,probability] of [[100,.2],[300,.7],[600,.85],[900,.9],[1200,.925]]) {
    check(p.chance(wisdom,probability-1e-8),'Below established skill probability passes');
    check(!p.chance(wisdom,probability+1e-8),'Above established skill probability fails');
    check(p.chance(100,probability-1e-8,wisdom),'Opponent skill uses owner wisdom, not recipient wisdom');
  }
  const tokyo=catalog.courses.find(c=>c.track_name==='Tokyo'&&c.distance===2000&&c.surface==='Turf');
  for(const [strategy,expectedHp] of [['Nige',2760],['Senkou',2712],['Sasi',2800],['Oikomi',2796]]) {
    const result=p.stats({strategy},Number(tokyo.id));
    near(result.hp,expectedHp,'Initial HP from0.8 × style coefficient ×1000 stamina +2000 distance');
    near(result.earlyDrain,20,'Atbase speed, early Good-ground HP consumption20/s');
    near(result.lateDrain,80/3,'At600 guts, late HP consumption includes4/3 factor');
  }
  const mood=p.stats({mood:2,strategyAptitude:'G'},Number(tokyo.id));
  near(mood.base.wisdom,1040,'Very good mood contributes4% before aptitude');
  near(mood.adjusted.rawWisdom,1040,'Raw activation wisdom excludes style aptitude');
  near(mood.adjusted.wisdom,104,'Adjusted racing wisdom includes G-aptitude multiplier');
  for(const distance of [1200,2400]) {
    const course=catalog.courses.find(c=>c.distance===distance&&c.surface==='Turf');
    const result=p.duration(Number(course.id),'200332');
    near(result.modifier,.15,'Corner Adept1500 data units produce0.15m/s');
    near(result.duration,distance===1200?2.88:5.76,'Corner Adept24000 data units produce2.4s base duration scaled by coursekm');
  }
  if(region==='global') {
    const data=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator/umalator-global/skill_data.json'),'utf8'));
    for(const skill of catalog.skills.filter(s=>s.available)) {
      check(data[skill.id].wisdomCheck===0||data[skill.id].wisdomCheck===1,`Available Global${skill.id} has explicit lottery metadata`);
      check(p.skips(skill.id)===!data[skill.id].wisdomCheck,`Global${skill.id} honors actual activation flag`);
    }
    for(const id of ['201561','201562','210141'])check(!p.skips(id)&&u.skips(id),`${id} must not bypass wisdom merely for green effects`);
    check(p.skips('202141')&&!u.skips('202141'),'Guaranteed start skill must not gain an invented wisdom lottery');
    check(p.skips('201562',false),'User disabling skill lottery still works');
  }
  check(p.skips('asitame')===u.skips('asitame'),'Unreviewed synthetic mechanic fallback unchanged');
  check(patchIds(region).includes('opponent-base-wisdom-v1'),'Both regions record reviewed shared correction');
}
console.log(`PASS: ${checks} mechanics/data checks, including independent published-formula expectations and failing unmodified controls`);
