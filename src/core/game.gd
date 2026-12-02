extends Node

signal state_changed
signal notice(message: String)

const SAVE_PATH := "user://team_save.json"
const SAVE_VERSION := 1

var state := {}
var _save_supported := true

func _ready() -> void:
	state = TeamRules.restore({})

func host_load() -> void:
	var saved := JsonStore.read(SAVE_PATH)
	var version = saved.get("schema_version", 0)
	_save_supported = version == 0 or version == SAVE_VERSION
	if not _save_supported:
		push_warning("Unsupported team save version: %s" % version)
	state = TeamRules.restore(saved if _save_supported else {})
	state_changed.emit()

func next_level() -> int:
	return maxi(1, int(state.get("next_level", 1)))

func reset_campaign() -> Error:
	if not Net.is_server():
		return ERR_UNAUTHORIZED
	if not _save_supported:
		return ERR_FILE_UNRECOGNIZED
	return _commit(TeamRules.restore({}))

func send_snapshot(peer: int) -> void:
	_receive_state.rpc_id(peer, state)

func request(command: String, args: Array = []) -> void:
	if Net.is_server():
		_handle(1, command, args)
	elif Net.online():
		_request.rpc_id(1, command, args)

@rpc("any_peer", "reliable")
func _request(command: String, args: Array) -> void:
	if Net.is_server():
		_handle(multiplayer.get_remote_sender_id(), command, args)

func _handle(peer: int, command: String, args: Array) -> void:
	if not Net.players.has(peer):
		return
	if not _save_supported:
		_notify(peer, "Ця версія гри не підтримує формат збереження.")
		return
	var candidate := state.duplicate(true)
	var rejection := TeamRules.apply(candidate, command, args)
	if not rejection.is_empty():
		_notify(peer, rejection)
		return
	if _commit(candidate) != OK:
		_notify(peer, "Не вдалося зберегти зміни.")

## Commit the route while the host still owns the live expedition.
func complete_route(route: Dictionary) -> Error:
	if not Net.is_server():
		return ERR_UNAUTHORIZED
	if not _save_supported:
		return ERR_FILE_UNRECOGNIZED
	var candidate: Dictionary = state.duplicate(true)
	TeamRules.finish_route(candidate, route)
	return _commit(candidate)

func _commit(candidate: Dictionary) -> Error:
	candidate["schema_version"] = SAVE_VERSION
	var error: Error = JsonStore.write(SAVE_PATH, candidate)
	if error != OK:
		push_warning("Team save failed: " + error_string(error))
		return error
	state = candidate
	state_changed.emit()
	for id in Net.players:
		if id != 1:
			send_snapshot(id)
	return OK

func announce_route_result() -> void:
	if not Net.is_server():
		return
	var message: String = TeamRules.describe(state["last_report"])
	for id in Net.players:
		_notify(id, message)

func _notify(peer: int, message: String) -> void:
	if peer == 1:
		notice.emit(message)
	else:
		_receive_notice.rpc_id(peer, message)

@rpc("authority", "reliable")
func _receive_notice(message: String) -> void:
	notice.emit(message)

@rpc("authority", "reliable")
func _receive_state(snapshot: Dictionary) -> void:
	state = snapshot
	state_changed.emit()
