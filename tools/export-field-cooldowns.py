"""Audit Global field data against a read-only copy of the December master.

Only the derived race metadata is packaged. The optional path must identify the
reviewed database, whose race rows were compared to the public pinned catalog.
"""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
REVIEWED_SHA = "730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d"
REVISION = "57afc500ac3522d8f781506a21ebf860d07b830f"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--master", type=Path, default=ROOT / ".tools/review-2026-12-05/global-730992e1.mdb")
db_path = parser.parse_args().master.resolve()
assert hashlib.sha256(db_path.read_bytes()).hexdigest() == REVIEWED_SHA, "Unreviewed Global database"
source = ROOT / "third_party/umalator/umalator-global"
load = lambda name: json.loads((source / name).read_text(encoding="utf-8-sig"))
definitions = load("skill_data.json")
ids = sorted(set(definitions) - set(load("not-in-game.json")["skills"]), key=int)
db = sqlite3.connect(db_path.as_uri() + "?mode=ro&immutable=1", uri=True)
db.row_factory = sqlite3.Row
assert db.execute("PRAGMA quick_check").fetchone()[0] == "ok"
assert len(ids) == 986 and db.execute("SELECT count(*) FROM skill_data").fetchone()[0] == 1007
# The upstream compiler exports these 22 live scenario skills at x1.2.
scenario_ids = {str(210000 + group * 10 + tier) for group in [*range(1, 9), 26, 27, 28] for tier in [1, 2]}
flattened_rules = {"210261", "210271", "210281", "210282"}
entries = {}
for skill_id in ids:
    original = definitions[skill_id]
    row = db.execute("SELECT * FROM skill_data WHERE id=?", (int(skill_id),)).fetchone()
    assert row is not None and original["wisdomCheck"] == row["activate_lot"] and original["rarity"] == row["rarity"], skill_id
    effective = copy.deepcopy(original)
    cooldowns = []
    assert len(original["alternatives"]) == 1 + int(row["condition_2"] not in ("0", "", None)), skill_id
    for i, alt in enumerate(effective["alternatives"], 1):
        for key, column, default in [("condition", "condition", ""), ("precondition", "precondition", ""),
                                     ("baseDuration", "float_ability_time", 0), ("durationScaling", "ability_time_usage", 1)]:
            assert alt.get(key, default) == row[f"{column}_{i}"], (skill_id, key)
        assert row[f"float_cooldown_time_{i}"] >= 0
        cooldowns.append(row[f"float_cooldown_time_{i}"] / 10000)
        suffixes = [f"_{i}_{j}" for j in (1, 2, 3) if row[f"ability_type_{i}_{j}"]]
        assert len(alt["effects"]) == len(suffixes), skill_id
        for e, suffix in zip(alt["effects"], suffixes):
            assert e["type"] == row["ability_type" + suffix] and e["target"] == row["target_type" + suffix], skill_id
            magnitude = row["float_ability_value" + suffix]
            usage = row["ability_value_usage" + suffix] or 1
            assert e["modifier"] * 10 == magnitude * (12 if skill_id in scenario_ids else 10), skill_id
            assert e.get("scaling", 1) == usage or (skill_id in flattened_rules and e.get("scaling", 1) == 1 and usage == 2), skill_id
            if skill_id in scenario_ids:
                e["modifier"] = magnitude
                e["scaling"] = usage
                effective["unflattened"] = True
            if row["additional_activate_type" + suffix]:
                e["additionalActivate"] = row["additional_activate_type" + suffix]
            if row["target_value" + suffix]:
                e["targetValue"] = row["target_value" + suffix]
    entries[skill_id] = {"definition": original, "base_cooldowns": cooldowns}
    if effective != original:
        entries[skill_id]["effective"] = effective
output = {"provenance": {
    "source": "Global installed game master, verified against TheCing/uma-tools",
    "commit": REVISION, "path": "umalator-global/global-master-snapshot.json",
    "sha256": REVIEWED_SHA, "upstream_master_sha256": "7a70f401a0f8398d7a2a270c60d2f57dfee3a84d7ea4fac20d55853063c4f051",
    "source_fields": ["float_cooldown_time", "float_ability_value", "ability_value_usage", "target_value", "additional_activate_type"],
    "unit": "base seconds multiplied by course distance in km", "reviewed_count": len(entries), "missing_source_rows": [],
    "unknown_policy": "New or changed definitions need a matching review before shared-field use."
}, "skills": entries}
destination = ROOT / "simulation/field_cooldown_data.json"
destination.write_bytes((json.dumps(output,ensure_ascii=False,separators=(",",":")) + "\n").encode("utf-8"))
print(f"Verified conditions, effects, flags and cooldowns for {len(entries)} Global skills")
