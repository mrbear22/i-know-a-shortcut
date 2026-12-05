"""Export Jacques's approved fitting scene as his game-ready body.

blender -b art/characters/jacques.blend --python-exit-code 1 -P tools/blender/export_fitted_explorer.py [-- OUTPUT.glb]
"""
import sys
from pathlib import Path
from bisect import bisect_right
from math import atan2, ceil, cos, sin
from runpy import run_path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else ROOT / "assets" / "characters" / "jacques.glb"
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
BODY_SOURCE = next(name for name, (_, part) in PARTS.items() if part == "body")
TANK_SOURCE = next(name for name, (_, part) in PARTS.items() if part == "shirt")
SHORTS_SOURCE = next(name for name, (_, part) in PARTS.items() if part == "shorts")
# Shoulder, elbow and wrist of the right arm before centring.
ARM_JOINTS = ((-.369, -.006, .853), (-.651, -.007, .842), (-.824, -.016, .847))
# Sleeves continue the tank top's neckline and armholes, so a shirt never parts at the shoulder.
SLEEVED_SHIRTS = ("Shirt", "Shirt_long")
SHORT_SLEEVE_END = .435
SLEEVE_EASE = .016
SLEEVE_RING_SPACING = .045
# Pieces that sit on a garment follow its new surface island by island.
GARMENT_DETAILS = {
    "Shirt_collar": "Shirt", "Shirt_placket": "Shirt", "Shirt_details": "Shirt", "Shirt_flowers": "Shirt",
    "Shirt_tree": "Shirt", "Field_shirt_panel": "Shirt", "Jacket_zip": "Shirt_long", "Jacket_hood": "Shirt_long",
    "Vest_details": "Vest", "Vest_binding_L": "Vest", "Vest_binding_R": "Vest",
}
SLEEVE_CUFFS = {"Shirt_cuffs": "Shirt", "Jacket_cuffs": "Shirt_long"}
# Garments worn over the shirt: how far they stand off it and how widely each lift is shared.
OVER_SHIRT = {"Vest": (.015, .045)}
WEARABLES = run_path(str(Path(__file__).with_name("fit_explorer_wearables.py")))
# Backpack straps cross the shoulder, pass outside the chest pockets and wrap under the arm into the pack.
PACK_STRAPS = {"Pack_straps": ("Shirt",), "Pack_straps_vest": ("Shirt", "Vest")}
STRAP_HALF_WIDTH = .017
STRAP_THICKNESS = .008
STRAP_GAP = .006
STRAP_ROUTE = (
    # x, z and the outward direction to the garment surface. None starts the ray on the body axis.
    # The strap ends inside the pack, at the top and at the lower side.
    (.19, .89, (0., 1., .6)),
    (.24, None, (0., 0., 1.)),
    (.25, .89, (0., -1., .5)),
    (.255, .79, (0., -1., 0.)),
    (.265, .70, (0., -1., 0.)),
    (.30, .645, (.6, -1., 0.)),
    (None, .632, (1., -.15, 0.)),
    (None, .622, (1., .6, 0.)),
    (.2, .615, (0., 1., 0.)),
)
# Directions that lay the strap on the back where it enters the pack.
STRAP_PACK_ENDS = ((0., 1., .3), (0., 1., 0.))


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

        shoulder, elbow, wrist = (at(joint) for joint in ARM_JOINTS)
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


def canonical_mesh(name, evaluated=False):
    source = bpy.data.objects[name]
    if evaluated:
        depsgraph = bpy.context.evaluated_depsgraph_get()
        mesh = bpy.data.meshes.new_from_object(source.evaluated_get(depsgraph), depsgraph=depsgraph)
    else:
        mesh = source.data.copy()
    mesh.transform(Matrix.Translation(Vector((-CENTER_X, 0., 0.))) @ source.matrix_world)
    return mesh


def arm_axis(x):
    """Centre of the arm cross-section at a distance x from the body's midline."""
    joints = [side_point(joint, "L") for joint in ARM_JOINTS]
    return Vector((x, remap(x, [(j.x, j.y) for j in joints]), remap(x, [(j.x, j.z) for j in joints])))


def surface_radius(surface, x, angle):
    """Distance from the arm axis to the outside of a surface, at x and an angle around the arm."""
    centre = arm_axis(x)
    direction = Vector((0., cos(angle), sin(angle)))
    hit = surface.ray_cast(centre + direction * .6, -direction, .6)[0]
    return (hit.yz - centre.yz).length if hit is not None else None


def outward(point, normal):
    """Turn a normal of a two-sided cloth shell away from the body."""
    if abs(point.x) > .33:
        inside = arm_axis(abs(point.x))
        inside.x = point.x
    else:
        inside = Vector((point.x * .3, -.02, min(point.z, .8)))
    return normal if normal.dot(point - inside) >= 0. else -normal


def nearest_outside(host, point):
    nearest, normal, _, _ = host.find_nearest(point)
    return (None, None) if nearest is None else (nearest, outward(nearest, normal))


def mesh_bvh(*meshes):
    points, faces = [], []
    for mesh in meshes:
        faces.extend([len(points) + i for i in p.vertices] for p in mesh.polygons)
        points.extend(v.co.copy() for v in mesh.vertices)
    return BVHTree.FromPolygons(points, faces)


def islands(mesh):
    region = bmesh.new()
    region.from_mesh(mesh)
    seen = set()
    for start in region.verts:
        if start.index in seen:
            continue
        stack, found = [start], []
        while stack:
            vert = stack.pop()
            if vert.index in seen:
                continue
            seen.add(vert.index)
            found.append(vert.index)
            stack.extend(edge.other_vert(vert) for edge in vert.link_edges)
        yield found
    region.free()


def boundary_loops(region):
    edges = {}
    for edge in region.edges:
        if edge.is_boundary:
            for vert in edge.verts:
                edges.setdefault(vert, []).append(edge.other_vert(vert))
    seen = set()
    for start in edges:
        if start in seen:
            continue
        loop, previous, vert = [], None, start
        while vert not in seen:
            seen.add(vert)
            loop.append(vert)
            previous, vert = vert, next(v for v in edges[vert] if v != previous) if previous else edges[vert][0]
        yield loop


def build_sleeved_shirt(material, sleeve_end, arm):
    """The tank top with each armhole drawn out into a sleeve around the fitted arm."""
    cage = canonical_mesh(TANK_SOURCE)
    region = bmesh.new()
    region.from_mesh(cage)
    bpy.data.meshes.remove(cage)
    for face in region.faces:
        face.material_index = 0
    armholes = [loop for loop in boundary_loops(region) if abs(sum(v.co.x for v in loop) / len(loop)) > .15]
    assert len(armholes) == 2, "The tank top must have two armholes"
    for loop in armholes:
        side = 1. if loop[0].co.x > 0. else -1.
        start = max(abs(v.co.x) for v in loop) + SLEEVE_RING_SPACING * .7
        centre = arm_axis(start)
        angles = [atan2(v.co.z - centre.z, v.co.y - centre.y) for v in loop]
        count = max(1, ceil((sleeve_end - start) / SLEEVE_RING_SPACING))
        previous = loop
        radii = [(v.co.yz - centre.yz).length - SLEEVE_EASE for v in loop]
        for step in range(count + 1):
            x = start + (sleeve_end - start) * step / count
            axis = arm_axis(x)
            radii = [surface_radius(arm, x, a) or r for a, r in zip(angles, radii)]
            ring = [region.verts.new((side * x, axis.y + (r + SLEEVE_EASE) * cos(a), axis.z + (r + SLEEVE_EASE) * sin(a)))
                    for a, r in zip(angles, radii)]
            for i in range(len(ring)):
                region.faces.new((previous[i], previous[i - 1], ring[i - 1], ring[i]))
            previous = ring
    bmesh.ops.recalc_face_normals(region, faces=region.faces)
    mesh = bpy.data.meshes.new("Fitted sleeved shirt cage")
    region.to_mesh(mesh)
    region.free()
    mesh.materials.append(material)
    obj = bpy.data.objects.new("Fitted sleeved shirt cage", mesh)
    bpy.context.collection.objects.link(obj)
    for modifier in bpy.data.objects[TANK_SOURCE].modifiers:
        copy = obj.modifiers.new(modifier.name, modifier.type)
        for prop in modifier.bl_rna.properties:
            if not prop.is_readonly and prop.identifier not in {"name", "vertex_group"}:
                try:
                    setattr(copy, prop.identifier, getattr(modifier, prop.identifier))
                except (AttributeError, TypeError, ValueError):
                    pass
    depsgraph = bpy.context.evaluated_depsgraph_get()
    shirt = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph), depsgraph=depsgraph)
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)
    return shirt


def follow_garment(mesh, old_host, new_host):
    """Move each island of a detail to the same height above the garment's new surface."""
    for island in islands(mesh):
        centre = sum((mesh.vertices[i].co for i in island), Vector()) / len(island)
        old_point, old_normal = nearest_outside(old_host, centre)
        new_point, new_normal = nearest_outside(new_host, centre)
        if old_point is None or new_point is None:
            continue
        shift = new_point + new_normal * (centre - old_point).dot(old_normal) - centre
        for i in island:
            mesh.vertices[i].co += shift


def fit_cuffs(mesh, old_host, new_host, old_end, new_end):
    """Move each cuff with its sleeve opening and match the arm section under it."""
    for vert in mesh.vertices:
        side = -1. if vert.co.x < 0. else 1.
        source = abs(vert.co.x)
        target = source + new_end - old_end
        old_x = min(source, old_end - .01)
        new_x = min(target, new_end - .01)
        old_axis = arm_axis(old_x)
        new_axis = arm_axis(new_x)
        offset = vert.co.yz - old_axis.yz
        angle = atan2(offset.y, offset.x)
        old, new = surface_radius(old_host, old_x, angle), surface_radius(new_host, new_x, angle)
        if old is None or new is None:
            continue
        offset *= max(.001, offset.length - old + new) / max(.001, offset.length)
        vert.co = (side * target, new_axis.y + offset.x, new_axis.z + offset.y)


def push_outside(mesh, host, clearance, reach=.03):
    """Lift a garment off the one under it, outward from the torso's axis. Neighbours within reach
    share the largest lift, so both sides of a thick shell and its edges move together."""
    lifts = []
    for vert in mesh.vertices:
        point, normal = nearest_outside(host, vert.co)
        depth = (vert.co - point).dot(normal) if point is not None else clearance
        lifts.append(max(0., clearance - depth))
    tree = KDTree(len(mesh.vertices))
    for vert in mesh.vertices:
        tree.insert(vert.co, vert.index)
    tree.balance()
    widest = [max(lifts[i] for _, i, _ in tree.find_range(vert.co, reach)) for vert in mesh.vertices]
    for vert in mesh.vertices:
        near = tree.find_range(vert.co, reach)
        lift = sum(widest[i] * (1. - d / reach) for _, i, d in near) / sum(1. - d / reach for _, _, d in near)
        vert.co += Vector((vert.co.x, vert.co.y + .02, 0.)).normalized() * lift


def strap_route(host, pack, side):
    def surface(x, z, direction):
        direction = Vector((side * direction[0], direction[1], direction[2])).normalized()
        base = Vector((side * x if x is not None else 0., 0., z if z is not None else 0.))
        if z is None:
            base.z = 2.
            direction = Vector((0., 0., 1.))
        hit, normal, _, _ = host.ray_cast(base + direction * .8 if z is not None else base, -direction, 3.)
        if hit is None:
            # A garment opening under the route: take the nearest edge of the cloth instead.
            hit, normal = nearest_outside(host, Vector((base.x, 0., z if z is not None else 1.1)))
        return hit + outward(hit, normal) * STRAP_GAP

    lo = Vector([min(p[k] for p in pack) for k in range(3)])
    hi = Vector([max(p[k] for p in pack) for k in range(3)])
    points = [Vector((side * .13, lo.y + .03, hi.z - .035))]
    points.extend(surface(*point) for point in STRAP_ROUTE)
    points.append(Vector((side * (hi.x - .035), lo.y + .05, lo.z + .06)))
    outward_at = [Vector((side * d[0], d[1], d[2])).normalized()
                  for d in (STRAP_PACK_ENDS[0], *(d for _, _, d in STRAP_ROUTE), STRAP_PACK_ENDS[1])]
    route = []
    for i in range(len(points) - 1):
        p0, p1, p2, p3 = (points[max(0, min(len(points) - 1, k))] for k in (i - 1, i, i + 1, i + 2))
        for step in range(10):
            t = step / 10
            point = .5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                          + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3)
            if step and outward_at[i] is not None and outward_at[i + 1] is not None:
                # Between surface points, lay the strap on the outermost cloth.
                direction = outward_at[i].lerp(outward_at[i + 1], t).normalized()
                hit, normal, _, _ = host.ray_cast(point + direction * .5, -direction, 1.)
                if hit is not None:
                    point = hit + outward(hit, normal) * STRAP_GAP
            route.append(point)
    route.append(points[-1])
    for point in route[1:-1]:
        nearest, normal = nearest_outside(host, point)
        if nearest is not None and (point - nearest).dot(normal) < STRAP_GAP:
            point += normal * (STRAP_GAP - (point - nearest).dot(normal))
    return route


def build_straps(host, pack, material):
    region = bmesh.new()
    for side in (-1., 1.):
        route = strap_route(host, pack, side)
        sections = []
        for i, point in enumerate(route):
            tangent = (route[min(i + 1, len(route) - 1)] - route[max(i - 1, 0)]).normalized()
            _, normal = nearest_outside(host, point)
            across = tangent.cross(normal).normalized()
            out = across.cross(tangent).normalized()
            if out.dot(normal) < 0.:
                out.negate()
            sections.append([region.verts.new(point + across * w + out * t) for w, t in (
                (-STRAP_HALF_WIDTH, 0.), (STRAP_HALF_WIDTH, 0.), (STRAP_HALF_WIDTH, STRAP_THICKNESS),
                (-STRAP_HALF_WIDTH, STRAP_THICKNESS))])
        for a, b in zip(sections, sections[1:]):
            for k in range(4):
                region.faces.new((a[k], a[k - 1], b[k - 1], b[k]))
        region.faces.new(sections[0])
        region.faces.new(list(reversed(sections[-1])))
    bmesh.ops.recalc_face_normals(region, faces=region.faces)
    mesh = bpy.data.meshes.new("Fitted pack straps")
    region.to_mesh(mesh)
    region.free()
    mesh.materials.append(material)
    return mesh


def tailor_garments(meshes):
    """Rebuild the shirts with joined sleeves and reseat everything worn over them."""
    body = canonical_mesh(BODY_SOURCE, evaluated=True)
    arm = mesh_bvh(body)
    bpy.data.meshes.remove(body)
    old_hosts = {}
    sleeve_ends = {}
    for name in SLEEVED_SHIRTS:
        old = meshes[name]
        sleeve_end = max(abs(v.co.x) for v in old.vertices)
        old_hosts[name] = (mesh_bvh(old), sleeve_end)
        sleeve_ends[name] = SHORT_SLEEVE_END if name == "Shirt" else sleeve_end
        meshes[name] = build_sleeved_shirt(old.materials[0], sleeve_ends[name], arm)
        bpy.data.meshes.remove(old)
    shorts = canonical_mesh(SHORTS_SOURCE, evaluated=True)
    WEARABLES["fit_trouser_waist"](meshes, shorts)
    WEARABLES["fit_waistband"](meshes, shorts)
    bpy.data.meshes.remove(shorts)
    shirt = mesh_bvh(meshes["Shirt"])
    for name, (clearance, reach) in OVER_SHIRT.items():
        old_hosts[name] = (mesh_bvh(meshes[name]), None)
        push_outside(meshes[name], shirt, clearance, reach)
    lining = meshes["Shirt"].copy()
    WEARABLES["fit_vest_lining"](lining, meshes["Vest"])
    meshes["Shirt_under_vest"] = lining
    new_hosts = {name: mesh_bvh(meshes[name]) for name in (*SLEEVED_SHIRTS, *OVER_SHIRT)}
    for name, host in GARMENT_DETAILS.items():
        if name in meshes:
            follow_garment(meshes[name], old_hosts[host][0], new_hosts[host])
    for name, host in SLEEVE_CUFFS.items():
        if name in meshes:
            fit_cuffs(meshes[name], old_hosts[host][0], new_hosts[host], old_hosts[host][1], sleeve_ends[host])
    pack = [v.co.copy() for v in meshes["Backpack"].vertices]
    for name, layers in PACK_STRAPS.items():
        material = meshes[name].materials[0]
        bpy.data.meshes.remove(meshes[name])
        meshes[name] = build_straps(mesh_bvh(*(meshes[layer] for layer in layers)), pack, material)
    for mesh in meshes.values():
        mesh.update()


def wardrobe_weights(name, source):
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
    return weights_at


def fit_wardrobe(rig):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(WARDROBE_SOURCE))
    donors = set(bpy.data.objects) - before
    sources = {}
    meshes = {}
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
        sources[name] = source
        meshes[name] = mesh
    tailor_garments(meshes)
    result = []
    for name, mesh in meshes.items():
        obj = bpy.data.objects.new("Fitted_temp_" + name, mesh)
        bpy.context.collection.objects.link(obj)
        source_name = "Shirt" if name == "Shirt_under_vest" else name.removesuffix("_trousers")
        bind_weights(obj, rig, wardrobe_weights(name, sources[source_name]))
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
    wardrobe = {obj.name: obj for obj in export_nodes}
    WEARABLES["fit_wearables"](wardrobe)
    export_nodes.extend(WEARABLES["skin_under_sleeves"](wardrobe, rig))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in export_nodes:
        obj.select_set(True)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT),
        export_format="GLB",
        use_selection=True,
        use_active_scene=True,
        export_skins=True,
        export_yup=True,
        export_animations=False,
    )
    if "FINISHED" not in result:
        raise RuntimeError(result)
    standardize_textures = run_path(str(Path(__file__).with_name("character_glb.py")))["standardize_textures"]
    standardize_textures(OUTPUT)


if __name__ == "__main__":
    export()
