class_name RouteRagdoll extends Node3D
## Jointed physical proxy for an existing PlayerModel. The root remains the rescue/cargo handle.
## Only the root travels over the network: every peer simulates the limbs on its own, so a
## client's limbs hang from the host's torso without per-segment snapshots.

## The mass column contains relative weights. Only the segments present share the body mass.
const HIP_MASS_WEIGHT: float = 12.0
const LINKS: Array = [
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
var _body_mass: float
var _model: PlayerModel
var _skeleton: Skeleton3D
var _segments: Dictionary = {}
var _bindings: Array = []
var limb_reactions: Dictionary = {}
var torso_press: float = 0.0
var _front_in_chest: Vector3 = Vector3.FORWARD

static func _slide_material() -> PhysicsMaterial:
	var material: PhysicsMaterial = PhysicsMaterial.new()
	material.friction = 0.45
	return material

func build(root_body: RigidBody3D, model: PlayerModel, body_mass: float) -> void:
	_root = root_body
	_body_mass = body_mass
	_root.mass = body_mass
	_segments["hips"] = root_body
	_model = model
	_skeleton = model._skel
	var hips: int = model.rig_bone("hips")
	if hips < 0:
		return
	_root.mass = HIP_MASS_WEIGHT
	_skeleton.force_update_all_bone_transforms()
	var frame := _skeleton.global_transform
	_bindings.append([hips, root_body, root_body.global_transform.affine_inverse() * frame * _skeleton.get_bone_global_pose(hips), -1, Vector3.ZERO, Quaternion.IDENTITY, 0.0, 0.0])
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
		var basis: Basis = Basis(right, direction, right.cross(direction).normalized())
		var part: RigidBody3D = RigidBody3D.new()
		part.top_level = true
		part.mass = spec[4]
		part.collision_layer = 32
		part.collision_mask = 23
		part.continuous_cd = true
		part.linear_damp = 0.15
		# The trunk settles; loose limbs keep flopping a little longer.
		part.angular_damp = 1.25 if spec[0] in ["chest", "head"] else 0.7
		part.physics_material_override = SLIDE
		var shape: CollisionShape3D = CollisionShape3D.new()
		var capsule: CapsuleShape3D = CapsuleShape3D.new()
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
		# Where and how this bone sits on its physical parent. Joints stretch and overshoot their
		# limits under load; the skin and the cloth over it must not.
		var parent_bone := model.rig_bone(spec[1])
		var parent_pose: Transform3D = frame * _skeleton.get_bone_global_pose(parent_bone)
		# A wrist barely turns on its own: the forearm carries the hand's roll.
		var twist: float = 0.43 if spec[0] in ["head", "chest"] else 0.22 if String(spec[0]).begins_with("hand") else 0.62
		_bindings.append([bone, part, part.global_transform.affine_inverse() * start, parent_bone,
			parent_pose.affine_inverse() * start.origin,
			parent_pose.basis.get_rotation_quaternion().inverse() * start.basis.get_rotation_quaternion(), float(spec[5]), twist])
		var joint := ConeTwistJoint3D.new()
		joint.top_level = true
		joint.exclude_nodes_from_collision = true
		add_child(joint)
		joint.global_transform = Transform3D(Basis(direction, -right, basis.z), start.origin)
		joint.node_a = joint.get_path_to(parent)
		joint.node_b = joint.get_path_to(part)
		joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, float(spec[5]))
		joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, twist)
	var relative_mass: float = 0.0
	for segment: RigidBody3D in _segments.values():
		relative_mass += segment.mass
	var mass_scale: float = _body_mass / relative_mass
	for segment: RigidBody3D in _segments.values():
		segment.mass *= mass_scale
	if DisplayServer.get_name() == "headless":
		_model.hide()

func total_mass() -> float:
	return _body_mass

func _process(_delta: float) -> void:
	if not _skeleton:
		return
	# Bones follow the segments as drawn between physics ticks, so the body moves as
	# smoothly as the segments and never lags or leads the skeleton it hangs from.
	var to_skeleton := _skeleton.get_global_transform_interpolated().affine_inverse()
	var world_poses: Dictionary = {}
	for i in _bindings.size():
		var binding: Array = _bindings[i]
		var part: RigidBody3D = binding[1]
		var pose: Transform3D = part.get_global_transform_interpolated() * binding[2]
		if world_poses.has(binding[3]):
			var parent_pose: Transform3D = world_poses[binding[3]]
			pose.origin = parent_pose * (binding[4] as Vector3)
			pose.basis = _within_limits(parent_pose.basis, pose.basis, binding[5], binding[6], binding[7])
		world_poses[binding[0]] = pose
	for chain: Array in limb_reactions.values():
		_react_chain(world_poses, chain[0], chain[1], chain[2])
	if torso_press > 0.0:
		_press_torso(world_poses)
	for bone: int in world_poses:
		_skeleton.set_bone_global_pose_override(bone, to_skeleton * world_poses[bone], 1.0, true)

## The bone's turn on its parent, held inside the joint's swing cone and twist range around
## the bone (Y) axis, measured from the pose the ragdoll was built in.
static func _within_limits(parent: Basis, child: Basis, built: Quaternion, swing_span: float, twist_span: float) -> Basis:
	var parent_turn: Quaternion = parent.get_rotation_quaternion()
	var offset: Quaternion = built.inverse() * parent_turn.inverse() * child.get_rotation_quaternion()
	if offset.w < 0.0:
		offset = -offset
	var twist := Quaternion(0.0, offset.y, 0.0, offset.w).normalized() if absf(offset.y) + offset.w > 0.0001 else Quaternion.IDENTITY
	var swing: Quaternion = offset * twist.inverse()
	var twist_angle: float = twist.get_angle()
	var swing_angle: float = swing.get_angle()
	if twist_angle <= twist_span and swing_angle <= swing_span:
		return child
	if twist_angle > twist_span:
		twist = Quaternion(twist.get_axis(), twist_span)
	if swing_angle > swing_span:
		swing = Quaternion(swing.get_axis(), swing_span)
	return Basis(parent_turn * built * swing * twist).scaled(child.get_scale())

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

## Sends the body flying. The trunk takes the full hit and the `spin`; arms, legs and the
## head start slower so they trail and flail instead of turning with it as one stiff piece.
func launch(velocity: Vector3, spin := Vector3.ZERO) -> void:
	for i in range(1, _bindings.size()):
		var part: RigidBody3D = _bindings[i][1]
		var trunk: bool = part == _segments.get("chest")
		var share: float = 1.0 if trunk else 0.55
		part.linear_velocity = velocity * lerpf(0.7, 1.0, share) + spin.cross(part.global_position - _root.global_position) * share
		part.angular_velocity = spin * share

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
	var front: Vector3 = chest_front()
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
	var turn: Basis = Basis(axis,minf(angle,delta*6.2))
	var pivot := chest.position
	var after := Transform3D((turn*before.basis).orthonormalized(),
		pivot + turn*(before.origin-pivot)+Vector3.UP*0.12*delta)
	_root.global_transform = after
	move_with_root(before,after)
	chest.angular_velocity *= 0.30


## Turn the body about the chest until its front lies within `tolerance` radians of `target`.
func turn_front_toward(target: Vector3, delta: float, tolerance: float) -> void:
	var chest: RigidBody3D = _segments.get("chest")
	if not chest:
		return
	var front: Vector3 = chest_front()
	var angle := front.angle_to(target)
	if angle < tolerance:
		return
	var axis := front.cross(target).normalized()
	if axis.length_squared() < 0.02:
		axis = _root.global_basis.x.normalized()
	var before := _root.global_transform
	var turn: Basis = Basis(axis, minf(angle - tolerance, delta * 5.0))
	var pivot := chest.global_position
	var after: Transform3D = Transform3D((turn * before.basis).orthonormalized(), pivot + turn * (before.origin - pivot))
	_root.global_transform = after
	move_with_root(before, after)
	chest.angular_velocity *= 0.3

## Hold the hip body up at `height`, carrying the legs and part of the trunk hanging from it.
func lift_hips(height: float, weight: float) -> void:
	if weight < 0.005:
		return
	var carried: float = _root.mass
	for name: String in ["thigh.L", "thigh.R", "shin.L", "shin.R", "foot.L", "foot.R", "chest"]:
		var part: RigidBody3D = _segments.get(name)
		if part:
			carried += part.mass * (0.5 if name == "chest" else 1.0)
	var error := height - _root.global_position.y
	var upward := clampf(9.8 + error * 60.0 - _root.linear_velocity.y * 12.0, 0.0, 40.0) * weight
	var level := -_root.linear_velocity * Vector3(1, 0, 1) * 4.0 * weight
	_root.apply_central_force((Vector3.UP * upward + level) * carried)
	_root.angular_velocity *= 1.0 - 0.15 * weight

## Swivel the ragdoll around the chest while turning the patient face up.
func turn_at_collar(pivot: Vector3, yaw: float) -> void:
	var before := _root.global_transform
	var turn: Basis = Basis(Vector3.UP, yaw)
	var after := Transform3D((turn * before.basis).orthonormalized(),
		pivot + turn * (before.origin - pivot))
	_root.global_transform = after
	move_with_root(before, after)
