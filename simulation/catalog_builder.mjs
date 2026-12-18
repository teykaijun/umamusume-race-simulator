/** Pure catalog assembly shared by build tooling and the native data-pack validator.
 * Inputs are validated regional tables; no filesystem, network or executable loading.
 */
import {inspectSkillDefinition,describeAlternative} from './skill_semantics.mjs';
import {inspectFieldSkillDefinition} from './field_support.mjs';
import {inspectFieldCooldown,fieldDefinition,fieldMetadataNotes} from './field_cooldowns.mjs';
import {reviewedCourse,courseWarnings} from './course_corrections.mjs';
import {displaySkillName,evolutionRecord,learnedGroup} from './skill_evolutions.mjs';
const rarityNames = {1:'White',2:'Gold',3:'Unique',4:'Unique',5:'Unique',6:'Evolved'};
const distanceNames = {1:'Sprint',2:'Mile',3:'Medium',4:'Long'};
const uniqueId = (outfit, stars = 3) => String(10000 * (1 + 9 * Number(stars > 2)) + 10000 * (Number(outfit.slice(-2)) - 1) + Number(outfit.slice(1,-2)) * 10 + 1);
const displayName = (names, fallback) => names?.filter(Boolean).at(-1) || fallback;
// QuickJS has no host ICU locale database. Keep generated and runtime ordering identical.
const compareNames = (a,b) => {a=a.toLowerCase();b=b.toLowerCase();return a<b?-1:a>b?1:0;};
const groupThousands = value => String(value).replace(/\B(?=(\d{3})+(?!\d))/g,',');
export function buildCatalog({region,revision,skills,names,meta,outfits:umas,courses:courseData,tracks,
  unavailable={skills:[],outfits:[]},knownConditions,conditions,sourceFiles=[],globalLiveSource=''}) {
  knownConditions = knownConditions instanceof Set ? knownConditions : new Set(knownConditions || conditions?.known || []);
  const data={skills,names,meta,umas,courses:courseData,tracks};
  const unavailableSkills = new Set(unavailable.skills);
  const unavailableOutfits = new Set(unavailable.outfits);
  const skillList = Object.entries(data.skills).map(([id, skill]) => {
    const aliases = data.names[id] || [];
    const name = displaySkillName(region,id,displayName(aliases, `Skill ${id}`));
    const evolution = skill.rarity === 6 ? evolutionRecord(region,id) : undefined;
    const parentName = evolution ? displayName(data.names[evolution[0]],evolution[0]) : '';
    const triggers = skill.alternatives.map(alt => [alt.precondition, alt.condition].filter(Boolean).join(' THEN '));
    const cooldownAudit = !unavailableSkills.has(id)?inspectFieldCooldown(id,skill,region):null;
    const fieldSkill=cooldownAudit?.compatible?fieldDefinition(id,skill,region):skill;
    const audit = inspectSkillDefinition(fieldSkill,knownConditions,{requireWisdomFlag:region==='global'&&!unavailableSkills.has(id)});
    const fieldAudit = inspectFieldSkillDefinition(fieldSkill,knownConditions,region);
    if(cooldownAudit&&!cooldownAudit.compatible){fieldAudit.errors.push(cooldownAudit.error);fieldAudit.supported=false;}
    const {conditions,unsupportedConditions:unknown,sampledConditions:sampled,unsupportedEffects,unsupportedScaling,unsupportedDurationScaling,unsupportedTargets} = audit;
    const comparisonSupported = audit.errors.length===0;
    const fieldSupported = fieldAudit.supported&&cooldownAudit?.compatible===true;
    const unsupported = !comparisonSupported&&!fieldSupported;
    const scalingRules=fieldSkill.alternatives.flatMap(alt=>alt.effects.map(effect=>effect.scaling||1));
    const requiredInputs=[...(scalingRules.some(rule=>rule>=3&&rule<=7)?['team_id']:[]),
      ...(scalingRules.includes(10)?['training_wins']:[]),...(scalingRules.includes(12)||conditions.includes('fan_count')?['fan_count']:[]),...(scalingRules.includes(24)?['arc_potential']:[]),
      ...(scalingRules.includes(32)?['legendary_inn']:[]),...(scalingRules.includes(37)?['team_rank_s']:[]),...(scalingRules.includes(41)?['performance_levels']:[]),
      ...(conditions.some(key=>key==='popularity'||key==='running_style_equal_popularity_one'||key==='is_popularity_top_character_activate_advantage_skill')?['popularity']:[])];
    const supportNotes = [...audit.errors,...audit.notes];
    const inherited = id.startsWith('9');
    const unique = skill.rarity >= 3 && skill.rarity <= 5;
    const description = (fieldSupported?fieldSkill:skill).alternatives.map((alt, index) =>
      `${skill.alternatives.length > 1 ? `Alternative ${index+1}: ` : ''}${describeAlternative(alt,{skillId:id,field:fieldSupported,unflattened:fieldSupported&&(region==='jp'||fieldSkill.unflattened)})}`
    ).join(' ') + (unique ? ' Values shown at unique level 1.' : '');
    return {
      id, name, aliases, group_id:learnedGroup(region,id,data.meta),
      ...(evolution ? {evolution_parent_id:evolution[0],evolution_outfit_id:evolution[1]} : {}),
      icon_id:String(data.meta[id]?.iconId || ''), order:data.meta[id]?.order || 0,
      rarity:skill.rarity, rarity_name:inherited ? 'Inherited' : rarityNames[skill.rarity] || 'Other',
      unique, inherited, evolution:skill.rarity === 6, available:!unavailableSkills.has(id),
      supported:!unsupported, unsupported,
      comparison_supported:comparisonSupported,
      comparison_support_note:audit.errors.join(' '),
      field_supported:fieldSupported,
      field_support_note:fieldAudit.errors.join(' '),
      field_cooldown_verified:cooldownAudit?.verified??false,
      field_base_cooldowns:cooldownAudit?.base_cooldowns??null,
      field_accuracy_notes:fieldMetadataNotes(id,region),
      field_live_conditions:fieldAudit.live_conditions||[],
      field_required_inputs:requiredInputs,
      field_required_features:[...(conditions.includes('compete_fight_count')?['dueling']:[]),
        ...(region==='jp'&&fieldSkill.alternatives.some(a=>/run_at_full_speed/.test((a.precondition||'')+'&'+a.condition)||a.effects.some(e=>e.type===48))?['jp_full_throttle_upper']:[])],
      unsupported_conditions:unknown, unsupported_effects:unsupportedEffects,
      unsupported_scaling:unsupportedScaling, unsupported_duration_scaling:unsupportedDurationScaling,
      unsupported_targets:unsupportedTargets,
      sampled:audit.approximate, sampled_conditions:sampled,
      support_note:supportNotes.join(' '),
      conditions, trigger:triggers.join(' OR '), description,
      search:[id,name,...aliases,parentName,rarityNames[skill.rarity],inherited?'inherited':''].join(' ').toLowerCase()
    };
  }).sort((a,b) => compareNames(a.name,b.name) || Number(a.id)-Number(b.id));
  const outfits = [];
  for (const [characterId, character] of Object.entries(data.umas)) {
    for (const [id, value] of Object.entries(character.outfits)) {
      const rich = typeof value === 'object' ? value : {};
      const epithet = typeof value === 'string' ? value : value.epithet || '';
      const name = displayName(character.name, `Uma ${characterId}`);
      const uid = uniqueId(id,3), lowUid = uniqueId(id,1);
      outfits.push({id, outfit_id:id, character_id:characterId, character_name:name,
        name:`${name} ${epithet}`.trim(), epithet, aliases:character.name,
        available:!unavailableOutfits.has(id), rarity:rich.rarity || 0,
        unique_skill_id:data.skills[uid] ? uid : '',
        low_star_unique_skill_id:data.skills[lowUid] ? lowUid : '',
        awakenings:rich.awakenings || [], base_aptitudes:rich.aptitudes || [],
        default_strategy:rich.strategy ? rich.strategy - 1 : 1,
        search:[id,name,epithet,...character.name].join(' ').toLowerCase()
      });
    }
  }
  outfits.sort((a,b) => compareNames(a.name,b.name) || Number(a.id)-Number(b.id));
  const courses = Object.entries(data.courses).map(([id, rawCourse]) => {
    const course=reviewedCourse(id,rawCourse);
    const track = displayName(data.tracks[String(course.raceTrackId)], `Track ${course.raceTrackId}`);
    const surface = course.surface === 1 ? 'Turf' : 'Dirt';
    const turn = course.turn === 1 ? 'Right' : course.turn === 2 ? 'Left' : 'Straight';
    const courseSuffix = course.course === 2 ? ' · Outer' : course.course === 3 ? ' · Outer → inner' : '';
    return {id,upstream_id:id,region,track_id:course.raceTrackId,track_name:track,
      name:`${track} · ${groupThousands(course.distance)} m · ${surface}${courseSuffix}`,
      distance:course.distance,distance_type:course.distanceType,distance_label:distanceNames[course.distanceType],
      surface,clockwise:course.turn === 1,turn:course.turn,
      description:`${distanceNames[course.distanceType]} · ${turn} · ${course.corners.length} corner sections · ${course.slopes.length} slopes. Timing uses the source course geometry.`,
      corners:course.corners,straights:course.straights,slopes:course.slopes,
      warnings:courseWarnings(course),
      course_set_status:course.courseSetStatus,lane_max:course.laneMax};
  }).sort((a,b) => compareNames(a.track_name,b.track_name) || a.distance-b.distance || compareNames(a.surface,b.surface) || Number(a.id)-Number(b.id));
  // Default to the familiar Tokyo 2400 m turf while keeping stable upstream IDs.
  const initial = courses.findIndex(course => course.track_id === 10006 && course.distance === 2400 && course.surface === 'Turf');
  if (initial > 0) courses.unshift(...courses.splice(initial,1));
  return {metadata:{schema_version:2,region,source:'https://github.com/TheCing/uma-tools',revision,
    license:'GPL-3.0-or-later',snapshot_label:`${region === 'global' ? 'Global' : 'JP'} · ${revision.slice(0,8)}`,
    availability_source:region === 'global' ? 'Committed not-in-game.json (Global master DB union global-live-skills.json)' : 'Pinned JP source; no release availability whitelist supplied',
    global_live_snapshot:region === 'global' ? globalLiveSource : '',
    skill_count:skillList.length,available_skill_count:skillList.filter(skill=>skill.available).length,
    outfit_count:outfits.length,available_outfit_count:outfits.filter(outfit=>outfit.available).length,
    course_count:courses.length,unsupported_skill_count:skillList.filter(skill=>!skill.supported).length,
    sampled_skill_count:skillList.filter(skill=>skill.sampled).length,
    support_note:'Static condition/effect coverage only. Timing, order, blocking and opponent triggers can be sampled or approximated by the reference solver; this is not the official game engine.',
    source_files:sourceFiles},courses,skills:skillList,outfits};
}
