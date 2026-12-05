class_name UIK extends RefCounted
## UI kit: the HUD's low-poly look for every menu and panel, plus tiny builders.
## Dark faceted slabs, ivory text and a gold accent; the active or hovered element gets
## a gold edge and a hard offset shadow, like the selected inventory slot.

const IVORY: Color = Color("f5eee0")
const CREAM := IVORY
const INK := IVORY
const MUTED: Color = Color("bdb5a3")
const PAPER: Color = Color(0.09, 0.12, 0.10, 0.86)
const GOLD: Color = Color("ead18f")
const ORANGE: Color = Color("f0a55b")
const GREEN: Color = Color("9be37f")
const RED: Color = Color("ed817c")
const DARK: Color = Color(0.05, 0.07, 0.06, 0.88)
const RAISED: Color = Color(0.17, 0.21, 0.15, 0.95)
const OUTLINE: Color = Color(0.06, 0.09, 0.08, 0.90)
const ON_GOLD: Color = Color("29251d")

static var _theme: Theme
static var _fonts: Dictionary = {}

## Display font (Luckiest Guy, Cyrillic) for titles, buttons and big HUD text.
static func display() -> Font:
	if not _fonts.has("d"):
		var display_font: Font = load("res://assets/fonts/LuckiestGuy-Cyr.otf") as Font
		_fonts["d"] = display_font if display_font else font(true)
	return _fonts["d"]

static func font(bold: bool = false) -> Font:
	var key := "b" if bold else "r"
	if not _fonts.has(key):
		var f: SystemFont = SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Arial", "Noto Sans", "DejaVu Sans"])
		f.font_weight = 800 if bold else 500
		_fonts[key] = f
	return _fonts[key]

static func sb(bg: Color, radius: int = 14, border := Color(0, 0, 0, 0), bw: int = 0, pad: int = 12) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.7
	s.content_margin_bottom = pad * 0.7
	return s

## A faceted slab. `chip` sets how deep the corners are cut.
static func shard(fill: Color, edge := Color(0, 0, 0, 0), width: float = 0.0, chip: float = 12.0, pad := Vector2(16, 10)) -> ShardStyle:
	return ShardStyle.new(fill, edge, width, chip, pad)

static func theme() -> Theme:
	if _theme:
		return _theme
	var t: Theme = Theme.new()
	t.default_font = font()
	t.default_font_size = 18
	t.set_color("font_color", "Label", IVORY)
	t.set_stylebox("panel", "PanelContainer", shard(DARK, Color(IVORY, 0.22), 1.5, 20.0, Vector2(22, 18)))
	t.set_stylebox("panel", "Panel", shard(DARK, Color(IVORY, 0.22), 1.5, 20.0, Vector2(22, 18)))
	_button_styles(t, "Button")
	t.set_color("font_color", "Button", IVORY)
	t.set_color("font_hover_color", "Button", IVORY)
	t.set_color("font_focus_color", "Button", IVORY)
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_hover_pressed_color", "Button", GOLD)
	t.set_color("font_disabled_color", "Button", Color(IVORY, 0.38))
	t.set_font("font", "Button", display())
	t.set_font_size("font_size", "Button", 20)
	_button_styles(t, "OptionButton")
	t.set_color("font_color", "OptionButton", IVORY)
	t.set_color("font_hover_color", "OptionButton", IVORY)
	t.set_color("font_focus_color", "OptionButton", IVORY)
	t.set_color("font_pressed_color", "OptionButton", GOLD)
	for kind: String in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", kind, StyleBoxEmpty.new())
		t.set_stylebox("pressed", kind, StyleBoxEmpty.new())
		t.set_stylebox("hover", kind, StyleBoxEmpty.new())
		t.set_stylebox("hover_pressed", kind, StyleBoxEmpty.new())
		t.set_stylebox("focus", kind, shard(Color(0, 0, 0, 0), GOLD, 2.0, 6.0))
		t.set_color("font_color", kind, IVORY)
		t.set_color("font_hover_color", kind, GOLD)
		t.set_color("font_pressed_color", kind, IVORY)
		t.set_color("font_hover_pressed_color", kind, GOLD)
		t.set_color("font_focus_color", kind, IVORY)
	t.set_icon("unchecked", "CheckBox", _box_icon(false))
	t.set_icon("checked", "CheckBox", _box_icon(true))
	t.set_icon("unchecked_disabled", "CheckBox", _box_icon(false, 0.4))
	t.set_icon("checked_disabled", "CheckBox", _box_icon(true, 0.4))
	t.set_stylebox("panel", "PopupMenu", shard(DARK, Color(IVORY, 0.22), 1.5, 10.0, Vector2(8, 8)))
	t.set_stylebox("hover", "PopupMenu", shard(RAISED, GOLD, 2.0, 6.0, Vector2(10, 4)))
	t.set_color("font_color", "PopupMenu", IVORY)
	t.set_color("font_hover_color", "PopupMenu", GOLD)
	t.set_color("font_disabled_color", "PopupMenu", Color(IVORY, 0.38))
	t.set_font_size("font_size", "PopupMenu", 17)
	t.set_font("font", "TabContainer", display())
	t.set_stylebox("normal", "LineEdit", shard(PAPER, Color(IVORY, 0.30), 1.5, 8.0, Vector2(14, 8)))
	t.set_stylebox("focus", "LineEdit", shard(Color(0, 0, 0, 0), GOLD, 2.5, 8.0, Vector2(14, 8)))
	t.set_stylebox("read_only", "LineEdit", shard(Color(PAPER, 0.5), Color(IVORY, 0.15), 1.5, 8.0, Vector2(14, 8)))
	t.set_color("font_color", "LineEdit", IVORY)
	t.set_color("font_placeholder_color", "LineEdit", Color(IVORY, 0.45))
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_color("selection_color", "LineEdit", Color(GOLD, 0.35))
	t.set_stylebox("panel", "TabContainer", shard(Color(0.03, 0.05, 0.04, 0.55), Color(IVORY, 0.15), 1.5, 12.0, Vector2(18, 14)))
	t.set_stylebox("tab_selected", "TabContainer", shard(GOLD, Color(0, 0, 0, 0), 0.0, 8.0, Vector2(16, 6)))
	t.set_stylebox("tab_unselected", "TabContainer", shard(PAPER, Color(IVORY, 0.20), 1.5, 8.0, Vector2(16, 6)))
	t.set_stylebox("tab_hovered", "TabContainer", shard(RAISED, GOLD, 2.0, 8.0, Vector2(16, 6)))
	t.set_stylebox("tab_focus", "TabContainer", shard(Color(0, 0, 0, 0), GOLD, 2.0, 8.0, Vector2(16, 6)))
	t.set_color("font_selected_color", "TabContainer", ON_GOLD)
	t.set_color("font_unselected_color", "TabContainer", IVORY)
	t.set_color("font_hovered_color", "TabContainer", GOLD)
	t.set_stylebox("panel", "ItemList", shard(PAPER, Color(IVORY, 0.20), 1.5, 10.0, Vector2(8, 8)))
	t.set_color("font_color", "ItemList", IVORY)
	t.set_stylebox("grabber_area", "HSlider", sb(GOLD, 2, Color(0, 0, 0, 0), 0, 2))
	t.set_stylebox("grabber_area_highlight", "HSlider", sb(GOLD.lightened(0.15), 2, Color(0, 0, 0, 0), 0, 2))
	t.set_stylebox("slider", "HSlider", sb(Color(IVORY, 0.18), 2, Color(0, 0, 0, 0), 0, 2))
	t.set_stylebox("background", "ProgressBar", shard(Color(0.03, 0.05, 0.04, 0.7), Color(IVORY, 0.18), 1.0, 5.0, Vector2.ZERO))
	t.set_stylebox("fill", "ProgressBar", shard(GOLD, Color(0, 0, 0, 0), 0.0, 5.0, Vector2.ZERO))
	t.set_color("font_color", "ProgressBar", IVORY)
	t.set_color("font_color", "TooltipLabel", IVORY)
	t.set_stylebox("panel", "TooltipPanel", shard(DARK, Color(IVORY, 0.22), 1.0, 6.0, Vector2(10, 6)))
	_theme = t
	return t

## A square box in the HUD colours: an ivory frame, filled gold with a dark tick when checked.
static func _box_icon(checked: bool, alpha: float = 1.0) -> ImageTexture:
	var side: int = 22
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.fill_rect(Rect2i(0, 0, side, side), Color(IVORY, 0.75 * alpha))
	image.fill_rect(Rect2i(2, 2, side - 4, side - 4), Color(GOLD, alpha) if checked else Color(DARK, 0.9 * alpha))
	if checked:
		var tick: PackedVector2Array = PackedVector2Array([Vector2(5, 11), Vector2(9, 15), Vector2(17, 6)])
		for segment: int in tick.size() - 1:
			for step: int in 24:
				var point: Vector2 = tick[segment].lerp(tick[segment + 1], step / 23.0)
				image.fill_rect(Rect2i(int(point.x) - 1, int(point.y) - 1, 3, 3), Color(ON_GOLD, alpha))
	return ImageTexture.create_from_image(image)

## Dark slab; hover and focus raise it with a gold edge and a hard gold shadow.
static func _button_styles(t: Theme, kind: String) -> void:
	var pad: Vector2 = Vector2(18, 9)
	t.set_stylebox("normal", kind, shard(PAPER, Color(IVORY, 0.30), 1.5, 12.0, pad))
	t.set_stylebox("hover", kind, shard(RAISED, GOLD, 2.5, 12.0, pad).with_shadow(Color(GOLD.darkened(0.45), 0.9)))
	t.set_stylebox("pressed", kind, shard(RAISED.darkened(0.2), GOLD, 2.5, 12.0, pad).with_shadow(Color(GOLD.darkened(0.45), 0.9), Vector2(1, 1)))
	t.set_stylebox("hover_pressed", kind, shard(RAISED.darkened(0.2), GOLD, 2.5, 12.0, pad).with_shadow(Color(GOLD.darkened(0.45), 0.9), Vector2(1, 1)))
	t.set_stylebox("disabled", kind, shard(Color(PAPER, 0.45), Color(IVORY, 0.12), 1.5, 12.0, pad))
	t.set_stylebox("focus", kind, shard(Color(0, 0, 0, 0), GOLD, 2.5, 12.0, pad))

## The one main action on a screen: a gold slab with dark text, like the active slot badge.
static func primary(b: Button) -> Button:
	var pad: Vector2 = Vector2(22, 10)
	b.add_theme_stylebox_override("normal", shard(GOLD, Color(0, 0, 0, 0.45), 1.5, 12.0, pad).with_shadow(Color(GOLD.darkened(0.55), 0.9)))
	b.add_theme_stylebox_override("hover", shard(GOLD.lightened(0.12), IVORY, 2.0, 12.0, pad).with_shadow(Color(GOLD.darkened(0.55), 0.9)))
	b.add_theme_stylebox_override("pressed", shard(GOLD.darkened(0.12), Color(0, 0, 0, 0.45), 1.5, 12.0, pad).with_shadow(Color(GOLD.darkened(0.55), 0.9), Vector2(1, 1)))
	b.add_theme_stylebox_override("hover_pressed", b.get_theme_stylebox("pressed"))
	b.add_theme_stylebox_override("disabled", shard(Color(GOLD, 0.25), Color(0, 0, 0, 0), 0.0, 12.0, pad))
	b.add_theme_stylebox_override("focus", shard(Color(0, 0, 0, 0), IVORY, 2.5, 12.0, pad))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ON_GOLD)
	b.add_theme_color_override("font_disabled_color", Color(ON_GOLD, 0.55))
	return b

## A keyboard key, as in the HUD hints.
static func keycap(text: String) -> Label:
	var cap: Label = label(text, 15, ON_GOLD, true)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.custom_minimum_size = Vector2(31 if text.length() <= 1 else 52, 29)
	var key: StyleBoxFlat = StyleBoxFlat.new()
	key.bg_color = IVORY
	key.border_color = Color("c5bdb0")
	key.border_width_bottom = 3
	key.set_corner_radius_all(6)
	cap.add_theme_stylebox_override("normal", key)
	return cap

## Place a control relative to its anchors (set_anchors_preset first).
static func at(c: Control, pos: Vector2, size: Vector2) -> void:
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + size.x
	c.offset_bottom = pos.y + size.y

static func label(text: String, size: int = 18, color := INK, bold: bool = false) -> Label:
	var l: Label = Label.new()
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

static func button(text: String, cb: Callable, min_w: int = 0) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	b.pressed.connect(cb)
	return b

static func hbox(sep: int = 10) -> HBoxContainer:
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func vbox(sep: int = 10) -> VBoxContainer:
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

## Full-screen modal: dim background + centred journal panel. Returns [root, content VBox].
static func modal(title: String, size := Vector2(980, 640), subtitle := "") -> Array:
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = theme()
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.02, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var pc: PanelContainer = PanelContainer.new()
	pc.custom_minimum_size = size
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	at(pc, -size * 0.5, size)
	root.add_child(pc)
	var v: VBoxContainer = vbox(12)
	pc.add_child(v)
	var head: HBoxContainer = hbox(12)
	var tl: Label = label(title, 34, INK, true)
	tl.add_theme_font_override("font", display())
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var close: Button = Button.new()
	close.text = "Закрити"
	close.custom_minimum_size = Vector2(100, 40)
	close.pressed.connect(func(): root.get_node("/root/Main").close_panel())
	head.add_child(close)
	v.add_child(head)
	if subtitle != "":
		v.add_child(label(subtitle, 16, MUTED))
	var sep: ColorRect = ColorRect.new()
	sep.color = Color(IVORY, 0.18)
	sep.custom_minimum_size = Vector2(0, 2)
	v.add_child(sep)
	return [root, v]

static func scroll(child: Control) -> ScrollContainer:
	var s: ScrollContainer = ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s

static func card(bg := PAPER) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.add_theme_stylebox_override("panel", shard(bg, Color(IVORY, 0.20), 1.5, 14.0, Vector2(16, 12)))
	return p

static func money(v: int) -> String:
	return "$%d" % v
