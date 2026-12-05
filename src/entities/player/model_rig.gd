extends RefCounted
## The skeleton of one explorer as every part of PlayerModel sees it: the imported character
## scene, its bones by logical role, which Blender side ends up at the character's right, the
## body measurements taken from the rest pose, and the invisible pivots the procedural
## animation turns.
##
## State: `clear` drops everything tied to the current character scene when the body changes
## (PlayerModel.set_look). The measurements and sides keep the previous body's values until a
## body that has the bones replaces them. Local to each peer; nothing here is replicated.
## Dependencies: content definitions only. The other parts of the model read it; it knows none
## of them.

var model: Node3D
var skeleton: Skeleton3D = null
var scene: Node3D = null
## Logical role -> [index, rest local rotation, model-space rest basis, model-space rest origin].
var bones: Dictionary = {}
var definition: Dictionary = {}
var motion: Dictionary = {}
var right: String = "R"
var left: String = "L"
## One-piece sculpted model (image-to-3D): limited limb range.
var fused: bool = false
## The body drops its arms from the T-pose at the clavicle as well as the shoulder.
var clavicle: bool = false
var eye_y: float = 1.3
var leg_span: float = 0.55
var hips: Node3D
var torso: Node3D
var head: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var hand_r: Node3D
var eyes: Array = []
var _torso_bounds: Vector4 = Vector4.ZERO

func _init(owner: Node3D) -> void:
	model = owner

func clear() -> void:
	scene = null
	definition = {}
	motion = {}
	skeleton = null
	bones.clear()
	_torso_bounds = Vector4.ZERO
	eyes.clear()

## Instance the body's character scene under the model and find its skeleton.
func load_body(source: PackedScene, body: Dictionary) -> void:
	definition = Content.definition("rig", body["rig"])
	clavicle = body.get("clavicle", false)
	motion = Content.motion(definition["motion"])
	scene = source.instantiate() as Node3D
	scene.rotation.y = deg_to_rad(float(body["yaw"]))
	scene.scale = Vector3.ONE * float(body["scale"])
	model.add_child(scene)
	skeleton = scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

## Pivots for a rigged body: invisible, they only carry the procedural pose to the bones.
func add_pivots(hip_height: float) -> void:
	hips = MK.pivot(model, Vector3(0, hip_height, 0), "Hips")
	torso = MK.pivot(hips, Vector3.ZERO, "Torso")
	head = MK.pivot(torso, Vector3(0, 0.66, 0), "Head")
	arm_l = MK.pivot(torso, Vector3(-0.39, 0.5, 0))
	arm_r = MK.pivot(torso, Vector3(0.39, 0.5, 0))
	leg_l = MK.pivot(hips, Vector3(-0.15, 0, 0))
	leg_r = MK.pivot(hips, Vector3(0.15, 0, 0))
	hand_r = MK.pivot(arm_r, Vector3(0.03, -0.33, -0.1), "Hand")

## Index the bones by role and measure the body from the rest pose.
func measure(scale_factor: float) -> void:
	var top: float = 0.0
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		if not String(mi.name).begins_with("Hat_"):
			top = maxf(top, (mi as MeshInstance3D).get_aabb().end.y)
	var ib := scene.transform.basis
	var names: Dictionary = definition.get("bones", {})
	var roles: Dictionary = {}
	for role in names:
		roles[names[role]] = role
	for i in skeleton.get_bone_count():
		var g := skeleton.get_bone_global_rest(i)
		var bone_name: String = skeleton.get_bone_name(i)
		bones[roles.get(bone_name, bone_name)] = [i, skeleton.get_bone_rest(i).basis.get_rotation_quaternion(), (ib * g.basis).orthonormalized(), (scene.transform * g).origin]
	if bones.has("upper_arm.L"):
		fused = (bones["upper_arm.L"][2] * Vector3.UP).normalized().y < -0.5
	if bones.has("upper_arm.L") and bones["upper_arm.L"][3].x < 0.0:
		right = "R"
		left = "L"
	else:
		right = "L"
		left = "R"
	if bones.has("head"):
		var neck_y: float = bones["head"][3].y
		eye_y = (neck_y + (maxf(top, neck_y + 0.3) - neck_y) * 0.2) * scale_factor
	if bones.has("thigh." + left) and bones.has("foot." + left):
		var hip: Vector3 = bones["thigh." + left][3]
		var ankle: Vector3 = bones["foot." + left][3]
		leg_span = maxf(0.15, hip.distance_to(ankle))

## Skeleton index of a logical bone role, or -1.
func bone(role: String) -> int:
	if not skeleton:
		return -1
	var names: Dictionary = definition.get("bones", {})
	return skeleton.find_bone(names.get(role, role))

## The Blender side suffix of the character's right (`side` > 0) or left hand.
func suffix(side: int) -> String:
	return right if side > 0 else left

func mesh(name: String) -> MeshInstance3D:
	var n := scene.find_child(name, true, false)
	return n as MeshInstance3D

func model_transform(part: Node3D) -> Transform3D:
	var pose: Transform3D = Transform3D.IDENTITY
	while part and part != model:
		pose = part.transform * pose
		part = part.get_parent() as Node3D
	return pose

## Rotate a bone by a rotation expressed in model space (relative to its rest pose).
func pose(name: String, model_rot: Basis) -> void:
	if not bones.has(name):
		return
	var b: Array = bones[name]
	var bg: Basis = b[2]
	skeleton.set_bone_pose_rotation(b[0], b[1] * (bg.inverse() * model_rot * bg).get_rotation_quaternion())

## Rotate the named bones about one model-space axis on top of their current pose,
## parents first, so each child adds its share.
func turn_bones(axis_global: Vector3, angles: Dictionary) -> void:
	if not skeleton:
		return
	var axis := (skeleton.global_transform.basis.inverse() * axis_global).normalized()
	for role: String in angles:
		var angle: float = angles[role]
		var index: int = bone(role)
		if index < 0 or absf(angle) < 0.0005:
			continue
		skeleton.force_update_all_bone_transforms()
		set_bone_basis(index, Basis(axis, angle) * skeleton.get_bone_global_pose(index).basis, 1.0)
	skeleton.force_update_all_bone_transforms()

func aim_bone(index: int, current: Basis, from: Vector3, to: Vector3, weight: float) -> void:
	if not from.is_zero_approx() and not to.is_zero_approx():
		var rotation: Basis = Basis(Quaternion(from.normalized(), to.normalized()))
		set_bone_basis(index, rotation * current, weight)

func set_bone_basis(index: int, target: Basis, weight: float) -> void:
	var parent := skeleton.get_bone_parent(index)
	var parent_basis := Basis.IDENTITY if parent < 0 else skeleton.get_bone_global_pose(parent).basis.orthonormalized()
	var next := (parent_basis.inverse() * target.orthonormalized()).get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(index, skeleton.get_bone_pose_rotation(index).slerp(next, weight))

## Model-space torso as an elliptic column: x radius, z radius, bottom and top height.
func torso_bounds() -> Vector4:
	if _torso_bounds != Vector4.ZERO:
		return _torso_bounds
	var shoulder: float = 0.22
	var bottom: float = 0.62
	var top: float = 1.40
	if bones.has("upper_arm." + right):
		shoulder = maxf(0.12, absf(float(bones["upper_arm." + right][3].x)))
	if bones.has("hips"):
		bottom = float(bones["hips"][3].y)
	if bones.has("head"):
		top = float(bones["head"][3].y)
	_torso_bounds = Vector4(shoulder * 1.05, shoulder * 0.72, bottom, top)
	return _torso_bounds
