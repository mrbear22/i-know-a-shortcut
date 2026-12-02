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

static func carry_pose(player: Transform3D, item: RigidBody3D, rotation := Vector3.ZERO, reach: float = 0.0) -> Transform3D:
	if RouteWeapons.handled(item):
		var forward := -player.basis.z
		return RouteWeapons.held_pose(player, item, 1.45, Vector2(atan2(-forward.x, -forward.z), 0.0), RouteWeapons.SWING_REST, 0.0)
	var size := dimensions(item)
	var both := two_handed(item, size)
	var long := size.z > maxf(size.x, size.y) * 2.0
	var yaw := PI * 0.5 if long else 0.0
	var depth := size.x if long else size.z
	var position := Vector3(0.0 if both else 0.27, 0.95 if both else 0.98, -0.29 - minf(depth * 0.5, 0.34))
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
