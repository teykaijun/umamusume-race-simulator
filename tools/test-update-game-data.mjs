import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {safeRelative,verifyBlob,summarizeGlobal} from './update-game-data.mjs';
import {compatibilityGuards,assertCompatibleEncoding,masterSnapshotPath} from './upstream-compatibility.mjs';
let checks=0;
const check=(fn)=>{fn();checks++;};
for(const value of ['../outside','/absolute','C:/absolute','a\\b','a/../b','a//b',''])
  check(()=>assert.throws(()=>safeRelative(value)));
check(()=>assert.equal(safeRelative('umalator-global/skill_data.json'),'umalator-global/skill_data.json'));
const bytes=Buffer.from('{"skills":[]}\n');
const entry={path:'sample.json',size:bytes.length,sha:createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex')};
check(()=>assert.equal(verifyBlob(bytes,entry),createHash('sha256').update(bytes).digest('hex')));
check(()=>assert.throws(()=>verifyBlob(Buffer.from('{"skills":[1]}'),entry)));
check(()=>assert.throws(()=>verifyBlob(bytes,{...entry,sha:'0'.repeat(40)})));
const manifest=JSON.parse(fs.readFileSync(new URL('../third_party/umalator-provenance.json',import.meta.url),'utf8'));
check(()=>assert.equal(compatibilityGuards(manifest)[0].path,'uma-skill-tools/tools/make_skill_data.pl'));
check(()=>assert.doesNotThrow(()=>assertCompatibleEncoding(manifest,structuredClone(manifest))));
check(()=>assert.throws(()=>compatibilityGuards({...manifest,compatibility_guards:[]})));
check(()=>assert.throws(()=>compatibilityGuards({...manifest,compatibility_guards:undefined})));
const changedEncoding=structuredClone(manifest);changedEncoding.compatibility_guards[0].git_blob_sha='0'.repeat(40);
check(()=>assert.throws(()=>assertCompatibleEncoding(manifest,changedEncoding)));
const masterGuard=compatibilityGuards(manifest).find(g=>g.path===masterSnapshotPath);
check(()=>assert.match(masterGuard.git_blob_sha,/^[0-9a-f]{40}$/));
const changedCooldown=structuredClone(manifest);changedCooldown.compatibility_guards.find(g=>g.path===masterSnapshotPath).git_blob_sha='0'.repeat(40);
check(()=>assert.throws(()=>assertCompatibleEncoding(manifest,changedCooldown),/master cooldown/));
const sqliteFixture=Buffer.concat([Buffer.from('SQLite format 3\0'),Buffer.from([255,254,253,252])]);
const sqliteEntry={path:'docs/master.mdb',size:sqliteFixture.length,sha:createHash('sha1').update(`blob ${sqliteFixture.length}\0`).update(sqliteFixture).digest('hex')};
check(()=>assert.equal(verifyBlob(sqliteFixture,sqliteEntry),createHash('sha256').update(sqliteFixture).digest('hex')));
check(()=>assert.throws(()=>verifyBlob(sqliteFixture,{...sqliteEntry,path:'unexpected.binary'})));
const directory=fs.mkdtempSync(path.join(os.tmpdir(),'uma-data-update-test-'));
try {
  for(const side of ['old','new']) {
    const folder=path.join(directory,side,'umalator-global');fs.mkdirSync(folder,{recursive:true});
    const data={'skill_data.json':{'1':{rarity:1}},'skillnames.json':{'1':['','One'],'2':['','Two']},
      'not-in-game.json':{skills:side==='old'?['1']:[],outfits:[]},'umas.json':{'10':{outfits:{'1001':'Original'}}},
      'global-live-skills.json':{source:'fixture'}};
    if(side==='new'){data['skill_data.json']['2']={rarity:2};data['umas.json']['10'].outfits['1002']='New';}
    for(const [name,value] of Object.entries(data))fs.writeFileSync(path.join(folder,name),JSON.stringify(value));
  }
  const report=summarizeGlobal(path.join(directory,'old'),path.join(directory,'new'));
  check(()=>assert.deepEqual(report.skills.added,[{id:'2',name:'Two'}]));
  check(()=>assert.deepEqual(report.skills.newly_available.map(skill=>skill.id),['1','2']));
  check(()=>assert.deepEqual(report.outfits.newly_available,['1002']));
  check(()=>assert.equal(report.skills.available,2));
} finally {
  // This directory was exclusively created by this test under the OS temporary directory.
  assert.equal(path.dirname(path.resolve(directory)),path.resolve(os.tmpdir()));
  assert.ok(path.basename(directory).startsWith('uma-data-update-test-'));
  fs.rmSync(directory,{recursive:true});
}
console.log(`PASS: ${checks} updater integrity/path/delta checks`);
