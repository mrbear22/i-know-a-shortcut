"""Rig an image-to-3D character (one fused sculpt, arms down) so it deforms cleanly.

blender -b -P tools/blender/rig_generated.py -- IN.glb OUT.blend [--faces 30000] [--height 1.45] [--turn 0] [--atlas-prefix NAME]

Why not plain auto-weights: the generated mesh is not manifold and arms/clothes are fused, so
Blender's bone heat fails or bleeds. We therefore:
 1. decimate the textured mesh and normalise it (feet at 0, front = -Y);
 2. make a watertight voxel proxy and compute bone-heat weights on the proxy;
 3. transfer the weights to the real mesh (nearest surface interpolation);
 4. enforce rigid zones: everything above the neck follows the head 100% (head, hat, bandana knot),
    feet follow feet, the torso band never listens to the thighs.
"""
import sys
import math
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
opts = {"--faces": 30000, "--height": 1.45, "--turn": 0.0, "--neck": 0.58, "--tpose": 0, "--analytic": 0, "--atlas-prefix": ""}
for i, a in enumerate(argv):
	if a in opts and i + 1 < len(argv):
		opts[a] = type(opts[a])(argv[i + 1])

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in scene.objects if o.type == "MESH"]
for o in meshes:
	mw = o.matrix_world.copy()
	o.parent = None
	o.matrix_world = mw
for o in list(scene.objects):
	if o.type != "MESH":
		bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
	o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
	bpy.ops.object.join()
obj = bpy.context.view_layer.objects.active
obj.name = "Explorer"
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
faces = len(obj.data.polygons)
if faces > opts["--faces"]:
	d = obj.modifiers.new("dec", "DECIMATE")
	d.ratio = opts["--faces"] / faces
	d.delimit = {"UV"}          # never collapse across texture seams (smears the baked texture)
	bpy.ops.object.modifier_apply(modifier="dec")
if opts["--turn"]:
	obj.rotation_euler = (0, 0, math.radians(opts["--turn"]))
	bpy.ops.object.transform_apply(rotation=True)
vs = [v.co for v in obj.data.vertices]
mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
H = opts["--height"]
s = H / (mx.z - mn.z)
c = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
for v in obj.data.vertices:
	v.co = (v.co - c) * s
obj.data.update()
# drop debris from neighbouring figures on the sheet: the character is symmetric, so anything
# reaching further sideways than the opposite hand does is not part of it
import bmesh
xs_l = sorted(v.co.x for v in obj.data.vertices if v.co.x > 0)
xs_r = sorted(-v.co.x for v in obj.data.vertices if v.co.x < 0)
lim = min(xs_l[int(len(xs_l) * 0.999)], xs_r[int(len(xs_r) * 0.999)]) + 0.03
bm = bmesh.new()
bm.from_mesh(obj.data)
kill = [v for v in bm.verts if abs(v.co.x) > lim]
bmesh.ops.delete(bm, geom=kill, context="VERTS")
bm.to_mesh(obj.data)
bm.free()
print("debris trimmed", len(kill), "limit", lim)
bpy.ops.object.shade_smooth()
for index, img in enumerate(bpy.data.images):
	if opts["--atlas-prefix"]:
		img.name = f'{opts["--atlas-prefix"]}_{index}'
	if img.size[0] > 1024:
		img.scale(1024, 1024)
		img.pack()

# ---- measure the silhouette at a few heights to place joints on THIS body
def half_width(z0, z1, side):
	xs = [v.co.x for v in obj.data.vertices if z0 < v.co.z < z1 and (v.co.x > 0) == (side > 0)]
	return max(abs(x) for x in xs) if xs else 0.2

W = max(half_width(0.3 * H, 0.5 * H, 1), half_width(0.3 * H, 0.5 * H, -1))
NECK = opts["--neck"] * H   # head (+hat) starts here
TPOSE = bool(opts["--tpose"])
if TPOSE:
	# measure the arms on the actual mesh: torso edge, arm height, fingertip reach
	waist_top = min(0.45 * H, NECK - 0.155 * H)
	band = [v.co for v in obj.data.vertices if 0.23 * H < v.co.z < waist_top]
	if not band:
		raise RuntimeError("Cannot identify a torso below the arms in this T-pose")
	TORSO = max(abs(p.x) for p in band)
	arm_pts = [v.co for v in obj.data.vertices if abs(v.co.x) > TORSO + 0.05 and v.co.z > 0.35 * H and v.co.z < 0.85 * H]
	if not arm_pts:
		raise RuntimeError("No arm landmarks found. Check that the model has a front-facing T-pose.")
	REACH = max(abs(p.x) for p in arm_pts)
	ARM_Z = sum(p.z for p in arm_pts) / len(arm_pts)
	# debris check in the arm zone: arms are thin, nothing there should be far off the arm axis in depth
	import bmesh
	arm_y = sorted(p.y for p in arm_pts if abs(p.x) > (TORSO + REACH) * 0.5) or sorted(p.y for p in arm_pts)
	my = arm_y[len(arm_y) // 2]
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	kill = [v for v in bm.verts if abs(v.co.x) > TORSO * 1.1 and abs(v.co.y - my) > 0.2]
	bmesh.ops.delete(bm, geom=kill, context="VERTS")
	bm.to_mesh(obj.data)
	bm.free()
	print("arm-zone debris", len(kill))
	CROTCH = 0.2 * H
	zz = 0.45 * H
	while zz > 0.05 * H:
		bpy.context.view_layer.update()
		hit = obj.ray_cast(Vector((0.0, -3.0, zz)), Vector((0, 1, 0)))[0]
		if not hit:
			CROTCH = zz
			break
		zz -= 0.005
	if opts["--neck"] <= 0.0:
		# neck = narrowest slice between the arms and the head
		best = (1e9, ARM_Z)
		z = ARM_Z + 0.07 * H
		while z < ARM_Z + 0.3 * H:
			xs = [abs(v.co.x) for v in obj.data.vertices if abs(v.co.z - z) < 0.006 * H]
			if xs and max(xs) < best[0]:
				best = (max(xs), z)
			z += 0.005 * H
		NECK = best[1]
	print("tpose torso", TORSO, "reach", REACH, "arm z", ARM_Z, "crotch", CROTCH, "neck", NECK)
print("H", H, "halfW", W)

# ---- armature fitted to the arms-down pose of the art
arm = bpy.data.armatures.new("Rig")
rig = bpy.data.objects.new("Rig", arm)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.edit_bones

def B(n, h, t, p=None, con=False):
	b = eb.new(n)
	b.head = Vector(h)
	b.tail = Vector(t)
	if p:
		b.parent = eb[p]
		b.use_connect = con
	return b

B("root", (0, 0, 0), (0, 0, 0.1 * H))
B("hips", (0, 0, 0.24 * H), (0, 0, 0.34 * H), "root")
B("spine", (0, 0, 0.34 * H), (0, 0, 0.46 * H), "hips", True)
B("chest", (0, 0, 0.46 * H), (0, 0, NECK), "spine", True)
B("head", (0, 0, NECK), (0, 0, H), "chest", True)
for side, k in (("L", 1), ("R", -1)):
	if TPOSE:
		sh = TORSO * 0.8
		el = sh + (REACH - sh) * 0.45
		wr = sh + (REACH - sh) * 0.8
		B("shoulder." + side, (0, 0, ARM_Z), (k * sh, 0, ARM_Z), "chest")
		B("upper_arm." + side, (k * sh, 0, ARM_Z), (k * el, 0, ARM_Z), "shoulder." + side, True)
		B("forearm." + side, (k * el, 0, ARM_Z), (k * wr, 0, ARM_Z), "upper_arm." + side, True)
		B("hand." + side, (k * wr, 0, ARM_Z), (k * REACH, 0, ARM_Z), "forearm." + side, True)
	else:
		sx = W * 0.78
		B("shoulder." + side, (0, 0, 0.52 * H), (k * sx * 0.75, 0, 0.53 * H), "chest")
		B("upper_arm." + side, (k * sx * 0.75, 0, 0.53 * H), (k * sx * 0.95, -0.02, 0.42 * H), "shoulder." + side, True)
		B("forearm." + side, (k * sx * 0.95, -0.02, 0.42 * H), (k * sx * 1.0, -0.04, 0.33 * H), "upper_arm." + side, True)
		B("hand." + side, (k * sx * 1.0, -0.04, 0.33 * H), (k * sx * 1.0, -0.06, 0.26 * H), "forearm." + side, True)
	lx = (TORSO * 0.45) if TPOSE else W * 0.42
	hipz = (CROTCH + 0.04 * H) if TPOSE else 0.24 * H
	kneez = (hipz * 0.5) if TPOSE else 0.13 * H
	B("thigh." + side, (k * lx, 0, hipz), (k * lx, -0.01, kneez), "hips")
	B("shin." + side, (k * lx, -0.01, kneez), (k * lx, 0.0, 0.045 * H), "thigh." + side, True)
	B("foot." + side, (k * lx, 0.0, 0.045 * H), (k * lx, -0.12, 0.02 * H), "shin." + side, True)
bpy.ops.object.mode_set(mode="OBJECT")

if opts["--analytic"] and TPOSE:
	def ss(a, b, x):
		t = max(0.0, min(1.0, (x - a) / (b - a)))
		return t * t * (3 - 2 * t)
	for b in arm.bones:
		obj.vertex_groups.new(name=b.name)
	Gs = {g.name: g for g in obj.vertex_groups}
	sh_x = TORSO * 0.8
	el_x = sh_x + (REACH - sh_x) * 0.45
	wr_x = sh_x + (REACH - sh_x) * 0.8
	hipz = CROTCH + 0.04 * H
	kneez = hipz * 0.5
	head_half_width = max(half_width(0.82 * H, 0.92 * H, side) for side in (-1, 1))
	neck_width = max(head_half_width + 0.015, TORSO * 0.83)
	for v in obj.data.vertices:
		p = v.co
		side = "L" if p.x > 0 else "R"
		ax = abs(p.x)
		w = {}
		# torso chain by height
		t_sp = ss(0.30 * H, 0.38 * H, p.z)
		t_ch = ss(0.44 * H, 0.52 * H, p.z)
		w["hips"] = 1 - t_sp
		w["spine"] = t_sp * (1 - t_ch)
		w["chest"] = t_sp * t_ch
		# arm: blend in past the torso edge (only near arm height)
		near_arm = 1.0 - ss(0.10 * H, 0.16 * H, abs(p.z - ARM_Z))
		a = ss(TORSO * 0.82, TORSO * 1.05, ax) * (near_arm if ax < TORSO * 1.15 else 1.0)
		if a > 0:
			e = ss(el_x - 0.03, el_x + 0.03, ax)
			h = ss(wr_x - 0.03, wr_x + 0.03, ax)
			for n in w:
				w[n] *= (1 - a)
			w["upper_arm." + side] = a * (1 - e)
			w["forearm." + side] = a * e * (1 - h)
			w["hand." + side] = a * h
		# legs below the crotch, blending through the hip
		l = 1 - ss(CROTCH - 0.01 * H, hipz + 0.01 * H, p.z)
		if l > 0 and ax > 0.005:
			kn = 1 - ss(kneez - 0.03 * H, kneez + 0.03 * H, p.z)
			ft = 1 - ss(0.04 * H, 0.08 * H, p.z)
			for n in list(w):
				w[n] *= (1 - l)
			w["thigh." + side] = w.get("thigh." + side, 0) + l * (1 - kn)
			w["shin." + side] = l * kn * (1 - ft)
			w["foot." + side] = l * kn * ft
		# head
		hd = ss(NECK - 0.03 * H, NECK + 0.03 * H, p.z)
		# On short, large-headed bodies the shoulder can overlap the neck's
		# height. Limit the neck blend to its central footprint at that level.
		outside_neck = ss(neck_width, neck_width + 0.065 * H, ax)
		hd *= 1 - outside_neck * (1 - ss(ARM_Z + 0.065 * H, ARM_Z + 0.11 * H, p.z))
		if hd > 0:
			for n in list(w):
				w[n] *= (1 - hd)
			w["head"] = hd
		tot = sum(w.values()) or 1.0
		for n, x in w.items():
			if x > 1e-4:
				Gs[n].add([v.index], x / tot, "REPLACE")
	obj.parent = rig
	mm = obj.modifiers.new("Rig", "ARMATURE")
	mm.object = rig
	bpy.ops.wm.save_as_mainfile(filepath=OUT)
	print("RIGGED analytic", OUT)
	raise SystemExit
# ---- watertight proxy + bone heat
proxy = obj.copy()
proxy.data = obj.data.copy()
proxy.name = "Proxy"
scene.collection.objects.link(proxy)
proxy.data.remesh_voxel_size = 0.012
bpy.context.view_layer.objects.active = proxy
for o in scene.objects:
	o.select_set(o == proxy)
bpy.ops.object.voxel_remesh()
bpy.ops.object.select_all(action="DESELECT")
proxy.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
print("proxy groups", len(proxy.vertex_groups))

# ---- transfer to the real mesh
for gname in [b.name for b in arm.bones]:
	if gname not in obj.vertex_groups:
		obj.vertex_groups.new(name=gname)
dt = obj.modifiers.new("DT", "DATA_TRANSFER")
dt.object = proxy
dt.use_vert_data = True
dt.data_types_verts = {"VGROUP_WEIGHTS"}
dt.vert_mapping = "POLYINTERP_NEAREST"
dt.layers_vgroup_select_src = "ALL"
dt.layers_vgroup_select_dst = "NAME"
bpy.context.view_layer.objects.active = obj
for o in scene.objects:
	o.select_set(o == obj)
bpy.ops.object.modifier_apply(modifier="DT")
bpy.data.objects.remove(proxy, do_unlink=True)

# ---- rigid zones and clean-up
for gname in [b.name for b in arm.bones]:     # bones the heat solver skipped still need groups
	if gname not in obj.vertex_groups:
		obj.vertex_groups.new(name=gname)
G = {g.name: g for g in obj.vertex_groups}
for v in obj.data.vertices:
	z = v.co.z
	ws = {G_name: 0.0 for G_name in G}
	for ge in v.groups:
		ws[obj.vertex_groups[ge.group].name] = ge.weight
	if z > NECK + 0.03 * H:
		ws = {n: 0.0 for n in ws}
		ws["head"] = 1.0
	elif z > NECK - 0.03 * H:          # soft neck seam (bandana bottom)
		t = (z - (NECK - 0.03 * H)) / (0.06 * H)
		ws = {n: 0.0 for n in ws}
		ws["head"] = t
		ws["chest"] = 1.0 - t
	else:
		for n in list(ws):
			if n.startswith("thigh") and z > 0.27 * H:
				ws[n] = 0.0               # thighs never pull the shirt/belt
			if n.startswith(("upper_arm", "forearm", "hand")) and abs(v.co.x) < (TORSO * 0.75 if TPOSE else W * 0.55):
				ws[n] *= 0.25             # arms barely touch the torso surface
			if n == "root":
				ws[n] = 0.0
		if z < 0.06 * H:
			side = "L" if v.co.x > 0 else "R"
			ws = {n: 0.0 for n in ws}
			ws["foot." + side] = 0.6
			ws["shin." + side] = 0.4
	tot = sum(ws.values())
	if tot <= 0.0:
		ws["hips"] = tot = 1.0
	for n, w in ws.items():
		if w > 0.0:
			G[n].add([v.index], w / tot, "REPLACE")
		else:
			G[n].remove([v.index])
obj.parent = rig
m = obj.modifiers.new("Rig", "ARMATURE")
m.object = rig
bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("RIGGED", OUT)
