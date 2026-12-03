"""Rebuild the explorer hands past the forearm: wrist, square palm, fingers, thumb and palm creases.

blender -b art/characters/man1_hats.blend --python-exit-code 1 -P tools/blender/finish_hand_details.py

Run it on each *_hats.blend after clean_character_surfaces.py, then export. The forearm up to the
last 16-vertex ring before KEEP_BEFORE stays as authored; everything past it is replaced, so the script can run again.
Knuckle and thumb joints are capped with a sphere around the bone head, so a ragdoll or a grip can
turn a digit without tearing it from the palm. The wrist spreads the forearm-to-hand weights over
several rings so a bent hand keeps its volume.
Shapes are in the hand bone frame: X across the palm (thumb on +X for the left hand), Y towards the
fingertips, Z out of the back of the hand.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

COLOR_LAYER = "ExpeditionPalette"
CREASE_GROUP = "palm_crease"
KEEP_BEFORE = -0.066
UP = Vector((0.0, 0.0, 1.0))
# The wrist starts as the forearm's own end ring and turns into the palm profile over this distance,
# so the seam between them has no step or ridge.
FOREARM_HANDOVER = 0.058
# The authored ring just above the wrist sticks out past both its neighbours. It is drawn this far
# towards the line between them, so the forearm narrows evenly into the wrist and keeps its facets.
# Its authored shape is saved on the arm on the first run, so later runs start from it again.
FOREARM_EVEN = 0.75
# The hand above is sized for a forearm ending this wide. A wider forearm gets a hand grown by the same
# ratio, across, deep and towards the fingertips; a forearm within GROW_TOLERANCE keeps it as is.
REFERENCE_FOREARM = 0.239
GROW_TOLERANCE = 0.02
FOREARM_RING = "hand_forearm_ring"
# A slight waist just behind the hand pivot sets the palm off from the forearm: (depth, centre y, spread).
WRIST_WAIST = (0.045, -0.020, 0.020)
# Hand weight rises across the wrist and is full at the heel of the palm.
BLEND_START, BLEND_END = -0.072, 0.016
# Palm rings past the kept forearm: (y, half width, half depth, crown, knuckle arch share).
PALM = (
	(-0.058, 0.121, 0.051, 0.003, 0.0),
	(-0.045, 0.120, 0.050, 0.003, 0.0),
	(-0.032, 0.119, 0.049, 0.003, 0.0),
	(-0.020, 0.119, 0.048, 0.003, 0.0),
	(-0.008, 0.120, 0.048, 0.003, 0.0),
	(0.005, 0.122, 0.049, 0.004, 0.0),
	(0.022, 0.125, 0.049, 0.005, 0.0),
	(0.045, 0.127, 0.048, 0.007, 0.0),
	(0.082, 0.130, 0.047, 0.007, 0.25),
	(0.116, 0.129, 0.045, 0.007, 0.65),
	(0.143, 0.124, 0.040, 0.006, 1.0),
	(0.161, 0.112, 0.031, 0.004, 1.0),
	(0.171, 0.090, 0.019, 0.002, 1.0),
)
KNUCKLES = next(row for row in PALM if row[4] == 1.0)
PALM_MIDDLE = next(row for row in PALM if row[0] > 0.04)
HEEL = -0.013
# Knuckle line as y offsets from the little finger side (0) to the index side (1).
def knuckle_arch(f):
	return 0.014 * math.sin(math.pi * min(1.0, f * 1.15)) - 0.020 * (1.0 - f) ** 2


# Fingers: lane across the palm, splay in degrees towards the thumb, phalanx lengths, width, depth,
# and how much the base swells into the palm.
FINGERS = (
	("pinky", 0.17, -11.0, (0.044, 0.034, 0.030), 0.030, 0.028, 0.24),
	("middle", 0.50, 0.0, (0.058, 0.044, 0.037), 0.036, 0.032, 0.0),
	("index", 0.83, 4.0, (0.053, 0.041, 0.035), 0.035, 0.031, 0.0),
)
FINGER_CURL = 6.0
THUMB = {
	"inset": 0.86, "y": 0.026, "drop": -0.021,
	"out": 50.0, "down": 30.0, "turn": 38.0,
	"lengths": (0.054, 0.046), "width": 0.038, "depth": 0.034,
	# The thumb's first segment swells into the palm as the fleshy mound at its base.
	"swell": 0.30,
}
# The thumb side of the palm bulges out to meet the thumb, as the ball of the thumb does:
# (outward, downward, centre y, spread along y).
THENAR = (0.020, 0.010, 0.028, 0.030)
# The little finger side bulges a little along the palm in the same way, into the little finger.
HYPOTHENAR = (0.011, 0.007, 0.075, 0.050)
# Fleshy pads on the palm side: (lane across, y, radius across, radius along, depth).
PADS = ((0.86, 0.038, 0.32, 0.072, 0.017), (0.12, 0.038, 0.22, 0.056, 0.006))
DIGIT_PROFILE = (
	(1.0, 0.40), (0.97, 0.64), (0.84, 0.87), (0.62, 1.0),
	(-0.62, 1.0), (-0.84, 0.87), (-0.97, 0.64), (-1.0, 0.40),
	(-1.0, -0.40), (-0.97, -0.64), (-0.84, -0.87), (-0.62, -1.0),
	(0.62, -1.0), (0.84, -0.87), (0.97, -0.64), (1.0, -0.40),
)
CREASE_LIFT = 0.0009
CREASE_WIDTH = 0.0032
CREASE_SHADE = (0.60, 0.47, 0.46)
# Palm creases as (across from the little finger to the thumb, along the palm from wrist to knuckles).
CREASES = (
	# Thumb crease around the thumb pad, from between thumb and index down to the wrist.
	((0.80, 0.71), (0.68, 0.58), (0.59, 0.42), (0.54, 0.26), (0.52, 0.12)),
	# Upper transverse crease under the fingers.
	((0.13, 0.74), (0.27, 0.74), (0.42, 0.71), (0.56, 0.67), (0.66, 0.60)),
	# Shorter crease across the middle of the palm.
	((0.13, 0.55), (0.26, 0.53), (0.38, 0.50), (0.48, 0.46)),
)


def smoothstep(lo, hi, value):
	t = max(0.0, min(1.0, (value - lo) / (hi - lo)))
	return t * t * (3.0 - 2.0 * t)


def turn(axis, degrees):
	return Matrix.Rotation(math.radians(degrees), 3, axis)


class Builder:
	def __init__(self, geometry, deform, shade, color, from_hand, groups):
		self.geometry, self.deform, self.shade, self.color = geometry, deform, shade, color
		self.from_hand, self.groups = from_hand, groups

	def vertex(self, point, weights):
		vertex = self.geometry.verts.new(self.from_hand @ point)
		for name, weight in weights.items():
			if weight > 0.0001:
				vertex[self.deform][self.groups[name]] = weight
		vertex[self.shade] = self.color
		return vertex

	def face(self, corners):
		self.geometry.faces.new(corners)


def hand_growth(boundary, to_hand, center):
	"""Maps a point of the authored hand onto a hand sized for this forearm."""
	xs = [(to_hand @ v.co).x for v in boundary]
	ratio = (max(xs) - min(xs)) / REFERENCE_FOREARM
	scale = ratio if ratio > 1.0 + GROW_TOLERANCE else 1.0

	def grow(point):
		return Vector((center.x + (point.x - center.x) * scale, point.y * scale if point.y > 0.0 else point.y,
			center.z + (point.z - center.z) * scale))
	return grow, scale


def palm_frame(boundary, to_hand):
	points = [to_hand @ v.co for v in boundary]
	center = sum(points, Vector()) / len(points)
	top = sorted((v for v, p in zip(boundary, points) if p.z > center.z), key=lambda v: (to_hand @ v.co).x)
	bottom = sorted((v for v, p in zip(boundary, points) if p.z <= center.z), key=lambda v: (to_hand @ v.co).x)
	if len(top) != len(bottom):
		raise RuntimeError("The kept forearm ring is not split evenly into back and palm rows")
	left, right = (to_hand @ top[0].co).x, (to_hand @ top[-1].co).x
	across = [((to_hand @ v.co).x - left) / (right - left) for v in top]
	return top, bottom, across, center


def build_palm(build, boundary, to_hand, sign, side, grow):
	top0, bottom0, across, center = palm_frame(boundary, to_hand)
	hand, forearm = f"hand.{side}", f"forearm.{side}"
	rows = [(top0, bottom0)]
	start = (to_hand @ boundary[0].co).y
	for y, half, depth, crown, arch in (row for row in PALM if row[0] > start + 0.012):
		weight = smoothstep(BLEND_START, BLEND_END, y)
		weights = {forearm: 1.0 - weight, hand: weight}
		top, bottom = [], []
		handover = smoothstep(start, start + FOREARM_HANDOVER, y)
		amount, middle_y, spread = WRIST_WAIST
		waist = 1.0 - amount * math.exp(-((y - middle_y) / spread) ** 2) if y < 0.0 else 1.0
		half, depth = half * waist, depth * waist
		for fraction, back, palm in zip(across, top0, bottom0):
			lane = fraction if sign > 0.0 else 1.0 - fraction
			x = center.x + (2.0 * fraction - 1.0) * half
			bevel = 0.55 + 0.45 * min(1.0, 7.0 * min(fraction, 1.0 - fraction))
			bow = crown * (1.0 - (2.0 * fraction - 1.0) ** 2)
			height = y + arch * knuckle_arch(lane)
			pad = sum(d * math.exp(-((lane - u) / ru) ** 2 - ((height - v) / rv) ** 2) for u, v, ru, rv, d in PADS)
			ball = smoothstep(0.62, 1.0, lane) * math.exp(-((y - THENAR[2]) / THENAR[3]) ** 2)
			heel = smoothstep(0.38, 0.0, lane) * math.exp(-((y - HYPOTHENAR[2]) / HYPOTHENAR[3]) ** 2)
			x += sign * (THENAR[0] * ball - HYPOTHENAR[0] * heel)
			back, palm = to_hand @ back.co, to_hand @ palm.co
			top.append(build.vertex(Vector((back.x, height, back.z)).lerp(
				grow(Vector((x, height, center.z + depth * bevel + bow))), handover), weights))
			bottom.append(build.vertex(Vector((palm.x, height, palm.z)).lerp(
				grow(Vector((x, height, center.z - depth * bevel - bow * 0.4 - pad - THENAR[1] * ball - HYPOTHENAR[1] * heel))), handover), weights))
		rows.append((top, bottom))
	count = len(across) - 1
	for (top, bottom), (after_top, after_bottom) in zip(rows, rows[1:]):
		for j in range(count):
			build.face((top[j], after_top[j], after_top[j + 1], top[j + 1]))
			build.face((bottom[j + 1], after_bottom[j + 1], after_bottom[j], bottom[j]))
		for j in (0, count):
			build.face((top[j], after_top[j], after_bottom[j], bottom[j]))
	top, bottom = rows[-1]
	for j in range(count):
		build.face((top[j], top[j + 1], bottom[j + 1], bottom[j]))
	return center


def build_digit(build, chain, names, width, depth, roll, root_weights, swell=0.0):
	"""A closed tube along a bone chain with a sphere-like cap around its root joint.

	A swell thickens the root on the palm side and tapers back to the plain digit at the first
	joint, so the digit grows out of a fleshy mound instead of sitting on the palm like a peg."""
	lengths = [(b - a).length for a, b in zip(chain, chain[1:])]
	joints = [0.0]
	for length in lengths:
		joints.append(joints[-1] + length)
	total = joints[-1]
	radius = max(width, depth)

	def point_at(d):
		if d <= 0.0:
			return chain[0] + (chain[1] - chain[0]).normalized() * d, (chain[1] - chain[0]).normalized()
		for i, length in enumerate(lengths):
			if d <= joints[i + 1] or i == len(lengths) - 1:
				axis = (chain[i + 1] - chain[i]).normalized()
				return chain[i] + axis * (d - joints[i]), axis
		raise AssertionError

	def weights_at(d):
		share = smoothstep(-0.25 * radius, 0.35 * radius, d)
		weights = {name: weight * (1.0 - share) for name, weight in root_weights.items()}
		reached = [1.0] + [smoothstep(joints[i] - 0.30 * radius, joints[i] + 0.30 * radius, d) for i in range(1, len(names))] + [0.0]
		for i, name in enumerate(names):
			weights[name] = share * reached[i] * (1.0 - reached[i + 1])
		return weights

	stations = [(-0.92 * radius, 0.42), (-0.66 * radius, 0.76), (-0.33 * radius, 0.95), (0.0, 1.0)]
	if swell:
		stations += [(joints[1] * 0.30, 1.0), (joints[1] * 0.60, 1.0)]
	for i in range(1, len(joints) - 1):
		stations += [(joints[i] - 0.45 * radius, 0.97), (joints[i], 0.95), (joints[i] + 0.45 * radius, 0.97)]
	stations += [(total - 0.55 * radius, 0.96), (total - 0.25 * radius, 0.82), (total - 0.02 * radius, 0.50)]
	stations = sorted(stations)
	rings = []
	for d, scale in stations:
		mound = swell * smoothstep(-0.2 * radius, joints[1] * 0.25, d) * (1.0 - smoothstep(joints[1] * 0.30, joints[1] * 0.90, d))
		center, axis = point_at(d)
		across = axis.cross(roll).normalized()
		vertical = across.cross(axis).normalized()
		weights = weights_at(d)
		rings.append([build.vertex(center + scale * ((1.0 + mound * 0.6) * width * x * across
			+ (1.0 + (mound if z < 0.0 else mound * 0.15)) * depth * z * vertical), weights)
			for x, z in DIGIT_PROFILE])
	sides = len(DIGIT_PROFILE)
	for ring, after in zip(rings, rings[1:]):
		for i in range(sides):
			j = (i + 1) % sides
			build.face((ring[i], ring[j], after[j], after[i]))
	for ring, d, outward in ((rings[0], stations[0][0] - 0.10 * radius, -1.0), (rings[-1], total + 0.06 * radius, 1.0)):
		center, _ = point_at(d)
		pole = build.vertex(center, weights_at(d))
		for i in range(sides):
			j = (i + 1) % sides
			build.face((ring[i], ring[j], pole) if outward > 0.0 else (ring[j], ring[i], pole))


def finger_chain(center, sign, lane, splay, lengths, half):
	f = lane
	x = center.x + sign * (2.0 * f - 1.0) * half * 0.86
	start = Vector((x, KNUCKLES[0] + knuckle_arch(f) - 0.013, center.z + 0.004))
	axis = turn(UP, -sign * splay) @ Vector((0.0, 1.0, 0.0))
	bend = axis.cross(UP).normalized()
	chain = [start]
	for i, length in enumerate(lengths):
		axis = turn(bend, -FINGER_CURL * (i + 1)) @ axis
		chain.append(chain[-1] + axis * length)
	return chain


def thumb_chain(center, sign, half):
	start = Vector((center.x + sign * half * THUMB["inset"], THUMB["y"], center.z + THUMB["drop"]))
	axis = turn(UP, -sign * THUMB["out"]) @ Vector((0.0, 1.0, 0.0))
	axis = turn(axis.cross(UP).normalized(), -THUMB["down"]) @ axis
	chain = [start]
	for i, length in enumerate(THUMB["lengths"]):
		bend = axis.cross(UP).normalized()
		axis = turn(bend, -8.0 * i) @ axis
		chain.append(chain[-1] + axis * length)
	roll = turn((chain[-1] - chain[0]).normalized(), sign * THUMB["turn"]) @ UP
	return chain, roll


def forearm_end(arm, to_hand):
	"""The authored forearm's last ring, remembered on the arm so later runs never take a rebuilt ring for it."""
	if "hand_forearm_end" in arm:
		return arm["hand_forearm_end"]
	rings = {}
	for vertex in arm.data.vertices:
		y = round((to_hand @ vertex.co).y, 3)
		if y < KEEP_BEFORE:
			rings[y] = rings.get(y, 0) + 1
	arm["hand_forearm_end"] = max(y for y, count in rings.items() if count == 16)
	return arm["hand_forearm_end"]


def ring_columns(vertices, to_hand):
	"""A 16-vertex ring ordered as its back row, then its palm row, each across the arm."""
	points = {v.index: to_hand @ v.co for v in vertices}
	middle = sum(p.z for p in points.values()) / len(points)
	return sorted(vertices, key=lambda v: (points[v.index].z <= middle, points[v.index].x))


def even_forearm(arm, to_hand, from_hand, keep):
	vertices = arm.data.vertices
	if FOREARM_RING not in arm:
		rings = {}
		for vertex in vertices:
			rings.setdefault(round((to_hand @ vertex.co).y, 3), []).append(vertex)
		levels = sorted(y for y, ring in rings.items() if len(ring) == 16 and y <= keep + 0.001)[-3:]
		columns = [ring_columns(rings[y], to_hand) for y in levels]
		arm[FOREARM_RING] = [v.index for ring in columns for v in ring]
		arm[FOREARM_RING + "_shape"] = [c for v in columns[1] for c in v.co]
	indices = list(arm[FOREARM_RING])
	shape = list(arm[FOREARM_RING + "_shape"])
	for k in range(16):
		above = to_hand @ vertices[indices[k]].co
		below = to_hand @ vertices[indices[32 + k]].co
		point = to_hand @ Vector(shape[3 * k:3 * k + 3])
		t = (point.y - above.y) / (below.y - above.y)
		vertices[indices[16 + k]].co = from_hand @ point.lerp(above.lerp(below, t), FOREARM_EVEN)
	arm.data.update()


def remove_hand(arm, to_hand, keep):
	geometry = bmesh.new()
	geometry.from_mesh(arm.data)
	doomed = [v for v in geometry.verts if (to_hand @ v.co).y > keep + 0.002]
	bmesh.ops.delete(geometry, geom=doomed, context="VERTS")
	geometry.to_mesh(arm.data)
	geometry.free()
	group = arm.vertex_groups.get(CREASE_GROUP)
	if group:
		arm.vertex_groups.remove(group)


def set_bones(rig, chains, from_hand, side):
	bpy.ops.object.select_all(action="DESELECT")
	rig.select_set(True)
	bpy.context.view_layer.objects.active = rig
	bpy.ops.object.mode_set(mode="EDIT")
	try:
		for digit, (chain, roll) in chains.items():
			for i, (head, tail) in enumerate(zip(chain, chain[1:]), 1):
				bone = rig.data.edit_bones[f"{digit}.{i:02d}.{side}"]
				bone.use_connect = False
				bone.head = from_hand @ head
				bone.tail = from_hand @ tail
				bone.align_roll(from_hand.to_3x3() @ roll)
				bone.use_connect = i > 1
	finally:
		bpy.ops.object.mode_set(mode="OBJECT")


def rebuild_hand(rig, arm, side):
	sign = 1.0 if side == "L" else -1.0
	from_hand = rig.data.bones[f"hand.{side}"].matrix_local.copy()
	to_hand = from_hand.inverted()
	keep = forearm_end(arm, to_hand)
	remove_hand(arm, to_hand, keep)
	even_forearm(arm, to_hand, from_hand, keep)
	mesh = arm.data
	geometry = bmesh.new()
	geometry.from_mesh(mesh)
	deform = geometry.verts.layers.deform.verify()
	shade = geometry.verts.layers.float_color.get(COLOR_LAYER)
	boundary = [v for v in geometry.verts if abs((to_hand @ v.co).y - keep) < 0.002]
	if len(boundary) != 16:
		raise RuntimeError(f"{arm.name}: expected one 16-vertex forearm ring at {keep}, found {len(boundary)} vertices")
	color = tuple(boundary[0][shade])
	for digit in ("index", "middle", "pinky", "thumb"):
		for i in (1, 2, 3):
			name = f"{digit}.{i:02d}.{side}"
			if name in rig.data.bones and name not in arm.vertex_groups:
				arm.vertex_groups.new(name=name)
	groups = {group.name: group.index for group in arm.vertex_groups}
	build = Builder(geometry, deform, shade, color, from_hand, groups)
	grow, scale = hand_growth(boundary, to_hand, palm_frame(boundary, to_hand)[3])
	center = build_palm(build, boundary, to_hand, sign, side, grow)
	half = KNUCKLES[1]
	hand = f"hand.{side}"
	chains = {}
	for digit, lane, splay, lengths, width, depth, swell in FINGERS:
		chain = [grow(point) for point in finger_chain(center, sign, lane, splay, lengths, half)]
		names = [f"{digit}.{i:02d}.{side}" for i in range(1, len(chain))]
		build_digit(build, chain, names, width * scale, depth * scale, UP, {hand: 1.0}, swell)
		chains[digit] = (chain, UP)
	chain, roll = thumb_chain(center, sign, half)
	chain = [grow(point) for point in chain]
	build_digit(build, chain, [f"thumb.{i:02d}.{side}" for i in (1, 2)], THUMB["width"] * scale, THUMB["depth"] * scale, roll, {hand: 1.0}, THUMB["swell"])
	chains["thumb"] = (chain, roll)
	bmesh.ops.recalc_face_normals(geometry, faces=list(geometry.faces))
	open_edges = sum(not edge.is_manifold for edge in geometry.edges)
	geometry.to_mesh(mesh)
	geometry.free()
	for face in mesh.polygons:
		face.use_smooth = True
	mesh.update()
	set_bones(rig, chains, from_hand, side)
	return center, scale, open_edges


def add_creases(arm, to_hand, from_hand, sign, center, scale):
	mesh = arm.data
	names = {group.index: group.name for group in arm.vertex_groups}
	palm = [p for p in mesh.polygons if all(
		all(names[g.group].split(".")[0] in ("forearm", "hand", "upper_arm") for g in mesh.vertices[i].groups)
		for i in p.vertices)]
	local = [to_hand @ v.co for v in mesh.vertices]
	tree = BVHTree.FromPolygons(local, [tuple(p.vertices) for p in palm])
	colors = mesh.color_attributes[COLOR_LAYER]
	half = PALM_MIDDLE[1] * scale
	heel, knuckles = HEEL, KNUCKLES[0] * scale
	strips = []
	for crease in CREASES:
		path = []
		for i in range(len(crease) - 1):
			(u0, v0), (u1, v1) = crease[i], crease[i + 1]
			for step in range(10 if i < len(crease) - 2 else 11):
				t = step / 10.0
				path.append((u0 + (u1 - u0) * t, v0 + (v1 - v0) * t))
		hits = []
		for u, v in path:
			start = Vector((center.x + sign * (2.0 * u - 1.0) * half, heel + (knuckles - heel) * v, center.z - 0.2))
			location, normal, index, _ = tree.ray_cast(start, UP, 0.4)
			if location is None:
				raise RuntimeError(f"{arm.name}: crease misses the palm at {u:.2f}, {v:.2f}")
			if normal.z > 0.0:
				normal = -normal
			corners = palm[index].vertices
			near = mesh.vertices[min(corners, key=lambda i: (local[i] - location).length_squared)]
			weights = {g.group: g.weight for g in near.groups}
			hits.append((location + normal * CREASE_LIFT, normal, weights, Vector(colors.data[near.index].color[:3])))
		strips.append(hits)
	geometry = bmesh.new()
	geometry.from_mesh(mesh)
	deform = geometry.verts.layers.deform.verify()
	shade = geometry.verts.layers.float_color.get(COLOR_LAYER)
	group = arm.vertex_groups.new(name=CREASE_GROUP)
	for hits in strips:
		previous = None
		count = len(hits)
		for i, (point, normal, weights, base) in enumerate(hits):
			ahead = hits[min(i + 1, count - 1)][0] - hits[max(i - 1, 0)][0]
			across = normal.cross(ahead).normalized()
			taper = math.sin(math.pi * (0.12 + 0.76 * i / (count - 1)))
			loop = []
			for direction in (-1.0, 1.0):
				vertex = geometry.verts.new(from_hand @ (point + across * direction * CREASE_WIDTH * 0.5 * taper))
				for index, weight in weights.items():
					vertex[deform][index] = weight
				vertex[deform][group.index] = 1.0
				vertex[shade] = (*(c * s for c, s in zip(base, CREASE_SHADE)), 1.0)
				loop.append(vertex)
			if previous:
				face = geometry.faces.new((previous[0], previous[1], loop[1], loop[0]))
				face.smooth = True
				face.normal_update()
				if face.normal.dot(from_hand.to_3x3() @ normal) < 0.0:
					face.normal_flip()
			previous = loop
	geometry.to_mesh(mesh)
	geometry.free()
	mesh.update()


def main():
	rig = bpy.data.objects["Rig"]
	for side in ("L", "R"):
		arm = bpy.data.objects[f"Explorer_arm.{side}"]
		center, scale, open_edges = rebuild_hand(rig, arm, side)
		from_hand = rig.data.bones[f"hand.{side}"].matrix_local.copy()
		add_creases(arm, from_hand.inverted(), from_hand, 1.0 if side == "L" else -1.0, center, scale)
		print(f"{arm.name}: {len(arm.data.vertices)} vertices, hand scale {scale:.3f}, {open_edges} open edges before creases")
	bpy.context.preferences.filepaths.save_version = 0
	bpy.ops.wm.save_mainfile()


if __name__ == "__main__":
	main()
