"""Export a rigged character .blend (all wardrobe pieces) to GLB for the game.

blender -b IN.blend -P tools/blender/export_glb.py -- OUT.glb
"""
import sys
import bpy

out = sys.argv[sys.argv.index("--") + 1]
for o in bpy.data.objects:
	o.hide_render = False
	o.hide_set(False)
	o.hide_viewport = False
# glTF ignores node transforms of skinned meshes: bake any move/rotate/scale done in Blender
for o in bpy.data.objects:
	if o.type == "MESH" and not o.matrix_basis == o.matrix_basis.Identity(4):
		bpy.ops.object.select_all(action="DESELECT")
		o.select_set(True)
		bpy.context.view_layer.objects.active = o
		bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
		print("applied transform:", o.name)
for o in bpy.data.objects:
	o.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_skins=True, export_yup=True)
print("EXPORTED", out)
