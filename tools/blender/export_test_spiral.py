"""Export the playable jungle terrain, its dressing and the editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/export_test_spiral.py
"""
import sys
from math import cos, exp, hypot, pi, sin
from pathlib import Path
from random import Random

import bpy
import bmesh


ROOT = Path(__file__).resolve().parents[2]
BLEND_PATH, GLB_PATH, DRESSING_PATH, SCENE_PATH = (
    map(Path, sys.argv[sys.argv.index("--") + 1:]) if "--" in sys.argv
    else (ROOT / "art/route/test_spiral.blend", ROOT / "assets/route/test_spiral.glb",
          ROOT / "src/route/jungle_dressing.tscn", ROOT / "src/route/test_range.tscn")
)
HALF_WIDTH, HALF_DEPTH = 64, 86
WATER_LEVEL = 0.35
SPAWN = (-31.4, 66.0)
VEHICLE = (-30.7, 62.3)
FINISH = (-11.0, -67.0)

# Overlapping hollows in the limestone Massif. The last two connect to the
# main gorge at different heights and leave a spur between their mouths.
OPENINGS = (
    (-29, 63, 21, 25, 0.13), (-24, 39, 21, 23, 0.43),
    (-3, 23, 32, 26, 0.26), (19, 0, 28, 22, -0.41),
    (18, -27, 28, 28, 0.20), (-8, -54, 28, 24, 0.55),
    (-12, -72, 21, 18, 0.10),
    (-26, 0, 15, 20, -0.37), (-23, -23, 14, 19, 0.03),
    (-12, -43, 14, 19, 0.36), (38, -25, 17, 16, -0.28),
)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def smooth(low, high, value):
    t = max(0.0, min(1.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def fold(x, z, cx, cz, rx, rz, skew=0.0):
    return exp(-((x - cx + (z - cz) * skew) / rx) ** 2 - ((z - cz) / rz) ** 2)


def hollow_distance(x, z):
    return min(hypot((x - cx + (z - cz) * skew) / rx, (z - cz) / rz)
               for cx, cz, rx, rz, skew in OPENINGS)


def ground(x, z):
    # The coherent low surface rises gently through overlapping hollows. Rock
    # shoulders climb in two beds, broken by different-frequency erosion.
    distance = hollow_distance(x, z)
    strata = distance + 0.054 * sin(x * 0.58 + z * 0.32) + 0.041 * cos(z * 0.74 - x * 0.23)
    bed = 4.0 * smooth(0.72, 0.98, strata) + 8.2 * smooth(0.99, 1.22, strata)
    bed += (5.3 + 2.5 * cos(z * 0.10 + x * 0.09)) * smooth(1.04, 1.46, distance)
    low = 3.0 + (63 - z) * 0.045
    low += 1.25 * sin(x * 0.095 + z * 0.13) + 0.90 * cos(z * 0.18 - x * 0.12)
    low += 0.26 * sin(x * 0.49 + z * 0.56) * cos(z * 0.27 - x * 0.30)
    low += 1.7 * fold(x, z, -24, -22, 10, 17, -0.15)
    low += 1.6 * fold(x, z, 26, -33, 13, 11, -0.36)
    spine = fold(x, z, 15, -14.5, 6.2, 11.5, -0.30)
    spine += 0.35 * fold(x, z, 12, -21.0, 4.7, 6.3, 0.10)
    low += 6.5 * smooth(0.22, 1.03, spine)
    wet = fold(x, z, -14, 24, 12.9, 10.4, -0.48) + 0.38 * fold(x, z, -23, 29, 8.3, 6.5, 0.2)
    elevation = low + bed
    elevation += (min(elevation, -0.50 + 0.19 * sin(x * 0.62 + z * 0.34)) - elevation) * smooth(0.24, 0.94, wet)
    return elevation


def material(name, color):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    value.diffuse_color = (*color, 1)
    surface = value.node_tree.nodes.get("Principled BSDF")
    surface.inputs["Base Color"].default_value = (*color, 1)
    surface.inputs["Roughness"].default_value = 0.89
    return value


ROCK = [material("Limestone " + str(i), color) for i, color in enumerate((
    (0.26, 0.30, 0.29), (0.34, 0.36, 0.32), (0.21, 0.25, 0.25), (0.39, 0.40, 0.34), (0.22, 0.31, 0.16)))]
WOOD = [material("Weathered roots", (0.18, 0.088, 0.039)), material("Root grain", (0.28, 0.15, 0.072))]


def mesh(name, points, faces, materials, solid=True):
    data = bpy.data.meshes.new(name)
    data.from_pydata([(x, -z, y) for x, y, z in points], [], faces)
    data.update()
    obj = bpy.data.objects.new(name + ("-col" if solid else ""), data)
    bpy.context.collection.objects.link(obj)
    for surface in materials:
        data.materials.append(surface)
    return data


def orient_shell(data):
    shell = bmesh.new()
    shell.from_mesh(data)
    bmesh.ops.recalc_face_normals(shell, faces=shell.faces)
    shell.to_mesh(data)
    shell.free()


def water_polygon(triangle):
    result = []
    for first, second in zip(triangle, triangle[1:] + triangle[:1]):
        below = first[1] < WATER_LEVEL
        if below:
            result.append((first[0], WATER_LEVEL, first[2]))
        if below != (second[1] < WATER_LEVEL):
            along = (WATER_LEVEL - first[1]) / (second[1] - first[1])
            result.append((first[0] + along * (second[0] - first[0]), WATER_LEVEL,
                           first[2] + along * (second[2] - first[2])))
    return result


def terrain():
    width, depth = 2 * HALF_WIDTH + 1, 2 * HALF_DEPTH + 1
    points = [(x, ground(x, z), z) for z in ((j - depth // 2) for j in range(depth))
              for x in ((i - width // 2) for i in range(width))]
    faces, water_points, water_faces = [], [], []
    for row in range(depth - 1):
        for col in range(width - 1):
            a = row * width + col
            for face in ((a, a + width, a + width + 1), (a, a + width + 1, a + 1)):
                faces.append(face)
                shore = water_polygon([points[i] for i in face])
                if len(shore) >= 3:
                    start = len(water_points)
                    water_points.extend(shore)
                    water_faces.append(tuple(range(start, len(water_points))))
    soil = material("Forest mineral soil", (0.23, 0.22, 0.095))
    tint = soil.node_tree.nodes.new("ShaderNodeVertexColor")
    tint.layer_name = "Soil"
    soil.node_tree.links.new(tint.outputs["Color"], soil.node_tree.nodes.get("Principled BSDF").inputs["Base Color"])
    data = mesh("Ground", points, faces, [soil])
    colors = data.color_attributes.new(name="Soil", type="FLOAT_COLOR", domain="POINT")
    data.color_attributes.active_color = colors
    uv = data.uv_layers.new(name="Ground")
    for index, (x, y, z) in enumerate(points):
        cover = smooth(-0.6, 0.8, sin(x * 0.36 + z * 0.12) + 0.58 * cos(z * 0.39 - x * 0.21))
        damp = (1.0 - smooth(WATER_LEVEL - 0.10, WATER_LEVEL + 0.95, y)) * 0.83
        loam = (0.37, 0.26, 0.14)
        moss = (0.10, 0.176, 0.063)
        mud = (0.155, 0.111, 0.067)
        pigment = [((1.0 - cover) * a + cover * b) * (1.0 - damp) + c * damp
                   for a, b, c in zip(loam, moss, mud)]
        colors.data[index].color = (*pigment, damp)
    for loop in data.loops:
        x, _y, z = points[loop.vertex_index]
        uv.data[loop.index].uv = (x * 0.15, z * 0.15)
    for face in data.polygons:
        face.use_smooth = True
    mesh("Water", water_points, water_faces, [material("Shallow pool", (0.12, 0.33, 0.25))], solid=False)


def outcrop(name, x, z, rx, rz, height, phase, buried=0.65):
    # Inclined, chipped strata with buttresses. The low rings intersect the ground.
    points, faces = [], []
    count = 8
    y = ground(x, z) - buried
    rings = ((0.0, 0.93), (0.24, 1.0), (0.71, 0.91), (0.91, 0.74), (1.0, 0.54))
    for ring, (lift, width) in enumerate(rings):
        for i in range(count):
            angle = i * 2 * pi / count + phase
            variation = 1.0 + 0.13 * sin(1.8 * i + 2.3 * phase) + 0.08 * cos(1.7 * i - ring)
            px = x + rx * (cos(angle) * width * variation + 0.22 * lift)
            pz = z + rz * (sin(angle) * width * variation - 0.12 * lift)
            py = y + height * (lift + 0.075 * cos(i * 1.83 + phase) * (0.5 + lift))
            points.append((px, py, pz))
            if ring:
                a, b = (ring - 1) * count + i, (ring - 1) * count + (i + 1) % count
                faces.extend(((a, b, a + count), (b, b + count, a + count)))
    faces.extend((tuple(range(count)), tuple(range(len(points) - count, len(points)))))
    data = mesh(name, points, faces, ROCK)
    orient_shell(data)
    for face in data.polygons:
        face.material_index = 4 if face.index == len(faces) - 1 else (face.index // 2 + int(phase * 5)) % 4


def build_plank():
    # Uneven end grain, a shallow bevel on the long edges, and flat bearing faces.
    colors = [(0.25, 0.124, 0.047), (0.39, 0.224, 0.104), (0.51, 0.32, 0.153),
              (0.35, 0.177, 0.066), (0.44, 0.257, 0.114), (0.29, 0.135, 0.051)]
    wood = [material(f"Weathered wood {i}", color) for i, color in enumerate(colors)]
    bevel = [(-.34,-.042),(-.315,-.065),(.315,-.065),(.34,-.042),
             (.34,.044),(.316,.065),(.13,.065),(-.015,.065),(-.14,.065),(-.316,.065),(-.34,.044)]
    verts, faces, tones = [], [], []
    for row, z in enumerate((-2.675, -1.80, -0.47, 0.58, 1.75, 2.675)):
        for i, (x, y) in enumerate(bevel):
            shift = sin(row * 1.16 + i * 1.87) * 0.021 if 5 < i < 9 else 0.0
            end = sin(i * 2.35) * 0.045 if row in (0, 5) else 0.0
            verts.append((x + shift, y, z + end))
            if row:
                start = (row - 1) * len(bevel)
                j = (i + 1) % len(bevel)
                faces.append((start+i, start+j, start+j+len(bevel), start+i+len(bevel)))
                tones.append((0,1,0,3,2,1,4,2,1,2,3)[i])
    faces.extend((tuple(range(len(bevel))), tuple(reversed(range(len(verts)-len(bevel),len(verts))))))
    data = mesh("JunglePlank", verts, faces, wood, solid=False)
    for face, tone in zip(data.polygons, tones + [5, 5]):
        face.material_index = tone
    orient_shell(data)


def roots():
    layouts = {
        "FigButtressA": [(-37.6,45.8,.22,.8),(-36.5,45.7,.27,.61),(-35.6,44.5,.17,.53),(-34.5,43.9,.12,.32),(-33.5,43.4,0,.10)],
        "FigButtressB": [(-37.6,45.8,.18,.66),(-37.4,44.2,.22,.59),(-38.4,43.0,.17,.42),(-39.4,42.4,.03,.13)],
        "PoolTimber": [(-19.8,36.7,.43,.62),(-18.3,35.1,.39,.57),(-17.5,33.8,.45,.49),(-16.6,32.3,.41,.35),(-15.0,31.2,.23,.15)],
        "PoolTimberLimb": [(-17.6,33.8,.42,.31),(-16.2,34.0,.37,.22),(-14.3,33.8,.23,.12),(-13.0,33.3,.13,.06)],
        "VaultFigRoot": [(-31.4,-22.0,.45,.55),(-30.7,-21.3,.33,.46),(-29.4,-21.1,.16,.30),(-28.4,-20.1,.09,.17),(-27.9,-18.9,0,.04)],
        "UpperWindfall": [(36.3,-35.1,.37,.68),(34.8,-34.9,.45,.64),(32.9,-34.0,.46,.47),(31.6,-32.5,.45,.32),(29.4,-32.0,.19,.15)],
        "CrownRoots": [(-22.8,-62.5,.22,.66),(-21.8,-61.7,.3,.59),(-20.4,-61.6,.18,.4),(-19.3,-61.1,.13,.18),(-18.2,-60.8,.02,.06)],
    }
    for name, layout in layouts.items():
        points, faces = [], []
        for i, (x, z, lift, radius) in enumerate(layout):
            start, end = layout[max(0, i - 1)], layout[min(i + 1, len(layout) - 1)]
            dx, dz = end[0] - start[0], end[1] - start[1]
            length = hypot(dx, dz)
            for j in range(7):
                angle = j * 2 * pi / 7
                width = radius * cos(angle)
                points.append((x - dz * width / length, ground(x, z) + lift + radius * 0.68 * sin(angle),
                               z + dx * width / length))
                if i:
                    a, b = (i - 1) * 7 + j, (i - 1) * 7 + (j + 1) % 7
                    faces.append((a, b, b + 7, a + 7))
        faces.extend((tuple(range(7)), tuple(range(len(points) - 7, len(points)))))
        data = mesh(name, points, faces, WOOD)
        orient_shell(data)
        for i, face in enumerate(data.polygons):
            face.material_index = int(i % 7 in (1, 4))


def vault(name, sections, thickness):
    # A closed shell with two open portals. The centre follows an uneven
    # floor, while the rock lip changes height and width along the passage.
    width = 11
    points, faces, tones = [], [], []
    for k, (x, z, span, rise) in enumerate(sections):
        floor = ground(x, z)
        for skin in (0, 1):
            for j in range(width):
                angle = j * pi / (width - 1)
                irregular = 0.20 * sin(j * 2.18 + k * 1.31)
                outer = float(skin)
                width_at = span + outer * (2.6 + 0.4 * cos(k))
                y = floor - 0.95 + sin(angle) ** 0.74 * (rise + irregular + outer * (thickness + sin(k)))
                side = x + cos(angle) * width_at
                z_at = z + outer * sin(j * 1.91 + k) * 0.43
                if j in (0, width - 1):
                    y = min(y, ground(side, z_at) - 0.56)
                points.append((side, y, z_at))
        if k:
            prior, current = (k - 1) * width * 2, k * width * 2
            for skin in (0, 1):
                a, b = prior + skin * width, current + skin * width
                for j in range(width - 1):
                    faces.append((a + j, a + j + 1, b + j + 1, b + j))
                    tones.append((0 if j % 3 else 2) if skin == 0 else (4 if 2 < j < 7 else (1 + j + k) % 4))
            for edge in (0, width - 1):
                faces.append((prior + edge, prior + width + edge, current + width + edge, current + edge))
                tones.append(2)
    for end in (0, (len(sections) - 1) * width * 2):
        for j in range(width - 1):
            faces.append((end + j, end + j + width, end + j + width + 1, end + j + 1))
            tones.append(2 if j % 3 == 0 else 1)
    data = mesh(name, points, faces, ROCK)
    orient_shell(data)
    for face, tone in zip(data.polygons, tones):
        face.material_index = tone


def write_scene():
    resources = """[gd_scene format=3]

[ext_resource type="PackedScene" path="res://assets/route/test_spiral.glb" id="Landscape"]
[ext_resource type="PackedScene" path="res://src/route/jungle_dressing.tscn" id="Dressing"]
[ext_resource type="Shader" path="res://src/route/route_ground.gdshader" id="GroundShader"]
[ext_resource type="Texture2D" path="res://assets/route/ground_brush_masks.png" id="BrushMasks"]
[ext_resource type="Shader" path="res://src/route/route_water.gdshader" id="WaterShader"]

[sub_resource type="ShaderMaterial" id="ForestFloor"]
shader = ExtResource("GroundShader")
shader_parameter/brush_masks = ExtResource("BrushMasks")
shader_parameter/track_strength = 0.0

[sub_resource type="ShaderMaterial" id="PoolWater"]
shader = ExtResource("WaterShader")
shader_parameter/water_color = Color(0.26, 0.55, 0.43, 1)
shader_parameter/current = 0.17
shader_parameter/foam_strength = 0.41

[sub_resource type="ProceduralSkyMaterial" id="Daylight"]
sky_top_color = Color(0.27, 0.53, 0.79, 1)
sky_horizon_color = Color(0.68, 0.79, 0.86, 1)
ground_bottom_color = Color(0.39, 0.52, 0.47, 1)
ground_horizon_color = Color(0.60, 0.75, 0.73, 1)

[sub_resource type="Sky" id="Sky"]
sky_material = SubResource("Daylight")

[sub_resource type="Environment" id="JungleEnvironment"]
background_mode = 2
sky = SubResource("Sky")
ambient_light_source = 2
ambient_light_color = Color(0.72, 0.82, 0.94, 1)
ambient_light_energy = 0.62
fog_enabled = true
fog_light_color = Color(0.59, 0.71, 0.61, 1)
fog_density = 0.006
fog_sky_affect = 0.0
ssao_enabled = true
ssao_radius = 1.35
ssao_intensity = 1.35

[sub_resource type="BoxShape3D" id="FinishVolume"]
size = Vector3(5.8, 4.2, 6.6)
"""
    layout = [
        '[node name="JunglePass" type="Node3D"]',
        '', '[node name="WorldEnvironment" type="WorldEnvironment" parent="."]',
        'environment = SubResource("JungleEnvironment")',
        '', '[node name="Sun" type="DirectionalLight3D" parent="."]',
        'rotation = Vector3(-0.81, -0.48, 0)',
        'light_color = Color(1, 0.96, 0.86, 1)', 'light_energy = 1.46',
        'shadow_enabled = true', 'directional_shadow_max_distance = 107.0',
        '', '[node name="Landscape" parent="." instance=ExtResource("Landscape")]',
    ]
    shaders = {"Ground": "ForestFloor", "Water": "PoolWater"}
    for index, name in enumerate(sorted(o.name.removesuffix("-col") for o in bpy.context.scene.objects)):
        if name in shaders:
            layout.extend(('', f'[node name="{name}" parent="Landscape" index="{index}"]',
                           f'material_override = SubResource("{shaders[name]}")'))

    def node(name, parent="."):
        layout.extend(('', f'[node name="{name}" type="Node3D" parent="{parent}"]'))

    def marker(name, x, z, parent=".", y=None, fields=()):
        layout.extend(('', f'[node name="{name}" type="Marker3D" parent="{parent}"]',
                       f'position = Vector3({x:.3f}, {ground(x, z) if y is None else y:.3f}, {z:.3f})', *fields))

    def plant(name, model, x, z, scale, yaw, parent=".", collision="", y=None):
        fields = [f'rotation = Vector3(0, {yaw:.4f}, 0)', f'scale = Vector3({scale:.3f}, {scale:.3f}, {scale:.3f})',
                  f'metadata/model = "{model}"']
        if collision:
            fields.append(f'metadata/collision = "{collision}"')
        marker(name, x, z, parent, ground(x, z) - 0.11 if y is None else y, fields)

    marker("Start", *SPAWN, fields=("rotation = Vector3(0, -0.12, 0)",))
    marker("VehicleSpawn", *VEHICLE, fields=("rotation = Vector3(0, -0.24, 0)",
                                            'metadata/vehicle_item = "jeep"', "metadata/vehicle_level = 1"))
    marker("Rest", *SPAWN)
    marker("Equipment", -36.4, 68.0)
    marker("Recovery", 0, 0, y=-8.0)
    finish_x, finish_z = FINISH
    layout.extend(('', '[node name="Finish" type="Area3D" parent="."]',
                   f'position = Vector3({finish_x}, {ground(*FINISH):.3f}, {finish_z})',
                   "collision_layer = 0", "collision_mask = 0", "monitoring = false", "monitorable = false",
                   '', '[node name="Volume" type="CollisionShape3D" parent="Finish"]',
                   "position = Vector3(0, 1.18, 0)", 'shape = SubResource("FinishVolume")',
                   '', '[node name="Sign" type="Label3D" parent="Finish"]',
                   "position = Vector3(0, 1.75, 0)", "billboard = 1", 'text = "ФІНІШ"',
                   "font_size = 64", "pixel_size = 0.0048", "outline_size = 10",
                   "modulate = Color(1, 0.91, 0.69, 1)"))
    node("WetGround")
    marker("SaturatedSoil", -14.0, 24.5, "WetGround", 0.94,
           ("metadata/radii = Vector2(15.5, 12.4)", "metadata/footing = 0.70"))
    layout.extend(('', '[node name="Jungle" parent="." instance=ExtResource("Dressing")]'))
    scene_nodes = layout
    layout = ['[gd_scene format=3]', '', '[node name="JungleDressing" type="Node3D"]']
    rng = Random(5107)
    trees = ("CommonTree_4", "CommonTree_2", "PalmTree_1", "PalmTree_3", "Willow_2")
    undergrowth = ("Fern", "Plant_4", "Bush_1", "JungleGrass")
    placed_trees = [(-37.6, 45.8), (-31.4, -22.0), (-22.8, -62.5)]
    for i, (x, z) in enumerate(placed_trees):
        plant(f"RootTree{i}", "CommonTree_4", x, z, 1.65, i * 1.8, collision="trunk")
    for i, (gx, gz) in enumerate((x, z) for x in range(-61, 64, 5) for z in range(-83, 86, 5)):
        x, z = gx + rng.uniform(-1.25, 1.25), gz + rng.uniform(-1.25, 1.25)
        y = ground(x, z)
        distance = hollow_distance(x, z)
        deposit = 1.0 - smooth(0.22, 0.74, distance)
        rock_face = smooth(0.80, 0.96, distance) * (1.0 - smooth(1.19, 1.47, distance))
        grade = hypot(ground(x + 0.45, z) - ground(x - 0.45, z),
                      ground(x, z + 0.45) - ground(x, z - 0.45)) / 0.9
        if y < WATER_LEVEL:
            if rng.random() < 0.52:
                plant(f"Pad{i}", "Lilypad", x, z, rng.uniform(0.65, 1.35), rng.uniform(-pi, pi), y=WATER_LEVEL + 0.022)
            continue
        clear_of_markers = all(hypot(x - px, z - pz) > clearance
                               for (px, pz), clearance in ((SPAWN, 6.0), (VEHICLE, 4.5), (FINISH, 4.5),
                                                           ((-25.8, -19.8), 8.0), ((28.0, -1.0), 8.1)))
        if clear_of_markers and rock_face < 0.59 and grade < 0.92 and y > WATER_LEVEL + 0.30 and rng.random() < 0.84 - deposit * 0.77:
            if all(hypot(x - tx, z - tz) > 3.1 for tx, tz in placed_trees):
                plant(f"Canopy{i}", rng.choice(trees), x, z, rng.uniform(0.95, 1.43), rng.uniform(-pi, pi),
                      collision="trunk")
                placed_trees.append((x, z))
        if clear_of_markers and grade < 1.15 and rng.random() > rock_face * 0.72 + deposit * 0.35:
            plant(f"Understory{i}", rng.choice(undergrowth), x + 0.26, z - 0.18, rng.uniform(0.55, 1.02), rng.uniform(-pi, pi))
    for i, (x, z) in enumerate([(-15.4, 21.1), (-19.7, 26.4), (-14.7, 28.8), (-11.2, 22.8),
                                (-18.8, 24.7), (-10.1, 23.0), (-20.8, 29.1)]):
        if ground(x, z) < WATER_LEVEL:
            plant(f"ShorePad{i}", "Lilypad", x, z, 1.05, i, y=WATER_LEVEL + 0.02)

    DRESSING_PATH.write_text("\n".join(layout) + "\n", encoding="utf-8", newline="\n")
    layout = scene_nodes
    node("CourseModules")
    node("Talus", "CourseModules")
    for i, positions in enumerate((((-39.0, 39.8),(-9.4, 29.1),(-5.8, -38.1)),
                                   ((-38.2, 39.3),(-8.8, 28.5),(-4.4, -39.6)))):
        parent = f"CourseModules/Talus/Scatter{i}"
        node(f"Scatter{i}", "CourseModules/Talus")
        for j, (x, z) in enumerate(positions):
            plant(f"Stone{j}", "Rock_Moss_4", x, z, 0.65, (i + j) * 1.1, parent, "solid")

    node("Supplies")
    node("Debris", "Supplies")
    material_defs = []
    props = (("log", 0.56, 3.2, 15.5, 0.62, -26.6, 51.4, 1.09),
             ("branch", 0.18, 1.6, 2.0, 0.81, -24.7, -31.1, 0.54))
    for kind, diameter, length, mass, friction, *_pose in props:
        material_defs.extend(('', f'[sub_resource type="PhysicsMaterial" id="{kind}_surface"]', f"friction = {friction}",
                              '', f'[sub_resource type="CylinderShape3D" id="{kind}_shape"]',
                              f"height = {length}", f"radius = {diameter * 0.5}"))
    for i, (dx, dz) in enumerate(((0.0, 0.0), (-0.32, -0.43))):
        node(f"Scatter{i}", "Supplies/Debris")
        for kind, diameter, length, mass, _friction, x, z, yaw in props:
            x, z = x + dx, z + dz
            y = max(ground(x + f * sin(yaw) * length, z + f * cos(yaw) * length) for f in (-0.4, 0.0, 0.4))
            marker(kind.capitalize(), x, z, f"Supplies/Debris/Scatter{i}", y + diameter * 0.5 + 0.04,
                   (f'rotation = Vector3(0, {yaw}, 0)', f'metadata/kind = "{kind}"',
                    f'metadata/dimensions = Vector3({diameter}, {diameter}, {length})', f'metadata/mass = {mass}',
                    f'metadata/material = SubResource("{kind}_surface")', f'metadata/shape = SubResource("{kind}_shape")',
                    'metadata/shape_rotation = Vector3(1.570796, 0, 0)'))
    layout.extend(('', '[editable path="Landscape"]', ''))
    SCENE_PATH.write_text(resources + '\n'.join(material_defs) + '\n\n' + '\n'.join(layout),
                          encoding="utf-8", newline="\n")


terrain()
for index, formation in enumerate((
    (-42.6, 49.3, 3.5, 5.8, 6.3, .28, 2.15), (-12.2, 51.2, 4.1, 3.3, 5.7, .61, 2.28),
    (-38.7, 35.5, 4.1, 6.2, 6.3, .32, 2.15), (-18.7, 20.1, 1.8, 2.4, 2.0, .66, .62),
    (-8.4, 26.8, 2.1, 2.25, 3.3, .21, 1.22), (17.3, 34.2, 3.5, 5.1, 5.6, .97, 1.82),
    (22.2, 27.0, 4.2, 4.7, 7.0, .37, 2.83), (33.1, 14.7, 4.4, 5.2, 6.2, .81, 2.44),
    (-38.5, 3.0, 2.95, 4.65, 5.2, .69, 1.81), (-18.2, -4.2, 4.25, 4.95, 7.0, .22, 2.50),
    (-14.8, -12.4, 3.2, 3.4, 4.8, .54, 2.45), (-33.9, -15.1, 3.25, 5.9, 5.4, .74, 2.32),
    (-16.5, -21.6, 3.15, 4.2, 4.65, .70, 2.2), (-29.9, -26.5, 4.2, 4.3, 5.5, .61, 1.91),
    (27.6, -20.9, 2.84, 5.2, 5.0, .41, 1.76), (38.0, -29.0, 3.1, 4.2, 4.8, .87, 1.28),
    (47.7, -32.7, 4.1, 4.7, 7.6, .55, 2.45), (-25.1, -41.2, 3.2, 3.2, 4.4, .28, 1.63),
    (17.2, -47.8, 4.7, 4.8, 5.7, .77, 2.19), (-24.8, -61.6, 2.3, 4.1, 5.2, .83, 1.68),
    (5.7, -65.3, 3.25, 4.2, 5.8, .41, 2.04), (-0.8, -78.7, 2.0, 2.2, 3.3, .63, .96),
)):
    outcrop(f"Outcrop_{index:02}", *formation)
vault("CaveVault", [(-24.8, -12.0, 3.0, 3.6), (-25.2, -14.0, 3.3, 3.75), (-25.7, -17.4, 3.4, 3.3),
                    (-26.2, -20.5, 3.1, 3.5), (-26.9, -23.2, 2.9, 3.25), (-26.4, -25.8, 3.5, 3.7),
                    (-25.4, -27.9, 3.3, 3.5)], 3.0)
vault("CollapsedBrow", [(26.0, 2.9, 6.7, 5.4), (26.5, 1.2, 6.4, 5.7), (27.9, -1.0, 6.1, 5.4),
                        (28.6, -3.6, 6.2, 5.9), (29.9, -5.3, 6.8, 5.5)], 3.4)
roots()
write_scene()
build_plank()
plank = bpy.data.objects["JunglePlank"]
bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH.resolve()))
for obj in bpy.context.scene.objects:
    obj.select_set(obj != plank)
bpy.ops.export_scene.gltf(filepath=str(GLB_PATH.resolve()), export_format="GLB", export_yup=True, use_selection=True)
for obj in bpy.context.scene.objects:
    obj.select_set(obj == plank)
bpy.ops.export_scene.gltf(filepath=str(GLB_PATH.with_name("jungle_plank.glb").resolve()),
                          export_format="GLB", export_yup=True, use_selection=True)

