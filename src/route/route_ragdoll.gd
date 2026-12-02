class_name RouteRagdoll extends Node3D
## Jointed physical proxy for an existing PlayerModel. The root remains the rescue/cargo handle.

const LINKS := [
	["chest", "hips", "head", 0.23, 10.0, 0.34],
	["head", "chest", "", 0.19, 5.0, 0.55],
	["upper_arm.L", "chest", "forearm.L", 0.10, 2.0, 1.12],
	["forearm.L", "upper_arm.L", "hand.L", 0.085, 1.6, 0.93],
	["hand.L", "forearm.L", "", 0.075, 0.65, 0.57],
	["upper_arm.R", "chest", "forearm.R", 0.10, 2.0, 1.12],
	["forearm.R", "upper_arm.R", "hand.R", 0.085, 1.6, 0.93],
	["hand.R", "forearm.R", "", 0.075, 0.65, 0.57],
	["thigh.L", "hips", "shin.L", 0.12, 3.5, 0.88],
	["shin.L", "thigh.L", "foot.L", 0.091, 2.4, 0.78],
	["foot.L", "shin.L", "", 0.094, 0.9, 0.64],
	["thigh.R", "hips", "shin.R", 0.12, 3.5, 0.88],
	["shin.R", "thigh.R", "foot.R", 0.091, 2.4, 0.78],
	["foot.R", "shin.R", "", 0.094, 0.9, 0.64],
]
## Clothes slide over the ground, so a rescuer can drag a teammate at walking pace.
static var SLIDE := _slide_material()
const TORSO_PRESS_TRAVEL: float = 0.095

var _root: RigidBody3D
var _model: PlayerModel
var _skeleton: Skeleton3D
var _segments := {}
var _bindings: Array = []
var limb_reactions: Dictionary = {}
var torso_press: float = 0.0
var _targets: Array = []
var _authority := true
var _front_in_chest := Vector3.FORWARD

static func _slide_material() -> PhysicsMaterial:
	var material := PhysicsMaterial.new()
	material.friction = 0.45
	return material

func build(root_body: RigidBody3D, model: PlayerModel, authority: bool) -> void:
	_root = root_body
	_model = model
	_skeleton = model._skel
	_authority = authority
	if not _skeleton:
		return
	_skeleton.force_update_all_bone_transforms()
	var frame := _skeleton.global_transform
	var hips := model.rig_bone("hips")
	_segments["hips"] = root_body
	_bindings.append([hips, root_body, root_body.global_transform.affine_inverse() * frame * _skeleton.get_bone_global_pose(hips)])
	root_body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	for spec in LINKS:
		var bone := model.rig_bone(spec[0])
		var parent: RigidBody3D = _segments.get(spec[1])
		if bone < 0 or not parent:
			continue
		var start := frame * _skeleton.get_bone_global_pose(bone)
		var next := model.rig_bone(spec[2]) if not String(spec[2]).is_empty() else -1
		var end := (frame * _skeleton.get_bone_global_pose(next)).origin if next >= 0 else start.origin + start.basis.y.normalized() * float(spec[3]) * 1.22
		var direction := (end - start.origin).normalized()
		var binormal := start.basis.z.normalized()
		if absf(direction.dot(binormal)) > 0.99:
			binormal = start.basis.x.normalized()
		var right := direction.cross(binormal).normalized()
		var basis := Basis(right, direction, right.cross(direction).normalized())
		var part := RigidBody3D.new()
		part.top_level = true
		part.mass = spec[4]
		part.collision_layer = 32
		part.collision_mask = 23
		part.continuous_cd = true
		part.linear_damp = 0.15
		part.angular_damp = 1.25
		part.physics_material_override = SLIDE
		part.freeze = not authority
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = float(spec[3])
		capsule.height = maxf(capsule.radius * 2.0, end.distance_to(start.origin) + capsule.radius * 0.60)
		shape.shape = capsule
		part.add_child(shape)
		add_child(part)
		part.global_transform = Transform3D(basis, start.origin.lerp(end, 0.5))
		part.add_collision_exception_with(root_body)
		_segments[spec[0]] = part
		if spec[0] == "chest":
			_front_in_chest = part.global_basis.inverse() * -root_body.global_basis.z
		_bindings.append([bone, part, part.global_transform.affine_inverse() * start])
		if authority:
			var joint := ConeTwistJoint3D.new()
			joint.top_level = true
			joint.exclude_nodes_from_collision = true
			add_child(joint)
			joint.global_transform = Transform3D(Basis(direction, -right, basis.z), start.origin)
			joint.node_a = joint.get_path_to(parent)
			joint.node_b = joint.get_path_to(part)
			joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, float(spec[5]))
			joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, 0.43 if spec[0] in ["head", "chest"] else 0.62)
	if DisplayServer.get_name() == "headless":
		_model.hide()

func _process(delta: float) -> void:
	if not _skeleton:
		return
	var to_skeleton := _skeleton.global_transform.affine_inverse()
	var world_poses: Dictionary = {}
	for i in _bindings.size():
		var binding: Array = _bindings[i]
		var part: RigidBody3D = binding[1]
		if not _authority and i > 0 and i - 1 < _targets.size() and _received.size() < 2:
			var target: Transform3D = _targets[i - 1]
			part.global_transform = target if part.global_position.distance_to(target.origin) > 3.0 else part.global_transform.interpolate_with(target, 1.0 - exp(-delta * 18.0))
		world_poses[binding[0]] = part.global_transform * binding[2]
	for chain: Array in limb_reactions.values():
		_react_chain(world_poses, chain[0], chain[1], chain[2])
	if torso_press > 0.0:
		_press_torso(world_poses)
	for bone: int in world_poses:
		_skeleton.set_bone_global_pose_override(bone, to_skeleton * world_poses[bone], 1.0, true)

func _press_torso(world_poses: Dictionary) -> void:
	var travel: float = TORSO_PRESS_TRAVEL * torso_press
	var chest_bone: int = _model.rig_bone("chest")
	if world_poses.has(chest_bone):
		var chest: Transform3D = world_poses[chest_bone]
		chest.origin.y -= travel
		chest.basis = chest.basis.scaled(Vector3(1.0, 1.0 - 0.18 * torso_press, 1.0))
		world_poses[chest_bone] = chest
	for name: String in ["head", "hips", "upper_arm.L", "upper_arm.R", "forearm.L", "forearm.R", "thigh.L", "thigh.R"]:
		var bone: int = _model.rig_bone(name)
		if world_poses.has(bone):
			var pose: Transform3D = world_poses[bone]
			pose.origin.y -= travel * (0.72 if name.begins_with("upper_arm") else 0.27)
			world_poses[bone] = pose

## Pose over the simulated body during an action, keeping the chain attached at its joints.
func _react_chain(poses: Dictionary, names: PackedStringArray, targets: PackedVector3Array, weight: Vector3) -> void:
	var base_bone: int = _model.rig_bone(names[0])
	var joint_bone: int = _model.rig_bone(names[1])
	var tip_bone: int = _model.rig_bone(names[2])
	if not poses.has(base_bone) or not poses.has(joint_bone) or not poses.has(tip_bone):
		return
	var base: Transform3D = poses[base_bone]
	var joint: Transform3D = poses[joint_bone]
	var tip: Transform3D = poses[tip_bone]
	var first_turn: Transform3D = _swing_at(base.origin, joint.origin - base.origin, targets[0], weight.x)
	base = first_turn * base
	joint = first_turn * joint
	tip = first_turn * tip
	var second_turn: Transform3D = _swing_at(joint.origin, tip.origin - joint.origin, targets[1], weight.y)
	joint = second_turn * joint
	tip = second_turn * tip
	tip.basis = Basis(targets[2], weight.z) * tip.basis
	poses[base_bone] = base
	poses[joint_bone] = joint
	poses[tip_bone] = tip

static func _swing_at(pivot: Vector3, from: Vector3, toward: Vector3, weight: float) -> Transform3D:
	if from.is_zero_approx():
		return Transform3D.IDENTITY
	var rotation: Basis = Basis(Quaternion.IDENTITY.slerp(Quaternion(from.normalized(), toward.normalized()), weight))
	return Transform3D(rotation, pivot - rotation * pivot)

func drag_segment(limb: String) -> RigidBody3D:
	return _segments.get(limb)

func drag_name(collider: Node) -> String:
	var limb: Variant = _segments.find_key(collider)
	return limb if limb is String and drag_segment(limb) else ""

func support_at_height(height: float, weight: float) -> void:
	if weight < 0.005:
		return
	var error := height - _root.global_position.y
	var upward := clampf(9.8 + error * 58.0 - _root.linear_velocity.y * 11.0, 0.0, 50.0) * weight
	for binding: Array in _bindings:
		var segment: RigidBody3D = binding[1]
		segment.apply_central_force(Vector3.UP * (segment.mass * upward))

func launch(velocity: Vector3) -> void:
	for i in range(1, _bindings.size()):
		var part: RigidBody3D = _bindings[i][1]
		part.linear_velocity = velocity

func move_with_root(old: Transform3D, current: Transform3D) -> void:
	var shift := current * old.affine_inverse()
	for i in range(1, _bindings.size()):
		var part: RigidBody3D = _bindings[i][1]
		part.global_transform = shift * part.global_transform

func chest_front() -> Vector3:
	var chest: RigidBody3D = _segments.get("chest")
	return (chest.global_basis*_front_in_chest).normalized() if chest else Vector3.UP

func cradle_across(holder: Basis, center: Vector3, tilt: float, follow: float) -> void:
	var chest: RigidBody3D = drag_segment("chest")
	var pivot: Vector3 = _root.global_position.lerp(chest.global_position, 0.58)
	var spine: Vector3 = (chest.global_position - _root.global_position).normalized()
	if spine.is_zero_approx():
		return
	var back: Vector3 = (-chest_front()).slide(spine).normalized()
	if back.is_zero_approx():
		return
	var current: Basis = Basis(spine.cross(back), spine, back).orthonormalized()
	var sideways: Vector3 = (holder.x + Vector3.UP * tilt).normalized()
	var under: Vector3 = (Vector3.DOWN - holder.z * 0.28).slide(sideways).normalized()
	var cradle: Basis = Basis(sideways.cross(under), sideways, under).orthonormalized()
	var turn: Basis = Basis(Quaternion.IDENTITY.slerp((cradle * current.inverse()).get_rotation_quaternion(), follow))
	var before: Transform3D = _root.global_transform
	_root.global_transform = Transform3D((turn * before.basis).orthonormalized(),
		pivot.lerp(center, follow) + turn * (before.origin - pivot))
	move_with_root(before, _root.global_transform)
	_root.angular_velocity *= 0.58
	chest.angular_velocity *= 0.55

func guide_face_up(helper: Vector3, delta: float) -> void:
	var chest: RigidBody3D = _segments.get("chest")
	if not chest:
		return
	var front := chest_front()
	var angle := front.angle_to(Vector3.UP)
	if angle < 0.12:
		return
	var axis := front.cross(Vector3.UP).normalized()
	if axis.length_squared() < 0.02:
		var shift := helper-chest.position
		axis = Vector3(shift.x,0,shift.z).normalized().cross(Vector3.UP)
		if axis.is_zero_approx():
			axis = Vector3.RIGHT
	var before := _root.global_transform
	var turn := Basis(axis,minf(angle,delta*6.2))
	var pivot := chest.position
	var after := Transform3D((turn*before.basis).orthonormalized(),
		pivot + turn*(before.origin-pivot)+Vector3.UP*0.12*delta)
	_root.global_transform = after
	move_with_root(before,after)
	chest.angular_velocity *= 0.30


## Swivel the ragdoll around the chest while turning the patient face up.
func turn_at_collar(pivot: Vector3, yaw: float) -> void:
	var before := _root.global_transform
	var turn := Basis(Vector3.UP, yaw)
	var after := Transform3D((turn * before.basis).orthonormalized(),
		pivot + turn * (before.origin - pivot))
	_root.global_transform = after
	move_with_root(before, after)

func poses() -> Array:
	var data := []
	for i in range(1, _bindings.size()):
		data.append(_bindings[i][1].global_transform)
	return data

## Received segment poses with the host time they were taken at, oldest first.
var _received: Array = []

func receive(data: Array, at := -1.0) -> void:
	_targets = data
	if at < 0.0:
		return
	if not _received.is_empty() and at <= float(_received[-1][0]):
		return
	_received.append([at, data])
	if _received.size() > 6:
		_received.pop_front()

## Clients: place the segments at host time `at`, between two received snapshots.
func render_at(at: float, delta: float) -> void:
	if _authority or _received.size() < 2:
		return
	var earlier: Array = _received[-2]
	var later: Array = _received[-1]
	for index in range(_received.size() - 1, 0, -1):
		if float(_received[index - 1][0]) <= at:
			earlier = _received[index - 1]
			later = _received[index]
			break
	var span := maxf(float(later[0]) - float(earlier[0]), 0.001)
	var weight := clampf((at - float(earlier[0])) / span, 0.0, 1.0)
	var a: Array = earlier[1]
	var b: Array = later[1]
	for i in range(1, _bindings.size()):
		if i - 1 >= a.size() or i - 1 >= b.size():
			break
		var part: RigidBody3D = _bindings[i][1]
		var target: Transform3D = (a[i - 1] as Transform3D).interpolate_with(b[i - 1], weight)
		part.global_transform = target if part.global_position.distance_to(target.origin) > 3.0 else part.global_transform.interpolate_with(target, 1.0 - exp(-delta * 40.0))
