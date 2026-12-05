class_name CrewWorld extends Node3D
## Shared character, prop and vehicle simulation for the studio and expeditions.

const RouteHUD = preload("res://src/route/route_hud.gd")
const CourseWater = preload("res://src/route/course_water.gd")
const RouteProgress = preload("res://src/route/route_progress.gd")
const SnapshotPlayback = preload("res://src/route/snapshot_playback.gd")
const CrewFirearms = preload("res://src/route/crew/crew_firearms.gd")
const CrewCamps = preload("res://src/route/crew/crew_camps.gd")
const CrewFilming = preload("res://src/route/crew/crew_filming.gd")
const CrewMoments = preload("res://src/route/crew/crew_moments.gd")
const CrewFieldRescue = preload("res://src/route/crew/crew_field_rescue.gd")
const CrewSlaps = preload("res://src/route/crew/crew_slaps.gd")
const CrewInventory = preload("res://src/route/crew/crew_inventory.gd")
const CrewHealth = preload("res://src/route/crew/crew_health.gd")
const CrewVehicle = preload("res://src/route/crew/crew_vehicle.gd")
const CrewAllyAssist = preload("res://src/route/crew/crew_ally_assist.gd")
const CrewCarry = preload("res://src/route/crew/crew_carry.gd")
const CrewPropActions = preload("res://src/route/crew/crew_prop_actions.gd")
const CrewNetSync = preload("res://src/route/crew/crew_net_sync.gd")
const CrewView = preload("res://src/route/crew/crew_view.gd")
const CrewHeldTurn = preload("res://src/route/crew/crew_held_turn.gd")

const INPUT_TIMEOUT: float = 0.7
const WALKER_LAYER: int = 64
const PROP_DAMAGE_LAYER: int = 128
const CARRY_COLLISION_MASK: int = 63 | WALKER_LAYER
## What a held load keeps out of: the ground and walls, the jeep bed and its cargo, loose
## props (layer 2) and walking explorers.
const HELD_CLEARANCE_MASK: int = 1 | 2 | RouteVehicle.BED_LAYER | RouteVehicle.CARGO_LAYER | WALKER_LAYER
## A loose prop hurts a walker only when it closes on them faster than this at the contact, in m/s.
const PROP_HIT_SPEED: float = 4.0
## Physics layer of loose course props lying in the world (RouteResources, RouteVehicle parts).
const LOOSE_PROP_LAYER: int = 2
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
var seed_value: int
var level_number: int = 1
const MAX_HEALTH: float = 160.0
var finished: bool = false
var failed: bool = false
## Seconds after a failed or finished route before the crew is sent back to camp.
const RETURN_DELAY: float = 3.0
var settlement_error: String = ""
var _start: Vector3
var _progress: RouteProgress
var _water: CourseWater = CourseWater.new()
var _camps: CrewCamps = CrewCamps.new()
var _recovery_y: float
var _health: CrewHealth = CrewHealth.new(self)
var _vehicle: CrewVehicle = CrewVehicle.new(self)
var _allies: CrewAllyAssist = CrewAllyAssist.new(self)
var _carry: CrewCarry = CrewCarry.new(self)
var _actions: CrewPropActions = CrewPropActions.new(self)
var _net: CrewNetSync = CrewNetSync.new(self)
var _view: CrewView = CrewView.new(self)
const CROUCH_REACH: float = 0.40
var _slaps: CrewSlaps = CrewSlaps.new(self)
var _field_rescue: CrewFieldRescue = CrewFieldRescue.new(self)
var walkers: Dictionary = {}
var _movement: Dictionary = {}
var held: Dictionary = {}
var _inputs: Dictionary = {}
var _peers: Dictionary = {}
var _send_in: float = 0.0
var _snapshot_in: float = 0.0
var _physics_clock: float = 0.0
var _hud: RouteHUD
var _aimed_item: String = ""
var _aimed_prop_point: Vector3 = Vector3.INF
## Most recent loose footing per walker: peer -> [prop RID, physics clock].
var _prop_footing: Dictionary = {}
var _aimed_limb: String = ""
const PROP_LIFT_TIME: float = 0.38
const PROP_THROW_RELEASE: float = 0.46
const PROP_THROW_TIME: float = 0.80
const PROP_WINDUP_TIME: float = 0.28
const PROP_CHARGE_TIME: float = 0.75
## Q with a dragged teammate: let go and turn to the body (BODY_TURN_TIME), take it in
## both arms (BODY_BRACE_TIME), turn back with it (BODY_WINDUP_TIME), then charge and throw.
const BODY_TURN_TIME: float = 0.18
const BODY_BRACE_TIME: float = 0.38
const BODY_WINDUP_TIME: float = 0.62
const BODY_THROW_RELEASE: float = 0.82
const BODY_THROW_TIME: float = 1.20
const BODY_CHARGE_DELAY := BODY_WINDUP_TIME + 0.08
const BODY_CHARGE_TIME: float = 0.58
const BODY_GET_UP_TIME: float = 1.04
## Fraction of walking speed while dragging a teammate.
const DRAG_SPEED: float = 0.62
## Seconds for a helper to haul a hanging friend from the rim to their chest.
const HOIST_TIME: float = 0.95
var _camera: ExpeditionView
var _filming: CrewFilming = CrewFilming.new()
var _turn: CrewHeldTurn = CrewHeldTurn.new(self)
var _inventory: CrewInventory = CrewInventory.new(self)
## Host: incidents a camera may have caught, id -> [moment kind, physics clock], and how many
## of each moment kind the crew filmed. Moment kinds and their pay are pack content.
var _moments: CrewMoments = CrewMoments.new()
var _voice_icon_texture: Texture2D
var _player_tags: Dictionary = {}
var _yaw: float = 0.0
var _pitch: float = -0.20
var _input_sequence: int = 0
var _jump_sequence: int = 0
var _jump_in: float = 0.0
var _received_jumps: Dictionary[int, int] = {}
var _accepted_walks: Dictionary[int, Array] = {}
var _playback: SnapshotPlayback = SnapshotPlayback.new()
var _route_audio: Node

func _mount_vehicle(parking: Transform3D, item_id: String) -> void:
	_vehicle.spawn = parking
	jeep = RouteVehicle.new(Content.item_value(item_id, "vehicle_rig", "jeep"))
	add_child(jeep)
	jeep.set_road_pose(parking.origin, parking.basis.get_euler().y, Vector2.ZERO)
	jeep.reset_physics_interpolation()
	if _route_audio:
		_route_audio.attach(jeep)

func _start_play() -> void:
	if DisplayServer.get_name() != "headless":
		_route_audio = preload("res://src/route/route_audio.gd").new()
		add_child(_route_audio)
		_route_audio.attach(jeep)
	_camera = ExpeditionView.new()
	# The view is placed every rendered frame from the interpolated explorer, so mouse look
	# never waits for the next physics tick.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.current = true
	_camera.far = 270.0
	add_child(_camera)
	_filming.mount(self)
	_build_hud()
	Net.players_changed.connect(_update_roster)
	_update_roster()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func close_capture() -> void:
	_filming.close(get_parent())

func finish_capture(continues: bool = false) -> void:
	_filming.finish(get_parent(), continues)

func _exit_tree() -> void:
	finish_capture()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SmoothMotion.disable(get_tree())

func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(layer)
	_hud = RouteHUD.new()
	layer.add_child(_hud)
	_hud.resume_requested.connect(_toggle_pointer)
	_hud.settings_requested.connect(func(): get_parent().open_panel(preload("res://src/ui/settings_panel.gd").new()))
	_hud.return_requested.connect(func(): get_parent().end_journey())
	_hud.exit_requested.connect(func(): get_parent().quit_to_menu())
	_hud.setup_overlay(layer, level_number, _progress != null, Net.is_server())
	if DisplayServer.get_name() != "headless":
		_voice_icon_texture = preload("res://assets/ui/voice_marker.svg")

func _toggle_pointer() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_send_action("throw_cancel")
		_field_rescue.release_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	_hud.set_menu_open(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_field_rescue.release_input()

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
	return _progress != null and Net.is_server() and Net.players.size() == 1 and "--test-companion" in OS.get_cmdline_user_args()

func _place_test_companion(at: Vector3) -> void:
	if _test_companion_enabled() and _peers.has(TEST_COMPANION):
		_carry.drop(TEST_COMPANION)
		_allies.release(TEST_COMPANION)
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
	var body: CharacterBody3D = CharacterBody3D.new()
	body.floor_max_angle = deg_to_rad(53.0)
	body.collision_layer = WALKER_LAYER
	body.collision_mask = 31 | WALKER_LAYER
	body.floor_snap_length = 0.23
	# Loose props exchange impulses at contact. The jeep's bed and its cargo carry riders.
	body.platform_floor_layers = 0xFFFFFFFF ^ LOOSE_PROP_LAYER
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.31
	shape.shape = capsule
	_calibrate_walker(body, shape, look)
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
			var tag: Node3D = Node3D.new()
			tag.name = "PlayerTag"
			tag.hide()
			add_child(tag)
			var nickname: Label3D = Label3D.new()
			nickname.name = "Nickname"
			nickname.text = Net.pname(peer)
			nickname.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			nickname.font_size = 44
			nickname.outline_size = 9
			nickname.pixel_size = 0.0033
			nickname.visible = peer != Net.my_id()
			tag.add_child(nickname)
			var marker: Sprite3D = Sprite3D.new()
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
	body.position = at
	body.set_meta("safe_ground", body.position)
	_peers[peer] = body
	walkers[peer] = true
	_movement[peer] = ExpeditionMovement.new()
	_health.points[peer] = MAX_HEALTH

func _calibrate_walker(body: CharacterBody3D, shape: CollisionShape3D, look: Dictionary) -> void:
	var definition: Dictionary = CosmeticDB.get_def("body", look.get("body", ""))
	var capsule: CapsuleShape3D = shape.shape as CapsuleShape3D
	capsule.height = float(definition.get("capsule_height", 1.65))
	shape.position.y = capsule.height * 0.5
	body.set_meta("look", look)
	body.set_meta("eye_height", capsule.height - 0.20)
	body.set_meta("mass", CharacterRig.body_mass(definition))

func _remove_walker(peer: int) -> void:
	_carry.drop(peer)
	_prop_footing.erase(peer)
	_vehicle.seat_steps.erase(peer)
	_field_rescue.forget(peer)
	_allies.forget(peer)
	_slaps.forget(peer)
	_actions.flying.erase(peer)
	_net.remote_grounded.erase(peer)
	_view.air_pose_time.erase(peer)
	_playback.forget(peer)
	_playback.forget("body/%d" % peer)
	_inventory.empty_pockets(peer, _peers[peer].position+Vector3.UP*0.65)
	_carry.release_friend(peer)
	rescue.clear_peer(peer)
	var tag: Node3D = _player_tags.get(peer)
	if tag:
		tag.queue_free()
		_player_tags.erase(peer)
	_peers[peer].queue_free()
	_peers.erase(peer)
	_allies.release(peer)
	walkers.erase(peer)
	_inputs.erase(peer)
	_received_jumps.erase(peer)
	_accepted_walks.erase(peer)
	_movement.erase(peer)
	_health.forget(peer)
	_vehicle.seat_slots.erase(peer)
	if peer == _vehicle.driver:
		_vehicle.driver = 0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _camera and _camera.camera_aim:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
			if _filming.zoom(factor, _zoom_limit(_filming.zoom_gear)):
				Sfx.ui("zoom", -16.0)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var peer := Net.my_id()
		_turn.sync(peer)
		if _turn.can_turn(peer):
			_turn.extend(1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn.sync(Net.my_id())
		if _turn.can_turn(Net.my_id()):
			_turn.straighten()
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
		var sensitivity: float = float(Settings.get_value("mouse_sensitivity"))
		var peer := Net.my_id()
		_turn.sync(peer)
		if _local_aim_mode() == RouteWeapons.Mode.SWING:
			_swing = RouteWeapons.clamp_swing(_swing + Vector2(-event.relative.y, -event.relative.x) * 0.0048 * sensitivity)
		if _turn.can_turn(peer) and CrewHeldTurn.turning():
			# Always the player's axes: the left button tips the item toward or away from the
			# player in the direction they look (up and down only); the right button turns it
			# round the player's up axis.
			var change: Vector2 = event.relative * (0.008 * sensitivity)
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				_turn.turn(Vector3(change.y, 0.0, 0.0))
			else:
				_turn.turn(Vector3(0.0, change.x, 0.0))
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
			_field_rescue.release_input()
		elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var peer: int = Net.my_id()
			if _field_rescue.helping(peer) or (_held_behavior(peer) == "medkit" and _field_rescue.nearby_patient(peer) != 0):
				_field_rescue.request_hold()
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
					_filming.selfie = not _filming.selfie
			KEY_1, KEY_2, KEY_3:
				_send_action("slot_%d" % (event.physical_keycode-KEY_1))
			KEY_SPACE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					if Net.is_server():
						command(Net.my_id(), "jump")
					else:
						_jump_sequence += 1
						_jump_in = 0.18
						_send_in = 0.0
						if _net.can_predict(Net.my_id()):
							command(Net.my_id(), "jump")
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
					_firearms.start_local_reload()
			KEY_H:
				_send_action("rest")
			KEY_T:
				_send_action("recover_materials")
			KEY_X:
				_send_action("shift_up")
			KEY_Z:
				_send_action("shift_down")

# ---------------------------------------------------------------- weapons and binoculars
## Local hold mode: LMB with a blade swings it, RMB with a gun aims, LMB with binoculars looks.
var _aim_mode: int = 0
var _swing := RouteWeapons.SWING_REST
var _raise: float = 0.0
var _raises: Dictionary = {}
var _firearms: CrewFirearms = CrewFirearms.new(self)

func _local_aim_mode() -> int:
	var me := Net.my_id()
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not walkers.get(me, false) or _vehicle.boarding(me) or not held.has(me) or _carry.drags.has(me):
		return RouteWeapons.Mode.NONE
	if not _actions.actions.get(me, []).is_empty():
		return RouteWeapons.Mode.NONE
	var mode: int = RouteWeapons.mode_for(RouteWeapons.kind(_held_item(held[me])))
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
	var look: Vector2 = Vector2(float(input[1]) if input.size() > 1 else body.rotation.y, float(input[9]) if input.size() > 9 else 0.0)
	var swing: Vector2 = input[10] if input.size() > 10 else RouteWeapons.SWING_REST
	var raise: float = move_toward(float(_raises.get(peer, 0.0)), 1.0 if mode in [RouteWeapons.Mode.AIM, RouteWeapons.Mode.LOOK, RouteWeapons.Mode.SWING] else 0.0, delta / RouteWeapons.RAISE_TIME)
	_raises[peer] = raise
	return RouteWeapons.held_pose(body.global_transform, item, _eye_height(peer), look, swing, raise)

func _eye_height(peer: int) -> float:
	var body: CharacterBody3D = _peers[peer]
	var crouched: bool = _movement.has(peer) and _movement[peer].crouching
	return float(body.get_meta("eye_height", 1.45)) - (0.42 if crouched else 0.0)

@rpc("authority", "call_remote", "reliable")
func _gun_state(token: int, id: String, rounds: int, reload_left: float, ready_in: float) -> void:
	if token == seed_value:
		_firearms.apply_state(id, rounds, reload_left, ready_in)

@rpc("authority", "call_remote", "unreliable", 5)
func _shot_effect(token: int, item_kind: String, muzzle: Vector3, ends: Array, flare: bool) -> void:
	if token == seed_value and DisplayServer.get_name() != "headless":
		_firearms.play_shot_effect(item_kind, muzzle, ends, flare, _route_audio)

## Local: pulls the trigger; a shot kicks the view up.
func _fire() -> void:
	var kick: float = _firearms.fire(_raise)
	if kick <= 0.0:
		return
	if _camera:
		_camera.impact(kick * 3.0)
	_pitch = clampf(_pitch + kick, -1.05, 0.47)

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
		target = str(_slaps.aimed_target(Net.my_id()))
	elif action == "place":
		_turn.sync(Net.my_id())
		target = "%f,%f,%f,%f,%f" % [_turn.angles.x, _turn.angles.y, _turn.angles.z, _turn.reach, wrapf(_yaw, -PI, PI)]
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
		get_parent().world_action.rpc_id(1, seed_value, action, target)

func command(peer: int, action: String, aimed: Variant = null) -> void:
	if not _peers.has(peer):
		return
	if action == "rescue_cancel":
		_field_rescue.cancel(peer)
		return
	var body: CharacterBody3D = _peers[peer]
	var on_foot: bool = bool(walkers.get(peer, false))
	if failed or rescue.down(peer):
		return
	if _actions.actions.get(peer, [""])[0] == "get_up" or _field_rescue.helping(peer):
		return
	match action:
		"shoot":
			var parts := String(aimed).split(",") if aimed != null else PackedStringArray()
			if on_foot and held.has(peer) and parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
				_firearms.shoot(peer, Vector2(wrapf(float(parts[0]), -PI, PI), clampf(float(parts[1]), -1.1, 0.6)), float(_raises.get(peer, 0.0)))
		"reload":
			if held.has(peer):
				_firearms.reload(peer)
		"gun_state":
			if held.has(peer):
				_firearms.send_state(peer, held[peer])
		"slap":
			if on_foot and not held.has(peer) and not _field_rescue.helping(peer):
				_slaps.start(peer,int(String(aimed)) if aimed != null else 0)
		"slot_0", "slot_1", "slot_2":
			if on_foot and not _vehicle.boarding(peer) and not _field_rescue.helping(peer):
				_inventory.select(peer,int(action.right(1)))
		"shift_up", "shift_down":
			if jeep and _vehicle.driver == peer:
				jeep.gear = clampi(jeep.gear + (1 if action == "shift_up" else -1), -1, 3)
		"jump":
			if on_foot:
				_movement[peer].queued_jump = 0.10
		"rescue_start":
			if on_foot and not finished and _held_behavior(peer) == "medkit":
				_field_rescue.start(peer)
		"rest":
			if not on_foot:
				return
			var station: int = _camps.station_at(body.position, plan if terrain else null)
			if station >= 0:
				if _progress:
					_progress.record_camp(station)
				_movement[peer].stamina = 1.0
				_movement[peer].exhausted = false
		"carry":
			if not on_foot:
				return
			if _allies.linked(peer):
				_allies.release(peer)
				return
			if held.has(peer):
				var holding: RigidBody3D = _held_item(held[peer])
				if ExpeditionGrip.placeable(holding):
					_carry.place_free(peer, holding, null)
				else:
					_carry.drop(peer)
				return
			var selection := _carry.find_carryable(body.position + Vector3.UP * 0.7) if aimed == null else String(aimed)
			var id := selection.get_slice("|", 0)
			if id.begins_with(ALLY_TARGET):
				var ally: int = int(id.trim_prefix(ALLY_TARGET))
				if not _allies.try_grab(peer, ally) and _allies.ledge_candidate(peer, ally):
					_allies.request_catch(peer, ally)
				return
			if id.begins_with(RouteRescue.PREFIX):
				_carry.start_drag(peer, id, selection.get_slice("|", 1))
				return
			if _carry.pickable(id, body) and (aimed == null or _carry.has_pickup_reach(id, body)):
				var item: RigidBody3D = _held_item(id)
				var building: bool = ExpeditionGrip.placeable(item)
				if building:
					var sample: Array = _inputs.get(peer, [])
					var yaw: float = float(sample[1]) if sample.size() > 1 else body.rotation.y
					var pitch: float = float(sample[9]) if sample.size() > 9 else 0.0
					var facing: Transform3D = Transform3D(Basis(Vector3.UP, yaw), body.global_position)
					var point: Vector3 = _parse_aim_point(selection.get_slice("|", 1))
					var anchor: Transform3D = ExpeditionGrip.pickup_anchor(facing, item, point)
					var desired: Transform3D = ExpeditionGrip.placement_pose(facing, item, Vector3.ZERO, 0.0, _eye_height(peer), pitch, anchor)
					item.global_transform = ExpeditionGrip.constrain_placement(item, desired, anchor.origin, body, HELD_CLEARANCE_MASK, 0.0, true)
					# The hands keep the point they took it up by, slid clear of what is around.
					anchor.origin = ExpeditionGrip.grip_point(item, anchor.origin)
					item.remove_meta(ExpeditionGrip.PLACEMENT_CARRY)
					_carry.anchors[id] = anchor
				item.linear_velocity = Vector3.ZERO
				item.angular_velocity = Vector3.ZERO
				item.freeze = true
				item.collision_layer = 0
				held[peer] = id
				_sound_event("grab", item.global_position, -20.0)
				if not building:
					_actions.actions[peer] = ["lift", 0.0, id, item.global_transform]
		"place":
			if on_foot and _carry.drags.has(peer):
				_carry.drop(peer)
				return
			if not on_foot or not held.has(peer):
				return
			if _carry.drags.has(peer):
				return
			var id: String = held[peer]
			if _vehicle.can_install_part(id,body.position):
				held.erase(peer)
				_vehicle.remove_part(id.trim_prefix("jeep/"))
				_sound_event("metal_hit",body.position,-16.0)
				return
			var item: RigidBody3D = _held_item(id)
			if item:
				_carry.place_free(peer, item, aimed)
		"throw":
			if _allies.handholds.has(peer):
				_allies.scoop(peer)
				return
			if on_foot and held.has(peer):
				var pending: Array = _actions.actions.get(peer, [])
				if pending.is_empty() or pending[0] == "lift":
					var limb: RigidBody3D = _carry.dragged_limb(peer)
					if limb:
						var patient := rescue.body_for(held[peer])
						var chest: RigidBody3D = RouteRescue.ragdoll(patient).drag_segment("chest") if patient else null
						var toward := ((chest if chest else limb).global_position - body.global_position) * Vector3(1, 0, 1)
						var face := atan2(-toward.x, -toward.z) if toward.length_squared() > 0.01 else body.rotation.y
						_actions.actions[peer] = ["body_windup", 0.0, held[peer], face, body.rotation.y]
					else:
						_actions.actions[peer] = ["prop_windup", 0.0, held[peer]]
		"throw_release":
			var windup: Array = _actions.actions.get(peer, [])
			var input: String = String(aimed) if aimed != null else ""
			var heading: String = input.get_slice("|", 0)
			var yaw: float = float(heading) if heading.is_valid_float() else body.rotation.y
			if not is_finite(yaw):
				yaw = body.rotation.y
			if on_foot and not windup.is_empty() and windup[0] == "body_windup" and _carry.drags.has(peer):
				# [kind, time, id, aim yaw, face yaw, power, start yaw]
				_actions.actions[peer] = ["body_throw", minf(float(windup[1]), BODY_WINDUP_TIME), windup[2], wrapf(yaw, -PI, PI), windup[3], _actions.body_throw_power(float(windup[1])), windup[4]]
			elif on_foot and not windup.is_empty() and windup[0] == "prop_windup" and held.get(peer) == windup[2]:
				var cursor: Vector3 = _parse_aim_point(input.get_slice("|", 1))
				_actions.actions[peer] = ["throw", minf(float(windup[1]), PROP_WINDUP_TIME), windup[2], wrapf(yaw, -PI, PI), _actions.prop_throw_power(float(windup[1])), cursor]
		"throw_cancel":
			var windup: Array = _actions.actions.get(peer, [])
			if not windup.is_empty() and windup[0] in ["body_windup", "prop_windup"]:
				_actions.actions.erase(peer)
		"seat":
			var fire: Marker3D = _camps.campfire_at(body.position) if on_foot else null
			if not fire or rescue.lost.is_empty():
				if jeep:
					_vehicle.change_seat(peer, body)
				return
			# Teammates whose bodies were lost walk back out of the camp beside the fire.
			var lost: Array = rescue.lost.keys()
			for index: int in lost.size():
				var angle: float = TAU * float(index) / float(lost.size()) + 0.6
				var spot: Vector3 = fire.global_position + Vector3(cos(angle), 0.0, sin(angle)) * float(fire.get_meta("revive_distance", 1.4))
				_revive_at(lost[index], _walking_point(spot), MAX_HEALTH * float(fire.get_meta("revive_health", 0.42)))

		"recover_materials":
			if not jeep or not terrain:
				return
			var index := plan.index_at(jeep.progress)
			var section := plan.segments[index]
			if not on_foot or absf(body.position.z + float(section["obstacle_at"])) > 18.0:
				return
			for suffix in ["repair_a", "repair_b"]:
				var id := "%d/%s" % [index, suffix]
				if id not in held.values():
					resources.restore_material(id)

func _walking_point(way: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(way + Vector3.UP * (9.0 if terrain else 0.38), way + Vector3.DOWN * 12.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return way + Vector3.UP * 0.24 if hit.is_empty() else hit.position + Vector3.UP * 0.24

@rpc("authority", "call_remote", "unreliable", 5)
func _vehicle_camera_impact(token: int, at: Vector3, strength: float) -> void:
	if token != seed_value or not _camera:
		return
	var distance := _camera.global_position.distance_to(at)
	var proximity := 1.0 if _vehicle.seat_slots.has(Net.my_id()) else 0.60 * (1.0 - smoothstep(1.5, 8.0, distance))
	if proximity > 0.0:
		_camera.impact(strength * proximity)

func _crouch_reach(peer: int) -> float:
	return CROUCH_REACH if _movement.has(peer) and _movement[peer].crouching else 0.0

func _walker_grounded(peer: int) -> bool:
	var body: CharacterBody3D = _peers[peer]
	if Net.is_server() or (peer == Net.my_id() and _net.predicting):
		return ExpeditionMovement.is_supported(body)
	return _net.remote_grounded.get(peer, true)

func _held_item(id: String) -> RigidBody3D:
	return rescue.body_for(id) if id.begins_with(RouteRescue.PREFIX) else resources.active.get(id)

## Each world owns what happens when the crew is lost.
func _check_failure() -> void:
	pass

func _revive_at(peer: int, at: Vector3, restored_health: float) -> void:
	_carry.release_friend(peer)
	rescue.clear_peer(peer)
	_restore_walking_pose(_peers[peer],at)
	_movement[peer] = ExpeditionMovement.new()
	_health.restore(peer, restored_health)
	walkers[peer] = true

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
	_actions.actions[peer] = ["get_up", 0.0]

func _restore_walking_pose(player: CharacterBody3D, at: Vector3) -> void:
	var forward := -player.global_basis.z
	var heading := atan2(-forward.x,-forward.z) if Vector2(forward.x,forward.z).length_squared() > 0.001 else 0.0
	player.global_transform = Transform3D(Basis(Vector3.UP,heading),at)
	player.velocity = Vector3.ZERO
	player.set_meta("safe_ground",at)
	player.reset_physics_interpolation()

func _knock_out(peer: int, force := Vector3.ZERO) -> RigidBody3D:
	var body: CharacterBody3D = _peers[peer]
	_health.drowning.erase(peer)
	_prop_footing.erase(peer)
	_carry.drop(peer)
	_allies.release(peer)
	if _vehicle.driver == peer:
		_vehicle.driver = 0
		if jeep:
			jeep.speed = 0.0
	walkers[peer] = false
	_vehicle.seat_slots.erase(peer)
	_vehicle.seat_steps.erase(peer)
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

func _down_count() -> int:
	return rescue.bodies.size() + rescue.lost.size()

func _local_crouch() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_physical_key_pressed(KEY_CTRL)

func _local_controls() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return Vector2.ZERO
	return Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))).limit_length()

func receive_world_input(peer: int, token: int, motion: Vector2, yaw: float, sprint: bool = false, angles := Vector3.ZERO, rotated_item := "", crouch: bool = false, sequence: int = 0, mode: int = 0, look_pitch: float = 0.0, swing := RouteWeapons.SWING_REST, carry_reach: float = 0.0, jump: int = 0) -> void:
	if Net.is_server() and token == seed_value and _peers.has(peer) and motion.is_finite() and is_finite(yaw) and angles.is_finite() and is_finite(look_pitch) and swing.is_finite() and is_finite(carry_reach):
		var previous: Array = _inputs.get(peer, [])
		if sequence <= 0 or (previous.size() > 7 and sequence <= int(previous[7])):
			return
		var valid_item: String = held.get(peer,"")
		var rotation := angles.clamp(Vector3.ONE*-PI,Vector3.ONE*PI) if valid_item == rotated_item else Vector3.ZERO
		var reach: float = 0.0
		if not valid_item.is_empty() and valid_item == rotated_item:
			var item: RigidBody3D = _held_item(valid_item)
			var anchor: Variant = _carry.anchors.get(valid_item)
			if ExpeditionGrip.placeable(item) and anchor is Transform3D:
				reach = ExpeditionGrip.held_reach(carry_reach, ExpeditionGrip.overhead_span(item, anchor))
			else:
				reach = clampf(carry_reach, MIN_CARRY_REACH, MAX_CARRY_REACH)
		_inputs[peer] = [motion.limit_length(),wrapf(yaw,-PI,PI),_physics_clock,sprint,rotation,valid_item,crouch,sequence,
			clampi(mode, 0, RouteWeapons.Mode.LOOK),clampf(look_pitch,-1.1,0.6),RouteWeapons.clamp_swing(swing),reach,jump]

# ---------------------------------------------------------------- filmed moments
## Host: something worth filming happened at `at`. Every peer checks whether its running
## video recording saw it; the host credits the first filmer and pays it out at settlement.
func _incident(kind: String, at: Vector3) -> void:
	if not _progress or not Net.is_server() or Content.definition("moment", kind).is_empty():
		return
	var id: int = _moments.open(kind, _physics_clock)
	if Net.players.size() > 1:
		_receive_incident.rpc(seed_value, id, at)
	_receive_incident(seed_value, id, at)

@rpc("authority", "call_remote", "reliable")
func _receive_incident(token: int, id: int, at: Vector3) -> void:
	if token != seed_value or not at.is_finite() or not _filming.recording or _filming.capture.audio_only or not CrewFilming.in_shot(_camera, at):
		return
	if Net.is_server():
		_credit_moment(1, id)
	else:
		_report_moment.rpc_id(1, seed_value, id)

@rpc("any_peer", "call_remote", "reliable")
func _report_moment(token: int, id: int) -> void:
	if Net.is_server() and token == seed_value:
		_credit_moment(multiplayer.get_remote_sender_id(), id)

func _credit_moment(filmer: int, id: int) -> void:
	if not _moments.is_open(id) or not _peers.has(filmer) or _held_behavior(filmer) != "camera":
		return
	var kind: String = _moments.credit(id)
	if kind.is_empty():
		return
	if Net.players.size() > 1:
		_moment_filmed.rpc(seed_value, kind)
	_moment_filmed(seed_value, kind)

@rpc("authority", "call_remote", "reliable")
func _moment_filmed(token: int, kind: String) -> void:
	var moment: Dictionary = Content.definition("moment", kind)
	if token != seed_value or moment.is_empty() or not is_instance_valid(_hud):
		return
	_hud.show_moment(str(moment["name"]), int(moment["money"]))

func _distance_from_start(position: Vector3) -> float:
	return Vector2(position.x - _start.x, position.z - _start.z).length()

func _step_grounded_walk(peer: int, body: CharacterBody3D, heading: Vector3, sprint: bool, crouch: bool, delta: float) -> void:
	var movement: ExpeditionMovement = _movement[peer]
	var at: Vector3 = body.global_position
	var zone: Marker3D = _water.zone_at(at)
	var footing: float = _water.footing_at(zone, at)
	var breath: float = float(zone.get_meta("breath_seconds", 0.0)) if zone else 0.0
	var depth: float = zone.global_position.y - at.y if zone else 0.0
	if breath <= 0.0 or depth < 0.02:
		movement.step(body, heading, sprint, (plan.current_at(at) if terrain else 0.0), delta, crouch, footing, footing > 0.3)
		return
	var remaining: float = 1.0 - smoothstep(0.08, 1.0, float(_health.drowning.get(peer, 0.0)) / breath)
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

func _physics_process(delta: float) -> void:
	if not plan or not Net.online():
		return
	_physics_clock += delta
	if _field_rescue.hold_requested and (Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not Input.is_physical_key_pressed(KEY_F)):
		_field_rescue.release_input()
	var me := Net.my_id()
	_turn.sync(me)
	for peer: int in _peers:
		var body: CharacterBody3D = _peers[peer]
		body.collision_layer = WALKER_LAYER if walkers.get(peer, false) and not _vehicle.boarding(peer) else 0
	if Net.is_server():
		_update_aim(delta)
		_allies.prune()
		_actions.update_thrown(delta)
		_actions.update_flying_bodies()
		_inputs[me] = [_local_controls(),_yaw,_physics_clock,Input.is_physical_key_pressed(KEY_SHIFT),_turn.angles,_turn.item,_local_crouch(),0,_aim_mode,_pitch,_swing,_turn.reach]
		for peer in _peers:
			var sample: Array = _inputs.get(peer, [Vector2.ZERO, 0.0, 0.0, false])
			var fresh := _physics_clock - float(sample[2]) <= INPUT_TIMEOUT
			var motion: Vector2 = sample[0] if fresh else Vector2.ZERO
			if fresh and sample.size() > 12 and int(sample[12]) > _received_jumps.get(peer, 0):
				_received_jumps[peer] = int(sample[12])
				if not _vehicle.boarding(peer) and not _vehicle.seat_slots.has(peer):
					command(peer, "jump")
			if _vehicle.boarding(peer):
				_vehicle.update_seated(peer, delta)
			elif walkers.get(peer, false):
				_walk(peer, motion, float(sample[1]), delta, bool(sample[3]), fresh and sample.size() > 6 and bool(sample[6]))
				if fresh and peer != me and sample.size() > 7:
					var accepted: Array = _accepted_walks.get(peer, [])
					if accepted.is_empty() or int(sample[7]) > int(accepted[0]):
						_accepted_walks[peer] = [sample[7], (_peers[peer] as CharacterBody3D).global_position]
			elif jeep and peer == _vehicle.driver:
				_vehicle.drive(motion, delta)
		_allies.update_catch_requests()
		_carry.update_drags(delta)
		_actions.update(delta)
		_water.float_props(resources.active.values())
		_health.warm_at_campfires(delta)
		var protected: Dictionary = _inventory.protected_items()
		resources.recover_course(_recovery_y, protected)
		if jeep:
			jeep.settle_cabin(delta)
			jeep.animate_doors(_vehicle.open_doors(), delta)
			for peer in _vehicle.seat_slots:
				if not _vehicle.boarding(peer):
					_vehicle.update_seated(peer, delta)
			_vehicle.update_loose_parts()
			for item in resources.active.values():
				jeep.update_cargo(item)
		for patient: int in rescue.bodies:
			var friend: RigidBody3D = rescue.bodies[patient]
			if jeep and RouteRescue.id_for(patient) not in held.values():
				jeep.update_cargo(friend)
			if not friend.freeze and friend.collision_layer == 2:
				_water.float_body_part(friend)
				var ragdoll: RouteRagdoll = RouteRescue.ragdoll(friend)
				if ragdoll and _water.zone_at(friend.global_position):
					for part: Node in ragdoll.get_children():
						if part is RigidBody3D:
							_water.float_body_part(part)
				var floor_y: float = _sample_ground_y(friend.position)
				var penetration := floor_y-friend.position.y
				if is_finite(floor_y) and penetration > 0.72 and penetration < 8.0:
					var before := friend.global_transform
					friend.position.y = floor_y+0.32
					var proxy: RouteRagdoll = RouteRescue.ragdoll(friend)
					proxy.move_with_root(before,friend.global_transform)
					friend.linear_velocity.y = maxf(0.0,friend.linear_velocity.y)
				var current := (plan.current_at(friend.position) if terrain else 0.0)
				if current > 0.0:
					var push := Vector3.LEFT * current - friend.linear_velocity * Vector3(0.38, 0.0, 0.76)
					friend.apply_central_force(push * friend.mass * 1.14)
		rescue.update_losses(plan if terrain else null, -_start.z, held, _recovery_y)
		if _progress and not finished and not failed:
			finished = _progress.measure(_peers, rescue.bodies, rescue.lost)
		_health.settle_shot_bodies(delta)
		if not failed:
			_field_rescue.update(delta)
			_slaps.update(delta)
			_health.recover_stunned()
			_check_failure()
		_snapshot_in -= delta
		if _snapshot_in <= 0.0 and Net.players.size() > 1:
			_snapshot_in = maxf(0.0, _snapshot_in + 0.05)
			_net.publish()
	else:
		_update_aim(delta)
		_net.interpolate(delta)
		if jeep:
			jeep.animate_doors(_vehicle.remote_doors, delta)
		_send_in -= delta
		if _send_in <= 0.0:
			# A swinging blade needs finer input for the host's hit sweep.
			_send_in = maxf(0.0, _send_in + (0.025 if _aim_mode == RouteWeapons.Mode.SWING else 0.05))
			_input_sequence += 1
			if _net.predicting:
				_net.pending_inputs[_input_sequence] = (_peers[me] as CharacterBody3D).global_position
				if _net.pending_inputs.size() > 64:
					_net.pending_inputs.erase(_net.pending_inputs.keys()[0])
				_playback.record_input(_input_sequence, _local_clock())
			get_parent().world_input.rpc_id(1,seed_value,_local_controls(),_yaw,Input.is_physical_key_pressed(KEY_SHIFT),_turn.angles,_turn.item,_local_crouch(),_input_sequence,_aim_mode,_pitch,_swing,_turn.reach,_jump_sequence if _jump_in > 0.0 else 0)
		_jump_in = maxf(0.0, _jump_in - delta)
	if _route_audio:
		if jeep:
			_route_audio.update_engine(jeep, _vehicle.driver != 0, delta)
			_route_audio.update_doors(jeep, _vehicle.open_doors() if Net.is_server() else _vehicle.remote_doors)
		var state: ExpeditionMovement = _movement.get(me)
		_route_audio.update_heartbeat(state.stamina if state else 1.0, rescue.down(me), delta)
		for peer in _peers:
			if walkers.get(peer, false) and not _vehicle.boarding(peer):
				var body: CharacterBody3D = _peers[peer]
				var grounded: bool = _walker_grounded(peer)
				_route_audio.update_step(peer, body, grounded, _movement[peer].running, delta)
			else:
				_route_audio.reset_step(peer)

## Poses every explorer and places the view once per rendered frame, between physics ticks.
func _process(delta: float) -> void:
	if not plan or not Net.online():
		return
	if not Net.is_server():
		_playback.report_frame(delta, _local_clock())
	_view.update(delta)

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

func _walk(peer: int, motion: Vector2, yaw: float, delta: float, sprint: bool = false, crouch: bool = false) -> void:
	var body: CharacterBody3D = _peers[peer]
	var carrying_item: RigidBody3D = _held_item(held.get(peer, ""))
	var building: bool = ExpeditionGrip.placeable(carrying_item)
	var direction := Basis(Vector3.UP, yaw) * Vector3(motion.x, 0.0, -motion.y)
	if _actions.actions.get(peer, [""])[0] == "get_up" or _field_rescue.helping(peer) or _allies.pulling.has(peer):
		direction = Vector3.ZERO
	var partner: Variant = _allies.handholds.get(peer, _allies.handholds.find_key(peer))
	var carrying_body: bool = _carry.carrying_body(peer)
	var aiming: Array = _inputs.get(peer, [])
	var align_view: bool = aiming.size() > 8 and _physics_clock - float(aiming[2]) <= INPUT_TIMEOUT \
		and int(aiming[8]) != RouteWeapons.Mode.NONE and held.has(peer)
	if building:
		body.rotation.y = yaw
	elif not carrying_body and partner == null and not _slaps.swings.has(peer) and not _field_rescue.helping(peer) and not _allies.pulling.has(peer):
		body.rotation.y = _walk_facing(body.rotation.y, direction, yaw, delta, align_view)
	var hoisted := _carry.dragged_limb(peer) if _allies.pulling.has(peer) else null
	if partner != null or hoisted:
		var toward: Vector3 = (hoisted.global_position if hoisted else _peers[partner].position) - body.position
		if Vector2(toward.x, toward.z).length_squared() > 0.04:
			body.rotation.y = lerp_angle(body.rotation.y, atan2(-toward.x, -toward.z), 1.0 - exp(-delta * 12.0))
	var dragged: RigidBody3D = _carry.dragged_limb(peer)
	if dragged:
		# The patient's weight slows the rescuer; a taut grip slows them further,
		# but never to a standstill, so the body is always drawn along.
		var separation := (body.global_position - dragged.global_position) * Vector3(1, 0, 1)
		var height: float = float(body.get_meta("eye_height", 1.45))
		var tension: float = smoothstep(height * 0.45, height * 0.85, separation.length())
		var pulling_away := maxf(0.0, direction.normalized().dot(separation.normalized())) if direction.length_squared() > 0.0001 else 0.0
		direction *= DRAG_SPEED * (1.0 - 0.45 * tension * pulling_away)
		if carrying_body:
			direction *= 0.55
	var was_grounded: bool = body.is_on_floor()
	_step_grounded_walk(peer, body, direction, sprint and dragged == null, crouch, delta)
	var approach: Vector3 = body.velocity
	body.move_and_slide()
	if _health.update_submersion(peer, body, delta):
		return
	if body.position.y < _recovery_y:
		_carry.drop(peer)
		_prop_footing.erase(peer)
		_restore_walking_pose(body, body.get_meta("safe_ground", _start + Vector3.UP * 0.18))
		return
	if body.is_on_floor():
		body.set_meta("safe_ground", body.position + Vector3.UP * 0.04)
	# A landing hurts by the speed into the ground it lands on, so running down a slope and
	# touching down along it is not a fall, while a drop onto flat ground counts in full.
	var landing: float = -approach.dot(body.get_floor_normal()) if body.is_on_floor() else 0.0
	# Movement presses the capsule down to keep it grounded. Weight accounts for that load.
	var impact_velocity: Vector3 = approach
	if was_grounded and impact_velocity.y < 0.0:
		impact_velocity.y = 0.0
	var weighted_support: bool = false
	for index in body.get_slide_collision_count():
		var contact: KinematicCollision3D = body.get_slide_collision(index)
		var item := contact.get_collider() as RigidBody3D
		if not item:
			continue
		var strike: float = _actions.prop_strike_speed(peer, body, item, contact) if landing <= 9.0 and not _actions.thrown.has(item) and not item.get_meta("wheel", false) else 0.0
		if strike > PROP_HIT_SPEED:
			_health.hurt(peer,clampf(item.mass*strike*0.65,4.0,80.0),item.linear_velocity*0.4,item.mass > 5.0)
			return
		if not weighted_support and not item.freeze and item.collision_layer == LOOSE_PROP_LAYER and contact.get_normal().y >= cos(body.floor_max_angle):
			var mass: float = float(body.get_meta("mass", CharacterRig.DEFAULT_BODY_MASS))
			if carrying_item:
				if carrying_body:
					mass += RouteRescue.ragdoll(carrying_item).total_mass()
				elif not dragged:
					mass += carrying_item.mass * int(carrying_item.get_meta("quantity", 1))
			_movement[peer].resolve_prop_footing(body, item, contact, impact_velocity, mass)
			_prop_footing[peer] = [item.get_rid(), _physics_clock]
			weighted_support = true
	if landing > 9.0:
		_health.hurt(peer,clampf((landing-8.0)*3.7,6.0,95.0),Vector3(body.velocity.x,0.2,body.velocity.z),landing > 13.0,"fall")
		return
	if held.has(peer) and not _carry.drags.has(peer):
		var item: RigidBody3D = _held_item(held[peer])
		if item:
			var input: Array = _inputs.get(peer,[])
			var turnable: bool = RouteWeapons.can_rotate(item, held[peer])
			var angles: Vector3 = input[4] if turnable and input.size() >= 6 and input[5] == held[peer] else Vector3.ZERO
			var reach: float = float(input[11]) if turnable and input.size() > 11 and input[5] == held[peer] else 0.0
			var facing: Transform3D = body.global_transform
			if turnable and input.size() > 1:
				facing.basis = Basis(Vector3.UP, float(input[1]))
			if building:
				if not _carry.anchors.has(held[peer]):
					return
				var anchor: Transform3D = _carry.anchors[held[peer]]
				var pitch: float = float(input[9]) if input.size() > 9 else 0.0
				var placement: Transform3D = ExpeditionGrip.placement_pose(facing, item, angles, reach, _eye_height(peer), pitch, anchor)
				var before: Transform3D = item.global_transform
				item.global_transform = ExpeditionGrip.constrain_placement(item, _actions.action_transform(peer, placement, body), ExpeditionGrip.held_point(item, reach, anchor), body, HELD_CLEARANCE_MASK, delta)
				_actions.carried_prop_impact(peer, item, anchor.origin, before, placement.basis, delta)
				return
			var pose := _weapon_pose(peer, body, item, delta) if RouteWeapons.handled(item) else ExpeditionGrip.carry_pose(facing, item, angles, reach, _eye_height(peer))
			if turnable:
				pose = ExpeditionGrip.constrain_carry(item, pose, body, HELD_CLEARANCE_MASK)
			var target: Transform3D = _actions.action_transform(peer, pose, body)
			var before := item.global_transform
			var melee: bool = RouteWeapons.mode_for(RouteWeapons.kind(item)) == RouteWeapons.Mode.SWING
			var swinging: bool = melee and input.size() > 8 and int(input[8]) == RouteWeapons.Mode.SWING and _physics_clock - float(input[2]) <= INPUT_TIMEOUT and _actions.actions.get(peer, []).is_empty()
			var sweep: bool = not melee
			if melee:
				var look: Vector2 = Vector2(input[1], input[9]) if input.size() > 9 else Vector2(body.rotation.y, 0.0)
				var last_look: Vector2 = item.get_meta("melee_look", look)
				sweep = swinging and bool(item.get_meta("melee_sweeping", false)) and not look.is_equal_approx(last_look)
				item.set_meta("melee_look", look)
				item.set_meta("melee_sweeping", swinging)
			item.global_transform = target
			if sweep:
				_actions.held_tool_impacts(peer,item,before,delta)

# Held weapons are kinematic, so sweep their ends across the path taken this tick.
@rpc("authority", "call_remote", "unreliable", 5)
func _receive_melee_impact(token: int, id: String, strength: float) -> void:
	if token == seed_value and _aim_mode == RouteWeapons.Mode.SWING and held.get(Net.my_id(), "") == id:
		_view.melee_kick = maxf(_view.melee_kick, strength)

func _sample_ground_y(point: Vector3) -> float:
	if terrain:
		return terrain.ground_sample_y(point)
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.24, point + Vector3.DOWN * 2.0, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _snapshot(token: int, route_state: Dictionary, vehicle: Array, poses: Dictionary, seats: Dictionary, carried: Dictionary, downed: Dictionary) -> void:
	if token == seed_value:
		_net.apply_snapshot(route_state, vehicle, poses, seats, carried, downed)

@rpc("authority", "call_remote", "unreliable", 3)
func _object_snapshot(token: int, serial: int, objects: Dictionary, at: float = -1.0) -> void:
	if token == seed_value:
		_net.apply_objects(serial, objects, at)

func _local_clock() -> float:
	return Time.get_ticks_usec() * 0.000001

func render_time() -> float:
	return _playback.time()

func _held_behavior(peer: int) -> String:
	var id: String = held.get(peer,"")
	var kind: String = resources.equipment.get(id,"")
	return Content.item_behavior(kind)

func _holds_camera(peer: int) -> bool:
	return _held_behavior(peer) == "camera"

func _zoom_limit(gear: String) -> float:
	var item_id: String = resources.equipment.get(gear,"")
	return maxf(1.0,float(Content.definition("item",item_id).get("zoom_max",4.0)))

func _append_place_hints(_hints: Array) -> void:
	pass
