"""Clothing layers for the base body (same rig, so everything bends with the body).

blender -b art/characters/base_body.blend -P tools/blender/clothes.py -- OUT.blend [OUT.glb]

Fitted garments (shirt, vest, shorts, pants, boots, bandana wrap) are cut out of a copy of the
body, so they inherit the exact skin weights, then pushed outward and given thickness.
Rigid pieces (hats, bandana flap/knot, belt, pockets, glasses) are bound 100% to one bone.
Every item is its own object named after its wardrobe id; the game toggles and tints them.
Front = -Y, up = +Z.
"""
import sys
import math
import bpy
import bmesh
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
OUT_BLEND = argv[0]
OUT_GLB = argv[1] if len(argv) > 1 else ""

scene = bpy.context.scene
body = bpy.data.objects["Body"]
_skin = bpy.data.materials["Skin"].node_tree.nodes["Principled BSDF"]
_skin.inputs["Base Color"].default_value = (0.82, 0.42, 0.26, 1.0)   # warm peach (linear)
_skin.inputs["Roughness"].default_value = 0.55
rig = bpy.data.objects["Rig"]
HEAD_C = Vector((0.0, -0.01, 1.09))
HEAD_TOP = 1.40

def material(name, rgb, rough=0.75):
	m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
	bsdf.inputs["Roughness"].default_value = rough
	return m

def srgb(h):
	h = h.lstrip("#")
	c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
	return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)

def bind(obj, weights):
	"""Rigid binding: weights = {bone: w}."""
	for b, w in weights.items():
		g = obj.vertex_groups.get(b) or obj.vertex_groups.new(name=b)
		g.add([v.index for v in obj.data.vertices], w, "REPLACE")
	obj.parent = rig
	m = obj.modifiers.new("Rig", "ARMATURE")
	m.object = rig

def finish(obj, name, mat, smooth=True):
	obj.name = name
	obj.data.name = name
	obj.data.materials.clear()
	obj.data.materials.append(mat)
	if smooth:
		for p in obj.data.polygons:
			p.use_smooth = True

# ------------------------------------------------------------------ fitted garments from the body
def cut(name, keep, push, thick, mat, extra=None, bone=None, min_w=0.5):
	"""Copy the body, keep faces whose centre passes keep(Vector), push outward, add thickness."""
	me = body.data.copy()
	obj = bpy.data.objects.new(name, me)
	scene.collection.objects.link(obj)
	bm = bmesh.new()
	bm.from_mesh(me)
	eye_slots = {i for i, m in enumerate(me.materials) if m and m.name.startswith("Eye")}
	dl = bm.verts.layers.deform.active
	gi = body.vertex_groups[bone].index if bone else -1
	def bone_ok(f):
		return gi < 0 or all(v[dl].get(gi, 0.0) >= min_w for v in f.verts)
	kill = [f for f in bm.faces if f.material_index in eye_slots or not keep(f.calc_center_median()) or not bone_ok(f)]
	bmesh.ops.delete(bm, geom=kill, context="FACES")
	bm.normal_update()
	for v in bm.verts:
		v.co += v.normal * push
		if extra:
			extra(v)
	bm.to_mesh(me)
	bm.free()
	sol = obj.modifiers.new("Thick", "SOLIDIFY")
	sol.thickness = thick
	sol.offset = -1.0
	sol.use_rim = True
	sm = obj.modifiers.new("Smooth", "CORRECTIVE_SMOOTH")
	sm.iterations = 3
	bpy.context.view_layer.objects.active = obj
	for o in scene.objects:
		o.select_set(o == obj)
	bpy.ops.object.modifier_apply(modifier="Thick")
	bpy.ops.object.modifier_apply(modifier="Smooth")
	obj.parent = rig
	arm = obj.modifiers.new("Rig", "ARMATURE")
	arm.object = rig
	finish(obj, name, mat)
	return obj

M = {
	"shirt": material("Shirt", srgb("d8c69c")),
	"vest": material("Vest", srgb("5d6b3a")),
	"shorts": material("Shorts", srgb("5f7340")),
	"pants": material("Pants", srgb("34394a")),
	"boots": material("Boots", srgb("5b3a22"), 0.6),
	"sole": material("Sole", srgb("2e2218"), 0.8),
	"bandana": material("Bandana", srgb("c8322e"), 0.85),
	"leather": material("Leather", srgb("5a3e26"), 0.55),
	"brass": material("Brass", srgb("c9a95b"), 0.4),
	"hat_pith": material("HatPith", srgb("dcc58c")),
	"hat_band": material("HatBand", srgb("6b4a2b")),
	"hat_ranger": material("HatRanger", srgb("8a5a3b")),
	"hat_bucket": material("HatBucket", srgb("6e7d45")),
	"hat_cap": material("HatCap", srgb("d9393b")),
	"cap_back": material("CapBack", srgb("f4f0e6")),
	"glasses": material("Glasses", srgb("f2c21b"), 0.3),
	"lens": material("Lens", srgb("15151a"), 0.1),
}

def torso(c):
	return 0.37 < c.z < 0.82 and abs(c.x) < 0.33
def sleeves(c):
	return 0.37 < c.z < 0.82 and abs(c.x) < 0.38
cut("Shirt", sleeves, 0.012, 0.012, M["shirt"])
def vest_keep(c):
	return 0.40 < c.z < 0.80 and abs(c.x) < 0.30 and not (c.y < 0 and abs(c.x) < 0.045)
cut("Vest", vest_keep, 0.03, 0.014, M["vest"])
def shorts_keep(c):
	return 0.21 < c.z < 0.48 and abs(c.x) < 0.33
def flare(v):
	if v.co.z < 0.27:
		d = Vector((v.co.x - math.copysign(0.135, v.co.x), v.co.y, 0))
		if d.length > 0.001:
			v.co += d.normalized() * 0.018
cut("Shorts", shorts_keep, 0.02, 0.014, M["shorts"], flare)
def pants_keep(c):
	return 0.12 < c.z < 0.48 and abs(c.x) < 0.33
cut("Pants", pants_keep, 0.02, 0.014, M["pants"])
def boots_keep(c):
	return c.z < 0.155
def boot_shape(v):
	v.co.z = max(v.co.z, -0.005)
cut("Boots", boots_keep, 0.026, 0.016, M["boots"], boot_shape)
def wrap_keep(c):
	return 0.8 < c.z < 1.06
cut("Bandana", wrap_keep, 0.018, 0.012, M["bandana"], bone="head", min_w=0.6)

# ------------------------------------------------------------------ rigid pieces
def add_obj(name, mesh_fn, mat, weights):
	mesh_fn()
	o = bpy.context.active_object
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	bpy.ops.object.shade_smooth()
	finish(o, name, mat)
	bind(o, weights)
	return o

def join(objs, name):
	bpy.ops.object.select_all(action="DESELECT")
	for o in objs:
		o.select_set(True)
	bpy.context.view_layer.objects.active = objs[0]
	bpy.ops.object.join()
	o = bpy.context.active_object
	o.name = name
	return o

def surface_y(x, z, obj_name="Shirt"):
	"""Front surface (most -Y hit) of an object at (x, z)."""
	obj = bpy.data.objects[obj_name]
	ok, loc, n, i = obj.ray_cast(Vector((x, -2.0, z)), Vector((0, 1, 0)))
	return loc.y if ok else -0.25

def sub_smooth(o, lvl=2):
	m = o.modifiers.new("S", "SUBSURF")
	m.levels = lvl
	bpy.context.view_layer.objects.active = o
	bpy.ops.object.modifier_apply(modifier="S")

def rigid(name, parts, weights):
	"""parts: [(fn, mat)], joined into one object bound to weights."""
	objs = []
	for fn, mat in parts:
		fn()
		o = bpy.context.active_object
		bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
		bpy.ops.object.shade_smooth()
		o.data.materials.clear()
		o.data.materials.append(mat)
		objs.append(o)
	o = join(objs, name)
	bind(o, weights)
	return o

def cyl(r1, r2, h, z, y=0.0, x=0.0, verts=48, sx=1.0, sy=1.0, rot=(0, 0, 0)):
	def f():
		bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=h, location=(x, y, z), rotation=rot)
		o = bpy.context.active_object
		o.scale = (sx, sy, 1.0)
		bpy.ops.object.transform_apply(scale=True)
		bev = o.modifiers.new("B", "BEVEL")
		bev.width = min(h, 0.02) * 0.45
		bev.segments = 3
		bpy.ops.object.modifier_apply(modifier="B")
	return f

def dome(rx, ry, rz, z, y=0.0, cut_below=0.0):
	def f():
		bpy.ops.mesh.primitive_uv_sphere_add(radius=1.0, location=(0, 0, 0), segments=48, ring_count=24)
		o = bpy.context.active_object
		bm = bmesh.new()
		bm.from_mesh(o.data)
		bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < cut_below - 0.001], context="VERTS")
		bm.to_mesh(o.data)
		bm.free()
		o.scale = (rx, ry, rz)
		o.location = (0, y, z)
	return f

def blob(r, loc, scale=(1, 1, 1)):
	def f():
		bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=24, ring_count=12)
		o = bpy.context.active_object
		o.scale = scale
	return f

def box(size, loc, rot=(0, 0, 0)):
	def f():
		bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
		o = bpy.context.active_object
		o.scale = size
		bpy.ops.object.transform_apply(scale=True)
		bev = o.modifiers.new("B", "BEVEL")
		bev.width = min(size) * 0.3
		bev.segments = 3
		bpy.ops.object.modifier_apply(modifier="B")
	return f

HEAD = {"head": 1.0}
BAND_Z = 1.28
# pith helmet: dome + wide brim + band + buckle + top button
rigid("Hat_pith", [
	(dome(0.41, 0.385, 0.27, BAND_Z, -0.01), M["hat_pith"]),
	(cyl(0.60, 0.56, 0.04, BAND_Z - 0.01, -0.01, sx=1.0, sy=0.95), M["hat_pith"]),
	(cyl(0.415, 0.415, 0.07, BAND_Z + 0.03, -0.01, sy=0.94), M["hat_band"]),
	(box((0.09, 0.03, 0.06), (0, -0.39, BAND_Z + 0.03)), M["brass"]),
	(blob(0.04, (0, -0.01, BAND_Z + 0.27)), M["hat_pith"]),
], HEAD)
# ranger / fedora
rigid("Hat_ranger", [
	(cyl(0.36, 0.30, 0.26, BAND_Z + 0.12, -0.01, sy=0.95), M["hat_ranger"]),
	(box((0.08, 0.36, 0.06), (0, -0.01, BAND_Z + 0.25)), M["hat_ranger"]),
	(cyl(0.68, 0.66, 0.035, BAND_Z - 0.005, -0.01, sy=0.97), M["hat_ranger"]),
	(cyl(0.365, 0.36, 0.06, BAND_Z + 0.03, -0.01, sy=0.95), M["hat_band"]),
], HEAD)
# bucket hat
rigid("Hat_bucket", [
	(cyl(0.39, 0.33, 0.26, BAND_Z + 0.12, -0.01, sy=0.95), M["hat_bucket"]),
	(cyl(0.56, 0.39, 0.1, BAND_Z - 0.02, -0.01, sy=0.95), M["hat_bucket"]),
	(cyl(0.395, 0.39, 0.05, BAND_Z + 0.02, -0.01, sy=0.95), M["hat_band"]),
], HEAD)
# baseball cap (red front, white back) with visor
rigid("Hat_cap", [
	(dome(0.39, 0.36, 0.24, BAND_Z - 0.04, -0.01), M["hat_cap"]),
	(box((0.42, 0.26, 0.03), (0, -0.42, BAND_Z - 0.05), (math.radians(-8), 0, 0)), M["hat_cap"]),
], HEAD)

# bandana flap (triangle hanging over the chest) + knot at the back of the head
def flap():
	bm = bmesh.new()
	pts = [(-0.25, -0.33, 0.88), (0.25, -0.33, 0.88), (0.0, -0.37, 0.69)]
	vs = [bm.verts.new(p) for p in pts]
	bm.faces.new(vs)
	bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=4, use_grid_fill=True)
	me = bpy.data.meshes.new("flap")
	bm.to_mesh(me)
	bm.free()
	o = bpy.data.objects.new("flap", me)
	scene.collection.objects.link(o)
	for v in me.vertices:   # curve over the chest
		v.co.y -= 0.03 * math.sin(math.pi * (v.co.z - 0.69) / 0.19) + 0.02 * (1 - abs(v.co.x) / 0.25)
	sol = o.modifiers.new("T", "SOLIDIFY")
	sol.thickness = 0.014
	bpy.context.view_layer.objects.active = o
	for x in scene.objects:
		x.select_set(x == o)
	bpy.ops.object.modifier_apply(modifier="T")
	sub_smooth(o, 1)
	bpy.context.view_layer.objects.active = o
rigid("Bandana_flap", [(flap, M["bandana"]), (blob(0.06, (0, 0.31, 0.98), (1.2, 0.8, 0.9)), M["bandana"])], {"head": 0.25, "chest": 0.75})

# belt + buckle
belt_y = surface_y(0.0, 0.44, "Shorts")
rigid("Belt", [
	(cyl(0.305, 0.305, 0.06, 0.465, -0.005, sx=1.0, sy=0.84), M["leather"]),
	(box((0.1, 0.025, 0.07), (0, belt_y - 0.02, 0.465)), M["brass"]),
], {"hips": 1.0})
# shirt pockets with flaps + buttons
parts = []
for x in (-0.13, 0.13):
	y = surface_y(x, 0.62)
	parts.append((box((0.12, 0.02, 0.11), (x, y - 0.005, 0.61)), M["shirt"]))
	parts.append((box((0.13, 0.025, 0.035), (x, y - 0.012, 0.67)), M["shirt"]))
for k in range(3):
	parts.append((blob(0.012, (0, surface_y(0, 0.5 + k * 0.1) - 0.004, 0.5 + k * 0.1)), M["brass"]))
rigid("Shirt_details", parts, {"chest": 0.6, "spine": 0.4})
# vest pockets
parts = []
for x in (-0.15, 0.15):
	y = surface_y(x, 0.55, "Vest")
	parts.append((box((0.13, 0.025, 0.12), (x, y - 0.006, 0.54)), M["vest"]))
rigid("Vest_details", parts, {"chest": 0.5, "spine": 0.5})
# glasses: round yellow frames
def ring(x):
	def f():
		bpy.ops.mesh.primitive_torus_add(major_radius=0.07, minor_radius=0.012, location=(x, -0.335, HEAD_C.z + 0.06), rotation=(math.radians(90), 0, 0))
	return f
rigid("Glasses_round", [(ring(0.1), M["glasses"]), (ring(-0.1), M["glasses"]),
	(box((0.07, 0.015, 0.015), (0, -0.335, HEAD_C.z + 0.08)), M["glasses"])], HEAD)
rigid("Glasses_sun", [(box((0.17, 0.02, 0.1), (0.1, -0.335, HEAD_C.z + 0.06)), M["lens"]),
	(box((0.17, 0.02, 0.1), (-0.1, -0.335, HEAD_C.z + 0.06)), M["lens"]),
	(box((0.06, 0.015, 0.02), (0, -0.335, HEAD_C.z + 0.08)), M["lens"])], HEAD)

bpy.ops.object.select_all(action="DESELECT")
bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
if OUT_GLB:
	bpy.ops.object.select_all(action="SELECT")
	bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", export_skins=True, export_yup=True)
print("CLOTHES SAVED", [o.name for o in scene.objects if o.type == "MESH"])
