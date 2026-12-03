"""Build articulated, faceted hands and forearms around the explorer's existing rig."""

import bmesh
import bpy
import numpy as np
from mathutils import Vector


SOURCE_FINGERS = ("index", "middle", "ring", "pinky")
VISIBLE_FINGERS = ("index", "middle", "pinky")
UP = Vector((0, 0, 1))
PINKY_RISE = 0.012
DIGIT_PROFILE = (
    (1.0, 0.40), (0.97, 0.64), (0.84, 0.87), (0.62, 1.0),
    (-0.62, 1.0), (-0.84, 0.87), (-0.97, 0.64), (-1.0, 0.40),
    (-1.0, -0.40), (-0.97, -0.64), (-0.84, -0.87), (-0.62, -1.0),
    (0.62, -1.0), (0.84, -0.87), (0.97, -0.64), (1.0, -0.40),
)


def ease(low, high, value):
    t = max(0.0, min(1.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def digit_name(digit, segment, side):
    return f"{digit}.{segment:02d}.{side}"


def thumb_direction(side):
    return 1.0 if side == "L" else -1.0


def finish_arm_shading(mesh):
    for face in mesh.polygons:
        face.use_smooth = True
    for edge in mesh.edges:
        edge.use_edge_sharp = False
    mesh.update()


def pinky_slope(side, fraction):
    away_from_thumb = fraction if thumb_direction(side) < 0.0 else 1.0 - fraction
    return ease(0.42, 0.833, away_from_thumb)


def source_section(scan, level, band, coverage):
    distance = np.abs(scan[:, 1] - level)
    points = scan[distance < band]
    if len(points) < 16:
        points = scan[np.argsort(distance)[:36]]
    low, high = np.quantile(points[:, (0, 2)], (coverage, 1.0 - coverage), axis=0)
    return float(low[0]), float(high[0]), float((low[1] + high[1]) * 0.5), float((high[1] - low[1]) * 0.5)


def hand_plan(rig, arm, side):
    frame = rig.data.bones[f"hand.{side}"].matrix_local.copy()
    local = frame.inverted()
    scan = np.asarray([tuple(local @ v.co) for v in arm.data.vertices])
    fingers = {}
    for digit in SOURCE_FINGERS:
        bones = [rig.data.bones[digit_name(digit, i, side)] for i in (1, 2, 3)]
        chain = [local @ bone.head_local for bone in bones] + [local @ bones[-1].tail_local]
        length = chain[-1].y - chain[0].y
        scale = max(1.0, 0.058 / length)
        for index, point in enumerate(chain[1:], 1):
            point.y = chain[0].y + (point.y - chain[0].y) * scale
            point.z -= (index / 3.0) ** 2 * 0.008
        fingers[digit] = chain
    roots = sorted((chain[0] for chain in fingers.values()), key=lambda point: point.x)
    old_palm_y = sum(p.y for p in roots) * 0.25
    previous_palm_y = max(0.056, old_palm_y)
    palm_y = previous_palm_y + 0.009
    # Trace cross-sections of the source palm instead of deriving its width
    # from the old finger joints, which sit inside the original silhouette.
    palm_sections = [(fraction * palm_y + (0.006 if fraction == 1.0 else 0.0),
                      *source_section(scan, fraction * old_palm_y, 0.012, 0.018))
                     for fraction in (0.01, 0.32, 0.44, 0.56, 0.66, 0.76, 0.85, 0.93, 1.0)]
    # The scan can change depth abruptly in the last few slices of the palm.
    # Continue the palm plane up to the finger sockets without those steps.
    guide_start, guide_end = palm_sections[3], palm_sections[-1]
    for i in range(4, len(palm_sections) - 1):
        y = palm_sections[i][0]
        amount = (y - guide_start[0]) / (guide_end[0] - guide_start[0])
        palm_sections[i] = (y, *(a + (b - a) * amount for a, b in zip(guide_start[1:], guide_end[1:])))
    _, left, right, palm_z, _ = palm_sections[-1]
    # Redistribute the two central source lanes into one broad cartoon finger.
    # The unused ring chain stays on the rig for compatible animation clips.
    middle, ring = fingers["middle"], fingers["ring"]
    fingers["middle"] = [Vector(((a.x + b.x) * 0.5, a.y, (a.z + b.z) * 0.5)) for a, b in zip(middle, ring)]
    fingers = {digit: fingers[digit] for digit in VISIBLE_FINGERS}
    sign = thumb_direction(side)
    ordered = ("pinky", "middle", "index") if sign > 0 else VISIBLE_FINGERS
    width = right - left
    lanes = (0.167, 0.50, 0.833)
    gap = max(0.0019, width * 0.009)
    step = width * (lanes[1] - lanes[0])
    thickness = {"index": 0.998, "middle": 1.0, "pinky": 0.96}
    spans = []
    for digit, lane in zip(ordered, lanes):
        chain = fingers[digit]
        target = Vector((left + lane * width, palm_y - PINKY_RISE * pinky_slope(side, lane), palm_z))
        root = chain[0].copy()
        for point in chain:
            offset = point - root
            point.x = target.x - offset.x * 0.30
            point.y = target.y + offset.y
            point.z = target.z + offset.z
        spans.append((target.x, (step - gap) * 0.5 * thickness[digit]))
    _, thumb_left, thumb_right, thumb_z, _ = palm_sections[1]
    edge = thumb_left if sign < 0.0 else thumb_right
    source_tip = local @ rig.data.bones[digit_name("thumb", 2, side)].tail_local
    width_outside = max(0.029, min(0.043, abs(source_tip.x) - abs(edge) + 0.009)) + 0.015
    thumb = [
        Vector((edge - sign * 0.013, previous_palm_y * 0.11, thumb_z - 0.006)),
        Vector((edge + sign * width_outside * 0.51, previous_palm_y * 0.30, thumb_z - 0.022)),
        Vector((edge + sign * width_outside, previous_palm_y * 0.53 + 0.001, thumb_z - 0.035)),
    ]
    fingers["thumb"] = thumb
    return frame, scan, fingers, ordered, spans, palm_sections


def build_arm(rig, arm, side, plan):
    frame, scan, fingers, ordered, spans, palm_sections = plan
    _, left, right, _, _ = palm_sections[-1]
    hand = f"hand.{side}"
    wrist = f"forearm.{side}"
    upper_arm = f"upper_arm.{side}"
    elbow = (frame.inverted() @ rig.data.bones[wrist].head_local).y
    vertices, polygons, binding = [], [], []
    cuts = [left, *(x for center, radius in spans for x in (center - radius, center + radius)), right]
    across = [(x - left) / (right - left) for x in cuts]

    def add(point, weights):
        vertices.append(tuple(frame @ Vector(point)))
        binding.append(weights)
        return len(vertices) - 1

    def section(y, lo, hi, middle, depth, weights, rise=0.0, crown=0.0):
        top, bottom = [], []
        for fraction in across:
            x = lo + (hi - lo) * fraction
            bevel = 0.55 + 0.45 * min(1.0, 7.0 * min(fraction, 1.0 - fraction))
            height = y - rise * pinky_slope(side, fraction)
            arch = crown * (1.0 - (2.0 * fraction - 1.0) ** 2)
            top.append(add((x, height, middle + depth * bevel + arch), weights))
            bottom.append(add((x, height, middle - depth * bevel - arch * 0.40), weights))
        return top, bottom

    proximal = float(np.quantile(scan[:, 1], 0.005))
    wrist_y = -0.017
    wrist_left, wrist_right, wrist_z, wrist_depth = source_section(scan, wrist_y, 0.015, 0.045)
    sections = []
    for ratio in (0.0, 0.19, 0.37, 0.55, 0.71, 0.86):
        y = proximal + (wrist_y - proximal) * ratio
        lo, hi, middle, depth = source_section(scan, y, 0.027, 0.055)
        taper = ease(0.63, 1.0, ratio)
        lo += (wrist_left - lo) * taper
        hi += (wrist_right - hi) * taper
        middle += (wrist_z - middle) * taper
        depth += (wrist_depth - depth) * taper
        elbow_weight = ease(elbow - 0.046, elbow + 0.055, y)
        hand_weight = ease(-0.088, 0.006, y)
        weights = {upper_arm: (1.0 - elbow_weight) * (1.0 - hand_weight),
                   wrist: elbow_weight * (1.0 - hand_weight), hand: hand_weight}
        sections.append(section(y, lo, hi, middle, depth, weights))
    wrist_weight = ease(-0.088, 0.006, wrist_y)
    sections.append(section(wrist_y, wrist_left, wrist_right, wrist_z, wrist_depth,
                            {wrist: 1.0 - wrist_weight, hand: wrist_weight}))
    thumb_row = len(sections) + 1
    slope_start, slope_end = palm_sections[5][0], palm_sections[-1][0]
    for i, profile in enumerate(palm_sections):
        crown = (0.001, 0.003, 0.0045, 0.0057, 0.006, 0.0057, 0.0052, 0.005, 0.005)[i]
        rise = PINKY_RISE * ease(slope_start, slope_end, profile[0])
        sections.append(section(*profile, {hand: 1.0}, rise, crown))
    thumb_socket = None
    segment_count = len(across) - 1
    for j in range(segment_count):
        top, bottom = sections[0]
        polygons.append((top[j], top[j + 1], bottom[j + 1], bottom[j]))
    for i, ((top, bottom), (after_top, after_bottom)) in enumerate(zip(sections, sections[1:]), 1):
        for j in range(segment_count):
            polygons.append((top[j], after_top[j], after_top[j + 1], top[j + 1]))
            polygons.append((bottom[j + 1], after_bottom[j + 1], after_bottom[j], bottom[j]))
        for index in (0, segment_count):
            socket = (top[index], after_top[index], after_bottom[index], bottom[index])
            if i == thumb_row and index == (0 if thumb_direction(side) < 0 else segment_count):
                thumb_socket = socket
            else:
                polygons.append(socket)

    def attach(digit, socket, radius, thickness, support=None):
        chain = fingers[digit]
        keys = [digit_name(digit, i + 1, side) for i in range(len(chain) - 1)]
        to_local = frame.inverted()
        around = [to_local @ Vector(vertices[i]) for i in socket]
        origin = sum(around, Vector()) / 4.0
        slopes = (0.0,) * 4
        if support:
            base = [to_local @ Vector(vertices[i]) for i in support]
            slopes = tuple(max(-0.72, min(0.72, (a.z - b.z) / max(0.003, a.y - b.y)))
                           for a, b in zip(around, base))
        centers = [
            (origin.lerp(chain[1], 0.18), 0.98, {keys[0]: 0.39, hand: 0.61}),
            (origin.lerp(chain[1], 0.51), 0.98, {keys[0]: 0.76, hand: 0.24}),
        ]
        for i in range(1, len(chain) - 1):
            shoulder = chain[i - 1].lerp(chain[i], 0.82)
            if i == len(chain) - 2:
                pad = centers[-1][0].lerp(shoulder, 0.51)
                centers.append((pad, 0.99 - 0.025 * (i - 1), {keys[i - 1]: 1.0}))
            centers.append((shoulder, 0.97 - 0.035 * (i - 1),
                            {keys[i - 1]: 0.83, keys[i]: 0.17}))
            centers.append((chain[i], 0.98 - 0.035 * (i - 1), {keys[i - 1]: 0.50, keys[i]: 0.50}))
            centers.append((chain[i].lerp(chain[i + 1], 0.21), 0.97 - 0.035 * (i - 1),
                            {keys[i - 1]: 0.12, keys[i]: 0.88}))
        centers.append((chain[-2].lerp(chain[-1], 0.77), 0.92, {keys[-1]: 1.0}))
        centers.append((chain[-2].lerp(chain[-1], 0.93), 0.86, {keys[-1]: 1.0}))
        centers.append((chain[-1], 0.79, {keys[-1]: 1.0}))
        previous = None
        order = None
        for k, (center, scale, weights) in enumerate(centers):
            start = origin if k == 0 else centers[k - 1][0]
            end = centers[min(k + 1, len(centers) - 1)][0]
            axis = (end - start).normalized()
            cross = axis.cross(UP).normalized()
            if cross.length_squared < 0.05:
                cross = Vector((1, 0, 0))
            vertical = cross.cross(axis).normalized()
            ring = [center + scale * (radius * x * cross + thickness * z * vertical)
                    for x, z in DIGIT_PROFILE]
            sides = len(DIGIT_PROFILE)
            per_corner = sides // 4
            if order is None:
                candidates = [[(j + direction * q) % sides for q in range(sides)]
                              for j in range(sides) for direction in (1, -1)]
                order = min(candidates, key=lambda candidate: sum(
                    (ring[candidate[per_corner * i]] - p).length_squared for i, p in enumerate(around)
                ))
            if k < 2:
                blend = (0.16, 0.58)[k]
                depth_blend = (0.09, 0.43)[k]
                loop = []
                for i, index in enumerate(order):
                    corner, offset = divmod(i, per_corner)
                    next_corner = (corner + 1) % 4
                    fraction = offset / per_corner
                    start_corner = around[corner]
                    end_corner = around[next_corner]
                    shoulder = start_corner.lerp(end_corner, fraction) + (center - origin)
                    slope = slopes[corner] + (slopes[next_corner] - slopes[corner]) * fraction
                    shoulder.z += slope * (center.y - origin.y)
                    point = shoulder.lerp(ring[index], blend)
                    point.z = shoulder.z + (ring[index].z - shoulder.z) * depth_blend
                    loop.append(add(point, weights))
            else:
                loop = [add(ring[i], weights) for i in order]
            if previous is None:
                for i in range(4):
                    j = (i + 1) % 4
                    arc = [loop[(per_corner * i + q) % sides] for q in range(per_corner, -1, -1)]
                    polygons.append((socket[i], socket[j], *arc))
            else:
                for i in range(sides):
                    j = (i + 1) % sides
                    polygons.append((previous[i], previous[j], loop[j], loop[i]))
            previous = loop
        polygons.append(tuple(previous))

    top, bottom = sections[-1]
    before_top, before_bottom = sections[-2]
    for j in range(segment_count):
        socket = (top[j], top[j + 1], bottom[j + 1], bottom[j])
        if j % 2 == 1:
            digit = ordered[j // 2]
            radius = spans[j // 2][1]
            support = (before_top[j], before_top[j + 1], before_bottom[j + 1], before_bottom[j])
            attach(digit, socket, radius, radius * 1.25, support)
        else:
            polygons.append(socket)
    attach("thumb", thumb_socket, (right - left) * 0.201, (right - left) * 0.213)

    old = arm.data
    mesh = bpy.data.meshes.new(f"Explorer faceted arm {side}")
    mesh.from_pydata(vertices, [], polygons)
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(geometry, faces=list(geometry.faces))
    open_edges = sum(not edge.is_manifold for edge in geometry.edges)
    if open_edges:
        raise RuntimeError(f"{side} hand contains {open_edges} open edges")
    geometry.to_mesh(mesh)
    geometry.free()
    finish_arm_shading(mesh)
    arm.data = mesh
    for name in sorted({key for row in binding for key in row}):
        if name not in arm.vertex_groups:
            arm.vertex_groups.new(name=name)
    for i, weights in enumerate(binding):
        for name, weight in weights.items():
            if weight > 0.0001:
                arm.vertex_groups[name].add([i], weight, "REPLACE")
    bpy.data.meshes.remove(old)
    print(f"{side}: source palm width {(right - left) * 100:.1f} cm, {len(mesh.polygons)} closed faces")


def rebuild_character_arms(rig, arms):
    plans = {side: hand_plan(rig, arm, side) for side, arm in arms.items()}
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    try:
        for side, (frame, _, fingers, _, _, _) in plans.items():
            for digit, chain in fingers.items():
                for i, (head, tail) in enumerate(zip(chain, chain[1:]), 1):
                    bone = rig.data.edit_bones[digit_name(digit, i, side)]
                    bone.use_connect = False
                    bone.head = frame @ head
                    bone.tail = frame @ tail
                    bone.align_roll(frame.to_3x3() @ UP)
                    bone.use_connect = i > 1
    finally:
        bpy.ops.object.mode_set(mode="OBJECT")
    for side, arm in arms.items():
        build_arm(rig, arm, side, plans[side])
