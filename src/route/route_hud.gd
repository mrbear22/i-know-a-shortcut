extends Control

const IVORY := Color("f5eee0")
const SHADOW := Color(0.06,0.09,0.08,0.90)
const HEART := Color("ed817c")
const ENERGY := Color("ead18f")
var _lens_zoom := 0.0
var _throw_charge := -1.0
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
	_hints.offset_top = -184
	_hints.offset_bottom = -148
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

func set_throw_charge(value: float) -> void:
	_throw_charge = value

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
var _inventory_kinds := PackedStringArray()
var _selected := 0
var _inventory_visible := false
## Smoothly animated highlight position (slot index) of the active slot.
var _selected_shown := 0.0

func set_inventory(items: PackedStringArray, selected: int, shown: bool, kinds := PackedStringArray()) -> void:
	_inventory = items
	_selected = selected
	_inventory_visible = shown
	_inventory_kinds = kinds
	for item_kind in kinds:
		_request_icon(item_kind)

const SLOT := 74.0
const SLOT_GAP := 12.0

func _draw_inventory() -> void:
	var font := ThemeDB.fallback_font
	var count := _inventory.size()
	var width := count * SLOT + (count - 1) * SLOT_GAP
	var start := Vector2(size.x * 0.5 - width * 0.5, size.y - SLOT - 22.0)
	# A soft tray behind the slots.
	var tray := StyleBoxFlat.new()
	tray.bg_color = Color(0.05, 0.07, 0.06, 0.34)
	tray.set_corner_radius_all(18)
	tray.shadow_color = Color(0, 0, 0, 0.18)
	tray.shadow_size = 8
	draw_style_box(tray, Rect2(start - Vector2(10, 10), Vector2(width + 20, SLOT + 20)))
	for index in count:
		var active := index == _selected
		var lift := 6.0 * clampf(1.0 - absf(_selected_shown - index), 0.0, 1.0)
		var rect := Rect2(start + Vector2(index * (SLOT + SLOT_GAP), -lift), Vector2(SLOT, SLOT))
		var frame := StyleBoxFlat.new()
		frame.bg_color = Color(0.16, 0.20, 0.15, 0.86) if active else Color(0.09, 0.12, 0.10, 0.66)
		frame.border_color = ENERGY if active else Color(IVORY, 0.22)
		frame.set_border_width_all(3 if active else 1)
		frame.set_corner_radius_all(14)
		frame.shadow_color = Color(ENERGY, 0.30) if active else Color(0, 0, 0, 0.25)
		frame.shadow_size = 10 if active else 4
		draw_style_box(frame, rect)
		# Inner sheen along the top edge.
		var sheen := StyleBoxFlat.new()
		sheen.bg_color = Color(1, 1, 1, 0.06)
		sheen.corner_radius_top_left = 12
		sheen.corner_radius_top_right = 12
		draw_style_box(sheen, Rect2(rect.position + Vector2(3, 3), Vector2(rect.size.x - 6, rect.size.y * 0.38)))
		var item_kind: String = _inventory_kinds[index] if index < _inventory_kinds.size() else ""
		var icon: Texture2D = _icons.get(item_kind)
		if icon:
			draw_texture_rect(icon, rect.grow(-7.0), false)
		elif not _inventory[index].is_empty():
			draw_string(font, rect.position + Vector2(7, rect.size.y * 0.58), _inventory[index], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 14, 12, IVORY)
		# Number badge.
		var badge := rect.position + Vector2(12, 12)
		draw_circle(badge, 9.5, ENERGY if active else Color(0.03, 0.05, 0.04, 0.85), true)
		draw_string(font, badge + Vector2(-4, 5), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("29251d") if active else IVORY)
	# Name of what is in the hands, in a pill above the slots.
	var label: String = _inventory[_selected] if _selected < count else ""
	if label.is_empty():
		label = "Порожні руки"
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	var pill_rect := Rect2(Vector2(size.x * 0.5 - text_size.x * 0.5 - 14, start.y - 44), Vector2(text_size.x + 28, 28))
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.05, 0.07, 0.06, 0.62)
	pill.set_corner_radius_all(14)
	draw_style_box(pill, pill_rect)
	draw_string(font, pill_rect.position + Vector2(14, 20), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, IVORY)

# ---------------------------------------------------------------- item icons
## Each item kind is rendered once in a small off-screen studio and kept as a texture.
var _icons := {}
var _icon_queue: Array = []
var _studio: SubViewport
var _studio_model: Node3D
var _studio_wait := 0

func _request_icon(item_kind: String) -> void:
	if item_kind.is_empty() or _icons.has(item_kind) or item_kind in _icon_queue or DisplayServer.get_name() == "headless":
		return
	if Content.definition("item", item_kind).is_empty():
		return
	_icon_queue.append(item_kind)

func _process(delta: float) -> void:
	_selected_shown = lerpf(_selected_shown, float(_selected), 1.0 - exp(-delta * 16.0))
	if _icon_queue.is_empty():
		return
	if not _studio:
		_build_studio()
	if not _studio_model:
		var built: Array = ItemModels.build(_icon_queue[0])
		_studio_model = built[0]
		var extent: Vector3 = built[1]
		var pivot := Node3D.new()
		_studio.add_child(pivot)
		pivot.add_child(_studio_model)
		# Long things lie across the diagonal; everything is turned three-quarters on.
		var lengthwise := extent.z >= maxf(extent.x, extent.y)
		pivot.basis = Basis(Vector3.FORWARD, 0.62 if lengthwise else 0.0) * Basis(Vector3.UP, PI * 0.5 if lengthwise else -0.62) * Basis(Vector3.RIGHT, 0.32)
		_studio_model = pivot
		var camera: Camera3D = _studio.get_node("Camera")
		camera.size = maxf(extent.length() * (0.80 if lengthwise else 0.95), 0.12)
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
		_studio_wait = 2
		return
	_studio_wait -= 1
	if _studio_wait > 0:
		return
	var image := _studio.get_texture().get_image()
	_icons[_icon_queue.pop_front()] = ImageTexture.create_from_image(image)
	_studio.remove_child(_studio_model)
	_studio_model.queue_free()
	_studio_model = null
	queue_redraw()

func _build_studio() -> void:
	_studio = SubViewport.new()
	_studio.size = Vector2i(128, 128)
	_studio.transparent_bg = true
	_studio.own_world_3d = true
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_studio)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_CLEAR_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.75
	_studio.add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(-0.8, 0.5, 0.0)
	key.light_energy = 1.2
	_studio.add_child(key)
	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0, 0, 3)
	camera.current = true
	_studio.add_child(camera)

func _draw() -> void:
	if _throw_charge >= 0.0:
		var at := size * 0.5 + Vector2(-47.0, 32.0)
		_meter(at, 94, 5, _throw_charge, ENERGY.lerp(Color("f6ad63"), _throw_charge))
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
	_draw_status()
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

## Health and stamina in a small panel at the bottom left. Health shows the lost part as
## a pale trail that drains after the hit; both bars are rounded with a lighter top band.
func _draw_status() -> void:
	var font := ThemeDB.fallback_font
	var panel_rect := Rect2(Vector2(22, size.y - (96.0 if _show_stamina else 70.0)), Vector2(286, 74.0 if _show_stamina else 48.0))
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.05, 0.07, 0.06, 0.55)
	panel.set_corner_radius_all(16)
	panel.shadow_color = Color(0, 0, 0, 0.20)
	panel.shadow_size = 8
	draw_style_box(panel, panel_rect)
	var low := _health < 0.3
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009) if low else 0.0
	var heart := HEART.lerp(Color("ff4b45"), pulse)
	var row := panel_rect.position + Vector2(14, 24)
	_badge(row + Vector2(10, 0), heart)
	_symbol(row + Vector2(10, 0), false, Color.WHITE)
	var fill := minf(_health, _shown_health)
	var trail := maxf(_health, _shown_health)
	_bar(Rect2(row + Vector2(30, -8), Vector2(186, 16)), fill, trail, heart, Color("ffe2d6"))
	var number := "%d" % roundi(_health * 100.0)
	draw_string_outline(font, row + Vector2(224, 6), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 4, SHADOW)
	draw_string(font, row + Vector2(224, 6), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, IVORY)
	if _show_stamina:
		var lower := row + Vector2(0, 28)
		var tired := _stamina < 0.2
		var energy := ENERGY.lerp(Color("f08a4b"), 1.0 - smoothstep(0.05, 0.25, _stamina)) if tired else ENERGY
		_badge(lower + Vector2(10, 0), energy.darkened(0.15))
		_symbol(lower + Vector2(10, 0), true, Color.WHITE)
		_bar(Rect2(lower + Vector2(30, -5), Vector2(160, 10)), _shown_stamina, _shown_stamina, energy, energy)

func _badge(at: Vector2, tint: Color) -> void:
	draw_circle(at, 12.0, SHADOW, true)
	draw_circle(at, 10.5, tint, true)
	draw_arc(at, 10.5, 0.0, TAU, 24, Color(1, 1, 1, 0.25), 1.2, true)

func _bar(rect: Rect2, fill: float, trail: float, tint: Color, trail_tint: Color) -> void:
	var radius := int(rect.size.y * 0.5)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.02, 0.03, 0.03, 0.70)
	back.set_corner_radius_all(radius)
	back.border_color = Color(1, 1, 1, 0.10)
	back.set_border_width_all(1)
	draw_style_box(back, rect.grow(2.0))
	if trail > fill + 0.002:
		var ghost := StyleBoxFlat.new()
		ghost.bg_color = Color(trail_tint, 0.75)
		ghost.set_corner_radius_all(radius)
		draw_style_box(ghost, Rect2(rect.position, Vector2(maxf(rect.size.y, rect.size.x * clampf(trail, 0.0, 1.0)), rect.size.y)))
	if fill > 0.004:
		var width := maxf(rect.size.y, rect.size.x * clampf(fill, 0.0, 1.0))
		var body := StyleBoxFlat.new()
		body.bg_color = tint
		body.set_corner_radius_all(radius)
		draw_style_box(body, Rect2(rect.position, Vector2(width, rect.size.y)))
		var shine := StyleBoxFlat.new()
		shine.bg_color = Color(1, 1, 1, 0.22)
		shine.corner_radius_top_left = radius
		shine.corner_radius_top_right = radius
		draw_style_box(shine, Rect2(rect.position + Vector2(2, 1), Vector2(maxf(0.0, width - 4.0), rect.size.y * 0.42)))
	# Quarter ticks.
	for quarter in [0.25, 0.5, 0.75]:
		var x: float = rect.position.x + rect.size.x * quarter
		draw_line(Vector2(x, rect.position.y + 2), Vector2(x, rect.end.y - 2), Color(0, 0, 0, 0.28), 1.0)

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
