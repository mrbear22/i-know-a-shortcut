class_name JsonStore extends RefCounted

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	if value is Dictionary:
		return value
	push_warning("Invalid JSON object at " + path)
	return {}

static func write(path: String, value: Dictionary) -> Error:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(value))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	var directory := DirAccess.open(path.get_base_dir())
	if not directory:
		return DirAccess.get_open_error()
	var rename_error := directory.rename(temporary.get_file(), path.get_file())
	if rename_error != OK:
		push_warning("Save replacement failed: " + error_string(rename_error))
	return rename_error
