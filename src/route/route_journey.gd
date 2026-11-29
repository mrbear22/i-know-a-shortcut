class_name RouteJourney extends Node3D

const INPUT_TIMEOUT := 0.7

var plan: RoutePlan
var terrain: RouteTerrain
var jeep: RouteVehicle
var resources: RouteResources
var rescue: RouteRescue
var _last_checkpoint := 0
var seed_value: int
var driver := 0
var finished := false
var walkers := {}
var _movement := {}
var _remote_grounded := {}
var _seat_slots := {}
var _seat_steps := {}
var _crash_door := -1
var _crash_door_until := 0.0
var _remote_doors: Array = []
var held := {}
var _inputs := {}
var _peers := {}
var _send_in := 0.0
var _snapshot_in := 0.0
var _physics_clock := 0.0
var _progress_label: Label
var _hint_label: Label
var _leave_button: Button
var _camera: ExpeditionView
var _stamina_bar: ProgressBar
var _voice_label: Label
var _yaw := 0.0
var _pitch := -0.20
var _camera_is_seated := false

func setup(run_seed: int) -> void:
	seed_value = run_seed
	plan = RoutePlan.new(run_seed)
	_environment()
	terrain = RouteTerrain.new(plan, float(ProjectSettings.get_setting("route/density/vegetation", 1.0)))
	add_child(terrain)
	terrain.stream(5.0)
	jeep = RouteVehicle.new()
	add_child(jeep)
	jeep.place(plan, 5.0, 0.0, false)
	resources = RouteResources.new(plan, Net.is_server(),
		int(ProjectSettings.get_setting("route/density/branch_props", 8)),
		int(ProjectSettings.get_setting("route/density/verge_props", 5)))
	add_child(resources)
	rescue = RouteRescue.new()
	add_child(rescue)
	resources.stream(5.0, held)
	_camera = ExpeditionView.new()
	_camera.current = true
	_camera.far = 270.0
	add_child(_camera)
	_build_hud()
	Net.players_changed.connect(_update_roster)
	_update_roster()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _environment() -> void:
	var world_environment := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("377ab4")
	sky_material.sky_horizon_color = Color("c7d8c2")
	sky_material.ground_bottom_color = Color("657e65")
	sky_material.ground_horizon_color = Color("c4d6be")
	sky.sky_material = sky_material
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("adc7d7")
	env.ambient_light_energy = 0.52
	env.fog_enabled = true
	env.fog_light_color = Color("819b87")
	env.fog_density = 0.0042
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.11
	env.ssao_enabled = true
	env.ssao_radius = 1.35
	env.ssao_intensity = 1.18
	world_environment.environment = env
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-37.0, -42.0, 0.0)
	sun.light_color = Color("fff0ce")
	sun.light_energy = 1.49
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 79.0
	sun.shadow_blur = 1.24
	add_child(sun)
	if DisplayServer.get_name() != "headless":
		add_child(preload("res://src/route/route_canopy_motes.gd").new())

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(25, 23)
	layer.add_child(box)
	_progress_label = UIK.label("", 23, Color.WHITE, true)
	_hint_label = UIK.label("", 18, Color.WHITE)
	for label in [_progress_label, _hint_label]:
		label.add_theme_color_override("font_shadow_color", Color.BLACK)
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 2)
		box.add_child(label)
	_stamina_bar = ProgressBar.new()
	_stamina_bar.max_value = 1.0
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(155.0, 7.0)
	_stamina_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_stamina_bar)
	_leave_button = UIK.button("Завершити маршрут", func(): get_parent().end_journey())
	_leave_button.position = Vector2(25, 126)
	_leave_button.hide()
	layer.add_child(_leave_button)
	_voice_label = UIK.label("", 18, Color.WHITE)
	_voice_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_voice_label.add_theme_constant_override("shadow_offset_x", 2)
	_voice_label.add_theme_constant_override("shadow_offset_y", 2)
	_voice_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_voice_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_voice_label.offset_left = 25
	_voice_label.offset_bottom = -23
	layer.add_child(_voice_label)
	Voice.speaking_changed.connect(_on_voice_speaking)
	Voice.settings_changed.connect(_update_voice_hud)
	_update_voice_hud()

func _toggle_pointer() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	_leave_button.visible = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE

func _update_roster() -> void:
	for peer in Net.players:
		if _peers.has(peer):
			continue
		var body := CharacterBody3D.new()
		body.floor_max_angle = deg_to_rad(53.0)
		body.collision_layer = 0
		body.collision_mask = 31
		body.floor_snap_length = 0.23
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.31
		var look: Dictionary = Net.players[peer]["look"]
		capsule.height = float(CosmeticDB.get_def("body", look.get("body", "")).get("capsule_height", 1.65))
		body.set_meta("eye_height", capsule.height - 0.20)
		shape.shape = capsule
		shape.position.y = capsule.height * 0.5
		body.add_child(shape)
		if DisplayServer.get_name() != "headless":
			var model := PlayerModel.new(Net.players[peer]["look"])
			body.add_child(model)
			body.set_meta("visual", model)
		add_child(body)
		Voice.anchor(peer, body)
		var start := RouteRescue.checkpoint_s(_last_checkpoint) + 0.74 * float(_peers.size())
		body.position = plan.point(start, 3.3 * RouteRescue.camp_side(plan, _last_checkpoint)) + Vector3.UP * 0.18
		_peers[peer] = body
		walkers[peer] = true
		_movement[peer] = ExpeditionMovement.new()
	for peer in _peers.keys():
		if not Net.players.has(peer):
			_drop(peer)
			_release_friend(peer)
			rescue.clear_peer(peer)
			_peers[peer].queue_free()
			_peers.erase(peer)
			walkers.erase(peer)
			_inputs.erase(peer)
			_movement.erase(peer)
			_seat_slots.erase(peer)
			if peer == driver:
				driver = 0

func _on_voice_speaking(_peer: int, _speaking: bool) -> void:
	_update_voice_hud()

func _update_voice_hud() -> void:
	var lines := PackedStringArray()
	for peer in Net.players:
		if Voice.is_speaking(peer):
			lines.append("🎙 " + Net.pname(peer))
	if Voice.settings["mic_muted"]:
		lines.append("Мікрофон вимкнено")
	elif Voice.settings["mode"] == "ptt" and not Voice.transmitting:
		lines.append("V — говорити")
	_voice_label.text = "
".join(lines)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.0024, -1.05, 0.47)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				_toggle_pointer()
			KEY_SPACE:
				_send_action("jump")
			KEY_E:
				_send_action("seat")
			KEY_F:
				_send_action("carry")
			KEY_G:
				_send_action("place")
			KEY_Q:
				_send_action("throw")
			KEY_R:
				_send_action("recover")
			KEY_H:
				_send_action("revive")
			KEY_T:
				_send_action("recover_materials")

func _send_action(action: String) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if Net.is_server():
		command(Net.my_id(), action)
	else:
		_receive_action.rpc_id(1, seed_value, action)

@rpc("any_peer", "reliable")
func _receive_action(token: int, action: String) -> void:
	if Net.is_server() and token == seed_value:
		command(multiplayer.get_remote_sender_id(), action)

func command(peer: int, action: String) -> void:
	if not _peers.has(peer):
		return
	var body: CharacterBody3D = _peers[peer]
	var on_foot := bool(walkers.get(peer, false))
	if rescue.down(peer):
		if action == "revive" and _down_count() == _peers.size():
			_recover_team()
		return
	match action:
		"jump":
			if on_foot:
				_movement[peer].queued_jump = 0.10
		"revive":
			var station := RouteRescue.nearest_station(plan, body.position)
			if on_foot and station >= 0:
				_revive(station, false)
				_movement[peer].stamina = 1.0
				_movement[peer].exhausted = false
		"seat":
			_change_seat(peer, body)
		"carry":
			if not on_foot:
				return
			if held.has(peer):
				_drop(peer)
				return
			var id := _find_carryable(body.position + Vector3.UP * 0.7)
			if not id.is_empty():
				var item := _held_item(id)
				item.freeze = true
				item.collision_layer = 0
				held[peer] = id
		"place":
			if not on_foot or not held.has(peer):
				return
			var id: String = held[peer]
			if jeep.loading_spot(body.position) and absf(body.position.y - jeep.position.y) < 2.0:
				var cargo := _held_item(id)
				if cargo:
					_drop(peer)
					var before := cargo.global_transform
					jeep.load_cargo(cargo)
					var proxy := RouteRescue.ragdoll(cargo)
					if proxy:
						cargo.global_basis = cargo.global_basis * Basis(Vector3.RIGHT, PI * 0.5)
						proxy.move_with_root(before, cargo.global_transform)
						proxy.launch(cargo.linear_velocity)
			elif resources.mount(id, plan.index_at(-body.position.z), body.position):
				held.erase(peer)
		"throw":
			var forward := -body.transform.basis.z
			_drop(peer, forward * 5.0 + Vector3.UP * 1.7)
		"recover":
			_drop(peer)
			if on_foot:
				body.position = plan.point(jeep.progress - 4.0, 2.6) + Vector3.UP * 0.2
				body.velocity = Vector3.ZERO

		"recover_materials":
			var index := plan.index_at(jeep.progress)
			var section := plan.segments[index]
			if not on_foot or absf(body.position.z + float(section["obstacle_at"])) > 18.0:
				return
			for suffix in ["repair_a", "repair_b"]:
				var id := "%d/%s" % [index, suffix]
				if id not in held.values():
					resources.restore_material(id)

func _change_seat(peer: int, body: CharacterBody3D) -> void:
	if _seat_steps.has(peer):
		return
	if _seat_slots.has(peer):
		if absf(jeep.speed) > 0.8:
			return
		var slot: int = _seat_slots[peer]
		if driver == peer:
			driver = 0
			jeep.speed = 0.0
		_seat_slots.erase(peer)
		var side := -1.0 if slot == 0 or slot == 4 else 1.0
		var way := _doorway(slot, side)
		var outside := _walking_point(way)
		_seat_steps[peer] = [body.position, way, outside, 0.0, false, _door_id(slot, side)]
		return
	if not walkers.get(peer, false) or held.has(peer) or body.position.distance_to(jeep.position) > 5.2 or absf(jeep.speed) > 0.8:
		return
	var slot := _available_seat()
	if slot < 0:
		return
	var side := -1.0 if jeep.to_local(body.position).x < 0.0 else 1.0
	var way := _doorway(slot, side)
	_seat_slots[peer] = slot
	walkers[peer] = false
	_seat_steps[peer] = [body.position, way, jeep.seat_pose(slot).origin, 0.0, true, _door_id(slot, side)]
	body.velocity = Vector3.ZERO
	if slot == 0:
		driver = peer
	if peer == Net.my_id():
		_yaw = 0.0

func _available_seat() -> int:
	for slot in RouteVehicle.CABIN_CAPACITY:
		if slot not in _seat_slots.values():
			return slot
	return -1

func _door_id(slot: int, side: float) -> int:
	return (2 if slot >= 3 else 0) + (1 if side > 0.0 else 0)

func _open_doors() -> Array:
	var result := []
	for transition in _seat_steps.values():
		result.append(transition[5])
	if _physics_clock < _crash_door_until:
		result.append(_crash_door)
		result.append(_crash_door + 2)
	return result

func _doorway(slot: int, side: float) -> Vector3:
	var at: Vector3 = RouteVehicle.SEATS[slot]
	return jeep.to_global(Vector3(side * 1.74, 0.74, at.z))

func _walking_point(way: Vector3) -> Vector3:
	var s := -way.z
	return Vector3(way.x, plan.height(s, way.x - plan.center_x(s)) + 0.15, way.z)

func _update_seated(peer: int, delta: float) -> void:
	var body: CharacterBody3D = _peers[peer]
	if _seat_steps.has(peer):
		var travel: Array = _seat_steps[peer]
		travel[3] = minf(float(travel[3]) + delta * 2.85, 1.0)
		var f: float = travel[3]
		var source: Vector3 = travel[0]
		var door: Vector3 = travel[1]
		var target: Vector3 = travel[2]
		body.position = source.lerp(door, smoothstep(0, 0.5, f)) if f < 0.5 else door.lerp(target, smoothstep(0.5, 1, f))
		body.rotation = Vector3(0.0, lerp_angle(body.rotation.y, jeep.rotation.y, delta * 10.0), 0.0)
		if f >= 1.0:
			walkers[peer] = not travel[4]
			_seat_steps.erase(peer)
		return
	if _seat_slots.has(peer):
		body.global_transform = jeep.seat_pose(_seat_slots[peer])

func _crash() -> void:
	var severe := jeep.impact.length()
	var direction := jeep.impact.normalized()
	var frontal := direction.dot(-jeep.global_basis.z)
	var sideways := absf(direction.dot(jeep.global_basis.x)) > 0.59
	if severe < (2.72 if sideways else 3.45):
		return
	var through_glass := frontal > 0.61 and not sideways
	if through_glass:
		jeep.set_glass_broken(true)
	elif sideways:
		_crash_door = 1 if direction.dot(jeep.global_basis.x) > 0.0 else 0
		_crash_door_until = _physics_clock + 1.35
	for peer in _seat_slots.keys():
		var slot: int = _seat_slots[peer]
		if through_glass and slot >= 3 and severe < 4.35:
			continue
		var launch := jeep.impact * 1.43 + Vector3.UP * (1.8 + severe * 0.31)
		var downed := _knock_out(peer, launch)
		downed.angular_velocity = launch.cross(Vector3.UP) * 0.65

func _drop(peer: int, impulse := Vector3.ZERO) -> void:
	if not held.has(peer):
		return
	var item: RigidBody3D = _held_item(held[peer])
	held.erase(peer)
	if item:
		item.freeze = false
		item.collision_layer = 2
		item.sleeping = false
		item.linear_velocity = impulse

func _held_item(id: String) -> RigidBody3D:
	return rescue.body_for(id) if id.begins_with(RouteRescue.PREFIX) else resources.active.get(id)

func _find_carryable(where: Vector3) -> String:
	var within := 3.4
	var best := resources.find_near(where, within, held)
	if not best.is_empty():
		within = resources.active[best].position.distance_to(where)
	for peer in rescue.bodies:
		var id := RouteRescue.id_for(peer)
		var distance: float = rescue.bodies[peer].position.distance_to(where)
		if id not in held.values() and distance < within:
			best = id
			within = distance
	return best

func _knock_out(peer: int, force := Vector3.ZERO) -> RigidBody3D:
	var body: CharacterBody3D = _peers[peer]
	_drop(peer)
	if driver == peer:
		driver = 0
		jeep.speed = 0.0
	walkers[peer] = false
	_seat_slots.erase(peer)
	_seat_steps.erase(peer)
	_inputs.erase(peer)
	var live := body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
	var downed := rescue.make_body(peer, Transform3D(body.basis.orthonormalized(), body.position + Vector3.UP * 0.42), true, Net.players[peer]["look"], live)
	downed.linear_velocity = force
	RouteRescue.ragdoll(downed).launch(force)
	return downed

func _release_friend(peer: int) -> void:
	var id := RouteRescue.id_for(peer)
	for carrier in held.keys():
		if held[carrier] == id:
			held.erase(carrier)

func _down_count() -> int:
	return rescue.bodies.size() + rescue.lost.size()

func _revive(station: int, everyone: bool) -> void:
	var center := RouteRescue.station_position(plan, station)
	for peer in _peers:
		if not rescue.down(peer):
			continue
		var body: RigidBody3D = rescue.bodies.get(peer)
		if not everyone and body and body.position.distance_to(center) > RouteRescue.CHECKPOINT_RADIUS + 1.0:
			continue
		_release_friend(peer)
		rescue.clear_peer(peer)
		var player: CharacterBody3D = _peers[peer]
		var s := RouteRescue.checkpoint_s(station) + float(walkers.values().count(true) % 4) * 0.65
		player.position = plan.point(s, 3.3 * RouteRescue.camp_side(plan, station)) + Vector3.UP * 0.2
		player.velocity = Vector3.ZERO
		_movement[peer] = ExpeditionMovement.new()
		walkers[peer] = true
	_last_checkpoint = station

func _recover_team() -> void:
	var s := RouteRescue.checkpoint_s(_last_checkpoint)
	var cargo := {}
	for item in resources.active.values():
		if item.collision_layer == RouteVehicle.CARGO_LAYER:
			cargo[item] = jeep.global_transform.affine_inverse() * item.global_transform
	jeep.place(plan, s, 0.0, false)
	jeep.speed = 0.0
	for item in cargo:
		item.global_transform = jeep.global_transform * cargo[item]
		item.linear_velocity = Vector3.ZERO
		item.angular_velocity = Vector3.ZERO
	_revive(_last_checkpoint, true)
	finished = false

func _local_controls() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return Vector2.ZERO
	return Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))).limit_length()

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _receive_input(token: int, motion: Vector2, yaw: float, sprint := false) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.is_server() and token == seed_value and _peers.has(peer) and motion.is_finite() and is_finite(yaw):
		_inputs[peer] = [motion.limit_length(), wrapf(yaw, -PI, PI), _physics_clock, sprint]

func _physics_process(delta: float) -> void:
	if not plan or not Net.online():
		return
	_physics_clock += delta
	var me := Net.my_id()
	if Net.is_server():
		_inputs[me] = [_local_controls(), _yaw, _physics_clock, Input.is_physical_key_pressed(KEY_SHIFT)]
		for peer in _peers:
			var sample: Array = _inputs.get(peer, [Vector2.ZERO, 0.0, 0.0, false])
			var motion: Vector2 = sample[0] if _physics_clock - float(sample[2]) <= INPUT_TIMEOUT else Vector2.ZERO
			if _seat_steps.has(peer):
				_update_seated(peer, delta)
			elif walkers.get(peer, false):
				_walk(peer, motion, float(sample[1]), delta, bool(sample[3]))
			elif peer == driver:
				_drive(motion, delta)
		jeep.settle_cabin(delta)
		jeep.animate_doors(_open_doors(), delta)
		for peer in _seat_slots:
			if not _seat_steps.has(peer):
				_update_seated(peer, delta)
		terrain.stream(jeep.progress)
		resources.stream(jeep.progress, held)
		resources.recover(jeep.progress, held)
		for item in resources.active.values():
			jeep.update_cargo(item)
		for friend: RigidBody3D in rescue.bodies.values():
			jeep.update_cargo(friend)
			if not friend.freeze and friend.collision_layer == 2:
				var current := plan.current_at(friend.position)
				if current > 0.0:
					var push := Vector3.LEFT * current - friend.linear_velocity * Vector3(0.38, 0.0, 0.76)
					friend.apply_central_force(push * friend.mass * 1.14)
		rescue.update_losses(plan, jeep.progress, held)
		_snapshot_in -= delta
		if _snapshot_in <= 0.0 and Net.players.size() > 1:
			_snapshot_in = 0.1
			_publish()
	else:
		jeep.animate_doors(_remote_doors, delta)
		_send_in -= delta
		if _send_in <= 0.0:
			_send_in = 0.05
			_receive_input.rpc_id(1, seed_value, _local_controls(), _yaw, Input.is_physical_key_pressed(KEY_SHIFT))
	_update_view(delta)

func _walk(peer: int, motion: Vector2, yaw: float, delta: float, sprint := false) -> void:
	var body: CharacterBody3D = _peers[peer]
	var direction := Basis(Vector3.UP, yaw) * Vector3(motion.x, 0.0, -motion.y)
	if direction.length_squared() > 0.04:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-direction.x, -direction.z), 1.0 - exp(-delta * 18.0))
	var s := -body.position.z
	var movement: ExpeditionMovement = _movement[peer]
	movement.step(body, direction, sprint, plan.current_at(body.position), delta)
	var fall_speed := body.velocity.y
	body.move_and_slide()
	s = -body.position.z
	if body.position.y < plan.height(s, body.position.x - plan.center_x(s)) - 7.0 or absf(body.position.x - plan.center_x(s)) > RoutePlan.WIDTH - 1.0:
		_knock_out(peer)
		rescue.remove_body(peer)
		rescue.lost[peer] = true
		return
	if fall_speed < -9.0 and body.is_on_floor():
		_knock_out(peer, Vector3(body.velocity.x, 0.0, body.velocity.z))
		return
	if absf(s - jeep.progress) > 105.0:
		_knock_out(peer)
		return
	for index in body.get_slide_collision_count():
		var item := body.get_slide_collision(index).get_collider() as RigidBody3D
		if item and item.linear_velocity.length_squared() > 16.0:
			_knock_out(peer, item.linear_velocity * 0.4)
			return
	if held.has(peer):
		var item: RigidBody3D = _held_item(held[peer])
		if item:
			var target := ExpeditionGrip.carry_pose(body.global_transform, item)
			var before := item.global_transform
			item.global_transform = before.interpolate_with(target, 1.0 - exp(-delta * 24.0))
			var proxy := RouteRescue.ragdoll(item)
			if proxy:
				proxy.move_with_root(before, item.global_transform)

func _drive(motion: Vector2, delta: float) -> void:
	if finished:
		return
	var index := plan.index_at(jeep.progress)
	var section := plan.segments[index]
	var at := float(section["obstacle_at"])
	var challenge: String = section["challenge"]
	var limit := RouteVehicle.TOP_SPEED
	if absf(jeep.progress - at) < 15.0:
		match challenge:
			"ford": limit = 1.65
			"grade", "narrows": limit = 2.75
			"traction": limit = 2.0
			"bridge": limit = 1.7
	var target_speed := motion.y * limit if motion.y >= 0.0 else motion.y * 2.0
	jeep.speed = move_toward(jeep.speed, target_speed, delta * 3.2)
	var next := clampf(jeep.progress + jeep.speed * delta, 4.0, RoutePlan.LENGTH - 3.0)
	var x := clampf(jeep.lateral + motion.x * delta, -0.7, 0.7)
	if challenge in ["bridge", "traction"] and next >= at - 4.5 and jeep.progress <= at + 4.5:
		if not resources.repaired(index):
			next = minf(next, at - 4.5)
			jeep.speed = 0.0
	if challenge == "bridge" and absf(next - at) < 6.2:
		x = move_toward(x, 0.0, delta * 1.9)
	var deck := challenge == "bridge" and resources.repaired(index) and absf(next - at) <= 2.72
	if not jeep.advance(plan, next, x, deck):
		_crash()
	if jeep.progress >= RoutePlan.LENGTH - 3.01:
		finished = true
		jeep.speed = 0.0

func _publish() -> void:
	var poses := {}
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		poses[peer] = [body.transform, _movement[peer].snapshot(body)]
	var batches: Array[Dictionary] = []
	var batch := {}
	for id in resources.active:
		var item: RigidBody3D = resources.active[id]
		batch[id] = [item.transform, item.collision_layer]
		if batch.size() == 8:
			batches.append(batch)
			batch = {}
	if not batch.is_empty():
		batches.append(batch)
	var states := rescue.snapshot()
	for peer in Net.players:
		if peer != 1:
			_snapshot.rpc_id(peer, seed_value, [jeep.progress, jeep.lateral, jeep.speed, jeep.position.y, driver, finished, jeep.glass_broken, _last_checkpoint, _seat_slots, _seat_steps.keys(), _open_doors()], poses, walkers, resources.sockets, held, states)
			for objects in batches:
				_object_snapshot.rpc_id(peer, seed_value, objects)
			for downed in rescue.bodies:
				_ragdoll_snapshot.rpc_id(peer, seed_value, downed, RouteRescue.ragdoll(rescue.bodies[downed]).poses())

@rpc("authority", "call_remote", "unreliable_ordered", 4)
func _ragdoll_snapshot(token: int, peer: int, poses: Array) -> void:
	if token == seed_value and rescue.bodies.has(peer):
		RouteRescue.ragdoll(rescue.bodies[peer]).receive(poses)

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _snapshot(token: int, vehicle: Array, poses: Dictionary, seats: Dictionary, repairs: Dictionary, carried: Dictionary, downed: Dictionary) -> void:
	if token != seed_value:
		return
	jeep.place(plan, vehicle[0], vehicle[1], false)
	jeep.position.y = vehicle[3]
	jeep.speed = vehicle[2]
	driver = vehicle[4]
	finished = vehicle[5]
	jeep.set_glass_broken(vehicle[6])
	_last_checkpoint = vehicle[7]
	_seat_slots = vehicle[8]
	_seat_steps.clear()
	for peer in vehicle[9]:
		_seat_steps[peer] = []
	_remote_doors = vehicle[10]
	walkers = seats
	held = carried
	rescue.receive(downed, Net.players)
	resources.sockets = repairs
	terrain.stream(jeep.progress)
	resources.stream(jeep.progress, held)
	for peer in poses:
		if _peers.has(peer):
			_peers[peer].transform = poses[peer][0]
			_movement[peer].receive(poses[peer][1], _peers[peer])
			_remote_grounded[peer] = poses[peer][1][3]

@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _object_snapshot(token: int, objects: Dictionary) -> void:
	if token != seed_value:
		return
	for id in objects:
		if resources.active.has(id):
			var item: RigidBody3D = resources.active[id]
			item.transform = objects[id][0]
			item.collision_layer = objects[id][1]

func _update_view(delta: float) -> void:
	var me := Net.my_id()
	var is_driving := me == driver
	var local: CharacterBody3D = _peers.get(me)
	var state: ExpeditionMovement = _movement.get(me)
	var seated := _seat_slots.has(me)
	if seated != _camera_is_seated:
		_yaw = 0.0 if seated else wrapf(_yaw + jeep.rotation.y, -PI, PI)
		_camera_is_seated = seated
	var on_foot: bool = walkers.get(me, false) and local != null
	var grounded: bool = on_foot and (local.is_on_floor() if Net.is_server() else _remote_grounded.get(me, true))
	var speed_m := Vector2(local.velocity.x, local.velocity.z).length() if on_foot else 0.0
	var running := state != null and state.running
	var focus := jeep.position + Vector3.UP * 1.48
	var eye := focus
	var orientation := jeep.rotation.y + _yaw
	var distance := 5.0
	var view_pitch := _pitch
	if seated:
		eye = jeep.seat_eye(int(_seat_slots[me]), float(local.get_meta("eye_height", 1.45)))
		if _seat_steps.has(me):
			eye = local.position + Vector3.UP * minf(float(local.get_meta("eye_height", 1.45)), 1.55)
		focus = eye
		orientation = jeep.rotation.y + clampf(wrapf(_yaw, -PI, PI), -1.4, 1.4)
		view_pitch = clampf(_pitch, -0.53, 0.42)
	elif rescue.bodies.has(me):
		focus = rescue.bodies[me].position + Vector3.UP * 0.45
		eye = focus
		orientation = _yaw
	elif on_foot or _seat_steps.has(me):
		eye = local.position + Vector3.UP * float(local.get_meta("eye_height", 1.45))
		focus = eye - Vector3.UP * 0.20
		orientation = _yaw
		distance = 4.2
	_camera.follow(focus, eye, orientation, view_pitch, distance, seated, speed_m, running, grounded, delta)
	_stamina_bar.visible = on_foot
	_stamina_bar.value = state.stamina if state else 1.0
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		var in_cabin := _seat_slots.has(peer)
		body.visible = (walkers.get(peer, false) or in_cabin or _seat_steps.has(peer)) and not (peer == me and _camera.first_person)
		if not body.visible or not body.has_meta("visual"):
			continue
		var model: PlayerModel = body.get_meta("visual")
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		var on_ground: bool = body.is_on_floor() if Net.is_server() else _remote_grounded.get(peer, true)
		var anim := PlayerModel.A.IDLE
		if in_cabin and not _seat_steps.has(peer):
			anim = PlayerModel.A.SIT
		elif _seat_steps.has(peer):
			anim = PlayerModel.A.CROUCH
		elif not on_ground:
			anim = PlayerModel.A.AIR
		elif speed > 0.45:
			anim = PlayerModel.A.RUN if _movement[peer].running else PlayerModel.A.WALK
		model.animate(anim, 0.0, speed, delta)
		var item := _held_item(held[peer]) if held.has(peer) else null
		var grip := ExpeditionGrip.contacts(item, body.global_transform) if item else {}
		if in_cabin and not _seat_steps.has(peer):
			grip = jeep.steering_grip() if peer == driver else jeep.passenger_grip(int(_seat_slots[peer]))
		model.pose_grip(grip, delta)
	var section := plan.segments[plan.index_at(jeep.progress)]
	_progress_label.text = "%s    %d / %d м    Seed %d" % [RoutePlan.THEMES[section["id"]]["title"], int(jeep.progress), int(RoutePlan.LENGTH - 3.0), seed_value]
	if rescue.down(me):
		_hint_label.text = "Команда може повернути тебе в таборі." if rescue.lost.has(me) else "Ти непритомний. Друзі можуть відвезти тебе до табору."
		if _down_count() == _peers.size():
			_hint_label.text += "\nH — повернути команду до останнього табору."
		return
	if finished:
		_hint_label.text = "Ви дісталися цивілізації. Esc — відкрити меню."
		return
	_hint_label.text = "W/S — газ / задній хід   A/D — кермо   E — вийти" if is_driving else "WASD — іти   E — сісти   F — взяти / покласти   G — укласти   Q — кинути   R — до джипа"
	if not is_driving and seated:
		_hint_label.text = "Пасажир   E — вийти після зупинки"
	if held.has(me):
		_hint_label.text += "\nПредмет у руках"
	if walkers.get(me, false) and _peers.has(me):
		_hint_label.text += "\nShift — спринт   Space — стрибок"
		var player: CharacterBody3D = _peers[me]
		var station := RouteRescue.nearest_station(plan, player.position)
		if station >= 0:
			_hint_label.text += "\nАктивний табір. H — відпочити й відновити друзів." if station == _last_checkpoint else "\nH — активувати табір, відпочити й відновити друзів."
		if held.has(me) and jeep.loading_spot(player.position):
			_hint_label.text += "\nG ? ?Предмет у руках."
	elif RouteRescue.nearest_station(plan, jeep.position) >= 0:
		_hint_label.text += "\nТабір поруч. E — вийти."
	if absf(jeep.progress - float(section["obstacle_at"])) < 23.0:
		match section["challenge"]:
			"bridge":
				if not resources.repaired(plan.index_at(jeep.progress)):
					_hint_label.text += "\nПідберіть довгі дошки на узбіччях. Піднесіть до розлому й натисніть G."
			"traction":
				if not resources.repaired(plan.index_at(jeep.progress)):
					_hint_label.text += "\nПідкладіть два предмети під колеса. Колоди є перед низиною."
			"debris":
				_hint_label.text += "\nЗвільніть дорогу. Колоду та ящик можна віднести або відкинути."
			"ford":
				_hint_label.text += "\nНа броді джип рухається повільніше."
