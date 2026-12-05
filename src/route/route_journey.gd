class_name RouteJourney extends Node3D

const INPUT_TIMEOUT := 0.7
const WALKER_LAYER: int = 64
const PROP_DAMAGE_LAYER: int = 128
const CARRY_COLLISION_MASK: int = 63 | WALKER_LAYER
const HELD_CLEARANCE_MASK: int = 1 | RouteVehicle.BED_LAYER | WALKER_LAYER
## Fallback mass of an explorer whose body definition declares none, in kilograms.
const WALKER_MASS: float = 70.0
## How strongly a landing on a free prop throws whoever stands on its far end.
const LEVER_LAUNCH_BOOST: float = 2.4
const LEVER_LAUNCH_MIN_SPEED: float = 3.0
const LEVER_LAUNCH_MAX_SPEED: float = 14.0
## A loose prop hurts a walker only when it closes on them faster than this at the contact, in m/s.
const PROP_HIT_SPEED: float = 4.0
## Physics layer of loose course props lying in the world (RouteResources, RouteVehicle parts).
const LOOSE_PROP_LAYER: int = 2
## A fall hurts only from this many of the explorer's own heights; shorter drops are harmless.
const FALL_INJURY_HEIGHTS: float = 3.0
## Health lost by a fall of exactly FALL_INJURY_HEIGHTS, and for each height fallen beyond it.
const FALL_DAMAGE_AT_THRESHOLD: float = 20.0
const FALL_DAMAGE_PER_HEIGHT: float = 16.0
## A walker moved further than this in one physics step was placed, not falling: restart the measure.
const FALL_TELEPORT_DISTANCE: float = 2.0
## World width of the talking badge above a teammate, in metres.
const VOICE_MARKER_WIDTH: float = 0.32
## A prop the walker stood on this recently is still their footing, not something hitting them.
const FOOTING_GRACE: float = 0.4
## How far in front of the middle of the head the first-person camera sits, toward the eyes.
const FIRST_PERSON_FORWARD: float = 0.18
const TEST_COMPANION: int = -1
const ALLY_TARGET: String = "ally/"
const MIN_CARRY_REACH: float = -0.22
const MAX_CARRY_REACH: float = 3.85

var plan: RoutePlan
var terrain: RouteTerrain
var jeep: RouteVehicle
var resources: RouteResources
var rescue: RouteRescue
var _last_checkpoint := 0
var seed_value: int
var level_number: int = 1
var driver := 0
const MAX_HEALTH := 160.0
var finished := false
var failed := false
## Seconds after a failed or finished route before the crew is sent back to camp.
const RETURN_DELAY: float = 3.0
var _over_for := 0.0
var settlement_error: String = ""
var _start: Vector3
var _vehicle_spawn: Transform3D
var _finish_zone: CollisionShape3D
var _wet_zones: Node3D
var _checkpoints: Node3D
var _campfires: Node3D
var _recovery_y: float
var _furthest_distance: float = 0.0
## Camps activated on this route (station index -> true); the start camp is not counted.
var _camps := {}
var health := {}
var _stunned := {}
const FIELD_RESCUE_RANGE := 1.85
const CROUCH_REACH: float = 0.40
const SLAP_DURATION: float = 0.40
const SLAP_MOTION_DURATION: float = 0.60
const SLAP_CONTACT_TIME: float = 0.20
var _catch_requests: Dictionary = {}
var _view_fall_speed := 0.0
var _view_slap_reaction := -1.0
var _view_seat_yaw := 0.0
var _view_crouch := 0.0
var _slaps := {}
var _field_rescues := {}
var _rescue_hold_requested: bool = false
var walkers := {}
var _movement := {}
var _remote_grounded := {}
## Seconds each explorer has been off the ground, so a brief lost contact on a bump or
## step keeps the walking pose; a real jump (rising faster than AIR_POSE_RISE) shows at once.
var _air_pose_time := {}
var _view_shift := Vector3.ZERO
const AIR_POSE_DELAY := 0.09
const AIR_POSE_RISE := 1.2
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
var _result_label: Label
var _hud: Control
var _aimed_item := ""
var _aimed_prop_point: Vector3 = Vector3.INF
var _carry_anchors: Dictionary = {}
var _thrown_props: Dictionary = {}
## Thrown bodies in flight: patient -> [thrower, expiry, peers already bowled over].
var _flying_bodies: Dictionary = {}
## Free building props walkers stand on: prop -> {peer: [contact offset from the prop, physics clock]}.
var _standing_on: Dictionary = {}
var _aimed_limb := ""
var _drags := {}
## Host-owned: explorers a gunshot killed, who lie face down with the rear up until revived.
var _shot_deaths: Dictionary = {}
## Seconds each peer has seen a shot body, for the pose's own timing.
var _plant_time: Dictionary = {}
var _handholds: Dictionary = {}
var _pulling: Dictionary = {}
var _drowning: Dictionary = {}
var _prop_actions := {}
const PROP_LIFT_TIME := 0.38
const PROP_THROW_RELEASE := 0.46
const PROP_THROW_TIME := 0.80
const PROP_WINDUP_TIME: float = 0.28
const PROP_CHARGE_TIME: float = 0.75
## Q with a dragged teammate: let go and turn to the body (BODY_TURN_TIME), take it in
## both arms (BODY_BRACE_TIME), turn back with it (BODY_WINDUP_TIME), then charge and throw.
const BODY_TURN_TIME := 0.18
const BODY_BRACE_TIME := 0.38
const BODY_WINDUP_TIME := 0.62
const BODY_THROW_RELEASE := 0.82
const BODY_THROW_TIME := 1.20
const BODY_CHARGE_DELAY := BODY_WINDUP_TIME + 0.08
const BODY_CHARGE_TIME := 0.58
const BODY_GET_UP_TIME: float = 1.04
## Fraction of walking speed while dragging a teammate.
const DRAG_SPEED := 0.62
## Seconds for a helper to haul a hanging friend from the rim to their chest.
const HOIST_TIME: float = 0.95
var _leave_button: Button
var _pause_menu: Control
var _camera: ExpeditionView
var _capture := preload("res://src/route/expedition_camera.gd").new()
var _recording := false
var _mic_listener: AudioListener3D
var _rotation_item := ""
var _carry_angles := Vector3.ZERO
var _carry_reach: float = 0.0
## Mouse travel not yet turned into a 15° step while Ctrl snaps the held item's rotation.
var _turn_remainder: Vector3 = Vector3.ZERO
var _selfie := false
var _pockets := {}
var _active_slots := {}
var _hidden_pocket_items := {}
var _zoom_gear := ""
var _lens_zoom := 1.0
var _rec_label: Label
var _moment_label: Label
var _moment_tween: Tween
## Host: incidents a camera may have caught, id -> [moment kind, physics clock], and how many
## of each moment kind the crew filmed. Moment kinds and their pay are pack content.
var _incidents: Dictionary = {}
var _incident_serial: int = 0
var _moments: Dictionary = {}
var _voice_icon_texture: Texture2D
var _player_tags: Dictionary = {}
var _yaw := 0.0
var _pitch := -0.20
var _camera_is_seated := false
var _object_targets := {}
var _vehicle_target: Array = []
var _snapshot_serial := 0
var _input_sequence := 0
var _route_audio: Node
var _last_impact_audio := -1.0
var _last_part_impact := -1.0

func setup(course: Node3D, run_seed: int, loadout: Dictionary = {}, current_level: int = 1) -> void:
	# Before anything is built: a node placed while interpolation is off keeps its first
	# drawn transform once it is turned on, so static props would show at the origin.
	SmoothMotion.enable(get_tree())
	seed_value = run_seed
	level_number = current_level
	_capture.run = "%d-%d" % [seed_value, level_number]
	add_child(course)
	var start_marker: Marker3D = course.get_node("Start") as Marker3D
	_start = start_marker.position
	_yaw = start_marker.rotation.y
	_finish_zone = course.get_node("Finish/Volume") as CollisionShape3D
	_wet_zones = course.get_node("WetGround") as Node3D
	_checkpoints = course.get_node_or_null("Checkpoints") as Node3D
	_campfires = course.get_node_or_null("Campfires") as Node3D
	_recovery_y = (course.get_node("Recovery") as Marker3D).position.y
	plan = RoutePlan.new(run_seed, _start.y)
	plan.rest_position = (course.get_node("Rest") as Marker3D).position
	terrain = RouteTerrain.new(plan, 0.0)
	add_child(terrain)
	var render: bool = DisplayServer.get_name() != "headless"
	terrain.dress_authored(course.get_node("Jungle") as Node3D, render)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = run_seed
	for slot: Node3D in course.get_node("CourseModules").get_children():
		var variants: Array[Node] = slot.get_children()
		if not variants.is_empty():
			terrain.dress_authored(variants[rng.randi_range(0, variants.size() - 1)] as Node3D, render)
	if render:
		var motes: Node3D = preload("res://src/route/route_canopy_motes.gd").new()
		# The motes follow the camera every frame, not on the physics tick.
		motes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(motes)
	if DisplayServer.get_name() != "headless":
		_route_audio = preload("res://src/route/route_audio.gd").new()
		add_child(_route_audio)
	resources = RouteResources.new(plan, Net.is_server(), 0, 0)
	add_child(resources)
	resources.asset_parts = terrain._asset
	resources.impact_sound.connect(_sound_event)
	rescue = RouteRescue.new()
	add_child(rescue)
	resources.load_course(course.get_node("Supplies") as Node3D)
	var parking: Marker3D = course.get_node_or_null("VehicleSpawn") as Marker3D
	var vehicle_item: String = ""
	if parking:
		_vehicle_spawn = parking.global_transform
		if level_number == int(parking.get_meta("vehicle_level", level_number)):
			vehicle_item = parking.get_meta("vehicle_item", "")
		for id: String in loadout:
			if TeamRules.quantity(loadout[id]) > 0 and Content.definition("item", id).get("use", "") == "vehicle":
				vehicle_item = id
				break
	if not vehicle_item.is_empty() and Content.definition("item", vehicle_item).get("use", "") == "vehicle":
		jeep = RouteVehicle.new()
		add_child(jeep)
		jeep.set_road_pose(_vehicle_spawn.origin, parking.rotation.y, Vector2.ZERO)
	if _route_audio:
		_route_audio.attach(jeep)
	resources.load_equipment(course.get_node("Equipment"), loadout)
	resources.load_checkpoint_supplies(_checkpoints)
	_camera = ExpeditionView.new()
	# The view is placed every rendered frame from the interpolated explorer, so mouse look
	# never waits for the next physics tick.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.current = true
	_camera.far = 270.0
	add_child(_camera)
	_mic_listener = AudioListener3D.new()
	add_child(_mic_listener)
	# Godot makes the first listener of a viewport current on its own. Left that way,
	# every 3D sound and voice was heard from the route start, fading out and then
	# going silent as the crew travelled; only the 2D music stayed audible.
	_mic_listener.clear_current()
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
	SmoothMotion.disable(get_tree())

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	# The HUD lays itself out every frame rather than on the physics tick.
	layer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(layer)
	_hud = preload("res://src/route/route_hud.gd").new()
	layer.add_child(_hud)
	_result_label = UIK.label("", 20, Color("f4ede0"))
	_result_label.position = Vector2(26, 62)
	_result_label.hide()
	layer.add_child(_result_label)
	_rec_label = UIK.label("● REC", 17, Color("ed7869"), true)
	_rec_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_rec_label.offset_left = -94
	_rec_label.offset_top = 26
	_rec_label.hide()
	layer.add_child(_rec_label)
	_moment_label = UIK.label("", 26, UIK.GOLD, true)
	_moment_label.add_theme_font_override("font", UIK.display())
	_moment_label.add_theme_stylebox_override("normal", UIK.shard(UIK.DARK, UIK.GOLD, 2.0, 10.0, Vector2(22, 8)).with_shadow(Color(UIK.GOLD.darkened(0.45), 0.9)))
	_moment_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_moment_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_moment_label.offset_top = 92
	_moment_label.modulate.a = 0.0
	layer.add_child(_moment_label)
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
	var level_title: String = "Джунглі" if level_number == 1 else "Експедиція"
	menu.add_child(UIK.label("Рівень %d · %s" % [level_number, level_title], 18, UIK.MUTED))
	menu.add_child(UIK.button("Продовжити", _toggle_pointer, 320))
	menu.add_child(UIK.button("Налаштування", func(): get_parent().open_panel(preload("res://src/ui/settings_panel.gd").new()), 320))
	if Net.is_server():
		var back := UIK.button("Почати рівень заново" if level_number == 1 else "Повернутися до табору", func(): get_parent().end_journey(), 320)
		back.tooltip_text = "Завершує виїзд на полігон для всієї команди."
		menu.add_child(back)
	var leave := UIK.button("Вийти в головне меню", func(): get_parent().quit_to_menu(), 320)
	if Net.is_server():
		leave.tooltip_text = "Закриває гру для всієї команди."
	menu.add_child(leave)
	if DisplayServer.get_name() != "headless":
		_voice_icon_texture = preload("res://assets/ui/voice_marker.svg")

func _toggle_pointer() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_send_action("throw_cancel")
		_release_rescue_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	_pause_menu.visible = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_rescue_input()

func _spawn_position(slot: int) -> Vector3:
	return _start + Vector3((slot % 3 - 1) * 0.95, 0.18, floori(slot / 3.0) * 0.75)

func _update_roster() -> void:
	var test_companion: bool = _test_companion_enabled()
	if not test_companion and _peers.has(TEST_COMPANION):
		_remove_walker(TEST_COMPANION)
	for peer in Net.players:
		if _peers.has(peer):
			continue
		_spawn_walker(peer, Net.players[peer]["look"], _spawn_position(_peers.size()))
	for peer: int in _peers.keys():
		if peer != TEST_COMPANION and not Net.players.has(peer):
			_remove_walker(peer)
	if test_companion and not _peers.has(TEST_COMPANION):
		var look: Dictionary = CosmeticDB.DEFAULT_LOOK.duplicate()
		look["body"] = "man5"
		look["hat"] = "cap"
		look["bandana"] = "blue"
		look["shirt"] = "yellow"
		_spawn_walker(TEST_COMPANION, CosmeticDB.sanitize(look), _spawn_position(1))

func _test_companion_enabled() -> bool:
	return Net.is_server() and Net.players.size() == 1 and "--test-companion" in OS.get_cmdline_user_args()

func _place_test_companion(at: Vector3) -> void:
	if _test_companion_enabled() and _peers.has(TEST_COMPANION):
		_drop(TEST_COMPANION)
		_release_handhold(TEST_COMPANION)
		_drowning.erase(TEST_COMPANION)
		_inputs.erase(TEST_COMPANION)
		_revive_at(TEST_COMPANION, at + Vector3.UP * 0.12, MAX_HEALTH)

func _aim_test_companion() -> void:
	if not _test_companion_enabled() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var aim: Transform3D = _interaction_view(Net.my_id())
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(aim.origin, aim.origin - aim.basis.z * 14.0, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	var at: Vector3 = hit["position"]
	if normal.y > 0.60 and _peers[Net.my_id()].position.distance_to(at) <= 9.0:
		_place_test_companion(at)

func _spawn_walker(peer: int, look: Dictionary, at: Vector3) -> void:
	var body := CharacterBody3D.new()
	body.floor_max_angle = deg_to_rad(53.0)
	body.collision_layer = WALKER_LAYER
	body.collision_mask = 31 | WALKER_LAYER
	body.floor_snap_length = 0.23
	# Loose props are footing, not moving platforms: a rock knocked about by a landing must not
	# hand its speed to whoever steps off it. The jeep's bed and its cargo still carry riders.
	body.platform_floor_layers = 0xFFFFFFFF ^ LOOSE_PROP_LAYER
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.31
	capsule.height = float(CosmeticDB.get_def("body", look.get("body", "")).get("capsule_height", 1.65))
	body.set_meta("eye_height", capsule.height - 0.20)
	body.set_meta("height", capsule.height)
	body.set_meta("mass", float(CosmeticDB.get_def("body", look.get("body", "")).get("mass", WALKER_MASS)))
	shape.shape = capsule
	shape.position.y = capsule.height * 0.5
	body.add_child(shape)
	if DisplayServer.get_name() != "headless":
		var model := PlayerModel.new(look)
		# The model is posed every rendered frame and rides the body's interpolated motion.
		model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		body.add_child(model)
		body.set_meta("visual", model)
	add_child(body)
	if peer != TEST_COMPANION:
		Voice.anchor(peer, body)
		if _voice_icon_texture:
			var tag := Node3D.new()
			tag.name = "PlayerTag"
			tag.hide()
			add_child(tag)
			var nickname := Label3D.new()
			nickname.name = "Nickname"
			nickname.text = Net.pname(peer)
			nickname.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			nickname.font_size = 44
			nickname.outline_size = 9
			nickname.pixel_size = 0.0033
			nickname.visible = peer != Net.my_id()
			tag.add_child(nickname)
			var marker := Sprite3D.new()
			marker.name = "VoiceMarker"
			marker.texture = _voice_icon_texture
			marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			# the badge spans about 0.32 m whatever resolution its SVG is imported at
			marker.pixel_size = VOICE_MARKER_WIDTH / float(_voice_icon_texture.get_width())
			marker.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			marker.hide()
			tag.add_child(marker)
			_player_tags[peer] = tag
	body.set_meta("look", look)
	body.position = at
	body.set_meta("safe_ground", body.position)
	_peers[peer] = body
	walkers[peer] = true
	_movement[peer] = ExpeditionMovement.new()
	health[peer] = MAX_HEALTH

func _remove_walker(peer: int) -> void:
	_drop(peer)
	for id in _pockets.get(peer,[]):
		_carry_anchors.erase(id)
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
	var tag: Node3D = _player_tags.get(peer)
	if tag:
		tag.queue_free()
		_player_tags.erase(peer)
	_peers[peer].queue_free()
	_peers.erase(peer)
	_release_handhold(peer)
	_drowning.erase(peer)
	walkers.erase(peer)
	_inputs.erase(peer)
	_movement.erase(peer)
	health.erase(peer)
	_shot_deaths.erase(peer)
	_stunned.erase(peer)
	_seat_slots.erase(peer)
	if peer == driver:
		driver = 0

func _update_player_tags() -> void:
	for peer: int in _player_tags:
		var tag: Node3D = _player_tags[peer]
		var marker: Sprite3D = tag.get_node("VoiceMarker")
		var body: CharacterBody3D = _peers[peer]
		var downed: RigidBody3D = rescue.bodies.get(peer)
		marker.visible = Voice.is_speaking(peer) and not Voice.peer_muted(peer)
		tag.visible = (body.visible or downed != null) and (peer != Net.my_id() or marker.visible)
		if not tag.visible:
			continue
		marker.position.y = 0.24 if peer != Net.my_id() else 0.0
		if downed:
			var head: RigidBody3D = RouteRescue.ragdoll(downed).drag_segment("head")
			tag.global_position = (head if head else downed).global_position + Vector3.UP * 0.65
		else:
			var model: PlayerModel = body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
			var head: int = model.rig_bone("head") if model and model._skel else -1
			var at: Vector3 = body.global_position + Vector3.UP * _eye_height(peer)
			if head >= 0:
				at = model._skel.to_global(model._skel.get_bone_global_pose(head).origin)
			tag.global_position = at + Vector3.UP * 0.89

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _camera and _camera.camera_aim:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
			var zoom: float = clampf(_lens_zoom*factor,1.0,_zoom_limit(_zoom_gear))
			if not is_equal_approx(zoom, _lens_zoom):
				Sfx.ui("zoom", -16.0)
			_lens_zoom = zoom
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var peer := Net.my_id()
		_sync_carry_rotation(peer)
		if _can_turn_held(peer):
			var item: RigidBody3D = _held_item(_rotation_item)
			var building: bool = ExpeditionGrip.placeable(item)
			# The wheel always moves the item away (up) or closer (down), even while turning it.
			var direction: float = 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if building:
				var anchor: Variant = _carry_anchors.get(_rotation_item)
				var span: float = ExpeditionGrip.overhead_span(item, _carry_angles, anchor) if anchor is Transform3D else 0.0
				_carry_reach = ExpeditionGrip.held_reach(_carry_reach + direction * 0.09, span)
			else:
				_carry_reach = clampf(_carry_reach + direction * 0.18, MIN_CARRY_REACH, MAX_CARRY_REACH)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_sync_carry_rotation(Net.my_id())
		if _can_turn_held(Net.my_id()):
			_carry_angles = Vector3.ZERO
			_turn_remainder = Vector3.ZERO
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _aim_mode == RouteWeapons.Mode.AIM:
		_fire()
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
		if _local_aim_mode() == RouteWeapons.Mode.SWING:
			_swing = RouteWeapons.clamp_swing(_swing + Vector2(-event.relative.y, -event.relative.x) * 0.0048 * sensitivity)
		if _can_turn_held(peer) and _turning_held():
			# Always the player's axes: the left button tips the item toward or away from the
			# player in the direction they look (up and down only); the right button turns it
			# round the player's up axis.
			var change: Vector2 = event.relative * (0.008 * sensitivity)
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				_turn_held(Vector3(change.y, 0.0, 0.0))
			else:
				_turn_held(Vector3(0.0, change.x, 0.0))
			get_viewport().set_input_as_handled()
			return
		var invert := -1.0 if Settings.get_value("invert_y") else 1.0
		# Looking through a lens slows the view down with the magnification.
		var steady := 1.0 / maxf(_camera.optical_zoom, 1.0) if _camera and _camera.camera_aim else 1.0
		_yaw -= event.relative.x * 0.003 * sensitivity * steady
		_pitch = clampf(_pitch - event.relative.y * 0.0024 * sensitivity * invert * steady, -1.05, 0.47)
	if event is InputEventKey and event.physical_keycode == KEY_Q and not event.echo:
		_send_action("throw" if event.pressed else "throw_release")
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.physical_keycode == KEY_F and not event.echo:
		if not event.pressed:
			_release_rescue_input()
		elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var peer: int = Net.my_id()
			if _field_rescues.has(peer) or (_held_behavior(peer) == "medkit" and _nearby_patient(peer) != 0):
				_rescue_hold_requested = true
				_send_action("rescue_start")
			else:
				_send_action("carry")
		get_viewport().set_input_as_handled()
		return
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
				if _predicting and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					_movement[Net.my_id()].queued_jump = 0.10
				_send_action("jump")
			KEY_E:
				_send_action("seat")
			KEY_F5:
				if _camera:
					var view_names: Array[String] = ["Комбінований вид", "Від першої особи", "Від третьої особи", "Вид спереду"]
					_hud.show_camera_mode(view_names[_camera.cycle_view()])
					get_viewport().set_input_as_handled()
			KEY_F7:
				_aim_test_companion()
			KEY_F8:
				if _test_companion_enabled():
					command(TEST_COMPANION, "jump")
			KEY_G:
				_send_action("place")
			KEY_R:
				if not RouteWeapons.firearm(RouteWeapons.kind(_held_item(held.get(Net.my_id(), "")))).is_empty():
					_start_local_reload()
			KEY_H:
				_send_action("rest")
			KEY_T:
				_send_action("recover_materials")
			KEY_X:
				_send_action("shift_up")
			KEY_Z:
				_send_action("shift_down")

## Either mouse button held down turns a rotatable item instead of the view.
func _turning_held() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

## Turn around the hold point about the player's axes, however the item lies: up for
## turning, right for tipping toward or away. Ctrl turns in 15° steps.
func _turn_held(turn: Vector3) -> void:
	var snapping: bool = Input.is_physical_key_pressed(KEY_CTRL)
	if snapping:
		var step: float = deg_to_rad(15.0)
		_turn_remainder += turn
		# Whole steps only, toward zero, so a slow drag still advances one step at a time.
		turn = Vector3(float(int(_turn_remainder.x / step)), float(int(_turn_remainder.y / step)), float(int(_turn_remainder.z / step))) * step
		_turn_remainder -= turn
	else:
		_turn_remainder = Vector3.ZERO
	# The held pose is facing * angles * grip, so a turn applied before the angles is in the
	# player's frame.
	var turned: Basis = Basis(Vector3.UP, turn.y) * Basis(Vector3.RIGHT, turn.x)
	_carry_angles = (turned * Basis.from_euler(_carry_angles)).orthonormalized().get_euler()

func _can_turn_held(peer: int) -> bool:
	if _rotation_item.is_empty() or _holds_camera(peer):
		return false
	return RouteWeapons.can_rotate(_held_item(_rotation_item), _rotation_item)

# ---------------------------------------------------------------- weapons and binoculars
## Local hold mode: LMB with a blade swings it, RMB with a gun aims, LMB with binoculars looks.
var _aim_mode := 0
var _swing := RouteWeapons.SWING_REST
var _raise := 0.0
var _raises := {}
var _next_shot := {}
var _optic_hidden: RigidBody3D
var _melee_visual: Node3D
var _melee_kick: float = 0.0
## Per peer, the held model shifted this frame so that player's arms reach its grips.
var _fitted_visuals := {}

func _local_aim_mode() -> int:
	var me := Net.my_id()
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not walkers.get(me, false) or _seat_steps.has(me) or not held.has(me) or _drags.has(me):
		return RouteWeapons.Mode.NONE
	if not _prop_actions.get(me, []).is_empty():
		return RouteWeapons.Mode.NONE
	var mode := RouteWeapons.mode_for(RouteWeapons.kind(_held_item(held[me])))
	match mode:
		RouteWeapons.Mode.SWING, RouteWeapons.Mode.LOOK:
			return mode if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else RouteWeapons.Mode.NONE
		RouteWeapons.Mode.AIM:
			return mode if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else RouteWeapons.Mode.NONE
	return RouteWeapons.Mode.NONE

func _update_aim(delta: float) -> void:
	_aim_mode = _local_aim_mode()
	var swing_return: float = 6.0 if _aim_mode == RouteWeapons.Mode.SWING else 11.0
	_swing = _swing.lerp(RouteWeapons.SWING_REST, 1.0 - exp(-delta * swing_return))
	var raising := _aim_mode in [RouteWeapons.Mode.AIM, RouteWeapons.Mode.LOOK, RouteWeapons.Mode.SWING]
	_raise = move_toward(_raise, 1.0 if raising else 0.0, delta / RouteWeapons.RAISE_TIME)

## Host: the pose of a held weapon or binoculars from that player's latest input.
func _weapon_pose(peer: int, body: CharacterBody3D, item: RigidBody3D, delta: float) -> Transform3D:
	var input: Array = _inputs.get(peer, [])
	var mode: int = int(input[8]) if input.size() > 8 and _physics_clock - float(input[2]) <= INPUT_TIMEOUT else RouteWeapons.Mode.NONE
	var look := Vector2(float(input[1]) if input.size() > 1 else body.rotation.y, float(input[9]) if input.size() > 9 else 0.0)
	var swing: Vector2 = input[10] if input.size() > 10 else RouteWeapons.SWING_REST
	var raise := move_toward(float(_raises.get(peer, 0.0)), 1.0 if mode in [RouteWeapons.Mode.AIM, RouteWeapons.Mode.LOOK, RouteWeapons.Mode.SWING] else 0.0, delta / RouteWeapons.RAISE_TIME)
	_raises[peer] = raise
	return RouteWeapons.held_pose(body.global_transform, item, _eye_height(peer), look, swing, raise)

func _eye_height(peer: int) -> float:
	var body: CharacterBody3D = _peers[peer]
	var crouched: bool = _movement.has(peer) and _movement[peer].crouching
	return float(body.get_meta("eye_height", 1.45)) - (0.42 if crouched else 0.0)

## The local player's view of the gun in hand: item id, rounds left, and the local clock
## (seconds) at which a running reload ends or the next shot is allowed. The host corrects it.
var _gun_id := ""
var _gun_rounds := 0
var _gun_reload_end := 0.0
var _gun_ready_at := 0.0

## Local: keep the ammo counter about the gun currently in hand.
func _update_gun_hud() -> void:
	var id: String = held.get(Net.my_id(), "")
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_held_item(id)))
	if spec.is_empty():
		_hud.set_ammo(-1, 0, 0.0)
		return
	if id != _gun_id:
		_gun_id = id
		_gun_rounds = int(spec["rounds"])
		_gun_reload_end = 0.0
		# Someone else may have fired this gun; the host answers with its magazine.
		_send_action("gun_state")
	var now := _local_clock()
	if _gun_reload_end > 0.0 and now >= _gun_reload_end:
		_gun_reload_end = 0.0
		_gun_rounds = int(spec["rounds"])
	var progress := 1.0 - (_gun_reload_end - now) / float(spec["reload"]) if _gun_reload_end > 0.0 else -1.0
	_hud.set_ammo(_gun_rounds, int(spec["rounds"]), progress)

func _start_local_reload() -> void:
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_held_item(_gun_id)))
	if spec.is_empty() or _gun_reload_end > 0.0 or _gun_rounds >= int(spec["rounds"]):
		return
	_gun_reload_end = _local_clock() + float(spec["reload"])
	_send_action("reload")
	Sfx.ui(String(spec["reload_sound"]), -8.0)

func _fire() -> void:
	var item := _held_item(held.get(Net.my_id(), ""))
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(item))
	if spec.is_empty() or _raise < 0.85:
		return
	var now := _local_clock()
	# No kick while the gun cannot fire: between shots, while reloading or when empty.
	if now < _gun_ready_at or _gun_reload_end > 0.0:
		return
	if _gun_rounds <= 0:
		Sfx.ui("dry_fire", -6.0)
		_start_local_reload()
		return
	_gun_rounds -= 1
	_gun_ready_at = now + float(spec["cooldown"])
	if _gun_rounds == 0:
		_gun_reload_end = now + float(spec["cooldown"]) + float(spec["reload"])
		get_tree().create_timer(float(spec["cooldown"])).timeout.connect(Sfx.ui.bind(String(spec["reload_sound"]), -8.0))
	_send_action("shoot")
	if _camera:
		_camera.impact(float(spec["kick"]) * 3.0)
	_pitch = clampf(_pitch + float(spec["kick"]), -1.05, 0.47)

## Host: a shot along the shooter's view. Explorers are not physics bodies, so the
## bullet is tested against their capsules and against the world separately.
func _shoot(peer: int, look: Vector2) -> void:
	var item := _held_item(held.get(peer, ""))
	var item_kind := RouteWeapons.kind(item)
	var spec: Dictionary = RouteWeapons.firearm(item_kind)
	if spec.is_empty() or float(_raises.get(peer, 0.0)) < 0.6:
		return
	var id: String = held[peer]
	var rounds := _magazine(id, spec)
	if _physics_clock < float(_next_shot.get(peer, 0.0)) or rounds <= 0:
		_send_gun_state(peer, id)
		return
	_next_shot[peer] = _physics_clock + float(spec["cooldown"])
	rounds -= 1
	_magazines[id] = [rounds, _physics_clock + float(spec["cooldown"]) + float(spec["reload"]) if rounds == 0 else 0.0]
	var body: CharacterBody3D = _peers[peer]
	var eye := body.global_position + Vector3.UP * _eye_height(peer)
	var muzzle := item.to_global(Vector3(0, 0, -ExpeditionGrip.dimensions(item).z * 0.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([peer, _physics_clock])
	var ends: Array = []
	var hits: Dictionary = {}
	for pellet in int(spec["pellets"]):
		var spread := float(spec["spread"])
		var direction := (Basis(Vector3.UP, look.x + rng.randfn(0.0, spread)) * Basis(Vector3.RIGHT, look.y + rng.randfn(0.0, spread))) * Vector3.FORWARD
		ends.append(_trace_shot(peer, eye, direction, float(spec["range"]), float(spec["damage"]), item, hits))
	# Pellets of one blast land as one hit, so a close shotgun blast knocks a person over.
	for victim: int in hits:
		var hit: Array = hits[victim]
		_hurt(victim, hit[0], (hit[1] as Vector3).limit_length(8.0) + Vector3.UP * 0.8, float(hit[0]) >= 50.0, "shot")
	var flare := bool(spec.get("flare", false))
	_shot_effect(seed_value, item_kind, muzzle, ends, flare)
	if Net.players.size() > 1:
		_shot_effect.rpc(seed_value, item_kind, muzzle, ends, flare)

## Host: rounds and reload end (physics clock, 0 = none) per gun item id. Guns start full.
var _magazines := {}

func _magazine(id: String, spec: Dictionary) -> int:
	var state: Array = _magazines.get(id, [int(spec["rounds"]), 0.0])
	if float(state[1]) > 0.0 and _physics_clock >= float(state[1]):
		state = [int(spec["rounds"]), 0.0]
		_magazines[id] = state
	return -1 if float(state[1]) > 0.0 else int(state[0])

func _reload(peer: int) -> void:
	var id: String = held.get(peer, "")
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_held_item(id)))
	if spec.is_empty():
		return
	var rounds := _magazine(id, spec)
	if rounds >= 0 and rounds < int(spec["rounds"]):
		_magazines[id] = [rounds, _physics_clock + float(spec["reload"])]
	_send_gun_state(peer, id)

func _send_gun_state(peer: int, id: String) -> void:
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_held_item(id)))
	if spec.is_empty():
		return
	var rounds := _magazine(id, spec)
	var state: Array = _magazines.get(id, [int(spec["rounds"]), 0.0])
	var remaining := maxf(float(state[1]) - _physics_clock, 0.0) if rounds < 0 else 0.0
	var ready := maxf(float(_next_shot.get(peer, 0.0)) - _physics_clock, 0.0)
	if peer == Net.my_id():
		_gun_state(seed_value, id, maxi(rounds, 0), remaining, ready)
	else:
		_gun_state.rpc_id(peer, seed_value, id, maxi(rounds, 0), remaining, ready)

@rpc("authority", "call_remote", "reliable")
func _gun_state(token: int, id: String, rounds: int, reload_left: float, ready_in: float) -> void:
	if token != seed_value:
		return
	var now := _local_clock()
	_gun_id = id
	_gun_rounds = rounds
	_gun_reload_end = now + reload_left if reload_left > 0.0 else 0.0
	_gun_ready_at = maxf(_gun_ready_at, now + ready_in)

func _trace_shot(shooter: int, eye: Vector3, direction: Vector3, reach: float, damage: float, gun: RigidBody3D, hits: Dictionary) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(eye, eye + direction * reach, 1 | 2 | 16 | 32, [gun.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var distance := reach if hit.is_empty() else eye.distance_to(hit["position"])
	var victim := 0
	for peer: int in _peers:
		if peer == shooter or not walkers.get(peer, false) or _seat_steps.has(peer):
			continue
		var other: CharacterBody3D = _peers[peer]
		var feet := other.global_position + Vector3.UP * 0.25
		var head := other.global_position + Vector3.UP * float(other.get_meta("eye_height", 1.45))
		var closest := Geometry3D.get_closest_points_between_segments(eye, eye + direction * distance, feet, head)
		if closest[0].distance_to(closest[1]) < 0.33:
			distance = eye.distance_to(closest[0])
			victim = peer
	var end := eye + direction * distance
	if victim != 0:
		var tally: Array = hits.get(victim, [0.0, Vector3.ZERO])
		hits[victim] = [float(tally[0]) + damage, (tally[1] as Vector3) + direction * clampf(damage * 0.09, 1.2, 7.0)]
		_sound_event("hit", end, -6.0)
	elif not hit.is_empty():
		var prop := hit.get("collider") as RigidBody3D
		if prop and not prop.freeze:
			prop.apply_impulse(direction * clampf(damage * 0.12, 1.5, 9.0), end - prop.global_position)
	return end

@rpc("authority", "call_remote", "unreliable", 5)
func _shot_effect(token: int, item_kind: String, muzzle: Vector3, ends: Array, flare: bool) -> void:
	if token != seed_value or DisplayServer.get_name() == "headless":
		return
	var spec: Dictionary = RouteWeapons.firearm(item_kind)
	Sfx.play_at(String(spec.get("sound", "gunshot")), muzzle, -6.0 if spec.get("flare", false) else -2.0, 1.0, _route_audio, 140.0)
	var flash := OmniLight3D.new()
	flash.light_color = Color("ffd38a") if not flare else Color("ff5a3c")
	flash.light_energy = 6.0
	flash.omni_range = 4.5
	add_child(flash)
	flash.global_position = muzzle
	create_tween().tween_property(flash, "light_energy", 0.0, 0.09).finished.connect(flash.queue_free)
	for end: Vector3 in ends:
		var tracer := MeshInstance3D.new()
		var line := CylinderMesh.new()
		var length := muzzle.distance_to(end)
		line.top_radius = 0.012 if not flare else 0.04
		line.bottom_radius = line.top_radius
		line.height = maxf(length, 0.01)
		tracer.mesh = line
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1.0, 0.86, 0.55, 0.55) if not flare else Color(1.0, 0.35, 0.22, 0.85)
		tracer.material_override = material
		add_child(tracer)
		if length > 0.02:
			var axis := (end - muzzle) / length
			var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
			tracer.global_transform = Transform3D(Basis(side, axis, side.cross(axis)), muzzle.lerp(end, 0.5))
		create_tween().tween_property(material, "albedo_color:a", 0.0, 0.12 if not flare else 0.5).finished.connect(tracer.queue_free)
		if flare:
			_light_flare(end - (end - muzzle).normalized() * 0.2)
		else:
			var puff := MeshInstance3D.new()
			var ball := SphereMesh.new()
			ball.radius = 0.07
			ball.height = 0.14
			puff.mesh = ball
			var dust := StandardMaterial3D.new()
			dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dust.albedo_color = Color(0.82, 0.78, 0.66, 0.8)
			puff.material_override = dust
			add_child(puff)
			puff.global_position = end
			var fade := create_tween().set_parallel()
			fade.tween_property(puff, "scale", Vector3.ONE * 3.0, 0.45)
			fade.tween_property(dust, "albedo_color:a", 0.0, 0.45)
			fade.chain().tween_callback(puff.queue_free)

func _light_flare(at: Vector3) -> void:
	var flare := Node3D.new()
	add_child(flare)
	flare.global_position = at
	var light := OmniLight3D.new()
	light.light_color = Color("ff4a2e")
	light.light_energy = 3.5
	light.omni_range = 16.0
	flare.add_child(light)
	var glow := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.06
	ball.height = 0.12
	glow.mesh = ball
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("ffd0b8")
	material.emission_enabled = true
	material.emission = Color("ff5a3c")
	material.emission_energy_multiplier = 6.0
	glow.material_override = material
	flare.add_child(glow)
	var burn := create_tween()
	burn.tween_interval(8.5)
	burn.tween_property(light, "light_energy", 0.0, 1.5)
	burn.tween_callback(flare.queue_free)

func _release_rescue_input() -> void:
	if _rescue_hold_requested:
		_rescue_hold_requested = false
		_send_action("rescue_cancel")

func _interaction_view(peer: int) -> Transform3D:
	var player: CharacterBody3D = _peers.get(peer)
	if _camera.view_mode == ExpeditionView.ViewMode.FRONT and player:
		var aim: Basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
		var eye: Vector3 = player.global_position + Vector3.UP * _eye_height(peer)
		return Transform3D(aim, eye)
	return _camera.get_camera_transform()

func _throw_cursor_target(peer: int) -> Vector3:
	var aim: Transform3D = _interaction_view(peer)
	var end: Vector3 = aim.origin - aim.basis.z * 35.0
	var exclude: Array[RID] = []
	var player: CharacterBody3D = _peers.get(peer)
	if player:
		exclude.append(player.get_rid())
	var item: RigidBody3D = _held_item(held.get(peer, ""))
	if item:
		exclude.append(item.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(aim.origin, end, CARRY_COLLISION_MASK | PROP_DAMAGE_LAYER, exclude)
	return get_world_3d().direct_space_state.intersect_ray(ray).get("position", end)

static func _parse_aim_point(value: String) -> Vector3:
	var coords: PackedStringArray = value.split(",")
	if coords.size() == 3 and coords[0].is_valid_float() and coords[1].is_valid_float() and coords[2].is_valid_float():
		return Vector3(float(coords[0]), float(coords[1]), float(coords[2]))
	return Vector3.INF

func _send_action(action: String) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and action not in ["gun_state", "rescue_cancel"]:
		return
	if action == "carry" and ExpeditionGrip.placeable(_held_item(held.get(Net.my_id(), ""))):
		action = "place"
	var target := _aimed_item if action == "carry" else ""
	if action == "carry" and not _aimed_limb.is_empty():
		target += "|" + _aimed_limb
	elif action == "carry" and _aimed_prop_point.is_finite():
		target += "|%f,%f,%f" % [_aimed_prop_point.x, _aimed_prop_point.y, _aimed_prop_point.z]
	if action == "slap":
		target = str(_slap_target(Net.my_id()))
	elif action == "place":
		_sync_carry_rotation(Net.my_id())
		target = "%f,%f,%f,%f,%f" % [_carry_angles.x, _carry_angles.y, _carry_angles.z, _carry_reach, wrapf(_yaw, -PI, PI)]
	elif action == "throw_release":
		var peer: int = Net.my_id()
		var cursor: Vector3 = _throw_cursor_target(peer)
		target = "%f|%f,%f,%f" % [wrapf(_yaw, -PI, PI), cursor.x, cursor.y, cursor.z]
	elif action == "throw":
		target = str(wrapf(_yaw, -PI, PI))
	elif action == "shoot":
		target = "%f,%f" % [wrapf(_yaw, -PI, PI), _pitch]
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
	if action == "rescue_cancel":
		_cancel_field_rescue(peer)
		return
	var body: CharacterBody3D = _peers[peer]
	var on_foot := bool(walkers.get(peer, false))
	if failed or rescue.down(peer):
		return
	if _prop_actions.get(peer, [""])[0] == "get_up" or _field_rescues.has(peer):
		return
	match action:
		"shoot":
			var parts := String(aimed).split(",") if aimed != null else PackedStringArray()
			if on_foot and held.has(peer) and parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
				_shoot(peer, Vector2(wrapf(float(parts[0]), -PI, PI), clampf(float(parts[1]), -1.1, 0.6)))
		"reload":
			if held.has(peer):
				_reload(peer)
		"gun_state":
			if held.has(peer):
				_send_gun_state(peer, held[peer])
		"slap":
			if on_foot and not held.has(peer) and not _field_rescues.has(peer):
				_start_slap(peer,int(String(aimed)) if aimed != null else 0)
		"slot_0", "slot_1", "slot_2":
			if on_foot and not _seat_steps.has(peer) and not _field_rescues.has(peer):
				_select_slot(peer,int(action.right(1)))
		"shift_up", "shift_down":
			if jeep and driver == peer:
				jeep.gear = clampi(jeep.gear + (1 if action == "shift_up" else -1), -1, 3)
		"jump":
			if on_foot:
				_movement[peer].queued_jump = 0.10
		"rescue_start":
			if on_foot and not finished and _held_behavior(peer) == "medkit":
				var patient: int = _nearby_patient(peer)
				if patient != 0:
					_field_rescues[peer] = [patient, 0.0, held[peer]]
					_sync_pocket_visibility()
		"rest":
			if not on_foot:
				return
			var station: int = _station_at(body.position)
			if station >= 0:
				_last_checkpoint = station
				if station > 0:
					_camps[station] = true
				_movement[peer].stamina = 1.0
				_movement[peer].exhausted = false
		"carry":
			if not on_foot:
				return
			if _handholds.has(peer) or peer in _handholds.values():
				_release_handhold(peer)
				return
			if held.has(peer):
				var holding: RigidBody3D = _held_item(held[peer])
				if ExpeditionGrip.placeable(holding):
					_place_free(peer, holding, null)
				else:
					_drop(peer)
				return
			var selection := _find_carryable(body.position + Vector3.UP * 0.7) if aimed == null else String(aimed)
			var id := selection.get_slice("|", 0)
			if id.begins_with(ALLY_TARGET):
				var ally: int = int(id.trim_prefix(ALLY_TARGET))
				if not _try_ally_grab(peer, ally) and _ledge_candidate(peer, ally):
					_catch_requests[peer] = [ally, _physics_clock + 0.24]
				return
			if id.begins_with(RouteRescue.PREFIX):
				_start_drag(peer, id, selection.get_slice("|", 1))
				return
			if _pickable(id, body) and (aimed == null or _has_pickup_reach(id, body)):
				var item := _held_item(id)
				var building: bool = ExpeditionGrip.placeable(item)
				if building:
					var sample: Array = _inputs.get(peer, [])
					var yaw: float = float(sample[1]) if sample.size() > 1 else body.rotation.y
					var pitch: float = float(sample[9]) if sample.size() > 9 else 0.0
					var facing := Transform3D(Basis(Vector3.UP, yaw), body.global_position)
					var point: Vector3 = _parse_aim_point(selection.get_slice("|", 1))
					var anchor: Transform3D = ExpeditionGrip.pickup_anchor(facing, item, point)
					var desired: Transform3D = ExpeditionGrip.placement_pose(facing, item, Vector3.ZERO, 0.0, _eye_height(peer), pitch, anchor)
					var target: Variant = ExpeditionGrip.constrain_placement(item, desired, facing, anchor.origin, body, HELD_CLEARANCE_MASK, 0.0, true)
					if target == null:
						return
					anchor.basis = facing.basis.inverse() * (target as Transform3D).basis
					_carry_anchors[id] = anchor
					item.global_transform = target
				item.linear_velocity = Vector3.ZERO
				item.angular_velocity = Vector3.ZERO
				item.freeze = true
				item.collision_layer = 0
				held[peer] = id
				_sound_event("grab", item.global_position, -20.0)
				if not building:
					_prop_actions[peer] = ["lift", 0.0, id, item.global_transform]
		"place":
			if on_foot and _drags.has(peer):
				_drop(peer)
				return
			if not on_foot or not held.has(peer):
				return
			if _drags.has(peer):
				return
			var id: String = held[peer]
			if _can_install_part(id,body.position):
				held.erase(peer)
				_remove_vehicle_part(id.trim_prefix("jeep/"))
				_sound_event("metal_hit",body.position,-16.0)
				return
			var item: RigidBody3D = _held_item(id)
			if item:
				_place_free(peer, item, aimed)
		"throw":
			if _handholds.has(peer):
				_scoop_ally(peer)
				return
			if on_foot and held.has(peer):
				var pending: Array = _prop_actions.get(peer, [])
				if pending.is_empty() or pending[0] == "lift":
					var limb := _dragged_limb(peer)
					if limb:
						var patient := rescue.body_for(held[peer])
						var chest: RigidBody3D = RouteRescue.ragdoll(patient).drag_segment("chest") if patient else null
						var toward := ((chest if chest else limb).global_position - body.global_position) * Vector3(1, 0, 1)
						var face := atan2(-toward.x, -toward.z) if toward.length_squared() > 0.01 else body.rotation.y
						_prop_actions[peer] = ["body_windup", 0.0, held[peer], face, body.rotation.y]
					else:
						_prop_actions[peer] = ["prop_windup", 0.0, held[peer]]
		"throw_release":
			var windup: Array = _prop_actions.get(peer, [])
			var input: String = String(aimed) if aimed != null else ""
			var heading: String = input.get_slice("|", 0)
			var yaw: float = float(heading) if heading.is_valid_float() else body.rotation.y
			if not is_finite(yaw):
				yaw = body.rotation.y
			if on_foot and not windup.is_empty() and windup[0] == "body_windup" and _drags.has(peer):
				# [kind, time, id, aim yaw, face yaw, power, start yaw]
				_prop_actions[peer] = ["body_throw", minf(float(windup[1]), BODY_WINDUP_TIME), windup[2], wrapf(yaw, -PI, PI), windup[3], _body_throw_power(float(windup[1])), windup[4]]
			elif on_foot and not windup.is_empty() and windup[0] == "prop_windup" and held.get(peer) == windup[2]:
				var cursor: Vector3 = _parse_aim_point(input.get_slice("|", 1))
				_prop_actions[peer] = ["throw", minf(float(windup[1]), PROP_WINDUP_TIME), windup[2], wrapf(yaw, -PI, PI), _prop_throw_power(float(windup[1])), cursor]
		"throw_cancel":
			var windup: Array = _prop_actions.get(peer, [])
			if not windup.is_empty() and windup[0] in ["body_windup", "prop_windup"]:
				_prop_actions.erase(peer)
		"seat":
			var fire: Marker3D = _campfire_at(body.position) if on_foot else null
			if not fire or rescue.lost.is_empty():
				if jeep:
					_change_seat(peer, body)
				return
			# Teammates whose bodies were lost walk back out of the camp beside the fire.
			var lost: Array = rescue.lost.keys()
			for index: int in lost.size():
				var angle: float = TAU * float(index) / float(lost.size()) + 0.6
				var spot: Vector3 = fire.global_position + Vector3(cos(angle), 0.0, sin(angle)) * float(fire.get_meta("revive_distance", 1.4))
				_revive_at(lost[index], _walking_point(spot), MAX_HEALTH * float(fire.get_meta("revive_health", 0.42)))

		"recover_materials":
			if not jeep:
				return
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
	for slot: int in RouteVehicle.SEAT_ORDER:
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

func _crash(travel := Vector3.ZERO) -> void:
	var severe := jeep.impact.length()
	if severe >= 3.0 and _physics_clock - _last_part_impact > 0.22:
		_last_part_impact = _physics_clock
		for id in jeep.damage_parts(jeep.impact):
			_spawn_vehicle_part(id,true,travel)
	if severe > 1.15 and _physics_clock - _last_impact_audio > 0.20:
		_last_impact_audio = _physics_clock
		var strength := clampf(severe * 0.14, 0.16, 1.0)
		_vehicle_camera_impact(seed_value, jeep.position, strength)
		if Net.players.size() > 1:
			_vehicle_camera_impact.rpc(seed_value, jeep.position, strength)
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
		var downed := _hurt(peer, 20.0 + severe * 4.0, launch, true, "jeep")
		if downed:
			downed.angular_velocity = launch.cross(Vector3.UP) * 0.65

@rpc("authority", "call_remote", "unreliable", 5)
func _vehicle_camera_impact(token: int, at: Vector3, strength: float) -> void:
	if token != seed_value or not _camera:
		return
	var distance := _camera.global_position.distance_to(at)
	var proximity := 1.0 if _seat_slots.has(Net.my_id()) else 0.60 * (1.0 - smoothstep(1.5, 8.0, distance))
	if proximity > 0.0:
		_camera.impact(strength * proximity)

func _can_install_part(item: String, where: Vector3) -> bool:
	if not jeep or not item.begins_with("jeep/") or absf(jeep.speed) > 0.5:
		return false
	var id := item.trim_prefix("jeep/")
	return id in jeep.missing_parts and where.distance_to(jeep.part_mount(id)) <= 2.25

func _spawn_vehicle_part(id: String, authority: bool, travel := Vector3.ZERO) -> void:
	var key := "jeep/" + id
	if resources.active.has(key):
		return
	var body := jeep.make_loose_part(id,authority)
	resources.add_child(body)
	jeep.release_part(body, id, jeep.impact, travel)
	if authority and id.begins_with("wheel_"):
		body.set_meta("previous_wheel_position", body.global_position)
		body.set_meta("previous_wheel_velocity", body.linear_velocity)
	resources.active[key] = body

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
		if id.begins_with("wheel_"):
			_check_loose_wheel(item)
		if item.position.y < _recovery_y or item.position.distance_to(jeep.position) > 100.0:
			var side := signf(jeep.part_mount(id).x-jeep.position.x)
			item.position = _walking_point(jeep.to_global(Vector3(2.5*side,0.0,1.2)))+Vector3.UP*0.4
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
	for peer: int in _peers:
		if not walkers.get(peer, false) or _seat_steps.has(peer):
			continue
		var player: CharacterBody3D = _peers[peer]
		if RouteVehicle.wheel_crosses_player(start, end, player.global_position, float(player.get_meta("eye_height", 1.45)) * 0.60):
			var downed := _hurt(peer, clampf(velocity.length() * 4.8, 20.0, 80.0),
				velocity.limit_length(10.0) * 0.63 + Vector3.UP * 0.8, true, "jeep")
			if downed:
				wheel.linear_velocity *= 0.54
				wheel.set_meta("previous_wheel_velocity", wheel.linear_velocity)
			return

func _select_slot(peer: int, index: int) -> void:
	var selected := int(_active_slots.get(peer,0))
	var current: String = held.get(peer,"")
	if selected == index or current.begins_with(RouteRescue.PREFIX) or current.begins_with("course/"):
		return
	_prop_actions.erase(peer)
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
	for attempt: Array in _field_rescues.values():
		hidden[attempt[2]] = true
	for id in _hidden_pocket_items:
		if id not in hidden and resources.active.has(id) and not resources.equipment_spent(id):
			resources.active[id].show()
	for id in hidden:
		if resources.active.has(id):
			resources.active[id].hide()
	_hidden_pocket_items = hidden

## Item kinds a player has stowed in the inventory slots they are not holding.
func _stowed_kinds(peer: int) -> Array:
	var kinds: Array = []
	var slots: Array = _pockets.get(peer, [])
	var active := int(_active_slots.get(peer, 0))
	for index in slots.size():
		var id: String = slots[index]
		if index == active or id.is_empty() or id.begins_with(RouteRescue.PREFIX):
			continue
		var item := _held_item(id)
		if item:
			kinds.append(RouteWeapons.kind(item))
	return kinds

## Item kinds in the three slots, the active one being whatever is in the hands.
func _inventory_kinds(peer: int) -> PackedStringArray:
	var kinds := PackedStringArray(["", "", ""])
	var slots: Array = _pockets.get(peer, ["", "", ""])
	for index in kinds.size():
		var id: String = held.get(peer, "") if index == int(_active_slots.get(peer, 0)) else slots[index]
		var item := _held_item(id) if not id.is_empty() and not id.begins_with(RouteRescue.PREFIX) else null
		kinds[index] = RouteWeapons.kind(item) if item else ""
	return kinds

func _inventory_names(peer: int) -> PackedStringArray:
	var labels := PackedStringArray(["","",""])
	var slots: Array = _pockets.get(peer,["","",""])
	for index in labels.size():
		var id: String = held.get(peer,"") if index == int(_active_slots.get(peer,0)) else slots[index]
		labels[index] = "Напарник" if id.begins_with(RouteRescue.PREFIX) else resources.item_name(id)
	return labels

func _place_free(peer: int, item: RigidBody3D, aimed: Variant) -> void:
	var target: Transform3D = item.global_transform
	var building: bool = ExpeditionGrip.placeable(item)
	if not building and RouteWeapons.can_rotate(item, held[peer]) and aimed is String:
		var pose: PackedStringArray = String(aimed).split(",")
		if pose.size() != 5:
			return
		for field: String in pose:
			if not field.is_valid_float() or not is_finite(float(field)):
				return
		var angles: Vector3 = Vector3(float(pose[0]), float(pose[1]), float(pose[2])).clamp(-Vector3.ONE * PI, Vector3.ONE * PI)
		var reach: float = clampf(float(pose[3]), MIN_CARRY_REACH, MAX_CARRY_REACH)
		var facing: Transform3D = Transform3D(Basis(Vector3.UP, wrapf(float(pose[4]), -PI, PI)), _peers[peer].global_position)
		target = ExpeditionGrip.constrain_carry(item, ExpeditionGrip.carry_pose(facing, item, angles, reach, _eye_height(peer)), _peers[peer], HELD_CLEARANCE_MASK)
	var shapes: Array[CollisionShape3D] = ExpeditionGrip.colliders(item)
	if shapes.is_empty():
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mask: int = CARRY_COLLISION_MASK if building else 31 | WALKER_LAYER
	var query: PhysicsShapeQueryParameters3D = ExpeditionGrip.shape_query(mask, [item.get_rid()])
	var settle: bool = building
	if not building and not RouteWeapons.can_rotate(item, held[peer]):
		# Weapons and gear are held against the body, so their hand pose always overlaps
		# the holder. They are set down crosswise just in front of the feet instead.
		target = _set_down_pose(_peers[peer], item)
		settle = true
		if not ExpeditionGrip.fits(space, shapes, query, target):
			_drop(peer)
			_place_sound(item)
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
			var holder: CharacterBody3D = _peers[peer]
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
			# No room where the item is held: lay it down in front of the feet instead,
			# and if even that is blocked, let go of it rather than ignore the key.
			var floor_pose: Transform3D = _set_down_pose(_peers[peer], item)
			if ExpeditionGrip.fits(space, shapes, query, floor_pose):
				target = floor_pose
				settle = true
			else:
				_drop(peer)
				_place_sound(item)
				return
	if settle:
		var distance: float = 1.62 if building else 1.08
		var support: float = ExpeditionGrip.sweep(space, shapes, query, target, Vector3.DOWN * distance)
		if support < 1.0:
			target.origin.y -= maxf(0.0, support * distance - 0.018)
	item.global_transform = target
	item.angular_velocity = Vector3.ZERO
	_drop(peer)
	_place_sound(item)

## Host: the sound of an item being set down, from its material or the default.
func _place_sound(item: RigidBody3D) -> void:
	var kind: String = RouteWeapons.kind(item)
	var material: Dictionary = RouteResources.MATERIALS.get(kind, {})
	_sound_event(String(material.get("place", "place")), item.global_position, -12.0)

## Where a held weapon or piece of gear is laid down: lengthwise across the holder's path,
## just past their toes, flat on its side, so it never starts inside the holder.
func _set_down_pose(player: CharacterBody3D, item: RigidBody3D) -> Transform3D:
	var size: Vector3 = ExpeditionGrip.dimensions(item)
	var facing := Basis(Vector3.UP, player.rotation.y)
	var flat := RouteWeapons.mode_for(RouteWeapons.kind(item)) != RouteWeapons.Mode.NONE
	var basis := facing * Basis(Vector3.UP, PI * 0.5) * (Basis(Vector3.BACK, PI * 0.5) if flat else Basis.IDENTITY)
	var height := size.x if flat else size.y
	var ahead := 0.31 + 0.18 + (size.y if flat else size.x) * 0.5
	return Transform3D(basis, player.global_position + facing * Vector3(0.0, 0.45 + height * 0.5, -ahead))

func _drop(peer: int, impulse := Vector3.ZERO) -> void:
	_prop_actions.erase(peer)
	_pulling.erase(peer)
	if not held.has(peer):
		return
	var item: RigidBody3D = _held_item(held[peer])
	_carry_anchors.erase(held[peer])
	held.erase(peer)
	if _drags.erase(peer):
		return
	if item:
		item.remove_meta("melee_sweeping")
		item.remove_meta("last_prop_turn")
		item.remove_meta("next_swing_impact")
		item.remove_meta(ExpeditionGrip.CLEAR_CARRY)
		item.remove_meta(ExpeditionGrip.PLACEMENT_CARRY)
		item.remove_meta(ExpeditionGrip.PLACEMENT_WANTED)
		item.freeze = false
		item.collision_layer = 2
		item.sleeping = false
		item.linear_velocity = impulse

func _start_drag(peer: int, id: String, limb: String) -> void:
	var player: CharacterBody3D = _peers[peer]
	var body := rescue.body_for(id)
	if not body or body.freeze or body.collision_layer != 2 or id in held.values() or _being_rescued(int(id.trim_prefix(RouteRescue.PREFIX))):
		return
	var proxy := RouteRescue.ragdoll(body)
	var segment := proxy.drag_segment(limb)
	if not segment or not _drag_reachable(player, segment):
		return
	# Dragged bodies and their limb joints remain authoritative rigid bodies.
	held[peer] = id
	_drags[peer] = limb
	_sound_event("grab", segment.global_position, -10.0)

func _drag_reachable(player: CharacterBody3D, segment: RigidBody3D) -> bool:
	var bonus: float = _crouch_reach(int(_peers.find_key(player)))
	var shoulder: Vector3 = player.global_position + Vector3.UP * (0.65 - bonus * 0.35)
	if shoulder.distance_to(segment.global_position) > 1.75 + bonus:
		return false
	var ray := PhysicsRayQueryParameters3D.create(shoulder, segment.global_position + Vector3.UP * 0.05, 17)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _crouch_reach(peer: int) -> float:
	return CROUCH_REACH if _movement.has(peer) and _movement[peer].crouching else 0.0

func _ledge_candidate(helper: int, target: int) -> bool:
	if helper == target or not walkers.get(helper, false) or not walkers.get(target, false) or not _walker_grounded(helper):
		return false
	var offset: Vector3 = _peers[target].position - _peers[helper].position
	return offset.y < -0.42 and offset.y > -3.10 and Vector2(offset.x, offset.z).length() <= 1.72 + _crouch_reach(helper)

func _try_ally_grab(helper: int, target: int) -> bool:
	if not _can_grab_ally(helper, target):
		return false
	if _peers[helper].position.y - _peers[target].position.y > 0.42:
		_hoist_ally(helper, target)
	else:
		_handholds[helper] = target
		_scoop_ally(helper)
	_sound_event("grab", _peers[target].position + Vector3.UP * 1.1, -10.0)
	return true

## A friend caught by the raised hand goes limp and hangs from it: the helper hauls the
## ragdoll over the rim by that hand, and it gets up on the ledge once it settles.
func _hoist_ally(helper: int, target: int) -> void:
	var lifter: CharacterBody3D = _peers[helper]
	var climber: CharacterBody3D = _peers[target]
	var side: Vector3 = climber.global_basis.x
	var hand: String = "hand.R" if side.dot(lifter.position - climber.position) > 0.0 else "hand.L"
	var patient: RigidBody3D = _knock_out(target, climber.velocity * Vector3(1, 0.3, 1))
	patient.set_meta("ally_toss", true)
	patient.set_meta("hoist_rim", (climber.position - lifter.position) * Vector3(1, 0, 1))
	_stunned[target] = _physics_clock + 0.4
	held[helper] = RouteRescue.id_for(target)
	_drags[helper] = hand
	_pulling[helper] = _physics_clock

func _update_catch_requests() -> void:
	for helper: int in _catch_requests.keys():
		var request: Array = _catch_requests[helper]
		if _physics_clock > float(request[1]) or not _ledge_candidate(helper, int(request[0])) or _try_ally_grab(helper, int(request[0])):
			_catch_requests.erase(helper)

func _can_grab_ally(helper: int, target: int) -> bool:
	if helper == target or not walkers.get(helper, false) or not walkers.get(target, false):
		return false
	if held.has(helper) or _prop_actions.has(helper) or _seat_steps.has(helper) or _seat_steps.has(target) or _handholds.has(helper) or _handholds.has(target) or helper in _handholds.values() or target in _handholds.values():
		return false
	var lifter: CharacterBody3D = _peers[helper]
	var ally: CharacterBody3D = _peers[target]
	var offset: Vector3 = ally.position - lifter.position
	var flat: Vector3 = offset * Vector3(1, 0, 1)
	if flat.length() > 2.0 + _crouch_reach(helper) or offset.y < -3.10 or offset.y > 0.60:
		return false
	if offset.y < -0.42:
		return _walker_grounded(helper) and _can_catch_hand(lifter, target)
	if (not _walker_grounded(helper) and absf(lifter.velocity.y) > 1.3) or (not _walker_grounded(target) and absf(ally.velocity.y) > 1.3):
		return false
	var hand: Vector3 = lifter.position + Vector3.UP * _eye_height(helper) * 0.68
	var shoulder: Vector3 = ally.position + Vector3.UP * _eye_height(target) * 0.80
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(hand, shoulder, 1 | RouteVehicle.BED_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _release_handhold(peer: int) -> void:
	var helper: Variant = peer if _handholds.has(peer) else _handholds.find_key(peer)
	if helper != null:
		_handholds.erase(helper)
		_pulling.erase(helper)

func _scoop_ally(helper: int) -> void:
	if _pulling.has(helper) or _prop_actions.has(helper):
		return
	var target: int = _handholds[helper]
	var lifter: CharacterBody3D = _peers[helper]
	var ally: CharacterBody3D = _peers[target]
	var toward: Vector3 = ally.position - lifter.position
	var face: float = atan2(-toward.x, -toward.z)
	var patient: RigidBody3D = _knock_out(target)
	patient.set_meta("ally_toss", true)
	_stunned[target] = _physics_clock + 1.65
	var id: String = RouteRescue.id_for(target)
	held[helper] = id
	_drags[helper] = "chest"
	_prop_actions[helper] = ["body_windup", 0.0, id, face, lifter.rotation.y]

func _ledge_wrist_target(lifter: CharacterBody3D, target: CharacterBody3D) -> Vector3:
	var flat: Vector3 = (target.position - lifter.position) * Vector3(1, 0, 1)
	return lifter.position + flat.limit_length(0.86 + _crouch_reach(int(_peers.find_key(lifter))) * 0.58) + Vector3.UP * 0.06

func _walker_grounded(peer: int) -> bool:
	var body: CharacterBody3D = _peers[peer]
	if Net.is_server() or (peer == Net.my_id() and _predicting):
		return body.is_on_floor()
	return _remote_grounded.get(peer, true)

func _can_catch_hand(lifter: CharacterBody3D, target_peer: int) -> bool:
	if _walker_grounded(target_peer):
		return false
	var target: CharacterBody3D = _peers[target_peer]
	var hand: Vector3 = _ledge_wrist_target(lifter, target)
	var eyes: float = float(target.get_meta("eye_height", 1.45))
	var raised_hand: Vector3 = target.position + Vector3.UP * (eyes + 0.38)
	raised_hand += ((lifter.position - target.position) * Vector3(1, 0, 1)).limit_length(0.31)
	if raised_hand.distance_to(hand) > 0.33 + _crouch_reach(int(_peers.find_key(lifter))) * 0.42:
		return false
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(raised_hand, hand + Vector3.UP * 0.025, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _prune_handholds() -> void:
	for helper: int in _handholds.keys():
		var target: int = _handholds[helper]
		var lifter: CharacterBody3D = _peers.get(helper)
		var ally: CharacterBody3D = _peers.get(target)
		if not lifter or not ally or not walkers.get(helper, false) or not walkers.get(target, false):
			_release_handhold(helper)
			continue
		var offset: Vector3 = ally.position - lifter.position
		if Vector2(offset.x, offset.z).length() > 1.90 or absf(offset.y) > 3.25:
			_release_handhold(helper)

func _limb_contact(limb: RigidBody3D, approach: Vector3) -> Array:
	var shape := limb.get_child(0).shape as CapsuleShape3D
	var axis := limb.global_basis.y.normalized()
	var half := maxf(0.0, shape.height * 0.5 - shape.radius)
	var core := limb.global_position + axis * clampf((approach - limb.global_position).dot(axis), -half, half)
	var normal := (approach - core).normalized()
	return [core + normal * shape.radius, normal, 0.96, 0.022, true]

func _dragged_limb(peer: int) -> RigidBody3D:
	if not _drags.has(peer) or not held.has(peer):
		return null
	var body := rescue.body_for(held[peer])
	return RouteRescue.ragdoll(body).drag_segment(_drags[peer]) if body else null

## Support the chest and pelvis at separate points along the carried body.
func _body_hold_contacts(rescuer: CharacterBody3D, limb: RigidBody3D) -> Dictionary:
	var patient: RigidBody3D = limb.get_parent().get_parent() as RigidBody3D if limb.get_parent() is RouteRagdoll else limb
	var proxy: RouteRagdoll = RouteRescue.ragdoll(patient)
	var chest: RigidBody3D = proxy.drag_segment("chest") if proxy else null
	if not chest:
		return {}
	var lower: Vector3 = rescuer.global_basis.z * 0.29 + Vector3.DOWN * 0.20
	return {
		1: _limb_contact(chest, chest.global_position + lower),
		-1: _limb_contact(patient, patient.global_position + lower),
	}

func _carrying_body(peer: int) -> bool:
	var action: Array = _prop_actions.get(peer, [])
	return not action.is_empty() and action[0] in ["body_windup", "body_throw"] and _drags.has(peer)

## Rescuer heading during the Q pickup: turn to the body, hold, turn back with it.
static func _body_heading(face: float, start: float, elapsed: float) -> float:
	if elapsed < BODY_TURN_TIME:
		return lerp_angle(start, face, smoothstep(0.0, BODY_TURN_TIME, elapsed))
	if elapsed < BODY_BRACE_TIME:
		return face
	return lerp_angle(face, start, smoothstep(BODY_BRACE_TIME, BODY_WINDUP_TIME, elapsed))

## Where the dragged limb trails: behind and to the right of the rescuer, so the
## right arm hangs at the side instead of reaching across the back.
func _drag_anchor(player: CharacterBody3D, forward: Vector3) -> Vector3:
	var height := float(player.get_meta("eye_height", 1.45))
	var right := Vector3.UP.cross(-forward).normalized()
	if right.is_zero_approx():
		right = player.global_basis.x
	return player.global_position - forward * height * 0.22 + right * height * 0.27

func _update_drags(delta := 1.0 / 60.0) -> void:
	for peer: int in _drags.keys():
		var player: CharacterBody3D = _peers.get(peer)
		var segment := _dragged_limb(peer)
		if not player or not segment or not walkers.get(peer, false) or _seat_steps.has(peer):
			_drop(peer)
			continue
		var patient := rescue.body_for(held[peer])
		var proxy := RouteRescue.ragdoll(patient)
		var chest: RigidBody3D = proxy.drag_segment("chest") if proxy else null
		var height := float(player.get_meta("eye_height", 1.45))
		var velocity := player.velocity * Vector3(1, 0, 1)
		var action: Array = _prop_actions.get(peer, [])
		if _carrying_body(peer) and chest:
			if player.global_position.distance_to(chest.global_position) > 3.25:
				_drop(peer)
				continue
			var elapsed: float = action[1]
			var grab: float = smoothstep(BODY_TURN_TIME, BODY_BRACE_TIME, elapsed)
			if grab <= 0.0:
				continue
			var swing: float = smoothstep(BODY_WINDUP_TIME, BODY_THROW_RELEASE, elapsed) if action[0] == "body_throw" else 0.0
			var load: float = smoothstep(BODY_BRACE_TIME, BODY_WINDUP_TIME, elapsed) * (1.0 - swing)
			var hold: Vector3 = player.to_global(Vector3(-0.21 * load + 0.22 * swing, height * (0.67 - 0.09 * load + 0.31 * swing),
				-0.56 + 0.09 * load - 0.29 * swing))
			var follow: float = 1.0 - exp(-delta * 28.0 * grab)
			proxy.cradle_across(player.global_basis, hold, 0.07 + 0.13 * load - 0.30 * swing, follow)
			patient.linear_velocity = velocity
			chest.linear_velocity = velocity
			continue
		if _pulling.has(peer):
			_hoist(peer, player, segment, patient, proxy, height)
			continue
		var relative := player.global_position - segment.global_position
		if relative.length_squared() > 3.25 * 3.25:
			_drop(peer)
			continue
		var forward := velocity.normalized() if velocity.length_squared() > 0.15 else -player.global_basis.z
		var water: Marker3D = _water_at(patient.global_position, 0.85)
		var hauling_from_water: bool = water != null and water.has_meta("breath_seconds") and player.global_position.y > water.global_position.y + 0.08
		var horizontal_gap := relative * Vector3(1, 0, 1)
		var step := clampf(horizontal_gap.length() - height * 0.62, 0.0, delta * (0.30 if hauling_from_water else 1.20))
		if step > 0.0:
			player.move_and_collide(-horizontal_gap.normalized() * step)
		var anchor := player.global_position - forward * height * 0.32 if hauling_from_water else _drag_anchor(player, forward)
		var error := (anchor - segment.global_position) * Vector3(1, 0, 1)
		var motion := segment.linear_velocity * Vector3(1, 0, 1)
		var pull := (error * 250.0 + (velocity - motion) * 29.0).limit_length(450.0)
		segment.apply_central_force(pull)
		if _drags[peer] not in ["hips", "chest", "head"]:
			# The held limb rests in the hand while the patient's weight stays on the
			# ground: at the side of a walking rescuer, low for a crouching one.
			var ground := terrain.ground_sample_y(segment.global_position)
			if is_finite(ground):
				var crouched: bool = _movement[peer].crouching
				var hand_height := minf(player.global_position.y + height * 0.18, ground + 0.25) if crouched else maxf(player.global_position.y + height * 0.36, ground + 0.25)
				var support := clampf((hand_height - segment.global_position.y) * 190.0 - segment.linear_velocity.y * 14.0, 0.0, segment.mass * 15.0)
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
	var elapsed: float = _physics_clock - float(_pulling[peer])
	var below: Vector3 = patient.get_meta("hoist_rim", -player.global_basis.z)
	var toward: Vector3 = below.normalized() if below.length_squared() > 0.0001 else -player.global_basis.z
	var rim: float = player.global_position.y
	var over: float = smoothstep(rim - 0.25, rim + 0.25, patient.global_position.y)
	# The hips come to rest beside the helper's feet, well back from the edge.
	var rest: Vector3 = player.global_position - toward * 0.2 + Vector3.UP.cross(toward) * 0.65
	var inward: Vector3 = (rest - patient.global_position) * Vector3(1, 0, 1)
	if elapsed > HOIST_TIME * 3.0 or (over > 0.95 and inward.length() < 0.3):
		_drop(peer)
		patient.linear_velocity = patient.linear_velocity.limit_length(0.6)
		return
	var raise: float = smoothstep(0.05, HOIST_TIME * 0.6, elapsed)
	var reel: float = smoothstep(HOIST_TIME * 0.45, HOIST_TIME, elapsed)
	var grip: Vector3 = player.global_position + toward * lerpf(0.82, 0.28, reel) + Vector3.UP * lerpf(0.10, height * 0.68, raise)
	var to_grip: Vector3 = grip - hand.global_position
	hand.apply_central_force((to_grip * 900.0 - hand.linear_velocity * 40.0).limit_length(1400.0))
	# The arm and joints alone would tear: lift the whole body by its hips toward the rim,
	# then haul it in over the edge, so the hanging limbs swing on their own.
	proxy.support_at_height(lerpf(rim - 1.05, rim + 0.18, raise), lerpf(0.55, 1.0, raise))
	var traction: Vector3 = inward * (40.0 + 260.0 * over) - patient.linear_velocity * Vector3(1, 0, 1) * 14.0
	patient.apply_central_force(traction.limit_length(420.0) * (0.35 + 0.65 * over))

func _update_prop_actions(delta: float) -> void:
	for peer: int in _prop_actions.keys():
		var record: Array = _prop_actions[peer]
		var player: CharacterBody3D = _peers.get(peer)
		var previous: float = record[1]
		if record[0] == "get_up":
			record[1] += delta
			if float(record[1]) >= BODY_GET_UP_TIME:
				_prop_actions.erase(peer)
			continue
		if record[0] == "prop_windup":
			if not player or not walkers.get(peer, false) or held.get(peer) != record[2]:
				_prop_actions.erase(peer)
			else:
				record[1] = minf(previous + delta, PROP_WINDUP_TIME + PROP_CHARGE_TIME)
			continue
		if record[0] == "body_windup":
			if not player or not walkers.get(peer,false) or not _drags.has(peer) or held.get(peer) != record[2]:
				_prop_actions.erase(peer)
			else:
				record[1] = minf(previous + delta, BODY_CHARGE_DELAY + BODY_CHARGE_TIME)
				player.rotation.y = _body_heading(float(record[3]), float(record[4]), float(record[1]))
			continue
		var body_throw: bool = record[0] == "body_throw"
		var throwing: bool = body_throw or record[0] == "throw"
		var release_time := BODY_THROW_RELEASE if body_throw else PROP_THROW_RELEASE
		var release := throwing and previous < release_time
		if not player or not walkers.get(peer, false) or ((release or not throwing) and held.get(peer) != record[2]):
			_prop_actions.erase(peer)
			continue
		record[1] += delta
		if body_throw and release:
			var elapsed := float(record[1])
			if elapsed < BODY_WINDUP_TIME:
				player.rotation.y = _body_heading(float(record[4]), float(record[6]), elapsed)
			else:
				player.rotation.y = lerp_angle(float(record[6]), float(record[3]), smoothstep(BODY_WINDUP_TIME, BODY_THROW_RELEASE, elapsed))
		if release and float(record[1]) >= release_time:
			if body_throw:
				_release_body_throw(peer, player, record[2], record[3], record[5])
			else:
				_release_prop_throw(peer, record)
			_prop_actions[peer] = record
		var duration := (BODY_THROW_TIME if body_throw else PROP_THROW_TIME) if throwing else PROP_LIFT_TIME
		if record[1] >= duration:
			_prop_actions.erase(peer)

static func _body_throw_power(elapsed: float) -> float:
	var progress := clampf((elapsed - BODY_CHARGE_DELAY) / BODY_CHARGE_TIME, 0.0, 1.0)
	# A slow start and geometric acceleration leave room for a short toss.
	return (pow(8.0, progress) - 1.0) / 7.0

static func _prop_throw_power(elapsed: float) -> float:
	return smoothstep(PROP_WINDUP_TIME, PROP_WINDUP_TIME + PROP_CHARGE_TIME, elapsed)

static func _prop_throw_phase(elapsed: float, releasing: bool) -> Vector2:
	var load: float = smoothstep(0.0, PROP_WINDUP_TIME, elapsed)
	var drive: float = smoothstep(PROP_WINDUP_TIME, PROP_THROW_RELEASE, elapsed) if releasing else 0.0
	return Vector2(load * (1.0 - drive), drive)

func _release_prop_throw(peer: int, record: Array) -> void:
	var item: RigidBody3D = _held_item(record[2])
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
	_drop(peer, velocity)
	_thrown_props[item] = [item.global_transform, peer, _physics_clock + 3.0, velocity, power]

func _update_thrown_props(delta: float) -> void:
	for item: RigidBody3D in _thrown_props.keys():
		var flight: Array = _thrown_props[item]
		if not is_instance_valid(item) or item.freeze or _physics_clock >= float(flight[2]):
			_thrown_props.erase(item)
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
			_thrown_props.erase(item)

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
	if _peers.has(carrier):
		excluded.append((_peers[carrier] as CharacterBody3D).get_rid())
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query: PhysicsShapeQueryParameters3D = ExpeditionGrip.shape_query(WALKER_LAYER | PROP_DAMAGE_LAYER, excluded)
	query.shape = sphere
	var wall := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, 1 | RouteVehicle.BED_LAYER, excluded)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var earliest: float = INF
	var best: Dictionary = {}
	for index: int in range(samples + 1):
		var sample := Vector3.ZERO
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
	var peer: Variant = _peers.find_key(target)
	if peer != null:
		if not walkers.get(peer, false) or _seat_steps.has(peer):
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
		_hurt(int(hit["peer"]), damage, impulse, tumble)
	else:
		var target: CollisionObject3D = hit["target"]
		target.call("receive_prop_impact", damage, impulse, carrier)
	_sound_event("hit", hit["point"], -10.0)

func _release_body_throw(peer: int, player: CharacterBody3D, id: String, yaw: float, power: float) -> void:
	var patient := rescue.body_for(id)
	var contact := _dragged_limb(peer)
	_drop(peer)
	if not patient or not contact:
		return
	var forward := -Basis(Vector3.UP, yaw).z
	var launch := forward * lerpf(1.30, 6.20, power) + Vector3.UP * lerpf(1.40, 4.50, power)
	if patient.has_meta("ally_toss"):
		_stunned[int(id.trim_prefix(RouteRescue.PREFIX))] = _physics_clock + 0.72
		# Looking up boosts a friend onto a ledge; looking level hurls them across the ground.
		var sample: Array = _inputs.get(peer, [])
		var look_pitch: float = float(sample[9]) if sample.size() > 9 else 0.0
		var elevation: float = lerpf(deg_to_rad(40.0), deg_to_rad(74.0), smoothstep(-0.35, 0.15, look_pitch))
		var toss_speed: float = lerpf(8.9, 10.2, power)
		launch = forward * cos(elevation) * toss_speed + Vector3.UP * sin(elevation) * toss_speed
	if jeep:
		var spot := jeep.cargo_throw_target()
		var horizontal := (spot - player.global_position) * Vector3(1, 0, 1)
		var rear := jeep.to_local(player.global_position)
		var behind_bed := absf(rear.x) < 3.1 and rear.z > 2.7 and rear.z < 7.1
		var reach := lerpf(1.65, 5.40, power)
		# Aimed throws have a soft landing point within the open bed.
		if power >= 0.20 and absf(jeep.speed) < 0.85 and behind_bed and horizontal.length() < reach and horizontal.normalized().dot(forward) > 0.54:
			var offset := spot - patient.global_position
			var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
			var rise := lerpf(0.92, 1.56, power) + maxf(offset.y, 0.0)
			var ascent := sqrt(2.0 * rise / gravity)
			var descent := sqrt(2.0 * (rise - offset.y) / gravity)
			launch = offset * Vector3(1, 0, 1) / (ascent + descent) + Vector3.UP * (ascent * gravity)
	patient.sleeping = false
	patient.linear_velocity = launch
	RouteRescue.ragdoll(patient).launch(launch)
	patient.angular_velocity = forward.cross(Vector3.UP) * 1.55 + Vector3.UP * 1.30
	_flying_bodies[patient] = [peer, _physics_clock + 2.4, []]

## A thrown body bowls over anyone it flies into, once per person per throw.
func _update_flying_bodies() -> void:
	for key: Variant in _flying_bodies.keys():
		var flight: Array = _flying_bodies[key]
		# A body is freed as soon as its friend gets back up.
		var patient: RigidBody3D = key as RigidBody3D if is_instance_valid(key) else null
		var proxy: RouteRagdoll = RouteRescue.ragdoll(patient) if patient else null
		if not proxy or _physics_clock >= float(flight[1]):
			_flying_bodies.erase(key)
			continue
		var chest: RigidBody3D = proxy.drag_segment("chest")
		var velocity: Vector3 = chest.linear_velocity
		if velocity.length() < 3.5:
			continue
		var thrown: Variant = rescue.bodies.find_key(patient)
		for peer: int in _peers:
			if peer == int(flight[0]) or peer == thrown or peer in flight[2] or not walkers.get(peer, false) or _seat_steps.has(peer):
				continue
			var feet: Vector3 = _peers[peer].global_position
			var contact: Vector3 = Geometry3D.get_closest_point_to_segment(chest.global_position, feet + Vector3.UP * 0.2, feet + Vector3.UP * _eye_height(peer))
			if contact.distance_to(chest.global_position) < 0.75:
				(flight[2] as Array).append(peer)
				_hurt(peer, clampf(velocity.length() * 3.5, 12.0, 45.0), velocity.limit_length(8.0) * 0.7 + Vector3.UP * 1.6, true, "fall")
				_sound_event("hit", contact, -8.0)


func _prop_action_transform(peer: int, target: Transform3D, body: CharacterBody3D) -> Transform3D:
	var action: Array = _prop_actions.get(peer, [])
	if action.is_empty() or held.get(peer) != action[2]:
		return target
	var elapsed: float = action[1]
	if action[0] == "lift":
		var start: Transform3D = action[3]
		return start.interpolate_with(target, smoothstep(0.03, PROP_LIFT_TIME, elapsed))
	var phase: Vector2 = _prop_throw_phase(elapsed, action[0] == "throw")
	var height := float(body.get_meta("eye_height", 1.45))
	var lift: float = 0.17 * phase.x + 0.11 * phase.y + 0.055 * sin(PI * phase.y)
	target.origin += body.global_basis * Vector3(0.20 * phase.x, height * lift, height * (0.025 * phase.x - 0.25 * phase.y))
	return target

func _held_item(id: String) -> RigidBody3D:
	return rescue.body_for(id) if id.begins_with(RouteRescue.PREFIX) else resources.active.get(id)

func _pickable(id: String, player: CharacterBody3D) -> bool:
	if id.is_empty() or id in held.values():
		return false
	var item: RigidBody3D = _held_item(id)
	if item == null or item.collision_layer not in [2, RouteVehicle.CARGO_LAYER]:
		return false
	var local_hand: Vector3 = item.to_local(player.global_position + Vector3.UP * 0.7)
	var half: Vector3 = ExpeditionGrip.dimensions(item) * 0.5
	return local_hand.distance_squared_to(local_hand.clamp(-half, half)) < 3.4 * 3.4

func _aimed_pickup(player: CharacterBody3D) -> String:
	var aim: Transform3D = _interaction_view(Net.my_id())
	var origin: Vector3 = aim.origin
	var direction: Vector3 = -aim.basis.z
	var ray := PhysicsRayQueryParameters3D.create(origin, origin+direction*10.0,63 | WALKER_LAYER)
	ray.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var collider := hit.get("collider") as Node
	if collider == null:
		return _aimed_friend(player, origin, direction)
	var ally: Variant = _peers.find_key(collider) if collider is CharacterBody3D else null
	if ally != null and _can_grab_ally(Net.my_id(), int(ally)):
		return ALLY_TARGET + str(ally)
	var prop: Variant = resources.active.find_key(collider)
	var id := String(prop) if prop != null else ""
	if id.is_empty():
		var proxy := collider.get_parent() as RouteRagdoll
		var ragdoll_root := (proxy.get_parent() if proxy else collider) as RigidBody3D
		var patient: Variant = rescue.bodies.find_key(ragdoll_root)
		if patient != null and ragdoll_root.collision_layer == 2:
			var limb := proxy.drag_name(collider) if proxy else "hips"
			var body_id := RouteRescue.id_for(patient)
			if not limb.is_empty() and body_id not in held.values() and not _being_rescued(patient) and _drag_reachable(player, collider):
				_aimed_limb = limb
				return body_id
	if _pickable(id, player) and _has_pickup_reach(id, player):
		var item: RigidBody3D = resources.active[id]
		if ExpeditionGrip.placeable(item):
			_aimed_prop_point = item.to_local(hit["position"])
		return id
	return _aimed_friend(player, origin, direction)

func _aimed_friend(player: CharacterBody3D, origin: Vector3, direction: Vector3) -> String:
	var helper: int = Net.my_id()
	var eye: Vector3 = player.position + Vector3.UP * _eye_height(helper)
	var closest: float = 0.65
	var selection: String = ""
	for peer: int in _peers:
		var target: CharacterBody3D = _peers[peer]
		if _can_grab_ally(helper, peer):
			var height: float = _eye_height(peer)
			for fraction: float in [0.45, 0.70, 0.95]:
				var point: Vector3 = target.position + Vector3.UP * height * fraction
				var miss: float = minf(_aim_error(origin, direction, point), _aim_error(eye, direction, point))
				if miss < closest:
					closest = miss
					selection = ALLY_TARGET + str(peer)
			continue
		if not _ledge_candidate(helper, peer) or _walker_grounded(peer):
			continue
		var point: Vector3 = target.position + Vector3.UP * float(target.get_meta("eye_height", 1.45))
		var miss: float = minf(_aim_error(origin, direction, point), _aim_error(eye, direction, point))
		if miss < closest:
			closest = miss
			selection = ALLY_TARGET + str(peer)
	for peer: int in rescue.bodies:
		var id: String = RouteRescue.id_for(peer)
		if id in held.values() or _being_rescued(peer):
			continue
		var body: RigidBody3D = rescue.bodies[peer]
		if body.collision_layer != 2:
			continue
		var proxy: RouteRagdoll = RouteRescue.ragdoll(body)
		for limb: String in proxy._segments:
			var segment: RigidBody3D = proxy.drag_segment(limb)
			var miss: float = minf(_aim_error(origin, direction, segment.global_position), _aim_error(eye, direction, segment.global_position))
			if miss < closest and _drag_reachable(player, segment):
				closest = miss
				selection = id
				_aimed_limb = limb
	return selection

func _aim_error(origin: Vector3, direction: Vector3, point: Vector3) -> float:
	var offset: Vector3 = point - origin
	var along: float = offset.dot(direction)
	return (offset - direction * along).length() if along > 0.0 else INF

func _has_pickup_reach(id: String, player: CharacterBody3D) -> bool:
	var item: RigidBody3D = _held_item(id)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var reach := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 0.75, item.global_position, 1 | RouteVehicle.BED_LAYER, [player.get_rid()])
	var half: Vector3 = ExpeditionGrip.dimensions(item) * 0.5
	var local_hand: Vector3 = item.to_local(reach.from)
	reach.to = item.to_global(local_hand.clamp(-half, half))
	if space.intersect_ray(reach).is_empty():
		return true
	# An accessible edge can stick out of terrain even when the object's centre is buried.
	for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.DOWN]:
		reach.to = item.to_global(axis * half * 0.88)
		if space.intersect_ray(reach).is_empty():
			return true
	return false

func _find_carryable(where: Vector3) -> String:
	return resources.find_near(where, 3.4, held)

func _hurt(peer: int, damage: float, impulse: Vector3, tumble: bool, cause: String = "attack") -> RigidBody3D:
	if rescue.down(peer):
		return null
	health[peer] = maxf(0.0, float(health.get(peer,MAX_HEALTH)) - damage)
	_incident("death" if health[peer] <= 0.0 else cause, (_peers[peer] as Node3D).global_position + Vector3.UP * 0.9)
	if health[peer] > 0.0 and not tumble:
		return null
	if health[peer] > 0.0:
		_stunned[peer] = _physics_clock + 2.6
	var body := _knock_out(peer,impulse)
	if health[peer] <= 0.0 and cause == "shot":
		_shot_deaths[peer] = true
	_check_failure()
	return body

func _check_failure() -> void:
	if failed or finished or _peers.is_empty():
		return
	for peer in Net.players:
		if float(health.get(peer,MAX_HEALTH)) > 0.0 and not rescue.lost.has(peer):
			return
	failed = true
	get_parent().end_journey.call_deferred()
	if jeep:
		jeep.speed = 0.0

func _slap_target(peer: int) -> int:
	var player: CharacterBody3D = _peers.get(peer)
	if not player:
		return 0
	var aim: Transform3D = _interaction_view(peer)
	var origin: Vector3 = aim.origin
	var direction: Vector3 = -aim.basis.z
	var eye: Vector3 = player.position + Vector3.UP * _eye_height(peer)
	var best := 0
	var depth := INF
	for other: int in _peers:
		if other == peer or not walkers.get(other,false):
			continue
		var target: CharacterBody3D = _peers[other]
		if player.position.distance_to(target.position) > 1.78 + _crouch_reach(peer):
			continue
		var face := target.position+Vector3.UP*float(target.get_meta("eye_height",1.45))
		var vector := face-origin
		var t := vector.dot(direction)
		var chest: Vector3 = target.position.lerp(face, 0.58)
		var miss: float = minf(_aim_error(origin, direction, face), _aim_error(origin, direction, chest))
		miss = minf(miss, _aim_error(eye, direction, chest))
		if t > 0.0 and t < depth and miss < 0.54 + _crouch_reach(peer) * 0.33:
			best = other
			depth = t
	return best

func _start_slap(peer: int, target: int) -> void:
	if not _slaps.has(peer):
		_slaps[peer] = [target,0.0,false]

func _update_slaps(delta: float) -> void:
	for peer: int in _slaps.keys():
		if not walkers.get(peer,false) or held.has(peer) or not _peers.has(peer):
			_slaps.erase(peer)
			continue
		var swing: Array = _slaps[peer]
		var previous: float = swing[1]
		# The swing clock drives the clip, hand path and hit reaction together.
		var motion_delta: float = delta * (SLAP_MOTION_DURATION / SLAP_DURATION)
		swing[1] = previous + motion_delta
		var attacker: CharacterBody3D = _peers[peer]
		var marked_target: CharacterBody3D = _peers.get(swing[0])
		if previous < SLAP_CONTACT_TIME and marked_target:
			var facing := marked_target.position - attacker.position
			if Vector2(facing.x, facing.z).length_squared() > 0.02:
				attacker.rotation.y = lerp_angle(attacker.rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-motion_delta * 14.0))
		if previous < SLAP_CONTACT_TIME and float(swing[1]) >= SLAP_CONTACT_TIME:
			var target: int = swing[0]
			var player: CharacterBody3D = _peers[peer]
			var other: CharacterBody3D = _peers.get(target)
			if target != peer and other and walkers.get(target,false):
				var direction := other.position-player.position
				if direction.length() < 1.85 + _crouch_reach(peer):
					var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*1.1,other.position+Vector3.UP*1.1,17)
					if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
						swing[2] = true
						_sound_event("slap",other.position+Vector3.UP*1.40,-9.0)
						var stagger := direction
						stagger.y = 0.0
						other.move_and_collide(stagger.normalized() * 0.11)
						_hurt(target,9.0,direction.normalized()*1.8,false)
		if float(swing[1]) >= SLAP_MOTION_DURATION:
			_slaps.erase(peer)

func _field_patient_ready(helper: int, patient: int, reach: float) -> bool:
	if RouteRescue.id_for(patient) in held.values() or helper == patient or not walkers.get(helper,false) or rescue.down(helper) or _held_behavior(helper) != "medkit" or _seat_steps.has(helper):
		return false
	var kit: String = held.get(helper, "")
	if not resources.active.has(kit) or resources.equipment_spent(kit):
		return false
	var player: CharacterBody3D = _peers.get(helper)
	var body: RigidBody3D = rescue.bodies.get(patient)
	if not player or not body or body.has_meta("ally_toss") or (Net.is_server() and body.freeze) or body.collision_layer != 2:
		return false
	if player.position.distance_to(body.position) > reach or body.linear_velocity.length_squared() > 16.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(player.position+Vector3.UP*0.68,body.position+Vector3.UP*0.12,17)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _nearby_patient(helper: int) -> int:
	var best := 0
	var distance: float = FIELD_RESCUE_RANGE + _crouch_reach(helper)
	for patient: int in rescue.bodies:
		if _being_rescued(patient) or not _field_patient_ready(helper,patient,distance):
			continue
		best = patient
		distance = _peers[helper].position.distance_to(rescue.bodies[patient].position)
	return best

## A shot body keeps its pose until someone picks it up or starts reviving it.
func _plant_posed(patient: int) -> bool:
	return _shot_deaths.has(patient) and not _being_rescued(patient) and RouteRescue.id_for(patient) not in held.values()

## Host: once the shot body has fallen, plant it face down with the hips up. Not in water,
## where the body floats instead.
func _settle_shot_bodies(delta: float) -> void:
	for patient: int in _shot_deaths:
		var body: RigidBody3D = rescue.bodies.get(patient)
		if not body or body.freeze or not _plant_posed(patient) or _water_at(body.global_position):
			continue
		var elapsed: float = float(_plant_time.get(patient, 0.0))
		if RouteRescue.plant_weight(elapsed) <= 0.0 and body.linear_velocity.length() > 3.0:
			continue
		RouteRescue.settle_face_plant(RouteRescue.ragdoll(body), terrain.ground_sample_y(body.position), elapsed, delta)

func _being_rescued(patient: int) -> bool:
	for attempt: Array in _field_rescues.values():
		if attempt[0] == patient:
			return true
	return false

func _cancel_field_rescue(helper: int) -> void:
	if _field_rescues.erase(helper):
		_sync_pocket_visibility()

func _update_field_rescues(delta: float) -> void:
	for helper: int in _field_rescues.keys():
		var attempt: Array = _field_rescues[helper]
		var patient: int = attempt[0]
		var sample: Array = _inputs.get(helper, [])
		if finished or sample.is_empty() or _physics_clock - float(sample[2]) > INPUT_TIMEOUT \
			or held.get(helper, "") != attempt[2] or not _field_patient_ready(helper, patient, FIELD_RESCUE_RANGE + 0.25 + _crouch_reach(helper)):
			_cancel_field_rescue(helper)
			continue
		var body: RigidBody3D = rescue.bodies[patient]
		var player: CharacterBody3D = _peers[helper]
		var proxy := RouteRescue.ragdoll(body)
		var chest: RigidBody3D = proxy._segments.get("chest")
		var toward := (chest.position if chest else body.position) - player.position
		toward.y = 0.0
		var elapsed: float = attempt[1]
		attempt[1] += delta
		if toward.length_squared() > 0.04:
			player.rotation.y = lerp_angle(player.rotation.y, atan2(-toward.x, -toward.z), 1.0 - exp(-delta * 18.0))
			if elapsed < RouteRescue.FIELD_GRAB_END:
				var step := clampf(toward.length() - RouteRescue.KNEEL_DISTANCE, 0.0, 2.1 * delta)
				player.move_and_collide(toward.normalized() * step)
		RouteRescue.drive_field_rescue(player.global_transform, proxy, elapsed, delta)
		var head: RigidBody3D = proxy._segments.get("head")
		for pump: float in RouteRescue.FIELD_PUMPS:
			if chest and elapsed < pump and float(attempt[1]) >= pump:
				_sound_event("cpr", chest.global_position, -12.0)
		for slap in RouteRescue.FIELD_SLAPS:
			if elapsed < slap and float(attempt[1]) >= slap:
				_sound_event("slap", head.position if head else body.position + Vector3.UP * 0.42, -4.5)
		if float(attempt[1]) >= RouteRescue.FIELD_TIME:
			_revive_at(patient,_walking_point(body.position),MAX_HEALTH*0.42)
			if resources.consume_equipment(attempt[2]):
				held.erase(helper)
			_cancel_field_rescue(helper)

func _revive_at(peer: int, at: Vector3, restored_health: float) -> void:
	_release_friend(peer)
	rescue.clear_peer(peer)
	_restore_walking_pose(_peers[peer],at)
	_drowning.erase(peer)
	_movement[peer] = ExpeditionMovement.new()
	health[peer] = maxf(float(health.get(peer,0.0)),restored_health)
	_shot_deaths.erase(peer)
	_stunned.erase(peer)
	walkers[peer] = true

func _recover_stunned() -> void:
	for peer in _stunned.keys():
		if _being_rescued(peer) or RouteRescue.id_for(peer) in held.values():
			continue
		if rescue.lost.has(peer):
			_stunned.erase(peer)
			health[peer] = 0.0
			continue
		var body: RigidBody3D = rescue.bodies.get(peer)
		if not body or _physics_clock < float(_stunned[peer]) or body.linear_velocity.length() > 4.0:
			continue
		var player: CharacterBody3D = _peers[peer]
		if body.has_meta("ally_toss"):
			var ground: Dictionary = _settled_toss_ground(body)
			if ground.is_empty():
				continue
			_begin_toss_get_up(peer, player, body, ground["position"])
		else:
			_restore_walking_pose(player,_walking_point(body.position))
		rescue.clear_peer(peer)
		_release_friend(peer)
		walkers[peer] = true
		_stunned.erase(peer)

func _settled_toss_ground(body: RigidBody3D) -> Dictionary:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(body.position + Vector3.UP * 0.16, body.position - Vector3.UP * 0.52, 3)
	ray.exclude = [body.get_rid()]
	var ground: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	if ground.is_empty() or absf(body.linear_velocity.y) > 0.68 or body.linear_velocity.length() > 1.55:
		body.set_meta("resting_since", _physics_clock)
		return {}
	if not body.has_meta("resting_since"):
		body.set_meta("resting_since", _physics_clock)
	return ground if _physics_clock - float(body.get_meta("resting_since")) >= 0.17 else {}

func _begin_toss_get_up(peer: int, player: CharacterBody3D, body: RigidBody3D, ground: Vector3) -> void:
	var proxy: RouteRagdoll = RouteRescue.ragdoll(body)
	var chest: RigidBody3D = proxy.drag_segment("chest")
	if chest:
		var spine: Vector3 = chest.global_position - body.global_position
		if Vector2(spine.x, spine.z).length_squared() > 0.02:
			player.rotation.y = atan2(-spine.x, -spine.z)
	if player.has_meta("visual"):
		var model: PlayerModel = player.get_meta("visual")
		model.capture_get_up_pose(proxy._model)
	_restore_walking_pose(player, ground + Vector3.UP * 0.06)
	_prop_actions[peer] = ["get_up", 0.0]

func _restore_walking_pose(player: CharacterBody3D, at: Vector3) -> void:
	var forward := -player.global_basis.z
	var heading := atan2(-forward.x,-forward.z) if Vector2(forward.x,forward.z).length_squared() > 0.001 else 0.0
	player.global_transform = Transform3D(Basis(Vector3.UP,heading),at)
	player.velocity = Vector3.ZERO
	player.set_meta("safe_ground",at)
	player.reset_physics_interpolation()

func _knock_out(peer: int, force := Vector3.ZERO) -> RigidBody3D:
	var body: CharacterBody3D = _peers[peer]
	_drowning.erase(peer)
	_drop(peer)
	_release_handhold(peer)
	if driver == peer:
		driver = 0
		if jeep:
			jeep.speed = 0.0
	walkers[peer] = false
	_seat_slots.erase(peer)
	_seat_steps.erase(peer)
	_inputs.erase(peer)
	var live := body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
	if live:
		live.set_headless(false)
	var downed := rescue.make_body(peer, Transform3D(body.basis.orthonormalized(), body.position + Vector3.UP * 0.42), true, body.get_meta("look"), live)
	# A hit tips the body over along its direction, so falls read as cartwheels rather than slumps.
	var spin: Vector3 = Vector3.UP.cross(force * Vector3(1, 0, 1)) * 0.85
	downed.linear_velocity = force
	downed.angular_velocity = spin
	RouteRescue.ragdoll(downed).launch(force, spin)
	if Net.is_server():
		downed.contact_monitor = true
		downed.max_contacts_reported = maxi(downed.max_contacts_reported, 1)
		downed.body_entered.connect(_body_landed.bind(downed), CONNECT_ONE_SHOT)
	return downed

## Host: the first contact of a knocked-out body with the world sounds as a fall.
func _body_landed(_surface: Node, downed: RigidBody3D) -> void:
	if is_instance_valid(downed):
		_sound_event("body_fall", downed.global_position, clampf(-20.0 + downed.linear_velocity.length() * 2.0, -18.0, -6.0))

func _release_friend(peer: int) -> void:
	var id := RouteRescue.id_for(peer)
	for carrier in held.keys():
		if held[carrier] == id:
			_drop(carrier)

func _down_count() -> int:
	return rescue.bodies.size() + rescue.lost.size()

## The campfire whose warmth reaches `at`, or null.
func _campfire_at(at: Vector3) -> Marker3D:
	if not _campfires:
		return null
	for fire: Node in _campfires.get_children():
		if fire is Marker3D and at.distance_to((fire as Marker3D).global_position) <= float(fire.get_meta("radius", 2.6)):
			return fire
	return null

## Host: standing by a campfire restores health at the fire's authored rate.
func _warm_at_campfires(delta: float) -> void:
	for peer: int in _peers:
		var current: float = float(health.get(peer, MAX_HEALTH))
		if current <= 0.0 or current >= MAX_HEALTH or not walkers.get(peer, false) or rescue.down(peer):
			continue
		var fire: Marker3D = _campfire_at((_peers[peer] as Node3D).global_position)
		if fire:
			health[peer] = minf(MAX_HEALTH, current + float(fire.get_meta("heal_per_second", 0.0)) * delta)

func _station_at(at: Vector3) -> int:
	if not _checkpoints:
		return RouteRescue.nearest_station(plan, at)
	for marker: Marker3D in _checkpoints.get_children():
		if at.distance_to(marker.global_position) <= float(marker.get_meta("radius", 2.2)):
			return marker.get_index()
	return -1

func _local_crouch() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_physical_key_pressed(KEY_CTRL)

func _local_controls() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return Vector2.ZERO
	return Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))).limit_length()

func _sync_carry_rotation(peer: int) -> void:
	var current: String = held.get(peer,"")
	if current != _rotation_item:
		if not Net.is_server() and not _rotation_item.is_empty():
			var previous: RigidBody3D = _held_item(_rotation_item)
			if previous:
				previous.remove_meta(ExpeditionGrip.CLEAR_CARRY)
				previous.remove_meta(ExpeditionGrip.PLACEMENT_CARRY)
				previous.remove_meta(ExpeditionGrip.PLACEMENT_WANTED)
		_rotation_item = current
		_carry_angles = Vector3.ZERO
		_carry_reach = 0.0
		_turn_remainder = Vector3.ZERO

@rpc("any_peer", "call_remote", "unreliable_ordered", 6)
func _receive_input(token: int, motion: Vector2, yaw: float, sprint := false, angles := Vector3.ZERO, rotated_item := "", crouch := false, sequence := 0, mode := 0, look_pitch := 0.0, swing := RouteWeapons.SWING_REST, carry_reach: float = 0.0) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.is_server() and token == seed_value and _peers.has(peer) and motion.is_finite() and is_finite(yaw) and angles.is_finite() and is_finite(look_pitch) and swing.is_finite() and is_finite(carry_reach):
		var valid_item: String = held.get(peer,"")
		var rotation := angles.clamp(Vector3.ONE*-PI,Vector3.ONE*PI) if valid_item == rotated_item else Vector3.ZERO
		var reach: float = clampf(carry_reach, MIN_CARRY_REACH, MAX_CARRY_REACH) if valid_item == rotated_item else 0.0
		_inputs[peer] = [motion.limit_length(),wrapf(yaw,-PI,PI),_physics_clock,sprint,rotation,valid_item,crouch,sequence,
			clampi(mode, 0, RouteWeapons.Mode.LOOK),clampf(look_pitch,-1.1,0.6),RouteWeapons.clamp_swing(swing),reach]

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
	var intact := not failed
	for peer in Net.players:
		if rescue.lost.has(peer):
			intact = false
		if float(health.get(peer, MAX_HEALTH)) <= 0.0:
			intact = false
	return {
		"finish": finished,
		"failed": failed,
		"level": level_number,
		"distance": _furthest_distance,
		"camps": _camps.size(),
		"intact": intact,
		"moments": _moments.duplicate(),
	}

# ---------------------------------------------------------------- filmed moments
## Host: something worth filming happened at `at`. Every peer checks whether its running
## video recording saw it; the host credits the first filmer and pays it out at settlement.
func _incident(kind: String, at: Vector3) -> void:
	if not Net.is_server() or Content.definition("moment", kind).is_empty():
		return
	for id: int in _incidents.keys():
		if _physics_clock - float(_incidents[id][1]) > 3.0:
			_incidents.erase(id)
	_incident_serial += 1
	_incidents[_incident_serial] = [kind, _physics_clock]
	if Net.players.size() > 1:
		_receive_incident.rpc(seed_value, _incident_serial, at)
	_receive_incident(seed_value, _incident_serial, at)

@rpc("authority", "call_remote", "reliable")
func _receive_incident(token: int, id: int, at: Vector3) -> void:
	if token != seed_value or not at.is_finite() or not _recording or _capture.audio_only or not _in_shot(at):
		return
	if Net.is_server():
		_credit_moment(1, id)
	else:
		_report_moment.rpc_id(1, seed_value, id)

## The point is inside the recording camera's view, near enough and not behind terrain.
func _in_shot(at: Vector3) -> bool:
	var eye: Vector3 = _camera.global_position
	if eye.distance_to(at) > 60.0 or not _camera.is_position_in_frustum(at):
		return false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, at, 1))
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(at) < 1.2

@rpc("any_peer", "call_remote", "reliable")
func _report_moment(token: int, id: int) -> void:
	if Net.is_server() and token == seed_value:
		_credit_moment(multiplayer.get_remote_sender_id(), id)

func _credit_moment(filmer: int, id: int) -> void:
	if not _incidents.has(id) or not _peers.has(filmer) or _held_behavior(filmer) != "camera":
		return
	var kind: String = _incidents[id][0]
	_incidents.erase(id)
	var moment: Dictionary = Content.definition("moment", kind)
	if int(_moments.get(kind, 0)) >= int(moment.get("limit", 0)):
		return
	_moments[kind] = int(_moments.get(kind, 0)) + 1
	if Net.players.size() > 1:
		_moment_filmed.rpc(seed_value, kind)
	_moment_filmed(seed_value, kind)

@rpc("authority", "call_remote", "reliable")
func _moment_filmed(token: int, kind: String) -> void:
	var moment: Dictionary = Content.definition("moment", kind)
	if token != seed_value or moment.is_empty() or not is_instance_valid(_moment_label):
		return
	_moment_label.text = "%s  +%s" % [str(moment["name"]), UIK.money(int(moment["money"]))]
	if _moment_tween:
		_moment_tween.kill()
	_moment_label.modulate.a = 1.0
	_moment_tween = create_tween()
	_moment_tween.tween_interval(2.2)
	_moment_tween.tween_property(_moment_label, "modulate:a", 0.0, 0.5)

func _check_finish() -> void:
	var box: BoxShape3D = _finish_zone.shape as BoxShape3D
	var bounds: AABB = AABB(-box.size * 0.5, box.size)
	var together: bool = true
	var arrived: int = 0
	for peer: int in _peers:
		if rescue.lost.has(peer):
			continue
		var body: Node3D = rescue.bodies.get(peer, _peers[peer])
		_furthest_distance = maxf(_furthest_distance, _distance_from_start(body.position))
		if bounds.has_point(_finish_zone.to_local(body.global_position)):
			arrived += 1
		else:
			together = false
	finished = together and arrived > 0

func _distance_from_start(position: Vector3) -> float:
	return Vector2(position.x - _start.x, position.z - _start.z).length()

func _water_at(position: Vector3, margin: float = 0.0) -> Marker3D:
	for zone: Marker3D in _wet_zones.get_children():
		var offset: Vector3 = zone.to_local(position)
		if zone.has_meta("half_extents"):
			var bounds: Vector2 = Vector2(zone.get_meta("half_extents")) + Vector2.ONE * margin
			if absf(offset.x) <= bounds.x and absf(offset.z) <= bounds.y:
				return zone
			continue
		var radii: Vector2 = Vector2(zone.get_meta("radii")) + Vector2.ONE * margin
		if (Vector2(offset.x, offset.z) / radii).length_squared() < 1.0:
			return zone
	return null

func _footing_at(position: Vector3) -> float:
	var water: Marker3D = _water_at(position)
	if not water:
		return 1.0
	var depth: float = water.global_position.y - position.y
	var wading: float = float(water.get_meta("wading_depth", 0.08))
	if depth <= wading:
		return 1.0
	var viscosity_depth: float = float(water.get_meta("viscous_depth", wading))
	var amount: float = smoothstep(wading, viscosity_depth, depth) if viscosity_depth > wading else 1.0
	return lerpf(1.0, float(water.get_meta("footing")), amount)

func _step_grounded_walk(peer: int, body: CharacterBody3D, heading: Vector3, sprint: bool, crouch: bool, delta: float) -> void:
	var movement: ExpeditionMovement = _movement[peer]
	var at: Vector3 = body.global_position
	var footing: float = _footing_at(at)
	var zone: Marker3D = _water_at(at)
	var breath: float = float(zone.get_meta("breath_seconds", 0.0)) if zone else 0.0
	var depth: float = zone.global_position.y - at.y if zone else 0.0
	if breath <= 0.0 or depth < 0.02:
		movement.step(body, heading, sprint, plan.current_at(at), delta, crouch, footing, footing > 0.3)
		return
	var remaining: float = 1.0 - smoothstep(0.08, 1.0, float(_drowning.get(peer, 0.0)) / breath)
	var stroke_speed: float = lerpf(0.41, 1.04, remaining)
	var wading: float = maxf(footing, stroke_speed / ExpeditionMovement.WALK)
	movement.step(body, heading, false, 0.0, delta, false, wading, false)
	if heading.length_squared() < 0.05:
		return
	var ahead: Vector3 = at + heading.normalized() * 0.55
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ahead + Vector3.UP * 2.5, ahead - Vector3.UP * 0.9, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	var bank: Vector3 = hit.get("position", at)
	if bank.y - at.y > 0.13:
		var uphill: float = minf(3.05, (bank.y - at.y) * 4.6) * lerpf(0.55, 1.0, remaining)
		body.velocity.y = maxf(body.velocity.y, uphill)

func _update_submersion(peer: int, body: CharacterBody3D, delta: float) -> bool:
	var water: Marker3D = _water_at(body.global_position)
	var breath: float = float(water.get_meta("breath_seconds", 0.0)) if water else 0.0
	if breath <= 0.0 or body.global_position.y + float(body.get_meta("eye_height", 1.45)) >= water.global_position.y:
		_drowning.erase(peer)
		return false
	var elapsed: float = float(_drowning.get(peer, 0.0)) + delta
	_drowning[peer] = elapsed
	if elapsed < breath:
		return false
	_drowning.erase(peer)
	_hurt(peer, MAX_HEALTH, Vector3.ZERO, true)
	return true

func _float_course_objects() -> void:
	for item: RigidBody3D in resources.active.values():
		var displacement: float = float(item.get_meta("water_displacement", 0.0))
		var bearing: float = float(item.get_meta("mud_bearing", 0.0))
		if item.freeze or (displacement <= 0.0 and bearing <= 0.0):
			continue
		var size: Vector3 = ExpeditionGrip.dimensions(item)
		var wet: bool = false
		for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			var at: Vector3 = item.to_global(Vector3(corner.x * size.x * 0.39, -size.y * 0.42, corner.y * size.z * 0.40))
			var water: Marker3D = _water_at(at)
			if not water or not water.has_meta("breath_seconds"):
				continue
			var depth: float = water.global_position.y - at.y
			if depth > 0.0:
				var arm: Vector3 = at - item.global_position
				var vertical_speed: float = (item.linear_velocity + item.angular_velocity.cross(arm)).y
				if displacement > 0.0:
					var lift: float = displacement * 9.8 * clampf(depth / 0.23, 0.0, 1.0) * 0.25
					item.apply_force(Vector3.UP * maxf(0.0, lift - vertical_speed * displacement * 0.62), arm)
				elif water.has_meta("mud_depth"):
					var compression: float = depth - float(water.get_meta("mud_depth"))
					if compression > 0.0:
						var pressure: float = compression * bearing * 0.25 - vertical_speed * item.mass * 1.45
						item.apply_force(Vector3.UP * clampf(pressure, 0.0, item.mass * 12.0), arm)
				wet = true
		if wet:
			var drag: Vector3 = Vector3(5.5, 4.8 if bearing > 0.0 else 0.0, 5.5)
			item.apply_central_force(-item.linear_velocity * drag * item.mass)
			item.apply_torque(-item.angular_velocity * item.mass * (1.4 if bearing > 0.0 else 0.7))

func _float_body_part(part: RigidBody3D) -> void:
	var water: Marker3D = _water_at(part.global_position)
	if not water or not water.has_meta("breath_seconds") or part.global_position.y >= water.global_position.y:
		return
	var lift: float = 9.8 + (water.global_position.y - 0.20 - part.global_position.y) * 36.0 - part.linear_velocity.y * 7.7
	part.apply_central_force(Vector3.UP * maxf(0.0, lift) * part.mass)

func _physics_process(delta: float) -> void:
	if not plan or not Net.online():
		return
	_physics_clock += delta
	if _rescue_hold_requested and (Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not Input.is_physical_key_pressed(KEY_F)):
		_release_rescue_input()
	var me := Net.my_id()
	_sync_carry_rotation(me)
	for peer: int in _peers:
		var body: CharacterBody3D = _peers[peer]
		body.collision_layer = WALKER_LAYER if walkers.get(peer, false) and not _seat_steps.has(peer) else 0
	if Net.is_server():
		_update_aim(delta)
		_prune_handholds()
		_update_thrown_props(delta)
		_update_flying_bodies()
		_inputs[me] = [_local_controls(),_yaw,_physics_clock,Input.is_physical_key_pressed(KEY_SHIFT),_carry_angles,_rotation_item,_local_crouch(),0,_aim_mode,_pitch,_swing,_carry_reach]
		for peer in _peers:
			var sample: Array = _inputs.get(peer, [Vector2.ZERO, 0.0, 0.0, false])
			var fresh := _physics_clock - float(sample[2]) <= INPUT_TIMEOUT
			var motion: Vector2 = sample[0] if fresh else Vector2.ZERO
			if _seat_steps.has(peer):
				_update_seated(peer, delta)
			elif walkers.get(peer, false):
				_walk(peer, motion, float(sample[1]), delta, bool(sample[3]), fresh and sample.size() > 6 and bool(sample[6]))
			elif jeep and peer == driver:
				_drive(motion, delta)
		_update_catch_requests()
		_update_drags(delta)
		_update_prop_actions(delta)
		_float_course_objects()
		_warm_at_campfires(delta)
		var protected: Dictionary = _protected_items()
		resources.recover_course(_recovery_y, protected)
		if jeep:
			jeep.settle_cabin(delta)
			jeep.animate_doors(_open_doors(), delta)
			for peer in _seat_slots:
				if not _seat_steps.has(peer):
					_update_seated(peer, delta)
			_update_loose_parts()
			for item in resources.active.values():
				jeep.update_cargo(item)
		for patient: int in rescue.bodies:
			var friend: RigidBody3D = rescue.bodies[patient]
			if jeep and RouteRescue.id_for(patient) not in held.values():
				jeep.update_cargo(friend)
			if not friend.freeze and friend.collision_layer == 2:
				_float_body_part(friend)
				var ragdoll: RouteRagdoll = RouteRescue.ragdoll(friend)
				if ragdoll and _water_at(friend.global_position):
					for part: Node in ragdoll.get_children():
						if part is RigidBody3D:
							_float_body_part(part)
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
		rescue.update_losses(plan, -_start.z, held, _recovery_y)
		if not finished and not failed:
			_check_finish()
		_settle_shot_bodies(delta)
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
		_update_aim(delta)
		_interpolate_network(delta)
		if jeep:
			jeep.animate_doors(_remote_doors, delta)
		_send_in -= delta
		if _send_in <= 0.0:
			# A swinging blade needs finer input for the host's hit sweep.
			_send_in = 0.025 if _aim_mode == RouteWeapons.Mode.SWING else 0.05
			_input_sequence += 1
			_receive_input.rpc_id(1,seed_value,_local_controls(),_yaw,Input.is_physical_key_pressed(KEY_SHIFT),_carry_angles,_rotation_item,_local_crouch(),_input_sequence,_aim_mode,_pitch,_swing,_carry_reach)
	if _route_audio:
		if jeep:
			_route_audio.update_engine(jeep, driver != 0, delta)
			_route_audio.update_doors(jeep, _open_doors() if Net.is_server() else _remote_doors)
		var state: ExpeditionMovement = _movement.get(me)
		_route_audio.update_heartbeat(state.stamina if state else 1.0, rescue.down(me), delta)
		for peer in _peers:
			if walkers.get(peer, false) and not _seat_steps.has(peer):
				var body: CharacterBody3D = _peers[peer]
				var grounded := _walker_grounded(peer)
				_route_audio.update_step(peer, body, grounded, _movement[peer].running, delta)
			else:
				_route_audio.reset_step(peer)

## Poses every explorer and places the view once per rendered frame, between physics ticks.
func _process(delta: float) -> void:
	if not plan or not Net.online():
		return
	# The view is worked out from the tick positions, then carried along by however far the
	# followed body has moved since that tick as drawn.
	_camera.position -= _view_shift
	_update_view(delta)
	var anchor: Node3D = _view_anchor()
	_view_shift = anchor.get_global_transform_interpolated().origin - anchor.global_position if anchor else Vector3.ZERO
	_camera.position += _view_shift

## The body the view follows: the explorer, their downed body, or the vehicle they ride.
func _view_anchor() -> Node3D:
	var me := Net.my_id()
	if _seat_slots.has(me) and not _seat_steps.has(me):
		return jeep
	if rescue.bodies.has(me):
		return rescue.bodies[me]
	return _peers.get(me)

func _sound_event(cue: String, at: Vector3, volume: float) -> void:
	_receive_sound(seed_value, cue, at, volume)
	if Net.is_server() and Net.players.size() > 1:
		_receive_sound.rpc(seed_value, cue, at, volume)

@rpc("authority", "call_remote", "unreliable", 5)
func _receive_sound(token: int, cue: String, at: Vector3, volume: float) -> void:
	if token == seed_value and _route_audio:
		Sfx.play_at(cue,at,volume,1.0,_route_audio,42.0)

static func _walk_facing(current: float, direction: Vector3, look: float, delta: float, align_view: bool) -> float:
	if align_view:
		return lerp_angle(current, look, 1.0 - exp(-delta * 25.0))
	if direction.length_squared() > 0.04:
		return lerp_angle(current, atan2(-direction.x, -direction.z), 1.0 - exp(-delta * 18.0))
	var look_delta: float = angle_difference(current, look)
	var feet_turn: float = look_delta - clampf(look_delta, -0.36, 0.36)
	return wrapf(current + feet_turn * (1.0 - exp(-delta * 12.0)), -PI, PI)

func _walk(peer: int, motion: Vector2, yaw: float, delta: float, sprint := false, crouch := false) -> void:
	var body: CharacterBody3D = _peers[peer]
	var carrying_item: RigidBody3D = _held_item(held.get(peer, ""))
	var building: bool = ExpeditionGrip.placeable(carrying_item)
	var direction := Basis(Vector3.UP, yaw) * Vector3(motion.x, 0.0, -motion.y)
	if _prop_actions.get(peer, [""])[0] == "get_up" or _field_rescues.has(peer) or _pulling.has(peer):
		direction = Vector3.ZERO
	var partner: Variant = _handholds.get(peer, _handholds.find_key(peer))
	var carrying_body := _carrying_body(peer)
	var aiming: Array = _inputs.get(peer, [])
	var align_view: bool = aiming.size() > 8 and _physics_clock - float(aiming[2]) <= INPUT_TIMEOUT \
		and int(aiming[8]) != RouteWeapons.Mode.NONE and held.has(peer)
	if building:
		body.rotation.y = yaw
	elif not carrying_body and partner == null and not _slaps.has(peer) and not _field_rescues.has(peer) and not _pulling.has(peer):
		body.rotation.y = _walk_facing(body.rotation.y, direction, yaw, delta, align_view)
	var hoisted := _dragged_limb(peer) if _pulling.has(peer) else null
	if partner != null or hoisted:
		var toward: Vector3 = (hoisted.global_position if hoisted else _peers[partner].position) - body.position
		if Vector2(toward.x, toward.z).length_squared() > 0.04:
			body.rotation.y = lerp_angle(body.rotation.y, atan2(-toward.x, -toward.z), 1.0 - exp(-delta * 12.0))
	var dragged := _dragged_limb(peer)
	if dragged:
		# The patient's weight slows the rescuer; a taut grip slows them further,
		# but never to a standstill, so the body is always drawn along.
		var separation := (body.global_position - dragged.global_position) * Vector3(1, 0, 1)
		var height := float(body.get_meta("eye_height", 1.45))
		var tension := smoothstep(height * 0.45, height * 0.85, separation.length())
		var pulling_away := maxf(0.0, direction.normalized().dot(separation.normalized())) if direction.length_squared() > 0.0001 else 0.0
		direction *= DRAG_SPEED * (1.0 - 0.45 * tension * pulling_away)
		if carrying_body:
			direction *= 0.55
	_step_grounded_walk(peer, body, direction, sprint and dragged == null, crouch, delta)
	var fall_speed := body.velocity.y
	body.move_and_slide()
	var drop: float = _landing_drop(body)
	if _update_submersion(peer, body, delta):
		return
	if body.position.y < _recovery_y:
		_drop(peer)
		_restore_walking_pose(body, body.get_meta("safe_ground", _start + Vector3.UP * 0.18))
		return
	if body.is_on_floor():
		body.set_meta("safe_ground", body.position + Vector3.UP * 0.04)
	# Only a long drop hurts: from FALL_INJURY_HEIGHTS of the explorer's own height the landing
	# knocks them down and costs health that grows with every further height fallen.
	var height: float = float(body.get_meta("height", 1.65))
	if drop >= height * FALL_INJURY_HEIGHTS:
		var damage: float = FALL_DAMAGE_AT_THRESHOLD + FALL_DAMAGE_PER_HEIGHT * (drop / height - FALL_INJURY_HEIGHTS)
		_hurt(peer,minf(damage,MAX_HEALTH),Vector3(body.velocity.x,0.2,body.velocity.z),true,"fall")
		return
	var weighted_support: bool = false
	for index in body.get_slide_collision_count():
		var contact: KinematicCollision3D = body.get_slide_collision(index)
		var item := contact.get_collider() as RigidBody3D
		var strike: float = _prop_strike_speed(peer, body, item, contact) if item and not _thrown_props.has(item) and not item.get_meta("wheel", false) else 0.0
		if strike > PROP_HIT_SPEED:
			_hurt(peer,clampf(item.mass*strike*0.65,4.0,80.0),item.linear_velocity*0.4,item.mass > 5.0)
			return
		if not weighted_support and item and not item.freeze and item.has_meta("grip_dimensions") and contact.get_normal().y >= cos(body.floor_max_angle):
			var mass: float = float(body.get_meta("mass", WALKER_MASS))
			var arm: Vector3 = contact.get_position() - item.global_position
			item.apply_force(Vector3.DOWN * mass * float(ProjectSettings.get_setting("physics/3d/default_gravity")), arm)
			if fall_speed < -1.5:
				item.apply_impulse(Vector3.DOWN * mass * -fall_speed, arm)
				_lever_launch(peer, item, arm, mass * -fall_speed)
			var standing: Dictionary = _standing_on.get(item, {})
			standing[peer] = [arm, _physics_clock]
			_standing_on[item] = standing
			weighted_support = true
	if held.has(peer) and not _drags.has(peer):
		var item: RigidBody3D = _held_item(held[peer])
		if item:
			var input: Array = _inputs.get(peer,[])
			var turnable := RouteWeapons.can_rotate(item, held[peer])
			var angles: Vector3 = input[4] if turnable and input.size() >= 6 and input[5] == held[peer] else Vector3.ZERO
			var reach: float = float(input[11]) if turnable and input.size() > 11 and input[5] == held[peer] else 0.0
			var facing: Transform3D = body.global_transform
			if turnable and input.size() > 1:
				facing.basis = Basis(Vector3.UP, float(input[1]))
			if building:
				if not _carry_anchors.has(held[peer]):
					return
				var anchor: Transform3D = _carry_anchors[held[peer]]
				var pitch: float = float(input[9]) if input.size() > 9 else 0.0
				var placement: Transform3D = ExpeditionGrip.placement_pose(facing, item, angles, reach, _eye_height(peer), pitch, anchor)
				var before: Transform3D = item.global_transform
				var allowed: Variant = ExpeditionGrip.constrain_placement(item, _prop_action_transform(peer, placement, body), facing, ExpeditionGrip.held_point(item, angles, reach, anchor), body, HELD_CLEARANCE_MASK, delta)
				if allowed != null:
					item.global_transform = allowed
					_carried_prop_impact(peer, item, anchor.origin, before, placement.basis, delta)
				return
			var pose := _weapon_pose(peer, body, item, delta) if RouteWeapons.handled(item) else ExpeditionGrip.carry_pose(facing, item, angles, reach, _eye_height(peer))
			if turnable:
				pose = ExpeditionGrip.constrain_carry(item, pose, body, HELD_CLEARANCE_MASK)
			var target := _prop_action_transform(peer, pose, body)
			var before := item.global_transform
			var melee: bool = RouteWeapons.mode_for(RouteWeapons.kind(item)) == RouteWeapons.Mode.SWING
			var swinging: bool = melee and input.size() > 8 and int(input[8]) == RouteWeapons.Mode.SWING and _physics_clock - float(input[2]) <= INPUT_TIMEOUT and _prop_actions.get(peer, []).is_empty()
			var sweep: bool = not melee
			if melee:
				var look: Vector2 = Vector2(input[1], input[9]) if input.size() > 9 else Vector2(body.rotation.y, 0.0)
				var last_look: Vector2 = item.get_meta("melee_look", look)
				sweep = swinging and bool(item.get_meta("melee_sweeping", false)) and not look.is_equal_approx(last_look)
				item.set_meta("melee_look", look)
				item.set_meta("melee_sweeping", swinging)
			item.global_transform = target
			if sweep:
				_held_tool_impacts(peer,item,before,delta)

## A player capsule can stop the held prop at contact. Sweep the input's angular step
## from the real pose so striking that capsule still counts as a hit.
func _carried_prop_impact(carrier: int, item: RigidBody3D, grip: Vector3, before: Transform3D, wanted: Basis, delta: float) -> void:
	var last: Basis = item.get_meta("last_prop_turn", before.basis)
	item.set_meta("last_prop_turn", wanted)
	if wanted.is_equal_approx(last) or _physics_clock < float(item.get_meta("next_swing_impact", 0.0)):
		return
	var swung: Basis = before.basis * last.inverse() * wanted
	var pivot: Vector3 = item.to_global(grip)
	var contact_pose := Transform3D(swung, pivot - swung * grip)
	var hit: Dictionary = _sweep_prop(item, before, contact_pose, carrier, delta, 3.6)
	if not hit.is_empty():
		item.set_meta("next_swing_impact", _physics_clock + 0.32)
		_apply_prop_hit(item, carrier, hit, 0.0)

# Held weapons are kinematic, so sweep their ends across the path taken this tick.
func _held_tool_impacts(carrier: int, item: RigidBody3D, before: Transform3D, delta: float) -> void:
	var item_kind := RouteWeapons.kind(item)
	var blade: Dictionary = RouteWeapons.melee(item_kind)
	if blade.is_empty():
		return
	if delta <= 0.0:
		return
	if _physics_clock >= float(item.get_meta("next_swing_sound", 0.0)):
		var tip: Vector3 = Vector3(0.0, 0.0, -ExpeditionGrip.dimensions(item).z * 0.5)
		if (item.global_transform * tip).distance_to(before * tip) / delta > 6.0:
			item.set_meta("next_swing_sound", _physics_clock + 0.45)
			_sound_event("swing", item.global_transform * tip, -12.0)
	if _physics_clock < float(item.get_meta("next_swing_impact",0.0)):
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
		var hit := get_world_3d().direct_space_state.intersect_ray(reach)
		var target_end: Vector3 = hit.get("position",end)
		for peer: int in _peers:
			if peer == carrier or not walkers.get(peer,false) or _seat_steps.has(peer):
				continue
			var player: CharacterBody3D = _peers[peer]
			var chest := player.position+Vector3.UP*0.93
			var face := player.position+Vector3.UP*float(player.get_meta("eye_height",1.45))
			var head_distance := Geometry3D.get_closest_point_to_segment(face,start,target_end).distance_to(face)
			var chest_distance := Geometry3D.get_closest_point_to_segment(chest,start,target_end).distance_to(chest)
			if minf(head_distance,chest_distance) > 0.37:
				continue
			item.set_meta("next_swing_impact",_physics_clock+0.32)
			var impulse := velocity.limit_length(8.0)*0.63+Vector3.UP*0.45
			# A full swing of a heavy blade knocks a teammate over.
			var damage: float = float(blade["damage"]) * clampf(speed / 7.5, 0.35, 1.25)
			var knockdown: bool = speed > 13.0 and int(blade["hands"]) > 1
			_hurt(peer,damage,impulse,knockdown)
			_send_melee_impact(carrier, item, speed)
			_sound_event("hit",face if head_distance < chest_distance else chest,-10.0)
			return
		if not hit.is_empty():
			var prop := hit.get("collider") as RigidBody3D
			if prop and not prop.freeze:
				prop.apply_central_impulse(velocity.limit_length(7.0)*minf(item.mass,4.0)*0.28)
			item.set_meta("next_swing_impact",_physics_clock+0.32)
			if not blade.is_empty():
				_send_melee_impact(carrier, item, speed)
			_sound_event(String(blade.get("hit_sound", "wood_hit")) if not blade.is_empty() else "wood_hit",target_end,-15.0)
			return

## Host: how far the walker dropped from the top of the airborne stretch that just ended, measured
## on the step they land (0 otherwise). A jump counts from its peak. Being placed somewhere
## (revival, recovery, getting out of the jeep) restarts the measure, and water at least half the
## explorer's height deep breaks a fall.
func _landing_drop(body: CharacterBody3D) -> float:
	var at: Vector3 = body.global_position
	var last: Vector3 = body.get_meta("fall_last", at)
	var apex: float = float(body.get_meta("fall_apex", at.y))
	body.set_meta("fall_last", at)
	var water: Marker3D = _water_at(at)
	if at.distance_to(last) > FALL_TELEPORT_DISTANCE or (water and water.global_position.y - at.y >= float(body.get_meta("height", 1.65)) * 0.5):
		apex = at.y
	if not body.is_on_floor():
		body.set_meta("fall_apex", maxf(apex, at.y))
		return 0.0
	body.set_meta("fall_apex", at.y)
	return maxf(0.0, apex - at.y)

## Host: how fast a loose prop drives into a walker at their contact, in m/s (0 or less when it does not).
## A prop under the feet, or one the walker stood on a moment ago, is footing: landing on a rock
## or log knocks it about, and that motion must not count as the rock hitting the person on it.
func _prop_strike_speed(peer: int, body: CharacterBody3D, item: RigidBody3D, contact: KinematicCollision3D) -> float:
	var normal: Vector3 = contact.get_normal()
	if normal.y >= cos(body.floor_max_angle):
		return 0.0
	var stood: Array = _standing_on.get(item, {}).get(peer, [])
	if not stood.is_empty() and _physics_clock - float(stood[1]) <= FOOTING_GRACE:
		return 0.0
	var at: Vector3 = contact.get_position()
	# only the prop's own motion counts: running into a resting rock is not the rock hitting you
	var surface: Vector3 = item.linear_velocity + item.angular_velocity.cross(at - item.global_position)
	return surface.dot(normal)

## Host: a landing on one end of a free prop throws whoever stands across its centre, scaled by the
## lander's momentum, the stander's mass and the ratio of their distances from the centre.
func _lever_launch(lander: int, item: RigidBody3D, arm: Vector3, momentum: float) -> void:
	var standing: Dictionary = _standing_on.get(item, {})
	var near := arm * Vector3(1, 0, 1)
	for peer: int in standing.keys():
		var entry: Array = standing[peer]
		if peer == lander or _physics_clock - float(entry[1]) > 0.1 or not walkers.get(peer, false) or not _peers.has(peer):
			standing.erase(peer)
			continue
		var far: Vector3 = (entry[0] as Vector3) * Vector3(1, 0, 1)
		if near.dot(far) >= 0.0:
			continue
		var ratio: float = far.length() / maxf(near.length(), 0.3)
		var speed: float = momentum / float(_peers[peer].get_meta("mass", WALKER_MASS)) * ratio * LEVER_LAUNCH_BOOST
		if speed < LEVER_LAUNCH_MIN_SPEED:
			continue
		standing.erase(peer)
		_knock_out(peer, (far.normalized() * 0.22 + Vector3.UP).normalized() * minf(speed, LEVER_LAUNCH_MAX_SPEED))
		_sound_event("wood_hit", item.global_position + entry[0], -4.0)

func _send_melee_impact(carrier: int, item: RigidBody3D, speed: float) -> void:
	var id: String = held.get(carrier, "")
	if _held_item(id) != item:
		return
	var strength: float = lerpf(0.45, 1.0, smoothstep(4.1, 13.0, speed))
	if carrier == Net.my_id():
		_receive_melee_impact(seed_value, id, strength)
	elif carrier > 1:
		_receive_melee_impact.rpc_id(carrier, seed_value, id, strength)

@rpc("authority", "call_remote", "unreliable", 5)
func _receive_melee_impact(token: int, id: String, strength: float) -> void:
	if token == seed_value and _aim_mode == RouteWeapons.Mode.SWING and held.get(Net.my_id(), "") == id:
		_melee_kick = maxf(_melee_kick, strength)

func _drive(motion: Vector2, delta: float) -> void:
	if finished or failed:
		return
	var target_speed: float = maxf(motion.y, 0.0) * RouteVehicle.GEAR_LIMITS[jeep.gear] * jeep.drive_condition()
	if jeep.gear < 0:
		target_speed = -target_speed
	var acceleration: float = 3.9 if motion.y > 0.0 else (8.0 if motion.y < 0.0 else 2.0)
	jeep.speed = move_toward(jeep.speed, target_speed, delta * acceleration)
	var turn: float = motion.x * signf(jeep.speed) * minf(absf(jeep.speed) * 0.38, 1.45) * delta
	var heading: float = wrapf(jeep.rotation.y - turn, -PI, PI)
	var axes: Basis = Basis(Vector3.UP, heading)
	var travel: Vector3 = -axes.z * jeep.speed * delta
	var target: Vector3 = jeep.position + travel
	var floor_y: float = _vehicle_floor(target)
	var front_y: float = _vehicle_floor(target - axes.z * 1.41)
	var rear_y: float = _vehicle_floor(target + axes.z * 1.41)
	var right_y: float = _vehicle_floor(target + axes.x * 1.1)
	var left_y: float = _vehicle_floor(target - axes.x * 1.1)
	var lean: Vector2 = jeep.road_lean()
	var falling: bool = floor_y < target.y - 0.65 or is_inf(floor_y)
	if falling:
		jeep.falling_speed -= 15.5 * delta
		target.y += jeep.falling_speed * delta
	else:
		var landing: float = maxf(0.0, -jeep.falling_speed)
		jeep.falling_speed = 0.0
		target.y = floor_y + 0.07
		if not is_inf(front_y) and not is_inf(rear_y) and not is_inf(left_y) and not is_inf(right_y):
			var slope: Vector2 = Vector2(atan2(front_y - rear_y, 2.82), atan2(right_y - left_y, 2.2))
			lean = lean.lerp(slope.clamp(Vector2(-0.44, -0.38), Vector2(0.44, 0.38)), minf(delta * 14.0, 1.0))
		if landing > 5.0:
			jeep.impact = Vector3.DOWN * landing
			_crash(travel / delta)
	if target.y < _recovery_y:
		jeep.set_road_pose(_vehicle_spawn.origin, _vehicle_spawn.basis.get_euler().y, Vector2.ZERO)
		jeep.speed = 0.0
		jeep.falling_speed = 0.0
		return
	if target.y > jeep.position.y + 0.47:
		jeep.speed = 0.0
		return
	var previous: Vector3 = jeep.position
	var impact_speed: float = absf(jeep.speed)
	if jeep.advance_to(target, heading, lean):
		jeep.progress = _distance_from_start(jeep.position)
		_hit_walkers_with_jeep(previous, impact_speed)
	else:
		_crash(travel / delta)

func _vehicle_floor(point: Vector3) -> float:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 1.15, point + Vector3.DOWN * 2.0, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	return -INF if hit.is_empty() else (hit["position"] as Vector3).y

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
		var ragdoll := _hurt(peer,clampf(9.0+impact_speed*6.4,0.0,120.0),impulse,true,"jeep")
		if ragdoll:
			ragdoll.angular_velocity = direction.cross(Vector3.UP)*2.4
			_sound_event("hit",chest,-9.0)
			jeep.speed *= 0.86

func _publish() -> void:
	_snapshot_serial += 1
	var poses := {}
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		var sample: Array = _inputs.get(peer, [])
		poses[peer] = [body.transform, _movement[peer].snapshot(body), int(sample[7]) if sample.size() > 7 else 0,
			float(_drowning.get(peer, 0.0))]
		var item_id: String = held.get(peer, "")
		var item: RigidBody3D = _held_item(item_id)
		if item and not _drags.has(peer):
			poses[peer].append([item_id, body.global_transform.affine_inverse() * item.global_transform])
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
	var route_state: Array = [finished, failed, health, _field_rescues, _pockets, _active_slots, _slaps, _drags, _prop_actions, _physics_clock, _handholds, _pulling, resources.equipment_remaining, _carry_anchors, _shot_deaths]
	var vehicle: Array = []
	if jeep:
		vehicle = [jeep.progress, jeep.lateral, jeep.speed, jeep.position.y, driver, jeep.glass_broken, _seat_slots, _seat_steps.keys(), _open_doors(), jeep.rotation.y, jeep.gear, jeep.missing_parts, jeep.position, jeep.road_lean()]
	for peer in Net.players:
		if peer != 1:
			_snapshot.rpc_id(peer, seed_value, route_state, vehicle, poses, walkers, held, states)
			for objects in batches:
				_object_snapshot.rpc_id(peer, seed_value, _snapshot_serial, objects, _physics_clock)

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _snapshot(token: int, route_state: Array, vehicle: Array, poses: Dictionary, seats: Dictionary, carried: Dictionary, downed: Dictionary) -> void:
	if token != seed_value:
		return
	finished = route_state[0]
	failed = route_state[1]
	health = route_state[2]
	_field_rescues = route_state[3]
	_pockets = route_state[4]
	_active_slots = route_state[5]
	_slaps = route_state[6]
	_drags = route_state[7]
	_prop_actions = route_state[8]
	_handholds = route_state[10]
	_pulling = route_state[11]
	resources.apply_equipment_usage(route_state[12])
	_carry_anchors = route_state[13]
	_shot_deaths = route_state[14]
	var host_time: float = float(route_state[9])
	_note_host_time(host_time)
	if jeep and not vehicle.is_empty():
		_vehicle_target = vehicle
		driver = vehicle[4]
		jeep.set_glass_broken(vehicle[5])
		_seat_slots = vehicle[6]
		_seat_steps.clear()
		for peer in vehicle[7]:
			_seat_steps[peer] = []
		_remote_doors = vehicle[8]
		jeep.gear = vehicle[10]
		var detached: Array = vehicle[11]
		for part in jeep.missing_parts.duplicate():
			if part not in detached:
				_remove_vehicle_part(part)
		for part in detached:
			_spawn_vehicle_part(part, false)
		_buffer_push("jeep", host_time, [vehicle[12], float(vehicle[9]), vehicle[13], float(vehicle[0])])
	walkers = seats
	held = carried
	for peer: int in rescue.bodies:
		if downed.has(peer) or not _peers.has(peer) or _prop_actions.get(peer, [""])[0] != "get_up":
			continue
		var body: CharacterBody3D = _peers[peer]
		if body.has_meta("visual"):
			var model: PlayerModel = body.get_meta("visual")
			model.capture_get_up_pose(RouteRescue.ragdoll(rescue.bodies[peer])._model)
	rescue.receive(downed, Net.players)
	for peer: int in downed:
		if downed[peer] != null:
			_buffer_push("body/%d" % peer, host_time, downed[peer][0])
	_sync_pocket_visibility()
	var me := Net.my_id()
	for peer in poses:
		if not _peers.has(peer):
			continue
		var record: Array = poses[peer]
		var motion: Array = record[1]
		_drowning[peer] = float(record[3])
		# Stamina is shown at once; velocity, footing, running and crouching are applied
		# with the pose at render time, so the animation matches where the body is drawn.
		_movement[peer].stamina = motion[0]
		if peer == me and _predicting:
			_remote_grounded[peer] = motion[3]
			_reconcile(record[0], int(record[2]) if record.size() > 2 else 0)
		_buffer_push(peer, host_time, [record[0], motion, record[4] if record.size() > 4 else []])

@rpc("authority", "call_remote", "unreliable", 3)
func _object_snapshot(token: int, serial: int, objects: Dictionary, at := -1.0) -> void:
	if token != seed_value:
		return
	_note_host_time(at)
	for id in objects:
		if resources.active.has(id) and (not _object_targets.has(id) or serial > int(_object_targets[id][0])):
			_object_targets[id] = [serial, objects[id]]
			_buffer_push("item/" + String(id), at, objects[id][0])

# ---------------------------------------------------------------- client smoothing
## Clients show the crew, the jeep, carried items and ragdolls this far behind the
## host, interpolating between two received snapshots instead of chasing the newest.
const INTERPOLATION_DELAY := 0.11
const MAX_EXTRAPOLATION := 0.12
## How much faster or slower than real time the render clock may run while it catches
## up with a new host clock estimate; a bigger gap than CLOCK_SNAP is jumped at once.
const CLOCK_SLEW := 0.06
const CLOCK_SNAP := 0.25
var _net_history := {}
var _clock_offset := NAN
var _render_offset := NAN

func _local_clock() -> float:
	return Time.get_ticks_usec() * 0.000001

## Tracks host time minus local time. Late packets lower the sample, so the estimate
## follows the freshest packets quickly and drifts down only slowly.
func _note_host_time(at: float) -> void:
	if at < 0.0:
		return
	var sample := at - _local_clock()
	if is_nan(_clock_offset) or absf(sample - _clock_offset) > 1.0:
		_clock_offset = sample
	elif sample > _clock_offset:
		_clock_offset = lerpf(_clock_offset, sample, 0.25)
	else:
		_clock_offset = lerpf(_clock_offset, sample, 0.02)

func render_time() -> float:
	return _local_clock() + (0.0 if is_nan(_render_offset) else _render_offset) - INTERPOLATION_DELAY

## Eases the render clock toward the host clock estimate, so a packet that arrives early
## or late never makes the interpolated crew skip forward or freeze.
func _advance_render_clock(delta: float) -> void:
	if is_nan(_clock_offset):
		return
	if is_nan(_render_offset) or absf(_clock_offset - _render_offset) > CLOCK_SNAP:
		_render_offset = _clock_offset
	else:
		_render_offset = move_toward(_render_offset, _clock_offset, delta * CLOCK_SLEW)

func _buffer_push(key: Variant, at: float, value: Variant) -> void:
	if at < 0.0:
		return
	var history: Array = _net_history.get(key, [])
	if not history.is_empty() and at <= float(history[-1][0]):
		return
	history.append([at, value])
	while history.size() > 2 and float(history[1][0]) < at - 1.0:
		history.pop_front()
	_net_history[key] = history

## [earlier, later, weight] around `at`; the weight runs past 1.0 for a short extrapolation.
func _buffer_sample(key: Variant, at: float) -> Array:
	var history: Array = _net_history.get(key, [])
	if history.is_empty():
		return []
	if history.size() == 1 or at <= float(history[0][0]):
		return [history[0][1], history[0][1], 0.0]
	for index in range(1, history.size()):
		var later: Array = history[index]
		if float(later[0]) >= at:
			var earlier: Array = history[index - 1]
			var span := maxf(float(later[0]) - float(earlier[0]), 0.001)
			return [earlier[1], later[1], (at - float(earlier[0])) / span]
	var last: Array = history[-1]
	var before: Array = history[-2]
	var gap := maxf(float(last[0]) - float(before[0]), 0.001)
	return [before[1], last[1], 1.0 + minf(at - float(last[0]), MAX_EXTRAPOLATION) / gap]

static func _blend_pose(a: Transform3D, b: Transform3D, weight: float) -> Transform3D:
	if weight <= 1.0:
		return a.interpolate_with(b, weight)
	return Transform3D(b.basis, b.origin + (b.origin - a.origin) * (weight - 1.0))

func _interpolate_network(delta: float) -> void:
	_advance_render_clock(delta)
	var at := render_time()
	var vehicle := _buffer_sample("jeep", at)
	if jeep and not vehicle.is_empty():
		var a: Array = vehicle[0]
		var b: Array = vehicle[1]
		var w: float = minf(vehicle[2], 1.0)
		jeep.set_road_pose((a[0] as Vector3).lerp(b[0], w), lerp_angle(a[1], b[1], w), (a[2] as Vector2).lerp(b[2], w))
		jeep.progress = lerpf(a[3], b[3], w)
		if not _vehicle_target.is_empty():
			jeep.speed = _vehicle_target[2]
	var me := Net.my_id()
	_update_prediction(delta)
	var carried_items: Dictionary = {}
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		var predicted: bool = peer == me and _predicting
		var sample := [] if predicted else _buffer_sample(peer, at)
		if not sample.is_empty():
			var earlier: Array = sample[0]
			var later: Array = sample[1]
			var weight: float = sample[2]
			var motion: Array = (later[1] if weight >= 0.5 else earlier[1]).duplicate()
			motion[2] = (earlier[1][2] as Vector3).lerp(later[1][2], minf(weight, 1.0))
			_movement[peer].receive(motion, body)
			_remote_grounded[peer] = motion[3]
		if _seat_slots.has(peer) and not _seat_steps.has(peer):
			body.global_transform = jeep.seat_pose(_seat_slots[peer])
			continue
		if sample.is_empty():
			continue
		var pose := _blend_pose(sample[0][0], sample[1][0], sample[2])
		if body.position.distance_to(pose.origin) <= 3.8:
			# Soak up the last few centimetres so a late packet does not show as a step.
			pose = body.transform.interpolate_with(pose, 1.0 - exp(-delta * 40.0))
		else:
			body.reset_physics_interpolation()
		if walkers.get(peer,false) and _remote_grounded.get(peer,false):
			var surface := terrain.ground_sample_y(pose.origin)
			if not is_nan(surface) and pose.origin.y < surface:
				pose.origin.y = surface+0.035
		body.transform = pose
		if peer != me:
			var id: String = held.get(peer, "")
			var item: RigidBody3D = _held_item(id)
			if item and not _drags.has(peer):
				var before: Array = sample[0][2]
				var after: Array = sample[1][2]
				if not after.is_empty() and after[0] == id:
					var relative: Transform3D = after[1]
					if not before.is_empty() and before[0] == id:
						relative = (before[1] as Transform3D).interpolate_with(relative, minf(sample[2], 1.0))
					item.global_transform = body.global_transform * relative
					item.collision_layer = 0
					carried_items[id] = true
	for id in _object_targets.keys():
		var item: RigidBody3D = resources.active.get(id)
		if not item:
			_object_targets.erase(id)
			_net_history.erase("item/" + String(id))
			continue
		var record: Array = _object_targets[id][1]
		if carried_items.has(id) or resources._installed(id) or resources.equipment_spent(id):
			continue
		if id == held.get(me, "") and ExpeditionGrip.placeable(item) and walkers.get(me, false) and _carry_anchors.has(id):
			var facing: Transform3D = Transform3D(Basis(Vector3.UP, _yaw), _peers[me].global_position)
			var anchor: Transform3D = _carry_anchors[id]
			var placement: Transform3D = ExpeditionGrip.placement_pose(facing, item, _carry_angles, _carry_reach, _eye_height(me), _pitch, anchor)
			var allowed: Variant = ExpeditionGrip.constrain_placement(item, _prop_action_transform(me, placement, _peers[me]), facing, ExpeditionGrip.held_point(item, _carry_angles, _carry_reach, anchor), _peers[me], HELD_CLEARANCE_MASK, delta)
			if allowed != null:
				item.global_transform = allowed
				item.collision_layer = 0
				# A turn the surroundings gave the load stays in the hands once it is past them.
				var turned: Basis = (allowed as Transform3D).basis.orthonormalized()
				if _prop_actions.get(me, []).is_empty() and not _turning_held() and not turned.is_equal_approx(placement.basis.orthonormalized()):
					_carry_angles = (facing.basis.inverse() * turned * anchor.basis.orthonormalized().inverse()).orthonormalized().get_euler()
				continue
		if id == held.get(me, "") and not ExpeditionGrip.placeable(item) and walkers.get(me, false) and _prop_actions.get(me, []).is_empty():
			var player: CharacterBody3D = _peers[me]
			if RouteWeapons.handled(item):
				item.global_transform = RouteWeapons.held_pose(player.global_transform, item, _eye_height(me), Vector2(_yaw, _pitch), _swing, _raise)
			elif RouteWeapons.can_rotate(item, id):
				var facing := Transform3D(Basis(Vector3.UP, _yaw), player.global_position)
				item.global_transform = ExpeditionGrip.constrain_carry(item, ExpeditionGrip.carry_pose(facing, item, _carry_angles, _carry_reach, _eye_height(me)), player, HELD_CLEARANCE_MASK)
			else:
				item.global_transform = ExpeditionGrip.carry_pose(player.global_transform, item)
			item.collision_layer = 0
			continue
		var sample := _buffer_sample("item/" + String(id), at)
		var target: Transform3D = record[0] if sample.is_empty() else _blend_pose(sample[0], sample[1], minf(sample[2], 1.0))
		item.transform = target if item.position.distance_to(target.origin) > 4.0 else item.transform.interpolate_with(target, 1.0 - exp(-delta * 40.0))
		item.collision_layer = 0 if id in held.values() else record[1]
	for peer: int in rescue.bodies:
		var body: RigidBody3D = rescue.bodies[peer]
		var sample := _buffer_sample("body/%d" % peer, at)
		if not sample.is_empty():
			var pose := _blend_pose(sample[0], sample[1], minf(sample[2], 1.0))
			if body.position.distance_to(pose.origin) > 3.0:
				body.transform = pose
				body.reset_physics_interpolation()
			else:
				body.transform = body.transform.interpolate_with(pose, 1.0 - exp(-delta * 40.0))

# ---------------------------------------------------------------- local prediction
## The client walks its own explorer at once and blends in the host's corrections,
## instead of waiting a round trip for every step.
var _predicting := false
var _predicted := {}
var _correction := Vector3.ZERO

func _can_predict(me: int) -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless" \
		and _peers.has(me) and walkers.get(me, false) and not _seat_steps.has(me) and not _seat_slots.has(me) \
		and not _drags.has(me) and not _field_rescues.has(me) and not _slaps.has(me) \
		and me not in _handholds.values() \
		and not rescue.down(me) and _prop_actions.get(me, [""])[0] not in ["body_windup", "body_throw", "get_up"]

func _update_prediction(delta: float) -> void:
	var me := Net.my_id()
	var allowed := _can_predict(me)
	if allowed != _predicting:
		_predicting = allowed
		_predicted.clear()
		_correction = Vector3.ZERO
	if not _predicting:
		return
	var body: CharacterBody3D = _peers[me]
	var motion := _local_controls()
	var direction := Basis(Vector3.UP, _yaw) * Vector3(motion.x, 0.0, -motion.y)
	if ExpeditionGrip.placeable(_held_item(held.get(me, ""))):
		body.rotation.y = _yaw
	elif not _slaps.has(me):
		body.rotation.y = _walk_facing(body.rotation.y, direction, _yaw, delta, _aim_mode != RouteWeapons.Mode.NONE)
	_step_grounded_walk(me, body, direction, Input.is_physical_key_pressed(KEY_SHIFT), _local_crouch(), delta)
	body.move_and_slide()
	var ground := terrain.ground_sample_y(body.position)
	if not is_nan(ground) and body.position.y < ground + 0.035:
		body.position.y = ground + 0.035
		body.velocity.y = maxf(body.velocity.y, -0.5)
	var share := _correction * (1.0 - exp(-delta * 6.0))
	body.position += share
	_correction -= share
	for sequence in _predicted:
		_predicted[sequence] += share
	_predicted[_input_sequence] = body.position

## Compares the host's position after input `sequence` with where this client had the
## explorer at that input, and folds the difference in over the next frames.
func _reconcile(host_pose: Transform3D, sequence: int) -> void:
	if not _predicted.has(sequence):
		return
	var error: Vector3 = host_pose.origin - _predicted[sequence]
	for old in _predicted.keys():
		if old <= sequence:
			_predicted.erase(old)
	if error.length() > 2.5:
		var body: CharacterBody3D = _peers[Net.my_id()]
		body.position += error
		body.reset_physics_interpolation()
		_correction = Vector3.ZERO
		for pending in _predicted:
			_predicted[pending] += error
		return
	_correction = error

func _held_behavior(peer: int) -> String:
	var id: String = held.get(peer,"")
	var kind: String = resources.equipment.get(id,"")
	return Content.item_behavior(kind)

func _holds_camera(peer: int) -> bool:
	return _held_behavior(peer) == "camera"

func _zoom_limit(gear: String) -> float:
	var item_id: String = resources.equipment.get(gear,"")
	return maxf(1.0,float(Content.definition("item",item_id).get("zoom_max",4.0)))

## First-person view for a raised blade, a gun at the shoulder or binoculars at the eyes.
func _update_weapon_view(peer: int) -> void:
	var item := _held_item(held.get(peer, ""))
	var item_kind := RouteWeapons.kind(item)
	var optic := 0
	_camera.immediate_look = _aim_mode == RouteWeapons.Mode.SWING
	_camera.aim_rate = 8.0 if _aim_mode == RouteWeapons.Mode.NONE else 32.0
	match _aim_mode:
		RouteWeapons.Mode.SWING:
			_camera.camera_aim = true
			_camera.fov_override = 72.0
		RouteWeapons.Mode.AIM:
			var spec: Dictionary = RouteWeapons.firearm(item_kind)
			# The view goes to the sights once the gun is most of the way up.
			_camera.camera_aim = _raise > 0.55
			_camera.optical_zoom = lerpf(1.0, float(spec.get("zoom", 1.2)), smoothstep(0.55, 1.0, _raise))
			if spec.get("scope", false) and _raise > 0.9:
				optic = 2
		RouteWeapons.Mode.LOOK:
			_camera.camera_aim = _raise > 0.75
			_camera.optical_zoom = lerpf(1.0, _lens_zoom, smoothstep(0.75, 1.0, _raise))
			if _raise > 0.75:
				optic = 1
	if _camera.uses_external_view() and _aim_mode in [RouteWeapons.Mode.AIM, RouteWeapons.Mode.LOOK]:
		_camera.camera_aim = false
		_camera.optical_zoom = 1.0
		optic = 0
	# Binoculars and a scope fill the view; the item itself would only block it.
	var hide := item if optic != 0 else null
	if _optic_hidden != hide:
		if is_instance_valid(_optic_hidden):
			_optic_hidden.show()
		if hide:
			hide.hide()
		_optic_hidden = hide
	_hud.set_optic(optic, _camera.optical_zoom, _aim_mode == RouteWeapons.Mode.AIM and _raise > 0.55 and optic == 0)
	_update_gun_hud()

func _update_camera_recording(peer: int, delta: float) -> void:
	var mode := _held_behavior(peer)
	var gear: String = held.get(peer,"") if mode in ["camera", "binoculars"] else ""
	if gear != _zoom_gear:
		_zoom_gear = gear
		_lens_zoom = 1.0 if mode != "binoculars" else 3.0
		_selfie = false
	var available := DisplayServer.get_name() != "headless" and mode in ["camera","mic"] and not failed and not finished and not rescue.down(peer) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var active := available and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var mic_active := active and mode == "mic"
	var preview := available and mode == "camera" and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_camera.camera_aim = (active and mode == "camera") or preview
	_camera.optical_zoom = _lens_zoom
	_camera.selfie = _selfie
	_camera.fov_override = 0.0
	_hud.set_viewfinder(_lens_zoom if _camera.camera_aim else 0.0)
	_update_weapon_view(peer)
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

func _slap_grip(peer: int) -> Dictionary:
	var player: CharacterBody3D = _peers[peer]
	var swing: Array = _slaps[peer]
	var t: float = swing[1]
	var height := float(player.get_meta("eye_height", 1.45))
	var contact := player.to_global(Vector3(0.0, height * 0.78, -height * 0.63))
	var other: CharacterBody3D = _peers.get(swing[0])
	if other:
		# The cheek and jaw rather than the eyes: the arm stays near shoulder height,
		# where the shirt sleeve can follow it.
		contact = other.position + Vector3.UP * (float(other.get_meta("eye_height", 1.45)) - 0.24)
		contact += player.global_basis.x * 0.08
	return {1: [slap_palm(player.global_transform, height, t, contact), player.global_basis.x, 0.0]} if t < 0.51 else {}

## The slap clip's full body turn suits the wind-up. From the strike on it would
## rotate the shoulders past the hand target, so the turn is reduced.
static func slap_body_weight(t: float) -> float:
	return lerpf(1.0, 0.22, smoothstep(0.14, 0.21, t))

## The clip leaves the right shoulder behind the chest at the strike, so the arm would
## pass through the body. The shoulders turn forward into the hit and back after it.
static func slap_shoulder_turn(t: float) -> float:
	return 0.45 * smoothstep(0.12, SLAP_CONTACT_TIME, t) * (1.0 - smoothstep(0.32, 0.48, t))

## Palm path of a standing slap. The wind-up draws the hand out to the side at chest
## height (not up behind the head, which tore the sleeve), the strike sweeps round the
## outside of the slapper's own face, and after the hit the hand returns in front of the chest.
static func slap_palm(player: Transform3D, height: float, t: float, contact: Vector3) -> Vector3:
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
	if t < SLAP_CONTACT_TIME:
		var s := pow(inverse_lerp(0.11, SLAP_CONTACT_TIME, t), 1.48)
		return windup.lerp(sweep, s).lerp(sweep.lerp(contact, s), s)
	if t < 0.29:
		return contact.lerp(follow, smoothstep(SLAP_CONTACT_TIME, 0.29, t))
	if t < 0.40:
		return follow.lerp(recover, smoothstep(0.29, 0.40, t))
	return recover.lerp(rest, smoothstep(0.40, 0.51, t))

func _slap_reaction(peer: int) -> float:
	for swing: Array in _slaps.values():
		if swing.size() > 2 and swing[2] and swing[0] == peer:
			return clampf(inverse_lerp(SLAP_CONTACT_TIME, SLAP_MOTION_DURATION, float(swing[1])), 0.0, 1.0)
	return -1.0

func _pose_water_struggle(peer: int, body: CharacterBody3D, model: PlayerModel, delta: float) -> bool:
	var zone: Marker3D = _water_at(body.global_position)
	var breath: float = float(zone.get_meta("breath_seconds", 0.0)) if zone else 0.0
	if breath <= 0.0:
		return false
	var water_height: float = zone.global_position.y
	var depth: float = water_height - body.global_position.y
	var eyes: float = float(body.get_meta("eye_height", 1.45))
	var intensity: float = smoothstep(eyes * 0.59, eyes * 0.95, depth)
	if intensity <= 0.0:
		return false
	var elapsed: float = float(_drowning.get(peer, 0.0))
	model.pose_drowning(water_height, eyes, clampf(elapsed / breath, 0.0, 1.0), intensity, _physics_clock, delta)
	return true

func _pose_ally_hand(peer: int, partner: int, model: PlayerModel, delta: float) -> void:
	var is_helper: bool = _handholds.has(peer)
	var helper: int = peer if is_helper else partner
	var lifter: CharacterBody3D = _peers[helper]
	var ally: CharacterBody3D = _peers[partner if is_helper else peer]
	var gap: Vector3 = ally.global_position - lifter.global_position
	var toward: Vector3 = (gap * Vector3(1, 0, 1)).normalized()
	var across: Vector3 = Vector3.UP.cross(-toward)
	var grounded: bool = _walker_grounded(peer)
	var center: Vector3 = lifter.position.lerp(ally.position, 0.50) + Vector3.UP * 0.94
	var hands: Dictionary = {}
	for side: int in [1, -1]:
		var contact: Vector3 = center + across * (side if is_helper else -side) * 0.19
		hands[side] = [contact, toward if is_helper else -toward, 0.95, 0.022, false]
	model.pose_partner_throw(hands, is_helper, 0.0, 0.0, 0.0, grounded, delta)


func _pose_reaching_for_ledge(peer: int, body: CharacterBody3D, model: PlayerModel, delta: float) -> bool:
	var grounded: bool = _walker_grounded(peer)
	if held.has(peer) or (not grounded and body.velocity.y < -1.0):
		return false
	for other: int in _peers:
		if other == peer or not walkers.get(other, false) or held.has(other):
			continue
		var partner: CharacterBody3D = _peers[other]
		var other_grounded: bool = _walker_grounded(other)
		var offset: Vector3 = body.position - partner.position
		var is_helper: bool = grounded and not other_grounded and partner.velocity.y > -1.0 and offset.y > 0.55
		var is_jumping: bool = not grounded and other_grounded and offset.y < -0.55
		if not (is_helper or is_jumping) or absf(offset.y) > 2.48 or Vector2(offset.x, offset.z).length() > 1.32:
			continue
		var high: CharacterBody3D = body if is_helper else partner
		var low: CharacterBody3D = partner if is_helper else body
		var aim: Vector3 = partner.position - body.position
		var facing: Vector3 = -Basis(Vector3.UP, _yaw).z if peer == Net.my_id() else -body.basis.z
		if is_helper and facing.dot(Vector3(aim.x, 0.0, aim.z).normalized()) < 0.28:
			continue
		var yaw: float = atan2(-aim.x, -aim.z)
		model.rotation.y = angle_difference(body.rotation.y, yaw)
		var across: Vector3 = Vector3.UP.cross((high.position - low.position) * Vector3(1, 0, 1)).normalized()
		model.pose_partner_pull(_ledge_wrist_target(high, low), across if is_helper else -across, is_helper, 0.0, grounded, delta)
		return true
	return false

func _update_view(delta: float) -> void:
	var me := Net.my_id()
	var is_driving := me == driver
	var local: CharacterBody3D = _peers.get(me)
	var state: ExpeditionMovement = _movement.get(me)
	var seated := _seat_slots.has(me)
	if seated != _camera_is_seated:
		_yaw = 0.0 if seated else wrapf(_yaw + jeep.rotation.y + _view_seat_yaw, -PI, PI)
		_camera_is_seated = seated
	var on_foot: bool = walkers.get(me, false) and local != null
	_camera.carry_view = on_foot and not seated and (ExpeditionGrip.placeable(_held_item(held.get(me, ""))) or _carrying_body(me))
	var grounded: bool = on_foot and _walker_grounded(me)
	var speed_m := Vector2(local.velocity.x, local.velocity.z).length() if on_foot else 0.0
	var running := state != null and state.running
	var focus := (jeep.position if jeep else _start) + Vector3.UP * 1.48
	var eye := focus
	var orientation := (jeep.rotation.y if jeep else 0.0) + _yaw
	var distance := 5.0
	var view_pitch := _pitch
	if seated:
		_view_seat_yaw = RouteVehicle.seat_yaw(int(_seat_slots[me]))
		eye = jeep.seat_eye(int(_seat_slots[me]), float(local.get_meta("eye_height", 1.45)))
		if _seat_steps.has(me):
			eye = local.position + Vector3.UP * minf(float(local.get_meta("eye_height", 1.45)), 1.55)
		focus = eye
		orientation = jeep.rotation.y + _view_seat_yaw + clampf(wrapf(_yaw, -PI, PI), -1.4, 1.4)
		view_pitch = clampf(_pitch, -0.53, 0.42)
	elif rescue.bodies.has(me):
		focus = rescue.bodies[me].position + Vector3.UP * 0.45
		eye = focus
		orientation = _yaw
	elif on_foot or _seat_steps.has(me):
		_view_crouch = lerpf(_view_crouch, 1.0 if state and state.crouching and on_foot else 0.0, 1.0 - exp(-delta * 10.0))
		var eye_height: float = float(local.get_meta("eye_height", 1.45)) - 0.42 * _view_crouch
		var recovery: Array = _prop_actions.get(me, [])
		if not recovery.is_empty() and recovery[0] == "get_up":
			eye_height = lerpf(0.51, eye_height, smoothstep(0.0, BODY_GET_UP_TIME, float(recovery[1])))
		focus = local.position + Vector3.UP * (eye_height - 0.20)
		# The eye point is the middle of the big toy head; first person looks from nearer the
		# eyes at its front, so the folded neck stays behind the camera.
		eye = local.position + Vector3.UP * eye_height + Basis(Vector3.UP, _yaw) * Vector3.FORWARD * FIRST_PERSON_FORWARD
		orientation = _yaw
		distance = 3.65
		if _field_rescues.has(me):
			var patient: RigidBody3D = rescue.bodies.get(int(_field_rescues[me][0]))
			if patient:
				orientation = local.rotation.y - 2.54
				view_pitch = -0.34
				distance = 2.85
				var midpoint: Vector3 = local.position.lerp(patient.position, 0.58)
				var orbit_offset: Vector3 = Basis.from_euler(Vector3(view_pitch, orientation, 0.0)) * Vector3(0.92, 0.43, 0.0)
				focus = midpoint + Vector3.UP * 0.56 - orbit_offset
	if grounded and _view_fall_speed < -2.3:
		_camera.impact(clampf((-_view_fall_speed - 2.0) * 0.065, 0.0, 0.48))
	_view_fall_speed = local.velocity.y if on_foot and not grounded else 0.0
	if _camera.view_mode == ExpeditionView.ViewMode.FRONT and on_foot:
		orientation = local.global_rotation.y
		view_pitch = 0.0
	var reaction := _slap_reaction(me)
	if reaction >= 0.0 and (_view_slap_reaction < 0.0 or reaction < _view_slap_reaction):
		_camera.impact(0.24)
	_view_slap_reaction = reaction
	_update_camera_recording(me,delta)
	var ride := 0.0
	if seated and not _seat_steps.has(me):
		var roll := absf(jeep._visual.rotation.z)
		var pitch_incline := absf(jeep._visual.rotation.x)
		ride = smoothstep(0.35, 4.6, absf(jeep.speed)) * clampf(0.09 + (roll + pitch_incline) * 0.48, 0.09, 0.29)
	_camera.follow(focus, eye, orientation, view_pitch, distance, seated, speed_m, running, grounded, delta, ride)
	var drawn_items: Dictionary = {}
	var local_item := _held_item(held.get(me, ""))
	var melee_visual: Node3D = local_item.get_node_or_null("Visual") if local_item and _aim_mode == RouteWeapons.Mode.SWING else null
	if _melee_visual != melee_visual:
		_melee_visual = melee_visual
		_melee_kick = 0.0
	_melee_kick *= exp(-delta * 19.0)
	for patient: RigidBody3D in rescue.bodies.values():
		var proxy: RouteRagdoll = RouteRescue.ragdoll(patient)
		proxy.limb_reactions.clear()
		proxy.torso_press = 0.0
	for attempt: Array in _field_rescues.values():
		var patient: RigidBody3D = rescue.bodies.get(attempt[0])
		if patient:
			RouteRescue.pose_field_patient(RouteRescue.ragdoll(patient), float(attempt[1]))
	for peer: int in _plant_time.keys():
		if not _shot_deaths.has(peer) or not rescue.bodies.has(peer):
			_plant_time.erase(peer)
	for peer: int in _shot_deaths:
		var shot_body: RigidBody3D = rescue.bodies.get(peer)
		if not shot_body:
			continue
		_plant_time[peer] = float(_plant_time.get(peer, 0.0)) + delta
		if _plant_posed(peer):
			RouteRescue.pose_face_plant(RouteRescue.ragdoll(shot_body), float(_plant_time[peer]))
	for peer in _peers:
		var body: CharacterBody3D = _peers[peer]
		var in_cabin := _seat_slots.has(peer)
		var local_blade: bool = peer == me and is_instance_valid(_melee_visual)
		var melee_view: bool = local_blade and not _camera.uses_external_view() and _camera.global_position.distance_squared_to(eye) < 0.30
		# In first person the own body stays in view without its head, so hands and held items show.
		var own_view: bool = peer == me and _camera.hides_walker(eye) and not (_camera.camera_aim and _selfie)
		body.visible = walkers.get(peer, false) or in_cabin or _seat_steps.has(peer)
		var model: PlayerModel = body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
		if model:
			model.set_headless(melee_view or own_view)
			# Through binoculars or a scope the view is the lens alone: no hands at its edges.
			model.visible = not (peer == me and is_instance_valid(_optic_hidden) and not _optic_hidden.visible)
		if not body.visible or not model:
			continue
		model.set_pack_items(_stowed_kinds(peer))
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		var on_ground: bool = _walker_grounded(peer)
		var airborne: float = 0.0 if on_ground else float(_air_pose_time.get(peer, 0.0)) + delta
		_air_pose_time[peer] = airborne
		var anim := PlayerModel.A.IDLE
		if in_cabin and not _seat_steps.has(peer):
			anim = PlayerModel.A.SIT
		elif _seat_steps.has(peer) or _field_rescues.has(peer) or (_movement[peer].crouching and on_ground):
			anim = PlayerModel.A.CROUCH
		elif _drags.has(peer):
			anim = PlayerModel.A.WALK if speed > 0.45 else PlayerModel.A.IDLE
		elif not on_ground and (airborne >= AIR_POSE_DELAY or body.velocity.y > AIR_POSE_RISE):
			anim = PlayerModel.A.AIR
		elif speed > 0.45:
			anim = PlayerModel.A.RUN if _movement[peer].running or speed > ExpeditionMovement.WALK + 0.35 else PlayerModel.A.WALK
		var look_yaw := wrapf(_yaw - body.rotation.y, -PI, PI) if peer == me and not in_cabin else 0.0
		var follows_view: bool = peer == me and not in_cabin and _aim_mode != RouteWeapons.Mode.NONE
		model.rotation.y = look_yaw if follows_view else 0.0
		model.animate(anim, 0.0, speed, delta, false, 0.0 if follows_view else look_yaw, _movement[peer].running, body.velocity.y)
		var get_up: Array = _prop_actions.get(peer, [])
		if not get_up.is_empty() and get_up[0] == "get_up":
			model.pose_get_up(float(get_up[1]) / BODY_GET_UP_TIME, delta)
			continue
		if _pose_water_struggle(peer, body, model, delta):
			continue
		var partner: Variant = _handholds.get(peer, _handholds.find_key(peer))
		if partner != null and _peers.has(partner):
			_pose_ally_hand(peer, int(partner), model, delta)
			continue
		if _pose_reaching_for_ledge(peer, body, model, delta):
			continue
		var item := _held_item(held[peer]) if held.has(peer) else null
		var weapon_mode: int = RouteWeapons.mode_for(RouteWeapons.kind(item))
		var melee_item: bool = weapon_mode == RouteWeapons.Mode.SWING
		var visual: Node3D = item.get_node_or_null("Visual") if item else null
		var item_pose: Transform3D = item.global_transform if item else Transform3D.IDENTITY
		var pickup: Variant = _carry_anchors.get(held.get(peer, ""))
		if melee_view and item:
			var low: Transform3D = RouteWeapons.melee_carry_pose(body.global_transform, item, _eye_height(peer))
			var raised: Transform3D = _camera.get_camera_transform() * RouteWeapons.melee_view_pose(item, _swing, _melee_kick)
			item_pose = low.interpolate_with(raised, smoothstep(0.0, 1.0, _raise))
		var grip: Dictionary = {}
		if item:
			var grip_frame: Transform3D = model.global_transform if melee_item else body.global_transform
			grip = RouteWeapons.contacts(item, grip_frame.basis, item_pose) if melee_view else ExpeditionGrip.contacts(item, grip_frame, pickup)
		var limb := _dragged_limb(peer)
		if limb and _pulling.has(peer):
			var now: float = _physics_clock if Net.is_server() else render_time()
			var load: float = smoothstep(0.0, HOIST_TIME * 0.5, now - float(_pulling[peer]))
			var reach: Vector3 = (limb.global_position - body.global_position) * Vector3(1, 0, 1)
			model.pose_partner_pull(limb.global_position, Vector3.UP.cross(-reach.normalized()), true, load, on_ground, delta)
			continue
		if limb:
			var throw_action: Array = _prop_actions.get(peer, [])
			var throwing_body: bool = not throw_action.is_empty() and throw_action[0] in ["body_windup", "body_throw"]
			if throwing_body:
				var pose_time: float = minf(float(throw_action[1]), BODY_WINDUP_TIME) if throw_action[0] == "body_windup" else float(throw_action[1])
				var load: float = smoothstep(BODY_TURN_TIME, BODY_WINDUP_TIME, pose_time)
				var drive: float = smoothstep(BODY_WINDUP_TIME, BODY_THROW_RELEASE, pose_time)
				var contacts: Dictionary = _body_hold_contacts(body, limb) if pose_time >= BODY_TURN_TIME else {}
				model.pose_partner_throw(contacts, true, load, drive, 1.0, on_ground, delta)
				continue
			if _movement[peer].crouching:
				model.pose_rescue_stance(Vector3(0.11, 0.0, 0.0), 0.36, 0.0)
			else:
				model.pose_rescue_stance(Vector3(0.16, 0.0, 0.0), 0.08, 0.0)
			var approach := body.global_position + Vector3.UP * (0.56 if _movement[peer].crouching else 0.78)
			var right := _limb_contact(limb, approach + body.global_basis.x * 0.30)
			model.pose_drag_grip(right[0], right[1], delta)
			continue
		if in_cabin and not _seat_steps.has(peer):
			grip = jeep.steering_grip() if peer == driver else jeep.passenger_grip(int(_seat_slots[peer]))
		if _field_rescues.has(peer):
			var attempt: Array = _field_rescues[peer]
			var patient: RigidBody3D = rescue.bodies.get(attempt[0])
			if patient:
				RouteRescue.pose_field_rescuer(model, body.global_transform, RouteRescue.ragdoll(patient), float(attempt[1]), delta)
				continue
		var prop_action: Array = _prop_actions.get(peer, [])
		var prop_throw: bool = not prop_action.is_empty() and prop_action[0] in ["prop_windup", "throw"]
		if not prop_throw:
			model.clear_throw_grip()
		var releasing_prop: bool = prop_throw and prop_action[0] == "throw" and not item
		var throw_drive: float = 0.0
		if not prop_action.is_empty():
			var elapsed: float = prop_action[1]
			if prop_action[0] == "lift":
				var load := smoothstep(0.0, 0.10, elapsed) * (1.0 - smoothstep(0.12, PROP_LIFT_TIME, elapsed))
				model.pose_rescue_stance(Vector3(-0.35, 0.0, 0.0) * load, load * 0.70, 0.0)
			elif prop_action[0] == "body_throw":
				model.pose_partner_release(elapsed - BODY_THROW_RELEASE, BODY_THROW_TIME - BODY_THROW_RELEASE, delta)
				continue
			elif prop_throw:
				var phase: Vector2 = _prop_throw_phase(elapsed, prop_action[0] == "throw")
				throw_drive = phase.y
				var follow: float = phase.y * (1.0 - smoothstep(PROP_THROW_RELEASE, PROP_THROW_TIME, elapsed))
				model.pose_rescue_stance(Vector3(0.24 * phase.x - 0.43 * follow, -0.12 * phase.x + 0.10 * follow, 0.09 * phase.x), 0.32 * phase.x + 0.10 * follow, -0.38 * phase.x + 0.65 * follow)
				model.twist_upper_body(-0.28 * phase.x + 0.22 * follow)
		var recoil := _slap_reaction(peer)
		if recoil >= 0.0:
			model.pose_impact("hit", recoil)
		if _slaps.has(peer):
			var slap_time := float(_slaps[peer][1])
			model.pose_impact("slap", slap_time / SLAP_MOTION_DURATION, slap_body_weight(slap_time))
			model.twist_upper_body(slap_shoulder_turn(slap_time))
			grip = _slap_grip(peer)
		if melee_item and prop_action.is_empty() and not in_cabin:
			var height: float = _eye_height(peer)
			var rise: float = item_pose.origin.y - body.global_position.y
			var raise: float = _raise if peer == me else float(_raises.get(peer, smoothstep(height * 0.52, height * 0.68, rise)))
			model.pose_tool_swing(model.global_basis.inverse() * RouteWeapons.swing_direction(item, item_pose), delta, smoothstep(0.0, 1.0, raise) * (0.85 if melee_view else 1.0))
		# Spine, chest and head follow a raised gun or binoculars.
		elif item and prop_action.is_empty() and not in_cabin:
			RouteWeapons.pose_body(model, body.global_transform, item, _eye_height(peer))
		# Fit the hold after the load has moved the shoulders.
		if item and not RouteWeapons.handled(item) and prop_action.is_empty() and not in_cabin and not _drags.has(peer):
			var load_at: Vector3 = item_pose * (pickup as Transform3D).origin if pickup is Transform3D else item_pose.origin
			model.pose_carry_posture(load_at, clampf(item.mass / 30.0, 0.0, 1.0), delta)
		var item_grip: bool = item != null and not in_cabin and not _slaps.has(peer)
		var building_grip: bool = item_grip and ExpeditionGrip.placeable(item)
		var fitted_grip: bool = false
		if item_grip and visual:
			if not building_grip and (prop_action.is_empty() or prop_throw) and not ExpeditionGrip.held_high(item, body.global_transform):
				var front_margin: float = -1.0
				var authored_pose: bool = Content.item_value(RouteWeapons.kind(item), "hold_position") is Array
				if melee_item or (weapon_mode == RouteWeapons.Mode.NONE and not authored_pose):
					front_margin = 0.10
				elif weapon_mode == RouteWeapons.Mode.AIM:
					front_margin = 0.075
				var wrist_above_shoulder: float = INF
				if melee_item and not prop_throw and grip.has(1) and grip.has(-1):
					wrist_above_shoulder = lerpf(-0.13, 0.16, smoothstep(0.15, 0.90, -item_pose.basis.z.y))
				var offset: Vector3 = model.fit_grip(grip, RouteWeapons.face_side(item, item_pose), front_margin, wrist_above_shoulder)
				# At launch the displayed item must meet the actual rigid body.
				offset *= 1.0 - smoothstep(0.55, 1.0, throw_drive)
				item_pose.origin += offset
				ExpeditionGrip.shift_contacts(grip, offset)
				fitted_grip = front_margin >= 0.0
			# Held visuals follow the same render frame as the hands. The rigid body
			# stays at the host's collision pose and takes over again on release.
			var holder_motion: Transform3D = body.get_global_transform_interpolated() * body.global_transform.affine_inverse()
			if not visual.top_level:
				visual.top_level = true
			visual.global_transform = holder_motion * item_pose
			drawn_items[peer] = visual
		var steady_elbows: bool = item_grip and melee_item and (prop_action.is_empty() or prop_throw) and grip.has(1) and grip.has(-1)
		if releasing_prop:
			model.pose_prop_release(maxf(0.0, float(prop_action[1]) - PROP_THROW_RELEASE), PROP_THROW_TIME - PROP_THROW_RELEASE)
		elif building_grip and not prop_throw:
			model.pose_item_grip(grip, delta, false, false, pickup is Transform3D)
		elif item_grip and (prop_throw or (melee_item and prop_action.is_empty())):
			model.pose_item_grip(grip, delta, not fitted_grip and not melee_view, steady_elbows, building_grip and pickup is Transform3D)
			if prop_throw:
				model.remember_throw_grip(grip)
		else:
			var firearm_elbows: bool = item_grip and weapon_mode == RouteWeapons.Mode.AIM and prop_action.is_empty()
			model.pose_grip(grip, delta, not fitted_grip and not melee_view, firearm_elbows, false)
	for fitted: Node3D in _fitted_visuals.values():
		if is_instance_valid(fitted) and fitted not in drawn_items.values():
			fitted.top_level = false
			fitted.transform = Transform3D.IDENTITY
	_fitted_visuals = drawn_items
	_update_player_tags()
	_over_for = _over_for + delta if failed or finished else 0.0
	if not settlement_error.is_empty():
		_result_label.text = settlement_error
	elif failed or finished:
		var result: String = "Команда загинула" if failed else "Рівень %d пройдено" % level_number
		_result_label.text = result if failed else result + " · повернення за %d с" % ceili(maxf(0.0, RETURN_DELAY - _over_for))
		if Net.is_server() and _over_for >= RETURN_DELAY:
			get_parent().end_journey.call_deferred()
	var can_return: bool = failed or finished or not settlement_error.is_empty()
	_result_label.visible = can_return
	_leave_button.text = "Повторити збереження" if not settlement_error.is_empty() else "Повернутися до табору"
	_leave_button.visible = can_return and not _pause_menu.visible
	if can_return:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_aimed_item = ""
	_aimed_prop_point = Vector3.INF
	_aimed_limb = ""
	var hints := []
	var can_aim := on_foot and not failed and not finished and not rescue.down(me) and not _camera.camera_aim and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var rescue_attempt: Array = _field_rescues.get(me, [])
	var rescuing: bool = can_aim and not rescue_attempt.is_empty()
	if can_aim:
		if _handholds.has(me):
			hints.append(["F","Відпустити руку"])
			hints.append(["Q","Утримуй для підготовки, відпусти для кидка"])
		elif me in _handholds.values() or _pulling.has(me):
			hints.append(["F","Відпустити руку"])
		elif rescuing:
			hints.append(["F","Продовжуй утримувати для реанімації"])
		elif _drags.has(me):
			hints.append(["F","Відпустити"])
			var windup: Array = _prop_actions.get(me, [])
			hints.append(["Q","Відпусти, щоб кинути" if not windup.is_empty() and windup[0] == "body_windup" else "Утримуй для кидка"])
		elif held.has(me):
			if _holds_camera(me):
				hints.append(["ПКМ","Видошукач"])
				hints.append(["ЛКМ","Запис"])
				hints.append(["C","Селфі"])
			else:
				var holding := _held_item(held[me])
				match RouteWeapons.mode_for(RouteWeapons.kind(holding)):
					RouteWeapons.Mode.SWING:
						hints.append(["ЛКМ","Утримуй і замахуйся мишею" if _aim_mode != RouteWeapons.Mode.SWING else "Замах мишею"])
					RouteWeapons.Mode.AIM:
						hints.append(["ПКМ","Прицілитися"])
						if _aim_mode == RouteWeapons.Mode.AIM:
							hints.append(["ЛКМ","Постріл"])
					RouteWeapons.Mode.LOOK:
						hints.append(["ЛКМ","Дивитися"])
						if _aim_mode == RouteWeapons.Mode.LOOK:
							hints.append(["Колесо","Зум"])
					_:
						if RouteWeapons.can_rotate(holding, held[me]):
							if _turning_held():
								hints.append(["Миша","Нахиляти" if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else "Повертати"])
								hints.append(["Ctrl","Кроком 15°"])
							else:
								hints.append(["ЛКМ + миша","Нахиляти"])
								hints.append(["ПКМ + миша","Повертати"])
								hints.append(["СКМ","Вирівняти"])
							hints.append(["Колесо","Далі / ближче, на голову"])
				if _held_behavior(me) == "mic":
					hints.append(["ЛКМ","Запис звуку"])
			hints.append(["G","Покласти"])
			var windup: Array = _prop_actions.get(me, [])
			hints.append(["Q","Відпусти, щоб кинути" if not windup.is_empty() and windup[0] == "prop_windup" else "Утримуй для кидка"])
		else:
			_aimed_item = _aimed_pickup(local)
			if not _aimed_item.is_empty():
				if _aimed_item.begins_with(ALLY_TARGET):
					hints.append(["F","Підняти друга"])
				else:
					var label := resources.item_name(_aimed_item)
					hints.append(["F","Волочити напарника" if not _aimed_limb.is_empty() else "Підняти " + label])
			elif jeep and local.position.distance_to(jeep.position) < 4.4 and absf(jeep.speed) < 0.8:
				hints.append(["E","Сісти в джип"])
		if not held.has(me) and not _handholds.has(me) and not me in _handholds.values() and _slap_target(me) != 0:
			hints.append(["ЛКМ","Ляпас"])
		if not rescuing and _held_behavior(me) == "medkit" and _nearby_patient(me) != 0:
			hints.push_front(["F","Утримуй, щоб реанімувати"])
		if not rescuing and _station_at(local.position) >= 0:
			hints.append(["H","Відпочити"])
		if not rescuing and not rescue.lost.is_empty() and _campfire_at(local.position):
			hints.append(["E","Повернути втрачених напарників"])
	_hud.set_inventory(_inventory_names(me),int(_active_slots.get(me,0)),on_foot and not failed and not finished and not _recording,_inventory_kinds(me))
	var throw_charge: Array = _prop_actions.get(me, [])
	var charging: bool = can_aim and not throw_charge.is_empty() and throw_charge[0] == "body_windup" and float(throw_charge[1]) >= BODY_CHARGE_DELAY
	var interaction_progress: float = _body_throw_power(float(throw_charge[1])) if charging else -1.0
	if can_aim and not throw_charge.is_empty() and throw_charge[0] == "prop_windup":
		interaction_progress = _prop_throw_power(float(throw_charge[1]))
	if rescuing:
		interaction_progress = clampf(float(rescue_attempt[1]) / RouteRescue.FIELD_TIME, 0.0, 1.0)
	_hud.set_interaction_progress(interaction_progress, rescuing)
	_hud.update_status(float(health.get(me,MAX_HEALTH))/MAX_HEALTH,state.stamina if state else 1.0,on_foot,can_aim and _camera.view_mode != ExpeditionView.ViewMode.FRONT,not _aimed_item.is_empty(),hints,delta)
