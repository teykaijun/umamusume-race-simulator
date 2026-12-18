import families from './skill_evolutions.json' with {type:'json'};

// Cygames' 2026-12-02 correction changes only the English title (notice 100125).
export function displaySkillName(region, id, name) {
  if (region === 'global' && id === '106601111' && name === '1000% Output!') return '10000000% OUTPUT!';
  return name;
}

export function evolutionRecord(region, id) {
  return families[region]?.[id];
}

export function learnedGroup(region, id, meta) {
  const parent = evolutionRecord(region, id)?.[0];
  return String(meta[parent]?.groupId || meta[id]?.groupId || id);
}
