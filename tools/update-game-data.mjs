/** Stage an immutable upstream snapshot, review its diff, then explicitly apply it.
 * This is a maintainer build tool; the app never downloads or executes this code.
 * Usage: node tools/update-game-data.mjs [--ref master|<commit>]
 *        node tools/update-game-data.mjs --apply <staged-40-character-commit>
 * Applying rebuilds catalogs/bundles and runs Node + native reference checks.
 * Numerical fixtures and the reviewed local patch module are never rewritten.
 */
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {applyReviewedPatches, patchIds} from '../simulation/patches/global-fidelity.mjs';
import {compatibilityGuards,assertCompatibleEncoding} from './upstream-compatibility.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const repository = 'TheCing/uma-tools';
const repositoryUrl = `https://github.com/${repository}`;
const manifestRelative = 'third_party/umalator-provenance.json';
const vendorRelative = 'third_party/umalator';
const updateRoot = path.join(root, 'builds/data-updates');
const sha256 = bytes => createHash('sha256').update(bytes).digest('hex');
const json = file => JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
const writeJson = (file, value) => { fs.mkdirSync(path.dirname(file), {recursive:true}); fs.writeFileSync(file, JSON.stringify(value, null, 2)+'\n'); };
const same = (a,b) => JSON.stringify(a) === JSON.stringify(b);

export function safeRelative(value) {
  assert.equal(typeof value, 'string');
  assert.ok(value && !value.includes('\\') && !value.includes(':') && !value.startsWith('/') &&
    value.split('/').every(part => part && part !== '.' && part !== '..'), `Unsafe path: ${value}`);
  return value;
}
export function verifyBlob(bytes, entry) {
  assert.equal(bytes.length, entry.size, `${entry.path}: Git blob size`);
  const hash = createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex');
  assert.equal(hash, entry.sha, `${entry.path}: Git blob integrity`);
  if(entry.path==='docs/master.mdb')assert.equal(bytes.subarray(0,16).toString('ascii'),'SQLite format 3\0','Master compatibility input must be a SQLite database');
  else new TextDecoder('utf-8', {fatal:true}).decode(bytes);
  if (entry.path.endsWith('.json')) JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/, ''));
  return sha256(bytes);
}
function allowlist(manifest) {
  assert.equal(manifest.repository, repositoryUrl, 'Unexpected vendor repository');
  assert.match(manifest.commit, /^[0-9a-f]{40}$/);
  assert.ok(Array.isArray(manifest.files) && manifest.files.length > 0);
  const names = manifest.files.map(file => safeRelative(file.path));
  assert.equal(new Set(names).size, names.length, 'Duplicate vendor path');
  return names.sort();
}
function verifyFiles(directory, manifest) {
  for (const entry of manifest.files) {
    const bytes = fs.readFileSync(path.join(directory, safeRelative(entry.path)));
    assert.equal(bytes.length, entry.bytes, `${entry.path}: manifest size`);
    assert.equal(sha256(bytes), entry.sha256, `${entry.path}: manifest SHA-256`);
    if (entry.git_blob_sha) verifyBlob(bytes, {path:entry.path,size:entry.bytes,sha:entry.git_blob_sha});
  }
}
async function fetchBytes(url) {
  const response = await fetch(url, {headers:{'User-Agent':'UmaRaceStudio-game-data-updater','Accept':'application/vnd.github+json'}, signal:AbortSignal.timeout(30000), redirect:'error'});
  if (!response.ok) throw new Error(`HTTP ${response.status} fetching ${url}. Nothing has been applied.`);
  const bytes = Buffer.from(await response.arrayBuffer());
  assert.ok(bytes.length < 20 * 1024 * 1024, 'Unexpectedly large upstream response');
  return bytes;
}
const fetchJson = async url => JSON.parse((await fetchBytes(url)).toString('utf8'));
const objectDifference = (before, after) => ({
  added:Object.keys(after).filter(id => !(id in before)),
  removed:Object.keys(before).filter(id => !(id in after)),
  changed:Object.keys(after).filter(id => id in before && !same(before[id],after[id]))
});
export function summarizeGlobal(before, after) {
  const read = (directory, file) => json(path.join(directory, 'umalator-global', file));
  const oldSkills = read(before, 'skill_data.json'), skills = read(after, 'skill_data.json');
  const names = read(after, 'skillnames.json');
  const oldUnavailable = read(before, 'not-in-game.json'), unavailable = read(after, 'not-in-game.json');
  const outfits = data => Object.assign({}, ...Object.values(data).map(character => character.outfits));
  const oldOutfits = outfits(read(before, 'umas.json')), newOutfits = outfits(read(after, 'umas.json'));
  const available = (data, excluded) => Object.keys(data).filter(id => !excluded.includes(id));
  const oldLive = available(oldSkills, oldUnavailable.skills), newLive = available(skills, unavailable.skills);
  const oldLiveOutfits = available(oldOutfits, oldUnavailable.outfits), newLiveOutfits = available(newOutfits, unavailable.outfits);
  const label = ids => ids.map(id => ({id,name:names[id]?.filter(Boolean).at(-1) || id}));
  const difference = objectDifference(oldSkills, skills);
  return {skills:{added:label(difference.added),removed:difference.removed,changed_definitions:label(difference.changed),
    newly_available:label(newLive.filter(id=>!oldLive.includes(id))),no_longer_available:oldLive.filter(id=>!newLive.includes(id)),
    total:Object.keys(skills).length,available:newLive.length},
    outfits:{...objectDifference(oldOutfits,newOutfits),newly_available:newLiveOutfits.filter(id=>!oldLiveOutfits.includes(id)),
      no_longer_available:oldLiveOutfits.filter(id=>!newLiveOutfits.includes(id)),total:Object.keys(newOutfits).length,available:newLiveOutfits.length},
    supplemental_live_source:read(after,'global-live-skills.json').source};
}
async function stage(ref) {
  const installed = json(path.join(root, manifestRelative));
  const names = allowlist(installed);
  verifyFiles(path.join(root,vendorRelative), installed);
  const commit = await fetchJson(`https://api.github.com/repos/${repository}/commits/${encodeURIComponent(ref)}`);
  assert.match(commit.sha, /^[0-9a-f]{40}$/);
  if (/^[0-9a-f]{40}$/.test(ref)) assert.equal(commit.sha,ref);
  const tree = await fetchJson(`https://api.github.com/repos/${repository}/git/trees/${commit.commit.tree.sha}?recursive=1`);
  assert.equal(tree.sha,commit.commit.tree.sha);
  assert.equal(tree.truncated,false,'GitHub returned an incomplete tree');
  const treeFiles = new Map(tree.tree.filter(entry=>entry.type==='blob' && ['100644','100755'].includes(entry.mode)).map(entry=>[entry.path,entry]));
  const directory = path.join(updateRoot,commit.sha);
  const files = [];
  // Only the existing reviewed allowlist is fetched. New upstream files require an explicit code review.
  for (const file of names) {
    const entry = treeFiles.get(file);
    assert.ok(entry,`${file}: allowlisted file is missing or is no longer a regular file`);
    const bytes = await fetchBytes(`https://raw.githubusercontent.com/${repository}/${commit.sha}/${file}`);
    const hash = verifyBlob(bytes,entry);
    const output = path.join(directory,'vendor',file);
    fs.mkdirSync(path.dirname(output),{recursive:true}); fs.writeFileSync(output,bytes);
    files.push({path:file,sha256:hash,bytes:bytes.length,git_blob_sha:entry.sha});
  }
  const guards=[];
  for(const guard of compatibilityGuards(installed)) {
    const entry=treeFiles.get(guard.path);
    assert.ok(entry,`${guard.path}: compatibility input is missing or no longer a regular file`);
    const bytes=await fetchBytes(`https://raw.githubusercontent.com/${repository}/${commit.sha}/${guard.path}`);
    const hash=verifyBlob(bytes,entry),output=path.join(directory,'compatibility-guards',guard.path);
    fs.mkdirSync(path.dirname(output),{recursive:true});fs.writeFileSync(output,bytes);
    guards.push({path:guard.path,git_blob_sha:entry.sha,sha256:hash,bytes:bytes.length});
  }
  const candidate = {repository:repositoryUrl,commit:commit.sha,upstream_git_tree:tree.sha,
    upstream_committed_at:commit.commit.committer.date,license:installed.license,
    modifications:installed.modifications,compatibility_guards:guards,files};
  const changed = files.filter(file=>installed.files.find(old=>old.path===file.path).sha256!==file.sha256).map(file=>file.path);
  const report = {schema:1,checked_at:new Date().toISOString(),repository:repositoryUrl,requested_ref:ref,
    installed_commit:installed.commit,candidate_commit:commit.sha,candidate_committed_at:commit.commit.committer.date,
    commit_subject:commit.commit.message.split('\n')[0],changed_files:changed,
    changed_solver_files:changed.filter(file=>file.endsWith('.ts')),
    changed_encoding_files:guards.filter(g=>installed.compatibility_guards.find(old=>old.path===g.path).git_blob_sha!==g.git_blob_sha).map(g=>g.path),
    global:summarizeGlobal(path.join(root,vendorRelative),path.join(directory,'vendor')),
    patches:{global:patchIds('global'),jp:patchIds('jp')},
    note:'Latest upstream does not prove freshness against the live official game. No installed files were changed; review the diff before --apply.'};
  writeJson(path.join(directory,'provenance.json'),candidate);
  writeJson(path.join(directory,'review.json'),report);
  writeJson(path.join(updateRoot,'latest-check.json'),report);
  console.log(JSON.stringify(report,null,2));
  console.log(`Staged immutable files: ${directory}`);
}
function run(file,args=[],options={}) {
  console.log(`Running ${file} ${args.join(' ')}`);
  const result = spawnSync(file,args,{cwd:root,stdio:'inherit',timeout:300000,...options});
  if (result.error) throw result.error;
  assert.equal(result.status,0,`Validation failed: ${file} ${args.join(' ')}`);
}
function runNativeReference() {
  const executable=process.env.GODOT_PATH || path.join(root,'.tools/godot/Godot_v4.5.2-stable_win64_console.exe');
  assert.ok(fs.existsSync(executable),'Configure the local official Godot runtime or set GODOT_PATH before applying');
  const logs=path.join(root,'builds/test-reports'), userData=path.join(root,'.tools/test-user-data');
  fs.mkdirSync(logs,{recursive:true});fs.mkdirSync(userData,{recursive:true});
  const env={...process.env,APPDATA:userData};
  for(const [name,arguments_] of [['import',['--editor','--import']],['reference',['--script','res://tests/test_reference.gd']]]) {
    const log=path.join(logs,`update-${name}.log`);
    run(executable,['--headless','--path',root,...arguments_,'--log-file',log],{env});
    const text=fs.readFileSync(log,'utf8');
    const errors=text.split(/\r?\n/).filter(line=>/^\s*(SCRIPT ERROR:|ERROR:|FAIL:)/.test(line)&&!line.includes('Failed to read the root certificate store'));
    assert.deepEqual(errors,[],`Native ${name} check reported errors`);
    if(name==='reference')assert.match(text,/^PASS:/m,'Native reference suite did not report success');
  }
}
function apply(commit) {
  assert.match(commit,/^[0-9a-f]{40}$/,'--apply requires the exact reviewed 40-character commit');
  const directory=path.join(updateRoot,commit);
  const candidate=json(path.join(directory,'provenance.json')), review=json(path.join(directory,'review.json'));
  const current=json(path.join(root,manifestRelative));
  assert.equal(candidate.commit,commit); assert.equal(review.candidate_commit,commit);
  assert.equal(review.installed_commit,current.commit,'Installed snapshot changed since staging; stage again');
  assert.deepEqual(allowlist(candidate),allowlist(current),'An update cannot expand the reviewed allowlist');
  assertCompatibleEncoding(current,candidate);
  for(const guard of compatibilityGuards(candidate)) {
    const bytes=fs.readFileSync(path.join(directory,'compatibility-guards',guard.path));
    verifyBlob(bytes,{path:guard.path,size:guard.bytes,sha:guard.git_blob_sha});
    assert.equal(sha256(bytes),guard.sha256,'Compatibility guard SHA-256');
  }
  verifyFiles(path.join(root,vendorRelative),current);
  verifyFiles(path.join(directory,'vendor'),candidate);
  // These checks fail closed if upstream rewrites a locally corrected solver file.
  for (const file of candidate.files) for (const region of ['global','jp'])
    applyReviewedPatches(file.path,fs.readFileSync(path.join(directory,'vendor',file.path)),region);
  const tracked=[...current.files.map(file=>`${vendorRelative}/${file.path}`),manifestRelative,
    'data/catalog_global.json','data/catalog_jp.json','data/skill-update-baseline_global.json','data/skill-update-baseline_jp.json',
    'simulation/umalator_global.js','simulation/umalator_jp.js','simulation/build-manifest.json'];
  const backup=new Map(tracked.map(file=>[file,fs.existsSync(path.join(root,file))?fs.readFileSync(path.join(root,file)):null]));
  const backupDirectory=path.join(directory,`backup-${Date.now()}`);
  for (const [file,bytes] of backup) if (bytes) {
    const destination=path.join(backupDirectory,file); fs.mkdirSync(path.dirname(destination),{recursive:true}); fs.writeFileSync(destination,bytes);
  }
  try {
    for (const file of candidate.files) fs.copyFileSync(path.join(directory,'vendor',file.path),path.join(root,vendorRelative,file.path));
    writeJson(path.join(root,manifestRelative),candidate);
    run(process.execPath,['simulation/verify_vendor.mjs']);
    run(process.execPath,['tools/generate-catalog.mjs']);
    run(process.execPath,['simulation/build.mjs']);
    for (const test of ['test_bridge.mjs','test_direct.mjs','test_mechanics.mjs']) run(process.execPath,[`simulation/${test}`]);
    // Preserve reviewed fixtures. A changed numerical result must be investigated, not silently blessed.
    runNativeReference();
    writeJson(path.join(directory,'applied.json'),{schema:1,applied_at:new Date().toISOString(),commit,previous_commit:current.commit,
      patches:review.patches,backup_directory:backupDirectory,validation:'vendor, catalog generation, bundles, Node and native reference suites passed; fixtures preserved'});
    console.log(`Applied and validated ${commit}. Rebuild desktop and Android releases before distributing this snapshot.`);
  } catch(error) {
    for (const [file,bytes] of backup) { const full=path.join(root,file); if(bytes===null) {if(fs.existsSync(full))fs.unlinkSync(full);} else fs.writeFileSync(full,bytes); }
    throw new Error(`Update failed; installed vendor/catalog/bundle files restored. Backup: ${backupDirectory}\n${error.message}`,{cause:error});
  }
}
export async function main(args) {
  if (args.includes('--help')) { console.log('Stage: node tools/update-game-data.mjs [--ref master|<commit>]\nReview builds/data-updates/<commit>/review.json and vendor files.\nApply: node tools/update-game-data.mjs --apply <exact-commit>\nRequires Node 18+, installed simulation dependencies and configured Godot/native runtime (or GODOT_PATH). Never edits numerical fixtures.'); return; }
  assert.ok(args.length===0 || args.length===2 && ['--ref','--apply'].includes(args[0]),'Use --help for supported arguments');
  const lock=path.join(root,'.tools/game-data-update.lock'); fs.mkdirSync(path.dirname(lock),{recursive:true});
  const handle=fs.openSync(lock,'wx');
  try { fs.writeFileSync(handle,`${process.pid}\n`); if(args[0]==='--apply')apply(args[1]); else await stage(args[1]||'master'); }
  finally { fs.closeSync(handle); fs.unlinkSync(lock); }
}
if (process.argv[1] && path.resolve(process.argv[1])===fileURLToPath(import.meta.url))
  main(process.argv.slice(2)).catch(error=>{console.error(error.message);process.exitCode=1;});
