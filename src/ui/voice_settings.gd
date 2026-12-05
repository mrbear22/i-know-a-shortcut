class_name VoiceSettings extends VBoxContainer
## "Голос" tab of the settings panel: microphone, activation mode, noise filter, level meter,
## per-player mute. The microphone stays open only while this tab is on screen.

var meter: ProgressBar
var mark: ColorRect
var state: Label
var peers: VBoxContainer
var _monitoring: bool = false

func _ready() -> void:
	add_theme_constant_override("separation", 12)
	add_child(UIK.label("Говоріть у мікрофон: смужка показує рівень, риска — поріг, з якого голос іде команді. Навушники прибирають луну.", 16, UIK.MUTED))

	var device: OptionButton = OptionButton.new()
	# device names can be very long (virtual mixers); don't let them widen the panel
	device.fit_to_longest_item = false
	device.clip_text = true
	var devices := Voice.input_devices()
	for i in devices.size():
		device.add_item("Системний за замовчуванням" if devices[i] == "Default" else devices[i])
		if devices[i] == Voice.settings["device"]:
			device.select(i)
	device.item_selected.connect(func(i): Voice.set_option("device", devices[i]))
	add_child(SettingsRow.new("Мікрофон", device))

	var mode: OptionButton = OptionButton.new()
	mode.add_item("Голосова активація")
	mode.add_item("Натисни й говори (утримуйте V)")
	mode.select(Voice.MODES.find(Voice.settings["mode"]))
	mode.item_selected.connect(func(i): Voice.set_option("mode", Voice.MODES[i]))
	add_child(SettingsRow.new("Режим", mode))

	add_child(_check("Фільтр шуму (зрізає гул і тишу між словами)", "filter"))
	add_child(_check("Вимкнути мій мікрофон", "mic_muted"))

	var sensitivity: SettingsRow.ValueSlider = SettingsRow.slider(0.0, 1.0, 0.01, float(Voice.settings["sensitivity"]), func(v): return "%d%%" % roundi(v * 100.0))
	sensitivity.slider.value_changed.connect(func(v): Voice.settings["sensitivity"] = v; Voice.apply())
	sensitivity.slider.drag_ended.connect(func(_c): Voice.save())
	add_child(SettingsRow.new("Чутливість", sensitivity))

	var bar: Control = Control.new()
	bar.custom_minimum_size = Vector2(0, 22)
	meter = ProgressBar.new()
	meter.show_percentage = false
	meter.min_value = -70
	meter.max_value = 0
	meter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.add_child(meter)
	mark = ColorRect.new()
	mark.color = UIK.RED
	mark.size = Vector2(3, 22)
	bar.add_child(mark)
	add_child(bar)
	state = UIK.label("", 16, UIK.MUTED)
	add_child(state)

	peers = UIK.vbox(6)
	add_child(peers)
	Net.players_changed.connect(_fill_peers)
	_fill_peers()
	visibility_changed.connect(_update_monitor)
	_update_monitor()

func _exit_tree() -> void:
	if _monitoring:
		Voice.monitor(false)
		_monitoring = false
	Voice.save()

func _update_monitor() -> void:
	var want := is_visible_in_tree()
	if want != _monitoring:
		_monitoring = want
		Voice.monitor(want)

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var f := Voice.filter
	meter.value = clampf(f.level_db, meter.min_value, meter.max_value)
	var t: float = inverse_lerp(meter.min_value, meter.max_value, clampf(f.threshold_db, meter.min_value, meter.max_value))
	mark.position.x = t * mark.get_parent().size.x - 1.5
	mark.visible = Voice.settings["filter"]
	var fill := UIK.GREEN if f.active and not Voice.settings["mic_muted"] else UIK.MUTED
	meter.add_theme_stylebox_override("fill", UIK.sb(fill, 6, Color(0, 0, 0, 0), 0, 0))
	if Voice.settings["mic_muted"]:
		state.text = "Мікрофон вимкнено."
	elif not Voice.settings["filter"]:
		state.text = "Фільтр вимкнено: голос іде без обробки."
	else:
		state.text = "Рівень %d дБ · шум %d дБ · поріг %d дБ" % [roundi(f.level_db), roundi(f.floor_db), roundi(f.threshold_db)]

func _check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = bool(Voice.settings[key])
	c.toggled.connect(func(on): Voice.set_option(key, on))
	return c

func _fill_peers() -> void:
	for c in peers.get_children():
		c.queue_free()
	var others := Net.players.keys().filter(func(p): return p != Net.my_id())
	if others.is_empty():
		return
	peers.add_child(UIK.label("Учасники", 18, UIK.INK, true))
	for peer in others:
		var c := CheckBox.new()
		c.text = "Заглушити: " + Net.pname(peer)
		c.button_pressed = Voice.peer_muted(peer)
		c.toggled.connect(func(on): Voice.set_peer_muted(peer, on))
		peers.add_child(c)
