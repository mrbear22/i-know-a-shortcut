class_name DocuPlayer extends Node
## Plays a documentary (or a single clip) inside its own SubViewport/World3D:
## the jungle is regenerated from the seed, entities become puppets driven by the
## recorded poses, the camera follows the recorded camera. UI reads `texture`.

signal subtitle(text: String)
signal info(seg: Dictionary, clip_t: float)
signal finished

const MAX_MAPS := 2
static var _maps := {}

var vp: SubViewport
var world_root: Node3D
var cam: Camera3D
var docu := {}
var seg_i := -1
var seg_t := 0.0
var playing := false
var puppets := {}
var map_key := ""
var _said_after := false

func _ready() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.audio_listener_enable_3d = false
	add_child(vp)
	world_root = Node3D.new()
	vp.add_child(world_root)
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 500
	vp.add_child(cam)
	cam.current = true

func texture() -> ViewportTexture:
	return vp.get_texture()

func play(d: Dictionary) -> void:
	stop()
	docu = d
	_ensure_map(d.get("map", {}))
	seg_i = -1
	playing = true
	Sfx.theme(true)
	_next()

func stop() -> void:
	playing = false
	for p in puppets.values():
		p.queue_free()
	puppets.clear()
	Sfx.theme(false)
	Sfx.hush()

func _ensure_map(m: Dictionary) -> void:
	if m.is_empty():
		return
	var key := "%s:%s" % [m.get("seed", 0), m.get("biome", "jungle")]
	if key == map_key:
		return
	map_key = key
	for c in world_root.get_children():
		c.queue_free()
	var md: MapData
	if _maps.has(key):
		md = _maps[key]
	else:
		md = MapData.generate(int(m["seed"]), m.get("biome", "jungle"))
		_maps[key] = md
		while _maps.size() > MAX_MAPS:
			_maps.erase(_maps.keys()[0])
	MapBuilder.environment(world_root)
	MapBuilder.build(md, world_root, true)
	world_root.set_meta("map", md)

func _map() -> MapData:
	return world_root.get_meta("map") if world_root.has_meta("map") else null

func _next() -> void:
	seg_i += 1
	seg_t = 0.0
	_said_after = false
	for p in puppets.values():
		p.visible = false
	var segs: Array = docu.get("segments", [])
	if seg_i >= segs.size():
		playing = false
		subtitle.emit("")
		Sfx.theme(false)
		finished.emit()
		return
	var s: Dictionary = segs[seg_i]
	_compute_len(s)
	var line: String = s.get("line", "")
	if s["type"] == "title":
		line = ""
	subtitle.emit(line)
	if line != "":
		Sfx.narrate(line)
	info.emit(s, 0.0)

var _len := 0.0
var _after_at := 0.0

## Segment length stretches to fit the narration (the clip holds its last frame).
func _seg_len(s: Dictionary) -> float:
	return _len

func _compute_len(s: Dictionary) -> void:
	var l1 := Sfx.narr_len(s.get("line", "")) if s["type"] != "title" else 0.0
	var l2 := Sfx.narr_len(s.get("after", ""))
	if s["type"] == "clip":
		var w := float(s["t1"]) - float(s["t0"])
		_len = maxf(w, l1 + l2 + 0.8)
		_after_at = maxf(l1 + 0.3, _len - l2 - 0.3)
	else:
		_len = maxf(float(s.get("dur", 4.0)), l1 + 0.8)

func _process(delta: float) -> void:
	if not playing:
		return
	var segs: Array = docu["segments"]
	var s: Dictionary = segs[seg_i]
	seg_t += delta
	match s["type"]:
		"title":
			cam.global_position = Vector3(0, 200, 0)
			cam.look_at(Vector3(0, 300, -1))
		"aerial":
			var m := _map()
			if m:
				var c: Vector3 = m.poi("ruins")["pos"] if seg_i < 3 else m.camp
				var a := seg_t * 0.08 + seg_i
				cam.global_position = c + Vector3(cos(a) * 40.0, 22.0, sin(a) * 40.0)
				cam.look_at(c + Vector3(0, 3, 0))
		"clip":
			var c: Dictionary = docu["clips"].get(s["clip"], docu["clips"].get(str(s["clip"]), {}))
			if c.is_empty():
				_next()
				return
			var ct := minf(float(s["t0"]) + seg_t, float(s["t1"]))
			_apply_clip(c, ct, delta)
			info.emit(s, ct)
			var after: String = s.get("after", "")
			if after != "" and not _said_after and seg_t > _after_at:
				_said_after = true
				subtitle.emit(after)
				Sfx.narrate(after)
	if seg_t >= _seg_len(s):
		_next()

func _frame_index(c: Dictionary, t: float) -> int:
	var offs: PackedInt32Array = c["offsets"]
	var frames: PackedFloat32Array = c["frames"]
	var lo := 0
	var hi := offs.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if frames[offs[mid]] <= t:
			lo = mid
		else:
			hi = mid - 1
	return lo

func _parse(c: Dictionary, i: int) -> Dictionary:
	var offs: PackedInt32Array = c["offsets"]
	var f: PackedFloat32Array = c["frames"]
	var o := offs[i]
	var out := {"t": f[o], "cam": Transform3D(Basis(Quaternion(f[o + 4], f[o + 5], f[o + 6], f[o + 7]).normalized()), Vector3(f[o + 1], f[o + 2], f[o + 3])), "fov": f[o + 8], "ents": {}}
	var n := int(f[o + 9])
	var p := o + 10
	for k in n:
		out["ents"][int(f[p])] = f.slice(p + 1, p + 11)
		p += 11
	return out

func _apply_clip(c: Dictionary, t: float, delta: float) -> void:
	var offs: PackedInt32Array = c["offsets"]
	if offs.size() == 0:
		return
	var i := _frame_index(c, t)
	var a := _parse(c, i)
	var b := _parse(c, mini(i + 1, offs.size() - 1))
	var span: float = b["t"] - a["t"]
	var k := clampf((t - a["t"]) / span, 0.0, 1.0) if span > 0.001 else 0.0
	if span > 0.5:
		k = 0.0   # gap between trimmed windows: don't interpolate across it
	var ca: Transform3D = a["cam"]
	var cb: Transform3D = b["cam"]
	cam.global_transform = ca.interpolate_with(cb, k).translated_local(Vector3(0, 0.02, -0.62))
	cam.fov = lerpf(a["fov"], b["fov"], k)
	var meta: Dictionary = c["meta"]
	var seen := {}
	var own_cam := int(c.get("cam_id", -1))
	for id in a["ents"]:
		if id == own_cam:
			continue
		var pa: PackedFloat32Array = a["ents"][id]
		var pb: PackedFloat32Array = b["ents"].get(id, pa)
		var pup := _puppet(id, meta)
		if pup == null:
			continue
		seen[id] = true
		pup.visible = true
		var pos := Sync.pose_pos(pa).lerp(Sync.pose_pos(pb), k)
		var q := Sync.pose_quat(pa).slerp(Sync.pose_quat(pb), k)
		pup.global_transform = Transform3D(Basis(q), pos)
		var model: Node = pup.get_child(0)
		if model.has_method("animate"):
			model.animate(int(pa[7]), pa[8], pa[9], delta)
	for id in puppets:
		if not seen.has(id):
			puppets[id].visible = false

func _puppet(id: int, meta: Dictionary) -> Node3D:
	if puppets.has(id):
		return puppets[id]
	var m = meta.get(id, meta.get(str(id)))
	if m == null:
		return null
	var kind: String = m[0]
	var data: Dictionary = m[1]
	var root := Node3D.new()
	var model: Node3D
	match kind:
		"player":
			model = PlayerModel.new(data.get("look", {}))
		"item":
			model = ItemModels.build(data.get("type", "ball"))[0]
		"monkey":
			model = MonkeyModel.new(data.get("baby", false))
		"croc":
			model = CrocModel.new()
		"cassowary":
			model = CassModel.new()
		_:
			model = Node3D.new()
	root.add_child(model)
	world_root.add_child(root)
	puppets[id] = root
	return root
