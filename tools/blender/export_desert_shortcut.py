"""Build the desert walking level and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/export_desert_shortcut.py

A sandstone canyon. The first obstacle is a quicksand basin across the whole
canyon floor: it uses the same wet-ground contract as the jungle marsh (surface
height, footing, wading and viscous depth, breath limit, mud depth), so stones
settle into it and planks float on it. Then a dry crevasse and a rock step lead
up to the finish on a mesa shelf.
"""
from math import cos, exp, floor, hypot, pi, sin
from pathlib import Path
from random import Random

import bmesh
import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
NAME = "desert_shortcut"
BANK = 1.6
QUICKSAND = 1.45
NEAR = -3.6
FAR = -12.6
START = (0.3, 12.0)
FINISH = (0.4, -38.6)
GORGE = -23.6
GORGE_FLOOR = -1.0
STEP = -31.5
STEP_RISE = 1.8
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def smooth(low, high, value):
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def center(z):
    return 0.6 * sin(z * 0.19)


def half_width(z):
    # The canyon opens around the start camp and again across the quicksand, so the
    # basin reaches wall to wall and nobody walks around it.
    widen = smooth(-0.5, -4.0, z) * smooth(-16.0, -12.0, z)
    return 6.2 + 1.1 * sin(z * 0.23 + 0.7) + 2.3 * widen + 2.0 * smooth(6.0, 10.0, z)


def strata(value):
    # Sandstone weathers into stacked ledges.
    layer = 1.1
    n = floor(value / layer)
    return (n + smooth(0.55, 0.95, value / layer - n)) * layer


def basin_inside(x, z):
    near = NEAR + 0.35 * sin(x * 0.55)
    far = FAR + 0.30 * cos(x * 0.47)
    return min(near - z, z - far)


def floor_level(z):
    return BANK * smooth(9.5, 3.0, z) + STEP_RISE * smooth(STEP + 0.25, STEP - 0.25, z)


def ground(x, z):
    room = abs(x - center(z))
    width = half_width(z)
    base = floor_level(z)
    base += 0.05 * sin(x * 1.3 + z * 0.4) + 0.04 * cos(z * 1.7 - x * 0.3)
    # The basin: a firm crust at the shore, then a bowl that swallows anyone who
    # wades past their knees.
    inside = basin_inside(x, z)
    shore = smooth(-0.6, 0.25, inside)
    bed = QUICKSAND - 0.08 - 2.15 * smooth(0.0, 2.4, inside) + 0.06 * sin(x * 2.1 + z)
    base = base * (1.0 - shore) + bed * shore
    rise = smooth(width, width + 2.2, room)
    wall = rise * (4.2 + 0.8 * sin(z * 0.31 + x * 0.2)) + smooth(width + 2.2, width + 12.0, room) * 3.2
    wall += smooth(width - 1.6, width + 0.4, room) * 0.35 * (1.0 + sin(z * 0.9 + x * 0.4))
    back = smooth(14.3, 17.9, z) * (2.7 + 0.40 * sin(x))
    rim = (1.0 - smooth(-44.0, -40.8, z)) * (3.9 + sin(x * 0.61))
    return base + strata(wall) + back + rim + gorge(x, z, room, width)


def gorge(x, z, room, width):
    # A dry crevasse across the canyon. The plank is the way across; the west end of
    # the near side ramps back up for anyone who falls in.
    across = abs(z - GORGE) - 0.35 * sin(x * 0.9)
    cut = (1.0 - smooth(1.45, 1.95, across)) * (1.0 - smooth(width + 1.0, width + 3.2, room))
    depth = floor_level(GORGE) - GORGE_FLOOR + 0.25 * sin(x * 1.3)
    ramp = smooth(-2.5, -6.8, x) * smooth(GORGE - 0.2, GORGE + 0.9, z)
    return -depth * cut * (1.0 - ramp)


def material(name, rgb):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    shader = next(n for n in value.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = 0.92
    return value


ROCK = [material("Sandstone " + str(i), rgb) for i, rgb in enumerate((
    (0.42, 0.19, 0.08), (0.52, 0.27, 0.12), (0.34, 0.15, 0.07),
    (0.60, 0.38, 0.19), (0.66, 0.47, 0.27)))]
DRIFTWOOD = [material("Bleached wood", (0.42, 0.34, 0.25)), material("Dry grain", (0.30, 0.22, 0.14))]
CACTUS = [material("Cactus skin", (0.13, 0.27, 0.08)), material("Cactus rib", (0.2, 0.37, 0.12))]
BONE = [material("Sun-bleached bone", (0.78, 0.71, 0.56)), material("Bone shadow", (0.6, 0.53, 0.4))]


def mesh(name, points, faces, surfaces, solid=True):
    data = bpy.data.meshes.new(name)
    data.from_pydata([(x, -z, y) for x, y, z in points], [], faces)
    data.update()
    obj = bpy.data.objects.new(name + ("-col" if solid else ""), data)
    bpy.context.collection.objects.link(obj)
    for surface in surfaces:
        data.materials.append(surface)
    return data


def orient(data):
    shell = bmesh.new()
    shell.from_mesh(data)
    bmesh.ops.recalc_face_normals(shell, faces=shell.faces)
    shell.to_mesh(data)
    shell.free()


def clip_surface(triangle):
    outline = []
    for a, b in zip(triangle, triangle[1:] + triangle[:1]):
        if a[1] < QUICKSAND:
            outline.append((a[0], QUICKSAND, a[2]))
        if (a[1] < QUICKSAND) != (b[1] < QUICKSAND):
            t = (QUICKSAND - a[1]) / (b[1] - a[1])
            outline.append((a[0] + t * (b[0] - a[0]), QUICKSAND, a[2] + t * (b[2] - a[2])))
    return outline


def terrain():
    xs = [i * 0.5 for i in range(-44, 45)]
    zs = [i * 0.25 for i in range(-204, 93)]
    points = [(x, ground(x, z), z) for z in zs for x in xs]
    faces, sand, sand_faces = [], [], []
    width = len(xs)
    for row in range(len(zs) - 1):
        for col in range(width - 1):
            a = row * width + col
            for face in ((a, a + width, a + width + 1), (a, a + width + 1, a + 1)):
                faces.append(face)
                if FAR - 1.4 < zs[row] < NEAR + 1.4:
                    outline = clip_surface([points[n] for n in face])
                    if len(outline) >= 3:
                        index = len(sand)
                        sand.extend(outline)
                        sand_faces.append(tuple(range(index, len(sand))))
    soil = material("Canyon sand", (0.55, 0.36, 0.17))
    tint = soil.node_tree.nodes.new("ShaderNodeVertexColor")
    tint.layer_name = "Soil"
    shader = next(n for n in soil.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    soil.node_tree.links.new(tint.outputs["Color"], shader.inputs["Base Color"])
    floor_mesh = mesh("Ground", points, faces, [soil])
    colors = floor_mesh.color_attributes.new(name="Soil", type="FLOAT_COLOR", domain="POINT")
    floor_mesh.color_attributes.active_color = colors
    uv = floor_mesh.uv_layers.new(name="Ground")
    for i, (x, y, z) in enumerate(points):
        drift = smooth(-0.6, 0.83, sin(x * 0.47 + z * 0.21) + 0.40 * cos(z * 0.63 - x * 0.29))
        damp = (1.0 - smooth(QUICKSAND - 0.06, QUICKSAND + 0.45, y)) * 0.8 if FAR - 1.6 < z < NEAR + 1.6 else 0.0
        pale, red, wet = (0.58, 0.40, 0.20), (0.46, 0.23, 0.10), (0.27, 0.18, 0.09)
        rgb = [((1.0 - drift) * a + drift * b) * (1.0 - damp) + c * damp for a, b, c in zip(pale, red, wet)]
        colors.data[i].color = (*rgb, damp)
    for loop in floor_mesh.loops:
        x, _y, z = points[loop.vertex_index]
        uv.data[loop.index].uv = (x * 0.15, z * 0.15)
    for face in floor_mesh.polygons:
        face.use_smooth = True
    mesh("Water", sand, sand_faces, [material("Quicksand", (0.45, 0.32, 0.18))], solid=False)


def crag(name, x, z, rx, rz, height, skew, buried):
    points, faces = [], []
    n = 7
    for ring, (at, breadth) in enumerate(((0.0, 0.88), (0.24, 1.0), (0.69, 0.86), (1.0, 0.54))):
        for i in range(n):
            angle = i * 2 * pi / n + skew
            grain = 1.0 + 0.16 * sin(i * 2.17 + ring * 0.56)
            points.append((x + rx * (cos(angle) * breadth * grain + at * 0.15),
                           ground(x, z) - buried + height * (at + 0.074 * sin(i * 1.61 + ring)),
                           z + rz * sin(angle) * breadth * grain))
            if ring:
                a = (ring - 1) * n + i
                b = (ring - 1) * n + (i + 1) % n
                faces.extend(((a, b, a + n), (b, b + n, a + n)))
    faces.extend((tuple(range(n)), tuple(range(3 * n, 4 * n))))
    data = mesh(name, points, faces, ROCK)
    orient(data)
    for face in data.polygons:
        face.material_index = 4 if face.index == len(faces) - 1 else (face.index // 2 + int(skew * 7)) % 4


def hoodoo(name, x, z, radius, height, skew, buried=0.4):
    # A banded sandstone pillar: soft layers weather back, hard layers stand out as ledges.
    points, faces, bands = [], [], []
    n = 8
    rings = [(0.0, 1.0)]
    bands_count = max(3, int(height / 0.9))
    for band in range(bands_count):
        top = (band + 1) / bands_count
        hard = band % 2 == 0
        taper = 1.0 - 0.32 * top
        rings.append((top - 0.55 / bands_count, taper * (0.96 if hard else 0.8)))
        rings.append((top, taper * (1.02 if hard else 0.84)))
    rings.append((1.0 + 0.06, 0.62))
    base = ground(x, z) - buried
    for ring, (at, breadth) in enumerate(rings):
        for i in range(n):
            angle = i * 2 * pi / n + skew
            grain = 1.0 + 0.13 * sin(i * 2.31 + ring * 0.73 + skew * 3.0)
            points.append((x + radius * cos(angle) * breadth * grain,
                           base + (height + buried) * at + 0.05 * sin(i * 1.7 + ring),
                           z + radius * 0.86 * sin(angle) * breadth * grain))
            if ring:
                a = (ring - 1) * n + i
                b = (ring - 1) * n + (i + 1) % n
                faces.extend(((a, b, a + n), (b, b + n, a + n)))
                bands.extend((ring, ring))
    last = len(rings) - 1
    faces.extend((tuple(range(n)), tuple(range(last * n, (last + 1) * n))))
    bands.extend((0, -1))
    data = mesh(name, points, faces, ROCK)
    orient(data)
    for face, band in zip(data.polygons, bands):
        face.material_index = 4 if band == -1 else (band // 2 + int(skew * 5)) % 4


def tube(name, path, surfaces, sides=7):
    # A round tube along 3D points (x, y, z, radius); ends are capped.
    points, faces = [], []
    for i, (x, y, z, radius) in enumerate(path):
        a = Vector(path[max(i - 1, 0)][:3])
        b = Vector(path[min(i + 1, len(path) - 1)][:3])
        tangent = (b - a).normalized()
        side = tangent.cross(Vector((0, 1, 0)) if abs(tangent.y) < 0.9 else Vector((1, 0, 0))).normalized()
        up = side.cross(tangent).normalized()
        for j in range(sides):
            angle = j * 2 * pi / sides
            offset = (side * cos(angle) + up * sin(angle)) * radius
            points.append((x + offset.x, y + offset.y, z + offset.z))
            if i:
                p = (i - 1) * sides + j
                q = (i - 1) * sides + (j + 1) % sides
                faces.append((p, q, q + sides, p + sides))
    faces.extend((tuple(range(sides)), tuple(range(len(points) - sides, len(points)))))
    data = mesh(name, points, faces, surfaces)
    orient(data)
    for face in data.polygons:
        face.material_index = int(face.index % sides in (1, 4)) if len(surfaces) > 1 else 0
    for face in data.polygons:
        face.use_smooth = False
    return data


def cactus(name, x, z, height, yaw, arms):
    base = ground(x, z) - 0.25
    radius = 0.19 + height * 0.035
    trunk = [(x, base + height * t, z, radius * (1.0 if t < 0.9 else 0.85 - (t - 0.9) * 3.0))
             for t in (0.0, 0.3, 0.6, 0.9, 0.97, 1.0)]
    tube(name, trunk, CACTUS, 8)
    for k, (at, reach, rise, side) in enumerate(arms):
        heading = yaw + (0.0 if side > 0 else pi)
        dx, dz = cos(heading), sin(heading)
        y0 = base + height * at
        arm_radius = radius * 0.72
        path = [(x + dx * radius * 0.5, y0, z + dz * radius * 0.5, arm_radius),
                (x + dx * reach * 0.7, y0 + 0.05, z + dz * reach * 0.7, arm_radius),
                (x + dx * reach, y0 + 0.28, z + dz * reach, arm_radius),
                (x + dx * reach, y0 + rise * 0.8, z + dz * reach, arm_radius),
                (x + dx * reach, y0 + rise, z + dz * reach, arm_radius * 0.6)]
        tube(f"{name}Arm{k}", path, CACTUS, 8)


def ribcage(name, x, z, yaw, length=2.4):
    # The bleached skeleton of an animal the quicksand did not let go.
    dx, dz = cos(yaw), sin(yaw)
    y = ground(x, z)
    spine = [(x + dx * length * (t - 0.5), y + 0.05 + 0.06 * sin(t * pi), z + dz * length * (t - 0.5), 0.06)
             for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
    tube(f"{name}Spine", spine, BONE, 6)
    for k in range(6):
        t = 0.15 + k * 0.13
        cx, cz = x + dx * length * (t - 0.5), z + dz * length * (t - 0.5)
        span = 0.62 - abs(k - 2.5) * 0.06
        for side in (-1.0, 1.0):
            px, pz = -dz * side, dx * side
            # Ribs curl up from the spine lying in the sand, like claws.
            rib = [(cx + px * span * 0.55 * (1.0 - cos(a)), y + 0.05 + 0.62 * sin(a), cz + pz * span * 0.55 * (1.0 - cos(a)), 0.035)
                   for a in (0.0, 0.5, 1.0, 1.5, 2.0, 2.4)]
            tube(f"{name}Rib{k}{'L' if side < 0 else 'R'}", rib, BONE, 5)


def island(name, x, z, top, rx, rz, skew):
    # A sandstone outcrop standing in the quicksand, top at a set height.
    base = ground(x, z)
    crag(name, x, z, rx, rz, top - base + 0.3, skew, 0.3)


def snag(name, path):
    # A bleached dead branch half sunk at the edge of the quicksand.
    points, faces = [], []
    n = 6
    for i, (x, z, y, width) in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = hypot(dx, dz)
        for j in range(n):
            angle = j * 2 * pi / n
            points.append((x - dz * width * cos(angle) / length, y + 0.8 * width * sin(angle),
                           z + dx * width * cos(angle) / length))
            if i:
                a = (i - 1) * n + j
                b = (i - 1) * n + (j + 1) % n
                faces.append((a, b, b + n, a + n))
    faces.extend((tuple(range(n)), tuple(range(len(points) - n, len(points)))))
    data = mesh(name, points, faces, DRIFTWOOD)
    orient(data)
    for face in data.polygons:
        face.material_index = int(face.index % 5 in (1, 3))


def build_scene():
    resources = f"""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://assets/route/{NAME}.glb" id="Landscape"]
[ext_resource type="Shader" path="res://src/route/route_ground.gdshader" id="Ground"]
[ext_resource type="Texture2D" path="res://assets/route/ground_brush_masks.png" id="Masks"]
[ext_resource type="Shader" path="res://src/route/route_quicksand.gdshader" id="Quicksand"]

[sub_resource type="ShaderMaterial" id="DesertFloor"]
shader = ExtResource("Ground")
shader_parameter/brush_masks = ExtResource("Masks")
shader_parameter/dry_ochre = Color(0.72, 0.5, 0.3, 1)
shader_parameter/leaf_litter = Color(0.86, 0.71, 0.5, 1)
shader_parameter/moss = Color(0.79, 0.6, 0.39, 1)
shader_parameter/mineral = Color(0.66, 0.4, 0.26, 1)
shader_parameter/track_strength = 0.0

[sub_resource type="ShaderMaterial" id="QuicksandSurface"]
shader = ExtResource("Quicksand")

[sub_resource type="ProceduralSkyMaterial" id="Daylight"]
sky_top_color = Color(0.3, 0.53, 0.8, 1)
sky_horizon_color = Color(0.93, 0.82, 0.64, 1)
ground_horizon_color = Color(0.82, 0.64, 0.44, 1)

[sub_resource type="Sky" id="Sky"]
sky_material = SubResource("Daylight")

[sub_resource type="Environment" id="Desert"]
background_mode = 2
sky = SubResource("Sky")
ambient_light_source = 2
ambient_light_color = Color(0.96, 0.86, 0.72, 1)
ambient_light_energy = 0.74
fog_enabled = true
fog_light_color = Color(0.91, 0.79, 0.61, 1)
fog_density = 0.0055
fog_sky_affect = 0.0
ssao_enabled = true
ssao_radius = 1.2
ssao_intensity = 1.2

[sub_resource type="BoxShape3D" id="FinishVolume"]
size = Vector3(6.3, 3.8, 4.0)
"""
    definitions = {
        "plank": ((0.85, 0.22, 7.55), 30.0, 0.95, 365.0),
        "log": ((0.58, 0.58, 3.18), 23.0, 0.84, 170.0),
        "stone": ((1.18, 0.73, 1.28), 34.0, 0.99, 0.0),
    }
    for kind, (size, _mass, friction, _float_mass) in definitions.items():
        resources += f'\n[sub_resource type="PhysicsMaterial" id="{kind}_surface"]\nfriction = {friction}\nrough = true\n'
        if kind == "log":
            resources += f'\n[sub_resource type="CylinderShape3D" id="{kind}_shape"]\nheight = {size[2]}\nradius = {size[0] / 2}\n'
        else:
            resources += f'\n[sub_resource type="BoxShape3D" id="{kind}_shape"]\nsize = Vector3{size}\n'
    lines = [
        '[node name="DesertShortcut" type="Node3D"]',
        '', '[node name="Environment" type="WorldEnvironment" parent="."]', 'environment = SubResource("Desert")',
        '', '[node name="Sun" type="DirectionalLight3D" parent="."]', 'rotation_degrees = Vector3(-61, -38, 0)',
        'light_color = Color(1, 0.93, 0.78, 1)', 'light_energy = 1.7', 'shadow_enabled = true',
        'directional_shadow_max_distance = 57.0',
        '', '[node name="Landscape" parent="." instance=ExtResource("Landscape")]',
    ]
    materials = {"Ground": "DesertFloor", "Water": "QuicksandSurface"}
    for index, name in enumerate(sorted(o.name.removesuffix("-col") for o in bpy.context.scene.objects)):
        if name in materials:
            lines.extend(("", f'[node name="{name}" parent="Landscape" index="{index}"]',
                          f'material_override = SubResource("{materials[name]}")'))

    def add(name, kind="Node3D", parent=".", fields=()):
        lines.extend(("", f'[node name="{name}" type="{kind}" parent="{parent}"]', *fields))

    def marker(name, x, z, parent=".", y=None, fields=()):
        height = ground(x, z) if y is None else y
        add(name, "Marker3D", parent, (f"position = Vector3({x:.3f}, {height:.3f}, {z:.3f})", *fields))

    def sign(name, text, x, z, lift=1.7):
        add(name, "Label3D", fields=(f"position = Vector3({x}, {ground(x, z) + lift:.3f}, {z})",
            "billboard = 1", f'text = "{text}"', "font_size = 44", "pixel_size = 0.0048",
            "outline_size = 10", "modulate = Color(1, 0.78, 0.4, 1)"))

    marker("Start", *START)
    marker("Equipment", 2.7, 13.2)
    marker("Recovery", 0, 0, y=-7.0)
    marker("Rest", 2.2, -1.2)
    x, z = FINISH
    add("Finish", "Area3D", fields=(f"position = Vector3({x}, {ground(x,z):.3f}, {z})",
        "collision_layer = 0", "collision_mask = 0", "monitoring = false", "monitorable = false"))
    add("Volume", "CollisionShape3D", "Finish", ("position = Vector3(0, 1.2, 0)", 'shape = SubResource("FinishVolume")'))
    add("Sign", "Label3D", "Finish", ("position = Vector3(0, 1.8, 0)", "billboard = 1",
        'text = "ФІНІШ"', "font_size = 56", "pixel_size = 0.0055", "outline_size = 10"))
    sign("QuicksandSign", "ОБЕРЕЖНО: СИПУЧІ ПІСКИ", -1.4, -0.9)
    sign("GorgeSign", "ОБЕРЕЖНО: РОЗЛОМ", -1.2, GORGE + 2.9)
    add("WetGround")
    # Same contract as the jungle marsh: a thick, slow surface you sink into.
    marker("Quicksand", 0.0, (NEAR + FAR) * 0.5, "WetGround", QUICKSAND, (
        f"metadata/half_extents = Vector2(15.0, {(NEAR - FAR) * 0.5 + 0.7:.2f})",
        "metadata/footing = 0.08", "metadata/wading_depth = 0.12", "metadata/viscous_depth = 0.75",
        "metadata/breath_seconds = 3.2", "metadata/mud_depth = 0.40"))
    add("Checkpoints")
    for name, x, z in (("NearBank", 2.2, -1.2), ("FarBank", -2.0, -15.2), ("GorgeCamp", 2.4, -28.2)):
        marker(name, x, z, "Checkpoints", fields=("metadata/radius = 1.9",))
        add("Marker", "Label3D", f"Checkpoints/{name}", ("position = Vector3(0, 1.0, 0)", "billboard = 1",
            'text = "МІСЦЕ ЗБОРУ"', "font_size = 36", "pixel_size = 0.0044", "outline_size = 8",
            "modulate = Color(1, 0.85, 0.45, 1)"))
        marker("Medkit", 0.83, 0.32, f"Checkpoints/{name}",
               ground(x + 0.83, z + 0.32) - ground(x, z), fields=('metadata/item = "medkit"',))

    def plant(name, model, x, z, scale, yaw, parent="Jungle", collision="", y=None):
        fields = [f"rotation = Vector3(0, {yaw:.4f}, 0)", f"scale = Vector3({scale}, {scale}, {scale})",
                  f'metadata/model = "{model}"']
        if collision:
            fields.append(f'metadata/collision = "{collision}"')
        marker(name, x, z, parent, ground(x, z) - 0.09 if y is None else y, fields)

    # The runtime dresses the level from the node named "Jungle"; here it holds desert dressing.
    add("Jungle")
    # A small oasis at the start camp and a pair of palms over the far camp.
    for name, model, x, z, size, yaw in (
        ("OasisPalmA", "PalmTree_1", -5.6, 10.6, 1.05, 0.4),
        ("OasisPalmB", "PalmTree_3", 5.9, 8.9, 1.12, -0.8),
        ("OasisPalmC", "PalmTree_1", -6.6, 5.2, 0.9, 1.9),
        ("CampPalm", "PalmTree_3", -6.1, -16.4, 1.0, 0.7),
        ("FinishPalm", "PalmTree_1", 5.4, -40.6, 1.08, -1.2),
    ):
        plant(name, model, x, z, size, yaw, collision="trunk")
    for i, (x, z) in enumerate(((-4.4, 9.6), (4.7, 10.4), (-5.2, 6.6), (4.4, 7.2), (-4.9, -15.7), (4.6, -39.4))):
        plant(f"OasisGrass{i}", "Grass_2", x, z, 1.4, i * 0.9)
        plant(f"OasisBush{i}", "Bush_2", x + 0.6, z - 0.5, 0.8, i * 1.3)
    rocks = ("Rock_1", "Rock_2", "Rock_4", "Rock_5", "Rock_6", "Rock_7", "Rock_3")
    for i, (gx, gz) in enumerate((x, z) for x in range(-20, 22, 3) for z in range(-50, 20, 3)):
        rng = Random(7211 + i * 4153)
        x, z = gx + rng.uniform(-1.0, 1.0), gz + rng.uniform(-1.0, 1.0)
        room = abs(x - center(z))
        width = half_width(z)
        if room >= width + 2.4 and rng.random() < 0.2:
            scale = round(rng.uniform(0.7, 1.5), 3)
            plant(f"Boulder{i}", rng.choice(rocks), x, z, scale, rng.uniform(-pi, pi),
                  collision="solid", y=ground(x, z) - 0.3 * scale)
        elif width - 1.4 < room < width + 1.0 and ground(x, z) > QUICKSAND + 0.1 and rng.random() < 0.35:
            plant(f"Scrub{i}", "Grass_2", x, z, round(rng.uniform(0.9, 1.5), 3), rng.uniform(-pi, pi))
    for i, (x, z, yaw) in enumerate(((-6.4, 1.8, 0.3), (6.7, 0.4, -1.1), (-7.0, -17.8, 2.2), (6.9, -20.0, 0.9),
                                      (-7.1, -26.2, 1.6), (7.2, -34.6, -0.4))):
        plant(f"DeadStump{i}", "TreeStump", x, z, 0.85, yaw, collision="solid")
        plant(f"DryLog{i}", "WoodLog", x + 0.9 * cos(yaw), z + 0.6, 0.9, yaw + 0.6)

    add("CourseModules")
    add("Dunes", parent="CourseModules")
    for i, coords in enumerate((((-4.0, 7.2), (3.8, 2.4)), ((4.2, 6.8), (-3.9, 2.0)))):
        add(f"Layout{i}", parent="CourseModules/Dunes")
        for j, (x, z) in enumerate(coords):
            plant(f"Rock{j}", "Rock_3", x, z, 0.42, i + j * 1.7, f"CourseModules/Dunes/Layout{i}", "solid")

    add("Supplies")
    for group in ("Dune", "Bank", "Gorge", "Terrace"):
        add(group, parent="Supplies")
    props = {
        # Stones to throw into the quicksand: they settle and become stepping stones.
        "Dune": (("RockA", "stone", -1.2, 6.9, 0.12), ("RockB", "stone", 1.6, 7.5, 0.38),
                 ("RockC", "stone", -2.4, 4.4, -0.16), ("RockD", "stone", 2.7, 4.1, 0.18),
                 ("Timber", "log", 0.4, 9.4, 1.31)),
        # Planks long enough to reach the central outcrop from either shore.
        "Bank": (("BoardA", "plank", -3.3, 0.6, 0.047), ("BoardB", "plank", -1.9, 0.4, -0.045),
                 ("Timber", "log", 3.3, 0.5, -0.14), ("Rock", "stone", 2.4, 2.1, 0.31)),
        "Gorge": (("BoardA", "plank", 3.05, -17.4, 0.035), ("BoardB", "plank", -3.35, -18.0, -0.04),
                  ("Timber", "log", 4.6, -20.4, 1.42)),
        "Terrace": (("RockA", "stone", -2.1, -28.7, 0.21), ("RockB", "stone", 1.5, -29.5, -0.33),
                    ("RockC", "stone", 3.6, -27.4, 0.52), ("Timber", "log", -4.2, -29.4, 0.95)),
    }
    for group, objects in props.items():
        for i, shift in enumerate((0.0, 0.13)):
            parent = f"Supplies/{group}/Layout{i}"
            add(f"Layout{i}", parent=f"Supplies/{group}")
            for name, kind, x, z, yaw in objects:
                x += shift
                size, mass, _friction, buoyancy = definitions[kind]
                base = max(ground(x + k * sin(yaw) * size[2], z + k * cos(yaw) * size[2]) for k in (-0.44, 0.0, 0.44))
                fields = [f"rotation = Vector3(0, {yaw:g}, 0)", f'metadata/kind = "{kind}"',
                          f'metadata/dimensions = Vector3{size}', f"metadata/mass = {mass}",
                          f'metadata/material = SubResource("{kind}_surface")', f'metadata/shape = SubResource("{kind}_shape")']
                if kind == "stone":
                    fields.append("metadata/mud_bearing = 9200.0")
                if buoyancy:
                    fields.append(f"metadata/water_displacement = {buoyancy}")
                if kind == "plank":
                    fields.append('metadata/model = "jungle_plank"')
                if kind == "log":
                    fields.append("metadata/shape_rotation = Vector3(1.570796, 0, 0)")
                marker(name, x, z, parent, base + size[1] * 0.5 + 0.025, fields)
    lines.extend(("", '[editable path="Landscape"]', ""))
    (ROOT / f"src/route/{NAME}.tscn").write_text(resources + "\n" + "\n".join(lines), encoding="utf-8")


terrain()
# Outcrops standing in the quicksand: one in the middle, a low one to the west.
island("Outcrop00", 0.6, -8.1, QUICKSAND + 0.55, 1.15, 0.95, 0.4)
island("Outcrop01", -4.6, -7.4, QUICKSAND + 0.22, 0.8, 0.7, 1.3)
for i, (x, z, rx, rz, height, skew, buried) in enumerate((
    # Hoodoos along the canyon walls.
    (-9.8, 8.4, 2.2, 1.8, 4.2, 0.43, 1.2), (10.4, 5.0, 2.6, 2.3, 5.0, 0.56, 1.8),
    (-9.6, 2.6, 2.4, 1.7, 3.8, 0.33, 1.5), (9.0, -1.4, 2.0, 1.8, 3.6, 0.78, 1.4),
    (-12.4, -6.8, 2.8, 2.4, 4.6, 0.91, 1.6), (12.6, -9.1, 3.2, 2.6, 5.1, 0.49, 1.7),
    (-9.4, -14.6, 2.4, 1.9, 4.1, 0.61, 1.5), (9.1, -13.9, 2.6, 1.9, 4.4, 0.76, 1.7),
    (7.8, -46.2, 4.5, 3.9, 7.9, 0.29, 2.32), (-11.5, -47.6, 7.4, 4.15, 8.7, 0.54, 2.64),
    (16.1, -45.0, 5.8, 4.1, 10.9, 0.68, 3.7), (-18.0, -17.1, 4.55, 5.3, 9.3, 0.36, 2.67),
    (-10.6, -20.4, 2.5, 2.0, 4.0, 0.52, 1.7), (10.9, -23.9, 2.7, 2.1, 4.3, 0.13, 1.8),
    (-11.0, -26.7, 2.4, 2.2, 3.9, 0.87, 1.6), (10.7, -29.6, 2.8, 2.2, 4.2, 0.71, 1.8),
    (-10.5, -33.6, 3.0, 2.4, 4.6, 0.41, 1.9), (11.0, -36.9, 2.6, 2.0, 4.4, 0.83, 1.6),
    (-10.9, -40.2, 2.9, 2.3, 4.5, 0.27, 1.8),
)):
    hoodoo(f"Hoodoo{i:02d}", x, z, min(rx, rz) * 0.85, height * 1.25, skew, buried)
for i, formation in enumerate((
    # Blocks lying on the crevasse floor.
    (1.9, GORGE - 0.2, 0.85, 0.7, 0.8, 0.35, 0.25), (-2.6, GORGE + 0.4, 0.7, 0.6, 0.65, 1.1, 0.2),
    (5.2, GORGE - 0.5, 0.75, 0.55, 0.7, 0.6, 0.2),
)):
    crag(f"Sandstone{i:02d}", *formation)
for i, (x, z, height, yaw, arms) in enumerate((
    (-6.2, 8.0, 2.6, 0.3, ((0.45, 0.55, 0.7, 1), (0.6, 0.5, 0.55, -1))),
    (6.6, 3.4, 3.1, 1.2, ((0.5, 0.6, 0.9, 1),)),
    (-7.2, -1.2, 2.2, 2.0, ((0.4, 0.5, 0.6, -1),)),
    (7.9, -15.8, 2.8, 0.7, ((0.45, 0.55, 0.8, 1), (0.55, 0.5, 0.6, -1))),
    (-6.9, -21.6, 2.4, 1.9, ((0.5, 0.5, 0.7, 1),)),
    (6.8, -26.4, 3.3, 2.6, ((0.4, 0.6, 0.9, -1), (0.62, 0.5, 0.6, 1))),
    (-6.6, -36.0, 2.7, 0.9, ((0.5, 0.55, 0.75, 1),)),
    (6.4, -38.4, 2.0, 2.3, ()),
)):
    cactus(f"Cactus{i}", x, z, height, yaw, arms)
ribcage("Ribcage", -5.4, -2.5, 0.35)

for name, path in (
    ("SnagA", [(5.6, -4.3, .55), (4.9, -4.9, .42), (4.3, -5.6, .30), (3.9, -6.1, .18)]),
    ("SnagB", [(-6.6, -11.9, .5), (-6.0, -11.2, .38), (-5.3, -10.7, .26), (-4.9, -10.2, .14)]),
):
    snag(name, [(x, z, QUICKSAND + width * 0.15 + 0.12 * k, width * 0.32)
                for k, (x, z, width) in enumerate(path)])
build_scene()
(ROOT / "art/route").mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / f"art/route/{NAME}.blend"))
bpy.ops.export_scene.gltf(filepath=str(ROOT / f"assets/route/{NAME}.glb"), export_format="GLB", export_yup=True)
