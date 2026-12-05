"""Export the authored house with baked mesh modifiers and material batches.

blender -b art/lobby/house.blend --python-exit-code 1 -P tools/blender/export_house.py -- assets/lobby/house.glb
"""

from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from export_asset import export_glb, output_path_from_cli


def export_house_scene(output):
    scene = bpy.context.scene
    for obj in scene.objects:
        if obj.name.endswith("-colonly"):
            obj.hide_set(False)

    # Read all evaluated meshes before changing any of them. Updating the scene
    # one object at a time would repeatedly refresh the dependency graph.
    depsgraph = bpy.context.evaluated_depsgraph_get()
    bevelled = [obj for obj in scene.objects if obj.type == "MESH" and obj.modifiers]
    baked = [(obj, bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph),
              preserve_all_data_layers=True, depsgraph=depsgraph)) for obj in bevelled]
    for obj, mesh in baked:
        obj.data = mesh
        obj.modifiers.clear()

    for group in scene.collection.children:
        batches = {}
        for obj in group.objects:
            if obj.type != "MESH" or obj.name.endswith("-colonly") or len(obj.data.materials) != 1:
                continue
            if obj.parent or obj.children or obj.keys() or obj.animation_data or obj.constraints or obj.data.shape_keys:
                continue
            mat = obj.data.materials[0]
            if mat and obj.visible_get():
                batches.setdefault(mat, []).append(obj)
        for mat, parts in batches.items():
            if len(parts) < 2:
                continue
            bpy.ops.object.select_all(action="DESELECT")
            for obj in parts:
                obj.select_set(True)
            bpy.context.view_layer.objects.active = parts[0]
            bpy.ops.object.join()
            parts[0].name = f"{group.name[:2]} {mat.name}"

    export_glb(output, extras=True)


if __name__ == "__main__":
    export_house_scene(output_path_from_cli())
