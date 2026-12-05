extends Node
## Manifest catalog. Core keeps the unqualified IDs already used by saves.
const ContentDigest := preload("res://src/content/content_digest.gd")

const SCHEMA: int = 1
const API: int = 1
const CORE: String = "core"
const BUILTIN_ROOT: String = "res://content/packs"
const MOD_ROOT: String = "user://mods"
const KINDS: Array[String] = ["sound", "item", "contract", "prop", "loose_prop", "vehicle_rig", "rig", "body", "level", "channel", "moment", "hat", "bandana", "shirt", "pants", "glasses", "skin"]
const MELEE_FIELDS: Array[String] = ["damage", "hands", "grip", "support_grip", "shaft_x", "axial", "swing_pitch", "swing_yaw", "cutting_edge", "hit_sound"]
const FIREARM_FIELDS: Array[String] = ["damage", "pellets", "spread", "cooldown", "range", "zoom", "pistol", "scope", "flare", "sound", "reload_sound", "kick", "rounds", "reload"]
const MODEL_FIELDS: Array[String] = ["model_layout", "model_scale", "model_length", "model_size", "model_rotation", "hold_position", "hold_rotation"]
const OVERRIDES: Dictionary = {
	"item": ["name", "desc", "price", "fans", "mass", "charges", "zoom_max", "stab", "damage", "hands", "grip", "support_grip", "shaft_x", "axial", "swing_pitch", "swing_yaw", "cutting_edge", "hit_sound", "pellets", "spread", "cooldown", "range", "zoom", "pistol", "scope", "flare", "sound", "reload_sound", "kick", "rounds", "reload", "model_layout", "model_scale", "model_length", "model_size", "model_rotation", "hold_position", "hold_rotation", "vehicle_rig"],
	"contract": ["name", "desc", "client", "reward", "fans", "req_fans"],
	"moment": ["name", "money", "fans", "limit"],
	"sound": ["files", "loop"],
	"body": ["name", "fans", "capsule_height", "mass", "scale", "yaw", "clavicle", "rig"],
	"loose_prop": ["name", "size", "mass", "color", "model_id", "visual", "grip_surface", "grip_end", "grip_return", "impact", "hard_impact", "place"],
	"vehicle_rig": ["name", "size", "chassis", "bed", "seats", "seat_order", "parts", "body_model", "wheel_model", "hood_mesh", "windshield", "bed_boxes"],
}
const COLOR_FIELDS: Dictionary = {
	"hat": ["color", "band"], "bandana": ["color", "dots"], "shirt": ["color", "trim"],
	"pants": ["color", "boots"], "glasses": [], "skin": ["color"],
}
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,47}$"
const FILE_PATTERN: String = "^[A-Za-z0-9_-]{1,64}$"
const MAX_MANIFEST_BYTES: int = 1024 * 1024
const MAX_SOUND_BYTES: int = 8 * 1024 * 1024
const MAX_SOUND_FILES: int = 16
const CourseScene: GDScript = preload("res://src/content/course_scene.gd")

var _definitions: Dictionary = {}
var _models: Dictionary = {}
var _motions: Dictionary = {}
var _sounds: Dictionary = {}
var _fingerprint: String = ""
var _packs: Dictionary = {}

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

## Returns one field without exposing mutable containers from the catalog.
func item_value(id: String, key: String, fallback: Variant = null) -> Variant:
	var item: Dictionary = _definitions["item"].get(id, {})
	if not item.has(key):
		return fallback
	var value: Variant = item[key]
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	return value

func ids(kind: String) -> Array:
	return _definitions.get(kind, {}).keys()

func model(path: String) -> PackedScene:
	return _models.get(path)

func prop(id: String) -> PackedScene:
	return model(_definitions["prop"].get(id, {}).get("glb", ""))

func motion(path: String) -> Dictionary:
	return _motions.get(path, {}).duplicate(true)

## Recorded variants of a sound definition; empty when the ID is not registered.
func sound(id: String) -> Array:
	return _sounds.get(id, [])

## The level played at a campaign stage. The stage is an exact match, otherwise the last stage
## before it (or the first one). Levels that share a stage form a pool, and the run seed picks
## one of them, so every peer that knows the seed loads the same map.
func level_for(number: int, run_seed: int = 0) -> Dictionary:
	var stage: int = -1
	for id: String in _definitions["level"]:
		var candidate: int = int(_definitions["level"][id]["number"])
		if candidate <= number and candidate > stage:
			stage = candidate
	if stage < 0:
		for id: String in _definitions["level"]:
			var candidate: int = int(_definitions["level"][id]["number"])
			if stage < 0 or candidate < stage:
				stage = candidate
	var pool: Array[String] = []
	for id: String in _definitions["level"]:
		if int(_definitions["level"][id]["number"]) == stage:
			pool.append(id)
	if pool.is_empty():
		return {}
	pool.sort()
	var level: Dictionary = _definitions["level"][pool[posmod(hash([run_seed, "level"]), pool.size())]]
	return level.duplicate(true)

func fingerprint() -> String:
	return _fingerprint

## A short digest of every accepted pack and definition, keyed "pack/id" and "kind/id", so
## two players with different fingerprints can see which entries differ.
func entry_digests() -> Dictionary:
	var digests: Dictionary = {}
	for id: String in _packs:
		digests["pack/" + id] = _packs[id]
	for kind: String in _definitions:
		for id: String in _definitions[kind]:
			digests["%s/%s" % [kind, id]] = JSON.stringify(_definitions[kind][id]).sha256_text().left(12)
	return digests

## Packs are installed atomically, in dependency order. Returns rejected pack IDs and reasons.
func rebuild(packs: Dictionary) -> Dictionary:
	_definitions.clear()
	_models.clear()
	_motions.clear()
	_sounds.clear()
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
	_packs = accepted
	return rejected

func _install(pack_id: String, folder: String, entries: Array, requires: Dictionary, pattern: RegEx) -> String:
	var staged: Dictionary = {}
	for kind in KINDS:
		staged[kind] = {}
	var staged_models: Dictionary = {}
	var staged_motions: Dictionary = {}
	var staged_sounds: Dictionary = {}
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
		for key: String in ["glb", "model_sha256", "model_template", "motion_sha256", "sha256", "partner_sha256", "_streams"]:
			if values.has(key):
				return "Reserved field %s in %s" % [key, id]
		var data: Dictionary = values.duplicate(true)
		if not base_id.is_empty():
			var overrides: Dictionary = data
			if not _reference_allowed(base_id, pack_id, requires):
				return "Undeclared template dependency: " + base_id
			data = staged[kind].get(base_id, _definitions[kind].get(base_id, {})).duplicate(true)
			if data.is_empty():
				return "Unknown template: " + base_id
			for key: String in overrides:
				if key not in OVERRIDES.get(kind, ["name", "fans"]) or not _valid_override(kind, key, data.get(key), overrides[key]):
					return "Invalid field %s in %s" % [key, id]
				data[key] = type_convert(overrides[key], typeof(data[key])) if data.has(key) and not data[key] is Array else overrides[key]
			if kind == "item":
				data["model_template"] = data.get("model_template", base_id)
		if entry.has("model"):
			if kind not in ["body", "item", "prop", "hat"]:
				return "Unexpected model in " + id
			var path: String = _asset_path(folder, entry["model"], ["glb", "fbx"])
			var asset: Dictionary = _load_model(path, staged_models)
			if asset.is_empty():
				return "Missing or invalid model in %s: %s" % [id, str(entry["model"])]
			data["glb"] = path
			data["model_sha256"] = asset["digest"]
		var error: String = _validate(kind, data, pack_id, folder, requires, staged, staged_models, staged_motions)
		if not error.is_empty():
			return "%s (%s)" % [error, id]
		if data.has("_streams"):
			staged_sounds[id] = data["_streams"]
			data.erase("_streams")
		staged[kind][id] = data
		local_ids[id] = true
	var reference_exists: Callable = func(kind: String, target: String) -> bool:
		return _reference_allowed(target, pack_id, requires) and (staged[kind].has(target) or _definitions[kind].has(target))
	for id: String in staged["vehicle_rig"]:
		var rig: Dictionary = staged["vehicle_rig"][id]
		for field: String in ["body_model", "wheel_model"]:
			if rig.has(field) and not reference_exists.call("prop", rig[field]):
				return "Unknown or undeclared %s in %s" % [field, id]
		if rig.has("body_model") or rig.has("hood_mesh"):
			var current_jeep: Dictionary = staged["vehicle_rig"].get("jeep", _definitions["vehicle_rig"].get("jeep", {}))
			var body_id: String = rig.get("body_model", current_jeep.get("body_model", ""))
			var hood_mesh: String = rig.get("hood_mesh", current_jeep.get("hood_mesh", ""))
			var body: Dictionary = staged["prop"].get(body_id, _definitions["prop"].get(body_id, {}))
			var scene: PackedScene = staged_models.get(body.get("glb"), _models.get(body.get("glb")))
			if not _has_vehicle_hood(scene, hood_mesh):
				return "Vehicle body is missing hood mesh %s in %s" % [hood_mesh, id]
	for id: String in staged["level"]:
		var level: Dictionary = staged["level"][id]
		var error: String = CourseScene.validate(load(level["scene"]) as PackedScene, reference_exists)
		if not error.is_empty():
			return "%s (%s)" % [error, id]
	for kind in KINDS:
		_definitions[kind].merge(staged[kind])
	_models.merge(staged_models)
	_motions.merge(staged_motions)
	_sounds.merge(staged_sounds)
	return ""

## A derived entry may override a public field with a value of the same shape. Weapon and
## model fields may be added even when the template does not set them; _validate checks them.
func _valid_override(kind: String, key: String, original: Variant, value: Variant) -> bool:
	if original == null:
		if kind in ["loose_prop", "vehicle_rig"]:
			return key in OVERRIDES[kind]
		return kind == "item" and (key in MODEL_FIELDS or key in MELEE_FIELDS or key in FIREARM_FIELDS) and (value is bool or value is String or value is Array or value is int or value is float)
	if kind == "body" and key == "yaw":
		return value is int or value is float
	if original is Array:
		return value is Array and (kind == "sound" or value.size() == original.size())
	return _valid_value(original, value)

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
		asset = {"scene": scene, "digest": ContentDigest.asset(path)} if scene else {}
	else:
		asset = ContentModel.read(path)
	if not asset.is_empty():
		staged_models[path] = asset["scene"]
	return asset

func _validate(kind: String, data: Dictionary, pack_id: String, folder: String, requires: Dictionary, staged: Dictionary, models: Dictionary, motions: Dictionary) -> String:
	if kind == "sound":
		return _validate_sound(data, folder)
	if kind == "level":
		if not folder.begins_with("res://"):
			return "Levels are scenes and may only ship in built-in packs"
		if not data.get("name") is String or not _valid_value(0, data.get("number")) or int(data["number"]) < 1:
			return "Expected a level name and a positive stage number"
		var scene: String = _asset_path(folder, data.get("scene"), ["tscn", "scn"])
		if scene.is_empty() or not ResourceLoader.exists(scene, "PackedScene"):
			return "Missing level scene"
		data["scene"] = scene
		data["sha256"] = ContentDigest.level(scene)
		var music: Variant = data.get("music", [])
		if not music is Array or (music as Array).size() > 16:
			return "Level music must be a list of up to sixteen MP3 files"
		var tracks: Array[String] = []
		for track: Variant in music:
			var path: String = _asset_path(folder, track, ["mp3"])
			if path.is_empty() or not ResourceLoader.exists(path, "AudioStream"):
				return "Missing level music %s" % str(track)
			tracks.append(path)
		data["music"] = tracks
		return ""
	if kind == "channel":
		if not data.get("name") is String or not _valid_value("", data["name"]):
			return "Expected a channel name"
		var video: String = _asset_path(folder, data.get("video"), ["ogv"])
		if video.is_empty() or not (ResourceLoader.exists(video, "VideoStream") if video.begins_with("res://") else FileAccess.file_exists(video)):
			return "Missing channel video (an Ogg Theora .ogv file beside the manifest)"
		data["video"] = video
		data["sha256"] = ContentDigest.file(video)
		return ""
	if kind == "rig":
		if data.has("partner_motion"):
			var library: String = _asset_path(folder, data["partner_motion"], ["tres", "res"])
			if not library.begins_with("res://") or not ResourceLoader.exists(library, "AnimationLibrary"):
				return "Partner motion must be a bundled animation library"
			var library_resource: AnimationLibrary = load(library) as AnimationLibrary
			if library_resource == null:
				return "Could not load partner motion"
			for animation: StringName in [&"pull", &"throw_drive", &"throw_load"]:
				if not library_resource.has_animation(animation):
					return "Missing partner motion animation " + String(animation)
			data["partner_motion"] = library
			data["partner_sha256"] = ContentDigest.file(library)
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
		if data.has("fit_height") and not _positive(data["fit_height"]):
			return "Expected a positive fitted prop height"
		if data.has("trunk_radius") and (not _positive(data["trunk_radius"]) or not data.has("fit_height")):
			return "Expected a positive trunk radius and fitted height"
		if data.has("fit_vertical_degrees"):
			var turn: Variant = data["fit_vertical_degrees"]
			if not (turn is int or turn is float) or not is_finite(float(turn)) or absf(float(turn)) > 360.0:
				return "Invalid vertical model rotation"
	elif kind == "vehicle_rig":
		return _validate_vehicle_rig(data)
	elif kind == "loose_prop":
		var size: Variant = data.get("size")
		if not size is Array or size.size() != 3 or not _positive(data.get("mass")):
			return "Expected three prop dimensions and positive mass"
		for axis: Variant in size:
			if not _positive(axis):
				return "Expected positive prop dimensions"
		if not data.get("color") is String or not Color.html_is_valid(data["color"]):
			return "Expected a prop color"
		if data.get("visual", "box") not in ["box", "timber", "ellipsoid", "barrel", "crate"] or data.get("grip_surface", "box") not in ["box", "ellipsoid", "cylinder"]:
			return "Invalid prop visual or grip surface"
		if data.has("grip_end") and not _valid_value(0.0, data["grip_end"]) or data.has("grip_return") and not _positive(data["grip_return"]):
			return "Expected a non-negative grip_end and a positive grip_return in metres"
		for field: String in ["model_id", "impact", "hard_impact", "place"]:
			if not data.get(field, "") is String:
				return "Expected a prop ID in " + field
	elif kind == "item":
		if not data.get("shop") is bool or not data.get("use") is String or not _valid_value(0.0, data.get("mass")) or float(data["mass"]) <= 0.0:
			return "Expected a positive mass, shop flag and use capability"
		if not data.get("loadout", true) is bool:
			return "Expected a loadout flag"
		if data["use"] == "vehicle":
			var rig: Variant = data.get("vehicle_rig", "jeep")
			if not rig is String or not _reference_allowed(rig, pack_id, requires) or (not staged["vehicle_rig"].has(rig) and not _definitions["vehicle_rig"].has(rig)):
				return "Unknown or undeclared vehicle rig"
		if data["shop"] and (not _valid_value(0, data.get("price")) or not _valid_value(0, data.get("fans"))):
			return "Expected an integer price and fan threshold"
		var layout: Variant = data.get("model_layout", "")
		if layout not in ["", "camera", "blade", "gun", "fit"] or (layout == "camera" and (not _valid_value(0.0, data.get("model_scale")) or data["model_scale"] <= 0)) or (layout in ["blade", "gun"] and (not _valid_value(0.0, data.get("model_length")) or data["model_length"] <= 0)):
			return "Invalid model layout or dimensions"
		if data.has("model_rotation"):
			var rotation: Variant = data["model_rotation"]
			if not rotation is Array or rotation.size() != 3:
				return "Expected three model rotation angles in degrees"
			for angle: Variant in rotation:
				if (not angle is int and not angle is float) or not is_finite(float(angle)) or absf(float(angle)) > 360.0:
					return "Invalid model rotation angle"
		for key: String in ["hold_position", "hold_rotation"]:
			if data.has(key):
				var values: Variant = data[key]
				if not values is Array or values.size() != 3:
					return "Expected three values in " + key
				for value: Variant in values:
					if (not value is int and not value is float) or not is_finite(float(value)) or absf(float(value)) > (2.0 if key == "hold_position" else 360.0):
						return "Invalid " + key
		if data.has("hold_rotation") and not data.has("hold_position"):
			return "Expected hold_position with hold_rotation"
		if layout == "fit":
			var dimensions: Variant = data.get("model_size")
			if not dimensions is Array or dimensions.size() != 3:
				return "Expected three model dimensions"
			for dimension in dimensions:
				if not _valid_value(0.0, dimension) or dimension <= 0:
					return "Expected positive model dimensions"
		var weapon_error: String = _validate_weapon(data)
		if not weapon_error.is_empty():
			return weapon_error
	elif kind == "contract":
		if not data.get("need") is Dictionary or not _valid_value(0, data.get("req_fans")) or not _valid_value(0, data.get("reward")) or not _valid_value(0, data.get("fans")):
			return "Expected conditions, reward and fan thresholds"
	elif kind == "moment":
		if not _valid_value(0, data.get("money")) or not _valid_value(0, data.get("fans")) or not _valid_value(0, data.get("limit")) or int(data["limit"]) < 1:
			return "Expected money, fans and a positive limit per route"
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
		if kind == "hat" and data.has("seat"):
			var seat: Variant = data["seat"]
			if not _valid_value(0.0, seat) or float(seat) < 0.12 or float(seat) > 0.48:
				return "Expected a hat seat between 0.12 and 0.48"
		if kind == "shirt" and not data.get("vest") is bool:
			return "Expected a vest flag"
		if kind == "pants" and (not data.get("shorts") is bool or not data.get("footwear") is String):
			return "Expected shorts flag and footwear"
	return ""

## Melee and firearm items carry the numbers their capability uses at runtime.
func _validate_weapon(data: Dictionary) -> String:
	var use: String = data["use"]
	if use == "melee":
		if not _positive(data.get("damage")) or data.get("hands") not in [1, 2, 1.0, 2.0] or not _valid_value(0.0, data.get("grip")):
			return "Expected melee damage, hands (1 or 2) and grip"
		if data.has("support_grip") and (data["hands"] not in [2, 2.0] or not _valid_value(0.0, data["support_grip"]) or float(data["support_grip"]) <= float(data["grip"])):
			return "Expected support_grip farther along a two-handed handle"
		if (data.has("shaft_x") and not _valid_value(0.0, data["shaft_x"])) or not data.get("axial", false) is bool or not data.get("hit_sound", "") is String:
			return "Invalid melee shaft_x, axial or hit_sound"
		for key: String in ["swing_pitch", "swing_yaw"]:
			if not _valid_value(0.0, data.get(key, 0.0)) or float(data.get(key, 0.0)) > 70.0:
				return "Expected a melee %s between 0 and 70 degrees" % key
		if data.has("cutting_edge") and data["cutting_edge"] not in ["left", "right"]:
			return "Expected melee cutting_edge to be left or right"
		data["hands"] = int(data["hands"])
	elif use == "firearm":
		for key: String in ["damage", "cooldown", "range", "reload"]:
			if not _positive(data.get(key)):
				return "Expected a positive firearm " + key
		for key: String in ["spread", "kick"]:
			if not _valid_value(0.0, data.get(key)):
				return "Expected a firearm " + key
		for key: String in ["pellets", "rounds"]:
			if not _valid_value(0, data.get(key)) or int(data[key]) < 1:
				return "Expected a whole firearm " + key
			data[key] = int(data[key])
		if not _valid_value(0.0, data.get("zoom")) or float(data["zoom"]) < 1.0:
			return "Expected a firearm zoom of at least 1"
		for key: String in ["sound", "reload_sound"]:
			if not data.get(key) is String:
				return "Expected a firearm " + key
		for key: String in ["pistol", "scope", "flare"]:
			if not data.get(key, false) is bool:
				return "Expected a boolean " + key
	return ""

func _positive(value: Variant) -> bool:
	return _valid_value(0.0, value) and float(value) > 0.0

## A sound lists recorded variants. Bundled packs reference imported project files; mods ship
## the files beside the manifest and they are read directly. The loaded streams travel in
## "_streams" until _install moves them out of the definition.
func _validate_sound(data: Dictionary, folder: String) -> String:
	var files: Variant = data.get("files")
	if not files is Array or files.is_empty() or files.size() > MAX_SOUND_FILES or not data.get("loop", false) is bool:
		return "Expected 1-%d sound files and an optional loop flag" % MAX_SOUND_FILES
	var streams: Array = []
	var digests: Array = []
	var paths: Array = []
	for file: Variant in files:
		var path: String = _asset_path(folder, file, ["wav", "mp3", "ogg"])
		var stream: AudioStream = _load_sound(path)
		if not stream:
			return "Missing or invalid sound file: " + str(file)
		if data.get("loop", false):
			_set_loop(stream)
		streams.append(stream)
		paths.append(path)
		digests.append(ContentDigest.file(path))
	data["files"] = paths
	data["sha256"] = digests
	data["_streams"] = streams
	return ""

## Text resources are hashed without carriage returns, so a checkout with CRLF line endings
## (Git's core.autocrlf on Windows) has the same fingerprint as one with LF.
func _validate_vehicle_rig(data: Dictionary) -> String:
	if not _valid_vector(data.get("size"), true) or not _valid_vector(data.get("chassis")) or not _valid_vector(data.get("bed")):
		return "Expected vehicle dimensions, chassis centre and bed centre"
	for field: String in ["body_model", "wheel_model", "hood_mesh"]:
		if data.has(field) and (not data[field] is String or data[field].is_empty()):
			return "Expected a nonempty vehicle identifier in " + field
	if data.has("windshield"):
		var glass: Variant = data["windshield"]
		if not glass is Dictionary or not _valid_vector(glass.get("position")) or not _valid_vector(glass.get("size"), true) or not _positive(glass.get("collision_depth")):
			return "Expected windshield size, position and collision depth"
		var pitch: Variant = glass.get("pitch")
		if not (pitch is int or pitch is float) or not is_finite(float(pitch)) or absf(float(pitch)) > 360.0:
			return "Invalid windshield pitch"
	if data.has("bed_boxes"):
		var boxes: Variant = data["bed_boxes"]
		if not boxes is Array or boxes.is_empty() or boxes.size() > 24:
			return "Expected one to twenty-four cargo collision boxes"
		for box: Variant in boxes:
			if not box is Dictionary or not _valid_vector(box.get("size"), true):
				return "Invalid cargo collision box"
			if box.has("position") == box.has("offset") or not _valid_vector(box.get("position", box.get("offset"))):
				return "Invalid cargo collision box"
	var seats: Variant = data.get("seats")
	var order: Variant = data.get("seat_order")
	if not seats is Array or seats.size() != 6 or not order is Array or order.size() != seats.size():
		return "Expected six seat transforms and a boarding order"
	var found: Dictionary = {}
	for seat: Variant in seats:
		if not seat is Dictionary or not _valid_vector(seat.get("position")):
			return "Invalid seat transform"
		var yaw: Variant = seat.get("yaw")
		if (not yaw is int and not yaw is float) or not is_finite(float(yaw)) or absf(float(yaw)) > 360.0:
			return "Invalid seat yaw"
	for index: Variant in order:
		if not _valid_value(0, index) or int(index) < 0 or int(index) >= seats.size() or found.has(int(index)):
			return "Invalid seat order"
		found[int(index)] = true
	var parts: Variant = data.get("parts")
	if not parts is Dictionary:
		return "Expected vehicle part definitions"
	for id: String in ["hood", "wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr", "door_0", "door_1", "door_2", "door_3"]:
		var part: Variant = parts.get(id)
		if not part is Dictionary or not part.get("name") is String or not _valid_vector(part.get("size"), true) or not _valid_vector(part.get("mount")) or not _positive(part.get("mass")) or not _positive(part.get("damage_limit")):
			return "Invalid vehicle part " + id
		if id != "hood" and not _valid_vector(part.get("pivot")):
			return "Invalid vehicle part pivot " + id
	return ""

static func _has_vehicle_hood(scene: PackedScene, mesh_name: String) -> bool:
	if not scene or mesh_name.is_empty():
		return false
	var body: Node = scene.instantiate()
	var hood: Node = body.find_child(mesh_name, true, false)
	var valid: bool = hood is MeshInstance3D and hood.name == mesh_name
	body.free()
	return valid

static func _valid_vector(values: Variant, positive: bool = false) -> bool:
	if not values is Array or values.size() != 3:
		return false
	for value: Variant in values:
		if (not value is int and not value is float) or not is_finite(float(value)) or (positive and float(value) <= 0.0):
			return false
	return true

static func _load_sound(path: String) -> AudioStream:
	if path.is_empty():
		return null
	if path.begins_with("res://"):
		return load(path) as AudioStream if ResourceLoader.exists(path, "AudioStream") else null
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > MAX_SOUND_BYTES:
		return null
	file.close()
	match path.get_extension():
		"wav":
			return AudioStreamWAV.load_from_file(path)
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
	return null

static func _set_loop(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true

func _valid_value(original: Variant, value: Variant) -> bool:
	if original is bool:
		return value is bool
	if original is String:
		return value is String and value.length() <= 1024
	if not (value is int or value is float):
		return false
	var number: float = float(value)
	return is_finite(number) and number >= 0.0 and number <= 100000.0 and (not original is int or floor(number) == number)
