extends Control
## Voice chat settings: microphone, activation mode, noise filter, live level meter.

var meter: ProgressBar
var mark: ColorRect
var state: Label
var peers: VBoxContainer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := UIK.modal("Голосовий чат", Vector2(760, 680), "Говоріть у мікрофон: смужка показує рівень, риска — поріг, з якого голос іде команді. Навушники прибирають луну.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var body := UIK.vbox(12)
	v.add_child(UIK.scroll(body))

	body.add_child(UIK.label("Мікрофон", 18, UIK.INK, true))
	var device := OptionButton.new()
	var devices := Voice.input_devices()
	for i in devices.size():
		device.add_item("Системний за замовчуванням" if devices[i] == "Default" else devices[i])
		if devices[i] == Voice.settings["device"]:
			device.select(i)
	device.item_selected.connect(func(i): Voice.set_option("device", devices[i]))
	body.add_child(device)

	var mode := OptionButton.new()
	mode.add_item("Голосова активація")
	mode.add_item("Натисни й говори (утримуйте V)")
	mode.select(Voice.MODES.find(Voice.settings["mode"]))
	mode.item_selected.connect(func(i): Voice.set_option("mode", Voice.MODES[i]))
	body.add_child(mode)

	body.add_child(_check("Фільтр шуму (зрізає гул і тишу між словами)", "filter"))
	body.add_child(_check("Вимкнути мій мікрофон", "mic_muted"))

	body.add_child(UIK.label("Чутливість", 18, UIK.INK, true))
	body.add_child(_slider("sensitivity", 0.0, 1.0))
	var bar := Control.new()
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
	body.add_child(bar)
	state = UIK.label("", 16, UIK.MUTED)
	body.add_child(state)

	body.add_child(UIK.label("Гучність голосів", 18, UIK.INK, true))
	body.add_child(_slider("volume", 0.0, 2.0))

	peers = UIK.vbox(6)
	body.add_child(peers)
	Net.players_changed.connect(_fill_peers)
	_fill_peers()
	Voice.monitor(true)

func _exit_tree() -> void:
	Voice.monitor(false)
	Voice.save()

func _process(_delta: float) -> void:
	var f := Voice.filter
	meter.value = clampf(f.level_db, meter.min_value, meter.max_value)
	var t := inverse_lerp(meter.min_value, meter.max_value, clampf(f.threshold_db, meter.min_value, meter.max_value))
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

func _slider(key: String, lo: float, hi: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.01
	s.value = float(Voice.settings[key])
	s.custom_minimum_size = Vector2(0, 28)
	s.drag_ended.connect(func(_changed): Voice.set_option(key, s.value))
	s.value_changed.connect(func(value): Voice.settings[key] = value; Voice.apply())
	return s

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
