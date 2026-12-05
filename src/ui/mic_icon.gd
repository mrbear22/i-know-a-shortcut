class_name MicIcon extends Control
## Microphone for voice indicators, drawn from the SVG in `assets/ui/` (imported at 8x with
## mipmaps) so it stays smooth at any size and UI scale. The art is white and tinted here.
## A drop shadow is a second, dark copy of the same shape (never a font shadow: colour emoji
## ignore font colour and used to render a doubled glyph).

const ICON := preload("res://assets/ui/microphone.svg")
const ICON_OFF := preload("res://assets/ui/microphone_off.svg")
## Width over height of the microphone art (its SVG view box is cropped to the drawing).
const ASPECT := 17.2 / 21.6

var color: Color = Color.WHITE
var shadow: Color = Color(0, 0, 0, 0)
var crossed: bool = false:
	set(value):
		crossed = value
		queue_redraw()

func _init(height: float = 20.0, tint := Color.WHITE, drop_shadow := Color(0, 0, 0, 0)) -> void:
	custom_minimum_size = Vector2(height * ASPECT, height)
	color = tint
	shadow = drop_shadow
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func set_state(tint: Color, is_crossed: bool = false) -> void:
	color = tint
	crossed = is_crossed
	queue_redraw()

func _draw() -> void:
	var box: Vector2 = size if size.x > 0.0 and size.y > 0.0 else custom_minimum_size
	var height: float = minf(box.y, box.x / ASPECT)
	var fit: Vector2 = Vector2(height * ASPECT, height)
	var area: Rect2 = Rect2((box - fit) * 0.5, fit)
	var side: float = height
	var art: Texture2D = ICON_OFF if crossed else ICON
	if shadow.a > 0.0:
		var drop: float = maxf(1.0, side * 0.07)
		draw_texture_rect(art, Rect2(area.position + Vector2(drop, drop), area.size), false, shadow)
	draw_texture_rect(art, area, false, color)
