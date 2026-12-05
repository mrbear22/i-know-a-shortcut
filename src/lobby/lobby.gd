extends Node3D
## The crew's house between expeditions: one room everyone walks around in, authored in
## Blender (tools/blender/export_house.py). Each peer simulates only its own walker and shares
## the pose through Main (cosmetic, so no host authority). House objects open the team panels:
## the wardrobe, the shop counter, the task board and the gear store; the door is where the host
## sets off. The TV is shared: the host owns what it shows (Main.tv_state).

const HOUSE := "res://assets/lobby/house.glb"
const RADIUS := 13.5
const CAMERA_DISTANCE := 3.1
const PROMPTS := {
	"tv": "Телевізор",
	"wardrobe": "Шафа: змінити вбрання",
	"door": "Двері: вирушити в експедицію",
	"shop": "Крамничка",
	"gear": "Склад спорядження",
	"board": "Дошка завдань",
}
const SIGNS := {"shop": "КРАМНИЧКА", "board": "ЗАВДАННЯ", "door": "ВИХІД", "gear": "СКЛАД"}
const SEND_INTERVAL := 1.0 / 15.0
const REACH := 2.4

var _spawn := Vector3(0.0, 0.1, 2.9)
var _tv: HouseTV
var _bodies := {}     # peer -> CharacterBody3D
var _targets := {}    # remote peer -> [position, yaw, anim, speed]
var _movement := ExpeditionMovement.new()
var _camera: ExpeditionView
## Camera starts behind the walker looking across the room towards the TV wall (-Z).
var _yaw := 0.0
var _pitch := -0.22
var _send_in := 0.0
var _spots: Array = []  # [id, position, prompt]
var _nearest := ""

var _hud: CanvasLayer
var _team: Label
var _money: Label
var _fans: Label
var _roster: VBoxContainer
var _prompt: Label
var _notice: Label
var _notice_for := 0.0
var _menu: Control

func _ready() -> void:
	# Before anything is built, so every prop is drawn where it was placed.
	SmoothMotion.enable(get_tree())
	_build_world()
	_build_house()
	if DisplayServer.get_name() != "headless":
		_camera = ExpeditionView.new()
		# Placed every rendered frame from the interpolated walker.
		_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_camera.current = true
		_camera.far = 160.0
		add_child(_camera)
	_build_hud()
	Net.players_changed.connect(_sync_players)
	Game.state_changed.connect(_refresh_hud)
	Game.notice.connect(_show_notice)
	Voice.speaking_changed.connect(_on_speaking)
	var main := get_parent()
	if main and main.has_signal("panel_closed"):
		main.panel_closed.connect(_on_panel_closed)
	_sync_players()
	_refresh_hud()
	if main and main.has_method("tv_now"):
		show_tv(main.tv_now())
	_capture(true)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SmoothMotion.disable(get_tree())

# ---------------------------------------------------------------- house
func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("2b2219")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("f1d9b4")
	e.ambient_light_energy = 0.62
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	e.glow_enabled = true
	e.glow_intensity = 0.35
	env.environment = e
	add_child(env)
	# daylight through the windows
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffe8c0")
	sun.light_energy = 0.55
	sun.rotation_degrees = Vector3(-35, -28, 0)
	add_child(sun)

## The house model carries the room, its collision and named empties: `Spawn`, `TVScreen`,
## `Spot_<id>` where a walker uses something, `Sign_<id>` for a label and `Lamp_*` lights.
func _build_house() -> void:
	var house := (load(HOUSE) as PackedScene).instantiate() as Node3D
	house.name = "House"
	add_child(house)
	for node in house.find_children("*", "Node3D", true, false):
		var id := String(node.name)
		var at: Vector3 = (node as Node3D).global_position
		if id == "Spawn":
			_spawn = at
		elif id == "TVScreen":
			var extras: Dictionary = node.get_meta("extras", {})
			_tv = HouseTV.new(Vector2(float(extras.get("ScreenWidth", 1.76)), float(extras.get("ScreenHeight", 0.99))))
			_tv.name = "TV"
			add_child(_tv)
			_tv.global_transform = (node as Node3D).global_transform
		elif id.begins_with("Spot_"):
			var spot := id.trim_prefix("Spot_")
			if PROMPTS.has(spot):
				_spot(spot, at, PROMPTS[spot])
		elif id.begins_with("Sign_"):
			var sign := id.trim_prefix("Sign_")
			if SIGNS.has(sign):
				var label := _sign_label(SIGNS[sign], Vector3.ZERO, 64)
				label.modulate = Color("fff1d2")
				label.outline_size = 12
				label.outline_modulate = Color("3a2716")
				add_child(label)
				label.global_transform = (node as Node3D).global_transform
				label.position += label.global_transform.basis.z * 0.02
		elif id.begins_with("Lamp_"):
			var lamp := OmniLight3D.new()
			lamp.light_color = Color("ffc98a")
			lamp.light_energy = 1.5
			lamp.omni_range = 7.5
			lamp.omni_attenuation = 1.2
			lamp.shadow_enabled = id == "Lamp_0"
			add_child(lamp)
			lamp.global_position = at

## The shared TV state from Main (already advanced to now).
func show_tv(state: Dictionary) -> void:
	if _tv:
		_tv.show_state(state)

func _sign_label(text: String, at: Vector3, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UIK.display()
	l.font_size = size
	l.pixel_size = 0.0045
	l.modulate = Color("3a2716")
	l.outline_size = 0
	l.position = at
	return l

func _spot(id: String, at: Vector3, prompt: String) -> void:
	_spots.append([id, Vector3(at.x, 0, at.z), prompt])

# ---------------------------------------------------------------- crew
func _sync_players() -> void:
	for peer in Net.players:
		var look: Dictionary = Net.players[peer].get("look", {})
		if _bodies.has(peer) and _bodies[peer].get_meta("look", {}) != look:
			# A new outfit from the wardrobe: rebuild the walker where it stands.
			var old: CharacterBody3D = _bodies[peer]
			_bodies.erase(peer)
			old.name = "RetiredWalker"
			old.queue_free()
			_add_walker(peer)
			_bodies[peer].position = old.position
			_bodies[peer].rotation.y = old.rotation.y
			_bodies[peer].reset_physics_interpolation()
		elif not _bodies.has(peer):
			_add_walker(peer)
	for peer in _bodies.keys():
		if not Net.players.has(peer):
			_bodies[peer].queue_free()
			_bodies.erase(peer)
			_targets.erase(peer)
	_refresh_hud()

func _add_walker(peer: int) -> void:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.floor_snap_length = 0.3
	var look: Dictionary = Net.players[peer].get("look", {})
	body.set_meta("look", look.duplicate())
	var height := float(CosmeticDB.get_def("body", look.get("body", "")).get("capsule_height", 1.65))
	body.set_meta("eye_height", height - 0.2)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.31
	capsule.height = height
	shape.shape = capsule
	shape.position.y = height * 0.5
	body.add_child(shape)
	if DisplayServer.get_name() != "headless":
		var model := PlayerModel.new(look)
		# Posed every rendered frame; it rides the body's interpolated motion.
		model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		body.add_child(model)
		body.set_meta("visual", model)
	var tag := Label3D.new()
	tag.text = Net.pname(peer)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.font_size = 30
	tag.pixel_size = 0.005
	tag.outline_size = 8
	tag.position.y = height + 0.35
	tag.visible = peer != Net.my_id()
	body.add_child(tag)
	body.set_meta("tag", tag)
	add_child(body)
	var slot := _bodies.size()
	body.position = _spawn + Vector3((slot % 3 - 1) * 1.1, 0, -(slot / 3) * 1.1)
	_bodies[peer] = body
	Voice.anchor(peer, body)

## Pose from another crew member (via Main): [position, yaw, anim, speed].
func remote_pose(peer: int, pose: Array) -> void:
	if not _bodies.has(peer) or peer == Net.my_id():
		return
	if not pose[0] is Vector3 or not (pose[1] is float or pose[1] is int):
		return
	var at: Vector3 = pose[0]
	at.y = clampf(at.y, -1.0, 5.0)
	_targets[peer] = [at.limit_length(RADIUS + 3.0) if Vector2(at.x, at.z).length() > RADIUS + 3.0 else at, float(pose[1]), int(pose[2]), float(pose[3])]

func walker(peer: int) -> CharacterBody3D:
	return _bodies.get(peer)

func _physics_process(delta: float) -> void:
	var me := Net.my_id()
	var body: CharacterBody3D = _bodies.get(me)
	if body:
		var input := Vector3.ZERO
		if _controls_active():
			var motion := Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
				float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))).limit_length()
			input = Basis(Vector3.UP, _yaw) * Vector3(motion.x, 0.0, -motion.y)
		walk(body, input, _controls_active() and Input.is_physical_key_pressed(KEY_SHIFT), delta)
		_send_in -= delta
		if _send_in <= 0.0:
			_send_in = SEND_INTERVAL
			var speed := Vector2(body.velocity.x, body.velocity.z).length()
			get_parent().send_lobby_pose([body.position, body.rotation.y, _anim_for(body, speed, _movement.running), speed])
	for peer in _targets:
		var remote: CharacterBody3D = _bodies.get(peer)
		if remote:
			var t: Array = _targets[peer]
			remote.position = remote.position.lerp(t[0], 1.0 - exp(-delta * 12.0)) if remote.position.distance_to(t[0]) < 6.0 else t[0]
			remote.rotation.y = lerp_angle(remote.rotation.y, t[1], 1.0 - exp(-delta * 14.0))

## Moves the local walker; also used by tests to drive it without keyboard input.
func walk(body: CharacterBody3D, input: Vector3, sprint: bool, delta: float) -> void:
	if input.length_squared() > 0.04:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-input.x, -input.z), 1.0 - exp(-delta * 18.0))
	_movement.step(body, input, sprint, 0.0, delta)
	body.move_and_slide()
	var flat := Vector2(body.position.x, body.position.z)
	if flat.length() > RADIUS:
		flat = flat.limit_length(RADIUS)
		body.position = Vector3(flat.x, body.position.y, flat.y)
	if body.position.y < -2.0:
		body.position = _spawn
		body.reset_physics_interpolation()

func _anim_for(body: CharacterBody3D, speed: float, running: bool) -> int:
	if not body.is_on_floor() and absf(body.velocity.y) > 0.5:
		return PlayerModel.A.AIR
	if speed > 0.45:
		return PlayerModel.A.RUN if running else PlayerModel.A.WALK
	return PlayerModel.A.IDLE

func _process(delta: float) -> void:
	var me := Net.my_id()
	var body: CharacterBody3D = _bodies.get(me)
	for peer in _bodies:
		var b: CharacterBody3D = _bodies[peer]
		if b.has_meta("visual"):
			var anim: int
			var speed: float
			if peer == me:
				speed = Vector2(b.velocity.x, b.velocity.z).length()
				anim = _anim_for(b, speed, _movement.running)
			else:
				var t: Array = _targets.get(peer, [b.position, b.rotation.y, PlayerModel.A.IDLE, 0.0])
				anim = t[2]
				speed = t[3]
			(b.get_meta("visual") as PlayerModel).animate(anim, 0.0, speed, delta)
	if body and _camera:
		var eye := body.get_global_transform_interpolated().origin + Vector3.UP * float(body.get_meta("eye_height", 1.45))
		var speed_m := Vector2(body.velocity.x, body.velocity.z).length()
		_camera.follow(eye - Vector3.UP * 0.2, eye, _yaw, _pitch, CAMERA_DISTANCE, false, speed_m, _movement.running, body.is_on_floor(), delta)
	_update_prompt(body)
	if _notice_for > 0.0:
		_notice_for -= delta
		_notice.modulate.a = clampf(_notice_for, 0.0, 1.0)

func _update_prompt(body: CharacterBody3D) -> void:
	_nearest = ""
	var best := REACH
	if body:
		for spot in _spots:
			var d := Vector2(body.position.x - spot[1].x, body.position.z - spot[1].z).length()
			if d < best:
				best = d
				_nearest = spot[0]
	var text := ""
	for spot in _spots:
		if spot[0] == _nearest:
			text = "E  " + spot[2]
			if _nearest == "tv" and _tv:
				text = "%s\nE  Наступний канал    R  %s" % [HouseTV.title(_tv.programme()), "Продовжити" if _tv.paused() else "Пауза"]
			elif _nearest == "door" and not Net.is_server():
				text = "Вирушити в експедицію може лише хост"
	_prompt.text = text
	_prompt.visible = not text.is_empty() and _controls_active()

## Opens what the walker stands next to; tests call it with an explicit id.
func interact(id: String) -> void:
	var main := get_parent()
	match id:
		"tv":
			main.tv_command("next")
		"tv_pause":
			main.tv_command("pause")
		"board":
			main.open_panel(preload("res://src/ui/tasks_board.gd").new())
		"gear":
			main.open_panel(preload("res://src/ui/gear_panel.gd").new())
		"shop":
			main.open_panel(preload("res://src/ui/shop.gd").new())
		"wardrobe":
			main.open_panel(preload("res://src/ui/wardrobe.gd").new())
		"door":
			if Net.is_server():
				main.open_panel(preload("res://src/ui/depart_panel.gd").new())
			else:
				_show_notice("Вирушити в експедицію може лише хост.")
	if is_instance_valid(main.panel):
		_capture(false)

func _controls_active() -> bool:
	var main := get_parent()
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _menu.visible and not (main and is_instance_valid(main.panel))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _menu.visible:
		var sensitivity := float(Settings.get_value("mouse_sensitivity"))
		var invert := -1.0 if Settings.get_value("invert_y") else 1.0
		_yaw -= event.relative.x * 0.003 * sensitivity
		_pitch = clampf(_pitch - event.relative.y * 0.0024 * sensitivity * invert, -1.0, 0.45)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _menu.visible and not is_instance_valid(get_parent().panel):
		_capture(true)
	elif event is InputEventKey and event.pressed and not event.echo:
		var main := get_parent()
		if event.physical_keycode == KEY_ESCAPE:
			if is_instance_valid(main.panel):
				main.close_panel()
			else:
				_toggle_menu(not _menu.visible)
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_E and _controls_active() and not _nearest.is_empty():
			interact(_nearest)
		elif event.physical_keycode == KEY_R and _controls_active() and _nearest == "tv":
			interact("tv_pause")
		elif event.physical_keycode == KEY_SPACE and _controls_active():
			_movement.queued_jump = 0.1

func _capture(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _on_panel_closed() -> void:
	if not _menu.visible:
		_capture(true)

func _toggle_menu(on: bool) -> void:
	_menu.visible = on
	_capture(not on)

# ---------------------------------------------------------------- HUD
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_hud)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UIK.theme()
	_hud.add_child(root)
	# the channel's balance: big money and subscriber counts on a HUD slab
	var slab := PanelContainer.new()
	slab.add_theme_stylebox_override("panel", UIK.shard(UIK.DARK, Color(UIK.IVORY, 0.22), 1.5, 16.0, Vector2(26, 16)))
	slab.position = Vector2(26, 22)
	slab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(slab)
	var info := UIK.vbox(0)
	slab.add_child(info)
	_team = UIK.label("", 22, UIK.MUTED, true)
	_team.add_theme_font_override("font", UIK.display())
	info.add_child(_team)
	var balance := UIK.hbox(36)
	info.add_child(balance)
	_money = _counter(balance, "на рахунку", UIK.GOLD)
	_fans = _counter(balance, "підписників", UIK.IVORY)
	_roster = UIK.vbox(4)
	_roster.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_roster.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_roster.offset_right = -26
	_roster.offset_top = 22
	root.add_child(_roster)
	_prompt = _shadowed(UIK.label("", 22, Color.WHITE, true))
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = -120
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_prompt)
	_notice = _shadowed(UIK.label("", 19, Color.WHITE, true))
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.offset_top = 120
	_notice.custom_minimum_size.x = 760
	_notice.offset_left = -380
	_notice.offset_right = 380
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_notice)
	_build_menu(root)

## A large number with a short caption under it.
func _counter(row: HBoxContainer, caption: String, tint: Color) -> Label:
	var column := UIK.vbox(-6)
	row.add_child(column)
	var value := UIK.label("", 60, tint, true)
	value.add_theme_font_override("font", UIK.display())
	value.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.05))
	value.add_theme_constant_override("outline_size", 8)
	column.add_child(value)
	column.add_child(UIK.label(caption, 17, UIK.MUTED, true))
	return value

func _build_menu(root: Control) -> void:
	_menu = Control.new()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.hide()
	root.add_child(_menu)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.04, 0.02, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var card := UIK.card()
	center.add_child(card)
	var v := UIK.vbox(12)
	card.add_child(v)
	var title := UIK.label("Наша хата", 34, UIK.INK, true)
	title.add_theme_font_override("font", UIK.display())
	v.add_child(title)
	var main := get_parent()
	v.add_child(UIK.button("Продовжити", func(): _toggle_menu(false), 340))
	v.add_child(UIK.button("Налаштування", func(): main.open_panel(preload("res://src/ui/settings_panel.gd").new()), 340))
	if Net.can_invite():
		v.add_child(UIK.button("Запросити друзів", Callable(main, "invite_friends"), 340))
	var leave :=UIK.button("Закрити хату (усі вийдуть)" if Net.is_server() else "Вийти в головне меню", func(): main.quit_to_menu(), 340)
	v.add_child(leave)

func _shadowed(label: Label) -> Label:
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _refresh_hud() -> void:
	if not is_instance_valid(_team):
		return
	var s := Game.state
	_team.text = str(s.get("team", ""))
	_money.text = UIK.money(int(s.get("money", 0)))
	_fans.text = str(int(s.get("fans", 0)))
	for row in _roster.get_children():
		row.queue_free()
	for peer in Net.players:
		var row := UIK.hbox(8)
		row.alignment = BoxContainer.ALIGNMENT_END
		var icon := MicIcon.new(18.0, Color("9be37f"), Color(0, 0, 0, 0.85))
		icon.modulate.a = 1.0 if Voice.is_speaking(peer) else 0.0
		row.add_child(icon)
		row.add_child(_shadowed(UIK.label(Net.pname(peer) + (" · хост" if peer == 1 else ""), 17, Color.WHITE)))
		_roster.add_child(row)
	for peer in _bodies:
		var tag: Label3D = _bodies[peer].get_meta("tag")
		tag.text = Net.pname(peer)

func _on_speaking(peer: int, speaking: bool) -> void:
	if _bodies.has(peer):
		var tag: Label3D = _bodies[peer].get_meta("tag")
		tag.modulate = Color("9be37f") if speaking else Color.WHITE
	_refresh_hud()

func _show_notice(message: String) -> void:
	if not is_instance_valid(_notice):
		return
	_notice.text = message
	_notice_for = 9.0
	_notice.modulate.a = 1.0
