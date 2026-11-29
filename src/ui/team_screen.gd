extends Control

var roster: VBoxContainer
var summary: Label
var status: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	var background := ColorRect.new()
	background.color = Color("294c35")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UIK.card()
	card.custom_minimum_size.x = 620
	center.add_child(card)
	var column := UIK.vbox(14)
	card.add_child(column)
	summary = UIK.label("", 34, UIK.INK, true)
	column.add_child(summary)
	roster = UIK.vbox(4)
	column.add_child(roster)
	column.add_child(UIK.button("Спорядження", _open.bind("res://src/ui/board.gd")))
	column.add_child(UIK.button("Магазин", _open.bind("res://src/ui/shop.gd")))
	column.add_child(UIK.button("Гардероб", _open.bind("res://src/ui/wardrobe.gd")))
	column.add_child(UIK.button("Налаштування", _open.bind("res://src/ui/settings_panel.gd")))
	if Net.is_server():
		var seed_field := LineEdit.new()
		seed_field.placeholder_text = "Seed (???????? ? ??????????)"
		var row := UIK.hbox(10)
		seed_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(seed_field)
		row.add_child(UIK.button("????????", _depart.bind(seed_field)))
		column.add_child(row)
	column.add_child(UIK.button("Повернутися в меню", get_parent().get_parent().quit_to_menu))
	status = UIK.label("", 16, UIK.MUTED)
	column.add_child(status)
	Net.players_changed.connect(_refresh)
	Game.state_changed.connect(_refresh)
	Game.notice.connect(_show_notice)
	Voice.speaking_changed.connect(_on_voice_speaking)
	_refresh()

func _open(path: String) -> void:
	get_parent().get_parent().open_panel(load(path).new())

func _refresh() -> void:
	summary.text = Game.state.get("team", "")
	for row in roster.get_children():
		row.queue_free()
	for id in Net.players:
		var row := UIK.hbox(8)
		var icon := MicIcon.new(18.0, UIK.GREEN)
		# keeps names aligned whether or not someone is talking
		icon.modulate.a = 1.0 if Voice.is_speaking(id) else 0.0
		row.add_child(icon)
		row.add_child(UIK.label(Net.pname(id) + (" · хост" if id == 1 else ""), 18, UIK.INK))
		roster.add_child(row)

func _on_voice_speaking(_peer: int, _speaking: bool) -> void:
	_refresh()

func _show_notice(message: String) -> void:
	status.text = message

func _depart(field: LineEdit) -> void:
	var entry := field.text.strip_edges()
	if not entry.is_empty() and not entry.is_valid_int():
		_show_notice("??????? ???? ????? ??? ??????? ???? ????????.")
		return
	var run_seed := clampi(entry.to_int(), -2147483648, 2147483647) if not entry.is_empty() else randi_range(0, 2147483647)
	get_parent().get_parent().start_journey(run_seed)
