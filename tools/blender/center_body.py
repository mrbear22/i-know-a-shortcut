"""Shift body + hats sideways so the head centre sits on the (symmetric) skeleton's x=0.
blender -b art/characters/manN_hats.blend -P tools/blender/center_body.py"""
import bpy
obj = bpy.data.objects["Explorer"]
neck = bpy.data.objects["Rig"].data.bones["head"].head_local.z
hx = sorted((obj.matrix_world @ v.co).x for v in obj.data.vertices if v.co.z > neck + 0.05)
X0 = (hx[int(len(hx) * 0.02)] + hx[int(len(hx) * 0.98)]) * 0.5
for o in bpy.data.objects:
	if o.type == "MESH":
		o.location.x -= X0
print("CENTERED by", -X0)
bpy.ops.wm.save_mainfile()
