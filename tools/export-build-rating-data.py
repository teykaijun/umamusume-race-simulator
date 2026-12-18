"""Export factual rating tables, independently of the race solver.

Uses the same pinned regional master snapshots as the field adapter. Stat rates
and JP's extended grade minima are checked against the original UmaTools
calculator reference; its JavaScript is not shipped or executed by the app.
"""
from pathlib import Path
import hashlib
import json
import re
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
REFERENCE_URL = 'https://beta.daftuyda.moe/js/rating-shared.js'
REFERENCE_SHA = 'd84e0331cfc8f1761fb2cb6c51ca6934dd4d088ec20bb4ac4866b6aaca19bd79'
reference = ROOT / '.tools/research-rating/rating-shared.js'
assert reference.is_file(), f'Download the public reference to {reference}: {REFERENCE_URL}'
assert hashlib.sha256(reference.read_bytes()).hexdigest() == REFERENCE_SHA, 'Review changed reference data before exporting.'
source = reference.read_text(encoding='utf-8')

def rates(name):
    values = re.search(r'var ' + name + r' = \[([^]]+)\]', source).group(1)
    return [int(n) for n in re.findall(r'\d+', values)]

# Integer raw point rates; round once per stat, not once per stat point.
low, high = rates('R1'), rates('R2')
assert len(low) == 25 and len(high) == 81
scores = [0]
raw = 0
for stat in range(1, 2501):
    if stat <= 1200:
        raw += low[stat // 50]
    elif stat <= 2000:
        raw += high[(stat - 1200) // 10]
    else:
        raw += 183 + (stat - 2001) // 25
    scores.append((raw + 5) // 10)
    if stat == 1200: assert raw == 38413
    if stat == 2000: assert raw == 142796
for stat, expected in {100:66, 600:1143, 1000:2635, 1100:3171, 1200:3841, 1500:6773, 2000:14280, 2500:23905}.items():
    assert scores[stat] == expected, (stat, scores[stat], expected)

minima_text = re.search(r'const RATING_BADGE_MINIMA = \[(.*?)\];', source, re.S).group(1)
reference_grades = [{'min':int(n), 'label':label} for n,label in re.findall(r"\{\s*min:\s*(\d+),\s*label:\s*'([^']+)'\s*\}", minima_text)]
assert len(reference_grades) == 298 and reference_grades[-1] == {'min':190400, 'label':'LS24'}
names = ['G','G+','F','F+','E','E+','D','D+','C','C+','B','B+','A','A+','S','S+','SS','SS+']
names += [family + (str(i) if i else '') for family in ['UG','UF','UE','UD','UC','UB','UA','US'] for i in range(10)]
profiles = {}
snapshots = {
    'global': ('.tools/review-2026-12-05/global-730992e1.mdb', '730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d',
               'https://github.com/TheCing/uma-tools/blob/57afc500ac3522d8f781506a21ebf860d07b830f/umalator-global/global-master-snapshot.json'),
    'jp': ('.tools/research-jp/master-jp.mdb', '46363929ab097edf164d78a1e8f8d212dbf8c440a7c44431079198ca167002cb',
           'https://github.com/SimpleSandman/UmaMusumeMetaMasterMDB/blob/b5f50b5ddd80206022014bae4335e45ba8166b1e/master/master.mdb'),
}
for region, (rel, digest, url) in snapshots.items():
    path = ROOT / rel
    assert hashlib.sha256(path.read_bytes()).hexdigest() == digest
    db = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)
    db.row_factory = sqlite3.Row
    ranks = list(db.execute('SELECT * FROM single_mode_rank ORDER BY id'))
    assert len(ranks) == len(names)
    grades = [{'min':r['min_value'], 'label':name} for r,name in zip(ranks,names)]
    if region == 'jp':
        assert grades == reference_grades[:len(grades)], 'JP master / original-author grade minima disagree.'
        grades = reference_grades
    catalog = json.loads((ROOT / f'data/catalog_{region}.json').read_text(encoding='utf-8'))
    raw_skills = {str(r['id']):dict(r) for r in db.execute('SELECT id,grade_value,tag_id,group_id,group_rate,rarity FROM skill_data')}
    skills = {}
    for skill in catalog['skills']:
        if skill['id'] not in raw_skills: continue
        row = raw_skills[skill['id']]
        tags = [int(n) for n in row['tag_id'].split('/') if n]
        # Tags 101-104 are styles, 201-204 distances. 301+ describe phases,
        # effects and other categories, not surface aptitude multipliers.
        skills[skill['id']] = {
            'points':row['grade_value'], 'group':str(row['group_id']), 'rarity':row['rarity'],
            'style':any(101 <= t <= 104 for t in tags), 'distance':any(201 <= t <= 204 for t in tags),
        }
    if region == 'jp':
        december = json.loads((ROOT / 'simulation/jp_december_data.json').read_text(encoding='utf-8'))
        skills.update({k:v['rating'] for k,v in december['skills'].items() if 'rating' in v})
        review = json.loads((ROOT / 'simulation/jp_balance_data.json').read_text(encoding='utf-8'))
        for skill_id, row in review['skills'].items():
            if 'grade_value' not in row: continue
            skills[skill_id] = {'points':row['grade_value'], 'group':row['rating_group'], 'rarity':row['definition']['rarity'],
                                'style':any(101 <= t <= 104 for t in row['tags']), 'distance':any(201 <= t <= 204 for t in row['tags'])}
    missing = [s['id'] for s in catalog['skills'] if s['id'] not in skills and s.get('available', True)]
    profiles[region] = {'grades':grades, 'grade_max':99999 if region == 'global' else 999999,
                        'skills':skills, 'missing_available_ids':missing, 'source_url':url, 'master_sha256':digest}
    print(f'{region}: {len(grades)} grade thresholds, {len(skills)} skill point rows, {len(missing)} available definitions without rating metadata')

output = {'schema_version':1, 'stat_scores':scores, 'profiles':profiles, 'provenance':{
    'reference_url':REFERENCE_URL, 'reference_sha256':REFERENCE_SHA,
    'scoring_reference':'https://beta.daftuyda.moe/guides/rating-system',
    'official_scope':'https://support.umamusume.jp/faq/',
    'note':'Community rating estimate. Complete skill aptitude sheets and live-game rounding are not reconstructed. Enter the in-game rating for a confirmed displayed value.',
}}
(ROOT / 'data/build-rating.json').write_text(json.dumps(output,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf-8')
