"""Count Power Release events in GlobalSim's public multiplayer replay fixtures."""
import argparse
import gzip
import json
from pathlib import Path


def gate_power(race, runner, index):
    levels = {skill["skillId"]: skill["level"] for skill in runner["skills"]}
    bonus = 0
    for owner, skill_id, time in race["expected"]["skillStarts"]:
        if owner != index or time != 0:
            continue
        # The recording gives the skill ID. Use it only when all alternatives
        # agree on the power applied, so an unknown branch never inflates it.
        options = set()
        for branch in race["input"]["skillData"][skill_id]["alternatives"]:
            total = 0
            for effect in branch["effects"]:
                if effect["type"] == 3 and effect["target"] == 1:
                    scale = effect.get("levelModifiers", [1] * 10)[levels[skill_id] - 1]
                    total += effect["modifier"] / 10000 * scale
            options.add(total)
        if len(options) != 1:
            return None
        bonus += options.pop()
    excess = max(0, runner["power"] - 1200) / 2
    base = (runner["power"] - excess) * (1 + 0.02 * runner["mood"])
    return min(2000, max(1, base)) + excess + bonus


def check(directory):
    hashes = set()
    counts = dict(races=0, runners=0, eligible=0, eligible_with_spurt=0, releases=0,
                  mismatched=0, ambiguous_gate_bonus=0, exact_event_frames=0)
    offsets = []
    for path in sorted(directory.glob("*.json.gz")):
        with gzip.open(path, "rt", encoding="utf-8") as stream:
            race = json.load(stream)
        source = race.get("source", {})
        replay_hash = source.get("replaySha256")
        expected = race["expected"]
        if not replay_hash or replay_hash in hashes or race["input"]["singleMode"]:
            continue
        if not {"resultFields", "mechanicEvents", "frames"} <= expected.keys():
            continue
        hashes.add(replay_hash)
        counts["races"] += 1
        events = {index: t for kind, index, t in expected["mechanicEvents"] if kind == 6}
        for index, runner in enumerate(race["input"]["horses"]):
            power = gate_power(race, runner, index)
            if power is None:
                counts["ambiguous_gate_bonus"] += 1
                continue
            counts["runners"] += 1
            spurt = expected["resultFields"][index]["lastSpurtStartDistance"]
            counts["eligible"] += power > 1200
            qualifies = power > 1200 and spurt > 0
            counts["eligible_with_spurt"] += qualifies
            released = index in events
            counts["mismatched"] += qualifies != released
            if released:
                counts["releases"] += 1
                for time, field in expected["frames"]:
                    if abs(time - events[index]) < .0001:
                        offsets.append(field[index][0] - spurt)
                        counts["exact_event_frames"] += 1
                        break
    if not hashes:
        raise ValueError("No multiplayer replays with source hashes and spurt distances")
    if offsets:
        counts["event_frame_offset_metres"] = [min(offsets), max(offsets)]
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="GlobalSim tests/fixtures/accuracy directory")
    print(json.dumps(check(parser.parse_args().directory), indent=2))
