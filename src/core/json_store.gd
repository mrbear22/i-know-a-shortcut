class_name JsonStore extends RefCounted

class ReadResult:
	var error: Error
	var value: Dictionary

	func _init(status: Error, object: Dictionary = {}) -> void:
		error = status
		value = object

static func read(path: String) -> Dictionary:
	var result: ReadResult = read_object(path)
	if result.error != OK and result.error != ERR_FILE_NOT_FOUND:
		push_warning("Could not read JSON object at %s: %s" % [path, error_string(result.error)])
	return result.value

static func read_object(path: String) -> ReadResult:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ReadResult.new(FileAccess.get_open_error())
	var contents: String = file.get_as_text()
	var read_error: Error = file.get_error()
	if read_error != OK and read_error != ERR_FILE_EOF:
		return ReadResult.new(read_error)
	var parser: JSON = JSON.new()
	if parser.parse(contents) != OK or not parser.data is Dictionary:
		return ReadResult.new(ERR_FILE_CORRUPT)
	return ReadResult.new(OK, parser.data)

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
