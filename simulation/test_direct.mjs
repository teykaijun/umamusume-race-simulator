import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {buildBundle} from './build.mjs';
const here=path.dirname(fileURLToPath(import.meta.url));
const root=path.resolve(here,'..');
const fixture=JSON.parse(fs.readFileSync(path.join(root,'tests/upstream_reference_golden.json'),'utf8'));
const correctedFixture=JSON.parse(fs.readFileSync(path.join(root,'tests/reference_golden.json'),'utf8'));
const clean=x=>JSON.parse(JSON.stringify(x));
let checks=0;
for(const region of ['global','jp']){
 const output=path.join(root,'builds',`direct_reference_${region}.js`);
 await buildBundle(path.join(here,'reference_direct.ts'),output,region,'DirectReference',{patches:false});
 const context={console};vm.runInNewContext(fs.readFileSync(output,'utf8'),context);
 for(const item of fixture.cases.filter(c=>c.request.course.region===region&&!c.corrected)){
  const direct=context.DirectReference.run(item.request,1);
  const raw=direct.runData.minrun;
  const callbackTimes=context.DirectReference.activationTimes(item.request);
  for(const [actual,expected] of [[raw.t,item.once.trace.t],[raw.p,item.once.trace.p],[raw.v,item.once.trace.v],
    [raw.hp,item.once.trace.hp],[raw.currentLane,item.once.trace.lane],[direct.results[0],item.once.bashin]]){
    assert.deepEqual(clean(actual),expected,`${item.name}: direct upstream parity`);checks++;
  }
  for(let i=0;i<2;i++){
   assert.equal(raw.t[i].at(-1),item.once.results.find(r=>r.index===i).finish_time);checks++;
   const observed=item.once.trace.skills[i];let index=0;
   raw.sk[i].forEach((activations,id)=>activations.forEach(activation=>{
    assert.equal(observed[index].id,id);assert.equal(observed[index].position,activation[0]);
    const duration=activation[1]<0?0:activation[2];
    assert.ok(Math.abs(observed[index].end-observed[index].start-duration)<1e-9);checks+=3;
    const callback=callbackTimes[i].find(event=>event.id===id&&event.position===activation[0]);
    assert.ok(callback,`${item.name}: activation callback exists`);
    assert.equal(observed[index].start,callback.time,`${item.name}: exact upstream activation clock`);checks+=2;index++;
   }));
   assert.equal(index,observed.length);checks++;
  }
  if(item.batch){assert.deepEqual(clean(context.DirectReference.run(item.request,item.request.count).results),item.batch.summary.margins);checks++;}
 }
 for(const item of correctedFixture.cases.filter(c=>c.request.course.region===region&&c.corrected)){
  const direct=context.DirectReference.run(item.request,1);
  if(item.name.includes('-activation-')){
   const id=item.request.roster[0].skills[0];
   assert.notEqual(direct.runData.minrun.sk[0].has(id),item.once.trace.skills[0].some(s=>s.id===id),'Corrected activation fixture must reproduce a real difference from original solver');checks++;
  }
  if(item.name.includes('-rushed-')){
   assert.notDeepEqual(clean(direct.runData.minrun.p),item.once.trace.p,'Corrected Rushed fixture must reproduce a real trace difference from original solver');checks++;
  }
 }
}
console.log(`PASS: ${checks} independent unmodified-upstream checks; historical-fixture equivalence plus intentional correction controls`);
