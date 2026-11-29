extends Control
## Host at the signpost: check the task and the gear, optionally set a seed, and depart.

var seed_e: LineEdit
var status: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := UIK.modal("До джунглів", Vector2(640, 520), "Уся команда вирушить разом. Пізніші гравці приєднаються вже на маршруті.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var task := Content.definition("contract", str(Game.state.get("contract", "")))
	v.add_child(UIK.label("Завдання", 18, UIK.INK, true))
	v.add_child(UIK.label(str(task.get("name", "")) + " — " + ContractDB.summary(task.get("need", {})) if not task.is_empty() else "Не обрано. Без завдання за маршрут не заплатять.", 16, UIK.INK if not task.is_empty() else UIK.RED))
	var loadout: Dictionary = Game.state.get("loadout", {})
	var items := PackedStringArray()
	for id in loadout:
		if int(loadout[id]) > 0:
			items.append("%s ×%d" % [ItemDB.iname(id), int(loadout[id])])
	v.add_child(UIK.label("Спорядження в джипі", 18, UIK.INK, true))
	v.add_child(UIK.label(", ".join(items) if not items.is_empty() else "Нічого. Візьміть хоча б камеру й касети на складі.", 16, UIK.INK if not items.is_empty() else UIK.RED))
	v.add_child(UIK.label("Seed маршруту", 18, UIK.INK, true))
	seed_e = LineEdit.new()
	seed_e.placeholder_text = "Порожнє — випадковий"
	seed_e.custom_minimum_size.y = 44
	seed_e.text_submitted.connect(func(_t): _depart())
	v.add_child(seed_e)
	status = UIK.label("", 16, UIK.RED)
	v.add_child(status)
	var go := UIK.button("Вирушити", _depart, 220)
	go.custom_minimum_size.y = 52
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(go)

func _depart() -> void:
	var entry := seed_e.text.strip_edges()
	if not entry.is_empty() and not entry.is_valid_int():
		status.text = "Введіть ціле число або залиште поле порожнім."
		return
	var run_seed := clampi(entry.to_int(), -2147483648, 2147483647) if not entry.is_empty() else randi_range(0, 2147483647)
	get_node("/root/Main").start_journey(run_seed)
