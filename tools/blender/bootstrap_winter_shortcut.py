"""Build the winter walking level and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/bootstrap_winter_shortcut.py -- NEW_DIRECTORY

A snowbound mountain pass. The first obstacle is a drift of loose powder across
the whole valley floor: it uses the same wet-ground contract as the jungle marsh
and the desert quicksand (surface height, footing, wading and viscous depth,
breath limit, mud depth). Walkers flounder and sink past their heads, stones
settle into it and planks lie on top. Then an ice crevasse and a rock step lead
up to the finish on a shelf under the pass.
"""
from math import cos, floor, pi, sin
from pathlib import Path
import sys
from random import Random

import bmesh
import bpy
from mathutils import Vector


sys.path.insert(0, str(Path(__file__).resolve().parent))
import route_camp  # noqa: E402
from bootstrap_output import new_output_directory  # noqa: E402
from export_asset import export_glb  # noqa: E402

OUTPUT = new_output_directory()

NAME = "winter_shortcut"
BANK = 1.6
POWDER = 1.45
NEAR = -3.6
FAR = -13.0
START = (0.3, 12.0)
FINISH = (0.4, -38.6)
CREVASSE = -23.6
CREVASSE_FLOOR = -1.2
STEP = -31.5
STEP_RISE = 1.8
# Camps: the start camp, then one beside each checkpoint, its fire toward the nearer wall.
CAMPS = [("StartCamp", 3.4, 13.4, 1.0)] + [
    (name, x + (1.9 if x > 0 else -1.9), z, 1.0 if x > 0 else -1.0)
    for name, x, z in (('NearBank', 2.2, -1.2), ('FarBank', -2.0, -15.6), ('CrevasseCamp', 2.4, -28.2))]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def smooth(low, high, value):
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def center(z):
    return 0.7 * sin(z * 0.17)


def half_width(z):
    # The valley opens around the start camp and again across the drift, so the
    # powder reaches wall to wall and nobody walks around it.
    widen = smooth(-0.5, -4.0, z) * smooth(-16.5, -12.5, z)
    return 6.4 + 1.0 * sin(z * 0.21 + 0.4) + 2.3 * widen + 2.0 * smooth(6.0, 10.0, z)


def rugged(x, z):
    # Granite breaks into buttresses and gullies rather than smooth slopes.
    return 0.55 * sin(x * 0.9 + z * 0.37) + 0.35 * sin(z * 1.3 - x * 0.5) + 0.2 * cos(x * 2.1 + z * 1.7)


def drift_inside(x, z):
    near = NEAR + 0.35 * sin(x * 0.5)
    far = FAR + 0.30 * cos(x * 0.43)
    return min(near - z, z - far)


def floor_level(z):
    return BANK * smooth(9.5, 3.0, z) + STEP_RISE * smooth(STEP + 0.25, STEP - 0.25, z)


def ground(x, z):
    room = abs(x - center(z))
    width = half_width(z)
    base = floor_level(z)
    base += 0.06 * sin(x * 1.1 + z * 0.5) + 0.05 * cos(z * 1.5 - x * 0.35)
    # The drift: a packed rim at the edge, then a hollow filled with powder that
    # swallows anyone who wades past their knees.
    inside = drift_inside(x, z)
    shore = smooth(-0.6, 0.25, inside)
    bed = POWDER - 0.08 - 2.45 * smooth(0.0, 2.6, inside) + 0.07 * sin(x * 1.9 + z)
    base = base * (1.0 - shore) + bed * shore
    rise = smooth(width, width + 2.4, room)
    wall = rise * (4.8 + 0.9 * sin(z * 0.29 + x * 0.21) + rugged(x, z))
    wall += smooth(width + 2.4, width + 12.0, room) * (4.5 + 1.2 * sin(z * 0.13 + x * 0.3))
    back = smooth(14.3, 17.9, z) * (3.2 + 0.5 * sin(x))
    rim = (1.0 - smooth(-44.0, -40.8, z)) * (4.4 + sin(x * 0.61))
    return base + wall + back + rim + crevasse(x, z, room, width)


def crevasse(x, z, room, width):
    # An ice crevasse across the valley. The plank is the way across; the west end of
    # the near side ramps back up for anyone who falls in.
    across = abs(z - CREVASSE) - 0.35 * sin(x * 0.9)
    cut = (1.0 - smooth(1.45, 1.95, across)) * (1.0 - smooth(width + 1.0, width + 3.2, room))
    depth = floor_level(CREVASSE) - CREVASSE_FLOOR + 0.25 * sin(x * 1.3)
    ramp = smooth(-2.5, -6.8, x) * smooth(CREVASSE - 0.2, CREVASSE + 0.9, z)
    return -depth * cut * (1.0 - ramp)


def material(name, rgb, roughness=0.92):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    shader = next(n for n in value.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = roughness
    return value


SNOW_CAP = material("Snow cap", (0.88, 0.91, 0.96))
ROCK = [material("Granite " + str(i), rgb) for i, rgb in enumerate((
    (0.27, 0.28, 0.3), (0.35, 0.36, 0.38), (0.21, 0.22, 0.25), (0.42, 0.42, 0.43)))] + [SNOW_CAP]
ICE = [material("Blue ice " + str(i), rgb, 0.25) for i, rgb in enumerate((
    (0.46, 0.64, 0.78), (0.56, 0.74, 0.86), (0.36, 0.55, 0.7), (0.62, 0.79, 0.9)))] + [SNOW_CAP]
BARK = [material("Pine bark", (0.17, 0.11, 0.07)), material("Pine bark ridge", (0.24, 0.16, 0.1))]
NEEDLES = [material("Pine needles", (0.05, 0.14, 0.09)), material("Pine needles lit", (0.08, 0.2, 0.12)), SNOW_CAP]
POLE = [material("Trail pole", (0.62, 0.11, 0.08)), material("Weathered pole", (0.34, 0.27, 0.2))]
SKI = [material("Ski top", (0.78, 0.2, 0.1), 0.5), material("Ski edge", (0.12, 0.12, 0.13), 0.4)]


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
        if a[1] < POWDER:
            outline.append((a[0], POWDER, a[2]))
        if (a[1] < POWDER) != (b[1] < POWDER):
            t = (POWDER - a[1]) / (b[1] - a[1])
            outline.append((a[0] + t * (b[0] - a[0]), POWDER, a[2] + t * (b[2] - a[2])))
    return outline


def terrain():
    xs = [i * 0.5 for i in range(-44, 45)]
    zs = [i * 0.25 for i in range(-204, 93)]
    points = [(x, ground(x, z), z) for z in zs for x in xs]
    faces, powder, powder_faces = [], [], []
    width = len(xs)
    for row in range(len(zs) - 1):
        for col in range(width - 1):
            a = row * width + col
            for face in ((a, a + width, a + width + 1), (a, a + width + 1, a + 1)):
                faces.append(face)
                if FAR - 1.4 < zs[row] < NEAR + 1.4:
                    outline = clip_surface([points[n] for n in face])
                    if len(outline) >= 3:
                        index = len(powder)
                        powder.extend(outline)
                        powder_faces.append(tuple(range(index, len(powder))))
    snow = material("Packed snow", (0.86, 0.89, 0.94))
    tint = snow.node_tree.nodes.new("ShaderNodeVertexColor")
    tint.layer_name = "Soil"
    shader = next(n for n in snow.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    snow.node_tree.links.new(tint.outputs["Color"], shader.inputs["Base Color"])
    floor_mesh = mesh("Ground", points, faces, [snow])
    colors = floor_mesh.color_attributes.new(name="Soil", type="FLOAT_COLOR", domain="POINT")
    floor_mesh.color_attributes.active_color = colors
    uv = floor_mesh.uv_layers.new(name="Ground")
    for i, (x, y, z) in enumerate(points):
        drift = smooth(-0.6, 0.83, sin(x * 0.43 + z * 0.23) + 0.40 * cos(z * 0.61 - x * 0.27))
        bright, shade, ice = (0.9, 0.92, 0.96), (0.74, 0.8, 0.9), (0.5, 0.68, 0.82)
        rgb = [(1.0 - drift) * a + drift * b for a, b in zip(bright, shade)]
        # The crevasse walls and floor are old blue ice with a glossy sheen.
        glaze = (1.0 - smooth(floor_level(CREVASSE) - 1.4, floor_level(CREVASSE) - 0.3, y)) if abs(z - CREVASSE) < 2.6 else 0.0
        rgb = [a * (1.0 - glaze) + b * glaze for a, b in zip(rgb, ice)]
        colors.data[i].color = (*rgb, glaze * 0.7)
    for loop in floor_mesh.loops:
        x, _y, z = points[loop.vertex_index]
        uv.data[loop.index].uv = (x * 0.15, z * 0.15)
    for face in floor_mesh.polygons:
        face.use_smooth = True
    mesh("Powder", powder, powder_faces, [material("Loose powder", (0.92, 0.94, 0.98))], solid=False)


def crag(name, x, z, rx, rz, height, skew, buried, surfaces=ROCK):
    # A granite block; its top and upper band carry a cap of snow.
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
    data = mesh(name, points, faces, surfaces)
    orient(data)
    for face in data.polygons:
        band = face.index // (2 * n) + 1
        snowy = face.index == len(faces) - 1 or (band == 3 and (face.index + int(skew * 5)) % 4 == 0)
        face.material_index = 4 if snowy else (face.index // 2 + int(skew * 7)) % 4


def tube(name, path, surfaces, sides=7, solid=True):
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
    data = mesh(name, points, faces, surfaces, solid)
    orient(data)
    for face in data.polygons:
        face.material_index = int(face.index % sides in (1, 4)) if len(surfaces) > 1 else 0
        face.use_smooth = False
    return data


def pine(name, x, z, height, skew):
    # A spruce with snow lying on its tiers. Only the trunk is solid, so the
    # branches brush past the crew instead of stopping them.
    base = ground(x, z)
    radius = 0.09 + height * 0.016
    tube(f"{name}Trunk", [(x, base - 0.3, z, radius), (x, base + height * 0.5, z, radius * 0.75),
                          (x, base + height * 0.96, z, radius * 0.3)], BARK, 6)
    points, faces, surfaces = [], [], []
    n = 9
    tiers = 4
    for tier in range(tiers):
        bottom = base + height * (0.2 + 0.19 * tier)
        top = bottom + height * (0.36 if tier < tiers - 1 else 0.3)
        spread = height * 0.26 * (1.0 - 0.21 * tier)
        start = len(points)
        for i in range(n):
            angle = i * 2 * pi / n + skew + tier * 0.55
            jag = 1.0 + 0.2 * sin(i * 2.3 + tier * 1.7 + skew)
            points.append((x + cos(angle) * spread * jag, bottom - height * 0.035 * jag, z + sin(angle) * spread * jag))
        for i in range(n):
            angle = i * 2 * pi / n + skew + tier * 0.55 + pi / n
            points.append((x + cos(angle) * spread * 0.5, bottom + (top - bottom) * 0.45, z + sin(angle) * spread * 0.5))
        apex = len(points)
        points.append((x, top, z))
        for i in range(n):
            j = (i + 1) % n
            faces.append((start + i, start + j, start + n + i))
            surfaces.append(2 if (i + tier) % 3 == 0 else 0)
            faces.append((start + j, start + n + j, start + n + i))
            surfaces.append(1)
            faces.append((start + n + i, start + n + j, apex))
            surfaces.append(2 if (i + tier) % 4 != 1 else 1)
        faces.append(tuple(range(start, start + n)))
        surfaces.append(0)
    data = mesh(f"{name}Crown", points, faces, NEEDLES, solid=False)
    orient(data)
    for face, surface in zip(data.polygons, surfaces):
        face.material_index = surface
        face.use_smooth = False


def board(name, center_point, length, width, thick, yaw, pitch, surfaces, solid=False):
    # A thin oriented box, such as a ski standing in the snow.
    along = Vector((cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch)))
    side = Vector((-sin(yaw), 0.0, cos(yaw)))
    up = along.cross(side).normalized()
    c = Vector(center_point)
    points = []
    for a in (-0.5, 0.5):
        for s in (-0.5, 0.5):
            for u in (-0.5, 0.5):
                p = c + along * (a * length) + side * (s * width) + up * (u * thick)
                points.append((p.x, p.y, p.z))
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    data = mesh(name, points, faces, surfaces, solid)
    orient(data)
    for face in data.polygons:
        face.material_index = 0 if face.index in (0, 1) else 1


def island(name, x, z, top, rx, rz, skew):
    # A granite outcrop standing in the powder, top at a set height.
    base = ground(x, z)
    crag(name, x, z, rx, rz, top - base + 0.3, skew, 0.3)


def build_scene():
    resources = f"""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://assets/route/{NAME}.glb" id="Landscape"]
[ext_resource type="Shader" path="res://src/route/route_ground.gdshader" id="Ground"]
[ext_resource type="Texture2D" path="res://assets/route/ground_brush_masks.png" id="Masks"]
[ext_resource type="Shader" path="res://src/route/route_powder.gdshader" id="Powder"]

[sub_resource type="ShaderMaterial" id="SnowFloor"]
shader = ExtResource("Ground")
shader_parameter/brush_masks = ExtResource("Masks")
shader_parameter/dry_ochre = Color(0.8, 0.85, 0.93, 1)
shader_parameter/leaf_litter = Color(0.96, 0.97, 1, 1)
shader_parameter/moss = Color(0.84, 0.88, 0.94, 1)
shader_parameter/mineral = Color(0.4, 0.42, 0.46, 1)
shader_parameter/track_strength = 0.0

[sub_resource type="ShaderMaterial" id="PowderSurface"]
shader = ExtResource("Powder")

[sub_resource type="ProceduralSkyMaterial" id="Overcast"]
sky_top_color = Color(0.5, 0.61, 0.76, 1)
sky_horizon_color = Color(0.85, 0.89, 0.94, 1)
ground_horizon_color = Color(0.78, 0.83, 0.9, 1)

[sub_resource type="Sky" id="Sky"]
sky_material = SubResource("Overcast")

[sub_resource type="Environment" id="Winter"]
background_mode = 2
sky = SubResource("Sky")
ambient_light_source = 2
ambient_light_color = Color(0.78, 0.85, 0.96, 1)
ambient_light_energy = 0.82
fog_enabled = true
fog_light_color = Color(0.84, 0.88, 0.94, 1)
fog_density = 0.011
fog_sky_affect = 0.0
ssao_enabled = true
ssao_radius = 1.2
ssao_intensity = 1.1

[sub_resource type="BoxShape3D" id="FinishVolume"]
size = Vector3(6.3, 3.8, 4.0)

[sub_resource type="Gradient" id="FlakeFade"]
offsets = PackedFloat32Array(0, 0.4, 1)
colors = PackedColorArray(1, 1, 1, 1, 1, 1, 1, 0.75, 1, 1, 1, 0)

[sub_resource type="GradientTexture2D" id="FlakeShape"]
gradient = SubResource("FlakeFade")
width = 32
height = 32
fill = 1
fill_from = Vector2(0.5, 0.5)
fill_to = Vector2(1, 0.5)

[sub_resource type="StandardMaterial3D" id="FlakeMaterial"]
transparency = 1
shading_mode = 0
albedo_color = Color(0.97, 0.98, 1, 0.9)
albedo_texture = SubResource("FlakeShape")
billboard_mode = 3

[sub_resource type="QuadMesh" id="Flake"]
material = SubResource("FlakeMaterial")
size = Vector2(0.07, 0.07)

[sub_resource type="ParticleProcessMaterial" id="Snowfall"]
emission_shape = 3
emission_box_extents = Vector3(17, 0.5, 33)
direction = Vector3(0.25, -1, 0.1)
spread = 14.0
initial_velocity_min = 0.7
initial_velocity_max = 1.2
gravity = Vector3(0.12, -0.25, 0)
scale_min = 0.5
scale_max = 1.4
turbulence_enabled = true
turbulence_noise_strength = 0.6
turbulence_influence_min = 0.05
turbulence_influence_max = 0.18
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
        '[node name="WinterShortcut" type="Node3D"]',
        '', '[node name="Environment" type="WorldEnvironment" parent="."]', 'environment = SubResource("Winter")',
        '', '[node name="Sun" type="DirectionalLight3D" parent="."]', 'rotation_degrees = Vector3(-38, -32, 0)',
        'light_color = Color(0.92, 0.95, 1, 1)', 'light_energy = 1.15', 'shadow_enabled = true',
        'directional_shadow_max_distance = 57.0',
        '', '[node name="Snowfall" type="GPUParticles3D" parent="."]', 'position = Vector3(0, 13, -15)',
        'cast_shadow = 0', 'amount = 2400', 'lifetime = 14.0', 'preprocess = 14.0',
        'visibility_aabb = AABB(-20, -16, -36, 40, 20, 72)', 'process_material = SubResource("Snowfall")',
        'draw_pass_1 = SubResource("Flake")',
        '', '[node name="Landscape" parent="." instance=ExtResource("Landscape")]',
    ]
    materials = {"Ground": "SnowFloor", "Powder": "PowderSurface"}
    for index, name in enumerate(sorted(o.name.removesuffix("-col") for o in bpy.context.scene.objects)):
        if name in materials:
            lines.extend(("", f'[node name="{name}" parent="Landscape" index="{index}"]',
                          f'material_override = SubResource("{materials[name]}")'))

    def add(name, kind="Node3D", parent=".", fields=()):
        lines.extend(("", f'[node name="{name}" type="{kind}" parent="{parent}"]', *fields))

    def marker(name, x, z, parent=".", y=None, fields=()):
        height = ground(x, z) if y is None else y
        add(name, "Marker3D", parent, (f"position = Vector3({x:.3f}, {height:.3f}, {z:.3f})", *fields))

    marker("Start", *START)
    marker("Recovery", 0, 0, y=-7.0)
    marker("Rest", 2.2, -1.2)
    x, z = FINISH
    add("Finish", "Area3D", fields=(f"position = Vector3({x}, {ground(x,z):.3f}, {z})",
        "collision_layer = 0", "collision_mask = 0", "monitoring = false", "monitorable = false"))
    add("Volume", "CollisionShape3D", "Finish", ("position = Vector3(0, 1.2, 0)", 'shape = SubResource("FinishVolume")'))
    add("WetGround")
    # Same contract as the jungle marsh and the quicksand: a soft surface you sink into.
    marker("Powder", 0.0, (NEAR + FAR) * 0.5, "WetGround", POWDER, (
        f"metadata/half_extents = Vector2(15.0, {(NEAR - FAR) * 0.5 + 0.7:.2f})",
        "metadata/footing = 0.12", "metadata/wading_depth = 0.18", "metadata/viscous_depth = 0.85",
        "metadata/breath_seconds = 4.0", "metadata/mud_depth = 0.45"))
    add("Checkpoints")
    for name, x, z in (("NearBank", 2.2, -1.2), ("FarBank", -2.0, -15.6), ("CrevasseCamp", 2.4, -28.2)):
        marker(name, x, z, "Checkpoints", fields=("metadata/radius = 1.9",))
        marker("Medkit", 0.83, 0.32, f"Checkpoints/{name}",
               ground(x + 0.83, z + 0.32) - ground(x, z), fields=('metadata/item = "medkit"',))

    route_camp.nodes(add, marker, ground, CAMPS)

    def plant(name, model, x, z, scale, yaw, parent="Jungle", collision="", y=None):
        fields = [f"rotation = Vector3(0, {yaw:.4f}, 0)", f"scale = Vector3({scale}, {scale}, {scale})",
                  f'metadata/model = "{model}"']
        if collision:
            fields.append(f'metadata/collision = "{collision}"')
        marker(name, x, z, parent, ground(x, z) - 0.09 if y is None else y, fields)

    # The runtime dresses the level from the node named "Jungle"; here it holds winter dressing.
    add("Jungle")
    route_camp.dressing(plant, CAMPS, FINISH, ground)
    rocks = ("Rock_1", "Rock_2", "Rock_4", "Rock_5", "Rock_6", "Rock_7", "Rock_3")
    for i, (gx, gz) in enumerate((x, z) for x in range(-20, 22, 3) for z in range(-50, 20, 3)):
        rng = Random(9137 + i * 4153)
        x, z = gx + rng.uniform(-1.0, 1.0), gz + rng.uniform(-1.0, 1.0)
        room = abs(x - center(z))
        width = half_width(z)
        if room >= width + 2.4 and rng.random() < 0.16:
            scale = round(rng.uniform(0.7, 1.5), 3)
            plant(f"Boulder{i}", rng.choice(rocks), x, z, scale, rng.uniform(-pi, pi),
                  collision="solid", y=ground(x, z) - 0.3 * scale)
    for i, (x, z, yaw) in enumerate(((-6.4, 1.8, 0.3), (6.7, 0.4, -1.1), (-7.0, -17.8, 2.2), (6.9, -20.0, 0.9),
                                      (-7.1, -26.2, 1.6), (7.2, -34.6, -0.4))):
        plant(f"Stump{i}", "TreeStump", x, z, 0.85, yaw, collision="solid")
        plant(f"Log{i}", "WoodLog", x + 0.9 * cos(yaw), z + 0.6, 0.9, yaw + 0.6)
    # Firewood and a camp kit at the start.
    plant("CampLog", "WoodLog", -3.6, 9.8, 1.0, 0.4)
    plant("CampStump", "TreeStump", -4.4, 10.6, 0.8, 1.1, collision="solid")

    add("CourseModules")
    add("Drifts", parent="CourseModules")
    for i, coords in enumerate((((-4.0, 7.2), (3.8, 2.4)), ((4.2, 6.8), (-3.9, 2.0)))):
        add(f"Layout{i}", parent="CourseModules/Drifts")
        for j, (x, z) in enumerate(coords):
            plant(f"Rock{j}", "Rock_3", x, z, 0.42, i + j * 1.7, f"CourseModules/Drifts/Layout{i}", "solid")

    add("Supplies")
    for group in ("Camp", "Bank", "Crevasse", "Terrace"):
        add(group, parent="Supplies")
    props = {
        # Stones to throw into the powder: they settle and become stepping stones.
        "Camp": (("RockA", "stone", -1.2, 6.9, 0.12), ("RockB", "stone", 1.6, 7.5, 0.38),
                 ("RockC", "stone", -2.4, 4.4, -0.16), ("RockD", "stone", 2.7, 4.1, 0.18),
                 ("Timber", "log", 0.4, 9.4, 1.31)),
        # Planks long enough to reach the central outcrop from either edge; they lie on the powder.
        "Bank": (("BoardA", "plank", -3.3, 0.6, 0.047), ("BoardB", "plank", -1.9, 0.4, -0.045),
                 ("Timber", "log", 3.3, 0.5, -0.14), ("Rock", "stone", 2.4, 2.1, 0.31)),
        "Crevasse": (("BoardA", "plank", 3.05, -17.6, 0.035), ("BoardB", "plank", -3.35, -18.2, -0.04),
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
    scene_path = OUTPUT / f"src/route/{NAME}.tscn"
    scene_path.parent.mkdir(parents=True, exist_ok=True)
    scene_path.write_text(resources + "\n" + "\n".join(lines), encoding="utf-8")


terrain()
# Outcrops standing in the powder: one in the middle, a low one to the west.
island("Outcrop00", 0.6, -8.3, POWDER + 0.55, 1.15, 0.95, 0.4)
island("Outcrop01", -4.6, -7.6, POWDER + 0.22, 0.8, 0.7, 1.3)
for i, (x, z, rx, rz, height, skew, buried) in enumerate((
    # Granite tors along the valley walls.
    (-9.8, 8.4, 2.2, 1.8, 3.6, 0.43, 1.2), (10.4, 5.0, 2.6, 2.3, 4.4, 0.56, 1.8),
    (-12.4, -6.8, 2.8, 2.4, 4.2, 0.91, 1.6), (12.6, -9.1, 3.2, 2.6, 4.6, 0.49, 1.7),
    (7.8, -46.2, 4.5, 3.9, 7.0, 0.29, 2.32), (-11.5, -47.6, 7.4, 4.15, 8.0, 0.54, 2.64),
    (16.1, -45.0, 5.8, 4.1, 9.6, 0.68, 3.7), (-18.0, -17.1, 4.55, 5.3, 8.3, 0.36, 2.67),
    (10.9, -23.9, 2.7, 2.1, 3.8, 0.13, 1.8), (-10.5, -33.6, 3.0, 2.4, 4.0, 0.41, 1.9),
)):
    crag(f"Tor{i:02d}", x, z, rx, rz, height, skew, buried)
for i, formation in enumerate((
    # Ice blocks fallen to the crevasse floor.
    (1.9, CREVASSE - 0.2, 0.85, 0.7, 0.8, 0.35, 0.25), (-2.6, CREVASSE + 0.4, 0.7, 0.6, 0.65, 1.1, 0.2),
    (5.2, CREVASSE - 0.5, 0.75, 0.55, 0.7, 0.6, 0.2),
)):
    crag(f"IceBlock{i:02d}", *formation, surfaces=ICE)
# Spruces on the slopes above the trail, kept clear of the walking line.
pines = [(-7.4, 9.6, 5.2), (7.6, 8.2, 6.0), (-8.1, 4.4, 4.6), (7.4, 1.6, 5.4), (-8.0, -0.8, 6.2),
         (9.6, -4.2, 5.8), (-10.4, -11.6, 6.4), (10.1, -14.8, 5.0), (-7.9, -18.6, 4.8), (7.9, -19.2, 5.6),
         (-8.4, -27.4, 5.9), (8.3, -30.2, 5.1), (-7.8, -36.6, 4.6), (7.4, -38.4, 5.3), (-6.2, -41.2, 4.4)]
rng = Random(4411)
for gx in range(-20, 22, 4):
    for gz in range(-46, 18, 4):
        x, z = gx + rng.uniform(-1.4, 1.4), gz + rng.uniform(-1.4, 1.4)
        if abs(x - center(z)) > half_width(z) + 3.2 and rng.random() < 0.45:
            pines.append((x, z, rng.uniform(4.5, 7.5)))
for i, (x, z, height) in enumerate(pines):
    pine(f"Spruce{i:02d}", x, z, height, (i * 0.71) % (2 * pi))
# Trail poles across the drift. How little of each one shows says how deep it is.
for i, (x, z, show, lean) in enumerate(((-6.2, -4.6, 0.9, 0.12), (-3.1, -6.1, 0.45, -0.18),
                                         (2.8, -10.6, 0.3, 0.22), (5.6, -12.2, 0.75, -0.1))):
    bottom = ground(x, z) - 0.2
    top = POWDER + show
    tube(f"Pole{i}", [(x, bottom, z, 0.045), (x + lean, top, z + lean * 0.4, 0.04)], POLE, 6, solid=False)
# Someone's skis, stood upright in the powder near the shore.
for i, (x, z, yaw, pitch) in enumerate(((5.3, -5.1, 0.4, 1.32), (5.6, -5.2, 0.5, 1.22))):
    board(f"Ski{i}", (x, POWDER + 0.45, z), 1.7, 0.09, 0.025, yaw, pitch, SKI)
build_scene()
source_path = OUTPUT / f"art/route/{NAME}.blend"
source_path.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(source_path))
export_path = OUTPUT / f"assets/route/{NAME}.glb"
export_path.parent.mkdir(parents=True, exist_ok=True)
export_glb(export_path)
