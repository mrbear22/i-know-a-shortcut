extends Control
## Pick the task for the next expedition and review the last outing.
## Choices go through the host (Game.request), so the whole crew sees the same offers.

var tasks: VBoxContainer
var side: VBoxContainer
var team_e: LineEdit

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Завдання на виїзд", Vector2(1180, 720), "Оберіть завдання на наступний вихід. Платять, коли команда повернеться і умову виконано. Обрати може будь-хто — домовтеся.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var head: HBoxContainer = UIK.hbox(10)
	head.add_child(UIK.label("Назва каналу:", 18, UIK.INK, true))
	team_e = LineEdit.new()
	team_e.text = Game.state.get("team", "")
	team_e.custom_minimum_size = Vector2(320, 0)
	team_e.text_submitted.connect(func(t): Game.request("team", [t]))
	team_e.focus_exited.connect(_team_changed)
	head.add_child(team_e)
	v.add_child(head)
	var h: HBoxContainer = UIK.hbox(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	tasks = UIK.vbox(10)
	var scroll: ScrollContainer = UIK.scroll(tasks)
	scroll.custom_minimum_size = Vector2(700, 0)
	h.add_child(scroll)
	side = UIK.vbox(8)
	h.add_child(UIK.scroll(side))
	Game.state_changed.connect(_fill)
	_fill()

func _exit_tree() -> void:
	_team_changed()

func _team_changed() -> void:
	if is_instance_valid(team_e) and team_e.text != Game.state.get("team", ""):
		Game.request("team", [team_e.text])

func _fill() -> void:
	if not is_inside_tree():
		return
	for box in [tasks, side]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	tasks.add_child(UIK.label("Завдання", 24, UIK.INK, true))
	for id in Game.state.get("offers", []):
		var d: Dictionary = Content.definition("contract", id)
		if d.is_empty():
			continue
		var chosen: bool = Game.state.get("contract", "") == id
		var card: PanelContainer = UIK.card(UIK.RAISED if chosen else UIK.PAPER)
		if chosen:
			card.add_theme_stylebox_override("panel", UIK.shard(UIK.RAISED, UIK.GOLD, 2.5, 14.0, Vector2(16, 12)).with_shadow(Color(UIK.GOLD.darkened(0.45), 0.9)))
		var cv: VBoxContainer = UIK.vbox(4)
		card.add_child(cv)
		var top: HBoxContainer = UIK.hbox(8)
		var title: Label = UIK.label(str(d["name"]), 20, UIK.GOLD if chosen else UIK.INK, true)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(title)
		top.add_child(UIK.label("%s · +%d підп." % [UIK.money(int(d["reward"])), int(d["fans"])], 18, UIK.GREEN, true))
		cv.add_child(top)
		cv.add_child(UIK.label(str(d.get("client", "")), 14, UIK.MUTED))
		cv.add_child(UIK.label(str(d["desc"]), 16, UIK.INK))
		cv.add_child(UIK.label("Умова: " + ContractDB.summary(d.get("need", {})), 15, UIK.ORANGE, true))
		if not chosen:
			var take: Button = UIK.button("Беремо", func(): Game.request("contract", [id]), 160)
			take.size_flags_horizontal = Control.SIZE_SHRINK_END
			cv.add_child(take)
		tasks.add_child(card)

	side.add_child(UIK.label("Канал", 22, UIK.INK, true))
	side.add_child(UIK.label("День %d · бюджет %s · підписники %d" % [int(Game.state.get("day", 1)), UIK.money(int(Game.state.get("money", 0))), int(Game.state.get("fans", 0))], 16, UIK.INK))
	var last: Dictionary = Game.state.get("last_report", {})
	side.add_child(UIK.label("Останній вихід", 22, UIK.INK, true))
	side.add_child(UIK.label(_describe_report(last) if not last.is_empty() else "Команда ще не виїжджала на полігон.", 15, UIK.MUTED))
	var history: Array = Game.state.get("history", [])
	if history.size() > 1:
		side.add_child(UIK.label("Раніше", 18, UIK.INK, true))
		for i in range(history.size() - 2, maxi(-1, history.size() - 7), -1):
			var r = history[i]
			if r is Dictionary:
				var mark := "виконано" if r.get("done", false) else "не виконано"
				side.add_child(UIK.label("День %d: %s, %d м, %s" % [ int(r.get("day", 0)), str(r.get("name", "без завдання")), int(r.get("distance", 0)), mark], 14, UIK.MUTED))

func _describe_report(report: Dictionary) -> String:
	if report.is_empty():
		return ""
	var head: String = "Фінішу досягнуто" if report.get("finished", false) else "Експедиція повернулася"
	var stats: String = "%d м · таборів: %d · відео: %d с" % [int(report.get("distance", 0)), int(report.get("camps", 0)), int(report.get("footage", 0))]
	if str(report.get("name", "")).is_empty():
		return "%s. %s." % [head, stats]
	if report.get("done", false):
		return "%s. Завдання «%s» виконано: +%s, +%d підписників. %s." % [head, report["name"], UIK.money(int(report["reward"])), int(report["fans"]), stats]
	return "%s. Завдання «%s» не виконано. %s." % [head, report["name"], stats]
