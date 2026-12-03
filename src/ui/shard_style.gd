class_name ShardStyle extends StyleBox
## The game's low-poly panel shape, shared by the HUD and the menus: chipped, slightly
## uneven corners, two flat facets, an edge line and an optional hard offset shadow
## (never a soft glow). The outline is seeded by the rectangle size, so it stays put while
## colours change on hover or press.

var fill: Color = Color(0.05, 0.07, 0.06, 0.88)
var edge: Color = Color(0, 0, 0, 0)
var edge_width: float = 0.0
var chip: float = 12.0
var faceted: bool = true
var shadow: Color = Color(0, 0, 0, 0)
var shadow_offset: Vector2 = Vector2(4, 4)
var seed_value: int = 0

func _init(fill_color: Color = Color(0.05, 0.07, 0.06, 0.88), edge_color: Color = Color(0, 0, 0, 0), width: float = 0.0, corner_chip: float = 12.0, padding: Vector2 = Vector2(16, 10)) -> void:
	fill = fill_color
	edge = edge_color
	edge_width = width
	chip = corner_chip
	content_margin_left = padding.x
	content_margin_right = padding.x
	content_margin_top = padding.y
	content_margin_bottom = padding.y

func with_shadow(tint: Color, offset: Vector2 = Vector2(4, 4)) -> ShardStyle:
	shadow = tint
	shadow_offset = offset
	return self

func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	var limit: float = minf(chip, minf(rect.size.x, rect.size.y) * 0.3)
	var points: PackedVector2Array = outline(rect, seed_value + int(rect.size.x) * 31 + int(rect.size.y), limit)
	if shadow.a > 0.0:
		var offset: PackedVector2Array = PackedVector2Array()
		for point: Vector2 in points:
			offset.append(point + shadow_offset)
		RenderingServer.canvas_item_add_polygon(to_canvas_item, offset, PackedColorArray([shadow]))
	paint(to_canvas_item, points, fill, faceted)
	if edge.a > 0.0 and edge_width > 0.0:
		trace(to_canvas_item, points, edge, edge_width)

## A chipped nine-point outline around `rect`.
static func outline(rect: Rect2, seed_number: int, corner_chip: float) -> PackedVector2Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_number
	var x0: float = rect.position.x
	var y0: float = rect.position.y
	var x1: float = rect.end.x
	var y1: float = rect.end.y
	var cut: Callable = func() -> float: return rng.randf_range(corner_chip * 0.25, corner_chip)
	var wobble: Callable = func() -> float: return rng.randf_range(-corner_chip * 0.22, corner_chip * 0.22)
	return PackedVector2Array([
		Vector2(x0 + wobble.call(), y0 + cut.call()),
		Vector2(x0 + cut.call(), y0 + wobble.call()),
		Vector2((x0 + x1) * 0.5 + wobble.call() * 3.0, y0 + wobble.call()),
		Vector2(x1 - cut.call(), y0 + wobble.call()),
		Vector2(x1 + wobble.call(), y0 + cut.call()),
		Vector2(x1 + wobble.call(), y1 - cut.call()),
		Vector2(x1 - cut.call(), y1 + wobble.call()),
		Vector2(x0 + cut.call(), y1 + wobble.call()),
		Vector2(x0 + wobble.call(), y1 - cut.call()),
	])

## Fill with a lighter upper-left facet and a darker lower-right one.
static func paint(canvas: RID, points: PackedVector2Array, tint: Color, with_facets: bool) -> void:
	RenderingServer.canvas_item_add_polygon(canvas, points, PackedColorArray([tint]))
	if not with_facets or points.size() < 6:
		return
	var light: PackedVector2Array = PackedVector2Array([points[0], points[1], points[2], points[3], points[points.size() - 3]])
	RenderingServer.canvas_item_add_polygon(canvas, light, PackedColorArray([Color(1, 1, 1, 0.07 * tint.a)]))
	var dark: PackedVector2Array = PackedVector2Array([points[4], points[5], points[6]])
	RenderingServer.canvas_item_add_polygon(canvas, dark, PackedColorArray([Color(0, 0, 0, 0.16 * tint.a)]))

static func trace(canvas: RID, points: PackedVector2Array, tint: Color, width: float) -> void:
	var closed: PackedVector2Array = points.duplicate()
	closed.append(points[0])
	RenderingServer.canvas_item_add_polyline(canvas, closed, PackedColorArray([tint]), width)
