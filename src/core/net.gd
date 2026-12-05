extends Node
## Session membership over Steam lobbies, protocol compatibility and profile snapshots.
## The host creates a friends-only lobby; friends enter it from an invite (the Steam
## overlay or the in-game friend picker), the Steam friends list or the in-game list of
## friends' lobbies. Any MultiplayerPeer can be
## attached directly (the foundational session test uses a loopback peer).

signal peer_registered(peer: int)
signal players_changed
signal hosted
signal host_failed(message: String)
signal joined
signal join_failed(message: String)
signal disconnected
signal invite_received(name: String)

const MAX_PLAYERS: int = 6
const PROTOCOL_VERSION: int = 45
const APP_ID_SETTING: String = "steam/initialization/app_data/app_id"
const LOBBY_GAME: String = "i_know_a_shortcut"
const CONTENT_MISMATCH: String = "Хост має іншу версію гри або інші моди."

var players: Dictionary = {}   # peer_id -> {name, look}
var steam_ready: bool = false
var steam_error: String = ""
var lobby_id: int = 0
## Identifies this host session across transport reconnects.
var session_id: String = ""
var _local_author: String = Crypto.new().generate_random_bytes(16).hex_encode()
var _clip_authors: Dictionary[int, String] = {}
var _creating_lobby: bool = false
var _joining_lobby: int = 0
var _invites: Dictionary = {}   # lobby -> inviter name, from invites received in game

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(func() -> void: _reset(); disconnected.emit())
	_start_steam()

func _start_steam() -> void:
	if DisplayServer.get_name() == "headless":
		steam_error = "Steam недоступний у режимі без вікна."
		return
	var app_id: int = int(ProjectSettings.get_setting(APP_ID_SETTING, 480))
	var result: Dictionary = Steam.steamInitEx(app_id, true)
	steam_ready = int(result.get("status", -1)) == Steam.STEAM_API_INIT_RESULT_OK
	if not steam_ready:
		steam_error = "Steam не запущено. Відкрийте Steam і перезапустіть гру."
		push_warning("Steam initialization failed: %s" % str(result.get("verbal", result)))
		return
	Profile.use_platform_name(Steam.getPersonaName())
	Steam.lobby_created.connect(_on_lobby_created)
	Steam.lobby_joined.connect(_on_lobby_joined)
	Steam.join_requested.connect(func(requested: int, _friend: int) -> void: join_lobby(requested))
	Steam.lobby_invite.connect(_on_lobby_invite)
	_join_from_launch_arguments.call_deferred()

## Steam starts the game with "+connect_lobby <id>" when a friend joins while it is closed.
func _join_from_launch_arguments() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_args()
	var index: int = arguments.find("+connect_lobby")
	if index >= 0 and index + 1 < arguments.size() and arguments[index + 1].is_valid_int():
		join_lobby(arguments[index + 1].to_int())

## Starts a friends-only lobby. `hosted` or `host_failed` follows.
func host_lobby() -> Error:
	if not steam_ready:
		return ERR_UNAVAILABLE
	if online() or _creating_lobby:
		return ERR_ALREADY_IN_USE
	_creating_lobby = true
	Steam.createLobby(Steam.LOBBY_TYPE_FRIENDS_ONLY, MAX_PLAYERS)
	return OK

## Enters a friend's lobby. `joined` or `join_failed` follows.
func join_lobby(id: int) -> Error:
	if not steam_ready:
		return ERR_UNAVAILABLE
	if id == 0 or id == lobby_id:
		return ERR_INVALID_PARAMETER
	if online():
		leave()
	_joining_lobby = id
	_invites.erase(id)
	Steam.joinLobby(id)
	return OK

## Lobbies of Steam friends who are playing this game, then lobbies this player was
## invited to in game: [{lobby, name}].
func friend_lobbies() -> Array[Dictionary]:
	var lobbies: Array[Dictionary] = []
	if not steam_ready:
		return lobbies
	var app_id: int = Steam.getAppID()
	var listed: Dictionary = {}
	for index: int in Steam.getFriendCount(Steam.FRIEND_FLAG_IMMEDIATE):
		var friend: int = Steam.getFriendByIndex(index, Steam.FRIEND_FLAG_IMMEDIATE)
		var game: Dictionary = Steam.getFriendGamePlayed(friend)
		var lobby: int = int(game.get("lobby", 0))
		if lobby != 0 and int(game.get("id", 0)) == app_id:
			lobbies.append({"lobby": lobby, "name": Steam.getFriendPersonaName(friend)})
			listed[lobby] = true
	for lobby: int in _invites:
		if not listed.has(lobby):
			lobbies.append({"lobby": lobby, "name": str(_invites[lobby])})
	return lobbies

func can_invite() -> bool:
	return steam_ready and lobby_id != 0

## Opens the Steam overlay's invite dialog. The overlay exists only when Steam launched
## the game, so a game started outside Steam gets false and offers its own friend picker.
func open_invite_overlay() -> bool:
	if not can_invite() or not Steam.isOverlayEnabled():
		return false
	Steam.activateGameOverlayInviteDialog(lobby_id)
	return true

## Steam friends who are online: [{id, name, playing, member}], players of this game first.
func online_friends() -> Array[Dictionary]:
	var friends: Array[Dictionary] = []
	if not steam_ready:
		return friends
	var members: Dictionary = {}
	if lobby_id != 0:
		for index: int in Steam.getNumLobbyMembers(lobby_id):
			members[Steam.getLobbyMemberByIndex(lobby_id, index)] = true
	var app_id: int = Steam.getAppID()
	for index: int in Steam.getFriendCount(Steam.FRIEND_FLAG_IMMEDIATE):
		var friend: int = Steam.getFriendByIndex(index, Steam.FRIEND_FLAG_IMMEDIATE)
		if Steam.getFriendPersonaState(friend) == Steam.PERSONA_STATE_OFFLINE:
			continue
		var game: Dictionary = Steam.getFriendGamePlayed(friend)
		friends.append({"id": friend, "name": Steam.getFriendPersonaName(friend), "playing": int(game.get("id", 0)) == app_id, "member": members.has(friend)})
	friends.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["playing"] if a["playing"] != b["playing"] else str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	return friends

## Sends a Steam lobby invite; it reaches the friend's Steam chat and, if the game is
## running, the friend's «Приєднатися» page.
func invite_friend(friend: int) -> bool:
	return can_invite() and Steam.inviteUserToLobby(lobby_id, friend)

func _on_lobby_invite(inviter: int, lobby: int, game: int) -> void:
	if game != Steam.getAppID() or lobby == 0 or lobby == lobby_id:
		return
	var name: String = Steam.getFriendPersonaName(inviter)
	_invites[lobby] = name
	invite_received.emit(name)

func _on_lobby_created(result: int, created: int) -> void:
	if not _creating_lobby:
		return
	_creating_lobby = false
	if result != Steam.RESULT_OK:
		host_failed.emit("Steam не зміг створити лобі (код %d)." % result)
		return
	lobby_id = created
	Steam.setLobbyData(lobby_id, "game", LOBBY_GAME)
	Steam.setLobbyData(lobby_id, "protocol", str(PROTOCOL_VERSION))
	Steam.setLobbyData(lobby_id, "host", Steam.getPersonaName())
	var peer: SteamMultiplayerPeer = SteamMultiplayerPeer.new()
	var error: Error = peer.host_with_lobby(lobby_id) as Error
	if error != OK:
		leave()
		host_failed.emit("Не вдалося відкрити гру в лобі (%s)." % error_string(error))
		return
	attach(peer, true)
	hosted.emit()

func _on_lobby_joined(entered: int, _permissions: int, _locked: bool, response: int) -> void:
	if entered != _joining_lobby:
		return # The host also enters the lobby it has just created.
	_joining_lobby = 0
	if response != Steam.CHAT_ROOM_ENTER_RESPONSE_SUCCESS:
		Steam.leaveLobby(entered)
		join_failed.emit("Не вдалося увійти до лобі: воно заповнене, закрите або вже не існує.")
		return
	lobby_id = entered
	if Steam.getLobbyData(entered, "game") != LOBBY_GAME:
		leave()
		join_failed.emit("Це лобі належить іншій грі.")
		return
	var host_protocol: String = Steam.getLobbyData(entered, "protocol")
	if host_protocol != str(PROTOCOL_VERSION):
		leave()
		join_failed.emit("Хост має іншу версію гри: протокол %s, у вас %d." % [host_protocol.left(8), PROTOCOL_VERSION])
		return
	var peer: SteamMultiplayerPeer = SteamMultiplayerPeer.new()
	var error: Error = peer.connect_to_lobby(entered) as Error
	if error != OK:
		leave()
		join_failed.emit("Не вдалося підключитися до хоста (%s)." % error_string(error))
		return
	attach(peer, false)

## Uses `peer` as the session transport. A host registers itself as player 1.
func attach(peer: MultiplayerPeer, as_host: bool) -> void:
	multiplayer.multiplayer_peer = peer
	if as_host:
		session_id = Crypto.new().generate_random_bytes(16).hex_encode()
		players = {1: Profile.info()}
		players_changed.emit()

func leave() -> void:
	if online():
		multiplayer.multiplayer_peer.close()
	_reset()

func _reset() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	_clip_authors.clear()
	session_id = ""
	_creating_lobby = false
	_joining_lobby = 0
	if lobby_id != 0 and steam_ready:
		Steam.leaveLobby(lobby_id)
	lobby_id = 0

func online() -> bool:
	return multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)

func is_server() -> bool:
	return online() and multiplayer.is_server()

func my_id() -> int:
	return multiplayer.get_unique_id()

func pname(peer: int) -> String:
	return str(players.get(peer, {}).get("name", "Хтось"))

## Steam supplies the account identity from the connection. Direct test transports
## register a stable author for the lifetime of the connecting process.
func clip_author(peer: int) -> String:
	var transport: SteamMultiplayerPeer = multiplayer.multiplayer_peer as SteamMultiplayerPeer
	if peer == my_id():
		if transport and steam_ready:
			return "steam-%d" % Steam.getSteamID()
		return "local-" + _local_author
	if transport:
		var account: int = transport.get_steam_id_for_peer_id(peer)
		return "steam-%d" % account if account > 0 else ""
	return _clip_authors.get(peer, "")

func _on_connected() -> void:
	_register.rpc_id(1, Profile.info(), Content.fingerprint(), PROTOCOL_VERSION, Content.entry_digests(), _local_author)

func _on_connection_failed() -> void:
	_reset()
	join_failed.emit("Не вдалося підключитися до хоста.")

func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	players.erase(id)
	_clip_authors.erase(id)
	_sync_players.rpc(players)
	players_changed.emit()

@rpc("any_peer", "reliable")
func _register(info: Dictionary, fingerprint: String, protocol: int, digests: Dictionary, local_author: String) -> void:
	if not is_server():
		return
	var id: int = multiplayer.get_remote_sender_id()
	if players.has(id):
		return
	if protocol != PROTOCOL_VERSION or fingerprint != Content.fingerprint():
		var difference: String = "протокол %d, у хоста %d" % [protocol, PROTOCOL_VERSION] if protocol != PROTOCOL_VERSION else _content_difference(digests)
		push_warning("Refused peer %d, content differs: %s" % [id, difference])
		_registration_rejected.rpc_id(id, difference)
		return
	if not multiplayer.multiplayer_peer is SteamMultiplayerPeer:
		if not RegEx.create_from_string("^[a-f0-9]{32}$").search(local_author):
			return
		var author: String = "local-" + local_author
		if author == clip_author(1) or _clip_authors.values().has(author):
			return
		_clip_authors[id] = author
	players[id] = {"name": str(info.get("name", "?")).left(24), "look": _clean_look(info.get("look", {}))}
	_sync_players.rpc(players)
	players_changed.emit()
	Game.send_snapshot(id)
	_registration_accepted.rpc_id(id, session_id)
	peer_registered.emit(id)

@rpc("authority", "reliable")
func _sync_players(p: Dictionary) -> void:
	players = p
	players_changed.emit()

## Called when the local profile changes (wardrobe).
func push_my_info() -> void:
	if not online():
		return
	if is_server():
		_update_info_server(1, Profile.info())
	else:
		_update_info.rpc_id(1, Profile.info())

@rpc("any_peer", "reliable")
func _update_info(info: Dictionary) -> void:
	if is_server():
		_update_info_server(multiplayer.get_remote_sender_id(), info)

func _update_info_server(id: int, info: Dictionary) -> void:
	if not players.has(id):
		return
	players[id] = {"name": str(info.get("name", "?")).left(24), "look": _clean_look(info.get("look", {}))}
	_sync_players.rpc(players)
	players_changed.emit()

@rpc("authority", "reliable")
func _registration_accepted(host_session: String) -> void:
	session_id = host_session
	joined.emit()

## The entries whose definitions differ between the host and a joining player, named so
## both can tell an outdated checkout, a local edit or a mod apart.
static func _content_difference(theirs: Dictionary) -> String:
	var mine: Dictionary = Content.entry_digests()
	var differing: Array[String] = []
	for key: Variant in theirs:
		if mine.get(key) != theirs[key]:
			differing.append(str(key).left(64) + ("" if mine.has(key) else " (лише у гравця)"))
		if differing.size() > 40:
			break
	for key: String in mine:
		if not theirs.has(key):
			differing.append(key + " (лише у хоста)")
	if differing.is_empty():
		return "схема або API контенту"
	differing.sort()
	var shown: Array[String] = differing.slice(0, 6)
	return ", ".join(shown) + (" і ще %d" % (differing.size() - shown.size()) if differing.size() > shown.size() else "")

@rpc("authority", "reliable")
func _registration_rejected(difference: String) -> void:
	push_warning("Host uses a different content catalog or schema: " + difference)
	leave()
	join_failed.emit(CONTENT_MISMATCH + " Відрізняється: " + difference.left(400))

func _clean_look(value: Variant) -> Dictionary:
	return CosmeticDB.sanitize(value if value is Dictionary else {})
