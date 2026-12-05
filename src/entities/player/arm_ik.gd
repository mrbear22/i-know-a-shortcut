extends RefCounted
## Two-bone arm solving for the toy explorers: brings a wrist to a surface contact or to a
## hand frame while bones keep their length, swings the elbow round the shoulder-to-wrist line
## to spare the wrist and clear the torso, lets the forearm make the turn of the palm, and
## keeps every wrist within its natural range. A support arm may stretch to a load just out
## of reach.
##
## State: per side, the last elbow axis and forearm roll (so steady holds do not flip), and the
## bone lengths a support arm stretched this frame, restored before the next base pose
## (`restore_lengths`). `clear` drops them all when the body changes. Local to each peer.
## Dependencies: the rig only. The hand grip and the special poses drive it.

const ModelRig = preload("res://src/entities/player/model_rig.gd")

var _rig: ModelRig

func _init(rig: ModelRig) -> void:
	_rig = rig

func clear() -> void:
	_elbow_axes.clear()
	_forearm_rolls.clear()
	_support_arm_positions.clear()

## Forget a side's elbow and forearm continuity.
func forget(side: int) -> void:
	_elbow_axes.erase(side)
	_forearm_rolls.erase(side)

func elbow_axis(side: int) -> Vector3:
	return _elbow_axes.get(side, Vector3.ZERO)

## Give back the arm lengths stretched by `_extend_support_arm` before a new base pose.
func restore_lengths() -> void:
	for bone: int in _support_arm_positions:
		_rig.skeleton.set_bone_pose_position(bone, _support_arm_positions[bone])
	_support_arm_positions.clear()

var _elbow_axes: Dictionary = {}
var _forearm_rolls: Dictionary = {}
var _support_arm_positions: Dictionary = {}

func wrist_goal(suffix: String, contact: Array, wrist: Transform3D) -> Array:
	var to_skeleton := _rig.skeleton.global_transform.affine_inverse()
	var surface_normal: Vector3 = contact[1]
	var normal := (to_skeleton.basis * surface_normal).normalized()
	var contact_position: Vector3 = contact[0]
	var clearance := float(contact[3]) if contact.size() > 3 else 0.045
	var aim := to_skeleton * contact_position + normal * clearance
	var finger_direction: Vector3 = Vector3.ZERO
	if contact.size() > 5:
		var preferred: Vector3 = contact[5]
		finger_direction = (to_skeleton.basis * preferred).slide(normal).normalized()
		if not finger_direction.is_zero_approx():
			var knuckle: int = _rig.bone("middle.01." + suffix)
			var palm_offset: float = 0.050
			if knuckle >= 0:
				palm_offset = clampf(wrist.origin.distance_to(_rig.skeleton.get_bone_global_pose(knuckle).origin) * 0.57, 0.015, 0.095)
			aim -= finger_direction * palm_offset
	return [aim, normal, finger_direction]

## Extend the toy arms by just the missing reach, distributing it across both segments.
## The unmodified lengths are restored before the next base animation pose.
func _extend_support_arm(lower: int, hand: int, length: float, distance: float) -> float:
	var ratio: float = clampf((distance + 0.006) / length, 1.0, 1.6)
	if ratio > 1.0:
		for bone: int in [lower, hand]:
			var original: Vector3 = _support_arm_positions.get(bone, _rig.skeleton.get_bone_pose_position(bone))
			_support_arm_positions[bone] = original
			_rig.skeleton.set_bone_pose_position(bone, original * ratio)
		_rig.skeleton.force_update_all_bone_transforms()
	return ratio

func solve_contact(suffix: String, side: int, contact: Array, weight: float, support_load: bool) -> void:
	var upper: int = _rig.bone("upper_arm." + suffix)
	var lower: int = _rig.bone("forearm." + suffix)
	var hand: int = _rig.bone("hand." + suffix)
	if mini(upper, mini(lower, hand)) < 0:
		return
	_rig.skeleton.force_update_all_bone_transforms()
	var shoulder: Transform3D = _rig.skeleton.get_bone_global_pose(upper)
	var elbow: Transform3D = _rig.skeleton.get_bone_global_pose(lower)
	var wrist: Transform3D = _rig.skeleton.get_bone_global_pose(hand)
	var to_skeleton := _rig.skeleton.global_transform.affine_inverse()
	var goal: Array = wrist_goal(suffix, contact, wrist)
	var aim: Vector3 = goal[0]
	var normal: Vector3 = goal[1]
	var finger_direction: Vector3 = goal[2]
	var handle_grip: bool = contact.size() > 6 and bool(contact[6]) and not finger_direction.is_zero_approx()
	var upper_length := shoulder.origin.distance_to(elbow.origin)
	var lower_length := elbow.origin.distance_to(wrist.origin)
	if minf(upper_length, lower_length) < 0.001:
		return
	var toward := aim - shoulder.origin
	var direction := toward.normalized()
	if direction.is_zero_approx():
		return
	var dragging: bool = contact.size() > 4 and contact[4]
	if support_load and not contact.is_empty():
		var ratio: float = _extend_support_arm(lower, hand, upper_length + lower_length, toward.length())
		elbow = _rig.skeleton.get_bone_global_pose(lower)
		wrist = _rig.skeleton.get_bone_global_pose(hand)
		upper_length *= ratio
		lower_length *= ratio
	var minimum := absf(upper_length - lower_length) + 0.002
	var maximum := upper_length + lower_length - 0.002
	if dragging:
		var squared := upper_length * upper_length + lower_length * lower_length
		var cross_term := 2.0 * upper_length * lower_length
		minimum = sqrt(squared + cross_term * cos(deg_to_rad(135.0)))
		maximum = sqrt(squared + cross_term * cos(deg_to_rad(9.0)))
	var distance: float = clampf(toward.length(), minimum, maximum)
	var across := (to_skeleton.basis * (_rig.model.global_basis * Vector3(side * 0.56, -1.0, 0.18))).normalized()
	if dragging:
		across = (to_skeleton.basis * (_rig.model.global_basis * Vector3(side * 0.71, -0.34, -0.38))).normalized()
	elif handle_grip and finger_direction.dot(_rig.model.global_basis.y.normalized()) > 0.7:
		# A hand steadying a load overhead, fingers up its side, keeps the elbow out wide to
		# its side and a little down, the forearm standing beside the head.
		across = (to_skeleton.basis * (_rig.model.global_basis * Vector3(side, -0.35, 0.0))).normalized()
	elif handle_grip:
		across = across.lerp(-finger_direction, 0.36).normalized()
	var axis := (across - direction * across.dot(direction)).normalized()
	if axis.is_zero_approx():
		return
	var projection := (upper_length * upper_length + distance * distance - lower_length * lower_length) / (2.0 * distance)
	var bend: float = sqrt(maxf(0.0, upper_length * upper_length - projection * projection))
	var end := shoulder.origin + direction * distance
	if handle_grip and not dragging:
		axis = _relaxed_elbow(suffix, side, axis, direction, shoulder.origin + direction * projection, bend, end, Basis(finger_direction.cross(normal), finger_direction, normal))
	var joint := shoulder.origin + direction * projection + axis * bend
	if dragging:
		var old_upper := (elbow.origin - shoulder.origin).normalized()
		var new_upper := (joint - shoulder.origin).normalized()
		var swing: Basis = Basis(Quaternion(old_upper, new_upper))
		var old_plane := swing * old_upper.cross(wrist.origin - elbow.origin)
		var new_plane := new_upper.cross(end - joint)
		var twist: float = 0.0
		if old_plane.length_squared() > 0.00001 and new_plane.length_squared() > 0.00001:
			twist = sin(old_plane.signed_angle_to(new_plane, new_upper)) * 1.05
		_rig.set_bone_basis(upper, Basis(new_upper, twist) * swing * shoulder.basis, weight)
	else:
		_rig.aim_bone(upper, shoulder.basis, elbow.origin - shoulder.origin, joint - shoulder.origin, weight)
	_rig.skeleton.force_update_all_bone_transforms()
	var posed_lower := _rig.skeleton.get_bone_global_pose(lower)
	var posed_hand := _rig.skeleton.get_bone_global_pose(hand)
	_rig.aim_bone(lower, posed_lower.basis, posed_hand.origin - posed_lower.origin, end - posed_lower.origin, weight)
	_rig.skeleton.force_update_all_bone_transforms()
	var palm_axis := (end - joint).normalized()
	if handle_grip:
		palm_axis = finger_direction
	elif not finger_direction.is_zero_approx():
		var flex: float = palm_axis.angle_to(finger_direction)
		palm_axis = palm_axis.slerp(finger_direction, minf(1.0, 0.79 / maxf(flex, 0.001))).normalized()
	var palm_normal := (normal - palm_axis * normal.dot(palm_axis)).normalized()
	if dragging:
		# Preserve the inherited wrist frame. The surface may turn almost 180°
		# as the patient rolls, so only limited axial rotation follows it.
		var inherited := _rig.skeleton.get_bone_global_pose(hand).basis.orthonormalized()
		var wrist_axis := inherited.y
		var desired := normal - wrist_axis * normal.dot(wrist_axis)
		var twist := 0.0 if desired.length_squared() < 0.0001 else inherited.z.signed_angle_to(desired, wrist_axis)
		_rig.set_bone_basis(hand, Basis(wrist_axis, sin(twist) * 0.43) * inherited, weight)
	elif not palm_normal.is_zero_approx():
		# The forearm turns to face the palm the right way, as a real one does; the wrist
		# itself only bends.
		var hand_basis: Basis = Basis(palm_axis.cross(palm_normal), palm_axis, palm_normal)
		var forearm: Basis = _rig.skeleton.get_bone_global_pose(lower).basis.orthonormalized()
		var rest: Quaternion = _rig.skeleton.get_bone_rest(hand).basis.get_rotation_quaternion()
		var relative: Quaternion = (rest.inverse() * (forearm.inverse() * hand_basis).get_rotation_quaternion()).normalized()
		_rig.set_bone_basis(lower, forearm * Basis(Vector3.UP, wrapf(2.0 * atan2(relative.y, relative.w), -PI, PI)), weight)
		_rig.skeleton.force_update_all_bone_transforms()
		_rig.set_bone_basis(hand, _wrist_within_limits(suffix, hand_basis), weight)

## How far a wrist bends past its natural range (1 at the limit) when the forearm runs along
## `forearm_dir` and the hand takes `hand_basis` (skeleton space), the forearm free to turn
## so the wrist never twists. The palm faces the hand's -Z and the thumb lies to one side
## along X: about 75° toward the palm, 65° back, 20° toward the thumb and 35° away.
func _wrist_strain(suffix: String, forearm_dir: Vector3, hand_basis: Basis) -> float:
	var hand: int = _rig.bone("hand." + suffix)
	var lower: int = _rig.bone("forearm." + suffix)
	var thumb: int = _rig.bone("thumb.01." + suffix)
	if mini(hand, lower) < 0:
		return 0.0
	var rest: Transform3D = _rig.skeleton.get_bone_global_rest(hand).orthonormalized()
	var neutral: Vector3 = (rest.basis.inverse() * (rest.origin - _rig.skeleton.get_bone_global_rest(lower).origin)).normalized()
	var thumb_side: float = signf((rest.affine_inverse() * _rig.skeleton.get_bone_global_rest(thumb).origin).x) if thumb >= 0 else 1.0
	var seen: Vector3 = (hand_basis.orthonormalized().inverse() * forearm_dir).normalized()
	if seen.dot(neutral) <= 0.0:
		return 1.0 + seen.angle_to(neutral)
	var flex: float = asin(clampf(seen.z, -1.0, 1.0)) - asin(clampf(neutral.z, -1.0, 1.0))
	var toward_thumb: float = (asin(clampf(seen.x, -1.0, 1.0)) - asin(clampf(neutral.x, -1.0, 1.0))) * -thumb_side
	var flex_limit: float = deg_to_rad(75.0 if flex > 0.0 else 65.0)
	var side_limit: float = deg_to_rad(20.0 if toward_thumb > 0.0 else 35.0)
	return Vector2(flex / flex_limit, toward_thumb / side_limit).length()

## `hand_basis` (skeleton space) as far as a wrist on the posed forearm can take it. The
## forearm makes the turn of the palm; whatever turn it could not make the wrist adds only up
## to MAX_WRIST_TWIST, and the wrist bends no further than _wrist_strain allows.
func _wrist_within_limits(suffix: String, hand_basis: Basis) -> Basis:
	var hand: int = _rig.bone("hand." + suffix)
	var lower: int = _rig.bone("forearm." + suffix)
	if mini(hand, lower) < 0:
		return hand_basis
	var forearm: Transform3D = _rig.skeleton.get_bone_global_pose(lower)
	var frame: Basis = forearm.basis.orthonormalized() * _rig.skeleton.get_bone_rest(hand).basis.orthonormalized()
	var relative: Quaternion = (frame.inverse() * hand_basis.orthonormalized()).get_rotation_quaternion()
	var twist: Quaternion = Quaternion(0.0, relative.y, 0.0, relative.w)
	if twist.length_squared() > 0.000001:
		twist = twist.normalized()
		var angle: float = wrapf(2.0 * atan2(twist.y, twist.w), -PI, PI)
		relative = relative * twist.inverse() * Quaternion(Vector3.UP, clampf(angle, -MAX_WRIST_TWIST, MAX_WRIST_TWIST))
	var along: Vector3 = (_rig.skeleton.get_bone_global_pose(hand).origin - forearm.origin).normalized()
	return _within_wrist_range(suffix, along, frame * Basis(relative))

## How far a wrist itself turns about the forearm: the forearm bones make the rest.
const MAX_WRIST_TWIST: float = 0.26

## `hand_basis` (skeleton space) turned toward the forearm, along `forearm_dir`, just enough
## that the wrist bends no further than it can. An arm at full length short of its hold
## points the hand at it instead of kinking the wrist to lay the palm on.
func _within_wrist_range(suffix: String, forearm_dir: Vector3, hand_basis: Basis) -> Basis:
	if _wrist_strain(suffix, forearm_dir, hand_basis) <= 1.0:
		return hand_basis
	var hand: int = _rig.bone("hand." + suffix)
	var rest: Transform3D = _rig.skeleton.get_bone_global_rest(hand).orthonormalized()
	var neutral: Vector3 = (rest.basis.inverse() * (rest.origin - _rig.skeleton.get_bone_global_rest(_rig.bone("forearm." + suffix)).origin)).normalized()
	var seen: Vector3 = (hand_basis.orthonormalized().inverse() * forearm_dir).normalized()
	var bent: Quaternion = hand_basis.orthonormalized().get_rotation_quaternion()
	var straight: Quaternion = (hand_basis.orthonormalized() * Basis(Quaternion(neutral, seen))).get_rotation_quaternion()
	var low: float = 0.0
	var high: float = 1.0
	for _step: int in 8:
		var middle: float = (low + high) * 0.5
		if _wrist_strain(suffix, forearm_dir, Basis(bent.slerp(straight, middle))) > 1.0:
			low = middle
		else:
			high = middle
	return Basis(bent.slerp(straight, high))

## The elbow swings round the shoulder-to-wrist line, from `axis` (toward the elbow, skeleton
## space), to where the wrist bends least toward the hand's `hand_basis`: a real arm turns
## the elbow out or down rather than kink the wrist. It keeps near `axis`, never tucks in
## across the body and stays below the shoulder line, so a forearm raised to the face comes
## up from below.
func _relaxed_elbow(suffix: String, side: int, axis: Vector3, direction: Vector3, center: Vector3, radius: float, end: Vector3, hand_basis: Basis) -> Vector3:
	var turn: Basis = _rig.skeleton.global_basis.orthonormalized().inverse()
	var outward: Vector3 = (turn * (_rig.model.global_basis * Vector3(side, 0.0, 0.0))).normalized()
	var up: Vector3 = (turn * _rig.model.global_basis.y).normalized()
	var best: Vector3 = axis
	var lowest: float = INF
	for step: int in range(-6, 7):
		var swing: float = step * deg_to_rad(15.0)
		var candidate: Vector3 = axis.rotated(direction, swing)
		var strain: float = _wrist_strain(suffix, (end - (center + candidate * radius)).normalized(), hand_basis)
		var cost: float = maxf(0.0, strain - 1.0) * 3.0 + strain * 0.1 + absf(swing) / PI * 0.6 			+ maxf(0.0, -candidate.dot(outward) - 0.2) * 2.0 + maxf(0.0, candidate.dot(up) + 0.2) * 4.0
		if cost < lowest:
			lowest = cost
			best = candidate
	return best

func arm_reach(suffix: String) -> Array:
	var shoulder: Vector3 = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(_rig.bone("upper_arm." + suffix)).origin)
	var elbow: Vector3 = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(_rig.bone("forearm." + suffix)).origin)
	var wrist: Vector3 = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(_rig.bone("hand." + suffix)).origin)
	return [shoulder, (shoulder.distance_to(elbow) + elbow.distance_to(wrist)) * 0.97]

## Bring the wrist to `wrist` (world). The elbow goes where the forearm runs on into the hand,
## so the wrist stays nearly straight, leaning down and out like a resting arm; the forearm
## then rolls with the hand, as a real forearm does, and the wrist only bends.
func reach_wrist(suffix: String, side: int, wrist: Transform3D, weight: float, elbow_delta: float, planned_elbow: Vector3, support_load: bool = false, open_grip: bool = false) -> void:
	var upper: int = _rig.bone("upper_arm." + suffix)
	var lower: int = _rig.bone("forearm." + suffix)
	var hand: int = _rig.bone("hand." + suffix)
	var to_skeleton: Transform3D = _rig.skeleton.global_transform.affine_inverse()
	var turn: Basis = _rig.skeleton.global_basis.orthonormalized().inverse()
	var shoulder: Transform3D = _rig.skeleton.get_bone_global_pose(upper)
	var elbow: Transform3D = _rig.skeleton.get_bone_global_pose(lower)
	var palm: Transform3D = _rig.skeleton.get_bone_global_pose(hand)
	var upper_length: float = shoulder.origin.distance_to(elbow.origin)
	var lower_length: float = elbow.origin.distance_to(palm.origin)
	if minf(upper_length, lower_length) < 0.001:
		return
	var goal: Vector3 = to_skeleton * wrist.origin
	var hand_basis: Basis = turn * wrist.basis
	if support_load:
		var ratio: float = _extend_support_arm(lower, hand, upper_length + lower_length, shoulder.origin.distance_to(goal))
		elbow = _rig.skeleton.get_bone_global_pose(lower)
		palm = _rig.skeleton.get_bone_global_pose(hand)
		upper_length *= ratio
		lower_length *= ratio
	var reach: Array = arm_circle(shoulder.origin, goal, upper_length, lower_length)
	if reach.is_empty():
		return
	var direction: Vector3 = reach[0]
	var end: Vector3 = reach[1]
	var elbow_center: Vector3 = reach[2]
	var bend_radius: float = reach[3]
	var resting: Vector3 = (turn * (_rig.model.global_basis * Vector3(side * 0.56, -1.0, 0.18))).normalized()
	var in_line: Vector3 = (end - hand_basis.y * lower_length - shoulder.origin).normalized()
	var across: Vector3 = resting * 0.45 + in_line * 0.55
	var axis: Vector3 = (across - direction * across.dot(direction)).normalized()
	var resting_axis: Vector3 = resting.slide(direction).normalized()
	if resting_axis.is_zero_approx():
		resting_axis = (turn * _rig.model.global_basis.x * side).slide(direction).normalized()
	var steady_elbows: bool = elbow_delta > 0.0
	if axis.is_zero_approx():
		axis = resting_axis
	elif steady_elbows and not resting_axis.is_zero_approx():
		var bend_turn: float = resting_axis.signed_angle_to(axis, direction)
		axis = resting_axis.rotated(direction, _limited_arm_roll(bend_turn, deg_to_rad(36.0)))
	axis = resting_axis if open_grip else _relaxed_elbow(suffix, side, axis, direction, elbow_center, bend_radius, end, hand_basis)
	if not planned_elbow.is_zero_approx():
		axis = _relaxed_elbow(suffix, side, planned_elbow, direction, elbow_center, bend_radius, end, hand_basis)
	elif steady_elbows:
		var last_axis: Vector3 = _elbow_axes.get(side, axis)
		last_axis = last_axis.slide(direction).normalized()
		if not last_axis.is_zero_approx() and not axis.is_zero_approx():
			var change: float = last_axis.signed_angle_to(axis, direction)
			var max_step: float = elbow_delta * TAU
			axis = last_axis.rotated(direction, clampf(change, -max_step, max_step))
	if steady_elbows:
		axis = clear_elbow_axis(elbow_center, direction, axis, bend_radius, end, shoulder.origin, not planned_elbow.is_zero_approx(), resting_axis if open_grip else Vector3.ZERO)
		_elbow_axes[side] = axis
	var joint: Vector3 = elbow_center + axis * bend_radius
	var upper_from: Vector3 = (elbow.origin - shoulder.origin).normalized()
	var upper_to: Vector3 = (joint - shoulder.origin).normalized()
	_rig.aim_bone(upper, shoulder.basis, upper_from, upper_to, weight)
	_rig.skeleton.force_update_all_bone_transforms()
	var posed_lower: Transform3D = _rig.skeleton.get_bone_global_pose(lower)
	var rest: Quaternion = _rig.skeleton.get_bone_rest(hand).basis.get_rotation_quaternion()
	_rig.aim_bone(lower, posed_lower.basis, _rig.skeleton.get_bone_global_pose(hand).origin - posed_lower.origin, end - posed_lower.origin, weight)
	_rig.skeleton.force_update_all_bone_transforms()
	var forearm: Basis = _rig.skeleton.get_bone_global_pose(lower).basis.orthonormalized()
	var relative: Quaternion = (rest.inverse() * (forearm.inverse() * hand_basis).get_rotation_quaternion()).normalized()
	var twist: float = wrapf(2.0 * atan2(relative.y, relative.w), -PI, PI)
	var forearm_roll: float = _limited_arm_roll(twist, deg_to_rad(85.0))
	if steady_elbows:
		var previous_roll: float = _forearm_rolls.get(side, forearm_roll)
		forearm_roll = move_toward(previous_roll, forearm_roll, elbow_delta * TAU)
		_forearm_rolls[side] = forearm_roll
	# Roll about the actual forearm, so the twist never moves the wrist.
	var arm_span: Vector3 = _rig.skeleton.get_bone_global_pose(hand).origin - _rig.skeleton.get_bone_global_pose(lower).origin
	var roll_axis: Vector3 = (forearm.inverse() * arm_span).normalized()
	_rig.set_bone_basis(lower, forearm * Basis(roll_axis, forearm_roll), weight)
	_rig.skeleton.force_update_all_bone_transforms()
	_rig.set_bone_basis(hand, _wrist_within_limits(suffix, hand_basis), weight)

static func arm_circle(shoulder: Vector3, wrist: Vector3, upper: float, lower: float) -> Array:
	var toward: Vector3 = wrist - shoulder
	if toward.is_zero_approx():
		return []
	var direction: Vector3 = toward.normalized()
	var minimum: float = sqrt(upper * upper + lower * lower + 2.0 * upper * lower * cos(deg_to_rad(150.0)))
	var distance: float = clampf(toward.length(), minimum, upper + lower - 0.002)
	var projection: float = (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var radius: float = sqrt(maxf(0.0, upper * upper - projection * projection))
	return [direction, shoulder + direction * distance, shoulder + direction * projection, radius]

static func _limited_arm_roll(angle: float, limit: float) -> float:
	# Both sides of the signed angle wrap converge to the same pose at 180 degrees.
	return clampf(angle, -limit, limit) * (1.0 - smoothstep(deg_to_rad(120.0), PI, absf(angle)))

## Search the circle of valid elbow positions so the wrist stays put and both bones keep
## their length. Start from the previous bend to stay on the same side of the body.
func clear_elbow_axis(center: Vector3, direction: Vector3, axis: Vector3, radius: float, wrist: Vector3, shoulder: Vector3, elbows_low: bool, pole: Vector3 = Vector3.ZERO) -> Vector3:
	if axis.dot(pole) < 0.0:
		axis = pole
	var model_space: Transform3D = _rig.model.global_transform.affine_inverse() * _rig.skeleton.global_transform
	var wrist_at: Vector3 = model_space * wrist
	var shoulder_at: Vector3 = model_space * shoulder
	var ceiling: float = minf(shoulder_at.y - 0.025, wrist_at.y + 0.07) if elbows_low else INF
	var start: Vector3 = model_space * (center + axis * radius)
	if radius < 0.001 or axis.is_zero_approx():
		return axis
	var start_clearance: float = _arm_torso_clearance(shoulder_at, start, wrist_at)
	if start_clearance >= 1.0 and start.y <= ceiling:
		return axis
	var fallback: Vector3 = axis
	var fallback_cost: float = _elbow_fallback_cost(start, wrist_at, ceiling, start_clearance)
	var step: float = PI / 12.0
	for index: int in range(1, 13):
		for turn_sign: float in [1.0, -1.0]:
			var far_angle: float = index * step
			var candidate: Vector3 = axis.rotated(direction, far_angle * turn_sign)
			if candidate.dot(pole) < 0.0:
				continue
			var point: Vector3 = model_space * (center + candidate * radius)
			var clearance: float = _arm_torso_clearance(shoulder_at, point, wrist_at)
			var cost: float = _elbow_fallback_cost(point, wrist_at, ceiling, clearance)
			if cost < fallback_cost:
				fallback = candidate
				fallback_cost = cost
			if clearance < 1.0 or point.y > ceiling:
				continue
			var near_angle: float = far_angle - step
			for refinement: int in 5:
				var middle: float = (near_angle + far_angle) * 0.5
				var test: Vector3 = axis.rotated(direction, middle * turn_sign)
				var test_point: Vector3 = model_space * (center + test * radius)
				if test_point.y <= ceiling and _arm_clears_torso(shoulder_at, test_point, wrist_at):
					far_angle = middle
				else:
					near_angle = middle
			return axis.rotated(direction, far_angle * turn_sign)
	return fallback

func _elbow_fallback_cost(elbow: Vector3, wrist: Vector3, ceiling: float, arm_clearance: float) -> float:
	var forearm_clearance: float = torso_segment_clearance(elbow, wrist)
	return maxf(0.0, elbow.y - ceiling) * 8.0 + maxf(0.0, 1.0 - forearm_clearance) * 2.0 + maxf(0.0, 1.0 - arm_clearance)

func _arm_clears_torso(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> bool:
	return _arm_torso_clearance(shoulder, elbow, wrist) >= 1.0

func _arm_torso_clearance(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> float:
	# The upper sleeve starts at the shoulder seam. Test the part beyond that seam.
	return minf(torso_segment_clearance(elbow, wrist), torso_segment_clearance(shoulder.lerp(elbow, 0.68), elbow))

## Squared distance from the torso axis in units of the padded torso radii.
func torso_segment_clearance(elbow: Vector3, wrist: Vector3) -> float:
	var bounds: Vector4 = _rig.torso_bounds()
	var span: Vector3 = wrist - elbow
	var first: float = 0.0
	var last: float = 1.0
	if absf(span.y) > 0.0001:
		var a: float = (bounds.z - elbow.y) / span.y
		var b: float = (bounds.w - elbow.y) / span.y
		first = maxf(first, minf(a, b))
		last = minf(last, maxf(a, b))
		if first > last:
			return INF
	elif elbow.y < bounds.z or elbow.y > bounds.w:
		return INF
	var radii := Vector2(bounds.x, bounds.y) + Vector2.ONE * 0.035
	var start: Vector2 = Vector2(elbow.x, elbow.z) / radii
	var travel: Vector2 = Vector2(span.x, span.z) / radii
	var nearest: float = clampf(-start.dot(travel) / maxf(travel.length_squared(), 0.000001), first, last)
	return (start + travel * nearest).length_squared()
