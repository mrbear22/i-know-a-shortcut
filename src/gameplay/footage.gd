class_name Footage extends RefCounted
## Host-side footage recorder + evaluator.
## While a camera records, every 0.1 s we store a frame (camera pose, fov and the poses of
## nearby entities) and score every visible animal: framing, centring, distance/detail,
## stability, occlusion, zoom. Seconds of decent footage of a behaviour accumulate into
## aspects; when an aspect passes its minimum duration it is "documented" in that clip.
## Frames are the same 10-float poses used by networking, so the TV can replay the clip.

const DT := 0.1
const RADIUS := 70.0
const EVENT_VALUE := {"camera_stolen": 40, "monkey_steal": 16, "knocked_croc": 30, "knocked_cassowary": 30, "fruit_hit": 12,
	"item_hit": 6, "fell_water": 10, "downed": 18, "revive": 8, "airhorn": 4, "croc_hunt": 14, "cass_charge": 14, "croc_lunge": 8, "shove": 14, "shove_animal": 12}

var lv: Node
var clips := {}            # clip id -> clip
var active := {}           # cam entity id -> clip id
var tape_clips := {}       # tape uid -> [clip ids]
var mic_caps := {}         # mic entity id -> [{key, q, t}]
var film_progress := {}    # task id -> seconds
var t := 0.0
var _acc := 0.0
var _next_id := 1
var _last_q := {}
var _tape_sync := {}
var _feedback_t := 0.0

func _init(level: Node) -> void:
	lv = level

func tick(delta: float) -> void:
	t += delta
	_acc += delta
	if _acc < DT:
		return
	_acc -= DT
	_feedback_t -= DT
	var send_fb := _feedback_t <= 0.0
	if send_fb:
		_feedback_t = 0.25
	for it in lv.get_tree().get_nodes_in_group("items"):
		if not it.is_camera():
			continue
		var cid: int = it.net_id
		var rec: bool = it.net_props.get("rec", false)
		var tape := float(it.net_props.get("tape", 0.0))
		if rec and tape > 0.0:
			if not active.has(cid):
				_start(it)
			var fb := _frame(it, clips[active[cid]])
			tape -= DT
			it.net_props["tape"] = tape
			_tape_sync[cid] = _tape_sync.get(cid, 0.0) + DT
			if _tape_sync[cid] >= 1.0 or tape <= 0.0:
				_tape_sync[cid] = 0.0
				Sync.set_prop(cid, "tape", maxf(tape, 0.0))
			if tape <= 0.0:
				Sync.set_prop(cid, "rec", false)
				lv.main().fx_all("rec_off", it.global_position)
			if send_fb:
				_send_feedback(it, fb)
		else:
			if active.has(cid):
				finish(cid)
			if send_fb and (it.holder() != null or it.mount_id()):
				_send_feedback(it, {})

func _start(cam: Node) -> void:
	var id := _next_id
	_next_id += 1
	var uid := int(cam.net_props.get("tape_uid", 0))
	var h: Node = cam.holder()
	var clip := {
		"id": id, "cam_id": cam.net_id, "tape_uid": uid, "cam": cam.type, "start": t, "dur": 0.0,
		"frames": PackedFloat32Array(), "offsets": PackedInt32Array(), "interest": PackedFloat32Array(),
		"meta": {}, "aspects": {}, "events": [], "pov": "monkey" if h and h.kind == "monkey" else "",
		"operator": Net.pname(h.peer) if h and h.kind == "player" else "", "value": 0.0, "sound": false,
	}
	clips[id] = clip
	active[cam.net_id] = id
	if not tape_clips.has(uid):
		tape_clips[uid] = []
	tape_clips[uid].append(id)
	_last_q.erase(cam.net_id)

func finish(cid: int) -> void:
	var id: int = active[cid]
	active.erase(cid)
	var c: Dictionary = clips[id]
	c["dur"] = t - c["start"]
	c["views"] = clip_views(c)

## Audience model: entertaining seconds (animals up close, friends in trouble, danger)
## with diminishing returns for long clips, plus a flat bonus for chaos caught on tape.
static func clip_views(c: Dictionary) -> int:
	var fun := 0.0
	for v in c["interest"]:
		fun += v * DT
	var chaos := 0.0
	for e in c["events"]:
		chaos += float(e.get("value", 0))
	return int(pow(maxf(fun, 0.0), 0.85) * 4.0 + chaos * 15.0)

func finish_all() -> void:
	for cid in active.keys():
		finish(cid)

# ------------------------------------------------------------------ frame capture + scoring
func _frame(cam: Node, clip: Dictionary) -> Dictionary:
	var xf: Transform3D = cam.global_transform
	var fov := 62.0 / float(cam.net_props.get("zoom", 1.0))
	var zoom := float(cam.net_props.get("zoom", 1.0))
	var q := xf.basis.get_rotation_quaternion()
	var buf: PackedFloat32Array = clip["frames"]
	clip["offsets"].append(buf.size())
	buf.append_array([t - clip["start"], xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w, fov])
	var ents := []
	for e in Sync.entities.values():
		if is_instance_valid(e) and e.global_position.distance_to(xf.origin) < RADIUS:
			ents.append(e)
	buf.append(float(ents.size()))
	var meta: Dictionary = clip["meta"]
	for e in ents:
		buf.append(float(e.net_id))
		buf.append_array(e.net_state())
		if not meta.has(e.net_id):
			var d: Dictionary = e.spawn_data.duplicate()
			if e.kind == "player":
				d["look"] = Net.players.get(e.peer, {}).get("look", d.get("look", {}))
				d["name"] = Net.pname(e.peer)
			meta[e.net_id] = [e.kind, d]
	clip["frames"] = buf
	# stability
	var angv := 0.0
	if _last_q.has(cam.net_id):
		angv = (_last_q[cam.net_id] as Quaternion).angle_to(q) / DT
	_last_q[cam.net_id] = q
	var h: Node = cam.holder()
	var stab := 1.0
	if cam.mount_id():
		stab = clampf(1.0 - angv / 3.0, 0.4, 1.0)
	else:
		stab = clampf(1.0 - angv / 2.2, 0.1, 1.0)
		if h and h.kind == "player":
			var sp: float = h.speed_h
			stab *= 1.0 if sp < 0.5 else (0.8 if sp < 5.0 else 0.5)
			if h.anim != PlayerModel.A.AIM:
				stab *= 0.7
		elif h:
			stab *= 0.45
		stab -= (zoom - 1.0) * 0.05 * (1.0 - float(cam.def.get("stab", 0.0)))
		stab = lerpf(stab, 1.0, float(cam.def.get("stab", 0.0)) * 0.5)
	stab = clampf(stab, 0.05, 1.0)
	var half_v := tan(deg_to_rad(fov) * 0.5)
	var half_h := half_v * 16.0 / 9.0
	var inv := xf.affine_inverse()
	var space: PhysicsDirectSpaceState3D = cam.get_world_3d().direct_space_state
	var best := {}
	var interest := 0.0
	var monkeys_in := []
	var aspect_q := {}
	for e in ents:
		if not (e is Animal):
			continue
		var c: Vector3 = e.center()
		var v := inv * c
		if v.z >= -0.3:
			continue
		var depth := -v.z
		var sx := v.x / (depth * half_h)
		var sy := v.y / (depth * half_v)
		if absf(sx) > 1.05 or absf(sy) > 1.05:
			continue
		var rq := PhysicsRayQueryParameters3D.create(xf.origin, c, 1)
		var hit := space.intersect_ray(rq)
		if hit and xf.origin.distance_to(hit["position"]) < depth - 1.0:
			continue
		var size_f: float = e.size / (depth * 2.0 * half_v)
		var framing := smoothstep(0.03, 0.16, size_f) * (1.0 - smoothstep(0.85, 1.5, size_f))
		var centre := 1.0 - clampf(Vector2(sx, sy).length() - 0.3, 0.0, 1.0) * 0.7
		var detail := clampf(1.15 - depth / 40.0, 0.3, 1.15)
		var quality := clampf(framing * centre * stab * detail, 0.0, 1.0)
		if _mic_near(c):
			quality = minf(1.0, quality * 1.2)
			clip["sound"] = true
		if e.species == "monkey" and quality > 0.12:
			monkeys_in.append(quality)
		var key: String = e.aspect()
		if key != "" and quality > aspect_q.get(key, 0.0):
			aspect_q[key] = quality
		if quality > best.get("q", 0.0):
			best = {"q": quality, "species": e.species, "label": e.behavior_label(), "dist": depth}
		interest += quality * float(SpeciesDB.aspect(key).get("rarity", 4)) if key != "" else quality * 3.0
	var people := _visible_people(ents, xf, inv, half_h, half_v, space, h)
	interest *= 0.35   # a nice animal shot alone is not what people watch
	interest += _people_interest(people, ents)
	if h and h.kind == "monkey":
		interest += 6.0
	_contract_frame(clip, people, ents, h)
	if monkeys_in.size() >= 3:
		var s := 0.0
		for mq in monkeys_in:
			s += mq
		aspect_q["monkey.group"] = s / monkeys_in.size()
	for key in aspect_q:
		_accumulate(clip, key, aspect_q[key])
	clip["interest"].append(interest)
	best["stab"] = stab
	return best

func _accumulate(clip: Dictionary, key: String, q: float) -> void:
	if q < 0.22:
		return
	var a: Dictionary = clip["aspects"].get(key, {"t": 0.0, "qs": 0.0, "n": 0, "done": false, "q": 0.0, "at": t - clip["start"]})
	a["t"] += DT
	a["qs"] += q
	a["n"] += 1
	a["q"] = a["qs"] / a["n"]
	var info := SpeciesDB.aspect(key)
	if not a["done"] and a["t"] >= float(info.get("min", 3.0)):
		a["done"] = true
	clip["aspects"][key] = a
	if a["done"]:
		lv.srv_aspect_progress(key, a["q"])

func _mic_near(p: Vector3) -> bool:
	for it in lv.get_tree().get_nodes_in_group("items"):
		if it.type == "mic" and it.net_props.get("rec", false):
			var tip: Vector3 = it.global_transform * Vector3(0, 0, -1.45)
			if tip.distance_to(p) < 6.0:
				return true
	return false

const FUNNY := {PlayerModel.A.KNOCKED: 18.0, PlayerModel.A.DOWNED: 10.0, PlayerModel.A.PANIC: 10.0, PlayerModel.A.SWIM: 6.0, PlayerModel.A.AIR: 2.0, PlayerModel.A.WAVE: 3.0}
const DANGER := ["hunt", "threat", "charge", "steal", "throw", "display"]

## Friends on camera: mildly fun normally, very fun when tumbling/drowning/next to an angry animal.
## Crew members (other than the camera holder) actually visible in this frame: [[player, depth], ...]
func _visible_people(ents: Array, xf: Transform3D, inv: Transform3D, half_h: float, half_v: float, space: PhysicsDirectSpaceState3D, holder: Node) -> Array:
	var out := []
	for p in ents:
		if p.kind != "player" or p == holder:
			continue
		var c: Vector3 = p.global_position + Vector3(0, 0.9, 0)
		var v := inv * c
		if v.z >= -0.3 or -v.z > 35.0:
			continue
		var depth := -v.z
		if absf(v.x / (depth * half_h)) > 1.05 or absf(v.y / (depth * half_v)) > 1.05:
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin, c, 1))
		if hit and xf.origin.distance_to(hit["position"]) < depth - 0.8:
			continue
		out.append([p, depth])
	return out

## Friends on camera: mildly fun normally, very fun when tumbling/drowning/next to an angry animal.
func _people_interest(people: Array, ents: Array) -> float:
	var sum := 0.0
	for pd in people:
		var p: Node = pd[0]
		var close := clampf(1.3 - float(pd[1]) / 25.0, 0.3, 1.3)
		sum += (1.0 + float(FUNNY.get(p.anim, 0.0))) * close
		for a in ents:
			if a is Animal and a.global_position.distance_to(p.global_position) < 6.0:
				sum += (15.0 if a.ASPECTS.get(a.state, "") in DANGER else 3.0) * close
				break
	return sum

# ------------------------------------------------------------------ contract (generic situation checks)
func _need() -> Dictionary:
	return lv.contract.get("need", {})

func _mark_contract(clip: Dictionary) -> void:
	if not clip.get("contract", false):
		clip["contract"] = true
		lv.srv_contract_filmed()

func _contract_event(clip: Dictionary, type: String) -> void:
	if type in _need().get("event", []):
		_mark_contract(clip)

func _contract_frame(clip: Dictionary, people: Array, ents: Array, holder: Node) -> void:
	var need := _need()
	var ok := false
	if need.has("pov"):
		ok = holder != null and holder.kind == need["pov"]
	elif need.has("near"):
		var n: Dictionary = need["near"]
		for pd in people:
			var p: Node = pd[0]
			if n.has("anim") and p.anim != PlayerModel.A.get(String(n["anim"]).to_upper(), -1):
				continue
			var cnt := 0
			for a in ents:
				if a is Animal and a.species == n["species"] and a.global_position.distance_to(p.global_position) < float(n["dist"]):
					if not n.has("state") or a.state in n["state"]:
						cnt += 1
			if cnt >= int(n.get("count", 1)):
				ok = true
				break
	if not ok:
		return
	clip["need_t"] = float(clip.get("need_t", 0.0)) + DT
	var secs := float(need.get("secs", need.get("near", {}).get("secs", 1.0)))
	if clip["need_t"] >= secs:
		_mark_contract(clip)

func _send_feedback(cam: Node, fb: Dictionary) -> void:
	var h: Node = cam.holder()
	var peer := 0
	if h and h.kind == "player":
		peer = h.peer
	elif cam.mount_id():
		for p in Sync.players():
			if p.get("operating") == cam.mount_id() or (p.global_position.distance_to(cam.global_position) < 3.0):
				peer = p.peer
				break
	if peer == 0:
		return
	lv.main().level_rpc_id(peer, "viewfinder", [cam.net_id, fb])

# ------------------------------------------------------------------ events + sound
func on_event(e: Dictionary) -> void:
	e["value"] = EVENT_VALUE.get(e["type"], 0)
	var pos: Vector3 = e["pos"]
	for cid in active:
		var cam := Sync.get_e(cid)
		if cam == null:
			continue
		var clip: Dictionary = clips[active[cid]]
		var visible := false
		if e["data"].get("item", -1) == cid:
			visible = true   # the camera itself got stolen: POV footage
		else:
			var v: Vector3 = cam.global_transform.affine_inverse() * (pos + Vector3(0, 0.8, 0))
			if v.z < -0.3 and -v.z < 45.0:
				var hv := tan(deg_to_rad(62.0 / float(cam.net_props.get("zoom", 1.0))) * 0.5)
				visible = absf(v.x / (-v.z * hv * 1.78)) < 1.1 and absf(v.y / (-v.z * hv)) < 1.1
		if visible:
			var ce := e.duplicate(true)
			ce["t"] = t - clip["start"]
			clip["events"].append(ce)
			_contract_event(clip, e["type"])
	# a stolen camera that starts recording right now: attach when its clip begins
	if e["type"] == "camera_stolen":
		lv.get_tree().create_timer(0.25).timeout.connect(_attach_pov.bind(int(e["data"].get("item", 0)), e.duplicate(true)))

func _attach_pov(cid: int, ce: Dictionary) -> void:
	if not active.has(cid):
		return
	var clip: Dictionary = clips[active[cid]]
	clip["pov"] = "monkey"
	for x in clip["events"]:
		if x["type"] == "camera_stolen":
			return
	ce["t"] = t - clip["start"]
	clip["events"].append(ce)
	_contract_event(clip, ce["type"])

func on_vocal(animal: Node, strength: float) -> void:
	var key: String = animal.species + ".sound"
	for it in lv.get_tree().get_nodes_in_group("items"):
		if it.type != "mic" or not it.net_props.get("rec", false):
			continue
		var tip: Vector3 = it.global_transform * Vector3(0, 0, -1.45)
		var rng_m := 7.0 * strength
		var d := tip.distance_to(animal.center())
		if d > rng_m:
			continue
		var q := clampf(1.15 - d / rng_m, 0.0, 1.0)
		if not mic_caps.has(it.net_id):
			mic_caps[it.net_id] = []
		mic_caps[it.net_id].append({"key": key, "q": q, "t": t})
		var h: Node = it.holder()
		if h and h.kind == "player":
			pass
		lv.srv_aspect_progress(key, q)

## Clips from the given tapes, plus pseudo-clips for sound recorded on the given mics.
func secured_clips(tape_uids: Array, mic_ids: Array) -> Array:
	var out := []
	for uid in tape_uids:
		for id in tape_clips.get(uid, []):
			var c: Dictionary = clips[id]
			if c["offsets"].size() > 3:
				out.append(c)
	for mid in mic_ids:
		var best := {}
		for cap in mic_caps.get(mid, []):
			if cap["q"] > best.get(cap["key"], 0.0):
				best[cap["key"]] = cap["q"]
		if best.is_empty():
			continue
		var asp := {}
		for k in best:
			asp[k] = {"t": 1.0, "qs": best[k], "n": 1, "done": true, "q": best[k], "at": 0.0}
		out.append({"id": 100000 + mid, "audio_only": true, "aspects": asp, "events": [], "dur": 0.0, "frames": PackedFloat32Array(),
			"offsets": PackedInt32Array(), "interest": PackedFloat32Array(), "meta": {}, "pov": "", "operator": "", "sound": true, "cam": "mic", "views": int(best.values().reduce(func(a, b): return a + b, 0.0) * 140.0)})
	return out
