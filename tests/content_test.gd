extends Node

func _ready() -> void:
	call_deferred("_run")

var _failed := false

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)

func _pack(id: String, entries: Array, dependencies := {}) -> Dictionary:
	return {"id": id, "schema": 1, "version": "1", "requires": dependencies, "entries": entries}

func _run() -> void:
	var catalog := Content
	var item := {"kind": "item", "id": "camera", "base": "camera", "values": {"price": 10}}
	var derivative := {"kind": "item", "id": "camera", "base": "basepack:camera"}
	var body := {"kind": "body", "id": "crew", "base": "man1", "values": {"name": "Crew"}}
	var packs := {
		"derived": _pack("derived", [derivative], {"basepack": "1"}),
		"basepack": _pack("basepack", [item, body]),
	}
	_check(catalog.rebuild(packs).is_empty(), "Dependency ordering failed")
	var camera: Dictionary = catalog.definition("item", "derived:camera")
	_check(camera.get("price") == 10 and camera.get("model_template") == "camera", "Item inheritance failed")
	camera["price"] = 99
	_check(catalog.definition("item", "derived:camera")["price"] == 10, "Catalog mutation leaked")
	var signature: String = catalog.fingerprint()
	catalog.rebuild({"basepack": packs["basepack"], "derived": packs["derived"]})
	_check(catalog.fingerprint() == signature, "Load order changed fingerprint")
	_check(CosmeticDB.sanitize({"body": "basepack:crew"})["body"] == "basepack:crew", "Body did not enter wardrobe")
	_check(CosmeticDB.sanitize({"body": "missing:crew"})["body"] == "man1", "Missing body did not fall back")
	_check_asset(catalog)
	var broken := {"kind": "item", "id": "broken", "base": "camera", "values": {"mass": 0}}
	var errors: Dictionary = catalog.rebuild({
		"bad": _pack("bad", [item, broken]),
		"needs_bad": _pack("needs_bad", [derivative], {"bad": "1"}),
		"cycle_a": _pack("cycle_a", [], {"cycle_b": "1"}),
		"cycle_b": _pack("cycle_b", [], {"cycle_a": "1"}),
	})
	_check(errors.size() == 4 and catalog.definition("item", "bad:camera").is_empty(), "Failed pack was partially installed")
	_check(catalog.fingerprint() != signature and catalog.definition("item", "camera")["price"] == 350, "Built-ins changed or mismatch went undetected")
	var team := TeamRules.restore({"money": 100, "owned": {"tape_std": 2}, "pending_gear": {"camera": 1}, "loadout": {"tape_std": 0}})
	_check(team["owned"]["camera"] == 1 and team["pending_gear"].is_empty(), "Legacy pending gear not recovered")
	_check(team["loadout"]["tape_std"] == 0, "Explicit loadout was reset")
	_check(TeamRules.apply(team, "buy", ["tape_std"]).is_empty() and team["money"] == 60, "Purchase failed")
	_check(not TeamRules.apply(team, "buy", ["camera"]).is_empty() and team["money"] == 60, "Unaffordable purchase changed the balance")
	_check(JsonStore.write("user://foundation_test.json", {"key": 1}) == OK, "Initial save failed")
	_check(JsonStore.write("user://foundation_test.json", {"key": 2}) == OK, "Replacing existing save failed")
	_check(JsonStore.read("user://foundation_test.json").get("key") == 2, "Save round trip failed")
	if not _failed:
		print("Foundation tests passed")
	get_tree().quit(1 if _failed else 0)

func _check_asset(catalog: Node) -> void:
	var directory := "user://mods/test_assets"
	DirAccess.make_dir_recursive_absolute(directory)
	var path := directory.path_join("camera.glb")
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "Cannot prepare GLB fixture")
	if file == null:
		return
	file.store_buffer(FileAccess.get_file_as_bytes("res://assets/items/camera.glb"))
	file.close()
	var entry := {"kind": "item", "id": "camera", "base": "camera", "model": "camera.glb"}
	var packs := {"test_assets": _pack("test_assets", [entry])}
	_check(catalog.rebuild(packs).is_empty(), "GLB registration failed")
	var built := ItemModels.build("test_assets:camera")
	var model: Node3D = built[0]
	_check(not model.find_children("*", "MeshInstance3D", true, false).is_empty(), "GLB did not instantiate")
	model.free()
	entry["model"] = "../camera.glb"
	_check(catalog.rebuild(packs).has("test_assets"), "Invalid model path was accepted")
