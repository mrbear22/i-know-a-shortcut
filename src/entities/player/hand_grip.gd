extends RefCounted
## What the hands hold and how they hold it: surface contacts (a palm on a ledge, a partner,
## a patient) and HandHolds around part of an item, blended in and out per side, the item
## shifted within reach, a fist laid on the hold with every finger closed on it, and the
## hands opening from their real release pose after a throw.
##
## State: per side, the contact and hold blends, the last contact and hold, the palm's place
## around a shaft, and the wrist pose remembered at a throw. `clear` drops them all when the
## body changes. Local to each peer: the world sends the contacts every frame from replicated
## item and body poses.
## Dependencies: the rig, the arm solver and the fingers.

const ModelRig = preload("res://src/entities/player/model_rig.gd")
const ArmIK = preload("res://src/entities/player/arm_ik.gd")
const Fingers = preload("res://src/entities/player/fingers.gd")

var _rig: ModelRig
var _ik: ArmIK
var _fingers: Fingers

func _init(rig: ModelRig, ik: ArmIK, fingers: Fingers) -> void:
	_rig = rig
	_ik = ik
	_fingers = fingers

func clear() -> void:
	_grip_blend.clear()
	_grip_points.clear()
	_hold_blend.clear()
	_holds.clear()
	_handle_palm_axes.clear()
	_throw_grip.clear()

## Hold a side fully on its contact (or fully off) from this frame.
func set_blend(side: int, weight: float) -> void:
	_grip_blend[side] = weight

func drop_contact(side: int) -> void:
	_grip_points.erase(side)

var _grip_blend: Dictionary = {}
var _grip_points: Dictionary = {}
var _hold_blend: Dictionary = {}
var _handle_palm_axes: Dictionary = {}
var _holds: Dictionary = {}
var _throw_grip: Dictionary = {}

## Hold contacts at full weight from the first frame: a hand linked to a partner's.
func pose_linked(contacts: Dictionary, delta: float) -> void:
	for side: int in contacts:
		_grip_blend[side] = 1.0
	pose_grip(contacts, delta, false)

func left_grip_body() -> RigidBody3D:
	var contact: Array = _grip_points.get(-1, [])
	return contact[5] as RigidBody3D if contact.size() > 5 and is_instance_valid(contact[5]) else null

func left_grip_span() -> Vector4:
	if not _rig.skeleton:
		return Vector4.ZERO
	var upper: int = _rig.bone("upper_arm." + _rig.left)
	var lower: int = _rig.bone("forearm." + _rig.left)
	var hand: int = _rig.bone("hand." + _rig.left)
	if mini(upper, mini(lower, hand)) < 0:
		return Vector4.ZERO
	_rig.skeleton.force_update_all_bone_transforms()
	var shoulder := _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(upper).origin)
	var elbow := _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(lower).origin)
	var wrist := _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(hand).origin)
	return Vector4(shoulder.x, shoulder.y, shoulder.z, shoulder.distance_to(elbow) + elbow.distance_to(wrist))

## Moves a hand target that lies inside the torso to just outside its surface.
## Points in front of the chest are pushed forward, the rest outward to the side.
func clear_of_torso(point: Vector3, side: int, margin: float = 0.07) -> Vector3:
	var bounds: Vector4 = _rig.torso_bounds()
	var local := _rig.model.global_transform.affine_inverse() * point
	if local.y < bounds.z - 0.05 or local.y > bounds.w + 0.05:
		return point
	var rx := bounds.x + margin
	var rz := bounds.y + margin
	var radial: Vector2 = Vector2(local.x / rx, local.z / rz)
	if radial.length_squared() >= 1.0:
		return point
	if radial.length_squared() < 0.0001:
		radial = Vector2(0.0, -1.0)
	if radial.y > -0.35 and radial.y < 0.35:
		radial.x = float(side) * maxf(absf(radial.x), 0.35)
	radial = radial.normalized()
	local.x = radial.x * rx
	local.z = radial.y * rz
	return _rig.model.global_transform * local

func pose_item_grip(contacts: Dictionary, delta: float, avoid_torso: bool, steady_elbows: bool, support_load: bool = false, shaft_grip: bool = true) -> void:
	for side: int in contacts:
		var uses_handle: bool = contacts[side] is HandHold
		_grip_blend[side] = 0.0 if uses_handle else 1.0
		_hold_blend[side] = 1.0 if uses_handle else 0.0
	pose_grip(contacts, delta, avoid_torso, steady_elbows, shaft_grip, support_load)

func remember_throw_grip(contacts: Dictionary) -> void:
	_throw_grip.clear()
	if not _rig.skeleton:
		return
	_rig.skeleton.force_update_all_bone_transforms()
	var to_model: Transform3D = _rig.model.global_transform.affine_inverse() * _rig.skeleton.global_transform
	for side: int in contacts:
		var suffix: String = _rig.right if side > 0 else _rig.left
		var wrist: int = _rig.bone("hand." + suffix)
		var elbow: int = _rig.bone("forearm." + suffix)
		if mini(wrist, elbow) >= 0:
			_throw_grip[side] = [to_model * _rig.skeleton.get_bone_global_pose(wrist), to_model * _rig.skeleton.get_bone_global_pose(elbow).origin]

func clear_throw_grip() -> void:
	_throw_grip.clear()

## Open the hands from their actual release pose, then let the arms follow through.
func pose_prop_release(elapsed: float, duration: float) -> void:
	if not _rig.skeleton:
		return
	var weight: float = 1.0 - smoothstep(0.08, duration, elapsed)
	var reach: float = smoothstep(0.0, 0.09, elapsed) * weight
	_hold_blend.clear()
	_grip_blend.clear()
	_holds.clear()
	_grip_points.clear()
	var into_skeleton: Transform3D = _rig.skeleton.global_transform.affine_inverse() * _rig.model.global_transform
	for side: int in _throw_grip:
		var suffix: String = _rig.right if side > 0 else _rig.left
		var arm: int = _rig.bone("upper_arm." + suffix)
		if arm < 0:
			continue
		var wrist: Transform3D = _throw_grip[side][0]
		wrist.origin += Vector3(side * 0.04, -0.14, -0.16) * reach
		var shoulder: Vector3 = _rig.skeleton.get_bone_global_pose(arm).origin
		var direction: Vector3 = (into_skeleton * wrist.origin - shoulder).normalized()
		var elbow: Vector3 = into_skeleton * (_throw_grip[side][1] as Vector3)
		var axis: Vector3 = (elbow - shoulder).slide(direction).normalized() if not direction.is_zero_approx() else Vector3.ZERO
		_ik.reach_wrist(suffix, side, _rig.model.global_transform * wrist, weight, 0.0, axis)
		_fingers.pose_digits(suffix, lerpf(_fingers.rest_curl, 0.0, weight * smoothstep(0.0, 0.08, elapsed)))

## Apply grip targets after the normal locomotion pose. The solve preserves bone lengths.
## A side may carry a surface contact (an Array) or a HandHold around part of an item.
func pose_grip(contacts: Dictionary, delta: float, avoid_torso: bool = true, steady_elbows: bool = false, shaft_grip: bool = true, support_load: bool = false) -> void:
	if not _rig.skeleton:
		return
	var closed: Array = []
	for side in [1, -1]:
		var suffix: String = _rig.right if side > 0 else _rig.left
		var entry: Variant = contacts.get(side)
		if not steady_elbows or not entry is HandHold:
			_ik.forget(side)
			_handle_palm_axes.erase(side)
		var contact: Array = entry if entry is Array else []
		var previous: Array = _grip_points.get(side, [])
		if not contact.is_empty():
			contact = contact.duplicate()
			if avoid_torso:
				contact[0] = clear_of_torso(contact[0], side)
			_grip_points[side] = contact
		var weight: float = move_toward(float(_grip_blend.get(side, 0.0)), 0.0 if contact.is_empty() else 1.0, delta * 9.0)
		_grip_blend[side] = weight
		if weight > 0.0 and not (contact.is_empty() and previous.is_empty()):
			_ik.solve_contact(suffix, side, contact if not contact.is_empty() else previous, weight, support_load)
		var grip_curl: float = float(_grip_points.get(side, [null, null, 0.0])[2])
		var wraps: float = weight if not contact.is_empty() and contact.size() > 5 else 0.0
		_fingers.pose_digits(suffix, lerpf(_fingers.rest_curl, grip_curl, weight), wraps)
		var hold: HandHold = entry as HandHold if entry is HandHold else null
		if hold:
			_holds[side] = hold
		var hold_weight: float = move_toward(float(_hold_blend.get(side, 0.0)), 1.0 if hold else 0.0, delta * 9.0)
		_hold_blend[side] = hold_weight
		if hold_weight > 0.0 and _holds.has(side):
			closed.append_array(_pose_hold(suffix, side, _holds[side], hold_weight, closed, delta if steady_elbows else 0.0, shaft_grip, support_load))
		elif hold_weight <= 0.0:
			_holds.erase(side)

## The shift that brings a held item within reach of both hands. With `toward_face` set the
## item is never pulled that way (a gun stock or binoculars into the face): it drops lower.
func fit_grip(contacts: Dictionary, toward_face := Vector3.ZERO, front_margin: float = -1.0, wrist_above_shoulder: float = INF) -> Vector3:
	if not _rig.skeleton:
		return Vector3.ZERO
	_rig.skeleton.force_update_all_bone_transforms()
	var keep_in_front: bool = front_margin >= 0.0
	var forward: Vector3 = -_rig.model.global_basis.z.normalized() if keep_in_front else Vector3.ZERO
	var chest: float = _rig.model.global_position.dot(forward) + _rig.torso_bounds().y + front_margin
	var reach_limits: Array = []
	var min_forward: float = -INF
	var max_up: float = INF
	for side: int in contacts:
		var suffix: String = _rig.right if side > 0 else _rig.left
		var upper: int = _rig.bone("upper_arm." + suffix)
		var lower: int = _rig.bone("forearm." + suffix)
		var hand: int = _rig.bone("hand." + suffix)
		if mini(upper, mini(lower, hand)) < 0:
			continue
		var wrist: Transform3D = _rig.skeleton.get_bone_global_pose(hand)
		var shoulder: Vector3 = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(upper).origin)
		var elbow: Vector3 = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(lower).origin)
		var wrist_at: Vector3 = _rig.skeleton.to_global(wrist.origin)
		var entry: Variant = contacts[side]
		var target: Vector3
		if entry is HandHold:
			# The near end must be reachable. Keep the entire sliding grip outside the chest.
			target = _hold_wrist(suffix, (entry as HandHold).slid(1.0), []).origin
			if keep_in_front:
				min_forward = maxf(min_forward, chest - _hold_wrist(suffix, entry, []).origin.dot(forward))
		else:
			target = _rig.skeleton.to_global(_ik.wrist_goal(suffix, entry, wrist)[0])
		if keep_in_front:
			min_forward = maxf(min_forward, chest - target.dot(forward))
		max_up = minf(max_up, maxf(-0.24, shoulder.y + wrist_above_shoulder - target.y))
		reach_limits.append([target - shoulder, (shoulder.distance_to(elbow) + elbow.distance_to(wrist_at)) * 0.96])
	# Give the wrists extra space when both arms can reach without stretching.
	var correction: Vector3 = forward * clampf(min_forward + 0.07, 0.0, 0.07)
	for pass_index: int in (2 if forward.is_zero_approx() and toward_face.is_zero_approx() else 8):
		for reach: Array in reach_limits:
			var span: Vector3 = reach[0] + correction
			var budget: float = reach[1]
			var step: Vector3 = span.limit_length(budget) - span
			if step.dot(toward_face) > 0.0:
				step = (step - toward_face * step.dot(toward_face)).normalized() * step.length()
			correction += step
		if keep_in_front:
			correction += forward * maxf(0.0, min_forward - correction.dot(forward))
		correction.y = minf(correction.y, max_up)
	return correction

## Hold one hand on an item: slide it where the arm reaches, lay the fist on the hold, then
## close every finger joint on the item. Returns the finger capsules [from, to, radius] in
## world space, which a second hand closes over instead of passing through.
func _pose_hold(suffix: String, side: int, hold: HandHold, weight: float, obstacles: Array, elbow_delta: float, shaft_grip: bool, support_load: bool) -> Array:
	if _fingers.fist_of(suffix).is_empty() or mini(_rig.bone("upper_arm." + suffix), _rig.bone("forearm." + suffix)) < 0:
		return []
	_rig.skeleton.force_update_all_bone_transforms()
	var reached: HandHold = _reachable_hold(suffix, hold, obstacles)
	var elbow_axis: Vector3 = Vector3.ZERO
	if elbow_delta > 0.0 and shaft_grip:
		var choice: Array = _shaft_hand_pose(suffix, side, reached, obstacles, elbow_delta)
		reached = choice[0]
		elbow_axis = choice[1]
	_ik.reach_wrist(suffix, side, _hold_wrist(suffix, reached, obstacles), weight, elbow_delta, elbow_axis, support_load, not shaft_grip)
	return _fingers.close_hand(suffix, reached, weight, obstacles)

## Choose both the palm's place around a shaft and the elbow that supports it.
func _shaft_hand_pose(suffix: String, side: int, hold: HandHold, obstacles: Array, delta: float) -> Array:
	var shoulder: Vector3 = _rig.skeleton.get_bone_global_pose(_rig.bone("upper_arm." + suffix)).origin
	var elbow: Vector3 = _rig.skeleton.get_bone_global_pose(_rig.bone("forearm." + suffix)).origin
	var hand: Vector3 = _rig.skeleton.get_bone_global_pose(_rig.bone("hand." + suffix)).origin
	var upper: float = shoulder.distance_to(elbow)
	var lower: float = elbow.distance_to(hand)
	if minf(upper, lower) < 0.003:
		return [hold, Vector3.ZERO]
	var to_skeleton: Transform3D = _rig.skeleton.global_transform.affine_inverse()
	var to_model: Transform3D = _rig.model.global_transform.affine_inverse() * _rig.skeleton.global_transform
	var elbow_pole: Vector3 = to_skeleton.basis * (_rig.model.global_basis * Vector3(side * 0.72, -1.0, 0.12))
	var into_handle: Basis = hold.space.basis.inverse() * _rig.model.global_basis
	var previous: Vector3 = (into_handle * (_handle_palm_axes.get(side, Vector3.ZERO) as Vector3)).slide(hold.thumb).normalized()
	var last_elbow: Vector3 = _ik.elbow_axis(side)
	var candidate: HandHold = hold.slid(0.0)
	var best_back: Vector3 = hold.back
	var best_axis: Vector3 = Vector3.ZERO
	var best_score: float = -INF
	var continuing: bool = not previous.is_zero_approx()
	var palm_step: float = delta * 16.0
	var samples: Array[float] = [0.0, PI / 6.0, -PI / 6.0, PI / 3.0, -PI / 3.0, PI / 2.0, -PI / 2.0, 2.0 * PI / 3.0, -2.0 * PI / 3.0, 5.0 * PI / 6.0, -5.0 * PI / 6.0, PI]
	if continuing:
		samples.append_array([-palm_step, -palm_step * 0.5, palm_step * 0.5, palm_step])
	for sample: float in samples:
		candidate.back = (previous if continuing else hold.back).rotated(hold.thumb, sample)
		var wrist: Transform3D = to_skeleton * _hold_wrist(suffix, candidate, obstacles)
		var reach: Array = ArmIK.arm_circle(shoulder, wrist.origin, upper, lower)
		if reach.is_empty():
			continue
		var direction: Vector3 = reach[0]
		var end: Vector3 = reach[1]
		var center: Vector3 = reach[2]
		var radius: float = reach[3]
		var hand_axis: Vector3 = wrist.basis.y.normalized()
		var axis: Vector3 = elbow_pole.slide(direction).normalized()
		var old: Vector3 = last_elbow.slide(direction).normalized()
		if axis.is_zero_approx():
			axis = old
		axis = _ik.clear_elbow_axis(center, direction, axis, radius, end, shoulder, true)
		var joint: Vector3 = center + axis * radius
		var alignment: float = (end - joint).normalized().dot(hand_axis)
		var score: float = alignment - 2.0 * maxf(0.0, 0.38 - alignment) - 5.0 * end.distance_to(wrist.origin)
		score += 0.72 * axis.dot(old) + 0.90 * candidate.back.dot(previous)
		var elbow_height: float = (to_model * joint).y
		var ceiling: float = minf((to_model * shoulder).y - 0.025, (to_model * end).y + 0.07)
		score -= 24.0 * maxf(0.0, elbow_height - ceiling)
		var clearance: float = _ik.torso_segment_clearance(to_model * joint, to_model * end)
		score -= 5.0 * maxf(0.0, 1.0 - clearance)
		if score > best_score:
			best_score = score
			best_back = candidate.back
			best_axis = axis
	candidate.back = best_back
	_handle_palm_axes[side] = into_handle.inverse() * best_back
	return [candidate, best_axis]

## Where the wrist goes for a hold, in world space: the fist frame laid on the hold's frame,
## the palm on the first surface met coming in from the back of the hand.
func _hold_wrist(suffix: String, hold: HandHold, obstacles: Array) -> Transform3D:
	var fist: Dictionary = _fingers.fist_of(suffix)
	if fist.is_empty():
		return Transform3D(Basis.IDENTITY, hold.space * hold.origin)
	var turn: Basis = hold.frame() * (fist["frame"] as Basis).transposed()
	var palm: Vector3 = Fingers.fist_palm(fist, hold)
	var scale: float = _rig.skeleton.global_basis.get_scale().x
	var wrist: Transform3D = Transform3D(turn, _palm_point(hold, obstacles) - turn * palm * scale)
	return wrist

func _palm_point(hold: HandHold, obstacles: Array) -> Vector3:
	var back: Vector3 = (hold.space.basis * hold.back).normalized()
	var start: Vector3 = hold.space * hold.origin + back * 0.16
	var travelled: float = 0.0
	while travelled <= 0.26:
		var point: Vector3 = start - back * travelled
		var gap: float = minf(hold.gap(point), Fingers.obstacle_gap(point, obstacles))
		if gap <= 0.002:
			return point
		travelled += clampf(gap * 0.8, 0.0015, 0.012)
	return hold.space * hold.origin

## A hold that may slide (a support hand along a fore-end or handle) stops at the first point
## the arm reaches.
func _reachable_hold(suffix: String, hold: HandHold, obstacles: Array) -> HandHold:
	if hold.slide_to.is_equal_approx(hold.origin):
		return hold
	var reach: Array = _ik.arm_reach(suffix)
	var shoulder: Vector3 = reach[0]
	var budget: float = reach[1]
	if shoulder.distance_to(_hold_wrist(suffix, hold, obstacles).origin) <= budget:
		return hold
	var low: float = 0.0
	var high: float = 1.0
	for step: int in 8:
		var middle: float = (low + high) * 0.5
		if shoulder.distance_to(_hold_wrist(suffix, hold.slid(middle), obstacles).origin) <= budget:
			high = middle
		else:
			low = middle
	return hold.slid(high)
