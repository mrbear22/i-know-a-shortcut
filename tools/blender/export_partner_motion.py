"""Export rig-independent partner motion curves from the Blender pose controls.

Open art/characters/partner_motion.blend in Blender to edit the keyframes, then
run this script with that file open. Launch Blender without a file to bootstrap
the source when the source does not exist.
"""
from pathlib import Path

import bpy


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art/characters/partner_motion.blend"
EXPORT = ROOT / "assets/characters/partner_motion.tres"
CLIPS = {"throw_load": (1, 31), "throw_drive": (41, 71), "pull": (81, 111)}
CONTROLS = ("Torso pitch twist roll", "Leg compression weight shift stagger")
POSES = (
    (1, (0.00, 0.00, 0.00), (0.00, 0.00, 0.05)),
    (7, (-0.22, 0.17, -0.03), (0.48, 0.16, 0.13)),
    (19, (-0.54, 0.67, -0.12), (1.36, 0.95, 0.19)),
    (31, (-0.77, 0.95, -0.18), (1.75, 1.28, 0.19)),
    (41, (-0.77, 0.95, -0.18), (1.75, 1.28, 0.19)),
    (47, (-0.57, 0.76, -0.14), (1.43, 0.77, 0.19)),
    (55, (-0.03, 0.07, 0.01), (0.64, 0.12, 0.19)),
    (65, (0.46, -0.62, 0.12), (0.12, -0.85, 0.19)),
    (71, (0.59, -0.85, 0.16), (0.00, -1.10, 0.19)),
    (81, (-1.12, 0.10, -0.10), (2.05, 0.00, 0.12)),
    (90, (-0.83, 0.10, -0.06), (1.87, -0.17, 0.12)),
    (100, (-0.13, 0.10, -0.04), (1.17, -0.32, 0.12)),
    (111, (0.26, 0.10, -0.10), (0.55, -0.34, 0.12)),
)


def author_controls():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    scene = bpy.context.scene
    scene.frame_end = 111
    controls = []
    for name in CONTROLS:
        control = bpy.data.objects.new(name, None)
        scene.collection.objects.link(control)
        controls.append(control)
    for frame, torso, stance in POSES:
        for control, value in zip(controls, (torso, stance)):
            control.location = value
            control.keyframe_insert(data_path="location", frame=frame)
    for name, (start, _end) in CLIPS.items():
        scene.timeline_markers.new(name.replace("_", " ").title(), frame=start)
    scene.frame_set(1)
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE))


def vector(value):
    return "Vector3(" + ", ".join(f"{axis:.5f}" for axis in value) + ")"


if not bpy.data.filepath and not SOURCE.exists():
    author_controls()
elif not bpy.data.filepath:
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE))

scene = bpy.context.scene
controls = [bpy.data.objects[name] for name in CONTROLS]
output = ['[gd_resource type="AnimationLibrary" load_steps=4 format=3]']
for name, (start, end) in CLIPS.items():
    frames = range(start, end + 1)
    times = ", ".join(f"{(frame - start) / (end - start):.6f}" for frame in frames)
    transitions = ", ".join("1" for _ in frames)
    tracks = [[], []]
    for frame in frames:
        scene.frame_set(frame)
        for values, control in zip(tracks, controls):
            values.append(vector(control.location))
    output.extend(("", f'[sub_resource type="Animation" id="{name}"]',
                   f'resource_name = "{name}"', "length = 1.0"))
    for index, values in enumerate(tracks):
        prefix = f"tracks/{index}"
        output.extend((f'{prefix}/type = "value"', f'{prefix}/path = NodePath(".:pose_{index}")',
                       f"{prefix}/interp = 1", f"{prefix}/keys = {{",
                       f'"times": PackedFloat32Array({times}),',
                       f'"transitions": PackedFloat32Array({transitions}),', '"update": 0,',
                       '"values": [' + ", ".join(values) + "]", "}"))
output.extend(("", "[resource]", "_data = {"))
output.append(",\n".join(f'&"{name}": SubResource("{name}")' for name in CLIPS))
output.extend(("}", ""))
EXPORT.write_text("\n".join(output), encoding="utf-8")
