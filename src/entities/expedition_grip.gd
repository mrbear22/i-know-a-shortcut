class_name ExpeditionGrip extends RefCounted
## Geometry and hand targets shared by the authoritative carry pose and client visuals.

static func dimensions(item: RigidBody3D) -> Vector3:
	var collider := item.get_child(0) as CollisionShape3D
	if collider:
		var box := collider.shape as BoxShape3D
		if box:
			return box.size
		var capsule := collider.shape as CapsuleShape3D
		if capsule:
			return Vector3.ONE * capsule.radius * 2.0 + collider.basis.y.abs() * (capsule.height - capsule.radius * 2.0)
	return Vector3.ONE * 0.25

static func two_handed(item: RigidBody3D, size: Vector3) -> bool:
	return item.mass >= 7.0 or size[size.max_axis_index()] >= 0.70

static func carry_pose(player: Transform3D, item: RigidBody3D) -> Transform3D:
	var size := dimensions(item)
	var both := two_handed(item, size)
	var long := size.z > maxf(size.x, size.y) * 2.0
	var yaw := PI * 0.5 if long else 0.0
	var depth := size.x if long else size.z
	var position := Vector3(0.0 if both else 0.29, 0.89 if both else 1.04, -0.38 - depth * 0.5)
	return player * Transform3D(Basis(Vector3.UP, yaw), position)

static func contacts(item: RigidBody3D, player: Transform3D) -> Dictionary:
	var half := dimensions(item) * 0.5
	var both := two_handed(item, half * 2.0)
	var long := half.z > maxf(half.x, half.y) * 2.0
	var local_right := item.global_basis.inverse() * player.basis.x
	var local_forward := item.global_basis.inverse() * -player.basis.z
	var aperture := clampf(minf(half.x, minf(half.y, half.z)) * 2.0, 0.06, 0.45)
	var curl := lerpf(0.91, 0.32, inverse_lerp(0.06, 0.45, aperture))
	var result := {}
	var surface: String = item.get_meta("grip_surface", "box")
	for side in ([1, -1] if both else [1]):
		var off := Vector3.ZERO
		var normal := Vector3.ZERO
		if long:
			off.z = signf(local_right.z) * side * minf(half.z * 0.83, 0.30)
			off.x = -local_forward.x * half.x * 0.80
			off.y = -half.y
			normal = Vector3.DOWN
		elif both:
			var axis := local_right.abs().max_axis_index()
			normal[axis] = signf(local_right[axis]) * side
			off[axis] = normal[axis] * half[axis]
			off.y = -half.y * 0.37
			off += -local_forward * minf(half.z * 0.62, 0.24)
		else:
			var axis := local_forward.abs().max_axis_index()
			normal[axis] = -signf(local_forward[axis])
			off = normal * half[axis] + Vector3.UP * half.y * 0.13
		match surface:
			"ellipsoid":
				off /= (off / half).length()
				normal = (off / (half * half)).normalized()
			"cylinder":
				var radial := Vector2(off.x / half.x, off.z / half.z).normalized()
				off.x = radial.x * half.x
				off.z = radial.y * half.z
				normal = Vector3(radial.x / half.x, 0.0, radial.y / half.z).normalized()
		result[side] = [item.to_global(off), item.global_basis * normal, curl]
	return result
