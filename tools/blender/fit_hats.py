"""Fit generated hats onto a rigged base and bind them to the head bone.

blender -b BASE.blend -P tools/blender/fit_hats.py -- OUT.blend name=path.glb [name=path.glb ...]
Per-hat tweaks: name=path.glb@sink,widen  (sink: how deep it sits, fraction of head height; widen: crown/head ratio)
"""
import sys
import bpy
import bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]
HATS = []
for a in argv[1:]:
	name, rest = a.split("=", 1)
	path, _, tw = rest.partition("@")
	sink, widen, rot = (0.32, 1.12, 0.0)
	if tw:
		vals = [float(x) for x in tw.split(",")]
		sink, widen = vals[0], vals[1]
		rot = vals[2] if len(vals) > 2 else 0.0
	HATS.append((name, path, sink, widen, rot))

scene = bpy.context.scene
body = next(o for o in scene.objects if o.type == "MESH" and o.parent and o.parent.type == "ARMATURE")
rig = body.parent
head_bone = rig.data.bones["head"]
NECK_Z = head_bone.head_local.z
hv = [v.co for v in body.data.vertices if v.co.z > NECK_Z + 0.02]
TOP = max(p.z for p in hv)
HEAD_H = TOP - NECK_Z
band = sorted(abs(p.x) for p in hv if NECK_Z + 0.3 * HEAD_H < p.z < TOP - 0.15 * HEAD_H)
HEAD_W = band[int(len(band) * 0.97)] * 2     # widest part of the skull (ignores ear tips)
CX = sum(p.x for p in hv) / len(hv)
CY = sum(p.y for p in hv) / len(hv)
BROW = 0.36
print("head top", TOP, "height", HEAD_H, "width", HEAD_W)

import math
for name, path, sink, widen, rot in HATS:
	before = set(scene.objects)
	bpy.ops.import_scene.gltf(filepath=path)
	new = [o for o in scene.objects if o not in before]
	meshes = [o for o in new if o.type == "MESH"]
	for o in meshes:
		mw = o.matrix_world.copy()
		o.parent = None
		o.matrix_world = mw
	for o in new:
		if o.type != "MESH":
			bpy.data.objects.remove(o, do_unlink=True)
	bpy.ops.object.select_all(action="DESELECT")
	for o in meshes:
		o.select_set(True)
	bpy.context.view_layer.objects.active = meshes[0]
	if len(meshes) > 1:
		bpy.ops.object.join()
	hat = bpy.context.view_layer.objects.active
	if rot:
		hat.rotation_euler = (0, 0, math.radians(rot))
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	f = len(hat.data.polygons)
	if f > 8000:
		d = hat.modifiers.new("d", "DECIMATE")
		d.ratio = 8000 / f
		bpy.ops.object.modifier_apply(modifier="d")
	vs = [v.co for v in hat.data.vertices]
	zmin = min(p.z for p in vs)
	zmax = max(p.z for p in vs)
	h = zmax - zmin
	crown = [p for p in vs if zmin + 0.45 * h < p.z < zmin + 0.8 * h]
	cw = (max(p.x for p in crown) - min(p.x for p in crown)) if crown else h
	cxh = (max(p.x for p in vs) + min(p.x for p in vs)) / 2
	cyh = (max(p.y for p in vs) + min(p.y for p in vs)) / 2
	s = HEAD_W * widen / cw
	base_z = TOP - sink * HEAD_H
	for v in hat.data.vertices:
		v.co = Vector(((v.co.x - cxh) * s + CX, (v.co.y - cyh) * s + CY, (v.co.z - zmin) * s + base_z))
	hat.data.update()
	# seat it: the underside at the centre of the crown goes below the top of the head
	ok, loc, n, i = hat.ray_cast(Vector((CX, CY, base_z - 5.0)), Vector((0, 0, 1)))
	if ok:
		zlo = min(v.co.z for v in hat.data.vertices)
		zhi = max(v.co.z for v in hat.data.vertices)
		if loc.z > zlo + 0.35 * (zhi - zlo):
			# open shell: inner roof on the scalp, rim just above the brows (squash height to fit)
			roof_t = TOP + 0.015
			rim_t = TOP - BROW * HEAD_H
			k = max(0.85, min(1.2, (roof_t - rim_t) / max(loc.z - zlo, 1e-4)))
			for v in hat.data.vertices:
				v.co.z = rim_t + (v.co.z - zlo) * k
		else:
			dz = (TOP - sink * HEAD_H) - loc.z   # solid hat: the head disappears into it
			for v in hat.data.vertices:
				v.co.z += dz
		hat.data.update()
	bpy.ops.object.shade_smooth()
	for img in bpy.data.images:
		if img.size[0] > 1024:
			img.scale(1024, 1024)
			img.pack()
	hat.name = name
	hat.data.name = name
	g = hat.vertex_groups.new(name="head")
	g.add([v.index for v in hat.data.vertices], 1.0, "REPLACE")
	hat.parent = rig
	m = hat.modifiers.new("Rig", "ARMATURE")
	m.object = rig
	print("fitted", name, "scale", s, "crown", cw)

bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("SAVED", OUT)
