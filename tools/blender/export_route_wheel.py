"""Export the original Jeep shell and one wheel aligned to the rig's X axle.

blender -b --python-exit-code 1 -P tools/blender/export_route_wheel.py -- WHEEL.glb BODY.glb
"""

from pathlib import Path
import sys
import zipfile

import bmesh
import bpy


root = Path(__file__).resolve().parents[2]
with zipfile.ZipFile(root / "assets/free/3ehmtbvg5eww-Jeep.zip") as pack:
    lines = pack.read("Jeep.obj").decode().splitlines()
vertices = [tuple(map(float, line.split()[1:])) for line in lines if line.startswith("v ")]
polygons = [[int(token.split("/")[0]) - 1 for token in line.split()[1:]]
            for line in lines if line.startswith("f ")]

# The axle and pair of wheels share one connected component in this OBJ.
# Keep the positive-side wheel, including its inboard sidewall and rim.
faces = [face for face in polygons
         if all(0.90 < vertices[i][0] < 2.32 and vertices[i][1] < 1.41
                and vertices[i][2] > 1.12 for i in face)]
used = sorted({i for face in faces for i in face})
indices = {original: index for index, original in enumerate(used)}
coordinates = []
for i in used:
    x, y, z = vertices[i]
    # Source axes are length, up, width. Preserve the wheel's proportions.
    coordinates.append(((z - 1.465) * 0.86, (x - 1.647) * 0.86, (y - 0.703) * 0.86))

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
mesh = bpy.data.meshes.new("Jeep wheel")
mesh.from_pydata(coordinates, [], [[indices[i] for i in face] for face in faces])
obj = bpy.data.objects.new("JeepWheel", mesh)
bpy.context.collection.objects.link(obj)
for name in ("Rubber", "PressedSteel"):
    mesh.materials.append(bpy.data.materials.new(name))

editable = bmesh.new()
editable.from_mesh(mesh)
bmesh.ops.recalc_face_normals(editable, faces=list(editable.faces))
editable.to_mesh(mesh)
editable.free()
for face in mesh.polygons:
    center = face.center
    if center.x > 0.19 and center.y * center.y + center.z * center.z < 0.31 ** 2:
        face.material_index = 1

outputs = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.export_scene.gltf(filepath=str(Path(outputs[0]).resolve()), export_format="GLB")

parents = list(range(len(vertices)))

def root_of(index):
    while parents[index] != index:
        parents[index] = parents[parents[index]]
        index = parents[index]
    return index

for face in polygons:
    for index in face[1:]:
        parents[root_of(index)] = root_of(face[0])

shell = root_of(0)
steering = root_of(854)

def fitted_position(point):
    x, y, z = point
    rear_extension = min(1.0, max(0.0, (-x - 1.105) / 1.105)) * 0.24
    return (z * 0.86, x * 0.86 - rear_extension, y * 0.86 - 0.02)

def import_faces(name, source, materials, material_index):
    ordered = sorted({index for face in source for index in face})
    by_index = {original: index for index, original in enumerate(ordered)}
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([fitted_position(vertices[index]) for index in ordered], [],
                     [[by_index[index] for index in face] for face in source])
    for name_material in materials:
        mesh.materials.append(bpy.data.materials.get(name_material) or bpy.data.materials.new(name_material))
    for polygon, face in zip(mesh.polygons, source):
        polygon.material_index = material_index([vertices[index] for index in face])
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj

def shell_material(points):
    x, y, z = (sum(axis) / len(points) for axis in zip(*points))
    if 2.36 < x < 2.413 and 1.76 < y < 2.30 and abs(z) < 0.86:
        return 1
    if x > 2.435 and 1.77 < y < 2.26:
        if abs(z) > 0.79 and y > 2.02:
            return 2
        return 1
    if x < -2.216 and abs(z) > 1.08 and y > 1.75:
        return 3
    if y < 1.42 or y > 2.75:
        return 1
    return 0

bpy.data.objects.remove(obj, do_unlink=True)
shell_faces = [face for face in polygons if root_of(face[0]) == shell]
# The paired rear diagonal braces obstruct the side seats. Close their two
# mounting openings on each side while retaining the main roll hoop.
brace_openings = [(23, 85, 77, 63), (137, 138, 136, 135),
                  (24, 64, 74, 82), (133, 143, 144, 134)]
brace_vertices = {index - 1 for loop in brace_openings for index in loop}
shell_faces = [face for face in shell_faces
               if not (set(face) <= brace_vertices and
                       min(vertices[i][0] for i in face) < -1.25 and
                       max(vertices[i][1] for i in face) > 2.4)]
shell_edges = {(face[i], face[(i + 1) % len(face)]) for face in shell_faces for i in range(len(face))}
for opening in brace_openings:
    cap = [index - 1 for index in opening]
    if (cap[0], cap[1]) in shell_edges:
        cap.reverse()
    shell_faces.append(cap)
hood_faces = [face for face in shell_faces
              if min(vertices[i][0] for i in face) > 1.03 and min(vertices[i][1] for i in face) >= 2.31]
hood_keys = {tuple(face) for face in hood_faces}
import_faces("OriginalShell", [face for face in shell_faces if tuple(face) not in hood_keys],
             ["OlivePaint", "DarkSteel", "Lamp", "TailLamp"], shell_material)
hood = import_faces("OriginalHood", hood_faces, ["OlivePaint"], lambda _: 0)
# The hood keeps its source geometry and now rotates or detaches at its own origin.
hood.location = (0.0, 1.47, 2.03)
for vertex in hood.data.vertices:
    vertex.co -= hood.location
import_faces("OriginalSteering", [face for face in polygons if root_of(face[0]) == steering],
             ["DarkSteel"], lambda _: 0)
bpy.ops.export_scene.gltf(filepath=str(Path(outputs[1]).resolve()), export_format="GLB")
