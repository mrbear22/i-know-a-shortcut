extends Control
## Title screen over the camp diorama (the TV loops expedition recordings). The card on the
## right switches between the menu, hosting, joining and a short how-to-play page.

const CARD_WIDTH := 460.0

var name_e: LineEdit
var ip_e: LineEdit
var port_e: LineEdit
var status_l: Label
var card_body: VBoxContainer
var _page := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	if DisplayServer.get_name() != "headless":
		var camp: Control = preload("res://src/ui/team_camp.gd").new()
		camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		camp.tooltip_text = "Клацніть, щоб показати наступний запис"
		add_child(camp)
	else:
		var bg := ColorRect.new()
		bg.color = Color("2f5a2e")
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.06, 0.03, 0.45)
	shade.anchor_left = 0.6
	shade.anchor_right = 1.0
	shade.anchor_bottom = 1.0
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var side := CenterContainer.new()
	side.anchor_left = 0.6
	side.anchor_right = 1.0
	side.anchor_bottom = 1.0
	add_child(side)
	var column := UIK.vbox(16)
	column.custom_minimum_size.x = CARD_WIDTH
	side.add_child(column)
	var logo := UIK.label("WILD CREW", 84, UIK.ORANGE, true)
	logo.add_theme_font_override("font", UIK.display())
	logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	logo.add_theme_constant_override("shadow_offset_y", 5)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(logo)
	var sub := UIK.label("EXPEDITION", 32, UIK.CREAM, true)
	sub.add_theme_font_override("font", UIK.display())
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(sub)
	var card := UIK.card()
	column.add_child(card)
	var pad := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + edge, 12)
	card.add_child(pad)
	var card_v := UIK.vbox(12)
	pad.add_child(card_v)
	card_body = UIK.vbox(12)
	card_v.add_child(card_body)
	status_l = UIK.label("", 16, UIK.RED)
	status_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_l.custom_minimum_size.x = CARD_WIDTH - 48
	card_v.add_child(status_l)

	var version := UIK.label("Протокол %d" % Net.PROTOCOL_VERSION, 14, Color(UIK.CREAM, 0.6))
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version.offset_right = -24
	version.offset_bottom = -16
	add_child(version)

	name_e = LineEdit.new()
	name_e.text = Profile.player_name
	name_e.max_length = 20
	ip_e = LineEdit.new()
	ip_e.placeholder_text = "IP хоста, напр. 192.168.0.12"
	ip_e.text = str(Settings.get_value("last_address"))
	port_e = LineEdit.new()
	port_e.text = str(int(Settings.get_value("last_port")))
	port_e.custom_minimum_size.x = 110
	for field in [name_e, ip_e, port_e]:
		field.custom_minimum_size.y = 44
	name_e.text_submitted.connect(func(_t): _primary())
	ip_e.text_submitted.connect(func(_t): _join())
	port_e.text_submitted.connect(func(_t): _primary())
	Net.join_failed.connect(_on_join_failed)
	_show("menu")

func _exit_tree() -> void:
	for field in [name_e, ip_e, port_e]:
		if is_instance_valid(field) and not field.is_inside_tree():
			field.queue_free()

func _show(page: String) -> void:
	_page = page
	# the input fields survive page switches so typed text is kept
	for field in [name_e, ip_e, port_e]:
		if field.get_parent():
			field.get_parent().remove_child(field)
	for c in card_body.get_children():
		card_body.remove_child(c)
		c.queue_free()
	status_l.text = ""
	match page:
		"host":
			_title("Створити гру")
			_field("Ваше ім'я", name_e)
			_field("Порт", port_e)
			_note("Напарники вводять ваш IP і цей порт. Для гри через інтернет відкрийте UDP-порт або скористайтеся Radmin VPN, ZeroTier чи Tailscale.")
			_actions("Створити", _host)
			name_e.grab_focus.call_deferred()
		"join":
			_title("Приєднатися")
			_field("Ваше ім'я", name_e)
			var row := UIK.hbox(10)
			ip_e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(ip_e)
			row.add_child(port_e)
			_field("Адреса хоста і порт", row)
			_note("Версія гри й моди мають збігатися з хостом.")
			_actions("Приєднатися", _join)
			ip_e.grab_focus.call_deferred()
		"help":
			_title("Як грати")
			_note("Один гравець створює гру, решта приєднуються за його IP. Команда з'являється в таборі: тут можна ходити, дивитися записи експедицій на телевізорі, обрати завдання на дошці та спорядження на складі.")
			_note("Хост вирушає біля вказівника «До джунглів». У джунглях сідайте в джип, долайте перешкоди й активуйте табори. Після маршруту команда повертається в табір, а за виконане завдання платять.")
			_note("Клавіші й чутливість миші — у Налаштуваннях.")
			_actions("", Callable())
		_:
			_menu_button("Створити гру", func(): _show("host"))
			_menu_button("Приєднатися", func(): _show("join"))
			_menu_button("Як грати", func(): _show("help"))
			_menu_button("Налаштування", _open_settings)
			_menu_button("Вийти", func(): get_tree().quit())

func _menu_button(text: String, cb: Callable) -> void:
	var b := UIK.button(text, cb)
	b.custom_minimum_size.y = 54
	b.add_theme_font_override("font", UIK.display())
	b.add_theme_font_size_override("font_size", 24)
	card_body.add_child(b)

func _title(text: String) -> void:
	var t := UIK.label(text, 32, UIK.INK, true)
	t.add_theme_font_override("font", UIK.display())
	card_body.add_child(t)

func _field(caption: String, control: Control) -> void:
	card_body.add_child(UIK.label(caption, 16, UIK.MUTED, true))
	if control.get_parent():
		control.get_parent().remove_child(control)
	card_body.add_child(control)

func _note(text: String) -> void:
	var l := UIK.label(text, 16, UIK.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = CARD_WIDTH - 48
	card_body.add_child(l)

## "Назад" on the left and an optional primary action on the right.
func _actions(text: String, cb: Callable) -> void:
	var row := UIK.hbox(10)
	row.add_child(UIK.button("Назад", func(): _show("menu"), 130))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	if not text.is_empty():
		var b := UIK.button(text, cb, 200)
		b.custom_minimum_size.y = 48
		row.add_child(b)
	card_body.add_child(row)

func _open_settings() -> void:
	get_node("/root/Main").open_panel(preload("res://src/ui/settings_panel.gd").new())

func set_status(t: String) -> void:
	if status_l:
		status_l.text = t

func _primary() -> void:
	if _page == "join":
		_join()
	elif _page == "host":
		_host()

func _save_name() -> void:
	var n := name_e.text.strip_edges()
	if n != "":
		Profile.player_name = n
		Profile.save()

func _port() -> int:
	var text := port_e.text.strip_edges()
	return text.to_int() if text.is_valid_int() and text.to_int() > 0 and text.to_int() < 65536 else -1

func _host() -> void:
	_save_name()
	var port := _port()
	if port < 0:
		set_status("Порт має бути числом від 1 до 65535.")
		return
	Settings.set_value("last_port", port)
	var err: int = get_node("/root/Main").start_host(port)
	if err != OK:
		set_status("Не вдалося відкрити порт %d (%s). Можливо, він уже зайнятий." % [port, error_string(err)])

func _join() -> void:
	_save_name()
	var port := _port()
	var address := ip_e.text.strip_edges()
	if port < 0 or address.is_empty():
		set_status("Вкажіть адресу хоста й порт від 1 до 65535.")
		return
	Settings.data["last_address"] = address
	Settings.set_value("last_port", port)
	set_status("Підключення…")
	var err: int = get_node("/root/Main").start_join(address, port)
	if err != OK:
		set_status("Помилка підключення (%s)." % error_string(err))

func _on_join_failed(content_mismatch: bool) -> void:
	set_status("Хост має іншу версію гри або інші моди." if content_mismatch else "Не вдалося підключитися до хоста.")
