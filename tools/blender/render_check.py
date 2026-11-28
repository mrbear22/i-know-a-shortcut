"""Render review sheets of a rigged character .blend: rest T-pose + deformation test poses.

blender -b IN.blend -P tools/blender/render_check.py -- OUT_DIR
"""
import sys
import math
import os
import bpy
from mathutils import Vector, Euler

_a = sys.argv[sys.argv.index("--") + 1:]
out = _a[0]
for n in (_a[1].split(",") if len(_a) > 1 and _a[1] else []):
	if n in bpy.data.objects:
		bpy.data.objects[n].hide_render = True
os.makedirs(out, exist_ok=True)
scene = bpy.context.scene
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "BLENDER_WORKBENCH"):
	try:
		scene.render.engine = eng
		break
	except Exception:
		pass
scene.render.resolution_x = 900
scene.render.resolution_y = 900
scene.render.film_transparent = False
world = bpy.data.worlds.new("W")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.82, 0.9, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
scene.world = world
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = Euler((math.radians(50), 0, math.radians(30)))
scene.collection.objects.link(sun)
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
cam.data.lens = 50
scene.collection.objects.link(cam)
scene.camera = cam
rig = bpy.data.objects["Rig"]
_H = max((o.matrix_world @ v.co).z for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices)
_K = _H / 1.45

def look(pos, target=None):
	target = Vector((0, 0, _H * 0.5)) if target is None else Vector(target)
	cam.location = Vector(pos) * _K * 1.15
	cam.location.z = Vector(pos).z * _K
	d = target - cam.location
	cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

def reset():
	for pb in rig.pose.bones:
		pb.rotation_mode = "XYZ"
		pb.rotation_euler = (0, 0, 0)
		pb.location = (0, 0, 0)

def rot(bone, x=0.0, y=0.0, z=0.0):
	pb = rig.pose.bones[bone]
	pb.rotation_mode = "XYZ"
	pb.rotation_euler = (math.radians(x), math.radians(y), math.radians(z))

def shot(name, pos):
	look(pos)
	bpy.context.view_layer.update()
	scene.render.filepath = os.path.join(out, name + ".png")
	bpy.ops.render.render(write_still=True)

reset()
shot("01_tpose_front", (0, -4.2, 0.85))
shot("02_tpose_side", (4.2, 0, 0.85))
shot("03_tpose_34", (2.9, -3.0, 1.2))
# arms down (relaxed): upper arms swing down around their forward axis
reset()
for s, k in (("L", 1), ("R", -1)):
	rot("upper_arm." + s, 0, 0, 0)
	rig.pose.bones["upper_arm." + s].rotation_mode = "XYZ"
for s, k in (("L", -1), ("R", 1)):
	rig.pose.bones["upper_arm." + s].rotation_euler = (0, 0, 0)
bpy.context.view_layer.update()
# use world-space intent: rotate arms ~75 deg down about the bone's local axis that points forward
for s in ("L", "R"):
	pb = rig.pose.bones["upper_arm." + s]
	pb.rotation_mode = "QUATERNION"
	axis_world = Vector((0, -1 if s == "L" else 1, 0))
	local = (pb.bone.matrix_local.to_3x3().inverted() @ axis_world).normalized()
	from mathutils import Quaternion
	pb.rotation_quaternion = Quaternion(local, math.radians(-72))
	fb = rig.pose.bones["forearm." + s]
	fb.rotation_mode = "QUATERNION"
	fb.rotation_quaternion = Quaternion(local, math.radians(-15))
shot("04_arms_down_front", (0, -4.2, 0.85))
# walk: legs apart, knee bent, arms swing
from mathutils import Quaternion
def wrot(bone, axis, deg):
	pb = rig.pose.bones[bone]
	pb.rotation_mode = "QUATERNION"
	local = (pb.bone.matrix_local.to_3x3().inverted() @ Vector(axis)).normalized()
	pb.rotation_quaternion = Quaternion(local, math.radians(deg)) @ pb.rotation_quaternion
wrot("thigh.L", (1, 0, 0), 35)
wrot("thigh.R", (1, 0, 0), -30)
wrot("shin.R", (1, 0, 0), 40)
shot("05_walk_side", (4.2, 0, 0.85))
shot("06_walk_34", (2.9, -3.0, 1.2))
# crouch + head nod
reset()
wrot("thigh.L", (1, 0, 0), 70)
wrot("thigh.R", (1, 0, 0), 70)
wrot("shin.L", (1, 0, 0), 100)
wrot("shin.R", (1, 0, 0), 100)
rig.pose.bones["root"].location = (0, 0, 0)
wrot("spine", (1, 0, 0), 15)
wrot("head", (1, 0, 0), -15)
for s in ("L", "R"):
	wrot("upper_arm." + s, (0, 0, 1), 70 if s == "L" else -70)
shot("07_crouch_arms_fwd_side", (4.2, 0, 0.7))
print("RENDERED", out)
