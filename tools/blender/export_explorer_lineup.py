"""Export the three fitted characters from art/characters/retopology_review/henri_brian_caspar.blend."""

from bisect import bisect_right
from pathlib import Path
from runpy import run_path

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets" / "characters"
WEARABLES = run_path(str(Path(__file__).with_name("fit_explorer_wearables.py")))
STANDARDIZE_TEXTURES = run_path(str(Path(__file__).with_name("character_glb.py")))["standardize_textures"]
SCENE_NAME = "Персонажі · примірка пропорцій"
BASE_SCALE = 1.15
CHARACTERS = {
    "henri": ("Нижчий", ((0., 0.), (.98, .977)), ((0., 1.), (1.04, 1.)), ((0., 1.), (1.04, 1.)), .975, 0., 0.),
    "brian": ("Кучерявий", ((0., 0.), (.095, .095), (.25, .224), (.46, .420), (.62, .573), (.82, .787), (.970, .946)),
             ((0., .98), (.38, .98), (.61, 1.02), (.80, .95), (.94, .96), (1.03, 1.)),
             ((0., 1.), (.37, 1.), (.57, 1.045), (.80, 1.01), (1.03, 1.)), 1., .032, -.013),
    "caspar": ("Високий", ((0., 0.), (.095, .096), (.245, .309), (.40, .493), (.60, .689), (.85, .897), (.982, .996)),
             ((0., 1.), (.33, 1.), (.61, .951), (.79, .981), (.92, 1.015), (1.02, 1.)),
             ((0., 1.), (.39, 1.), (.57, .955), (.82, .98), (1.03, 1.)), .895, .043, .031),
}
BODY_PARTS = {
    "Fitted_legs": ("Fitted_legs",),
    "Fitted_feet": ("Fitted_feet",),
    "Fitted_shorts": ("Fitted_shorts",),
    "Shirt_tank": ("Shirt_tank",),
    "Fitted_skin": (" · готова голова і шия",),
    "Fitted_eyes": (" · очі",),
    "Fitted_brows": (" · брови",),
    "Fitted_hair": (" · виправлена поверхня волосся", " · шов зачіски"),
    "Fitted_hair_detail": (" · локально відновлена верхівка пасма",),
}


def ease(lower, upper, value):
    t = max(0., min(1., (value - lower) / (upper - lower)))
    return t * t * (3. - 2. * t)


def profile(points, value):
    if value >= points[-1][0]:
        return points[-1][1]
    i = max(0, bisect_right([p[0] for p in points], value) - 1)
    (a, x), (b, y) = points[i:i+2]
    return x + (y - x) * (value - a) / (b - a)


def fit_wardrobe(point, spec):
    _, heights, widths, depths, head_scale, arm, stance = spec
    x, y, z = point
    a, b = heights[-1]
    height = profile(heights, z) if z < a else b + (z - a) * head_scale
    side = 1. if x >= 0. else -1.
    around_legs = stance * (1. - ease(.245, .62, z)) * ease(.025, .165, abs(x))
    along_arm = arm * ease(.37, .98, abs(x)) * ease(.60, .77, z)
    return Vector((x * (profile(widths, z) - along_arm) + side * around_legs,
                   y * profile(depths, z), height))


def clone_skin(source, name, rig, scene, scale, spec=None):
    obj = bpy.data.objects.new("Export_" + name, source.data.copy())
    scene.collection.objects.link(obj)
    obj.parent = rig
    for slot in source.material_slots:
        if slot.slot_index < len(obj.data.materials):
            obj.data.materials[slot.slot_index] = slot.material
    if not obj.vertex_groups:
        for group in source.vertex_groups:
            obj.vertex_groups.new(name=group.name)
    assert [g.name for g in obj.vertex_groups] == [g.name for g in source.vertex_groups], name
    local = source.matrix_basis
    if spec is None:
        obj.data.transform(scale @ local)
    else:
        for vert in obj.data.vertices:
            vert.co = scale @ fit_wardrobe(local @ vert.co, spec)
        obj.data.update()
    modifier = obj.modifiers.new("Rig", "ARMATURE")
    modifier.object = rig
    return obj


def export_one(body_id, spec, lineup, donor_scene, output):
    label = spec[0]
    group = lineup.collection.children[label]
    pivot = next(o for o in group.objects if o.type == "EMPTY")
    source_rig = next(o for o in group.objects if o.type == "ARMATURE")
    scale = Matrix.Diagonal((*[x / BASE_SCALE for x in pivot.scale], 1.))
    scene = bpy.data.scenes.new("Export " + body_id)
    bpy.context.window.scene = scene
    try:
        rig = bpy.data.objects.new("Fitted_Rig", source_rig.data.copy())
        scene.collection.objects.link(rig)
        rig.data.transform(scale)
        rig.data.pose_position = "REST"
        exported = {rig: "Fitted_Rig"}
        for name, prefixes in BODY_PARTS.items():
            source = next((o for o in group.objects if o.type == "MESH" and not o.hide_render
                           and o.name.startswith(tuple(label + p if p.startswith(" · ") else p for p in prefixes))), None)
            if source is None and name == "Fitted_hair_detail":
                continue
            if source is None:
                raise ValueError(f"{body_id} has no visible {name}")
            obj = clone_skin(source, name, rig, scene, scale)
            exported[obj] = name
            if name == "Fitted_hair":
                triangles = sum(len(face.vertices) - 2 for face in obj.data.polygons)
                if triangles > 20000:
                    bpy.context.view_layer.objects.active = obj
                    obj.select_set(True)
                    reduce = obj.modifiers.new("Game mesh density", "DECIMATE")
                    reduce.ratio = 20000 / triangles
                    bpy.ops.object.modifier_apply(modifier=reduce.name)
                    obj.select_set(False)
        for source in donor_scene.objects:
            name = source["wardrobe_export_name"]
            if source.type != "MESH" or name.startswith("Fitted_") or name == "Shirt_tank":
                continue
            if not any(modifier.type == "ARMATURE" for modifier in source.modifiers):
                continue
            exported[clone_skin(source, name, rig, scene, scale, spec)] = name
        wardrobe = {name: obj for obj, name in exported.items()}
        WEARABLES["fit_wearables"](wardrobe)
        for fitted_skin in WEARABLES["skin_under_sleeves"](wardrobe, rig):
            exported[fitted_skin] = fitted_skin.name.split(".")[0]
        # Names are scene-local in glTF. Restore the source scene's datablock names after each export.
        displaced = []
        for obj, name in exported.items():
            original = bpy.data.objects.get(name)
            if original is not None and original != obj:
                displaced.append((original, name))
                original.name = "Held_" + name
            obj.name = name
            obj.select_set(True)
        bpy.context.view_layer.objects.active = rig
        try:
            done = bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", use_selection=True, use_active_scene=True,
                                             export_skins=True, export_yup=True, export_animations=False)
            if "FINISHED" not in done:
                raise RuntimeError(f"{body_id}: {done}")
            STANDARDIZE_TEXTURES(output)
        finally:
            for obj, name in exported.items():
                obj.name = "Export_" + name
            for original, name in displaced:
                original.name = name
        return {"parts": len(exported) - 1, "height": round(max(
            v.co.z for obj in exported if obj.type == "MESH" and exported[obj] == "Fitted_hair"
            for v in obj.data.vertices) * BASE_SCALE, 3)}
    finally:
        bpy.context.window.scene = donor_scene
        for obj in list(scene.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.scenes.remove(scene)


def export(output_dir=MODELS, donor=MODELS / "jacques.glb"):
    lineup = bpy.data.scenes.get(SCENE_NAME)
    if lineup is None:
        raise RuntimeError("Open the fitted explorer lineup before running this exporter.")
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    previous = bpy.context.scene
    scene = bpy.data.scenes.new("Fitted wardrobe export")
    bpy.context.window.scene = scene
    try:
        bpy.ops.import_scene.gltf(filepath=str(donor))
        # Imported Blender datablock names can acquire numeric suffixes in the live review file.
        for obj in scene.objects:
            obj["wardrobe_export_name"] = obj.name.rsplit(".", 1)[0] if obj.name.rsplit(".", 1)[-1].isdigit() else obj.name
        return {key: export_one(key, spec, lineup, scene, output_dir / f"{key}.glb")
                for key, spec in CHARACTERS.items()}
    finally:
        bpy.context.window.scene = previous
        for obj in list(scene.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.scenes.remove(scene)


if __name__ == "__main__":
    export()
