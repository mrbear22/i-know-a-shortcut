extends Node
## A session opens on the gathering screen; the host starts the campaign from there. New
## campaigns begin at the first level, and the crew's house (the lobby) is reached only after a
## finished route. Main always exists on every peer, so cross-scene RPCs (lobby poses, the house
## TV, clips, route end) live here.

const Navigator := preload("res://src/ui/route_navigator.gd")
const Clips := preload("res://src/route/expedition_camera.gd")

signal panel_closed

## The level scene that content packs register for the next campaign stage.
var course_scene: PackedScene:
	get:
		return _level_scene(Game.next_level())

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
var _gathering: bool = false
var _payout: Dictionary = {}
## The house TV, owned by the host: {programme, position (seconds), paused}. Every peer keeps
## the last state it received and when (`_tv_received`, ticks in msec) to continue from it.
var tv_state: Dictionary = {"programme": "", "position": 0.0, "paused": false}
var _tv_received: int = 0
var _tv_resync: float = 0.0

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
	_gathering = false
	_payout = {}
	_remove_journey()
	_remove_lobby()
	_set_screen(preload("res://src/ui/main_menu.gd").new())

## Opens a Steam lobby; the session starts when `Net.hosted` arrives.
func host_game() -> Error:
	if course_scene == null:
		return ERR_FILE_NOT_FOUND
	if not Net.hosted.is_connected(_begin_hosting):
		Net.hosted.connect(_begin_hosting)
	return Net.host_lobby()

## Starts a session over an already connected transport (used by the session test).
func start_session(peer: MultiplayerPeer, as_host: bool) -> Error:
	if as_host and course_scene == null:
		return ERR_FILE_NOT_FOUND
	Net.attach(peer, as_host)
	if as_host:
		_begin_hosting()
	return OK

func _begin_hosting() -> void:
	Game.host_load()
	_gathering = true
	_show_party()

## Host: leaves the gathering screen for the first route, or for camp in a later campaign stage.
func begin_campaign() -> void:
	if not Net.is_server() or not _gathering:
		return
	_gathering = false
	if Game.next_level() == 1:
		_start_navigation("outbound", randi())
	else:
		_show_team.rpc()
		_show_team()

@rpc("authority", "reliable")
func _show_party() -> void:
	_navigation = null
	_remove_journey()
	_remove_lobby()
	_set_screen(preload("res://src/ui/party_screen.gd").new())
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func quit_to_menu() -> void:
	Net.leave()
	show_main_menu()

func _disconnected() -> void:
	show_main_menu()
	screen.set_status("З’єднання з хостом втрачено.")

## The crew's house: a walkable 3D lobby that replaces the menu while in a session.
@rpc("authority", "reliable")
func _show_team() -> void:
	_navigation = null
	_set_screen(null)
	_remove_lobby()
	if Net.is_server():
		_tv_tune()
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

## The Steam overlay's invite dialog when Steam launched the game, otherwise the in-game picker.
func invite_friends() -> void:
	if not Net.open_invite_overlay():
		open_panel(preload("res://src/ui/invite_panel.gd").new())

func close_panel() -> void:
	var had := is_instance_valid(panel)
	if had:
		panel.queue_free()
	panel = null
	if had:
		panel_closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE):
		return
	if is_instance_valid(panel):
		close_panel()
	elif Net.online() and is_instance_valid(screen):
		# session screens without a menu of their own (gathering, route map, earnings)
		confirm_leave()

## Asks before leaving the session; the host's leaving ends it for the whole crew.
func confirm_leave() -> void:
	var dialog: Array = UIK.modal("Вийти в меню?", Vector2(620, 200), "Гра закриється для всієї команди." if Net.is_server() else "Ви покинете гру команди.")
	var row: HBoxContainer = UIK.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIK.button("Залишитися", close_panel, 180))
	row.add_child(UIK.primary(UIK.button("Вийти", quit_to_menu, 180)))
	(dialog[1] as VBoxContainer).add_child(row)
	open_panel(dialog[0])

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

# ---------------------------------------------------------------- house TV
## The shared TV state as it is at this moment on this peer.
func tv_now() -> Dictionary:
	var state: Dictionary = tv_state.duplicate()
	if not bool(state["paused"]):
		state["position"] = float(state["position"]) + (Time.get_ticks_msec() - _tv_received) / 1000.0
	return state

## Any peer: "next" switches to the next programme, "pause" pauses or resumes it. The host
## applies it and every peer, late joiners included, sees the same programme at the same time.
func tv_command(action: String) -> void:
	if Net.is_server():
		_tv_apply(action)
	elif Net.online():
		_tv_request.rpc_id(1, action)

@rpc("any_peer", "call_remote", "reliable")
func _tv_request(action: String) -> void:
	if Net.is_server() and Net.players.has(multiplayer.get_remote_sender_id()) and is_instance_valid(lobby):
		_tv_apply(action)

func _tv_apply(action: String) -> void:
	var state: Dictionary = tv_now()
	match action:
		"next":
			var list: PackedStringArray = HouseTV.programmes()
			if list.is_empty():
				return
			state = {"programme": list[(list.find(str(state["programme"])) + 1) % list.size()], "position": 0.0, "paused": false}
		"pause":
			state["paused"] = not bool(state["paused"])
		_:
			return
	_tv_publish(state)

## Host: keeps the current programme if it still exists, otherwise tunes to the first one.
func _tv_tune() -> void:
	var list: PackedStringArray = HouseTV.programmes()
	if list.has(str(tv_state["programme"])) or list.is_empty():
		return
	_tv_publish({"programme": list[0], "position": 0.0, "paused": false})

func _tv_publish(state: Dictionary) -> void:
	_tv_send(state)
	if Net.online() and Net.players.size() > 1:
		_tv_send.rpc(state)

@rpc("authority", "call_remote", "reliable")
func _tv_send(state: Dictionary) -> void:
	if not state.get("programme") is String or not (state.get("position") is float or state.get("position") is int) or not state.get("paused") is bool:
		return
	var position: float = float(state["position"])
	if not is_finite(position):
		return
	tv_state = {"programme": state["programme"], "position": maxf(position, 0.0), "paused": state["paused"]}
	_tv_received = Time.get_ticks_msec()
	if is_instance_valid(lobby):
		lobby.show_tv(tv_state)

func _process(delta: float) -> void:
	# Host: the crew's clocks drift apart slowly, so the TV state is restated now and then.
	if not Net.is_server() or not is_instance_valid(lobby) or Net.players.size() < 2:
		return
	_tv_resync -= delta
	if _tv_resync <= 0.0:
		_tv_resync = 12.0
		_tv_send.rpc(tv_now())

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
	elif not _payout.is_empty():
		_show_payout.rpc_id(peer, _payout)
	elif is_instance_valid(_navigation):
		_show_navigation.rpc_id(peer, _navigation.kind, _navigation_seed, _navigation.elapsed)
	elif _gathering:
		_show_party.rpc_id(peer)
	else:
		_show_team.rpc_id(peer)
		_tv_send.rpc_id(peer, tv_now())

@rpc("authority", "reliable")
func _launch_journey(run_seed: int, loadout: Dictionary, level_number: int) -> void:
	var course: PackedScene = _level_scene(level_number, run_seed)
	if course == null:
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
	journey.setup(course.instantiate() as Node3D, run_seed, loadout, level_number)
	Sfx.playlist(Content.level_for(level_number, run_seed).get("music", []), hash([run_seed, "music"]))

## The scene of the level the run seed picks for a campaign stage, or null when no pack provides one.
func _level_scene(number: int, run_seed: int = 0) -> PackedScene:
	var level: Dictionary = Content.level_for(number, run_seed)
	return load(level["scene"]) as PackedScene if not level.is_empty() else null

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
	if campaign_reset:
		_start_navigation("retry", randi())
	else:
		_payout = Game.state.get("last_report", {})
		_show_payout.rpc(_payout)
		_show_payout(_payout)
	_settling_route = false

## What the crew earned with its footage, shown before the drive home to camp.
@rpc("authority", "reliable")
func _show_payout(report: Dictionary) -> void:
	_navigation = null
	_remove_journey()
	_remove_lobby()
	var payout: Control = preload("res://src/ui/payout_screen.gd").new()
	payout.set("report", report)
	_set_screen(payout)
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

## Host: everyone leaves the earnings screen for the drive back to camp.
func return_to_camp() -> void:
	if not Net.is_server() or _payout.is_empty():
		return
	_payout = {}
	_start_navigation("return", randi())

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
		lobby.show_tv(tv_now())

func _remove_journey() -> void:
	_pending_report.clear()
	if is_instance_valid(journey):
		journey.finish_capture()
		journey.hide()
		journey.process_mode = Node.PROCESS_MODE_DISABLED
		journey.name = "RetiredJourney"
		journey.queue_free()
	journey = null
