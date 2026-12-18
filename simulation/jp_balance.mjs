import archived from './field_jp_data.json' with {type:'json'};
import review from './jp_balance_data.json' with {type:'json'};
import december from './jp_december_data.json' with {type:'json'};

export const jpBalanceRows = review.skills;
export const jpBalanceSources = {reviewed_on:review.reviewed_on, announcements:review.announcements,
  record_url_prefix:review.record_url_prefix, ids:Object.keys(jpBalanceRows)};

// JSON key order differs between the Godot updater and the upstream exporter.
function sameRecord(a,b) {
  if(a===b)return true;
  if(!a||!b||typeof a!=='object'||typeof b!=='object'||Array.isArray(a)!==Array.isArray(b))return false;
  const keys=Object.keys(a);
  return keys.length===Object.keys(b).length&&keys.every(key=>Object.hasOwn(b,key)&&sameRecord(a[key],b[key]));
}

/** Correct a known pre-update definition only on a full content match.
 * A future changed row survives intact and must pass the field metadata check. */
export function applyJpBalance(tables) {
  for(const [id,row] of Object.entries(december.skills)) {
    const previous=archived.skills[id]?.definition;
    if(tables.skills&&(!tables.skills[id]||(previous&&sameRecord(tables.skills[id],previous))))
      tables.skills[id]=JSON.parse(JSON.stringify(row.definition));
    if(tables.meta&&row.meta&&!tables.meta[id])tables.meta[id]={...row.meta};
    if(tables.names&&row.names&&!tables.names[id])tables.names[id]=row.names.slice();
  }
  if(tables.outfits)for(const [id,uma] of Object.entries(december.outfits)){
    const target=tables.outfits[id]??={name:uma.name.slice(),outfits:{}};
    for(const [outfitId,outfit] of Object.entries(uma.outfits))
      if(!target.outfits[outfitId])target.outfits[outfitId]=JSON.parse(JSON.stringify(outfit));
  }
  for(const [id,row] of Object.entries(jpBalanceRows)) {
    if(tables.skills) {
      const old=archived.skills[id];
      if((old&&sameRecord(tables.skills[id],old.definition))||(row.parent_id&&!tables.skills[id]))
        tables.skills[id]=JSON.parse(JSON.stringify(row.definition));
    }
    if(!row.parent_id)continue;
    if(tables.names&&!tables.names[id])tables.names[id]=row.names.slice();
    if(tables.meta&&!tables.meta[id]) {
      const parent=tables.meta[row.parent_id];
      if(!parent)throw new Error(`Missing JP skill family for evolution ${id}.`);
      tables.meta[id]={baseCost:0,groupId:parent.groupId,order:parent.order,iconId:row.icon_id,
        score:row.grade_value,tags:row.tags.slice()};
    }
  }
  return tables;
}
