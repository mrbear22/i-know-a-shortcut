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

static func placement_reach(item: RigidBody3D, reach: float) -> float:
	return clampf(reach, -0.11, 0.95 if long_axis(dimensions(item)) >= 0 else 0.60)

static func placement_pose(facing: Transform3D, item: RigidBody3D, rotation: Vector3, reach: float, eye_height: float, pitch: float, pickup: Variant = null) -> Transform3D:
	var size: Vector3 = dimensions(item)
	var axis: int = long_axis(size)
	var basis: Basis = facing.basis * Basis.from_euler(rotation)
	if pickup is Transform3D:
		basis *= pickup.basis
	elif axis == Vector3.AXIS_Z:
		basis = basis * Basis(Vector3.UP, PI * 0.5)
	var forward: Vector3 = -facing.basis.z
	var projected: Vector3 = (basis.transposed() * forward).abs()
	var depth: float = projected.dot(size) * 0.5
	var hand_height: float = maxf(0.24, eye_height * 0.57 + pitch * 0.57)
	var slide: Vector3 = forward
	if axis >= 0:
		var lengthwise: Vector3 = basis[axis]
		var alignment: float = lengthwise.dot(forward)
		slide = forward.lerp(lengthwise * signf(alignment), smoothstep(0.12, 0.82, absf(alignment)))
	var center: Vector3 = facing.origin + forward * (depth + 0.49) + Vector3.UP * hand_height
	if pickup is Transform3D:
		center = facing.origin + forward * 0.61 + Vector3.UP * hand_height - basis * pickup.origin
	var pose := Transform3D(basis, center + slide * placement_reach(item, reach))
	return clear_of_body(pose, size, String(item.get_meta("grip_surface", "box")), facing, eye_height)

## However it is turned, a load stays clear of the chest and belly. Grazing them, it is held
## a little further out; turned further into the body, it is lifted over the head, so every
## turn stays possible. Ends reaching out past the shoulders do not count, so a log carried
## across the body is still held close enough for the hands.
static func clear_of_body(pose: Transform3D, size: Vector3, surface: String, facing: Transform3D, eye_height: float) -> Transform3D:
	var near: float = near_side(pose, size, surface, facing)
	if near >= BODY_CLEAR:
		return pose
	var forward: Vector3 = -facing.basis.z.normalized()
	var pushed: Transform3D = pose.translated(forward * (BODY_CLEAR - near))
	var rise: float = (pose.basis.orthonormalized().transposed() * Vector3.UP).abs().dot(size) * 0.5
	var overhead := Transform3D(pose.basis, facing.origin + forward * OVERHEAD_FORWARD + Vector3.UP * (eye_height + HEAD_CLEAR + rise))
	return pushed.interpolate_with(overhead, smoothstep(0.0, LIFT_DEPTH, BODY_CLEAR - near))

## How far in front of the holder's centre a carried load's near side stays: just outside
## the round toy belly so it neither touches nor sinks into it.
const BODY_CLEAR := 0.47
## Half the width of the toy body seen from the front, shoulders and belly.
const BODY_HALF_WIDTH := 0.46
## A load lifted overhead: its underside this far above the eyes, just over the toy head,
## and its centre this far in front of the holder, where both hands reach up under it.
const HEAD_CLEAR := 0.24
const OVERHEAD_FORWARD := 0.16
## How deep a load would sink into the body before it is fully lifted overhead.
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
	return Transform3D(facing.basis.inverse() * item.global_basis.orthonormalized(), grip)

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

## Where a palm rests on the load, in item space: [point, outward normal]. Seen from the
## holder, each hand reaches out to its side, down and back toward the body, and rests where
## that direction leaves the load: on the side of a narrow crate, under a broad plank. A
## load held high or overhead is held from underneath.
static func palm_spot(item: RigidBody3D, player: Transform3D, side: int, high: bool) -> Array:
	var half: Vector3 = (dimensions(item) * 0.5).max(Vector3.ONE * 0.01)
	var toward: Vector3 = player.basis.x.normalized() * side * (0.45 if high else 1.0) \
		+ Vector3.DOWN * (1.0 if high else 0.55) + player.basis.z.normalized() * (0.15 if high else 0.35)
	var direction: Vector3 = item.global_basis.orthonormalized().inverse() * toward
	if item.get_meta("grip_surface", "box") == "ellipsoid":
		var at: Vector3 = direction / (direction / half).length()
		return [at, (at / (half * half)).normalized()]
	var axis: int = (direction.abs() / half).max_axis_index()
	var normal: Vector3 = _axis(axis) * signf(direction[axis])
	return [direction * (half[axis] / absf(direction[axis])), normal]

## Whether a load is held from below: carried high or lifted overhead. An authored hold,
## such as a phone raised to film, keeps its own hand placement.
static func held_high(item: RigidBody3D, player: Transform3D) -> bool:
	if Content.item_value(String(item.get_meta("kind", "")), "hold_position") is Array:
		return false
	var rise: float = (item.global_basis.orthonormalized().transposed() * Vector3.UP).abs().dot(dimensions(item)) * 0.5
	return item.global_position.y - rise - player.origin.y > HIGH_HOLD

## The thumb of a palm resting on a load, in item space: outward along the load and away
## from the body, never into the surface.
static func _thumb(item: RigidBody3D, player: Transform3D, side: int, normal: Vector3) -> Vector3:
	var basis: Basis = item.global_basis.orthonormalized().inverse() * player.basis.orthonormalized()
	var thumb: Vector3 = (basis.x * side + -basis.z * 0.5).slide(normal).normalized()
	return thumb if not thumb.is_zero_approx() else (-basis.z).slide(normal).normalized()

## Both hands on a carried plank, log, stone, crate or barrel as HandHolds, so the fingers
## close on the material's real shape. Empty without a model.
static func _shaped_holds(item: RigidBody3D, player: Transform3D, high: bool) -> Dictionary:
	var visual: Node3D = item.get_node_or_null("Visual") as Node3D
	if not visual:
		visual = item
	var size: Vector3 = dimensions(item)
	var shape: GripField = GripField.of(visual, "%s %.2f %.2f %.2f" % [String(item.get_meta("kind", "")), size.x, size.y, size.z])
	if not shape:
		return {}
	var to_visual: Transform3D = visual.global_transform.affine_inverse() * item.global_transform
	var holds: Dictionary = {}
	for side: int in [1, -1]:
		var palm: Array = palm_spot(item, player, side, high)
		var at: Vector3 = palm[0]
		var normal: Vector3 = palm[1]
		var thumb: Vector3 = _thumb(item, player, side, normal)
		if thumb.is_zero_approx():
			return {}
		# Just inside the surface: the line the fingers close around.
		var hold: HandHold = HandHold.around(visual.global_transform, shape, to_visual * (at - normal * 0.03), to_visual.basis * thumb, to_visual.basis * normal)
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
	var high: bool = held_high(item, player)
	if pickup is Transform3D or high:
		# Wherever the load is turned, the hands hold it from its sides or from below rather
		# than pressing on the face toward the chest.
		var holds: Dictionary = _shaped_holds(item, player, high)
		if not holds.is_empty():
			return holds
		for side: int in [1, -1]:
			var palm: Array = palm_spot(item, player, side, high)
			var palm_normal: Vector3 = (item.global_basis * palm[1]).normalized()
			var fingers: Vector3 = (-player.basis.z).slide(palm_normal).normalized()
			result[side] = [item.to_global(palm[0]), palm_normal, 0.78, 0.017, false, fingers if not fingers.is_zero_approx() else Vector3.DOWN]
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
		if item.get_meta("kind", "") == "mic":
			off = radial*0.022
			off.z = -0.06 + axial_sign*side*0.27
			normal = radial
			curl = 0.91
		elif long and axial_tool(item):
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
		var fingers: Vector3 = -item.global_basis.y if item.get_meta("kind", "") == "mic" else -player.basis.z
		result[side] = [item.to_global(off), item.global_basis * normal, curl, 0.017, false, fingers]
	return result

static func shift_contacts(contacts: Dictionary, offset: Vector3) -> void:
	for side: int in contacts:
		var entry: Variant = contacts[side]
		if entry is HandHold:
			entry.space.origin += offset
		else:
			entry[0] += offset
