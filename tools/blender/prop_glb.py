"""Clean a generated prop for the game: join, decimate, centre, scale, optional yaw, export.
blender -b -P tools/blender/prop_glb.py -- IN.glb OUT.glb --size 0.34 --faces 6000 --yaw 0 [--preview PNG_PREFIX]"""
import sys, math, bpy
from mathutils import Vector, Euler
a = sys.argv[sys.argv.index("--") + 1:]
SRC, DST = a[0], a[1]
o = {"--size": 0.34, "--faces": 6000.0, "--yaw": 0.0, "--preview": ""}
for i, x in enumerate(a):
	if x in o and i + 1 < len(a):
		o[x] = type(o[x])(a[i + 1])
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)
ms = [x for x in sc.objects if x.type == "MESH"]
for m in ms:
	w = m.matrix_world.copy(); m.parent = None; m.matrix_world = w
for x in list(sc.objects):
	if x.type != "MESH":
		bpy.data.objects.remove(x, do_unlink=True)
for m in ms:
	m.select_set(True)
bpy.context.view_layer.objects.active = ms[0]
if len(ms) > 1:
	bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active
ob.rotation_euler = (0, 0, math.radians(o["--yaw"]))
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
f = len(ob.data.polygons)
if f > o["--faces"]:
	d = ob.modifiers.new("d", "DECIMATE"); d.ratio = o["--faces"] / f; d.delimit = {"UV"}
	bpy.ops.object.modifier_apply(modifier="d")
vs = [v.co for v in ob.data.vertices]
mn = Vector((min(p.x for p in vs), min(p.y for p in vs), min(p.z for p in vs)))
mx = Vector((max(p.x for p in vs), max(p.y for p in vs), max(p.z for p in vs)))
c = (mn + mx) / 2
s = o["--size"] / max(mx - mn)
for v in ob.data.vertices:
	v.co = (v.co - c) * s
ob.data.update()
bpy.ops.object.shade_smooth()
for img in bpy.data.images:
	if img.size[0] > 1024:
		img.scale(1024, 1024); img.pack()
print("dims", (mx - mn) * s, "faces", len(ob.data.polygons))
if o["--preview"]:
	for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
		try:
			sc.render.engine = eng; break
		except Exception:
			pass
	sc.render.resolution_x = sc.render.resolution_y = 400
	wd = bpy.data.worlds.new("w"); wd.use_nodes = True; wd.node_tree.nodes["Background"].inputs[1].default_value = 1.5; sc.world = wd
	cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
	for n, p in (("top", Vector((0, 0, 1.2))), ("front", Vector((0, -1.2, 0))), ("side", Vector((1.2, 0, 0)))):
		cam.location = p
		cam.rotation_euler = (-p).to_track_quat("-Z", "Y" if n != "top" else "Y").to_euler()
		sc.render.filepath = o["--preview"] + n + ".png"
		bpy.ops.render.render(write_still=True)
ob.name = "Prop"
bpy.ops.export_scene.gltf(filepath=DST, export_format="GLB", export_yup=True)
print("EXPORTED", DST)
