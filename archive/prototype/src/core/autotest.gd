extends Node
## Command-line automation for testing (not used in normal play):
##   -- --host [--bot] [--depart=3] [--record=25] [--extract=60] [--shots=DIR] [--quit=200] [--name=X]
##   -- --join=127.0.0.1 [--bot] ...
## The bot grabs a camera, walks to the nearest animal, films it, then calls the jeep.

var opts := {}
var t := 0.0
var phase := ""
var shot_n := 0
var shot_t := 0.0
var bot_t := 0.0
var bot_target: Node = null
var _last_kind := ""
var _kind_t := 0.0
var _rec_started := -1.0
var _extract_called := false
var _premiere := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var main := get_parent()
	if opts.has("host"):
		var err: int = main.start_host(int(opts.get("port", Net.DEFAULT_PORT)))
		print("[autotest] host err=", err)
	elif opts.has("join"):
		var err: int = main.start_join(opts["join"], int(opts.get("port", Net.DEFAULT_PORT)))
		print("[autotest] join err=", err)

func _shot(tag: String) -> void:
	if not opts.has("shots"):
		return
	var img := get_viewport().get_texture().get_image()
	var p := "%s/%02d_%s.png" % [opts["shots"], shot_n, tag]
	shot_n += 1
	img.save_png(p)
	print("[autotest] shot ", p)

func _process(delta: float) -> void:
	t += delta
	var main := get_parent()
	if opts.has("quit") and t > float(opts["quit"]):
		print("[autotest] quit at ", t)
		get_tree().quit()
		return
	var kind: String = main.level_kind
	if kind != _last_kind:
		_last_kind = kind
		_kind_t = 0.0
		print("[autotest] level ", kind, " at ", snappedf(t, 0.1))
		_rec_started = -1.0
		_extract_called = false
	_kind_t += delta
	shot_t += delta
	var me_dbg = Sync.local_player()
	if me_dbg and opts.has("debug") and int(t * 2.0) != int((t - delta) * 2.0):
		print("[dbg] pos=", me_dbg.global_position, " anim=", me_dbg.anim, " floor=", me_dbg.is_on_floor(), " vel=", me_dbg.velocity, " yaw=", me_dbg.look_yaw)
	if opts.has("losecam") and kind == "expedition" and _kind_t > float(opts["losecam"]):
		opts.erase("losecam")
		for it in get_tree().get_nodes_in_group("items"):
			if it.is_camera():
				if it.holder() and it.holder().kind == "player":
					main.actions.srv_release(it, Vector3.ZERO)
				it.global_position = main.level.map.ground(Vector3(0, 0, 0)) + Vector3(0, 1, 0)
		opts["no_film"] = "1"
		print("[test] camera thrown away at map centre")
	if opts.has("camprobe") and int(t) != int(t - delta) and int(t) % 3 == 0:
		_camprobe(main)
	if kind == "lobby":
		_lobby(main)
	elif kind == "expedition":
		_expedition(main, delta)

func _lobby(main: Node) -> void:
	if opts.has("panel") and _kind_t > 1.0 and main.panel == null and not opts.has("panel_done"):
		opts["panel_done"] = "1"
		main.open_panel(load("res://src/ui/%s.gd" % opts["panel"]).new())
	if opts.has("panel_done") and _kind_t > 2.4 and shot_n == 0 and main.panel:
		var stack := [main.panel]
		var depth := 0
		while stack.size() > 0 and depth < 6:
			var nxt := []
			for c in stack:
				if c is Control:
					print("[ui] ", c.get_class(), " ", c.name, " rect=", c.get_global_rect(), " anchors=", [c.anchor_left, c.anchor_top, c.anchor_right, c.anchor_bottom], " offs=", [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom])
				nxt.append_array(c.get_children())
			stack = nxt.slice(0, 6)
			depth += 1
	if opts.has("panel_done") and _kind_t > 2.5 and shot_n == 0:
		_shot(opts["panel"])
	if _kind_t > 2.0 and shot_t > 2.0 and shot_n < 2 and main.panel == null:
		shot_t = 0.0
		_shot("lobby")
	if main.panel != null and main.panel.has_method("init") and _kind_t > 2.5 and not _premiere:
		_shot("results")
		_premiere = true
		main.panel.call("_premiere")
		return
	if _premiere and _kind_t > 9.0 and shot_n < 30 and shot_t > 4.0:
		shot_t = 0.0
		_shot("tv")
	if Net.is_server() and opts.has("depart") and Game.state["history"].size() == 0 and _kind_t > float(opts["depart"]) and main.panel == null:
		if Net.players.size() >= int(opts.get("wait_players", 1)):
			opts.erase("depart")
			if opts.has("contract"):
				Game.state["contract"] = opts["contract"]
			Game.request("depart")

func _expedition(main: Node, delta: float) -> void:
	var lv = main.level
	if lv.intro and is_instance_valid(lv.intro) and _kind_t > float(opts.get("intro", 3.0)):
		lv.intro._end()
	if shot_t > float(opts.get("shot_every", 6.0)) and not lv.input_locked:
		shot_t = 0.0
		_shot("exp")
	elif lv.input_locked and shot_t > 2.0 and _kind_t < 4.0:
		shot_t = 0.0
		_shot("intro")
	if not opts.has("bot") or lv.input_locked:
		return
	var me = Sync.local_player()
	if me == null:
		return
	var act = main.actions
	bot_t -= delta
	if not _extract_called and opts.has("extract") and _kind_t > float(opts["extract"]) and Net.is_server():
		_extract_called = true
		Input.action_release("aim")
		main.level_req("extract")

	var held = me.held_item()
	if opts.has("no_film"):
		held = null
	if (held == null or not held.is_camera()) and not opts.has("no_film"):
		# find a camera
		var best = null
		for it in get_tree().get_nodes_in_group("items"):
			if it.is_camera() and it.holder_id() == 0:
				if best == null or it.global_position.distance_to(me.global_position) < best.global_position.distance_to(me.global_position):
					best = it
		if best:
			_walk_to(me, best.global_position, 1.2)
			if best.global_position.distance_to(me.global_position) < 2.5 and bot_t <= 0.0:
				bot_t = 1.0
				act.request("pickup", [best.net_id])
				print("[bot] pickup camera ", best.net_id)
		return
	# pick a subject
	if bot_target == null or not is_instance_valid(bot_target):
		var bd := INF
		var want: String = opts.get("subject", "")
		for k in ["monkey", "croc", "cassowary", "player"]:
			if (want != "" and k != want) or (want == "" and k == "player"):
				continue
			for a in Sync.of_kind(k):
				if a == me:
					continue
				var d: float = a.global_position.distance_to(me.global_position)
				if d < bd:
					bd = d
					bot_target = a
	if bot_target == null:
		return
	var d: float = bot_target.global_position.distance_to(me.global_position)
	var stand := float(opts.get("dist", 9.0))
	if d > stand:
		_walk_to(me, bot_target.global_position, stand)
		Input.action_release("aim")
	else:
		_stop()
		var tc: Vector3 = bot_target.center() if bot_target.has_method("center") else bot_target.global_position + Vector3(0, 0.9, 0)
		var to: Vector3 = tc - (me.global_position + Vector3(0, 1.5, 0))
		me.look_yaw = atan2(-to.x, -to.z)
		me.look_pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.2, 1.2)
		if not opts.has("no_film"):
			Input.action_press("aim")
		if _rec_started < 0.0 and not opts.has("no_film"):
			Input.action_press("use")
			_rec_started = t
			print("[bot] record start, subject ", bot_target.get("species"), " dist ", d)
	if _rec_started > 0.0 and t - _rec_started > float(opts.get("record", 25.0)) and Input.is_action_pressed("use"):
		Input.action_release("use")
		_shot("vf")

func _walk_to(me: Node, p: Vector3, stop_d: float) -> void:
	var to: Vector3 = p - me.global_position
	to.y = 0
	if to.length() < stop_d:
		_stop()
		return
	me.look_yaw = atan2(-to.x, -to.z)
	me.look_pitch = 0.0
	Input.action_press("move_forward")
	if to.length() > 12.0:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")
	if me.is_on_wall() and me.is_on_floor():
		Input.action_press("jump")
	else:
		Input.action_release("jump")

func _stop() -> void:
	Input.action_release("move_forward")
	Input.action_release("sprint")
	Input.action_release("jump")

func _camprobe(main: Node) -> void:
	var vc := get_viewport().get_camera_3d()
	var me = Sync.local_player()
	print("[cam] t=", int(t), " view=", vc.get_path() if vc else "NONE", " body_visible=", me.model.visible if me else "-", " arm=", snappedf(me.spring.get_hit_length(), 0.01) if me else -1.0)
	for it in get_tree().get_nodes_in_group("items"):
		if it.is_camera():
			var h = it.holder()
			print("[item] ", it.type, " id=", it.net_id, " pos=", it.global_position.snapped(Vector3.ONE * 0.1), " holder=", h.kind if h else "-", " state=", h.state if h and h.kind == "monkey" else "", " dist=", snappedf(me.global_position.distance_to(it.global_position), 0.1) if me else -1.0, " ground=", snappedf(main.level.map.height_at(it.global_position.x, it.global_position.z), 0.1) if main.level.get("map") else "-", " vis=", it.is_visible_in_tree(), " meshes=", it.find_children("*", "MeshInstance3D", true, false).size())
