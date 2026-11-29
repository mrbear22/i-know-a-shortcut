extends Node
## Root of the game. Owns the current level (lobby / expedition), the entity sync layer,
## gameplay actions and UI. Level changes are host-driven and token-checked.

var world: Node3D
var sync: Node
var actions: Node
var hud: Control
var ui_layer: CanvasLayer
var menu: Control

var level: Node = null
var level_kind := ""
var level_params := {}
var level_token := 0
var panel: Control = null           # currently open modal panel (blocks player input)
var pending_results := {}

func _ready() -> void:
	var icon_tex: Texture2D = load("res://assets/icon.png")
	if icon_tex:
		DisplayServer.set_icon(icon_tex.get_image())
	_setup_input()
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	sync = Sync
	actions = preload("res://src/gameplay/actions.gd").new()
	actions.name = "Actions"
	add_child(actions)
	ui_layer = CanvasLayer.new()
	ui_layer.name = "Ui"
	add_child(ui_layer)
	hud = preload("res://src/ui/hud.gd").new()
	hud.name = "Hud"
	ui_layer.add_child(hud)
	Net.disconnected.connect(_on_disconnected)
	Game.state_changed.connect(func(): if hud: hud.refresh())
	var args := OS.get_cmdline_user_args()
	var auto := ""
	for a in args:
		if a == "--host":
			auto = "host"
		elif a.begins_with("--join"):
			auto = "join"
	if args.size() > 0 and auto != "":
		var tester := preload("res://src/core/autotest.gd").new()
		tester.name = "AutoTest"
		add_child(tester)
	else:
		show_main_menu()

func _setup_input() -> void:
	var keys := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN], "move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "interact": [KEY_E], "drop": [KEY_G], "throw": [KEY_Q],
		"encyclopedia": [KEY_J], "map": [KEY_M], "emote": [KEY_1], "ping": [KEY_F], "menu": [KEY_ESCAPE], "objectives": [KEY_TAB], "crouch": [KEY_CTRL, KEY_C],
	}
	for a in keys:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in keys[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
	var mouse := {"use": MOUSE_BUTTON_LEFT, "aim": MOUSE_BUTTON_RIGHT, "zoom_in": MOUSE_BUTTON_WHEEL_UP, "zoom_out": MOUSE_BUTTON_WHEEL_DOWN, "ping_m": MOUSE_BUTTON_MIDDLE}
	for a in mouse:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		var ev := InputEventMouseButton.new()
		ev.button_index = mouse[a]
		InputMap.action_add_event(a, ev)

# ------------------------------------------------------------------ menus
func show_main_menu() -> void:
	_clear_level()
	if menu:
		menu.queue_free()
	menu = preload("res://src/ui/main_menu.gd").new()
	ui_layer.add_child(menu)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.visible = false
	Sfx.ambient(false)
	Sfx.music("lobby")

func start_host(port := Net.DEFAULT_PORT) -> int:
	var err := Net.host(port)
	if err != OK:
		return err
	Game.host_load()
	_enter_game()
	server_load_level("lobby", {})
	return OK

func start_join(addr: String, port := Net.DEFAULT_PORT) -> int:
	var err := Net.join(addr, port)
	if err == OK:
		_enter_game()
	return err

func _enter_game() -> void:
	if menu:
		menu.queue_free()
		menu = null
	hud.visible = true

func _on_disconnected() -> void:
	close_panel()
	show_main_menu()
	menu.call_deferred("set_status", "З'єднання з хостом втрачено.")

func quit_to_menu() -> void:
	Net.leave()
	close_panel()
	show_main_menu()

# ------------------------------------------------------------------ panels
func open_panel(p: Control) -> void:
	close_panel()
	panel = p
	ui_layer.add_child(p)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close_panel() -> void:
	if panel and is_instance_valid(panel):
		if panel.has_method("on_close"):
			panel.on_close()
		panel.queue_free()
	panel = null
	if level and menu == null:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func ui_blocking() -> bool:
	return (panel != null and is_instance_valid(panel)) or menu != null

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		if ui_blocking() and menu == null:
			close_panel()
		elif level and menu == null:
			open_panel(preload("res://src/ui/pause_menu.gd").new())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("encyclopedia") and level and not ui_blocking():
		open_panel(preload("res://src/ui/encyclopedia.gd").new())

# ------------------------------------------------------------------ level management
func server_load_level(kind: String, params: Dictionary) -> void:
	level_token += 1
	sync.server_reset()
	for peer in Net.players:
		if peer != 1:
			_load_level.rpc_id(peer, kind, params, level_token)
	_load_level(kind, params, level_token)

func _clear_level() -> void:
	if level:
		world.remove_child(level)
		level.queue_free()
		level = null
	sync.clear_local()
	level_kind = ""

@rpc("authority", "call_local", "reliable")
func _load_level(kind: String, params: Dictionary, token: int) -> void:
	close_panel()
	_clear_level()
	level_kind = kind
	level_params = params
	level_token = token
	if kind == "lobby":
		level = preload("res://src/gameplay/lobby.gd").new()
	else:
		level = preload("res://src/gameplay/expedition.gd").new()
	level.name = "Level"
	Sfx.music("lobby" if kind == "lobby" else "")
	Sfx.ambient(kind != "lobby")
	world.add_child(level)
	level.setup(params)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.on_level_loaded(kind)
	if Net.is_server():
		sync.peer_ready(1, token)
	else:
		sync.client_ready.rpc_id(1, token)
	if kind == "lobby" and not pending_results.is_empty():
		var r := pending_results
		pending_results = {}
		open_panel(preload("res://src/ui/results.gd").new().init(r))

func on_peer_registered(id: int) -> void:
	if level_kind != "":
		_load_level.rpc_id(id, level_kind, level_params, level_token)
	Game._c_state.rpc_id(id, Game.state)
	toast_all("%s приєднується до команди" % Net.pname(id))

func on_peer_left(id: int) -> void:
	toast_all("Гравець вийшов")
	sync.server_peer_left(id)
	if level and level.has_method("srv_peer_left"):
		level.srv_peer_left(id)

func server_start_expedition() -> void:
	var taken := Game.take_loadout()
	var params := {"seed": randi() % 1000000, "biome": Game.state["biome"], "contract": Game.state["contract"], "episode": int(Game.state["day"]), "gear": taken, "team": Game.state["team"]}
	Game.broadcast()
	server_load_level("expedition", params)

func server_return_to_lobby(results: Dictionary) -> void:
	_set_results.rpc(results)
	server_load_level("lobby", {})

@rpc("authority", "call_local", "reliable")
func _set_results(r: Dictionary) -> void:
	pending_results = r

# ------------------------------------------------------------------ level RPC routing (token-checked)
func level_rpc(method: String, args: Array = []) -> void:
	_level_call.rpc(level_token, method, args)

func level_rpc_id(peer: int, method: String, args: Array = []) -> void:
	if peer == 1:
		_level_call_local(level_token, method, args)
	else:
		_level_call.rpc_id(peer, level_token, method, args)

@rpc("authority", "call_local", "reliable")
func _level_call(token: int, method: String, args: Array) -> void:
	_level_call_local(token, method, args)

func _level_call_local(token: int, method: String, args: Array) -> void:
	if token == level_token and level and level.has_method("c_" + method):
		level.callv("c_" + method, args)

func level_req(method: String, args: Array = []) -> void:
	if Net.is_server():
		_level_req_local(1, level_token, method, args)
	else:
		_level_req.rpc_id(1, level_token, method, args)

@rpc("any_peer", "reliable")
func _level_req(token: int, method: String, args: Array) -> void:
	if Net.is_server():
		_level_req_local(multiplayer.get_remote_sender_id(), token, method, args)

func _level_req_local(peer: int, token: int, method: String, args: Array) -> void:
	if token == level_token and level and level.has_method("srv_" + method):
		level.callv("srv_" + method, [peer] + args)

# ------------------------------------------------------------------ feedback helpers
func toast(text: String) -> void:
	if hud:
		hud.toast(text)

func toast_all(text: String) -> void:
	if Net.is_server():
		_toast.rpc(text)

func toast_to(peer: int, text: String) -> void:
	if peer == 1:
		toast(text)
	elif Net.is_server():
		_toast.rpc_id(peer, text)

@rpc("authority", "call_local", "reliable")
func _toast(text: String) -> void:
	toast(text)

func fx_all(sname: String, pos: Vector3, ui := false) -> void:
	if Net.is_server():
		_fx.rpc(sname, pos, ui)

@rpc("authority", "call_local", "unreliable")
func _fx(sname: String, pos: Vector3, ui: bool) -> void:
	if ui:
		Sfx.ui(sname)
	else:
		Sfx.play_at(sname, pos)
