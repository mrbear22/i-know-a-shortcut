extends RefCounted
## What walkers carry: picking up, holding, placing and dropping props, and dragging downed
## teammates by a limb.
##
## State: `anchors` (item id -> the hold point a placeable item was taken up by) and `drags`
## (carrier peer -> the dragged body segment). Who holds what stays in `CrewWorld.held`,
## which every system reads; this module is the one that changes it for carrying. The host
## owns all of it and sends it in the route snapshot.
## Lifetime: one per world; entries end when the carrier drops, goes down or leaves.
## Dependencies: reads the world's crew, aim and resources, and starts or clears the
## carrier's prop action and haul.

var anchors: Dictionary = {}
var drags: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func place_free(peer: int, item: RigidBody3D, aimed: Variant) -> void:
	var target: Transform3D = item.global_transform
	var building: bool = ExpeditionGrip.placeable(item)
	if not building and RouteWeapons.can_rotate(item, _world.held[peer]) and aimed is String:
		var pose: PackedStringArray = String(aimed).split(",")
		if pose.size() != 5:
			return
		for field: String in pose:
			if not field.is_valid_float() or not is_finite(float(field)):
				return
		var angles: Vector3 = Vector3(float(pose[0]), float(pose[1]), float(pose[2])).clamp(-Vector3.ONE * PI, Vector3.ONE * PI)
		var reach: float = clampf(float(pose[3]), CrewWorld.MIN_CARRY_REACH, CrewWorld.MAX_CARRY_REACH)
		var facing: Transform3D = Transform3D(Basis(Vector3.UP, wrapf(float(pose[4]), -PI, PI)), _world._peers[peer].global_position)
		target = ExpeditionGrip.constrain_carry(item, ExpeditionGrip.carry_pose(facing, item, angles, reach, _world._eye_height(peer)), _world._peers[peer], CrewWorld.HELD_CLEARANCE_MASK)
	var shapes: Array[CollisionShape3D] = ExpeditionGrip.colliders(item)
	if shapes.is_empty():
		return
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var mask: int = CrewWorld.CARRY_COLLISION_MASK if building else 31 | CrewWorld.WALKER_LAYER
	var query: PhysicsShapeQueryParameters3D = ExpeditionGrip.shape_query(mask, [item.get_rid()])
	var settle: bool = building
	if not building and not RouteWeapons.can_rotate(item, _world.held[peer]):
		# Weapons and gear are _world.held against the body, so their hand pose always overlaps
		# the holder. They are set down crosswise just in front of the feet instead.
		target = _set_down_pose(_world._peers[peer], item)
		settle = true
		if not ExpeditionGrip.fits(space, shapes, query, target):
			drop(peer)
			place_sound(item)
			return
	if not ExpeditionGrip.fits(space, shapes, query, target):
		var found: bool = false
		for lift: float in [0.025, 0.065, 0.12, 0.20]:
			var candidate: Transform3D = target.translated(Vector3.UP * lift)
			if ExpeditionGrip.fits(space, shapes, query, candidate):
				target = candidate
				found = true
				break
		if not found:
			var holder: CharacterBody3D = _world._peers[peer]
			var path: PhysicsShapeQueryParameters3D = ExpeditionGrip.shape_query(mask, [item.get_rid(), holder.get_rid()])
			var outward: Vector3 = ((target.origin - holder.position) * Vector3(1, 0, 1)).normalized()
			if ExpeditionGrip.fits(space, shapes, path, target):
				for distance: float in [0.10, 0.21]:
					var motion: Vector3 = outward * distance + Vector3.UP * 0.045
					var candidate: Transform3D = target.translated(motion)
					if ExpeditionGrip.fits(space, shapes, query, candidate) and ExpeditionGrip.sweep(space, shapes, path, target, motion) >= 1.0:
						target = candidate
						found = true
						break
		if not found:
			# No room where the item is _world.held: lay it down in front of the feet instead,
			# and if even that is blocked, let go of it rather than ignore the key.
			var floor_pose: Transform3D = _set_down_pose(_world._peers[peer], item)
			if ExpeditionGrip.fits(space, shapes, query, floor_pose):
				target = floor_pose
				settle = true
			else:
				drop(peer)
				place_sound(item)
				return
	if settle:
		var distance: float = 1.62 if building else 1.08
		var support: float = ExpeditionGrip.sweep(space, shapes, query, target, Vector3.DOWN * distance)
		if support < 1.0:
			target.origin.y -= maxf(0.0, support * distance - 0.018)
	item.global_transform = target
	item.angular_velocity = Vector3.ZERO
	drop(peer)
	place_sound(item)

## Host: the sound of an item being set down, from its material or the default.
func place_sound(item: RigidBody3D) -> void:
	_world._sound_event(String(item.get_meta("place_sound", "place")), item.global_position, -12.0)

## Where a _world.held weapon or piece of gear is laid down: lengthwise across the holder's path,
## just past their toes, flat on its side, so it never starts inside the holder.
func _set_down_pose(player: CharacterBody3D, item: RigidBody3D) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var facing: Basis = Basis(Vector3.UP, player.rotation.y)
	var flat := RouteWeapons.mode_for(RouteWeapons.kind(item)) != RouteWeapons.Mode.NONE
	var basis := facing * Basis(Vector3.UP, PI * 0.5) * (Basis(Vector3.BACK, PI * 0.5) if flat else Basis.IDENTITY)
	var height := size.x if flat else size.y
	var ahead := 0.31 + 0.18 + (size.y if flat else size.x) * 0.5
	return Transform3D(basis, player.global_position + facing * Vector3(0.0, 0.45 + height * 0.5, -ahead))

func drop(peer: int, impulse := Vector3.ZERO) -> void:
	_world._actions.actions.erase(peer)
	_world._allies.pulling.erase(peer)
	if not _world.held.has(peer):
		return
	var item: RigidBody3D = _world._held_item(_world.held[peer])
	anchors.erase(_world.held[peer])
	_world.held.erase(peer)
	if drags.erase(peer):
		return
	if item:
		item.remove_meta("melee_sweeping")
		item.remove_meta("last_prop_turn")
		item.remove_meta("next_swing_impact")
		item.remove_meta(ExpeditionGrip.CLEAR_CARRY)
		item.remove_meta(ExpeditionGrip.PLACEMENT_CARRY)
		item.freeze = not _world.resources.authoritative
		item.collision_layer = 2
		item.sleeping = false
		item.linear_velocity = impulse

func start_drag(peer: int, id: String, limb: String) -> void:
	var player: CharacterBody3D = _world._peers[peer]
	var body := _world.rescue.body_for(id)
	if not body or body.freeze or body.collision_layer != 2 or id in _world.held.values() or _world._field_rescue.being_rescued(int(id.trim_prefix(RouteRescue.PREFIX))):
		return
	var proxy: RouteRagdoll = RouteRescue.ragdoll(body)
	var segment := proxy.drag_segment(limb)
	if not segment or not _drag_reachable(player, segment):
		return
	# Dragged bodies and their limb joints remain authoritative rigid bodies.
	_world.held[peer] = id
	drags[peer] = limb
	_world._sound_event("grab", segment.global_position, -10.0)

func _drag_reachable(player: CharacterBody3D, segment: RigidBody3D) -> bool:
	var bonus: float = _world._crouch_reach(int(_world._peers.find_key(player)))
	var shoulder: Vector3 = player.global_position + Vector3.UP * (0.65 - bonus * 0.35)
	if shoulder.distance_to(segment.global_position) > 1.75 + bonus:
		return false
	var ray := PhysicsRayQueryParameters3D.create(shoulder, segment.global_position + Vector3.UP * 0.05, 17)
	return _world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func limb_contact(limb: RigidBody3D, approach: Vector3) -> Array:
	var shape := limb.get_child(0).shape as CapsuleShape3D
	var axis := limb.global_basis.y.normalized()
	var half: float = maxf(0.0, shape.height * 0.5 - shape.radius)
	var core := limb.global_position + axis * clampf((approach - limb.global_position).dot(axis), -half, half)
	var normal := (approach - core).normalized()
	return [core + normal * shape.radius, normal, 0.96, 0.022, true]

func dragged_limb(peer: int) -> RigidBody3D:
	if not drags.has(peer) or not _world.held.has(peer):
		return null
	var body := _world.rescue.body_for(_world.held[peer])
	return RouteRescue.ragdoll(body).drag_segment(drags[peer]) if body else null

## Support the chest and pelvis at separate points along the carried body.
func body_hold_contacts(rescuer: CharacterBody3D, limb: RigidBody3D) -> Dictionary:
	var patient: RigidBody3D = limb.get_parent().get_parent() as RigidBody3D if limb.get_parent() is RouteRagdoll else limb
	var proxy: RouteRagdoll = RouteRescue.ragdoll(patient)
	var chest: RigidBody3D = proxy.drag_segment("chest") if proxy else null
	if not chest:
		return {}
	var lower: Vector3 = rescuer.global_basis.z * 0.29 + Vector3.DOWN * 0.20
	return {
		1: limb_contact(chest, chest.global_position + lower),
		-1: limb_contact(patient, patient.global_position + lower),
	}

func carrying_body(peer: int) -> bool:
	var action: Array = _world._actions.actions.get(peer, [])
	return not action.is_empty() and action[0] in ["body_windup", "body_throw"] and drags.has(peer)

## Rescuer heading during the Q pickup: turn to the body, hold, turn back with it.
static func body_heading(face: float, start: float, elapsed: float) -> float:
	if elapsed < CrewWorld.BODY_TURN_TIME:
		return lerp_angle(start, face, smoothstep(0.0, CrewWorld.BODY_TURN_TIME, elapsed))
	if elapsed < CrewWorld.BODY_BRACE_TIME:
		return face
	return lerp_angle(face, start, smoothstep(CrewWorld.BODY_BRACE_TIME, CrewWorld.BODY_WINDUP_TIME, elapsed))

## Where the dragged limb trails: behind and to the right of the rescuer, so the
## right arm hangs at the side instead of reaching across the back.
func _drag_anchor(player: CharacterBody3D, forward: Vector3) -> Vector3:
	var height: float = float(player.get_meta("eye_height", 1.45))
	var right := Vector3.UP.cross(-forward).normalized()
	if right.is_zero_approx():
		right = player.global_basis.x
	return player.global_position - forward * height * 0.22 + right * height * 0.27

func update_drags(delta := 1.0 / 60.0) -> void:
	for peer: int in drags.keys():
		var player: CharacterBody3D = _world._peers.get(peer)
		var segment: RigidBody3D = dragged_limb(peer)
		if not player or not segment or not _world.walkers.get(peer, false) or _world._vehicle.boarding(peer):
			drop(peer)
			continue
		var patient := _world.rescue.body_for(_world.held[peer])
		var proxy: RouteRagdoll = RouteRescue.ragdoll(patient)
		var chest: RigidBody3D = proxy.drag_segment("chest") if proxy else null
		var height: float = float(player.get_meta("eye_height", 1.45))
		var velocity := player.velocity * Vector3(1, 0, 1)
		var action: Array = _world._actions.actions.get(peer, [])
		if carrying_body(peer) and chest:
			if player.global_position.distance_to(chest.global_position) > 3.25:
				drop(peer)
				continue
			var elapsed: float = action[1]
			var grab: float = smoothstep(CrewWorld.BODY_TURN_TIME, CrewWorld.BODY_BRACE_TIME, elapsed)
			if grab <= 0.0:
				continue
			var swing: float = smoothstep(CrewWorld.BODY_WINDUP_TIME, CrewWorld.BODY_THROW_RELEASE, elapsed) if action[0] == "body_throw" else 0.0
			var load: float = smoothstep(CrewWorld.BODY_BRACE_TIME, CrewWorld.BODY_WINDUP_TIME, elapsed) * (1.0 - swing)
			var hold: Vector3 = player.to_global(Vector3(-0.21 * load + 0.22 * swing, height * (0.67 - 0.09 * load + 0.31 * swing),
				-0.56 + 0.09 * load - 0.29 * swing))
			var follow: float = 1.0 - exp(-delta * 28.0 * grab)
			proxy.cradle_across(player.global_basis, hold, 0.07 + 0.13 * load - 0.30 * swing, follow)
			patient.linear_velocity = velocity
			chest.linear_velocity = velocity
			continue
		if _world._allies.pulling.has(peer):
			_hoist(peer, player, segment, patient, proxy, height)
			continue
		var relative := player.global_position - segment.global_position
		if relative.length_squared() > 3.25 * 3.25:
			drop(peer)
			continue
		var forward := velocity.normalized() if velocity.length_squared() > 0.15 else -player.global_basis.z
		var water: Marker3D = _world._water.zone_at(patient.global_position, 0.85)
		var hauling_from_water: bool = water != null and water.has_meta("breath_seconds") and player.global_position.y > water.global_position.y + 0.08
		var horizontal_gap := relative * Vector3(1, 0, 1)
		var step: float = clampf(horizontal_gap.length() - height * 0.62, 0.0, delta * (0.30 if hauling_from_water else 1.20))
		if step > 0.0:
			player.move_and_collide(-horizontal_gap.normalized() * step)
		var anchor := player.global_position - forward * height * 0.32 if hauling_from_water else _drag_anchor(player, forward)
		var error := (anchor - segment.global_position) * Vector3(1, 0, 1)
		var motion := segment.linear_velocity * Vector3(1, 0, 1)
		var pull := (error * 250.0 + (velocity - motion) * 29.0).limit_length(450.0)
		segment.apply_central_force(pull)
		if drags[peer] not in ["hips", "chest", "head"]:
			# The _world.held limb rests in the hand while the patient's weight stays on the
			# ground: at the side of a walking rescuer, low for a crouching one.
			var ground: float = _world._sample_ground_y(segment.global_position)
			if is_finite(ground):
				var crouched: bool = _world._movement[peer].crouching
				var hand_height := minf(player.global_position.y + height * 0.18, ground + 0.25) if crouched else maxf(player.global_position.y + height * 0.36, ground + 0.25)
				var support: float = clampf((hand_height - segment.global_position.y) * 190.0 - segment.linear_velocity.y * 14.0, 0.0, segment.mass * 15.0)
				segment.apply_central_force(Vector3.UP * support)
		# Help the torso overcome ground friction once the chosen limb is taut.
		var chain := (segment.global_position - patient.global_position) * Vector3(1, 0, 1)
		var stretch := (anchor - patient.global_position) * Vector3(1, 0, 1)
		var tension := smoothstep(0.10, 0.45, error.length()) * maxf(smoothstep(0.15, 0.55, chain.length()), smoothstep(0.5, 0.95, stretch.length()))
		if patient != segment:
			var haul := (pull + (velocity - patient.linear_velocity * Vector3(1, 0, 1)) * 40.0).limit_length(480.0)
			patient.apply_central_force(haul * tension)
		if hauling_from_water:
			var hand_load: float = lerpf(0.48, 0.88, smoothstep(0.18, 0.80, error.length()))
			proxy.support_at_height(player.global_position.y + 0.65, hand_load)
			var traction: Vector3 = stretch * smoothstep(0.45, 1.30, stretch.length()) * 210.0
			patient.apply_central_force(traction.limit_length(320.0))

## The hand rises from the rim to the helper's chest and back toward the hip, the body
## hanging from it; past the rim the hips are drawn in beside the helper's feet.
func _hoist(peer: int, player: CharacterBody3D, hand: RigidBody3D, patient: RigidBody3D, proxy: RouteRagdoll, height: float) -> void:
	var elapsed: float = _world._physics_clock - float(_world._allies.pulling[peer])
	var below: Vector3 = patient.get_meta("hoist_rim", -player.global_basis.z)
	var toward: Vector3 = below.normalized() if below.length_squared() > 0.0001 else -player.global_basis.z
	var rim: float = player.global_position.y
	var over: float = smoothstep(rim - 0.25, rim + 0.25, patient.global_position.y)
	# The hips come to rest beside the helper's feet, well back from the edge.
	var rest: Vector3 = player.global_position - toward * 0.2 + Vector3.UP.cross(toward) * 0.65
	var inward: Vector3 = (rest - patient.global_position) * Vector3(1, 0, 1)
	if elapsed > CrewWorld.HOIST_TIME * 3.0 or (over > 0.95 and inward.length() < 0.3):
		drop(peer)
		patient.linear_velocity = patient.linear_velocity.limit_length(0.6)
		return
	var raise: float = smoothstep(0.05, CrewWorld.HOIST_TIME * 0.6, elapsed)
	var reel: float = smoothstep(CrewWorld.HOIST_TIME * 0.45, CrewWorld.HOIST_TIME, elapsed)
	var grip: Vector3 = player.global_position + toward * lerpf(0.82, 0.28, reel) + Vector3.UP * lerpf(0.10, height * 0.68, raise)
	var to_grip: Vector3 = grip - hand.global_position
	hand.apply_central_force((to_grip * 900.0 - hand.linear_velocity * 40.0).limit_length(1400.0))
	# The arm and joints alone would tear: lift the whole body by its hips toward the rim,
	# then haul it in over the edge, so the hanging limbs swing on their own.
	proxy.support_at_height(lerpf(rim - 1.05, rim + 0.18, raise), lerpf(0.55, 1.0, raise))
	var traction: Vector3 = inward * (40.0 + 260.0 * over) - patient.linear_velocity * Vector3(1, 0, 1) * 14.0
	patient.apply_central_force(traction.limit_length(420.0) * (0.35 + 0.65 * over))

func pickable(id: String, player: CharacterBody3D) -> bool:
	if id.is_empty() or id in _world.held.values():
		return false
	var item: RigidBody3D = _world._held_item(id)
	if item == null or item.collision_layer not in [2, RouteVehicle.CARGO_LAYER]:
		return false
	var local_hand: Vector3 = item.to_local(player.global_position + Vector3.UP * 0.7)
	var half: Vector3 = ExpeditionGrip.dimensions(item) * 0.5
	return local_hand.distance_squared_to(local_hand.clamp(-half, half)) < 3.4 * 3.4

func aimed_pickup(player: CharacterBody3D) -> String:
	var aim: Transform3D = _world._interaction_view(Net.my_id())
	var origin: Vector3 = aim.origin
	var direction: Vector3 = -aim.basis.z
	var ray := PhysicsRayQueryParameters3D.create(origin, origin+direction*10.0,63 | CrewWorld.WALKER_LAYER)
	ray.exclude = [player.get_rid()]
	var hit := _world.get_world_3d().direct_space_state.intersect_ray(ray)
	var collider := hit.get("collider") as Node
	if collider == null:
		return aimed_friend(player, origin, direction)
	var ally: Variant = _world._peers.find_key(collider) if collider is CharacterBody3D else null
	if ally != null and _world._allies.can_grab(Net.my_id(), int(ally)):
		return CrewWorld.ALLY_TARGET + str(ally)
	var prop: Variant = _world.resources.active.find_key(collider)
	var id := String(prop) if prop != null else ""
	if id.is_empty():
		var proxy := collider.get_parent() as RouteRagdoll
		var ragdoll_root := (proxy.get_parent() if proxy else collider) as RigidBody3D
		var patient: Variant = _world.rescue.bodies.find_key(ragdoll_root)
		if patient != null and ragdoll_root.collision_layer == 2:
			var limb := proxy.drag_name(collider) if proxy else "hips"
			var body_id: String = RouteRescue.id_for(patient)
			if not limb.is_empty() and body_id not in _world.held.values() and not _world._field_rescue.being_rescued(patient) and _drag_reachable(player, collider):
				_world._aimed_limb = limb
				return body_id
	if pickable(id, player) and has_pickup_reach(id, player):
		var item: RigidBody3D = _world.resources.active[id]
		if ExpeditionGrip.placeable(item):
			_world._aimed_prop_point = item.to_local(hit["position"])
		return id
	return aimed_friend(player, origin, direction)

func aimed_friend(player: CharacterBody3D, origin: Vector3, direction: Vector3) -> String:
	var helper: int = Net.my_id()
	var eye: Vector3 = player.position + Vector3.UP * _world._eye_height(helper)
	var closest: float = 0.65
	var selection: String = ""
	for peer: int in _world._peers:
		var target: CharacterBody3D = _world._peers[peer]
		if _world._allies.can_grab(helper, peer):
			var height: float = _world._eye_height(peer)
			for fraction: float in [0.45, 0.70, 0.95]:
				var point: Vector3 = target.position + Vector3.UP * height * fraction
				var miss: float = minf(aim_error(origin, direction, point), aim_error(eye, direction, point))
				if miss < closest:
					closest = miss
					selection = CrewWorld.ALLY_TARGET + str(peer)
			continue
		if not _world._allies.ledge_candidate(helper, peer) or _world._walker_grounded(peer):
			continue
		var point: Vector3 = target.position + Vector3.UP * float(target.get_meta("eye_height", 1.45))
		var miss: float = minf(aim_error(origin, direction, point), aim_error(eye, direction, point))
		if miss < closest:
			closest = miss
			selection = CrewWorld.ALLY_TARGET + str(peer)
	for peer: int in _world.rescue.bodies:
		var id: String = RouteRescue.id_for(peer)
		if id in _world.held.values() or _world._field_rescue.being_rescued(peer):
			continue
		var body: RigidBody3D = _world.rescue.bodies[peer]
		if body.collision_layer != 2:
			continue
		var proxy: RouteRagdoll = RouteRescue.ragdoll(body)
		for limb: String in proxy._segments:
			var segment: RigidBody3D = proxy.drag_segment(limb)
			var miss: float = minf(aim_error(origin, direction, segment.global_position), aim_error(eye, direction, segment.global_position))
			if miss < closest and _drag_reachable(player, segment):
				closest = miss
				selection = id
				_world._aimed_limb = limb
	return selection

func aim_error(origin: Vector3, direction: Vector3, point: Vector3) -> float:
	var offset: Vector3 = point - origin
	var along: float = offset.dot(direction)
	return (offset - direction * along).length() if along > 0.0 else INF

func has_pickup_reach(id: String, player: CharacterBody3D) -> bool:
	var item: RigidBody3D = _world._held_item(id)
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var reach := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 0.75, item.global_position, 1 | RouteVehicle.BED_LAYER, [player.get_rid()])
	var half: Vector3 = ExpeditionGrip.dimensions(item) * 0.5
	var local_hand: Vector3 = item.to_local(reach.from)
	reach.to = item.to_global(local_hand.clamp(-half, half))
	if space.intersect_ray(reach).is_empty():
		return true
	# An accessible edge can stick out of _world.terrain even when the object's centre is buried.
	for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.DOWN]:
		reach.to = item.to_global(axis * half * 0.88)
		if space.intersect_ray(reach).is_empty():
			return true
	return false

func find_carryable(where: Vector3) -> String:
	return _world.resources.find_near(where, 3.4, _world.held)

func release_friend(peer: int) -> void:
	var id: String = RouteRescue.id_for(peer)
	for carrier in _world.held.keys():
		if _world.held[carrier] == id:
			drop(carrier)
