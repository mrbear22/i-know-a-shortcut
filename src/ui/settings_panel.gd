extends Control
## Settings: display, sound, voice chat and controls. Every change applies immediately.

const KEYS: Array = [
	["W A S D", "рух"],
	["Shift", "біг"],
	["Space", "стрибок"],
	["Ctrl", "присісти (утримувати), також під час волочіння"],
	["E", "взаємодіяти: сісти в джип, біля вогнища — повернути втрачених напарників"],
	["F", "взяти або відпустити предмет, підняти друга"],
	["F (утримувати)", "реанімувати друга з аптечкою в руках"],
	["G", "опустити предмет у вибране місце"],
	["Q", "утримуй для замаху, відпусти, щоб кинути предмет або напарника"],
	["R", "перезарядити зброю"],
	["H", "відпочити біля чекпойнта"],
	["ЛКМ", "запис, коли в руках телефон"],
	["ПКМ", "видошукач телефона без запису"],
	["Миша", "змінити висоту предмета під час носіння"],
	["Коліщатко", "предмет ближче / далі, у видошукачі — зум"],
	["ЛКМ або ПКМ + миша", "крутити предмет у руках: вбік і на себе або від себе"],
	["ЛКМ або ПКМ + коліщатко", "нахилити предмет у руках"],
	["Ctrl під час обертання", "обертати кроком 15°"],
	["СКМ", "вирівняти предмет у руках"],
	["V", "говорити (режим «Натисни й говори»)"],
	["Esc", "курсор і меню експедиції"],
]

var tabs: TabContainer
var resolution: OptionButton
var resolution_hint: Label
var fps_label: Label
var _resolutions: Array = []

func _init(tab := "") -> void:
	set_meta("open_tab", tab)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Налаштування", Vector2(980, 700))
	add_child(m[0])
	var v: VBoxContainer = m[1]
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override("font_size", 18)
	v.add_child(tabs)
	_tab("Екран", _display())
	_tab("Звук", _audio())
	_tab("Голос", VoiceSettings.new())
	_tab("Керування", _controls())
	var names := ["Екран", "Звук", "Голос", "Керування"]
	if names.has(get_meta("open_tab")):
		tabs.current_tab = names.find(get_meta("open_tab"))
	Settings.changed.connect(_sync_display)
	_sync_display()

func _tab(title: String, content: Control) -> void:
	var pad: MarginContainer = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 18)
	pad.add_child(content)
	var scroll: ScrollContainer = UIK.scroll(pad)
	scroll.name = title
	tabs.add_child(scroll)

func _process(_delta: float) -> void:
	if fps_label and fps_label.is_visible_in_tree():
		fps_label.text = "Зараз: %d FPS" % Engine.get_frames_per_second()

# ---------------------------------------------------------------- display
func _display() -> Control:
	var box: VBoxContainer = UIK.vbox(14)
	var mode := SettingsRow.options(["У вікні", "На весь екран (вікно без рамок)", "На весь екран (ексклюзивний)"],
		Settings.WINDOW_MODES.find(Settings.get_value("window_mode")))
	mode.item_selected.connect(func(i): Settings.set_value("window_mode", Settings.WINDOW_MODES[i]))
	box.add_child(SettingsRow.new("Режим екрану", mode, "Ексклюзивний режим може дати трохи більше FPS, але повільніше перемикається на інші вікна."))

	_resolutions = Settings.resolutions()
	var labels := _resolutions.map(func(r): return "%d × %d" % [r.x, r.y])
	var current := Settings.parse_resolution(str(Settings.get_value("resolution")))
	resolution = SettingsRow.options(labels, maxi(0, _resolutions.find(current)))
	resolution.item_selected.connect(func(i): Settings.set_value("resolution", "%dx%d" % [_resolutions[i].x, _resolutions[i].y]))
	box.add_child(SettingsRow.new("Роздільна здатність", resolution))
	resolution_hint = UIK.label("На весь екран гра використовує роздільну здатність монітора. Щоб додати FPS, зменште масштаб рендерингу.", 15, UIK.MUTED)
	box.add_child(resolution_hint)

	var scale: SettingsRow.ValueSlider = SettingsRow.slider(0.5, 1.0, 0.05, float(Settings.get_value("render_scale")), func(x): return "%d%%" % roundi(x * 100.0))
	scale.slider.drag_ended.connect(func(_c): Settings.set_value("render_scale", scale.slider.value))
	box.add_child(SettingsRow.new("Масштаб рендерингу", scale, "Нижче 100% 3D-сцена рендериться в меншій роздільній здатності й масштабується FSR. Інтерфейс лишається чітким."))

	var vsync: OptionButton = SettingsRow.options(["Увімкнено", "Адаптивна", "Вимкнено"], Settings.VSYNC_MODES.find(Settings.get_value("vsync")))
	vsync.item_selected.connect(func(i): Settings.set_value("vsync", Settings.VSYNC_MODES[i]))
	box.add_child(SettingsRow.new("Вертикальна синхронізація", vsync, "Прибирає розриви кадру. Адаптивна вимикається, коли FPS падає нижче частоти монітора."))

	var fps_items := Settings.FPS_LIMITS.map(func(f): return "Без обмеження" if f == 0 else "%d" % f)
	var fps: OptionButton = SettingsRow.options(fps_items, maxi(0, Settings.FPS_LIMITS.find(int(Settings.get_value("max_fps")))))
	fps.item_selected.connect(func(i): Settings.set_value("max_fps", Settings.FPS_LIMITS[i]))
	box.add_child(SettingsRow.new("Обмеження FPS", fps, "З увімкненою синхронізацією FPS також не перевищить частоту монітора."))
	fps_label = UIK.label("", 15, UIK.MUTED)
	box.add_child(fps_label)
	return box

func _sync_display() -> void:
	resolution.disabled = Settings.fullscreen()
	resolution_hint.visible = Settings.fullscreen()

# ---------------------------------------------------------------- audio
func _audio() -> Control:
	var box: VBoxContainer = UIK.vbox(14)
	for entry in [["master", "Загальна гучність"], ["music", "Музика"], ["sfx", "Ефекти"], ["narration", "Оповідач"]]:
		var key: String = entry[0]
		var row: SettingsRow.ValueSlider = SettingsRow.slider(0.0, 1.0, 0.01, float(Settings.get_value(key)), _percent)
		row.slider.value_changed.connect(func(x): Settings.data[key] = x; Settings.apply_audio())
		row.slider.drag_ended.connect(func(_c): Settings.set_value(key, row.slider.value))
		box.add_child(SettingsRow.new(entry[1], row))
	var voices: SettingsRow.ValueSlider = SettingsRow.slider(0.0, 2.0, 0.01, float(Voice.settings["volume"]), _percent)
	voices.slider.value_changed.connect(func(x): Voice.settings["volume"] = x; Voice.apply())
	voices.slider.drag_ended.connect(func(_c): Voice.save())
	box.add_child(SettingsRow.new("Голоси команди", voices, "Гучність голосового чату. Понад 100% підсилює тихих напарників."))
	var test: Button = UIK.button("Перевірити звук", func(): Sfx.ui("cash", -2.0), 0)
	test.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(test)
	return box

func _percent(x: float) -> String:
	return "%d%%" % roundi(x * 100.0)

# ---------------------------------------------------------------- controls
func _controls() -> Control:
	var box: VBoxContainer = UIK.vbox(14)
	var sens: SettingsRow.ValueSlider = SettingsRow.slider(0.2, 3.0, 0.05, float(Settings.get_value("mouse_sensitivity")), func(x): return "%.2f×" % x)
	sens.slider.drag_ended.connect(func(_c): Settings.set_value("mouse_sensitivity", sens.slider.value))
	box.add_child(SettingsRow.new("Чутливість миші", sens))
	var invert := CheckBox.new()
	invert.text = "Інвертувати вертикаль миші"
	invert.button_pressed = bool(Settings.get_value("invert_y"))
	invert.toggled.connect(func(on): Settings.set_value("invert_y", on))
	box.add_child(invert)
	box.add_child(UIK.label("Клавіші", 20, UIK.INK, true))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	for k in KEYS:
		var key: Label = UIK.label(k[0], 17, UIK.ORANGE, true)
		key.custom_minimum_size.x = 120
		grid.add_child(key)
		grid.add_child(UIK.label(k[1], 17, UIK.INK))
	box.add_child(grid)
	return box
