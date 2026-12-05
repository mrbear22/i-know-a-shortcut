extends RefCounted
## Water and mud surfaces defined by the active course's authored markers.

var zones: Node3D

func zone_at(position: Vector3, margin: float = 0.0) -> Marker3D:
	if not zones:
		return null
	for zone: Marker3D in zones.get_children():
		var offset: Vector3 = zone.to_local(position)
		if zone.has_meta("half_extents"):
			var bounds: Vector2 = Vector2(zone.get_meta("half_extents")) + Vector2.ONE * margin
			if absf(offset.x) <= bounds.x and absf(offset.z) <= bounds.y:
				return zone
			continue
		var radii: Vector2 = Vector2(zone.get_meta("radii")) + Vector2.ONE * margin
		if (Vector2(offset.x, offset.z) / radii).length_squared() < 1.0:
			return zone
	return null

func footing_at(water: Marker3D, position: Vector3) -> float:
	if not water:
		return 1.0
	var depth: float = water.global_position.y - position.y
	var wading: float = float(water.get_meta("wading_depth", 0.08))
	if depth <= wading:
		return 1.0
	var viscosity_depth: float = float(water.get_meta("viscous_depth", wading))
	var amount: float = smoothstep(wading, viscosity_depth, depth) if viscosity_depth > wading else 1.0
	return lerpf(1.0, float(water.get_meta("footing")), amount)

func float_props(props: Array) -> void:
	if not zones:
		return
	for item: RigidBody3D in props:
		var displacement: float = float(item.get_meta("water_displacement", 0.0))
		var bearing: float = float(item.get_meta("mud_bearing", 0.0))
		if item.freeze or (displacement <= 0.0 and bearing <= 0.0):
			continue
		var size: Vector3 = ExpeditionGrip.dimensions(item)
		var wet: bool = false
		for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			var at: Vector3 = item.to_global(Vector3(corner.x * size.x * 0.39, -size.y * 0.42, corner.y * size.z * 0.40))
			var water: Marker3D = zone_at(at)
			if not water or not water.has_meta("breath_seconds"):
				continue
			var depth: float = water.global_position.y - at.y
			if depth > 0.0:
				var arm: Vector3 = at - item.global_position
				var vertical_speed: float = (item.linear_velocity + item.angular_velocity.cross(arm)).y
				if displacement > 0.0:
					var lift: float = displacement * 9.8 * clampf(depth / 0.23, 0.0, 1.0) * 0.25
					item.apply_force(Vector3.UP * maxf(0.0, lift - vertical_speed * displacement * 0.62), arm)
				elif water.has_meta("mud_depth"):
					var compression: float = depth - float(water.get_meta("mud_depth"))
					if compression > 0.0:
						var pressure: float = compression * bearing * 0.25 - vertical_speed * item.mass * 1.45
						item.apply_force(Vector3.UP * clampf(pressure, 0.0, item.mass * 12.0), arm)
				wet = true
		if wet:
			var drag: Vector3 = Vector3(5.5, 4.8 if bearing > 0.0 else 0.0, 5.5)
			item.apply_central_force(-item.linear_velocity * drag * item.mass)
			item.apply_torque(-item.angular_velocity * item.mass * (1.4 if bearing > 0.0 else 0.7))

func float_body_part(part: RigidBody3D) -> void:
	var water: Marker3D = zone_at(part.global_position)
	if not water or not water.has_meta("breath_seconds") or part.global_position.y >= water.global_position.y:
		return
	var lift: float = 9.8 + (water.global_position.y - 0.20 - part.global_position.y) * 36.0 - part.linear_velocity.y * 7.7
	part.apply_central_force(Vector3.UP * maxf(0.0, lift) * part.mass)
