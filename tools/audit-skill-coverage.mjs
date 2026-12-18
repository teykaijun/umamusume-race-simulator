// Read-only census of the bundled Global skill data and current support rules.
// node tools/audit-skill-coverage.mjs --output builds/skill-coverage/current.json
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {inspectSkillDefinition} from '../simulation/skill_semantics.mjs';
import {inspectFieldSkillDefinition} from '../simulation/field_support.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const inputs=['third_party/umalator/umalator-global/skill_data.json',
  'third_party/umalator/umalator-global/skillnames.json','third_party/umalator/umalator-global/not-in-game.json',
  'third_party/umalator/uma-skill-tools/ActivationConditions.ts','simulation/skill_semantics.mjs',
  'simulation/field_support.mjs','data/catalog_global.json'];
const bytes=inputs.map(file=>fs.readFileSync(path.join(root,file)));
const [skills,names,unavailable]=bytes.slice(0,3).map(b=>JSON.parse(b.toString()));
const activation=bytes[3].toString().split('export const Conditions:')[1];
const known=new Set([...activation.matchAll(/^\t([a-zA-Z_][\w]*):\s*([^\r\n]*)/gm)].map(m=>m[1]));
const unavailableIds=new Set(unavailable.skills),groups={},effects={},targets={},scaling={};
const add=(map,key,id)=>{(map[key]??=[]).push(id);};
const rows=Object.entries(skills).filter(([id])=>!unavailableIds.has(id)).map(([id,skill])=>{
  const generic=inspectSkillDefinition(skill,known,{requireWisdomFlag:true});
  const field=inspectFieldSkillDefinition(skill);
  const errors=[...new Set([...generic.errors,...field.errors])];
  for(const error of errors)add(groups,error,id);
  for(const type of new Set(skill.alternatives.flatMap(a=>a.effects.map(e=>e.type))))add(effects,type,id);
  for(const target of new Set(skill.alternatives.flatMap(a=>a.effects.map(e=>e.target))))add(targets,target,id);
  for(const rule of new Set(skill.alternatives.flatMap(a=>a.effects.map(e=>e.scaling??0))))add(scaling,rule,id);
  return {id,name:names[id]?.filter(Boolean).at(-1)||id,comparison_supported:!generic.errors.length,
    field_supported:!errors.length,errors};
}).sort((a,b)=>Number(a.id)-Number(b.id));
const catalog=JSON.parse(bytes[6].toString());
const report={schema:1,generated_at:new Date().toISOString(),source_revision:catalog.metadata.revision,
  inputs:inputs.map((file,i)=>({path:file,sha256:createHash('sha256').update(bytes[i]).digest('hex')})),
  counts:{available:rows.length,comparison_supported:rows.filter(r=>r.comparison_supported).length,
    field_supported:rows.filter(r=>r.field_supported).length,field_blocked:rows.filter(r=>!r.field_supported).length},
  bundled_catalog_counts:{available:catalog.skills.filter(s=>s.available).length,
    field_supported:catalog.skills.filter(s=>s.available&&s.field_supported).length},
  reasons:Object.entries(groups).map(([reason,ids])=>({reason,count:ids.length,ids})).sort((a,b)=>b.count-a.count),
  effects,targets,scaling,skills:rows};
const idx=process.argv.indexOf('--output');
if(idx>=0){if(!process.argv[idx+1])throw new Error('--output needs a path');const output=path.resolve(root,process.argv[idx+1]);
  if(!output.startsWith(root+path.sep))throw new Error('Report must stay inside the workspace');
  fs.mkdirSync(path.dirname(output),{recursive:true});fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');}
console.log(JSON.stringify({counts:report.counts,reasons:report.reasons.map(({reason,count})=>({reason,count}))},null,2));
