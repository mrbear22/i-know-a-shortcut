extends RefCounted
## Network sync of a crew world: the host's snapshots, the client's application of them and
## its interpolation, and the client's prediction of its own walker.
##
## State: host `_serial` (snapshot counter); client `object_targets` (latest host transform
## per loose object), `_vehicle_target`, `remote_grounded` (peer -> host footing), and the
## prediction record: `predicting`, `pending_inputs` (input sequence -> predicted position)
## and `_correction` still to fold in.
## Lifetime: one per world. The world keeps the RPC entry points and the shared timeline
## (`SnapshotPlayback`); modules own the state the snapshot carries.
## Authority: the host publishes, clients only apply; route state travels as a named
## dictionary that each module's state fills.

var predicting: bool = false
var pending_inputs: Dictionary = {}
var object_targets: Dictionary = {}
var remote_grounded: Dictionary = {}
var _correction: Vector3 = Vector3.ZERO
var _vehicle_target: Array = []
var _serial: int = 0
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func publish() -> void:
	_serial += 1
	var poses: Dictionary = {}
	for peer in _world._peers:
		var body: CharacterBody3D = _world._peers[peer]
		poses[peer] = [body.transform, _world._movement[peer].snapshot(body), _world._accepted_walks.get(peer, []),
			float(_world._health.drowning.get(peer, 0.0))]
		var item_id: String = _world.held.get(peer, "")
		var item: RigidBody3D = _world._held_item(item_id)
		if item and not _world._carry.drags.has(peer):
			poses[peer].append([item_id, body.global_transform.affine_inverse() * item.global_transform])
	var batches: Array[Dictionary] = []
	var batch: Dictionary = {}
	for id in _world.resources.active:
		var item: RigidBody3D = _world.resources.active[id]
		if (item.freeze or item.sleeping) and id not in _world.held.values() and _serial % 5 != posmod(String(id).hash(), 5):
			continue
		batch[id] = [item.transform, item.collision_layer]
		if batch.size() == 8:
			batches.append(batch)
			batch = {}
	if not batch.is_empty():
		batches.append(batch)
	var states := _world.rescue.snapshot()
	var route_state: Dictionary = {
		"_world.finished": _world.finished, "_world.failed": _world.failed, "clock": _world._physics_clock,
		"health": _world._health.points, "shot_deaths": _world._health.shot_deaths,
		"field_rescues": _world._field_rescue.attempts, "slaps": _world._slaps.swings,
		"pockets": _world._inventory.pockets, "active_slots": _world._inventory.active_slots,
		"drags": _world._carry.drags, "anchors": _world._carry.anchors, "actions": _world._actions.actions,
		"handholds": _world._allies.handholds, "pulling": _world._allies.pulling,
		"equipment": _world.resources.equipment_remaining,
	}
	var vehicle: Array = []
	if _world.jeep:
		vehicle = [_world.jeep.progress, _world.jeep.lateral, _world.jeep.speed, _world.jeep.position.y, _world._vehicle.driver, _world.jeep.glass_broken, _world._vehicle.seat_slots, _world._vehicle.seat_steps.keys(), _world._vehicle.open_doors(), _world.jeep.rotation.y, _world.jeep.gear, _world.jeep.missing_parts, _world.jeep.position, _world.jeep.road_lean()]
	for peer in Net.players:
		if peer != 1:
			_world._snapshot.rpc_id(peer, _world.seed_value, route_state, vehicle, poses, _world.walkers, _world.held, states)
			for objects in batches:
				_world._object_snapshot.rpc_id(peer, _world.seed_value, _serial, objects, _world._physics_clock)

## Client: applies the host's snapshot of the shared route state, vehicle, _world.walkers, hands
## and downed bodies.
func apply_snapshot(route_state: Dictionary, vehicle: Array, poses: Dictionary, seats: Dictionary, carried: Dictionary, downed: Dictionary) -> void:
	_world.finished = route_state["_world.finished"]
	_world.failed = route_state["_world.failed"]
	_world._health.points = route_state["health"]
	_world._field_rescue.attempts = route_state["field_rescues"]
	_world._inventory.pockets = route_state["pockets"]
	_world._inventory.active_slots = route_state["active_slots"]
	_world._slaps.swings = route_state["slaps"]
	_world._carry.drags = route_state["drags"]
	_world._actions.actions = route_state["actions"]
	_world._allies.handholds = route_state["handholds"]
	_world._allies.pulling = route_state["pulling"]
	_world.resources.apply_equipment_usage(route_state["equipment"])
	_world._carry.anchors = route_state["anchors"]
	_world._health.shot_deaths = route_state["shot_deaths"]
	var host_time: float = float(route_state["clock"])
	_world._playback.observe_snapshot(host_time, _world._local_clock())
	if _world.jeep and not vehicle.is_empty():
		_vehicle_target = vehicle
		_world._vehicle.driver = vehicle[4]
		_world.jeep.set_glass_broken(vehicle[5])
		_world._vehicle.seat_slots = vehicle[6]
		_world._vehicle.seat_steps.clear()
		for peer in vehicle[7]:
			_world._vehicle.seat_steps[peer] = []
		_world._vehicle.remote_doors = vehicle[8]
		_world.jeep.gear = vehicle[10]
		var detached: Array = vehicle[11]
		for part in _world.jeep.missing_parts.duplicate():
			if part not in detached:
				_world._vehicle.remove_part(part)
		for part in detached:
			_world._vehicle.spawn_part(part, false)
		_world._playback.push("_world.jeep", host_time, [vehicle[12], float(vehicle[9]), vehicle[13], float(vehicle[0])])
	_world.walkers = seats
	_world.held = carried
	for peer: int in _world.rescue.bodies:
		if downed.has(peer) or not _world._peers.has(peer) or _world._actions.actions.get(peer, [""])[0] != "get_up":
			continue
		var body: CharacterBody3D = _world._peers[peer]
		if body.has_meta("visual"):
			var model: PlayerModel = body.get_meta("visual")
			model.capture_get_up_pose(RouteRescue.ragdoll(_world.rescue.bodies[peer])._model)
	_world.rescue.receive(downed, Net.players)
	for peer: int in downed:
		if downed[peer] != null:
			_world._playback.push("body/%d" % peer, host_time, downed[peer][0])
	_world._inventory.sync_visibility()
	var me := Net.my_id()
	for peer in poses:
		if not _world._peers.has(peer):
			continue
		var record: Array = poses[peer]
		var motion: Array = record[1]
		_world._health.drowning[peer] = float(record[3])
		# Stamina is shown at once; velocity, footing, running and crouching are applied
		# with the pose at render time, so the animation matches where the body is drawn.
		_world._movement[peer].stamina = motion[0]
		if peer == me and predicting:
			remote_grounded[peer] = motion[3]
			var accepted: Array = record[2]
			if not accepted.is_empty():
				_reconcile(accepted[1], int(accepted[0]))
			_world._movement[peer].receive_prop_lift(motion, _world._peers[peer])
		_world._playback.push(peer, host_time, [record[0], motion, record[4] if record.size() > 4 else []])

## Client: records the host's transforms for a batch of loose objects.
func apply_objects(serial: int, objects: Dictionary, at: float) -> void:
	for id in objects:
		if _world.resources.active.has(id) and (not object_targets.has(id) or serial > int(object_targets[id][0])):
			object_targets[id] = [serial, objects[id]]
			_world._playback.push("item/" + String(id), at, objects[id][0])

func interpolate(delta: float) -> void:
	_world._playback.advance(delta, _world._local_clock())
	var at: float = _world.render_time()
	var vehicle := _world._playback.sample("_world.jeep", at)
	if _world.jeep and not vehicle.is_empty():
		var a: Array = vehicle[0]
		var b: Array = vehicle[1]
		var w: float = minf(vehicle[2], 1.0)
		_world.jeep.set_road_pose((a[0] as Vector3).lerp(b[0], w), lerp_angle(a[1], b[1], w), (a[2] as Vector2).lerp(b[2], w))
		_world.jeep.progress = lerpf(a[3], b[3], w)
		if not _vehicle_target.is_empty():
			_world.jeep.speed = _vehicle_target[2]
	var me := Net.my_id()
	_update_prediction(delta)
	var carried_items: Dictionary = {}
	for peer in _world._peers:
		var body: CharacterBody3D = _world._peers[peer]
		var predicted: bool = peer == me and predicting
		var sample := [] if predicted else _world._playback.sample(peer, at)
		if not sample.is_empty():
			var earlier: Array = sample[0]
			var later: Array = sample[1]
			var weight: float = sample[2]
			var motion: Array = (later[1] if weight >= 0.5 else earlier[1]).duplicate()
			motion[2] = (earlier[1][2] as Vector3).lerp(later[1][2], minf(weight, 1.0))
			_world._movement[peer].receive(motion, body)
			remote_grounded[peer] = motion[3]
		if _world._vehicle.seat_slots.has(peer) and not _world._vehicle.boarding(peer):
			body.global_transform = _world.jeep.seat_pose(_world._vehicle.seat_slots[peer])
			continue
		if sample.is_empty():
			continue
		var pose := CrewWorld.SnapshotPlayback.blend_pose(sample[0][0], sample[1][0], sample[2])
		var snap: bool = body.position.distance_to(pose.origin) > 3.8
		if not snap:
			# Soak up the last few centimetres so a late packet does not show as a step.
			pose = body.transform.interpolate_with(pose, 1.0 - exp(-delta * 40.0))
		if _world.walkers.get(peer,false) and remote_grounded.get(peer,false):
			var surface: float = _world._sample_ground_y(pose.origin)
			if not is_nan(surface) and pose.origin.y < surface:
				pose.origin.y = surface+0.035
		body.transform = pose
		if snap:
			body.reset_physics_interpolation()
		if peer != me:
			var id: String = _world.held.get(peer, "")
			var item: RigidBody3D = _world._held_item(id)
			if item and not _world._carry.drags.has(peer):
				var before: Array = sample[0][2]
				var after: Array = sample[1][2]
				if not after.is_empty() and after[0] == id:
					var relative: Transform3D = after[1]
					if not before.is_empty() and before[0] == id:
						relative = (before[1] as Transform3D).interpolate_with(relative, minf(sample[2], 1.0))
					item.global_transform = body.global_transform * relative
					item.collision_layer = 0
					carried_items[id] = true
	for id in object_targets.keys():
		var item: RigidBody3D = _world.resources.active.get(id)
		if not item:
			object_targets.erase(id)
			_world._playback.forget("item/" + String(id))
			continue
		var record: Array = object_targets[id][1]
		if carried_items.has(id) or _world.resources.equipment_spent(id):
			continue
		if id == _world.held.get(me, "") and ExpeditionGrip.placeable(item) and _world.walkers.get(me, false) and _world._carry.anchors.has(id):
			var facing: Transform3D = Transform3D(Basis(Vector3.UP, _world._yaw), _world._peers[me].global_position)
			var anchor: Transform3D = _world._carry.anchors[id]
			var placement: Transform3D = ExpeditionGrip.placement_pose(facing, item, _world._turn.angles, _world._turn.reach, _world._eye_height(me), _world._pitch, anchor)
			item.global_transform = ExpeditionGrip.constrain_placement(item, _world._actions.action_transform(me, placement, _world._peers[me]), ExpeditionGrip.held_point(item, _world._turn.reach, anchor), _world._peers[me], CrewWorld.HELD_CLEARANCE_MASK, delta)
			item.collision_layer = 0
			continue
		if id == _world.held.get(me, "") and not ExpeditionGrip.placeable(item) and _world.walkers.get(me, false) and _world._actions.actions.get(me, []).is_empty():
			var player: CharacterBody3D = _world._peers[me]
			if RouteWeapons.handled(item):
				item.global_transform = RouteWeapons.held_pose(player.global_transform, item, _world._eye_height(me), Vector2(_world._yaw, _world._pitch), _world._swing, _world._raise)
			elif RouteWeapons.can_rotate(item, id):
				var facing: Transform3D = Transform3D(Basis(Vector3.UP, _world._yaw), player.global_position)
				item.global_transform = ExpeditionGrip.constrain_carry(item, ExpeditionGrip.carry_pose(facing, item, _world._turn.angles, _world._turn.reach, _world._eye_height(me)), player, CrewWorld.HELD_CLEARANCE_MASK)
			else:
				item.global_transform = ExpeditionGrip.carry_pose(player.global_transform, item)
			item.collision_layer = 0
			continue
		var sample := _world._playback.sample("item/" + String(id), at)
		var target: Transform3D = record[0] if sample.is_empty() else CrewWorld.SnapshotPlayback.blend_pose(sample[0], sample[1], minf(sample[2], 1.0))
		if item.position.distance_to(target.origin) > 4.0:
			item.transform = target
			item.reset_physics_interpolation()
		else:
			item.transform = item.transform.interpolate_with(target, 1.0 - exp(-delta * 40.0))
		item.collision_layer = 0 if id in _world.held.values() else record[1]
	for peer: int in _world.rescue.bodies:
		var body: RigidBody3D = _world.rescue.bodies[peer]
		var sample := _world._playback.sample("body/%d" % peer, at)
		if not sample.is_empty():
			var pose := CrewWorld.SnapshotPlayback.blend_pose(sample[0], sample[1], minf(sample[2], 1.0))
			if body.position.distance_to(pose.origin) > 3.0:
				body.transform = pose
				body.reset_physics_interpolation()
			else:
				body.transform = body.transform.interpolate_with(pose, 1.0 - exp(-delta * 40.0))

func can_predict(me: int) -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless" \
		and _world._peers.has(me) and _world.walkers.get(me, false) and not _world._vehicle.boarding(me) and not _world._vehicle.seat_slots.has(me) \
		and not _world._carry.drags.has(me) and not _world._field_rescue.helping(me) and not _world._slaps.swings.has(me) \
		and me not in _world._allies.handholds.values() \
		and not _world.rescue.down(me) and _world._actions.actions.get(me, [""])[0] not in ["body_windup", "body_throw", "get_up"]

func _update_prediction(delta: float) -> void:
	var me := Net.my_id()
	var allowed: bool = can_predict(me)
	if allowed != predicting:
		predicting = allowed
		pending_inputs.clear()
		_world._playback.clear_inputs()
		_correction = Vector3.ZERO
	if not predicting:
		return
	var body: CharacterBody3D = _world._peers[me]
	var motion: Vector2 = _world._local_controls()
	var direction := Basis(Vector3.UP, _world._yaw) * Vector3(motion.x, 0.0, -motion.y)
	if ExpeditionGrip.placeable(_world._held_item(_world.held.get(me, ""))):
		body.rotation.y = _world._yaw
	elif not _world._slaps.swings.has(me):
		body.rotation.y = _world._walk_facing(body.rotation.y, direction, _world._yaw, delta, _world._aim_mode != RouteWeapons.Mode.NONE)
	_world._step_grounded_walk(me, body, direction, Input.is_physical_key_pressed(KEY_SHIFT), _world._local_crouch(), delta)
	body.move_and_slide()
	var share: Vector3 = _correction * (1.0 - exp(-delta * 6.0))
	_correction -= share
	var before: Vector3 = body.global_position
	if not share.is_zero_approx():
		body.move_and_collide(share)
	var applied: Vector3 = body.global_position - before
	for sequence in pending_inputs:
		pending_inputs[sequence] += applied

## Compares the host's position after input `sequence` with where this client had the
## explorer at that input, and folds the difference in over the next frames.
func _reconcile(host_position: Vector3, sequence: int) -> void:
	if not pending_inputs.has(sequence):
		return
	_world._playback.acknowledge_input(sequence, _world._local_clock())
	var error: Vector3 = host_position - pending_inputs[sequence]
	for old in pending_inputs.keys():
		if old <= sequence:
			pending_inputs.erase(old)
			_world._playback.forget_input(old)
	if error.length() > 2.5:
		var body: CharacterBody3D = _world._peers[Net.my_id()]
		body.position += error
		body.reset_physics_interpolation()
		_correction = Vector3.ZERO
		for pending in pending_inputs:
			pending_inputs[pending] += error
		return
	_correction = error
