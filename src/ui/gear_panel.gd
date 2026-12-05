extends Control
## Camp gear store: select which owned items appear at the start of the course.

var list: VBoxContainer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Склад спорядження", Vector2(860, 680), "Виберіть, скільки спорядження буде на старті полігону.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	list = UIK.vbox(8)
	v.add_child(UIK.scroll(list))
	var shop: Button = UIK.button("Замовити ще (магазин)", func(): get_node("/root/Main").open_panel(preload("res://src/ui/shop.gd").new()), 260)
	shop.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(shop)
	Game.state_changed.connect(_fill)
	_fill()

func _fill() -> void:
	if not is_inside_tree():
		return
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	var owned: Dictionary = Game.state.get("owned", {})
	var loadout: Dictionary = Game.state.get("loadout", {})
	var any: bool = false
	for id in owned:
		if int(owned[id]) <= 0 or not ItemDB.is_gear(id):
			continue
		any = true
		var n: int = int(loadout.get(id, 0))
		var row: HBoxContainer = UIK.hbox(10)
		var name_l: Label = UIK.label(ItemDB.iname(id), 18, UIK.INK)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)
		var minus: Button = UIK.button("−", func(): Game.request("loadout", [id, n - 1]), 48)
		minus.disabled = n <= 0
		row.add_child(minus)
		var count: Label = UIK.label("%d / %d" % [n, int(owned[id])], 18, UIK.INK, true)
		count.custom_minimum_size.x = 70
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(count)
		var plus: Button = UIK.button("+", func(): Game.request("loadout", [id, n + 1]), 48)
		plus.disabled = n >= int(owned[id])
		row.add_child(plus)
		list.add_child(row)
	if not any:
		list.add_child(UIK.label("Склад порожній. Замовте спорядження в магазині.", 16, UIK.MUTED))
