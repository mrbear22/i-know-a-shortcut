extends Control
## Expedition board: pick a contract (a situation to provoke and film), gear, depart.

var left: VBoxContainer
var right: VBoxContainer
var team_e: LineEdit

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := UIK.modal("Дошка експедицій", Vector2(1180, 720), "Будь-хто з команди може змінити контракт чи спорядження. Ролей немає — домовтеся самі, хто що несе.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var th := UIK.hbox(10)
	th.add_child(UIK.label("Назва каналу:", 18, UIK.INK, true))
	team_e = LineEdit.new()
	team_e.text = Game.state.get("team", "")
	team_e.custom_minimum_size = Vector2(320, 0)
	team_e.text_submitted.connect(func(t): Game.request("team", [t]))
	team_e.focus_exited.connect(_team_changed)
	th.add_child(team_e)
	v.add_child(th)
	var h := UIK.hbox(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	left = UIK.vbox(8)
	var ls := UIK.scroll(left)
	ls.custom_minimum_size = Vector2(620, 0)
	h.add_child(ls)
	right = UIK.vbox(6)
	h.add_child(UIK.scroll(right))
	var go := UIK.button("🚙  ВИРУШИТИ В ДЖУНГЛІ", func(): Game.request("depart"), 0)
	go.custom_minimum_size = Vector2(0, 56)
	v.add_child(go)
	Game.state_changed.connect(_fill)
	_fill()

func _team_changed() -> void:
	if team_e.text != Game.state.get("team", ""):
		Game.request("team", [team_e.text])

func on_close() -> void:
	_team_changed()

func _fill() -> void:
	if not is_inside_tree():
		return
	for c in left.get_children():
		c.queue_free()
	for c in right.get_children():
		c.queue_free()
	left.add_child(UIK.label("Контракти", 24, UIK.INK, true))
	left.add_child(UIK.label("Ситуацію треба спровокувати й зняти. Як — вирішуєте ви.", 14, UIK.MUTED))
	for id in Game.state.get("offers", []):
		var d: Dictionary = ContractDB.DEFS[id]
		var sel: bool = Game.state["contract"] == id
		var card := UIK.card(Color("e7f2d8") if sel else UIK.PAPER)
		var cv := UIK.vbox(4)
		card.add_child(cv)
		var top := UIK.hbox(8)
		var nl := UIK.label(("✔ " if sel else "") + d["name"], 20, UIK.INK, true)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nl)
		top.add_child(UIK.label(UIK.money(int(d["reward"])), 18, UIK.GREEN, true))
		cv.add_child(top)
		cv.add_child(UIK.label(d["desc"], 16, UIK.INK))
		if not sel:
			cv.add_child(UIK.button("Беремо", func(): Game.request("contract", [id])))
		left.add_child(card)
	right.add_child(UIK.label("Спорядження в джип", 22, UIK.INK, true))
	right.add_child(UIK.label("Камери їдуть із вставленими касетами (довгі — першими).", 14, UIK.MUTED))
	var owned: Dictionary = Game.state["owned"]
	for t in owned:
		if int(owned[t]) <= 0:
			continue
		var n := int(Game.state["loadout"].get(t, 0))
		var row := UIK.hbox(8)
		var l := UIK.label("%s" % ItemDB.iname(t), 17, UIK.INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var minus := UIK.button("−", func(): Game.request("loadout", [t, n - 1]), 44)
		minus.disabled = n <= 0
		row.add_child(minus)
		row.add_child(UIK.label("%d / %d" % [n, int(owned[t])], 17, UIK.INK, true))
		var plus := UIK.button("+", func(): Game.request("loadout", [t, n + 1]), 44)
		plus.disabled = n >= int(owned[t])
		row.add_child(plus)
		right.add_child(row)
	right.add_child(UIK.label("\nПідказки:\n• Стабільна камера (штатив) і близька відстань дають кращу якість.\n• Мікрофон записує голоси тварин зблизька й покращує кадри.\n• Бінокль показує, що саме зараз робить тварина.\n• Касети й камери треба повернути до джипа, інакше кадри втрачено.", 14, UIK.MUTED))
