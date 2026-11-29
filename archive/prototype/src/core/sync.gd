extends Node
## Entity replication layer (own, lightweight, host-authoritative).
## Every networked entity has: net_id, kind, spawn_data, net_props (reliable, discrete state)
## and a 10-float pose (pos, quat, anim, aux0, aux1) streamed at 20 Hz.
## The same pose format is what footage frames record, so replays use identical data.

const POSE := 10
const SEND_DT := 0.05
const KINDS := {
	"player": "res://src/entities/player.gd",
	"item": "res://src/entities/item.gd",
	"monkey": "res://src/entities/monkey.gd",
	"croc": "res://src/entities/croc.gd",
	"cassowary": "res://src/entities/cassowary.gd",
}

var entities := {}        # id -> Node
var next_id := 1
var ready_peers := {}     # peer -> true (host only)
var _t := 0.0
var _scripts := {}
var _local_player: Node = null

func main() -> Node:
	return get_node("/root/Main")

func server_reset() -> void:
	ready_peers.clear()

func clear_local() -> void:
	entities.clear()
	_local_player = null

func container() -> Node:
	var lv = main().level
	return lv.get_node_or_null("Entities") if lv else null

func get_e(id: int) -> Node:
	var e = entities.get(id)
	if e != null and is_instance_valid(e):
		return e
	return null

func of_kind(kind: String) -> Array:
	var out := []
	for e in entities.values():
		if is_instance_valid(e) and e.kind == kind:
			out.append(e)
	return out

func players() -> Array:
	return of_kind("player")

func local_player() -> Node:
	if _local_player and is_instance_valid(_local_player):
		return _local_player
	for e in players():
		if e.peer == Net.my_id():
			_local_player = e
			return e
	return null

func player_of(peer: int) -> Node:
	for e in players():
		if e.peer == peer:
			return e
	return null

# ------------------------------------------------------------------ spawning
func spawn(kind: String, data: Dictionary, pos: Vector3, yaw := 0.0, props := {}) -> Node:
	var id := next_id
	next_id += 1
	var n := _make(id, kind, data, pos, yaw, props)
	for p in ready_peers:
		if p != 1:
			_c_spawn.rpc_id(p, main().level_token, id, kind, data, n.global_position, yaw, n.net_props)
	return n

func _make(id: int, kind: String, data: Dictionary, pos: Vector3, yaw: float, props: Dictionary) -> Node:
	if not _scripts.has(kind):
		_scripts[kind] = load(KINDS[kind])
	var n: Node3D = _scripts[kind].new()
	n.net_id = id
	n.kind = kind
	n.spawn_data = data
	n.net_props = props.duplicate()
	n.name = "E%d" % id
	n.setup(data)
	container().add_child(n)
	n.global_position = pos
	n.rotation.y = yaw
	entities[id] = n
	return n

@rpc("authority", "reliable")
func _c_spawn(token: int, id: int, kind: String, data: Dictionary, pos: Vector3, yaw: float, props: Dictionary) -> void:
	if token != main().level_token or container() == null or entities.has(id):
		return
	var n := _make(id, kind, data, pos, yaw, props)
	for k in props:
		if n.has_method("on_prop"):
			n.on_prop(k, props[k])

func despawn(id: int) -> void:
	if Net.is_server():
		_c_despawn.rpc(main().level_token, id)

@rpc("authority", "call_local", "reliable")
func _c_despawn(token: int, id: int) -> void:
	if token != main().level_token:
		return
	var e := get_e(id)
	entities.erase(id)
	if e:
		e.queue_free()

func set_prop(id: int, key: String, value) -> void:
	if Net.is_server() and entities.has(id):
		_c_prop.rpc(main().level_token, id, key, value)

@rpc("authority", "call_local", "reliable")
func _c_prop(token: int, id: int, key: String, value) -> void:
	if token != main().level_token:
		return
	var e := get_e(id)
	if e:
		e.net_props[key] = value
		if e.has_method("on_prop"):
			e.on_prop(key, value)

# ------------------------------------------------------------------ readiness
func peer_ready(peer: int, token: int) -> void:
	if token != main().level_token or main().level == null:
		return
	ready_peers[peer] = true
	if peer != 1:
		for id in entities:
			var e = entities[id]
			_c_spawn.rpc_id(peer, token, id, e.kind, e.spawn_data, e.global_position, e.rotation.y, e.net_props)
	main().level.srv_peer_ready(peer)

@rpc("any_peer", "reliable")
func client_ready(token: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_server() and Net.players.has(sender) and not ready_peers.has(sender):
		peer_ready(sender, token)

func server_peer_left(peer: int) -> void:
	ready_peers.erase(peer)
	var p := player_of(peer)
	if p:
		main().actions.srv_force_drop(p)
		despawn(p.net_id)

# ------------------------------------------------------------------ streaming
func _physics_process(delta: float) -> void:
	if not Net.online() or main().level == null:
		return
	_t += delta
	if _t < SEND_DT:
		return
	_t = 0.0
	var token: int = main().level_token
	if Net.is_server():
		if ready_peers.size() <= 1:
			return
		var buf := PackedFloat32Array()
		for id in entities:
			var e = entities[id]
			if not is_instance_valid(e) or not e.net_should_send():
				continue
			buf.append(float(id))
			buf.append_array(e.net_state())
		_c_snap.rpc(token, buf)
	else:
		var me := local_player()
		if me:
			_s_pstate.rpc_id(1, token, me.net_id, me.net_state())

@rpc("authority", "unreliable_ordered")
func _c_snap(token: int, buf: PackedFloat32Array) -> void:
	if token != main().level_token:
		return
	var i := 0
	var stride := POSE + 1
	while i + stride <= buf.size():
		var e := get_e(int(buf[i]))
		if e and not e.is_local_authority():
			e.net_apply(buf.slice(i + 1, i + stride))
		i += stride

@rpc("any_peer", "unreliable_ordered")
func _s_pstate(token: int, id: int, s: PackedFloat32Array) -> void:
	if token != main().level_token:
		return
	var e := get_e(id)
	if e and e.kind == "player" and e.peer == multiplayer.get_remote_sender_id():
		e.net_apply(s)

# ------------------------------------------------------------------ pose helpers (shared with footage/replay)
static func make_pose(n: Node3D, anim: int, a0: float, a1: float) -> PackedFloat32Array:
	var p := n.global_position
	var q := n.global_transform.basis.get_rotation_quaternion()
	return PackedFloat32Array([p.x, p.y, p.z, q.x, q.y, q.z, q.w, float(anim), a0, a1])

static func pose_pos(s: PackedFloat32Array, o := 0) -> Vector3:
	return Vector3(s[o], s[o + 1], s[o + 2])

static func pose_quat(s: PackedFloat32Array, o := 0) -> Quaternion:
	return Quaternion(s[o + 3], s[o + 4], s[o + 5], s[o + 6]).normalized()
