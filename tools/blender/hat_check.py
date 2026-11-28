"""Render a character .blend once per hat (3/4 view) to check fitting.
blender -b IN.blend -P tools/blender/hat_check.py -- OUT_PREFIX"""
import sys, math, bpy
from mathutils import Vector, Euler
out = sys.argv[sys.argv.index("--") + 1]
sc = bpy.context.scene
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
	try:
		sc.render.engine = eng
		break
	except Exception:
		pass
sc.render.resolution_x = 500
sc.render.resolution_y = 560
w = bpy.data.worlds.new("W"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.82, 0.9, 1)
sc.world = w
sun = bpy.data.objects.new("S", bpy.data.lights.new("S", "SUN")); sun.data.energy = 3.5
sun.rotation_euler = Euler((math.radians(50), 0, math.radians(30))); sc.collection.objects.link(sun)
cam = bpy.data.objects.new("C", bpy.data.cameras.new("C")); sc.collection.objects.link(cam); sc.camera = cam
hats = [o for o in bpy.data.objects if o.name.startswith("Hat_")]
H = max((o.matrix_world @ v.co).z for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("Hat_") for v in o.data.vertices)
tgt = Vector((0, 0, H * 0.78))
cam.location = Vector((1.4, -2.2, H * 0.95)) * (H / 1.5)
cam.location.z = H * 0.95
cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
cam.data.lens = 60
views = {"34": cam.location.copy(), "front": Vector((0, -3.2 * H / 1.5, H * 0.85))}
for h in hats:
	for o in hats:
		o.hide_render = o != h
	for vn, pos in views.items():
		cam.location = pos
		cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
		sc.render.filepath = "%s_%s_%s.png" % (out, h.name, vn)
		bpy.ops.render.render(write_still=True)
