extends RefCounted
## Field rescue: a helper with a medkit kneels by a downed teammate and revives them.
##
## State: `attempts` maps helper peer -> [patient peer, elapsed seconds, medkit id]. The host
## owns it and sends it to clients in the route snapshot. `hold_requested` is local: the
## player is holding the rescue key, so releasing it cancels the attempt.
## Lifetime: one per world. An attempt ends when it revives the patient, or is cancelled when
## the helper lets go, stops sending input, changes items or loses reach.
## Dependencies: reads the world's crew, items and downed bodies; revives through the world.

const RANGE: float = 1.85

var attempts: Dictionary = {}
var hold_requested: bool = false
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func helping(helper: int) -> bool:
	return attempts.has(helper)

func being_rescued(patient: int) -> bool:
	for attempt: Array in attempts.values():
		if attempt[0] == patient:
			return true
	return false

## Local: the rescue key went down; the host decides whether there is a patient.
func request_hold() -> void:
	hold_requested = true
	_world._send_action("rescue_start")

## Local: the rescue key went up, or focus or the pointer was lost.
func release_input() -> void:
	if hold_requested:
		hold_requested = false
		_world._send_action("rescue_cancel")

## Host: starts reviving the nearest patient with the medkit in hand.
func start(helper: int) -> void:
	var patient: int = nearby_patient(helper)
	if patient != 0:
		attempts[helper] = [patient, 0.0, _world.held[helper]]
		_world._inventory.sync_visibility()

func cancel(helper: int) -> void:
	if attempts.erase(helper):
		_world._inventory.sync_visibility()

## Forgets a peer that left without touching pockets.
func forget(helper: int) -> void:
	attempts.erase(helper)

func patient_ready(helper: int, patient: int, reach: float) -> bool:
	var held: Dictionary = _world.held
	if RouteRescue.id_for(patient) in held.values() or helper == patient or not _world.walkers.get(helper,false) or _world.rescue.down(helper) or _world._held_behavior(helper) != "medkit" or _world._vehicle.boarding(helper):
		return false
	var kit: String = held.get(helper, "")
	if not _world.resources.active.has(kit) or _world.resources.equipment_spent(kit):
		return false
	var player: CharacterBody3D = _world._peers.get(helper)
	var body: RigidBody3D = _world.rescue.bodies.get(patient)
	if not player or not body or body.has_meta("ally_toss") or (Net.is_server() and body.freeze) or body.collision_layer != 2:
		return false
	if player.position.distance_to(body.position) > reach or body.linear_velocity.length_squared() > 16.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*0.68,body.position+Vector3.UP*0.12,17)
	return _world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func nearby_patient(helper: int) -> int:
	var best: int = 0
	var distance: float = RANGE + _world._crouch_reach(helper)
	for patient: int in _world.rescue.bodies:
		if being_rescued(patient) or not patient_ready(helper,patient,distance):
			continue
		best = patient
		distance = _world._peers[helper].position.distance_to(_world.rescue.bodies[patient].position)
	return best

## Host: advances every attempt; the helper kneels, pumps and slaps until the patient revives.
func update(delta: float) -> void:
	for helper: int in attempts.keys():
		var attempt: Array = attempts[helper]
		var patient: int = attempt[0]
		var sample: Array = _world._inputs.get(helper, [])
		if _world.finished or sample.is_empty() or _world._physics_clock - float(sample[2]) > CrewWorld.INPUT_TIMEOUT \
			or _world.held.get(helper, "") != attempt[2] or not patient_ready(helper, patient, RANGE + 0.25 + _world._crouch_reach(helper)):
			cancel(helper)
			continue
		var body: RigidBody3D = _world.rescue.bodies[patient]
		var player: CharacterBody3D = _world._peers[helper]
		var proxy: RouteRagdoll = RouteRescue.ragdoll(body)
		var chest: RigidBody3D = proxy._segments.get("chest")
		var toward := (chest.position if chest else body.position) - player.position
		toward.y = 0.0
		var elapsed: float = attempt[1]
		attempt[1] += delta
		if toward.length_squared() > 0.04:
			player.rotation.y = lerp_angle(player.rotation.y, atan2(-toward.x, -toward.z), 1.0 - exp(-delta * 18.0))
			if elapsed < RouteRescue.FIELD_GRAB_END:
				var step: float = clampf(toward.length() - RouteRescue.KNEEL_DISTANCE, 0.0, 2.1 * delta)
				player.move_and_collide(toward.normalized() * step)
		RouteRescue.drive_field_rescue(player.global_transform, proxy, elapsed, delta)
		var head: RigidBody3D = proxy._segments.get("head")
		for pump: float in RouteRescue.FIELD_PUMPS:
			if chest and elapsed < pump and float(attempt[1]) >= pump:
				_world._sound_event("cpr", chest.global_position, -12.0)
		for slap in RouteRescue.FIELD_SLAPS:
			if elapsed < slap and float(attempt[1]) >= slap:
				_world._sound_event("slap", head.position if head else body.position + Vector3.UP * 0.42, -4.5)
		if float(attempt[1]) >= RouteRescue.FIELD_TIME:
			_world._revive_at(patient,_world._walking_point(body.position),CrewWorld.MAX_HEALTH*0.42)
			if _world.resources.consume_equipment(attempt[2]):
				_world.held.erase(helper)
			cancel(helper)
