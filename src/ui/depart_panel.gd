extends Control
## Host at the signpost: review the task and equipment before opening the test range.

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var modal: Array = UIK.modal("Рівень %d" % Game.next_level(), Vector2(640, 415), "Вибране спорядження чекатиме на старті.")
	add_child(modal[0])
	var content: VBoxContainer = modal[1]
	var task: Dictionary = Content.definition("contract", str(Game.state.get("contract", "")))
	content.add_child(UIK.label("Завдання", 18, UIK.INK, true))
	if task.is_empty():
		content.add_child(UIK.label("Виїзд без завдання.", 16, UIK.MUTED))
	else:
		content.add_child(UIK.label(str(task["name"]) + " · " + ContractDB.summary(task["need"]), 16, UIK.INK))
	var items: PackedStringArray = PackedStringArray()
	var loadout: Dictionary = Game.state.get("loadout", {})
	for id: String in loadout:
		if int(loadout[id]) > 0:
			items.append("%s ×%d" % [ItemDB.iname(id), int(loadout[id])])
	content.add_child(UIK.label("Спорядження на старті", 18, UIK.INK, true))
	content.add_child(UIK.label(", ".join(items) if not items.is_empty() else "Спорядження не вибрано.", 16, UIK.INK))
	var go: Button = UIK.button("Вирушити", func(): get_node("/root/Main").start_journey(randi_range(0, 2147483647)), 220)
	go.custom_minimum_size.y = 52
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	content.add_child(go)
