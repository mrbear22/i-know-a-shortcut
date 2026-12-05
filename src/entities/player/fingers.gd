extends RefCounted
## The digits of both hands: the relaxed curl of the locomotion pose and the fist that closes
## every finger joint on the real shape of a held item (HandHold, GripField).
##
## State: `rest_curl`, the relaxed curl both hands return to, follows the gait and survives a
## body change; the fist measurements per side are dropped with the body (`clear_fists`). The
## hand skins measured from each character scene are shared by every model. Local to each
## peer; nothing here is replicated.
## Dependencies: the rig only. The hand grip lays the fists on items through this module.

const ModelRig = preload("res://src/entities/player/model_rig.gd")

var rest_curl: float = 0.0
var _rig: ModelRig

func _init(rig: ModelRig) -> void:
	_rig = rig

func clear_fists() -> void:
	_fists.clear()

## Ease both hands toward the relaxed curl `target` by `k`.
func relax(target: float, k: float) -> void:
	rest_curl = lerpf(rest_curl, target, k)
	pose_digits(_rig.left, rest_curl)
	pose_digits(_rig.right, rest_curl)

func pose_digits(suffix: String, curl: float, wrap: float = 0.0) -> void:
	for digit in ["index", "middle", "ring", "pinky", "thumb"]:
		var thumb: bool = digit == "thumb"
		for segment in range(1, 3 if thumb else 4):
			var data: Array = _rig.bones.get("%s.%02d.%s" % [digit, segment, suffix], [])
			if data.is_empty():
				continue
			var rest: Quaternion = data[1]
			var angle: float = curl * (lerpf(0.43, 0.61, wrap) if thumb else [0.62, 0.78, 0.53][segment - 1])
			if not thumb:
				angle *= 1.0 + wrap * (0.16 if digit in ["ring", "pinky"] else 0.07)
			var opposition: float = curl * lerpf(0.19, 0.48, wrap) * (1.0 if suffix == "L" else -1.0) if thumb and segment == 1 else 0.0
			_rig.skeleton.set_bone_pose_rotation(data[0], rest * Quaternion.from_euler(Vector3(-angle, opposition, 0.0)))

# --------------------------------------------------------------- holding items in the fist
## The fist, measured on each hand in palm lengths (wrist to the middle knuckle). A handle
## crosses the palm on a slant, from the root of the index finger down to the heel of the
## hand, and rests on the palm skin; so a knife in a fist points almost along the forearm.
const FIST_SLANT: float = 0.62

## The palm skin's depth below the hand bone and the digits' radii, used only when the hand
## mesh cannot be measured (_hand_skin).
const PALM_SKIN: float = 0.17
const FINGER_RADIUS: float = 0.115
const THUMB_RADIUS: float = 0.13

## How far each finger joint may close, in radians at full closure, and the thumb's tip joint.
const FINGER_REACH: Array[float] = [1.55, 1.7, 1.25]
const THUMB_CURL: float = 0.95
const THUMB_OPPOSITION: float = 1.22
var _fists: Dictionary = {}

## Hand skins measured per character scene and side: see _hand_skin.
static var _hand_skins: Dictionary = {}

## One hand's fist in its bone space (skeleton units): the palm length, the palm point a
## handle rests on and the frame of a handle through the fist (x toward the thumb, z out of
## the back of the hand).
func fist_of(suffix: String) -> Dictionary:
	if _fists.has(suffix):
		return _fists[suffix]
	var fist: Dictionary = {}
	var hand: int = _rig.bone("hand." + suffix)
	var index: int = _rig.bone("index.01." + suffix)
	var middle: int = _rig.bone("middle.01." + suffix)
	var thumb: int = _rig.bone("thumb.01." + suffix)
	if mini(mini(hand, index), mini(middle, thumb)) >= 0:
		var index_root: Vector3 = _rig.skeleton.get_bone_rest(index).origin
		var middle_root: Vector3 = _rig.skeleton.get_bone_rest(middle).origin
		var length: float = middle_root.length()
		var thumb_side: float = signf(_rig.skeleton.get_bone_rest(thumb).origin.x)
		var along: Vector3 = Vector3(thumb_side * cos(FIST_SLANT), sin(FIST_SLANT), 0.0)
		var knuckles: Array = []
		for digit: String in ["index", "middle", "ring", "pinky"]:
			var knuckle: int = _rig.bone("%s.01.%s" % [digit, suffix])
			if knuckle >= 0 and _rig.skeleton.get_bone_rest(knuckle).origin.length() >= length * 0.5:
				knuckles.append(_rig.skeleton.get_bone_rest(knuckle).origin)
		var skin: Dictionary = _hand_skin(suffix, hand, middle_root, length)
		fist = {
			"knuckles": knuckles,
			"length": length,
			"index": index_root,
			"middle": middle_root,
			"along": along,
			"frame": Basis(along, Vector3.BACK.cross(along), Vector3.BACK),
			"palm": skin.get("palm", length * PALM_SKIN),
			"radii": skin.get("radii", {}),
		}
	_fists[suffix] = fist
	return fist

## The real hand of the character mesh, in skeleton units: how deep the palm skin lies below
## the hand bone (the most raised skin under the middle of the palm), and the radius of each
## digit bone (the median distance of its skin from the bone's axis). A held item is laid on
## that skin and the fingers stop where their own skin meets it, so a chunky toy hand does
## not swallow what it holds. Measured once per character scene and side.
func _hand_skin(suffix: String, hand: int, middle_root: Vector3, length: float) -> Dictionary:
	var key: String = "%s:%s" % [_rig.scene.scene_file_path if _rig.scene else "", suffix]
	if _hand_skins.has(key):
		return _hand_skins[key]
	var digits: Dictionary = {}
	for digit: String in ["index", "middle", "ring", "pinky", "thumb"]:
		for segment: int in range(1, 4):
			var bone: int = _rig.bone("%s.%02d.%s" % [digit, segment, suffix])
			if bone >= 0:
				digits[bone] = PackedFloat32Array()
	var palm: float = -1.0
	for node: Node in _rig.skeleton.find_children("*", "MeshInstance3D", true, false):
		var shown: MeshInstance3D = node as MeshInstance3D
		if not shown.skin or not shown.mesh:
			continue
		var binds: Dictionary = {}
		for bind: int in shown.skin.get_bind_count():
			var bone: int = shown.skin.get_bind_bone(bind)
			binds[bind] = bone if bone >= 0 else _rig.skeleton.find_bone(shown.skin.get_bind_name(bind))
		for surface: int in shown.mesh.get_surface_count():
			var arrays: Array = shown.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			if bones.is_empty() or points.is_empty():
				continue
			var per: int = bones.size() / points.size()
			for vertex: int in points.size():
				# The bone that carries most of the vertex, when it carries most of it.
				var bind: int = -1
				var weight: float = 0.6
				for k: int in per:
					if weights[vertex * per + k] > weight:
						weight = weights[vertex * per + k]
						bind = bones[vertex * per + k]
				var bone: int = binds.get(bind, -1)
				if bone != hand and not digits.has(bone):
					continue
				var local: Vector3 = shown.skin.get_bind_pose(bind) * points[vertex]
				if bone == hand:
					if absf(local.x - middle_root.x) < length * 0.3 and local.y > length * 0.35 and local.y < length * 0.85:
						palm = maxf(palm, -local.z)
				else:
					(digits[bone] as PackedFloat32Array).append(Vector2(local.x, local.z).length())
	var radii: Dictionary = {}
	for bone: int in digits:
		var spread: PackedFloat32Array = digits[bone]
		if spread.size() >= 8:
			spread.sort()
			radii[bone] = spread[spread.size() / 2]
	var measured: Dictionary = {"radii": radii}
	if palm > 0.0:
		measured["palm"] = palm
	_hand_skins[key] = measured
	return measured

## The radius of a digit in world units: its bones' measured skin, or `fallback` palm lengths.
func _digit_radius(fist: Dictionary, chain: Array, fallback: float) -> float:
	var radii: Dictionary = fist["radii"]
	var sum: float = 0.0
	var count: int = 0
	for joint: Dictionary in chain:
		if radii.has(joint["bone"]):
			sum += float(radii[joint["bone"]])
			count += 1
	var radius: float = sum / count if count > 0 else fallback * float(fist["length"])
	return radius * _rig.skeleton.global_basis.get_scale().x

## The point of the palm laid on the held part, in hand space: on the line the part runs along
## through the fist, under the middle finger, `hold.seat` palm lengths from the wrist.
static func fist_palm(fist: Dictionary, hold: HandHold) -> Vector3:
	var length: float = fist["length"]
	var index_root: Vector3 = fist["index"]
	var along: Vector3 = fist["along"]
	var root: Vector3 = Vector3(index_root.x, length * hold.seat, -float(fist["palm"]))
	return root - along * ((index_root.x - (fist["middle"] as Vector3).x) / along.x)

static func obstacle_gap(point: Vector3, capsules: Array) -> float:
	var nearest: float = GripField.FAR
	for capsule: Array in capsules:
		var from: Vector3 = capsule[0]
		var span: Vector3 = (capsule[1] as Vector3) - from
		var t: float = clampf((point - from).dot(span) / maxf(span.length_squared(), 0.0000001), 0.0, 1.0)
		nearest = minf(nearest, point.distance_to(from + span * t) - float(capsule[2]))
	return nearest

## The joints of one digit from its root: bone index, rest origin and rotation, and the
## length of the segment it moves.
func _digit_chain(digit: String, suffix: String, count: int) -> Array:
	var chain: Array = []
	for segment: int in range(1, count + 1):
		var bone: int = _rig.bone("%s.%02d.%s" % [digit, segment, suffix])
		if bone < 0:
			return []
		var rest: Transform3D = _rig.skeleton.get_bone_rest(bone)
		chain.append({"bone": bone, "origin": rest.origin, "rotation": rest.basis.get_rotation_quaternion(), "length": 0.0})
	for segment: int in count:
		var next: float = (chain[segment + 1]["origin"] as Vector3).length() if segment + 1 < count else float(chain[segment - 1]["length"]) * 0.85
		chain[segment]["length"] = next
	return chain

func _digit_segments(palm: Transform3D, chain: Array, rotations: Array, radius: float) -> Array:
	var at: Transform3D = palm
	var segments: Array = []
	for joint: int in chain.size():
		at = at * Transform3D(Basis(rotations[joint] as Quaternion), chain[joint]["origin"])
		segments.append([at.origin, at * Vector3(0.0, float(chain[joint]["length"]), 0.0), radius])
	return segments

## The first segment from `start` on that touches the item or an obstacle, or -1.
func _touching(segments: Array, start: int, hold: HandHold, obstacles: Array) -> int:
	for joint: int in range(start, segments.size()):
		var segment: Array = segments[joint]
		for along: float in [0.35, 0.7, 1.0]:
			var point: Vector3 = (segment[0] as Vector3).lerp(segment[1], along)
			if minf(hold.gap(point), obstacle_gap(point, obstacles)) < float(segment[2]):
				return joint
	return -1

static func _curled(chain: Array, angles: PackedFloat32Array) -> Array:
	var rotations: Array = []
	for joint: int in chain.size():
		rotations.append((chain[joint]["rotation"] as Quaternion) * Quaternion(Vector3.RIGHT, -angles[joint]))
	return rotations

## Close a finger the way a hand closes on a shape: all joints together until a segment
## meets the item, then the joints past it go on until they meet it too or are fully bent.
func _close_finger(palm: Transform3D, chain: Array, hold: HandHold, obstacles: Array, radius: float) -> PackedFloat32Array:
	var angles: PackedFloat32Array = PackedFloat32Array()
	angles.resize(chain.size())
	var start: int = 0
	while start < chain.size():
		var from: PackedFloat32Array = angles.duplicate()
		var to: PackedFloat32Array = angles.duplicate()
		for joint: int in range(start, chain.size()):
			to[joint] = FINGER_REACH[joint] * hold.closure
		if _touching(_digit_segments(palm, chain, _curled(chain, to), radius), start, hold, obstacles) < 0:
			return to
		var blocked: int = _touching(_digit_segments(palm, chain, _curled(chain, from), radius), start, hold, obstacles)
		if blocked < 0:
			var low: float = 0.0
			var high: float = 1.0
			for step: int in 7:
				var middle: float = (low + high) * 0.5
				if _touching(_digit_segments(palm, chain, _curled(chain, _between(from, to, middle)), radius), start, hold, obstacles) >= 0:
					high = middle
				else:
					low = middle
			angles = _between(from, to, low)
			blocked = maxi(start, _touching(_digit_segments(palm, chain, _curled(chain, _between(from, to, high)), radius), start, hold, obstacles))
		start = blocked + 1
	return angles

static func _between(from: PackedFloat32Array, to: PackedFloat32Array, t: float) -> PackedFloat32Array:
	var mixed: PackedFloat32Array = from.duplicate()
	for joint: int in mixed.size():
		mixed[joint] = lerpf(from[joint], to[joint], t)
	return mixed

## Close the fingers on the hold, then bring the thumb across from the other side of the
## item over the closed fingers until it meets them or the item.
func close_hand(suffix: String, hold: HandHold, weight: float, obstacles: Array) -> Array:
	var fist: Dictionary = fist_of(suffix)
	_rig.skeleton.force_update_all_bone_transforms()
	var palm: Transform3D = _rig.skeleton.global_transform * _rig.skeleton.get_bone_global_pose(_rig.bone("hand." + suffix))
	var scale: float = _rig.skeleton.global_basis.get_scale().x
	var length: float = fist["length"]
	var capsules: Array = []
	for digit: String in ["index", "middle", "ring", "pinky"]:
		var chain: Array = _digit_chain(digit, suffix, 3)
		# A stub that never left the palm (the hands have four digits) holds nothing.
		if chain.is_empty() or (chain[0]["origin"] as Vector3).length() < length * 0.5:
			continue
		var radius: float = _digit_radius(fist, chain, FINGER_RADIUS)
		var rotations: Array = _curled(chain, _close_finger(palm, chain, hold, obstacles, radius))
		capsules.append_array(_digit_segments(palm, chain, rotations, radius))
		_apply_digit(chain, rotations, weight)
	var thumb: Array = _digit_chain("thumb", suffix, 2)
	if thumb.size() < 2:
		return capsules
	var radius: float = _digit_radius(fist, thumb, THUMB_RADIUS)
	var finger: float = capsules[0][2] if not capsules.is_empty() else FINGER_RADIUS * length * scale
	var frame: Basis = hold.frame()
	var palm_at: Vector3 = palm * fist_palm(fist, hold)
	# Across the item from the palm, laid over the fingers toward the index side.
	var through: float = 0.004
	while through < 0.16 and hold.gap(palm_at - frame.z * through) <= 0.0:
		through += 0.003
	var target: Vector3 = palm_at - frame.z * (through + finger * 2.0) + frame.x * length * scale * 0.3
	# Over the middle joints of the first two closed fingers, as a fist locks round a handle.
	if capsules.size() >= 5:
		target = ((capsules[1][0] as Vector3) + (capsules[1][1] as Vector3) + (capsules[4][0] as Vector3) + (capsules[4][1] as Vector3)) * 0.25
	var root_rotation: Quaternion = thumb[0]["rotation"]
	var toward: Vector3 = (palm.affine_inverse() * target - (thumb[0]["origin"] as Vector3)).normalized()
	var open: Vector3 = (Basis(root_rotation) * Vector3.UP).normalized()
	var opposition: Quaternion = Quaternion(open, toward) if not toward.is_zero_approx() else Quaternion.IDENTITY
	var angle: float = opposition.get_angle()
	var opposed: Quaternion = Quaternion.IDENTITY.slerp(opposition, minf(1.0, THUMB_OPPOSITION / maxf(angle, 0.001))) * root_rotation
	# Only the tip stops the thumb: its root sits beside the index knuckle from the start.
	var blockers: Array = obstacles + capsules
	var closing: float = 1.0
	if _touching(_digit_segments(palm, thumb, _thumb_rotations(thumb, opposed, 1.0, hold.closure), radius), 1, hold, blockers) >= 0:
		var low: float = 0.0
		var high: float = 1.0
		for step: int in 7:
			var middle: float = (low + high) * 0.5
			if _touching(_digit_segments(palm, thumb, _thumb_rotations(thumb, opposed, middle, hold.closure), radius), 1, hold, blockers) >= 0:
				high = middle
			else:
				low = middle
		closing = low
	var rotations: Array = _thumb_rotations(thumb, opposed, closing, hold.closure)
	capsules.append_array(_digit_segments(palm, thumb, rotations, radius))
	_apply_digit(thumb, rotations, weight)
	return capsules

static func _thumb_rotations(thumb: Array, opposed: Quaternion, t: float, closure: float) -> Array:
	return [(thumb[0]["rotation"] as Quaternion).slerp(opposed, t), (thumb[1]["rotation"] as Quaternion) * Quaternion(Vector3.RIGHT, -t * THUMB_CURL * closure)]

func _apply_digit(chain: Array, rotations: Array, weight: float) -> void:
	for joint: int in chain.size():
		var bone: int = chain[joint]["bone"]
		_rig.skeleton.set_bone_pose_rotation(bone, _rig.skeleton.get_bone_pose_rotation(bone).slerp(rotations[joint], weight))
