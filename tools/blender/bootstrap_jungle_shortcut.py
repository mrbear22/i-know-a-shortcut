"""Build the first walking level and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/bootstrap_jungle_shortcut.py -- NEW_DIRECTORY
"""
from math import cos, exp, hypot, pi, sin
from pathlib import Path
import sys
from random import Random

import bmesh
import bpy


sys.path.insert(0, str(Path(__file__).resolve().parent))
import route_camp  # noqa: E402
from bootstrap_output import new_output_directory  # noqa: E402
from export_asset import export_glb  # noqa: E402

OUTPUT = new_output_directory()

NAME = "jungle_shortcut"
WATER = 2.29
START = (0.1, 11.8)
FINISH = (0.4, -38.6)
# The second half: a dry gorge across the path and a rock step up to the finish.
GORGE = -23.6
GORGE_FLOOR = -1.0
STEP = -31.5
STEP_RISE = 1.8
# Camps: the start camp, then one beside each checkpoint, its fire toward the nearer wall.
CAMPS = [("StartCamp", 3.4, 13.4, 1.0)] + [
    (name, x + (1.9 if x > 0 else -1.9), z, 1.0 if x > 0 else -1.0)
    for name, x, z in (('NearBank', 2.15, -1.4), ('FarBank', -2.1, -12.83), ('GorgeCamp', 2.4, -28.2))]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def smooth(low, high, value):
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def ground(x, z):
    # The flat caps are working surfaces at each bank. Broken faces and root
    # shelves sit around them, rather than cutting a road into the valley.
    lift_edge = 4.6 + 0.27 * sin(x * 0.79) + 0.10 * cos(x * 2.2)
    edge_flare = smooth(3.1, 7.0, abs(x))
    lift_edge += edge_flare * (0.85 * sin(x * 0.42) + 0.45 * cos(x * 0.9))
    lip = 0.17 + 0.48 * edge_flare
    rise = 2.54 - 0.34 * exp(-((x + 2.15) / 1.05) ** 2)
    rise += 0.24 * edge_flare * sin(x * 0.62)
    tier = rise * (1.0 - smooth(lift_edge - lip, lift_edge + lip, z))
    near = -4.25 + 0.21 * sin(x * 0.75)
    far = -10.85 + 0.24 * cos(x * 0.52)
    wet = (1.0 - smooth(near - 0.81, near + 0.10, z)) * smooth(far - 0.10, far + 0.70, z)
    room = abs(x - 0.75 * sin(z * 0.23))
    marsh_clearing = (1.0 - smooth(-4.0, -0.1, z)) * smooth(-15.5, -11.4, z)
    clearing = 1.45 * smooth(6.0, 10.0, z) + 1.23 * (1.0 - smooth(-16.3, -13.1, z))
    clearing += marsh_clearing * (0.65 + 1.05 * smooth(0.0, 6.0, x))
    # Offset the banks independently. Their widest points are on opposite sides
    # of the hollow, leaving the trees and outcrops to frame the view.
    if x < 0.75 * sin(z * 0.23):
        flank = 1.75 + 1.55 * exp(-((z - 2.6) / 6.2) ** 2)
    else:
        flank = 1.90 + 1.38 * exp(-((z + 9.4) / 6.5) ** 2)
    bank = smooth(4.05 + clearing + flank, 6.82 + clearing + flank, room)
    shoulder = smooth(5.25 + clearing + flank, 8.1 + clearing + flank, room)
    rough = 0.065 * sin(x * 1.01 + z * 0.84) + 0.071 * cos(x * 0.51 - z * 0.83)
    ridge = (3.68 + 0.53 * sin(z * 0.31 + x * 0.24)) * bank
    ridge += shoulder * (1.24 + 1.43 * sin(x * 0.36 + z * 0.26) + 0.74 * cos(z * 0.79))
    ridge *= 1.0 - 0.44 * smooth(6.0, 9.8, z) * smooth(2.0, 7.0, x)
    land = tier + ridge + rough
    bottom = 0.32 + 0.08 * sin(x + z * 0.63) + ridge
    back = smooth(14.3, 17.9, z) * (2.7 + 0.40 * sin(x))
    rim = (1.0 - smooth(-44.0, -40.8, z)) * (3.9 + sin(x * 0.61))
    return land * (1.0 - wet) + bottom * wet + back + rim + gorge(x, z, room) + STEP_RISE * smooth(STEP + 0.25, STEP - 0.25, z)


def gorge(x, z, room):
    # A steep dry cut across the whole path. Its walls fade only into the high banks,
    # so the plank is the way across; the west end of the near side ramps back up for
    # anyone who falls in.
    across = abs(z - GORGE) - 0.35 * sin(x * 0.9)
    cut = (1.0 - smooth(1.45, 1.95, across)) * (1.0 - smooth(8.2, 10.0, room))
    depth = 2.54 - GORGE_FLOOR + 0.25 * sin(x * 1.3)
    ramp = smooth(-2.5, -6.8, x) * smooth(GORGE - 0.2, GORGE + 0.9, z)
    return -depth * cut * (1.0 - ramp)


def material(name, rgb):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    shader = value.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = 0.9
    return value


ROCK = [material("Layered limestone " + str(i), rgb) for i, rgb in enumerate((
    (0.166, 0.198, 0.19), (0.225, 0.258, 0.236), (0.127, 0.153, 0.143),
    (0.308, 0.319, 0.267), (0.119, 0.231, 0.082)))]
BARK = [material("Bark", (0.18, 0.084, 0.038)), material("Root grain", (0.28, 0.145, 0.052))]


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


def clip_water(triangle):
    outline = []
    for a, b in zip(triangle, triangle[1:] + triangle[:1]):
        if a[1] < WATER:
            outline.append((a[0], WATER, a[2]))
        if (a[1] < WATER) != (b[1] < WATER):
            t = (WATER - a[1]) / (b[1] - a[1])
            outline.append((a[0] + t * (b[0] - a[0]), WATER, a[2] + t * (b[2] - a[2])))
    return outline


def terrain():
    xs = [i * 0.5 for i in range(-44, 45)]
    zs = [i * 0.25 for i in range(-204, 93)]
    points = [(x, ground(x, z), z) for z in zs for x in xs]
    faces, water, water_faces = [], [], []
    width = len(xs)
    for row in range(len(zs) - 1):
        for col in range(width - 1):
            a = row * width + col
            for face in ((a, a + width, a + width + 1), (a, a + width + 1, a + 1)):
                faces.append(face)
                if -11.3 < zs[row] < -3.7:
                    outline = clip_water([points[n] for n in face])
                    if len(outline) >= 3:
                        index = len(water)
                        water.extend(outline)
                        water_faces.append(tuple(range(index, len(water))))
    soil = material("Damp forest loam", (0.21, 0.19, 0.09))
    tint = soil.node_tree.nodes.new("ShaderNodeVertexColor")
    tint.layer_name = "Soil"
    soil.node_tree.links.new(tint.outputs["Color"], soil.node_tree.nodes.get("Principled BSDF").inputs["Base Color"])
    floor = mesh("Ground", points, faces, [soil])
    colors = floor.color_attributes.new(name="Soil", type="FLOAT_COLOR", domain="POINT")
    floor.color_attributes.active_color = colors
    uv = floor.uv_layers.new(name="Ground")
    for i, (x, y, z) in enumerate(points):
        cover = smooth(-0.6, 0.83, sin(x * 0.58 + z * 0.15) + 0.40 * cos(z * 0.71 - x * 0.34))
        wet = (1.0 - smooth(WATER - 0.06, WATER + 0.65, y)) * 0.87 if -11.6 < z < -3.4 else 0.0
        dry, moss, mud = (0.30, 0.20, 0.107), (0.108, 0.214, 0.059), (0.125, 0.092, 0.046)
        rgb = [((1.0 - cover) * a + cover * b) * (1.0 - wet) + c * wet for a, b, c in zip(dry, moss, mud)]
        colors.data[i].color = (*rgb, wet)
    for loop in floor.loops:
        x, _y, z = points[loop.vertex_index]
        uv.data[loop.index].uv = (x * 0.15, z * 0.15)
    for face in floor.polygons:
        face.use_smooth = True
    mesh("Water", water, water_faces, [material("Peat water", (0.17, 0.28, 0.125))], solid=False)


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


def root(name, path):
    points, faces = [], []
    n = 7
    for i, (x, z, y, width) in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = hypot(dx, dz)
        for j in range(n):
            angle = j * 2 * pi / n
            points.append((x - dz * width * cos(angle) / length, y + 0.74 * width * sin(angle),
                           z + dx * width * cos(angle) / length))
            if i:
                a = (i - 1) * n + j
                b = (i - 1) * n + (j + 1) % n
                faces.append((a, b, b + n, a + n))
    faces.extend((tuple(range(n)), tuple(range(len(points) - n, len(points)))))
    data = mesh(name, points, faces, BARK)
    orient(data)
    for face in data.polygons:
        face.material_index = int(face.index % 7 in (1, 4))


def build_scene():
    resources = f"""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://assets/route/{NAME}.glb" id="Landscape"]
[ext_resource type="Shader" path="res://src/route/route_ground.gdshader" id="Ground"]
[ext_resource type="Texture2D" path="res://assets/route/ground_brush_masks.png" id="Masks"]
[ext_resource type="Shader" path="res://src/route/route_water.gdshader" id="Water"]

[sub_resource type="ShaderMaterial" id="ForestFloor"]
shader = ExtResource("Ground")
shader_parameter/brush_masks = ExtResource("Masks")
shader_parameter/track_strength = 0.0

[sub_resource type="ShaderMaterial" id="Marsh"]
shader = ExtResource("Water")
shader_parameter/water_color = Color(0.28, 0.43, 0.21, 1)
shader_parameter/current = 0.12
shader_parameter/foam_strength = 0.28

[sub_resource type="ProceduralSkyMaterial" id="Daylight"]
sky_top_color = Color(0.27, 0.56, 0.75, 1)
sky_horizon_color = Color(0.68, 0.81, 0.78, 1)
ground_horizon_color = Color(0.52, 0.67, 0.53, 1)

[sub_resource type="Sky" id="Sky"]
sky_material = SubResource("Daylight")

[sub_resource type="Environment" id="Forest"]
background_mode = 2
sky = SubResource("Sky")
ambient_light_source = 2
ambient_light_color = Color(0.73, 0.86, 0.85, 1)
ambient_light_energy = 0.69
fog_enabled = true
fog_light_color = Color(0.50, 0.66, 0.56, 1)
fog_density = 0.0065
fog_sky_affect = 0.0
ssao_enabled = true
ssao_radius = 1.2
ssao_intensity = 1.35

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
        '[node name="JungleShortcut" type="Node3D"]',
        '', '[node name="Environment" type="WorldEnvironment" parent="."]', 'environment = SubResource("Forest")',
        '', '[node name="Sun" type="DirectionalLight3D" parent="."]', 'rotation_degrees = Vector3(-52, -52, 0)',
        'light_color = Color(1, 0.95, 0.79, 1)', 'light_energy = 1.43', 'shadow_enabled = true',
        'directional_shadow_max_distance = 57.0',
        '', '[node name="Landscape" parent="." instance=ExtResource("Landscape")]',
    ]
    materials = {"Ground": "ForestFloor", "Water": "Marsh"}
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
    marker("Rest", 2.15, -1.4)
    x, z = FINISH
    add("Finish", "Area3D", fields=(f"position = Vector3({x}, {ground(x,z):.3f}, {z})",
        "collision_layer = 0", "collision_mask = 0", "monitoring = false", "monitorable = false"))
    add("Volume", "CollisionShape3D", "Finish", ("position = Vector3(0, 1.2, 0)", 'shape = SubResource("FinishVolume")'))
    add("WetGround")
    marker("Marsh", 0.0, -7.54, "WetGround", WATER, ("metadata/half_extents = Vector2(12.6, 3.43)",
           "metadata/footing = 0.10", "metadata/wading_depth = 0.21", "metadata/viscous_depth = 0.98",
           "metadata/breath_seconds = 2.8", "metadata/mud_depth = 0.44"))
    add("Checkpoints")
    for name, x, z in (("NearBank", 2.15, -1.4), ("FarBank", -2.10, -12.83), ("GorgeCamp", 2.4, -28.2)):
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

    add("Jungle")
    route_camp.dressing(plant, CAMPS, FINISH, ground)
    trees = ("CommonTree_4", "CommonTree_2", "PalmTree_1", "PalmTree_3", "Willow_2")
    shrubs = ("Fern", "Plant_4", "Plant_2", "Bush_1", "JungleGrass")
    for name, model, x, z, size, yaw in (
        ("OldFig", "CommonTree_4", -5.9, 7.3, 1.48, 0.39),
        ("MarshFig", "CommonTree_4", 7.7, -3.9, 1.48, 0.65),
        ("RimTree", "CommonTree_4", -7.2, -12.2, 1.48, -0.55),
        ("UpperPalm", "PalmTree_3", 5.55, -12.05, 1.15, 1.21),
        ("LiftPalm", "PalmTree_1", 5.05, 3.9, 0.97, -0.93),
        ("BankWillow", "Willow_2", -6.65, -2.95, 1.15, -0.66),
    ):
        plant(name, model, x, z, size, yaw, collision="trunk")
    for i, (gx, gz) in enumerate((x, z) for x in range(-20, 22, 3) for z in range(-50, 20, 3)):
        rng = Random(6113 + i * 3659)
        x, z = gx + rng.uniform(-0.9, 0.9), gz + rng.uniform(-0.9, 0.9)
        if abs(x) >= (10.25 if -11.0 < z < -3.8 else 8.6 if z < -19.0 else 7.45) or z < -42.6 or z > 16.8:
            plant(f"Canopy{i}", rng.choice(trees), x, z, round(rng.uniform(0.86, 1.48), 3),
                  rng.uniform(-pi, pi), collision="trunk")
        if abs(x) >= 5.0 and ground(x, z) >= (WATER - 0.18 if -11.2 < z < -3.65 else -100.0) and rng.random() < 0.93:
            plant(f"Understory{i}", rng.choice(shrubs), x - 0.35, z + 0.35, round(rng.uniform(0.66, 1.21), 3), rng.uniform(-pi, pi))
    for i, (x, z) in enumerate(((-3.6,-6.1), (3.5,-6.7), (3.9,-8.9), (-3.7,-9.55), (3.28,-10.15), (-3.0,-7.85))):
        plant(f"WaterLeaves{i}", "Lilypad", x, z, 0.92, i * 0.64, y=WATER + 0.021)
    for i, (x, z) in enumerate(((-4.0,8.5), (4.6,6.9), (-4.0,3.6), (3.65,0.1), (-3.7,-3.4), (3.7,-11.85), (-3.65,-14.9),
                                (5.3,-19.6), (-5.6,-27.2), (5.9,-30.4), (-5.4,-35.6), (5.6,-40.1))):
        plant(f"EdgeFern{i}", "Fern", x, z, 1.09, i * 0.8)
    # Low groups end at different depths. Each group leaves open ground beside it
    # and leads the eye toward the next bank without making a continuous wall.
    for i, (x, z, yaw) in enumerate(((-5.5, 6.8, 0.8), (5.9, 3.45, -0.7), (-5.9, -3.05, 0.6),
                                      (7.6, -4.1, 1.2), (-7.2, -12.75, -0.4), (5.1, -15.3, 1.1),
                                      (-7.3, -19.2, 0.3), (7.4, -26.9, -0.9), (-7.5, -34.2, 1.4), (7.2, -39.4, 0.2))):
        plant(f"MossCluster{i}", "Rock_Moss_4", x, z, 0.72, yaw, collision="solid")
        plant(f"ClusterFern{i}", "Fern", x + 0.52 * cos(yaw), z + 0.64, 1.15, yaw + 0.7)
        plant(f"ClusterLeaves{i}", "Plant_4", x - 0.71 * cos(yaw), z - 0.33, 0.83, yaw - 0.5)

    add("CourseModules")
    add("Scree", parent="CourseModules")
    for i, coords in enumerate((((-4.2, 7.6), (4.0, -1.1)), ((4.15, 8.4), (-4.1, -1.8)))):
        add(f"Layout{i}", parent="CourseModules/Scree")
        for j, (x, z) in enumerate(coords):
            plant(f"Rock{j}", "Rock_Moss_4", x, z, 0.57, i + j, f"CourseModules/Scree/Layout{i}", "solid")

    add("Supplies")
    add("Slope", parent="Supplies")
    add("Bank", parent="Supplies")
    add("Gorge", parent="Supplies")
    add("Terrace", parent="Supplies")
    props = {
        "Slope": (("RockA", "stone", -0.45, 7.21, 0.12), ("RockB", "stone", 1.55, 7.6, 0.38),
                  ("RockC", "stone", -1.85, 9.88, -0.16), ("RockD", "stone", 2.9, 6.27, 0.18),
                  ("RockE", "stone", -3.55, 8.42, 0.47), ("Timber", "log", 2.5, 9.2, 1.31)),
        "Bank": (("BoardA", "plank", -3.15, 0.15, 0.047), ("BoardB", "plank", -1.90, 0.05, -0.045),
                 ("Timber", "log", 3.18, 0.10, -0.14), ("Rock", "stone", 2.25, 2.25, 0.31)),
        # Long enough to bridge the gorge when carried to its edge and laid across.
        "Gorge": (("BoardA", "plank", 3.05, -16.9, 0.035), ("BoardB", "plank", -3.35, -17.3, -0.04),
                  ("Timber", "log", 4.7, -20.3, 1.42)),
        # Stones and a log to stack against the rock step, or a friend to boost you.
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
for i, formation in enumerate((
    (-9.5, 8.7, 2.2, 1.8, 3.0, 0.43, 1.32), (10.0, 5.4, 2.8, 2.42, 4.0, 0.56, 2.07),
    (-8.9, 3.5, 2.6, 1.65, 3.85, 0.33, 1.70), (7.85, 0.15, 2.15, 1.85, 3.3, 0.78, 1.56),
    (-9.4, -2.8, 2.6, 2.2, 3.8, 0.91, 1.36), (12.4, -7.65, 3.7, 3.0, 4.5, 0.49, 1.38),
    (-10.85, -7.9, 2.7, 2.32, 3.6, 0.24, 1.75), (-9.2, -10.7, 2.35, 1.85, 4.3, 0.61, 1.85),
    (9.0, -12.1, 2.66, 1.88, 4.45, 0.76, 2.10), (-9.25, -15.3, 2.8, 2.0, 4.4, 0.68, 1.72),
    (7.8, -46.2, 4.5, 3.9, 7.9, 0.29, 2.32), (-11.5, -47.6, 7.4, 4.15, 8.7, 0.54, 2.64),
    (16.1, -45.0, 5.8, 4.1, 10.9, 0.68, 3.7), (-18.0, -17.1, 4.55, 5.3, 9.3, 0.36, 2.67),
    # Walls of the gorge, the camp and the finish clearing.
    (-10.6, -20.4, 2.5, 2.0, 4.0, 0.52, 1.7), (10.9, -23.9, 2.7, 2.1, 4.3, 0.13, 1.8),
    (-11.0, -26.7, 2.4, 2.2, 3.9, 0.87, 1.6), (10.7, -29.6, 2.8, 2.2, 4.2, 0.71, 1.8),
    (-10.5, -33.6, 3.0, 2.4, 4.6, 0.41, 1.9), (11.0, -36.9, 2.6, 2.0, 4.4, 0.83, 1.6),
    (-10.9, -40.2, 2.9, 2.3, 4.5, 0.27, 1.8),
    # Boulders lying on the gorge floor.
    (1.9, GORGE - 0.2, 0.85, 0.7, 0.8, 0.35, 0.25), (-2.6, GORGE + 0.4, 0.7, 0.6, 0.65, 1.1, 0.2),
    (5.2, GORGE - 0.5, 0.75, 0.55, 0.7, 0.6, 0.2),
)):
    crag(f"Limestone{i:02d}", *formation)

for name, path in (
    ("FigRootA", [(-5.9,7.3,.39),(-5.42,7.6,.31),(-4.62,8.05,.18),(-4.13,8.18,.06)]),
    ("FigRootB", [(-5.9,7.3,.47),(-5.31,6.8,.30),(-4.78,6.38,.16),(-4.34,5.98,.05)]),
    ("MarshRoot", [(7.7,-3.9,.54),(7.1,-4.16,.40),(6.58,-4.48,.25),(5.95,-4.7,.10)]),
    ("RimRoot", [(-7.2,-12.2,.49),(-6.74,-12.71,.40),(-6.02,-13.14,.23),(-5.18,-13.27,.06)]),
):
    root(name, [(x, z, ground(x, z) + width * 0.23, width) for x, z, width in path])
build_scene()
source_path = OUTPUT / f"art/route/{NAME}.blend"
source_path.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(source_path))
export_path = OUTPUT / f"assets/route/{NAME}.glb"
export_path.parent.mkdir(parents=True, exist_ok=True)
export_glb(export_path)
