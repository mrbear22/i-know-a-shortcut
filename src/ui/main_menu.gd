extends Control
## Title screen: menu on the left, a card on the right that switches between
## "how to play", hosting and joining. Settings open as a panel over it.

const MENU_WIDTH := 380.0

var name_e: LineEdit
var ip_e: LineEdit
var port_e: LineEdit
var status_l: Label
var card_body: VBoxContainer
var _menu_buttons := {}
var _page := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	var bg := ColorRect.new()
	bg.color = Color("2f5a2e")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var deco := Control.new()
	deco.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	deco.draw.connect(_draw_deco.bind(deco))
	deco.resized.connect(deco.queue_redraw)
	add_child(deco)

	var layout := HBoxContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.offset_left = 90
	layout.offset_right = -90
	layout.offset_top = 60
	layout.offset_bottom = -60
	layout.add_theme_constant_override("separation", 70)
	add_child(layout)

	var menu := UIK.vbox(14)
	menu.custom_minimum_size.x = MENU_WIDTH
	menu.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_child(menu)
	var logo := UIK.label("WILD CREW", 92, UIK.ORANGE, true)
	logo.add_theme_font_override("font", UIK.display())
	logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.35))
	logo.add_theme_constant_override("shadow_offset_y", 5)
	menu.add_child(logo)
	var sub := UIK.label("EXPEDITION", 34, UIK.CREAM, true)
	sub.add_theme_font_override("font", UIK.display())
	menu.add_child(sub)
	var tagline := UIK.label("Кооперативні зйомки дикої природи.\nЩо може піти не так?", 18, Color(UIK.CREAM, 0.8))
	menu.add_child(tagline)
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	menu.add_child(gap)
	_menu_button(menu, "host", "Створити гру", func(): _show("host"))
	_menu_button(menu, "join", "Приєднатися", func(): _show("join"))
	_menu_button(menu, "settings", "Налаштування", _open_settings)
	_menu_button(menu, "quit", "Вийти", func(): get_tree().quit())

	var right := CenterContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(right)
	var card := UIK.card()
	card.custom_minimum_size = Vector2(600, 0)
	right.add_child(card)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	card.add_child(pad)
	var card_v := UIK.vbox(14)
	pad.add_child(card_v)
	card_body = UIK.vbox(12)
	card_v.add_child(card_body)
	status_l = UIK.label("", 16, UIK.RED)
	status_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_l.custom_minimum_size.x = 530
	card_v.add_child(status_l)

	var version := UIK.label("Протокол %d" % Net.PROTOCOL_VERSION, 14, Color(UIK.CREAM, 0.55))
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
	port_e.custom_minimum_size.x = 120
	for field in [name_e, ip_e, port_e]:
		field.custom_minimum_size.y = 44
	name_e.text_submitted.connect(func(_t): _primary())
	ip_e.text_submitted.connect(func(_t): _join())
	port_e.text_submitted.connect(func(_t): _primary())
	Net.join_failed.connect(_on_join_failed)
	_show("welcome")

func _exit_tree() -> void:
	for field in [name_e, ip_e, port_e]:
		if is_instance_valid(field) and not field.is_inside_tree():
			field.queue_free()

func _menu_button(menu: VBoxContainer, id: String, text: String, cb: Callable) -> void:
	var b := UIK.button(text, cb, int(MENU_WIDTH))
	b.custom_minimum_size.y = 58
	b.add_theme_font_override("font", UIK.display())
	b.add_theme_font_size_override("font_size", 26)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_menu_buttons[id] = b
	menu.add_child(b)

func _show(page: String) -> void:
	_page = page
	for id in _menu_buttons:
		var active: bool = id == page
		var b: Button = _menu_buttons[id]
		if active:
			b.add_theme_stylebox_override("normal", UIK.sb(UIK.ORANGE.darkened(0.25), 14, UIK.CREAM, 3, 12))
		else:
			b.remove_theme_stylebox_override("normal")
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
			_note("Напарники вводять ваш IP і цей порт. Для гри через інтернет відкрийте UDP-порт або використовуйте Radmin VPN, ZeroTier чи Tailscale.")
			_action("Створити", _host)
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
			_action("Приєднатися", _join)
			ip_e.grab_focus.call_deferred()
		_:
			_title("Як грати")
			_note("Команда знімальної групи вирушає в джунглі. Один гравець створює гру, решта приєднуються за його IP.")
			_note("На командному екрані купуйте спорядження й обирайте вигляд, потім хост натискає «Вирушити». Ви стартуєте пішки в таборі: сідайте в джип, долайте перешкоди й активуйте табори, щоб не загубити напарників.")
			_note("Esc у експедиції показує курсор і меню. Клавіші й чутливість миші — у Налаштуваннях.")

func _title(text: String) -> void:
	var t := UIK.label(text, 34, UIK.INK, true)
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
	l.custom_minimum_size.x = 530
	card_body.add_child(l)

func _action(text: String, cb: Callable) -> void:
	var b := UIK.button(text, cb, 220)
	b.custom_minimum_size.y = 52
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	card_body.add_child(b)

func _open_settings() -> void:
	get_node("/root/Main").open_panel(preload("res://src/ui/settings_panel.gd").new())

func _draw_deco(deco: Control) -> void:
	var s := deco.size
	for k in 18:
		var x := fmod(k * 173.0, s.x)
		deco.draw_circle(Vector2(x, s.y + 40), 180 + (k % 5) * 40, Color("3f7a33").lerp(Color("5e9a3a"), (k % 3) / 3.0))
	deco.draw_rect(Rect2(0, 0, s.x, 6), UIK.ORANGE)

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
