"""Prepare supplied hats and refit the game's original headwear.

blender -b --python-exit-code 1 -P tools/blender/export_headwear.py -- C:/path/to/downloads
"""
import json
import math
from pathlib import Path
import struct
import sys

import bmesh
import bpy
from mathutils import Vector
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "assets" / "characters" / "headwear"
EDITABLE = ROOT / "art" / "characters" / "headwear.blend"
SUPPLIED = {
    "cowboy": ("lowpoly_cowboy_hat.glb", .87, (.109, .136), .13, -.006),
    "black": ("black_hat.glb", .74, (2.06, 2.04), .28, 0.),
    "detective": ("detective_hat.glb", .75, (.180, .184), .34, .292),
}
VARIANTS = {
    "pith": ("black", "dcc58c", "6b4a2b"),
    "pith_goggles": ("black", "dcc58c", "6b4a2b"),
    "ranger": ("detective", "8a5a3b", "3d2a1c"),
    "bucket": ("black", "6e7d45", "4d5a2e"),
    "navy": ("black", "494f65", "363947"),
    "cap": ("black", "d9393b", "f4f0e6"),
}


def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    return set(bpy.data.objects) - before


def clone_mesh(obj, collection):
    data = obj.data.copy()
    data.transform(obj.matrix_world)
    result = bpy.data.objects.new(obj.name, data)
    collection.objects.link(result)
    return result


def simplify(obj, ratio):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    before = len(obj.data.polygons)
    if ratio < 1.:
        decimate = obj.modifiers.new("Simplify", "DECIMATE")
        decimate.ratio = ratio
        bpy.ops.object.modifier_apply(modifier=decimate.name)
    mesh = obj.data
    for name in ("custom_normal", "sharp_edge"):
        attribute = mesh.attributes.get(name)
        if attribute:
            mesh.attributes.remove(attribute)
    region = bmesh.new()
    region.from_mesh(mesh)
    region.normal_update()
    for face in region.faces:
        face.smooth = True
    for edge in region.edges:
        edge.smooth = edge.is_manifold and edge.calc_face_angle(0.) < math.radians(57)
    region.to_mesh(mesh)
    region.free()
    mesh.update()
    print(obj.name, "faces", before, "->", len(mesh.polygons))


def pack_maps(objects, darken=False):
    images = set()
    base_colors = set()
    for obj in objects:
        for material in obj.data.materials:
            if not material or not material.node_tree:
                continue
            for node in material.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image:
                    images.add(node.image)
                    if any(link.to_socket.name == "Base Color" for link in node.outputs["Color"].links):
                        base_colors.add(node.image)
                if node.type == "NORMAL_MAP":
                    node.inputs["Strength"].default_value *= .60
    for image in images:
        width, height = image.size
        if max(width, height) > 768:
            factor = 768 / max(width, height)
            image.scale(max(1, round(width * factor)), max(1, round(height * factor)))
        if darken and image in base_colors:
            pixels = np.empty(len(image.pixels), dtype=np.float32)
            image.pixels.foreach_get(pixels)
            pixels.reshape(-1, 4)[:, :3] *= (.35, .38, .47)
            image.pixels.foreach_set(pixels)
            image.update()
        image.pack()


def write_extras(path, credits):
    if not credits:
        return
    data = path.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20:20 + length])
    document["asset"]["extras"] = credits
    encoded = json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()
    encoded += b" " * (-len(encoded) % 4)
    payload = data[20 + length:]
    header = struct.pack("<4sIII4s", b"glTF", 2, 20 + len(encoded) + len(payload), len(encoded), b"JSON")
    path.write_bytes(header + encoded + payload)


def export(objects, path, credits=None):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    exported = bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_yup=True,
        export_animations=False, export_extras=True, use_selection=True,
    )
    if "FINISHED" not in exported:
        raise RuntimeError(f"Could not export {path}")
    write_extras(path, credits)


def make_collection(scene, name):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    return collection


def new_hat(scene, slug, path, ratio, crown, brim_level, center_y):
    source = import_glb(path)
    data = path.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    credits = json.loads(data[20:20 + length])["asset"]["extras"]
    group = make_collection(scene, slug)
    meshes = [clone_mesh(obj, group) for obj in source if obj.type == "MESH"]
    for obj in source:
        bpy.data.objects.remove(obj, do_unlink=True)
    vertices = [v.co for obj in meshes for v in obj.data.vertices]
    xmin, xmax = min(v.x for v in vertices), max(v.x for v in vertices)
    zmin, zmax = min(v.z for v in vertices), max(v.z for v in vertices)
    x_center = (xmin + xmax) * .5
    seat = zmin + brim_level * (zmax - zmin)
    width, depth = crown
    for obj in meshes:
        obj.name = slug
        obj.data.name = slug
        for vertex in obj.data.vertices:
            x, y, z = vertex.co
            x, y = (x - x_center) / width, (y - center_y) / depth
            z = (z - seat) / math.sqrt(width * depth)
            if slug == "cowboy":
                radius = math.hypot(x, y)
                brim = 1. - .35 * max(0., min(1., (radius - .50) / .64))
                x, y = x * brim, y * brim
            vertex.co = Vector((x, y, z))
        for key, value in credits.items():
            obj[key] = value
        simplify(obj, ratio)
    credits["modifications"] = "Reduced mesh and texture density, softened the shading and normalized the fit."
    pack_maps(meshes, darken=slug == "black")
    export(meshes, OUTPUT / (slug + ".glb"), credits)
    return meshes, credits


def cloth(name, color, roughness=.86, metallic=0.):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    rgb = [int(color[i:i+2], 16) / 255 for i in (0, 2, 4)]
    linear = tuple(((c + .055) / 1.055) ** 2.4 if c > .04045 else c / 12.92 for c in rgb)
    material.diffuse_color = (*linear, 1.)
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = material.diffuse_color
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    return material


def add_goggles(group):
    rim = cloth("Goggle frames", "463327")
    lens = cloth("Smoked lenses", "4f5e6b", .27, .28)
    bridge = bpy.data.meshes.new("Goggle bridge")
    bridge.from_pydata([(-.085, -.511, .18), (.085, -.511, .18),
                        (.085, -.511, .22), (-.085, -.511, .22)], [], [(0, 1, 2, 3)])
    bridge.materials.append(rim)
    bridge_object = bpy.data.objects.new("Goggle bridge", bridge)
    group.objects.link(bridge_object)
    objects = [bridge_object]
    for x in (-.155, .155):
        vertices = []
        count = 20
        for radius, depth in ((.141, -.451), (.141, -.525), (.110, -.532), (.102, -.522)):
            for i in range(count):
                angle = i * math.tau / count
                vertices.append((x + radius * math.cos(angle), depth, .204 + radius * math.sin(angle)))
        faces = []
        for ring in range(3):
            for i in range(count):
                j = (i + 1) % count
                start, end = ring * count, (ring + 1) * count
                faces.append((start + i, start + j, end + j, end + i))
        faces.append(tuple(range(3 * count, 4 * count)))
        mesh = bpy.data.meshes.new("Goggle lens and frame")
        mesh.from_pydata(vertices, [], faces)
        mesh.materials.append(rim)
        mesh.materials.append(lens)
        mesh.polygons[-1].material_index = 1
        obj = bpy.data.objects.new("Goggle lens and frame", mesh)
        group.objects.link(obj)
        objects.append(obj)
    return objects


def cut_material_boundaries(mesh, planes):
    region = bmesh.new()
    region.from_mesh(mesh)
    for origin, normal in planes:
        bmesh.ops.bisect_plane(
            region, geom=[*region.verts, *region.edges, *region.faces],
            dist=.0001, plane_co=origin, plane_no=normal,
        )
    region.to_mesh(mesh)
    region.free()
    mesh.update()


def add_cap_logo(group):
    mesh = bpy.data.meshes.new("Fir badge")
    mesh.from_pydata([
        (-.063, -.491, .159), (.063, -.491, .159), (0., -.482, .241),
        (-.043, -.484, .203), (.043, -.484, .203), (0., -.471, .266),
    ], [], [(0, 1, 2), (3, 4, 5)])
    mesh.materials.append(cloth("Fir embroidery", "436245"))
    obj = bpy.data.objects.new("Fir badge", mesh)
    group.objects.link(obj)
    return obj


def variants(scene, references):
    for style, (reference, base_color, band_color) in VARIANTS.items():
        group = make_collection(scene, style)
        source, source_credits = references[reference]
        meshes = [clone_mesh(obj, group) for obj in source]
        base = cloth(style + " fabric", base_color)
        band = cloth(style + " trim", band_color)
        for obj in meshes:
            obj.name = style
            mesh = obj.data
            mesh.materials.clear()
            mesh.materials.append(base)
            mesh.materials.append(band)
            for vertex in obj.data.vertices:
                x, y, z = vertex.co
                radius = math.hypot(x, y)
                brim = max(0., radius - .52)
                if style.startswith("pith"):
                    tuck = 1. - .18 * min(1., max(0., z) / .53) ** 2
                    x, y = x * tuck, y * tuck
                    z = z * .82 + .035
                elif style in ("navy", "bucket"):
                    tuck = 1. - .29 * brim
                    x, y = x * tuck, y * tuck
                    z = z * .70 - .13 * brim
                elif style == "cap":
                    front = max(0., min(1., (-y / max(radius, .001) - .22) / .78))
                    tuck = 1. - .92 * brim * (1. - front)
                    x, y = x * tuck, y * tuck - .14 * front * brim
                    z = z * .64 + .055
                else:
                    x, y, z = x * 1.04, y, z * .92 + .025
                vertex.co = Vector((x, y, z))
            lower, upper = (.053, .106) if style.startswith("pith") else (.034, .087)
            if style == "cap":
                cut_material_boundaries(mesh, [
                    ((0., -.31, 0.), (0., 1., 0.)), ((0., 0., .085), (0., 0., 1.)),
                ])
            else:
                cut_material_boundaries(mesh, [
                    ((0., 0., lower), (0., 0., 1.)), ((0., 0., upper), (0., 0., 1.)),
                ])
            for face in mesh.polygons:
                _, y, z = face.center
                on_crown = style != "ranger" or abs(face.normal.z) < .65
                face.material_index = int(y < -.31 and z > .085) if style == "cap" else int(
                    on_crown and lower < z < upper)
        if style == "pith_goggles":
            meshes.extend(add_goggles(group))
        if style == "cap":
            meshes.append(add_cap_logo(group))
        credits = dict(source_credits, modifications=f"Adapted into the {style} wardrobe variant.")
        export(meshes, OUTPUT / (style + ".glb"), credits)


def run(downloads):
    OUTPUT.mkdir(exist_ok=True)
    context = bpy.context
    previous = context.scene
    window = context.window
    scene = bpy.data.scenes.new("Headwear")
    window.scene = scene
    try:
        references = {
            slug: new_hat(scene, slug, downloads / filename, ratio, crown, brim, y)
            for slug, (filename, ratio, crown, brim, y) in SUPPLIED.items()
        }
        variants(scene, references)
        bpy.data.libraries.write(str(EDITABLE), {scene}, fake_user=True, compress=True)
    finally:
        window.scene = previous
        for obj in list(scene.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.scenes.remove(scene)


if __name__ == "__main__":
    run(Path(sys.argv[sys.argv.index("--") + 1]))
