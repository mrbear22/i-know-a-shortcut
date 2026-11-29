extends Node3D
## Expedition level. Every peer builds the same map from the seed; the host spawns
## animals and gear, records footage and wraps everything into a report when the team
## leaves in the jeep. The contract is a SITUATION to provoke and film (see ContractDB);
## everything else entertaining on tape just adds views.

const JEEP_ZONE := 9.0
const EXTRACT_SECS := 10.0

var params := {}
var map: MapData
var input_locked := true
var started := false
var contract_id := ""
var contract := {}
var contract_live := false
var tasks := []                 # kept empty (footage film-task hook)
var events := []
var footage: Footage
var t := 0.0
var extract_t := -1.0
var consumed := {}
var loaded_tapes := {}
var wipe_t := -1.0
var finished := false
var intro: Node = null
var objectives := {}

func main() -> Node:
	return get_node("/root/Main")

func setup(p: Dictionary) -> void:
	params = p
	map = MapData.generate(int(p["seed"]), p.get("biome", "jungle"))
	MapBuilder.environment(self)
	MapBuilder.build(map, self)
	var ents := Node3D.new()
	ents.name = "Entities"
	add_child(ents)
	contract_id = p.get("contract", "")
	contract = Content.definition("contract", contract_id)
	Station.make(self, map.radio + Vector3(0, 1.1, 0), Vector3(1.0, 0.6, 0.7), "[E] Викликати джип", func(_pl): main().level_req("extract"))
	_jeep_ring()
	intro = preload("res://src/gameplay/intro.gd").new()
	add_child(intro)
	intro.play(self)
	_update_objectives_local()

func _jeep_ring() -> void:
	var ring := MeshInstance3D.new()
	ring.mesh = MK.torus(JEEP_ZONE - 0.15, JEEP_ZONE)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.85, 0.3, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = m
	ring.position = map.jeep + Vector3(0, 0.15, 0)
	ring.scale = Vector3(1, 0.1, 1)
	add_child(ring)

func respawn_point() -> Vector3:
	return map.player_spawns[0] + Vector3(0, 1, 0)

func intro_done() -> void:
	input_locked = false
	var me := Sync.local_player()
	if me and me.cam:
		me.cam.current = true
	main().hud.set_objectives(objectives)

# ------------------------------------------------------------------ host start
func srv_peer_ready(peer: int) -> void:
	if not started and peer == 1:
		started = true
		_srv_start()
	if Sync.player_of(peer) == null:
		var k := Net.players.keys().find(peer)
		var sp: Vector3 = map.player_spawns[clampi(k, 0, map.player_spawns.size() - 1)]
		Sync.spawn("player", {"peer": peer, "look": Net.players.get(peer, {}).get("look", {})}, sp, PI)
	main().level_rpc_id(peer, "objectives", [objectives])

func _srv_start() -> void:
	footage = Footage.new(self)
	var seed_i := int(params["seed"])
	for sp in map.spawns["monkey"]:
		Sync.spawn("monkey", {"home": sp["home"], "baby": sp["baby"], "seed": seed_i + Sync.next_id}, sp["pos"] + Vector3(0, 0.5, 0), randf() * TAU)
	for sp in map.spawns["croc"]:
		Sync.spawn("croc", {"home": sp["home"], "seed": seed_i + Sync.next_id}, sp["pos"], randf() * TAU)
	for sp in map.spawns["cassowary"]:
		Sync.spawn("cassowary", {"home": sp["home"], "seed": seed_i + Sync.next_id}, sp["pos"] + Vector3(0, 0.5, 0), randf() * TAU)
	# gear laid out next to the jeep
	# cameras come pre-loaded with the best tapes available
	var gear: Dictionary = params["gear"].duplicate()
	var tapes := gear.keys().filter(func(id): return ItemDB.behavior(id) == "tape")
	tapes.sort_custom(func(a, b): return Content.definition("item", a)["tape"] > Content.definition("item", b)["tape"])
	var k := 0
	var base: Vector3 = map.camp + Vector3(8.0, 0, -2.5)
	for type in gear:
		for i in int(gear[type]):
			var props := {}
			if Content.definition("item", type).get("use", "") == "camera":
				props = {"tape": 0.0, "tape_type": "", "zoom": 1.0}
				for tt in tapes:
					if int(gear.get(tt, 0)) > 0:
						gear[tt] = int(gear[tt]) - 1
						loaded_tapes[tt] = loaded_tapes.get(tt, 0) + 1
						props = {"tape": float(Content.definition("item", tt)["tape"]), "tape_type": tt, "tape_uid": main().actions.new_tape_uid(), "zoom": 1.0}
						break
			elif ItemDB.behavior(type) == "horn":
				props = {"charges": Content.definition("item", type)["charges"]}
			elif ItemDB.behavior(type) == "tape":
				continue
			_spawn_gear(type, base, k, props)
			k += 1
	for tt in tapes:
		for i in int(gear.get(tt, 0)):
			_spawn_gear(tt, base, k, {})
			k += 1
	srv_publish()

func _spawn_gear(type: String, base: Vector3, k: int, props: Dictionary) -> void:
	var pos := base + Vector3((k % 5) * 0.8 - 1.6, 0, (k / 5) * 0.8)
	pos.y = map.height_at(pos.x, pos.z) + 0.6
	Sync.spawn("item", {"type": type}, pos, 0.0, props)

# ------------------------------------------------------------------ host tick
func _physics_process(delta: float) -> void:
	if not Net.is_server() or not started or finished:
		return
	t += delta
	footage.tick(delta)
	_rescue_cameras(delta)
	if extract_t >= 0.0:
		var before := ceilf(extract_t)
		extract_t -= delta
		if ceilf(extract_t) != before:
			main().level_rpc("extract_tick", [int(ceilf(extract_t))])
		if extract_t <= 0.0:
			srv_finish(false)
	if wipe_t >= 0.0:
		wipe_t -= delta
		if wipe_t <= 0.0:
			srv_finish(true)

func srv_aspect_progress(_key: String, _q: float) -> void:
	pass

func srv_task_done(_id: String) -> void:
	pass

## Footage says the contract situation was just caught on tape (still needs to reach the jeep).
func srv_contract_filmed() -> void:
	if not contract_live:
		contract_live = true
		main().fx_all("cash", Vector3.ZERO, true)
		srv_publish()

func srv_publish() -> void:
	objectives = {"contract": {"name": contract.get("name", ""), "desc": contract.get("desc", ""), "done": contract_live}, "jeep": map.jeep}
	main().level_rpc("objectives", [objectives])

func c_objectives(o: Dictionary) -> void:
	objectives = o
	if not input_locked:
		main().hud.set_objectives(o)

func _update_objectives_local() -> void:
	objectives = {"contract": {"name": contract.get("name", ""), "desc": contract.get("desc", ""), "done": false}, "jeep": map.jeep}

func c_viewfinder(cam_id: int, fb: Dictionary) -> void:
	main().hud.viewfinder_feedback(cam_id, fb)

func c_extract_tick(n: int) -> void:
	main().hud.set_extract(n)

## Cameras can be stolen or dropped, never lost: an unattended one far from everybody (or lying
## in water) reappears by the jeep.
const RESCUE_DIST := 25.0
const RESCUE_SECS := 20.0
var _rescue := {}

func _rescue_cameras(delta: float) -> void:
	for it in get_tree().get_nodes_in_group("items"):
		if not it.is_camera():
			continue
		var p: Vector3 = it.global_position
		var alone: bool = it.holder_id() == 0 and it.mount_id() == 0 and p.distance_to(map.jeep) > JEEP_ZONE
		var drowned := alone and map.height_at(p.x, p.z) < map.wl - 0.6
		if alone and not drowned:
			for pl in Sync.players():
				if pl.global_position.distance_to(p) < RESCUE_DIST:
					alone = false
		if not alone:
			_rescue.erase(it.net_id)
			continue
		_rescue[it.net_id] = float(_rescue.get(it.net_id, 0.0)) + delta
		if _rescue[it.net_id] > (5.0 if drowned else RESCUE_SECS):
			_rescue.erase(it.net_id)
			var q := map.jeep + Vector3(2.5, 0, 0)
			it.linear_velocity = Vector3.ZERO
			it.angular_velocity = Vector3.ZERO
			it.global_position = Vector3(q.x, map.height_at(q.x, q.z) + 0.8, q.z)

# ------------------------------------------------------------------ host events
func srv_event(type: String, data: Dictionary) -> void:
	var pos := Vector3.ZERO
	if data.has("player"):
		var p := Sync.player_of(int(data["player"]))
		if p:
			pos = p.global_position
	if data.has("animal"):
		var a := Sync.get_e(int(data["animal"]))
		if a:
			pos = a.global_position
	var e := {"type": type, "t": t, "pos": pos, "data": data}
	if data.has("player"):
		e["data"]["name"] = Net.pname(int(data["player"]))
	events.append(e)
	if footage:
		footage.on_event(e)

func srv_vocal(animal: Node, strength: float) -> void:
	if footage:
		footage.on_vocal(animal, strength)

func srv_tape_has_clips(uid: int) -> bool:
	return footage != null and footage.tape_clips.has(uid)

func srv_item_consumed(it: Node) -> void:
	if ItemDB.is_gear(it.type):
		consumed[it.type] = consumed.get(it.type, 0) + 1
	if it.def.get("use") == "tape":
		pass

func srv_item_hit_player(it: Node, p: Node) -> void:
	if it.thrower == p.net_id:
		return
	var dir: Vector3 = it.linear_velocity
	dir.y = 0
	main().actions.srv_hit_player(p, dir.normalized() * 4.0 + Vector3(0, 2.5, 0), 0)
	var thr := Sync.get_e(it.thrower)
	if thr and thr.kind == "monkey":
		srv_event("fruit_hit", {"player": p.peer, "animal": thr.net_id})
	else:
		srv_event("item_hit", {"player": p.peer})

func srv_check_wipe() -> void:
	for p in Sync.players():
		if not p.downed:
			return
	if wipe_t < 0.0:
		wipe_t = 4.0
		main().toast_all("Уся команда без тями…")

func srv_peer_left(_peer: int) -> void:
	srv_check_wipe()

func srv_extract(peer: int) -> void:
	if finished:
		return
	if extract_t >= 0.0:
		extract_t = -1.0
		main().level_rpc("extract_tick", [-1])
		return
	extract_t = EXTRACT_SECS
	main().level_rpc("extract_tick", [int(EXTRACT_SECS)])

# ------------------------------------------------------------------ finishing
func _secured(it: Node) -> bool:
	var h: Node = it.holder()
	if h:
		return h.kind == "player"
	if it.mount_id():
		var tri := Sync.get_e(it.mount_id())
		return tri != null and _secured(tri)
	return it.global_position.distance_to(map.jeep) < JEEP_ZONE

func srv_finish(wiped: bool) -> void:
	if finished:
		return
	finished = true
	footage.finish_all()
	var returned := {}
	var tape_uids := []
	var mic_ids := []
	for it in get_tree().get_nodes_in_group("items"):
		var ok: bool = _secured(it) or (wiped and it.holder() != null and it.holder().kind == "player")
		if it.is_camera() and ok:
			var uid := int(it.net_props.get("tape_uid", 0))
			if uid:
				tape_uids.append(uid)
		if it.type == "tape_rec" and ok:
			tape_uids.append(int(it.net_props.get("tape_uid", it.spawn_data.get("uid", 0))))
		if it.def.get("use") == "mic" and ok:
			mic_ids.append(it.net_id)
		if ItemDB.is_gear(it.type) and (ok or it.is_camera()):   # cameras always come home
			returned[it.type] = returned.get(it.type, 0) + 1
	var lost := {}
	var gear: Dictionary = params["gear"]
	for tp in gear:
		var used := int(consumed.get(tp, 0)) + int(loaded_tapes.get(tp, 0))
		var l := int(gear[tp]) - int(returned.get(tp, 0)) - used
		if l > 0 and tp not in ["banana", "meat"]:
			lost[tp] = l
	for tp in returned.keys():
		returned[tp] = mini(int(returned[tp]), int(gear.get(tp, 0)))
	var clips := footage.secured_clips(tape_uids, mic_ids)
	var views := 0
	var done := false
	for c in clips:
		views += int(c.get("views", 0))
		done = done or c.get("contract", false)
	var names := []
	for p in Net.players:
		names.append(Net.pname(p))
	var report := {
		"seed": params["seed"], "map": {"seed": params["seed"], "biome": params.get("biome", "jungle")},
		"contract": contract_id, "contract_done": done, "views": views,
		"returned": returned, "lost": lost, "clips": clips, "events": events,
		"wiped": wiped, "team": Game.state["team"], "players": names,
	}
	report["docu"] = Docu.build(report)
	report["highlights"] = report["docu"].get("highlights", [])
	var results := Game.finish_expedition(report)
	main().server_return_to_lobby(results)

func c_intro_skip() -> void:
	pass
