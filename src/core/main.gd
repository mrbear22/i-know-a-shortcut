extends Node

const Clips := preload("res://src/route/expedition_camera.gd")

var ui_layer: CanvasLayer
var screen: Control
var panel: Control
var journey: RouteJourney
var expedition_loadout := {}

func _ready() -> void:
	ui_layer = CanvasLayer.new()
	# above the expedition HUD, so settings opened from a journey are on top
	ui_layer.layer = 10
	add_child(ui_layer)
	Net.joined.connect(_show_team)
	Net.peer_registered.connect(_sync_journey)
	Net.disconnected.connect(_disconnected)
	show_main_menu()
	var icon := load("res://assets/icon.png") as Texture2D
	if icon:
		DisplayServer.set_icon(icon.get_image())
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func _set_screen(next: Control) -> void:
	close_panel()
	if is_instance_valid(screen):
		screen.queue_free()
	screen = next
	ui_layer.add_child(screen)

func show_main_menu() -> void:
	_remove_journey()
	_set_screen(preload("res://src/ui/main_menu.gd").new())

func start_host(port := Net.DEFAULT_PORT) -> int:
	var error := Net.host(port)
	if error == OK:
		Game.host_load()
		_show_team()
	return error

func start_join(address: String, port := Net.DEFAULT_PORT) -> int:
	return Net.join(address, port)

func quit_to_menu() -> void:
	Net.leave()
	show_main_menu()

func _disconnected() -> void:
	show_main_menu()
	screen.set_status("З’єднання з хостом втрачено.")

func _show_team() -> void:
	_set_screen(preload("res://src/ui/team_screen.gd").new())

func open_panel(next: Control) -> void:
	close_panel()
	panel = next
	ui_layer.add_child(panel)

func close_panel() -> void:
	if is_instance_valid(panel):
		panel.queue_free()
	panel = null

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_panel()

func start_journey(run_seed: int) -> void:
	if not Net.is_server() or is_instance_valid(journey):
		return
	expedition_loadout = Game.state.get("loadout", {}).duplicate()
	for peer in Net.players:
		if peer != 1:
			_launch_journey.rpc_id(peer, run_seed, expedition_loadout)
	_launch_journey(run_seed, expedition_loadout)

func _sync_journey(peer: int) -> void:
	if is_instance_valid(journey):
		_launch_journey.rpc_id(peer, journey.seed_value, expedition_loadout)

@rpc("authority", "reliable")
func _launch_journey(run_seed: int, loadout := {}) -> void:
	_remove_journey()
	close_panel()
	if is_instance_valid(screen):
		screen.hide()
	journey = RouteJourney.new()
	journey.name = "Journey"
	add_child(journey)
	journey.setup(run_seed, loadout)
	Sfx.music("journey")

func end_journey() -> void:
	if not Net.is_server():
		quit_to_menu()
		return
	for peer in Net.players:
		if peer != 1:
			_close_journey.rpc_id(peer)
	_close_journey()

@rpc("authority", "reliable")
func _close_journey() -> void:
	_remove_journey()
	if is_instance_valid(screen):
		screen.show()
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func share_clip(clip: Variant) -> void:
	if clip.is_empty() or Net.players.size() < 2:
		return
	if Net.is_server():
		_send_clip(clip,1)
	else:
		_receive_clip.rpc_id(1,clip)

@rpc("any_peer", "call_remote", "reliable", 7)
func _receive_clip(clip: Variant) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not Net.is_server() or not Net.players.has(sender):
		return
	if Clips.save_clip(clip):
		_send_clip(clip,sender)
		_refresh_screen_clip()

func _send_clip(clip: Variant, author: int) -> void:
	for peer in Net.players:
		if peer != 1 and peer != author:
			_store_shared_clip.rpc_id(peer,clip)

@rpc("authority", "call_remote", "reliable", 7)
func _store_shared_clip(clip: Variant) -> void:
	if Clips.save_clip(clip):
		_refresh_screen_clip()

func _refresh_screen_clip() -> void:
	if is_instance_valid(screen) and screen.has_method("_refresh_tv"):
		screen._refresh_tv()

func _remove_journey() -> void:
	if is_instance_valid(journey):
		journey.finish_capture()
		journey.hide()
		journey.process_mode = Node.PROCESS_MODE_DISABLED
		journey.name = "RetiredJourney"
		journey.queue_free()
	journey = null
