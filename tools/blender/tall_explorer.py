"""Build the tall explorer from the cleaned man3 body and its existing armature."""
import os
import sys

import bpy
from mathutils import Vector

body = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
hip = rig.data.bones["thigh.L"].head_local.z
ankle = rig.data.bones["foot.L"].head_local.z
neck = rig.data.bones["head"].head_local.z
shoulder = abs(rig.data.bones["upper_arm.L"].head_local.x)

def clamp(value):
    return max(0.0, min(1.0, value))

def ease(value):
    value = clamp(value)
    return value * value * (3.0 - 2.0 * value)

def proportion(point):
    p = point.copy()
    # Feet and hands remain recognisably toy-like. Most of the height is in
    # the inseam, with a smaller gain between the hips and the shoulders.
    p.z += 0.242 * clamp((point.z - ankle) / (hip - ankle))
    p.z += 0.076 * clamp((point.z - hip) / (neck - hip))
    shoulder_width = 1.0 - ease((abs(point.x) - shoulder) / (shoulder + 0.16))
    torso = ease((point.z - ankle - 0.06) / 0.16) * (1.0 - ease((point.z - neck + 0.07) / 0.105))
    p.x *= 1.0 - 0.10 * shoulder_width * torso
    return p

for obj in list(bpy.context.scene.objects):
    if obj.type == "MESH" and obj != body:
        bpy.data.objects.remove(obj, do_unlink=True)
for vertex in body.data.vertices:
    vertex.co = proportion(vertex.co)
body.data.update()

bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
before = {bone.name: (proportion(bone.head), proportion(bone.tail), bone.z_axis.copy(), bone.use_connect)
          for bone in rig.data.edit_bones}
for bone in rig.data.edit_bones:
    bone.use_connect = False
for name, (head, tail, roll, connected) in before.items():
    bone = rig.data.edit_bones[name]
    bone.head = head
    bone.tail = tail
    bone.align_roll(roll)
    bone.use_connect = connected
bpy.ops.object.mode_set(mode="OBJECT")
assert len(rig.data.bones) == 47
print("Tall body:", round(max(v.co.z for v in body.data.vertices),3), "m in Blender")
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(sys.argv[sys.argv.index("--")+1]))
