/** Cooldowns omitted by the ordinary upstream JSON export, recovered from its
 * pinned master DB. See the sidecar provenance and tools/export-field-cooldowns.py.
 * Never apply an old timing rule to a new or altered definition silently.
 */
import data from './field_cooldown_data.json' with {type:'json'};
import jpData from './field_jp_data.json' with {type:'json'};
import december from './jp_december_data.json' with {type:'json'};
import {jpBalanceRows,jpBalanceSources} from './jp_balance.mjs';

const canonical = value => Array.isArray(value) ? '['+value.map(canonical).join(',')+']' :
  value && typeof value==='object' ? '{'+Object.keys(value).sort().map(key=>JSON.stringify(key)+':'+canonical(value[key])).join(',')+'}' : JSON.stringify(value);
const signatures = new Map(Object.entries(data.skills).map(([id,entry])=>[id,canonical(entry.definition)]));
const jpEntries={...jpData.skills};
for(const [id,row] of Object.entries(december.skills))
  jpEntries[id]={definition:row.definition,effective:row.effective,verified:true,base_cooldowns:row.cooldowns,notes:[]};
for(const [id,row] of Object.entries(jpBalanceRows)) {
  jpEntries[id]={definition:row.definition,effective:{...row.definition,wisdomCheck:row.wisdom_check},
    verified:true,base_cooldowns:row.cooldowns,notes:[]};
}
const jpSignatures = new Map(Object.entries(jpEntries).map(([id,entry])=>[id,canonical(entry.definition)]));

export const FIELD_COOLDOWN_PROVENANCE = Object.freeze(data.provenance);
export const JP_FIELD_PROVENANCE = Object.freeze({...jpData.provenance,regional_balance:jpBalanceSources,
  reviewed_count:Object.keys(jpEntries).length,missing_source_rows:Object.keys(jpEntries).filter(id=>!jpEntries[id].verified),
  december_sources:december.sources});

export function fieldDefinition(id,definition,region='global') {
  if(region!=='jp') {
    const entry=data.skills[String(id)];
    return entry?.effective && canonical(definition)===signatures.get(String(id)) ? entry.effective : definition;
  }
  const entry=jpEntries[String(id)];
  if(!entry||canonical(definition)!==jpSignatures.get(String(id)))throw new Error(`Skill ${id} has no matching reviewed JP metadata; an app update is required.`);
  return entry.effective;
}
export function fieldMetadataNotes(id,region='global') {return region==='jp'?(jpEntries[String(id)]?.notes||[]):[];}

export function inspectFieldCooldown(id,definition,region='global') {
  const entry=(region==='jp'?jpEntries:data.skills)[String(id)];
  if(region==='jp') {
    if(!entry||canonical(definition)!==jpSignatures.get(String(id)))return {compatible:false,verified:false,base_cooldowns:null,error:`Skill ${id} has no matching reviewed JP metadata; an app update is required.`};
    return {compatible:true,verified:entry.verified,base_cooldowns:entry.base_cooldowns?.slice()??null,error:''};
  }
  if(!entry)return {compatible:false,verified:false,base_cooldowns:null,error:`Skill ${id} has no reviewed Global cooldown metadata; an app update is required.`};
  if(canonical(definition)!==signatures.get(String(id)))return {compatible:false,verified:false,base_cooldowns:null,error:`Skill ${id} changed since its Global cooldown was reviewed; an app update is required.`};
  return {compatible:true,verified:entry.base_cooldowns!==null,base_cooldowns:entry.base_cooldowns?.slice()??null,error:''};
}

export function fieldCooldown(id,definition,alternativeIndex=0,region='global') {
  const audit=inspectFieldCooldown(id,definition,region);
  if(!audit.compatible)throw new Error(audit.error);
  if(!Number.isInteger(alternativeIndex)||alternativeIndex<0||alternativeIndex>=definition.alternatives.length)
    throw new Error(`Invalid cooldown alternative for skill ${id}.`);
  // null is explicit uncertainty, never an invented 500-second value.
  return audit.base_cooldowns?.[alternativeIndex]??null;
}
