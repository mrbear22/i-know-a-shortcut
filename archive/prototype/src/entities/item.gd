extends RigidBody3D
## Physical item. Simulated by the host; clients interpolate. When held (props.holder) or
## mounted on a tripod (props.mount) it follows that entity on every peer locally.
## Props: holder, mount, cam (tripod), rec, tape, tape_type, zoom, charges.

var net_id := 0
var kind := "item"
var spawn_data := {}
var net_props := {}
var type := ""
var def := {}
var model: Node3D
var aim_yaw := 0.0       # tripod-mounted camera aim (host + operator)
var aim_pitch := 0.0
var thrower := 0         # entity id that threw this (for hit attribution)
var thrown_t := 0.0
var _tp := Vector3.ZERO
var _tq := Quaternion.IDENTITY
var _has_t := false
var _led: Node3D
var _last_sent := Vector3.INF
var _idle_send := 0
var _shape: CollisionShape3D

func setup(data: Dictionary) -> void:
	type = data["type"]
	def = Content.definition("item", type)
	var built := ItemModels.build(type)
	model = built[0]
	add_child(model)
	_led = model.get_node_or_null("Led")
	_shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = built[1]
	_shape.shape = bs
	if def.get("use") == "tripod":
		_shape.position = Vector3(0, built[1].y * 0.5, 0)
	add_child(_shape)
	mass = float(def.get("mass", 0.5))
	collision_layer = 4
	collision_mask = 1 | 2 | 4 | 8
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 3
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.bounce = 0.25
	physics_material_override.friction = 0.9
	can_sleep = true
	add_to_group("items")

func _ready() -> void:
	if not Net.is_server():
		freeze = true
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		collision_layer = 4
	else:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body_entered.connect(_on_body_entered)
	if net_props.has("aim_yaw"):
		aim_yaw = net_props["aim_yaw"]

func is_local_authority() -> bool:
	return Net.is_server()

func net_should_send() -> bool:
	# Sleeping, unheld items don't need 20 Hz updates.
	if holder_id() != 0 or mount_id() != 0:
		return true
	if global_position.distance_squared_to(_last_sent) > 0.0004 or linear_velocity.length_squared() > 0.01:
		_last_sent = global_position
		_idle_send = 0
		return true
	_idle_send += 1
	return _idle_send % 20 == 0

func net_state() -> PackedFloat32Array:
	return Sync.make_pose(self, 0, float(net_props.get("zoom", 1.0)), 1.0 if net_props.get("rec", false) else 0.0)

func net_apply(s: PackedFloat32Array) -> void:
	_tp = Sync.pose_pos(s)
	_tq = Sync.pose_quat(s)
	if not _has_t:
		global_position = _tp
		quaternion = _tq
	_has_t = true

func holder_id() -> int:
	return int(net_props.get("holder", 0))

func mount_id() -> int:
	return int(net_props.get("mount", 0))

func holder() -> Node:
	return Sync.get_e(holder_id()) if holder_id() else null

func on_prop(key: String, _value) -> void:
	if key in ["holder", "mount"] and Net.is_server():
		var attached := holder_id() != 0 or mount_id() != 0
		freeze = attached
		collision_layer = 0 if attached else 4
		collision_mask = 0 if attached else (1 | 2 | 4 | 8)
		if not attached:
			sleeping = false

func _physics_process(delta: float) -> void:
	thrown_t = maxf(0.0, thrown_t - delta)
	var h := holder()
	if h and h.has_method("hold_transform"):
		global_transform = h.hold_transform(self)
	elif mount_id():
		var tri := Sync.get_e(mount_id())
		if tri:
			var mp: Node3D = tri.model.get_node_or_null("Mount")
			var base: Vector3 = mp.global_position if mp else tri.global_position + Vector3(0, 1.4, 0)
			var me := Sync.local_player()
			var y := aim_yaw
			var p := aim_pitch
			if me and me.operating == tri.net_id:
				y = me.op_yaw
				p = me.op_pitch
				global_transform = Transform3D(Basis.from_euler(Vector3(p, y, 0)), base + Vector3(0, 0.12, 0))
			elif Net.is_server():
				global_transform = Transform3D(Basis.from_euler(Vector3(p, y, 0)), base + Vector3(0, 0.12, 0))
			elif _has_t:
				global_position = base + Vector3(0, 0.12, 0)
				quaternion = quaternion.slerp(_tq, 1.0 - exp(-delta * 12.0))
	elif not Net.is_server() and _has_t:
		var k := 1.0 - exp(-delta * 16.0)
		global_position = global_position.lerp(_tp, k)
		quaternion = quaternion.slerp(_tq, k)
	if Net.is_server() and holder_id() == 0 and mount_id() == 0 and global_position.y < -40.0:
		global_position = Vector3(0, 10, 0)
		linear_velocity = Vector3.ZERO
	if _led:
		_led.visible = net_props.get("rec", false) and fmod(Time.get_ticks_msec() / 500.0, 2.0) < 1.3

func is_camera() -> bool:
	return def.get("use", "") == "camera"

func _on_body_entered(body: Node) -> void:
	if thrown_t > 0.0 and body is Animal and linear_velocity.length() > 3.0:
		thrown_t = 0.0
		var thr := Sync.get_e(thrower)
		if thr and thr.kind == "player":
			body.shoved(thr)
			get_node("/root/Main").fx_all("hit", body.global_position)
		return
	if thrown_t <= 0.0 or body.get("kind") != "player":
		return
	if linear_velocity.length() < 4.0:
		return
	thrown_t = 0.0
	var lv = get_node("/root/Main").level
	if lv and lv.has_method("srv_item_hit_player"):
		lv.srv_item_hit_player(self, body)
