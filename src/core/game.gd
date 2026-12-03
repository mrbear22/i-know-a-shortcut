extends Node

signal state_changed
signal notice(message: String)

const SAVE_DIR := "user://saves"
const LEGACY_SAVE_PATH := "user://team_save.json"
const DEBUG_SAVE_PATH := "user://saves/debug.json"
const SAVE_VERSION := 1

## The campaign slot the host plays; every commit is written here.
var save_path: String = SAVE_DIR + "/campaign_1.json"

var state := {}
var _save_supported := true

func _ready() -> void:
	state = TeamRules.restore({})

## Campaign slots, newest first: [{path, team, day, level, money, fans, debug, modified}].
## The debug slot is listed only once it exists.
func slots() -> Array[Dictionary]:
	_adopt_legacy_save()
	var found: Array[Dictionary] = []
	for filename: String in DirAccess.get_files_at(SAVE_DIR):
		if not filename.ends_with(".json"):
			continue
		var path: String = SAVE_DIR.path_join(filename)
		var saved: Dictionary = JsonStore.read(path)
		if saved.is_empty():
			continue
		found.append({
			"path": path,
			"team": str(saved.get("team", "")),
			"day": int(saved.get("day", 1)),
			"level": maxi(1, int(saved.get("next_level", 1))),
			"money": int(saved.get("money", 0)),
			"fans": int(saved.get("fans", 0)),
			"debug": bool(saved.get("debug", false)),
			"modified": FileAccess.get_modified_time(path),
		})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["modified"]) > int(b["modified"]))
	return found

## Picks the slot the next hosted session loads and saves.
func select_slot(path: String) -> void:
	save_path = path

## Creates a fresh campaign slot (or the debug campaign) and selects it.
func create_slot(debug: bool = false) -> Error:
	_adopt_legacy_save()
	var path: String = DEBUG_SAVE_PATH
	if not debug:
		var number: int = 1
		while FileAccess.file_exists(SAVE_DIR.path_join("campaign_%d.json" % number)):
			number += 1
		path = SAVE_DIR.path_join("campaign_%d.json" % number)
	var fresh: Dictionary = TeamRules.restore({"debug": debug})
	fresh["schema_version"] = SAVE_VERSION
	var error: Error = JsonStore.write(path, fresh)
	if error == OK:
		save_path = path
	return error

## The single save of earlier versions becomes the first campaign slot.
func _adopt_legacy_save() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	if FileAccess.file_exists(LEGACY_SAVE_PATH) and not FileAccess.file_exists(SAVE_DIR.path_join("campaign_1.json")):
		DirAccess.rename_absolute(LEGACY_SAVE_PATH, SAVE_DIR.path_join("campaign_1.json"))

func host_load() -> void:
	_adopt_legacy_save()
	var saved := JsonStore.read(save_path)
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
	return _commit(TeamRules.restore({"debug": state.get("debug", false), "team": state.get("team", TeamRules.START_STATE["team"])}))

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
	TeamRules.top_up_debug(candidate)
	DirAccess.make_dir_recursive_absolute(save_path.get_base_dir())
	var error: Error = JsonStore.write(save_path, candidate)
	if error != OK:
		push_warning("Team save failed: " + error_string(error))
		return error
	state = candidate
	state_changed.emit()
	for id in Net.players:
		if id != 1:
			send_snapshot(id)
	return OK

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
