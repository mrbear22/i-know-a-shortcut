extends Control
## Earnings of a settled route, shown to the whole crew before the drive home to camp: every
## filmed moment, the task and the totals in large numbers. Earnings land one by one, each
## counting the totals up with a coin sound. The host sends everyone on.

const STEP: float = 0.7
const COUNT_TIME: float = 0.45

var report: Dictionary = {}
var _earnings: Array = []   # [row, money, fans] in the order they land
var _money_label: Label
var _fans_label: Label
var _money: float = 0.0
var _fans: float = 0.0
var _last_tick: int = 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UIK.theme()
	var headless: bool = DisplayServer.get_name() == "headless"
	if not headless:
		var camp: Control = preload("res://src/ui/team_camp.gd").new()
		camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		camp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(camp)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.03, 0.05, 0.04, 1.0 if headless else 0.74)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var page: VBoxContainer = UIK.vbox(22)
	page.custom_minimum_size.x = 1040
	center.add_child(page)

	var title: Label = _big("Підсумок зйомок", 72, UIK.IVORY)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	var finished: bool = bool(report.get("finished", false))
	var subtitle: Label = UIK.label("Рівень %d · день %d · %s" % [int(report.get("level", 1)), int(report.get("day", 1)), "фініш" if finished else "без фінішу"], 20, UIK.MUTED, true)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(subtitle)

	var list: PanelContainer = UIK.card(UIK.DARK)
	page.add_child(list)
	var rows: VBoxContainer = UIK.vbox(10)
	list.add_child(rows)
	var moments: Array = report.get("moments", [])
	if moments.is_empty():
		var empty: Label = UIK.label("Цього разу нічого яскравого не потрапило в кадр. Знімайте, коли стається щось цікаве: бійки, падіння, постріли.", 20, UIK.MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(empty)
	for moment: Variant in moments:
		if moment is Dictionary:
			_earn(rows, _row(str(moment.get("name", "")), "×%d" % int(moment.get("count", 0)), int(moment.get("money", 0)), int(moment.get("fans", 0))), int(moment.get("money", 0)), int(moment.get("fans", 0)))
	var task: String = str(report.get("name", ""))
	if not task.is_empty():
		var line: ColorRect = ColorRect.new()
		line.color = Color(UIK.IVORY, 0.16)
		line.custom_minimum_size.y = 2
		rows.add_child(line)
		var done: bool = bool(report.get("done", false))
		_earn(rows, _row("Завдання «%s»" % task, "виконано" if done else "не виконано", int(report.get("reward", 0)), int(report.get("fans", 0)), not done), int(report.get("reward", 0)), int(report.get("fans", 0)))

	var totals: HBoxContainer = UIK.hbox(24)
	page.add_child(totals)
	var money_card: Control = _total("зароблено", UIK.GOLD)
	totals.add_child(money_card)
	_money_label = money_card.get_meta("number")
	var fans_card: Control = _total("нових підписників", UIK.GREEN)
	totals.add_child(fans_card)
	_fans_label = fans_card.get_meta("number")
	_show_totals()

	var footer: HBoxContainer = UIK.hbox(12)
	page.add_child(footer)
	footer.add_child(UIK.button("Вийти в меню", Callable(get_node("/root/Main"), "confirm_leave"), 180))
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(gap)
	if Net.is_server():
		var home: Button = UIK.primary(UIK.button("Додому, до табору", Callable(get_node("/root/Main"), "return_to_camp"), 320))
		home.custom_minimum_size.y = 58
		home.add_theme_font_size_override("font_size", 26)
		footer.add_child(home)
		home.grab_focus.call_deferred()
	else:
		footer.add_child(UIK.label("Хост поверне команду до табору", 20, UIK.MUTED, true))
	_count_up.call_deferred()

func _earn(rows: VBoxContainer, row: Control, money: int, fans: int) -> void:
	row.modulate.a = 0.0
	rows.add_child(row)
	_earnings.append([row, money, fans])

## Reveals the earnings in turn; each one counts the totals up from where they stand, and the
## totals give a short bump with a cash sound at the end.
func _count_up() -> void:
	var tween: Tween = create_tween()
	var money: float = 0.0
	var fans: float = 0.0
	for index: int in _earnings.size():
		var entry: Array = _earnings[index]
		tween.tween_interval(STEP if index > 0 else 0.4)
		tween.tween_callback(Sfx.ui.bind("coin", -6.0, 1.0 + index * 0.06))
		tween.tween_property(entry[0], "modulate:a", 1.0, 0.15)
		tween.tween_method(_set_money, money, money + float(entry[1]), COUNT_TIME)
		tween.parallel().tween_method(_set_fans, fans, fans + float(entry[2]), COUNT_TIME)
		money += float(entry[1])
		fans += float(entry[2])
	tween.tween_interval(0.2)
	tween.tween_callback(_bump_totals)

func _bump_totals() -> void:
	Sfx.ui("cash", -2.0)
	var tween: Tween = create_tween().set_parallel()
	for label: Label in [_money_label, _fans_label]:
		label.pivot_offset = label.size * 0.5
		tween.tween_property(label, "scale", Vector2.ONE * 1.12, 0.1)
		tween.tween_property(label, "scale", Vector2.ONE, 0.18).set_delay(0.1)

func _set_money(value: float) -> void:
	if roundi(value) != roundi(_money) and Time.get_ticks_msec() - _last_tick > 55:
		_last_tick = Time.get_ticks_msec()
		Sfx.ui("tick", -14.0, 0.9 + randf() * 0.2)
	_money = value
	_show_totals()

func _set_fans(value: float) -> void:
	_fans = value
	_show_totals()

func _show_totals() -> void:
	_money_label.text = "+" + UIK.money(roundi(_money))
	_fans_label.text = "+%d" % roundi(_fans)

func _big(text: String, size: int, tint: Color) -> Label:
	var label: Label = UIK.label(text, size, tint, true)
	label.add_theme_font_override("font", UIK.display())
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.05))
	label.add_theme_constant_override("outline_size", maxi(6, size / 8))
	return label

## One earning: what happened, how often, and what it brought.
func _row(caption: String, detail: String, money: int, fans: int, dim: bool = false) -> Control:
	var row: HBoxContainer = UIK.hbox(18)
	var name_label: Label = UIK.label(caption, 22, UIK.MUTED if dim else UIK.IVORY, true)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var count: Label = UIK.label(detail, 20, UIK.MUTED, true)
	count.custom_minimum_size.x = 150
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count)
	var cash: Label = _big("+" + UIK.money(money), 28, UIK.GOLD if money > 0 else UIK.MUTED)
	cash.custom_minimum_size.x = 140
	cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(cash)
	var audience: Label = UIK.label("+%d підп." % fans, 20, UIK.GREEN if fans > 0 else UIK.MUTED, true)
	audience.custom_minimum_size.x = 130
	audience.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(audience)
	return row

func _total(caption: String, tint: Color) -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIK.shard(UIK.RAISED, tint, 2.5, 18.0, Vector2(28, 14)).with_shadow(Color(tint.darkened(0.55), 0.9)))
	var column: VBoxContainer = UIK.vbox(-8)
	card.add_child(column)
	var number: Label = _big("", 84, tint)
	card.set_meta("number", number)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(number)
	var label: Label = UIK.label(caption, 20, UIK.IVORY, true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(label)
	return card
