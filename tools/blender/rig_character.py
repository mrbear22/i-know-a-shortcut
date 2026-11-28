"""Blender: turn an image-to-3D GLB into a light, rigged game character.

blender -b -P tools/blender/rig_character.py -- in.glb out.glb [--faces 30000] [--turn 0] [--height 1.45]

1. import + join meshes, apply transforms
2. decimate to ~N faces (keeps the baked texture/vertex colours)
3. scale to the target height, feet at origin; optional yaw turn so the face looks -Y (glTF -> Godot -Z)
4. build a simple chunky-toy armature from bounding-box proportions
   (root, hips, spine, head, arm.L/R, hand.L/R, leg.L/R)
5. skin by distance-to-bone (robust on fused AI meshes where bone heat fails)
6. export GLB
"""
import sys
import math
import bpy
import bmesh
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, DST = argv[0], argv[1]
opts = {"--faces": 30000, "--turn": 0.0, "--height": 1.45}
for i, a in enumerate(argv):
    if a in opts and i + 1 < len(argv):
        opts[a] = type(opts[a])(argv[i + 1])

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for o in meshes:
    mw = o.matrix_world.copy()
    o.parent = None
    o.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.view_layer.objects.active
obj.name = "Explorer"
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# --- decimate
faces = len(obj.data.polygons)
target = opts["--faces"]
if faces > target:
    mod = obj.modifiers.new("dec", "DECIMATE")
    mod.ratio = target / faces
    bpy.ops.object.modifier_apply(modifier=mod.name)
print("faces", faces, "->", len(obj.data.polygons))

# --- normalise size/orientation: Z up in Blender
if opts["--turn"]:
    obj.rotation_euler = (0, 0, math.radians(opts["--turn"]))
    bpy.ops.object.transform_apply(rotation=True)
vs = [obj.matrix_world @ v.co for v in obj.data.vertices]
mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
s = opts["--height"] / (mx.z - mn.z)
centre = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
for v in obj.data.vertices:
    v.co = (v.co - centre) * s
obj.data.update()
bpy.ops.object.shade_smooth()
W = (mx.x - mn.x) * s
H = opts["--height"]
print("size", W, (mx.y - mn.y) * s, H)

# --- armature (proportions of a chunky toy: head ~45% of height)
arm_data = bpy.data.armatures.new("Rig")
rig = bpy.data.objects.new("Rig", arm_data)
bpy.context.scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = arm_data.edit_bones

def bone(name, head, tail, parent=None):
    b = eb.new(name)
    b.head = Vector(head)
    b.tail = Vector(tail)
    if parent:
        b.parent = eb[parent]
    return b

sx = W * 0.5
bone("root", (0, 0, 0), (0, 0, 0.1 * H))
bone("hips", (0, 0, 0.27 * H), (0, 0, 0.36 * H), "root")
bone("spine", (0, 0, 0.36 * H), (0, 0, 0.55 * H), "hips")
bone("head", (0, 0, 0.55 * H), (0, 0, 0.98 * H), "spine")
for side, k in (("L", 1), ("R", -1)):
    bone("arm." + side, (k * sx * 0.62, 0, 0.5 * H), (k * sx * 0.8, 0, 0.32 * H), "spine")
    bone("hand." + side, (k * sx * 0.8, 0, 0.32 * H), (k * sx * 0.84, 0, 0.24 * H), "arm." + side)
    bone("leg." + side, (k * sx * 0.3, 0, 0.27 * H), (k * sx * 0.3, 0, 0.02 * H), "hips")
bpy.ops.object.mode_set(mode="OBJECT")

# --- distance skinning
bones = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in arm_data.bones if b.name != "root"}
groups = {n: obj.vertex_groups.new(name=n) for n in bones}

def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length

for v in obj.data.vertices:
    p = v.co
    ws = {}
    for n, (a, b) in bones.items():
        d = seg_dist(p, a, b)
        # region bias: things clearly above the neck belong to the head, below the hips to legs
        if n == "head" and p.z > 0.6 * H:
            d *= 0.2
        if n.startswith("leg") and p.z < 0.2 * H:
            d *= 0.3
        if n.startswith("leg") and p.z > 0.32 * H:
            d *= 4.0
        if (n.startswith("arm") or n.startswith("hand")) and abs(p.x) < sx * 0.45:
            d *= 3.0
        ws[n] = 1.0 / max(d, 0.01) ** 4
    top = sorted(ws.items(), key=lambda kv: -kv[1])[:2]
    tot = sum(w for _, w in top)
    for n, w in top:
        groups[n].add([v.index], w / tot, "REPLACE")

obj.parent = rig
mod = obj.modifiers.new("Rig", "ARMATURE")
mod.object = rig

# game-sized textures
for img in bpy.data.images:
    if img.size[0] > 1024:
        img.scale(1024, 1024)
        img.pack()

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=DST, export_format="GLB", export_skins=True, export_yup=True)
print("EXPORTED", DST)
