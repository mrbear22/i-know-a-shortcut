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
	return item != null and item.has_meta("loose_prop") and not RouteWeapons.handled(item)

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
## The meta key of where the hands hold a load: [how far it has slid through them from the
## point asked for, in item space; the point of the load between the palms].
const PLACEMENT_CARRY: StringName = &"placement_carry"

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
static func overhead_span(item: RigidBody3D, pickup: Transform3D) -> float:
	var along: Vector3 = _gaze_axis(item, pickup)
	return maxf(0.0, along.abs().dot(dimensions(item)) - grip_end(item) * 2.0) if not along.is_zero_approx() else 0.0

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
static func held_point(item: RigidBody3D, reach: float, pickup: Transform3D) -> Vector3:
	var along: Vector3 = _gaze_axis(item, pickup)
	var span: float = overhead_span(item, pickup)
	var held: float = held_reach(reach, span)
	var near: float = GRIP_NEAR - GRIP_DISTANCE
	if along.is_zero_approx():
		return pickup.origin
	var overhead_point: Vector3 = along * (clampf(near - PULL_LIFT - held, 0.0, span) - span * 0.5)
	return pickup.origin.lerp(overhead_point, smoothstep(0.6, 1.0, (near - held) / PULL_LIFT))

## Rotation keeps the picked point where it is. Pitch sets its height and the wheel moves it
## along the player's horizontal forward axis; drawn in past the nearest hold, the load rises
## in front of the face, goes back onto the head and then on along the look direction.
static func placement_pose(facing: Transform3D, item: RigidBody3D, rotation: Vector3, reach: float, eye_height: float, pitch: float, pickup: Transform3D) -> Transform3D:
	var basis: Basis = facing.basis * Basis.from_euler(rotation) * pickup.basis
	var span: float = overhead_span(item, pickup)
	var held: float = held_reach(reach, span)
	var near: float = GRIP_NEAR - GRIP_DISTANCE
	var lift: float = clampf((near - held) / PULL_LIFT, 0.0, 1.0)
	# It rises a little way out from the chest, clear of the body, then goes back.
	var distance: float = GRIP_DISTANCE + clampf(held, near, GRIP_REACH - GRIP_DISTANCE) + LIFT_CLEARANCE * smoothstep(0.0, 0.3, lift)
	var pose: Transform3D = _at_pivot(basis, facing * Vector3(0.0, _hold_height(eye_height, pitch), -distance), pickup.origin)
	var size: Vector3 = dimensions(item)
	if long_axis(size) < 0:
		# A compact load is held out past the round belly the way it is turned, never moved
		# into another pose for it; a plank or log slides through the hands instead. The wheel
		# keeps its whole travel from there, and drawn in it stops at the belly.
		var belly: float = near_side(pose, size, String(item.get_meta("grip_surface", "box")), facing)
		var out: float = maxf(0.0, BODY_CLEAR - (belly + GRIP_DISTANCE - distance))
		out += maxf(0.0, BODY_CLEAR - belly - out)
		pose = pose.translated(-facing.basis.z.normalized() * out)
	if lift <= 0.0:
		return pose
	var overhead: Transform3D = _overhead(pose, size, facing, eye_height)
	var along: Vector3 = _gaze_axis(item, pickup)
	var overhead_point: Vector3 = pickup.origin
	if not along.is_zero_approx():
		# A plank or log rests on the hands over the head and turns about them. The wheel
		# slides it back through them, from its rear end to its front.
		var rest: float = (basis.orthonormalized().transposed() * Vector3.UP).abs().dot(size - along.abs() * size) * 0.5
		var hands: Vector3 = facing.origin - facing.basis.z.normalized() * OVERHEAD_FORWARD + Vector3.UP * (eye_height + HEAD_CLEAR + rest)
		overhead_point = along * (clampf(near - PULL_LIFT - held, 0.0, span) - span * 0.5)
		overhead = _at_pivot(basis, hands, overhead_point)
	var front: Vector3 = pose * pickup.origin
	var above: Vector3 = overhead * overhead_point
	var back: float = smoothstep(0.6, 1.0, lift)
	var pivot: Vector3 = front.lerp(above, back)
	pivot.y = lerpf(front.y, above.y, smoothstep(0.0, 0.6, lift))
	return _at_pivot(basis, pivot, pickup.origin.lerp(overhead_point, back))

const LIFT_CLEARANCE: float = 0.08

static func _at_pivot(basis: Basis, pivot: Vector3, local_point: Vector3) -> Transform3D:
	return Transform3D(basis, pivot - basis * local_point)

## The load always takes the turn and the hand point its holder asks for. Where that pose would
## reach into the world, another load or the holder, the load slides through the hands along
## one of its own axes to the nearest clear pose, and back toward the point asked for at the
## definition's `grip_return` speed as room opens. Nothing is kept of where the load was
## stopped before, so the surroundings never turn it, hold it back or leave it wedged. When no
## slide within the grip clears it, it stays in the hands as asked.
static func constrain_placement(item: RigidBody3D, wanted: Transform3D, local_point: Vector3, holder: CharacterBody3D, mask: int, delta: float, picking_up: bool = false) -> Transform3D:
	var pivot: Vector3 = wanted * local_point
	# A load overhead rests on its holder's head: there only the face and the body below
	# the eyes keep it out, not the walking capsule.
	var overhead: bool = not picking_up and pivot.y - holder.global_position.y > float(holder.get_meta("eye_height", OVERHEAD_EYES))
	var excluded: Array[RID] = [item.get_rid()]
	if overhead:
		excluded.append(holder.get_rid())
	var space: PhysicsDirectSpaceState3D = item.get_world_3d().direct_space_state
	var shapes: Array[CollisionShape3D] = colliders(item)
	var query: PhysicsShapeQueryParameters3D = shape_query(mask, excluded)
	var clear: Callable = func(shift: Vector3) -> bool:
		var pose: Transform3D = _at_pivot(wanted.basis, pivot, local_point + shift)
		return fits(space, shapes, query, pose) and not (overhead and _into_body(item, pose, holder))
	# The hands stay on the load, short of its ends.
	var reach: Vector3 = (dimensions(item) * 0.5 - Vector3.ONE * grip_end(item)).max(Vector3.ZERO)
	var low: Vector3 = (-reach).min(local_point) - local_point
	var high: Vector3 = reach.max(local_point) - local_point
	var last: Array = item.get_meta(PLACEMENT_CARRY, [])
	var previous: Vector3 = last[0] if not picking_up and last.size() == 2 else Vector3.ZERO
	var shift: Vector3 = previous.move_toward(Vector3.ZERO, grip_return(item) * delta).clamp(low, high)
	if not clear.call(shift):
		shift = _nearest_clear(shift, low, high, clear)
	item.set_meta(PLACEMENT_CARRY, [shift, local_point + shift])
	return _at_pivot(wanted.basis, pivot, local_point + shift)

## Where the hands are on a held load, in item space, after any slide through them.
static func grip_point(item: RigidBody3D, fallback: Vector3) -> Vector3:
	var last: Array = item.get_meta(PLACEMENT_CARRY, [])
	return last[1] if last.size() == 2 else fallback

## How far in from the ends of a load the hands can hold it, from its definition.
static func grip_end(item: RigidBody3D) -> float:
	return float(item.get_meta("grip_end", GRIP_END))

## How fast a load slid through the hands goes back toward where it was picked up, in m/s.
static func grip_return(item: RigidBody3D) -> float:
	return float(item.get_meta("grip_return", GRIP_RETURN))

## The clear slide nearest `start` along one axis of the load. Each axis is sampled from
## `start` toward both ends of its range; the first clear sample is refined back toward the
## blocked one. `start` itself when no slide is clear.
static func _nearest_clear(start: Vector3, low: Vector3, high: Vector3, clear: Callable) -> Vector3:
	var best: Vector3 = start
	var nearest: float = INF
	for axis: int in 3:
		for direction: float in [1.0, -1.0]:
			var span: float = (high[axis] - start[axis]) if direction > 0.0 else (start[axis] - low[axis])
			if span <= 0.001:
				continue
			var blocked: float = 0.0
			for step: int in range(1, SLIDE_SAMPLES + 1):
				var distance: float = span * step / SLIDE_SAMPLES
				if distance >= nearest:
					break
				if not clear.call(_slid(start, axis, direction * distance)):
					blocked = distance
					continue
				for _refine: int in SLIDE_REFINE:
					var middle: float = (blocked + distance) * 0.5
					if clear.call(_slid(start, axis, direction * middle)):
						distance = middle
					else:
						blocked = middle
				nearest = distance
				best = _slid(start, axis, direction * distance)
				break
	return best

static func _slid(start: Vector3, axis: int, distance: float) -> Vector3:
	var shift: Vector3 = start
	shift[axis] += distance
	return shift

## Samples along each direction of each axis of the load, and halvings of the last step.
const SLIDE_SAMPLES: int = 12
const SLIDE_REFINE: int = 5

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
const BODY_CLEAR: float = 0.47
## Half the width of the toy body seen from the front, shoulders and belly.
const BODY_HALF_WIDTH: float = 0.46
## A load lifted overhead rests on the head: its underside this far above the eyes, on the
## top of the head itself (the fitted explorer's is 0.17 m above the eyes), so a hat sinks a
## little into it but the short arms reach it almost straight. Its centre is this far in front
## of the holder, over the head.
const HEAD_CLEAR: float = 0.17
const OVERHEAD_FORWARD: float = 0.06
## How far a load sunk into the body is pushed out ahead of it before it is lifted overhead
## instead, and how much deeper it sinks before it is fully overhead.
const MAX_PUSH: float = 1.3
const LIFT_DEPTH: float = 0.14
## A load whose underside is this high above the feet is held from below.
const HIGH_HOLD: float = 1.25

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
				var unit: Vector3 = Vector3(i / 3.0 - 1.0, j / 2.0 - 1.0, k / 5.0 - 1.0)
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
	var centre: Vector3 = Vector3.ZERO
	if axis >= 0 and item.get_meta("grip_surface", "box") != "ellipsoid":
		var limit: float = maxf(0.0, half[axis] - grip_end(item))
		centre[axis] = clampf(grip[axis], -limit, limit)
	return centre

## How far in from the ends of a load the hands can hold it, and how fast a load slid through
## them goes back, in m/s, when its definition gives neither (`grip_end`, `grip_return`).
const GRIP_END: float = 0.12
const GRIP_RETURN: float = 1.5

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
	var normal: Vector3 = Vector3.ZERO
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
	var resting: Variant = overhead_hold(item, player) if high else null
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
	var point: Vector3 = Vector3.ZERO
	point[axis] = clampf(local[axis], grip_end(item) - size[axis] * 0.5, size[axis] * 0.5 - grip_end(item))
	return point if item.to_global(point).distance_to(hands) <= OVERHEAD_HOLD else null

## The eye height the hands overhead are reckoned from, and how near them the length of a
## plank or log passes when it rests in them.
const OVERHEAD_EYES: float = 1.45
const OVERHEAD_HOLD: float = 0.30

## A load overhead is held by its sides when they are no further than this to either side of
## the holder's centre and at least this tall; wider or flatter, from below.
const SIDE_REACH: float = 0.50
const SIDE_HEIGHT: float = 0.20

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
const HAND_SPACING: float = 0.26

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
	if thumb.is_zero_approx():
		thumb = (basis.x * side if high else -basis.z).slide(normal).normalized()
	return thumb

## Both hands on a carried plank, log, stone, crate or barrel as HandHolds, so the fingers
## close on the material's real shape. Empty without a model.
static func _shaped_holds(item: RigidBody3D, player: Transform3D, pickup: Variant) -> Dictionary:
	var visual: Node3D = item.get_node_or_null("Visual") as Node3D
	if not visual:
		visual = item
	var size: Vector3 = dimensions(item)
	var shape: GripField = GripField.of(visual, "%s %.2f %.2f %.2f" % [String(item.get_meta("kind", "")), size.x, size.y, size.z])
	var high: bool = held_high(item, player) or overhead_hold(item, player) != null
	if item.has_meta(PLACEMENT_CARRY) and pickup is Transform3D:
		var hands: Vector3 = grip_point(item, (pickup as Transform3D).origin)
		pickup = Transform3D(pickup.basis, hands)
		high = item.to_global(hands).y - player.origin.y > OVERHEAD_EYES
	var holds: Dictionary = {}
	for side: int in [1, -1]:
		var palm: Array = palm_spot(item, player, side, high, pickup)
		var at: Vector3 = palm[0]
		var normal: Vector3 = palm[1]
		var thumb: Vector3 = _thumb(item, player, side, normal, high)
		# The collider supplies a search seed. The mesh field seats the palm and stops the digits.
		var hold: HandHold = HandHold.around(item.global_transform, shape, at, thumb, normal)
		hold.seat = 0.5
		holds[side] = hold
	return holds

static func _axis(index: int) -> Vector3:
	var unit: Vector3 = Vector3.ZERO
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
	var size: Vector3 = dimensions(item)
	var both: bool = two_handed(item, size)
	var long := size.z > maxf(size.x, size.y) * 2.0
	var yaw := PI * 0.5 if long else 0.0
	var depth := size.x if long else size.z
	# Held out past the round toy belly (about 0.45 m deep on the stoutest body), so the
	# item stays visible and never sinks into the shirt.
	var position: Vector3 = Vector3(0.0 if both else 0.27, 1.0 if both else 0.98, -0.47 - minf(depth * 0.5, 0.34))
	var tall := size.y > maxf(size.x, size.z) * 2.0
	if tall and not axial_tool(item):
		# A tall item is carried lying across the forearms, so it
		# neither crosses the face nor needs arms longer than a toy's.
		return player * Transform3D(Basis.from_euler(rotation) * Basis(Vector3.FORWARD, PI * 0.5),
			Vector3(0.0, 0.92, -0.50 - size.x * 0.5 - reach))
	if axial_tool(item) and long:
		var pitch: float = clampf(-rotation.x, -1.05, 1.45)
		var lift: float = smoothstep(0.0, 1.35, pitch)
		var chop: float = smoothstep(0.0, 1.0, -pitch)
		var bearing := rotation.y + 0.40 - 0.35 * lift + 0.26 * chop
		var plane: Basis = Basis(Vector3.UP, bearing)
		var blade_dir := plane * (Basis(Vector3.RIGHT, pitch) * Vector3.FORWARD)
		var pivot := Vector3(0.12 + 0.16 * lift - 0.18 * chop,
			1.04 + 0.31 * lift - 0.23 * chop, -0.42 + 0.18 * lift - 0.14 * chop)
		var grip_center: float = minf(size.z * 0.19, 0.26)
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
	return _shaped_holds(item, player, pickup)


static func shift_contacts(contacts: Dictionary, offset: Vector3) -> void:
	for side: int in contacts:
		var entry: Variant = contacts[side]
		if entry is HandHold:
			entry.space.origin += offset
		else:
			entry[0] += offset
