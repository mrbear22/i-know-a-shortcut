class_name GripField extends RefCounted
## The shape of an item that fingers close on: distances to its surface on a voxel grid in
## the space of its visual node. Built once per item kind from the meshes it shows, so any
## model, procedural or imported, is held by its real shape.

const CELL: float = 0.006
const MAX_CELLS: int = 140000
## Cells around the surface that keep an exact distance; farther cells read as FAR.
const BAND: int = 5
const FAR: float = 1.0

static var _cache: Dictionary = {}

var origin: Vector3
var cell: float = CELL
var size: Vector3i
var distance: PackedFloat32Array

## The field of a visual node, cached under `key` (the item kind). Null when it shows no mesh.
static func of(visual: Node3D, key: String) -> GripField:
	if _cache.has(key):
		return _cache[key]
	if not visual or not visual.is_inside_tree():
		return null
	var field: GripField = GripField.new()
	if not field._build(visual):
		field = null
	_cache[key] = field
	return field

func _build(visual: Node3D) -> bool:
	var to_local: Transform3D = visual.global_transform.affine_inverse()
	var faces: PackedVector3Array = PackedVector3Array()
	for node: Node in visual.find_children("*", "MeshInstance3D", true, false):
		var shown: MeshInstance3D = node as MeshInstance3D
		if not shown.mesh:
			continue
		var pose: Transform3D = to_local * shown.global_transform
		for point: Vector3 in shown.mesh.get_faces():
			faces.append(pose * point)
	if faces.size() < 3:
		return false
	var bounds: AABB = AABB(faces[0], Vector3.ZERO)
	for point: Vector3 in faces:
		bounds = bounds.expand(point)
	var pad: int = BAND + 2
	while true:
		var cells: Vector3 = (bounds.size / cell).ceil() + Vector3.ONE * (pad * 2)
		if cells.x * cells.y * cells.z <= MAX_CELLS:
			break
		cell *= 1.2
	size = Vector3i((bounds.size / cell).ceil()) + Vector3i.ONE * (pad * 2)
	origin = bounds.position - Vector3.ONE * cell * pad
	var count: int = size.x * size.y * size.z
	# 0 empty, 1 surface, 2 outside.
	var state: PackedByteArray = PackedByteArray()
	state.resize(count)
	var step: float = cell * 0.45
	for corner: int in range(0, faces.size() - 2, 3):
		var a: Vector3 = faces[corner]
		var ab: Vector3 = faces[corner + 1] - a
		var ac: Vector3 = faces[corner + 2] - a
		var parts: int = maxi(1, ceili(maxf(ab.length(), maxf(ac.length(), (ac - ab).length())) / step))
		for i: int in parts + 1:
			for j: int in parts + 1 - i:
				state[_index(a + ab * (float(i) / parts) + ac * (float(j) / parts))] = 1
	# Everything reachable from the border without crossing the surface is outside; what
	# remains empty is inside the item.
	var queue: PackedInt32Array = PackedInt32Array([0])
	state[0] = 2
	var strides: PackedInt32Array = PackedInt32Array([1, -1, size.x, -size.x, size.x * size.y, -size.x * size.y])
	var head: int = 0
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		for stride: int in strides:
			var next: int = at + stride
			if next >= 0 and next < count and state[next] == 0 and _adjacent(at, next):
				state[next] = 2
				queue.append(next)
	distance = PackedFloat32Array()
	distance.resize(count)
	var source: PackedInt32Array = PackedInt32Array()
	source.resize(count)
	queue = PackedInt32Array()
	for index: int in count:
		match state[index]:
			1:
				distance[index] = 0.0
				source[index] = index
				queue.append(index)
			2:
				distance[index] = FAR
				source[index] = -1
			_:
				distance[index] = -cell
				source[index] = -1
	head = 0
	var limit: float = cell * BAND
	while head < queue.size():
		var at: int = queue[head]
		head += 1
		var from: Vector3 = _center(source[at])
		for stride: int in strides:
			var next: int = at + stride
			if next < 0 or next >= count or state[next] != 2 or not _adjacent(at, next):
				continue
			var reach: float = _center(next).distance_to(from)
			if reach < distance[next] and reach <= limit:
				distance[next] = reach
				source[next] = source[at]
				queue.append(next)
	# Distances were measured to cell centres on the surface; the surface lies half a cell in.
	for index: int in count:
		if state[index] == 2 and distance[index] < FAR:
			distance[index] = maxf(0.0, distance[index] - cell * 0.5)
	return true

func _index(point: Vector3) -> int:
	var at: Vector3i = Vector3i(((point - origin) / cell).floor()).clamp(Vector3i.ZERO, size - Vector3i.ONE)
	return at.x + at.y * size.x + at.z * size.x * size.y

func _center(index: int) -> Vector3:
	var x: int = index % size.x
	var y: int = (index / size.x) % size.y
	var z: int = index / (size.x * size.y)
	return origin + (Vector3(x, y, z) + Vector3.ONE * 0.5) * cell

## Steps along x wrap around rows; a neighbour only counts when it is really beside the cell.
func _adjacent(from: int, to: int) -> bool:
	var step: int = absi(to - from)
	if step == 1:
		return from / size.x == to / size.x
	if step == size.x:
		return from / (size.x * size.y) == to / (size.x * size.y)
	return true

## Distance from a point in the visual's space to the item's surface; negative inside.
func distance_at(point: Vector3) -> float:
	var grid: Vector3 = (point - origin) / cell - Vector3.ONE * 0.5
	var base: Vector3i = Vector3i(grid.floor())
	if base.x < 0 or base.y < 0 or base.z < 0 or base.x >= size.x - 1 or base.y >= size.y - 1 or base.z >= size.z - 1:
		return FAR
	var t: Vector3 = grid - Vector3(base)
	var i: int = base.x + base.y * size.x + base.z * size.x * size.y
	var sx: int = 1
	var sy: int = size.x
	var sz: int = size.x * size.y
	var bottom: float = lerpf(lerpf(distance[i], distance[i + sx], t.x), lerpf(distance[i + sy], distance[i + sx + sy], t.x), t.y)
	var top: float = lerpf(lerpf(distance[i + sz], distance[i + sx + sz], t.x), lerpf(distance[i + sy + sz], distance[i + sx + sy + sz], t.x), t.y)
	return lerpf(bottom, top, t.z)

## How far from `from` along the unit `direction` the surface is met, within `length`;
## negative when nothing is in the way.
func surface_along(from: Vector3, direction: Vector3, length: float) -> float:
	var travelled: float = 0.0
	while travelled <= length:
		var gap: float = distance_at(from + direction * travelled)
		if gap <= cell * 0.15:
			return travelled
		travelled += clampf(gap * 0.8, cell * 0.25, cell * 2.0)
	return -1.0
