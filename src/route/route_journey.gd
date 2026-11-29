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
const MAX_HEALTH := 160.0
var finished := false
var failed := false
## Seconds after a failed or finished route before the crew is sent back to camp.
const RETURN_DELAY := 8.0
var _over_for := 0.0
## Camps activated on this route (station index -> true); the start camp is not counted.
var _camps := {}
var health := {}
var _stunned := {}
const FIELD_RESCUE_TIME := 3.72
const FIELD_RESCUE_RANGE := 1.85
const FIELD_SLAPS := [1.44,2.48,3.39]
const FIELD_PUMPS := [0.90,1.12,1.88,2.13,2.86,3.07]
var _slaps := {}
var _field_rescues := {}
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
var _hud: Control
var _aimed_item := ""
var _leave_button: Button
var _pause_menu: Control
var _camera: ExpeditionView
var _capture := preload("res://src/route/expedition_camera.gd").new()
var _recording := false
var _mic_listener: AudioListener3D
var _rotation_item := ""
var _carry_angles := Vector3.ZERO
var _selfie := false
var _pockets := {}
var _active_slots := {}
var _hidden_pocket_items := {}
var _zoom_gear := ""
var _lens_zoom := 1.0
var _rec_label: Label
var _voice_box: VBoxContainer
var _yaw := 0.0
var _pitch := -0.20
var _camera_is_seated := false
var _pose_targets := {}
var _object_targets := {}
var _vehicle_target: Array = []
var _snapshot_age := 0.0
var _snapshot_serial := 0
var _route_audio: Node
var _last_impact_audio := -1.0
var _last_part_impact := -1.0

func setup(run_seed: int, loadout := {}) -> void:
	seed_value = run_seed
	plan = RoutePlan.new(run_seed)
	_environment()
	terrain = RouteTerrain.new(plan, float(ProjectSettings.get_setting("route/density/vegetation", 1.0)))
	add_child(terrain)
	terrain.stream(5.0)
	jeep = RouteVehicle.new()
	add_child(jeep)
	jeep.place(plan, 5.0, 0.0, false)
	if DisplayServer.get_name() != "headless":
		_route_audio = preload("res://src/route/route_audio.gd").new()
		add_child(_route_audio)
		_route_audio.attach(jeep)
	resources = RouteResources.new(plan, Net.is_server(),
		int(ProjectSettings.get_setting("route/density/branch_props", 8)),
		int(ProjectSettings.get_setting("route/density/verge_props", 5)))
	add_child(resources)
	resources.asset_parts = terrain._asset
	resources.surface_height = terrain.ground_surface_y
	resources.impact_sound.connect(_sound_event)
	rescue = RouteRescue.new()
	add_child(rescue)
	resources.stream(5.0, held)
	resources.load_equipment(jeep, loadout)
	_camera = ExpeditionView.new()
	_camera.current = true
	_camera.far = 270.0
	add_child(_camera)
	_mic_listener = AudioListener3D.new()
	add_child(_mic_listener)
	_build_hud()
	Net.players_changed.connect(_update_roster)
	_update_roster()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func finish_capture() -> void:
	if _mic_listener and _mic_listener.is_current():
		_mic_listener.clear_current()
	var clip := _capture.finish()
	var main := get_parent()
	if main and main.has_method("share_clip"):
		main.share_clip(clip)

func _exit_tree() -> void:
	finish_capture()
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
	_hud = preload("res://src/route/route_hud.gd").new()
	layer.add_child(_hud)
	_progress_label = UIK.label("", 20, Color("f4ede0"))
	_progress_label.position = Vector2(26, 62)
	layer.add_child(_progress_label)
	_rec_label = UIK.label("● REC", 17, Color("ed7869"), true)
	_rec_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_rec_label.offset_left = -94
	_rec_label.offset_top = 26
	_rec_label.hide()
	layer.add_child(_rec_label)
	_leave_button = Button.new()
	_leave_button.text = "Повернутися до табору"
	_leave_button.flat = true
	_leave_button.position = Vector2(20, 92)
	_leave_button.pressed.connect(func(): get_parent().end_journey())
	_leave_button.hide()
	layer.add_child(_leave_button)
	# Esc menu: the expedition keeps running for the rest of the crew, so it is not a pause
	_pause_menu = Control.new()
	_pause_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.theme = UIK.theme()
	_pause_menu.hide()
	layer.add_child(_pause_menu)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.04, 0.02, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)
	var card := UIK.card()
	center.add_child(card)
	var menu := UIK.vbox(12)
	card.add_child(menu)
	var title := UIK.label("Меню", 34, UIK.INK, true)
	title.add_theme_font_override("font", UIK.display())
	menu.add_child(title)
	menu.add_child(UIK.button("Продовжити", _toggle_pointer, 320))
	menu.add_child(UIK.button("Налаштування", func(): get_parent().open_panel(preload("res://src/ui/settings_panel.gd").new()), 320))
	if Net.is_server():
		var back := UIK.button("Повернутися до табору", func(): get_parent().end_journey(), 320)
		back.tooltip_text = "Завершує маршрут для всієї команди."
		menu.add_child(back)
	else:
		menu.add_child(UIK.button("Вийти в головне меню", func(): get_parent().quit_to_menu(), 320))
	_voice_box = UIK.vbox(4)
	_voice_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_voice_box.grow_vertical = Control.GROW_DIRECTION_END
	_voice_box.offset_left = 25
	_voice_box.offset_top = 23
	layer.add_child(_voice_box)
	Voice.speaking_changed.connect(_on_voice_speaking)
	Voice.settings_changed.connect(_update_voice_hud)
	_update_voice_hud()

func _toggle_pointer() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	_pause_menu.visible = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE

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
		body.position = plan.point(start, (RouteRescue.CHECKPOINT_SIDE - 1.4) * RouteRescue.camp_side(plan, _last_checkpoint)) + Vector3.UP * 0.18
		_peers[peer] = body
		walkers[peer] = true
		_movement[peer] = ExpeditionMovement.new()
		health[peer] = MAX_HEALTH
	for peer in _peers.keys():
		if not Net.players.has(peer):
			_drop(peer)
			for id in _pockets.get(peer,[]):
				var item := _held_item(id)
				if item:
					item.show()
					item.position = _peers[peer].position+Vector3.UP*0.65
					item.collision_layer = 2
					item.freeze = false
			_pockets.erase(peer)
			_active_slots.erase(peer)
			_release_friend(peer)
			rescue.clear_peer(peer)
			_peers[peer].queue_free()
			_peers.erase(peer)
			walkers.erase(peer)
			_inputs.erase(peer)
			_movement.erase(peer)
			health.erase(peer)
			_stunned.erase(peer)
			_seat_slots.erase(peer)
			if peer == driver:
				driver = 0

func _on_voice_speaking(_peer: int, _speaking: bool) -> void:
	_update_voice_hud()

func _update_voice_hud() -> void:
	for row in _voice_box.get_children():
		row.queue_free()
	for peer in Net.players:
		if Voice.is_speaking(peer):
			_voice_row(Net.pname(peer), Color("9be37f"))
	if Voice.settings["mic_muted"]:
		_voice_row("Мікрофон вимкнено", Color("ff8a7a"), true)
	elif Voice.settings["mode"] == "ptt" and not Voice.transmitting:
		_voice_row("V — говорити", Color("cfcfcf"))

func _voice_row(text: String, tint: Color, crossed := false) -> void:
	var row := UIK.hbox(8)
	var icon := MicIcon.new(20.0, tint, Color(0, 0, 0, 0.85))
	icon.crossed = crossed
	row.add_child(icon)
	var label := UIK.label(text, 18, Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	row.add_child(label)
	_voice_box.add_child(row)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _camera and _camera.camera_aim:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
			_lens_zoom = clampf(_lens_zoom*factor,1.0,_zoom_limit(_zoom_gear))
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var peer := Net.my_id()
		_sync_carry_rotation(peer)
		if not _rotation_item.is_empty() and not _holds_camera(peer):
			var roll_step := 0.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.16
			_carry_angles.z = wrapf(_carry_angles.z+roll_step,-PI,PI)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not held.has(Net.my_id()) and walkers.get(Net.my_id(),false):
		_send_action("slap")
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sensitivity := float(Settings.get_value("mouse_sensitivity"))
		var peer := Net.my_id()
		_sync_carry_rotation(peer)
		if not _rotation_item.is_empty() and not _holds_camera(peer) and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_carry_angles.x = wrapf(_carry_angles.x + event.relative.y*0.009*sensitivity,-PI,PI)
			_carry_angles.y = wrapf(_carry_angles.y - event.relative.x*0.009*sensitivity,-PI,PI)
			get_viewport().set_input_as_handled()
			return
		var invert := -1.0 if Settings.get_value("invert_y") else 1.0
		_yaw -= event.relative.x * 0.003 * sensitivity
		_pitch = clampf(_pitch - event.relative.y * 0.0024 * sensitivity * invert, -1.05, 0.47)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				_toggle_pointer()
			KEY_C:
				if _holds_camera(Net.my_id()) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					_selfie = not _selfie
			KEY_1, KEY_2, KEY_3:
				_send_action("slot_%d" % (event.physical_keycode-KEY_1))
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
			KEY_X:
				_send_action("shift_up")
			KEY_Z:
				_send_action("shift_down")

func _send_action(action: String) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var target := _aimed_item if action == "carry" else ""
	if action == "slap":
		target = str(_slap_target(Net.my_id()))
	if Net.is_server():
		command(Net.my_id(), action,target)
	else:
		_receive_action.rpc_id(1,seed_value,action,target)

@rpc("any_peer", "reliable")
func _receive_action(token: int, action: String, target: String) -> void:
	if Net.is_server() and token == seed_value:
		command(multiplayer.get_remote_sender_id(),action,target)

func command(peer: int, action: String, aimed: Variant = null) -> void:
	if not _peers.has(peer):
		return
	var body: CharacterBody3D = _peers[peer]
	var on_foot := bool(walkers.get(peer, false))
	if failed or rescue.down(peer):
		return
	match action:
		"slap":
			if on_foot and not held.has(peer) and not _field_rescues.has(peer):
				_start_slap(peer,int(String(aimed)) if aimed != null else 0)
		"slot_0", "slot_1", "slot_2":
			if on_foot and not _seat_steps.has(peer) and not _field_rescues.has(peer):
				_select_slot(peer,int(action.right(1)))
		"shift_up", "shift_down":
			if driver == peer:
				jeep.gear = clampi(jeep.gear + (1 if action == "shift_up" else -1), -1, 3)
		"jump":
			if on_foot:
				_movement[peer].queued_jump = 0.10
		"revive":
			if not on_foot or _field_rescues.has(peer):
				return
			var patient := _nearby_patient(peer)
			if patient != 0:
				_field_rescues[peer] = [patient, 0.0]
				return
			var station := RouteRescue.nearest_station(plan, body.position)
			if station >= 0:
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
			var id := _find_carryable(body.position+Vector3.UP*0.7) if aimed == null else String(aimed)
			if _pickable(id,body) and (aimed == null or _has_pickup_reach(id,body)):
				var item := _held_item(id)
				item.freeze = true
				item.collision_layer = 0
				held[peer] = id
		"place":
			if not on_foot or not held.has(peer):
				return
			var id: String = held[peer]
			if _can_install_part(id,body.position):
				held.erase(peer)
				_remove_vehicle_part(id.trim_prefix("jeep/"))
				_sound_event("metal_hit",body.position,-16.0)
				return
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
				var material := _held_item(id)
				_sound_event("wood_hit",material.position,-10.0)
			else:
				var item := _held_item(id)
				if item:
					var forward := -body.global_basis.z
					var extent: float = item.get_meta("place_length",0.9)
					var place_at := _walking_point(body.position + forward * extent)
					var half := ExpeditionGrip.dimensions(item)*0.5
					var orientation := item.global_basis.orthonormalized()
					var support := absf(orientation.x.y)*half.x + absf(orientation.y.y)*half.y + absf(orientation.z.y)*half.z
					item.global_transform = Transform3D(orientation,place_at+Vector3.UP*maxf(0.0,support-0.18))
					_drop(peer)
		"throw":
			var forward := -body.transform.basis.z
			_drop(peer, forward * 5.0 + Vector3.UP * 1.7)
		"recover":
			_drop(peer)
			if on_foot:
				body.position = _walking_point(plan.point(jeep.progress - 4.0, 2.6))
				body.set_meta("safe_ground",body.position)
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
	var ray := PhysicsRayQueryParameters3D.create(way + Vector3.UP * 9.0, way + Vector3.DOWN * 12.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return way + Vector3.UP * 0.24 if hit.is_empty() else hit.position + Vector3.UP * 0.24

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
	if severe >= 3.0 and _physics_clock - _last_part_impact > 0.22:
		_last_part_impact = _physics_clock
		for id in jeep.damage_parts(jeep.impact):
			_spawn_vehicle_part(id,true)
	if severe > 1.15 and _physics_clock - _last_impact_audio > 0.20:
		_last_impact_audio = _physics_clock
		_sound_event("metal_hit",jeep.position + Vector3.UP * 0.68,clampf(-20.0+severe*2.0,-18.0,-5.0))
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
		var downed := _hurt(peer, 20.0 + severe * 4.0, launch, true)
		if downed:
			downed.angular_velocity = launch.cross(Vector3.UP) * 0.65

func _can_install_part(item: String, where: Vector3) -> bool:
	if not item.begins_with("jeep/") or absf(jeep.speed) > 0.5:
		return false
	var id := item.trim_prefix("jeep/")
	return id in jeep.missing_parts and where.distance_to(jeep.part_mount(id)) <= 2.25

func _spawn_vehicle_part(id: String, authority: bool) -> void:
	var key := "jeep/" + id
	if resources.active.has(key):
		return
	var body := jeep.make_loose_part(id,authority)
	resources.add_child(body)
	var mount := jeep.part_mount(id)
	var outward := (mount-jeep.position)*Vector3(1,0,1)
	body.global_transform = Transform3D(jeep.global_basis,mount+outward.normalized()*0.32+Vector3.UP*0.18)
	resources.active[key] = body
	jeep.set_part_missing(id,true)
	if authority:
		body.linear_velocity = jeep.impact*0.36 + outward.normalized()*2.3 + Vector3.UP*2.0
		body.angular_velocity = Vector3(2.8,0.9,1.8)

func _remove_vehicle_part(id: String) -> void:
	var key := "jeep/" + id
	var body: RigidBody3D = resources.active.get(key)
	if body:
		resources.active.erase(key)
		_object_targets.erase(key)
		body.queue_free()
	jeep.set_part_missing(id,false)

func _update_loose_parts() -> void:
	for id in jeep.missing_parts:
		var key := "jeep/" + id
		var item: RigidBody3D = resources.active.get(key)
		if not item or item.freeze or item.collision_layer == RouteVehicle.CARGO_LAYER:
			continue
		var world := item.position
		var distance := -world.z
		var off_route := absf(world.x - plan.center_x(distance)) > RoutePlan.WIDTH + 1.0
		if off_route or world.y < plan.height(distance,world.x-plan.center_x(distance))-7.0 or absf(distance-jeep.progress) > 100:
			var side := signf(jeep.part_mount(id).x-jeep.position.x)
			item.position = _walking_point(jeep.to_global(Vector3(2.5*side,0.0,1.2)))+Vector3.UP*0.4
			item.linear_velocity = Vector3.ZERO
			item.angular_velocity = Vector3.ZERO

func _select_slot(peer: int, index: int) -> void:
	var selected := int(_active_slots.get(peer,0))
	var current: String = held.get(peer,"")
	if selected == index or current.begins_with(RouteRescue.PREFIX):
		return
	var slots: Array = _pockets.get(peer,["","",""])
	slots[selected] = current
	var next: String = slots[index]
	slots[index] = ""
	_pockets[peer] = slots
	_active_slots[peer] = index
	if next.is_empty() or not _held_item(next):
		held.erase(peer)
	else:
		held[peer] = next
		var item := _held_item(next)
		item.freeze = true
		item.collision_layer = 0
	_sync_pocket_visibility()

func _protected_items() -> Dictionary:
	var protected := held.duplicate()
	for peer in _pockets:
		for id in _pockets[peer]:
			if not String(id).is_empty():
				protected[id] = id
	return protected

func _sync_pocket_visibility() -> void:
	var hidden := {}
	for slots in _pockets.values():
		for id in slots:
			if not String(id).is_empty():
				hidden[id] = true
	for id in _hidden_pocket_items:
		if id not in hidden and resources.active.has(id):
			resources.active[id].show()
	for id in hidden:
		if resources.active.has(id):
			resources.active[id].hide()
	_hidden_pocket_items = hidden

func _inventory_names(peer: int) -> PackedStringArray:
	var labels := PackedStringArray(["","",""])
	var slots: Array = _pockets.get(peer,["","",""])
	for index in labels.size():
		var id: String = held.get(peer,"") if index == int(_active_slots.get(peer,0)) else slots[index]
		labels[index] = "Напарник" if id.begins_with(RouteRescue.PREFIX) else resources.item_name(id)
	return labels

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

func _pickable(id: String, player: CharacterBody3D) -> bool:
	if id.is_empty() or id in held.values():
		return false
	var item := _held_item(id)
	return item != null and item.collision_layer in [2,RouteVehicle.CARGO_LAYER] and item.position.distance_squared_to(player.position+Vector3.UP*0.7) < 3.4*3.4

func _aimed_pickup(player: CharacterBody3D) -> String:
	var center := get_viewport().get_visible_rect().get_center()
	var origin := _camera.project_ray_origin(center)
	var ray := PhysicsRayQueryParameters3D.create(origin, origin+_camera.project_ray_normal(center)*10.0,63)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var collider := hit.get("collider") as Node
	if collider == null:
		return ""
	var prop: Variant = resources.active.find_key(collider)
	var id := String(prop) if prop != null else ""
	if id.is_empty():
		if collider.get_parent() is RouteRagdoll:
			collider = collider.get_parent().get_parent()
		var peer: Variant = rescue.bodies.find_key(collider)
		if peer != null:
			id = RouteRescue.id_for(peer)
	return id if _pickable(id,player) and _has_pickup_reach(id,player) else ""

func _has_pickup_reach(id: String, player: CharacterBody3D) -> bool:
	# The orbit camera can see around a corner. The explorer still needs reach.
	var item := _held_item(id)
	var reach := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*0.75,item.position,17)
	return get_world_3d().direct_space_state.intersect_ray(reach).is_empty()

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

func _hurt(peer: int, damage: float, impulse: Vector3, tumble: bool) -> RigidBody3D:
	if rescue.down(peer):
		return null
	health[peer] = maxf(0.0, float(health.get(peer,MAX_HEALTH)) - damage)
	if health[peer] > 0.0 and not tumble:
		return null
	if health[peer] > 0.0:
		_stunned[peer] = _physics_clock + 2.6
	var body := _knock_out(peer,impulse)
	_check_failure()
	return body

func _check_failure() -> void:
	if _peers.is_empty():
		return
	for peer in _peers:
		if float(health.get(peer,MAX_HEALTH)) > 0.0 and not rescue.lost.has(peer):
			return
	failed = true
	finished = false
	jeep.speed = 0.0

func _slap_target(peer: int) -> int:
	var player: CharacterBody3D = _peers.get(peer)
	if not player:
		return 0
	var center := get_viewport().get_visible_rect().get_center()
	var origin := _camera.project_ray_origin(center)
	var direction := _camera.project_ray_normal(center)
	var best := 0
	var depth := INF
	for other: int in _peers:
		if other == peer or not walkers.get(other,false):
			continue
		var target: CharacterBody3D = _peers[other]
		if player.position.distance_to(target.position) > 1.75:
			continue
		var face := target.position+Vector3.UP*float(target.get_meta("eye_height",1.45))
		var vector := face-origin
		var t := vector.dot(direction)
		if t > 0.0 and t < depth and (vector-direction*t).length_squared() < 0.17:
			best = other
			depth = t
	return best

func _start_slap(peer: int, target: int) -> void:
	if not _slaps.has(peer):
		_slaps[peer] = [target,0.0]

func _update_slaps(delta: float) -> void:
	for peer: int in _slaps.keys():
		if not walkers.get(peer,false) or held.has(peer) or not _peers.has(peer):
			_slaps.erase(peer)
			continue
		var swing: Array = _slaps[peer]
		var previous: float = swing[1]
		swing[1] += delta
		if previous < 0.20 and float(swing[1]) >= 0.20:
			var target: int = swing[0]
			var player: CharacterBody3D = _peers[peer]
			var other: CharacterBody3D = _peers.get(target)
			if target != peer and other and walkers.get(target,false):
				var direction := other.position-player.position
				if direction.length_squared() < 1.85*1.85:
					var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*1.1,other.position+Vector3.UP*1.1,17)
					if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
						_sound_event("slap",other.position+Vector3.UP*1.40,-9.0)
						_hurt(target,9.0,direction.normalized()*1.8,false)
		if float(swing[1]) >= 0.51:
			_slaps.erase(peer)

func _field_patient_ready(helper: int, patient: int, reach: float) -> bool:
	if helper == patient or not walkers.get(helper,false) or held.has(helper) or _seat_steps.has(helper):
		return false
	var player: CharacterBody3D = _peers.get(helper)
	var body: RigidBody3D = rescue.bodies.get(patient)
	if not player or not body or (Net.is_server() and body.freeze) or body.collision_layer != 2:
		return false
	if player.position.distance_to(body.position) > reach or body.linear_velocity.length_squared() > 16.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*0.68,body.position+Vector3.UP*0.12,17)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _nearby_patient(helper: int) -> int:
	var best := 0
	var distance := FIELD_RESCUE_RANGE
	for patient: int in rescue.bodies:
		if _being_rescued(patient) or not _field_patient_ready(helper,patient,distance):
			continue
		best = patient
		distance = _peers[helper].position.distance_to(rescue.bodies[patient].position)
	return best

func _being_rescued(patient: int) -> bool:
	for attempt: Array in _field_rescues.values():
		if attempt[0] == patient:
			return true
	return false

func _update_field_rescues(delta: float) -> void:
	for helper: int in _field_rescues.keys():
		var attempt: Array = _field_rescues[helper]
		var patient: int = attempt[0]
		if not _field_patient_ready(helper,patient,FIELD_RESCUE_RANGE+0.25):
			_field_rescues.erase(helper)
			continue
		var body: RigidBody3D = rescue.bodies[patient]
		var player: CharacterBody3D = _peers[helper]
		var toward := body.position-player.position
		if Vector2(toward.x,toward.z).length_squared() > 0.04:
			player.rotation.y = lerp_angle(player.rotation.y,atan2(-toward.x,-toward.z),1.0-exp(-delta*18.0))
		var elapsed: float = attempt[1]
		attempt[1] += delta
		var proxy := RouteRescue.ragdoll(body)
		var chest: RigidBody3D = proxy._segments.get("chest")
		var head: RigidBody3D = proxy._segments.get("head")
		if elapsed < 0.75 and chest:
			proxy.guide_face_up(player.position,delta)
			chest.apply_central_force(Vector3.UP*45.0)
		for pump in FIELD_PUMPS:
			if chest and elapsed < pump and float(attempt[1]) >= pump:
				chest.apply_central_impulse(Vector3.DOWN*2.8)
		for slap in FIELD_SLAPS:
			if elapsed < slap and float(attempt[1]) >= slap:
				_sound_event("slap",head.position if head else body.position+Vector3.UP*0.42,-9.0)
				if head:
					var impulse := (head.position-player.position).normalized()*0.65
					head.apply_central_impulse(impulse)
		if float(attempt[1]) >= FIELD_RESCUE_TIME:
			_revive_at(patient,_walking_point(body.position),MAX_HEALTH*0.42)
			_field_rescues.erase(helper)

func _revive_at(peer: int, at: Vector3, restored_health: float) -> void:
	_release_friend(peer)
	rescue.clear_peer(peer)
	_restore_walking_pose(_peers[peer],at)
	_movement[peer] = ExpeditionMovement.new()
	health[peer] = maxf(float(health.get(peer,0.0)),restored_health)
	_stunned.erase(peer)
	walkers[peer] = true

func _recover_stunned() -> void:
	for peer in _stunned.keys():
		if _being_rescued(peer):
			continue
		if rescue.lost.has(peer):
			_stunned.erase(peer)
			health[peer] = 0.0
			continue
		var body: RigidBody3D = rescue.bodies.get(peer)
		if not body or _physics_clock < float(_stunned[peer]) or body.linear_velocity.length() > 4.0:
			continue
		var player: CharacterBody3D = _peers[peer]
		_restore_walking_pose(player,_walking_point(body.position))
		rescue.clear_peer(peer)
		_release_friend(peer)
		walkers[peer] = true
		_stunned.erase(peer)

func _restore_walking_pose(player: CharacterBody3D, at: Vector3) -> void:
	var forward := -player.global_basis.z
	var heading := atan2(-forward.x,-forward.z) if Vector2(forward.x,forward.z).length_squared() > 0.001 else 0.0
	player.global_transform = Transform3D(Basis(Vector3.UP,heading),at)
	player.velocity = Vector3.ZERO
	player.set_meta("safe_ground",at)
	player.reset_physics_interpolation()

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
		if not everyone and body:
			var transported := body.collision_layer == RouteVehicle.CARGO_LAYER and absf(jeep.progress-RouteRescue.checkpoint_s(station)) < 14.0
			if not transported and body.position.distance_to(center) > RouteRescue.CHECKPOINT_RADIUS + 1.0:
				continue
		if body:
			_sound_event("slap", body.position + Vector3.UP * 0.42,-10.0)
		var s := RouteRescue.checkpoint_s(station) + float(walkers.values().count(true) % 4) * 0.65
		_revive_at(peer,_walking_point(plan.point(s,(RouteRescue.CHECKPOINT_SIDE-1.4)*RouteRescue.camp_side(plan,station))),MAX_HEALTH)
	_last_checkpoint = station
	if station > 0:
		_camps[station] = true

func _local_controls() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return Vector2.ZERO
	return Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))).limit_length()

func _sync_carry_rotation(peer: int) -> void:
	var current: String = held.get(peer,"")
	if current != _rotation_item:
		_rotation_item = current
		_carry_angles = Vector3.ZERO

@rpc("any_peer", "call_remote", "unreliable_ordered", 6)
func _receive_input(token: int, motion: Vector2, yaw: float, sprint := false, angles := Vector3.ZERO, rotated_item := "") -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.is_server() and token == seed_value and _peers.has(peer) and motion.is_finite() and is_finite(yaw) and angles.is_finite():
		var valid_item: String = held.get(peer,"")
		var rotation := angles.clamp(Vector3.ONE*-PI,Vector3.ONE*PI) if valid_item == rotated_item else Vector3.ZERO
		_inputs[peer] = [motion.limit_length(),wrapf(yaw,-PI,PI),_physics_clock,sprint,rotation,valid_item]

func _stream_ground(progress: float) -> void:
	var occupied := PackedFloat32Array()
	for peer in _peers:
		if walkers.get(peer,false):
			occupied.append(-_peers[peer].position.z)
	for body: RigidBody3D in rescue.bodies.values():
		occupied.append(-body.position.z)
	var local: CharacterBody3D = _peers.get(Net.my_id())
	var view_at := -local.position.z if local and walkers.get(Net.my_id(),false) else progress
	terrain.stream(progress,occupied,view_at)

## Route results for the camp task board; the host's view is the authoritative one.
func report() -> Dictionary:
	var intact := not failed and rescue.lost.is_empty()
	for peer in _peers:
		if float(health.get(peer, MAX_HEALTH)) <= 0.0:
			intact = false
	return {
		"finish": finished,
		"distance": jeep.progress if jeep else 0.0,
		"camps": _camps.size(),
		"intact": intact,
	}

func _physics_process(delta: float) -> void:
	if not plan or not Net.online():
		return
	_physics_clock += delta
	var me := Net.my_id()
	_sync_carry_rotation(me)
	if Net.is_server():
		_inputs[me] = [_local_controls(),_yaw,_physics_clock,Input.is_physical_key_pressed(KEY_SHIFT),_carry_angles,_rotation_item]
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
		_stream_ground(jeep.progress)
		var protected := _protected_items()
		resources.stream(jeep.progress,protected)
		resources.recover(jeep.progress,protected)
		_update_loose_parts()
		for item in resources.active.values():
			jeep.update_cargo(item)
		for friend: RigidBody3D in rescue.bodies.values():
			jeep.update_cargo(friend)
			if not friend.freeze and friend.collision_layer == 2:
				var floor_y := terrain.ground_sample_y(friend.position)
				var penetration := floor_y-friend.position.y
				if is_finite(floor_y) and penetration > 0.72 and penetration < 8.0:
					var before := friend.global_transform
					friend.position.y = floor_y+0.32
					var proxy := RouteRescue.ragdoll(friend)
					proxy.move_with_root(before,friend.global_transform)
					friend.linear_velocity.y = maxf(0.0,friend.linear_velocity.y)
				var current := plan.current_at(friend.position)
				if current > 0.0:
					var push := Vector3.LEFT * current - friend.linear_velocity * Vector3(0.38, 0.0, 0.76)
					friend.apply_central_force(push * friend.mass * 1.14)
		rescue.update_losses(plan, jeep.progress, held)
		if not failed:
			_update_field_rescues(delta)
			_update_slaps(delta)
			_recover_stunned()
			_check_failure()
		_snapshot_in -= delta
		if _snapshot_in <= 0.0 and Net.players.size() > 1:
			_snapshot_in = 0.05
			_publish()
	else:
		_interpolate_network(delta)
		jeep.animate_doors(_remote_doors, delta)
		_send_in -= delta
		if _send_in <= 0.0:
			_send_in = 0.05
			_receive_input.rpc_id(1,seed_value,_local_controls(),_yaw,Input.is_physical_key_pressed(KEY_SHIFT),_carry_angles,_rotation_item)
	if _route_audio:
		_route_audio.update_engine(jeep, driver != 0, delta)
		_route_audio.update_doors(jeep, _open_doors() if Net.is_server() else _remote_doors)
		var state: ExpeditionMovement = _movement.get(me)
		_route_audio.update_heartbeat(state.stamina if state else 1.0, rescue.down(me), delta)
		for peer in _peers:
			if walkers.get(peer, false) and not _seat_steps.has(peer):
				var body: CharacterBody3D = _peers[peer]
				var grounded := body.is_on_floor() if Net.is_server() else bool(_remote_grounded.get(peer, true))
				_route_audio.update_step(peer, body, grounded, _movement[peer].running, delta)
			else:
				_route_audio.reset_step(peer)
	_update_view(delta)

func _sound_event(cue: String, at: Vector3, volume: float) -> void:
	_receive_sound(seed_value, cue, at, volume)
	if Net.is_server() and Net.players.size() > 1:
		_receive_sound.rpc(seed_value, cue, at, volume)

@rpc("authority", "call_remote", "unreliable", 5)
func _receive_sound(token: int, cue: String, at: Vector3, volume: float) -> void:
	if token == seed_value and _route_audio:
		Sfx.play_at(cue,at,volume,1.0,_route_audio,42.0)

func _walk(peer: int, motion: Vector2, yaw: float, delta: float, sprint := false) -> void:
	var body: CharacterBody3D = _peers[peer]
	var direction := Basis(Vector3.UP, yaw) * Vector3(motion.x, 0.0, -motion.y)
	if direction.length_squared() > 0.04:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-direction.x, -direction.z), 1.0 - exp(-delta * 18.0))
	var s := -body.position.z
	var movement: ExpeditionMovement = _movement[peer]
	movement.step(body, direction, sprint, plan.current_at(body.position), delta)
	var fall_speed := body.velocity.y
	var previous := body.position
	body.move_and_slide()
	s = -body.position.z
	var ground := terrain.ground_sample_y(body.position)
	var previous_ground := terrain.ground_sample_y(previous)
	if is_nan(ground) or ground - body.position.y > 1.45:
		var safe: Vector3 = body.get_meta("safe_ground",previous)
		var safe_ground := terrain.ground_sample_y(safe)
		if is_nan(safe_ground):
			safe = _walking_point(plan.point(jeep.progress-3.0,2.6))
		else:
			safe.y = safe_ground + 0.22
		body.position = safe
		body.velocity = Vector3.ZERO
		body.reset_physics_interpolation()
		return
	var below_surface := ground - body.position.y
	if below_surface > 0.06:
		if not is_nan(previous_ground) and ground - previous_ground > 0.20 and previous.y >= previous_ground - 0.06:
			body.position = previous
			body.velocity = Vector3(0,-0.4,0)
			return
		body.position.y = ground + 0.035
		body.velocity.y = maxf(body.velocity.y,-0.5)
	if absf(body.position.y-ground) < 0.24 and body.velocity.y <= 0.0:
		body.set_meta("safe_ground",Vector3(body.position.x,ground+0.22,body.position.z))
	if fall_speed < -9.0 and (body.is_on_floor() or below_surface > 0.08):
		_hurt(peer,clampf((-fall_speed-8.0)*3.7,6.0,95.0),Vector3(body.velocity.x,0.2,body.velocity.z),fall_speed < -13.0)
		return
	for index in body.get_slide_collision_count():
		var item := body.get_slide_collision(index).get_collider() as RigidBody3D
		if item and item.linear_velocity.length_squared() > 16.0:
			_hurt(peer,clampf(item.mass*item.linear_velocity.length()*0.65,4.0,80.0),item.linear_velocity*0.4,item.mass > 5.0)
			return
	if held.has(peer):
		var item: RigidBody3D = _held_item(held[peer])
		if item:
			var input: Array = _inputs.get(peer,[])
			var angles: Vector3 = input[4] if input.size() >= 6 and input[5] == held[peer] else Vector3.ZERO
			var target := ExpeditionGrip.carry_pose(body.global_transform,item,angles)
			var before := item.global_transform
			item.global_transform = before.interpolate_with(target, 1.0 - exp(-delta * 24.0))
			var proxy := RouteRescue.ragdoll(item)
			if proxy:
				proxy.move_with_root(before, item.global_transform)

func _drive(motion: Vector2, delta: float) -> void:
	if finished or failed:
		return
	var index := plan.index_at(jeep.progress)
	var section := plan.segments[index]
	var at := float(section["obstacle_at"])
	var challenge: String = section["challenge"]
	var limit: float = RouteVehicle.GEAR_LIMITS[jeep.gear]
	var near := absf(jeep.progress - at) < 15.0 and absf(jeep.lateral) < 8.0
	if near:
		match challenge:
			"ford", "traction": limit = minf(limit, 2.6)
			"bridge": limit = minf(limit, 3.15)
	var target_speed := maxf(motion.y, 0.0) * limit * jeep.drive_condition() * (-1.0 if jeep.gear < 0 else 1.0)
	if motion.y < 0.0:
		target_speed = 0.0
	var acceleration := (3.9 if jeep.gear <= 1 else 3.2) if motion.y > 0.0 else (8.0 if motion.y < 0.0 else 2.0)
	jeep.speed = move_toward(jeep.speed, target_speed, delta * acceleration)
	var heading := jeep.rotation.y
	if absf(motion.x) > 0.04:
		heading -= motion.x * signf(jeep.speed) * minf(absf(jeep.speed) * 0.36, 1.38) * delta
		if absf(motion.x) < 0.65 and absf(jeep.lateral) < 2.6:
			heading = lerp_angle(heading, plan.heading(jeep.progress), 1.0 - exp(-delta * 3.7))
	elif absf(jeep.lateral) < 2.5:
		heading = lerp_angle(heading, plan.heading(jeep.progress), 1.0 - exp(-delta * 6.0))
	var travel := -(Basis(Vector3.UP, heading).z) * jeep.speed * delta
	# On the narrow trail the tires follow its camber when the wheel is centered.
	if absf(motion.x) <= 0.04 and absf(jeep.lateral) < 0.35:
		var following := clampf(jeep.progress - travel.z, 4.0, RoutePlan.LENGTH - 3.0)
		travel.x = plan.center_x(following) - plan.center_x(jeep.progress)
	var next := clampf(jeep.progress - travel.z, 4.0, RoutePlan.LENGTH - 3.0)
	var x := jeep.position.x + travel.x - plan.center_x(next)
	if challenge in ["bridge", "traction"] and absf(x) < 3.8 and next >= at - 4.5 and jeep.progress <= at + 4.5:
		if not resources.repaired(index):
			next = minf(next, at - 4.5)
			jeep.speed = 0.0
	var deck := challenge == "bridge" and resources.repaired(index) and absf(next - at) <= 2.72 and absf(x) < 1.7
	var floor_y := plan.grade(next)+0.08 if deck else _walking_point(plan.point(next,x)).y - 0.24
	var step := floor_y - jeep.position.y
	var height := floor_y
	var landing := 0.0
	if jeep.falling_speed < 0.0 or step < -maxf(0.25, absf(jeep.speed)*delta*1.2):
		jeep.falling_speed -= 15.5 * delta
		height = maxf(floor_y, jeep.position.y + jeep.falling_speed * delta)
		if height <= floor_y:
			landing = -jeep.falling_speed
			jeep.falling_speed = 0.0
	if absf(x) >= RoutePlan.WIDTH - 1.2:
		jeep.impact = Vector3.DOWN * 5.0
		_crash()
		jeep.place(plan, RouteRescue.checkpoint_s(_last_checkpoint) + 4.0, 0.0, false)
		jeep.speed = 0.0
		jeep.falling_speed = 0.0
		return
	var previous := jeep.position
	var impact_speed := absf(jeep.speed)
	if not jeep.advance(plan, next, x, deck, heading, height):
		_crash()
	else:
		_hit_walkers_with_jeep(previous,impact_speed)
		if landing > 5.0:
			jeep.impact = Vector3.DOWN * landing
			_crash()
	if jeep.progress >= RoutePlan.LENGTH - 3.01:
		finished = true
		jeep.speed = 0.0

func _hit_walkers_with_jeep(previous: Vector3, impact_speed: float) -> void:
	if impact_speed < 2.1:
		return
	var travel := (jeep.position-previous)*Vector3(1,0,1)
	if travel.length_squared() < 0.00004:
		return
	var direction := travel.normalized()
	var half := RouteVehicle.SIZE*0.5
	for peer: int in _peers.keys():
		if not walkers.get(peer,false) or _seat_steps.has(peer):
			continue
		var player: CharacterBody3D = _peers[peer]
		var chest := player.position+Vector3.UP*0.64
		var local := jeep.to_local(chest)-Vector3(0.0,0.96,0.56)
		if absf(local.x) > half.x+0.24 or absf(local.z) > half.z+0.23 or absf(local.y) > half.y+0.27:
			continue
		var offset := (chest-(previous+jeep.global_basis.z*0.56))*Vector3(1,0,1)
		if offset.dot(direction) < 0.04:
			continue
		var impulse := direction * (impact_speed*0.85+0.7)+Vector3.UP*(1.3+impact_speed*0.23)
		var ragdoll := _hurt(peer,clampf(9.0+impact_speed*6.4,0.0,120.0),impulse,true)
		if ragdoll:
			ragdoll.angular_velocity = direction.cross(Vector3.UP)*2.4
			_sound_event("hit",chest,-9.0)
			jeep.speed *= 0.86

func _publish() -> void:
	_snapshot_serial += 1
	var poses := {}
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		poses[peer] = [body.transform, _movement[peer].snapshot(body)]
	var batches: Array[Dictionary] = []
	var batch := {}
	for id in resources.active:
		var item: RigidBody3D = resources.active[id]
		if (item.freeze or item.sleeping) and id not in held.values() and _snapshot_serial % 5 != 0:
			continue
		batch[id] = [item.transform, item.collision_layer]
		if batch.size() == 8:
			batches.append(batch)
			batch = {}
	if not batch.is_empty():
		batches.append(batch)
	var states := rescue.snapshot()
	for peer in Net.players:
		if peer != 1:
			_snapshot.rpc_id(peer, seed_value, [jeep.progress, jeep.lateral, jeep.speed, jeep.position.y, driver, finished, jeep.glass_broken, _last_checkpoint, _seat_slots, _seat_steps.keys(), _open_doors(), jeep.rotation.y, jeep.gear, health, failed, jeep.missing_parts, _field_rescues, _pockets, _active_slots, _slaps], poses, walkers, resources.sockets, held, states)
			for objects in batches:
				_object_snapshot.rpc_id(peer, seed_value, _snapshot_serial, objects)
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
	_vehicle_target = vehicle
	_snapshot_age = 0.0
	jeep.gear = vehicle[12]
	health = vehicle[13]
	failed = vehicle[14]
	var detached: Array = vehicle[15]
	_field_rescues = vehicle[16]
	_pockets = vehicle[17]
	_active_slots = vehicle[18]
	_slaps = vehicle[19]
	for part in jeep.missing_parts.duplicate():
		if part not in detached:
			_remove_vehicle_part(part)
	for part in detached:
		_spawn_vehicle_part(part,false)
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
	_stream_ground(vehicle[0])
	resources.stream(vehicle[0],_protected_items())
	_sync_pocket_visibility()
	for peer in poses:
		if _peers.has(peer):
			_pose_targets[peer] = poses[peer][0]
			_movement[peer].receive(poses[peer][1], _peers[peer])
			_remote_grounded[peer] = poses[peer][1][3]

@rpc("authority", "call_remote", "unreliable", 3)
func _object_snapshot(token: int, serial: int, objects: Dictionary) -> void:
	if token != seed_value:
		return
	for id in objects:
		if resources.active.has(id) and (not _object_targets.has(id) or serial > int(_object_targets[id][0])):
			_object_targets[id] = [serial, objects[id]]

func _interpolate_network(delta: float) -> void:
	_snapshot_age += delta
	var weight := 1.0 - exp(-delta * 20.0)
	var lookahead := minf(_snapshot_age, 0.085)
	if not _vehicle_target.is_empty():
		var target := _vehicle_target
		var blend := 1.0 if absf(jeep.progress-float(target[0])) > 12.0 else weight
		var lateral := lerpf(jeep.lateral, target[1], blend)
		var heading := lerp_angle(jeep.rotation.y, target[11], blend)
		var elevation := lerpf(jeep.position.y, target[3], blend)
		jeep.place(plan, lerpf(jeep.progress, target[0], blend), lateral, false)
		jeep.position.y = elevation
		jeep.rotation.y = heading
		jeep.speed = target[2]
	for peer in _pose_targets.keys():
		if not _peers.has(peer):
			_pose_targets.erase(peer)
			continue
		var body: CharacterBody3D = _peers[peer]
		if _seat_slots.has(peer) and not _seat_steps.has(peer):
			body.global_transform = jeep.seat_pose(_seat_slots[peer])
			continue
		var target: Transform3D = _pose_targets[peer]
		if walkers.get(peer, false):
			target.origin += body.velocity * Vector3(1, 0 if _remote_grounded.get(peer, true) else 1, 1) * lookahead
		var pose := target if body.position.distance_to(target.origin) > 3.8 else body.transform.interpolate_with(target, weight)
		if walkers.get(peer,false) and _remote_grounded.get(peer,false):
			var surface := terrain.ground_sample_y(pose.origin)
			if not is_nan(surface) and pose.origin.y < surface:
				pose.origin.y = surface+0.035
		body.transform = pose
	for id in _object_targets.keys():
		var item: RigidBody3D = resources.active.get(id)
		if not item:
			_object_targets.erase(id)
			continue
		var record: Array = _object_targets[id][1]
		var target: Transform3D = record[0]
		item.transform = target if item.position.distance_to(target.origin) > 4.0 else item.transform.interpolate_with(target, weight)
		item.collision_layer = record[1]

func _held_behavior(peer: int) -> String:
	var id: String = held.get(peer,"")
	var kind: String = resources.equipment.get(id,"")
	return Content.item_behavior(kind)

func _holds_camera(peer: int) -> bool:
	return _held_behavior(peer) == "camera"

func _zoom_limit(gear: String) -> float:
	var item_id: String = resources.equipment.get(gear,"")
	return maxf(1.0,float(Content.definition("item",item_id).get("zoom_max",4.0)))

func _update_camera_recording(peer: int, delta: float) -> void:
	var mode := _held_behavior(peer)
	var gear: String = held.get(peer,"") if mode == "camera" else ""
	if gear != _zoom_gear:
		_zoom_gear = gear
		_lens_zoom = 1.0
		_selfie = false
	var available := DisplayServer.get_name() != "headless" and mode in ["camera","mic"] and not failed and not finished and not rescue.down(peer) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var active := available and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var mic_active := active and mode == "mic"
	var preview := available and mode == "camera" and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_camera.camera_aim = (active and mode == "camera") or preview
	_camera.optical_zoom = _lens_zoom
	_camera.selfie = _selfie
	_hud.set_viewfinder(_lens_zoom if _camera.camera_aim else 0.0)
	if active:
		if _capture.limit_reached() or (_capture.running and _capture.audio_only != mic_active):
			finish_capture()
		if mic_active:
			var mic := _held_item(held[peer])
			if mic:
				_mic_listener.global_transform = Transform3D(_camera.global_basis,mic.to_global(Vector3(0,0,-1.25)))
				if not _mic_listener.is_current():
					_mic_listener.make_current()
		_capture.begin(mic_active)
		_capture.tick(get_viewport(),delta)
	elif _recording:
		finish_capture()
	_rec_label.visible = active
	_recording = active

func _field_rescue_grip(helper: int) -> Dictionary:
	var attempt: Array = _field_rescues[helper]
	var body: RigidBody3D = rescue.bodies.get(attempt[0])
	var player: CharacterBody3D = _peers[helper]
	if not body:
		return {}
	var proxy := RouteRescue.ragdoll(body)
	var head: RigidBody3D = proxy._segments.get("head")
	var chest: RigidBody3D = proxy._segments.get("chest")
	if not head or not chest:
		return {}
	var elapsed: float = attempt[1]
	var lateral := player.global_basis.x
	var front := proxy.chest_front()
	var collar := chest.global_position + front*0.15
	if elapsed < 0.72:
		return {-1:[collar-lateral*0.15,front,0.92],1:[collar+lateral*0.15,front,0.92]}
	var compression := 0.0
	for pulse in FIELD_PUMPS:
		compression = maxf(compression,1.0-smoothstep(0.0,0.19,absf(elapsed-pulse)))
	var chest_target := collar+Vector3.UP*(0.13-0.12*compression)
	var slap := 0.0
	for pulse in FIELD_SLAPS:
		slap = maxf(slap,1.0-smoothstep(0.0,0.18,absf(elapsed-pulse)))
	var palm := (head.global_position+Vector3.UP*0.06).lerp(player.to_global(Vector3(0.40,0.88,-0.32)),0.10)
	return {-1:[chest_target-lateral*0.07,Vector3.UP,0.10],
		1:[(chest_target+lateral*0.07).lerp(palm,slap),Vector3.UP,0.0]}

func _slap_grip(peer: int) -> Dictionary:
	var player: CharacterBody3D = _peers[peer]
	var swing: Array = _slaps[peer]
	var t: float = swing[1]
	var windup := player.to_global(Vector3(0.53,1.16,0.20))
	var follow := player.to_global(Vector3(-0.29,1.27,-0.69))
	var other: CharacterBody3D = _peers.get(swing[0])
	if other:
		follow = other.position+Vector3.UP*float(other.get_meta("eye_height",1.45))
	var arc := smoothstep(0.02,0.20,t)*(1.0-smoothstep(0.24,0.49,t))
	return {1:[windup.lerp(follow,arc),player.global_basis.x,0.0]}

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
	_update_camera_recording(me,delta)
	_camera.follow(focus, eye, orientation, view_pitch, distance, seated, speed_m, running, grounded, delta)
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		var in_cabin := _seat_slots.has(peer)
		body.visible = (walkers.get(peer, false) or in_cabin or _seat_steps.has(peer)) and not (peer == me and _camera.first_person and not (_camera.camera_aim and _selfie))
		if not body.visible or not body.has_meta("visual"):
			continue
		var model: PlayerModel = body.get_meta("visual")
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		var on_ground: bool = body.is_on_floor() if Net.is_server() else _remote_grounded.get(peer, true)
		var anim := PlayerModel.A.IDLE
		if in_cabin and not _seat_steps.has(peer):
			anim = PlayerModel.A.SIT
		elif _seat_steps.has(peer) or _field_rescues.has(peer):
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
		if _field_rescues.has(peer):
			grip = _field_rescue_grip(peer)
		elif _slaps.has(peer):
			grip = _slap_grip(peer)
		model.pose_grip(grip, delta)
	_over_for = _over_for + delta if failed or finished else 0.0
	_progress_label.text = "Експедицію провалено" if failed else ("Ви дісталися цивілізації" if finished else "")
	if failed or finished:
		_progress_label.text += " · повернення до табору за %d с" % ceili(maxf(0.0, RETURN_DELAY - _over_for))
		if Net.is_server() and _over_for >= RETURN_DELAY:
			get_parent().end_journey.call_deferred()
	# the Esc menu has its own way back; this one is for a failed or finished route
	_leave_button.visible = (failed or finished) and not _pause_menu.visible
	if failed or finished:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_aimed_item = ""
	var hints := []
	var can_aim := on_foot and not failed and not finished and not rescue.down(me) and not _camera.camera_aim and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if can_aim:
		if _field_rescues.has(me):
			hints.append(["H","Реанімація…"])
		elif held.has(me):
			if _holds_camera(me):
				hints.append(["ПКМ","Видошукач"])
				hints.append(["ЛКМ","Запис"])
				hints.append(["C","Селфі"])
			else:
				hints.append(["ПКМ","Крутити"])
				if _held_behavior(me) == "mic":
					hints.append(["ЛКМ","Запис звуку"])
			var carried: String = held[me]
			var placement := "Встановити деталь" if _can_install_part(carried,local.position) else ("У кузов" if jeep.loading_spot(local.position) else "Укласти")
			hints.append(["G",placement])
			hints.append(["Q","Кинути"])
		else:
			_aimed_item = _aimed_pickup(local)
			if not _aimed_item.is_empty():
				var label := resources.item_name(_aimed_item)
				hints.append(["F","Підняти " + ("напарника" if label.is_empty() else label)])
			elif local.position.distance_to(jeep.position) < 4.4 and absf(jeep.speed) < 0.8:
				hints.append(["E","Сісти в джип"])
		if not held.has(me) and _slap_target(me) != 0 and hints.is_empty():
			hints.append(["ЛКМ","Ляпас"])
		if not _field_rescues.has(me) and _nearby_patient(me) != 0:
			hints.push_front(["H","Реанімувати"])
		if hints.is_empty() and RouteRescue.nearest_station(plan,local.position) >= 0:
			hints.append(["H","Відпочити"])
	_hud.set_inventory(_inventory_names(me),int(_active_slots.get(me,0)),on_foot and not failed and not finished and not _recording)
	_hud.update_status(float(health.get(me,MAX_HEALTH))/MAX_HEALTH,state.stamina if state else 1.0,on_foot,can_aim,not _aimed_item.is_empty(),hints,delta)
