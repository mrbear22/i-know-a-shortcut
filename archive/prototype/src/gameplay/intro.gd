extends Node3D
## Comedic intro cutscene (local on every peer, deterministic per seed): an aerial shot of
## the generated jungle with the narrator, then 2 random gag scenes starring the actual
## crew (their cosmetics), then the crew at camp. Space/Esc skips.

const SHOT_MIN := 4.2
var SHOT := 4.2
var lv: Node
var map: MapData
var cam: Camera3D
var shots := []
var idx := -1
var st := 0.0
var actors: Node3D
var rng := RandomNumberGenerator.new()
var looks := []
var names := []

func play(level: Node) -> void:
	lv = level
	map = level.map
	rng.seed = int(level.params["seed"]) + 42
	for p in Net.players:
		looks.append(Net.players[p].get("look", {}))
		names.append(Net.pname(p))
	if looks.is_empty():
		looks.append(Profile.look)
		names.append(Profile.player_name)
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 500
	add_child(cam)
	cam.current = true
	var gags := ["water", "chase", "monkey", "trip"]
	if map.pois_of("territory").is_empty():
		gags.erase("chase")
	gags.shuffle()
	# deterministic order for everyone
	gags.sort_custom(func(a, b): return hash(a + str(lv.params["seed"])) < hash(b + str(lv.params["seed"])))
	shots = ["aerial", gags[0], gags[1], "camp"]
	get_node("/root/Main").hud.letterbox(true)
	_next()

func _input(event: InputEvent) -> void:
	if idx >= 0 and (event.is_action_pressed("jump") or event.is_action_pressed("menu")):
		get_viewport().set_input_as_handled()
		_end()

func _say(key: String, tokens := {}) -> void:
	var line := NarrationDB.pick(key, rng, tokens)
	SHOT = maxf(SHOT_MIN, Sfx.narr_len(line) + 0.4)
	get_node("/root/Main").hud.subtitle(line, SHOT + 0.3)
	Sfx.narrate(line)

func _next() -> void:
	idx += 1
	st = 0.0
	if actors:
		actors.queue_free()
	actors = Node3D.new()
	add_child(actors)
	if idx >= shots.size():
		_end()
		return
	var who: String = names[rng.randi() % names.size()]
	match shots[idx]:
		"aerial":
			_say("intro")
		"water":
			_say("cutscene_water", {"player": who})
			var pond: Dictionary = map.pois_of("pond")[0] if map.pois_of("pond").size() > 0 else {"pos": map.camp}
			var s := map.nearest_shore(pond["pos"])
			_actor_player(0, s + (s - pond["pos"]).normalized() * 3.0)
			actors.set_meta("a", s)
			actors.set_meta("b", s + (pond["pos"] - s).normalized() * 2.5)
		"chase":
			_say("cutscene_chase", {"player": who})
			var tp: Vector3 = map.pois_of("territory")[0]["pos"]
			actors.set_meta("c", tp)
			_actor_player(0, tp)
			var cm := CassModel.new()
			actors.add_child(cm)
			actors.set_meta("cass", cm)
		"monkey":
			_say("cutscene_monkey", {"player": who})
			var g: Dictionary = map.pois_of("grove")[0]
			actors.set_meta("c", g["pos"])
			_actor_player(0, g["pos"])
			var mm := MonkeyModel.new()
			actors.add_child(mm)
			var cm: Node3D = ItemModels.build("camera")[0]
			mm.get_hand().add_child(cm)
			actors.set_meta("monkey", mm)
		"trip":
			_say("cutscene_trip", {"player": who})
			_actor_player(0, map.camp + Vector3(2, 0, 3))
		"camp":
			_say("intro_cutscene", {"team": lv.params.get("team", "")})
			for i in looks.size():
				_actor_player(i, map.camp + Vector3(-1.5 + i * 1.3, 0, 1.0))

func _actor_player(i: int, pos: Vector3) -> PlayerModel:
	var pm := PlayerModel.new(looks[i % looks.size()])
	actors.add_child(pm)
	pm.global_position = map.ground(pos)
	return pm

func _process(delta: float) -> void:
	if idx < 0 or idx >= shots.size():
		return
	st += delta
	var k := st / SHOT
	match shots[idx]:
		"aerial":
			var ruins: Vector3 = map.poi("ruins")["pos"]
			var a := map.camp + Vector3(0, 45, 30)
			var b := ruins.lerp(map.camp, 0.35) + Vector3(0, 28, 0)
			cam.global_position = a.lerp(b, smoothstep(0.0, 1.0, k))
			cam.look_at(ruins + Vector3(0, 4, 0))
		"water":
			var pm: PlayerModel = actors.get_child(0)
			var a: Vector3 = actors.get_meta("a")
			var b: Vector3 = actors.get_meta("b")
			if k < 0.45:
				var s := pm.global_position.move_toward(a, delta * 2.5)
				pm.global_position = map.ground(s)
				if pm.global_position.distance_to(a) > 0.2:
					pm.look_at(Vector3(a.x, pm.global_position.y, a.z), Vector3.UP)
				pm.animate(PlayerModel.A.WALK, 0, 2.5, delta)
			elif k < 0.6:
				pm.global_position = pm.global_position.lerp(b + Vector3(0, -0.6, 0), delta * 6.0)
				pm.animate(PlayerModel.A.KNOCKED, 0, 0, delta)
				if not actors.has_meta("splash"):
					actors.set_meta("splash", true)
					Sfx.play_at("splash", b)
			else:
				pm.global_position = b + Vector3(0, -0.95 + sin(st * 3.0) * 0.05, 0)
				pm.animate(PlayerModel.A.SWIM, 0, 0, delta)
			cam.global_position = a + (a - b).normalized() * 6.0 + Vector3(2.5, 2.5, 0)
			cam.look_at(a.lerp(b, 0.5) + Vector3(0, 0.6, 0))
		"chase":
			var c: Vector3 = actors.get_meta("c")
			var pm: PlayerModel = actors.get_child(0)
			var cm: CassModel = actors.get_meta("cass")
			var ang := st * 1.6
			var pp := c + Vector3(cos(ang), 0, sin(ang)) * 6.0
			var cp := c + Vector3(cos(ang - 0.55), 0, sin(ang - 0.55)) * 6.0
			pm.global_position = map.ground(pp)
			cm.global_position = map.ground(cp)
			var tangent := Vector3(-sin(ang), 0, cos(ang))
			pm.look_at(pm.global_position + tangent, Vector3.UP)
			cm.look_at(cm.global_position + Vector3(-sin(ang - 0.55), 0, cos(ang - 0.55)), Vector3.UP)
			pm.animate(PlayerModel.A.PANIC, 0, 6, delta)
			cm.animate(CassModel.A.RUN, 6, 1.0, delta)
			if int(st * 2.0) != int((st - delta) * 2.0):
				Sfx.play_at("boom", cm.global_position, -4.0)
			cam.global_position = map.ground(c) + Vector3(11, 5, 11)
			cam.look_at(map.ground(c) + Vector3(0, 1, 0))
		"monkey":
			var c: Vector3 = actors.get_meta("c")
			var pm: PlayerModel = actors.get_child(0)
			var mm: MonkeyModel = actors.get_meta("monkey")
			var ang := st * 1.4
			var mp := c + Vector3(cos(ang), 0, sin(ang)) * 4.0
			mm.global_position = map.ground(mp)
			mm.look_at(mm.global_position + Vector3(-sin(ang), 0, cos(ang)), Vector3.UP)
			mm.animate(MonkeyModel.A.CARRY, 6, 0, delta)
			var pp := c + Vector3(cos(ang - 0.9), 0, sin(ang - 0.9)) * 4.0
			pm.global_position = map.ground(pp)
			pm.look_at(pm.global_position + Vector3(-sin(ang - 0.9), 0, cos(ang - 0.9)), Vector3.UP)
			pm.animate(PlayerModel.A.RUN, 0, 6, delta)
			cam.global_position = map.ground(c) + Vector3(-8, 4, 8)
			cam.look_at(map.ground(c) + Vector3(0, 0.8, 0))
		"trip":
			var pm: PlayerModel = actors.get_child(0)
			var base := map.camp + Vector3(2, 0, 3)
			if k < 0.4:
				pm.global_position = map.ground(base + Vector3(-k * 6.0, 0, 0))
				pm.rotation.y = PI * 0.5
				pm.animate(PlayerModel.A.WALK, 0, 3, delta)
			elif k < 0.7:
				pm.animate(PlayerModel.A.KNOCKED, 0, 0, delta)
				pm.global_position.y = map.height_at(pm.global_position.x, pm.global_position.z) + sin((k - 0.4) / 0.3 * PI) * 0.6
			else:
				pm.animate(PlayerModel.A.DOWNED, 0, 0, delta)
			cam.global_position = map.ground(base) + Vector3(-1.2, 2.2, 5.5)
			cam.look_at(map.ground(base) + Vector3(-1.2, 0.8, 0))
		"camp":
			for i in actors.get_child_count():
				var pm: PlayerModel = actors.get_child(i)
				pm.rotation.y = 0.0
				pm.animate(PlayerModel.A.WAVE if i % 2 == 0 else PlayerModel.A.IDLE, 0, 0, delta)
			cam.global_position = map.camp + Vector3(0, 2.2, 7.5 - k * 1.5)
			cam.look_at(map.camp + Vector3(0, 1.2, 1.0))
	if st >= SHOT:
		_next()

func _end() -> void:
	if idx >= shots.size() + 1:
		return
	idx = shots.size() + 1
	Sfx.hush()
	var hud = get_node("/root/Main").hud
	hud.letterbox(false)
	hud.subtitle("", 0.0)
	hud.title_card(lv.contract.get("name", "ЕКСПЕДИЦІЯ"), lv.contract.get("desc", ""))
	lv.intro_done()
	queue_free()
