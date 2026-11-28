extends Node
## Connection management (ENet listen-server). The host is authoritative for the world:
## animals, physics items, footage and economy. Each client owns its character.

signal players_changed
signal joined
signal join_failed
signal disconnected

const DEFAULT_PORT := 24680
const MAX_PLAYERS := 6

var players := {}   # peer_id -> {name, look}

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): _reset(); join_failed.emit())
	multiplayer.server_disconnected.connect(func(): _reset(); disconnected.emit())

func host(port := DEFAULT_PORT) -> int:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	players = {1: Profile.info()}
	players_changed.emit()
	return OK

func join(address: String, port := DEFAULT_PORT) -> int:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK

func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_reset()

func _reset() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()

func online() -> bool:
	return multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)

func is_server() -> bool:
	return online() and multiplayer.is_server()

func my_id() -> int:
	return multiplayer.get_unique_id()

func pname(peer: int) -> String:
	return str(players.get(peer, {}).get("name", "Хтось"))

func _on_connected() -> void:
	_register.rpc_id(1, Profile.info())
	joined.emit()

func _on_peer_connected(_id: int) -> void:
	pass

func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	players.erase(id)
	_sync_players.rpc(players)
	players_changed.emit()
	get_node("/root/Main").on_peer_left(id)

@rpc("any_peer", "reliable")
func _register(info: Dictionary) -> void:
	if not is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	players[id] = {"name": str(info.get("name", "?")).left(24), "look": CosmeticDB.sanitize(info.get("look", {}))}
	_sync_players.rpc(players)
	players_changed.emit()
	get_node("/root/Main").on_peer_registered(id)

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
	players[id] = {"name": str(info.get("name", "?")).left(24), "look": CosmeticDB.sanitize(info.get("look", {}))}
	_sync_players.rpc(players)
	players_changed.emit()
