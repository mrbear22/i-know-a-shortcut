"""Build the editable binoculars from the downloaded model and export them for Godot.

The source (art/items/binoculars_source.glb) carries a neck strap with its lugs, the band
that holds it round the body, and two lens caps on tethers. They are dropped here, the
rest is turned so the objective lenses face Godot's forward (-Z), scaled for the big toy
hands, and given a fist socket on each barrel.
"""

from pathlib import Path

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
WIDTH = 0.34


def bounds(objects):
	points = [o.matrix_world @ Vector(corner) for o in objects for corner in o.bound_box]
	low = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
	high = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
	return low, high


def strap_part(obj):
	low, high = bounds([obj])
	# The band round the body lies in a thin slice across the barrels, the strap loop and
	# its lugs hang under that slice, and the lens caps with their tethers hang lowest.
	band = low.y >= -0.26 and high.y <= 0.03
	hanging = high.z < -0.35
	loop = low.z < -0.53 and low.y > -0.45 and high.y < 0.25
	return band or hanging or loop


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(ROOT / "art/items/binoculars_source.glb"))
model = next(o for o in bpy.context.scene.objects if o.type == "MESH")
bpy.context.view_layer.objects.active = model
model.select_set(True)
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.separate(type="LOOSE")
bpy.ops.object.mode_set(mode="OBJECT")
parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for part in [p for p in parts if strap_part(p)]:
	bpy.data.objects.remove(part)
for empty in [o for o in bpy.context.scene.objects if o.type == "EMPTY"]:
	bpy.data.objects.remove(empty)
parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")
for part in parts:
	part.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
body = bpy.context.view_layer.objects.active
body.name = "Binoculars"

# The source looks along -Y through its objectives; Godot's forward is Blender's +Y.
low, high = bounds([body])
scale = WIDTH / (high.x - low.x)
# The objective hoods of the source are centred 0.58 of the half width out, at height 0.
barrel = Vector((0.58 * WIDTH * 0.5, 0.0, -(low.z + high.z) * 0.5 * scale))
body.matrix_world = Matrix.Rotation(3.141592653589793, 4, "Z") @ Matrix.Scale(scale, 4) @ Matrix.Translation(-(low + high) * 0.5)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.shade_smooth_by_angle()
low, high = bounds([body])
print("BINOCULARS SIZE", tuple(round(v, 4) for v in high - low))

# Each fist closes round its barrel from the outside, the forearm coming up from below:
# the thumb runs back along the barrel to the eyepiece (-Y here, +Z in Godot) and the
# back of the hand faces out and a little down. glTF turns a node's local axes with the
# scene, so Godot's X is the X column here and Godot's Z the negated Y column.
for name, side in (("GripRight", 1.0), ("GripLeft", -1.0)):
	thumb = Vector((0.0, -1.0, 0.0))
	back = Vector((side, 0.0, -0.2))
	back = (back - thumb * back.dot(thumb)).normalized()
	socket = bpy.data.objects.new(name, None)
	bpy.context.collection.objects.link(socket)
	frame = Matrix((thumb, -back, thumb.cross(-back))).transposed().to_4x4()
	socket.matrix_world = Matrix.Translation((side * barrel.x, -(high.y - low.y) * 0.05, barrel.z)) @ frame

bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "art/items/binoculars.blend"))
bpy.ops.export_scene.gltf(filepath=str(ROOT / "assets/items/binoculars.glb"), export_format="GLB")
