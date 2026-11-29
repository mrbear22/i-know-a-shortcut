"""Convert selected CC0 Quaternius Blender assets to runtime GLB files."""
from pathlib import Path
import sys
import tempfile
import zipfile

import bpy

MODELS = (
    "PalmTree_1", "PalmTree_3", "CommonTree_2", "CommonTree_4", "Willow_2",
    "Bush_1", "BushBerries_2", "Plant_2", "Plant_4", "Rock_3", "Rock_Moss_4",
    "Grass_2", "Lilypad", "WoodLog", "TreeStump",
)
# Legacy source shaders are not exported by glTF. Assign a consistent terrain palette.
PALETTE = {
    "Wood": "79543c", "LightWood": "bd9061", "Green": "508b47",
    "DarkGreen": "326744", "Leaves": "609e4d", "Coconuts": "815b39",
    "Berry": "b24742", "Pink": "e09bba", "Rock": "83877c",
    "Mushroom_Top": "a86441", "Mushroom_Bottom": "cabb98",
}

def linear_color(hex_color):
    values = [int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return (*(v / 12.92 if v < 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values), 1.0)

output = Path("assets/route")
camp = "--camp" in sys.argv
source = next(Path("assets/free").glob("Survival Pack*.zip" if camp else "Ultimate Nature*.zip"))
if camp:
    MODELS = ("Tent", "Bonfire_Fire")
    if "--interactives" in sys.argv:
        MODELS = ("Shovel", "Axe", "Torch", "PropaneTank", "Raft_Paddle")
    elif "--set-dressing" in sys.argv:
        MODELS = ("FirstAidKit_Hard", "GasCan", "Radio", "Pot", "WaterBottle_2", "Backpack")
    PALETTE.update({"Tent": "ada778", "Canvas": "ada778", "Cloth": "ada778",
                    "Fire": "f0833d", "Flame": "f4ae4c", "Stone": "817c70", "Brown": "6f4f3b"})
elif "--set-dressing" in sys.argv:
    MODELS = ("Rock_1", "Rock_2", "Rock_4", "Rock_5", "Rock_6", "Rock_7",
              "Rock_Moss_1", "Rock_Moss_3", "Rock_Moss_5", "Rock_Moss_6", "Rock_Moss_7",
              "Plant_1", "Plant_3", "Plant_5", "Bush_2", "Flowers", "WoodLog_Moss", "TreeStump_Moss")
output.mkdir(exist_ok=True)
with zipfile.ZipFile(source) as archive, tempfile.TemporaryDirectory() as staging:
    for name in MODELS:
        entry = next(path for path in archive.namelist() if path.endswith("/" + name + ".blend"))
        blend = Path(staging, name + ".blend")
        blend.write_bytes(archive.read(entry))
        bpy.ops.wm.open_mainfile(filepath=str(blend), load_ui=False, use_scripts=False)
        meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
        bpy.ops.object.select_all(action="DESELECT")
        for mesh in meshes:
            mesh.select_set(True)
        for material in bpy.data.materials:
            shader_nodes = material.node_tree.nodes if material.node_tree else []
            diffuse = next((node for node in shader_nodes if node.type == "BSDF_DIFFUSE"), None)
            swatch = PALETTE.get(material.name.split(".")[0])
            color = linear_color(swatch) if swatch else (tuple(diffuse.inputs["Color"].default_value) if diffuse else linear_color("868877"))
            material.use_nodes = True
            tree = material.node_tree
            tree.nodes.clear()
            shader = tree.nodes.new("ShaderNodeBsdfPrincipled")
            shader.inputs["Base Color"].default_value = color
            shader.inputs["Roughness"].default_value = 0.87
            shader.inputs["Metallic"].default_value = 0.0
            surface = tree.nodes.new("ShaderNodeOutputMaterial")
            tree.links.new(shader.outputs["BSDF"], surface.inputs["Surface"])
        bpy.ops.export_scene.gltf(
            filepath=str((output / (name + ".glb")).resolve()),
            export_format="GLB",
            use_selection=True,
            export_animations=False,
        )
