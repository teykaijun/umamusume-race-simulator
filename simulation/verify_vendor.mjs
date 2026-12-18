import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {compatibilityGuards} from '../tools/upstream-compatibility.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const vendor=path.join(root,'third_party','umalator');
const manifestPath=path.join(root,'third_party','umalator-provenance.json');
const recorded=JSON.parse(fs.readFileSync(manifestPath,'utf8'));
const commit=recorded.commit;
assert.match(commit,/^[0-9a-f]{40}$/,'Provenance must pin an immutable Git commit');
assert.equal(recorded.repository,'https://github.com/TheCing/uma-tools');
const checkedPath=relative=>{
 assert.ok(typeof relative==='string' && relative && !/[\\:]/.test(relative) && !relative.startsWith('/') &&
  relative.split('/').every(part=>part && part!=='.' && part!=='..'),'Unsafe provenance path');
 return path.join(vendor,relative);
};
assert.equal(new Set(recorded.files.map(file=>file.path)).size,recorded.files.length,'Duplicate provenance path');
const hash=file=>crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
if(process.argv.includes('--record')){
 const reference=path.join(root,'.tools','reference-uma-tools');
 const git=args=>execFileSync('git',['-c',`safe.directory=${reference.replaceAll('\\','/')}`,'-C',reference,...args],{encoding:'utf8'}).trim();
 const gitBytes=args=>execFileSync('git',['-c',`safe.directory=${reference.replaceAll('\\','/')}`,'-C',reference,...args],{maxBuffer:20*1024*1024});
 assert.equal(git(['rev-parse','HEAD']),commit,'Refuse to record a different upstream revision');
 const files=recorded.files.map(entry=>entry.path).sort().map(relative=>{
  const file=checkedPath(relative);
  const raw=gitBytes(['show',`${commit}:${relative}`]);
  assert.equal(hash(file),crypto.createHash('sha256').update(raw).digest('hex'),`${relative}: source must match raw Git bytes`);
  return {path:relative,sha256:hash(file),bytes:fs.statSync(file).size,git_blob_sha:git(['rev-parse',`${commit}:${relative}`])};
 });
 fs.writeFileSync(manifestPath,JSON.stringify({repository:'https://github.com/TheCing/uma-tools',commit,
  upstream_git_tree:git(['rev-parse','HEAD^{tree}']),upstream_committed_at:new Date(git(['show','-s','--format=%cI',commit])).toISOString().replace('.000Z','Z'),
  license:'GPL-3.0-or-later',modifications:'None to vendored files; native adapters are in simulation/.',
  compatibility_guards:compatibilityGuards(recorded).map(guard=>{
   const bytes=gitBytes(['show',`${commit}:${guard.path}`]);
   assert.equal(crypto.createHash('sha256').update(bytes).digest('hex'),guard.sha256,'Review data-encoding changes before recording a new guard');
   assert.equal(git(['rev-parse',`${commit}:${guard.path}`]),guard.git_blob_sha,'Compatibility guard must match the pinned Git object');
   return guard;
  }),files},null,2)+'\n');
}
const manifest=JSON.parse(fs.readFileSync(manifestPath,'utf8'));
assert.equal(manifest.commit,commit);
compatibilityGuards(manifest);
for(const file of manifest.files){
 const full=checkedPath(file.path);
 assert.equal(fs.statSync(full).size,file.bytes,`${file.path}: provenance size`);
 assert.equal(hash(full),file.sha256,`${file.path}: provenance hash`);
 if(file.git_blob_sha){
  const bytes=fs.readFileSync(full);
  assert.equal(crypto.createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex'),file.git_blob_sha,`${file.path}: Git blob hash`);
 }
}
console.log(`PASS: ${manifest.files.length} byte-identical pinned upstream source/data/license files`);
