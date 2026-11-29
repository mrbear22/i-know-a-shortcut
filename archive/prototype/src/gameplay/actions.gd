extends Node
## Shared-world interactions. Clients call request(); the host validates and applies them,
## then replicates through Sync props/spawns. Animals call the srv_* helpers directly.

var _reloads := []          # [{cam, tape, peer, t}]
var _tape_uid := 1000

func main() -> Node:
	return get_parent()

func level() -> Node:
	return main().level

func request(action: String, args: Array = []) -> void:
	if Net.is_server():
		_handle(1, action, args)
	else:
		_req.rpc_id(1, main().level_token, action, args)

@rpc("any_peer", "reliable")
func _req(token: int, action: String, args: Array) -> void:
	if Net.is_server() and token == main().level_token:
		_handle(multiplayer.get_remote_sender_id(), action, args)

func _handle(peer: int, action: String, args: Array) -> void:
	var pl := Sync.player_of(peer)
	if pl == null or level() == null:
		return
	if has_method("_a_" + action):
		call("_a_" + action, pl, args)

func new_tape_uid() -> int:
	_tape_uid += 1
	return _tape_uid + randi() % 1000 * 10000

# ------------------------------------------------------------------ player actions
func _a_pickup(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it == null or it.kind != "item" or pl.downed:
		return
	if it.global_position.distance_to(pl.global_position) > 4.5:
		return
	var h: Node = it.holder()
	if h != null:
		return
	if pl.held_id():
		var cur := Sync.get_e(pl.held_id())
		if cur:
			srv_release(cur, -pl.global_transform.basis.z * 1.5)
	if it.mount_id():
		_unmount(it)
	_attach(it, pl)
	main().fx_all("pickup", it.global_position)

func _a_drop(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it and it.holder_id() == pl.net_id:
		srv_release(it, -pl.global_transform.basis.z * 1.2 + Vector3(0, 1, 0))

func _a_throw(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it == null or it.holder_id() != pl.net_id:
		return
	var dir: Vector3 = args[1]
	srv_release(it, dir.normalized() * (10.0 if it.mass < 1.5 else 6.5) + pl.velocity * 0.5)
	it.thrower = pl.net_id
	it.thrown_t = 2.0
	main().fx_all("whoosh", it.global_position)

## Explicit on/off (hold-to-record).
func _a_rec(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it and bool(it.net_props.get("rec", false)) != bool(args[1]):
		_a_toggle(pl, [args[0]])

## Empty-handed LMB: shove whoever is right in front (friend or animal).
func _a_shove(pl: Node, _args: Array) -> void:
	if pl.downed or pl.held_id():
		return
	var fwd: Vector3 = -pl.global_transform.basis.z
	var best: Node = null
	var bd := 2.4
	for e in Sync.entities.values():
		if not is_instance_valid(e) or e == pl or not (e.kind == "player" or e is Animal):
			continue
		var to: Vector3 = e.global_position - pl.global_position
		to.y = 0
		var d := to.length()
		if d < bd and (d < 0.6 or to.normalized().dot(fwd) > 0.45):
			bd = d
			best = e
	main().fx_all("whoosh", pl.global_position + Vector3(0, 1, 0))
	if best == null:
		return
	main().fx_all("hit", best.global_position + Vector3(0, 1, 0))
	if best.kind == "player":
		if not best.downed:
			srv_hit_player(best, fwd * 7.0 + Vector3(0, 3.5, 0), 0)
			level_event("shove", {"player": best.peer, "by": pl.peer})
	else:
		best.shoved(pl)
		level_event("shove_animal", {"animal": best.net_id, "player": pl.peer})

func _a_toggle(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it == null:
		return
	var ok: bool = it.holder_id() == pl.net_id or (it.mount_id() and it.global_position.distance_to(pl.global_position) < 4.0)
	if not ok:
		return
	var use: String = it.def.get("use", "")
	var on: bool = not it.net_props.get("rec", false)
	if use == "camera":
		if on and float(it.net_props.get("tape", 0.0)) <= 0.0:
			main().fx_all("rec_off", it.global_position)
			return
		if _reloading(it.net_id):
			return
		Sync.set_prop(it.net_id, "rec", on)
		Sync.set_prop(it.net_id, "rec_by", pl.peer)
		main().fx_all("rec_on" if on else "rec_off", it.global_position)
	elif use == "mic":
		Sync.set_prop(it.net_id, "rec", on)
		main().fx_all("rec_on" if on else "rec_off", it.global_position)

func _a_zoom(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it and it.is_camera():
		Sync.set_prop(it.net_id, "zoom", clampf(float(args[1]), 1.0, float(it.def.get("zoom_max", 4.0))))

func _a_load_tape(pl: Node, args: Array) -> void:
	var tape := Sync.get_e(int(args[0]))
	var cam := Sync.get_e(int(args[1]))
	if tape == null or cam == null or tape.def.get("use") != "tape" or tape.holder_id() != pl.net_id or not cam.is_camera():
		return
	if cam.global_position.distance_to(pl.global_position) > 4.0 or _reloading(cam.net_id):
		return
	var ch: Node = cam.holder()
	if ch and ch.kind != "player":
		return
	if cam.net_props.get("rec", false):
		Sync.set_prop(cam.net_id, "rec", false)
	_reloads.append({"cam": cam.net_id, "tape": tape.net_id, "peer": pl.peer, "t": 2.5})
	Sync.set_prop(cam.net_id, "reloading", true)
	main().fx_all("tape", cam.global_position)

func _reloading(cam_id: int) -> bool:
	for r in _reloads:
		if r["cam"] == cam_id:
			return true
	return false

func _a_mount(pl: Node, args: Array) -> void:
	var cam := Sync.get_e(int(args[0]))
	var tri := Sync.get_e(int(args[1]))
	if cam == null or tri == null or cam.holder_id() != pl.net_id or tri.def.get("use") != "tripod" or tri.holder_id() != 0:
		return
	if int(tri.net_props.get("cam", 0)) != 0 or tri.global_position.distance_to(pl.global_position) > 4.0:
		return
	# stand the tripod upright where it is
	tri.global_transform = Transform3D(Basis(Vector3.UP, pl.rotation.y), tri.global_position)
	tri.linear_velocity = Vector3.ZERO
	tri.angular_velocity = Vector3.ZERO
	cam.aim_yaw = pl.look_yaw
	cam.aim_pitch = pl.look_pitch
	Sync.set_prop(pl.net_id, "held", 0)
	Sync.set_prop(cam.net_id, "holder", 0)
	Sync.set_prop(cam.net_id, "mount", tri.net_id)
	Sync.set_prop(tri.net_id, "cam", cam.net_id)
	main().fx_all("pickup", cam.global_position)

func _a_aim_tripod(pl: Node, args: Array) -> void:
	var tri := Sync.get_e(int(args[0]))
	if tri == null or tri.global_position.distance_to(pl.global_position) > 4.0:
		return
	var cam := Sync.get_e(int(tri.net_props.get("cam", 0)))
	if cam:
		cam.aim_yaw = float(args[1])
		cam.aim_pitch = float(args[2])

func _a_revive(pl: Node, args: Array) -> void:
	var t := Sync.get_e(int(args[0]))
	if t and t.kind == "player" and t.downed and t.global_position.distance_to(pl.global_position) < 3.5:
		_send_revive(t, 2)
		level_event("revive", {"player": t.peer, "by": pl.peer})

func _a_medkit(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	var t := Sync.get_e(int(args[1]))
	if it == null or it.holder_id() != pl.net_id or t == null or t.kind != "player":
		return
	if t != pl and t.global_position.distance_to(pl.global_position) > 3.5:
		return
	_send_revive(t, 3)
	srv_consume(it)

func _send_revive(t: Node, hearts: int) -> void:
	if t.peer == Net.my_id():
		t.revive(hearts)
	else:
		_c_revive.rpc_id(t.peer, t.net_id, hearts)

@rpc("authority", "reliable")
func _c_revive(id: int, hearts: int) -> void:
	var t := Sync.get_e(id)
	if t:
		t.revive(hearts)

func _a_horn(pl: Node, args: Array) -> void:
	var it := Sync.get_e(int(args[0]))
	if it == null or it.holder_id() != pl.net_id:
		return
	var ch := int(it.net_props.get("charges", it.def.get("charges", 3)))
	main().fx_all("horn", it.global_position)
	for kind in ["monkey", "croc", "cassowary"]:
		for a in Sync.of_kind(kind):
			if a.global_position.distance_to(pl.global_position) < 18.0:
				a.startle(pl.global_position)
	level_event("airhorn", {"player": pl.peer})
	ch -= 1
	if ch <= 0:
		srv_consume(it)
	else:
		Sync.set_prop(it.net_id, "charges", ch)

func _a_tag(pl: Node, args: Array) -> void:
	var origin: Vector3 = args[0]
	var dir: Vector3 = (args[1] as Vector3).normalized()
	var best: Node = null
	var best_dot := cos(deg_to_rad(5.0))
	for kind in ["monkey", "croc", "cassowary"]:
		for a in Sync.of_kind(kind):
			var to: Vector3 = a.center() - origin
			if to.length() > 140.0:
				continue
			var d := to.normalized().dot(dir)
			if d > best_dot:
				best_dot = d
				best = a
	if best == null:
		return
	var label := "%s — %s" % [SpeciesDB.DEFS[best.species]["name"], best.behavior_label()]
	_c_marker.rpc(best.net_id, Vector3.ZERO, label, 25.0)
	if not Game.state["seen"].has(best.species):
		Game.state["seen"][best.species] = true
		Game.broadcast()

func _a_ping(pl: Node, args: Array) -> void:
	_c_marker.rpc(0, args[0], Net.pname(pl.peer), 8.0)
	main().fx_all("pickup", args[0], true)

@rpc("authority", "call_local", "reliable")
func _c_marker(entity_id: int, pos: Vector3, label: String, dur: float) -> void:
	main().hud.add_marker(entity_id, pos, label, dur)

func _a_status(pl: Node, args: Array) -> void:
	var was_down: bool = pl.net_props.get("downed", false)
	pl.downed = bool(args[1])
	Sync.set_prop(pl.net_id, "hearts", int(args[0]))
	Sync.set_prop(pl.net_id, "downed", pl.downed)
	if pl.downed and not was_down:
		level_event("downed", {"player": pl.peer})
		main().toast_all("%s без тями" % Net.pname(pl.peer))
		if level().has_method("srv_check_wipe"):
			level().srv_check_wipe()

func _a_event(pl: Node, args: Array) -> void:
	if args[0] in ["fell_water"]:
		level_event(args[0], {"player": pl.peer})

func level_event(type: String, data: Dictionary) -> void:
	if level() and level().has_method("srv_event"):
		level().srv_event(type, data)

# ------------------------------------------------------------------ host helpers
func _attach(it: Node, holder: Node) -> void:
	Sync.set_prop(it.net_id, "holder", holder.net_id)
	if holder.kind == "player":
		Sync.set_prop(holder.net_id, "held", it.net_id)

func srv_release(it: Node, impulse: Vector3) -> void:
	var h: Node = it.holder()
	if h and h.kind == "player":
		Sync.set_prop(h.net_id, "held", 0)
	Sync.set_prop(it.net_id, "holder", 0)
	it.freeze = false
	it.sleeping = false
	it.linear_velocity = impulse
	it.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
	if it.def.get("use") == "tripod" and int(it.net_props.get("cam", 0)):
		# keep the camera mounted; stand the tripod up if dropped gently
		if impulse.length() < 3.0:
			it.global_transform = Transform3D(Basis(Vector3.UP, it.rotation.y), it.global_position)
			it.angular_velocity = Vector3.ZERO

func _unmount(cam: Node) -> void:
	var tri := Sync.get_e(cam.mount_id())
	if tri:
		Sync.set_prop(tri.net_id, "cam", 0)
	Sync.set_prop(cam.net_id, "mount", 0)

func srv_force_drop(pl: Node) -> void:
	if pl.held_id():
		var it := Sync.get_e(pl.held_id())
		if it:
			srv_release(it, Vector3(0, 1, 0))

func srv_hit_player(p: Node, impulse: Vector3, dmg: int) -> void:
	if p.peer == Net.my_id():
		p.apply_hit(impulse, dmg)
	else:
		_c_hit.rpc_id(p.peer, p.net_id, impulse, dmg)

@rpc("authority", "reliable")
func _c_hit(id: int, impulse: Vector3, dmg: int) -> void:
	var p := Sync.get_e(id)
	if p:
		p.apply_hit(impulse, dmg)

func srv_monkey_grab(monkey: Node, it: Node) -> void:
	var victim: Node = it.holder()
	if victim and victim.kind == "player":
		Sync.set_prop(victim.net_id, "held", 0)
	elif it.mount_id():
		_unmount(it)
	Sync.set_prop(it.net_id, "holder", monkey.net_id)
	var data := {"item": it.net_id, "item_type": it.type}
	if victim and victim.kind == "player":
		data["player"] = victim.peer
	if it.is_camera():
		if not it.net_props.get("rec", false) and float(it.net_props.get("tape", 0.0)) > 0.0 and randf() < 0.8:
			Sync.set_prop(it.net_id, "rec", true)
		level_event("camera_stolen", data)
	else:
		level_event("monkey_steal", data)

func srv_consume(it: Node) -> void:
	var h: Node = it.holder()
	if h and h.kind == "player":
		Sync.set_prop(h.net_id, "held", 0)
	if level().has_method("srv_item_consumed"):
		level().srv_item_consumed(it)
	Sync.despawn(it.net_id)

func srv_spawn_projectile(type: String, from: Vector3, vel: Vector3, thrower_id: int) -> void:
	var it := Sync.spawn("item", {"type": type}, from)
	it.linear_velocity = vel
	it.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
	it.thrower = thrower_id
	it.thrown_t = 3.0
	get_tree().create_timer(25.0).timeout.connect(func(): if is_instance_valid(it): Sync.despawn(it.net_id))

func _physics_process(delta: float) -> void:
	if not Net.is_server() or _reloads.is_empty():
		return
	for r in _reloads.duplicate():
		r["t"] -= delta
		var cam := Sync.get_e(r["cam"])
		var tape := Sync.get_e(r["tape"])
		var pl := Sync.player_of(r["peer"])
		var bad: bool = cam == null or tape == null or pl == null or tape.holder_id() != pl.net_id or cam.global_position.distance_to(pl.global_position) > 4.5 or (cam.holder() != null and cam.holder().kind != "player")
		if bad:
			_reloads.erase(r)
			if cam:
				Sync.set_prop(cam.net_id, "reloading", false)
			continue
		if r["t"] <= 0.0:
			_reloads.erase(r)
			_finish_reload(cam, tape, pl)

func _finish_reload(cam: Node, tape: Node, pl: Node) -> void:
	var old_type: String = cam.net_props.get("tape_type", "")
	var old_uid := int(cam.net_props.get("tape_uid", 0))
	var used: bool = old_uid != 0 and level().has_method("srv_tape_has_clips") and level().srv_tape_has_clips(old_uid)
	var p: Vector3 = cam.global_position + Vector3(0, 0.3, 0)
	if old_type != "":
		if used:
			Sync.spawn("item", {"type": "tape_rec", "uid": old_uid, "orig": old_type}, p, 0.0, {"tape_uid": old_uid})
		elif float(cam.net_props.get("tape", 0.0)) > 1.0:
			Sync.spawn("item", {"type": old_type}, p)
	var new_type: String = tape.type
	Sync.set_prop(pl.net_id, "held", 0)
	Sync.despawn(tape.net_id)
	Sync.set_prop(cam.net_id, "tape_type", new_type)
	Sync.set_prop(cam.net_id, "tape", float(Content.definition("item", new_type)["tape"]))
	Sync.set_prop(cam.net_id, "tape_uid", new_tape_uid())
	Sync.set_prop(cam.net_id, "reloading", false)
	main().fx_all("tape", cam.global_position)
