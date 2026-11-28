class_name UIK extends RefCounted
## UI kit: one warm "field journal" theme + tiny builders so panels stay short.

const CREAM := Color("f3e9d2")
const PAPER := Color("faf4e4")
const INK := Color("3d2a1c")
const MUTED := Color("7b6a4c")
const ORANGE := Color("e8792e")
const GREEN := Color("4f8a3a")
const RED := Color("c8322e")
const DARK := Color(0.08, 0.07, 0.05, 0.72)

static var _theme: Theme
static var _fonts := {}

## Display font (Luckiest Guy, Cyrillic) for titles, buttons and big HUD text.
static func display() -> Font:
	if not _fonts.has("d"):
		var f := FontFile.new()
		var err := f.load_dynamic_font("res://assets/fonts/LuckiestGuy-Cyr.otf")
		_fonts["d"] = f if err == OK else font(true)
	return _fonts["d"]

static func font(bold := false) -> Font:
	var key := "b" if bold else "r"
	if not _fonts.has(key):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Arial", "Noto Sans", "DejaVu Sans"])
		f.font_weight = 800 if bold else 500
		_fonts[key] = f
	return _fonts[key]

static func sb(bg: Color, radius := 14, border := Color(0, 0, 0, 0), bw := 0, pad := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.7
	s.content_margin_bottom = pad * 0.7
	return s

static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 18
	t.set_color("font_color", "Label", INK)
	t.set_stylebox("panel", "PanelContainer", sb(CREAM, 18, Color("c9b48a"), 3, 18))
	t.set_stylebox("panel", "Panel", sb(CREAM, 18, Color("c9b48a"), 3, 18))
	t.set_stylebox("normal", "Button", sb(ORANGE, 10, ORANGE.darkened(0.25), 2, 12))
	t.set_stylebox("hover", "Button", sb(ORANGE.lightened(0.12), 10, ORANGE.darkened(0.25), 2, 12))
	t.set_stylebox("pressed", "Button", sb(ORANGE.darkened(0.15), 10, ORANGE.darkened(0.35), 2, 12))
	t.set_stylebox("disabled", "Button", sb(Color("c9bfa8"), 10, Color("b0a68f"), 2, 12))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color.WHITE)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("8a8070"))
	t.set_font("font", "Button", display())
	t.set_font_size("font_size", "Button", 20)
	t.set_font("font", "TabContainer", display())
	t.set_stylebox("normal", "LineEdit", sb(PAPER, 8, Color("c9b48a"), 2, 10))
	t.set_stylebox("focus", "LineEdit", sb(PAPER, 8, ORANGE, 2, 10))
	t.set_color("font_color", "LineEdit", INK)
	t.set_stylebox("panel", "TabContainer", sb(PAPER, 12, Color("c9b48a"), 2, 14))
	t.set_stylebox("tab_selected", "TabContainer", sb(ORANGE, 8, ORANGE, 0, 12))
	t.set_stylebox("tab_unselected", "TabContainer", sb(Color("e2d3b0"), 8, Color(0, 0, 0, 0), 0, 12))
	t.set_stylebox("tab_hovered", "TabContainer", sb(Color("ecd9b0"), 8, Color(0, 0, 0, 0), 0, 12))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", INK)
	t.set_color("font_hovered_color", "TabContainer", INK)
	t.set_stylebox("panel", "ItemList", sb(PAPER, 10, Color("c9b48a"), 2, 8))
	t.set_color("font_color", "ItemList", INK)
	t.set_stylebox("grabber_area", "HSlider", sb(ORANGE, 4, Color(0, 0, 0, 0), 0, 2))
	t.set_stylebox("slider", "HSlider", sb(Color("e2d3b0"), 4, Color(0, 0, 0, 0), 0, 2))
	_theme = t
	return t

## Place a control relative to its anchors (set_anchors_preset first).
static func at(c: Control, pos: Vector2, size: Vector2) -> void:
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + size.x
	c.offset_bottom = pos.y + size.y

static func label(text: String, size := 18, color := INK, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", font(true))
	# only long texts wrap (short labels inside rows must keep their natural width)
	if text.length() > 42 or text.contains("
"):
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 220
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func button(text: String, cb: Callable, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	b.pressed.connect(func(): Sfx.ui("pickup", -10); cb.call())
	return b

static func hbox(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func vbox(sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

## Full-screen modal: dim background + centred journal panel. Returns [root, content VBox].
static func modal(title: String, size := Vector2(980, 640), subtitle := "") -> Array:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = theme()
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.04, 0.02, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var pc := PanelContainer.new()
	pc.custom_minimum_size = size
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	at(pc, -size * 0.5, size)
	root.add_child(pc)
	var v := vbox(12)
	pc.add_child(v)
	var head := hbox(12)
	var tl := label(title, 34, INK, true)
	tl.add_theme_font_override("font", display())
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var close := Button.new()
	close.text = "✕  Esc"
	close.custom_minimum_size = Vector2(100, 40)
	close.pressed.connect(func(): root.get_node("/root/Main").close_panel())
	head.add_child(close)
	v.add_child(head)
	if subtitle != "":
		v.add_child(label(subtitle, 16, MUTED))
	var sep := ColorRect.new()
	sep.color = Color("c9b48a")
	sep.custom_minimum_size = Vector2(0, 2)
	v.add_child(sep)
	return [root, v]

static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s

static func card(bg := PAPER) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(bg, 12, Color("d9c7a0"), 2, 12))
	return p

static func money(v: int) -> String:
	return "$%d" % v
