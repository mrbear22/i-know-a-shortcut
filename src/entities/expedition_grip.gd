class_name ExpeditionGrip extends RefCounted
## Geometry and hand targets shared by the authoritative carry pose and client visuals.

static func dimensions(item: RigidBody3D) -> Vector3:
	if item.has_meta("grip_dimensions"):
		return item.get_meta("grip_dimensions")
	for child in item.get_children():
		var collider := child as CollisionShape3D
		if not collider:
			continue
		var box := collider.shape as BoxShape3D
		if box:
			return box.size
		var capsule := collider.shape as CapsuleShape3D
		if capsule:
			return Vector3.ONE * capsule.radius * 2.0 + collider.basis.y.abs() * (capsule.height - capsule.radius * 2.0)
	return Vector3.ONE * 0.25

## Every carried item is held in both hands. A one-handed hold of a small item
## twisted the wrist at the side of the body.
static func two_handed(_item: RigidBody3D, _size: Vector3) -> bool:
	return true

static func axial_tool(item: RigidBody3D) -> bool:
	return bool(Content.item_value(String(item.get_meta("kind", "")), "axial", false))

static func placeable(item: RigidBody3D) -> bool:
	return item != null and RouteWeapons.kind(item) in RouteWeapons.BUILDING

static func long_axis(size: Vector3) -> int:
	if size.z > maxf(size.x, size.y) * 2.0:
		return Vector3.AXIS_Z
	if size.x > maxf(size.z, size.y) * 2.0:
		return Vector3.AXIS_X
	return -1

## Keep the pickup point inside the working reach of both arms, including when looking up or down.
const GRIP_DISTANCE: float = 0.49
const GRIP_REACH: float = 0.77
const GRIP_NEAR: float = 0.34
const PLACEMENT_CARRY: StringName = &"placement_carry"
const PLACEMENT_WANTED: StringName = &"placement_wanted"

static func _hold_height(eye_height: float, pitch: float) -> float:
	var shoulder: float = eye_height * 0.68
	return clampf(eye_height * 0.64 + pitch * 0.42, shoulder - 0.19, shoulder + 0.18)

## Turned toward the holder past the nearest hold, the wheel lifts the load onto the head
## over this much more of its travel.
const PULL_LIFT: float = 0.36

## In front the wheel moves the load between the arms' full reach and their nearest hold;
## drawn in past that, it goes up onto the head, and there it carries on along the holder's
## look direction over `span` (overhead_span), from its rear end over the head to its front.
static func held_reach(reach: float, span: float = 0.0) -> float:
	return clampf(reach, GRIP_NEAR - GRIP_DISTANCE - PULL_LIFT - span, GRIP_REACH - GRIP_DISTANCE)

## How far a plank or log overhead slides through the hands along its length: all of it,
## less where the hands cannot hold it at the ends. Nothing for another load.
static func overhead_span(item: RigidBody3D, _rotation: Vector3, pickup: Transform3D) -> float:
	var along: Vector3 = _gaze_axis(item, pickup)
	return maxf(0.0, along.abs().dot(dimensions(item)) - GRIP_END * 2.0) if not along.is_zero_approx() else 0.0

## The length of a plank or log in item space, pointed the way the holder looked along it
## when picking it up: overhead the wheel slides it that way through the hands, wherever
## it has been turned since, so turning it never moves the point in the hands. Zero for
## another load.
static func _gaze_axis(item: RigidBody3D, pickup: Transform3D) -> Vector3:
	var axis: int = long_axis(dimensions(item))
	if axis < 0:
		return Vector3.ZERO
	return _axis(axis) * (-1.0 if (pickup.basis * _axis(axis)).dot(Vector3.FORWARD) < 0.0 else 1.0)

## The point of the load in the hands, in item space, about which it turns and which
## constrain_placement keeps there: the picked point, or where a plank or log rests in the
## hands overhead once it is up there.
static func held_point(item: RigidBody3D, rotation: Vector3, reach: float, pickup: Transform3D) -> Vector3:
	var along: Vector3 = _gaze_axis(item, pickup)
	var span: float = overhead_span(item, rotation, pickup)
	var held: float = held_reach(reach, span)
	var near: float = GRIP_NEAR - GRIP_DISTANCE
	if along.is_zero_approx() or near - held < PULL_LIFT * 0.6:
		return pickup.origin
	return along * (clampf(near - PULL_LIFT - held, 0.0, span) - span * 0.5)

## Rotation keeps the picked point where it is. Pitch sets its height and the wheel moves it
## along the player's horizontal forward axis; drawn in past the nearest hold, the load rises
## in front of the face, goes back onto the head and then on along the look direction.
static func placement_pose(facing: Transform3D, item: RigidBody3D, rotation: Vector3, reach: float, eye_height: float, pitch: float, pickup: Transform3D) -> Transform3D:
	var basis: Basis = facing.basis * Basis.from_euler(rotation) * pickup.basis
	var span: float = overhead_span(item, rotation, pickup)
	var held: float = held_reach(reach, span)
	var near: float = GRIP_NEAR - GRIP_DISTANCE
	var lift: float = clampf((near - held) / PULL_LIFT, 0.0, 1.0)
	# It rises a little way out from the chest, clear of the body, then goes back.
	var distance: float = maxf(GRIP_DISTANCE + clampf(held, near, GRIP_REACH - GRIP_DISTANCE), TURN_CLEAR + _turn_radius(item)) + LIFT_CLEARANCE * smoothstep(0.0, 0.3, lift)
	var pose: Transform3D = _at_pivot(basis, facing * Vector3(0.0, _hold_height(eye_height, pitch), -distance), pickup.origin)
	if lift <= 0.0:
		return pose
	var overhead: Transform3D = _overhead(pose, dimensions(item), facing, eye_height)
	var along: Vector3 = _gaze_axis(item, pickup)
	if not along.is_zero_approx():
		# A plank or log rests on the hands over the head and turns about them. The wheel
		# slides it back through them, from its rear end to its front.
		var size: Vector3 = dimensions(item)
		var rest: float = (basis.orthonormalized().transposed() * Vector3.UP).abs().dot(size - along.abs() * size) * 0.5
		var hands: Vector3 = facing.origin - facing.basis.z.normalized() * OVERHEAD_FORWARD + Vector3.UP * (eye_height + HEAD_CLEAR + rest)
		overhead = _at_pivot(basis, hands, along * (clampf(near - PULL_LIFT - held, 0.0, span) - span * 0.5))
	var at: Vector3 = pose.origin.lerp(overhead.origin, smoothstep(0.6, 1.0, lift))
	at.y = lerpf(pose.origin.y, overhead.origin.y, smoothstep(0.0, 0.6, lift))
	return Transform3D(basis, at)

const LIFT_CLEARANCE: float = 0.08

static func _at_pivot(basis: Basis, pivot: Vector3, local_point: Vector3) -> Transform3D:
	return Transform3D(basis, pivot - basis * local_point)

## If the requested turn is blocked, move only as far around the same hand point as fits.
## Store the last clear pose relative to the player's facing so it follows a moving holder.
static func constrain_placement(item: RigidBody3D, wanted: Transform3D, facing: Transform3D, local_point: Vector3, holder: CharacterBody3D, mask: int, delta: float, picking_up: bool = false) -> Variant:
	var shapes: Array[CollisionShape3D] = colliders(item)
	var space: PhysicsDirectSpaceState3D = item.get_world_3d().direct_space_state
	# A load already held overhead has nowhere higher to go and rests on the holder's own
	# head: it turns there against the ground, walls and others only, a turn into them
	# stopping where it meets them so the load stays in the hands.
	var overhead: bool = not picking_up and (wanted * local_point).y - holder.global_position.y > float(holder.get_meta("eye_height", OVERHEAD_EYES))
	var excluded: Array[RID] = [item.get_rid()]
	if overhead:
		excluded.append(holder.get_rid())
	var query: PhysicsShapeQueryParameters3D = shape_query(mask, excluded)
	var current: Transform3D = item.global_transform
	var target: Transform3D = wanted
	var last: Array = item.get_meta(PLACEMENT_CARRY, [])
	var previous: Transform3D = facing * (last[0] as Transform3D) if not last.is_empty() else wanted
	var walking: bool = not last.is_empty() and (facing.origin - (last[2] as Vector3)).slide(Vector3.UP).length_squared() > 0.000004
	var sliding: bool = false
	if not picking_up:
		var raised: Transform3D = wanted if overhead else _lift_past_holder(item, wanted, local_point, holder, space, shapes, query)
		var pivot_y: float = move_toward((previous * local_point).y, (raised * local_point).y, delta * 3.6)
		target = raised.translated(Vector3.UP * (pivot_y - (raised * local_point).y))
	var pivot: Vector3 = target * local_point
	# Only a load the holder is not turning is swung aside by what it meets; a turn of the
	# holder's own goes only as far as it fits.
	var wanted_turn: Basis = (facing.basis.inverse() * wanted.basis).orthonormalized()
	var steered: bool = not wanted_turn.is_equal_approx(item.get_meta(PLACEMENT_WANTED, wanted_turn))
	item.set_meta(PLACEMENT_WANTED, wanted_turn)
	if not picking_up and not steered and not fits(space, shapes, query, target):
		var turned: Variant = _turned_aside(space, shapes, query, target, current.basis, pivot, local_point, facing)
		if turned != null:
			item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * turned, false, facing.origin])
			return turned
	# Sweep translation before trying the fallback for a blocked turn. A wheel step
	# that reaches a wall still moves the prop as far as that wall.
	if not picking_up and current.basis.is_equal_approx(target.basis):
		var swept: Transform3D = _move_around(space, shapes, query, current, target.origin, walking)
		sliding = not swept.origin.is_equal_approx(target.origin)
		item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * swept, sliding, facing.origin])
		return swept
	if not fits(space, shapes, query, target):
		if picking_up:
			# A load that would sink into the holder is lifted over the head as it lay.
			var raised: Transform3D = _lift_past_holder(item, wanted, local_point, holder, space, shapes, query)
			if fits(space, shapes, query, raised):
				item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * raised, false, facing.origin])
				return raised
			for yaw: float in [PI * 0.5, -PI * 0.5, PI]:
				target = _at_pivot(Basis(Vector3.UP, yaw) * wanted.basis, pivot, local_point)
				if fits(space, shapes, query, target):
					item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * target, false, facing.origin])
					return target
			# Wedged in everywhere, it is still taken up; the hands work it free afterwards.
			item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * raised, false, facing.origin])
			return raised
		if last.is_empty():
			previous = item.global_transform
		target = _at_pivot(previous.basis, pivot, local_point)
		if fits(space, shapes, query, target):
			var low: float = 0.0
			var high: float = 1.0
			for _step: int in 6:
				var middle: float = (low + high) * 0.5
				var trial: Transform3D = _at_pivot(previous.basis.slerp(wanted.basis, middle), pivot, local_point)
				if fits(space, shapes, query, trial):
					target = trial
					low = middle
				else:
					high = middle
		elif fits(space, shapes, query, previous):
			if current.basis.is_equal_approx(previous.basis):
				var motion: Vector3 = pivot - (current * local_point)
				target = _slide_placement(space, shapes, query, current, current.origin + motion, walking)
			else:
				target = previous
		else:
			var motion: Vector3 = (target * local_point) - (current * local_point)
			target = _slide_placement(space, shapes, query, current, current.origin + motion, walking)
			sliding = true
	if not picking_up:
		var hand_motion: Vector3 = (target * local_point) - (current * local_point)
		# As the holder comes around the obstacle, catch up by sliding from the real
		# pose. A clear destination on the far side cannot pull the load through a wall.
		if not last.is_empty() and last[1] and hand_motion.slide(Vector3.UP).length() > 0.20:
			target = _slide_placement(space, shapes, query, current, current.origin + hand_motion, walking)
			sliding = true
		elif current.basis.is_equal_approx(target.basis):
			var swept: Transform3D = _move_around(space, shapes, query, current, target.origin, walking)
			sliding = sliding or not swept.origin.is_equal_approx(target.origin)
			target = swept
	if overhead:
		target = _off_body(item, current, target, local_point, holder)
	item.set_meta(PLACEMENT_CARRY, [facing.affine_inverse() * target, sliding, facing.origin])
	return target

## A load overhead turned from `current` toward `target` about the point in the hands only as
## far as it keeps out of the holder below the eyes: it may rest on the head, but not pass
## through the face or body.
static func _off_body(item: RigidBody3D, current: Transform3D, target: Transform3D, local_point: Vector3, holder: CharacterBody3D) -> Transform3D:
	if not _into_body(item, target, holder) or _into_body(item, current, holder):
		return target
	var pivot: Vector3 = target * local_point
	var from: Quaternion = current.basis.orthonormalized().get_rotation_quaternion()
	var to: Quaternion = target.basis.orthonormalized().get_rotation_quaternion()
	var allowed: Transform3D = _at_pivot(current.basis, pivot, local_point)
	if _into_body(item, allowed, holder):
		return current
	var low: float = 0.0
	var high: float = 1.0
	for _step: int in 6:
		var middle: float = (low + high) * 0.5
		var trial: Transform3D = _at_pivot(Basis(from.slerp(to, middle)), pivot, local_point)
		if _into_body(item, trial, holder):
			high = middle
		else:
			low = middle
			allowed = trial
	return allowed

## Whether a load at `pose` reaches into the holder's round body, from the knees to the chin,
## or into the face below the eyes. Resting on the top of the head does not count.
static func _into_body(item: RigidBody3D, pose: Transform3D, holder: CharacterBody3D) -> bool:
	var half: Vector3 = dimensions(item) * 0.5
	var eyes: float = float(holder.get_meta("eye_height", OVERHEAD_EYES))
	var to_item: Transform3D = pose.orthonormalized().affine_inverse()
	for step: int in 9:
		var height: float = lerpf(0.3, eyes - 0.1, step / 8.0)
		var at: Vector3 = holder.global_position + Vector3.UP * height
		var radius: float = BODY_RADIUS if height < eyes - CHIN_DEPTH else FACE_RADIUS
		if (pose.orthonormalized() * (to_item * at).clamp(-half, half)).distance_to(at) < radius:
			return true
	return false

## The holder's round belly is this far round its middle, up to this far below the eyes; the
## face above is this far round.
const BODY_RADIUS: float = 0.42
const CHIN_DEPTH: float = 0.30
const FACE_RADIUS: float = 0.20

## A load pressed against something turns in the hands around the hand point, sideways or
## up and down, to the nearest angle that is free, as a plank swings when its end meets a
## tree. The angle nearest the one it already has wins, so it swings smoothly the way it is
## pushed. Null when no turn of up to a right angle frees it.
static func _turned_aside(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D], query: PhysicsShapeQueryParameters3D, wanted: Transform3D, current: Basis, pivot: Vector3, local_point: Vector3, facing: Transform3D) -> Variant:
	var across: Vector3 = facing.basis.x.normalized()
	var best: Variant = null
	var closest: float = INF
	for step: int in range(1, 19):
		for turn: float in [1.0, -1.0]:
			var angle: float = deg_to_rad(5.0 * step) * turn
			for axis: Vector3 in [Vector3.UP, across]:
				var basis: Basis = (Basis(axis, angle) * wanted.basis).orthonormalized()
				var distance: float = basis.get_rotation_quaternion().angle_to(current.orthonormalized().get_rotation_quaternion()) + absf(angle) * 0.25
				if distance >= closest:
					continue
				var candidate: Transform3D = _at_pivot(basis, pivot, local_point)
				if fits(space, shapes, query, candidate):
					best = candidate
					closest = distance
	return best

## Straight to the destination, or else up or down first and then across, or across and then
## up or down, whichever gets nearest: a load goes up past the head onto it and comes back
## down in front of it.
static func _move_around(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D], query: PhysicsShapeQueryParameters3D, current: Transform3D, destination: Vector3, walking: bool) -> Transform3D:
	var best: Transform3D = _slide_placement(space, shapes, query, current, destination, walking)
	if best.origin.is_equal_approx(destination):
		return best
	var level: Vector3 = Vector3(current.origin.x, destination.y, current.origin.z)
	var across: Vector3 = Vector3(destination.x, current.origin.y, destination.z)
	for corner: Vector3 in [level, across]:
		var turned: Transform3D = _slide_placement(space, shapes, query, current, corner, walking)
		if not turned.origin.is_equal_approx(corner):
			continue
		var reached: Transform3D = _slide_placement(space, shapes, query, turned, destination, walking)
		if reached.origin.distance_squared_to(destination) < best.origin.distance_squared_to(destination):
			best = reached
	return best

## A pinned load slides along the obstacle as the holder keeps moving.
static func _slide_placement(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D], query: PhysicsShapeQueryParameters3D, current: Transform3D, destination: Vector3, walking: bool) -> Transform3D:
	var motion: Vector3 = destination - current.origin
	if motion.is_zero_approx():
		return current
	if not fits(space, shapes, query, current):
		# At contact, overlap tolerance can report the starting pose as blocked.
		# Find a clear start a short distance along the requested motion.
		var clear_start: bool = false
		for separation: float in [0.003, 0.012, 0.03]:
			var trial: Transform3D = current.translated(motion.limit_length(separation))
			if fits(space, shapes, query, trial):
				current = trial
				motion = destination - current.origin
				clear_start = true
				break
		if not clear_start:
			# Wedged where it stands: the hands take it up again where it is free, rather
			# than the load holding the holder in place.
			var free: Transform3D = Transform3D(current.basis, destination)
			return free if fits(space, shapes, query, free) else current
	var fraction: float = sweep(space, shapes, query, current, motion)
	var stopped: Transform3D = current.translated(motion * fraction)
	if fraction >= 1.0 or not walking:
		return stopped
	query.motion = Vector3.ZERO
	for shape: CollisionShape3D in shapes:
		query.shape = shape.shape
		query.transform = stopped.translated(motion.normalized() * 0.012) * shape.transform
		var contact: Dictionary = space.get_rest_info(query)
		if not contact.is_empty():
			var along: Vector3 = (motion * (1.0 - fraction)).slide(contact["normal"])
			return stopped.translated(along * sweep(space, shapes, query, stopped, along))
	return stopped

## Raise only when the requested pose intersects the holder. Keep the pickup point over
## the same spot while the hands lift, and let the ordinary turn limit handle a low ceiling.
static func _lift_past_holder(item: RigidBody3D, wanted: Transform3D, local_point: Vector3, holder: CharacterBody3D, space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D], query: PhysicsShapeQueryParameters3D) -> Transform3D:
	if fits(space, shapes, query, wanted):
		return wanted
	var holder_query: PhysicsShapeQueryParameters3D = shape_query(holder.collision_layer, [item.get_rid()])
	var overlaps_holder: bool = false
	for shape: CollisionShape3D in shapes:
		holder_query.shape = shape.shape
		holder_query.transform = wanted * shape.transform
		for hit: Dictionary in space.intersect_shape(holder_query):
			if hit["rid"] == holder.get_rid():
				overlaps_holder = true
				break
		if overlaps_holder:
			break
	if not overlaps_holder:
		return wanted
	# However the hands hold it, the whole load may rise clear over the head.
	var height: float = (wanted.basis.orthonormalized().transposed() * Vector3.UP).abs().dot(dimensions(item))
	var top: float = holder.global_position.y + float(holder.get_meta("eye_height", 1.45)) + 0.34 + height
	var available_lift: float = top - (wanted * local_point).y
	var lift: float = 0.08
	while lift < available_lift + 0.08:
		var high: float = minf(lift, available_lift)
		var raised: Transform3D = wanted.translated(Vector3.UP * high)
		if fits(space, shapes, query, raised):
			var low: float = lift - 0.08
			for _step: int in 4:
				var middle: float = (low + high) * 0.5
				var trial: Transform3D = wanted.translated(Vector3.UP * middle)
				if fits(space, shapes, query, trial):
					high = middle
					raised = trial
				else:
					low = middle
			return raised
		lift += 0.08
	return wanted

## However it is turned, a load stays clear of the chest and belly: it is held further out,
## as it lay, so a plank picked up pointing at the holder stays pointing ahead. Only when
## that would push it out of reach is it lifted over the head, so every turn stays possible. Ends reaching out past the shoulders do not count, so a log carried
## across the body is still held close enough for the hands.
static func clear_of_body(pose: Transform3D, size: Vector3, surface: String, facing: Transform3D, eye_height: float) -> Transform3D:
	var near: float = near_side(pose, size, surface, facing)
	if near >= BODY_CLEAR:
		return pose
	var forward: Vector3 = -facing.basis.z.normalized()
	var pushed: Transform3D = pose.translated(forward * (BODY_CLEAR - near))
	return pushed.interpolate_with(_overhead(pose, size, facing, eye_height), smoothstep(MAX_PUSH, MAX_PUSH + LIFT_DEPTH, BODY_CLEAR - near))

## `pose` lifted onto the head, as it lies.
static func _overhead(pose: Transform3D, size: Vector3, facing: Transform3D, eye_height: float) -> Transform3D:
	var rise: float = (pose.basis.orthonormalized().transposed() * Vector3.UP).abs().dot(size) * 0.5
	return Transform3D(pose.basis, facing.origin - facing.basis.z.normalized() * OVERHEAD_FORWARD + Vector3.UP * (eye_height + HEAD_CLEAR + rise))

## How far in front of the holder's centre a carried load's near side stays: just outside
## the round toy belly so it neither touches nor sinks into it.
const BODY_CLEAR := 0.47
## Half the width of the toy body seen from the front, shoulders and belly.
const BODY_HALF_WIDTH := 0.46
## A load lifted overhead rests on the head: its underside this far above the eyes, on the
## top of the head itself (the fitted explorer's is 0.17 m above the eyes), so a hat sinks a
## little into it but the short arms reach it almost straight. Its centre is this far in front
## of the holder, over the head.
const HEAD_CLEAR := 0.17
const OVERHEAD_FORWARD := 0.06
## How far a load sunk into the body is pushed out ahead of it before it is lifted overhead
## instead, and how much deeper it sinks before it is fully overhead.
const MAX_PUSH := 1.3
const LIFT_DEPTH := 0.14
## A load whose underside is this high above the feet is held from below.
const HIGH_HOLD := 1.25

## The smallest distance in front of the holder of any surface point of the item that lies
## in front of the body (within its width, between the knees and the top of the head).
static func near_side(pose: Transform3D, size: Vector3, surface: String, facing: Transform3D) -> float:
	var forward: Vector3 = -facing.basis.z.normalized()
	var right: Vector3 = facing.basis.x.normalized()
	var half: Vector3 = size * 0.5
	var nearest: float = INF
	for i: int in 7:
		for j: int in 5:
			for k: int in 11:
				var unit := Vector3(i / 3.0 - 1.0, j / 2.0 - 1.0, k / 5.0 - 1.0)
				# Only the surface: one coordinate on its face, or the ellipsoid's shell.
				if surface == "ellipsoid":
					if unit.is_zero_approx():
						continue
					unit = unit.normalized()
				elif maxf(absf(unit.x), maxf(absf(unit.y), absf(unit.z))) < 0.999:
					continue
				var point: Vector3 = pose * (unit * half) - facing.origin
				if absf(point.dot(right)) > BODY_HALF_WIDTH or point.y < 0.25 or point.y > 1.95:
					continue
				nearest = minf(nearest, point.dot(forward))
	return nearest

## The basis is relative to the holder's facing, and the origin is the point on the item.
static func pickup_anchor(facing: Transform3D, item: RigidBody3D, point: Vector3) -> Transform3D:
	var reach: Vector3 = point if point.is_finite() else item.to_local(facing.origin + Vector3.UP * 0.66)
	var grip: Vector3 = _surface_point(item, reach)[0]
	return Transform3D(facing.basis.inverse() * item.global_basis.orthonormalized(), _grip_centre(item, grip))

## The point a turn keeps in the hands, in item space: on the line between the palms, which
## hold the load by its sides, so it turns about its own middle. Along a plank or log the
## hands stay where it was picked up.
static func _grip_centre(item: RigidBody3D, grip: Vector3) -> Vector3:
	var half: Vector3 = dimensions(item) * 0.5
	var axis: int = long_axis(half * 2.0)
	var centre := Vector3.ZERO
	if axis >= 0 and item.get_meta("grip_surface", "box") != "ellipsoid":
		var limit: float = maxf(0.0, half[axis] - GRIP_END)
		centre[axis] = clampf(grip[axis], -limit, limit)
	return centre

## How far in from the end of a plank or log the hands can hold it.
const GRIP_END: float = 0.12

## How far from the turning point any part of the load reaches as it turns, leaving out the
## length of a plank or log, whose turn toward the holder lifts it overhead instead.
static func _turn_radius(item: RigidBody3D) -> float:
	var half: Vector3 = dimensions(item) * 0.5
	if item.get_meta("grip_surface", "box") == "ellipsoid":
		return half[half.max_axis_index()]
	var reach: Vector3 = half
	var axis: int = long_axis(half * 2.0)
	if axis >= 0:
		reach[axis] = 0.0
	return reach.length()

## A load is held at least this far out from the holder's middle, beyond the turn radius, so
## it turns in the hands without meeting the body.
const TURN_CLEAR: float = 0.35

## How far to each side of the turning point the palms close on a load.
const GRIP_SPREAD: float = 0.20

static func _surface_point(item: RigidBody3D, probe: Vector3) -> Array:
	var half: Vector3 = (dimensions(item) * 0.5).max(Vector3.ONE * 0.01)
	if item.get_meta("grip_surface", "box") == "ellipsoid":
		var radial: Vector3 = probe / half
		var at: Vector3 = (radial.normalized() if not radial.is_zero_approx() else Vector3.UP) * half
		return [at, (at / (half * half)).normalized()]
	var at: Vector3 = probe.clamp(-half, half)
	var side: int = (half - at.abs()).min_axis_index()
	var normal := Vector3.ZERO
	normal[side] = -1.0 if at[side] < 0.0 else 1.0
	at[side] = normal[side] * half[side]
	return [at, normal]

## Where a palm rests on the load, in item space: [point, outward normal]. Each hand starts
## from the part of the load nearest its own reach, in front of its shoulder, then goes out to
## its side, down and back toward the body, and rests where that leaves the load: on the side
## of a narrow crate, under a broad plank, at the near end of a plank pointed ahead. A load
## held high or overhead is steadied from its sides, low on them, the way a box is carried on
## the head; one too wide or flat for that, such as a log across the shoulders or a plank,
## rests on the palms underneath, the hands a shoulder width apart.
static func palm_spot(item: RigidBody3D, player: Transform3D, side: int, high: bool, pickup: Variant = null) -> Array:
	var half: Vector3 = (dimensions(item) * 0.5).max(Vector3.ONE * 0.01)
	var resting: Variant = overhead_hold(item, player)
	if resting != null:
		# Both palms on the plank or log where it rests over the head, each from its side.
		var across: Vector3 = item.global_basis.orthonormalized().inverse() * (player.basis.x.normalized() * side + Vector3.DOWN * 0.6)
		return _exit(resting, across, half)
	var toward: Vector3 = player.basis.x.normalized() * side * (0.45 if high else 1.0) \
		+ Vector3.DOWN * (1.0 if high else 0.55) + player.basis.z.normalized() * (0.15 if high else 0.35)
	var reach: Vector3 = player * Vector3(side * HAND_SPACING, 0.0 if high else 0.80, -0.20 if high else -0.45)
	if pickup is Transform3D and not high:
		var pivot: Vector3 = item.to_global((pickup as Transform3D).origin)
		var grip_at: Vector3 = pivot + player.basis.x * side * GRIP_SPREAD
		# Keep the hands round the turning point wherever the wheel holds it. A stationary,
		# obstructed load can be held elsewhere along its surface while the player walks past it.
		var offset: Vector3 = (grip_at - reach).slide(Vector3.UP)
		if offset.length() < 0.22 + GRIP_REACH - GRIP_DISTANCE:
			reach = grip_at
		toward = player * Vector3(side * HAND_SPACING, reach.y - player.origin.y - 0.23, -0.12) - reach
	var to_item: Transform3D = item.global_transform.orthonormalized().affine_inverse()
	var direction: Vector3 = to_item.basis * toward
	if item.get_meta("grip_surface", "box") == "ellipsoid":
		var at: Vector3 = direction / (direction / half).length()
		return [at, (at / (half * half)).normalized()]
	var inner: Vector3 = (half - Vector3.ONE * 0.06).max(Vector3.ZERO)
	var start: Vector3 = (to_item * reach).clamp(-inner, inner)
	if high and (to_item.basis * Vector3.UP).abs().dot(half * 2.0) >= SIDE_HEIGHT:
		var beside: Array = _exit(start * 0.7, to_item.basis * (player.basis.x.normalized() * side), half)
		var at: Vector3 = item.global_transform * (beside[0] as Vector3) - player.origin
		if absf(at.dot(player.basis.x.normalized())) <= SIDE_REACH:
			return beside
	return _exit(start, direction, half)

## Where a plank or log overhead rests in the hands, in item space: the point of its length
## nearest the hands above the head, or null when it is not held there. Turning it overhead
## keeps that point in the hands (placement_pose).
static func overhead_hold(item: RigidBody3D, player: Transform3D) -> Variant:
	var size: Vector3 = dimensions(item)
	var axis: int = long_axis(size)
	if axis < 0:
		return null
	var hands: Vector3 = player.origin - player.basis.z.normalized() * OVERHEAD_FORWARD + Vector3.UP * (OVERHEAD_EYES + HEAD_CLEAR + minf(size[(axis + 1) % 3], size[(axis + 2) % 3]) * 0.5)
	var local: Vector3 = item.to_local(hands)
	var point := Vector3.ZERO
	point[axis] = clampf(local[axis], GRIP_END - size[axis] * 0.5, size[axis] * 0.5 - GRIP_END)
	return point if item.to_global(point).distance_to(hands) <= OVERHEAD_HOLD else null

## The eye height the hands overhead are reckoned from, and how near them the length of a
## plank or log passes when it rests in them.
const OVERHEAD_EYES: float = 1.45
const OVERHEAD_HOLD: float = 0.30

## A load overhead is held by its sides when they are no further than this to either side of
## the holder's centre and at least this tall; wider or flatter, from below.
const SIDE_REACH := 0.50
const SIDE_HEIGHT := 0.20

## [point, outward normal] where a line from `start` along `direction` leaves the box.
static func _exit(start: Vector3, direction: Vector3, half: Vector3) -> Array:
	var exit: float = INF
	var axis: int = 0
	for index: int in 3:
		if absf(direction[index]) > 0.0001:
			var distance: float = (half[index] * signf(direction[index]) - start[index]) / direction[index]
			if distance < exit:
				exit = distance
				axis = index
	return [start + direction * exit, _axis(axis) * signf(direction[axis])]

## How far to each side of the holder's centre a hand looks for its spot on a load.
const HAND_SPACING := 0.26

## Whether a load is held from below: carried high or lifted overhead. An authored hold,
## such as a phone raised to film, keeps its own hand placement.
static func held_high(item: RigidBody3D, player: Transform3D) -> bool:
	if Content.item_value(String(item.get_meta("kind", "")), "hold_position") is Array:
		return false
	var rise: float = (item.global_basis.orthonormalized().transposed() * Vector3.UP).abs().dot(dimensions(item)) * 0.5
	if item.global_position.y - rise - player.origin.y > HIGH_HOLD:
		return true
	# A load reaching down past the head, such as a log stood upright or pushed aside overhead,
	# is still held from above the head where it is within reach there.
	var above: Vector3 = player.origin + Vector3.UP * (OVERHEAD_EYES + HEAD_CLEAR)
	var half: Vector3 = dimensions(item) * 0.5
	var nearest: Vector3 = item.to_global(item.to_local(above).clamp(-half, half))
	return nearest.y - player.origin.y > OVERHEAD_EYES and nearest.distance_to(above) < OVERHEAD_REACH

## How far from the top of the head a load overhead can still be held.
const OVERHEAD_REACH: float = 0.60

## The thumb of a palm resting on a load, in item space: outward along the load and away
## from the body, never into the surface. Under a load overhead the palm faces up with the
## fingers pointing in at the other hand and the thumb back toward the body, so the forearm
## stands upright beneath it.
static func _thumb(item: RigidBody3D, player: Transform3D, side: int, normal: Vector3, high: bool) -> Vector3:
	var basis: Basis = item.global_basis.orthonormalized().inverse() * player.basis.orthonormalized()
	var thumb: Vector3 = (basis.z if high else basis.x * side + -basis.z * 0.5).slide(normal).normalized()
	return thumb if not thumb.is_zero_approx() else (-basis.z).slide(normal).normalized()

## Both hands on a carried plank, log, stone, crate or barrel as HandHolds, so the fingers
## close on the material's real shape. Empty without a model.
static func _shaped_holds(item: RigidBody3D, player: Transform3D, pickup: Variant) -> Dictionary:
	var visual: Node3D = item.get_node_or_null("Visual") as Node3D
	if not visual:
		visual = item
	var size: Vector3 = dimensions(item)
	var shape: GripField = GripField.of(visual, "%s %.2f %.2f %.2f" % [String(item.get_meta("kind", "")), size.x, size.y, size.z])
	if not shape:
		return {}
	var holds: Dictionary = {}
	for side: int in [1, -1]:
		var palm: Array = palm_spot(item, player, side, false, pickup)
		var at: Vector3 = palm[0]
		var normal: Vector3 = palm[1]
		var thumb: Vector3 = _thumb(item, player, side, normal, false)
		if thumb.is_zero_approx():
			return {}
		# Just inside the surface: the line the fingers close around.
		# The field is local to Visual, whose held transform is set from the item this frame.
		var hold: HandHold = HandHold.around(item.global_transform, shape, at - normal * 0.03, thumb, normal)
		hold.seat = 0.5
		hold.closure = 0.8
		holds[side] = hold
	return holds

static func _axis(index: int) -> Vector3:
	var unit := Vector3.ZERO
	unit[index] = 1.0
	return unit

static func colliders(item: RigidBody3D) -> Array[CollisionShape3D]:
	var shapes: Array[CollisionShape3D] = []
	for child: Node in item.get_children():
		if child is CollisionShape3D and not child.disabled and child.shape:
			shapes.append(child)
	return shapes

static func shape_query(mask: int, excluded: Array[RID]) -> PhysicsShapeQueryParameters3D:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.collision_mask = mask
	query.exclude = excluded
	return query

static func fits(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D],
		query: PhysicsShapeQueryParameters3D, pose: Transform3D) -> bool:
	query.motion = Vector3.ZERO
	for shape: CollisionShape3D in shapes:
		query.shape = shape.shape
		query.transform = pose * shape.transform
		if not space.intersect_shape(query, 1).is_empty():
			return false
	return true

static func sweep(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D],
		query: PhysicsShapeQueryParameters3D, from: Transform3D, motion: Vector3) -> float:
	query.motion = motion
	var fraction: float = 1.0
	for shape: CollisionShape3D in shapes:
		query.shape = shape.shape
		query.transform = from * shape.transform
		var hit: PackedFloat32Array = space.cast_motion(query)
		if not hit.is_empty():
			fraction = minf(fraction, hit[0])
	return fraction

## Try grips measured from the explorer, even if the item started inside geometry.
## When every grip is blocked, the item keeps the last clear pose relative to the holder.
## The holder's own body is not tested here: carry and placement poses already keep the
## load in front of the visible toy body (near_side), and the box-shaped collider of a
## round stone would otherwise catch on the walking capsule and refuse to turn.
static func constrain_carry(item: RigidBody3D, desired: Transform3D, holder: CharacterBody3D, mask: int) -> Transform3D:
	var shapes: Array[CollisionShape3D] = colliders(item)
	if shapes.is_empty():
		return desired
	var result: Array = _clear_carry(item, shapes, desired, holder, mask)
	var frame: Transform3D = holder.global_transform
	if result[1]:
		item.set_meta(CLEAR_CARRY, [holder.get_instance_id(), frame.affine_inverse() * (result[0] as Transform3D)])
		return result[0]
	var last: Array = item.get_meta(CLEAR_CARRY, [])
	if last.size() == 2 and int(last[0]) == holder.get_instance_id():
		var kept: Transform3D = frame * (last[1] as Transform3D)
		var space: PhysicsDirectSpaceState3D = item.get_world_3d().direct_space_state
		if fits(space, shapes, shape_query(mask, [item.get_rid(), holder.get_rid()]), kept):
			return kept
	return result[0]

## The meta key of the last carried pose that was clear of the world and the holder.
const CLEAR_CARRY: StringName = &"clear_carry"

## [pose, clear]: the first clear grip, or a tucked fallback that is not clear.
static func _clear_carry(item: RigidBody3D, shapes: Array[CollisionShape3D], desired: Transform3D, holder: CharacterBody3D, mask: int) -> Array:
	var space: PhysicsDirectSpaceState3D = item.get_world_3d().direct_space_state
	var query: PhysicsShapeQueryParameters3D = shape_query(mask, [item.get_rid(), holder.get_rid()])
	var shoulder: Vector3 = holder.global_position + Vector3.UP * 0.88
	var ray := PhysicsRayQueryParameters3D.create(shoulder, desired.origin, mask, [item.get_rid(), holder.get_rid()])
	ray.hit_from_inside = true
	if _available_grip(space, shapes, query, ray, desired):
		return [desired, true]

	var horizontal: Vector3 = (desired.origin - holder.global_position).slide(Vector3.UP)
	var closer: Transform3D = desired
	for retraction: float in [0.12, 0.18, 0.28, 0.42, 0.58]:
		closer.origin = desired.origin - horizontal * retraction
		if _available_grip(space, shapes, query, ray, closer):
			return [closer, true]
		var raised: Transform3D = closer.translated(Vector3.UP * 0.28)
		if _available_grip(space, shapes, query, ray, raised):
			return [raised, true]
	var side: Vector3 = horizontal.normalized().cross(Vector3.UP) * 0.28
	for offset: Vector3 in [side, -side]:
		var tucked: Transform3D = closer.translated(offset + Vector3.UP * 0.16)
		if _available_grip(space, shapes, query, ray, tucked):
			return [tucked, true]
	for lift: float in [0.30, 0.52]:
		var raised: Transform3D = desired.translated(Vector3.UP * lift)
		if _available_grip(space, shapes, query, ray, raised):
			return [raised, true]
	# A broad stone or crate turned in the hands sweeps its corners toward the chest: it is
	# held a little further out instead of refusing to turn.
	for distance: float in [0.14, 0.30, 0.46, 0.62, 0.80]:
		var forward: Transform3D = desired.translated(horizontal.normalized() * distance)
		if _available_grip(space, shapes, query, ray, forward):
			return [forward, true]
	# A fully blocked grip stays tucked in until the explorer moves or turns.
	return [closer.translated(Vector3.UP * 0.18), false]

static func _available_grip(space: PhysicsDirectSpaceState3D, shapes: Array[CollisionShape3D],
		query: PhysicsShapeQueryParameters3D, ray: PhysicsRayQueryParameters3D, pose: Transform3D) -> bool:
	ray.to = pose.origin
	return space.intersect_ray(ray).is_empty() and fits(space, shapes, query, pose)

static func carry_pose(player: Transform3D, item: RigidBody3D, rotation := Vector3.ZERO, reach: float = 0.0, eye_height: float = 1.45) -> Transform3D:
	if RouteWeapons.handled(item):
		var forward := -player.basis.z
		return RouteWeapons.held_pose(player, item, 1.45, Vector2(atan2(-forward.x, -forward.z), 0.0), RouteWeapons.SWING_REST, 0.0)
	var item_kind: String = String(item.get_meta("kind", ""))
	var held: Variant = Content.item_value(item_kind, "hold_position")
	if held is Array:
		# An authored hold, such as a phone raised upright in one hand to film.
		var turn: Array = Content.item_value(item_kind, "hold_rotation", [0.0, 0.0, 0.0])
		return player * Transform3D(Basis.from_euler(Vector3(turn[0], turn[1], turn[2]) * (PI / 180.0)), Vector3(held[0], held[1], held[2]))
	var size := dimensions(item)
	var both := two_handed(item, size)
	var long := size.z > maxf(size.x, size.y) * 2.0
	var yaw := PI * 0.5 if long else 0.0
	var depth := size.x if long else size.z
	# Held out past the round toy belly (about 0.45 m deep on the stoutest body), so the
	# item stays visible and never sinks into the shirt.
	var position := Vector3(0.0 if both else 0.27, 1.0 if both else 0.98, -0.47 - minf(depth * 0.5, 0.34))
	var tall := size.y > maxf(size.x, size.z) * 2.0
	if tall and not axial_tool(item):
		# A tall item is carried lying across the forearms, so it
		# neither crosses the face nor needs arms longer than a toy's.
		return player * Transform3D(Basis.from_euler(rotation) * Basis(Vector3.FORWARD, PI * 0.5),
			Vector3(0.0, 0.92, -0.50 - size.x * 0.5 - reach))
	if axial_tool(item) and long:
		var pitch := clampf(-rotation.x, -1.05, 1.45)
		var lift := smoothstep(0.0, 1.35, pitch)
		var chop := smoothstep(0.0, 1.0, -pitch)
		var bearing := rotation.y + 0.40 - 0.35 * lift + 0.26 * chop
		var plane := Basis(Vector3.UP, bearing)
		var blade_dir := plane * (Basis(Vector3.RIGHT, pitch) * Vector3.FORWARD)
		var pivot := Vector3(0.12 + 0.16 * lift - 0.18 * chop,
			1.04 + 0.31 * lift - 0.23 * chop, -0.42 + 0.18 * lift - 0.14 * chop)
		var grip_center := minf(size.z * 0.19, 0.26)
		var basis := plane * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, rotation.z)
		return player * Transform3D(basis, pivot + blade_dir * grip_center)
	position.z -= reach
	var pose: Transform3D = player * Transform3D(Basis.from_euler(rotation) * Basis(Vector3.UP, yaw), position)
	return clear_of_body(pose, size, String(item.get_meta("grip_surface", "box")), player, eye_height)

static func contacts(item: RigidBody3D, player: Transform3D, pickup: Variant = null) -> Dictionary:
	var markers: Dictionary = item.get_meta("grip_markers", {})
	if not markers.is_empty():
		# Authored sockets give the fist frame in the model: x toward the thumb, z toward the
		# back of the hand.
		var authored: Dictionary = {}
		var visual := item.get_node("Visual") as Node3D
		var space: Transform3D = item.global_transform
		var shape: GripField = GripField.of(visual, String(item.get_meta("kind", "")))
		for side: int in markers:
			var socket: Transform3D = visual.global_transform.affine_inverse() * (markers[side] as Node3D).global_transform
			authored[side] = HandHold.around(space, shape, socket.origin, socket.basis.x, socket.basis.z)
		return authored
	if RouteWeapons.handled(item):
		return RouteWeapons.contacts(item, player.basis)
	var half := dimensions(item) * 0.5
	var both := two_handed(item, half * 2.0)
	var long := half.z > maxf(half.x, half.y) * 2.0
	var length_axis: int = long_axis(half) if placeable(item) else -1
	var local_right := item.global_basis.inverse() * player.basis.x
	var local_forward := item.global_basis.inverse() * -player.basis.z
	var aperture := clampf(minf(half.x, minf(half.y, half.z)) * 2.0, 0.06, 0.45)
	var curl := lerpf(0.91, 0.32, inverse_lerp(0.06, 0.45, aperture))
	var result := {}
	var high: bool = held_high(item, player) or overhead_hold(item, player) != null
	if placeable(item) or high:
		# Wherever the load is turned, the hands hold it from its sides or from below rather
		# than pressing on the face toward the chest.
		# A load overhead is steadied by flat palms (see palm_spot), the handle flag laying
		# the fingers along their direction and turning the elbows out: a toy hand cannot
		# close round a log or crate that big.
		var holds: Dictionary = {} if high else _shaped_holds(item, player, pickup)
		if not holds.is_empty():
			return holds
		for side: int in [1, -1]:
			var palm: Array = palm_spot(item, player, side, high, pickup)
			var palm_normal: Vector3 = (item.global_basis * palm[1]).normalized()
			# Fingers up a side the hand steadies, in at the other hand under a load it lifts.
			var steadying: bool = absf(palm_normal.y) < 0.5
			var fingers: Vector3 = ((Vector3.UP if steadying else -player.basis.x * side) if high else -player.basis.z).slide(palm_normal).normalized()
			result[side] = [item.to_global(palm[0]), palm_normal, 0.35 if high else 0.78, 0.017, false, fingers if not fingers.is_zero_approx() else Vector3.DOWN, high]
		return result
	var grip_down := item.global_basis.inverse()*Vector3.DOWN
	var radial := Vector3(grip_down.x,grip_down.y,0.0).normalized()
	if radial.is_zero_approx():
		radial = Vector3.DOWN
	var axial_sign := -1.0 if local_right.z < -0.001 else 1.0
	var surface: String = item.get_meta("grip_surface", "box")
	if half.y > maxf(half.x, half.z) * 2.0 and not axial_tool(item):
		# Carried lying across the arms: both hands under the bundle, shoulder width apart.
		var along := signf(local_right.y) if absf(local_right.y) > 0.01 else 1.0
		var under := grip_down.normalized()
		for side in [1, -1]:
			var off := Vector3(0.0, along * side * minf(half.y * 0.6, 0.24), 0.0) + Vector3(under.x * half.x, 0.0, under.z * half.z)
			result[side] = [item.to_global(off), item.global_basis * under, 0.88]
		return result
	for side in ([1, -1] if both else [1]):
		var off := Vector3.ZERO
		var normal := Vector3.ZERO
		if long and axial_tool(item):
			off = radial * minf(half.x, half.y) * 0.58
			off.z = half.z * (0.73 if side > 0 else 0.08)
			normal = radial
			curl = 0.93
		elif length_axis >= 0:
			var across: int = Vector3.AXIS_X if length_axis == Vector3.AXIS_Z else Vector3.AXIS_Z
			var near_hand: Vector3 = item.to_local(player * Vector3(side * 0.31, 0.84, -0.55))
			var limit: float = maxf(0.0, half[length_axis] - 0.075)
			off[length_axis] = clampf(near_hand[length_axis], -limit, limit)
			var down: Vector2 = Vector2(grip_down[across], grip_down.y).normalized()
			var approach: Vector2 = Vector2(near_hand[across], near_hand.y).normalized() + down * 0.70
			approach += down * maxf(0.0, 0.25 - approach.dot(down))
			if approach.is_zero_approx():
				approach = Vector2(float(side), 0.0)
			var across_depth: float = half[across] / maxf(absf(approach.x), 0.0001)
			var vertical_depth: float = half.y / maxf(absf(approach.y), 0.0001)
			var radial_depth: float = minf(across_depth, vertical_depth)
			off[across] = approach.x * radial_depth
			off.y = approach.y * radial_depth
			normal[across if across_depth <= vertical_depth else Vector3.AXIS_Y] = signf(approach.x if across_depth <= vertical_depth else approach.y)
		elif long:
			off.z = axial_sign*side*minf(half.z*0.83,0.30)
			off.x = radial.x*half.x
			off.y = radial.y*half.y
			normal = radial
		elif placeable(item) and surface == "ellipsoid":
			# Reach the near side of a broad stone instead of wrapping around its widest part.
			var probe: Vector3 = player * Vector3(side * 0.31, 0.78, -0.12)
			probe.y = minf(probe.y, item.global_position.y - half.y * 0.28)
			off = item.to_local(probe)
		elif both:
			var axis := local_right.abs().max_axis_index()
			normal[axis] = signf(local_right[axis]) * side
			off[axis] = normal[axis] * half[axis]
			off.y = -half.y * 0.37
			off += -local_forward * minf(half.z * 0.62, 0.24)
		else:
			var axis := local_forward.abs().max_axis_index()
			normal[axis] = -signf(local_forward[axis])
			off = normal * half[axis] - Vector3.UP * half.y * 0.45
			normal = (normal * 0.55 + Vector3.DOWN * 0.84).normalized()
		match surface:
			"ellipsoid":
				off /= (off / half).length()
				normal = (off / (half * half)).normalized()
			"cylinder":
				var cylinder_radial := Vector2(off.x / half.x, off.z / half.z).normalized()
				off.x = cylinder_radial.x * half.x
				off.z = cylinder_radial.y * half.z
				normal = Vector3(cylinder_radial.x / half.x, 0.0, cylinder_radial.y / half.z).normalized()
		result[side] = [item.to_global(off), item.global_basis * normal, curl, 0.017, false, -player.basis.z]
	return result

static func shift_contacts(contacts: Dictionary, offset: Vector3) -> void:
	for side: int in contacts:
		var entry: Variant = contacts[side]
		if entry is HandHold:
			entry.space.origin += offset
		else:
			entry[0] += offset
