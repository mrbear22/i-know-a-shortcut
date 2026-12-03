extends Control
## "Збір команди": the gathering screen between joining a session and the first expedition.
## Shows the crew with live voice indicators, the voice settings, wardrobe and settings, and
## lets the host start the campaign. Main owns the flow; this screen only asks it to begin.

const SLOT_SIZE: Vector2 = Vector2(0, 88)

var _roster: GridContainer
var _count: Label
var _campaign: Label
var _status: Label
var _slots: Dictionary = {}   # peer -> {card: PanelContainer, icon: MicIcon}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	if DisplayServer.get_name() != "headless":
		var camp: Control = preload("res://src/ui/team_camp.gd").new()
		camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		camp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(camp)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.03, 0.05, 0.04, 0.72 if DisplayServer.get_name() != "headless" else 1.0)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, 40)
	add_child(frame)
	var page: VBoxContainer = UIK.vbox(24)
	frame.add_child(page)
	page.add_child(_header())

	var body: HBoxContainer = UIK.hbox(24)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	body.add_child(_crew_panel())
	body.add_child(_voice_panel())
	page.add_child(_footer())

	Net.players_changed.connect(_fill_roster)
	Voice.speaking_changed.connect(_on_speaking)
	Voice.settings_changed.connect(_fill_roster)
	Game.state_changed.connect(_show_campaign)
	_fill_roster()
	_show_campaign()

func _header() -> Control:
	var row: HBoxContainer = UIK.hbox(16)
	var titles: VBoxContainer = UIK.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title: Label = UIK.label("Збір команди", 52, UIK.IVORY, true)
	title.add_theme_font_override("font", UIK.display())
	title.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.05))
	title.add_theme_constant_override("outline_size", 8)
	titles.add_child(title)
	var hint: String = "Запросіть друзів, перевірте мікрофон і почніть, коли всі на місці." if Net.is_server() else "Перевірте мікрофон і вбрання. Хост почне експедицію, коли всі зберуться."
	titles.add_child(UIK.label(hint, 18, UIK.MUTED))
	row.add_child(titles)
	_campaign = UIK.label("", 18, UIK.GOLD, true)
	_campaign.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_campaign.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_campaign)
	return row

func _crew_panel() -> Control:
	var card: PanelContainer = UIK.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.35
	var column: VBoxContainer = UIK.vbox(16)
	card.add_child(column)
	var head: HBoxContainer = UIK.hbox(12)
	var title: Label = UIK.label("Команда", 28, UIK.IVORY, true)
	title.add_theme_font_override("font", UIK.display())
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_count = UIK.label("", 18, UIK.MUTED, true)
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_count)
	column.add_child(head)
	_roster = GridContainer.new()
	_roster.columns = 2
	_roster.add_theme_constant_override("h_separation", 14)
	_roster.add_theme_constant_override("v_separation", 14)
	column.add_child(_roster)
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var talk: HBoxContainer = UIK.hbox(10)
	talk.add_child(UIK.label("Натисни й говори:", 16, UIK.MUTED))
	talk.add_child(UIK.keycap("V"))
	talk.add_child(UIK.label("у відповідному режимі. Зелений мікрофон — людина говорить.", 16, UIK.MUTED))
	column.add_child(talk)
	return card

func _voice_panel() -> Control:
	var card: PanelContainer = UIK.card()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var column: VBoxContainer = UIK.vbox(12)
	card.add_child(column)
	var title: Label = UIK.label("Голос", 28, UIK.IVORY, true)
	title.add_theme_font_override("font", UIK.display())
	column.add_child(title)
	column.add_child(UIK.scroll(VoiceSettings.new()))
	return card

func _footer() -> Control:
	var row: HBoxContainer = UIK.hbox(12)
	var main: Node = get_node("/root/Main")
	row.add_child(UIK.button("Гардероб", func() -> void: main.open_panel(preload("res://src/ui/wardrobe.gd").new()), 170))
	row.add_child(UIK.button("Налаштування", func() -> void: main.open_panel(preload("res://src/ui/settings_panel.gd").new()), 190))
	if Net.can_invite():
		row.add_child(UIK.button("Запросити друзів", Callable(main, "invite_friends"), 220))
	_status = UIK.label("", 17, UIK.MUTED)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_status)
	row.add_child(UIK.button("Вийти в меню", Callable(main, "confirm_leave"), 170))
	if Net.is_server():
		var start: Button = UIK.primary(UIK.button("Почати експедицію", Callable(main, "begin_campaign"), 280))
		start.custom_minimum_size.y = 56
		start.add_theme_font_override("font", UIK.display())
		start.add_theme_font_size_override("font_size", 24)
		row.add_child(start)
	else:
		_status.text = "Чекаємо, поки хост почне"
	for button: Node in row.get_children():
		if button is Button:
			(button as Button).custom_minimum_size.y = maxf((button as Button).custom_minimum_size.y, 52)
	return row

func _show_campaign() -> void:
	var state: Dictionary = Game.state
	_campaign.text = "%s · день %d · рівень %d" % [str(state.get("team", "")), int(state.get("day", 1)), Game.next_level()]

func _fill_roster() -> void:
	for child: Node in _roster.get_children():
		child.queue_free()
	_slots.clear()
	var peers: Array = Net.players.keys()
	peers.sort()
	_count.text = "%d / %d" % [peers.size(), Net.MAX_PLAYERS]
	for peer: int in peers:
		_roster.add_child(_member(peer))
	for index: int in range(peers.size(), Net.MAX_PLAYERS):
		_roster.add_child(_empty_slot())

func _member(peer: int) -> Control:
	var me: bool = peer == Net.my_id()
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = SLOT_SIZE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row: HBoxContainer = UIK.hbox(14)
	card.add_child(row)
	var icon: MicIcon = MicIcon.new(30.0, UIK.MUTED)
	row.add_child(icon)
	var text: VBoxContainer = UIK.vbox(2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label: Label = UIK.label(Net.pname(peer), 22, UIK.IVORY, true)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name_label)
	var roles: PackedStringArray = PackedStringArray()
	if peer == 1:
		roles.append("Хост")
	if me:
		roles.append("Ви")
	if not roles.is_empty():
		text.add_child(UIK.label(" · ".join(roles), 15, UIK.GOLD, true))
	row.add_child(text)
	if not me:
		var mute: Button = UIK.button("Увімкнути" if Voice.peer_muted(peer) else "Заглушити", func() -> void: Voice.set_peer_muted(peer, not Voice.peer_muted(peer)), 128)
		mute.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(mute)
	_slots[peer] = {"card": card, "icon": icon}
	_paint(peer)
	return card

func _empty_slot() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = SLOT_SIZE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIK.shard(Color(UIK.DARK, 0.45), Color(UIK.IVORY, 0.10), 1.0, 12.0, Vector2(18, 10)))
	var hint: Label = UIK.label("Вільне місце", 18, Color(UIK.MUTED, 0.6))
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.add_child(hint)
	return card

func _on_speaking(peer: int, _speaking: bool) -> void:
	if _slots.has(peer):
		_paint(peer)

## Speaking lights the slot's edge and microphone green; muted voices show a crossed microphone.
func _paint(peer: int) -> void:
	var slot: Dictionary = _slots[peer]
	var speaking: bool = Voice.is_speaking(peer)
	var silenced: bool = Voice.peer_muted(peer) if peer != Net.my_id() else bool(Voice.settings["mic_muted"])
	var card: PanelContainer = slot["card"]
	var edge: Color = UIK.GREEN if speaking else Color(UIK.IVORY, 0.22)
	card.add_theme_stylebox_override("panel", UIK.shard(UIK.RAISED if speaking else UIK.PAPER, edge, 2.5 if speaking else 1.5, 12.0, Vector2(18, 10)))
	var icon: MicIcon = slot["icon"]
	icon.set_state(UIK.GREEN if speaking else (UIK.RED if silenced else UIK.MUTED), silenced)
