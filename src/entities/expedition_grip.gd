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
	return item.get_meta("kind", "") in ["shovel", "axe", "paddle"]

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

static func placement_pose(facing: Transform3D, item: RigidBody3D, rotation: Vector3, reach: float, eye_height: float, pitch: float) -> Transform3D:
	var size: Vector3 = dimensions(item)
	var axis: int = long_axis(size)
	var basis: Basis = facing.basis * Basis.from_euler(rotation)
	if axis == Vector3.AXIS_Z:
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
	return Transform3D(basis, center + slide * placement_reach(item, reach))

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

static func constrain_carry(item: RigidBody3D, desired: Transform3D, holder: CharacterBody3D, mask: int) -> Transform3D:
	var start: Transform3D = item.global_transform
	if start.is_equal_approx(desired):
		return start
	var shapes: Array[CollisionShape3D] = colliders(item)
	if shapes.is_empty():
		return start
	var space: PhysicsDirectSpaceState3D = item.get_world_3d().direct_space_state
	var query: PhysicsShapeQueryParameters3D = shape_query(mask, [item.get_rid(), holder.get_rid()])
	if not fits(space, shapes, query, start):
		# A grounded item can start a few millimetres inside its support when picked up.
		var cleared: bool = false
		for lift: float in [0.02, 0.05, 0.10]:
			var above: Transform3D = start.translated(Vector3.UP * lift)
			if fits(space, shapes, query, above):
				start = above
				cleared = true
				break
		if not cleared:
			return start
	if desired.origin.y > start.origin.y + 0.025:
		# Raise the item off its support before swinging it past nearby geometry.
		var lift: Vector3 = Vector3.UP * minf(desired.origin.y - start.origin.y, 0.45)
		var above: Transform3D = start.translated(lift * sweep(space, shapes, query, start, lift))
		if fits(space, shapes, query, above):
			start = above
	var pivot: Vector3 = holder.global_position
	var from: Vector3 = (start.origin - pivot) * Vector3(1, 0, 1)
	var to: Vector3 = (desired.origin - pivot) * Vector3(1, 0, 1)
	var turn: float = from.signed_angle_to(to, Vector3.UP) if from.length() > 0.12 and to.length() > 0.12 else 0.0
	var radius: float = dimensions(item).length() * 0.5
	var rotation: float = start.basis.get_rotation_quaternion().angle_to(desired.basis.get_rotation_quaternion())
	var travel: float = start.origin.distance_to(desired.origin) + rotation * radius + absf(turn) * minf(from.length(), to.length())
	var steps: int = maxi(1, ceili(travel / 0.13))
	var current: Transform3D = start
	for index: int in range(1, mini(steps, 16) + 1):
		var blend: float = float(index) / float(steps)
		var next: Transform3D = start.interpolate_with(desired, blend)
		if absf(turn) > 0.01:
			var radial: Vector3 = from.normalized().rotated(Vector3.UP, turn * blend)
			var arc: Vector3 = pivot + radial * lerpf(from.length(), to.length(), blend)
			next.origin.x = arc.x
			next.origin.z = arc.z
		var motion: Vector3 = next.origin - current.origin
		var fraction: float = sweep(space, shapes, query, current, motion) if motion.length_squared() > 0.000001 else 1.0
		var moved: Transform3D = current.translated(motion * fraction)
		if fraction < 1.0 and absf(motion.y) > 0.001:
			var along: Vector3 = motion * Vector3(1, 0, 1) * (1.0 - fraction)
			if not along.is_zero_approx():
				moved.origin += along * sweep(space, shapes, query, moved, along)
				var vertical: Vector3 = Vector3.UP * motion.y * (1.0 - fraction)
				moved.origin += vertical * sweep(space, shapes, query, moved, vertical)
		next.origin = moved.origin
		if fits(space, shapes, query, next):
			current = next
		else:
			if fits(space, shapes, query, moved):
				current = moved
			break
		if fraction < 1.0:
			break
	return current

static func carry_pose(player: Transform3D, item: RigidBody3D, rotation := Vector3.ZERO, reach: float = 0.0) -> Transform3D:
	if RouteWeapons.handled(item):
		var forward := -player.basis.z
		return RouteWeapons.held_pose(player, item, 1.45, Vector2(atan2(-forward.x, -forward.z), 0.0), RouteWeapons.SWING_REST, 0.0)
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
		# A tall item such as a folded tripod is carried lying across the forearms, so it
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
	return player * Transform3D(Basis.from_euler(rotation) * Basis(Vector3.UP, yaw), position)

static func contacts(item: RigidBody3D, player: Transform3D) -> Dictionary:
	if RouteWeapons.handled(item):
		return RouteWeapons.contacts(item)
	var half := dimensions(item) * 0.5
	var both := two_handed(item, half * 2.0)
	var long := half.z > maxf(half.x, half.y) * 2.0
	var length_axis: int = long_axis(half) if placeable(item) else -1
	var local_right := item.global_basis.inverse() * player.basis.x
	var local_forward := item.global_basis.inverse() * -player.basis.z
	var aperture := clampf(minf(half.x, minf(half.y, half.z)) * 2.0, 0.06, 0.45)
	var curl := lerpf(0.91, 0.32, inverse_lerp(0.06, 0.45, aperture))
	var result := {}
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
			off[across] = half[across] * (signf(near_hand[across]) if absf(near_hand[across]) > 0.01 else float(side))
			off.y = -half.y * 0.62
			normal[across] = signf(off[across])
			normal.y = -0.48
			normal = normal.normalized()
		elif long:
			off.z = axial_sign*side*minf(half.z*0.83,0.30)
			off.x = radial.x*half.x
			off.y = radial.y*half.y
			normal = radial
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
		result[side] = [item.to_global(off), item.global_basis * normal, curl]
	return result
