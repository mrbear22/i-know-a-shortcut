"""Refine the explorer's rest silhouette while preserving the existing skin binding.

blender -b INPUT.blend --python-exit-code 1 -P tools/blender/refine_explorer_body.py -- OUTPUT.blend man1
"""
import os
import sys

import bmesh
import bpy

out, character = sys.argv[sys.argv.index("--") + 1:]
body = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
bones = rig.data.bones

# Each silhouette keeps its own torso, head and limb proportions.
head_width, head_depth, forearm_scale, hand_scale, leg_gain = {
    "man1": (1.16, 1.09, 0.83, 0.87, 0.046),
    "man3": (1.17, 1.10, 0.84, 0.88, 0.038),
    "man4": (1.13, 1.08, 0.86, 0.88, 0.032),
    "man5": (1.07, 1.05, 0.90, 0.91, 0.018),
}[character]
head = bones["head"].head_local
neck = head.z
hip = bones["hips"].head_local.z
ankle = min(bones["foot.L"].head_local.z, bones["foot.R"].head_local.z)
elbow = {side: bones[f"forearm.{side}"].head_local.copy() for side in ("L", "R")}
wrist = {side: bones[f"hand.{side}"].head_local.copy() for side in ("L", "R")}
crown = max(vertex.co.z for vertex in body.data.vertices)
arm_end = min(abs(wrist["L"].x), abs(wrist["R"].x))


def ease(start, end, value):
    unit = min(1.0, max(0.0, (value - start) / (end - start)))
    return unit * unit * (3.0 - 2.0 * unit)


def sculpt(point):
    posed = point.copy()
    # Keep the soles planted while opening the inseam and retaining the shoulder height.
    posed.z += leg_gain * ease(ankle, hip, point.z) * (1.0 - ease(hip, neck, point.z))
    head_amount = ease(neck - 0.04, neck + (crown - neck) * 0.45, point.z)
    posed.x = head.x + (posed.x - head.x) * (1.0 + (head_width - 1.0) * head_amount)
    posed.y = head.y + (posed.y - head.y) * (1.0 + (head_depth - 1.0) * head_amount)
    posed.z += head_height_gain(point.z) * head_amount

    side = "L" if point.x > 0 else "R"
    outer = abs(point.x)
    forearm = abs(elbow[side].x)
    palm = abs(wrist[side].x)
    shorten = min(max(0.0, outer - forearm), palm - forearm) * (1.0 - forearm_scale)
    shorten += max(0.0, outer - palm) * (1.0 - hand_scale)
    posed.x -= shorten if side == "L" else -shorten
    # The original hand is narrow in depth and long in the palm; round that section.
    hand_amount = ease(palm - 0.04, palm + 0.055, outer)
    posed.y += (point.y - wrist[side].y) * (0.14 * hand_amount)
    return posed


def head_height_gain(z):
    return max(0.0, z - neck) * (head_width - 1.0) * 0.44


def soften_scan(mesh):
    surface = bmesh.new()
    surface.from_mesh(mesh)
    originals = {vertex: vertex.co.copy() for vertex in surface.verts}
    for weight in (0.42, 0.32, 0.24):
        changes = {}
        for vertex in surface.verts:
            point = originals[vertex]
            hands = abs(point.x) > arm_end - 0.025
            visible_legs = ankle + 0.035 < point.z < hip - 0.04
            if not (hands or visible_legs) or vertex.is_boundary or len(vertex.link_edges) < 3:
                continue
            neighbors = [edge.other_vert(vertex).co for edge in vertex.link_edges]
            center = sum(neighbors[1:], neighbors[0].copy()) / len(neighbors)
            delta = vertex.co.lerp(center, weight) - point
            limit = 0.007 if hands else 0.004
            changes[vertex] = point + (delta.normalized() * limit if delta.length > limit else delta)
        for vertex, point in changes.items():
            vertex.co = point
    for face in surface.faces:
        face.smooth = True
    surface.to_mesh(mesh)
    surface.free()
    if mesh.has_custom_normals:
        mesh.normals_split_custom_set([(0, 0, 0)] * len(mesh.loops))


# Apply the rest-space deformation to every garment and accessory alongside the skin.
for obj in bpy.context.scene.objects:
    if obj.type != "MESH":
        continue
    to_rig = rig.matrix_world.inverted() @ obj.matrix_world
    to_local = to_rig.inverted()
    for vertex in obj.data.vertices:
        vertex.co = to_local @ sculpt(to_rig @ vertex.co)
    if obj.name.startswith("Explorer") and obj.name != "Explorer_eyes":
        soften_scan(obj.data)
    obj.data.update()

bpy.context.view_layer.objects.active = rig
rig.hide_set(False)
bpy.ops.object.mode_set(mode="EDIT")
rest = {bone.name: (sculpt(bone.head), sculpt(bone.tail), bone.z_axis.copy(), bone.use_connect)
        for bone in rig.data.edit_bones}
for bone in rig.data.edit_bones:
    bone.use_connect = False
for name, (start, end, roll, connected) in rest.items():
    bone = rig.data.edit_bones[name]
    bone.head, bone.tail = start, end
    bone.align_roll(roll)
    bone.use_connect = connected
bpy.ops.object.mode_set(mode="OBJECT")
assert len(rig.data.bones) == 47
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
