"""Export the CC0 Universal Animation Library 2 clips used by PlayerModel."""
import argparse
import bisect
import json
import struct
from functools import lru_cache
from pathlib import Path

import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path)
parser.add_argument("destination", type=Path)
parser.add_argument("--mapping", type=Path, help="JSON with source-to-runtime clips and bones dictionaries")
args = parser.parse_args()
data = args.source.read_bytes()
size = struct.unpack_from("<I", data, 12)[0]
gltf = json.loads(data[20:20 + size])
buffers = data[28 + size:]
nodes = gltf["nodes"]
parents = {child: i for i, node in enumerate(nodes) for child in node.get("children", [])}
facing = np.array([0.0, 1.0, 0.0, 0.0])
identity = np.array([0.0, 0.0, 0.0, 1.0])


def inverse(q):
    return q * [-1, -1, -1, 1]


def product(a, b):
    return np.array([*(a[3] * b[:3] + b[3] * a[:3] + np.cross(a[:3], b[:3])),
                     a[3] * b[3] - np.dot(a[:3], b[:3])])


def rotation(i):
    return np.asarray(nodes[i].get("rotation", identity))


@lru_cache(None)
def global_rotation(i):
    return product(global_rotation(parents[i]), rotation(i)) if i in parents else rotation(i)


def read(accessor):
    record = gltf["accessors"][accessor]
    view = gltf["bufferViews"][record["bufferView"]]
    width = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[record["type"]]
    assert record["componentType"] == 5126 and not view.get("byteStride")
    return np.frombuffer(buffers, dtype="<f4", count=width * record["count"],
                         offset=view.get("byteOffset", 0) + record.get("byteOffset", 0)).reshape(-1, width)


def sample(times, values, t, quaternion):
    index = bisect.bisect_right(times, t)
    if index == 0 or index == len(times):
        return values[0 if index == 0 else -1]
    a, b = values[index - 1:index + 1]
    f = (t - times[index - 1]) / (times[index] - times[index - 1])
    if quaternion and np.dot(a, b) < 0:
        b = -b
    output = (1 - f) * a + f * b
    return output / np.linalg.norm(output) if quaternion else output


parts = {"pelvis": "hips", "spine_01": "spine", "spine_03": "chest", "Head": "head"}
for side in ("l", "r"):
    for source_bone, target in [("thigh", "thigh"), ("calf", "shin"), ("foot", "foot")]:
        parts[f"{source_bone}_{side}"] = f"{target}.{side.upper()}"

clips = {"Walk_Carry_Loop": "walk", "Idle_No_Loop": "idle", "Melee_Hook": "slap",
         "Hit_Knockback": "hit", "OverhandThrow": "throw"}
if args.mapping is not None:
    mapping = json.loads(args.mapping.read_text(encoding="utf-8"))
    clips = mapping["clips"]
    parts = mapping.get("bones", parts)
missing = set(clips) - {animation["name"] for animation in gltf["animations"]}
if missing:
    parser.error(f"source clips not found: {', '.join(sorted(missing))}")
output = {}
for animation in gltf["animations"]:
    key = clips.get(animation["name"])
    if key is None:
        continue
    tracks = {}
    for channel in animation["channels"]:
        i = channel["target"]["node"]
        name = nodes[i]["name"]
        prop = channel["target"]["path"]
        if name in parts and (prop == "rotation" or (parts[name] == "hips" and prop == "translation")):
            sampler = animation["samplers"][channel["sampler"]]
            times = read(sampler["input"]).ravel()
            tracks[(i, prop)] = (times, read(sampler["output"]))
    if not tracks:
        parser.error(f"no mapped tracks in {animation['name']}")
    length = max(float(times[-1]) for times, values in tracks.values())
    count = round(length * 24) + 1
    result = {}
    for (i, prop), (times, values) in tracks.items():
        bone = parts[nodes[i]["name"]]
        orientation = product(facing, global_rotation(i if prop == "rotation" else parents[i]))
        output_track = []
        for t in np.linspace(0.0, length, count):
            value = sample(times, values, t, prop == "rotation")
            if prop == "rotation":
                delta = product(inverse(rotation(i)), value)
                value = product(product(orientation, delta), inverse(orientation))
            else:
                delta = value - np.asarray(nodes[i]["translation"])
                value = product(product(orientation, np.array([*delta, 0.0])), inverse(orientation))[:3]
                bone = "offset"
            output_track.extend(round(float(x), 5) for x in value)
        result[bone] = output_track
    output[key] = {"count": count, "length": round(length, 5), "tracks": result}
args.destination.write_text(json.dumps(output, separators=(",", ":")) + "\n", encoding="utf8")
