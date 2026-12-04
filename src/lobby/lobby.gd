extends Node3D
## The crew's camp between expeditions: a small clearing everyone walks around in.
## Each peer simulates only its own walker and shares the pose through Main (cosmetic, so no
## host authority). Camp objects open the team panels: the TV plays expedition recordings, the
## task board, the gear store, the radio shop, the mirror, and the signpost where the host departs.

const SPAWN := Vector3(0.0, 0.1, 4.6)
const RADIUS := 13.5
const SEND_INTERVAL := 1.0 / 15.0
const REACH := 2.4

var _assets: RouteTerrain
var _tv: ClipScreen
var _bodies := {}     # peer -> CharacterBody3D
var _targets := {}    # remote peer -> [position, yaw, anim, speed]
var _movement := ExpeditionMovement.new()
var _camera: ExpeditionView
## Camera starts behind the walker looking into camp (towards the fire at the origin).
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
	_assets = RouteTerrain.new(RoutePlan.new(1642), 0.0)
	add_child(_assets)
	_build_world()
	_build_camp()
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
	_capture(true)

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SmoothMotion.disable(get_tree())

# ---------------------------------------------------------------- world
func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("687e65")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("d8d6ac")
	e.ambient_light_energy = 0.55
	e.fog_enabled = true
	e.fog_density = 0.022
	e.fog_light_color = Color("758f67")
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffe2ac")
	sun.light_energy = 1.3
	sun.rotation_degrees = Vector3(-42, -31, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in [Vector3(-70, 0, -70), Vector3(70, 0, -70), Vector3(70, 0, 70),
			Vector3(-70, 0, -70), Vector3(70, 0, 70), Vector3(-70, 0, 70)]:
		surface.set_color(Color("66683e").srgb_to_linear())
		surface.set_uv(Vector2(p.x, p.z))
		surface.add_vertex(p)
	surface.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = surface.commit()
	ground.material_override = _assets._terrain_material
	add_child(ground)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	add_child(floor_body)

func _build_camp() -> void:
	# fire pit with log benches in the middle
	_prop("Bonfire_Fire", Vector3(0, 0, 0), 0.8, 0.0)
	_prop("Pot", Vector3(0.7, 0, 0.5), 1.0, 0.4)
	var fire := OmniLight3D.new()
	fire.light_color = Color("ffb062")
	fire.light_energy = 1.6
	fire.omni_range = 7.0
	fire.position = Vector3(0, 0.8, 0)
	add_child(fire)
	for i in 3:
		var angle := PI * 0.25 + i * TAU / 3.0
		var at := Vector3(cos(angle), 0, sin(angle)) * 2.4
		var log := MK.part(self, MK.cyl(0.22, 0.24, 2.0, 10), Color("6b4a2d"), at + Vector3.UP * 0.22, Vector3(0, -rad_to_deg(angle), 90))
		log.rotation = Vector3(0, -angle + PI * 0.5, PI * 0.5)
	_block(Vector3(0, 0.4, 0), Vector3(1.2, 0.8, 1.2))
	# tent and wardrobe mirror
	_prop("Tent", Vector3(-6.2, 0, -3.6), 1.35, 0.5)
	_block(Vector3(-6.2, 1.0, -3.6), Vector3(3.2, 2.0, 3.0), 0.5)
	var mirror := Node3D.new()
	mirror.position = Vector3(-3.6, 0, -5.6)
	mirror.rotation.y = 0.35
	add_child(mirror)
	MK.part(mirror, MK.box(Vector3(0.9, 1.9, 0.08)), Color("5c4128"), Vector3(0, 1.0, 0))
	var glass := MeshInstance3D.new()
	var glass_quad := QuadMesh.new()
	glass_quad.size = Vector2(0.72, 1.7)
	glass.mesh = glass_quad
	glass.position = Vector3(0, 1.0, 0.05)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color("b9d3d6")
	glass_mat.metallic = 0.9
	glass_mat.roughness = 0.08
	glass.material_override = glass_mat
	mirror.add_child(glass)
	_spot("mirror", mirror.position + Vector3(0, 0, 0.6).rotated(Vector3.UP, 0.35), "Гардероб")
	# TV with the expedition recordings
	_tv = ClipScreen.new(true)
	_tv.position = Vector3(5.6, 0, -3.4)
	_tv.rotation.y = -0.55
	add_child(_tv)
	_block(_tv.position + Vector3(0, 1.1, 0), Vector3(2.6, 2.2, 0.9), -0.55)
	_spot("tv", _tv.position + Vector3(0, 0, 1.6).rotated(Vector3.UP, -0.55), "Наступний запис")
	# radio shop on a crate table
	var table := Vector3(7.4, 0, 1.2)
	MK.part(self, MK.box(Vector3(1.4, 0.75, 0.9)), Color("7a5a36"), table + Vector3.UP * 0.375)
	_prop("Radio", table + Vector3.UP * 0.75, 0.95, -1.2)
	_block(table + Vector3.UP * 0.4, Vector3(1.4, 0.8, 0.9))
	_spot("shop", table + Vector3(-1.2, 0, 0), "Магазин (замовити по радіо)")
	# gear store: crates, backpack and fuel next to the tent
	var store := Vector3(-7.2, 0, 1.8)
	for i in 3:
		MK.part(self, MK.box(Vector3(0.8, 0.6, 0.6)), Color("8a6a3e").darkened(0.08 * i), store + Vector3(i * 0.3 - 0.3, 0.3 + (0.6 if i == 2 else 0.0), (i % 2) * 0.7 - 0.35), Vector3(0, i * 17.0, 0))
	_prop("Backpack", store + Vector3(1.0, 0, 0.9), 1.0, 0.6)
	_prop("GasCan", store + Vector3(-0.8, 0, 1.1), 0.9, 0.3)
	_block(store + Vector3(0, 0.6, 0), Vector3(1.6, 1.2, 1.6))
	_spot("gear", store + Vector3(1.4, 0, 0.2), "Склад спорядження")
	# task board
	var board := Node3D.new()
	board.position = Vector3(-0.4, 0, -7.0)
	add_child(board)
	for x in [-1.1, 1.1]:
		MK.part(board, MK.box(Vector3(0.14, 2.3, 0.14)), Color("5a3f26"), Vector3(x, 1.15, 0))
	MK.part(board, MK.box(Vector3(2.5, 1.35, 0.1)), Color("9c7a4e"), Vector3(0, 1.55, 0))
	var paper := [Color("efe6cc"), Color("f3dcc0"), Color("e3eecd"), Color("efe6cc")]
	for i in 4:
		MK.part(board, MK.box(Vector3(0.5, 0.62, 0.02)), paper[i], Vector3(-0.85 + i * 0.57, 1.5 + (0.08 if i % 2 else -0.06), 0.06), Vector3(0, 0, (i - 1.5) * 3.0))
	var board_title := _sign_label("ЗАВДАННЯ", Vector3(0, 2.4, 0.07), 64)
	board.add_child(board_title)
	_block(board.position + Vector3(0, 1.2, 0), Vector3(2.6, 2.4, 0.3))
	_spot("board", board.position + Vector3(0, 0, 1.3), "Дошка завдань")
	# signpost out of camp, where the host departs
	var post := Node3D.new()
	post.position = Vector3(1.8, 0, 9.6)
	post.rotation.y = 0.2
	add_child(post)
	MK.part(post, MK.box(Vector3(0.16, 2.4, 0.16)), Color("5a3f26"), Vector3(0, 1.2, 0))
	MK.part(post, MK.box(Vector3(1.7, 0.42, 0.08)), Color("c98b3c"), Vector3(0.6, 1.95, 0))
	post.add_child(_sign_label("ДО ДЖУНГЛІВ →", Vector3(0.6, 1.95, 0.05), 44))
	var back_label := _sign_label("ДО ДЖУНГЛІВ →", Vector3(0.6, 1.95, -0.05), 44)
	back_label.rotation.y = PI
	post.add_child(back_label)
	_block(post.position + Vector3(0, 1.2, 0), Vector3(0.3, 2.4, 0.3))
	_spot("depart", post.position + Vector3(0, 0, -1.2), "Вирушити в експедицію")
	# the clearing: trees and bushes in a ring, a gap towards the signpost
	for i in 26:
		var angle := float(i) * TAU / 26.0
		var gap := absf(wrapf(angle - PI * 0.47, -PI, PI)) < 0.28
		if gap:
			continue
		var r := RADIUS + 2.4 + (i % 3) * 1.3
		var at := Vector3(cos(angle) * r, 0, sin(angle) * r)
		_prop("PalmTree_1" if i % 3 == 0 else "CommonTree_4", at, 0.95 + (i % 4) * 0.12, i * 1.7)
		_prop("Bush_2" if i % 2 else "Plant_5", at * 0.9, 1.1 + (i % 3) * 0.25, angle)
		if i % 4 == 1:
			_prop("Rock_Moss_3", at * 0.84, 0.9, angle)

func _prop(model_id: String, at: Vector3, size: float, yaw: float) -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	root.scale = Vector3.ONE * size
	root.rotation.y = yaw
	for part in _assets._asset(model_id):
		var mesh := MeshInstance3D.new()
		mesh.mesh = part[0]
		root.add_child(mesh)
		mesh.transform = part[1]

func _block(center: Vector3, size: Vector3, yaw := 0.0) -> void:
	var body := StaticBody3D.new()
	body.position = center
	body.rotation.y = yaw
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)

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
		if not _bodies.has(peer):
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
	body.position = SPAWN + Vector3((slot % 3 - 1) * 1.1, 0, (slot / 3) * 1.1)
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
		body.position = SPAWN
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
		_camera.follow(eye - Vector3.UP * 0.2, eye, _yaw, _pitch, 4.4, false, speed_m, _movement.running, body.is_on_floor(), delta)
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
				text += " · " + _tv.clip_label()
			elif _nearest == "depart" and not Net.is_server():
				text = "Вирушити може лише хост"
	_prompt.text = text
	_prompt.visible = not text.is_empty() and _controls_active()

## Opens what the walker stands next to; tests call it with an explicit id.
func interact(id: String) -> void:
	var main := get_parent()
	match id:
		"tv":
			if _tv:
				_tv.next_clip()
		"board":
			main.open_panel(preload("res://src/ui/tasks_board.gd").new())
		"gear":
			main.open_panel(preload("res://src/ui/gear_panel.gd").new())
		"shop":
			main.open_panel(preload("res://src/ui/shop.gd").new())
		"mirror":
			main.open_panel(preload("res://src/ui/wardrobe.gd").new())
		"depart":
			if Net.is_server():
				main.open_panel(preload("res://src/ui/depart_panel.gd").new())
			else:
				_show_notice("Вирушити в експедицію може лише хост.")
	if is_instance_valid(main.panel):
		_capture(false)

func refresh_tv() -> void:
	if _tv:
		_tv.refresh()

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
	var title := UIK.label("Табір", 34, UIK.INK, true)
	title.add_theme_font_override("font", UIK.display())
	v.add_child(title)
	var main := get_parent()
	v.add_child(UIK.button("Продовжити", func(): _toggle_menu(false), 340))
	v.add_child(UIK.button("Налаштування", func(): main.open_panel(preload("res://src/ui/settings_panel.gd").new()), 340))
	if Net.can_invite():
		v.add_child(UIK.button("Запросити друзів", Callable(main, "invite_friends"), 340))
	var leave :=UIK.button("Закрити табір (усі вийдуть)" if Net.is_server() else "Вийти в головне меню", func(): main.quit_to_menu(), 340)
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
