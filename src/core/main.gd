extends Node
## New campaigns begin at the first level. The camp connects later expeditions.
## Main always exists on every peer, so cross-scene RPCs (lobby poses, clips, route end) live here.

const Navigator := preload("res://src/ui/route_navigator.gd")
const Clips := preload("res://src/route/expedition_camera.gd")

signal panel_closed

@export var course_scene: PackedScene

var ui_layer: CanvasLayer
var screen: Control
var panel: Control
var journey: RouteJourney
var lobby: Node3D
var expedition_loadout := {}
var _route_frames := 0
var _settling_route: bool = false
var _pending_report: Dictionary = {}
var _navigation: Navigator
var _navigation_seed: int = 0

func _ready() -> void:
	ui_layer = CanvasLayer.new()
	# above the expedition and lobby HUDs, so panels opened from them are on top
	ui_layer.layer = 10
	add_child(ui_layer)
	Net.joined.connect(func(): _set_screen(null))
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
		screen.hide()
		screen.process_mode = Node.PROCESS_MODE_DISABLED
		screen.queue_free()
	screen = next
	if next:
		ui_layer.add_child(screen)

func show_main_menu() -> void:
	_navigation = null
	_remove_journey()
	_remove_lobby()
	_set_screen(preload("res://src/ui/main_menu.gd").new())

func start_host(port := Net.DEFAULT_PORT) -> int:
	if course_scene == null:
		return ERR_FILE_NOT_FOUND
	var error := Net.host(port)
	if error == OK:
		Game.host_load()
		if Game.next_level() == 1:
			_start_navigation("outbound", randi())
		else:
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

## The team's camp: a walkable 3D lobby that replaces the menu while in a session.
@rpc("authority", "reliable")
func _show_team() -> void:
	_navigation = null
	_set_screen(null)
	_remove_lobby()
	lobby = preload("res://src/lobby/lobby.gd").new()
	lobby.name = "Lobby"
	add_child(lobby)
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func _remove_lobby() -> void:
	if is_instance_valid(lobby):
		lobby.hide()
		lobby.process_mode = Node.PROCESS_MODE_DISABLED
		lobby.name = "RetiredLobby"
		lobby.queue_free()
	lobby = null

func open_panel(next: Control) -> void:
	close_panel()
	panel = next
	ui_layer.add_child(panel)

func close_panel() -> void:
	var had := is_instance_valid(panel)
	if had:
		panel.queue_free()
	panel = null
	if had:
		panel_closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_panel()

# ---------------------------------------------------------------- lobby replication
## Each peer owns its own walker in camp; poses are cosmetic, so they go straight to everyone.
func send_lobby_pose(pose: Array) -> void:
	if Net.online() and Net.players.size() > 1:
		_lobby_pose.rpc(pose)

@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _lobby_pose(pose: Array) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.players.has(peer) and is_instance_valid(lobby) and pose.size() == 4:
		lobby.remote_pose(peer, pose)

# ---------------------------------------------------------------- expedition
func _start_navigation(kind: String, seed_value: int = 0) -> void:
	_show_navigation.rpc(kind, seed_value, 0.0)
	_show_navigation(kind, seed_value, 0.0)

@rpc("authority", "reliable")
func _show_navigation(kind: String, seed_value: int, elapsed: float) -> void:
	_remove_journey()
	_remove_lobby()
	var navigation: Navigator = Navigator.new()
	navigation.kind = kind
	navigation.elapsed = elapsed
	_navigation = navigation
	_navigation_seed = seed_value
	_set_screen(navigation)
	if Net.is_server():
		navigation.completed.connect(_navigation_completed.bind(navigation), CONNECT_ONE_SHOT)

func _navigation_completed(navigation: Navigator) -> void:
	if _navigation != navigation or not Net.is_server():
		return
	if navigation.kind == "return":
		_show_team.rpc()
		_show_team()
		Game.announce_route_result()
	else:
		start_journey(_navigation_seed)

func start_journey(run_seed: int) -> void:
	if not Net.is_server() or is_instance_valid(journey):
		return
	expedition_loadout = Game.state.get("loadout", {}).duplicate()
	_route_frames = 0
	for peer in Net.players:
		if peer != 1:
			_launch_journey.rpc_id(peer, run_seed, expedition_loadout, Game.next_level())
	_launch_journey(run_seed, expedition_loadout, Game.next_level())

func _sync_journey(peer: int) -> void:
	if is_instance_valid(journey):
		_launch_journey.rpc_id(peer, journey.seed_value, expedition_loadout, journey.level_number)
		if not journey.settlement_error.is_empty():
			_route_save_failed.rpc_id(peer, journey.settlement_error)
	elif is_instance_valid(_navigation):
		_show_navigation.rpc_id(peer, _navigation.kind, _navigation_seed, _navigation.elapsed)
	else:
		_show_team.rpc_id(peer)

@rpc("authority", "reliable")
func _launch_journey(run_seed: int, loadout: Dictionary, level_number: int) -> void:
	if course_scene == null:
		quit_to_menu()
		screen.set_status("У цій збірці немає ігрової мапи.")
		return
	_navigation = null
	_remove_journey()
	close_panel()
	_set_screen(null)
	_remove_lobby()
	journey = RouteJourney.new()
	journey.name = "Journey"
	add_child(journey)
	journey.setup(course_scene.instantiate() as Node3D, run_seed, loadout, level_number)
	Sfx.music("journey")

## Host: everyone returns to camp and the route is settled. A client asks the host, which
## agrees once the route is over (a client cannot end a running expedition for the crew).
func end_journey() -> void:
	if not Net.is_server():
		_request_end_journey.rpc_id(1)
		return
	if not is_instance_valid(journey) or _settling_route:
		return
	_settling_route = true
	if journey.level_number == 1 and not journey.finished and not journey.failed:
		_start_navigation("outbound", randi())
		_settling_route = false
		return
	if _pending_report.is_empty():
		journey.finish_capture()
		_pending_report = journey.report()
		_pending_report["footage"] = _route_frames / Clips.FRAME_RATE
	var campaign_reset: bool = bool(_pending_report.get("failed", false))
	var error: Error = Game.reset_campaign() if campaign_reset else Game.complete_route(_pending_report)
	if error != OK:
		var message: String = "Формат збереження не підтримується." if error == ERR_FILE_UNRECOGNIZED else "Не вдалося зберегти результат. Спробуйте повернутися ще раз."
		for peer in Net.players:
			if peer != 1:
				_route_save_failed.rpc_id(peer, message)
		_route_save_failed(message)
		_settling_route = false
		return
	_start_navigation("retry" if campaign_reset else "return", randi())
	_settling_route = false

@rpc("any_peer", "call_remote", "reliable")
func _request_end_journey() -> void:
	if Net.is_server() and Net.players.has(multiplayer.get_remote_sender_id()) and is_instance_valid(journey) and (journey.failed or journey.finished or not _pending_report.is_empty()):
		end_journey()

@rpc("authority", "reliable")
func _route_save_failed(message: String) -> void:
	if is_instance_valid(journey):
		journey.settlement_error = message

func share_clip(clip: Variant) -> void:
	if clip.is_empty():
		return
	if Net.is_server():
		_route_frames += _frames_in(clip)
	if Net.players.size() < 2:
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
		if is_instance_valid(journey):
			_route_frames += _frames_in(clip)
		_send_clip(clip,sender)
		_refresh_screen_clip()

## Video frames in a shared recording (sound-only recordings have none).
static func _frames_in(clip: Variant) -> int:
	if clip is Array:
		return clip.size()
	if clip is Dictionary and clip.get("frames") is Array:
		return clip["frames"].size()
	return 0

func _send_clip(clip: Variant, author: int) -> void:
	for peer in Net.players:
		if peer != 1 and peer != author:
			_store_shared_clip.rpc_id(peer,clip)

@rpc("authority", "call_remote", "reliable", 7)
func _store_shared_clip(clip: Variant) -> void:
	if Clips.save_clip(clip):
		_refresh_screen_clip()

func _refresh_screen_clip() -> void:
	if is_instance_valid(lobby):
		lobby.refresh_tv()

func _remove_journey() -> void:
	_pending_report.clear()
	if is_instance_valid(journey):
		journey.finish_capture()
		journey.hide()
		journey.process_mode = Node.PROCESS_MODE_DISABLED
		journey.name = "RetiredJourney"
		journey.queue_free()
	journey = null
