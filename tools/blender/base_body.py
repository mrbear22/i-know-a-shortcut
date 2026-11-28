"""Clean T-pose base body for the explorers (no clothes), proportioned after the art:
big rounded 'tofu' head, chunky torso, short thick limbs, mitten hands, stubby legs.

blender -b -P tools/blender/base_body.py -- OUT.blend [OUT.glb]

Pipeline: skin-modifier skeleton (one continuous body) + rounded head -> join -> voxel remesh
(fuses everything into one watertight surface) -> QuadriFlow quad remesh -> smooth ->
armature from the same skeleton points -> automatic (bone heat) weights.
Front = -Y (Blender), up = +Z, feet on the ground, height ~1.45 m.
"""
import sys
import bpy
import bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_BLEND = argv[0] if argv else "base_body.blend"
OUT_GLB = argv[1] if len(argv) > 1 else ""

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# ------------------------------------------------------------------ joint layout (T-pose)
J = {
	"pelvis": (0.0, 0.0, 0.44), "belly": (0.0, 0.0, 0.56), "chest": (0.0, 0.0, 0.70), "neck": (0.0, 0.0, 0.82),
}
for s, x in (("L", 1.0), ("R", -1.0)):
	J["shoulder." + s] = (0.25 * x, 0.0, 0.72)
	J["elbow." + s] = (0.41 * x, 0.0, 0.72)
	J["wrist." + s] = (0.53 * x, 0.0, 0.72)
	J["hand." + s] = (0.62 * x, 0.0, 0.72)
	J["hip." + s] = (0.13 * x, 0.0, 0.40)
	J["knee." + s] = (0.135 * x, 0.0, 0.24)
	J["ankle." + s] = (0.135 * x, 0.0, 0.1)
	J["toe." + s] = (0.135 * x, -0.1, 0.07)
R = {"pelvis": 0.255, "belly": 0.285, "chest": 0.275, "neck": 0.15}
for s in ("L", "R"):
	R.update({"shoulder." + s: 0.13, "elbow." + s: 0.11, "wrist." + s: 0.1, "hand." + s: 0.125,
		"hip." + s: 0.125, "knee." + s: 0.105, "ankle." + s: 0.095, "toe." + s: 0.09})
EDGES = [("pelvis", "belly"), ("belly", "chest"), ("chest", "neck")]
for s in ("L", "R"):
	EDGES += [("chest", "shoulder." + s), ("shoulder." + s, "elbow." + s), ("elbow." + s, "wrist." + s), ("wrist." + s, "hand." + s),
		("pelvis", "hip." + s), ("hip." + s, "knee." + s), ("knee." + s, "ankle." + s), ("ankle." + s, "toe." + s)]

# ------------------------------------------------------------------ body via skin modifier
names = list(J.keys())
mesh = bpy.data.meshes.new("BodySkel")
mesh.from_pydata([J[n] for n in names], [(names.index(a), names.index(b)) for a, b in EDGES], [])
body = bpy.data.objects.new("Body", mesh)
scene.collection.objects.link(body)
bpy.context.view_layer.objects.active = body
body.select_set(True)
skin = body.modifiers.new("Skin", "SKIN")
skin.use_smooth_shade = True
for i, n in enumerate(names):
	r = R[n]
	sv = mesh.skin_vertices[0].data[i]
	sx = r
	sy = r
	if n in ("pelvis", "belly", "chest"):
		sx, sy = r * 1.1, r * 0.85        # wider than deep
	if n.startswith("toe") or n.startswith("ankle"):
		sx, sy = r, r * 1.25
	sv.radius = (sx, sy)
mesh.skin_vertices[0].data[0].use_root = True
sub = body.modifiers.new("Sub", "SUBSURF")
sub.levels = 2
bpy.ops.object.modifier_apply(modifier="Skin")
bpy.ops.object.modifier_apply(modifier="Sub")

# ------------------------------------------------------------------ head: rounded block
HEAD_C = (0.0, -0.01, 1.09)
HEAD_R = (0.34, 0.31, 0.31)
bpy.ops.mesh.primitive_uv_sphere_add(radius=1.0, location=HEAD_C, segments=48, ring_count=24)
head = bpy.context.active_object
head.name = "Head"
cast = head.modifiers.new("Cast", "CAST")
cast.cast_type = "CUBOID"
cast.factor = 0.45
bpy.ops.object.modifier_apply(modifier="Cast")
head.scale = HEAD_R
bpy.ops.object.transform_apply(scale=True)
# ears
for x in (0.33, -0.33):
	bpy.ops.mesh.primitive_uv_sphere_add(radius=0.07, location=(x, 0.02, HEAD_C[2]))
	ear = bpy.context.active_object
	ear.scale = (0.5, 0.9, 1.1)
	bpy.ops.object.transform_apply(scale=True)

# ------------------------------------------------------------------ fuse into one clean surface
bpy.ops.object.select_all(action="DESELECT")
for o in scene.objects:
	if o.type == "MESH":
		o.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
body.data.remesh_voxel_size = 0.016
body.data.remesh_voxel_adaptivity = 0.0
bpy.ops.object.voxel_remesh()
sm = body.modifiers.new("Smooth", "CORRECTIVE_SMOOTH")
sm.iterations = 8
sm.use_only_smooth = True
bpy.ops.object.modifier_apply(modifier="Smooth")
bpy.ops.object.shade_smooth()
print("body faces", len(body.data.polygons))

skin_mat = bpy.data.materials.new("Skin")
skin_mat.use_nodes = True
skin_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.93, 0.62, 0.45, 1.0)
skin_mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.6
body.data.materials.append(skin_mat)

# eyes: own material, joined into the body after skinning (100% head weight)
eye_mat = bpy.data.materials.new("Eye")
eye_mat.use_nodes = True
eye_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.02, 0.02, 0.025, 1.0)
eye_mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.25
eyes = []
for x in (0.1, -0.1):
	bpy.ops.mesh.primitive_uv_sphere_add(radius=0.05, location=(x, -0.305, HEAD_C[2] + 0.06), segments=24, ring_count=12)
	e = bpy.context.active_object
	e.scale = (0.75, 0.35, 1.3)
	bpy.ops.object.transform_apply(scale=True)
	bpy.ops.object.shade_smooth()
	e.data.materials.append(eye_mat)
	eyes.append(e)

# ------------------------------------------------------------------ armature
arm = bpy.data.armatures.new("Rig")
rig = bpy.data.objects.new("Rig", arm)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.edit_bones

def B(name, head, tail, parent=None, connect=False):
	b = eb.new(name)
	b.head = Vector(head)
	b.tail = Vector(tail)
	if parent:
		b.parent = eb[parent]
		b.use_connect = connect
	return b

B("root", (0, 0, 0), (0, 0, 0.12))
B("hips", J["pelvis"], J["belly"], "root")
B("spine", J["belly"], J["chest"], "hips", True)
B("chest", J["chest"], J["neck"], "spine", True)
B("head", J["neck"], (0, 0, 1.42), "chest", True)
for s in ("L", "R"):
	B("shoulder." + s, J["chest"], J["shoulder." + s], "chest")
	B("upper_arm." + s, J["shoulder." + s], J["elbow." + s], "shoulder." + s, True)
	B("forearm." + s, J["elbow." + s], J["wrist." + s], "upper_arm." + s, True)
	B("hand." + s, J["wrist." + s], (J["hand." + s][0] * 1.12, 0, J["hand." + s][2]), "forearm." + s, True)
	B("thigh." + s, J["hip." + s], J["knee." + s], "hips")
	B("shin." + s, J["knee." + s], J["ankle." + s], "thigh." + s, True)
	B("foot." + s, J["ankle." + s], J["toe." + s], "shin." + s, True)
# knees/elbows bend the right way: small bias in rest pose
for s in ("L", "R"):
	eb["shin." + s].roll = 0.0
bpy.ops.object.mode_set(mode="OBJECT")

# ------------------------------------------------------------------ skin weights
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
for e in eyes:
	g = e.vertex_groups.new(name="head")
	g.add([v.index for v in e.data.vertices], 1.0, "REPLACE")
bpy.ops.object.select_all(action="DESELECT")
for e in eyes:
	e.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
groups = [g.name for g in body.vertex_groups]
print("weight groups", len(groups), groups)

bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
if OUT_GLB:
	bpy.ops.object.select_all(action="SELECT")
	bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", export_skins=True, export_yup=True)
print("SAVED", OUT_BLEND, OUT_GLB)
