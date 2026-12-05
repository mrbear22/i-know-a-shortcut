extends RefCounted
## Timed actions of a walker with what it carries: lifting a prop, winding up and throwing it
## or a teammate's body, getting up after a toss, and the hits of swung, carried and thrown
## props on walkers and enemy bodies.
##
## State: `actions` (peer -> [kind, elapsed, ...], sent in the route snapshot), `thrown`
## (item id -> flight record for impact sweeps) and `flying` (peer -> a tossed teammate's
## body in flight). The host owns all three and decides every hit.
## Lifetime: one per world; an action ends when it completes or the carrier drops.
## Dependencies: carrying itself lives in `crew_carry.gd`; damage goes through the world's
## health and melee feedback through the world's RPC.

var actions: Dictionary = {}
var thrown: Dictionary = {}
var flying: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func update(delta: float) -> void:
	for peer: int in actions.keys():
		var record: Array = actions[peer]
		var player: CharacterBody3D = _world._peers.get(peer)
		var previous: float = record[1]
		if record[0] == "get_up":
			record[1] += delta
			if float(record[1]) >= CrewWorld.BODY_GET_UP_TIME:
				actions.erase(peer)
			continue
		if record[0] == "prop_windup":
			if not player or not _world.walkers.get(peer, false) or _world.held.get(peer) != record[2]:
				actions.erase(peer)
			else:
				record[1] = minf(previous + delta, CrewWorld.PROP_WINDUP_TIME + CrewWorld.PROP_CHARGE_TIME)
			continue
		if record[0] == "body_windup":
			if not player or not _world.walkers.get(peer,false) or not _world._carry.drags.has(peer) or _world.held.get(peer) != record[2]:
				actions.erase(peer)
			else:
				record[1] = minf(previous + delta, CrewWorld.BODY_CHARGE_DELAY + CrewWorld.BODY_CHARGE_TIME)
				player.rotation.y = _world._carry.body_heading(float(record[3]), float(record[4]), float(record[1]))
			continue
		var body_throw: bool = record[0] == "body_throw"
		var throwing: bool = body_throw or record[0] == "throw"
		var release_time := CrewWorld.BODY_THROW_RELEASE if body_throw else CrewWorld.PROP_THROW_RELEASE
		var release := throwing and previous < release_time
		if not player or not _world.walkers.get(peer, false) or ((release or not throwing) and _world.held.get(peer) != record[2]):
			actions.erase(peer)
			continue
		record[1] += delta
		if body_throw and release:
			var elapsed: float = float(record[1])
			if elapsed < CrewWorld.BODY_WINDUP_TIME:
				player.rotation.y = _world._carry.body_heading(float(record[4]), float(record[6]), elapsed)
			else:
				player.rotation.y = lerp_angle(float(record[6]), float(record[3]), smoothstep(CrewWorld.BODY_WINDUP_TIME, CrewWorld.BODY_THROW_RELEASE, elapsed))
		if release and float(record[1]) >= release_time:
			if body_throw:
				_release_body_throw(peer, player, record[2], record[3], record[5])
			else:
				_release_prop_throw(peer, record)
			actions[peer] = record
		var duration := (CrewWorld.BODY_THROW_TIME if body_throw else CrewWorld.PROP_THROW_TIME) if throwing else CrewWorld.PROP_LIFT_TIME
		if record[1] >= duration:
			actions.erase(peer)

static func body_throw_power(elapsed: float) -> float:
	var progress: float = clampf((elapsed - CrewWorld.BODY_CHARGE_DELAY) / CrewWorld.BODY_CHARGE_TIME, 0.0, 1.0)
	# A slow start and geometric acceleration leave room for a short toss.
	return (pow(8.0, progress) - 1.0) / 7.0

static func prop_throw_power(elapsed: float) -> float:
	return smoothstep(CrewWorld.PROP_WINDUP_TIME, CrewWorld.PROP_WINDUP_TIME + CrewWorld.PROP_CHARGE_TIME, elapsed)

static func prop_throw_phase(elapsed: float, releasing: bool) -> Vector2:
	var load: float = smoothstep(0.0, CrewWorld.PROP_WINDUP_TIME, elapsed)
	var drive: float = smoothstep(CrewWorld.PROP_WINDUP_TIME, CrewWorld.PROP_THROW_RELEASE, elapsed) if releasing else 0.0
	return Vector2(load * (1.0 - drive), drive)

func _release_prop_throw(peer: int, record: Array) -> void:
	var item: RigidBody3D = _world._held_item(record[2])
	if not item:
		return
	var forward: Vector3 = -Basis(Vector3.UP, float(record[3])).z
	var aim_point: Vector3 = record[5]
	var direction: Vector3 = forward
	if aim_point.is_finite():
		var toward: Vector3 = aim_point - item.global_position
		if toward.length_squared() > 0.01 and toward.normalized().dot(forward) > -0.10:
			direction = toward.normalized()
	var power: float = record[4]
	var weight: float = lerpf(1.0, 0.66, smoothstep(1.0, 16.0, item.mass))
	var velocity: Vector3 = direction * lerpf(1.75, 18.0, power) * weight
	_world._carry.drop(peer, velocity)
	thrown[item] = [item.global_transform, peer, _world._physics_clock + 3.0, velocity, power]

func update_thrown(delta: float) -> void:
	for item: RigidBody3D in thrown.keys():
		var flight: Array = thrown[item]
		if not is_instance_valid(item) or item.freeze or _world._physics_clock >= float(flight[2]):
			thrown.erase(item)
			continue
		var previous: Transform3D = flight[0]
		var current: Transform3D = item.global_transform
		flight[0] = current
		var incoming: Vector3 = flight[3]
		flight[3] = item.linear_velocity
		var hit: Dictionary = _sweep_prop(item, previous, current, int(flight[1]), delta, 2.0, incoming)
		if not hit.is_empty():
			_apply_prop_hit(item, int(flight[1]), hit, float(flight[4]))
			item.linear_velocity *= 0.25
			thrown.erase(item)

## Sweep a series of overlapping spheres along the prop, including the middle of long loads.
## Each sample carries the velocity of its own part of the prop.
func _sweep_prop(item: RigidBody3D, before: Transform3D, after: Transform3D, carrier: int, delta: float, min_speed: float, incoming := Vector3.ZERO) -> Dictionary:
	if before.is_equal_approx(after) and incoming.length_squared() < min_speed * min_speed:
		return {}
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var axis: int = size.max_axis_index()
	var width: float = size.x + size.y + size.z - size[axis] - size[size.min_axis_index()]
	var radius: float = maxf(0.075, width * 0.50) + 0.035
	var extent: float = maxf(0.0, size[axis] * 0.5 - radius)
	var samples: int = clampi(ceili(extent / radius), 0, 16)
	var excluded: Array[RID] = [item.get_rid()]
	if _world._peers.has(carrier):
		excluded.append((_world._peers[carrier] as CharacterBody3D).get_rid())
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = radius
	var query: PhysicsShapeQueryParameters3D = ExpeditionGrip.shape_query(CrewWorld.WALKER_LAYER | CrewWorld.PROP_DAMAGE_LAYER, excluded)
	query.shape = sphere
	var wall := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, 1 | RouteVehicle.BED_LAYER, excluded)
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var earliest: float = INF
	var best: Dictionary = {}
	for index: int in range(samples + 1):
		var sample: Vector3 = Vector3.ZERO
		if samples > 0:
			sample[axis] = lerpf(-extent, extent, float(index) / float(samples))
		var start: Vector3 = before * sample
		var motion: Vector3 = after * sample - start
		var velocity: Vector3 = motion / delta
		# Use the arrival speed when the physics step has already braked the prop at contact.
		if incoming.length_squared() > velocity.length_squared() and incoming.dot(motion) >= 0.0:
			velocity = incoming
		if velocity.length_squared() < min_speed * min_speed:
			continue
		var sample_hit: Dictionary = _sweep_prop_sample(space, query, wall, start, motion)
		if not sample_hit.is_empty() and float(sample_hit["fraction"]) < earliest:
			earliest = sample_hit["fraction"]
			best = sample_hit
			best["velocity"] = velocity
	return best

func _sweep_prop_sample(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, wall: PhysicsRayQueryParameters3D, start: Vector3, motion: Vector3) -> Dictionary:
	query.transform = Transform3D(Basis.IDENTITY, start)
	query.motion = Vector3.ZERO
	var contact: Dictionary = space.get_rest_info(query)
	var fraction: float = 0.0
	if contact.is_empty() and not motion.is_zero_approx():
		query.motion = motion
		var cast: PackedFloat32Array = space.cast_motion(query)
		if cast.is_empty() or cast[0] >= 1.0:
			return {}
		fraction = cast[1]
		query.transform.origin = start + motion * fraction + motion.normalized() * 0.004
		query.motion = Vector3.ZERO
		contact = space.get_rest_info(query)
	if contact.is_empty():
		return {}
	var target := instance_from_id(int(contact["collider_id"])) as CollisionObject3D
	var peer: Variant = _world._peers.find_key(target)
	if peer != null:
		if not _world.walkers.get(peer, false) or _world._vehicle.boarding(peer):
			return {}
	elif not target or not target.has_method("receive_prop_impact"):
		return {}
	wall.from = start
	wall.to = contact["point"]
	if not space.intersect_ray(wall).is_empty():
		return {}
	return {"target": target, "peer": peer, "point": contact["point"], "fraction": fraction}

func _apply_prop_hit(item: RigidBody3D, carrier: int, hit: Dictionary, charge: float) -> void:
	var velocity: Vector3 = hit["velocity"]
	var mass_factor: float = lerpf(0.65, 1.45, smoothstep(0.4, 7.0, item.mass))
	var strength: float = velocity.length() * mass_factor
	var damage: float = clampf(strength * lerpf(1.9, 3.2, charge), 2.0, 90.0)
	var tumble: bool = strength >= 5.5
	var shove: float = clampf(strength * lerpf(0.58, 0.95, charge), 1.0, 18.0)
	var lift: float = lerpf(0.35, 2.6, smoothstep(4.0, 17.0, strength) * charge)
	var impulse: Vector3 = velocity.normalized() * shove + Vector3.UP * lift
	if hit["peer"] != null:
		_world._health.hurt(int(hit["peer"]), damage, impulse, tumble)
	else:
		var target: CollisionObject3D = hit["target"]
		target.call("receive_prop_impact", damage, impulse, carrier)
	_world._sound_event("hit", hit["point"], -10.0)

func _release_body_throw(peer: int, player: CharacterBody3D, id: String, yaw: float, power: float) -> void:
	var patient := _world.rescue.body_for(id)
	var contact: RigidBody3D = _world._carry.dragged_limb(peer)
	_world._carry.drop(peer)
	if not patient or not contact:
		return
	var forward := -Basis(Vector3.UP, yaw).z
	var launch := forward * lerpf(1.30, 6.20, power) + Vector3.UP * lerpf(1.40, 4.50, power)
	if patient.has_meta("ally_toss"):
		_world._health.stunned[int(id.trim_prefix(RouteRescue.PREFIX))] = _world._physics_clock + 0.72
		# Looking up boosts a friend onto a ledge; looking level hurls them across the ground.
		var sample: Array = _world._inputs.get(peer, [])
		var look_pitch: float = float(sample[9]) if sample.size() > 9 else 0.0
		var elevation: float = lerpf(deg_to_rad(40.0), deg_to_rad(74.0), smoothstep(-0.35, 0.15, look_pitch))
		var toss_speed: float = lerpf(8.9, 10.2, power)
		launch = forward * cos(elevation) * toss_speed + Vector3.UP * sin(elevation) * toss_speed
	if _world.jeep:
		var spot := _world.jeep.cargo_throw_target()
		var horizontal := (spot - player.global_position) * Vector3(1, 0, 1)
		var rear := _world.jeep.to_local(player.global_position)
		var behind_bed := absf(rear.x) < 3.1 and rear.z > 2.7 and rear.z < 7.1
		var reach: float = lerpf(1.65, 5.40, power)
		# Aimed throws have a soft landing point within the open bed.
		if power >= 0.20 and absf(_world.jeep.speed) < 0.85 and behind_bed and horizontal.length() < reach and horizontal.normalized().dot(forward) > 0.54:
			var offset := spot - patient.global_position
			var gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
			var rise := lerpf(0.92, 1.56, power) + maxf(offset.y, 0.0)
			var ascent: float = sqrt(2.0 * rise / gravity)
			var descent: float = sqrt(2.0 * (rise - offset.y) / gravity)
			launch = offset * Vector3(1, 0, 1) / (ascent + descent) + Vector3.UP * (ascent * gravity)
	patient.sleeping = false
	patient.linear_velocity = launch
	RouteRescue.ragdoll(patient).launch(launch)
	patient.angular_velocity = forward.cross(Vector3.UP) * 1.55 + Vector3.UP * 1.30
	flying[patient] = [peer, _world._physics_clock + 2.4, []]

## A thrown body bowls over anyone it flies into, once per person per throw.
func update_flying_bodies() -> void:
	for key: Variant in flying.keys():
		var flight: Array = flying[key]
		# A body is freed as soon as its friend gets back up.
		var patient: RigidBody3D = key as RigidBody3D if is_instance_valid(key) else null
		var proxy: RouteRagdoll = RouteRescue.ragdoll(patient) if patient else null
		if not proxy or _world._physics_clock >= float(flight[1]):
			flying.erase(key)
			continue
		var chest: RigidBody3D = proxy.drag_segment("chest")
		var velocity: Vector3 = chest.linear_velocity
		if velocity.length() < 3.5:
			continue
		var thrown: Variant = _world.rescue.bodies.find_key(patient)
		for peer: int in _world._peers:
			if peer == int(flight[0]) or peer == thrown or peer in flight[2] or not _world.walkers.get(peer, false) or _world._vehicle.boarding(peer):
				continue
			var feet: Vector3 = _world._peers[peer].global_position
			var contact: Vector3 = Geometry3D.get_closest_point_to_segment(chest.global_position, feet + Vector3.UP * 0.2, feet + Vector3.UP * _world._eye_height(peer))
			if contact.distance_to(chest.global_position) < 0.75:
				(flight[2] as Array).append(peer)
				_world._health.hurt(peer, clampf(velocity.length() * 3.5, 12.0, 45.0), velocity.limit_length(8.0) * 0.7 + Vector3.UP * 1.6, true, "fall")
				_world._sound_event("hit", contact, -8.0)

func action_transform(peer: int, target: Transform3D, body: CharacterBody3D) -> Transform3D:
	var action: Array = actions.get(peer, [])
	if action.is_empty() or _world.held.get(peer) != action[2]:
		return target
	var elapsed: float = action[1]
	if action[0] == "lift":
		var start: Transform3D = action[3]
		return start.interpolate_with(target, smoothstep(0.03, CrewWorld.PROP_LIFT_TIME, elapsed))
	var phase: Vector2 = prop_throw_phase(elapsed, action[0] == "throw")
	var height: float = float(body.get_meta("eye_height", 1.45))
	var lift: float = 0.17 * phase.x + 0.11 * phase.y + 0.055 * sin(PI * phase.y)
	target.origin += body.global_basis * Vector3(0.20 * phase.x, height * lift, height * (0.025 * phase.x - 0.25 * phase.y))
	return target

## A player capsule can stop the _world.held prop at contact. Sweep the input's angular step
## from the real pose so striking that capsule still counts as a hit.
func carried_prop_impact(carrier: int, item: RigidBody3D, grip: Vector3, before: Transform3D, wanted: Basis, delta: float) -> void:
	var last: Basis = item.get_meta("last_prop_turn", before.basis)
	item.set_meta("last_prop_turn", wanted)
	if wanted.is_equal_approx(last) or _world._physics_clock < float(item.get_meta("next_swing_impact", 0.0)):
		return
	var swung: Basis = before.basis * last.inverse() * wanted
	var pivot: Vector3 = item.to_global(grip)
	var contact_pose: Transform3D = Transform3D(swung, pivot - swung * grip)
	var hit: Dictionary = _sweep_prop(item, before, contact_pose, carrier, delta, 3.6)
	if not hit.is_empty():
		item.set_meta("next_swing_impact", _world._physics_clock + 0.32)
		_apply_prop_hit(item, carrier, hit, 0.0)

func held_tool_impacts(carrier: int, item: RigidBody3D, before: Transform3D, delta: float) -> void:
	var item_kind: String = RouteWeapons.kind(item)
	var blade: Dictionary = RouteWeapons.melee(item_kind)
	if blade.is_empty():
		return
	if delta <= 0.0:
		return
	if _world._physics_clock >= float(item.get_meta("next_swing_sound", 0.0)):
		var tip: Vector3 = Vector3(0.0, 0.0, -ExpeditionGrip.dimensions(item).z * 0.5)
		if (item.global_transform * tip).distance_to(before * tip) / delta > 6.0:
			item.set_meta("next_swing_sound", _world._physics_clock + 0.45)
			_world._sound_event("swing", item.global_transform * tip, -12.0)
	if _world._physics_clock < float(item.get_meta("next_swing_impact",0.0)):
		return
	var after := item.global_transform
	for tip: Vector3 in RouteWeapons.strike_points(item):
		var start := before*tip
		var end := after*tip
		var velocity := (end-start)/delta
		var speed := velocity.length()
		if speed < 4.1:
			continue
		var reach := PhysicsRayQueryParameters3D.create(start,end,27,[item.get_rid()])
		var hit := _world.get_world_3d().direct_space_state.intersect_ray(reach)
		var target_end: Vector3 = hit.get("position",end)
		for peer: int in _world._peers:
			if peer == carrier or not _world.walkers.get(peer,false) or _world._vehicle.boarding(peer):
				continue
			var player: CharacterBody3D = _world._peers[peer]
			var chest := player.position+Vector3.UP*0.93
			var face := player.position+Vector3.UP*float(player.get_meta("eye_height",1.45))
			var head_distance := Geometry3D.get_closest_point_to_segment(face,start,target_end).distance_to(face)
			var chest_distance := Geometry3D.get_closest_point_to_segment(chest,start,target_end).distance_to(chest)
			if minf(head_distance,chest_distance) > 0.37:
				continue
			item.set_meta("next_swing_impact",_world._physics_clock+0.32)
			var impulse := velocity.limit_length(8.0)*0.63+Vector3.UP*0.45
			# A full swing of a heavy blade knocks a teammate over.
			var damage: float = float(blade["damage"]) * clampf(speed / 7.5, 0.35, 1.25)
			var knockdown: bool = speed > 13.0 and int(blade["hands"]) > 1
			_world._health.hurt(peer,damage,impulse,knockdown)
			_send_melee_impact(carrier, item, speed)
			_world._sound_event("hit",face if head_distance < chest_distance else chest,-10.0)
			return
		if not hit.is_empty():
			var prop := hit.get("collider") as RigidBody3D
			if prop and not prop.freeze:
				prop.apply_central_impulse(velocity.limit_length(7.0)*minf(item.mass,4.0)*0.28)
			item.set_meta("next_swing_impact",_world._physics_clock+0.32)
			if not blade.is_empty():
				_send_melee_impact(carrier, item, speed)
			_world._sound_event(String(blade.get("hit_sound", "wood_hit")) if not blade.is_empty() else "wood_hit",target_end,-15.0)
			return

## Host: how fast a loose prop drives into a walker at their contact, in m/s (0 or less when it does not).
## A prop under the feet, or one the walker stood on a moment ago, is footing: landing on a rock
## or log knocks it about, and that motion must not count as the rock hitting the person on it.
func prop_strike_speed(peer: int, body: CharacterBody3D, item: RigidBody3D, contact: KinematicCollision3D) -> float:
	var normal: Vector3 = contact.get_normal()
	if normal.y >= cos(body.floor_max_angle):
		return 0.0
	var stood: Array = _world._prop_footing.get(peer, [])
	if not stood.is_empty() and stood[0] == item.get_rid() and _world._physics_clock - float(stood[1]) <= CrewWorld.FOOTING_GRACE:
		return 0.0
	var at: Vector3 = contact.get_position()
	# only the prop's own motion counts: running into a resting rock is not the rock hitting you
	var surface: Vector3 = item.linear_velocity + item.angular_velocity.cross(at - item.global_position)
	return surface.dot(normal)

func _send_melee_impact(carrier: int, item: RigidBody3D, speed: float) -> void:
	var id: String = _world.held.get(carrier, "")
	if _world._held_item(id) != item:
		return
	var strength: float = lerpf(0.45, 1.0, smoothstep(4.1, 13.0, speed))
	if carrier == Net.my_id():
		_world._receive_melee_impact(_world.seed_value, id, strength)
	elif carrier > 1:
		_world._receive_melee_impact.rpc_id(carrier, _world.seed_value, id, strength)
