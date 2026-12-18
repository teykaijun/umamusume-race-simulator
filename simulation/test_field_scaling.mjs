import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
import {fieldDefinition} from './field_cooldowns.mjs';
const here=path.dirname(fileURLToPath(import.meta.url)),root=path.resolve(here,'..');
const output=path.join(root,'builds/field-scaling-probe.js');
await buildBundle(path.join(here,'field_scaling.ts'),output,'global','ScalingProbe');
const scope={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),scope);const api=scope.ScalingProbe;
let checks=0;const close=(actual,expected,message)=>{checks++;assert.ok(Math.abs(actual-expected)<1e-10,`${message}: ${actual} != ${expected}`);};
const base={id:0,speed:1000,stamina:900,power:800,guts:700,wisdom:600,mood:0,team_id:0,training_wins:0,fan_count:0,skills:[]};
const args={runner:{source:base},request:{roster:[base,{...base,id:1}]},solver:{hp:{hp:1999,maxHp:5000},usedSkills:new Set()},context:{distanceToLeader:0,lateCornerPasses:0,maxMidSideTime:0,currentSkillId:'210011'}};
close(api.teamBaseTotal(args.request.roster,base,'speed'),1000,'Unassigned rivals do not boost Unity');
close(api.fieldValueMultiplier(3,args),.8,'Solo Unity uses own stat, not maximum assumption');
base.team_id=1;args.request.roster[1].team_id=1;
close(api.teamBaseTotal(args.request.roster,base,'speed'),2000,'Explicit teammate contributes');
close(api.fieldValueMultiplier(3,args),1,'Matching team changes Unity tier');
args.request.roster.push({...base,id:2,team_id:2,speed:3000});
close(api.teamBaseTotal(args.request.roster,base,'speed'),2000,'Opposing team is excluded');
base.speed=1201;base.mood=2;
close(api.teamBaseTotal(args.request.roster,base,'speed'),2248,'Base stats use mood and overcap floor consistently');
base.speed=1000;base.mood=0;
for(const [wins,multiplier] of [[0,.8],[5,.8],[6,.9],[13,.9],[14,1],[17,1],[18,1.1],[24,1.1],[25,1.2],[999,1.2]]) {
  base.training_wins=wins;close(api.fieldValueMultiplier(10,args),multiplier,`Training wins ${wins}`);
}
for(const [fans,multiplier] of [[19999,.8],[20000,.9],[49999,.9],[50000,1],[99999,1],[100000,1.1],[159999,1.1],[160000,1.2]]) {
  base.fan_count=fans;close(api.fieldValueMultiplier(12,args),multiplier,`Fans ${fans}`);
}
for(const [passes,multiplier] of [[0,1],[1,1],[2,1.1],[3,1.2],[4,1.25],[12,1.25]]) {
  args.context.lateCornerPasses=passes;close(api.fieldValueMultiplier(11,args),multiplier,`Firelight ${passes} passes`);
}
// Actual activated tags, not selected skills, determine Rickey's extra effects.
const greens=['200011','200131','200151','200171','200191','200211'];
const data=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator/umalator-global/skill_data.json'),'utf8'));
const gm=fieldDefinition('210261',data['210261']);
const wisdom=gm.alternatives[0].effects[0];
// Original research: umamusumelabo.com/ikusei/grandmasters-firstguide
args.context.currentSkillId='210261';
for(const [count,expected] of [[1,.3535],[10,.385],[19,.4165],[20,.42],[25,.42]]) {
  base.skills=Array.from({length:count},(_,i)=>String(i+1));
  const result=api.applyFieldScaling([{modifier:wisdom.modifier/10000,valueScaling:wisdom.scaling,
    baseDuration:1.8,unflattened:gm.unflattened}],args);
  close(result[0].modifier,expected,`Wisdom of the Sun with ${count} learned skills`);
}
args.context.currentSkillId='210011';
assert.ok(greens.every(id=>data[id].tags.some(t=>t>=601&&t<=615)));
base.skills=[...greens,'200332'];
for(const [count,multiplier] of [[0,0],[2,0],[3,1],[4,1],[5,2],[6,3]]) {
  args.solver.usedSkills=new Set([...greens.slice(0,count),'200332']);
  close(api.fieldValueMultiplier(14,args),multiplier,`${count} actually activated greens`);
}
base.speed=1100;args.solver.horse={speed:2500};close(api.fieldValueMultiplier(13,args),1.2,'Displayed stat controls URA');
base.speed=1000;close(api.fieldValueMultiplier(13,args),1.1,'Temporary skill boosts do not change raw-stat tier');
for(const [gap,multiplier] of [[0,.8],[12.5,1],[25,1.2],[50,1.6],[100,1.6]]) {
  args.context.distanceToLeader=gap;close(api.fieldDurationMultiplier(2,args),multiplier,`Measured gap ${gap}`);
}
for(const [hp,multiplier] of [[1999,1],[2000,1.5],[2400,2],[2600,2.2],[2800,2.5],[3000,3],[3200,3.5],[3500,4]]) {
  args.solver.hp.hp=hp;close(api.fieldDurationMultiplier(3,args),multiplier,`Current HP ${hp}, not max HP`);
}
for(const [seconds,multiplier] of [[1.99,1],[2,2],[3.99,2],[4,3],[5.99,3],[6,4]]) {
  args.context.maxMidSideTime=seconds;close(api.fieldDurationMultiplier(5,args),multiplier,`Longest side block ${seconds}`);
}
base.team_id=0;base.speed=1000;
const effect={type:27,modifier:.42,baseDuration:1.8,valueScaling:3,durationScaling:1,target:1};
const scaled=api.applyFieldScaling([effect],args)[0];
close(scaled.modifier,.28,'Unity exported maximum .42 normalizes to .35 then actual .8');
close(effect.modifier,.42,'Scaling does not mutate source effects');
args.context.currentSkillId='777001';
close(api.applyFieldScaling([effect],args)[0].modifier,.336,'Only known exporter-patched IDs are normalized');
args.context.currentSkillId='210071';base.fan_count=160000;
close(api.applyFieldScaling([{...effect,valueScaling:12}],args)[0].modifier,.42,'Max-fan effect does not get double boosted');
const random=api.applyFieldScaling([{...effect,modifier:-1,valueScaling:8}],args)[0];
close(random.modifier,-1,'Random stamina cost retains seeded draw rather than expected value');
close(random.valueScaling,8,'Random rule reaches reference RNG');
close(api.applyFieldScaling([{...effect,valueScaling:1,durationScaling:4}],args)[0].durationScaling,4,'Pass extension remains live');
assert.throws(()=>api.fieldValueMultiplier(999,args));checks++;
assert.throws(()=>api.fieldDurationMultiplier(6,args));checks++;
console.log(`PASS: ${checks} field scaling boundary and activation checks`);
