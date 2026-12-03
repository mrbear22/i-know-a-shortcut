"""Move skin that every outfit covers into the hidden Explorer_under_uniform layer.

blender -b art/characters/man1_hats.blend --python-exit-code 1 -P tools/blender/hide_covered_skin.py

Ragdolls bend shoulders, waist and hips further than any clip. Skin left under the shirt or
shorts then pokes through the cloth. A skin triangle moves to the hidden layer when a ray along
the normal (either way) from each of its corners hits every interchangeable garment of one group, so skin
stays wherever any outfit leaves it visible. Run it again after editing the body or wardrobe.
"""
import bmesh
import bpy
from mathutils.bvhtree import BVHTree
from mathutils import Vector

SKIN = ("Explorer", "Explorer_arm.L", "Explorer_arm.R")
HIDDEN = "Explorer_under_uniform"
# Each group lists garments that replace each other; skin must sit under all of them.
GROUPS = (("Shirt", "Shirt_long"), ("Shorts", "Pants"))
REACH = 0.14
LIFT = 0.002
# Rays along the normal slip out through a sleeve along the shoulder. Skin is also covered when
# cloth surrounds it: most rays in every direction meet the garment. Past a hem or a collar about
# half of them miss.
AROUND = [Vector((x, y, z)).normalized() for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)]
SURROUNDED = 0.8
# How far an arm reaches into the short sleeve after trimming.
SLEEVE_TUCK = 0.025

for armature in (o for o in bpy.data.objects if o.type == "ARMATURE"):
	armature.data.pose_position = "REST"
bpy.context.view_layer.update()
depsgraph = bpy.context.evaluated_depsgraph_get()

def world_tree(name):
	obj = bpy.data.objects[name].evaluated_get(depsgraph)
	mesh = obj.to_mesh()
	matrix = obj.matrix_world
	tree = BVHTree.FromPolygons([matrix @ v.co for v in mesh.vertices], [tuple(p.vertices) for p in mesh.polygons])
	obj.to_mesh_clear()
	return tree

trees = [[world_tree(name) for name in group] for group in GROUPS]

# The solidified scan has an inner shell facing inwards, so both sides of the surface are tried.
# Within a cross-section of the limb or torso that still only reaches cloth wrapped around it.
def under(tree, point, normal):
	if any(tree.ray_cast(point + way * LIFT, way, REACH)[0] is not None for way in (normal, -normal)):
		return True
	hits = sum(1 for way in AROUND if tree.ray_cast(point, way, REACH)[0] is not None)
	return hits >= SURROUNDED * len(AROUND)

def covered(point, normal):
	return any(all(under(tree, point, normal) for tree in group) for group in trees)

hidden = bpy.data.objects[HIDDEN]
moved_total = 0
for name in SKIN:
	skin = bpy.data.objects.get(name)
	if skin is None:
		continue
	matrix = skin.matrix_world
	normal_matrix = matrix.to_3x3().inverted().transposed()
	region = bmesh.new()
	region.from_mesh(skin.data)
	region.normal_update()
	hits = {v.index: covered(matrix @ v.co, (normal_matrix @ v.normal).normalized()) for v in region.verts}
	inside = {f.index for f in region.faces if all(hits[v.index] for v in f.verts)}
	region.free()
	if not inside:
		continue
	moved_total += len(inside)
	piece = skin.copy()
	piece.data = skin.data.copy()
	bpy.context.scene.collection.objects.link(piece)
	for obj, keep_inside in ((piece, True), (skin, False)):
		region = bmesh.new()
		region.from_mesh(obj.data)
		region.faces.ensure_lookup_table()
		drop = [f for f in region.faces if (f.index in inside) != keep_inside]
		bmesh.ops.delete(region, geom=drop, context="FACES")
		loose = [v for v in region.verts if not v.link_faces]
		bmesh.ops.delete(region, geom=loose, context="VERTS")
		region.to_mesh(obj.data)
		region.free()
		obj.data.update()
	piece.parent = hidden.parent
	piece.matrix_world = matrix
	bpy.ops.object.select_all(action="DESELECT")
	hidden.hide_set(False)
	piece.select_set(True)
	hidden.select_set(True)
	bpy.context.view_layer.objects.active = hidden
	bpy.ops.object.join()
	hidden.hide_set(True)
	print("moved %d covered triangles from %s" % (len(inside), name))

# The arms are separate tubes that start well inside the sleeves. When a ragdoll swings the
# shoulder the sleeve stays on the torso and that inner end slides out through the cloth, so
# each arm is cut off a little inside the short sleeve's hem (the rest pose is a T-pose along X).
shirt = bpy.data.objects["Shirt"].evaluated_get(depsgraph)
shirt_mesh = shirt.to_mesh()
for name, side in (("Explorer_arm.L", 1.0), ("Explorer_arm.R", -1.0)):
	arm = bpy.data.objects.get(name)
	if arm is None:
		continue
	hems = [(shirt.matrix_world @ v.co).x * side for v in shirt_mesh.vertices]
	cut = max(hems) - SLEEVE_TUCK
	to_local = arm.matrix_world.inverted()
	region = bmesh.new()
	region.from_mesh(arm.data)
	before = len(region.faces)
	bmesh.ops.bisect_plane(region, geom=region.verts[:] + region.edges[:] + region.faces[:],
		plane_co=to_local @ Vector((cut * side, 0.0, 0.0)), plane_no=(to_local.to_3x3() @ Vector((side, 0.0, 0.0))).normalized(),
		clear_inner=True)
	region.to_mesh(arm.data)
	print("trimmed %s inside the sleeve: %d -> %d faces" % (name, before, len(region.faces)))
	region.free()
	arm.data.update()
shirt.to_mesh_clear()

for armature in (o for o in bpy.data.objects if o.type == "ARMATURE"):
	armature.data.pose_position = "POSE"
print("COVERED SKIN", moved_total)
bpy.ops.wm.save_mainfile()
