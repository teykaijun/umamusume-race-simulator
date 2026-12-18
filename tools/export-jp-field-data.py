"""Review metadata omitted by the pinned JP exporter; never edit vendor files.

The archived DB predates 48 bundled definitions. Those records keep explicit
uncertainty, reference lottery eligibility and single activation per stage.
"""
from pathlib import Path
import hashlib
import json
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / '.tools/research-jp/master-jp.mdb'
DB_SHA = '46363929ab097edf164d78a1e8f8d212dbf8c440a7c44431079198ca167002cb'
assert hashlib.sha256(DB.read_bytes()).hexdigest() == DB_SHA
skills = json.loads((ROOT / 'third_party/umalator/uma-skill-tools/data/skill_data.json').read_text())
db = sqlite3.connect(DB.as_uri() + '?mode=ro', uri=True)
db.row_factory = sqlite3.Row
entries, missing, fixed_strength = {}, [], []
known_scaling = set(range(1, 15)) | {19, 20, 22, 23, 24, 25}
for skill_id, raw in skills.items():
    row = db.execute('SELECT * FROM skill_data WHERE id=?', (int(skill_id),)).fetchone()
    effective = json.loads(json.dumps(raw))
    notes = []
    if row:
        assert row['rarity'] == raw['rarity'], (skill_id, 'rarity')
        cooldowns = []
        for index, alt in enumerate(effective['alternatives'], 1):
            for key, column, default in [('condition', 'condition', ''), ('precondition', 'precondition', ''),
                                         ('baseDuration', 'float_ability_time', 0), ('durationScaling', 'ability_time_usage', 1)]:
                assert alt.get(key, default) == row[f'{column}_{index}'], (skill_id, key)
            cooldowns.append(row[f'float_cooldown_time_{index}'] / 10000)
            effects = []
            for effect_index in (1, 2, 3):
                suffix = f'_{index}_{effect_index}'
                if not row['ability_type' + suffix]:
                    continue
                old = alt['effects'][len(effects)]
                assert (old['type'], old['target']) == (row['ability_type' + suffix], row['target_type' + suffix]), skill_id
                effect = dict(old)
                usage = row['ability_value_usage' + suffix] or 1
                if usage in known_scaling:
                    effect['modifier'] = row['float_ability_value' + suffix]
                    effect['scaling'] = usage
                else:
                    notes.append(f'Career value rule {usage} retains the pinned exporter fixed strength; its dynamic Career scaling is unverified.')
                    fixed_strength.append(skill_id)
                if row['target_value' + suffix]:
                    effect['targetValue'] = row['target_value' + suffix]
                if row['additional_activate_type' + suffix]:
                    effect['additionalActivate'] = row['additional_activate_type' + suffix]
                effects.append(effect)
            assert len(effects) == len(alt['effects']), skill_id
            alt['effects'] = effects
        wisdom = row['activate_lot']
    else:
        missing.append(skill_id)
        cooldowns = None
        wisdom = int(not (3 <= raw['rarity'] <= 5 or raw['alternatives'][0]['effects'][0]['type'] in [1, 2, 3, 4, 5, 6, 29, 32]))
        notes.append('No row in the archived JP master DB: cooldown and lottery exemption are unverified; reference eligibility and one activation per stage are used.')
    effective['wisdomCheck'] = wisdom
    entries[skill_id] = {'definition': raw, 'effective': effective, 'base_cooldowns': cooldowns,
                         'verified': row is not None, 'notes': list(dict.fromkeys(notes))}
assert len(entries) == 1861 and len(missing) == 48
output = {'provenance': {'source': 'SimpleSandman/UmaMusumeMetaMasterMDB',
    'url': 'https://github.com/SimpleSandman/UmaMusumeMetaMasterMDB/blob/master/master/master.mdb',
    'git_blob': 'baf42e15330783d9fed876a74f6ba2ab64758c42', 'sha256': DB_SHA,
    'reviewed_count': len(entries)-len(missing), 'missing_source_rows': sorted(missing,key=int),
    'fixed_career_strength_ids': sorted(set(fixed_strength),key=int),
    'unit': 'cooldown base seconds multiplied by course distance in km',
    'unknown_policy': 'Missing rows are explicitly unverified. Existing reference eligibility and single activation per stage; no invented cooldown.'},
    'skills': entries}
(ROOT/'simulation/field_jp_data.json').write_text(json.dumps(output,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf-8')
print(f'JP: {len(entries)-len(missing)} reviewed metadata rows; {len(missing)} unknown; {len(set(fixed_strength))} fixed Career strengths')
