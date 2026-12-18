/** Bounded JSON data only. Never accepts scripts, courses, formulas or patch definitions. */
import {applyJpBalance} from './jp_balance.mjs';
const ID=/^\d{1,12}$/,SHA=/^[a-f0-9]{40}$/;
const EXPRESSION=/^(?:[a-z][a-z0-9_]*(?:==|!=|>=|<=|>|<)-?\d+(?:[&@][a-z][a-z0-9_]*(?:==|!=|>=|<=|>|<)-?\d+)*)?$/;
function fail(message){throw new Error(`Invalid skill data pack: ${message}`);}
function object(value,keys,label){
  if(!value||typeof value!=='object'||Array.isArray(value))fail(`${label} must be an object.`);
  for(const key of Object.keys(value))if(!keys.includes(key))fail(`Unknown ${label} field ${key}.`);
}
function text(value,max,label){if(typeof value!=='string'||value.length>max||/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(value))fail(`${label} must be bounded text.`);}
function integer(value,min,max,label){if(!Number.isInteger(value)||value<min||value>max)fail(`${label} is outside ${min}–${max}.`);}
function list(value,max,label,min=0){if(!Array.isArray(value)||value.length<min||value.length>max)fail(`${label} must contain ${min}–${max} entries.`);}
function identifiers(value,max,label){list(value,max,label);const seen=new Set();for(const id of value){if(typeof id!=='string'||!ID.test(id)||seen.has(id))fail(`${label} contains an invalid or duplicate ID.`);seen.add(id);}}
function records(value,max,label,min=1){
  if(!value||typeof value!=='object'||Array.isArray(value))fail(`${label} must be a record map.`);
  const entries=Object.entries(value);if(entries.length<min||entries.length>max)fail(`${label} has an invalid record count.`);
  for(const [id] of entries)if(!ID.test(id))fail(`${label} contains a nonnumeric ID.`);
  return entries;
}
function aliases(value,label){list(value,8,label,1);for(const name of value)text(name,512,label);}
function expression(value,label,allowEmpty){text(value,4096,label);if(!EXPRESSION.test(value)||(!allowEmpty&&!value))fail(`${label} uses unsupported expression syntax.`);}

export function validateDataPack(pack,region,engineRevision){
  object(pack,['schema_version','region','source_revision','engine_revision','skills','names','meta','outfits','unavailable'],'pack');
  if(pack.schema_version!==1)fail('Unsupported schema version.');
  if(pack.region!==region)fail('Regional profile mismatch.');
  if(typeof pack.source_revision!=='string'||!SHA.test(pack.source_revision))fail('Source revision must be a full Git commit ID.');
  if(pack.engine_revision!==engineRevision)fail('The data pack requires a different engine revision.');
  const skills=records(pack.skills,10000,'skills'),names=records(pack.names,20000,'names'),meta=records(pack.meta,20000,'meta');
  for(const [id,skill] of skills){
    object(skill,['alternatives','rarity','tags','wisdomCheck'],`skill ${id}`);
    integer(skill.rarity,1,6,`skill ${id} rarity`);list(skill.alternatives,8,`skill ${id} alternatives`,1);
    if(skill.wisdomCheck!==undefined)integer(skill.wisdomCheck,0,1,`skill ${id} wisdom flag`);
    if(skill.tags!==undefined){list(skill.tags,64,`skill ${id} tags`);for(const tag of skill.tags)integer(tag,0,1000000,'tag');}
    for(const alternative of skill.alternatives){
      object(alternative,['baseDuration','condition','precondition','durationScaling','effects'],`skill ${id} alternative`);
      integer(alternative.baseDuration,-1,100000000,'base duration');
      expression(alternative.condition,'condition',false);
      if(alternative.precondition!==undefined)expression(alternative.precondition,'precondition',true);
      if(alternative.durationScaling!==undefined)integer(alternative.durationScaling,0,1000,'duration scaling');
      list(alternative.effects,12,'effects',1);
      for(const effect of alternative.effects){
        object(effect,['type','target','modifier','scaling'],'effect');
        integer(effect.type,0,10000,'effect type');integer(effect.target,1,1000,'effect target');
        integer(effect.modifier,-100000000,100000000,'effect modifier');
        if(effect.scaling!==undefined)integer(effect.scaling,0,1000,'effect scaling');
      }
    }
    if(!Object.prototype.hasOwnProperty.call(pack.names,id)||!Object.prototype.hasOwnProperty.call(pack.meta,id))fail(`Skill ${id} lacks its name or family metadata.`);
  }
  for(const [id,value] of names)aliases(value,`skill ${id} names`);
  for(const [id,value] of meta){
    object(value,['groupId','iconId','baseCost','order','score','tags'],`skill ${id} metadata`);
    if(typeof value.groupId!=='string'||!ID.test(value.groupId)||typeof value.iconId!=='string'||!ID.test(value.iconId))fail(`Skill ${id} needs numeric family and icon IDs.`);
    for(const key of ['baseCost','order','score'])if(value[key]!==undefined)integer(value[key],key==='score'?-100000000:0,100000000,`metadata ${key}`);
    if(value.tags!==undefined){list(value.tags,64,'metadata tags');for(const tag of value.tags)integer(tag,0,1000000,'metadata tag');}
  }
  const outfitIds=new Set();
  for(const [id,character] of records(pack.outfits,1000,'outfits')){
    object(character,['name','outfits'],`character ${id}`);aliases(character.name,'character name');
    for(const [outfitId,outfit] of records(character.outfits,32,'character outfits',0)){
      if(!/^\d{6}$/.test(outfitId)||!outfitId.startsWith(id)||outfitIds.has(outfitId))fail('Outfit ID must be unique and match its character.');
      outfitIds.add(outfitId);
      if(typeof outfit==='string'){text(outfit,512,'outfit name');continue;}
      object(outfit,['aptitudes','awakenings','epithet','rarity','strategy'],'outfit');
      text(outfit.epithet,512,'outfit epithet');integer(outfit.rarity,1,5,'outfit rarity');integer(outfit.strategy,1,5,'outfit strategy');
      list(outfit.aptitudes,10,'outfit aptitudes',10);for(const aptitude of outfit.aptitudes)integer(aptitude,1,8,'outfit aptitude');
      identifiers(outfit.awakenings,32,'awakening IDs');
    }
  }
  object(pack.unavailable,['skills','outfits'],'unavailable');
  identifiers(pack.unavailable.skills,20000,'unavailable skills');identifiers(pack.unavailable.outfits,20000,'unavailable outfits');
  if(region==='jp'&&(pack.unavailable.skills.length||pack.unavailable.outfits.length))fail('JP availability overrides are not supported.');
  const json=JSON.stringify(pack);if(json.length>8*1024*1024)fail('Pack exceeds the 8 MiB JSON character limit.');
  // Own the validated objects; caller mutation cannot change installed data afterward.
  const validated=JSON.parse(json);
  return region==='jp'?applyJpBalance(validated):validated;
}

export function replaceRecordContents(target,source){
  for(const key of Object.keys(target))delete target[key];
  Object.assign(target,source);
}
