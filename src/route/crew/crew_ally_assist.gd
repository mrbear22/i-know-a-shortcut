extends RefCounted
## Teammates helping each other: one walker takes another by the hand to scoop and toss them,
## or catches a friend hanging below a ledge by the raised hand and hauls them over the rim.
##
## State: `handholds` (helper -> held friend) and `pulling` (helper -> physics clock when the
## haul started) are host-owned and sent in the route snapshot. `_catch_requests` (helper ->
## [friend, deadline]) is the host's short window for a catch pressed slightly early.
## Lifetime: one per world. A hold ends when either walker goes down, leaves or drifts apart.
## Dependencies: knocks the friend out through the world and hands the body to the world's
## carry state (`held`, `_drags`, `_prop_actions`).

var handholds: Dictionary = {}
var pulling: Dictionary = {}
var _catch_requests: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

## Host: retries a catch for a short while, in case the friend's hand is not up yet.
func request_catch(helper: int, friend: int) -> void:
	_catch_requests[helper] = [friend, _world._physics_clock + 0.24]

func forget(peer: int) -> void:
	_catch_requests.erase(peer)

## The peer holds a friend's hand or is held.
func linked(peer: int) -> bool:
	return handholds.has(peer) or peer in handholds.values()

func ledge_candidate(helper: int, target: int) -> bool:
	if helper == target or not _world.walkers.get(helper, false) or not _world.walkers.get(target, false) or not _world._walker_grounded(helper):
		return false
	var offset: Vector3 = _world._peers[target].position - _world._peers[helper].position
	return offset.y < -0.42 and offset.y > -3.10 and Vector2(offset.x, offset.z).length() <= 1.72 + _world._crouch_reach(helper)

func try_grab(helper: int, target: int) -> bool:
	if not can_grab(helper, target):
		return false
	if _world._peers[helper].position.y - _world._peers[target].position.y > 0.42:
		_hoist_ally(helper, target)
	else:
		handholds[helper] = target
		scoop(helper)
	_world._sound_event("grab", _world._peers[target].position + Vector3.UP * 1.1, -10.0)
	return true

## A friend caught by the raised hand goes limp and hangs from it: the helper hauls the
## ragdoll over the rim by that hand, and it gets up on the ledge once it settles.
func _hoist_ally(helper: int, target: int) -> void:
	var lifter: CharacterBody3D = _world._peers[helper]
	var climber: CharacterBody3D = _world._peers[target]
	var side: Vector3 = climber.global_basis.x
	var hand: String = "hand.R" if side.dot(lifter.position - climber.position) > 0.0 else "hand.L"
	var patient: RigidBody3D = _world._knock_out(target, climber.velocity * Vector3(1, 0.3, 1))
	patient.set_meta("ally_toss", true)
	patient.set_meta("hoist_rim", (climber.position - lifter.position) * Vector3(1, 0, 1))
	_world._health.stunned[target] = _world._physics_clock + 0.4
	_world.held[helper] = RouteRescue.id_for(target)
	_world._carry.drags[helper] = hand
	pulling[helper] = _world._physics_clock

func update_catch_requests() -> void:
	for helper: int in _catch_requests.keys():
		var request: Array = _catch_requests[helper]
		if _world._physics_clock > float(request[1]) or not ledge_candidate(helper, int(request[0])) or try_grab(helper, int(request[0])):
			_catch_requests.erase(helper)

func can_grab(helper: int, target: int) -> bool:
	if helper == target or not _world.walkers.get(helper, false) or not _world.walkers.get(target, false):
		return false
	if _world.held.has(helper) or _world._actions.actions.has(helper) or _world._vehicle.boarding(helper) or _world._vehicle.boarding(target) or handholds.has(helper) or handholds.has(target) or helper in handholds.values() or target in handholds.values():
		return false
	var lifter: CharacterBody3D = _world._peers[helper]
	var ally: CharacterBody3D = _world._peers[target]
	var offset: Vector3 = ally.position - lifter.position
	var flat: Vector3 = offset * Vector3(1, 0, 1)
	if flat.length() > 2.0 + _world._crouch_reach(helper) or offset.y < -3.10 or offset.y > 0.60:
		return false
	if offset.y < -0.42:
		return _world._walker_grounded(helper) and _can_catch_hand(lifter, target)
	if (not _world._walker_grounded(helper) and absf(lifter.velocity.y) > 1.3) or (not _world._walker_grounded(target) and absf(ally.velocity.y) > 1.3):
		return false
	var hand: Vector3 = lifter.position + Vector3.UP * _world._eye_height(helper) * 0.68
	var shoulder: Vector3 = ally.position + Vector3.UP * _world._eye_height(target) * 0.80
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(hand, shoulder, 1 | RouteVehicle.BED_LAYER)
	return _world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func release(peer: int) -> void:
	var helper: Variant = peer if handholds.has(peer) else handholds.find_key(peer)
	if helper != null:
		handholds.erase(helper)
		pulling.erase(helper)

func scoop(helper: int) -> void:
	if pulling.has(helper) or _world._actions.actions.has(helper):
		return
	var target: int = handholds[helper]
	var lifter: CharacterBody3D = _world._peers[helper]
	var ally: CharacterBody3D = _world._peers[target]
	var toward: Vector3 = ally.position - lifter.position
	var face: float = atan2(-toward.x, -toward.z)
	var patient: RigidBody3D = _world._knock_out(target)
	patient.set_meta("ally_toss", true)
	_world._health.stunned[target] = _world._physics_clock + 1.65
	var id: String = RouteRescue.id_for(target)
	_world.held[helper] = id
	_world._carry.drags[helper] = "chest"
	_world._actions.actions[helper] = ["body_windup", 0.0, id, face, lifter.rotation.y]

func ledge_wrist_target(lifter: CharacterBody3D, target: CharacterBody3D) -> Vector3:
	var flat: Vector3 = (target.position - lifter.position) * Vector3(1, 0, 1)
	return lifter.position + flat.limit_length(0.86 + _world._crouch_reach(int(_world._peers.find_key(lifter))) * 0.58) + Vector3.UP * 0.06

func _can_catch_hand(lifter: CharacterBody3D, target_peer: int) -> bool:
	if _world._walker_grounded(target_peer):
		return false
	var target: CharacterBody3D = _world._peers[target_peer]
	var hand: Vector3 = ledge_wrist_target(lifter, target)
	var eyes: float = float(target.get_meta("eye_height", 1.45))
	var raised_hand: Vector3 = target.position + Vector3.UP * (eyes + 0.38)
	raised_hand += ((lifter.position - target.position) * Vector3(1, 0, 1)).limit_length(0.31)
	if raised_hand.distance_to(hand) > 0.33 + _world._crouch_reach(int(_world._peers.find_key(lifter))) * 0.42:
		return false
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(raised_hand, hand + Vector3.UP * 0.025, 1)
	return _world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func prune() -> void:
	for helper: int in handholds.keys():
		var target: int = handholds[helper]
		var lifter: CharacterBody3D = _world._peers.get(helper)
		var ally: CharacterBody3D = _world._peers.get(target)
		if not lifter or not ally or not _world.walkers.get(helper, false) or not _world.walkers.get(target, false):
			release(helper)
			continue
		var offset: Vector3 = ally.position - lifter.position
		if Vector2(offset.x, offset.z).length() > 1.90 or absf(offset.y) > 3.25:
			release(helper)
