extends Control
## Title screen over the camp diorama (the TV loops expedition recordings). The card on the
## right switches between the menu, hosting, joining and a short how-to-play page.

const CARD_WIDTH := 460.0

var name_e: LineEdit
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
	shade.color = Color(0.03, 0.05, 0.04, 0.55)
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
	var logo := UIK.vbox(-2)
	logo.add_child(_logo_line("I Know a", 44, UIK.GOLD))
	logo.add_child(_logo_line("Shortcut!", 76, UIK.IVORY))
	column.add_child(logo)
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
	name_e.custom_minimum_size.y = 44
	name_e.text_submitted.connect(func(_t: String) -> void: _primary())
	Net.join_failed.connect(set_status)
	Net.host_failed.connect(set_status)
	Net.invite_received.connect(_on_invite)
	_show("menu")

func _exit_tree() -> void:
	if is_instance_valid(name_e) and not name_e.is_inside_tree():
		name_e.queue_free()

func _show(page: String) -> void:
	_page = page
	# the name field survives page switches so typed text is kept
	if name_e.get_parent():
		name_e.get_parent().remove_child(name_e)
	for c in card_body.get_children():
		card_body.remove_child(c)
		c.queue_free()
	set_status("")
	match page:
		"host":
			_title("Створити гру")
			_field("Ваше ім'я", name_e)
			card_body.add_child(UIK.label("Кампанія", 16, UIK.MUTED, true))
			_fill_campaigns()
			_actions("", Callable())
			name_e.grab_focus.call_deferred()
			_show_steam_problem()
		"join":
			_title("Приєднатися")
			_field("Ваше ім'я", name_e)
			_note("Ігри друзів у Steam і запрошення, які ви отримали. Також можна натиснути «Приєднатися до гри» у списку друзів Steam.")
			var list := UIK.vbox(8)
			card_body.add_child(list)
			_fill_friend_lobbies(list)
			_actions("Оновити", func() -> void: _fill_friend_lobbies(list))
			_show_steam_problem()
		"help":
			_title("Як грати")
			_note("Один гравець створює гру в Steam, друзі приєднуються за запрошенням або через список друзів. Спершу команда збирається на екрані збору: там можна поговорити в мікрофон і налаштуватися, а хост починає експедицію.")
			_note("Досліджуйте місцевість пішки або на джипі й зберіться біля фінішу. Після фінішу відкриється табір із магазином, дошкою завдань і наступним виїздом. Якщо вся команда загине, кампанія почнеться знову.")
			_note("Клавіші й чутливість миші — у Налаштуваннях.")
			_actions("", Callable())
		_:
			UIK.primary(_menu_button("Створити гру", func(): _show("host")))
			_menu_button("Приєднатися", func(): _show("join"))
			_menu_button("Як грати", func(): _show("help"))
			_menu_button("Налаштування", _open_settings)
			_menu_button("Вийти", func(): get_tree().quit())

func _menu_button(text: String, cb: Callable) -> Button:
	var b := UIK.button(text, cb)
	b.custom_minimum_size.y = 56
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", UIK.display())
	b.add_theme_font_size_override("font_size", 26)
	card_body.add_child(b)
	return b

## A logo line in the HUD lettering: display font, dark outline and a hard drop.
func _logo_line(text: String, size: int, tint: Color) -> Label:
	var line := UIK.label(text, size, tint, true)
	line.add_theme_font_override("font", UIK.display())
	line.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.05))
	line.add_theme_constant_override("outline_size", maxi(6, size / 7))
	line.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.02, 0.85))
	line.add_theme_constant_override("shadow_offset_x", 0)
	line.add_theme_constant_override("shadow_offset_y", maxi(3, size / 14))
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return line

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
		var b := UIK.primary(UIK.button(text, cb, 200))
		b.custom_minimum_size.y = 48
		row.add_child(b)
	card_body.add_child(row)

func _open_settings() -> void:
	get_node("/root/Main").open_panel(preload("res://src/ui/settings_panel.gd").new())

func set_status(t: String) -> void:
	if status_l:
		status_l.text = t
		status_l.visible = not t.is_empty()

func _primary() -> void:
	if _page == "host":
		_host()

func _save_name() -> void:
	var n := name_e.text.strip_edges()
	if n != "":
		Profile.player_name = n
		Profile.save()

func _show_steam_problem() -> void:
	if not Net.steam_ready:
		set_status(Net.steam_error)

func _fill_friend_lobbies(list: VBoxContainer) -> void:
	for child: Node in list.get_children():
		child.queue_free()
	var lobbies: Array[Dictionary] = Net.friend_lobbies()
	if lobbies.is_empty():
		var empty := UIK.card(UIK.DARK)
		var hint := UIK.label("Зараз ніхто з друзів не відкрив гру. Попросіть хоста надіслати запрошення.", 16, UIK.MUTED)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_child(hint)
		list.add_child(empty)
		return
	for entry: Dictionary in lobbies:
		var lobby: int = int(entry["lobby"])
		var row := UIK.card(UIK.DARK)
		var line := UIK.hbox(12)
		row.add_child(line)
		var who := UIK.label(str(entry["name"]), 20, UIK.IVORY, true)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		who.clip_text = true
		line.add_child(who)
		line.add_child(UIK.button("Приєднатися", func() -> void: _join(lobby), 150))
		list.add_child(row)

## Saved campaigns to continue, a new one, and the always-rich debug campaign.
func _fill_campaigns() -> void:
	var saved: Array[Dictionary] = Game.slots().filter(func(slot: Dictionary) -> bool: return not slot["debug"])
	if not saved.is_empty():
		var list := UIK.vbox(8)
		for slot: Dictionary in saved:
			list.add_child(_campaign_row(slot))
		var scroll := UIK.scroll(list)
		scroll.custom_minimum_size.y = mini(saved.size(), 3) * 84
		card_body.add_child(scroll)
	var fresh := UIK.primary(UIK.button("Нова кампанія", func() -> void: _host_new(false)))
	fresh.custom_minimum_size.y = 50
	card_body.add_child(fresh)
	card_body.add_child(UIK.button("Налагоджувальна кампанія", func() -> void: _host_new(true)))

func _campaign_row(slot: Dictionary) -> Control:
	var row := UIK.card(UIK.DARK)
	var line := UIK.hbox(12)
	row.add_child(line)
	var text := UIK.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var team := UIK.label(str(slot["team"]), 20, UIK.IVORY, true)
	team.clip_text = true
	team.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(team)
	var local: Dictionary = Time.get_datetime_dict_from_unix_time(int(slot["modified"]) + int(Time.get_time_zone_from_system()["bias"]) * 60)
	var played: String = "%02d.%02d %02d:%02d" % [local["day"], local["month"], local["hour"], local["minute"]]
	text.add_child(UIK.label("День %d · рівень %d · %s · %s" % [int(slot["day"]), int(slot["level"]), UIK.money(int(slot["money"])), played], 15, UIK.MUTED))
	line.add_child(text)
	var path: String = slot["path"]
	var play := UIK.button("Грати", func() -> void: _host_slot(path), 110)
	play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(play)
	return row

func _host_slot(path: String) -> void:
	Game.select_slot(path)
	_host()

func _host_new(debug: bool) -> void:
	if debug and FileAccess.file_exists(Game.DEBUG_SAVE_PATH):
		Game.select_slot(Game.DEBUG_SAVE_PATH)
	elif Game.create_slot(debug) != OK:
		set_status("Не вдалося створити збереження.")
		return
	_host()

func _host() -> void:
	_save_name()
	var err: Error = get_node("/root/Main").host_game()
	if err == ERR_FILE_NOT_FOUND:
		set_status("У цій збірці немає ігрової мапи.")
	elif err == ERR_UNAVAILABLE:
		set_status(Net.steam_error)
	elif err != OK:
		set_status("Не вдалося створити лобі (%s)." % error_string(err))
	else:
		set_status("Створення лобі…")

func _on_invite(inviter: String) -> void:
	if _page == "menu" or _page == "join":
		_show("join")
	set_status("%s запрошує вас у гру: відкрийте «Приєднатися»." % inviter)

func _join(lobby: int) -> void:
	_save_name()
	var err: Error = Net.join_lobby(lobby)
	if err == ERR_UNAVAILABLE:
		set_status(Net.steam_error)
	elif err != OK:
		set_status("Не вдалося приєднатися (%s)." % error_string(err))
	else:
		set_status("Підключення…")
