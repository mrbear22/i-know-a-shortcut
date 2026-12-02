extends Node
## Manifest catalog. Core keeps the unqualified IDs already used by saves.
const SCHEMA: int = 1
const API: int = 1
const CORE: String = "core"
const BUILTIN_ROOT: String = "res://content/packs"
const MOD_ROOT: String = "user://mods"
const KINDS: Array[String] = ["item", "contract", "prop", "rig", "body", "hat", "bandana", "shirt", "pants", "glasses", "skin"]
const OVERRIDES: Dictionary = {
	"item": ["name", "desc", "price", "fans", "mass", "charges"],
	"contract": ["name", "desc", "client", "reward", "fans", "req_fans"],
	"body": ["name", "fans", "capsule_height", "scale", "yaw", "clavicle", "rig"],
}
const COLOR_FIELDS: Dictionary = {
	"hat": ["color", "band"], "bandana": ["color", "dots"], "shirt": ["color", "trim"],
	"pants": ["color", "boots"], "glasses": [], "skin": ["color"],
}
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,47}$"
const FILE_PATTERN: String = "^[A-Za-z0-9_-]{1,64}$"
const MAX_MANIFEST_BYTES: int = 1024 * 1024

var _definitions: Dictionary = {}
var _models: Dictionary = {}
var _motions: Dictionary = {}
var _fingerprint: String = ""

func _ready() -> void:
	rebuild(_discover(MOD_ROOT))

func _discover(root: String) -> Dictionary:
	var packs: Dictionary = {}
	var directory: DirAccess = DirAccess.open(root)
	if not directory:
		return packs
	for id in directory.get_directories():
		var path: String = root.path_join(id).path_join("manifest.json")
		if FileAccess.file_exists(path):
			packs[id] = _read_json(path, MAX_MANIFEST_BYTES)
		elif root == BUILTIN_ROOT and ResourceLoader.exists(path, "JSON"):
			var resource: JSON = load(path) as JSON
			packs[id] = resource.data if resource else null
		else:
			packs[id] = null
	return packs

func _read_json(path: String, limit: int) -> Variant:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file and file.get_length() <= limit:
		return JSON.parse_string(file.get_as_text())
	return null

func definition(kind: String, id: String) -> Dictionary:
	return _definitions.get(kind, {}).get(id, {}).duplicate(true)

func item_behavior(id: String) -> String:
	return _definitions["item"].get(id, {}).get("use", "")

func ids(kind: String) -> Array:
	return _definitions.get(kind, {}).keys()

func model(path: String) -> PackedScene:
	return _models.get(path)

func prop(id: String) -> PackedScene:
	return model(_definitions["prop"].get(id, {}).get("glb", ""))

func motion(path: String) -> Dictionary:
	return _motions.get(path, {}).duplicate(true)

func fingerprint() -> String:
	return _fingerprint

## Packs are installed atomically, in dependency order. Returns rejected pack IDs and reasons.
func rebuild(packs: Dictionary) -> Dictionary:
	_definitions.clear()
	_models.clear()
	_motions.clear()
	for kind in KINDS:
		_definitions[kind] = {}
	var shipped: Dictionary = _discover(BUILTIN_ROOT)
	var manifests: Dictionary = shipped.duplicate()
	var rejected: Dictionary = {}
	for id in packs:
		if id == CORE or shipped.has(id):
			rejected[id] = "Pack ID is reserved by shipped content"
		else:
			manifests[id] = packs[id]
	var pending: Array = manifests.keys()
	pending.sort()
	var accepted: Dictionary = {}
	var id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)
	while not pending.is_empty():
		var progressed: bool = false
		for id: String in pending.duplicate():
			var pack: Variant = manifests[id]
			var builtin: bool = shipped.has(id)
			if not id_pattern.search(id) or not pack is Dictionary or pack.get("id") != id or pack.get("schema") != SCHEMA or pack.get("api", API) != API or not pack.get("version") is String or pack["version"].is_empty() or not pack.get("requires", {}) is Dictionary or not pack.get("entries") is Array:
				rejected[id] = "Invalid manifest or unsupported schema/API"
			else:
				var requires: Dictionary = pack.get("requires", {})
				var waiting: bool = id != CORE and CORE in pending
				var dependency_error: String = ""
				for dependency in requires:
					if dependency in pending:
						waiting = true
					elif not accepted.has(dependency) or accepted[dependency] != requires[dependency]:
						dependency_error = "Missing or incompatible dependency: " + str(dependency)
						break
				if not dependency_error.is_empty():
					rejected[id] = dependency_error
				elif waiting:
					continue
				else:
					var root: String = BUILTIN_ROOT if builtin else MOD_ROOT
					var error: String = _install(id, root.path_join(id), pack["entries"], requires, id_pattern)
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
	if not accepted.has(CORE):
		push_error("Content catalog: core manifest was unavailable or rejected")
	for id in rejected:
		push_warning("Content pack %s: %s" % [id, rejected[id]])
	_fingerprint = JSON.stringify([SCHEMA, API, accepted, _definitions]).sha256_text()
	return rejected

func _install(pack_id: String, folder: String, entries: Array, requires: Dictionary, pattern: RegEx) -> String:
	var staged: Dictionary = {}
	for kind in KINDS:
		staged[kind] = {}
	var staged_models: Dictionary = {}
	var staged_motions: Dictionary = {}
	var local_ids: Dictionary = {}
	for entry in entries:
		if not entry is Dictionary:
			return "Expected a content entry object"
		var kind: Variant = entry.get("kind")
		var local_id: Variant = entry.get("id")
		var base_id: Variant = entry.get("base", "")
		var values: Variant = entry.get("values", {})
		if not kind is String or not staged.has(kind) or not local_id is String or not pattern.search(local_id) or not base_id is String or not values is Dictionary:
			return "Invalid content entry"
		var id: String = local_id if pack_id == CORE else pack_id + ":" + local_id
		if staged[kind].has(id) or _definitions[kind].has(id) or (pack_id != CORE and local_ids.has(id)):
			return "Duplicate %s ID: %s" % [kind, id]
		for key: String in ["glb", "model_sha256", "model_template", "motion_sha256"]:
			if values.has(key):
				return "Reserved field %s in %s" % [key, id]
		var data: Dictionary = values.duplicate(true)
		if not base_id.is_empty():
			if not _reference_allowed(base_id, pack_id, requires):
				return "Undeclared template dependency: " + base_id
			data = staged[kind].get(base_id, _definitions[kind].get(base_id, {})).duplicate(true)
			if data.is_empty():
				return "Unknown template: " + base_id
			for key in values:
				if key not in OVERRIDES.get(kind, ["name", "fans"]) or not data.has(key) or not (_valid_value(data[key], values[key]) or (kind == "body" and key == "yaw" and (values[key] is int or values[key] is float))):
					return "Invalid field %s in %s" % [key, id]
				data[key] = type_convert(values[key], typeof(data[key]))
			if kind == "item":
				data["model_template"] = data.get("model_template", base_id)
		if entry.has("model"):
			if kind not in ["body", "item", "prop"]:
				return "Unexpected model in " + id
			var path: String = _asset_path(folder, entry["model"], ["glb", "fbx"])
			var asset: Dictionary = _load_model(path, staged_models)
			if asset.is_empty():
				return "Missing or invalid model in %s: %s" % [id, str(entry["model"])]
			data["glb"] = path
			data["model_sha256"] = asset["digest"]
			if kind == "item" and not base_id.is_empty():
				data.erase("model_layout")
		var error: String = _validate(kind, data, pack_id, folder, requires, staged, staged_models, staged_motions)
		if not error.is_empty():
			return "%s (%s)" % [error, id]
		staged[kind][id] = data
		local_ids[id] = true
	for kind in KINDS:
		_definitions[kind].merge(staged[kind])
	_models.merge(staged_models)
	_motions.merge(staged_motions)
	return ""

func _reference_allowed(id: String, pack_id: String, requires: Dictionary) -> bool:
	if ":" not in id:
		return true # Legacy core identifiers imply the core API.
	var owner: String = id.get_slice(":", 0)
	return owner == pack_id or requires.has(owner)

func _asset_path(folder: String, filename: Variant, extensions: Array) -> String:
	if not filename is String or filename.get_extension() not in extensions:
		return ""
	if folder.begins_with("res://") and filename.begins_with("res://") and ".." not in filename.split("/"):
		return filename
	if not RegEx.create_from_string(FILE_PATTERN).search(filename.get_basename()):
		return ""
	if folder.begins_with("user://") and filename.get_extension() == "fbx":
		return ""
	return folder.path_join(filename)

func _load_model(path: String, staged_models: Dictionary) -> Dictionary:
	if path.is_empty():
		return {}
	var asset: Dictionary
	if path.begins_with("res://"):
		var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
		asset = {"scene": scene, "digest": FileAccess.get_sha256(path)} if scene else {}
	else:
		asset = ContentModel.read(path)
	if not asset.is_empty():
		staged_models[path] = asset["scene"]
	return asset

func _validate(kind: String, data: Dictionary, pack_id: String, folder: String, requires: Dictionary, staged: Dictionary, models: Dictionary, motions: Dictionary) -> String:
	if kind == "rig":
		var path: String = _asset_path(folder, data.get("motion"), ["json"])
		var source: Variant = _read_json(path, CharacterRig.MAX_MOTION_BYTES) if not path.is_empty() else null
		if source == null and path.begins_with("res://") and ResourceLoader.exists(path, "JSON"):
			source = (load(path) as JSON).data
		if not CharacterRig.valid_motion(source, data):
			return "Invalid motion data or animation role mapping"
		data["motion"] = path
		data["motion_sha256"] = JSON.stringify(source).sha256_text()
		motions[path] = source
		return ""
	if not data.get("name") is String or not _valid_value("", data["name"]):
		return "Expected a display name"
	if kind == "prop":
		if not models.has(data.get("glb")) and not _models.has(data.get("glb")):
			return "Expected a prop model"
	elif kind == "item":
		if not data.get("shop") is bool or not data.get("use") is String or not _valid_value(0.0, data.get("mass")) or float(data["mass"]) <= 0.0:
			return "Expected a positive mass, shop flag and use capability"
		if not data.get("loadout", true) is bool:
			return "Expected a loadout flag"
		if data["shop"] and (not _valid_value(0, data.get("price")) or not _valid_value(0, data.get("fans"))):
			return "Expected an integer price and fan threshold"
		var layout: Variant = data.get("model_layout", "")
		if layout not in ["", "camera", "blade", "gun", "fit"] or (layout == "camera" and (not _valid_value(0.0, data.get("model_scale")) or data["model_scale"] <= 0)) or (layout in ["blade", "gun"] and (not _valid_value(0.0, data.get("model_length")) or data["model_length"] <= 0)):
			return "Invalid model layout or dimensions"
		if layout == "fit":
			var dimensions: Variant = data.get("model_size")
			if not dimensions is Array or dimensions.size() != 3:
				return "Expected three model dimensions"
			for dimension in dimensions:
				if not _valid_value(0.0, dimension) or dimension <= 0:
					return "Expected positive model dimensions"
	elif kind == "contract":
		if not data.get("need") is Dictionary or not _valid_value(0, data.get("req_fans")) or not _valid_value(0, data.get("reward")) or not _valid_value(0, data.get("fans")):
			return "Expected conditions, reward and fan thresholds"
	elif kind == "body":
		var rig_id: Variant = data.get("rig")
		if not rig_id is String or not _reference_allowed(rig_id, pack_id, requires):
			return "Invalid or undeclared rig reference"
		var rig: Dictionary = staged["rig"].get(rig_id, _definitions["rig"].get(rig_id, {}))
		if rig.is_empty():
			return "Unknown rig " + rig_id
		var path: String = data.get("glb", "")
		var scene: PackedScene = models.get(path, _models.get(path))
		if not CharacterRig.valid_body(scene, data, rig):
			return "Expected a compatible rigged model and body calibration"
	elif COLOR_FIELDS.has(kind):
		for key: String in COLOR_FIELDS[kind]:
			if not data.has(key):
				return "Missing color " + key
		for key: String in ["color", "band", "dots", "trim", "boots"]:
			if data.has(key) and not data[key] is Color:
				if not data[key] is String or not Color.html_is_valid(data[key]):
					return "Invalid color " + key
				data[key] = Color.html(data[key])
		if kind in ["hat", "glasses"] and not data.get("style") is String:
			return "Expected a style"
		if kind == "shirt" and not data.get("vest") is bool:
			return "Expected a vest flag"
		if kind == "pants" and (not data.get("shorts") is bool or not data.get("footwear") is String):
			return "Expected shorts flag and footwear"
	return ""

func _valid_value(original: Variant, value: Variant) -> bool:
	if original is bool:
		return value is bool
	if original is String:
		return value is String and value.length() <= 1024
	if not (value is int or value is float):
		return false
	var number: float = float(value)
	return is_finite(number) and number >= 0.0 and number <= 100000.0 and (not original is int or floor(number) == number)
