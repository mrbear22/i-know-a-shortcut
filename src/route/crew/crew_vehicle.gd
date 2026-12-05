extends RefCounted
## The crew's vehicle: seats and doors, driving, crashes and the parts they knock loose.
##
## State: `seat_slots` (peer -> seat), `seat_steps` (peer -> [from, doorway, to, progress,
## boarding, door] while climbing in or out), `driver`, the door a side crash holds open,
## and `spawn`, where a vehicle that falls off the course returns. The host owns them and
## sends seats, steps and the driver in snapshots; `remote_doors` is a client's copy of the
## doors to animate.
## Lifetime: one per world, idle until the world mounts a vehicle (`CrewWorld.jeep`).
## Dependencies: hurts walkers through the world's health and moves loose parts through the
## world's resources.

var seat_slots: Dictionary = {}
var seat_steps: Dictionary = {}
var driver: int = 0
var spawn: Transform3D
var remote_doors: Array = []
var _crash_door: int = -1
var _crash_door_until: float = 0.0
var _last_impact_audio: float = -1.0
var _last_part_impact: float = -1.0
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

## The peer is climbing in or out of a seat.
func boarding(peer: int) -> bool:
	return seat_steps.has(peer)

func change_seat(peer: int, body: CharacterBody3D) -> void:
	if seat_steps.has(peer):
		return
	if seat_slots.has(peer):
		if absf(_world.jeep.speed) > 0.8:
			return
		var slot: int = seat_slots[peer]
		if driver == peer:
			driver = 0
			_world.jeep.speed = 0.0
		seat_slots.erase(peer)
		var side := -1.0 if slot == 0 or slot == 4 else 1.0
		var way: Vector3 = _doorway(slot, side)
		var outside: Vector3 = _world._walking_point(way)
		seat_steps[peer] = [body.position, way, outside, 0.0, false, _door_id(slot, side)]
		return
	if not _world.walkers.get(peer, false) or _world.held.has(peer) or body.position.distance_to(_world.jeep.position) > 5.2 or absf(_world.jeep.speed) > 0.8:
		return
	var slot: int = _available_seat()
	if slot < 0:
		return
	var side := -1.0 if _world.jeep.to_local(body.position).x < 0.0 else 1.0
	var way: Vector3 = _doorway(slot, side)
	seat_slots[peer] = slot
	_world.walkers[peer] = false
	seat_steps[peer] = [body.position, way, _world.jeep.seat_pose(slot).origin, 0.0, true, _door_id(slot, side)]
	body.velocity = Vector3.ZERO
	if slot == 0:
		driver = peer
	if peer == Net.my_id():
		_world._yaw = 0.0

func _available_seat() -> int:
	for slot: int in _world.jeep.seat_order:
		if slot not in seat_slots.values():
			return slot
	return -1

func _door_id(slot: int, side: float) -> int:
	return (2 if slot >= 3 else 0) + (1 if side > 0.0 else 0)

func open_doors() -> Array:
	var result: Array = []
	for transition in seat_steps.values():
		result.append(transition[5])
	if _world._physics_clock < _crash_door_until:
		result.append(_crash_door)
		result.append(_crash_door + 2)
	return result

func _doorway(slot: int, side: float) -> Vector3:
	var at: Vector3 = _world.jeep.seat_position(slot)
	return _world.jeep.to_global(Vector3(side * 1.74, 0.74, at.z))

func update_seated(peer: int, delta: float) -> void:
	var body: CharacterBody3D = _world._peers[peer]
	if seat_steps.has(peer):
		var travel: Array = seat_steps[peer]
		travel[3] = minf(float(travel[3]) + delta * 2.85, 1.0)
		var f: float = travel[3]
		var source: Vector3 = travel[0]
		var door: Vector3 = travel[1]
		var target: Vector3 = travel[2]
		body.position = source.lerp(door, smoothstep(0, 0.5, f)) if f < 0.5 else door.lerp(target, smoothstep(0.5, 1, f))
		body.rotation = Vector3(0.0, lerp_angle(body.rotation.y, _world.jeep.rotation.y, delta * 10.0), 0.0)
		if f >= 1.0:
			_world.walkers[peer] = not travel[4]
			seat_steps.erase(peer)
		return
	if seat_slots.has(peer):
		body.global_transform = _world.jeep.seat_pose(seat_slots[peer])

func crash(travel := Vector3.ZERO) -> void:
	var severe := _world.jeep.impact.length()
	if severe >= 3.0 and _world._physics_clock - _last_part_impact > 0.22:
		_last_part_impact = _world._physics_clock
		for id in _world.jeep.damage_parts(_world.jeep.impact):
			spawn_part(id,true,travel)
	if severe > 1.15 and _world._physics_clock - _last_impact_audio > 0.20:
		_last_impact_audio = _world._physics_clock
		var strength: float = clampf(severe * 0.14, 0.16, 1.0)
		_world._vehicle_camera_impact(_world.seed_value, _world.jeep.position, strength)
		if Net.players.size() > 1:
			_world._vehicle_camera_impact.rpc(_world.seed_value, _world.jeep.position, strength)
		_world._sound_event("metal_hit",_world.jeep.position + Vector3.UP * 0.68,clampf(-20.0+severe*2.0,-18.0,-5.0))
	var direction := _world.jeep.impact.normalized()
	var frontal := direction.dot(-_world.jeep.global_basis.z)
	var sideways := absf(direction.dot(_world.jeep.global_basis.x)) > 0.59
	if severe < (2.72 if sideways else 3.45):
		return
	var through_glass := frontal > 0.61 and not sideways
	if through_glass:
		_world.jeep.set_glass_broken(true)
	elif sideways:
		_crash_door = 1 if direction.dot(_world.jeep.global_basis.x) > 0.0 else 0
		_crash_door_until = _world._physics_clock + 1.35
	for peer in seat_slots.keys():
		var slot: int = seat_slots[peer]
		if through_glass and slot >= 3 and severe < 4.35:
			continue
		var launch := _world.jeep.impact * 1.43 + Vector3.UP * (1.8 + severe * 0.31)
		var downed: RigidBody3D = _world._health.hurt(peer, 20.0 + severe * 4.0, launch, true, "_world.jeep")
		if downed:
			downed.angular_velocity = launch.cross(Vector3.UP) * 0.65

func can_install_part(item: String, where: Vector3) -> bool:
	if not _world.jeep or not item.begins_with("_world.jeep/") or absf(_world.jeep.speed) > 0.5:
		return false
	var id := item.trim_prefix("_world.jeep/")
	return id in _world.jeep.missing_parts and where.distance_to(_world.jeep.part_mount(id)) <= 2.25

func spawn_part(id: String, authority: bool, travel := Vector3.ZERO) -> void:
	var key := "_world.jeep/" + id
	if _world.resources.active.has(key):
		return
	var body := _world.jeep.make_loose_part(id,authority)
	_world.resources.add_child(body)
	_world.jeep.release_part(body, id, _world.jeep.impact, travel)
	if authority and id.begins_with("wheel_"):
		body.set_meta("previous_wheel_position", body.global_position)
		body.set_meta("previous_wheel_velocity", body.linear_velocity)
	_world.resources.active[key] = body

func remove_part(id: String) -> void:
	var key := "_world.jeep/" + id
	var body: RigidBody3D = _world.resources.active.get(key)
	if body:
		_world.resources.active.erase(key)
		_world._net.object_targets.erase(key)
		body.queue_free()
	_world.jeep.set_part_missing(id,false)

func update_loose_parts() -> void:
	for id in _world.jeep.missing_parts:
		var key := "_world.jeep/" + id
		var item: RigidBody3D = _world.resources.active.get(key)
		if not item or item.freeze or item.collision_layer == RouteVehicle.CARGO_LAYER:
			continue
		if id.begins_with("wheel_"):
			_check_loose_wheel(item)
		if item.position.y < _world._recovery_y or item.position.distance_to(_world.jeep.position) > 100.0:
			var side := signf(_world.jeep.part_mount(id).x-_world.jeep.position.x)
			item.position = _world._walking_point(_world.jeep.to_global(Vector3(2.5*side,0.0,1.2)))+Vector3.UP*0.4
			item.linear_velocity = Vector3.ZERO
			item.angular_velocity = Vector3.ZERO
			item.remove_meta("previous_wheel_position")

func _check_loose_wheel(wheel: RigidBody3D) -> void:
	var end := wheel.global_position
	var start: Vector3 = wheel.get_meta("previous_wheel_position", end)
	var velocity: Vector3 = wheel.get_meta("previous_wheel_velocity", wheel.linear_velocity)
	wheel.set_meta("previous_wheel_position", end)
	wheel.set_meta("previous_wheel_velocity", wheel.linear_velocity)
	if velocity.length_squared() < 12.25 or start.distance_squared_to(end) < 0.0004:
		return
	for peer: int in _world._peers:
		if not _world.walkers.get(peer, false) or seat_steps.has(peer):
			continue
		var player: CharacterBody3D = _world._peers[peer]
		if RouteVehicle.wheel_crosses_player(start, end, player.global_position, float(player.get_meta("eye_height", 1.45)) * 0.60):
			var downed := _world._health.hurt(peer, clampf(velocity.length() * 4.8, 20.0, 80.0),
				velocity.limit_length(10.0) * 0.63 + Vector3.UP * 0.8, true, "_world.jeep")
			if downed:
				wheel.linear_velocity *= 0.54
				wheel.set_meta("previous_wheel_velocity", wheel.linear_velocity)
			return

func drive(motion: Vector2, delta: float) -> void:
	if _world.finished or _world.failed:
		return
	var target_speed: float = maxf(motion.y, 0.0) * RouteVehicle.GEAR_LIMITS[_world.jeep.gear] * _world.jeep.drive_condition()
	if _world.jeep.gear < 0:
		target_speed = -target_speed
	var acceleration: float = 3.9 if motion.y > 0.0 else (8.0 if motion.y < 0.0 else 2.0)
	_world.jeep.speed = move_toward(_world.jeep.speed, target_speed, delta * acceleration)
	var turn: float = motion.x * signf(_world.jeep.speed) * minf(absf(_world.jeep.speed) * 0.38, 1.45) * delta
	var heading: float = wrapf(_world.jeep.rotation.y - turn, -PI, PI)
	var axes: Basis = Basis(Vector3.UP, heading)
	var travel: Vector3 = -axes.z * _world.jeep.speed * delta
	var target: Vector3 = _world.jeep.position + travel
	var floor_y: float = _floor_at(target)
	var front_y: float = _floor_at(target - axes.z * 1.41)
	var rear_y: float = _floor_at(target + axes.z * 1.41)
	var right_y: float = _floor_at(target + axes.x * 1.1)
	var left_y: float = _floor_at(target - axes.x * 1.1)
	var lean: Vector2 = _world.jeep.road_lean()
	var falling: bool = floor_y < target.y - 0.65 or is_inf(floor_y)
	if falling:
		_world.jeep.falling_speed -= 15.5 * delta
		target.y += _world.jeep.falling_speed * delta
	else:
		var landing: float = maxf(0.0, -_world.jeep.falling_speed)
		_world.jeep.falling_speed = 0.0
		target.y = floor_y + 0.07
		if not is_inf(front_y) and not is_inf(rear_y) and not is_inf(left_y) and not is_inf(right_y):
			var slope: Vector2 = Vector2(atan2(front_y - rear_y, 2.82), atan2(right_y - left_y, 2.2))
			lean = lean.lerp(slope.clamp(Vector2(-0.44, -0.38), Vector2(0.44, 0.38)), minf(delta * 14.0, 1.0))
		if landing > 5.0:
			_world.jeep.impact = Vector3.DOWN * landing
			crash(travel / delta)
	if target.y < _world._recovery_y:
		_world.jeep.set_road_pose(spawn.origin, spawn.basis.get_euler().y, Vector2.ZERO)
		_world.jeep.speed = 0.0
		_world.jeep.falling_speed = 0.0
		return
	if target.y > _world.jeep.position.y + 0.47:
		_world.jeep.speed = 0.0
		return
	var previous: Vector3 = _world.jeep.position
	var impact_speed: float = absf(_world.jeep.speed)
	if _world.jeep.advance_to(target, heading, lean):
		_world.jeep.progress = _world._distance_from_start(_world.jeep.position)
		_hit_walkers(previous, impact_speed)
	else:
		crash(travel / delta)

func _floor_at(point: Vector3) -> float:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 1.15, point + Vector3.DOWN * 2.0, 1)
	var hit: Dictionary = _world.get_world_3d().direct_space_state.intersect_ray(ray)
	return -INF if hit.is_empty() else (hit["position"] as Vector3).y

func _hit_walkers(previous: Vector3, impact_speed: float) -> void:
	if impact_speed < 2.1:
		return
	var travel := (_world.jeep.position-previous)*Vector3(1,0,1)
	if travel.length_squared() < 0.00004:
		return
	var direction := travel.normalized()
	var half: Vector3 = _world.jeep.size * 0.5
	for peer: int in _world._peers.keys():
		if not _world.walkers.get(peer,false) or seat_steps.has(peer):
			continue
		var player: CharacterBody3D = _world._peers[peer]
		var chest := player.position+Vector3.UP*0.64
		var local := _world.jeep.to_local(chest)-Vector3(0.0,0.96,0.56)
		if absf(local.x) > half.x+0.24 or absf(local.z) > half.z+0.23 or absf(local.y) > half.y+0.27:
			continue
		var offset := (chest-(previous+_world.jeep.global_basis.z*0.56))*Vector3(1,0,1)
		if offset.dot(direction) < 0.04:
			continue
		var impulse := direction * (impact_speed*0.85+0.7)+Vector3.UP*(1.3+impact_speed*0.23)
		var ragdoll: RigidBody3D = _world._health.hurt(peer,clampf(9.0+impact_speed*6.4,0.0,120.0),impulse,true,"_world.jeep")
		if ragdoll:
			ragdoll.angular_velocity = direction.cross(Vector3.UP)*2.4
			_world._sound_event("hit",chest,-9.0)
			_world.jeep.speed *= 0.86
