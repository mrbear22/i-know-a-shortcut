extends Node3D
## Research HQ: a small cosy room with the gear shop, wardrobe mirror, expedition board,
## encyclopedia shelf and the TV that plays expedition documentaries for everyone.

var map: MapData = null
var input_locked := false
var tv: DocuPlayer
var tv_screen: MeshInstance3D
var tv_idle: Label3D
var tv_sub: Label3D
var tv_now := ""
var _pending_tv := -999

func main() -> Node:
	return get_node("/root/Main")

func setup(_p: Dictionary) -> void:
	MapBuilder.environment(self, -55.0)
	var ents := Node3D.new()
	ents.name = "Entities"
	add_child(ents)
	_build_room()
	tv = DocuPlayer.new()
	add_child(tv)
	tv.subtitle.connect(_on_tv_sub)
	tv.finished.connect(_tv_finished)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = tv.texture()
	tv_screen.material_override = mat
	tv_screen.visible = false
	Game.docu_received.connect(_on_docu)
	Game.state_changed.connect(_refresh_idle)
	_refresh_idle()

func _build_room() -> void:
	var st := MK.begin()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	var wood := Color("b7834f")
	var wall := Color("e9dcc0")
	var trim := Color("7a5236")
	# outside ground
	_box(st, body, Transform3D(Basis(), Vector3(0, -0.6, 0)), Vector3(160, 1.0, 160), Color("6aa84f"))
	# floor planks
	for k in 16:
		_box(st, body, Transform3D(Basis(), Vector3(-11.25 + k * 1.5, 0.0, 0)), Vector3(1.48, 0.2, 17), wood.darkened((k % 3) * 0.06), k == 0)
	_box(st, body, Transform3D(Basis(), Vector3(0, -0.05, 0)), Vector3(24, 0.1, 17), wood, true)
	# walls (front has a door gap)
	_box(st, body, Transform3D(Basis(), Vector3(0, 2.1, -8.5)), Vector3(24, 4.2, 0.4), wall)
	_box(st, body, Transform3D(Basis(), Vector3(-12, 2.1, 0)), Vector3(0.4, 4.2, 17), wall)
	_box(st, body, Transform3D(Basis(), Vector3(12, 2.1, 0)), Vector3(0.4, 4.2, 17), wall)
	_box(st, body, Transform3D(Basis(), Vector3(-7.25, 2.1, 8.5)), Vector3(9.5, 4.2, 0.4), wall)
	_box(st, body, Transform3D(Basis(), Vector3(7.25, 2.1, 8.5)), Vector3(9.5, 4.2, 0.4), wall)
	_box(st, body, Transform3D(Basis(), Vector3(0, 3.8, 8.5)), Vector3(5, 0.8, 0.4), wall)
	for z in [-8.25, 8.25]:
		_box(st, body, Transform3D(Basis(), Vector3(0, 0.15, z)), Vector3(24, 0.3, 0.12), trim, false)
	# windows
	for x in [-7.0, 7.0]:
		_box(st, body, Transform3D(Basis(), Vector3(x, 2.4, -8.28)), Vector3(3.0, 1.6, 0.05), Color("9fd3ee"), false)
		_box(st, body, Transform3D(Basis(), Vector3(x, 2.4, -8.26)), Vector3(3.2, 0.12, 0.08), trim, false)
	for z in [-3.0, 3.0]:
		_box(st, body, Transform3D(Basis(), Vector3(-11.78, 2.4, z)), Vector3(0.05, 1.6, 3.0), Color("9fd3ee"), false)
		_box(st, body, Transform3D(Basis(), Vector3(11.78, 2.4, z)), Vector3(0.05, 1.6, 3.0), Color("9fd3ee"), false)
	# roof beams
	for k in 5:
		_box(st, body, Transform3D(Basis(), Vector3(0, 4.3, -6.8 + k * 3.4)), Vector3(24.4, 0.3, 0.3), trim, false)
	# rug
	_box(st, body, Transform3D(Basis(), Vector3(0, 0.11, -2.5)), Vector3(7, 0.02, 4.5), Color("c0461f"), false)
	_box(st, body, Transform3D(Basis(), Vector3(0, 0.12, -2.5)), Vector3(6.2, 0.02, 3.7), Color("e8b230"), false)
	# TV wall
	_box(st, body, Transform3D(Basis(), Vector3(0, 2.35, -8.15)), Vector3(4.8, 2.9, 0.3), Color("25262b"))
	_box(st, body, Transform3D(Basis(), Vector3(0, 0.45, -7.7)), Vector3(4.0, 0.9, 0.8), trim)
	# couch
	_box(st, body, Transform3D(Basis(), Vector3(0, 0.35, -0.6)), Vector3(4.2, 0.7, 1.1), Color("4f7a3a"))
	_box(st, body, Transform3D(Basis(), Vector3(0, 0.95, -0.1)), Vector3(4.2, 0.9, 0.3), Color("456a33"))
	for x in [-2.0, 2.0]:
		_box(st, body, Transform3D(Basis(), Vector3(x, 0.6, -0.6)), Vector3(0.3, 0.9, 1.1), Color("456a33"))
	# shop counter + shelves (left)
	_box(st, body, Transform3D(Basis(), Vector3(-9.0, 0.55, -3.0)), Vector3(1.2, 1.1, 4.5), trim)
	_box(st, body, Transform3D(Basis(), Vector3(-9.0, 1.12, -3.0)), Vector3(1.4, 0.08, 4.7), wood)
	for y in [1.0, 2.0, 3.0]:
		_box(st, body, Transform3D(Basis(), Vector3(-11.5, y, -3.0)), Vector3(0.6, 0.08, 4.5), wood, false)
	# bookshelf (encyclopedia)
	_box(st, body, Transform3D(Basis(), Vector3(-11.3, 1.4, 4.0)), Vector3(0.7, 2.8, 3.0), trim)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for y in [0.6, 1.3, 2.0, 2.6]:
		var z := 2.7
		while z < 5.2:
			var w := rng.randf_range(0.12, 0.22)
			_box(st, body, Transform3D(Basis(), Vector3(-10.95, y + 0.25, z)), Vector3(0.35, rng.randf_range(0.4, 0.5), w), Color.from_hsv(rng.randf(), 0.5, 0.7), false)
			z += w + 0.02
	# expedition board (right)
	_box(st, body, Transform3D(Basis(), Vector3(11.7, 2.0, 3.5)), Vector3(0.15, 2.0, 3.4), Color("c89a5a"))
	_box(st, body, Transform3D(Basis(), Vector3(11.6, 2.1, 3.0)), Vector3(0.05, 1.2, 1.6), Color("6aa84f"), false)
	for k in 3:
		_box(st, body, Transform3D(Basis(), Vector3(11.6, 1.6 + k * 0.45, 4.5)), Vector3(0.05, 0.35, 0.6), Color("f4f0e6"), false)
	# wardrobe mirror (right, back)
	_box(st, body, Transform3D(Basis(), Vector3(11.6, 1.6, -3.0)), Vector3(0.2, 3.0, 1.8), trim)
	_box(st, body, Transform3D(Basis(), Vector3(11.48, 1.6, -3.0)), Vector3(0.04, 2.6, 1.5), Color("c8dde8"), false)
	_box(st, body, Transform3D(Basis(), Vector3(10.5, 0.9, -5.2)), Vector3(0.1, 1.8, 0.1), trim)
	var mi := MeshInstance3D.new()
	mi.mesh = MK.commit(st, MK.vc_mat(0.0, false))
	add_child(mi)
	# hats on the hat stand
	for k in (0 if PlayerModel.has_glb() else 3):
		var hl: String = ["ranger", "bucket", "cap"][k]
		var pm := PlayerModel.new({"hat": hl})
		var hat: Node3D = pm.head.get_node("Hat")
		hat.get_parent().remove_child(hat)
		hat.position = Vector3(10.5 + (k - 1) * 0.25, 1.85 + k * 0.05, -5.2)
		hat.rotation.y = k
		add_child(hat)
		pm.free()
	# shelf items
	var shelf := ["camera", "tripod", "mic", "binoculars", "banana", "medkit", "airhorn", "camera_pro"]
	for k in shelf.size():
		var m: Node3D = ItemModels.build(shelf[k])[0]
		m.position = Vector3(-11.4, 1.1 + (k / 3) * 1.0, -4.5 + (k % 3) * 1.4)
		m.rotation.y = PI * 0.5
		if shelf[k] == "tripod":
			m.scale = Vector3.ONE * 0.6
		add_child(m)
	# outside: jeep + palms
	var camp_rng := RandomNumberGenerator.new()
	camp_rng.seed = 4
	for k in 14:
		var a := TAU * k / 14.0
		var mm := MeshInstance3D.new()
		mm.mesh = Decor.build("palm" if k % 2 == 0 else "tree_big", camp_rng)
		mm.position = Vector3(cos(a) * 26.0, -0.1, sin(a) * 22.0)
		add_child(mm)
	var jeep := Decor.camp(camp_rng, true)
	jeep.position = Vector3(-4.5, 0, 14.0)
	add_child(jeep)
	# lights
	for p in [Vector3(-6, 3.6, -2), Vector3(6, 3.6, -2), Vector3(0, 3.6, 4)]:
		var l := OmniLight3D.new()
		l.position = p
		l.light_color = Color("ffd9a0")
		l.light_energy = 1.6
		l.omni_range = 11.0
		add_child(l)
	# TV screen + labels
	tv_screen = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(4.4, 2.475)
	tv_screen.mesh = q
	tv_screen.position = Vector3(0, 2.35, -7.98)
	add_child(tv_screen)
	tv_idle = Label3D.new()
	tv_idle.position = Vector3(0, 2.35, -7.97)
	tv_idle.font_size = 64
	tv_idle.pixel_size = 0.004
	tv_idle.modulate = Color("fff6df")
	tv_idle.outline_size = 0
	tv_idle.width = 1000
	tv_idle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(tv_idle)
	tv_sub = Label3D.new()
	tv_sub.position = Vector3(0, 0.72, -7.9)
	tv_sub.font_size = 40
	tv_sub.pixel_size = 0.004
	tv_sub.width = 1100
	tv_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv_sub.outline_size = 8
	add_child(tv_sub)
	# stations
	Station.make(self, Vector3(0, 2.35, -7.9), Vector3(4.6, 2.7, 0.3), "[E] Телевізор", func(_pl): main().open_panel(preload("res://src/ui/tv_panel.gd").new()))
	Station.make(self, Vector3(-9.0, 1.2, -3.0), Vector3(1.4, 0.4, 4.6), "[E] Магазин", func(_pl): main().open_panel(preload("res://src/ui/shop.gd").new()))
	Station.make(self, Vector3(11.4, 1.6, -3.0), Vector3(0.4, 2.6, 1.7), "[E] Гардероб", func(_pl): main().open_panel(preload("res://src/ui/wardrobe.gd").new()))
	Station.make(self, Vector3(11.5, 2.0, 3.5), Vector3(0.4, 2.0, 3.4), "[E] Експедиція", func(_pl): main().open_panel(preload("res://src/ui/board.gd").new()))
	Station.make(self, Vector3(-11.0, 1.4, 4.0), Vector3(0.8, 2.8, 3.0), "[E] Енциклопедія", func(_pl): main().open_panel(preload("res://src/ui/encyclopedia.gd").new()))

func _box(st: SurfaceTool, body: StaticBody3D, xf: Transform3D, size: Vector3, col: Color, collide := true) -> void:
	MK.st_box(st, xf, size, Decor.rigid(col))
	if collide:
		Decor._col_box(body, xf, size)

func _on_tv_sub(t: String) -> void:
	tv_sub.text = t
	var p = main().panel
	if p and p.has_method("on_subtitle"):
		p.on_subtitle(t)

func _refresh_idle() -> void:
	if tv_idle == null:
		return
	var s := Game.state
	var hist: Array = s.get("history", [])
	var last := ""
	if hist.size() > 0:
		var h: Dictionary = hist[-1]
		last = "\nОстанній випуск: %s\n%d переглядів · +%d підписників" % [h.get("title", ""), int(h.get("views", 0)), int(h.get("subs", 0))]
	tv_idle.text = "КАНАЛ «%s»\n%d підписників · %d переглядів%s\n\n[E] дивитися" % [s.get("team", ""), int(s.get("fans", 0)), int(s.get("views", 0)), last]

func respawn_point() -> Vector3:
	return Vector3(0, 1, 3)

# ------------------------------------------------------------------ host
func srv_peer_ready(peer: int) -> void:
	if peer == 1 and Sync.of_kind("item").is_empty():
		Sync.spawn("item", {"type": "ball"}, Vector3(3, 1, 2))
	if Sync.player_of(peer) == null:
		var k := Net.players.keys().find(peer)
		Sync.spawn("player", {"peer": peer, "look": Net.players.get(peer, {}).get("look", {})}, Vector3(-2.0 + (k % 4) * 1.4, 0.3, 4.5 + (k / 4) * 1.2), 0.0)
	if tv_now != "":
		main().level_rpc_id(peer, "tv_play", [tv_now])

func srv_tv(peer: int, what: String) -> void:
	tv_now = what
	main().level_rpc("tv_play", [what])
	main().toast_all("%s вмикає телевізор" % Net.pname(peer))

func c_tv_play(what: String) -> void:
	# what: "docu:<index>" | "clip:<index>" | "stop"
	if what == "stop":
		tv.stop()
		tv_screen.visible = false
		tv_idle.visible = true
		tv_sub.text = ""
		return
	var p := what.split(":")
	var idx := int(p[1])
	_pending_tv = idx if p[0] == "docu" else -100 - idx
	Game.request("get_docu" if p[0] == "docu" else "get_clip", [idx])

func _on_docu(index: int, docu: Dictionary) -> void:
	if index != _pending_tv and not (_pending_tv == -1 and index >= 0):
		return
	tv_screen.visible = true
	tv_idle.visible = false
	tv.play(docu)
	var p = main().panel
	if p and p.has_method("on_docu_started"):
		p.on_docu_started(docu)

func _tv_finished() -> void:
	tv_screen.visible = false
	tv_idle.visible = true
	tv_sub.text = ""
	if Net.is_server():
		tv_now = ""
