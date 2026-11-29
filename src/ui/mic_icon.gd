class_name MicIcon extends Control
## Vector microphone for voice indicators. Drawn rather than an emoji: colour emoji ignore
## font colour, so a label shadow renders a second full-colour copy of the glyph.

var color := Color.WHITE
var shadow := Color(0, 0, 0, 0)
var crossed := false

func _init(height := 20.0, tint := Color.WHITE, drop_shadow := Color(0, 0, 0, 0)) -> void:
	custom_minimum_size = Vector2(height * 0.8, height)
	color = tint
	shadow = drop_shadow
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func set_state(tint: Color, is_crossed := false) -> void:
	color = tint
	crossed = is_crossed
	queue_redraw()

func _draw() -> void:
	if shadow.a > 0.0:
		_shape(Vector2(2, 2), shadow)
	_shape(Vector2.ZERO, color)

func _shape(offset: Vector2, tint: Color) -> void:
	var h := custom_minimum_size.y
	var cx := custom_minimum_size.x * 0.5 + offset.x
	var top := offset.y + h * 0.04
	var hw := h * 0.17
	var line := maxf(1.5, h * 0.085)
	# capsule
	draw_circle(Vector2(cx, top + hw), hw, tint)
	draw_rect(Rect2(cx - hw, top + hw, hw * 2.0, h * 0.26), tint)
	draw_circle(Vector2(cx, top + hw + h * 0.26), hw, tint)
	# cradle, stem and base
	var cradle := Vector2(cx, top + h * 0.40)
	draw_arc(cradle, h * 0.28, 0.0, PI, 16, tint, line, true)
	draw_line(Vector2(cx, cradle.y + h * 0.28), Vector2(cx, offset.y + h * 0.90), tint, line, true)
	draw_line(Vector2(cx - h * 0.2, offset.y + h * 0.93), Vector2(cx + h * 0.2, offset.y + h * 0.93), tint, line, true)
	if crossed:
		draw_line(Vector2(cx - h * 0.36, offset.y + h * 0.08), Vector2(cx + h * 0.36, offset.y + h * 0.92), tint, line * 1.2, true)
