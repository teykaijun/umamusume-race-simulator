"""Generate the learned-skill relationships used for imported Veteran builds.

Reads two reviewed SQLite master databases. Only numeric IDs are exported.
Supply --global-db and --jp-db when regenerating from existing copies.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
GLOBAL_SHA = '730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d'
JP_SHA = '46363929ab097edf164d78a1e8f8d212dbf8c440a7c44431079198ca167002cb'

# These rows postdate the archived JP master. Each costume upgrade is recorded
# as skillUpgrade.downgradeSkillId and characterCardId on its public skill page:
# https://xn--gck1f423k.xn--1bvt37a.tools/skills/<evolved ID>
# The last five are the Yukoma scenario evolutions shown in the gameplay preview
# https://www.famitsu.com/article/202510/56286 (names matched to JP skill IDs).
SUPPLEMENT_JP = {
    '100401221': ['201061', '100401'], '101802221': ['200341', '101802'],
    '104902111': ['202451', '104902'], '104902211': ['203171', '104902'],
    '108002111': ['201602', '108002'], '108002211': ['203981', '108002'],
    '109201111': ['203051', '109201'], '109201211': ['204051', '109201'],
    '109301121': ['200581', '109301'], '110002111': ['204101', '110002'],
    '110002211': ['204111', '110002'], '111401111': ['204061', '111401'],
    '111401211': ['202871', '111401'], '111902111': ['202851', '111902'],
    '111902211': ['202931', '111902'], '102601311': ['202391', '102601'],
    '111901121': ['200014', '111901'],
    '412011': ['201662', ''], '412021': ['200531', ''], '412031': ['204001', ''],
    '412041': ['202791', ''], '412051': ['203361', ''],
}


def extract(path, expected_hash, region):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected_hash:
        raise ValueError(f'Review the changed {region} database before export.')
    db = sqlite3.connect(path.resolve().as_uri() + '?mode=ro&immutable=1', uri=True)
    with db:
        rows = list(db.execute("""
            SELECT d.skill_id, base.skill_id, d.card_id
            FROM skill_upgrade_description d JOIN card_data c ON c.id=d.card_id
            JOIN available_skill_set base ON base.available_skill_set_id=c.available_skill_set_id
                AND base.need_rank=d.rank
            JOIN skill_data b ON b.id=base.skill_id AND b.rarity=2
        """))
        # Scenario and evolved inherited skills belong to the trained build.
        # The original owner of the inherited unique is not an outfit restriction.
        if region == 'jp':
            for table in ('skill_upgrade_speciality', 'skill_upgrade_succession_skill'):
                rows.extend(db.execute(f"SELECT skill_id, base_skill_id, '' FROM {table}"))
        expected = {str(row[0]) for row in db.execute('SELECT id FROM skill_data WHERE rarity=6')}
    db.close()
    result = {str(skill): [str(base), str(outfit)] for skill, base, outfit in rows}
    if set(result) != expected or len(result) != len(rows):
        raise ValueError(f'Incomplete or ambiguous {region} evolution mapping.')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--global-db', type=Path, required=True)
    parser.add_argument('--jp-db', type=Path, required=True)
    args = parser.parse_args()
    global_rows = extract(args.global_db, GLOBAL_SHA, 'global')
    jp_rows = extract(args.jp_db, JP_SHA, 'jp')
    assert not (jp_rows.keys() & SUPPLEMENT_JP.keys())
    jp_rows.update(SUPPLEMENT_JP)
    december = json.loads((ROOT / 'simulation/jp_december_data.json').read_text(encoding='utf8'))
    jp_rows.update({k:v['evolution'] for k,v in december['skills'].items() if 'evolution' in v})
    target = ROOT / 'simulation/skill_evolutions.json'
    target.write_text(json.dumps({'global': global_rows, 'jp': jp_rows}, separators=(',', ':'), sort_keys=True) + '\n', encoding='utf-8')
    print(f'{len(global_rows)} Global and {len(jp_rows)} JP evolved skills mapped.')
