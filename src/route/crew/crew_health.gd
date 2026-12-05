extends RefCounted
## Health of the crew: damage, knockouts and stuns, shot deaths, drowning breath and warmth.
##
## State: `points` (peer -> health), `stunned` (peer -> physics clock when a knocked-out but
## living walker gets up), `shot_deaths` and `drowning` (peer -> seconds under water). The
## host owns them and sends `points`, `shot_deaths` and `drowning` to clients. `plant_time`
## is each peer's own clock for posing a shot body.
## Lifetime: one per world; a walker's entries are added when it spawns and forgotten when it
## leaves. Turning a walker into a downed body and back stays with the world, which also
## owns `_check_failure`.

var points: Dictionary = {}
var stunned: Dictionary = {}
var shot_deaths: Dictionary = {}
var plant_time: Dictionary = {}
var drowning: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func forget(peer: int) -> void:
	points.erase(peer)
	shot_deaths.erase(peer)
	stunned.erase(peer)
	drowning.erase(peer)
	plant_time.erase(peer)

## A revived walker breathes again and keeps at least `restored` health.
func restore(peer: int, restored: float) -> void:
	drowning.erase(peer)
	points[peer] = maxf(float(points.get(peer,0.0)),restored)
	shot_deaths.erase(peer)
	stunned.erase(peer)

func hurt(peer: int, damage: float, impulse: Vector3, tumble: bool, cause: String = "attack") -> RigidBody3D:
	if _world.rescue.down(peer):
		return null
	points[peer] = maxf(0.0, float(points.get(peer,CrewWorld.MAX_HEALTH)) - damage)
	_world._incident("death" if points[peer] <= 0.0 else cause, (_world._peers[peer] as Node3D).global_position + Vector3.UP * 0.9)
	if points[peer] > 0.0 and not tumble:
		return null
	if points[peer] > 0.0:
		stunned[peer] = _world._physics_clock + 2.6
	var body: RigidBody3D = _world._knock_out(peer,impulse)
	if points[peer] <= 0.0 and cause == "shot":
		shot_deaths[peer] = true
	_world._check_failure()
	return body

func crew_wiped() -> bool:
	if Net.players.is_empty() or _world._peers.is_empty():
		return false
	for peer: int in Net.players:
		if float(points.get(peer, CrewWorld.MAX_HEALTH)) > 0.0 and not _world.rescue.lost.has(peer):
			return false
	return true

func plant_posed(patient: int) -> bool:
	return shot_deaths.has(patient) and not _world._field_rescue.being_rescued(patient) and RouteRescue.id_for(patient) not in _world.held.values()

## Host: once the shot body has fallen, plant it face down with the hips up. Not in water,
## where the body floats instead.
func settle_shot_bodies(delta: float) -> void:
	for patient: int in shot_deaths:
		var body: RigidBody3D = _world.rescue.bodies.get(patient)
		if not body or body.freeze or not plant_posed(patient) or _world._water.zone_at(body.global_position):
			continue
		var elapsed: float = float(plant_time.get(patient, 0.0))
		if RouteRescue.plant_weight(elapsed) <= 0.0 and body.linear_velocity.length() > 3.0:
			continue
		RouteRescue.settle_face_plant(RouteRescue.ragdoll(body), _world._sample_ground_y(body.position), elapsed, delta)

func recover_stunned() -> void:
	for peer in stunned.keys():
		if _world._field_rescue.being_rescued(peer) or RouteRescue.id_for(peer) in _world.held.values():
			continue
		if _world.rescue.lost.has(peer):
			stunned.erase(peer)
			points[peer] = 0.0
			continue
		var body: RigidBody3D = _world.rescue.bodies.get(peer)
		if not body or _world._physics_clock < float(stunned[peer]) or body.linear_velocity.length() > 4.0:
			continue
		var player: CharacterBody3D = _world._peers[peer]
		if body.has_meta("ally_toss"):
			var ground: Dictionary = _world._settled_toss_ground(body)
			if ground.is_empty():
				continue
			_world._begin_toss_get_up(peer, player, body, ground["position"])
		else:
			_world._restore_walking_pose(player,_world._walking_point(body.position))
		_world.rescue.clear_peer(peer)
		_world._carry.release_friend(peer)
		_world.walkers[peer] = true
		stunned.erase(peer)

## Host: standing by a campfire restores health at the fire's authored rate.
func warm_at_campfires(delta: float) -> void:
	for peer: int in _world._peers:
		var current: float = float(points.get(peer, CrewWorld.MAX_HEALTH))
		if current <= 0.0 or current >= CrewWorld.MAX_HEALTH or not _world.walkers.get(peer, false) or _world.rescue.down(peer):
			continue
		points[peer] = _world._camps.warmed(current, (_world._peers[peer] as Node3D).global_position, CrewWorld.MAX_HEALTH, delta)

func update_submersion(peer: int, body: CharacterBody3D, delta: float) -> bool:
	var water: Marker3D = _world._water.zone_at(body.global_position)
	var breath: float = float(water.get_meta("breath_seconds", 0.0)) if water else 0.0
	if breath <= 0.0 or body.global_position.y + float(body.get_meta("eye_height", 1.45)) >= water.global_position.y:
		drowning.erase(peer)
		return false
	var elapsed: float = float(drowning.get(peer, 0.0)) + delta
	drowning[peer] = elapsed
	if elapsed < breath:
		return false
	drowning.erase(peer)
	hurt(peer, CrewWorld.MAX_HEALTH, Vector3.ZERO, true)
	return true

## Every peer: shot bodies keep their face-down pose on their own clock.
func pose_shot_bodies(delta: float) -> void:
	for peer: int in plant_time.keys():
		if not shot_deaths.has(peer) or not _world.rescue.bodies.has(peer):
			plant_time.erase(peer)
	for peer: int in shot_deaths:
		var shot_body: RigidBody3D = _world.rescue.bodies.get(peer)
		if not shot_body:
			continue
		plant_time[peer] = float(plant_time.get(peer, 0.0)) + delta
		if plant_posed(peer):
			RouteRescue.pose_face_plant(RouteRescue.ragdoll(shot_body), float(plant_time[peer]))
