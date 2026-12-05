extends RefCounted
## Slaps between walkers: the local aim at a face in reach, the host's swing and hit, and
## the palm path and reactions the pose code reads.
##
## State: `swings` maps attacker peer -> [target peer, swing clock, landed]. The host owns it
## and sends it to clients in the route snapshot, so every peer poses the same swing.
## Lifetime: one per world. A swing ends after its motion, or when the attacker stops
## walking, takes something in hand or leaves.
## Dependencies: reads the world's crew and view, and hurts and sounds through the world.

const DURATION: float = 0.40
const MOTION_DURATION: float = 0.60
const CONTACT_TIME: float = 0.20

var swings: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

## Host: forgets a peer that left.
func forget(peer: int) -> void:
	swings.erase(peer)

## Local: the walker whose face the peer aims at within reach, or 0.
func aimed_target(peer: int) -> int:
	var player: CharacterBody3D = _world._peers.get(peer)
	if not player:
		return 0
	var aim: Transform3D = _world._interaction_view(peer)
	var origin: Vector3 = aim.origin
	var direction: Vector3 = -aim.basis.z
	var eye: Vector3 = player.position + Vector3.UP * _world._eye_height(peer)
	var best: int = 0
	var depth: float = INF
	for other: int in _world._peers:
		if other == peer or not _world.walkers.get(other,false):
			continue
		var target: CharacterBody3D = _world._peers[other]
		if player.position.distance_to(target.position) > 1.78 + _world._crouch_reach(peer):
			continue
		var face := target.position+Vector3.UP*float(target.get_meta("eye_height",1.45))
		var vector := face-origin
		var t := vector.dot(direction)
		var chest: Vector3 = target.position.lerp(face, 0.58)
		var miss: float = minf(_world._carry.aim_error(origin, direction, face), _world._carry.aim_error(origin, direction, chest))
		miss = minf(miss, _world._carry.aim_error(eye, direction, chest))
		if t > 0.0 and t < depth and miss < 0.54 + _world._crouch_reach(peer) * 0.33:
			best = other
			depth = t
	return best

func start(peer: int, target: int) -> void:
	if not swings.has(peer):
		swings[peer] = [target,0.0,false]

func update(delta: float) -> void:
	for peer: int in swings.keys():
		if not _world.walkers.get(peer,false) or _world.held.has(peer) or not _world._peers.has(peer):
			swings.erase(peer)
			continue
		var swing: Array = swings[peer]
		var previous: float = swing[1]
		# The swing clock drives the clip, hand path and hit reaction together.
		var motion_delta: float = delta * (MOTION_DURATION / DURATION)
		swing[1] = previous + motion_delta
		var attacker: CharacterBody3D = _world._peers[peer]
		var marked_target: CharacterBody3D = _world._peers.get(swing[0])
		if previous < CONTACT_TIME and marked_target:
			var facing := marked_target.position - attacker.position
			if Vector2(facing.x, facing.z).length_squared() > 0.02:
				attacker.rotation.y = lerp_angle(attacker.rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-motion_delta * 14.0))
		if previous < CONTACT_TIME and float(swing[1]) >= CONTACT_TIME:
			var target: int = swing[0]
			var player: CharacterBody3D = _world._peers[peer]
			var other: CharacterBody3D = _world._peers.get(target)
			if target != peer and other and _world.walkers.get(target,false):
				var direction := other.position-player.position
				if direction.length() < 1.85 + _world._crouch_reach(peer):
					var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*1.1,other.position+Vector3.UP*1.1,17)
					if _world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
						swing[2] = true
						_world._sound_event("slap",other.position+Vector3.UP*1.40,-9.0)
						var stagger := direction
						stagger.y = 0.0
						other.move_and_collide(stagger.normalized() * 0.11)
						_world._health.hurt(target,9.0,direction.normalized()*1.8,false)
		if float(swing[1]) >= MOTION_DURATION:
			swings.erase(peer)

func grip(peer: int) -> Dictionary:
	var player: CharacterBody3D = _world._peers[peer]
	var swing: Array = swings[peer]
	var t: float = swing[1]
	var height: float = float(player.get_meta("eye_height", 1.45))
	var contact := player.to_global(Vector3(0.0, height * 0.78, -height * 0.63))
	var other: CharacterBody3D = _world._peers.get(swing[0])
	if other:
		# The cheek and jaw rather than the eyes: the arm stays near shoulder height,
		# where the shirt sleeve can follow it.
		contact = other.position + Vector3.UP * (float(other.get_meta("eye_height", 1.45)) - 0.24)
		contact += player.global_basis.x * 0.08
	return {1: [palm(player.global_transform, height, t, contact), player.global_basis.x, 0.0]} if t < 0.51 else {}

## The slap clip's full body turn suits the wind-up. From the strike on it would
## rotate the shoulders past the hand target, so the turn is reduced.
static func body_weight(t: float) -> float:
	return lerpf(1.0, 0.22, smoothstep(0.14, 0.21, t))

## The clip leaves the right shoulder behind the chest at the strike, so the arm would
## pass through the body. The shoulders turn forward into the hit and back after it.
static func shoulder_turn(t: float) -> float:
	return 0.45 * smoothstep(0.12, CONTACT_TIME, t) * (1.0 - smoothstep(0.32, 0.48, t))

## Palm path of a standing slap. The wind-up draws the hand out to the side at chest
## height (not up behind the head, which tore the sleeve), the strike sweeps round the
## outside of the slapper's own face, and after the hit the hand returns in front of the chest.
static func palm(player: Transform3D, height: float, t: float, contact: Vector3) -> Vector3:
	var windup := player * Vector3(height * 0.42, height * 0.70, 0.04)
	var sweep := player * Vector3(height * 0.42, height * 0.76, -height * 0.48)
	var rest := player * Vector3(height * 0.24, height * 0.56, -height * 0.25)
	var local_contact := player.affine_inverse() * contact
	local_contact.z = minf(local_contact.z, -height * 0.34)
	var follow_local := local_contact - Vector3(height * 0.20, 0.0, 0.0)
	follow_local.z = minf(follow_local.z, -height * 0.40)
	var follow := player * follow_local
	var recover := player * Vector3(height * 0.17, height * 0.68, -height * 0.46)
	if t < 0.11:
		return rest.lerp(windup, smoothstep(0.0, 0.11, t))
	if t < CONTACT_TIME:
		var s := pow(inverse_lerp(0.11, CONTACT_TIME, t), 1.48)
		return windup.lerp(sweep, s).lerp(sweep.lerp(contact, s), s)
	if t < 0.29:
		return contact.lerp(follow, smoothstep(CONTACT_TIME, 0.29, t))
	if t < 0.40:
		return follow.lerp(recover, smoothstep(0.29, 0.40, t))
	return recover.lerp(rest, smoothstep(0.40, 0.51, t))

func reaction(peer: int) -> float:
	for swing: Array in swings.values():
		if swing.size() > 2 and swing[2] and swing[0] == peer:
			return clampf(inverse_lerp(CONTACT_TIME, MOTION_DURATION, float(swing[1])), 0.0, 1.0)
	return -1.0
