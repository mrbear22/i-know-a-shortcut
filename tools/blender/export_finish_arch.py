"""Build the finish arch prop and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/export_finish_arch.py

Two timber posts with a crossbeam, a chequered banner hanging from the beam, strings
of coloured pennants and a lantern on each post. The origin is on the ground at the
middle of the gateway; walkers pass through along -Z. The posts reach a metre below
the origin so they stay planted on uneven ground.
"""
from math import cos, pi, sin
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
NAME = "finish_arch"
SPAN = 3.3
BEAM = 3.75
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def material(name, rgb, roughness=0.85, glow=0.0, two_sided=False):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    value.use_backface_culling = not two_sided
    shader = next(n for n in value.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = roughness
    if glow:
        shader.inputs["Emission Color"].default_value = (*rgb, 1)
        shader.inputs["Emission Strength"].default_value = glow
    return value


TIMBER = [material("Timber", (0.36, 0.22, 0.12)), material("Timber grain", (0.27, 0.16, 0.08))]
ROPE = material("Rope", (0.62, 0.52, 0.34))
CHEQUER = [material("Banner white", (0.93, 0.92, 0.86), two_sided=True),
           material("Banner black", (0.05, 0.05, 0.06), two_sided=True)]
PENNANTS = [material(name, rgb, two_sided=True) for name, rgb in (
    ("Pennant red", (0.78, 0.1, 0.07)), ("Pennant yellow", (0.95, 0.72, 0.08)),
    ("Pennant blue", (0.08, 0.3, 0.72)), ("Pennant green", (0.12, 0.52, 0.2)),
    ("Pennant orange", (0.92, 0.38, 0.06)))]
LANTERN = [material("Lantern frame", (0.08, 0.07, 0.06), 0.5), material("Lantern glow", (1.0, 0.55, 0.18), 0.4, glow=0.9)]


def mesh(name, points, faces, surfaces):
    data = bpy.data.meshes.new(name)
    data.from_pydata([(x, -z, y) for x, y, z in points], [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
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


def tube(name, path, surfaces, sides=8):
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
    return data


def box(name, center, size, surfaces, index=0):
    cx, cy, cz = center
    sx, sy, sz = (s * 0.5 for s in size)
    points = [(cx + x * sx, cy + y * sy, cz + z * sz) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    data = mesh(name, points, faces, surfaces)
    orient(data)
    for face in data.polygons:
        face.material_index = index
    return data


def sag(a, b, drop, t):
    # A point on a hanging string between a and b that dips by `drop` in the middle.
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t - drop * 4.0 * t * (1.0 - t), a[2] + (b[2] - a[2]) * t)


def bunting(name, a, b, drop, count, offset):
    steps = 16
    tube(f"{name}String", [(*sag(a, b, drop, k / steps), 0.012) for k in range(steps + 1)], [ROPE], 5)
    points, faces, colours = [], [], []
    for k in range(count):
        t0 = (k + 0.15) / count
        t1 = (k + 0.85) / count
        left, right = sag(a, b, drop, t0), sag(a, b, drop, t1)
        middle = sag(a, b, drop, (t0 + t1) * 0.5)
        tip = (middle[0], middle[1] - 0.34, middle[2] + 0.03 * sin(k * 1.7))
        index = len(points)
        points.extend((left, right, tip))
        faces.append((index, index + 1, index + 2))
        colours.append((k + offset) % len(PENNANTS))
    data = mesh(f"{name}Pennants", points, faces, PENNANTS)
    for face, colour in zip(data.polygons, colours):
        face.material_index = colour


def banner(name, width, height, top):
    # A chequered banner, gently bowed as if wind pushes it toward the finish.
    columns, rows = 10, 3
    points, faces, colours = [], [], []
    for row in range(rows + 1):
        for column in range(columns + 1):
            u = column / columns
            v = row / rows
            points.append((-width * 0.5 + width * u, top - height * v, -0.08 * sin(u * pi) * (0.4 + v)))
    for row in range(rows):
        for column in range(columns):
            a = row * (columns + 1) + column
            faces.append((a, a + 1, a + columns + 2, a + columns + 1))
            colours.append((row + column) % 2)
    data = mesh(name, points, faces, CHEQUER)
    for face, colour in zip(data.polygons, colours):
        face.material_index = colour
    for x in (-width * 0.5 + 0.06, width * 0.5 - 0.06):
        tube(f"{name}Tie{'L' if x < 0 else 'R'}", [(x, BEAM - 0.1, 0.0, 0.015), (x, top, 0.0, 0.015)], [ROPE], 5)


for side in (-1.0, 1.0):
    x = side * SPAN
    tag = "L" if side < 0 else "R"
    # Posts lean in very slightly and carry a cap and a small flag on top.
    tube(f"Post{tag}", [(x, -1.0, 0.0, 0.17), (x, 1.8, 0.0, 0.16), (x - side * 0.04, BEAM + 0.45, 0.0, 0.14)], TIMBER)
    tube(f"Cap{tag}", [(x - side * 0.04, BEAM + 0.45, 0.0, 0.17), (x - side * 0.04, BEAM + 0.62, 0.0, 0.02)], TIMBER, 8)
    tube(f"Flagpole{tag}", [(x - side * 0.04, BEAM + 0.6, 0.0, 0.025), (x - side * 0.04, BEAM + 1.45, 0.0, 0.02)], [ROPE], 5)
    top = BEAM + 1.42
    flag = mesh(f"Flag{tag}", [(x - side * 0.04, top, 0.0), (x - side * 0.04, top - 0.36, 0.0), (x - side * 0.04 - side * 0.62, top - 0.16, 0.06)],
                [(0, 1, 2)], [PENNANTS[0 if side < 0 else 1]])
    # Braces between post and beam.
    tube(f"Brace{tag}", [(x - side * 0.02, BEAM - 0.85, 0.0, 0.07), (x - side * 0.85, BEAM - 0.02, 0.0, 0.07)], TIMBER, 6)
    # A lantern hung from a bracket on the post's outer face.
    tube(f"Bracket{tag}", [(x, 2.45, 0.0, 0.025), (x, 2.45, 0.42, 0.025)], [LANTERN[0]], 5)
    box(f"LanternGlass{tag}", (x, 2.18, 0.42), (0.18, 0.26, 0.18), LANTERN, 1)
    box(f"LanternTop{tag}", (x, 2.34, 0.42), (0.24, 0.06, 0.24), LANTERN, 0)
    box(f"LanternBase{tag}", (x, 2.03, 0.42), (0.22, 0.04, 0.22), LANTERN, 0)
    # Rope lashings where the beam meets the post.
    tube(f"Lashing{tag}", [(x, BEAM - 0.16, 0.0, 0.19), (x, BEAM + 0.16, 0.0, 0.19)], [ROPE], 8)
tube("Beam", [(-SPAN - 0.35, BEAM, 0.0, 0.14), (0.0, BEAM + 0.04, 0.0, 0.15), (SPAN + 0.35, BEAM, 0.0, 0.14)], TIMBER)
banner("Banner", 2.6, 0.62, BEAM - 0.2)
bunting("FrontBunting", (-SPAN, 3.35, 0.2), (SPAN, 3.35, 0.2), 0.62, 11, 0)
bunting("BackBunting", (-SPAN, 3.45, -0.22), (SPAN, 3.45, -0.22), 0.45, 11, 2)
for side in (-1.0, 1.0):
    # Strings run down from the beam ends to pegs beside the posts.
    tag = "L" if side < 0 else "R"
    bunting(f"Guy{tag}", (side * (SPAN + 0.3), BEAM - 0.05, 0.0), (side * (SPAN + 2.1), 0.05, 0.6), 0.25, 6, 3 if side < 0 else 1)
    box(f"Peg{tag}", (side * (SPAN + 2.1), 0.05, 0.6), (0.08, 0.3, 0.08), TIMBER)

(ROOT / "art/route").mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / f"art/route/{NAME}.blend"))
bpy.ops.export_scene.gltf(filepath=str(ROOT / f"assets/route/{NAME}.glb"), export_format="GLB", export_yup=True)
