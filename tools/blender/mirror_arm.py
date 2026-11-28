"""Replace the right arm with a mirrored copy of the left arm. Head and torso untouched.
blender -b art/characters/manN_hats.blend -P tools/blender/mirror_arm.py"""
import bpy, bmesh
from mathutils import Matrix
obj = bpy.data.objects["Explorer"]
B = bpy.data.objects["Rig"].data.bones
neck = B["head"].head_local.z
sh = abs(B["upper_arm.L"].head_local.x)
torso = sh / 0.8
hx = sorted(v.co.x for v in obj.data.vertices if v.co.z > neck + 0.05)
X0 = (hx[int(len(hx) * 0.02)] + hx[int(len(hx) * 0.98)]) * 0.5   # body centre (head centre)
CUT = torso * 1.0
bm = bmesh.new()
bm.from_mesh(obj.data)
def cx(f): return f.calc_center_median().x - X0
def cz(f): return f.calc_center_median().z
right = [f for f in bm.faces if cx(f) < -CUT and cz(f) < neck]
left = [f for f in bm.faces if cx(f) > CUT - 0.03 and cz(f) < neck]
bmesh.ops.delete(bm, geom=right, context="FACES")
d = bmesh.ops.duplicate(bm, geom=left)
nf = [g for g in d["geom"] if isinstance(g, bmesh.types.BMFace)]
nv = [g for g in d["geom"] if isinstance(g, bmesh.types.BMVert)]
for v in nv:
	v.co.x = 2 * X0 - v.co.x
bmesh.ops.reverse_faces(bm, faces=nf)
bm.normal_update()
bm.to_mesh(obj.data)
bm.free()
print("ARM MIRRORED removed", len(right), "copied", len(left), "centre", X0, "cut", CUT)
bpy.ops.wm.save_mainfile()
