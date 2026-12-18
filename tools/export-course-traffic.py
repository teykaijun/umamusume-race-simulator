"""Derive 2D travel metrics from the pinned GlobalSim Global course measurements.

Usage: python tools/export-course-traffic.py path/to/course_geometry path/to/git-tree.json
The output contains local lengths and direction projections in race metres.
"""
import base64
import hashlib
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REVISION = "80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1"
PRECISION = 10000


def lateral_axis(rotation, fix):
    x, y, z, w = rotation
    a, b, c, d = fix
    qx, qy = w*a + x*d + y*c - z*b, w*b - x*c + y*d + z*a
    qz, qw = w*c + x*b - y*a + z*d, w*d - x*a - y*b - z*c
    return 1 - 2*(qy*qy + qz*qz), 2*(qx*qz - qw*qy)


def profile(record, course):
    identity = record["course_identity"]
    distance = course["distance"]
    assert (identity["distance"], identity["race_track_id"], identity["ground"]) == (
        distance, course["raceTrackId"], course["surface"])
    path = record["animation"]
    x, z = path["x"], path["z"]
    normal = [lateral_axis(q, record["rotation_fix"]) for q in path["rotation"]]
    assert len(x) == len(z) == len(normal) == 1001 and path["distance"] == distance
    step = distance / 1000
    world = record["distance_to_world"]
    lane_width = 11.25 / world
    packed = bytearray()
    previous = [0]*5
    last_index = -1
    for i in range(1000):
        dx, dz = x[i+1]-x[i], z[i+1]-z[i]
        length = math.hypot(dx, dz)
        tx, tz = dx/length, dz/length
        a, b = normal[i]
        c, d = normal[i+1]
        nx, nz = (a+c)/2, (b+d)/2
        # Use a transverse axis pointing out from the rail on either turn direction.
        sign = 1 if tx*nz - tz*nx >= 0 else -1
        sx, sz = -tz*sign, tx*sign
        bend_x, bend_z = lane_width*(c-a)/step, lane_width*(d-b)/step
        values = [length/(step*world), bend_x*tx+bend_z*tz, bend_x*sx+bend_z*sz,
                  lane_width*(nx*tx+nz*tz), lane_width*(nx*sx+nz*sz)]
        values = [round(v*PRECISION) for v in values]
        if i == 0 or values != previous:
            for delta in [i-last_index, *(n-p for n, p in zip(values, previous))]:
                number = 2*delta if delta >= 0 else -2*delta-1
                while number >= 128:
                    packed.append(128 + (number & 127))
                    number >>= 7
                packed.append(number)
            previous, last_index = values, i
    events = sorted(record["course_event_diagnostics"]["rows"], key=lambda row: row["distance"])
    first = next((e["distance"] for e in events if e["kind"] == 0), 0)
    override = next((e for e in events if e["kind"] == 7 and len(e["values_i32"]) == 1), None)
    if override:
        first = override["distance"]
    return dict(firstMove=first, automatic=first > 0 and (not override or override["values_i32"] == [1]),
                initialWidth=identity["lane_max"], widths=[[e["distance"], e["values_i32"][0]]
                       for e in events if e["kind"] == 3], segments=base64.b64encode(packed).decode())


def main():
    source, tree_path = map(Path, sys.argv[1:])
    tree = json.loads(tree_path.read_text())
    assert tree["sha"] == REVISION and not tree["truncated"]
    blobs = {e["path"]: e["sha"] for e in tree["tree"]}
    catalog = json.loads((ROOT/"third_party/umalator/umalator-global/course_data.json").read_bytes())
    profiles = {}
    for key, course in sorted(catalog.items()):
        raw = (source/f"{key}.json").read_bytes()
        digest = hashlib.sha1(f"blob {len(raw)}\0".encode() + raw).hexdigest()
        assert digest == blobs[f"data/course_geometry/{key}.json"]
        record = json.loads(raw)
        assert str(record["course_identity"]["id"]) == key
        profiles[key] = profile(record, course)
    output = ROOT/"simulation/course_traffic_data.json"
    output.write_bytes((json.dumps(dict(revision=REVISION, precision=PRECISION, courses=profiles),
                                   separators=(",", ":"))+"\n").encode())
    print(f"{len(profiles)} verified courses, {output.stat().st_size:,} bytes of travel metrics")


if __name__ == "__main__":
    main()
