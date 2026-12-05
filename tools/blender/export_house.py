"""Build the crew's house, the lobby between expeditions, and its editable Blender source.

blender -b --python-exit-code 1 -P tools/blender/export_house.py

One room, 12 x 10 metres and 3 metres high, with the origin on the floor at its centre and
the TV wall toward -Z. Coordinates below are written in Godot's frame (x, up, z) and
converted to Blender's on creation. The wardrobe and fridge come from "Gamer Room" and the
workshop corner (the gear store) from "Stylized Workplace", read from art/lobby/sources/.
The export carries:

* the meshes, one material per surface;
* `*-colonly` boxes that Godot turns into static collision (walls, floor, ceiling, furniture);
* empties the lobby reads: `Spawn`, `TVScreen` (centre of the picture, facing +Z, with its size in the
  `ScreenWidth` and `ScreenHeight` properties), `Spot_<id>` (where a walker stands to use something), `Sign_<id>`
  (where a label goes, facing +Z of the empty) and `Lamp_*` (a warm light).
"""
from math import pi
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
# Downloaded models (CC BY 4.0, see assets/lobby/house.ATTRIBUTION.txt) kept beside the source.
SOURCES = ROOT / "art/lobby/sources"
GAMER_ROOM = SOURCES / "gamer_room.glb"
WORKPLACE = SOURCES / "stylized_workplace.glb"
NAME = "house"
W, D, H = 6.0, 5.0, 3.0   # half width, half depth, height
WALL = 0.2
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def material(name, rgb, roughness=0.8, glow=0.0, metallic=0.0):
    value = bpy.data.materials.new(name)
    value.use_nodes = True
    shader = next(n for n in value.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if glow:
        shader.inputs["Emission Color"].default_value = (*rgb, 1)
        shader.inputs["Emission Strength"].default_value = glow
    return value


FLOOR = material("Floor boards", (0.42, 0.26, 0.14))
SEAM = material("Board seam", (0.24, 0.14, 0.07))
PLASTER = material("Plaster", (0.86, 0.78, 0.62), 0.95)
WAINSCOT = material("Wainscot", (0.36, 0.45, 0.33))
TRIM = material("Trim", (0.30, 0.18, 0.10))
CEILING = material("Ceiling", (0.80, 0.74, 0.62), 0.95)
BEAM = material("Beam", (0.33, 0.21, 0.12))
WOOD = material("Furniture wood", (0.50, 0.32, 0.17), 0.7)
DARK_WOOD = material("Dark wood", (0.24, 0.14, 0.08), 0.7)
FABRIC = material("Sofa fabric", (0.55, 0.22, 0.14), 0.95)
CUSHION = material("Cushion", (0.85, 0.62, 0.25), 0.95)
RUG = [material("Rug red", (0.55, 0.12, 0.10), 0.98), material("Rug cream", (0.88, 0.80, 0.62), 0.98),
       material("Rug teal", (0.12, 0.38, 0.36), 0.98)]
PLASTIC = material("TV plastic", (0.08, 0.08, 0.09), 0.4)
GLASS = material("Window sky", (0.72, 0.88, 0.95), 0.2, glow=1.4)
OUTSIDE = material("Window jungle", (0.30, 0.55, 0.28), 0.9, glow=0.9)
METAL = material("Brass", (0.80, 0.62, 0.25), 0.35, metallic=0.9)
CORK = material("Cork", (0.66, 0.48, 0.28), 0.95)
PAPER = [material("Paper", (0.94, 0.91, 0.80), 0.95), material("Paper pink", (0.96, 0.80, 0.74), 0.95),
         material("Paper green", (0.82, 0.92, 0.74), 0.95)]
GOODS = [material(n, rgb, 0.6) for n, rgb in (
    ("Goods red", (0.75, 0.15, 0.10)), ("Goods yellow", (0.92, 0.70, 0.12)), ("Goods blue", (0.12, 0.30, 0.65)),
    ("Goods green", (0.16, 0.50, 0.22)), ("Goods orange", (0.90, 0.42, 0.08)), ("Goods khaki", (0.45, 0.44, 0.25)))]
SIGN = material("Sign board", (0.78, 0.45, 0.14), 0.7)
LAMP = material("Lamp shade", (1.0, 0.82, 0.52), 0.6, glow=2.0)
LEAF = material("Leaf", (0.18, 0.45, 0.16), 0.8)
POT = material("Clay pot", (0.62, 0.30, 0.16), 0.9)


def _blender(point):
    x, y, z = point
    return (x, -z, y)


def box(name, center, size, surface):
    cx, cy, cz = center
    sx, sy, sz = (s * 0.5 for s in size)
    points = [(cx + dx * sx, cy + dy * sy, cz + dz * sz) for dx in (-1, 1) for dy in (-1, 1) for dz in (-1, 1)]
    # Corner index = 4*ix + 2*iy + iz; faces wound outward in Godot's frame.
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    data = bpy.data.meshes.new(name)
    data.from_pydata([_blender(p) for p in points], [], faces)
    data.validate()
    data.update()
    # Godot (x, y, z) -> Blender (x, -z, y) flips handedness of the listed winding.
    data.flip_normals()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    if surface:
        data.materials.append(surface)
    return obj


def solid(name, center, size):
    # Collision only; Godot builds a static body from the `-colonly` suffix.
    box(f"{name}-colonly", center, size, None)


def marker(name, at, yaw=0.0, **props):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = "ARROWS"
    obj.empty_display_size = 0.3
    obj.location = _blender(at)
    obj.rotation_euler = (0.0, 0.0, yaw)
    for key, value in props.items():
        obj[key] = value
    bpy.context.collection.objects.link(obj)
    return obj


def furniture(name, source, keep, scale, yaw, origin, at, drop=()):
    """Bring meshes from a downloaded model (see SOURCES) into the room.

    `keep` names the nodes to take (None takes all but `drop`); a node is taken with
    everything under it. `origin` is a point in the source's Blender frame and its units;
    it lands on `at` (Godot frame, metres) after scaling and turning by `yaw` about the up axis.
    """
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(source))
    bpy.context.view_layer.update()
    added = [o for o in bpy.data.objects if o not in before]

    def lineage(obj):
        names = set()
        while obj:
            names.add(obj.name)
            obj = obj.parent
        return names

    place = (Matrix.Translation(Vector(_blender(at))) @ Matrix.Rotation(yaw, 4, "Z")
             @ Matrix.Scale(scale, 4) @ Matrix.Translation(-Vector(origin)))
    taken = []
    for obj in added:
        names = lineage(obj)
        if obj.type == "MESH" and (keep is None or names & keep) and not names & set(drop):
            taken.append((obj, place @ obj.matrix_world))
    for obj, world in taken:
        obj.parent = None
        obj.matrix_world = world
        obj.name = f"{name}_{obj.name}"
    for obj in added:
        if all(obj is not kept for kept, _world in taken):
            bpy.data.objects.remove(obj, do_unlink=True)
    if not taken:
        raise RuntimeError(f"{name}: nothing taken from {source.name}")


def wall(name, axis, fixed, inward, openings):
    """A wall along `axis` ("x" or "z") at `fixed`, with (from, to, bottom, top) openings."""
    length = (W if axis == "x" else D) + WALL
    cuts = sorted(openings)
    edges = [-length] + [v for a, b, _lo, _hi in cuts for v in (a, b)] + [length]

    def piece(tag, a, b, lo, hi, surface, depth=WALL, shift=0.0):
        if b - a <= 0.001 or hi - lo <= 0.001:
            return
        mid, span = (a + b) * 0.5, b - a
        if axis == "x":
            box(f"{name}{tag}", (mid, (lo + hi) * 0.5, fixed + shift), (span, hi - lo, depth), surface)
        else:
            box(f"{name}{tag}", (fixed + shift, (lo + hi) * 0.5, mid), (depth, hi - lo, span), surface)

    for i in range(0, len(edges), 2):
        piece(f"Solid{i}", edges[i], edges[i + 1], 0.0, H, PLASTER)
    for k, (a, b, lo, hi) in enumerate(cuts):
        piece(f"Below{k}", a, b, 0.0, lo, PLASTER)
        piece(f"Above{k}", a, b, hi, H, PLASTER)
    # Wainscot band and skirting on the room side, interrupted by door openings.
    band_edges = [-length + WALL] + [v for a, b, lo, _hi in cuts if lo < 0.05 for v in (a, b)] + [length - WALL]
    for i in range(0, len(band_edges), 2):
        piece(f"Wainscot{i}", band_edges[i], band_edges[i + 1], 0.0, 0.95, WAINSCOT, 0.03, inward * (WALL * 0.5 + 0.015))
        piece(f"Rail{i}", band_edges[i], band_edges[i + 1], 0.93, 1.0, TRIM, 0.06, inward * (WALL * 0.5 + 0.03))
        piece(f"Skirting{i}", band_edges[i], band_edges[i + 1], 0.0, 0.12, TRIM, 0.05, inward * (WALL * 0.5 + 0.025))
    for k, (a, b, lo, hi) in enumerate(cuts):
        # Frame around every opening, and glass with a jungle view in windows.
        piece(f"FrameTop{k}", a - 0.08, b + 0.08, hi, hi + 0.1, TRIM, WALL + 0.06)
        piece(f"FrameL{k}", a - 0.08, a, lo, hi, TRIM, WALL + 0.06)
        piece(f"FrameR{k}", b, b + 0.08, lo, hi, TRIM, WALL + 0.06)
        if lo > 0.05:
            piece(f"Sill{k}", a - 0.12, b + 0.12, lo - 0.06, lo, TRIM, WALL + 0.16, inward * 0.05)
            piece(f"Mullion{k}", (a + b) * 0.5 - 0.03, (a + b) * 0.5 + 0.03, lo, hi, TRIM, 0.05)
            piece(f"Transom{k}", a, b, (lo + hi) * 0.5 - 0.03, (lo + hi) * 0.5 + 0.03, TRIM, 0.05)
            # The view is a backdrop well past the opening, so it fills it from any angle.
            piece(f"Sky{k}", a - 1.6, b + 1.6, lo + (hi - lo) * 0.4, hi + 1.6, GLASS, 0.02, -inward * 0.7)
            piece(f"Jungle{k}", a - 1.6, b + 1.6, lo - 1.2, lo + (hi - lo) * 0.4, OUTSIDE, 0.02, -inward * 0.68)
    if axis == "x":
        solid(name, (0.0, H * 0.5, fixed), (length * 2, H, WALL))
    else:
        solid(name, (fixed, H * 0.5, 0.0), (WALL, H, length * 2))


# ---------------------------------------------------------------- shell
box("Floor", (0.0, -0.05, 0.0), (W * 2 + WALL * 2, 0.1, D * 2 + WALL * 2), FLOOR)
for i in range(1, 24):
    box(f"Seam{i}", (-W + i * 0.5, 0.001, 0.0), (0.02, 0.003, D * 2), SEAM)
solid("Floor", (0.0, -0.25, 0.0), (W * 2 + 2, 0.5, D * 2 + 2))
box("Ceiling", (0.0, H + 0.05, 0.0), (W * 2 + WALL * 2, 0.1, D * 2 + WALL * 2), CEILING)
solid("Ceiling", (0.0, H + 0.25, 0.0), (W * 2 + 2, 0.5, D * 2 + 2))
for k, z in enumerate((-3.0, 0.0, 3.0)):
    box(f"CeilingBeam{k}", (0.0, H - 0.1, z), (W * 2, 0.2, 0.2), BEAM)
wall("NorthWall", "x", -D - WALL * 0.5, 1, [(-4.6, -3.0, 1.0, 2.3)])
wall("SouthWall", "x", D + WALL * 0.5, -1, [(-4.0, -2.4, 1.0, 2.3), (2.45, 3.55, 0.0, 2.15)])
wall("WestWall", "z", -W - WALL * 0.5, 1, [(-0.4, 0.9, 1.0, 2.3)])
wall("EastWall", "z", W + WALL * 0.5, -1, [(3.4, 4.6, 1.0, 2.3)])

# ---------------------------------------------------------------- rug, sofa, coffee table
box("Rug", (0.0, 0.006, -1.4), (4.2, 0.012, 3.0), RUG[0])
box("RugBorder", (0.0, 0.008, -1.4), (3.8, 0.012, 2.6), RUG[1])
box("RugCentre", (0.0, 0.010, -1.4), (3.2, 0.012, 2.0), RUG[2])
for k in range(5):
    box(f"RugStripe{k}", (-1.2 + k * 0.6, 0.012, -1.4), (0.12, 0.012, 2.0), RUG[1])
box("SofaBase", (0.0, 0.24, 1.0), (2.6, 0.36, 0.95), FABRIC)
box("SofaBack", (0.0, 0.68, 1.38), (2.6, 0.9, 0.22), FABRIC)
for side in (-1, 1):
    box(f"SofaArm{side}", (side * 1.2, 0.48, 1.0), (0.22, 0.6, 0.95), FABRIC)
    box(f"SofaFoot{side}a", (side * 1.15, 0.03, 0.62), (0.08, 0.06, 0.08), DARK_WOOD)
    box(f"SofaFoot{side}b", (side * 1.15, 0.03, 1.4), (0.08, 0.06, 0.08), DARK_WOOD)
for k, x in enumerate((-0.55, 0.55)):
    box(f"SofaSeat{k}", (x, 0.48, 0.95), (1.05, 0.14, 0.82), FABRIC)
    box(f"Cushion{k}", (x * 1.1, 0.72, 1.18), (0.42, 0.38, 0.14), CUSHION)
solid("Sofa", (0.0, 0.5, 1.0), (2.65, 1.0, 1.0))
box("CoffeeTop", (0.0, 0.42, -1.2), (1.3, 0.06, 0.66), WOOD)
for dx in (-0.56, 0.56):
    for dz in (-0.26, 0.26):
        box(f"CoffeeLeg{dx}{dz}", (dx, 0.2, -1.2 + dz), (0.06, 0.4, 0.06), DARK_WOOD)
box("Mug", (-0.3, 0.5, -1.15), (0.09, 0.1, 0.09), GOODS[0])
box("Magazine", (0.25, 0.455, -1.25), (0.3, 0.01, 0.22), PAPER[1])
solid("CoffeeTable", (0.0, 0.23, -1.2), (1.3, 0.46, 0.66))

# ---------------------------------------------------------------- TV corner (north wall)
box("TVCabinet", (0.0, 0.32, -4.6), (2.6, 0.64, 0.6), WOOD)
for k, x in enumerate((-0.65, 0.65)):
    box(f"TVCabinetDoor{k}", (x, 0.32, -4.295), (1.2, 0.5, 0.02), DARK_WOOD)
    box(f"TVCabinetKnob{k}", (x * 0.2, 0.34, -4.28), (0.05, 0.05, 0.03), METAL)
box("TVFoot", (0.0, 0.68, -4.65), (0.5, 0.06, 0.3), PLASTIC)
box("TVNeck", (0.0, 0.8, -4.7), (0.1, 0.2, 0.06), PLASTIC)
box("TVBody", (0.0, 1.42, -4.7), (1.9, 1.12, 0.1), PLASTIC)
box("TVBezelGlow", (0.0, 0.9, -4.64), (0.06, 0.02, 0.01), material("Standby", (0.9, 0.2, 0.1), glow=3.0))
solid("TVCabinet", (0.0, 0.32, -4.6), (2.6, 0.64, 0.6))
solid("TV", (0.0, 1.42, -4.7), (1.9, 1.12, 0.2))
marker("TVScreen", (0.0, 1.42, -4.645), ScreenWidth=1.76, ScreenHeight=0.99)
for side in (-1, 1):
    box(f"Speaker{side}", (side * 1.15, 0.94, -4.6), (0.26, 0.6, 0.26), PLASTIC)
    box(f"SpeakerCone{side}", (side * 1.15, 0.96, -4.465), (0.16, 0.16, 0.01), DARK_WOOD)
marker("Spot_tv", (0.0, 0.0, -2.9))

# ---------------------------------------------------------------- wardrobe (west wall)
# The double-door wardrobe of "Gamer Room"; its back stands against the wall, doors to +X.
wz = -2.6
furniture("Wardrobe", GAMER_ROOM, {"Object_57", "Object_59", "Object_37"}, 1.0, -pi * 0.5, (1.185, -3.46, 0.0), (-W, 0.0, wz))
box("HatOnTop", (-W + 0.5, 2.39, wz + 0.3), (0.4, 0.16, 0.4), material("Hat felt", (0.55, 0.42, 0.25)))
box("HatBrim", (-W + 0.5, 2.32, wz + 0.3), (0.56, 0.02, 0.56), material("Hat felt", (0.55, 0.42, 0.25)))
solid("Wardrobe", (-W + 0.5, 1.15, wz), (1.02, 2.3, 1.5))
marker("Spot_wardrobe", (-W + 1.75, 0.0, wz))
# Its mini fridge by the window.
furniture("Fridge", GAMER_ROOM, {"Object_38", "Object_60", "Object_2"}, 1.0, -pi * 0.5, (0.03, -3.47, 0.0), (-W, 0.0, 0.25))
solid("Fridge", (-W + 0.35, 0.4, 0.25), (0.7, 0.8, 0.8))

# ---------------------------------------------------------------- task board (west wall)
box("BoardFrame", (-W + 0.04, 1.6, 2.1), (0.06, 1.1, 1.8), DARK_WOOD)
box("BoardCork", (-W + 0.075, 1.6, 2.1), (0.02, 0.96, 1.66), CORK)
for k in range(5):
    box(f"BoardNote{k}", (-W + 0.09, 1.55 + (0.18 if k % 2 else -0.12), 1.45 + k * 0.33), (0.01, 0.34, 0.26), PAPER[k % 3])
    box(f"BoardPin{k}", (-W + 0.1, 1.55 + (0.18 if k % 2 else -0.12) + 0.14, 1.45 + k * 0.33), (0.02, 0.03, 0.03), GOODS[k % 6])
marker("Sign_board", (-W + 0.1, 2.32, 2.1), yaw=pi * 0.5)
marker("Spot_board", (-W + 1.2, 0.0, 2.1))

# ---------------------------------------------------------------- door (south wall)
box("Door", (3.0, 1.07, D + 0.02), (1.08, 2.13, 0.06), DARK_WOOD)
for k, y in enumerate((0.55, 1.55)):
    box(f"DoorPanel{k}", (3.0, y, D - 0.02), (0.8, 0.75, 0.02), WOOD)
box("DoorKnob", (2.6, 1.0, D - 0.05), (0.07, 0.07, 0.07), METAL)
box("DoorMat", (3.0, 0.008, D - 0.55), (1.3, 0.016, 0.7), material("Door mat", (0.45, 0.35, 0.18), 1.0))
solid("Door", (3.0, 1.07, D + 0.02), (1.1, 2.15, 0.2))
for k in range(3):
    box(f"CoatHook{k}", (1.8 - k * 0.3, 1.75, D - 0.04), (0.04, 0.04, 0.08), METAL)
box("CoatRack", (1.5, 1.75, D - 0.02), (1.0, 0.1, 0.03), DARK_WOOD)
box("Jacket", (1.8, 1.4, D - 0.1), (0.4, 0.62, 0.1), material("Jacket", (0.36, 0.42, 0.22)))
marker("Sign_door", (3.0, 2.38, D - 0.06), yaw=pi)
marker("Spot_door", (3.0, 0.0, D - 1.0))

# ---------------------------------------------------------------- shop (east side)
sx = W - 0.25
box("ShopShelfBack", (sx + 0.1, 1.1, 1.4), (0.06, 2.2, 2.8), WOOD)
for side in (-1, 1):
    box(f"ShopShelfSide{side}", (sx - 0.1, 1.1, 1.4 + side * 1.38), (0.4, 2.2, 0.05), DARK_WOOD)
for level, y in enumerate((0.35, 0.85, 1.35, 1.85)):
    box(f"ShopShelf{level}", (sx - 0.1, y, 1.4), (0.4, 0.04, 2.76), DARK_WOOD)
    for k in range(6):
        tall = 0.18 + ((k + level) % 3) * 0.07
        box(f"Goods{level}_{k}", (sx - 0.1, y + 0.02 + tall * 0.5, 0.35 + k * 0.42), (0.26, tall, 0.26 + (k % 2) * 0.06), GOODS[(k + level * 2) % 6])
box("ShopShelfTop", (sx - 0.1, 2.21, 1.4), (0.42, 0.04, 2.8), DARK_WOOD)
solid("ShopShelves", (sx - 0.1, 1.1, 1.4), (0.45, 2.2, 2.8))
cx = W - 1.65
box("CounterTop", (cx, 1.0, 1.4), (0.75, 0.06, 2.4), WOOD)
box("CounterFront", (cx - 0.3, 0.5, 1.4), (0.1, 0.96, 2.4), DARK_WOOD)
box("CounterBody", (cx + 0.05, 0.5, 1.4), (0.6, 0.96, 2.36), WOOD)
for k in range(4):
    box(f"CounterPlank{k}", (cx - 0.36, 0.5, 0.5 + k * 0.6), (0.02, 0.92, 0.05), WOOD)
box("Register", (cx + 0.05, 1.15, 2.2), (0.42, 0.24, 0.4), GOODS[2])
box("RegisterDrawer", (cx - 0.18, 1.08, 2.2), (0.06, 0.08, 0.36), METAL)
box("RegisterScreen", (cx + 0.1, 1.35, 2.2), (0.12, 0.14, 0.28), PLASTIC)
box("Bell", (cx - 0.1, 1.07, 0.7), (0.1, 0.08, 0.1), METAL)
box("Jar", (cx, 1.12, 1.2), (0.16, 0.18, 0.16), material("Jar glass", (0.7, 0.85, 0.8), 0.1))
solid("Counter", (cx, 0.5, 1.4), (0.8, 1.06, 2.4))
box("ShopSignBoard", (W - 0.06, 2.55, 1.4), (0.04, 0.4, 2.2), SIGN)
marker("Sign_shop", (W - 0.09, 2.55, 1.4), yaw=-pi * 0.5)
marker("Spot_shop", (cx - 1.05, 0.0, 1.4))

# ---------------------------------------------------------------- gear store (north-east corner)
# "Stylized Workplace" without its own floor and walls: an L-shaped workbench with a pegboard,
# a tall shelf, a chair and a pendant lamp. Its inner corner (cm) meets the room's NE corner.
furniture("Workshop", WORKPLACE, None, 0.01, 0.0, (300.0, 69.0, 0.0), (W, 0.0, -D),
          drop={"Plane.001", "Plane.011", "Plane.012"})
solid("WorkbenchBack", (3.575, 0.53, -4.46), (4.35, 1.06, 0.9))
solid("WorkbenchSide", (4.725, 0.53, -3.77), (2.05, 1.06, 2.28))
solid("WorkshopShelf", (5.67, 1.2, -1.76), (0.66, 2.4, 1.36))
box("Backpack", (2.0, 0.25, -3.75), (0.42, 0.5, 0.28), material("Backpack", (0.35, 0.38, 0.2)))
marker("Sign_gear", (2.37, 2.6, -D + 0.12), yaw=0.0)
marker("Spot_gear", (2.4, 0.0, -2.1))

# ---------------------------------------------------------------- dressing
for k, (x, z) in enumerate(((-5.4, 4.4), (-1.8, -4.5), (5.4, 4.4))):
    box(f"Pot{k}", (x, 0.2, z), (0.36, 0.4, 0.36), POT)
    box(f"Leaves{k}", (x, 0.75, z), (0.6, 0.7, 0.6), LEAF)
    box(f"LeavesTop{k}", (x, 1.15, z), (0.36, 0.3, 0.36), LEAF)
    solid(f"Pot{k}", (x, 0.5, z), (0.5, 1.0, 0.5))
bx = -3.0
box("Bookcase", (bx, 1.0, D - 0.22), (1.6, 2.0, 0.4), WOOD)
for level, y in enumerate((0.45, 1.0, 1.55)):
    box(f"BookShelf{level}", (bx, y, D - 0.25), (1.5, 0.03, 0.36), DARK_WOOD)
    for k in range(9):
        box(f"Book{level}_{k}", (bx - 0.65 + k * 0.15, y + 0.17, D - 0.28), (0.1, 0.3 - (k % 3) * 0.04, 0.26), GOODS[(k + level) % 6])
solid("Bookcase", (bx, 1.0, D - 0.22), (1.6, 2.0, 0.45))
box("Armchair", (-3.4, 0.3, -0.8), (0.9, 0.5, 0.9), FABRIC)
box("ArmchairBack", (-3.8, 0.75, -0.8), (0.2, 0.9, 0.9), FABRIC)
solid("Armchair", (-3.5, 0.5, -0.8), (1.0, 1.0, 0.95))
for k, (x, z) in enumerate(((0.0, -1.5), (0.0, 2.2))):
    box(f"LampCord{k}", (x, H - 0.2, z), (0.02, 0.4, 0.02), PLASTIC)
    box(f"LampShade{k}", (x, H - 0.48, z), (0.46, 0.2, 0.46), LAMP)
    marker(f"Lamp_{k}", (x, H - 0.7, z))
box("FloorLampPole", (2.0, 0.75, 1.3), (0.04, 1.5, 0.04), METAL)
box("FloorLampShade", (2.0, 1.6, 1.3), (0.4, 0.3, 0.4), LAMP)
box("FloorLampBase", (2.0, 0.02, 1.3), (0.3, 0.04, 0.3), METAL)
marker("Lamp_floor", (2.0, 1.4, 1.3))
marker("Spawn", (0.0, 0.05, 2.9))

(ROOT / "art/lobby").mkdir(parents=True, exist_ok=True)
(ROOT / "assets/lobby").mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / f"art/lobby/{NAME}.blend"))
bpy.ops.export_scene.gltf(filepath=str(ROOT / f"assets/lobby/{NAME}.glb"), export_format="GLB", export_yup=True,
                          export_extras=True)
