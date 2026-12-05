extends Control
## Gear store. Purchases are host-validated (Game.request "buy").

var list: VBoxContainer
var money_l: Label
var notice_label: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Магазин обладнання", Vector2(1000, 680), "Покупки надходять на склад команди. Спорядження для полігону можна вибрати на складі.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	money_l = UIK.label("", 22, UIK.GREEN, true)
	v.add_child(money_l)
	notice_label = UIK.label("", 16, UIK.RED)
	v.add_child(notice_label)
	Game.notice.connect(func(message): notice_label.text = message)
	list = UIK.vbox(8)
	v.add_child(UIK.scroll(list))
	Game.state_changed.connect(_fill)
	_fill()

func _fill() -> void:
	if not is_inside_tree():
		return
	money_l.text = "Бюджет: %s   ·   Підписники: %d" % [UIK.money(int(Game.state["money"])), int(Game.state["fans"])]
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	for t in Content.ids("item"):
		var d: Dictionary = Content.definition("item", t)
		if not d.get("shop", false):
			continue
		var locked := int(Game.state["fans"]) < int(d.get("fans", 0))
		var card: PanelContainer = UIK.card()
		var h: HBoxContainer = UIK.hbox(14)
		card.add_child(h)
		var info: VBoxContainer = UIK.vbox(2)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UIK.label(d["name"], 20, UIK.INK, true))
		info.add_child(UIK.label(d["desc"], 15, UIK.MUTED))
		h.add_child(info)
		h.add_child(UIK.label("На складі: %d" % int(Game.state["owned"].get(t, 0)), 16, UIK.INK))
		var b: Button = UIK.button(("%s" % UIK.money(int(d["price"]))) if not locked else "Від %d підп." % int(d["fans"]), func(): Game.request("buy", [t]), 150)
		b.disabled = locked or int(Game.state["money"]) < int(d["price"])
		h.add_child(b)
		list.add_child(card)
