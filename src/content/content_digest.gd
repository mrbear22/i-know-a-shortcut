@tool
extends RefCounted
## Stable source fingerprints, including the raw digests exported into a PCK.

const INDEX_PATH: String = "res://content/source_digests.json"

static var _index: Dictionary = {}
static var _index_loaded: bool = false

static func file(path: String) -> String:
	var stored: String = _stored("files", path)
	return _source_file(path) if stored.is_empty() else stored

static func asset(path: String) -> String:
	var stored: String = _stored("assets", path)
	return _source_asset(path) if stored.is_empty() else stored

static func level(path: String) -> String:
	var stored: String = _stored("levels", path)
	return _source_level(path) if stored.is_empty() else stored

static func _stored(group: String, path: String) -> String:
	if not path.begins_with("res://"):
		return ""
	if not _index_loaded:
		_index_loaded = true
		if FileAccess.file_exists(INDEX_PATH):
			var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(INDEX_PATH))
			if value is Dictionary:
				_index = value
	return _index.get(group, {}).get(path, "")

## The exporter captures the authoring bytes and import settings before Godot remaps them.
static func build_index(paths: Array[String]) -> Dictionary:
	var index: Dictionary = {"files": {}, "assets": {}, "levels": {}}
	for path: String in paths:
		match path.get_extension().to_lower():
			"wav", "mp3", "ogg", "ogv", "tres", "res":
				index["files"][path] = _source_file(path)
			"glb", "fbx", "obj", "mesh":
				index["assets"][path] = _source_asset(path)
			"tscn", "scn":
				index["levels"][path] = _source_level(path)
	return index

## Normalize text resources so CRLF and LF checkouts give the same digest.
static func _source_file(path: String) -> String:
	if path.get_extension() in ["tscn", "tres", "import"]:
		return FileAccess.get_file_as_string(path).replace("\r", "").sha256_text()
	return FileAccess.get_sha256(path)

static func _source_asset(path: String) -> String:
	var settings: String = path + ".import"
	var digest: String = _source_file(path)
	if FileAccess.file_exists(settings):
		return JSON.stringify([digest, _source_file(settings)]).sha256_text()
	return digest

static func _source_level(scene: String) -> String:
	var digests: Dictionary = {}
	var pending: Array[String] = [scene]
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if digests.has(path):
			continue
		digests[path] = _source_asset(path)
		for dependency: String in ResourceLoader.get_dependencies(path):
			var resolved: String = dependency.get_slice("::", 2) if dependency.contains("::") else dependency
			if dependency.begins_with("uid://"):
				var uid: int = ResourceUID.text_to_id(dependency.get_slice("::", 0))
				if ResourceUID.has_id(uid):
					resolved = ResourceUID.get_id_path(uid)
			if resolved.begins_with("res://") and resolved.get_extension() in ["tscn", "scn", "tres", "res", "glb", "fbx", "obj", "mesh"]:
				pending.append(resolved)
	var paths: Array = digests.keys()
	paths.sort()
	var fingerprints: Array = []
	for path: String in paths:
		fingerprints.append([path, digests[path]])
	return JSON.stringify(fingerprints).sha256_text()

