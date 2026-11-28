extends Node
## Local player profile: name + cosmetic look. Stored on this machine only.

signal changed

const PATH := "user://profile.json"
var player_name := ""
var look := CosmeticDB.DEFAULT_LOOK.duplicate()

func _ready() -> void:
	if FileAccess.file_exists(PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			player_name = str(d.get("name", ""))
			look = CosmeticDB.sanitize(d.get("look", {}))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--name="):
			player_name = a.substr(7)
	if not FileAccess.file_exists(PATH):
		var bodies: Array = CosmeticDB.DEFS["body"].keys()
		look["body"] = bodies[randi() % bodies.size()]
	if player_name.strip_edges() == "":
		player_name = "Оператор %d" % (randi() % 90 + 10)

func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"name": player_name, "look": look}))

func info() -> Dictionary:
	return {"name": player_name, "look": look.duplicate()}

func set_look(slot: String, id: String) -> void:
	look[slot] = id
	look = CosmeticDB.sanitize(look)
	save()
	changed.emit()
	Net.push_my_info()
