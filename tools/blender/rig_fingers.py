"""Add weighted finger chains to the existing expedition character rig.

blender -b CHARACTER.blend --python-exit-code 1 -P rig_fingers.py -- OUTPUT.blend
The source mesh, armature transforms, wardrobe, and all other weights are preserved.
"""
import math
import os
import sys

import bpy
from mathutils import Vector


FINGERS = ("index", "middle", "ring", "pinky")
SIDES = ("L", "R")


def quantile(values, ratio):
    ordered = sorted(values)
    return ordered[round((len(ordered) - 1) * ratio)]


def smooth(lo, hi, value):
    x = max(0.0, min(1.0, (value - lo) / (hi - lo)))
    return x * x * (3.0 - 2.0 * x)


def get_hands(rig, mesh):
    result = {}
    for side in SIDES:
        hand = rig.data.bones["hand." + side]
        group = mesh.vertex_groups[hand.name]
        to_hand = hand.matrix_local.inverted() @ rig.matrix_world.inverted() @ mesh.matrix_world
        selected = []
        for vertex in mesh.data.vertices:
            for slot in vertex.groups:
                if slot.group == group.index and slot.weight > 0.001:
                    selected.append((vertex.index, to_hand @ vertex.co, slot.weight))
                    break
        palm = [p for _, p, weight in selected if p.y > 0 and weight >= 0.68]
        if len(palm) < 40:
            raise RuntimeError(f"{hand.name}: insufficient weighted palm vertices")
        result[side] = hand.matrix_local.copy(), selected, palm
    return result


def layout(points, side):
    # Use the distal cross section to size the fingers. The earlier, wider
    # cross section includes the palm and the fused thumb silhouette.
    tip = quantile([p.y for p in points], 0.97)
    distal = [p for p in points if p.y > tip * 0.70]
    palm = [p for p in points if tip * 0.19 < p.y < tip * 0.65]
    left = quantile([p.x for p in distal], 0.10)
    right = quantile([p.x for p in distal], 0.90)
    center = (left + right) * 0.5
    across = max(right - left, 0.045)
    thickness_center = quantile([p.z for p in distal], 0.50)
    # The mirrored local X axis points to the radial edge on opposite hands.
    radial = -1 if side == "L" else 1
    chains = {}
    for finger, lane, length in zip(FINGERS, (0.39, 0.13, -0.13, -0.39), (0.91, 1.0, 0.94, 0.81)):
        x = center + across * lane * radial
        y = tip * 0.43
        span = tip * length - y
        chains[finger] = [Vector((x + lane * radial * across * phase * 0.14, y + span * phase, thickness_center))
                          for phase in (0.0, 0.44, 0.76, 1.06)]
    base_x = quantile([p.x for p in palm], 0.16 if radial < 0 else 0.84)
    thumb_x = quantile([p.x for p in palm], 0.04 if radial < 0 else 0.96)
    thumb_x = min(thumb_x, base_x - across * 0.31) if radial < 0 else max(thumb_x, base_x + across * 0.31)
    chains["thumb"] = [
        Vector((base_x - radial * across * 0.13, tip * 0.15, thickness_center)),
        Vector((base_x, tip * 0.36, thickness_center - across * 0.12)),
        Vector((thumb_x, tip * 0.57, thickness_center - across * 0.20)),
    ]
    return tip, across, chains


def add_bones(rig, hands, plans):
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    try:
        for side in SIDES:
            hand_frame = hands[side][0]
            for finger, points in plans[side][2].items():
                parent = rig.data.edit_bones["hand." + side]
                for i, (head, tail) in enumerate(zip(points, points[1:]), 1):
                    bone = rig.data.edit_bones.new(f"{finger}.{i:02d}.{side}")
                    bone.head = hand_frame @ head
                    bone.tail = hand_frame @ tail
                    bone.align_roll(hand_frame.to_3x3() @ Vector((0, 0, 1)))
                    bone.parent = parent
                    bone.use_connect = i > 1
                    parent = bone
    finally:
        bpy.ops.object.mode_set(mode="OBJECT")


def segment_weights(p, points, name, side):
    y = p.y
    blend = (points[-1].y - points[0].y) * 0.16
    previous = 1.0
    for i in range(len(points) - 1):
        following = smooth(points[i + 1].y - blend, points[i + 1].y + blend, y) if i + 2 < len(points) else 0.0
        yield f"{name}.{i + 1:02d}.{side}", previous - following
        previous = following


def assign_weights(mesh, selected, side, tip, across, chains):
    groups = mesh.vertex_groups
    hand = groups["hand." + side]
    for finger, points in chains.items():
        for i in range(1, len(points)):
            name = f"{finger}.{i:02d}.{side}"
            if name not in groups:
                groups.new(name=name)
    for index, p, original in selected:
        if original < 0.55 or p.y <= 0:
            continue
        thumb = chains["thumb"]
        radial = -1 if side == "L" else 1
        thumb_zone = smooth(0.0, across * 0.36, radial * (p.x - thumb[0].x))
        thumb_zone *= smooth(tip * 0.10, tip * 0.31, p.y) * (1.0 - smooth(tip * 0.48, tip * 0.72, p.y))
        finger_zone = smooth(tip * 0.38, tip * 0.68, p.y) * (1.0 - thumb_zone)
        if finger_zone + thumb_zone < 0.003:
            continue
        nearest = sorted(FINGERS, key=lambda finger: abs(p.x - chains[finger][1].x))[:2]
        lanes = [math.exp(-((p.x - chains[name][1].x) / (across * 0.20)) ** 2) for name in nearest]
        if sum(lanes) < 1e-8:
            lanes = [1.0, 0.0]
        influences = {}
        for finger, amount in zip(nearest, lanes):
            for name, value in segment_weights(p, chains[finger], finger, side):
                influences[name] = value * finger_zone * amount / sum(lanes)
        for name, value in segment_weights(p, thumb, "thumb", side):
            influences[name] = value * thumb_zone
        # Reserve support for the original forearm and palm before choosing the strongest phalanges.
        slots = sum(g.group != hand.index and g.weight > 0.001 for g in mesh.data.vertices[index].groups)
        active = sorted(influences.items(), key=lambda entry: entry[1], reverse=True)[:max(0, 3 - slots)]
        used = 0.0
        for name, weight in active:
            if weight > 0.001:
                groups[name].add([index], original * weight, "REPLACE")
                used += weight
        hand.add([index], original * max(0.0, 1.0 - used), "REPLACE")


def evaluated_positions(mesh):
    evaluated = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
    result = [v.co.copy() for v in evaluated.data.vertices]
    return result


def verify_deformation(mesh, rig, hands, before):
    bpy.context.view_layer.update()
    rest = evaluated_positions(mesh)
    if max((a - b).length for a, b in zip(rest, before)) > 0.0001:
        raise RuntimeError("Adding the rig changed the neutral mesh")
    for side in SIDES:
        for finger in (*FINGERS, "thumb"):
            for index in range(1, 3 if finger == "thumb" else 4):
                bone = rig.pose.bones[f"{finger}.{index:02d}.{side}"]
                bone.rotation_mode = "XYZ"
                bone.rotation_euler.x = -math.radians(24 if finger == "thumb" else 30)
    bpy.context.view_layer.update()
    closed = evaluated_positions(mesh)
    selected = {index for _, weights, _ in hands.values() for index, _, _ in weights}
    if max(((a - b).length for i, (a, b) in enumerate(zip(rest, closed)) if i not in selected), default=0.0) > 0.0001:
        raise RuntimeError("Fingers deformed vertices outside the original hands")
    for side in SIDES:
        moved = sum((rest[index] - closed[index]).length > 0.003 for index, _, _ in hands[side][1])
        if moved < 50:
            raise RuntimeError(f"Gripping pose failed to deform the {side} hand")
        print(f"{side} hand: {moved} vertices moved during grip verification")
    for bone in rig.pose.bones:
        if bone.name.split(".")[0] in (*FINGERS, "thumb"):
            bone.rotation_euler = (0.0, 0.0, 0.0)
    bpy.context.view_layer.update()


rig = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
mesh = next(obj for obj in bpy.context.scene.objects if obj.type == "MESH" and obj.vertex_groups.get("hand.L"))
out = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
if "index.01.L" not in rig.data.bones:
    before = evaluated_positions(mesh)
    hands = get_hands(rig, mesh)
    plans = {side: layout(hands[side][2], side) for side in SIDES}
    add_bones(rig, hands, plans)
    for side in SIDES:
        assign_weights(mesh, hands[side][1], side, *plans[side])
    verify_deformation(mesh, rig, hands, before)
bpy.ops.wm.save_as_mainfile(filepath=out)
