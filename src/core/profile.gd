extends Node
## Local player profile: name + cosmetic look. Stored on this machine only. The name is
## the Steam persona name once Net starts Steam; `--name=` overrides it for local testing.

signal changed

const PATH: String = "user://profile.json"
var player_name: String = ""
var _name_from_args: bool = false
var look := CosmeticDB.DEFAULT_LOOK.duplicate()

func _ready() -> void:
	if FileAccess.file_exists(PATH):
		var d: Dictionary = JsonStore.read(PATH)
		if d is Dictionary:
			player_name = str(d.get("name", ""))
			var saved_look = d.get("look", {})
			look = CosmeticDB.sanitize(saved_look if saved_look is Dictionary else {})
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--name="):
			player_name = a.substr(7)
			_name_from_args = true
	if not FileAccess.file_exists(PATH):
		var bodies: Array = CosmeticDB.ids("body")
		if not bodies.is_empty():
			look["body"] = bodies.pick_random()
	if player_name.strip_edges() == "":
		player_name = "Оператор %d" % (randi() % 90 + 10)

func use_platform_name(platform_name: String) -> void:
	if not _name_from_args and not platform_name.strip_edges().is_empty():
		player_name = platform_name.strip_edges()

func save() -> void:
	var error: Error = JsonStore.write(PATH, info())
	if error != OK:
		push_warning("Profile save failed: " + error_string(error))

func info() -> Dictionary:
	return {"name": player_name, "look": look.duplicate()}

func set_look(slot: String, id: String) -> void:
	set_outfit({slot: id})

func set_outfit(changes: Dictionary) -> void:
	look = CosmeticDB.sanitize(look.merged(changes, true))
	save()
	changed.emit()
	Net.push_my_info()
