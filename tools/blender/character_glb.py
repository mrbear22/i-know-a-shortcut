"""Keep embedded texture names stable across character exports and Godot imports."""

import json
import struct
from pathlib import Path


TEXTURE_NAMES = {
    "Ноги · Шкіра": "legs_skin",
    "Ноги · Roughness і Metallic": "legs_orm",
    "Шорти · Тканина": "shorts_fabric",
    "Шорти · Roughness і Metallic": "shorts_orm",
}


def standardize_textures(path):
    path = Path(path)
    original = path.read_bytes()
    magic, version, size, json_size, kind = struct.unpack_from("<4sIII4s", original)
    if (magic, version, size, kind) != (b"glTF", 2, len(original), b"JSON"):
        raise ValueError(f"Invalid GLB: {path}")
    body = json.loads(original[20:20 + json_size])
    changed = False
    for image in body.get("images", []):
        name = image.get("name", "")
        if name in TEXTURE_NAMES:
            image["name"] = TEXTURE_NAMES[name]
            changed = True
    if changed:
        encoded = json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        encoded += b" " * (-len(encoded) % 4)
        remaining = original[20 + json_size:]
        header = struct.pack("<4sIII4s", magic, version, 20 + len(encoded) + len(remaining), len(encoded), kind)
        temporary = path.with_suffix(".glb.tmp")
        temporary.write_bytes(header + encoded + remaining)
        temporary.replace(path)
