// Generate catalogs and trusted data-update baselines from the pinned upstream.
// Usage: node tools/generate-catalog.mjs
import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {buildCatalog} from '../simulation/catalog_builder.mjs';
import {compatibilityGuards} from './upstream-compatibility.mjs';
import {applyJpBalance} from '../simulation/jp_balance.mjs';

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const source=path.join(root,'third_party/umalator');
const provenance=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator-provenance.json'),'utf8'));
const revision=provenance.commit;
const read=file=>JSON.parse(fs.readFileSync(path.join(source,file),'utf8').replace(/^\uFEFF/,''));
const activationSource=fs.readFileSync(path.join(source,'uma-skill-tools/ActivationConditions.ts'),'utf8');
const body=activationSource.slice(activationSource.indexOf('export const Conditions:'));
const knownConditions=new Set([...body.matchAll(/^\t([a-zA-Z_][\w]*):\s*([^\r\n]*)/gm)].map(match=>match[1]));
// Only these plain data tables may change without a new executable. Course geometry,
// condition implementations, solver code, licenses and remaining inputs stay pinned.
const mutableFiles=new Set(['umalator-global/skill_data.json','umalator-global/skillnames.json',
  'umalator-global/skill_meta.json','umalator-global/umas.json','umalator-global/not-in-game.json',
  'umalator-global/global-live-skills.json','uma-skill-tools/data/skill_data.json',
  'uma-skill-tools/data/skillnames.json','skill_meta.json','umas.json']);
const engineFiles=provenance.files.filter(file=>!mutableFiles.has(file.path)).map(file=>{
  const bytes=fs.readFileSync(path.join(source,file.path));
  const sha256=createHash('sha256').update(bytes).digest('hex');
  if(sha256!==file.sha256)throw new Error(`Vendor integrity changed: ${file.path}`);
  const gitBlob=createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex');
  if(file.git_blob_sha && gitBlob!==file.git_blob_sha)throw new Error(`Git blob changed: ${file.path}`);
  return {path:file.path,git_blob_sha:gitBlob};
});
for(const guard of compatibilityGuards(provenance))
  engineFiles.push({path:guard.path,git_blob_sha:guard.git_blob_sha});
fs.mkdirSync(path.join(root,'data'),{recursive:true});
for(const region of ['global','jp']) {
  const files=region==='global'?{
    skills:'umalator-global/skill_data.json',names:'umalator-global/skillnames.json',meta:'umalator-global/skill_meta.json',
    outfits:'umalator-global/umas.json',courses:'umalator-global/course_data.json',tracks:'umalator-global/tracknames.json'
  }:{skills:'uma-skill-tools/data/skill_data.json',names:'uma-skill-tools/data/skillnames.json',meta:'skill_meta.json',
    outfits:'umas.json',courses:'uma-skill-tools/data/course_data.json',tracks:'umalator-global/tracknames.json'};
  const data=Object.fromEntries(Object.entries(files).map(([key,file])=>[key,read(file)]));
  const unavailable=region==='global'?read('umalator-global/not-in-game.json'):{skills:[],outfits:[]};
  const sourceFiles=Object.entries(files).map(([key,file])=>({file,sha256:createHash('sha256').update(JSON.stringify(data[key])).digest('hex')}));
  if(region==='jp')applyJpBalance(data);
  const result=buildCatalog({region,revision,...data,unavailable,knownConditions,sourceFiles,
    globalLiveSource:region==='global'?read('umalator-global/global-live-skills.json').source:''});
  fs.writeFileSync(path.join(root,`data/catalog_${region}.json`),JSON.stringify(result));
  const baseline={schema_version:1,region,revision,engine_revision:revision,
    source_committed_at:provenance.upstream_committed_at||'',
    skills:data.skills,names:data.names,meta:data.meta,outfits:data.outfits,unavailable,engine_files:engineFiles};
  fs.writeFileSync(path.join(root,`data/skill-update-baseline_${region}.json`),JSON.stringify(baseline));
  console.log(`${region}: ${result.skills.length} skills (${result.metadata.available_skill_count} available, ${result.metadata.unsupported_skill_count} unsupported, ${result.metadata.sampled_skill_count} sampled), ${result.outfits.length} outfits, ${result.courses.length} courses; ${engineFiles.length} fixed engine inputs`);
}
