class_name ExpeditionGrip extends RefCounted
## Geometry and hand targets shared by the authoritative carry pose and client visuals.

static func dimensions(item: RigidBody3D) -> Vector3:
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

static func two_handed(item: RigidBody3D, size: Vector3) -> bool:
	return item.get_meta("kind", "") == "mic" or item.mass >= 7.0 or size[size.max_axis_index()] >= 0.70

static func carry_pose(player: Transform3D, item: RigidBody3D, rotation := Vector3.ZERO) -> Transform3D:
	var size := dimensions(item)
	var both := two_handed(item, size)
	var long := size.z > maxf(size.x, size.y) * 2.0
	var yaw := PI * 0.5 if long else 0.0
	var depth := size.x if long else size.z
	var position := Vector3(0.0 if both else 0.27, 0.95 if both else 0.98, -0.29 - minf(depth * 0.5, 0.34))
	return player * Transform3D(Basis.from_euler(rotation) * Basis(Vector3.UP, yaw), position)

static func contacts(item: RigidBody3D, player: Transform3D) -> Dictionary:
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
