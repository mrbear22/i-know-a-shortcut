extends Control
## Minimal HUD. Almost everything is custom-drawn, no panels:
## health + stamina pills, dot crosshair, key-cap prompt, jeep marker on Tab,
## tiny toasts, world markers (pings/tags), camcorder viewfinder that shakes with the camera,
## binoculars mask, hold-M map, extraction countdown, cutscene subtitles/letterbox/title.

const WHITE := Color(1, 1, 1, 0.95)
const SHADOW := Color(0, 0, 0, 0.45)
const HEALTH := Color("ff6b5b")
const STAMINA := Color("ffd36b")
const OK := Color("8fe388")

var canvas: Control
var sub_l: Label
var bars: Array = []
var map_panel: Control
var map_tex: TextureRect

var objectives := {}
var markers := []
var toasts := []           # [{text, t}]
var fb := {}
var fb_t := 0.0
var _sub_t := 0.0
var _title := ["", ""]
var _title_t := 0.0
var _rec_t := 0.0
var _level_kind := ""
var _extract := -1
var _flash := 0.0
var _hint := ""
var _hint_t := 0.0
var _last_held := ""
var _hp_shown := 3.0
var _letterbox := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UIK.theme()
	canvas = Control.new()
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_draw_hud)
	add_child(canvas)
	for k in 2:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if k == 0 else Control.PRESET_BOTTOM_WIDE)
		bar.grow_vertical = Control.GROW_DIRECTION_END if k == 0 else Control.GROW_DIRECTION_BEGIN
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bar)
		bars.append(bar)
	sub_l = UIK.label("", 26, Color("fffbe8"))
	sub_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	UIK.at(sub_l, Vector2(-560, -130), Vector2(1120, 100))
	sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sub_l.add_theme_constant_override("outline_size", 8)
	sub_l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	sub_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sub_l)
	map_panel = Control.new()
	map_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_panel.visible = false
	map_tex = TextureRect.new()
	map_tex.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	UIK.at(map_tex, Vector2(-330, -330), Vector2(660, 660))
	map_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_tex.draw.connect(_draw_map_markers)
	map_panel.add_child(map_tex)
	add_child(map_panel)

# ------------------------------------------------------------------ API (used by the rest of the game)
func on_level_loaded(kind: String) -> void:
	_level_kind = kind
	markers.clear()
	objectives = {}
	_extract = -1
	map_tex.texture = null
	if kind == "expedition":
		var lv = get_node("/root/Main").level
		map_tex.texture = ImageTexture.create_from_image(MapBuilder.map_image(lv.map))

func refresh() -> void:
	pass

func toast(text: String) -> void:
	toasts.append({"text": text, "t": 4.5})
	while toasts.size() > 3:
		toasts.pop_front()

func set_objectives(o: Dictionary) -> void:
	objectives = o

func viewfinder_feedback(cam_id: int, f: Dictionary) -> void:
	fb = f
	fb["cam"] = cam_id
	fb_t = 0.6

func add_marker(entity_id: int, pos: Vector3, label: String, dur: float) -> void:
	markers.append({"id": entity_id, "pos": pos, "label": label, "t": dur})

func set_extract(n: int) -> void:
	_extract = n

func subtitle(text: String, dur: float) -> void:
	sub_l.text = text
	_sub_t = dur

func letterbox(on: bool) -> void:
	_letterbox = on
	for b in bars:
		create_tween().tween_property(b, "custom_minimum_size:y", 95.0 if on else 0.0, 0.5)

func title_card(title: String, sub: String) -> void:
	_title = [title, sub]
	_title_t = 4.5

func flash_damage() -> void:
	_flash = 1.0

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 1.6)
	_sub_t -= delta
	if _sub_t <= 0.0:
		sub_l.text = ""
	_title_t -= delta
	_hint_t -= delta
	fb_t -= delta
	if fb_t <= 0.0:
		fb = {}
	for m in markers:
		m["t"] -= delta
	markers = markers.filter(func(m): return m["t"] > 0.0)
	for t in toasts:
		t["t"] -= delta
	toasts = toasts.filter(func(t): return t["t"] > 0.0)
	var main := get_node("/root/Main")
	var blocking: bool = main.ui_blocking()
	map_panel.visible = Input.is_action_pressed("map") and _level_kind == "expedition" and not blocking
	if map_panel.visible:
		map_tex.queue_redraw()
	var me = Sync.local_player()
	if me:
		var ht: String = me.held_type()
		if ht != _last_held:
			_last_held = ht
			_hint = _item_hint(ht)
			_hint_t = 3.5 if _hint != "" else 0.0
		if _rec_running(me):
			_rec_t += delta
		else:
			_rec_t = 0.0
		_hp_shown = lerpf(_hp_shown, float(me.hearts), 1.0 - exp(-delta * 8.0))
	canvas.queue_redraw()

func _rec_running(me: Node) -> bool:
	var c := _view_cam_item(me)
	return c != null and c.net_props.get("rec", false)

func _view_cam_item(me: Node) -> Node:
	if me.operating:
		var tri := Sync.get_e(me.operating)
		return Sync.get_e(int(tri.net_props.get("cam", 0))) if tri else null
	var it = me.held_item()
	if me.aiming and it and it.is_camera():
		return it
	return null

func _item_hint(t: String) -> String:
	match Content.definition("item", t).get("use", ""):
		"camera": return "Затисни ЛКМ — запис"
		"mic": return "Затисни ЛКМ — запис звуку"
		"binoculars": return "ПКМ — дивитись   ЛКМ — позначити"
		"tape": return "E на камері — вставити"
		"tripod": return "G — поставити"
		"bait": return "Q — кинути"
		"horn": return "ЛКМ — гудок"
		"medkit": return "ЛКМ — лікувати"
	return ""

# ------------------------------------------------------------------ drawing
func _txt(pos: Vector2, s: String, size: int, col := WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, font: Font = null) -> void:
	var f := font if font else UIK.font(true)
	canvas.draw_string(f, pos + Vector2(1.5, 1.5), s, align, w, size, Color(0, 0, 0, 0.5 * col.a))
	canvas.draw_string(f, pos, s, align, w, size, col)

func _pill(r: Rect2, frac: float, col: Color) -> void:
	var rad := r.size.y * 0.5
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.32)
	bg.set_corner_radius_all(int(rad))
	canvas.draw_style_box(bg, r)
	if frac > 0.01:
		var fg := StyleBoxFlat.new()
		fg.bg_color = col
		fg.set_corner_radius_all(int(rad))
		canvas.draw_style_box(fg, Rect2(r.position, Vector2(maxf(r.size.y, r.size.x * clampf(frac, 0.0, 1.0)), r.size.y)))

func _draw_hud() -> void:
	var s := canvas.size
	var main := get_node("/root/Main")
	if _flash > 0.0:
		canvas.draw_rect(Rect2(Vector2.ZERO, s), Color(0.9, 0.1, 0.05, _flash * 0.35))
	if _title_t > 0.0:
		var a := clampf(_title_t, 0.0, 1.0)
		_txt(Vector2(0, s.y * 0.3), _title[0], 54, Color(1, 0.97, 0.88, a), HORIZONTAL_ALIGNMENT_CENTER, s.x, UIK.display())
		_txt(Vector2(0, s.y * 0.3 + 44), _title[1], 20, Color(1, 0.85, 0.45, a), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	if _level_kind == "lobby" and not main.ui_blocking():
		_txt(Vector2(s.x - 340, 40), "%s   %d підп." % [UIK.money(int(Game.state.get("money", 0))), int(Game.state.get("fans", 0))], 22, WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 310, UIK.display())
	# toasts: small, top centre, no boxes
	for i in toasts.size():
		var t: Dictionary = toasts[i]
		_txt(Vector2(0, 46 + i * 26), t["text"], 17, Color(1, 1, 1, clampf(t["t"], 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	if _extract >= 0:
		_txt(Vector2(0, 150), "ДЖИП ЧЕРЕЗ %d" % _extract, 40, STAMINA, HORIZONTAL_ALIGNMENT_CENTER, s.x, UIK.display())
	var me = Sync.local_player()
	if me == null or main.ui_blocking() or _letterbox:
		return
	var vcam := _view_cam_item(me)
	var it = me.held_item()
	var bino: bool = me.aiming and it != null and it.def.get("use") == "binoculars"
	if vcam:
		_draw_viewfinder(vcam, me, s)
	elif bino:
		_draw_bino(s)
	else:
		canvas.draw_circle(s * 0.5, 2.6, Color(1, 1, 1, 0.9))
	_draw_markers(me, s)
	# contract: one quiet line (+ check when the situation is on tape); Tab shows the description
	if objectives.has("contract") and objectives["contract"]["name"] != "" and not vcam and not bino:
		var c: Dictionary = objectives["contract"]
		_txt(Vector2(28, 44), ("✓ " if c["done"] else "") + c["name"], 18, OK if c["done"] else Color(1, 0.9, 0.6, 0.9))
		if Input.is_action_pressed("objectives"):
			_txt(Vector2(28, 68), c["desc"], 15, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_LEFT, 460)
	# health + stamina pills
	var base := Vector2(28, s.y - 58)
	for k in 3:
		var fill := clampf(_hp_shown - k, 0.0, 1.0)
		_pill(Rect2(base + Vector2(k * 62, 0), Vector2(56, 12)), fill, HEALTH)
	var st: float = me.stamina
	if st < 0.995 or Input.is_action_pressed("sprint"):
		_pill(Rect2(base + Vector2(0, 20), Vector2(180, 6)), st, STAMINA if not me.exhausted else Color(1, 0.6, 0.4))
	# prompt: key cap + short text
	var pr: String = me.prompt()
	if pr != "":
		_draw_prompt(pr, Vector2(s.x * 0.5, s.y * 0.5 + 60))
	elif _hint_t > 0.0 and not vcam:
		_txt(Vector2(0, s.y - 70), _hint, 16, Color(1, 1, 1, clampf(_hint_t, 0.0, 0.85)), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	# held camera: tiny tape pill only
	if it and it.is_camera() and not vcam:
		var tape := float(it.net_props.get("tape", 0.0))
		var tt: String = it.net_props.get("tape_type", "")
		var full := float(Content.definition("item", tt)["tape"]) if tt != "" else 150.0
		var r := Rect2(Vector2(s.x - 208, s.y - 52), Vector2(180, 8))
		_pill(r, tape / full, Color("ff8a5b") if it.net_props.get("rec", false) else Color(1, 1, 1, 0.8))
		_txt(Vector2(s.x - 208, s.y - 60), ("● REC  " if it.net_props.get("rec", false) else "") + "%d:%02d" % [int(tape) / 60, int(tape) % 60], 15, WHITE)

func _draw_prompt(pr: String, c: Vector2) -> void:
	var key := ""
	var text := pr
	if pr.begins_with("["):
		var e := pr.find("]")
		key = pr.substr(1, e - 1)
		text = pr.substr(e + 1).strip_edges()
	var f := UIK.font(true)
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var kw := maxf(30.0, f.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 16.0) if key != "" else 0.0
	var x := c.x - (tw + kw + 10.0) * 0.5
	if key != "":
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.92)
		sb.set_corner_radius_all(7)
		canvas.draw_style_box(sb, Rect2(Vector2(x, c.y - 22), Vector2(kw, 30)))
		canvas.draw_string(f, Vector2(x, c.y - 1), key, HORIZONTAL_ALIGNMENT_CENTER, kw, 16, Color("2b2118"))
		x += kw + 10.0
	_txt(Vector2(x, c.y), text, 18, WHITE)

func _draw_markers(me: Node, s: Vector2) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var pts := []
	for m in markers:
		var p: Vector3 = m["pos"]
		if m["id"] != 0:
			var e := Sync.get_e(m["id"])
			if e == null:
				continue
			p = e.global_position + Vector3(0, 2.2, 0)
		pts.append([p, m["label"], Color("ff8a5b")])
	if _level_kind == "expedition":   # a camera nobody is holding is always marked
		for it in get_tree().get_nodes_in_group("items"):
			var h = it.holder() if it.is_camera() else null
			if it.is_camera() and it.mount_id() == 0 and (h == null or h.kind != "player") and it.global_position.distance_to(me.global_position) > 3.0:
				pts.append([it.global_position + Vector3(0, 0.6, 0), "Камера", Color("ff8a5b")])
	if Input.is_action_pressed("objectives") or _extract >= 0:
		if objectives.has("jeep"):
			pts.append([objectives["jeep"] + Vector3(0, 2, 0), "Джип", STAMINA])
	for p in pts:
		if cam.is_position_behind(p[0]):
			continue
		var sp := cam.unproject_position(p[0])
		sp = sp.clamp(Vector2(30, 30), s - Vector2(30, 30))
		var d := int(me.global_position.distance_to(p[0]))
		var col: Color = p[2]
		canvas.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -7), sp + Vector2(6, 0), sp + Vector2(0, 7), sp + Vector2(-6, 0)]), col)
		_txt(sp + Vector2(-80, 24), "%s  %dм" % [String(p[1]).left(24), d], 13, col, HORIZONTAL_ALIGNMENT_CENTER, 160)

func _draw_viewfinder(cam: Node, me: Node, s: Vector2) -> void:
	var off: Vector2 = me.vf_shake * 1.0
	var m := 46.0
	var l := 46.0
	var c := Color(1, 1, 1, 0.85)
	for corner in [Vector2(m, m), Vector2(s.x - m, m), Vector2(m, s.y - m), Vector2(s.x - m, s.y - m)]:
		var p: Vector2 = corner + off
		var dx := l if corner.x < s.x * 0.5 else -l
		var dy := l if corner.y < s.y * 0.5 else -l
		canvas.draw_line(p, p + Vector2(dx, 0), c, 3)
		canvas.draw_line(p, p + Vector2(0, dy), c, 3)
	var ctr := s * 0.5 + off
	canvas.draw_line(ctr - Vector2(12, 0), ctr + Vector2(12, 0), Color(1, 1, 1, 0.6), 1.5)
	canvas.draw_line(ctr - Vector2(0, 12), ctr + Vector2(0, 12), Color(1, 1, 1, 0.6), 1.5)
	var rec: bool = cam.net_props.get("rec", false)
	var tape := float(cam.net_props.get("tape", 0.0))
	if rec:
		if fmod(_rec_t, 1.0) < 0.65:
			canvas.draw_circle(Vector2(m + 26, m + 28) + off, 8, Color("ff3b30"))
		_txt(Vector2(m + 42, m + 36) + off, "%02d:%02d" % [int(_rec_t) / 60, int(_rec_t) % 60], 22, WHITE)
	else:
		_txt(Vector2(m + 20, m + 36) + off, "STBY" if tape > 0.0 else "НЕМАЄ КАСЕТИ", 20, WHITE if tape > 0.0 else Color("ff8a5b"))
	_txt(Vector2(s.x - m - 220, m + 36) + off, "%d:%02d   %.1fx" % [int(tape) / 60, int(tape) % 60, float(cam.net_props.get("zoom", 1.0))], 18, WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 200)

func _draw_bino(s: Vector2) -> void:
	var r := s.y * 0.42
	var c1 := Vector2(s.x * 0.5 - r * 0.72, s.y * 0.5)
	var c2 := Vector2(s.x * 0.5 + r * 0.72, s.y * 0.5)
	canvas.draw_rect(Rect2(0, 0, s.x, s.y * 0.5 - r), Color.BLACK)
	canvas.draw_rect(Rect2(0, s.y * 0.5 + r, s.x, s.y * 0.5 - r), Color.BLACK)
	canvas.draw_rect(Rect2(0, 0, c1.x - r, s.y), Color.BLACK)
	canvas.draw_rect(Rect2(c2.x + r, 0, s.x - c2.x - r, s.y), Color.BLACK)
	for c in [c1, c2]:
		canvas.draw_arc(c, r + 30, 0, TAU, 72, Color.BLACK, 60)
	canvas.draw_circle(s * 0.5, 3, Color(1, 1, 1, 0.8))

func _draw_map_markers() -> void:
	var lv = get_node("/root/Main").level
	if lv == null or not ("map" in lv) or lv.map == null:
		return
	var m: MapData = lv.map
	var sz := map_tex.size
	var f := UIK.font(true)
	var names := {"ruins": "Руїни", "tower": "Вежа", "grove": "Гай", "territory": "Казуар", "crash": "Аварія", "meadow": "Галявина", "camp": "Табір"}
	for p in m.pois:
		if not names.has(p["type"]):
			continue
		var v := Vector2((p["pos"].x / (m.half * 2.0) + 0.5) * sz.x, (p["pos"].z / (m.half * 2.0) + 0.5) * sz.y)
		map_tex.draw_circle(v, 4, Color(0.1, 0.1, 0.1, 0.8))
		map_tex.draw_string(f, v + Vector2(7, 5), names[p["type"]], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	for pl in Sync.players():
		var v := Vector2((pl.global_position.x / (m.half * 2.0) + 0.5) * sz.x, (pl.global_position.z / (m.half * 2.0) + 0.5) * sz.y)
		map_tex.draw_circle(v, 6, STAMINA if pl == Sync.local_player() else Color("8fd3ff"))
