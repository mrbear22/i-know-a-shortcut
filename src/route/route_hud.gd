extends Control

signal resume_requested
signal settings_requested
signal return_requested
signal exit_requested

var _result_label: Label
var _rec_label: Label
var _moment_label: Label
var _moment_tween: Tween
var _leave_button: Button
var _pause_menu: Control

const IVORY: Color = Color("f5eee0")
const SHADOW: Color = Color(0.06,0.09,0.08,0.90)
const HEART: Color = Color("ed817c")
const ENERGY: Color = Color("ead18f")
var _lens_zoom: float = 0.0
var _interaction_progress: float = -1.0
var _interaction_tint: Color = ENERGY
var _health: float = 1.0
var _stamina: float = 1.0
var _shown_health: float = 1.0
var _shown_stamina: float = 1.0
var _show_stamina: bool = true
var _reticle: bool = false
var _target: bool = false
var _last_hints: Array = []
var _hints: HBoxContainer
var _activity: Label
var _camera_notice: String = ""
var _camera_notice_until: int = 0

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

func setup_overlay(layer: CanvasLayer, level_number: int, on_route: bool, host: bool) -> void:
	_result_label = UIK.label("", 20, Color("f4ede0"))
	_result_label.position = Vector2(26, 62)
	_result_label.hide()
	layer.add_child(_result_label)
	_rec_label = UIK.label("● REC", 17, Color("ed7869"), true)
	_rec_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_rec_label.offset_left = -94
	_rec_label.offset_top = 26
	_rec_label.hide()
	layer.add_child(_rec_label)
	_moment_label = UIK.label("", 26, UIK.GOLD, true)
	_moment_label.add_theme_font_override("font", UIK.display())
	_moment_label.add_theme_stylebox_override("normal", UIK.shard(UIK.DARK, UIK.GOLD, 2.0, 10.0, Vector2(22, 8)).with_shadow(Color(UIK.GOLD.darkened(0.45), 0.9)))
	_moment_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_moment_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_moment_label.offset_top = 92
	_moment_label.modulate.a = 0.0
	layer.add_child(_moment_label)
	_leave_button = Button.new()
	_leave_button.text = "Повернутися до табору"
	_leave_button.flat = true
	_leave_button.position = Vector2(20, 92)
	_leave_button.pressed.connect(return_requested.emit)
	_leave_button.hide()
	layer.add_child(_leave_button)
	# Esc menu: the expedition keeps running for the rest of the crew, so it is not a pause
	_pause_menu = Control.new()
	_pause_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.theme = UIK.theme()
	_pause_menu.hide()
	layer.add_child(_pause_menu)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.05, 0.04, 0.02, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)
	var card: PanelContainer = UIK.card()
	center.add_child(card)
	var menu: VBoxContainer = UIK.vbox(12)
	card.add_child(menu)
	var title: Label = UIK.label("Меню", 34, UIK.INK, true)
	title.add_theme_font_override("font", UIK.display())
	menu.add_child(title)
	var level_title: String = "Джунглі" if level_number == 1 else "Експедиція"
	menu.add_child(UIK.label("Рівень %d · %s" % [level_number, level_title], 18, UIK.MUTED))
	menu.add_child(UIK.button("Продовжити", resume_requested.emit, 320))
	menu.add_child(UIK.button("Налаштування", settings_requested.emit, 320))
	if host and on_route:
		var back: Button = UIK.button("Почати рівень заново" if level_number == 1 else "Повернутися до табору", return_requested.emit, 320)
		back.tooltip_text = "Завершує виїзд на полігон для всієї команди."
		menu.add_child(back)
	var leave: Button = UIK.button("Вийти в головне меню", exit_requested.emit, 320)
	if host:
		leave.tooltip_text = "Закриває гру для всієї команди."
	menu.add_child(leave)

func set_menu_open(open: bool) -> void:
	_pause_menu.visible = open

func menu_open() -> bool:
	return _pause_menu.visible

func set_recording(active: bool) -> void:
	_rec_label.visible = active

func set_result(message: String, show_result: bool, retry: bool) -> void:
	_result_label.text = message
	_result_label.visible = show_result
	_leave_button.text = "Повторити збереження" if retry else "Повернутися до табору"
	_leave_button.visible = show_result and not menu_open()

func show_moment(title: String, reward: int) -> void:
	_moment_label.text = "%s  +%s" % [title, UIK.money(reward)]
	if _moment_tween:
		_moment_tween.kill()
	_moment_label.modulate.a = 1.0
	_moment_tween = create_tween()
	_moment_tween.tween_interval(2.2)
	_moment_tween.tween_property(_moment_label, "modulate:a", 0.0, 0.5)

func show_camera_mode(mode: String) -> void:
	_camera_notice = "F5 · " + mode
	_camera_notice_until = Time.get_ticks_msec() + 2200
	queue_redraw()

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
		var row: HBoxContainer = HBoxContainer.new()
		row.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		_hints.add_child(row)
		var cap: Label = UIK.keycap(entry[0])
		cap.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(cap)
		var title: Label = UIK.label(entry[1],17,IVORY)
		title.mouse_filter = MOUSE_FILTER_IGNORE
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.add_theme_constant_override("outline_size",4)
		title.add_theme_color_override("font_outline_color",SHADOW)
		row.add_child(title)

func set_activity_status(message: String) -> void:
	if not _activity:
		if message.is_empty():
			return
		var center: CenterContainer = CenterContainer.new()
		center.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		center.offset_top = -240
		center.offset_bottom = -195
		_activity = UIK.label("", 18, IVORY, true)
		_activity.mouse_filter = MOUSE_FILTER_IGNORE
		_activity.add_theme_stylebox_override("normal", UIK.shard(UIK.DARK, UIK.GOLD, 1.5, 8.0, Vector2(16, 6)))
		center.add_child(_activity)
	_activity.text = message
	_activity.visible = not message.is_empty()

func set_interaction_progress(value: float, rescuing: bool = false) -> void:
	_interaction_progress = value
	_interaction_tint = HEART if rescuing else ENERGY.lerp(Color("f6ad63"), clampf(value, 0.0, 1.0))

func set_viewfinder(zoom: float) -> void:
	_lens_zoom = zoom
	queue_redraw()

## optic: 0 none, 1 binoculars, 2 rifle scope. `sights` draws a small aiming dot.
var _optic: int = 0
var _optic_zoom: float = 1.0
var _sights: bool = false

func set_optic(optic: int, zoom: float, sights: bool) -> void:
	if optic == _optic and is_equal_approx(zoom, _optic_zoom) and sights == _sights:
		return
	_optic = optic
	_optic_zoom = zoom
	_sights = sights
	if _optic_mask:
		_optic_mask.visible = optic != 0
	queue_redraw()

const OPTIC_SHADER: String = """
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
		var shader: Shader = Shader.new()
		shader.code = OPTIC_SHADER
		var material: ShaderMaterial = ShaderMaterial.new()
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
		var ink: Color = Color(0.02, 0.02, 0.02, 0.9)
		draw_line(center - Vector2(radius, 0.0), center - Vector2(12.0, 0.0), ink, 2.0, true)
		draw_line(center + Vector2(12.0, 0.0), center + Vector2(radius, 0.0), ink, 2.0, true)
		draw_line(center + Vector2(0.0, 12.0), center + Vector2(0.0, radius), ink, 2.0, true)
		draw_line(center - Vector2(0.0, radius), center - Vector2(0.0, 12.0), ink, 1.2, true)
		draw_circle(center, 1.6, Color("ff4a3a"), true)
	var font := ThemeDB.fallback_font
	var label := "%.1f×" % _optic_zoom + ("   Колесо · Зум" if _optic == 1 else "")
	var at: Vector2 = Vector2(center.x - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x * 0.5, center.y + radius - (64.0 if _optic == 1 else 34.0))
	draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, SHADOW)
	draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, IVORY)

func _viewfinder() -> void:
	var inset: Vector2 = Vector2(maxf(size.x*0.135,38.0),maxf(size.y*0.12,28.0))
	var bounds: Rect2 = Rect2(inset,size-inset*2.0)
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
	var at: Vector2 = Vector2(bounds.position.x+2.0,bounds.end.y-16.0)
	var zoom := "%.1f×" % _lens_zoom
	draw_string_outline(font,at,zoom,HORIZONTAL_ALIGNMENT_LEFT,-1,18,4,SHADOW)
	draw_string(font,at,zoom,HORIZONTAL_ALIGNMENT_LEFT,-1,18,IVORY)
	var wheel: String = "Колесо · Зум"
	var wheel_at: Vector2 = Vector2(bounds.end.x-font.get_string_size(wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x,at.y)
	draw_string_outline(font,wheel_at,wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14,4,SHADOW)
	draw_string(font,wheel_at,wheel,HORIZONTAL_ALIGNMENT_LEFT,-1,14,IVORY)

## Rounds in the gun in hand (-1 hides the counter); `reload` 0..1 while reloading, else -1.
var _ammo: int = -1
var _ammo_capacity: int = 0
var _ammo_reload: float = -1.0

func set_ammo(rounds: int, capacity: int, reload: float) -> void:
	if rounds == _ammo and capacity == _ammo_capacity and is_equal_approx(reload, _ammo_reload):
		return
	_ammo = rounds
	_ammo_capacity = capacity
	_ammo_reload = reload
	queue_redraw()

func _draw_ammo() -> void:
	var font := ThemeDB.fallback_font
	var corner: Vector2 = Vector2(size.x - 34.0, size.y - 40.0)
	var label := "Перезарядка…" if _ammo_reload >= 0.0 else "%d / %d" % [_ammo, _ammo_capacity]
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var at := corner - Vector2(width, 0.0)
	var tint := Color("ff6a4a") if _ammo == 0 and _ammo_reload < 0.0 else IVORY
	draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 5, SHADOW)
	draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, tint)
	# One pip per round, spent ones hollow.
	var pip: Vector2 = Vector2(corner.x - 10.0, corner.y - 40.0)
	for index in _ammo_capacity:
		var center := pip - Vector2(index * 14.0, 0.0)
		draw_circle(center, 5.5, SHADOW, true)
		if _ammo_reload < 0.0 and index < _ammo:
			draw_circle(center, 4.0, Color("f2c46b"), true)
		else:
			draw_arc(center, 4.0, 0.0, TAU, 12, Color(IVORY, 0.5), 1.2, true)
	if _ammo_reload >= 0.0:
		_meter(Vector2(corner.x - 150.0, corner.y + 14.0), 150, 4, clampf(_ammo_reload, 0.0, 1.0), ENERGY)

var _inventory: PackedStringArray = PackedStringArray()
var _inventory_kinds: PackedStringArray = PackedStringArray()
var _selected: int = 0
var _inventory_visible: bool = false
var _selected_tip_until: int = 0
## Smoothly animated highlight position (slot index) of the active slot.
var _selected_shown: float = 0.0

func set_inventory(items: PackedStringArray, selected: int, shown: bool, kinds := PackedStringArray()) -> void:
	if not _inventory.is_empty() and selected != _selected:
		_selected_tip_until = Time.get_ticks_msec() + 5000
	_inventory = items
	_selected = selected
	_inventory_visible = shown
	_inventory_kinds = kinds
	for item_kind in kinds:
		_request_icon(item_kind)

const SLOT: float = 74.0
const SLOT_GAP: float = 12.0

func _draw_inventory() -> void:
	var font := ThemeDB.fallback_font
	var count := _inventory.size()
	var width := count * SLOT + (count - 1) * SLOT_GAP
	var start: Vector2 = Vector2(size.x * 0.5 - width * 0.5, size.y - SLOT - 24.0)
	# A rough slab behind the slots, like a split plank.
	_slab(_shard(Rect2(start - Vector2(14, 12), Vector2(width + 28, SLOT + 24)), 11, 18.0), Color(0.05, 0.07, 0.06, 0.42), false)
	for index in count:
		var active := index == _selected
		var lift := 7.0 * clampf(1.0 - absf(_selected_shown - index), 0.0, 1.0)
		var rect: Rect2 = Rect2(start + Vector2(index * (SLOT + SLOT_GAP), -lift), Vector2(SLOT, SLOT))
		var outline: PackedVector2Array = _shard(rect, 31 + index * 7, 21.0)
		if active:
			# A hard gold shadow offset down-right instead of a soft glow.
			var offset: PackedVector2Array = PackedVector2Array()
			for point in outline:
				offset.append(point + Vector2(4, 4))
			draw_colored_polygon(offset, Color(ENERGY.darkened(0.45), 0.9))
		_slab(outline, Color(0.17, 0.21, 0.15, 0.92) if active else Color(0.09, 0.12, 0.10, 0.74), true)
		_edge(outline, ENERGY if active else Color(IVORY, 0.30), 3.0 if active else 1.5)
		var item_kind: String = _inventory_kinds[index] if index < _inventory_kinds.size() else ""
		var icon: Texture2D = _icons.get(item_kind)
		if icon:
			draw_texture_rect(icon, rect.grow(-1.0), false)
		elif not _inventory[index].is_empty():
			draw_string(font, rect.position + Vector2(7, rect.size.y * 0.58), _inventory[index], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 14, 12, IVORY)
		# Number on a chipped triangle in the corner.
		var tip := rect.position + Vector2(-3, -3)
		var badge: PackedVector2Array = PackedVector2Array([tip, tip + Vector2(27, 2), tip + Vector2(23, 9), tip + Vector2(3, 25)])
		draw_colored_polygon(badge, ENERGY if active else Color(0.03, 0.05, 0.04, 0.92))
		_edge(badge, Color(0, 0, 0, 0.55), 1.2)
		draw_string(font, tip + Vector2(5, 16), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("29251d") if active else IVORY)
	# Name of what is in the hands on a torn tag above the slots.
	if Time.get_ticks_msec() >= _selected_tip_until:
		return
	var label: String = _inventory[_selected] if _selected < count else ""
	if label.is_empty():
		label = "Порожні руки"
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	var tag: Rect2 = Rect2(Vector2(size.x * 0.5 - text_size.x * 0.5 - 16, start.y - 48), Vector2(text_size.x + 32, 28))
	_slab(_shard(tag, 5, 11.0), Color(0.05, 0.07, 0.06, 0.78), true)
	draw_string(font, tag.position + Vector2(16, 20), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, IVORY)

# ---------------------------------------------------------------- faceted shapes
## The HUD follows the game's low-poly look: chipped, slightly uneven corners and flat
## facets instead of rounded boxes. Shapes are seeded so they stay put between frames.
func _shard(rect: Rect2, seed_value: int, chip: float) -> PackedVector2Array:
	return ShardStyle.outline(rect, seed_value, chip)

## Fill a shard with two flat facets: lighter upper-left, darker lower-right, split along
## a diagonal through the shape, as on the low-poly rocks and leaves.
func _slab(points: PackedVector2Array, tint: Color, faceted: bool) -> void:
	ShardStyle.paint(get_canvas_item(), points, tint, faceted)

func _edge(points: PackedVector2Array, tint: Color, width: float) -> void:
	ShardStyle.trace(get_canvas_item(), points, tint, width)

# ---------------------------------------------------------------- item icons
## Each item kind is rendered once in a small off-screen studio and kept as a texture.
var _icons: Dictionary = {}
var _icon_queue: Array = []
var _studio: SubViewport
var _studio_model: Node3D
var _studio_wait: int = 0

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
		var pivot: Node3D = Node3D.new()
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
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_CLEAR_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.75
	_studio.add_child(world)
	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation = Vector3(-0.8, 0.5, 0.0)
	key.light_energy = 1.2
	_studio.add_child(key)
	var camera: Camera3D = Camera3D.new()
	camera.name = "Camera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0, 0, 3)
	camera.current = true
	_studio.add_child(camera)

func _draw() -> void:
	if Time.get_ticks_msec() < _camera_notice_until:
		var font := ThemeDB.fallback_font
		var width: float = font.get_string_size(_camera_notice, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var at: Vector2 = Vector2((size.x - width) * 0.5, 104.0)
		draw_string_outline(font, at, _camera_notice, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, SHADOW)
		draw_string(font, at, _camera_notice, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, IVORY)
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

## Health and stamina on a chipped slab at the bottom left. Bars are slanted strips with a
## hard diagonal end; lost health stays as a pale trail that drains after the hit.
func _draw_status() -> void:
	var font := ThemeDB.fallback_font
	var tall := 76.0 if _show_stamina else 50.0
	var panel: Rect2 = Rect2(Vector2(22, size.y - tall - 22.0), Vector2(296, tall))
	_slab(_shard(panel, 77, 20.0), Color(0.05, 0.07, 0.06, 0.62), true)
	var low := _health < 0.3
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009) if low else 0.0
	var heart := HEART.lerp(Color("ff4b45"), pulse)
	var row := panel.position + Vector2(16, 25)
	_gem(row + Vector2(10, 0), heart, 3)
	_symbol(row + Vector2(10, 0), false, Color.WHITE)
	_bar(Rect2(row + Vector2(30, -8), Vector2(192, 17)), minf(_health, _shown_health), maxf(_health, _shown_health), heart, Color("ffe2d6"))
	var number := "%d" % roundi(_health * 100.0)
	draw_string_outline(font, row + Vector2(234, 7), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 4, SHADOW)
	draw_string(font, row + Vector2(234, 7), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, IVORY)
	if _show_stamina:
		var lower := row + Vector2(0, 29)
		var energy := ENERGY.lerp(Color("f08a4b"), 1.0 - smoothstep(0.05, 0.25, _stamina))
		_gem(lower + Vector2(10, 0), energy.darkened(0.12), 9)
		_symbol(lower + Vector2(10, 0), true, Color.WHITE)
		_bar(Rect2(lower + Vector2(30, -5), Vector2(166, 10)), _shown_stamina, _shown_stamina, energy, energy)

## An uneven faceted gem for the heart and bolt symbols.
func _gem(at: Vector2, tint: Color, seed_value: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var points: PackedVector2Array = PackedVector2Array()
	for k in 6:
		var angle := TAU * k / 6.0 + 0.3 + rng.randf_range(-0.18, 0.18)
		points.append(at + Vector2(cos(angle), sin(angle)) * rng.randf_range(11.0, 13.5))
	draw_colored_polygon(points, SHADOW)
	var inner: PackedVector2Array = PackedVector2Array()
	for point in points:
		inner.append(at + (point - at) * 0.84)
	draw_colored_polygon(inner, tint)
	draw_colored_polygon(PackedVector2Array([inner[3], inner[4], inner[5], at]), Color(1, 1, 1, 0.16))
	draw_colored_polygon(PackedVector2Array([inner[0], inner[1], at]), Color(0, 0, 0, 0.18))

## A slanted strip: every end is cut on the same diagonal, the fill ends in a hard edge.
func _bar(rect: Rect2, fill: float, trail: float, tint: Color, trail_tint: Color) -> void:
	var slant := rect.size.y * 0.55
	var strip := func(from: float, to: float, grow: float) -> PackedVector2Array:
		var left := rect.position.x + rect.size.x * from - grow
		var right := rect.position.x + rect.size.x * to + grow
		var top := rect.position.y - grow
		var bottom := rect.end.y + grow
		return PackedVector2Array([Vector2(left + slant, top), Vector2(right + slant, top), Vector2(right, bottom), Vector2(left, bottom)])
	draw_colored_polygon(strip.call(0.0, 1.0, 2.5), Color(0.02, 0.03, 0.03, 0.82))
	if trail > fill + 0.002:
		draw_colored_polygon(strip.call(0.0, clampf(trail, 0.0, 1.0), 0.0), Color(trail_tint, 0.7))
	if fill > 0.004:
		var body: PackedVector2Array = strip.call(0.0, clampf(fill, 0.0, 1.0), 0.0)
		draw_colored_polygon(body, tint)
		# Upper facet catches the light.
		var mid := rect.position.y + rect.size.y * 0.45
		var shade: PackedVector2Array = PackedVector2Array([body[0], body[1], Vector2(body[1].x - slant * 0.55, mid), Vector2(body[0].x - slant * 0.55, mid)])
		draw_colored_polygon(shade, Color(1, 1, 1, 0.20))
	# Notches every quarter.
	for quarter in [0.25, 0.5, 0.75]:
		var x: float = rect.position.x + rect.size.x * quarter
		draw_line(Vector2(x + slant, rect.position.y), Vector2(x, rect.end.y), Color(0, 0, 0, 0.35), 1.5)

func _meter(at: Vector2, length: float, width: float, amount: float, tint: Color) -> void:
	draw_line(at,at+Vector2(length,0),SHADOW,width+4.0,true)
	draw_line(at,at+Vector2(length,0),Color(0.52,0.54,0.49,0.47),width,true)
	if amount > 0.005:
		draw_line(at,at+Vector2(length * clampf(amount,0.0,1.0),0),tint,width,true)

func _symbol(at: Vector2, bolt: bool, tint: Color) -> void:
	var points: PackedVector2Array = PackedVector2Array()
	if bolt:
		points = PackedVector2Array([at+Vector2(1,-8),at+Vector2(-5,1),at+Vector2(-0.5,1),at+Vector2(-2,8),at+Vector2(6,-2),at+Vector2(1,-2)])
	else:
		points = PackedVector2Array([at+Vector2(-7,-4),at+Vector2(-3,-6),at+Vector2(0,-3),at+Vector2(3,-6),at+Vector2(7,-4),at+Vector2(7,0),at+Vector2(0,7),at+Vector2(-7,0)])
	draw_colored_polygon(points,tint)
	points.append(points[0])
	draw_polyline(points,SHADOW,1.3,true)
