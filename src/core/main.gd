extends Node
## A session opens on the gathering screen; the host then takes the crew to the house.
## The crew prepares in the lobby before each departure. Main always exists on every peer,
## so cross-scene RPCs (gameplay input, the house TV, clips, route end) live here.

const CrewWorld = preload("res://src/route/crew_world.gd")
const Navigator := preload("res://src/ui/route_navigator.gd")
const Clips := preload("res://src/route/expedition_camera.gd")
const ClipTransfer := preload("res://src/core/clip_transfer.gd")
const STUDIO_PHOTO_LIMIT: int = 26
const CLIP_FINISH_MSEC: int = 5000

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
var expedition_loadout: Dictionary = {}
var _route_frames: int = 0
var _video_run: String = ""
var _clip_session: String = ""
var _clip_transfer: ClipTransfer = ClipTransfer.new()
var _clip_finish_run: String = ""
var _clip_finish_at: int = 0
var _clip_finish_peers: Dictionary[int, bool] = {}
var _settling_route: bool = false
var _pending_report: Dictionary = {}
var _navigation: Navigator
var _navigation_seed: int = 0
var _gathering: bool = false
var _hosting_save_path: String = ""
var _payout: Dictionary = {}
## The house TV, owned by the host: {programme, position (seconds), paused}. Every peer keeps
## the last state it received and when (`_tv_received`, ticks in msec) to continue from it.
var tv_state: Dictionary = {"programme": "", "position": 0.0, "paused": false}
var _tv_received: int = 0
var _tv_resync: float = 0.0
var _studio_photos: Array[PackedByteArray] = []

func _ready() -> void:
	ui_layer = CanvasLayer.new()
	# above the expedition and lobby HUDs, so panels opened from them are on top
	ui_layer.layer = 10
	add_child(ui_layer)
	Net.joined.connect(_joined)
	Net.peer_registered.connect(_sync_journey)
	Net.disconnected.connect(_disconnected)
	Net.players_changed.connect(_clip_peers_changed)
	Net.host_failed.connect(func(_message: String) -> void: _hosting_save_path = "")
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
	_hosting_save_path = ""
	_payout = {}
	_remove_journey()
	_remove_lobby()
	_set_screen(preload("res://src/ui/main_menu.gd").new())

## Opens a Steam lobby; the session starts when `Net.hosted` arrives.
func host_game() -> Error:
	if course_scene == null or Content.prop("crew_house") == null:
		return ERR_FILE_NOT_FOUND
	if Net.online() or not _hosting_save_path.is_empty():
		return ERR_ALREADY_IN_USE
	var error: Error = Game.validate_slot(Game.save_path)
	if error != OK:
		return error
	_hosting_save_path = Game.save_path
	if not Net.hosted.is_connected(_begin_hosting):
		Net.hosted.connect(_begin_hosting)
	error = Net.host_lobby()
	if error != OK:
		_hosting_save_path = ""
	return error

## Starts a session over an already connected transport (used by the session test).
func start_session(peer: MultiplayerPeer, as_host: bool) -> Error:
	if as_host:
		if course_scene == null or Content.prop("crew_house") == null:
			return ERR_FILE_NOT_FOUND
		var error: Error = Game.host_load()
		if error != OK:
			return error
	Net.attach(peer, as_host)
	if as_host:
		_clip_transfer.reset(false)
		_clip_session = Net.session_id
		_show_party()
	return OK

func _begin_hosting() -> void:
	if _hosting_save_path.is_empty():
		Net.leave()
		return
	Game.select_slot(_hosting_save_path)
	_hosting_save_path = ""
	var error: Error = Game.host_load()
	if error != OK:
		Net.leave()
		show_main_menu()
		screen.set_status(Game.save_error_message(error, "Не вдалося відкрити кампанію."))
		return
	_clip_transfer.reset(false)
	_clip_session = Net.session_id
	_show_party()

## Host: leaves the gathering screen for the house.
func begin_campaign() -> void:
	if not Net.is_server() or not _gathering:
		return
	_gathering = false
	_open_team_studio()

@rpc("authority", "reliable")
func _show_party() -> void:
	_navigation = null
	_gathering = Net.is_server()
	_remove_journey()
	_remove_lobby()
	_set_screen(preload("res://src/ui/party_screen.gd").new())
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func quit_to_menu() -> void:
	var keep_pending: bool = not Net.is_server()
	Net.leave()
	show_main_menu()
	_clip_transfer.reset(keep_pending)

func _joined() -> void:
	_set_screen(null)
	if _clip_session != Net.session_id:
		_clip_transfer.reset(false)
	_clip_session = Net.session_id

func _disconnected() -> void:
	show_main_menu()
	_clip_transfer.reset(true)
	screen.set_status("З’єднання з хостом втрачено.")

func _open_team_studio() -> void:
	var token: int = randi()
	_studio_photos = Clips.random_stills(STUDIO_PHOTO_LIMIT)
	_show_team.rpc(token, _studio_photos)
	_show_team(token, _studio_photos)

## The studio has its own simulation lifetime and never settles an expedition.
@rpc("authority", "reliable")
func _show_team(token: int, photos: Array) -> void:
	_navigation = null
	_set_screen(null)
	_remove_lobby()
	if Net.is_server():
		_tv_tune()
	lobby = preload("res://src/lobby/lobby.gd").new()
	lobby.name = "Lobby"
	add_child(lobby)
	lobby.open_studio(token)
	lobby.show_studio_photos(photos)
	if DisplayServer.get_name() != "headless":
		Sfx.music("lobby")

func _remove_lobby() -> void:
	if is_instance_valid(lobby):
		lobby.finish_capture()
		lobby.hide()
		lobby.process_mode = Node.PROCESS_MODE_DISABLED
		lobby.name = "RetiredLobby"
		lobby.queue_free()
	lobby = null

func send_departure_status(token: int, status: Vector3i) -> void:
	if Net.is_server() and Net.players.size() > 1:
		_departure_status.rpc(token, status)

@rpc("authority", "reliable")
func _departure_status(token: int, status: Vector3i) -> void:
	if is_instance_valid(lobby) and lobby.seed_value == token:
		lobby.show_departure_status(status)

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

# Player input reaches this stable node even when its former world has already closed.
@rpc("any_peer", "call_remote", "unreliable_ordered", 6)
func world_input(token: int, motion: Vector2, yaw: float, sprint: bool, angles: Vector3,
		rotated_item: String, crouch: bool, sequence: int, mode: int, pitch: float,
		swing: Vector2, reach: float, jump: int) -> void:
	if not Net.is_server():
		return
	var world: CrewWorld = journey if is_instance_valid(journey) else lobby
	if is_instance_valid(world):
		world.receive_world_input(multiplayer.get_remote_sender_id(), token, motion, yaw, sprint,
			angles, rotated_item, crouch, sequence, mode, pitch, swing, reach, jump)

@rpc("any_peer", "call_remote", "reliable")
func world_action(token: int, action: String, target: String) -> void:
	if not Net.is_server():
		return
	var world: CrewWorld = journey if is_instance_valid(journey) else lobby
	if is_instance_valid(world) and token == world.seed_value:
		world.command(multiplayer.get_remote_sender_id(), action, target)

func flush_lobby_toilet() -> void:
	if Net.is_server():
		_flush_at_house(Net.my_id())
	elif Net.online():
		_request_lobby_flush.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _request_lobby_flush() -> void:
	if Net.is_server():
		_flush_at_house(multiplayer.get_remote_sender_id())

func _flush_at_house(peer: int) -> void:
	if not is_instance_valid(lobby) or not Net.players.has(peer) or not lobby.can_flush(peer):
		return
	if lobby.play_toilet_flush() and Net.players.size() > 1:
		_show_lobby_flush.rpc()

@rpc("authority", "call_remote", "reliable")
func _show_lobby_flush() -> void:
	if is_instance_valid(lobby):
		lobby.play_toilet_flush()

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
	if Net.online() and not Net.session_id.is_empty():
		_process_clips()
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
		_open_team_studio()
	else:
		start_journey(_navigation_seed)

func start_journey(run_seed: int) -> void:
	if not Net.is_server() or is_instance_valid(journey):
		return
	if is_instance_valid(lobby):
		if not lobby.departure_ready():
			return
		if Game.next_level() == 1:
			_start_navigation("outbound", run_seed)
			return
	expedition_loadout = Game.state.get("loadout", {}).duplicate()
	_route_frames = 0
	var level_number: int = Game.next_level()
	var video_run: String = "%d-%d-%s" % [run_seed, level_number, Crypto.new().generate_random_bytes(16).hex_encode()]
	for peer in Net.players:
		if peer != 1:
			_launch_journey.rpc_id(peer, run_seed, expedition_loadout, level_number, video_run)
	_launch_journey(run_seed, expedition_loadout, level_number, video_run)

func _sync_journey(peer: int) -> void:
	if is_instance_valid(journey):
		_launch_journey.rpc_id(peer, journey.seed_value, expedition_loadout, journey.level_number, _video_run)
		if not journey.settlement_error.is_empty():
			_route_save_failed.rpc_id(peer, journey.settlement_error)
	elif not _payout.is_empty():
		_show_payout.rpc_id(peer, _payout)
	elif is_instance_valid(_navigation):
		_show_navigation.rpc_id(peer, _navigation.kind, _navigation_seed, _navigation.elapsed)
	elif _gathering:
		_show_party.rpc_id(peer)
	elif is_instance_valid(lobby):
		_show_team.rpc_id(peer, lobby.seed_value, _studio_photos)
		_tv_send.rpc_id(peer, tv_now())
		_departure_status.rpc_id(peer, lobby.seed_value, lobby.departure_status)

@rpc("authority", "reliable")
func _launch_journey(run_seed: int, loadout: Dictionary, level_number: int, video_run: String) -> void:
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
	_video_run = video_run
	journey.setup(course.instantiate() as Node3D, run_seed, loadout, level_number, video_run)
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
		journey.close_capture()
		_clip_finish_run = _video_run
		_clip_finish_at = Time.get_ticks_msec() + CLIP_FINISH_MSEC
		for peer: int in Net.players:
			if peer != 1:
				_clip_finish_peers[peer] = true
				_close_route_capture.rpc_id(peer, _clip_finish_run)
		if not _clip_finish_peers.is_empty():
			return
	_settle_journey()

func _settle_journey() -> void:
	_clip_finish_run = ""
	_clip_finish_peers.clear()
	if _pending_report.is_empty():
		_pending_report = journey.report()
		_pending_report["footage"] = _route_frames / Clips.FRAME_RATE
	var campaign_reset: bool = bool(_pending_report.get("failed", false))
	var error: Error = Game.reset_campaign() if campaign_reset else Game.complete_route(_pending_report)
	if error != OK:
		var message: String = Game.save_error_message(error, "Не вдалося зберегти результат. Спробуйте повернутися ще раз.")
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

func share_clip(clip: Dictionary) -> void:
	if clip.is_empty():
		return
	if Net.is_server():
		_accept_clip(clip, 1)
	else:
		var result: Clips.StoreResult = Clips.save_clip(clip)
		if result in [Clips.StoreResult.STORED, Clips.StoreResult.ALREADY_STORED] and not _clip_session.is_empty():
			_clip_transfer.enqueue(1, Clips.segment_key(clip), clip.get("run", ""))

func _process_clips() -> void:
	var now: int = Time.get_ticks_msec()
	_clip_transfer.advance(now, _send_clip_part, _clip_finish_run)
	if _clip_finish_run.is_empty():
		return
	if Net.is_server():
		if _clip_finish_peers.is_empty() or now >= _clip_finish_at:
			_settle_journey()
	elif not _clip_transfer.has_run(1, _clip_finish_run):
		_route_capture_closed.rpc_id(1, _clip_finish_run)
		_clip_finish_run = ""

func _clip_peers_changed() -> void:
	if not Net.is_server():
		return
	_clip_transfer.retain_peers(Net.players)
	for peer: int in _clip_finish_peers.keys():
		if not Net.players.has(peer):
			_clip_finish_peers.erase(peer)

func _send_clip_part(peer: int, key: String, index: int, count: int, part: PackedByteArray) -> void:
	_receive_clip_part.rpc_id(peer, key, index, count, part)

@rpc("any_peer", "call_remote", "reliable", 7)
func _receive_clip_part(key: String, index: int, count: int, part: PackedByteArray) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if not _is_clip_peer(sender):
		return
	var received: ClipTransfer.Part = _clip_transfer.receive(sender, key, index, count, part)
	if received == ClipTransfer.Part.IGNORE:
		return
	if received == ClipTransfer.Part.COMPLETE:
		var clip: Variant = _clip_transfer.assembled(sender)
		if clip is Dictionary and Clips.segment_key(clip) == key:
			var result: Clips.StoreResult = _accept_clip(clip, sender) if Net.is_server() else Clips.save_clip(clip)
			if result == Clips.StoreResult.FAILED:
				return
			if not Net.is_server() and result == Clips.StoreResult.STORED:
				_refresh_screen_clip()
		_clip_transfer.finish(sender)
	_clip_part_received.rpc_id(sender, key, index)

@rpc("any_peer", "call_remote", "reliable", 7)
func _clip_part_received(key: String, index: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if _is_clip_peer(sender):
		_clip_transfer.acknowledge(sender, key, index)

func _is_clip_peer(peer: int) -> bool:
	return peer > 1 and Net.players.has(peer) if Net.is_server() else peer == 1

@rpc("authority", "call_remote", "reliable", 7)
func _close_route_capture(run: String) -> void:
	if not is_instance_valid(journey) or run != _video_run:
		return
	journey.close_capture()
	_clip_finish_run = run

@rpc("any_peer", "call_remote", "reliable", 7)
func _route_capture_closed(run: String) -> void:
	if Net.is_server() and run == _clip_finish_run:
		_clip_finish_peers.erase(multiplayer.get_remote_sender_id())

func _accept_clip(clip: Dictionary, sender: int) -> Clips.StoreResult:
	var author: String = Net.clip_author(sender)
	if author.is_empty() or clip.get("author") != author:
		return Clips.StoreResult.INVALID
	var result: Clips.StoreResult = Clips.save_clip(clip)
	if result != Clips.StoreResult.STORED:
		return result
	var run_id: String = clip.get("run", "")
	if is_instance_valid(journey) and run_id == _video_run:
		var frames: Array = clip["frames"]
		_route_frames += frames.size()
	var key: String = Clips.segment_key(clip)
	for peer: int in Net.players:
		if peer != 1 and peer != sender:
			_clip_transfer.enqueue(peer, key, run_id)
	_refresh_screen_clip()
	if is_instance_valid(lobby) and run_id.get_slice("-", 1).to_int() > 0:
		_studio_photos = Clips.random_stills(STUDIO_PHOTO_LIMIT)
		_show_studio_photos.rpc(lobby.seed_value, _studio_photos)
		_show_studio_photos(lobby.seed_value, _studio_photos)
	return result

@rpc("authority", "reliable")
func _show_studio_photos(token: int, photos: Array) -> void:
	if is_instance_valid(lobby) and lobby.seed_value == token:
		lobby.show_studio_photos(photos)

func _refresh_screen_clip() -> void:
	if is_instance_valid(lobby):
		lobby.show_tv(tv_now())

func _remove_journey() -> void:
	_pending_report.clear()
	_clip_finish_run = ""
	_clip_finish_peers.clear()
	_settling_route = false
	if is_instance_valid(journey):
		journey.finish_capture()
		journey.hide()
		journey.process_mode = Node.PROCESS_MODE_DISABLED
		journey.name = "RetiredJourney"
		journey.queue_free()
	journey = null
	_video_run = ""
