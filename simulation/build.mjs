import {build} from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {applyReviewedPatches,patchIds} from './patches/global-fidelity.mjs';
import {reviewedCourses} from './course_corrections.mjs';
import {applyJpBalance} from './jp_balance.mjs';
const here = path.dirname(fileURLToPath(import.meta.url));
const vendor = path.resolve(here, '../third_party/umalator');
export async function buildBundle(entry, output, region, globalName='UmalatorBridge', options={}) {
  const global = region === 'global';
  if(options.testOnlyCooldownDefinitions) {
    const builds=path.resolve(here,'../builds')+path.sep;
    if(!path.resolve(output).startsWith(builds)||!global)throw new Error('Synthetic cooldown fixtures are restricted to Global test bundles under builds/.');
    for(const id of Object.keys(options.testOnlyCooldownDefinitions))if(!/^77\d{4}$/.test(id))throw new Error('Synthetic cooldown fixture IDs must use the reserved 77xxxx test range.');
  }
  await build({entryPoints:[entry], outfile:output,
    bundle:true, format:'iife', globalName, platform:'neutral', target:'es2020',
    minify:true, legalComments:'eof', mainFields:['module','main'], nodePaths:[path.join(here,'node_modules')],
    define:{CC_GLOBAL:String(global),CC_DEBUG:'false',BRIDGE_REGION:JSON.stringify(region),
      BRIDGE_PATCHES:JSON.stringify(options.patches===false?[]:patchIds(region))},
    plugins:[{name:'upstream-data',setup(b){
      if(!global&&options.patches!==false)b.onLoad({filter:/(skill_data|skill_meta|skillnames|umas)\.json$/},args=>{
        const table={
          'uma-skill-tools/data/skill_data.json':'skills',
          'uma-skill-tools/data/skillnames.json':'names',
          'skill_meta.json':'meta','umas.json':'outfits'
        }[path.relative(vendor,args.path).replaceAll('\\','/')];
        if(!table)return;
        const data=applyJpBalance({[table]:JSON.parse(fs.readFileSync(args.path,'utf8'))});
        return {contents:JSON.stringify(data[table]),loader:'json'};
      });
      // Test-only synthetic effect controls carry their own exact timing metadata.
      // Production build invocation never supplies this option; native runtime
      // and downloaded packs have no way to add or replace these timing rules.
      if(options.testOnlyCooldownDefinitions)b.onLoad({filter:/field_cooldown_data\.json$/},args=>{
        const data=JSON.parse(fs.readFileSync(args.path,'utf8'));
        for(const [id,definition] of Object.entries(options.testOnlyCooldownDefinitions))
          data.skills[id]={definition,base_cooldowns:definition.alternatives.map(()=>500)};
        return {contents:JSON.stringify(data),loader:'json'};
      });
      if(options.patches!==false)b.onLoad({filter:/course_data\.json$/},args=>{
        if(!args.path.startsWith(vendor+path.sep))return;
        return {contents:JSON.stringify(reviewedCourses(JSON.parse(fs.readFileSync(args.path,'utf8')))),loader:'json'};
      });
      if(options.patches!==false) b.onLoad({filter:/(compare|RaceSolver|RaceSolverBuilder|HpPolicy|ConditionParser)\.ts$/},args=>{
        const relative=path.relative(vendor,args.path).replaceAll('\\','/');
        const contents=applyReviewedPatches(relative,fs.readFileSync(args.path),region);
        if(contents!==undefined) return {contents,loader:'ts',resolveDir:path.dirname(args.path)};
      });
      b.onResolve({filter:/^node:assert$/},()=>({path:path.join(here,'assert.ts')}));
      b.onResolve({filter:/\.(json)$/},args=>{
        const resolved=path.resolve(args.resolveDir,args.path);
        if (global && resolved.startsWith(path.join(vendor,'uma-skill-tools','data')+path.sep))
          return {path:path.join(vendor,'umalator-global',path.basename(resolved))};
        if (global && resolved===path.join(vendor,'skill_meta.json'))
          return {path:path.join(vendor,'umalator-global','skill_meta.json')};
        if (global && resolved===path.join(vendor,'umas.json'))
          return {path:path.join(vendor,'umalator-global','umas.json')};
      });
    }}]});
}
if(path.resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  for(const region of ['global','jp']) {
    const output=path.join(here,`umalator_${region}.js`);
    await buildBundle(path.join(here,'bridge.ts'),output,region);
    console.log(`Built ${region}: ${fs.statSync(output).size} bytes`);
  }
  const root=path.resolve(here,'..');
  const sourceFiles=fs.readdirSync(here).filter(name=>/\.(ts|mjs)$/.test(name)&&! /^(test|reference|mechanics_probe)/.test(name)).map(name=>'simulation/'+name);
  const patches=fs.readdirSync(path.join(here,'patches')).filter(name=>name.endsWith('.mjs')).map(name=>'simulation/patches/'+name);
  const provenance=JSON.parse(fs.readFileSync(path.join(root,'third_party/umalator-provenance.json'),'utf8'));
  const record=file=>({path:file,sha256:createHash('sha256').update(fs.readFileSync(path.join(root,file))).digest('hex')});
  const inputs=[...sourceFiles,...patches,'data/starting-stalls.json','simulation/course_traffic_data.json','simulation/field_cooldown_data.json','simulation/field_jp_data.json','simulation/jp_balance_data.json','simulation/jp_december_data.json','simulation/skill_evolutions.json','simulation/package-lock.json','third_party/umalator-provenance.json',
    ...provenance.files.map(file=>'third_party/umalator/'+file.path)].sort().map(record);
  fs.writeFileSync(path.join(here,'build-manifest.json'),JSON.stringify({schema:1,inputs,
    outputs:['simulation/umalator_global.js','simulation/umalator_jp.js'].map(record),
    patches:{global:patchIds('global'),jp:patchIds('jp')}},null,2)+'\n');
  console.log('Recorded input/output hashes in build-manifest.json');
}
