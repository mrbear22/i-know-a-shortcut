class_name RouteRescue extends Node3D
## Host-owned unconscious bodies and checkpoint recovery.

const PREFIX := "friend/"
const CHECKPOINT_RADIUS := 7.0
const CHECKPOINT_LEAD := 37.0
const CHECKPOINT_SIDE := 4.2

var bodies := {}
var lost := {}

static func id_for(peer: int) -> String:
	return PREFIX + str(peer)

static func checkpoint_s(index: int) -> float:
	return 12.0 if index == 0 else index * RoutePlan.SEGMENT - CHECKPOINT_LEAD

static func station_position(plan: RoutePlan, index: int) -> Vector3:
	return plan.point(checkpoint_s(index), camp_side(plan, index) * CHECKPOINT_SIDE)

static func camp_side(plan: RoutePlan, index: int) -> float:
	return 1.0 if index == 0 else float(plan.segments[index - 1]["side"])

static func nearest_station(plan: RoutePlan, where: Vector3) -> int:
	var index := roundi((-where.z + CHECKPOINT_LEAD) / RoutePlan.SEGMENT)
	if index < 0 or index >= plan.segments.size():
		return -1
	return index if where.distance_to(station_position(plan, index)) <= CHECKPOINT_RADIUS else -1

static func build_checkpoint(root: Node3D, plan: RoutePlan, index: int) -> void:
	var pos := station_position(plan, index)
	var pale := Color("e8d6ac")
	var warm := Color("ee9b48")
	for offset in [-0.64, 0.64]:
		MK.part(root, MK.box(Vector3(0.15, 2.25, 0.15)), Color("594638"), pos + Vector3(offset, 0.76, 0))
	MK.part(root, MK.box(Vector3(1.65, 0.67, 0.16)), Color("634730"), pos + Vector3.UP * 1.68)
	MK.part(root, MK.box(Vector3(0.35, 0.12, 0.20)), pale, pos + Vector3.UP * 1.68)
	MK.part(root, MK.box(Vector3(0.12, 0.35, 0.20)), pale, pos + Vector3.UP * 1.68)
	MK.part(root, MK.box(Vector3(0.70, 0.45, 0.51)), warm, pos + Vector3.UP * 0.24)
	var signboard := Label3D.new()
	signboard.text = "Стартовий табір" if index == 0 else "Табір %02d" % index
	signboard.font_size = 40
	signboard.pixel_size = 0.0075
	signboard.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signboard.outline_size = 7
	root.add_child(signboard)
	signboard.position = pos + Vector3.UP * 2.45

func make_body(peer: int, pose: Transform3D, authority: bool, clothes: Dictionary, live: PlayerModel = null) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = 12.0
	body.collision_layer = 2
	body.collision_mask = 31
	body.freeze = not authority
	body.continuous_cd = true
	body.angular_damp = 0.9
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.23
	capsule.height = 0.57
	collision.shape = capsule
	body.add_child(collision)
	add_child(body)
	body.transform = pose
	var model := PlayerModel.new(clothes)
	body.add_child(model)
	model.position.y = -0.42
	if model._skel:
		if live and live._skel and live._skel.get_bone_count() == model._skel.get_bone_count():
			for i in model._skel.get_bone_count():
				model._skel.set_bone_pose(i, live._skel.get_bone_pose(i))
		else:
			model.position.y = 0.0
			model.animate(PlayerModel.A.IDLE, 0.0, 0.0, 0.20)
			model.position.y = -0.42
	var proxy := RouteRagdoll.new()
	body.add_child(proxy)
	proxy.build(body, model, authority)
	body.set_meta("ragdoll", proxy)
	bodies[peer] = body
	return body

static func ragdoll(body: RigidBody3D) -> RouteRagdoll:
	return body.get_meta("ragdoll") as RouteRagdoll if body.has_meta("ragdoll") else null

func remove_body(peer: int) -> void:
	var body: RigidBody3D = bodies.get(peer)
	if body:
		bodies.erase(peer)
		remove_child(body)
		body.queue_free()

func clear_peer(peer: int) -> void:
	lost.erase(peer)
	remove_body(peer)

func down(peer: int) -> bool:
	return bodies.has(peer) or lost.has(peer)

func body_for(id: String) -> RigidBody3D:
	return bodies.get(int(id.trim_prefix(PREFIX))) if id.begins_with(PREFIX) else null

func snapshot() -> Dictionary:
	var states := {}
	for peer in lost:
		states[peer] = null
	for peer in bodies:
		var body: RigidBody3D = bodies[peer]
		states[peer] = [body.transform, body.collision_layer]
	return states

func receive(states: Dictionary, roster: Dictionary) -> void:
	for peer in bodies.keys():
		if not states.has(peer) or states[peer] == null:
			remove_body(peer)
	lost.clear()
	for peer in states:
		if states[peer] == null:
			lost[peer] = true
		elif roster.has(peer):
			var data: Array = states[peer]
			var body: RigidBody3D = bodies.get(peer)
			if not body:
				body = make_body(peer, data[0], false, roster[peer]["look"])
			body.transform = data[0]
			body.collision_layer = data[1]

func update_losses(plan: RoutePlan, progress: float, held: Dictionary) -> void:
	for peer in bodies.keys():
		if id_for(peer) in held.values():
			continue
		var body: RigidBody3D = bodies[peer]
		if body.collision_layer == RouteVehicle.CARGO_LAYER:
			continue
		var s := -body.position.z
		if absf(s - progress) > 112.0 or absf(body.position.x - plan.center_x(s)) > RoutePlan.WIDTH + 2.0 or body.position.y < plan.height(s, body.position.x - plan.center_x(s)) - 10.0:
			remove_body(peer)
			lost[peer] = true
