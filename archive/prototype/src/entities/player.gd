extends CharacterBody3D
## Explorer character. The owning peer simulates movement (client-authoritative for
## responsiveness); everything that touches the shared world goes through Actions on the host.

const WALK := 4.2
const RUN := 6.9
const SWIM := 2.4
const JUMP := 5.4
const GRAV := 15.0
const SENS := 0.0024
const A := PlayerModel.A

var net_id := 0
var kind := "player"
var spawn_data := {}
var net_props := {}
var peer := 0

var model: PlayerModel
var look_yaw := 0.0
var look_pitch := 0.0
var anim := 0
var speed_h := 0.0
var hearts := 3
var downed := false
var knock_t := 0.0
var wave_t := 0.0
var in_water := false
var aiming := false
var zoom := 1.0
var operating := 0              # tripod entity id being operated
var op_yaw := 0.0
var op_pitch := 0.0
var revive_t := 0.0
# feel / juice (local only)
var stamina := 1.0
var exhausted := false
var crouch := false
var trauma := 0.0
var vf_shake := Vector2.ZERO
var _bob := 0.0
var _land_dip := 0.0
var _air_vy := 0.0
var _was_floor := true
var _eye := 1.55
var _jolt := Vector3.ZERO
var _jolt_t := 2.0
var _vf_rot := Vector3.ZERO
var filming := false            # holding LMB with a camera: camera raised, recording
var _rec_req_t := 0.0
var _shove_cd := 0.0
var punch_t := 0.0
var _pivot_pos := Vector3.INF
var _land_y := 0.0
var _land_v := 0.0
var _bob_amp := 0.0
var _shake_n := FastNoiseLite.new()
var _tp := Vector3.ZERO
var _tq := Quaternion.IDENTITY
var _has_t := false
var _send_t := 0.0
var _label: Label3D

var cam_pivot: Node3D
var spring: SpringArm3D
var cam: Camera3D
var view_cam: Camera3D
var ray: RayCast3D
var target: Node = null         # current interaction target (local)

func setup(data: Dictionary) -> void:
	peer = int(data["peer"])
	collision_layer = 2
	collision_mask = 1 | 8
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)
	model = PlayerModel.new(Net.players.get(peer, {}).get("look", data.get("look", {})))
	add_child(model)

func _ready() -> void:
	Net.players_changed.connect(_on_players_changed)
	if is_local_authority():
		_build_camera()
		look_yaw = rotation.y
	else:
		_label = Label3D.new()
		_label.text = Net.pname(peer)
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.position = Vector3(0, 2.3, 0)
		_label.font_size = 42
		_label.outline_size = 10
		_label.modulate = Color("fff6df")
		_label.no_depth_test = true
		add_child(_label)

func _on_players_changed() -> void:
	if Net.players.has(peer):
		model.set_look(Net.players[peer].get("look", {}))
		if _label:
			_label.text = Net.pname(peer)

func is_local_authority() -> bool:
	return peer == Net.my_id()

func net_should_send() -> bool:
	return true

func net_state() -> PackedFloat32Array:
	return Sync.make_pose(self, anim, look_pitch, speed_h)

func net_apply(s: PackedFloat32Array) -> void:
	_tp = Sync.pose_pos(s)
	_tq = Sync.pose_quat(s)
	anim = int(s[7])
	look_pitch = s[8]
	speed_h = s[9]
	if not _has_t:
		global_position = _tp
		quaternion = _tq
	_has_t = true

func on_prop(key: String, value) -> void:
	if key == "downed" and not is_local_authority():
		downed = value

func held_id() -> int:
	return int(net_props.get("held", 0))

func held_item() -> Node:
	return Sync.get_e(held_id()) if held_id() else null

func held_type() -> String:
	var it := held_item()
	return it.type if it else ""

func main() -> Node:
	return get_node("/root/Main")

# ------------------------------------------------------------------ camera rig (local only)
func _build_camera() -> void:
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 1.55, 0)
	add_child(cam_pivot)
	cam_pivot.top_level = true
	spring = SpringArm3D.new()
	spring.spring_length = 3.9
	spring.margin = 0.25
	spring.collision_mask = 1
	spring.position = Vector3(0.45, 0.2, 0)
	var sph := SphereShape3D.new()
	sph.radius = 0.2
	spring.shape = sph
	cam_pivot.add_child(spring)
	cam = Camera3D.new()
	cam.fov = 68
	cam.far = 400
	spring.add_child(cam)
	if not _locked():
		cam.current = true
	view_cam = Camera3D.new()
	view_cam.far = 400
	view_cam.top_level = true
	add_child(view_cam)
	ray = RayCast3D.new()
	ray.collision_mask = 1 | 2 | 4
	ray.add_exception(self)
	ray.enabled = true
	cam.add_child(ray)

func _unhandled_input(event: InputEvent) -> void:
	if not is_local_authority() or main().ui_blocking() or _locked():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s := SENS / (zoom if aiming else 1.0)
		if operating:
			op_yaw -= event.relative.x * s
			op_pitch = clampf(op_pitch - event.relative.y * s, -1.2, 1.0)
		else:
			look_yaw -= event.relative.x * s
			look_pitch = clampf(look_pitch - event.relative.y * s, -1.35, 1.25)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _locked() -> bool:
	var lv = main().level
	return lv != null and lv.get("input_locked") == true

# ------------------------------------------------------------------ simulation
func _physics_process(delta: float) -> void:
	if is_local_authority():
		_local_physics(delta)
	elif _has_t:
		var k := 1.0 - exp(-delta * 14.0)
		global_position = global_position.lerp(_tp, k)
		quaternion = quaternion.slerp(_tq, k)
	var holding := held_id() != 0 and not aiming
	model.animate(anim, look_pitch, speed_h, delta, holding)
	if _label:
		_label.visible = not downed or fmod(Time.get_ticks_msec() / 400.0, 2.0) > 0.5

var _yaw_synced := false

func _local_physics(delta: float) -> void:
	if not _yaw_synced:
		# spawn yaw is applied after _ready(): start with the camera behind the character
		_yaw_synced = true
		look_yaw = rotation.y
	var lv = main().level
	var map: MapData = lv.get("map") if lv else null
	var blocked: bool = main().ui_blocking() or _locked()
	knock_t = maxf(0.0, knock_t - delta)
	wave_t = maxf(0.0, wave_t - delta)
	punch_t = maxf(0.0, punch_t - delta)
	var wl := map.wl if map else -100.0
	var was_water := in_water
	in_water = map != null and global_position.y < wl - 0.75 and map.height_at(global_position.x, global_position.z) < wl - 0.6
	if in_water and not was_water:
		Sfx.play_at("splash", global_position)
		main().actions.request("event", ["fell_water"])
	var input := Vector2.ZERO
	var can_move := not blocked and knock_t <= 0.0 and not downed and operating == 0
	if can_move:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	crouch = can_move and Input.is_action_pressed("crouch") and not in_water
	var wants_sprint := Input.is_action_pressed("sprint") and not aiming and not in_water and not crouch and input.length() > 0.1
	if stamina <= 0.0:
		exhausted = true
	elif stamina > 0.35:
		exhausted = false
	var sprint := wants_sprint and not exhausted
	stamina = clampf(stamina + (-0.22 if sprint else (0.16 if speed_h < 0.5 else 0.11)) * delta, 0.0, 1.0)
	var spd := SWIM if in_water else (RUN if sprint else WALK)
	if crouch:
		spd *= 0.45
	if aiming:
		spd *= 0.55
	var dir := (Basis(Vector3.UP, look_yaw) * Vector3(input.x, 0, input.y))
	if knock_t <= 0.0:
		var target_v := dir * spd
		var accel := 12.0 if is_on_floor() or in_water else 3.0
		velocity.x = lerpf(velocity.x, target_v.x, 1.0 - exp(-accel * delta))
		velocity.z = lerpf(velocity.z, target_v.z, 1.0 - exp(-accel * delta))
	if in_water:
		var target_y := wl - 0.95
		velocity.y = lerpf(velocity.y, (target_y - global_position.y) * 4.0, 1.0 - exp(-6.0 * delta))
		if can_move and Input.is_action_just_pressed("jump"):
			velocity.y = 3.5
	else:
		velocity.y -= GRAV * delta
		if can_move and is_on_floor() and Input.is_action_just_pressed("jump") and stamina > 0.08:
			velocity.y = JUMP
			stamina = maxf(0.0, stamina - 0.08)
	if not is_on_floor():
		_air_vy = minf(_air_vy, velocity.y)
	move_and_slide()
	if is_on_floor() and not _was_floor:
		var impact := clampf(-_air_vy / 12.0, 0.0, 1.0)
		_land_v -= impact * 3.2
		trauma = minf(1.0, trauma + impact * 0.45)
		_air_vy = 0.0
	_was_floor = is_on_floor()
	if global_position.y < -30.0:
		global_position = lv.call("respawn_point") if lv and lv.has_method("respawn_point") else Vector3(0, 5, 0)
		velocity = Vector3.ZERO
	# body turns toward movement; faces the camera direction only while filming/aiming
	if not downed:
		if filming or aiming or operating:
			rotation.y = lerp_angle(rotation.y, look_yaw, 1.0 - exp(-18.0 * delta))
		elif input.length() > 0.1:
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-11.0 * delta))
	speed_h = Vector2(velocity.x, velocity.z).length()
	# animation state
	if downed:
		anim = A.DOWNED
	elif knock_t > 0.0:
		anim = A.KNOCKED
	elif in_water:
		anim = A.SWIM
	elif not is_on_floor():
		anim = A.AIR
	elif aiming or operating or filming:
		anim = A.AIM
	elif punch_t > 0.0:
		anim = A.PUNCH
	elif wave_t > 0.0:
		anim = A.WAVE
	elif crouch:
		anim = A.CROUCH
	elif speed_h > 5.0:
		anim = A.RUN
	elif speed_h > 0.4:
		anim = A.WALK
	else:
		anim = A.IDLE
	if not _locked():
		_update_camera(delta)
	if not blocked:
		_handle_actions(delta)
	else:
		aiming = false

func _update_camera(delta: float) -> void:
	trauma = maxf(0.0, trauma - delta * 1.4)
	_land_dip = lerpf(_land_dip, 0.0, 1.0 - exp(-delta * 7.0))
	var eye_t := 0.7 if downed else (1.25 if crouch else 1.8)
	_eye = lerpf(_eye, eye_t, 1.0 - exp(-delta * 10.0))
	# camera rig trails the character a little (it drifts inside the frame instead of being glued)
	var target := global_position + Vector3(0, _eye, 0)
	if _pivot_pos == Vector3.INF or _pivot_pos.distance_to(target) > 6.0:
		_pivot_pos = target
	var hk := 1.0 - exp(-delta * 9.0)
	var vk := 1.0 - exp(-delta * 6.0)
	_pivot_pos = Vector3(lerpf(_pivot_pos.x, target.x, hk), lerpf(_pivot_pos.y, target.y, vk), lerpf(_pivot_pos.z, target.z, hk))
	# landing: damped spring instead of a snap
	_land_v += (-90.0 * _land_y - 14.0 * _land_v) * delta
	_land_y += _land_v * delta
	cam_pivot.global_position = _pivot_pos + Vector3(0, _land_y, 0)
	cam_pivot.rotation = Vector3(look_pitch, look_yaw, 0)
	# footstep bob: smooth dip per step + gentle sway/roll, eased in and out with speed
	var moving := is_on_floor() and speed_h > 0.4
	var running := anim == A.RUN
	if moving:
		_bob += delta * speed_h * (1.45 if not crouch else 1.15)
	var amp_t := 0.0
	if moving:
		amp_t = 0.085 if running else (0.03 if crouch else 0.04)
	_bob_amp = lerpf(_bob_amp, amp_t, 1.0 - exp(-delta * 5.0))
	cam.v_offset = (cos(_bob * 2.0) - 1.0) * 0.5 * _bob_amp
	cam.h_offset = sin(_bob) * _bob_amp * 0.45
	var tt := Time.get_ticks_msec() / 1000.0
	var sh := trauma * trauma
	var roll := sin(_bob) * _bob_amp * 0.16
	cam.rotation = Vector3(_shake_n.get_noise_2d(tt * 14.0, 0.0) * 0.05 * sh, _shake_n.get_noise_2d(0.0, tt * 14.0) * 0.05 * sh, roll + _shake_n.get_noise_2d(tt * 14.0, 50.0) * 0.07 * sh)
	# camera squeezed against a wall/tree: hide our own body instead of looking through the hat
	model.visible = spring.get_hit_length() > 1.1 or view_cam.current
	var fov_t := 68.0 + (9.0 if running else 0.0) - (4.0 if crouch else 0.0)
	cam.fov = lerpf(cam.fov, fov_t, 1.0 - exp(-delta * 6.0))
	var ht := held_type()
	var view_item: Node = null
	if operating:
		var tri := Sync.get_e(operating)
		var cam_id := int(tri.net_props.get("cam", 0)) if tri else 0
		view_item = Sync.get_e(cam_id) if cam_id else null
		if view_item == null:
			operating = 0
	elif aiming and ItemDB.behavior(ht) in ["camera", "binoculars"]:
		view_item = held_item()
	if view_item:
		var fov := 62.0 / (zoom if view_item.def.get("use") != "binoculars" else 6.0)
		view_cam.global_transform = view_item.global_transform.translated_local(Vector3(0, 0.02, -0.62))
		if not operating:
			view_cam.global_transform.basis = view_cam.global_transform.basis * Basis.from_euler(_handheld_shake(delta))
		if view_item.def.get("use") == "binoculars":
			view_cam.global_transform = Transform3D(Basis.from_euler(Vector3(look_pitch, look_yaw, 0)), global_position + Vector3(0, 1.6, 0))
		view_cam.fov = lerpf(view_cam.fov, fov, 1.0 - exp(-delta * 12.0))
		view_cam.current = true
	else:
		cam.current = true

## Comedic handheld camera: breathing sway, walk wobble, random "oops" jolts,
## everything amplified by zoom. Also nudges the viewfinder overlay.
func _handheld_shake(delta: float) -> Vector3:
	var t := Time.get_ticks_msec() / 1000.0
	var z := 1.0 + (zoom - 1.0) * 0.45
	var breath := Vector3(sin(t * 1.3) * 0.006, sin(t * 0.9 + 1.0) * 0.008, sin(t * 0.7) * 0.004)
	var walk := Vector3(absf(sin(_bob)) * 0.035, sin(_bob * 0.5) * 0.04, sin(_bob * 0.5) * 0.05) * clampf(speed_h / 4.0, 0.0, 1.6)
	_jolt_t -= delta
	if _jolt_t <= 0.0:
		_jolt_t = randf_range(1.8, 4.5)
		_jolt = Vector3(randf_range(-0.05, 0.05), randf_range(-0.06, 0.06), randf_range(-0.09, 0.09))
	_jolt = _jolt.lerp(Vector3.ZERO, 1.0 - exp(-delta * 5.0))
	var sh := trauma * trauma
	var target := (breath + walk + _jolt) * z + Vector3(sin(t * 31.0), sin(t * 27.0), sin(t * 19.0)) * 0.05 * sh
	_vf_rot = _vf_rot.lerp(target, 1.0 - exp(-delta * 18.0))
	vf_shake = Vector2(-_vf_rot.y, _vf_rot.x) * 260.0
	return _vf_rot

func hold_transform(item: Node) -> Transform3D:
	var yb := Basis(Vector3.UP, rotation.y)
	var t: String = item.type
	if anim == A.AIM and ItemDB.behavior(t) in ["camera", "binoculars"]:
		var anc: Vector3 = model.aim_anchor() if model.has_method("aim_anchor") else Vector3(0, 1.5, -0.42)
		return Transform3D(yb * Basis(Vector3.RIGHT, look_pitch), global_position + yb * (anc + Vector3(0, model.position.y, 0)) + Vector3(0, sin(look_pitch) * 0.3, 0))
	var hp: Vector3 = model.hand_r.global_position
	match ItemDB.behavior(t):
		"mic":
			return Transform3D(yb * Basis(Vector3.RIGHT, 0.45 + look_pitch * 0.6), hp)
		"tripod":
			return Transform3D(yb * Basis(Vector3.RIGHT, -1.35), hp + yb * Vector3(0, 0, -0.1))
		"camera":
			return Transform3D(yb * Basis(Vector3.RIGHT, look_pitch * 0.7), hp + Vector3(0, 0.06, 0))
	return Transform3D(yb, hp)

# ------------------------------------------------------------------ actions (local input -> host requests)
func _find_target() -> Node:
	ray.target_position = Vector3(0, 0, -(spring.get_hit_length() + 3.2))
	ray.force_raycast_update()
	var t: Node = null
	if ray.is_colliding():
		var c = ray.get_collider()
		if c and c.global_position.distance_to(global_position) < 4.0:
			if c.get("kind") == "item" and c.net_props.get("holder", 0) == 0:
				t = c
			elif c.get("kind") == "player" and c.downed:
				t = c
			elif c.is_in_group("station"):
				t = c
			elif c.get_parent() and c.get_parent().is_in_group("station"):
				t = c.get_parent()
	if t == null:
		var best := 1.8
		var fwd := -global_transform.basis.z
		for e in Sync.entities.values():
			if not is_instance_valid(e) or e == self:
				continue
			if e.kind == "item" and e.net_props.get("holder", 0) == 0:
				var d: float = e.global_position.distance_to(global_position + fwd * 0.6 + Vector3(0, 0.4, 0))
				if d < best:
					best = d
					t = e
			elif e.kind == "player" and e.downed and e.global_position.distance_to(global_position) < 2.2:
				t = e
				break
	return t

func prompt() -> String:
	if downed:
		return "Без тями — чекайте на допомогу"
	if operating:
		return "[E] Відійти від штатива"
	if target == null:
		return ""
	var ht := held_type()
	if target.get("kind") == "player":
		return "[E] Підняти %s (утримуйте)" % Net.pname(target.peer)
	if target.is_in_group("station"):
		return target.prompt()
	if target.get("kind") == "item":
		var tt: String = target.type
		var nm := ItemDB.iname(tt)
		if ItemDB.behavior(ht) == "tape" and ItemDB.behavior(tt) == "camera":
			return "[E] Вставити касету"
		if ItemDB.behavior(ht) == "camera" and ItemDB.behavior(tt) == "tripod" and int(target.net_props.get("cam", 0)) == 0:
			return "[E] На штатив"
		if ItemDB.behavior(tt) == "tripod" and int(target.net_props.get("cam", 0)) != 0 and held_id() == 0:
			return "[E] Стати за камеру"
		if ItemDB.behavior(tt) == "camera" and target.net_props.get("mount", 0) != 0 and held_id() == 0:
			return "[E] Зняти камеру"
		return "[E] %s" % nm
	return ""

func _handle_actions(delta: float) -> void:
	var act: Node = main().actions
	target = null if downed else _find_target()
	if downed or knock_t > 0.0:
		aiming = false
		return
	var ht := held_type()
	var hid := held_id()
	# tripod operation mode
	if operating:
		aiming = false
		var tri := Sync.get_e(operating)
		var cam_id := int(tri.net_props.get("cam", 0)) if tri else 0
		var cam_e := Sync.get_e(cam_id)
		if cam_e == null or tri == null or tri.global_position.distance_to(global_position) > 3.0 or Input.is_action_just_pressed("interact") or Input.is_action_just_pressed("aim"):
			operating = 0
			return
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 0.08
			act.request("aim_tripod", [operating, op_yaw, op_pitch])
		if Input.is_action_just_pressed("use"):
			act.request("toggle", [cam_id])
		_zoom_input(cam_e, act)
		return
	aiming = Input.is_action_pressed("aim") and ItemDB.behavior(ht) in ["camera", "binoculars"]
	if Input.is_action_just_pressed("interact") and target:
		if target.get("kind") == "item":
			var tt: String = target.type
			if ItemDB.behavior(ht) == "tape" and ItemDB.behavior(tt) == "camera":
				act.request("load_tape", [hid, target.net_id])
			elif ItemDB.behavior(ht) == "camera" and ItemDB.behavior(tt) == "tripod" and int(target.net_props.get("cam", 0)) == 0:
				act.request("mount", [hid, target.net_id])
			elif ItemDB.behavior(tt) == "tripod" and int(target.net_props.get("cam", 0)) != 0 and hid == 0:
				operating = target.net_id
				op_yaw = look_yaw
				op_pitch = 0.0
			else:
				act.request("pickup", [target.net_id])
		elif target.is_in_group("station"):
			target.interact(self)
	if target and target.get("kind") == "player" and Input.is_action_pressed("interact"):
		revive_t += delta
		if revive_t > 2.0:
			revive_t = 0.0
			act.request("revive", [target.net_id])
	else:
		revive_t = 0.0
	if Input.is_action_just_pressed("throw"):
		if hid:
			var dir := Basis.from_euler(Vector3(look_pitch + 0.25, look_yaw, 0)) * Vector3(0, 0, -1)
			act.request("throw", [hid, dir])
		elif target and target.get("kind") == "item" and target.def.get("use") == "tripod":
			act.request("pickup", [target.net_id])
	if Input.is_action_just_pressed("drop") and hid:
		act.request("drop", [hid])
	if Input.is_action_just_pressed("emote"):
		wave_t = 1.6
	if Input.is_action_just_pressed("ping") or Input.is_action_just_pressed("ping_m"):
		var p := global_position + Vector3(0, 1, 0)
		if ray.is_colliding():
			p = ray.get_collision_point()
		act.request("ping", [p])
	var it := held_item()
	if it == null:
		filming = false
		_shove_cd -= delta
		if Input.is_action_just_pressed("use") and _shove_cd <= 0.0:
			_shove_cd = 0.6
			punch_t = 0.35
			act.request("shove", [])
		return
	# hold LMB = record (camera / mic); release = stop
	var use_kind: String = it.def.get("use", "")
	if use_kind in ["camera", "mic"]:
		var want := Input.is_action_pressed("use")
		filming = want and use_kind == "camera"
		if want and use_kind == "camera" and float(it.net_props.get("tape", 0.0)) <= 0.0:
			want = false
		if want != bool(it.net_props.get("rec", false)) and _rec_req_t <= 0.0:
			_rec_req_t = 0.15
			act.request("rec", [hid, want])
		_rec_req_t -= delta
	else:
		filming = false
	if Input.is_action_just_pressed("use"):
		match it.def.get("use", ""):
			"horn":
				act.request("horn", [hid])
			"medkit":
				var tgt: int = target.net_id if target and target.get("kind") == "player" else net_id
				act.request("medkit", [hid, tgt])
			"binoculars":
				if aiming:
					act.request("tag", [global_position + Vector3(0, 1.6, 0), Basis.from_euler(Vector3(look_pitch, look_yaw, 0)) * Vector3(0, 0, -1)])
			"bait":
				act.request("throw", [hid, Basis.from_euler(Vector3(look_pitch + 0.3, look_yaw, 0)) * Vector3(0, 0, -1)])
	if aiming and it.is_camera():
		_zoom_input(it, act)
	elif not aiming and it.is_camera():
		zoom = float(it.net_props.get("zoom", 1.0))

func _zoom_input(cam_e: Node, act: Node) -> void:
	var zmax := float(cam_e.def.get("zoom_max", 4.0))
	var z := zoom
	if Input.is_action_just_released("zoom_in") or Input.is_action_just_pressed("zoom_in"):
		z = minf(zmax, z * 1.25)
	if Input.is_action_just_released("zoom_out") or Input.is_action_just_pressed("zoom_out"):
		z = maxf(1.0, z / 1.25)
	if not is_equal_approx(z, zoom):
		zoom = z
		act.request("zoom", [cam_e.net_id, zoom])

# ------------------------------------------------------------------ hits (called on owner)
func apply_hit(impulse: Vector3, dmg: int) -> void:
	if downed:
		return
	velocity = impulse
	knock_t = 1.3
	trauma = 1.0
	Sfx.play_at("hit", global_position)
	if held_id():
		main().actions.request("drop", [held_id()])
	operating = 0
	hearts -= dmg
	if hearts <= 0:
		hearts = 0
		downed = true
		aiming = false
	main().actions.request("status", [hearts, downed])
	main().hud.flash_damage()

func revive(new_hearts: int) -> void:
	downed = false
	hearts = new_hearts
	knock_t = 0.0
	main().actions.request("status", [hearts, downed])

func teleport(p: Vector3, yaw: float) -> void:
	global_position = p
	look_yaw = yaw
	rotation.y = yaw
	velocity = Vector3.ZERO
