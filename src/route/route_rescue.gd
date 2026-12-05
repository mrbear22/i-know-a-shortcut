class_name RouteRescue extends Node3D
## Host-owned unconscious bodies and checkpoint recovery.

const PREFIX: String = "friend/"
const CHECKPOINT_RADIUS: float = 7.0
const CHECKPOINT_LEAD: float = 37.0
const CHECKPOINT_SIDE: float = 10.0

const FIELD_TIME: float = 2.88
const FIELD_GRAB_END: float = 0.75
const FIELD_PUMPS := [0.90, 1.12, 2.08, 2.35, 2.62]
const FIELD_SLAPS := [1.62]
const KNEEL_DISTANCE: float = 0.62

var bodies: Dictionary = {}
var lost: Dictionary = {}

static func field_compression(elapsed: float) -> float:
	var depth: float = 0.0
	for pulse in FIELD_PUMPS:
		var phase: float = elapsed - pulse
		var down: float = smoothstep(-0.086, 0.015, phase)
		depth = maxf(depth, down * (1.0 - smoothstep(0.043, 0.164, phase)))
	return depth

static func _limb_rebound(elapsed: float, delay: float) -> float:
	var rebound: float = 0.0
	for pulse: float in FIELD_PUMPS:
		var time: float = elapsed - pulse - delay
		var lift: float = smoothstep(0.0, 0.105, time) * (1.0 - smoothstep(0.11, 0.235, time))
		var bounce: float = 0.24 * smoothstep(0.205, 0.269, time) * (1.0 - smoothstep(0.27, 0.38, time))
		rebound = maxf(rebound, lift + bounce)
	return rebound

static func _limb_spread(elapsed: float, delay: float, rebound: float) -> float:
	var settled: float = 0.87 * smoothstep(0.045, 0.20, elapsed - FIELD_PUMPS[0] - delay)
	return lerpf(settled, 1.0, rebound)

## Let the limbs stay where the first press knocked them, with small reactions on later presses.
static func pose_field_patient(proxy: RouteRagdoll, elapsed: float) -> void:
	proxy.torso_press = field_compression(elapsed)
	var chest: RigidBody3D = proxy.drag_segment("chest")
	var head: RigidBody3D = proxy.drag_segment("head")
	if not chest or not head or elapsed < FIELD_PUMPS[0]:
		return
	var long_axis: Vector3 = (chest.global_position - head.global_position).slide(Vector3.UP).normalized()
	if long_axis.is_zero_approx():
		long_axis = proxy.global_basis.z.slide(Vector3.UP).normalized()
	var across: Vector3 = long_axis.cross(Vector3.UP).normalized()
	var left_arm: RigidBody3D = proxy.drag_segment("upper_arm.L")
	var right_arm: RigidBody3D = proxy.drag_segment("upper_arm.R")
	if left_arm and right_arm and across.dot(left_arm.global_position - right_arm.global_position) < 0.0:
		across = -across
	for side: String in ["L", "R"]:
		var is_left: bool = side == "L"
		var outer: Vector3 = across if is_left else -across
		var delay: float = 0.0 if is_left else 0.048
		var arm_opening: float = 0.48 if is_left else 0.33
		var knee_opening: float = 0.26 if is_left else 0.17
		var knee_height: float = 0.22 if is_left else 0.10
		var shoulder: float = _limb_rebound(elapsed, delay)
		var elbow: float = _limb_rebound(elapsed, delay + 0.031)
		var wrist: float = _limb_rebound(elapsed, delay + 0.076)
		var hip: float = _limb_rebound(elapsed, 0.044 - delay * 0.6)
		var knee: float = _limb_rebound(elapsed, 0.083 - delay * 0.6)
		var ankle: float = _limb_rebound(elapsed, 0.12 - delay * 0.6)
		var shoulder_spread: float = _limb_spread(elapsed, delay, shoulder)
		var elbow_spread: float = _limb_spread(elapsed, delay + 0.031, elbow)
		var hip_spread: float = _limb_spread(elapsed, 0.044 - delay * 0.6, hip)
		var knee_spread: float = _limb_spread(elapsed, 0.083 - delay * 0.6, knee)
		if maxf(shoulder_spread, elbow_spread) > 0.001:
			proxy.limb_reactions["arm." + side] = [
				PackedStringArray(["upper_arm." + side, "forearm." + side, "hand." + side]),
				PackedVector3Array([
					long_axis + outer * (arm_opening + shoulder * 0.19) + Vector3.UP * (0.01 + shoulder * 0.05),
					long_axis + outer * (arm_opening - 0.28 + elbow * 0.14) + Vector3.UP * (0.01 + elbow * 0.10),
					Vector3.UP,
				]),
				Vector3(shoulder_spread, elbow_spread, wrist * 0.16),
			]
		if maxf(hip_spread, knee_spread) > 0.001:
			proxy.limb_reactions["leg." + side] = [
				PackedStringArray(["thigh." + side, "shin." + side, "foot." + side]),
				PackedVector3Array([
					long_axis + outer * (knee_opening + hip * 0.12) + Vector3.UP * (knee_height + hip * 0.04),
					long_axis + outer * (knee_opening - 0.13 + knee * 0.09) + Vector3.UP * (0.04 - knee_height * 0.60 + knee * 0.07),
					Vector3.UP,
				]),
				Vector3(hip_spread, knee_spread, ankle * 0.19),
			]

## Seconds a body falls freely after a fatal gunshot before it settles into the face plant.
const PLANT_DELAY: float = 0.75
const PLANT_BLEND: float = 0.6
## Height of the hip body over the ground while the rear sticks up.
const PLANT_HIP_HEIGHT: float = 0.62

static func plant_weight(elapsed: float) -> float:
	return smoothstep(PLANT_DELAY, PLANT_DELAY + PLANT_BLEND, elapsed)

## Host: a fatal gunshot plants the explorer face first in the ground with the rear in the
## air. The body turns face down and the hips are held up; the clients follow the hips.
static func settle_face_plant(proxy: RouteRagdoll, floor_y: float, elapsed: float, delta: float) -> void:
	var weight: float = plant_weight(elapsed)
	if weight <= 0.0:
		return
	proxy.turn_front_toward(Vector3.DOWN, delta, 0.75)
	if is_finite(floor_y):
		proxy.lift_hips(floor_y + PLANT_HIP_HEIGHT, weight)

## Every peer: knees tucked under the raised hips, shins flat behind, one arm flung over the
## back and the other splayed beside the head. The pose is drawn over the simulated limbs.
static func pose_face_plant(proxy: RouteRagdoll, elapsed: float) -> void:
	var weight: float = plant_weight(elapsed)
	var chest: RigidBody3D = proxy.drag_segment("chest")
	var head: RigidBody3D = proxy.drag_segment("head")
	if weight <= 0.0 or not chest or not head:
		return
	# From the head toward the hips, along the ground.
	var feet: Vector3 = (proxy.global_position - head.global_position).slide(Vector3.UP).normalized()
	if feet.is_zero_approx():
		feet = proxy.global_basis.z.slide(Vector3.UP).normalized()
	var across: Vector3 = feet.cross(Vector3.UP).normalized()
	var left_arm: RigidBody3D = proxy.drag_segment("upper_arm.L")
	var right_arm: RigidBody3D = proxy.drag_segment("upper_arm.R")
	if left_arm and right_arm and across.dot(left_arm.global_position - right_arm.global_position) < 0.0:
		across = -across
	var down: Vector3 = Vector3.DOWN
	for side: String in ["L", "R"]:
		var outer: Vector3 = across if side == "L" else -across
		proxy.limb_reactions["leg." + side] = [
			PackedStringArray(["thigh." + side, "shin." + side, "foot." + side]),
			PackedVector3Array([down - feet * 0.08 + outer * 0.12, feet + down * 0.12 + outer * 0.05, across]),
			Vector3(weight, weight, 0.0),
		]
	proxy.limb_reactions["arm.L"] = [
		PackedStringArray(["upper_arm.L", "forearm.L", "hand.L"]),
		PackedVector3Array([feet * 0.75 + Vector3.UP * 0.45 + across * 0.25, -across + feet * 0.25 + Vector3.UP * 0.1, feet]),
		Vector3(weight, weight, 0.3 * weight),
	]
	proxy.limb_reactions["arm.R"] = [
		PackedStringArray(["upper_arm.R", "forearm.R", "hand.R"]),
		PackedVector3Array([-feet * 0.45 - across * 0.8 + down * 0.3, -feet * 0.85 - across * 0.35 + down * 0.15, Vector3.UP]),
		Vector3(weight, weight, 0.0),
	]

## Turn the shoulders into the swing while the opposite hand keeps its grip.
static func field_body_pose(elapsed: float) -> Vector3:
	for pulse in FIELD_SLAPS:
		var phase: float = elapsed - pulse
		if phase >= -0.25 and phase <= 0.23:
			var turn := 0.44 * smoothstep(-0.25, -0.085, phase)
			turn -= 0.81 * smoothstep(-0.085, 0.065, phase)
			turn *= 1.0 - smoothstep(0.065, 0.23, phase)
			return Vector3(-0.10, turn, turn * 0.48)
	if elapsed < FIELD_GRAB_END:
		return Vector3(-0.31 * sin(elapsed * PI / FIELD_GRAB_END), 0.09, 0.0)
	var press: float = field_compression(elapsed)
	return Vector3(-0.10 - 0.38 * press, 0.09 * press, -0.10 * press)

static func pose_field_rescuer(model: PlayerModel, helper: Transform3D, proxy: RouteRagdoll, elapsed: float, delta: float) -> void:
	var upper: Vector3 = field_body_pose(elapsed)
	var roll: float = sin(clampf(elapsed / FIELD_GRAB_END, 0.0, 1.0) * PI)
	var press: float = field_compression(elapsed)
	model.pose_rescue_stance(upper, 1.08 * press + 0.40 * roll, upper.y * 1.7 + press * 0.20)
	model.pose_grip(field_grip(helper, proxy, elapsed), delta)

## The same timed contact targets drive the host, remote poses and replay cameras.
static func field_grip(helper: Transform3D, proxy: RouteRagdoll, elapsed: float) -> Dictionary:
	var chest: RigidBody3D = proxy._segments.get("chest")
	var head: RigidBody3D = proxy._segments.get("head")
	if not chest or not head:
		return {}
	var right := helper.basis.x.normalized()
	var front := proxy.chest_front()
	var collar := chest.global_position.lerp(head.global_position, 0.23) + front * 0.14
	if elapsed < FIELD_GRAB_END:
		return {-1: [collar - right * 0.12, front, 0.95], 1: [collar + right * 0.12, front, 0.95]}

	var depth: float = field_compression(elapsed)
	var palm_height: float = 0.19 - (0.18 + RouteRagdoll.TORSO_PRESS_TRAVEL) * depth
	var press: Vector3 = chest.global_position + front * 0.17 + Vector3.UP * palm_height
	for pulse in FIELD_SLAPS:
		var phase: float = elapsed - pulse
		if phase < -0.25 or phase > 0.23:
			continue
		var outward := right
		var cheek := head.global_position + outward * 0.105 + Vector3.UP * 0.035
		var windup := cheek + outward * 0.36 + Vector3.UP * 0.29 + helper.basis.z * 0.19
		var follow := cheek - outward * 0.23 + Vector3.UP * 0.065
		var palm := press.lerp(windup, smoothstep(-0.25, -0.085, phase))
		if phase >= -0.085 and phase < 0.0:
			palm = windup.lerp(cheek, pow((phase + 0.085) / 0.085, 1.55))
		elif phase >= 0.0:
			palm = cheek.lerp(follow, smoothstep(0.0, 0.075, phase))
			palm = palm.lerp(press, smoothstep(0.075, 0.23, phase))
		var lifted_collar := collar.lerp(head.global_position + front * 0.10, 0.27)
		return {-1: [lifted_collar - outward * 0.09, front, 0.83], 1: [palm, outward, 0.0]}
	return {-1: [press - right * 0.043, front, 0.10], 1: [press + right * 0.045 + Vector3.UP * 0.075, front, 0.08]}

## Apply this only on the host. Segment transforms and the attempt clock are replicated.
static func drive_field_rescue(helper: Transform3D, proxy: RouteRagdoll, elapsed: float, delta: float) -> void:
	var chest: RigidBody3D = proxy._segments.get("chest")
	var head: RigidBody3D = proxy._segments.get("head")
	if chest and head and elapsed < FIELD_GRAB_END:
		proxy.guide_face_up(helper.origin, delta * 2.1)
		var right := helper.basis.x
		right.y = 0.0
		var neck := head.global_position - chest.global_position
		neck.y = 0.0
		if neck.length_squared() > 0.006:
			var yaw: float = clampf(neck.signed_angle_to(right, Vector3.UP), -delta * 12.0, delta * 12.0)
			proxy.turn_at_collar(chest.global_position, yaw)
	if chest and head:
		for slap in FIELD_SLAPS:
			var phase: float = elapsed + delta - slap
			if phase < -0.25 or phase > 0.09:
				continue
			var reach := 0.16 * smoothstep(-0.25, -0.095, phase)
			if phase <= 0.0:
				var lift: float = clampf(chest.global_position.y + reach - head.global_position.y, 0.0, 1.6 * delta)
				head.global_position += Vector3.UP * lift
				if lift > 0.0:
					head.linear_velocity.y = maxf(head.linear_velocity.y, 0.0)

	for pulse: float in FIELD_PUMPS:
		if chest and elapsed < pulse and elapsed + delta >= pulse:
			chest.apply_central_impulse(Vector3.DOWN * 5.9)
	for pulse in FIELD_SLAPS:
		if chest and head and elapsed < pulse and elapsed + delta >= pulse:
			var direction := -helper.basis.x.normalized()
			var contact := -direction * 0.105 + Vector3.UP * 0.035
			head.apply_impulse(direction * 4.0 + Vector3.UP * 0.39, contact)
			var snap_axis := Vector3.UP.cross(direction).normalized()
			head.global_basis = (Basis(snap_axis, 0.36) * head.global_basis).orthonormalized()
			head.apply_torque_impulse(snap_axis * 0.62)

static func id_for(peer: int) -> String:
	return PREFIX + str(peer)

static func checkpoint_s(index: int) -> float:
	return 12.0 if index == 0 else index * RoutePlan.SEGMENT - CHECKPOINT_LEAD

static func station_position(plan: RoutePlan, index: int) -> Vector3:
	if index == 0 and plan.rest_position.is_finite():
		return plan.rest_position
	return plan.point(checkpoint_s(index), camp_side(plan, index) * CHECKPOINT_SIDE)

static func camp_side(plan: RoutePlan, index: int) -> float:
	return 1.0 if index == 0 else float(plan.segments[index - 1]["side"])

static func nearest_station(plan: RoutePlan, where: Vector3) -> int:
	if plan.rest_position.is_finite():
		return 0 if where.distance_to(plan.rest_position) <= CHECKPOINT_RADIUS else -1
	var index: int = roundi((-where.z + CHECKPOINT_LEAD) / RoutePlan.SEGMENT)
	if index < 0 or index >= plan.segments.size():
		return -1
	return index if where.distance_to(station_position(plan, index)) <= CHECKPOINT_RADIUS else -1

static func build_checkpoint(root: Node3D, plan: RoutePlan, index: int) -> void:
	var pos: Vector3 = station_position(plan, index)
	for offset in [-1.15, 1.15]:
		var post := pos + Vector3(offset, 0.0, 0.1)
		MK.part(root, MK.cyl(0.055,0.08,2.25,7), Color("594638"), post + Vector3.UP * 1.02)
		MK.part(root, MK.sphere(0.13,-1,8), Color("f0ad55"), post + Vector3.UP * 2.03)
	MK.part(root, MK.box(Vector3(2.45,0.13,0.34)), Color("67543a"), pos + Vector3.UP * 2.15)

func make_body(peer: int, pose: Transform3D, authority: bool, clothes: Dictionary, live: PlayerModel = null) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 31
	body.freeze = not authority
	body.continuous_cd = true
	body.angular_damp = 0.9
	body.physics_material_override = RouteRagdoll.SLIDE
	var collision: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.23
	capsule.height = 0.57
	collision.shape = capsule
	body.add_child(collision)
	body.transform = pose
	add_child(body)
	var model: PlayerModel = PlayerModel.new(clothes)
	var body_id: String = model.look["body"]
	body.set_meta("body_id", body_id)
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
	var proxy: RouteRagdoll = RouteRagdoll.new()
	body.add_child(proxy)
	proxy.build(body, model, CharacterRig.body_mass(CosmeticDB.get_def("body", body_id)))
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
	var states: Dictionary = {}
	for peer in lost:
		states[peer] = null
	for peer in bodies:
		var body: RigidBody3D = bodies[peer]
		states[peer] = [body.transform, body.collision_layer, body.get_meta("body_id")]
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
			# The journey draws an existing body from its interpolation buffer.
			if not body:
				var clothes: Dictionary = roster[peer]["look"].duplicate()
				clothes["body"] = data[2]
				body = make_body(peer, data[0], false, clothes)
			body.collision_layer = data[1]

func update_losses(plan: RoutePlan, progress: float, held: Dictionary, recovery_y: float = NAN) -> void:
	for peer in bodies.keys():
		if id_for(peer) in held.values():
			continue
		var body: RigidBody3D = bodies[peer]
		if body.collision_layer == RouteVehicle.CARGO_LAYER:
			continue
		var s := -body.position.z
		var below_world: bool = is_finite(recovery_y) and body.position.y < recovery_y
		var off_course: bool = plan != null and (absf(s - progress) > 112.0 or absf(body.position.x - plan.center_x(s)) > RoutePlan.WIDTH + 2.0 or body.position.y < plan.height(s, body.position.x - plan.center_x(s)) - 10.0)
		if below_world or off_course:
			remove_body(peer)
			lost[peer] = true
