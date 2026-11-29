extends Node
## Runtime catalog. Built-in IDs remain stable for saves and recordings.
const SCHEMA := 1
const ROOT := "user://mods"
const Cosmetics := preload("res://src/data/cosmetic_db.gd")
const BUILTINS := {
	"item": preload("res://src/data/item_db.gd").DEFS,
	"contract": preload("res://src/data/contract_db.gd").DEFS,
}
const OVERRIDES := {
	"item": ["name", "desc", "price", "fans", "mass", "charges"],
	"contract": ["name", "desc", "client", "reward", "fans", "req_fans"],
}

var _definitions := {}
var _fingerprint := ""
var _models := {}

func _ready() -> void:
	var directory := DirAccess.open(ROOT)
	var packs := {}
	if directory:
		var folders := directory.get_directories()
		folders.sort()
		for id in folders:
			var path := ROOT.path_join(id).path_join("manifest.json")
			var file := FileAccess.open(path, FileAccess.READ)
			var manifest := JSON.new()
			if file and file.get_length() <= 1024 * 1024 and manifest.parse(file.get_as_text()) == OK:
				packs[id] = manifest.data
			else:
				packs[id] = null
	rebuild(packs)

func definition(kind: String, id: String) -> Dictionary:
	return _definitions.get(kind, {}).get(id, {}).duplicate(true)

func item_behavior(id: String) -> String:
	return _definitions["item"].get(id, {}).get("use", "")

func ids(kind: String) -> Array:
	return _definitions.get(kind, {}).keys()

func has_model(path: String) -> bool:
	return _models.has(path) or (path.begins_with("res://") and ResourceLoader.exists(path, "PackedScene"))

func model(path: String) -> PackedScene:
	if _models.has(path):
		return _models[path]
	if path.begins_with("res://") and ResourceLoader.exists(path, "PackedScene"):
		return load(path) as PackedScene
	return null

func fingerprint() -> String:
	return _fingerprint

## Packs are installed atomically, in dependency order. Returns rejected pack_ids and reasons.
func rebuild(packs: Dictionary) -> Dictionary:
	_definitions = {}
	_models = {}
	for kind in BUILTINS:
		_definitions[kind] = BUILTINS[kind].duplicate(true)
	for slot in Cosmetics.SLOTS:
		_definitions[slot] = Cosmetics.DEFS[slot].duplicate(true)
	var pending := packs.keys()
	pending.sort()
	var accepted := {}
	var rejected := {}
	var id_pattern := RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}$")
	while not pending.is_empty():
		var progressed := false
		for id in pending.duplicate():
			var pack = packs[id]
			if id == "core" or not id_pattern.search(id) or not pack is Dictionary or pack.get("id") != id or pack.get("schema") != SCHEMA or not pack.get("version") is String or pack["version"].is_empty() or not pack.get("requires", {}) is Dictionary or not pack.get("entries") is Array:
				rejected[id] = "Invalid manifest"
			else:
				var requires: Dictionary = pack.get("requires", {})
				var waiting := false
				for dependency in requires:
					if dependency in pending:
						waiting = true
					elif not accepted.has(dependency) or accepted[dependency] != requires[dependency]:
						rejected[id] = "Missing or incompatible dependency: " + dependency
						break
				if not rejected.has(id):
					if waiting:
						continue
					var error := _install(id, pack["entries"], requires, id_pattern)
					if error.is_empty():
						accepted[id] = pack["version"]
					else:
						rejected[id] = error
			pending.erase(id)
			progressed = true
		if not progressed:
			for id in pending:
				rejected[id] = "Cyclic dependency or dependency on a cycle"
			break
	for id in rejected:
		push_warning("Content pack %s: %s" % [id, rejected[id]])
	_fingerprint = var_to_str([SCHEMA, accepted, _definitions]).sha256_text()
	return rejected

func _install(pack_id: String, entries: Array, requires: Dictionary, pattern: RegEx) -> String:
	var staged := {}
	var staged_models := {}
	for entry in entries:
		if not entry is Dictionary:
			return "Expected a content entry object"
		var kind = entry.get("kind")
		var local_id = entry.get("id")
		var base_id = entry.get("base")
		var overrides = entry.get("values", {})
		if not _definitions.has(kind) or not local_id is String or not pattern.search(local_id) or not base_id is String or not overrides is Dictionary:
			return "Invalid content entry"
		var id: String = pack_id + ":" + local_id
		if staged.has(id):
			return "Duplicate content ID: " + id
		if ":" in base_id and not requires.has(base_id.get_slice(":", 0)):
			return "Undeclared template dependency: " + base_id
		var base := definition(kind, base_id)
		if base.is_empty():
			return "Unknown template: " + base_id
		for key in overrides:
			if key not in OVERRIDES.get(kind, ["name", "fans"]) or not base.has(key) or not _valid_value(base[key], overrides[key]):
				return "Invalid field %s in %s" % [key, id]
			if key == "mass" and float(overrides[key]) <= 0.0:
				return "Invalid field mass in " + id
			base[key] = type_convert(overrides[key], typeof(base[key]))
		if kind == "item":
			base["model_template"] = base.get("model_template", base_id)
		if entry.has("model"):
			var filename: Variant = entry["model"]
			var filename_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}[.]glb$")
			if kind not in ["body", "item"] or not filename is String or not filename_pattern.search(filename):
				return "Invalid model filename or unsupported model slot in " + id
			var path := ROOT.path_join(pack_id).path_join(filename)
			var asset := ContentModel.read(path)
			if asset.is_empty():
				return "Missing or invalid embedded GLB: " + filename
			staged_models[path] = asset["scene"]
			base["glb"] = path
			base["model_sha256"] = asset["digest"]
		staged[id] = [kind, base]
	for id in staged:
		_definitions[staged[id][0]][id] = staged[id][1]
	_models.merge(staged_models)
	return ""

func _valid_value(original: Variant, value: Variant) -> bool:
	if original is String:
		return value is String and value.length() <= 1024
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number >= 0.0 and number <= 100000.0 and (not original is int or floor(number) == number)
