extends Control

const IVORY := Color("f5eee0")
const SHADOW := Color(0.06,0.09,0.08,0.90)
const HEART := Color("ed817c")
const ENERGY := Color("ead18f")
var _lens_zoom := 0.0
var _interaction_progress: float = -1.0
var _interaction_tint: Color = ENERGY
var _health := 1.0
var _stamina := 1.0
var _shown_health := 1.0
var _shown_stamina := 1.0
var _show_stamina := true
var _reticle := false
var _target := false
var _last_hints: Array = []
var _hints: HBoxContainer

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hints = HBoxContainer.new()
	_hints.mouse_filter = MOUSE_FILTER_IGNORE
	_hints.alignment = BoxContainer.ALIGNMENT_CENTER
	_hints.add_theme_constant_override("separation", 26)
	_hints.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hints.offset_top = -119
	_hints.offset_bottom = -83
	add_child(_hints)

func update_status(health_ratio: float, stamina: float, on_foot: bool, reticle: bool, target: bool, hints: Array, delta: float) -> void:
	_health = health_ratio
	_stamina = stamina
	_show_stamina = on_foot
	_reticle = reticle
	_target = target
	_shown_health = move_toward(_shown_health,_health,delta*1.7)
	_shown_stamina = move_toward(_shown_stamina,_stamina,delta*3.6)
	if hints != _last_hints:
		_last_hints = hints
		_rebuild_hints()
	queue_redraw()

func _rebuild_hints() -> void:
	for child in _hints.get_children():
		_hints.remove_child(child)
		child.queue_free()
	for entry in _last_hints:
		var row := HBoxContainer.new()
		row.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		_hints.add_child(row)
		var cap := UIK.label(entry[0], 15, Color("29251d"), true)
		cap.mouse_filter = MOUSE_FILTER_IGNORE
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cap.custom_minimum_size = Vector2(31 if String(entry[0]).length() <= 1 else 52,29)
		var key := StyleBoxFlat.new()
		key.bg_color = IVORY
		key.border_color = Color("c5bdb0")
		key.border_width_bottom = 3
		key.set_corner_radius_all(6)
		cap.add_theme_stylebox_override("normal", key)
		row.add_child(cap)
		var title := UIK.label(entry[1],17,IVORY)
		title.mouse_filter = MOUSE_FILTER_IGNORE
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.add_theme_constant_override("outline_size",4)
		title.add_theme_color_override("font_outline_color",SHADOW)
		row.add_child(title)

func set_interaction_progress(value: float, rescuing: bool = false) -> void:
	_interaction_progress = value
	_interaction_tint = HEART if rescuing else ENERGY.lerp(Color("f6ad63"), clampf(value, 0.0, 1.0))

func set_viewfinder(zoom: float) -> void:
	_lens_zoom = zoom
	queue_redraw()

## optic: 0 none, 1 binoculars, 2 rifle scope. `sights` draws a small aiming dot.
var _optic := 0
var _optic_zoom := 1.0
var _sights := false

func set_optic(optic: int, zoom: float, sights: bool) -> void:
	if optic == _optic and is_equal_approx(zoom, _optic_zoom) and sights == _sights:
		return
	_optic = optic
	_optic_zoom = zoom
	_sights = sights
	if _optic_mask:
		_optic_mask.visible = optic != 0
	queue_redraw()

const OPTIC_SHADER := """
shader_type canvas_item;
uniform vec2 screen = vec2(1600.0, 900.0);
uniform vec2 left_center;
uniform vec2 right_center;
uniform float radius = 300.0;
void fragment() {
	vec2 at = UV * screen;
	// One outline around both lenses, so the overlap in the middle stays clear.
	float gap = min(distance(at, left_center), distance(at, right_center)) - radius;
	float dark = smoothstep(-radius * 0.22, 2.0, gap);
	COLOR = vec4(0.01, 0.015, 0.01, dark * dark * (3.0 - 2.0 * dark));
}
"""
var _optic_mask: ColorRect

func _draw_optic() -> void:
	var center := size * 0.5
	var radius := size.y * (0.43 if _optic == 1 else 0.44)
	var holes: Array = [center + Vector2(-radius * 0.58, 0.0), center + Vector2(radius * 0.58, 0.0)] if _optic == 1 else [center, center]
	if not _optic_mask:
		_optic_mask = ColorRect.new()
		_optic_mask.mouse_filter = MOUSE_FILTER_IGNORE
		# Under the HUD's own drawing, so the zoom label and ammo stay readable.
		_optic_mask.show_behind_parent = true
		_optic_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var shader := Shader.new()
		shader.code = OPTIC_SHADER
		var material := ShaderMaterial.new()
		material.shader = shader
		_optic_mask.material = material
		add_child(_optic_mask)
		move_child(_optic_mask, 0)
	var mask := _optic_mask.material as ShaderMaterial
	mask.set_shader_parameter("screen", size)
	mask.set_shader_parameter("left_center", holes[0])
	mask.set_shader_parameter("right_center", holes[1])
	mask.set_shader_parameter("radius", radius)
	if _optic == 2:
		var ink := Color(0.02, 0.02, 0.02, 0.9)
		draw_line(center - Vector2(radius, 0.0), center - Vector2(12.0, 0.0), ink, 2.0, true)
		draw_line(center + Vector2(12.0, 0.0), center + Vector2(radius, 0.0), ink, 2.0, true)
		draw_line(center + Vector2(0.0, 12.0), center + Vector2(0.0, radius), ink, 2.0, true)
		draw_line(center - Vector2(0.0, radius), center - Vector2(0.0, 12.0), ink, 1.2, true)
		draw_circle(center, 1.6, Color("ff4a3a"), true)
	var font := ThemeDB.fallback_font
	var label := "%.1f×" % _optic_zoom + ("   Колесо · Зум" if _optic == 1 else "")
	var at := Vector2(center.x - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x * 0.5, center.y + radius - (64.0 if _optic == 1 else 34.0))
	draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, SHADOW)
	draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, IVORY)

func _viewfinder() -> void:
	var inset := Vector2(maxf(size.x*0.135,38.0),maxf(size.y*0.12,28.0))
	var bounds := Rect2(inset,size-inset*2.0)
	for sx in [-1.0,1.0]:
		for sy in [-1.0,1.0]:
			var point := bounds.get_center()+bounds.size*0.5*Vector2(sx,sy)
			var end_x := point-Vector2(sx*30.0,0.0)
			var end_y := point-Vector2(0.0,sy*25.0)
			draw_line(end_x,point,SHADOW,4.2,true)
			draw_line(point,end_y,SHADOW,4.2,true)
			draw_line(end_x,point,IVORY,1.6,true)
			draw_line(point,end_y,IVORY,1.6,true)
	var center := bounds.get_center()
	draw_line(center-Vector2(6,0),center+Vector2(6,0),IVORY,1.0,true)
	draw_line(center-Vector2(0,6),center+Vector2(0,6),IVORY,1.0,true)
	var font := ThemeDB.fallback_font
	var at := Vector2(bounds.position.x+2.0,bounds.end.y-16.0)
	var zoom := "%.1f×" % _lens_zoom
	draw_string_outline(font,at,zoom,HORIZONTAL_ALIGNMENT_LEFT,-1,18,4,SHADOW)
	draw_string(font,at,zoom,HORIZONTAL_ALIGNMENT_LEFT,-1,18,IVORY)
	var wheel := "Колесо · Зум"
	var wheel_at := Vector2(bounds.end.x-font.get_string_size(wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x,at.y)
	draw_string_outline(font,wheel_at,wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14,4,SHADOW)
	draw_string(font,wheel_at,wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14,IVORY)

## Rounds in the gun in hand (-1 hides the counter); `reload` 0..1 while reloading, else -1.
var _ammo := -1
var _ammo_capacity := 0
var _ammo_reload := -1.0

func set_ammo(rounds: int, capacity: int, reload: float) -> void:
	if rounds == _ammo and capacity == _ammo_capacity and is_equal_approx(reload, _ammo_reload):
		return
	_ammo = rounds
	_ammo_capacity = capacity
	_ammo_reload = reload
	queue_redraw()

func _draw_ammo() -> void:
	var font := ThemeDB.fallback_font
	var corner := Vector2(size.x - 34.0, size.y - 40.0)
	var label := "Перезарядка…" if _ammo_reload >= 0.0 else "%d / %d" % [_ammo, _ammo_capacity]
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var at := corner - Vector2(width, 0.0)
	var tint := Color("ff6a4a") if _ammo == 0 and _ammo_reload < 0.0 else IVORY
	draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 5, SHADOW)
	draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, tint)
	# One pip per round, spent ones hollow.
	var pip := Vector2(corner.x - 10.0, corner.y - 40.0)
	for index in _ammo_capacity:
		var center := pip - Vector2(index * 14.0, 0.0)
		draw_circle(center, 5.5, SHADOW, true)
		if _ammo_reload < 0.0 and index < _ammo:
			draw_circle(center, 4.0, Color("f2c46b"), true)
		else:
			draw_arc(center, 4.0, 0.0, TAU, 12, Color(IVORY, 0.5), 1.2, true)
	if _ammo_reload >= 0.0:
		_meter(Vector2(corner.x - 150.0, corner.y + 14.0), 150, 4, clampf(_ammo_reload, 0.0, 1.0), ENERGY)

var _inventory := PackedStringArray()
var _selected := 0
var _inventory_visible := false

func set_inventory(items: PackedStringArray, selected: int, shown: bool) -> void:
	_inventory = items
	_selected = selected
	_inventory_visible = shown

func _draw_inventory() -> void:
	var font := ThemeDB.fallback_font
	var start := Vector2(size.x*0.5-129.0,size.y-61.0)
	for index in _inventory.size():
		var at := start+Vector2(index*88.0,0.0)
		var active := index == _selected
		var frame := StyleBoxFlat.new()
		frame.bg_color = Color(0.10,0.14,0.11,0.58 if active else 0.38)
		frame.border_color = ENERGY if active else Color(IVORY,0.34)
		frame.set_border_width_all(1)
		frame.set_corner_radius_all(5)
		draw_style_box(frame,Rect2(at,Vector2(81,40)))
		draw_string(font,at+Vector2(7,15),str(index+1),HORIZONTAL_ALIGNMENT_LEFT,-1,12,ENERGY if active else IVORY)
		var label := _inventory[index]
		if label.is_empty() and active:
			label = "Рука"
		if not label.is_empty():
			draw_string(font,at+Vector2(7,32),label,HORIZONTAL_ALIGNMENT_LEFT,67,12,IVORY)

func _draw() -> void:
	if _interaction_progress >= 0.0:
		var at := size * 0.5 + Vector2(-47.0, 32.0)
		_meter(at, 94, 5, _interaction_progress, _interaction_tint)
	if _ammo >= 0 and _lens_zoom <= 0.0:
		_draw_ammo()
	if _lens_zoom > 0.0:
		_viewfinder()
		return
	if _optic != 0:
		_draw_optic()
		return
	if _sights:
		var middle := size * 0.5
		draw_circle(middle, 3.2, SHADOW, true)
		draw_circle(middle, 1.9, Color("ff6a4a"), true)
	if _inventory_visible:
		_draw_inventory()
	var origin := Vector2(29, size.y-75)
	_symbol(origin+Vector2(10,8),false,HEART)
	_meter(origin+Vector2(30,8),170,7,_shown_health,HEART)
	if _show_stamina:
		_symbol(origin+Vector2(10,31),true,ENERGY)
		_meter(origin+Vector2(30,31),144,4,_shown_stamina,ENERGY)
	if not _reticle:
		return
	var center := size*0.5
	var tint := ENERGY if _target else Color(IVORY,0.82)
	var gap := 4.0 if _target else 5.0
	var reach := 10.0 if _target else 9.0
	for axis in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:
		draw_line(center+axis*gap,center+axis*reach,Color(0.03,0.05,0.04,0.82),4.0,true)
		draw_line(center+axis*gap,center+axis*reach,tint,1.6,true)
	draw_circle(center,1.7,SHADOW,true)
	draw_circle(center,0.95,tint,true)

func _meter(at: Vector2, length: float, width: float, amount: float, tint: Color) -> void:
	draw_line(at,at+Vector2(length,0),SHADOW,width+4.0,true)
	draw_line(at,at+Vector2(length,0),Color(0.52,0.54,0.49,0.47),width,true)
	if amount > 0.005:
		draw_line(at,at+Vector2(length * clampf(amount,0.0,1.0),0),tint,width,true)

func _symbol(at: Vector2, bolt: bool, tint: Color) -> void:
	var points := PackedVector2Array()
	if bolt:
		points = PackedVector2Array([at+Vector2(1,-8),at+Vector2(-5,1),at+Vector2(-0.5,1),at+Vector2(-2,8),at+Vector2(6,-2),at+Vector2(1,-2)])
	else:
		points = PackedVector2Array([at+Vector2(-7,-4),at+Vector2(-3,-6),at+Vector2(0,-3),at+Vector2(3,-6),at+Vector2(7,-4),at+Vector2(7,0),at+Vector2(0,7),at+Vector2(-7,0)])
	draw_colored_polygon(points,tint)
	points.append(points[0])
	draw_polyline(points,SHADOW,1.3,true)
