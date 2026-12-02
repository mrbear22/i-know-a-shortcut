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
	var packs := {
		"derived": _pack("derived", [derivative], {"basepack": "1"}),
		"basepack": _pack("basepack", [item]),
	}
	_check(catalog.rebuild(packs).is_empty(), "Dependency ordering failed")
	var camera: Dictionary = catalog.definition("item", "derived:camera")
	_check(camera.get("price") == 10, "Item inheritance failed")
	var signature: String = catalog.fingerprint()
	catalog.rebuild({"basepack": packs["basepack"], "derived": packs["derived"]})
	_check(catalog.fingerprint() == signature, "Load order changed fingerprint")
	var broken := {"kind": "item", "id": "broken", "base": "camera", "values": {"mass": 0}}
	var errors: Dictionary = catalog.rebuild({
		"bad": _pack("bad", [item, broken]),
		"needs_bad": _pack("needs_bad", [derivative], {"bad": "1"}),
		"cycle_a": _pack("cycle_a", [], {"cycle_b": "1"}),
		"cycle_b": _pack("cycle_b", [], {"cycle_a": "1"}),
	})
	_check(errors.has("bad") and errors.has("needs_bad"), "Invalid pack or its dependent was accepted")
	_check(errors.has("cycle_a") and errors.has("cycle_b"), "Cyclic dependencies were accepted")
	_check(catalog.definition("item", "bad:camera").is_empty(), "Failed pack was partially installed")
	_check(catalog.definition("item", "derived:camera").is_empty(), "Removed pack is still registered")
	_check(catalog.fingerprint() != signature, "Removal did not change the content fingerprint")
	_check(not catalog.definition("item", "camera").is_empty(), "Pack removal removed built-in content")
	if not _failed:
		print("Content catalog contract passed")
	get_tree().quit(1 if _failed else 0)
