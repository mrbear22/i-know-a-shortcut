extends Node

signal state_changed
signal notice(message: String)

const SAVE_DIR: String = "user://saves"
const LEGACY_SAVE_PATH: String = "user://team_save.json"
const DEBUG_SAVE_PATH: String = "user://saves/debug.json"
const SAVE_VERSION: int = 1

## The campaign slot the host plays; every commit is written here.
var save_path: String = SAVE_DIR + "/campaign_1.json"

var state: Dictionary = {}
var _loaded_save_path: String = ""
var _save_load_error: Error = ERR_UNCONFIGURED

func _ready() -> void:
	state = TeamRules.restore({})

## Campaign slots, newest first. Unreadable slots retain their path and load error.
## The debug slot is listed only once it exists.
func slots() -> Array[Dictionary]:
	_adopt_legacy_save()
	var found: Array[Dictionary] = []
	for filename: String in DirAccess.get_files_at(SAVE_DIR):
		if not filename.ends_with(".json"):
			continue
		var path: String = SAVE_DIR.path_join(filename)
		var result: JsonStore.ReadResult = _read_slot(path)
		if result.error == ERR_FILE_NOT_FOUND:
			continue
		var saved: Dictionary = result.value if result.error == OK else {}
		found.append({
			"path": path,
			"error": result.error,
			"team": str(saved.get("team", "")),
			"day": int(saved.get("day", 1)),
			"level": maxi(1, int(saved.get("next_level", 1))),
			"money": int(saved.get("money", 0)),
			"fans": int(saved.get("fans", 0)),
			"debug": path == DEBUG_SAVE_PATH or bool(saved.get("debug", false)),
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
		path = SAVE_DIR.path_join("campaign_%d.json" % number)
		while FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			number += 1
			path = SAVE_DIR.path_join("campaign_%d.json" % number)
	var existing: JsonStore.ReadResult = _read_slot(path)
	if existing.error == OK:
		if not debug:
			return ERR_ALREADY_EXISTS
		save_path = path
		return OK
	if existing.error != ERR_FILE_NOT_FOUND:
		return existing.error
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

func validate_slot(path: String) -> Error:
	_adopt_legacy_save()
	var result: JsonStore.ReadResult = _read_slot(path)
	return OK if result.error == ERR_FILE_NOT_FOUND else result.error

func host_load() -> Error:
	_adopt_legacy_save()
	_loaded_save_path = ""
	var result: JsonStore.ReadResult = _read_slot(save_path)
	_save_load_error = OK if result.error == ERR_FILE_NOT_FOUND else result.error
	if _save_load_error != OK:
		push_warning("Could not load campaign slot %s: %s" % [save_path, error_string(_save_load_error)])
		return _save_load_error
	state = TeamRules.restore(result.value)
	_loaded_save_path = save_path
	state_changed.emit()
	return OK

func _read_slot(path: String) -> JsonStore.ReadResult:
	var result: JsonStore.ReadResult = JsonStore.read_object(path)
	if result.error != OK:
		if result.error == ERR_FILE_NOT_FOUND and not DirAccess.dir_exists_absolute(path):
			return result
		if result.error != ERR_FILE_CORRUPT:
			result.error = ERR_FILE_CANT_READ
		return result
	var version: Variant = result.value.get("schema_version", 0)
	if typeof(version) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(version)) or version < 0 or version != floorf(float(version)):
		result.error = ERR_FILE_CORRUPT
	elif version != 0 and version != SAVE_VERSION:
		result.error = ERR_FILE_UNRECOGNIZED
	elif not _is_campaign_object(result.value, version == SAVE_VERSION):
		result.error = ERR_FILE_CORRUPT
	return result

func _is_campaign_object(saved: Dictionary, current: bool) -> bool:
	var has_state: bool = not current and saved.get("pending_gear") is Dictionary
	for key: String in TeamRules.START_STATE:
		if not saved.has(key):
			continue
		has_state = true
		if not current:
			continue # Legacy slots use TeamRules.restore to migrate older fields.
		var expected: int = typeof(TeamRules.START_STATE[key])
		var actual: int = typeof(saved[key])
		if expected == TYPE_INT and actual == TYPE_FLOAT:
			if not is_finite(saved[key]) or saved[key] != floorf(saved[key]):
				return false
		elif expected != actual:
			return false
	return has_state

func save_error_message(error: Error, fallback: String) -> String:
	match error:
		ERR_FILE_CORRUPT:
			return "Збереження пошкоджено. Файл збережено без змін."
		ERR_FILE_UNRECOGNIZED:
			return "Ця версія гри не підтримує формат збереження."
		ERR_FILE_CANT_READ:
			return "Не вдалося прочитати збереження."
		_:
			return fallback

func next_level() -> int:
	return maxi(1, int(state.get("next_level", 1)))

func reset_campaign() -> Error:
	if not Net.is_server():
		return ERR_UNAUTHORIZED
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
	if _save_load_error != OK:
		_notify(peer, save_error_message(_save_load_error, "Спочатку відкрийте збереження."))
		return
	var candidate := state.duplicate(true)
	var rejection: String = TeamRules.apply(candidate, command, args)
	if not rejection.is_empty():
		_notify(peer, rejection)
		return
	var error: Error = _commit(candidate)
	if error != OK:
		_notify(peer, save_error_message(error, "Не вдалося зберегти зміни."))

## Commit the route while the host still owns the live expedition.
func complete_route(route: Dictionary) -> Error:
	if not Net.is_server():
		return ERR_UNAUTHORIZED
	var candidate: Dictionary = state.duplicate(true)
	TeamRules.finish_route(candidate, route)
	return _commit(candidate)

func _commit(candidate: Dictionary) -> Error:
	if _save_load_error != OK:
		return _save_load_error
	if save_path != _loaded_save_path:
		return ERR_UNCONFIGURED
	var existing: JsonStore.ReadResult = _read_slot(save_path)
	if existing.error != OK and existing.error != ERR_FILE_NOT_FOUND:
		return existing.error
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
