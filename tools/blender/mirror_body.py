"""Make the body symmetric by mirroring its +X half (character's left) onto -X.
blender -b art/characters/manN_hats.blend -P tools/blender/mirror_body.py"""
import bpy, bmesh
obj = bpy.data.objects["Explorer"]
bpy.context.view_layer.objects.active = obj
for o in bpy.data.objects:
	o.select_set(o == obj)
mods = [(m.name, m.object) for m in obj.modifiers if m.type == "ARMATURE"]
# symmetry plane = centre of the head (the generated body is not exactly centred on x=0)
neck = bpy.data.objects["Rig"].data.bones["head"].head_local.z
hx = sorted(v.co.x for v in obj.data.vertices if v.co.z > neck + 0.05)
X0 = (hx[int(len(hx) * 0.02)] + hx[int(len(hx) * 0.98)]) * 0.5
print("symmetry x", X0)
for v in obj.data.vertices:
	v.co.x -= X0
bm = bmesh.new()
bm.from_mesh(obj.data)
geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=(0, 0, 0), plane_no=(1, 0, 0), clear_inner=True)
for v in bm.verts:
	if abs(v.co.x) < 1e-4:
		v.co.x = 0.0
bm.to_mesh(obj.data)
bm.free()
m = obj.modifiers.new("Mirror", "MIRROR")
m.use_axis = (True, False, False)
m.use_clip = True
m.use_mirror_merge = True
m.merge_threshold = 0.001
bpy.ops.object.modifier_move_to_index(modifier="Mirror", index=0)
bpy.ops.object.modifier_apply(modifier="Mirror")
print("MIRRORED verts", len(obj.data.vertices))
bpy.ops.wm.save_mainfile()
