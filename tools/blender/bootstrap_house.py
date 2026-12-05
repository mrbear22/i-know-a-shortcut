"""Build the crew's house, the lobby between expeditions, and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/bootstrap_house.py -- NEW_DIRECTORY

Two floors around an open atrium. Layout coordinates use Godot's (x, up, z) frame.
The export includes visual meshes, -colonly collision geometry, and the Spawn,
TVScreen, Spot_*, Sign_* and Lamp_* markers consumed by the lobby.
"""
from math import atan2, cos, hypot, pi, sin, tau
from pathlib import Path
from random import Random
from sys import path as module_path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import bpy
from mathutils import Matrix, Vector

module_path.insert(0, str(Path(__file__).resolve().parent))
from bootstrap_output import new_output_directory
from export_house import export_house_scene
from house_materials import textured

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "art/lobby/sources"
OUTPUT = new_output_directory()
H = 7.2
LOFT = 3.32
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def material(name, rgb, roughness=0.8, glow=0.0, metallic=0.0):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    shader = next(n for n in value.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if glow:
        shader.inputs["Emission Color"].default_value = (*rgb, 1)
        shader.inputs["Emission Strength"].default_value = glow
    return value


def _blender(point):
    x, y, z = point
    return (x, -z, y)


def box(name, center, size, surface):
    cx, cy, cz = center
    sx, sy, sz = (s * 0.5 for s in size)
    points = [(cx + dx * sx, cy + dy * sy, cz + dz * sz) for dx in (-1, 1) for dy in (-1, 1) for dz in (-1, 1)]
    # Corner index = 4*ix + 2*iy + iz; faces wound outward in Godot's frame.
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    data = bpy.data.meshes.new(name)
    data.from_pydata([_blender(p) for p in points], [], faces)
    data.validate()
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    if surface:
        data.materials.append(surface)
    return obj


def solid(name, center, size):
    # Keep the suffix at the end even when several objects share a furniture name.
    suffix = "-colonly"
    candidate = name + suffix
    index = 2
    while candidate in bpy.data.objects:
        candidate = f"{name} {index}{suffix}"
        index += 1
    assign(box(candidate, center, size, None), None)


def marker(name, at, yaw=0.0, **props):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = "ARROWS"
    obj.empty_display_size = 0.3
    obj.location = _blender(at)
    obj.rotation_euler = (0.0, 0.0, yaw)
    for key, value in props.items():
        obj[key] = value
    collection.objects.link(obj)
    return obj


def furniture(name, source, keep, scale, yaw, origin, at, drop=()):
    """Bring meshes from a downloaded model (see SOURCES) into the room.

    `keep` names the nodes to take (None takes all but `drop`); a node is taken with
    everything under it. `origin` is a point in the source's Blender frame and its units;
    it lands on `at` (Godot frame, metres) after scaling and turning by `yaw` about the up axis.
    """
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(source))
    bpy.context.view_layer.update()
    added = [o for o in bpy.data.objects if o not in before]

    def lineage(obj):
        names = set()
        while obj:
            names.add(obj.name)
            obj = obj.parent
        return names

    place = (Matrix.Translation(Vector(_blender(at))) @ Matrix.Rotation(yaw, 4, "Z")
             @ Matrix.Scale(scale, 4) @ Matrix.Translation(-Vector(origin)))
    taken = []
    for obj in added:
        names = lineage(obj)
        if obj.type == "MESH" and (keep is None or names & keep) and not names & set(drop):
            taken.append((obj, place @ obj.matrix_world))
    for obj, world in taken:
        obj.parent = None
        obj.matrix_world = world
        obj.name = f"{name}_{obj.name}"
        assign(obj, None)
    for obj in added:
        if all(obj is not kept for kept, _world in taken):
            bpy.data.objects.remove(obj, do_unlink=True)
    if not taken:
        raise RuntimeError(f"{name}: nothing taken from {source.name}")


# Dark timber, old masonry and dyed fabric under warm practical lights.
OAK = textured(material("Oiled oak", (0.255, 0.139, 0.071)), "wood", 0.66)
FLOOR = [textured(material(f"Pine boards {i}", (v, v * 0.61, v * 0.38)), "wood", 0.70)
         for i, v in enumerate((0.199, 0.225, 0.255, 0.280))]
WALNUT = textured(material("Smoked timber", (0.108, 0.058, 0.034)), "wood", 0.74)
PLASTER = textured(material("Brushed warm limewash", (0.46, 0.39, 0.30), 0.96), "route paint", 4.25)
OLIVE = textured(material("Fir green enamel", (0.058, 0.115, 0.085)), "wood", 0.68)
CEILING = textured(material("Ochre ceiling wash", (0.222, 0.172, 0.120), 0.97), "route paint", 4.8)
MORTAR = textured(material("Recessed lime mortar", (0.21, 0.159, 0.115)), "brick", 0.83)
BRICKS = [textured(material(f"Salvaged brick {i}", color), "brick", 0.63)
          for i, color in enumerate(((0.27, 0.088, 0.045), (0.33, 0.118, 0.062),
                                     (0.39, 0.157, 0.084), (0.23, 0.077, 0.048)))]
STONES = [textured(material(f"River stone {i}", color), "brick", 0.80)
          for i, color in enumerate(((0.30, 0.29, 0.24), (0.37, 0.35, 0.29),
                                     (0.43, 0.39, 0.31), (0.24, 0.246, 0.21)))]
IRON = material("Blackened steel", (0.032, 0.028, 0.024), 0.42, metallic=0.45)
BRASS = material("Antique brass", (0.57, 0.31, 0.104), 0.32, metallic=0.65)
AMBER = material("Amber diffuser", (1.0, 0.54, 0.19), 0.55, glow=1.9)
LINEN = material("Linen diffuser", (1.0, 0.75, 0.43), 0.72, glow=0.85)
GLASS = material("Blue hour", (0.071, 0.126, 0.222), 0.89, glow=0.38)
MIRROR = material("Silvered mirror glass", (0.26, 0.32, 0.31), 0.24, metallic=0.81)
LEATHER = textured(material("Worn oxblood leather", (0.24, 0.065, 0.028), 0.78), "leather", 0.66)
VELVET = textured(material("Moss upholstery", (0.085, 0.17, 0.115), 0.95), "woven", 0.37)
CLOTH = textured(material("Undyed flax", (0.59, 0.44, 0.265), 0.97), "woven", 0.48)
RUST = material("Burnt terracotta", (0.46, 0.13, 0.06), 0.9)
TEAL = textured(material("Indigo wool", (0.042, 0.109, 0.113), 0.96), "woven", 0.43)
PAPER = textured(material("Field paper", (0.68, 0.565, 0.355)), "plaster", 0.52)
RUG_RED = textured(material("Madder wool", (0.32, 0.067, 0.046)), "woven", 0.43)
CERAMIC_GREEN = material("Bottle green tile glaze", (0.075, 0.142, 0.122), 0.49)
CERAMIC = textured(material("Crackled ivory glaze", (0.62, 0.61, 0.49), 0.46), "plaster", 0.44)
SLATE = textured(material("Blue slate", (0.10, 0.144, 0.140), 0.69), "brick", 0.79)
COPPER = material("Dark copper", (0.48, 0.18, 0.08), 0.5, metallic=0.6)
COAL = material("Firebox soot", (0.026, 0.017, 0.013))
EMBER = material("Coals", (0.98, 0.18, 0.035), glow=2.1)
CORK = material("Cork", (0.36, 0.21, 0.095))
SOIL = material("Potting soil", (0.065, 0.04, 0.025))
SCREEN = material("Laptop display", (0.036, 0.10, 0.085), glow=0.65)
PIXEL = material("Screen accents", (0.37, 0.83, 0.63), glow=1.5)

rng = Random(421)
masonry_rng = Random(918)
collection = bpy.context.collection


def zone(name):
    global collection
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)


def assign(obj, surface):
    if surface:
        obj.data.materials.append(surface)
    for owner in list(obj.users_collection):
        owner.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def surface_uv(obj, surface):
    if not surface or "lodge_uv_meters" not in surface:
        return
    mesh = obj.data
    uv = mesh.uv_layers.new(name="Surface")
    tile = surface["lodge_uv_meters"]
    grain = surface["lodge_uv_grain"]
    lengths = [max(v.co[i] for v in mesh.vertices) - min(v.co[i] for v in mesh.vertices) for i in range(3)]
    # Use the long dimension for the grain and meter-based UVs on every face.
    offset = (sum(map(ord, obj.name)) % 67) / 67
    for polygon in mesh.polygons:
        normal_axis = max(range(3), key=lambda i: abs(polygon.normal[i]))
        u, v = [i for i in range(3) if i != normal_axis]
        if grain and lengths[u] > lengths[v]:
            u, v = v, u
        for index in polygon.loop_indices:
            point = mesh.vertices[mesh.loops[index].vertex_index].co
            uv.data[index].uv = (point[u] / (tile * (0.52 if grain else 1)) + offset,
                                 point[v] / (tile * (3.3 if grain else 1)) + offset * 0.7)


def block(name, at, size, surface, bevel=0.0, tilt=0.0):
    obj = box(name, (0, 0, 0), size, None)
    assign(obj, surface)
    surface_uv(obj, surface)
    obj.location = _blender(at)
    obj.rotation_euler.x = tilt
    if bevel:
        modifier = obj.modifiers.new("Soft edges", "BEVEL")
        modifier.width = bevel
        modifier.segments = 3
        modifier.harden_normals = True
    return obj


def tapered(name, at, height, bottom, top, surface, sides=24):
    bpy.ops.mesh.primitive_cone_add(vertices=sides, radius1=bottom, radius2=top,
                                   depth=height, location=_blender(at))
    obj = bpy.context.object
    obj.name = name
    for face in obj.data.polygons:
        face.use_smooth = len(face.vertices) == 4
    return assign(obj, surface)


def beam(name, start, end, width, depth, surface, bevel=0.0):
    a, b = Vector(_blender(start)), Vector(_blender(end))
    obj = block(name, (0, 0, 0), (width, (b - a).length, depth), surface, bevel)
    obj.location = (a + b) * 0.5
    obj.rotation_euler = (b - a).to_track_quat("Z", "Y").to_euler()
    return obj


def profile(name, points, faces, surface):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([_blender(p) for p in points], [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if surface:
        obj.data.materials.append(surface)
        surface_uv(obj, surface)
    return obj


def floor_prism(name, footprint, bottom, top, surface):
    """Extrude a clockwise footprint as viewed from above (+X right, +Z down)."""
    count = len(footprint)
    points = [(x, y, z) for y in (bottom, top) for x, z in footprint]
    lower = tuple(range(count))
    upper = tuple(range(count * 2 - 1, count - 1, -1))
    faces = [lower, upper]
    for i in range(count):
        j = (i + 1) % count
        faces.append((j, i, i + count, j + count))
    return profile(name, points, faces, surface)


def diagonal_wall(name, a, b, bottom, height, depth, surface):
    ax, az = a
    bx, bz = b
    angle = atan2(bx - ax, bz - az)
    middle = ((ax + bx) / 2, bottom + height / 2, (az + bz) / 2)
    size = (depth, height, hypot(bx - ax, bz - az) + 0.035)
    wall = block(name, middle, size, surface, 0.015)
    wall.rotation_euler.z = angle
    collider = block(name + "-colonly", middle, size, None)
    collider.rotation_euler.z = angle


def light(name, at, energy, reach, tint="#ffc787", shadows=False):
    marker("Lamp_" + name, at, Energy=energy, Range=reach, Tint=tint, Shadows=shadows)


def pendant(name, x, z, y, energy, reach, width=0.48, shadows=False, ceiling=H - 0.11):
    beam("Pendant cable", (x, y, z), (x, ceiling, z), 0.022, 0.022, IRON)
    tapered("Spun brass shade", (x, y, z), 0.21, width / 2, 0.105, BRASS)
    tapered("Glowing inner shade", (x, y - 0.106, z), 0.022, width * 0.43, width * 0.43, LINEN)
    light(name, (x, y - 0.27, z), energy, reach, shadows=shadows)


def sconce(name, x, y, z, energy, reach):
    block("Sconce backplate", (x, y, z - 0.12), (0.16, 0.4, 0.045), IRON, 0.02)
    block("Sconce arm", (x, y - 0.13, z), (0.035, 0.035, 0.27), BRASS)
    tapered("Sconce glass", (x, y, z + 0.05), 0.32, 0.105, 0.085, LINEN)
    light(name, (x, y, z + 0.32), energy, reach)


def stonework(name, x0, x1, z, y0, y1, depth, materials, course, width, mask=()):
    """Lay staggered courses in X/Y. Mask intervals leave space for openings and trim."""
    rows = round((y1 - y0) / course)
    course = (y1 - y0) / rows
    for row in range(rows):
        low = y0 + row * course
        high = low + course
        spans = [(x0, x1)]
        for cx, radius, spring, triumph in mask:
            if low >= spring + triumph:
                continue
            swept = radius * (max(0, 1 - (max(low - spring, 0) / triumph) ** 2) ** 0.5)
            cut_a, cut_b = cx - swept, cx + swept
            spans = [(max(a, lo), min(b, hi)) for a, b in spans
                     for lo, hi in ((x0, cut_a), (cut_b, x1)) if min(b, hi) - max(a, lo) > 0.025]
        for a, b in spans:
            step = width * (0.44 if row % 2 else 0.88)
            while a < b - 0.025:
                edge = min(b, a + step)
                if b - edge < 0.095:
                    edge = b
                dx = edge - a
                if dx > 0.022:
                    stone = block(name, ((a + edge) * 0.5, (low + high) * 0.5 + masonry_rng.uniform(-0.005, 0.005),
                                         z + masonry_rng.uniform(-0.014, 0.014)),
                                  (dx - 0.015, course - 0.014, depth), masonry_rng.choice(materials),
                                  min(0.013, dx * 0.18))
                    stone.rotation_euler.y = masonry_rng.uniform(-0.027, 0.027)
                a = edge
                step = width * masonry_rng.uniform(0.79, 1.23)


def rug(name, x, y, z, w, d, base, border):
    block(name, (x, y + 0.007, z), (w, 0.014, d), base, 0.006)
    short_side = min(w, d)
    line = min(0.018, short_side * 0.034)
    for inset in (min(0.09, short_side * 0.13), min(0.15, short_side * 0.22)):
        for sign in (-1, 1):
            block("Woven border", (x + sign * (w / 2 - inset), y + 0.014, z),
                  (line, 0.004, d - 2 * inset + line), border)
            block("Woven border", (x, y + 0.014, z + sign * (d / 2 - inset)),
                  (w - 2 * inset - line, 0.004, line), border)
    if short_side >= 0.60:
        fringe_length = min(0.055, short_side * 0.08)
        for sign in (-1, 1):
            for i in range(int(w * 14)):
                block("Rug fringe", (x - w / 2 + 0.045 + i / 14, y + 0.005,
                                     z + sign * (d / 2 + fringe_length * 0.46)),
                      (0.014, 0.008, fringe_length), border)


def sofa(name, x, y, z, width, surface, facing=1, seats=3):
    block(name + " walnut frame", (x, y + 0.24, z), (width, 0.23, 0.94), WALNUT, 0.05)
    block(name + " padded back", (x, y + 0.66, z - 0.40 * facing), (width, 0.69, 0.25), surface, 0.10)
    for side in (-1, 1):
        block(name + " armrest", (x + side * (width / 2 - 0.1), y + 0.46, z),
              (0.21, 0.39, 0.91), surface, 0.09)
        for offset in (-0.33, 0.33):
            block(name + " foot", (x + side * (width / 2 - 0.15), y + 0.065, z + offset),
                  (0.105, 0.13, 0.105), WALNUT, 0.022)
    span = (width - 0.44) / seats
    for i in range(seats):
        sx = x + (i + 0.5 - seats / 2) * span
        block(name + " seat cushion", (sx, y + 0.39, z + 0.048 * facing),
              (span - 0.025, 0.18, 0.68), surface, 0.078)
        block(name + " lumbar cushion", (sx, y + 0.67, z - 0.23 * facing),
              (span - 0.045, 0.47, 0.17), surface, 0.072, tilt=-0.15 * facing)
    for side, textile in ((-1, CLOTH), (1, TEAL)):
        if seats == 1 and side > 0:
            break
        pillow = block("Throw pillow", (x + side * width * 0.25, y + 0.63, z - 0.13 * facing),
                       (0.34, 0.34, 0.15), textile, 0.07, tilt=-0.22 * facing)
        pillow.rotation_euler.y = side * 0.28
    solid(name, (x, y + 0.50, z), (width, 1.0, 1.04))


def table(name, x, y, z, width, depth, height):
    block(name + " top", (x, y + height - 0.045, z), (width, 0.09, depth), OAK, 0.038)
    for side in (-1, 1):
        for end in (-1, 1):
            a = (x + side * (width / 2 - 0.12), y + height - 0.08, z + end * (depth / 2 - 0.10))
            b = (x + side * (width / 2 - 0.06), y, z + end * (depth / 2 - 0.055))
            beam("Tapered table leg", a, b, 0.07, 0.07, WALNUT, 0.012)
    solid(name, (x, y + height / 2, z), (width, height, depth))


def books(x, y, z, number):
    for i in range(number):
        height = rng.uniform(0.18, 0.29)
        book = block("Clothbound book", (x + i * 0.084, y + height / 2, z), (0.074, height, 0.19),
                     rng.choice((RUST, TEAL, OLIVE, CLOTH, WALNUT)), 0.012)
        book.rotation_euler.y = rng.uniform(-0.05, 0.05)
        block("Gilt spine", (x + i * 0.084, y + height - 0.05, z + 0.098), (0.048, 0.012, 0.007), BRASS)


def cabinet(name, x, y, z, width, height, depth, sections):
    block(name + " case", (x, y + height * 0.50, z), (width, height, depth), WALNUT, 0.028)
    block(name + " oak top", (x, y + height, z), (width + 0.09, 0.085, depth + 0.07), OAK, 0.024)
    for i in range(sections):
        cx = x + (i + 0.5 - sections / 2) * width / sections
        block(name + " panel", (cx, y + height * 0.50, z + depth / 2),
              (width / sections - 0.065, height - 0.14, 0.055), OAK, 0.022)
        block("Inset drawer pull", (cx, y + height * 0.69, z + depth / 2 + 0.04),
              (0.16, 0.038, 0.034), BRASS, 0.012)
    solid(name, (x, y + height / 2, z), (width + 0.09, height + 0.085, depth + 0.07))


def cup(x, y, z, surface):
    tapered("Ceramic cup", (x, y + 0.051, z), 0.102, 0.042, 0.052, surface)
    tapered("Coffee", (x, y + 0.103, z), 0.007, 0.044, 0.044, WALNUT)
    bpy.ops.mesh.primitive_torus_add(major_segments=12, minor_segments=6, major_radius=0.027,
                                    minor_radius=0.008, location=_blender((x + 0.056, y + 0.055, z)),
                                    rotation=(pi / 2, 0, 0))
    bpy.context.object.name = "Cup handle"
    assign(bpy.context.object, surface)
def pack_prop(archive, asset, at, height, yaw=0.0, root_anchor=False):
    source = next((ROOT / "assets/free").glob(archive + "-*.zip"))
    with ZipFile(source) as pack, TemporaryDirectory() as directory:
        member = next(name for name in pack.namelist() if name.endswith(f"/FBX/{asset}.fbx"))
        file = Path(directory) / f"{asset}.fbx"
        file.write_bytes(pack.read(member))
        prior = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=str(file))
    bpy.context.view_layer.update()
    added = [obj for obj in bpy.data.objects if obj not in prior]
    meshes = [obj for obj in added if obj.type == "MESH"]
    points = [obj.matrix_world @ vertex.co for obj in meshes for vertex in obj.data.vertices]
    bottom, top = min(p.z for p in points), max(p.z for p in points)
    footprint = [point for point in points if point.z <= bottom + (top - bottom) * 0.06] if root_anchor else points
    cx = (min(p.x for p in footprint) + max(p.x for p in footprint)) / 2
    cy = (min(p.y for p in footprint) + max(p.y for p in footprint)) / 2
    center = Vector((cx, cy, bottom))
    transform = (Matrix.Translation(Vector(_blender(at))) @ Matrix.Rotation(yaw, 4, "Z")
                 @ Matrix.Scale(height / (top - bottom), 4) @ Matrix.Translation(-center))
    placements = [(obj, transform @ obj.matrix_world) for obj in meshes]
    for obj, matrix in placements:
        obj.parent = None
        obj.matrix_world = matrix
        obj.name = asset
        for mat in obj.data.materials:
            if mat and mat.use_nodes:
                shader = next((node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED"), None)
                if shader and not shader.inputs["Alpha"].is_linked:
                    # These solid props ship with zero FBX material opacity.
                    shader.inputs["Alpha"].default_value = 1.0
        assign(obj, None)
    for obj in added:
        if obj.type != "MESH":
            bpy.data.objects.remove(obj, do_unlink=True)


def planter(x, y, z, radius, height, asset, leaves, collision=False):
    tapered("Glazed terracotta planter", (x, y + height / 2, z), height, radius * 0.68, radius, RUST)
    tapered("Planter rim", (x, y + height - 0.03, z), 0.065, radius * 1.025, radius * 1.05, RUST)
    tapered("Inset soil", (x, y + height + 0.006, z), 0.018, radius * 0.91, radius * 0.91, SOIL)
    yaw = pi / 2 if asset == "PalmTree_2" else rng.uniform(-pi, pi)
    pack_prop("Ultimate Nature Pack - Jun 2019", asset, (x, y + height - 0.025, z), leaves, yaw, root_anchor=True)
    if collision:
        solid("Planter", (x, y + height / 2, z), (2.1 * radius, height, 2.1 * radius))


def tile_floor(name, x0, x1, z0, z1, colors, pitch):
    nx, nz = round((x1 - x0) / pitch), round((z1 - z0) / pitch)
    sx, sz = (x1 - x0) / nx, (z1 - z0) / nz
    block(name + " grout", ((x0 + x1) / 2, 0.014, (z0 + z1) / 2), (x1 - x0, 0.025, z1 - z0), MORTAR)
    for row in range(nz):
        for col in range(nx):
            block(name, (x0 + (col + 0.5) * sx, 0.025, z0 + (row + 0.5) * sz),
                  (sx - 0.012, 0.023, sz - 0.012), colors[(row + col) % len(colors)])


def wash_tiles(x0, x1, z, rows, primary, accent):
    columns = round((x1 - x0) / 0.27)
    pitch = (x1 - x0) / columns
    for row in range(rows):
        for col in range(columns):
            block("Glazed wall tile", (x0 + (col + 0.5) * pitch, (row + 0.5) * 0.202, z),
                  (pitch - 0.009, 0.194, 0.046), accent if row == rows - 1 or (row + col) % 8 == 0 else primary,
                  0.008)


def enamel_basin(name, x, y, z, width, length, depth, exterior=IRON):
    count = 40
    rings = ((0.74, y - depth * 0.77), (1.0, y), (0.89, y - 0.015), (0.72, y - depth * 0.64))
    points = [(x + cos(angle) * width / 2 * radius, level, z + sin(angle) * length / 2 * radius)
              for radius, level in rings for angle in (tau * i / count for i in range(count))]
    faces = []
    for row in range(len(rings) - 1):
        for i in range(count):
            j = (i + 1) % count
            faces.append((row * count + i, (row + 1) * count + i, (row + 1) * count + j, row * count + j))
    faces.append(tuple(range(count * 4 - 1, count * 3 - 1, -1)))
    obj = profile(name, points, faces, CERAMIC)
    obj.data.materials.append(exterior)
    for face in obj.data.polygons:
        face.material_index = int(face.index < count)
        face.use_smooth = face.index < len(faces) - 1
    return obj


def faucet(x, y, z):
    beam("Copper faucet riser", (x, y, z), (x, y + 0.20, z), 0.044, 0.044, COPPER, 0.012)
    beam("Copper faucet spout", (x, y + 0.19, z), (x, y + 0.16, z + 0.16), 0.038, 0.038, COPPER, 0.012)
    for dx in (-0.11, 0.11):
        tapered("Tap wheel", (x + dx, y + 0.054, z), 0.035, 0.056, 0.055, BRASS, 10)


def crew_frame(id, at, width, yaw=0, roll=0, tabletop=False, wood=WALNUT):
    height = width * 9 / 16
    margin = 0.032 + width * 0.034
    x, y, z = at
    if tabletop:
        y += height / 2 + margin
    rotation = (Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(-0.12 if tabletop else 0.0, 4, "X")
                @ Matrix.Rotation(roll, 4, "Y"))
    pose = Matrix.Translation(Vector(_blender((x, y, z)))) @ rotation
    pieces = [
        block("Photograph timber frame", (0, 0, 0), (width + 2 * margin, height + 2 * margin, 0.047), wood, 0.013),
        block("Photograph ivory mount", (0, 0, 0.026), (width + margin, height + margin, 0.011), PAPER, 0.005),
        marker("Photo_" + id, (0, 0, 0.033), Width=width, Height=height),
    ]
    if tabletop:
        pieces.append(beam("Foldout photo frame easel", (0, 0.025, -0.024),
                           (0, -height / 2 - margin, -0.107), 0.035, 0.028, wood, 0.006))
    for obj in pieces:
        obj.matrix_world = pose @ Matrix.Translation(obj.location) @ obj.rotation_euler.to_matrix().to_4x4()


def crew_note(id, message, x, y, z, width, yaw=0):
    paper = block("Crew note pinned with tape", (x, y, z), (width, 0.18, 0.016), PAPER, 0.007)
    paper.rotation_euler.z = yaw
    marker("Sign_note_" + id, (x + sin(yaw) * 0.012, y, z + cos(yaw) * 0.012), yaw=yaw,
           Text=message, PixelSize=0.0009, Ink="#452a1e", Outline=0)


def wayfinding(name, text, position, width, yaw=0.0, actionable=False):
    x, y, z = position
    plaque = block(name + " plaque", position, (width, 0.19, 0.061), OLIVE if actionable else WALNUT, 0.020)
    plaque.rotation_euler.z = yaw
    marker("Sign_" + name, (x + sin(yaw) * 0.033, y, z + cos(yaw) * 0.033), yaw=yaw,
           Text=text, PixelSize=0.00165, Ink="#f4d887" if actionable else "#f4e8d0")
    if actionable:
        for side in (-1, 1):
            dx = side * (width / 2 - 0.073)
            block("Brass interaction marker", (x + dx * cos(yaw) + sin(yaw) * 0.04, y,
                  z - dx * sin(yaw) + cos(yaw) * 0.04), (0.032, 0.032, 0.032), AMBER, 0.008)


# The plan is drawn in one coordinate frame. Walls, apertures and slabs share its vertices.
def plan(x, z):
    return ((x - 300) * 0.035, (z - 220) * 0.042)


def room_wall(name, a, b, height, surface=PLASTER, base=0, depth=0.20):
    diagonal_wall(name, plan(*a), plan(*b), base, height, depth, surface)


def segments(name, points, height, surface=PLASTER, base=0):
    for i, (a, b) in enumerate(zip(points, points[1:])):
        room_wall(f"{name} {i + 1}", a, b, height, surface, base)


def slab(name, points, top, depth, surface):
    footprint = [plan(*point) for point in points]
    floor_prism(name, footprint, top - depth, top, surface)
    floor_prism(name + "-colonly", footprint, top - depth, top, None)


def brick_run(name, a, b, height, opening=()):
    ax, az = plan(*a)
    bx, bz = plan(*b)
    length = hypot(bx - ax, bz - az)
    before = set(collection.objects)
    spans = ((0, length),)
    if opening:
        center, radius, _, _ = opening[0]
        spans = ((0, center - radius), (center + radius, length))
    for start, stop in spans:
        at = ((start + stop) / 2, height / 2, 0)
        block(name + " lime core", at, (stop - start, height, 0.19), MORTAR)
        solid(name, at, (stop - start, height, 0.29))
    stonework(name + " bricks", 0, length, 0, 0, height, 0.275, BRICKS, 0.157, 0.36, opening)
    bpy.context.view_layer.update()
    placement = Matrix.Translation(Vector(_blender((ax, 0, az)))) @ Matrix.Rotation(-atan2(bz - az, bx - ax), 4, "Z")
    for obj in set(collection.objects) - before:
        obj.matrix_world = placement @ obj.matrix_world


def arch_portal(name, a, b, spring, rise, trim, *, base=0, top=0, wall=PLASTER, band=0.20, depth=0.30):
    ax, az = plan(*a)
    bx, bz = plan(*b)
    width = hypot(bx - ax, bz - az)
    radius = width / 2
    ux, uz = (bx - ax) / width, (bz - az) / width
    cx, cz = (ax + bx) / 2, (az + bz) / 2

    def arch_mesh(label, polygon, thickness, surface):
        points = [(cx + u * ux - d * uz, y, cz + u * uz + d * ux)
                  for d in (-thickness / 2, thickness / 2) for u, y in polygon]
        count = len(polygon)
        faces = [tuple(reversed(range(count))), tuple(range(count, 2 * count))]
        for i in range(count):
            j = (i + 1) % count
            faces.append((i, j, j + count, i + count))
        profile(label, points, faces, surface)

    for sign in (-1, 1):
        x = sign * (radius + band / 2)
        arch_mesh(name + " jamb", [(x - band / 2, base), (x + band / 2, base),
                                 (x + band / 2, spring), (x - band / 2, spring)], depth, trim[0])
    count = max(7, 2 * round(width / 0.44) + 1)
    for i in range(count):
        start, end = pi * (1 - i / count), pi * (1 - (i + 1) / count)
        gap = 0.012
        left = start if i == 0 else start - gap
        right = end if i + 1 == count else end + gap
        wedge = [(radius * cos(left), spring + rise * sin(left)),
                 (radius * cos(right), spring + rise * sin(right)),
                 ((radius + band) * cos(right), spring + (rise + band) * sin(right)),
                 ((radius + band) * cos(left), spring + (rise + band) * sin(left))]
        arch_mesh(name + " arch wedge", wedge, depth, trim[i % len(trim)] if i != count // 2 else trim[-1])
    if top:
        # One mesh for the spandrel avoids collision seams between the arch stones.
        underside = [(radius * cos(pi * (1 - i / count)), spring + rise * sin(pi * (1 - i / count)))
                      for i in range(count + 1)]
        fill = [*underside, (radius, top), (-radius, top)]
        arch_mesh(name + " arch backing", fill, 0.183, wall)
        arch_mesh(name + " arch backing-colonly", fill, 0.26, None)


def rail(name, a, b, y):
    ax, az = plan(*a)
    bx, bz = plan(*b)
    dx, dz = bx - ax, bz - az
    length = hypot(dx, dz)
    beam(name + " oak cap", (ax, y + 1.07, az), (bx, y + 1.07, bz), 0.09, 0.075, OAK, 0.02)
    count = max(1, round(length / 0.27))
    for i in range(count + 1):
        t = i / count
        block(name + " upright", (ax + dx * t, y + 0.535, az + dz * t),
              (0.061 if i % 4 == 0 else 0.026, 1.07, 0.036), IRON, 0.005)
    guard = block(name + "-colonly", ((ax + bx) / 2, y + 0.53, (az + bz) / 2),
                  (0.09, 1.06, length + 0.07), None)
    guard.rotation_euler.z = atan2(dx, dz)


zone("01 · Studio envelope")
wardrobe_corner_west, wardrobe_corner_south = (48, 278), (123, 373)
outline = [(48, 74), (231, 74), (266, 42), (460, 42), (491, 74), (529, 74), (554, 114),
           (554, 333), (501, 373), (304, 373), (273, 345), (220, 345), (185, 373),
           wardrobe_corner_south, wardrobe_corner_west]
slab("Continuous smoked pine studio floor", outline, 0, 0.22, FLOOR[1])
slab("Studio roof", outline, H + 0.22, 0.22, CEILING)
segments("Southwest envelope", [(220, 345), (185, 373), wardrobe_corner_south], H)
segments("West envelope", [wardrobe_corner_west, (48, 74),
          (231, 74), (266, 42), (460, 42), (491, 74), (529, 74), (554, 114), (554, 229)], H)
segments("South return", [(554, 270), (554, 333), (501, 373), (304, 373), (273, 345)], H)
arch_portal("Garage passage", (554, 229), (554, 270), 2.20, 0.47,
            (STONES[0], STONES[2], OAK), top=H, depth=0.34)
arch_portal("Main entrance", (220, 345), (273, 345), 2.18, 0.57,
            (BRICKS[1], BRICKS[3], OAK), top=H, depth=0.34)
# Recessed glass on the high interior wall shows the evening sky above the workspaces.
for x, z, width in ((-4.55, -5.98, 2.55), (-0.25, -7.29, 2.73), (4.05, -7.29, 2.7)):
    block("Studio dusk glazing", (x, 5.65, z), (width, 1.86, 0.12), GLASS, 0.025)
    for dx in (-width / 2, 0, width / 2):
        block("Tall window mullion", (x + dx, 5.65, z + 0.08), (0.064, 1.91, 0.105), WALNUT, 0.01)
    for h in (4.72, 5.94, 6.58):
        block("Window cross rail", (x, h, z + 0.08), (width + 0.08, 0.065, 0.10), WALNUT, 0.01)
west_x, west_z = plan(*wardrobe_corner_west)
corner_x, corner_z = plan(*wardrobe_corner_south)
for z in (-4.70, -1.66, 2.13, 5.65):
    wall_x = west_x + (corner_x - west_x) * max(0.0, (z - west_z) / (corner_z - west_z))
    beam("Raised studio roof tie", (wall_x + 0.08, 6.76, z), (8.72, 6.76, z), 0.32, 0.30, WALNUT, 0.035)
    for start, end in ((wall_x + 0.16, wall_x + 2.23), (8.55, 6.59)):
        beam("Roof tie knee", (start, 5.59, z), (end, 6.72, z),
             0.20, 0.24, WALNUT, 0.030)

zone("02 · Ground-floor brick spine")
for name, a, b in (
        ("Kitchen masonry", (48, 182), (153, 182)),
        ("Kitchen diagonal", (153, 182), (221, 125)),
        ("West portal pier", (221, 125), (255, 125)),
        ("Television brick wall", (349, 125), (436, 125)),
        ("Studio diagonal", (436, 125), (494, 176)),
        ("End pier", (494, 176), (521, 176))):
    brick_run(name, a, b, 2.98)
arch_portal("Equipment station", (255, 125), (349, 125), 2.12, 0.48,
            (BRICKS[1], BRICKS[3], BRICKS[2]), top=2.98, wall=MORTAR, depth=0.37)

zone("03 · A full second storey")
upstairs = [(48, 74), (231, 74), (266, 42), (460, 42), (491, 74), (529, 74), (554, 114),
            (554, 229), (517, 229), (517, 204), (483, 204), (431, 183), (231, 183), (171, 224), (48, 224)]
slab("Whole upper studio floor", upstairs, LOFT, 0.28, FLOOR[2])
edge = [(48, 224), (171, 224), (231, 183), (431, 183), (483, 204)]
for i, (a, b) in enumerate(zip(edge, edge[1:])):
    rail(f"Overview rail {i}", a, b, LOFT)
    ax, az = plan(*a)
    bx, bz = plan(*b)
    beam("Studio floor apron", (ax, LOFT - 0.17, az), (bx, LOFT - 0.17, bz),
         0.15, 0.33, OAK, 0.026)
# A deep timber apron ties the entire overhang together with a continuous
# recessed warm line and substantial diagonal braces back to the masonry.
for a, b in zip(edge, edge[1:]):
    ax, az = plan(*a)
    bx, bz = plan(*b)
    beam("Recessed soffit light", (ax, LOFT - 0.32, az - 0.045), (bx, LOFT - 0.32, bz - 0.045),
         0.042, 0.045, LINEN, 0.005)
for x, pz in ((-7.90, 224), (-5.46, 224), (-2.44, 183), (3.39, 183)):
    _, face_z = plan(0, pz)
    beam("Reclaimed cantilever knee", (x, 2.49, face_z - 0.82), (x, LOFT - 0.31, face_z - 0.09),
         0.20, 0.25, WALNUT, 0.025)
    light(f"Soffit bounce {x}", (x, LOFT - 0.52, face_z + 0.06), 0.68, 3.4, "#ffc78f")
rail("Lower landing side", (517, 204), (517, 229), LOFT)
rail("Far landing guard", (517, 229), (554, 229), LOFT)
room_wall("Edit studio brick back", (366, 42), (366, 95), H - LOFT, BRICKS[1], LOFT)
room_wall("Edit glass pilaster", (366, 95), (405, 123), H - LOFT, PLASTER, LOFT)
arch_portal("Edit room", (405, 123), (445, 151), LOFT + 2.14, 0.48,
            (OAK, OAK, WALNUT), base=LOFT, depth=0.36)
segments("Edit acoustic wing", [(445, 151), (464, 167)], H - LOFT, OLIVE, LOFT)
stair_x, foot_z = plan(500, 319)
_, top_z = plan(500, 204)
stair_w, count = 1.70, 19
depth, rise = (foot_z - top_z) / count, LOFT / count
for i in range(count):
    z = foot_z - (i + 0.50) * depth
    y = (i + 1) * rise
    block("Oak stair tread", (stair_x, y - 0.073, z), (stair_w, 0.147, depth + 0.016), OAK, 0.022)
    block("Timber riser", (stair_x, y - rise * 0.54, z + depth / 2), (stair_w, rise, 0.041), WALNUT, 0.010)
    if i % 3 == 1:
        block("Recessed stair marker light", (stair_x + 0.61, y - 0.058, z + depth / 2 + 0.026),
              (0.31, 0.024, 0.009), LINEN, 0.004)
theta = atan2(LOFT, foot_z - top_z)
flight = hypot(LOFT, foot_z - top_z)
block("Stair walking surface-colonly",
      (stair_x, LOFT / 2 - cos(theta) * 0.11, (foot_z + top_z) / 2 - sin(theta) * 0.11),
      (stair_w, 0.22, flight), None, tilt=theta)
for side in (-1, 1):
    x = stair_x + side * stair_w * 0.5
    beam("Stair iron stringer", (x, -0.13, foot_z), (x, LOFT - 0.13, top_z), 0.12, 0.30, IRON, 0.02)
    beam("Stair oak rail", (x, 1.05, foot_z), (x, LOFT + 1.05, top_z), 0.10, 0.09, OAK, 0.02)
    for i in range(count + 1):
        t = i / count
        block("Stair wrought upright", (x, LOFT * t + 0.53, foot_z + (top_z - foot_z) * t),
              (0.035, 1.06, 0.035), IRON, 0.006)
    block(f"Sloped handrail {side}-colonly", (x, LOFT / 2 + 0.54, (foot_z + top_z) / 2),
          (0.09, 1.04, flight), None, tilt=theta)

zone("04 · Crew screening area")
tv_x, tv_z = 3.49, -3.68
cabinet("Low screening cabinet", tv_x, 0, tv_z + 0.30, 3.10, 0.62, 0.55, 4)
block("Television chassis", (tv_x, 1.67, tv_z + 0.15), (2.65, 1.50, 0.16), IRON, 0.042)
marker("TVScreen", (tv_x, 1.68, tv_z + 0.239), ScreenWidth=2.50, ScreenHeight=1.38)
marker("Spot_tv", (tv_x, 0, tv_z + 1.48))
rug("Screening rug", tv_x, 0, -1.54, 4.65, 2.72, TEAL, CLOTH)
sofa("Two-seat screening sofa", tv_x, 0, -0.84, 1.75, LEATHER, facing=-1, seats=2)
sofa("Left screening chair", tv_x - 1.57, 0, -1.12, 0.97, VELVET, facing=-1, seats=1)
sofa("Right screening chair", tv_x + 1.57, 0, -1.12, 0.97, VELVET, facing=-1, seats=1)
for side in (-1, 1):
    x = tv_x + side * 1.52
    block("Screening speaker", (x, 0.97, tv_z + 0.29), (0.26, 0.59, 0.23), WALNUT, 0.023)
    for y in (0.84, 1.05):
        speaker = tapered("Speaker cone", (x, y, tv_z + 0.417), 0.017, 0.078, 0.075, IRON)
        speaker.rotation_euler.x = pi / 2
table("Screening side table", tv_x - 2.31, 0, -1.40, 0.51, 0.54, 0.44)
cup(tv_x - 2.28, 0.44, -1.42, CERAMIC)
block("Folded wool throw", (tv_x + 0.62, 0.96, -0.42), (0.33, 0.075, 0.19), CLOTH, 0.026)
light("Screening", (3.51, 2.58, -2.81), 0.60, 5.0, "#ffdcb8")
light("ScreenBounce", (3.48, 1.48, -3.17), 0.31, 2.9, "#abc5da")
zone("05 · Open galley and the morning after")
tile_floor("Scrubbed kitchen tile", -8.67, -3.26, -5.98, -2.06, (SLATE, STONES[1]), 0.40)
cabinet("Kitchen cabinet", -5.98, 0.03, -5.59, 4.85, 0.86, 0.76, 6)
block("Kitchen stone counter", (-5.98, 0.96, -5.56), (4.96, 0.094, 0.88), SLATE, 0.024)
wash_tiles(-8.39, -3.58, -6.031, 8, CERAMIC, CERAMIC_GREEN)
enamel_basin("Kitchen sink", -4.84, 1.08, -5.60, 0.78, 0.54, 0.16, IRON)
faucet(-4.84, 1.006, -5.91)
for h, size in ((1.126, 0.22), (1.180, 0.20), (1.226, 0.18)):
    tapered("Unwashed plate", (-4.67, h, -5.64), 0.035, size, size * 1.04, CERAMIC, 24)
block("Cast iron cooking plate", (-7.44, 1.022, -5.61), (0.82, 0.035, 0.62), IRON, 0.024)
pack_prop("Survival Pack - Sept 2020", "Pan", (-7.48, 1.05, -5.73), 0.13, -0.53)
for i, (x, z) in enumerate(((-6.62, -5.48), (-6.12, -5.70), (-5.70, -5.66), (-4.13, -5.60))):
    cup(x, 1.01, z, (CERAMIC, TEAL, RUST, CLOTH)[i])
table("Chipped kitchen island", -5.68, 0.03, -3.46, 2.44, 0.90, 0.90)
block("Off-centre chopping block", (-6.20, 0.953, -3.42), (0.48, 0.045, 0.37), OAK, 0.012)
for x, z, angle in ((-6.14, -3.30, 0.26), (-5.88, -3.49, -0.30), (-5.43, -3.42, -0.51)):
    dirty = block("Grease-marked napkin", (x, 0.946, z), (0.28, 0.028, 0.19), CLOTH, 0.012)
    dirty.rotation_euler.z = angle
pack_prop("Survival Pack - Sept 2020", "Can_Open", (-5.1, 0.93, -3.38), 0.12)
pack_prop("Survival Pack - Sept 2020", "WaterBottle_2", (-5.39, 0.93, -3.35), 0.24, pi / 3)
block("Cooking shelf", (-6.45, 1.84, -5.94), (3.02, 0.060, 0.34), OAK, 0.019)
for j in range(6):
    tapered("Kitchen storage jar", (-7.66 + j * 0.43, 1.98, -5.92),
            0.21, 0.087, 0.080, (TEAL, RUST, CERAMIC)[j % 3], 16)
light("Kitchen island", (-5.66, 2.69, -3.44), 1.5, 4.6, "#ffd4a1", True)
light("Sink", (-4.85, 2.40, -5.36), 0.78, 3.5, "#ffe1b5")

zone("06 · A room for the crew's clothes")
wardrobe_exterior = [wardrobe_corner_south, (-70, 373), (-70, 298), (-53, 278), wardrobe_corner_west]
wardrobe = [wardrobe_corner_west, *wardrobe_exterior[:-1]]
room_height, arch_spring, arch_rise = 3.04, 2.08, 0.57
wardrobe_arch_span = (0.22, 0.71)
door_start, door_end = (
    tuple(a + (b - a) * fraction for a, b in zip(wardrobe_corner_west, wardrobe_corner_south))
    for fraction in wardrobe_arch_span
)
slab("Wardrobe pine floor", wardrobe, 0, 0.22, FLOOR[1])
slab("Wardrobe ceiling", wardrobe, room_height + 0.15, 0.15, CEILING)
segments("Wardrobe exterior wall", wardrobe_exterior, room_height)
arch_start, arch_end = wardrobe_arch_span
wall_length = hypot(corner_x - west_x, corner_z - west_z)
brick_run("Wardrobe chamfer brick wall", wardrobe_corner_west, wardrobe_corner_south, H,
          ((wall_length * (arch_start + arch_end) / 2, wall_length * (arch_end - arch_start) / 2,
            arch_spring, arch_rise),))
arch_portal("Wardrobe entrance", door_start, door_end, arch_spring, arch_rise,
            (BRICKS[3], BRICKS[1], BRICKS[2], STONES[2]), top=H, wall=MORTAR, band=0.24, depth=0.41)
start_x, start_z = plan(*door_start)
end_x, end_z = plan(*door_end)
door_x, door_z = (start_x + end_x) / 2, (start_z + end_z) / 2
door_yaw = atan2(end_z - start_z, start_x - end_x)
wayfinding("wardrobe_entry", "ГАРДЕРОБНА",
           (door_x + sin(door_yaw) * 0.17, 3.13, door_z + cos(door_yaw) * 0.17), 1.36, yaw=door_yaw)
light("Wardrobe landing", (door_x + 0.87, 3.40, door_z - 0.62), 1.35, 4.4, "#ffd1a1")

zone("06 · Wardrobe fittings")
rug("Wardrobe runner", -6.73, 0, 4.14, 2.75, 1.62, RUG_RED, CLOTH)
cabinet("Wardrobe folded gear drawers", -7.41, 0, 5.81, 1.90, 0.56, 0.62, 3)
beam("Wardrobe hanger rail", (-8.17, 2.06, 5.81), (-6.35, 2.06, 5.81),
     0.047, 0.047, BRASS, 0.012)
for x in (-8.23, -6.30):
    block("Clothes rack upright", (x, 1.06, 5.82), (0.07, 2.12, 0.072), IRON, 0.012)
    block("Clothes rack foot", (x, 0.055, 5.82), (0.20, 0.11, 0.48), WALNUT, 0.016)
for x in (-8.13, -7.76, -7.35, -6.91, -6.53):
    beam("Hanger hook", (x, 1.98, 5.80), (x, 2.066, 5.80), 0.015, 0.017, BRASS)
    for side in (-1, 1):
        beam("Wooden clothes hanger", (x, 1.99, 5.80), (x + side * 0.165, 1.86, 5.80),
             0.028, 0.025, OAK, 0.007)
for i, (x, surface) in enumerate(((-7.78, VELVET), (-7.33, TEAL), (-6.89, LEATHER))):
    block("Field jacket back", (x, 1.59, 5.78 + i * 0.025), (0.35, 0.57, 0.10), surface, 0.043)
    for side in (-1, 1):
        beam("Jacket sleeve", (x + side * 0.11, 1.82, 5.79), (x + side * 0.24, 1.44, 5.82),
             0.11, 0.09, surface, 0.034)
table("Dressing bench", -5.72, 0.0, 5.49, 1.10, 0.43, 0.49)
for x, z, at, color in ((-6.18, 5.48, 0.51, CLOTH), (-5.86, 5.52, 0.54, RUST), (-5.47, 5.68, 0.51, VELVET),
                        (-6.55, 4.84, 0.029, TEAL), (-7.15, 5.01, 0.029, LEATHER)):
    cloth = block("Discarded clothing", (x, at, z), (0.32, 0.050, 0.25), color, 0.022)
    cloth.rotation_euler.z = rng.uniform(-0.5, 0.5)
marker("Spot_wardrobe", (-6.92, 0, 4.77))
wayfinding("wardrobe", "ГАРДЕРОБНА", (-7.15, 2.37, 5.78), 1.32, yaw=pi, actionable=True)
pendant("Dressing", -6.42, 4.10, 2.68, 1.85, 4.5, 0.46, ceiling=room_height)
block("Dressing mirror timber frame", (-9.36, 1.52, 4.26), (0.10, 1.32, 0.69), WALNUT, 0.033)
block("Dressing mirror glass", (-9.293, 1.52, 4.26), (0.021, 1.20, 0.59), MIRROR, 0.017)
cabinet("Dressing shoe and linen cabinet", -7.64, 0, 2.80, 1.66, 0.67, 0.48, 3)
block("Folded linen on the shoe cabinet", (-7.88, 0.72, 2.80), (0.34, 0.06, 0.27), CLOTH, 0.027)
block("Forgotten scarf on the shoe cabinet", (-7.28, 0.72, 2.84), (0.25, 0.061, 0.23), TEAL, 0.026)
bpy.context.view_layer.update()
wardrobe_fittings_offset = Matrix.Translation(Vector(_blender((-3.45, 0, 0))))
for obj in collection.objects:
    obj.matrix_world = wardrobe_fittings_offset @ obj.matrix_world

zone("07 · Working equipment station")
for x in (-1.00, 0.92):
    table("Prop repair bench", x, 0, -6.16, 1.68, 0.65, 0.77)
    for y in (1.48, 2.04):
        block("Equipment shelf", (x, y, -6.48), (1.68, 0.08, 0.54), OAK, 0.019)
        for dx in (-0.69, 0.69):
            beam("Shelf wall bracket", (x + dx, y - 0.23, -6.80), (x + dx, y - 0.045, -6.25),
                 0.045, 0.044, IRON, 0.008)
    for y, z in ((0.77, -6.13), (1.52, -6.46), (2.08, -6.46)):
        for j in range(5):
            marker(f"GearSlot_{x}_{y}_{j}", (x + (j - 2) * 0.29, y, z), yaw=pi / 2)
block("Expedition planning board", (-1.80, 1.58, -5.10), (0.17, 1.22, 1.52), CORK, 0.035)
for j in range(7):
    note = block("Pinned itinerary", (-1.70, 1.46 + j % 3 * 0.22, -5.70 + j * 0.17),
                 (0.012, 0.26, 0.17), PAPER, 0.008)
    note.rotation_euler.x = rng.uniform(-0.23, 0.23)
marker("Spot_board", (-0.97, 0, -5.12), Reach=1.23)
marker("Spot_gear", (0.94, 0, -5.37), Reach=1.53)
wayfinding("board", "МАРШРУТИ", (-1.69, 2.27, -5.03), 1.08, yaw=pi / 2, actionable=True)
wayfinding("gear", "РЕКВІЗИТ", (0.02, 2.51, -6.76), 1.23, actionable=True)
light("Equipment benches", (-0.02, 2.74, -5.68), 1.60, 4.30, "#ffdcad", True)
marker("PracticeProp_crate", (4.92, 0.42, 5.72), Kind="crate")
marker("PracticeProp_plank", (-4.43, 0.13, -0.82), Kind="plank")
marker("PracticeProp_barrel", (-0.07, 0.39, 5.82), Kind="barrel")

zone("08 · Bath entrance")
# Leave a plaster return between the glazed jamb and the perpendicular brickwork.
bath_door_back, bath_door_front = (355, 80), (355, 113)
segments("Bath enclosure left", [(355, 42), bath_door_back], 2.9)
segments("Bath enclosure front", [bath_door_front, (355, 125), (449, 125), (449, 42)], 2.9)
arch_portal("Bath entrance", bath_door_back, bath_door_front, 1.97, 0.45,
            (CERAMIC_GREEN, SLATE, CERAMIC_GREEN), top=2.90, band=0.15)
door_x, door_near = plan(*bath_door_back)
_, door_far = plan(*bath_door_front)
door_z = (door_near + door_far) / 2
wayfinding("bath", "ВАННА", (door_x - 0.135, 2.70, door_z), 0.65, yaw=-pi / 2)
block("Bath stone threshold", (door_x - 0.015, 0.015, door_z),
      (0.28, 0.030, door_far - door_near - 0.043), SLATE, 0.008)
zone("11 · Bath")
bath_offset = (9.95, 0, -0.70)
tile_floor("Encaustic bath tile", -7.91, -4.83, -6.46, -3.43, (CERAMIC, SLATE), 0.30)
wash_tiles(-7.95, -5.01, -6.395, 7, CERAMIC, CERAMIC_GREEN)
tile_start, tile_stop = -6.40, door_near - bath_offset[2] - 0.095
tile_columns = round((tile_stop - tile_start) / 0.266)
tile_pitch = (tile_stop - tile_start) / tile_columns
for row in range(7):
    for col in range(tile_columns):
        block("Bath-side glazed wall tile", (-7.915, (row + 0.5) * 0.202, tile_start + (col + 0.5) * tile_pitch),
              (0.047, 0.193, tile_pitch - 0.011), CERAMIC_GREEN if row == 6 or (row + col) % 9 == 0 else CERAMIC, 0.006)
block("Bathroom window frame", (-6.83, 2.05, -6.43), (1.77, 1.10, 0.19), WALNUT, 0.032)
block("Frosted bathroom window", (-6.83, 2.05, -6.323), (1.59, 0.94, 0.035), GLASS, 0.01)
for dx in (-0.40, 0, 0.40):
    block("Frosted window mullion", (-6.83 + dx, 2.05, -6.278), (0.034, 0.95, 0.042), IRON)
block("Frosted window transom", (-6.83, 2.02, -6.276), (1.60, 0.037, 0.042), IRON)
block("Bathroom window sill", (-6.83, 1.53, -6.34), (1.84, 0.085, 0.35), OAK, 0.025)
enamel_basin("Deep cast-iron bath", -7.02, 0.69, -5.89, 1.70, 0.98, 0.60)
solid("Cast-iron bath", (-7.02, 0.33, -5.89), (1.61, 0.66, 0.87))
for dx in (-0.52, 0.52):
    for dz in (-0.26, 0.26):
        tapered("Bath claw foot", (-7.02 + dx, 0.13, -5.89 + dz), 0.22, 0.095, 0.061, BRASS, 12)
faucet(-7.02, 0.67, -6.35)
block("Bath caddy", (-7.40, 0.715, -5.89), (0.29, 0.063, 0.91), OAK, 0.024)
block("Soap bar", (-7.40, 0.757, -6.12), (0.12, 0.03, 0.075), CERAMIC, 0.013)
block("Folded bath towel", (-7.40, 0.762, -5.71), (0.22, 0.046, 0.24), TEAL, 0.016)
cabinet("Washstand", -5.53, 0.025, -5.94, 0.83, 0.78, 0.53, 1)
enamel_basin("Washstand bowl", -5.53, 0.962, -5.90, 0.64, 0.49, 0.16)
faucet(-5.53, 0.849, -6.183)
block("Washstand mirror brass", (-5.53, 1.57, -6.36), (0.70, 0.89, 0.058), BRASS, 0.053)
block("Silvered glass", (-5.53, 1.57, -6.325), (0.63, 0.82, 0.02),
      material("Silvered mirror glass", (0.26, 0.32, 0.31), 0.24, metallic=0.81), 0.035)
for x in (-7.31, -6.72):
    block("Wall bracket for towel rail", (x, 1.21, -3.46), (0.06, 0.08, 0.14), BRASS, 0.015)
beam("Copper towel rail", (-7.31, 1.21, -3.53), (-6.72, 1.21, -3.53), 0.035, 0.035, COPPER, 0.010)
block("Hemmed hanging towel", (-7.01, 0.99, -3.56), (0.45, 0.46, 0.058), CLOTH, 0.021)
for y in (0.789, 0.828):
    block("Towel indigo woven band", (-7.01, y, -3.592), (0.423, 0.024, 0.010), TEAL)
rug("Bath mat in front of tub", -6.92, 0.037, -5.04, 1.30, 0.48, TEAL, CLOTH)
for x, z in ((-6.93, -3.74), (-6.73, -3.75)):
    block("Bath slipper sole", (x, 0.068, z), (0.118, 0.045, 0.25), SLATE, 0.023)
    block("Padded slipper upper", (x, 0.105, z - 0.052), (0.113, 0.072, 0.152), CLOTH, 0.029)
for y in (1.68, 2.11):
    block("Recessed linen shelf", (-5.24, y, -4.28), (0.40, 0.058, 0.86), OAK, 0.022)
    for z in (-4.64, -3.94):
        beam("Linen shelf wall bracket", (-5.035, y - 0.23, z), (-5.36, y - 0.026, z),
             0.028, 0.027, IRON)
    for j in range(2):
        block("Folded spare towel", (-5.25, y + 0.060 + j * 0.057, -4.49),
              (0.28, 0.057, 0.25), CLOTH if j == 0 else TEAL, 0.024)
    tapered("Amber apothecary jar", (-5.28, y + 0.106, -4.08), 0.15, 0.050, 0.047, RUST, 18)
    tapered("Jar cap", (-5.28, y + 0.195, -4.08), 0.027, 0.047, 0.042, COPPER, 18)
block("Bath linen box", (-5.38, 0.235, -3.63), (0.50, 0.43, 0.48), CORK, 0.037)
block("Linen box wood rim", (-5.38, 0.447, -3.63), (0.52, 0.061, 0.50), OAK, 0.023)
solid("Bath linen box", (-5.38, 0.235, -3.63), (0.51, 0.43, 0.49))
toilet_x, toilet_z = -5.62, -4.59
block("Porcelain toilet pedestal", (toilet_x + 0.075, 0.193, toilet_z), (0.49, 0.33, 0.30), CERAMIC, 0.092)
enamel_basin("Porcelain toilet bowl", toilet_x, 0.53, toilet_z, 0.74, 0.47, 0.272, CERAMIC)
block("Toilet cistern", (-5.19, 0.73, toilet_z), (0.28, 0.49, 0.46), CERAMIC, 0.051)
block("Cistern top cap", (-5.19, 0.994, toilet_z), (0.30, 0.050, 0.49), CERAMIC, 0.022)
block("Copper flush lever", (-5.345, 0.881, toilet_z - 0.125), (0.041, 0.042, 0.12), BRASS, 0.014)
lid = tapered("Raised enamel toilet lid", (-5.365, 0.705, toilet_z), 0.035, 0.205, 0.198, CERAMIC_GREEN, 32)
lid.rotation_euler.y = pi / 2 - 0.13
lid.scale.y = 0.93
for z in (toilet_z - 0.098, toilet_z + 0.098):
    block("Toilet lid hinge", (-5.388, 0.526, z), (0.075, 0.038, 0.064), BRASS, 0.008)
solid("Toilet", (-5.54, 0.42, toilet_z), (0.77, 0.82, 0.45))
water_coords = [(cos(tau * i / 40), sin(tau * i / 40)) for i in range(40)]
water = profile("ToiletWater", [(toilet_x + u * 0.271, 0.400, toilet_z + v * 0.172) for u, v in water_coords],
                [tuple(reversed(range(40)))], material("Standing water in toilet", (0.20, 0.37, 0.37), 0.27))
water_uv = water.data.uv_layers.new(name="Water surface")
for loop in water.data.loops:
    u, v = water_coords[loop.vertex_index]
    water_uv.data[loop.index].uv = (0.5 + u * 0.5, 0.5 + v * 0.5)
marker("Spot_toilet", (-6.15, 0, toilet_z + 0.09), Reach=1.16)

block("Bathroom ceiling lantern", (-6.55, 2.61, -4.8), (0.38, 0.14, 0.38), LINEN, 0.035)
light("Bathroom", (-6.53, 2.40, -4.73), 1.44, 4.4, "#ffdeb7", True)
light("BathWindow", (-6.80, 1.94, -6.11), 0.31, 3.1, "#aeccec")
light("Washstand", (-5.50, 1.98, -6.01), 0.38, 2.1, "#ffd4a1")

bpy.context.view_layer.update()
bath_placement = Matrix.Translation(Vector(_blender(bath_offset)))
for obj in collection.objects:
    obj.matrix_world = bath_placement @ obj.matrix_world

zone("10 · Off-duty gallery and editing")
rug("Upper archive runner", -3.85, LOFT, -3.50, 4.40, 1.58, RUG_RED, CLOTH)
cabinet("Archive drawers", -4.87, LOFT, -5.65, 2.79, 0.72, 0.57, 5)
books(-5.87, LOFT + 0.77, -5.65, 21)
wall_z = -5.93
block("Crew photos mounting board", (-4.86, LOFT + 1.70, wall_z), (4.35, 1.52, 0.09), OLIVE, 0.028)
for id, x, y, size, roll in (
        ("07_gallery", -6.27, 1.90, 0.82, -0.08),
        ("11_gallery", -5.25, 1.93, 0.95, 0.027),
        ("13_gallery", -4.15, 1.91, 0.91, 0.04),
        ("17_gallery", -5.75, 1.15, 0.94, 0.05),
        ("23_gallery", -4.55, 1.12, 0.96, -0.042),
        ("24_gallery", -3.32, 1.31, 0.47, 0.04)):
    crew_frame(id, (x, LOFT + y, wall_z + 0.072), size, roll=roll)
sofa("Archive reading chair", -7.23, LOFT, -3.25, 1.06, LEATHER, facing=-1, seats=1)
table("Archive browsing table", -5.86, LOFT, -3.07, 0.84, 0.61, 0.48)
books(-6.02, LOFT + 0.481, -3.07, 3)
cup(-5.56, LOFT + 0.48, -2.96, TEAL)
planter(-7.86, LOFT, -4.08, 0.31, 0.42, "PalmTree_2", 1.50, True)
desk_x, desk_z = 5.15, -5.15
desktop = LOFT + 0.85
table("Editor desk", desk_x, LOFT, desk_z, 2.48, 0.89, 0.85)
block("Laptop deck", (desk_x, desktop + 0.036, desk_z), (0.65, 0.067, 0.44), IRON, 0.022)
block("Laptop screen", (desk_x, desktop + 0.26, desk_z - 0.19), (0.65, 0.38, 0.045), IRON, 0.025)
block("Glowing laptop panel", (desk_x, desktop + 0.26, desk_z - 0.163), (0.59, 0.32, 0.019), SCREEN, 0.016)
marker("Sign_shop", (desk_x, desktop + 0.26, desk_z - 0.148), Text="КРАМНИЧКА", PixelSize=0.00118)
marker("Spot_shop", (desk_x, LOFT, desk_z + 1.0))
for row in range(4):
    for key in range(12):
        block("Laptop key", (desk_x + (key - 5.5) * 0.042, desktop + 0.075, desk_z + 0.03 - row * 0.05),
              (0.035, 0.011, 0.038), WALNUT, 0.005)
cup(desk_x + 0.64, desktop, desk_z - 0.18, RUST)
books(desk_x - 1.05, desktop, desk_z - 0.28, 4)
sofa("Editor chair", desk_x + 0.94, LOFT, desk_z + 1.10, 0.87, VELVET, facing=-1, seats=1)
planter(7.35, LOFT, -4.42, 0.29, 0.43, "Plant_4", 1.12, True)
pendant("Editing", desk_x, -4.48, 5.91, 1.54, 5.2, 0.47)
pendant("Gallery", -4.57, -4.62, 5.67, 1.53, 5.4, 0.48)
light("Archive display", (-4.76, 5.79, -5.32), 0.72, 3.0, "#ffdda5")

zone("11 · Garage workshop and closed shutter")
garage = [(554, 177), (669, 154), (730, 193), (730, 327), (658, 359), (554, 333)]
slab("Garage concrete", garage, 0, 0.20, SLATE)
slab("Garage roof", garage, 3.76, 0.23, WALNUT)
segments("Garage masonry", [(554, 177), (669, 154), (730, 193), (730, 224)], 3.59, PLASTER)
segments("Garage return", [(730, 297), (730, 327), (658, 359), (554, 333)], 3.59, PLASTER)
room_wall("Garage gate header", (730, 224), (730, 297), 0.63, PLASTER, 2.96)
arch_portal("Garage shutter surround", (730, 224), (730, 297), 2.61, 0.46,
            (STONES[0], STONES[2], OAK), band=0.24, depth=0.35)
gate_x, gate_z = plan(730, 260.5)
block("Closed garage shutter steel backing", (gate_x + 0.025, 1.49, gate_z),
      (0.08, 2.98, 3.08), IRON, 0.012)
solid("Closed garage shutter", (gate_x, 1.49, gate_z), (0.22, 2.98, 3.10))
for j in range(24):
    block("Shutter steel slat", (gate_x - 0.052, 0.068 + j * 0.122, gate_z),
          (0.10, 0.110, 3.03), SLATE if j % 7 == 0 else IRON, 0.015)
block("Shutter hoist grip", (gate_x - 0.13, 0.92, gate_z),
      (0.14, 0.062, 0.38), BRASS, 0.023)
marker("VehicleSpawn", (12.28, 0.06, 1.40), yaw=-pi / 2)
marker("DepartureZone", (11.96, 0.0, 4.25), Width=3.72, Depth=1.66, Height=0.56)
table("Garage workbench", 11.04, 0, -1.49, 1.76, 0.62, 0.91)
pack_prop("Survival Pack - Sept 2020", "GasCan", (11.66, 0.92, -1.48), 0.35, 0.78)
pack_prop("Survival Pack - Sept 2020", "Radio", (10.46, 0.92, -1.47), 0.24, 0.62)
block("Workshop tool board", (11.28, 1.66, -1.82), (1.70, 0.81, 0.092), WALNUT, 0.023)
for i, angle in enumerate((-0.20, 0.28, -0.35, 0.0)):
    x = 10.74 + i * 0.32
    beam("Hanging tool shaft", (x, 1.47, -1.74), (x + angle * 0.35, 1.85, -1.74),
         0.034, 0.041, BRASS, 0.010)
    block("Workshop tool grip", (x, 1.50, -1.73), (0.072, 0.16, 0.065), RUST, 0.018)
cabinet("Garage storage drawer unit", 13.00, 0, -1.18, 1.12, 0.83, 0.54, 2)
block("Folded workshop rag", (13.03, 0.87, -1.13), (0.34, 0.063, 0.29), TEAL, 0.022)
for x in (10.59, 13.51):
    block("Garage protected strip lamp", (x, 3.37, 1.46), (1.10, 0.14, 0.40), IRON, 0.03)
    block("Workshop diffuser", (x, 3.278, 1.46), (0.98, 0.066, 0.34), LINEN, 0.022)
    light("Garage " + str(x), (x, 3.12, 1.46), 1.58, 5.2, "#ffd8a7", True)
light("Shutter bounce", (14.10, 2.50, 1.86), 0.73, 3.6, "#f3bd8e")

zone("12 · Planning table and crew breakfast bench")
rug("Planning table rug", 2.52, 0, 5.33, 3.97, 1.58, TEAL, CLOTH)
table("Expedition map table", 2.55, 0, 5.86, 2.84, 0.72, 0.91)
block("Spread expedition map", (2.30, 0.926, 5.86), (1.40, 0.025, 0.54), PAPER, 0.012)
map_route = [(1.76, 5.97), (2.06, 5.95), (2.31, 5.77), (2.52, 5.90), (2.84, 5.74)]
for a, b in zip(map_route, map_route[1:]):
    beam("Route ink on the tabletop map", (a[0], 0.943, a[1]), (b[0], 0.943, b[1]),
         0.014, 0.007, RUST, 0.002)
for x, z in ((1.76, 5.97), (2.31, 5.77), (2.84, 5.74)):
    tapered("Route pin on the tabletop map", (x, 0.954, z), 0.033, 0.029, 0.017, BRASS, 12)
books(3.25, 0.916, 5.89, 4)
cup(3.78, 0.91, 5.84, TEAL)
table("Planning table bench", 2.52, 0, 5.02, 1.47, 0.31, 0.44)
block("Wall planning board timber frame", (2.58, 1.93, 6.29), (2.80, 1.24, 0.12), WALNUT, 0.038)
block("Wall planning board cork", (2.58, 1.93, 6.222), (2.64, 1.08, 0.030), CORK, 0.018)
for x, y, width, height, surface, tilt in (
        (1.91, 1.90, 1.12, 0.77, PAPER, -0.055),
        (2.94, 2.10, 0.49, 0.56, CLOTH, 0.09),
        (3.47, 1.83, 0.45, 0.61, PAPER, -0.08),
        (2.81, 1.66, 0.41, 0.26, TEAL, -0.09)):
    sheet = block("Pinned field notes", (x, y, 6.194), (width, height, 0.017), surface, 0.008)
    sheet.rotation_euler.y = tilt
    pin = tapered("Planning board brass tack", (x, y + height * 0.39, 6.175),
                  0.024, 0.027, 0.027, BRASS, 12)
    pin.rotation_euler.x = pi / 2
board_route = [(1.49, 1.70), (1.78, 1.96), (1.92, 1.86), (2.26, 2.13)]
for a, b in zip(board_route, board_route[1:]):
    beam("Route drawn on the wall map", (*a, 6.179), (*b, 6.179), 0.023, 0.009, RUST, 0.004)
planter(4.42, 0, 5.86, 0.27, 0.41, "Plant_3", 1.04, True)
pendant("Map table", 2.58, 5.85, 3.04, 1.46, 5.1, 0.62)

rug("Breakfast nook rug", -7.54, 0, -0.48, 1.94, 2.32, RUG_RED, CLOTH)
table("Breakfast wall bench", -8.23, 0, -0.52, 0.52, 1.94, 0.44)
for z in (-0.96, -0.18):
    block("Breakfast bench cushion", (-8.23, 0.48, z), (0.46, 0.089, 0.68), VELVET, 0.047)
table("Breakfast table", -7.11, 0, -0.49, 0.79, 1.29, 0.74)
cup(-7.24, 0.74, -0.31, CERAMIC)
cup(-7.34, 0.74, -0.94, RUST)
pack_prop("Survival Pack - Sept 2020", "Can_Open", (-6.91, 0.75, -0.57), 0.12, 0.42)
table("Breakfast stool", -6.34, 0, -0.62, 0.38, 0.40, 0.43)
light("Breakfast nook", (-7.49, 2.45, -0.66), 0.93, 3.3, "#ffcd98")

for radius, height, surface in ((1.0, 0.016, RUG_RED), (0.94, 0.019, CLOTH),
                                (0.92, 0.022, WALNUT), (0.88, 0.025, CLOTH),
                                (0.86, 0.028, RUG_RED)):
    footprint = [(-0.73 + cos(step * pi / 30) * 1.76 * radius,
                  1.34 + sin(step * pi / 30) * 1.22 * radius) for step in range(60)]
    floor_prism("Oval woven hall rug", footprint, height - 0.004, height, surface)

zone("13 · Shared hall lights and loose supplies")
marker("Spawn", (-2.15, 0.02, 4.74), yaw=-0.08)
for name, at in (("entry", (-3.05, 0.0, 4.82)), ("kitchen", (-5.68, 0.93, -3.72)),
                 ("screening", (1.17, 0.44, -1.52)), ("edit", (5.74, desktop, -5.28)),
                 ("garage", (10.28, 0.91, -1.48))):
    marker("HouseSupply_" + name, at, Item="medkit")
for x, z, width in ((-3.38, 0.39, 0.70), (3.60, 2.45, 0.73), (-1.95, 4.79, 0.55)):
    pendant("Main " + str(x), x, z, 5.43, 2.42, 7.7, width, shadows=x > 0)
for x, y, z, power in ((-7.80, 2.58, 1.35, 1.22), (-4.59, 2.65, -1.57, 1.10),
                      (6.63, 3.02, 2.65, 1.28), (-2.25, 2.34, 4.95, 0.69)):
    light("Studio " + str(x), (x, y, z), power, 4.60, "#ffcca0")
planter(-7.93, 0, 1.01, 0.33, 0.52, "PalmTree_4", 1.62, True)
planter(-6.07, 0, 5.47, 0.24, 0.34, "Plant_4", 0.86, True)
planter(6.20, 0, -2.65, 0.26, 0.42, "Plant_3", 1.03, True)
rug("Entry boot mat", -1.88, 0, 4.76, 1.64, 0.68, RUG_RED, CLOTH)

zone("14 · Photographs and notes around the house")
for id, at, width, yaw, roll, tabletop, wood in (
        ("00_tv", (2.63, 0.664, -3.10), 0.32, -0.12, 0.0, True, OAK),
        ("01_kitchen", (-6.98, 1.007, -5.69), 0.33, 0.18, -0.012, True, OLIVE),
        ("02_wardrobe", (-10.99, 0.715, 2.80), 0.20, -0.12, 0.0, True, OAK),
        ("03_planning", (2.63, 2.13, 6.155), 0.39, pi, -0.10, False, WALNUT),
        ("04_garage", (11.12, 0.91, -1.36), 0.36, -0.20, 0.0, True, WALNUT),
        ("05_edit", (4.37, desktop, -5.19), 0.32, -0.15, 0.012, True, OAK),
        ("06_breakfast", (-8.69, 1.64, -0.88), 0.54, pi / 2, 0.06, False, OAK),
        ("08_bath", (4.81, 1.41, -5.92), 0.30, -pi / 2, -0.04, False, OLIVE),
        ("09_equipment", (-1.67, 1.46, -6.15), 0.41, pi / 2, 0.05, False, OAK),
        ("10_tv", (4.35, 0.664, -3.10), 0.34, 0.13, 0.02, True, WALNUT),
        ("12_planning", (1.34, 0.91, 6.00), 0.34, pi - 0.20, 0.0, True, OLIVE),
        ("14_wardrobe", (-12.81, 1.50, 3.55), 0.36, pi / 2, -0.065, False, WALNUT),
        ("15_breakfast", (-8.69, 1.89, -0.24), 0.38, pi / 2, -0.08, False, RUST),
        ("16_edit", (6.09, desktop, -5.40), 0.29, 0.19, 0.015, True, WALNUT),
        ("18_garage", (13.29, 0.876, -1.21), 0.33, -0.21, 0.0, True, OAK),
        ("19_entrance", (-4.68, 1.58, 6.31), 0.46, pi, 0.035, False, WALNUT),
        ("20_kitchen", (-8.68, 1.93, -4.52), 0.39, pi / 2, -0.03, False, RUST),
        ("21_breakfast", (-8.67, 1.44, -0.12), 0.29, pi / 2, 0.025, False, WALNUT),
        ("22_bath", (4.67, 2.141, -5.04), 0.21, -pi / 2, 0.0, True, OAK),
        ("25_planning", (3.43, 1.63, 6.152), 0.28, pi, 0.09, False, OAK),
):
    crew_frame(id, at, width, yaw, roll, tabletop, wood)

crew_note("dishes", "ОСТАННІЙ МИЄ ГОРНЯТА", -7.61, 1.72, -5.955, 0.90)
crew_note("camera", "ЗАРЯДИ КАМЕРУ", -1.68, 1.12, -6.13, 0.65, yaw=pi / 2)
crew_note("garage", "РАДІО ЗНОВУ ШИПИТЬ", 11.20, 2.04, -1.741, 0.80)
crew_note("map", "МИ ЙШЛИ ІНШИМ ШЛЯХОМ", 2.15, 1.48, 6.169, 0.92, yaw=pi)


# Place marker and collision objects alongside the pieces they describe in the editable file.
# Bake the soft edges and batch only the GLB, leaving the Blender source fully editable.
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.name = "Expedition studio"
bpy.ops.object.select_all(action="DESELECT")
for workspace in bpy.data.workspaces:
    for screen in workspace.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                space.region_3d.view_location = _blender((0.48, 2.25, -1.25))
                space.region_3d.view_rotation = Vector((0.9, 6.40, 0.33)).to_track_quat("-Z", "Y")
                space.region_3d.view_distance = 6.5
                space.clip_end = 130
                space.overlay.show_overlays = False
                space.shading.color_type = "MATERIAL"
for mat in bpy.data.materials:
    if mat.use_nodes:
        shader = next((node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED"), None)
        if shader:
            mat.diffuse_color = shader.inputs["Base Color"].default_value
collision_meshes = [obj for obj in scene.objects if obj.name.endswith("-colonly")]
for obj in collision_meshes:
    obj.hide_set(True)
source_path = OUTPUT / "art/lobby/house.blend"
source_path.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(source_path))
export_path = OUTPUT / "assets/lobby/house.glb"
export_path.parent.mkdir(parents=True, exist_ok=True)
export_house_scene(export_path)
