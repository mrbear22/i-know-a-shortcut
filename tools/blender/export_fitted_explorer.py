"""Export the approved fitting scene as the game-ready man1_fitted body.

blender -b art/characters/man1_boot_fitting.blend --python-exit-code 1 -P tools/blender/export_fitted_explorer.py
"""
from pathlib import Path
from bisect import bisect_right

import bmesh
import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "assets" / "characters" / "man1_fitted.glb"
WARDROBE_SOURCE = ROOT / "archive" / "characters" / "man1-legacy" / "export" / "man1.glb"
CENTER_X = -0.068
PARTS = {
    "Тіло · голова, груди й руки": ("Fitted_skin", "body"),
    "Ноги · чисті чотирикутники": ("Fitted_legs", "legs"),
    "Майка · чисті чотирикутники": ("Shirt_tank", "shirt"),
    "Шорти · чисті чотирикутники": ("Fitted_shorts", "shorts"),
    "Голова · очі (окремий шар)": ("Fitted_eyes", "eyes"),
    "Голова · брови (окремий шар)": ("Fitted_brows", "brows"),
    "Голова · волосся чистими полігонами": ("Fitted_hair", "hair"),
}
DIGITS = (
    ("index", -.122, .842, -1.057),
    ("middle", -.063, .842, -1.083),
    ("ring", -.002, .844, -1.075),
    ("pinky", .054, .852, -1.047),
)
RIGHT_ARM_START = 3686
LEFT_ARM_START = 4435
HAND_VERTICES = 411
HAND_SOURCE_IDS = tuple(i for i in range(417) if i not in (103, 129, 234, 237, 240, 243))
COVERED_TORSO = range(3525, 3686)
SLEEVE_APPROACH = HAND_VERTICES + 8 * 26
SLEEVE_RIM = slice(HAND_VERTICES + 9 * 26, HAND_VERTICES + 10 * 26)
SLEEVE_TUCK = range(SLEEVE_RIM.stop, SLEEVE_RIM.stop + 26)
COVERED_SLEEVES = (
    range(RIGHT_ARM_START + SLEEVE_TUCK.stop, LEFT_ARM_START),
    range(LEFT_ARM_START + SLEEVE_TUCK.stop, 5184),
)


def smooth(start, end, value):
    t = min(1.0, max(0.0, (value - start) / (end - start)))
    return t * t * (3.0 - 2.0 * t)


def side_point(point, side):
    x, y, z = point
    x -= CENTER_X
    return Vector((x if side == "R" else -x, y, z))


def build_rig():
    data = bpy.data.armatures.new("Fitted explorer skeleton")
    rig = bpy.data.objects.new("Fitted_Rig", data)
    bpy.context.collection.objects.link(rig)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None):
        joint = data.edit_bones.new(name)
        joint.head = head
        joint.tail = tail
        if parent:
            joint.parent = data.edit_bones[parent]
        return joint

    bone("root", (0, 0, 0), (0, 0, .14))
    bone("hips", (0, 0, .355), (0, 0, .477), "root")
    bone("spine", (0, 0, .477), (0, 0, .649), "hips")
    bone("chest", (0, 0, .649), (0, 0, .979), "spine")
    bone("head", (0, 0, .979), (0, 0, 1.430), "chest")
    bone("bandana_drape", (0, -.238, .998), (0, -.288, .778), "chest")
    for side in ("R", "L"):
        def at(point):
            return side_point(point, side)

        shoulder = at((-.369, -.006, .853))
        elbow = at((-.651, -.007, .842))
        wrist = at((-.824, -.016, .847))
        palm = at((-.998, -.020, .850))
        bone("shoulder." + side, (0, 0, .852), shoulder, "chest")
        bone("upper_arm." + side, shoulder, elbow, "shoulder." + side)
        bone("forearm." + side, elbow, wrist, "upper_arm." + side)
        bone("hand." + side, wrist, palm, "forearm." + side)
        for label, y, z, finish in DIGITS:
            points = [at((-.992 + (finish + .992) * t, y, z)) for t in (0., .35, .69, 1.)]
            parent = "hand." + side
            for i in range(3):
                name = f"{label}.{i + 1:02d}.{side}"
                bone(name, points[i], points[i + 1], parent)
                parent = name
        thumb = [at(p) for p in ((-.861, -.112, .829), (-.882, -.147, .804), (-.892, -.177, .780))]
        bone("thumb.01." + side, thumb[0], thumb[1], "hand." + side)
        bone("thumb.02." + side, thumb[1], thumb[2], "thumb.01." + side)
        hip = at((-.276, .005, .322))
        knee = at((-.286, -.013, .226))
        ankle = at((-.288, -.003, .106))
        bone("thigh." + side, hip, knee, "hips")
        bone("shin." + side, knee, ankle, "thigh." + side)
        bone("foot." + side, ankle, at((-.302, -.163, .060)), "shin." + side)
        eye = at((-.137, -.293, 1.120))
        brow = at((-.142, -.280, 1.219))
        bone("eye." + side, eye, eye + Vector((0, -.024, 0)), "head")
        bone("brow." + side, brow, brow + Vector((0, 0, .025)), "head")
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def torso_weights(z):
    spine = smooth(.390, .593, z)
    chest = smooth(.548, .740, z)
    return {"hips": 1. - spine, "spine": spine * (1. - chest), "chest": spine * chest}


def arm_weights(p, side):
    d = abs(p.x)
    above_armpit = smooth(.638, .759, p.z)
    outboard = smooth(.291, .423, d)
    arm = smooth(.206, .412, d) * (above_armpit + (1. - above_armpit) * outboard)
    upper = smooth(.209, .366, d)
    forearm = smooth(.525, .640, d)
    hand = smooth(.708, .805, d)
    weights = {name: w * (1. - arm) for name, w in torso_weights(p.z).items()}
    weights["shoulder." + side] = arm * (1. - upper)
    weights["upper_arm." + side] = arm * upper * (1. - forearm)
    weights["forearm." + side] = arm * upper * forearm * (1. - hand)
    weights["hand." + side] = arm * upper * forearm * hand
    return weights


def sleeve_weights(p, side):
    sleeve = p.copy()
    strap = smooth(.162, .305, abs(p.x)) * smooth(.701, .884, p.z)
    sleeve.x += (-1. if side == "R" else 1.) * .056 * strap
    return arm_weights(sleeve, side)


def hand_weights(p, index, side):
    old_index = HAND_SOURCE_IDS[index]
    if 244 <= old_index < 376:
        digit, ring = divmod(old_index - 244, 33)
        label, _, _, _ = DIGITS[digit]
        by_ring = (
            (.25, .75, 0., 0.), (.02, .48, .50, 0.), (0., .06, .43, .51),
            (0., 0., .11, .89), (0., 0., 0., 1.),
        )
        w = by_ring[min(4, ring // 8)]
        return dict(zip(("hand." + side, *(f"{label}.{k:02d}.{side}" for k in (1, 2, 3))), w))
    if old_index >= 376:
        t = smooth(.110, .169, -p.y)
        return {"hand." + side: (1. - t) * .34, "thumb.01." + side: (1. - t) * .66, "thumb.02." + side: t}
    return {"hand." + side: 1.0}


def skin_weights(part, p, i):
    side = "R" if p.x < 0 else "L"
    if part in {"eyes", "brows", "hair"}:
        return {(part[:-1] + "." + side if part != "hair" else "head"): 1.}
    if part == "body":
        if i < 3285:
            head = smooth(-.8, 5.2, i // 80) if i < 640 else 1.0
            return {"head": head, "chest": 1. - head}
        for start, hand_side in ((RIGHT_ARM_START, "R"), (LEFT_ARM_START, "L")):
            if start <= i < start + HAND_VERTICES:
                return hand_weights(p, i - start, hand_side)
            if start + SLEEVE_APPROACH <= i < start + SLEEVE_RIM.stop:
                arm = arm_weights(p, hand_side)
                sleeve = sleeve_weights(p, hand_side)
                blend = 1. if i >= start + SLEEVE_RIM.start else .5
                return {
                    bone: arm[bone] * (1. - blend) + sleeve[bone] * blend
                    for bone in arm
                }
        return arm_weights(p, side)
    if part == "shirt":
        return sleeve_weights(p, side)
    shin = 1. - smooth(.182, .255, p.z)
    foot = 1. - smooth(.075, .144, p.z)
    hip = smooth(.274, .409, p.z)
    if part == "shorts":
        hip = max(hip, .28 + .72 * (1. - smooth(.05, .21, abs(p.x))))
    return {
        "hips": hip,
        "thigh." + side: (1. - hip) * (1. - shin),
        "shin." + side: (1. - hip) * shin * (1. - foot),
        "foot." + side: (1. - hip) * shin * foot,
    }


def prepare_cloth(mesh):
    for i, material in enumerate(mesh.materials):
        exported = material.copy()
        exported.name = "Fitted tank cloth"
        mesh.materials[i] = exported
        shader = next(node for node in exported.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
        for socket in ("Base Color", "Normal"):
            for link in list(shader.inputs[socket].links):
                exported.node_tree.links.remove(link)
        shader.inputs["Base Color"].default_value = material.diffuse_color
        shader.inputs["Roughness"].default_value = .86


def trim_covered_skin(mesh):
    # Leave a short overlap with the moving sleeve. The deeper shell can swing
    # across the neckline and through the cloth in the game.
    for start, direction in ((RIGHT_ARM_START, 1.), (LEFT_ARM_START, -1.)):
        for rim, inner in zip(range(SLEEVE_RIM.start, SLEEVE_RIM.stop), SLEEVE_TUCK):
            outer = mesh.vertices[start + rim].co
            outer.x += direction * .003
            outer.y = .004 + (outer.y - .004) * 1.011
            outer.z = .821 + (outer.z - .821) * 1.011
            tucked = mesh.vertices[start + inner].co
            tucked.x = outer.x + direction * .020
            tucked.y = .004 + (outer.y - .004) * .989
            tucked.z = .821 + (outer.z - .821) * .989
    region = bmesh.new()
    region.from_mesh(mesh)
    region.verts.ensure_lookup_table()
    deform = region.verts.layers.deform.active
    if deform:
        for start in (RIGHT_ARM_START, LEFT_ARM_START):
            for rim, inner in zip(range(SLEEVE_RIM.start, SLEEVE_RIM.stop), SLEEVE_TUCK):
                weights = region.verts[start + inner][deform]
                weights.clear()
                for name, value in region.verts[start + rim][deform].items():
                    weights[name] = value
    drop = [
        face for face in region.faces
        if any(v.index in COVERED_TORSO or any(v.index in covered for covered in COVERED_SLEEVES)
               for v in face.verts)
    ]
    bmesh.ops.delete(region, geom=drop, context="FACES")
    loose = [v for v in region.verts if not v.link_faces]
    bmesh.ops.delete(region, geom=loose, context="VERTS")
    region.to_mesh(mesh)
    region.free()
    mesh.update()


def remap(value, anchors):
    pivot = min(len(anchors) - 2, max(0, bisect_right([p[0] for p in anchors], value) - 1))
    a, b = anchors[pivot:pivot + 2]
    return a[1] + (b[1] - a[1]) * (value - a[0]) / (b[0] - a[0])


def fit_existing_wardrobe(name, p):
    if name.startswith("Hat_"):
        return Vector((p.x * .91, p.y * .95 + .012, 1.339 + (p.z - 1.326) * .89))
    if name.startswith("Glasses_"):
        return Vector((p.x * .82, p.y * .95 - .004, 1.120 + (p.z - 1.169) * .88))
    if name.startswith("Bandana"):
        return Vector((p.x * .94, p.y * .91, 1.079 + (p.z - 1.115) * .77))
    if name.startswith("Footwear_"):
        return Vector((p.x * .985, p.y * .98 + .006, p.z * .93 + .002))
    if name == "Pants" or name.startswith(("Pants_", "Trouser_")):
        return Vector((p.x * .94, p.y * .98, remap(p.z, ((.115, .089), (.279, .270), (.461, .608)))))
    if name.startswith(("Belt", "Hip_pouches")):
        return Vector((p.x * .90, p.y * .97, .547 + (p.z - .397) * .81))
    z = remap(p.z, ((.413, .508), (.669, .687), (.848, .854), (.986, .965), (1.038, .989)))
    on_sleeve = smooth(.301, .495, abs(p.x))
    x = p.x * (.88 + .029 * on_sleeve)
    return Vector((x, p.y * .965, z))


def bind_weights(obj, rig, weights_at):
    groups = {}
    for vertex in obj.data.vertices:
        ordered = sorted(weights_at(vertex).items(), key=lambda item: item[1], reverse=True)[:4]
        weights = [(name, w) for name, w in ordered if name in rig.data.bones and w > .0001]
        if not weights:
            weights = [("chest", 1.)]
        total = sum(w for _, w in weights)
        for name, w in weights:
            if name not in groups:
                groups[name] = obj.vertex_groups.new(name=name)
            groups[name].add([vertex.index], w / total, "REPLACE")
    obj.parent = rig
    deform = obj.modifiers.new("Rig", "ARMATURE")
    deform.object = rig


def fit_wardrobe(rig):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(WARDROBE_SOURCE))
    donors = set(bpy.data.objects) - before
    result = []
    for source in sorted(donors, key=lambda o: o.name):
        if source.type != "MESH" or not any(mod.type == "ARMATURE" for mod in source.modifiers):
            continue
        name = source.name
        if name.startswith(("Explorer", "Shorts")):
            continue
        mesh = source.data.copy()
        mesh.transform(source.matrix_world)
        for v in mesh.vertices:
            v.co = fit_existing_wardrobe(name, v.co)
        obj = bpy.data.objects.new("Fitted_temp_" + name, mesh)
        bpy.context.collection.objects.link(obj)

        def weights_at(vertex):
            point = vertex.co
            side = "R" if point.x < 0.0 else "L"
            if name.startswith(("Hat_", "Glasses_")):
                return {"head": 1.}
            if name.startswith("Bandana"):
                return {source.vertex_groups[g.group].name: g.weight for g in source.data.vertices[vertex.index].groups}
            if name.startswith("Footwear_"):
                return {"foot." + side: 1.}
            if name.startswith(("Pants", "Trouser_", "Belt", "Hip_pouches")):
                return skin_weights("shorts" if name.startswith(("Belt", "Hip_pouches")) else "pants", point, vertex.index)
            return sleeve_weights(point, side)

        bind_weights(obj, rig, weights_at)
        result.append((obj, name))
    for source in donors:
        bpy.data.objects.remove(source, do_unlink=True)
    for obj, name in result:
        obj.name = name
    return [obj for obj, _ in result]


def split_feet(mesh):
    feet = mesh.copy()
    for part, inner in ((mesh, True), (feet, False)):
        region = bmesh.new()
        region.from_mesh(part)
        bmesh.ops.bisect_plane(
            region, geom=list(region.verts) + list(region.edges) + list(region.faces),
            dist=.000001, plane_co=(0, 0, .137), plane_no=(0, 0, 1),
            clear_inner=inner, clear_outer=not inner,
        )
        loose = [v for v in region.verts if not v.link_faces]
        bmesh.ops.delete(region, geom=loose, context="VERTS")
        region.to_mesh(part)
        region.free()
        part.update()
    return feet


def export():
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    snapshots = []
    for name, (label, part) in PARTS.items():
        source = bpy.data.objects[name].evaluated_get(depsgraph)
        mesh = bpy.data.meshes.new_from_object(source, preserve_all_data_layers=True, depsgraph=depsgraph)
        if part == "body" and len(mesh.vertices) != 5184:
            raise ValueError("Update the authored hand ranges after changing the body topology")
        mesh.validate(clean_customdata=False)
        if part == "shirt":
            prepare_cloth(mesh)
        mesh.transform(Matrix.Translation(Vector((-CENTER_X, 0., 0.))) @ source.matrix_world)
        if part == "legs":
            snapshots.append(("Fitted_feet", part, split_feet(mesh)))
        snapshots.append((label, part, mesh))
    rig = build_rig()
    export_nodes = [rig]
    for label, part, mesh in snapshots:
        obj = bpy.data.objects.new(label, mesh)
        bpy.context.collection.objects.link(obj)
        obj.parent = rig
        group_map = {}
        for vertex in mesh.vertices:
            weighted = skin_weights(part, vertex.co, vertex.index)
            weights = sorted(weighted.items(), key=lambda pair: pair[1], reverse=True)[:4]
            weights = [(name, value) for name, value in weights if value > .0001]
            total = sum(value for _, value in weights)
            assert total > 0, (label, vertex.index)
            for name, weight in weights:
                assert name in rig.data.bones, (label, name)
                if name not in group_map:
                    group_map[name] = obj.vertex_groups.new(name=name)
                group_map[name].add([vertex.index], weight / total, "REPLACE")
        if part == "body":
            trim_covered_skin(mesh)
        deform = obj.modifiers.new("Rig", "ARMATURE")
        deform.object = rig
        export_nodes.append(obj)
    export_nodes.extend(fit_wardrobe(rig))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in export_nodes:
        obj.select_set(True)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT),
        export_format="GLB",
        use_selection=True,
        export_skins=True,
        export_yup=True,
        export_animations=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(result)


if __name__ == "__main__":
    export()
