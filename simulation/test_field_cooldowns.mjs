import assert from 'node:assert/strict';
import fs from 'node:fs';
import {FIELD_COOLDOWN_PROVENANCE,inspectFieldCooldown,fieldCooldown,fieldDefinition} from './field_cooldowns.mjs';
const skills=JSON.parse(fs.readFileSync(new URL('../third_party/umalator/umalator-global/skill_data.json',import.meta.url)));
const catalog=JSON.parse(fs.readFileSync(new URL('../data/catalog_global.json',import.meta.url)));
let verified=0,unknown=0,short=0,checks=0;
for(const skill of catalog.skills.filter(skill=>skill.available)) {
  const audit=inspectFieldCooldown(skill.id,skills[skill.id]);
  checks++;assert.ok(audit.compatible,`${skill.id}: ${audit.error}`);
  if(audit.verified){verified++;if(audit.base_cooldowns.some(time=>time===30))short++;}
  else unknown++;
}
assert.equal(verified,986);assert.equal(unknown,0);assert.equal(short,37);checks+=3;
assert.equal(fieldCooldown('200351',skills['200351']),500);checks++;
assert.equal(fieldCooldown('200331',skills['200331']),30);checks++;
assert.equal(fieldCooldown('910081',skills['910081']),500);checks++;
const gm=fieldDefinition('210261',skills['210261']);
assert.equal(gm.alternatives[0].effects[0].modifier,3500);checks++;
assert.equal(gm.alternatives[0].effects[0].scaling,2);checks++;
assert.ok(gm.unflattened);checks++;
for(const [id,trigger] of [['100531',1],['110351',2],['110211',3],['900531',1],['910351',2],['910211',3]]) {
  assert.equal(fieldDefinition(id,skills[id]).alternatives[0].effects[1].additionalActivate,trigger);checks++;
}
assert.equal(inspectFieldCooldown('future-id',skills['200331']).compatible,false);checks++;
const changed=structuredClone(skills['200331']);changed.alternatives[0].condition='always==1';
assert.equal(inspectFieldCooldown('200331',changed).compatible,false);checks++;
assert.throws(()=>fieldCooldown('200331',changed),/changed since/);checks++;
const reordered=Object.fromEntries(Object.entries(skills['200331']).reverse());
assert.equal(fieldCooldown('200331',reordered),30);checks++;
assert.equal(FIELD_COOLDOWN_PROVENANCE.sha256,'730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d');checks++;
console.log(`PASS ${checks} cooldown provenance/compatibility checks; ${verified} source-verified definitions, ${short} short cooldowns, ${unknown} explicit unknowns.`);
