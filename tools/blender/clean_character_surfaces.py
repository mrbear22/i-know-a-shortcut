"""Polish a wardrobe-ready character and calibrate the existing finger chains."""

import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from finish_character_hands import rebuild_character_arms


SKIN_COLORS = {
    "man1": (0.84, 0.52, 0.40),
    "man3": (0.83, 0.55, 0.40),
    "man4": (0.73, 0.47, 0.33),
    "man5": (0.83, 0.55, 0.40),
}
SKIN_NAMES = ("Explorer", "Explorer_under_uniform", "Explorer_under_long_sleeves", "Explorer_under_footwear")
CLOTH_NAMES = (
    "Shirt", "Shirt_long", "Vest", "Shorts", "Pants", "Bandana",
    "Shirt_cuffs", "Jacket_cuffs", "Footwear_field", "Footwear_hiker", "Footwear_sneaker",
)
COLOR_LAYER = "ExpeditionPalette"
SURFACE_REVISION = 24
BROW_COLORS = {
    "man1": (0.38, 0.22, 0.13),
    "man3": (0.23, 0.10, 0.058),
    "man4": (0.17, 0.095, 0.048),
    "man5": (0.18, 0.105, 0.063),
}


def linear(rgb):
    return tuple((c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for c in rgb)


def smoothstep(lo, hi, value):
    value = max(0.0, min(1.0, (value - lo) / (hi - lo)))
    return value * value * (3.0 - 2.0 * value)


def matte(name, rgb, roughness=0.80):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*linear(rgb), 1.0)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Specular IOR Level"].default_value = 0.20
    return mat


def skin_material(meshes, neck, color):
    mat = matte("Explorer matte skin", color)
    nodes = mat.node_tree.nodes
    paint = nodes.new("ShaderNodeVertexColor")
    paint.layer_name = COLOR_LAYER
    mat.node_tree.links.new(paint.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
    skin = np.asarray(linear(color))
    for mesh in meshes:
        old_layer = mesh.color_attributes.get(COLOR_LAYER)
        if old_layer:
            mesh.color_attributes.remove(old_layer)
        layer = mesh.color_attributes.new(name=COLOR_LAYER, type="FLOAT_COLOR", domain="POINT")
        for vertex in mesh.vertices:
            x, y, z = vertex.co
            h = z - neck
            face = smoothstep(0.10, 0.25, -y) * smoothstep(0.04, 0.17, h)
            center = math.exp(-(x / 0.125) ** 2)
            complexion = 1.0 + face * (0.09 * center - 0.03)
            warmth = 0.022 * face * math.exp(-((abs(x) - 0.103) / 0.061) ** 2 - ((h - 0.14) / 0.085) ** 2)
            rgb_color = skin * complexion + np.array((warmth, -warmth * 0.15, -warmth * 0.09))
            layer.data[vertex.index].color = (*rgb_color, 1.0)
        mesh.color_attributes.active_color = layer
        mesh.materials.clear()
        mesh.materials.append(mat)


def soften(mesh, limit, steps, protect_material_seams=False):
    surface = bmesh.new()
    surface.from_mesh(mesh)
    original = {vertex: vertex.co.copy() for vertex in surface.verts}
    for factor in steps:
        moved = {}
        for vertex in surface.verts:
            if vertex.is_boundary or not vertex.is_manifold or len(vertex.link_edges) < 3:
                continue
            if protect_material_seams and len({face.material_index for face in vertex.link_faces}) > 1:
                continue
            near = [edge.other_vert(vertex).co for edge in vertex.link_edges]
            average = sum(near, Vector()) / len(near)
            change = vertex.co.lerp(average, factor) - original[vertex]
            if change.length > limit:
                change = change.normalized() * limit
            moved[vertex] = original[vertex] + change
        for vertex, point in moved.items():
            vertex.co = point
    for face in surface.faces:
        face.smooth = True
    surface.to_mesh(mesh)
    surface.free()
    if mesh.has_custom_normals:
        mesh.normals_split_custom_set([(0, 0, 0)] * len(mesh.loops))
    mesh.update()


def round_scan_dents(mesh, neck):
    """Remove narrow depressions from a scan without rounding the entire figure."""
    surface = bmesh.new()
    surface.from_mesh(mesh)
    rest = {vertex: vertex.co.copy() for vertex in surface.verts}
    for _ in range(12):
        surface.normal_update()
        changes = {}
        for vertex in surface.verts:
            if not vertex.is_manifold or vertex.is_boundary:
                continue
            center = vertex.co
            x, y, z = rest[vertex]
            scalp = smoothstep(neck + 0.17, neck + 0.30, z)
            fingers = smoothstep(0.33, 0.51, abs(x)) * (1.0 - smoothstep(neck - 0.30, neck - 0.12, z))
            strength = (0.34 + 0.28 * scalp) * (1.0 - 0.58 * fingers)
            edges = vertex.link_edges
            if len(edges) < 3:
                continue
            weighted = Vector()
            total = 0.0
            for edge in edges:
                step = edge.other_vert(vertex).co - center
                weight = 1.0 / max(0.004, step.length)
                total += weight
                weighted += weight * step
            step = weighted / total
            normal = vertex.normal
            depth = step.dot(normal)
            # Let a dent fill faster than a convex crest can flatten.
            normal_step = normal * depth * (1.0 if depth > 0.0 else 0.54)
            move = center - rest[vertex] + strength * (normal_step + 0.28 * (step - normal * depth))
            limit = (0.028 + 0.022 * scalp) * (1.0 - 0.50 * fingers)
            changes[vertex] = rest[vertex] + (move.normalized() * limit if move.length > limit else move)
        for vertex, coordinate in changes.items():
            vertex.co = coordinate
    surface.to_mesh(mesh)
    surface.free()
    mesh.update()


def rebuild_scan_shell(body, neck):
    """Fuse overlapping scan fragments into a skinnable, continuous surface."""
    source = body.data
    coords = KDTree(len(source.vertices))
    for v in source.vertices:
        coords.insert(v.co, v.index)
    coords.balance()

    work = bpy.data.objects.new("Scan surface work", source.copy())
    bpy.context.scene.collection.objects.link(work)
    bpy.context.view_layer.objects.active = work
    bridge = work.vertex_groups.new(name="Scalp gap tolerance")
    for vertex in source.vertices:
        bridge.add([vertex.index], smoothstep(neck + 0.26, neck + 0.42, vertex.co.z), "REPLACE")
    shell = work.modifiers.new("Join the scan patches", "SOLIDIFY")
    shell.thickness = 0.047
    shell.offset = 0.0
    shell.vertex_group = bridge.name
    shell.thickness_vertex_group = 0.60
    solid = work.modifiers.new("Continuous exterior", "REMESH")
    solid.mode = "VOXEL"
    solid.voxel_size = 0.013
    solid.use_smooth_shade = True
    depsgraph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(work.evaluated_get(depsgraph))
    bpy.data.objects.remove(work, do_unlink=True)
    mesh.name = "Explorer continuous surface"

    # Solidifying the scan can leave sealed pockets under the outer surface.
    surface = bmesh.new()
    surface.from_mesh(mesh)
    unseen = set(surface.verts)
    components = []
    while unseen:
        stack = [unseen.pop()]
        component = []
        while stack:
            vertex = stack.pop()
            component.append(vertex)
            for edge in vertex.link_edges:
                neighbor = edge.other_vert(vertex)
                if neighbor in unseen:
                    unseen.remove(neighbor)
                    stack.append(neighbor)
        components.append(component)
    discard = [vertex for part in components if len(part) < 55 for vertex in part]
    bmesh.ops.delete(surface, geom=discard, context="VERTS")
    bmesh.ops.recalc_face_normals(surface, faces=list(surface.faces))
    surface.to_mesh(mesh)
    surface.free()
    if len(mesh.vertices) < len(source.vertices) * 0.60:
        raise RuntimeError("The continuous surface lost a visible part of the scan")
    soften(mesh, 0.035, (0.56, 0.47) * 10 + (-0.30, 0.25))

    transferred = []
    for vertex in mesh.vertices:
        samples = coords.find_n(vertex.co, 4)
        weights = {}
        for _, index, distance in samples:
            weight = 1.0 / max(0.0035, distance) ** 2
            for assignment in source.vertices[index].groups:
                group = assignment.group
                weights[group] = weights.get(group, 0.0) + assignment.weight * weight
        relevant = sorted(weights.items(), key=lambda item: item[1], reverse=True)[:4]
        if relevant:
            total = sum(value for _, value in relevant)
            if total > 0.0:
                # Apply after swapping the mesh, since groups store their data on vertices.
                transferred.append((vertex.index, [(index, value / total) for index, value in relevant]))
    body.data = mesh
    for vertex, assignments in transferred:
        for group, weight in assignments:
            body.vertex_groups[group].add([vertex], weight, "REPLACE")
    if source.users == 0:
        bpy.data.meshes.remove(source)
    print(f"Rebuilt scan to {len(mesh.vertices)} vertices across {len(components)} original shell components")


def join_visible_arm_surface(body, sleeve_insert):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (body, sleeve_insert):
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def sample_original_hair(body, neck, eye_level, character):
    """Read the pre-remesh hairstyle from the source scan and its packed atlas."""
    mesh = body.data
    mesh.calc_loop_triangles()
    vertices = [vertex.co.copy() for vertex in mesh.vertices]
    triangles = [tuple(triangle.vertices) for triangle in mesh.loop_triangles]
    uv_data = mesh.uv_layers.active.data
    uv_triangles = [tuple(uv_data[i].uv.copy() for i in triangle.loops) for triangle in mesh.loop_triangles]
    shell = BVHTree.FromPolygons(vertices, triangles, all_triangles=True)
    shader = mesh.materials[0].node_tree.nodes.get("Principled BSDF")
    image = shader.inputs["Base Color"].links[0].from_node.image
    width, height = image.size
    pixels = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    red = pixels.reshape((height, width, 4))[:, :, 0]
    threshold = {"man1": 0.665, "man3": 0.48, "man4": 0.445, "man5": 0.48}[character]

    def shade(point, triangle_id):
        a, b, c = [vertices[i] for i in triangles[triangle_id]]
        ab, ac, along = b - a, c - a, point - a
        xx, yy, xy = ab.dot(ab), ac.dot(ac), ab.dot(ac)
        determinant = xx * yy - xy * xy
        if determinant < 1e-12:
            return 1.0
        ab_weight = (along.dot(ab) * yy - along.dot(ac) * xy) / determinant
        ac_weight = (along.dot(ac) * xx - along.dot(ab) * xy) / determinant
        af, bf, cf = uv_triangles[triangle_id]
        uv = af * (1.0 - ab_weight - ac_weight) + bf * ab_weight + cf * ac_weight
        return red[min(height - 1, max(0, int(uv.y * height))), min(width - 1, max(0, int(uv.x * width)))]

    band = []
    sections = 80
    for i in range(sections):
        angle = i * math.tau / sections
        forward = Vector((math.sin(angle), -math.cos(angle), 0))
        temple = smoothstep(0.40, 1.16, abs(math.remainder(angle, math.tau)))
        floor = (eye_level - neck + 0.124) * (1.0 - temple) + 0.164 * temple
        heights = [floor + k * 0.008 for k in range(30)]
        colors = []
        for h in heights:
            center = Vector((0.0, 0.04, neck + h))
            point, _, face, _ = shell.ray_cast(center + forward * 0.68, -forward, 0.68)
            colors.append(point is not None and shade(point, face) < threshold)
        # A continuous run up the head excludes spots in the old scan atlas.
        candidate = floor + 0.060
        for j in range(len(colors) - 6):
            if sum(colors[j:j + 6]) >= 5 and sum(colors[j:j + 12]) >= min(9, len(colors) - j):
                candidate = heights[j]
                break
        band.append(candidate)
    band = [sum(band[(i + delta) % sections] * w for delta, w in ((-2, 1), (-1, 2), (0, 3), (1, 2), (2, 1))) / 9
            for i in range(sections)]

    def hairline(point):
        x, y, z = point
        u = (math.atan2(x, 0.04 - y) % math.tau) / math.tau * sections
        i = int(u)
        plane = band[i % sections] * (1 - (u - i)) + band[(i + 1) % sections] * (u - i)
        return z - neck - plane

    return hairline


def trim_at_plane(mesh, origin, normal, keep_upper):
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    bmesh.ops.bisect_plane(
        geometry,
        geom=[*geometry.verts, *geometry.edges, *geometry.faces],
        plane_co=Vector(origin),
        plane_no=Vector(normal),
        dist=0.00001,
        clear_inner=keep_upper,
        clear_outer=not keep_upper,
    )
    geometry.to_mesh(mesh)
    geometry.free()
    mesh.update()


def trim_at_neck(mesh, height, keep_upper):
    trim_at_plane(mesh, (0.0, 0.0, height), (0.0, 0.0, 1.0), keep_upper)


def preserve_arms(body, rig):
    arms = {}
    for side in ("L", "R"):
        shoulder = rig.data.bones[f"upper_arm.{side}"].head_local.x
        elbow = rig.data.bones[f"forearm.{side}"].head_local.x
        sign = 1.0 if elbow > 0.0 else -1.0
        cuff = shoulder + (elbow - shoulder) * 0.57
        arm = body.copy()
        arm.data = body.data.copy()
        arm.name = f"Explorer_arm.{side}"
        bpy.context.scene.collection.objects.link(arm)
        trim_at_plane(arm.data, (cuff - sign * 0.070, 0.0, 0.0), (sign, 0.0, 0.0), True)
        trim_at_plane(body.data, (cuff - sign * 0.049, 0.0, 0.0), (sign, 0.0, 0.0), False)
        arms[side] = arm
    return arms


def copy_head(body, neck, hairline):
    """Keep the original head and shave off only geometry hidden by the scarf."""
    head = body.copy()
    head.data = body.data.copy()
    head.name = "Explorer_head"
    bpy.context.scene.collection.objects.link(head)
    trim_at_neck(head.data, neck + 0.015, keep_upper=True)
    hair = head.copy()
    hair.data = head.data.copy()
    hair.name = "Explorer_hair"
    bpy.context.scene.collection.objects.link(hair)

    # Split where the original atlas indicates hair, leaving coordinates, UVs,
    # weights and shading at the join in their original places.
    normals = {tuple(vertex.co): vertex.normal.copy() for vertex in head.data.vertices}
    for obj, part in ((head, -1), (hair, 1)):
        region = bmesh.new()
        region.from_mesh(obj.data)
        omit = [face for face in region.faces if hairline(face.calc_center_median()) * part < 0.0]
        bmesh.ops.delete(region, geom=omit, context="FACES")
        loose = [vertex for vertex in region.verts if not vertex.link_faces]
        bmesh.ops.delete(region, geom=loose, context="VERTS")
        region.to_mesh(obj.data)
        region.free()
        if not obj.data.polygons:
            raise RuntimeError(f"The source head has no polygons for {obj.name}")
        obj.data.normals_split_custom_set_from_vertices([normals[tuple(vertex.co)] for vertex in obj.data.vertices])
        obj.data.update()


def facet_body(body, neck):
    armature = next(modifier for modifier in body.modifiers if modifier.type == "ARMATURE")
    armature.show_viewport = False
    reduction = body.modifiers.new("Gameplay facets", "DECIMATE")
    reduction.ratio = 0.086
    reduction.use_collapse_triangulate = True
    evaluated = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = bpy.data.meshes.new_from_object(evaluated)
    body.modifiers.remove(reduction)
    armature.show_viewport = True
    old = body.data
    body.data = mesh
    bpy.data.meshes.remove(old)
    trim_at_neck(mesh, neck + 0.025, keep_upper=False)
    for face in mesh.polygons:
        face.use_smooth = False
    mesh.name = "Explorer faceted body"


def surface_tree(mesh):
    return BVHTree.FromPolygons([v.co for v in mesh.vertices], [p.vertices for p in mesh.polygons])


def face_surface(tree, x, z):
    return tree.ray_cast(Vector((x, -0.85, z)), Vector((0, 1, 0)), 1.0)[0]


def eye_centers(eyes):
    centers = []
    for sign in (-1, 1):
        points = [v.co for v in eyes.data.vertices if v.co.x * sign > 0.0]
        centers.append(tuple((min(p[i] for p in points) + max(p[i] for p in points)) * 0.5 for i in (0, 2)))
    return centers


def repair_facial_skin(head, centers):
    mesh = head.data
    eye = sum(z for _, z in centers) * 0.5
    center = eye + 0.046
    span_x, span_z = 0.168, 0.105
    tree = surface_tree(mesh)
    region = bmesh.new()
    region.from_mesh(mesh)
    hidden = []
    for face in region.faces:
        middle = face.calc_center_median()
        x, y, z = middle
        if y > -0.115 or (x / span_x) ** 2 + ((z - center) / span_z) ** 2 > 0.97:
            continue
        # The scan carries overlapping fragments under the visible surface.
        # Only discard a fragment when its center and boundary are all covered.
        probes = [middle, *(middle.lerp(v.co, 0.78) for v in face.verts)]
        if all(
            (front := face_surface(tree, point.x, point.z)) is not None and
            front.y + 0.0016 < point.y for point in probes
        ):
            hidden.append(face)
    bmesh.ops.delete(region, geom=hidden, context="FACES")
    region.to_mesh(mesh)
    region.free()
    mesh.update()
    tree = surface_tree(mesh)
    surface = face_depth_fit(tree, 0.0, center, span_x, span_z)
    normals = [normal.vector.copy() for normal in mesh.corner_normals]
    repaired = {}
    for vertex in mesh.vertices:
        x, y, z = vertex.co
        radius = (x / span_x) ** 2 + ((z - center) / span_z) ** 2
        if y > -0.115 or radius >= 1.0:
            continue
        depth = surface(x, z)
        if abs(depth - y) > 0.047:
            continue
        strength = 1.0 - smoothstep(0.48, 1.0, radius)
        vertex.co.y += max(-0.018, min(0.027, depth - y)) * strength
        normal = Vector(((surface(x + 0.003, z) - depth) / 0.003, -1.0,
                         (surface(x, z + 0.003) - depth) / 0.003)).normalized()
        repaired[vertex.index] = (normal, strength)
    mesh.update()
    for face in mesh.polygons:
        for index in face.loop_indices:
            detail = repaired.get(mesh.loops[index].vertex_index)
            if detail:
                normal, strength = detail
                # A generated scan can have double-sided triangles with
                # opposite winding. Keep the corner normal in its hemisphere.
                facing = normal if face.normal.dot(normal) >= 0.0 else -normal
                source = normals[index]
                if source.dot(facing) < 0.0:
                    source = -source
                normals[index] = source.lerp(facing, strength).normalized()
    mesh.normals_split_custom_set(normals)
    mesh.update()


def clean_face_atlas(head, hair, centers, character):
    material = head.data.materials[0].copy()
    material.name = "Explorer repaired head atlas"
    shader = material.node_tree.nodes.get("Principled BSDF")
    slot = shader.inputs["Base Color"].links[0].from_node
    source = slot.image
    width, height = source.size
    flat = np.empty(width * height * 4, dtype=np.float32)
    source.pixels.foreach_get(flat)
    original = flat.reshape(height, width, 4)
    result = original.copy()
    strength = np.zeros((height, width), dtype=np.float32)
    brow_x = [x for x, _ in centers]
    brow_z = [z + (0.101 if character != "man1" else 0.105) for _, z in centers]
    face_floor = min(z for _, z in centers) - 0.07 if character == "man4" else min(brow_z) - 0.074
    brow_reference = [[] for _ in centers]
    crown_threshold = {"man1": 0.69, "man3": 0.50, "man4": 0.46, "man5": 0.50}[character]

    for obj in (head, hair):
        mesh = obj.data
        mesh.calc_loop_triangles()
        uv = mesh.uv_layers.active.data
        for triangle in mesh.loop_triangles:
            points = [mesh.vertices[i].co for i in triangle.vertices]
            if obj == head and (max(p.z for p in points) < face_floor or min(p.y for p in points) > -0.14):
                continue
            if obj == head and min(p.z for p in points) > max(brow_z) + 0.045:
                continue
            if obj == head and min(abs(p.x) for p in points) > 0.145:
                continue
            t = np.array([tuple(uv[i].uv) for i in triangle.loops]) * (width, height)
            a, b, c = t
            ab, ac = b - a, c - a
            area = ab[0] * ac[1] - ab[1] * ac[0]
            if abs(area) < 0.01:
                continue
            x0, y0 = np.maximum(0, np.floor(t.min(axis=0) - 1).astype(int))
            x1, y1 = np.minimum((width, height), np.ceil(t.max(axis=0) + 2).astype(int))
            yy, xx = np.mgrid[y0:y1, x0:x1]
            ux, uy = xx + 0.5 - a[0], yy + 0.5 - a[1]
            v = (ux * ac[1] - uy * ac[0]) / area
            w = (ab[0] * uy - ab[1] * ux) / area
            within = (v >= -0.035) & (w >= -0.035) & (v + w <= 1.035)
            if not within.any():
                continue
            if obj == hair:
                sx, sy = xx[within], yy[within]
                pixel = original[sy, sx, :3]
                neighbors = [
                    original[np.clip(sy + dy, 0, height - 1), np.clip(sx + dx, 0, width - 1), :3]
                    for dx, dy in ((-6, 0), (6, 0), (0, -6), (0, 6), (-3, -3), (3, 3), (0, 0))
                ]
                local = np.median(neighbors, axis=0)
                dark = (pixel[:, 0] < crown_threshold) | (local[:, 0] < crown_threshold)
                amount = np.clip(np.max(abs(pixel - local), axis=-1) * 7.0, 0.0, 0.90)
                polished = pixel + (local - pixel) * amount[:, None]
                if character == "man3":
                    polished = np.clip(polished * (1.17, 0.90, 0.73) + (0.064, 0.024, 0.011), 0.0, 1.0)
                result[sy[dark], sx[dark], :3] = polished[dark]
                continue
            x = points[0].x + v * (points[1].x - points[0].x) + w * (points[2].x - points[0].x)
            y = points[0].y + v * (points[1].y - points[0].y) + w * (points[2].y - points[0].y)
            z = points[0].z + v * (points[1].z - points[0].z) + w * (points[2].z - points[0].z)
            for i, (bx, bz) in enumerate(zip(brow_x, brow_z)):
                sample = within & (y < -0.16) & (abs(x - bx) < 0.024) & (z < bz - 0.024) & (z > bz - 0.048)
                if sample.any():
                    brow_reference[i].append(original[yy[sample], xx[sample], :3])
                dist = ((x - bx) / 0.088) ** 2 + ((z - bz) / 0.049) ** 2
                amount = np.clip((1.0 - dist) * 2.25, 0.0, 1.0)
                if character == "man4":
                    ring = ((x - bx) / 0.049) ** 2 + ((z - centers[i][1]) / 0.059) ** 2
                    amount = np.maximum(amount, np.clip((1.0 - ring) * 1.95, 0.0, 0.87))
                use = within & (y < -0.15) & (amount > np.abs(strength[yy, xx]))
                strength[yy[use], xx[use]] = amount[use] * (-1.0 if i == 0 else 1.0)
    for i, samples in enumerate(brow_reference):
        if not samples:
            raise RuntimeError(f"Could not sample skin adjacent to brow {i} for {character}")
        tint = np.median(np.concatenate(samples), axis=0)
        selected = strength < 0.0 if i == 0 else strength > 0.0
        opacity = np.abs(strength[selected, None])
        result[selected, :3] = result[selected, :3] * (1.0 - opacity) + tint * opacity
    image = bpy.data.images.new(f"Explorer polished atlas {character}", width=width, height=height, alpha=True)
    image.colorspace_settings.name = source.colorspace_settings.name
    image.pixels.foreach_set(result.ravel())
    image.pack()
    slot.image = image
    head.data.materials[0] = material
    hair.data.materials[0] = material


def face_depth_fit(tree, cx, cz, width, height, clear=0.0, planar=False):
    locations, radii = [], []
    for ix in range(-10, 11):
        for iz in range(-9, 10):
            u, v = ix / 10.0, iz / 9.0
            if u * u + v * v > 1.19:
                continue
            point = face_surface(tree, cx + u * width, cz + v * height)
            if point is not None and point.y < -0.11:
                locations.append((1, u, v, u * u, v * v, u * v))
                radii.append(point.y)
    if len(locations) < 16:
        raise RuntimeError(f"Could not read facial surface at {cx:.3f}, {cz:.3f}")
    matrix = np.asarray(locations)
    target = np.asarray(radii)
    coeff = np.linalg.lstsq(matrix, target, rcond=None)[0]
    errors = abs(matrix @ coeff - target)
    core = errors <= np.quantile(errors, 0.75)
    coeff = np.linalg.lstsq(matrix[core], target[core], rcond=None)[0]
    if planar:
        coeff[:3] = np.linalg.lstsq(matrix[core, :3], target[core], rcond=None)[0]
        coeff[1] = np.clip(coeff[1], -width * 0.55, width * 0.55)
        coeff[2] = np.clip(coeff[2], -height * 0.34, height * 0.34)
        coeff[3:] = 0.0
    if clear:
        coeff[0] += min(0.0, float((target - matrix @ coeff).min())) - clear

    def evaluate(x, z):
        u, v = (x - cx) / width, (z - cz) / height
        return float(coeff @ (1, u, v, u * u, v * v, u * v))

    return evaluate


def brow_patches(head, centers, character):
    tree = surface_tree(head.data)
    result = []
    for x, eye_z in centers:
        vertices, faces = [], []
        z = eye_z + 0.100
        span = 0.044 if character != "man1" else 0.038
        surface = face_depth_fit(tree, x, z, span + 0.007, 0.023, clear=0.004)
        for i in range(25):
            t = i / 12.0 - 1.0
            px = x + t * span
            inner = t if x < 0 else -t
            arch = z - 0.007 + 0.010 * (1.0 - t * t) + 0.003 * inner
            radius = 0.0018 + (0.0124 if character != "man1" else 0.0105) * (1.0 - t * t) ** 0.55
            for u in (-1.0, 0.0, 1.0):
                pz = arch + radius * (u if u > 0 else u * 0.76)
                vertices.append((px, surface(px, pz) - (0.0 if u else 0.0045), pz))
            if i:
                a = (i - 1) * 3
                for band in range(2):
                    j = a + band
                    faces.append((j, j + 3, j + 4, j + 1))
        result.append((vertices, faces, (x, surface(x, z), z)))
    return result


def original_eye_patches(face, eyes, centers):
    tree = surface_tree(face.data)
    result = []
    for side, (x, z) in zip((-1, 1), centers):
        part = [vertex for vertex in eyes.data.vertices if vertex.co.x * side > 0.0]
        indices = {vertex.index: index for index, vertex in enumerate(part)}
        surface = face_depth_fit(tree, x, z, 0.028, 0.047, clear=0.0038, planar=True)
        points = [(vertex.co.x, surface(vertex.co.x, vertex.co.z), vertex.co.z) for vertex in part]
        faces = [tuple(indices[i] for i in face.vertices) for face in eyes.data.polygons if all(i in indices for i in face.vertices)]
        result.append((points, faces, (x, surface(x, z), z)))
    return result


def curlier_eye_patches(head, centers):
    face = surface_tree(head.data)
    scarf = surface_tree(bpy.data.objects["Bandana"].data)
    spacing = sum(abs(x) for x, _ in centers) * 0.5
    z = sum(z for _, z in centers) * 0.5 + 0.003
    width, height = 0.0235, 0.0430
    result, fit_scarf = [], []
    for x in (-spacing, spacing):
        surface = face_depth_fit(face, x, z, width + 0.002, height + 0.004, clear=0.005, planar=True)
        vertices = [(x, surface(x, z) - 0.0025, z)]
        faces = []
        count = 40
        for ring, scale in enumerate((0.26, 0.50, 0.73, 0.88, 1.0)):
            start = len(vertices)
            for i in range(count):
                angle = i * math.tau / count
                px = x + math.cos(angle) * width * scale
                pz = z + math.sin(angle) * height * scale
                depth = surface(px, pz) - 0.0025 * (1.0 - scale * scale)
                cloth = face_surface(scarf, px, pz)
                if cloth is not None and scale > 0.50:
                    fit_scarf.append((px, pz, min(0.032, max(0.0, cloth.y - depth + 0.003))))
                vertices.append((px, depth, pz))
            for i in range(count):
                j = (i + 1) % count
                faces.append((0, start + i, start + j) if ring == 0 else
                             (start - count + i, start + i, start + j, start - count + j))
        result.append((vertices, faces, (x, surface(x, z), z)))
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or not obj.name.startswith("Bandana"):
            continue
        for vertex in obj.data.vertices:
            px, py, pz = vertex.co
            if py > -0.14 or abs(px) > 0.136 or not z - 0.087 < pz < z + 0.012:
                continue
            advance = max((depth * (1.0 - smoothstep(0.005, 0.052, math.hypot(px - sx, pz - sz)))
                           for sx, sz, depth in fit_scarf), default=0.0)
            vertex.co.y -= advance
        obj.data.update()
    return result


def rig_face_details(rig, eyes, eye_shapes, brow_shapes, character):
    material = eyes.data.materials[0]
    bpy.data.objects.remove(eyes, do_unlink=True)
    brow_material = matte("Explorer brow color", BROW_COLORS[character])
    details = [
        (f"{kind}.{side}", shape, ink)
        for kind, shapes, ink in (("eye", eye_shapes, material), ("brow", brow_shapes, brow_material))
        for side, shape in zip(("R", "L"), shapes)
    ]
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (_, _, pivot), _ in details:
        bone = rig.data.edit_bones.new(name)
        bone.head = Vector(pivot)
        bone.tail = bone.head + Vector((0.0, 0.0, 0.03))
        bone.parent = rig.data.edit_bones["head"]
    bpy.ops.object.mode_set(mode="OBJECT")
    for name, (vertices, faces, _), ink in details:
        mesh = bpy.data.meshes.new(f"Explorer {name}")
        mesh.from_pydata(vertices, [], faces)
        mesh.update()
        for face in mesh.polygons:
            face.use_smooth = True
        obj = bpy.data.objects.new(f"Explorer_{name}", mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = rig
        obj.vertex_groups.new(name=name).add(list(range(len(vertices))), 1.0, "REPLACE")
        obj.modifiers.new("Armature", "ARMATURE").object = rig
        mesh.materials.append(ink)


def polish_hair_surface(head, hair, neck, character):
    mesh = hair.data
    lookup = KDTree(len(mesh.vertices))
    rest = [v.co.copy() for v in mesh.vertices]
    for index, point in enumerate(rest):
        lookup.insert(point, index)
    lookup.balance()
    join = KDTree(len(head.data.vertices))
    for vertex in head.data.vertices:
        join.insert(vertex.co, vertex.index)
    join.balance()
    root = Vector((0.0, 0.025, neck + 0.21))
    for vertex in mesh.vertices:
        point = rest[vertex.index]
        radial = (point - root).normalized()
        margin = join.find(point)[2]
        neighbors = lookup.find_range(point, 0.024)
        tangents = []
        relief = []
        for other, _, distance in neighbors:
            if 0.006 < distance < 0.024:
                delta = other - point
                outward = delta.dot(radial)
                if abs(outward) < 0.010:
                    tangents.append((delta - radial * outward).normalized())
                    relief.append(outward)
        if len(relief) >= 5 and (sum(tangents, Vector()) / len(tangents)).length < 0.41:
            height = float(np.median(relief))
            correction = max(-0.0024, min(0.0032, height * 0.64))
            vertex.co += radial * correction * smoothstep(0.002, 0.014, margin)
        if character == "man3":
            x, y, z = point
            forward = smoothstep(0.055, 0.23, -y)
            crown = smoothstep(neck + 0.24, neck + 0.42, z)
            shape = crown * smoothstep(0.009, 0.060, margin)
            tuft = math.exp(-((x + 0.041 + y * 0.18) / 0.086) ** 2) * forward
            vertex.co.x += shape * (-0.043 * tuft - 0.12 * x)
            vertex.co.z += shape * (-0.037 + 0.087 * tuft)
            vertex.co.y += shape * (0.044 - 0.082 * tuft) * forward
    mesh.update()


def main():
    character, filename = sys.argv[sys.argv.index("--") + 1:]
    body = bpy.data.objects["Explorer"]
    rig = bpy.data.objects["Rig"]
    neck = rig.data.bones["head"].head_local.z
    skin = [bpy.data.objects[name] for name in SKIN_NAMES if name in bpy.data.objects]
    revision = body.get("surface_finish_revision", 0)
    if revision not in (0, SURFACE_REVISION):
        raise RuntimeError("Use the original wardrobe source containing the original head and atlas")
    if not revision:
        eyes = bpy.data.objects["Explorer_eyes"]
        eye_level = sum(vertex.co.z for vertex in eyes.data.vertices) / len(eyes.data.vertices)
        hairline = sample_original_hair(body, neck, eye_level, character)
        copy_head(body, neck, hairline)
        sleeve_insert = bpy.data.objects.get("Explorer_under_long_sleeves")
        if sleeve_insert:
            skin.remove(sleeve_insert)
            join_visible_arm_surface(body, sleeve_insert)
        arms = preserve_arms(body, rig)
        rebuild_character_arms(rig, arms)
        for obj in skin:
            soften(obj.data, 0.021, (0.56, 0.43) * 8 + (-0.22, 0.42))
        for name in CLOTH_NAMES:
            obj = bpy.data.objects.get(name)
            if obj:
                soften(obj.data, 0.013, (0.50, 0.40, -0.18) * 3, protect_material_seams=True)
        rebuild_scan_shell(body, neck)
        for obj in skin:
            round_scan_dents(obj.data, neck)
        facet_body(body, neck)
        skin_material([obj.data for obj in [*skin, *arms.values()]], neck, SKIN_COLORS[character])
    if revision < SURFACE_REVISION:
        head = bpy.data.objects["Explorer_head"]
        hair = bpy.data.objects["Explorer_hair"]
        eyes = bpy.data.objects["Explorer_eyes"]
        centers = eye_centers(eyes)
        clean_face_atlas(head, hair, centers, character)
        repair_facial_skin(head, centers)
        brows = brow_patches(head, centers, character)
        eye_shapes = curlier_eye_patches(head, centers) if character == "man4" else original_eye_patches(head, eyes, centers)
        rig_face_details(rig, eyes, eye_shapes, brows, character)
        polish_hair_surface(head, hair, neck, character)
        body["surface_finish_revision"] = SURFACE_REVISION
    for obj in [*skin, *(bpy.data.objects[name] for name in CLOTH_NAMES if name in bpy.data.objects)]:
        if obj.data.validate(verbose=False, clean_customdata=False):
            print(f"Repaired invalid mesh data on {obj.name}")
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(Path(filename).resolve()))


if __name__ == "__main__":
    main()
