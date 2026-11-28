class_name Animal extends CharacterBody3D
## Base for all animals: host-side state machine + steering, client-side interpolation.
## Subclasses implement _build(), _think(delta) and fill ASPECTS (state -> aspect id).
## The current aspect is what footage evaluation and binoculars read.

var net_id := 0
var kind := ""
var spawn_data := {}
var net_props := {}

var species := ""
var model: Node3D
var size := 1.0                 # rough visible height, for footage framing
var home := Vector3.ZERO
var state := ""
var st_t := 0.0
var st_len := 3.0
var target := Vector3.ZERO
var anim := 0
var a1 := 0.0
var speed := 0.0
var rng := RandomNumberGenerator.new()
var vocal_cd := 3.0
var startle_t := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _tp := Vector3.ZERO
var _tq := Quaternion.IDENTITY
var _has_t := false
var _yaw := 0.0
var ASPECTS := {}               # state -> aspect key suffix

func setup(data: Dictionary) -> void:
	home = data.get("home", Vector3.ZERO)
	rng.seed = int(data.get("seed", randi()))
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(55)
	_build(data)

func _build(_data: Dictionary) -> void:
	pass

func _ready() -> void:
	_yaw = rotation.y
	_last_pos = global_position
	if Net.is_server():
		_enter_initial()

func _enter_initial() -> void:
	pass

func is_local_authority() -> bool:
	return Net.is_server()

func net_should_send() -> bool:
	return true

func net_state() -> PackedFloat32Array:
	return Sync.make_pose(self, anim, speed, a1)

func net_apply(s: PackedFloat32Array) -> void:
	_tp = Sync.pose_pos(s)
	_tq = Sync.pose_quat(s)
	anim = int(s[7])
	speed = s[8]
	a1 = s[9]
	if not _has_t:
		global_position = _tp
		quaternion = _tq
	_has_t = true

func level() -> Node:
	return get_node("/root/Main").level

func map() -> MapData:
	var lv := level()
	return lv.map if lv and "map" in lv else null

func aspect() -> String:
	var a: String = ASPECTS.get(state, "")
	return "%s.%s" % [species, a] if a != "" else ""

func behavior_label() -> String:
	var a := aspect()
	if a == "":
		return "Відпочиває"
	return SpeciesDB.aspect(a).get("name", a)

func center() -> Vector3:
	return global_position + Vector3(0, size * 0.5, 0)

# ------------------------------------------------------------------ loop
func _physics_process(delta: float) -> void:
	if Net.is_server():
		st_t += delta
		vocal_cd -= delta
		startle_t = maxf(0.0, startle_t - delta)
		_think(delta)
		_move(delta)
	elif _has_t:
		var k := 1.0 - exp(-delta * 12.0)
		global_position = global_position.lerp(_tp, k)
		quaternion = quaternion.slerp(_tq, k)
	if model:
		model.animate(anim, speed, a1, delta)

func _think(_delta: float) -> void:
	pass

func set_state(s: String, length := 3.0) -> void:
	state = s
	st_t = 0.0
	st_len = length

## Moves horizontally toward target with given speed; returns true when arrived.
var _want := Vector3.ZERO
func go(p: Vector3, spd: float, arrive := 0.8) -> bool:
	var d := Vector3(p.x - global_position.x, 0, p.z - global_position.z)
	if d.length() < arrive:
		_want = Vector3.ZERO
		return true
	_want = d.normalized() * spd
	return false

func stop() -> void:
	_want = Vector3.ZERO

func face(p: Vector3) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		_yaw = atan2(-d.x, -d.z)

func _move(delta: float) -> void:
	var m := map()
	var w := _want
	if m and w.length() > 0.01 and not can_enter_water():
		var nxt := global_position + w.normalized() * 1.2
		if m.is_water(nxt.x, nxt.z) or not m.in_bounds(nxt.x, nxt.z, 0.79):
			w = Vector3.ZERO
			_on_blocked()
	velocity.x = lerpf(velocity.x, w.x, 1.0 - exp(-8.0 * delta))
	velocity.z = lerpf(velocity.z, w.z, 1.0 - exp(-8.0 * delta))
	velocity.y -= 18.0 * delta
	move_and_slide()
	if is_on_floor():
		velocity.y = 0.0
	if w.length() > 0.1:
		_yaw = atan2(-w.x, -w.z)
	rotation.y = lerp_angle(rotation.y, _yaw, 1.0 - exp(-8.0 * delta))
	speed = Vector2(velocity.x, velocity.z).length()
	# stuck detection
	if w.length() > 0.5:
		if global_position.distance_to(_last_pos) < 0.02:
			_stuck_t += delta
			if _stuck_t > 1.2:
				_stuck_t = 0.0
				_on_blocked()
		else:
			_stuck_t = 0.0
	_last_pos = global_position
	if global_position.y < -20.0 and m:
		global_position = m.ground(home) + Vector3(0, 1, 0)

func can_enter_water() -> bool:
	return false

func _on_blocked() -> void:
	set_state(_idle_state(), rng.randf_range(1.0, 2.0))

func _idle_state() -> String:
	return "idle"

# ------------------------------------------------------------------ senses & helpers
func players_near(r: float) -> Array:
	var out := []
	for p in Sync.players():
		if not p.downed and p.global_position.distance_to(global_position) < r:
			out.append(p)
	return out

func nearest_player(r: float) -> Node:
	var best: Node = null
	var bd := r
	for p in Sync.players():
		if p.downed:
			continue
		var d: float = p.global_position.distance_to(global_position)
		if d < bd:
			bd = d
			best = p
	return best

func vocalize(sound: String, strength := 1.0) -> void:
	vocal_cd = rng.randf_range(5.0, 10.0)
	var main := get_node("/root/Main")
	main.fx_all(sound, global_position + Vector3(0, size * 0.6, 0))
	var lv := level()
	if lv and lv.has_method("srv_vocal"):
		lv.srv_vocal(self, strength)

func event(type: String, data := {}) -> void:
	var lv := level()
	if lv and lv.has_method("srv_event"):
		data["animal"] = net_id
		data["species"] = species
		lv.srv_event(type, data)

func hit_player(p: Node, dmg: int, push: float, cause: String) -> void:
	var dir: Vector3 = (p.global_position - global_position)
	dir.y = 0
	dir = dir.normalized()
	get_node("/root/Main").actions.srv_hit_player(p, dir * push + Vector3(0, push * 0.6, 0), dmg)
	event("knocked_" + species, {"player": p.peer})

## Airhorn and similar: subclasses decide how to react.
func startle(from: Vector3) -> void:
	startle_t = 4.0

## A player shoved/slapped us or hit us with a thrown item.
func shoved(by: Node) -> void:
	startle(by.global_position)

func flee_point(from: Vector3, dist: float) -> Vector3:
	var m := map()
	var away := global_position - from
	away.y = 0
	if away.length() < 0.1:
		away = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
	away = away.normalized()
	for k in 8:
		var a := rng.randf_range(-0.7, 0.7) * (1.0 + k * 0.25)
		var p := global_position + away.rotated(Vector3.UP, a) * dist
		if m == null or m.walkable(p.x, p.z):
			return p
	return global_position + away * 4.0
