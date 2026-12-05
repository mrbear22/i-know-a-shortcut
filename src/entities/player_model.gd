class_name PlayerModel extends Node3D
## One explorer's visible body: the rigged character of the look's body (or the procedural
## "vinyl toy" when the body has no character scene), dressed from the look and posed every
## frame. Faces -Z.
##
## This node is the facade the world, the lobby, the wardrobe screen and the tools talk to.
## It owns the look and the parts of the model, and every call goes to the part that owns the
## state it changes (src/entities/player/):
## - ModelRig: the skeleton, bones by role, sides, body measurements and pivots, read by all;
## - Wardrobe and ToyBody: what the explorer wears and the procedural fallback body;
## - Locomotion: the base pose of each frame and the rig's clips;
## - SpecialPoses: action poses layered over it, which then place the hands;
## - HandGrip, ArmIK, Fingers: contacts and holds, the arm solver and the digits.
## Dependencies run one way, from the facade down: SpecialPoses -> Locomotion, HandGrip;
## HandGrip -> ArmIK, Fingers; everything -> ModelRig. Each peer builds and poses its own
## models from replicated state; nothing here is authoritative.
##
## A body change (set_look) rebuilds the rig, the wardrobe, the hand state and the fist
## measurements; the gait, the action poses and the relaxed finger curl carry on.

const ModelRig = preload("res://src/entities/player/model_rig.gd")
const Fingers = preload("res://src/entities/player/fingers.gd")
const Wardrobe = preload("res://src/entities/player/wardrobe.gd")
const ToyBody = preload("res://src/entities/player/toy_body.gd")
const ArmIK = preload("res://src/entities/player/arm_ik.gd")
const HandGrip = preload("res://src/entities/player/hand_grip.gd")
const Locomotion = preload("res://src/entities/player/locomotion.gd")
const SpecialPoses = preload("res://src/entities/player/special_poses.gd")

enum A { IDLE, WALK, RUN, AIR, SWIM, KNOCKED, DOWNED, AIM, WAVE, CARRY, SIT, PANIC, CROUCH, PUNCH }

const HIP_Y: float = 0.5

var look: Dictionary = {}
var hips: Node3D:
	get: return _rig.hips
var torso: Node3D:
	get: return _rig.torso
var head: Node3D:
	get: return _rig.head
var arm_l: Node3D:
	get: return _rig.arm_l
var arm_r: Node3D:
	get: return _rig.arm_r
var leg_l: Node3D:
	get: return _rig.leg_l
var leg_r: Node3D:
	get: return _rig.leg_r
var hand_r: Node3D:
	get: return _rig.hand_r
var eyes: Array:
	get: return _rig.eyes
## One-piece sculpted model (image-to-3D): limited limb range.
var fused: bool:
	get: return _rig.fused
## The character's skeleton; null for the procedural toy body.
var _skel: Skeleton3D:
	get: return _rig.skeleton

var _rig: ModelRig
var _fingers: Fingers
var _ik: ArmIK
var _grip: HandGrip
var _locomotion: Locomotion
var _poses: SpecialPoses
var _wardrobe: Wardrobe

func _init(p_look := {}) -> void:
	_rig = ModelRig.new(self)
	_fingers = Fingers.new(_rig)
	_ik = ArmIK.new(_rig)
	_grip = HandGrip.new(_rig, _ik, _fingers)
	_locomotion = Locomotion.new(_rig)
	_poses = SpecialPoses.new(_rig, _locomotion, _grip)
	look = CosmeticDB.sanitize(p_look)
	_build()

static func has_glb() -> bool:
	return not Content.ids("body").is_empty()

func set_look(p_look: Dictionary) -> void:
	var nl: Dictionary = CosmeticDB.sanitize(p_look)
	if nl == look:
		return
	var same_body: bool = nl.get("body") == look.get("body")
	look = nl
	if _rig.scene and same_body:
		_wardrobe.apply(look)
		return
	_rig.clear()
	_fingers.clear_fists()
	_ik.clear()
	_grip.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()

func _build() -> void:
	_wardrobe = Wardrobe.new(_rig)
	var body: Dictionary = CosmeticDB.get_def("body", look.get("body", ""))
	var scene: PackedScene = Content.model(body.get("glb", ""))
	if not scene:
		ToyBody.build(_rig, look, HIP_Y)
		return
	_rig.load_body(scene, body)
	_poses.partner_motion = load(_rig.definition["partner_motion"]) as AnimationLibrary if _rig.definition.has("partner_motion") else null
	Wardrobe.show_cloth_inside(_rig.scene)
	_rig.add_pivots(HIP_Y)
	_wardrobe.apply(look)
	if _rig.skeleton == null:
		return
	_rig.measure(float(body["scale"]))
	_wardrobe.fit_backpack()
	var hb: int = _rig.bone("hand." + _rig.right)
	if hb >= 0:
		var att := BoneAttachment3D.new()
		att.bone_idx = hb
		_rig.skeleton.add_child(att)
		_rig.hand_r = MK.pivot(att, Vector3(0, 0, 0), "Hand")

func rig_bone(role: String) -> int:
	return _rig.bone(role)

## Model-space torso as an elliptic column: x radius, z radius, bottom and top height.
func torso_bounds() -> Vector4:
	return _rig.torso_bounds()

## Where held cameras sit while filming (chest for sculpted toys, face otherwise), model space.
func aim_anchor() -> Vector3:
	if _rig.fused:
		return Vector3(0.0, 0.95, -0.5)
	return Vector3(0.0, _rig.eye_y if _rig.scene else 1.5, -0.42)

# ------------------------------------------------------------------ wardrobe

## Collapses the head (and the hat on it) for a camera that sits at the eyes.
func set_headless(active: bool) -> void:
	_wardrobe.set_headless(active)

## Show what is stowed in the inventory on the backpack; `kinds` are item ids.
func set_pack_items(kinds: Array) -> void:
	_wardrobe.set_pack_items(kinds)

func supports_wardrobe_item(item: Dictionary) -> bool:
	return _wardrobe.supports(item)

# ------------------------------------------------------------------ base pose

## The base pose of the frame. anim: A enum, a0 = look pitch (rad), a1 = horizontal speed.
## Arm lengths a support arm stretched last frame come back first; the hands relax last.
func animate(anim: int, a0: float, a1: float, dt: float, holding: bool = false, look_yaw: float = 0.0, sprint: bool = false, vertical_speed: float = 0.0) -> void:
	_ik.restore_lengths()
	_locomotion.animate(anim, a0, a1, dt, holding, look_yaw, sprint, vertical_speed)
	_fingers.relax(0.54 if anim == A.RUN else 0.33, 1.0 - exp(-dt * Locomotion.POSE_BLEND_RATE))

func pose_impact(key: String, progress: float, strength: float = 1.0) -> void:
	_locomotion.pose_impact(key, progress, strength)

func pose_upper_body(offset: Vector3) -> void:
	_locomotion.pose_upper_body(offset)

# ------------------------------------------------------------------ action poses

## Turn the shoulders about the vertical axis; positive brings the right shoulder forward.
func twist_upper_body(yaw: float) -> void:
	_poses.twist_upper_body(yaw)

## Bend the spine, chest and head after a raised weapon (`pitch` > 0 aims up, `weight` 0..1).
func pose_aim(pitch: float, weight: float) -> void:
	_poses.pose_aim(pitch, weight)

## The body follows a carried load at `load_at` (world), `heaviness` 0..1.
func pose_carry_posture(load_at: Vector3, heaviness: float, delta: float) -> void:
	_poses.pose_carry_posture(load_at, heaviness, delta)

## Layer an action over the current pose before solving its hand contacts.
func pose_rescue_stance(upper: Vector3, compression: float, transfer: float) -> void:
	_poses.pose_rescue_stance(upper, compression, transfer)

func pose_tool_swing(blade: Vector3, delta: float, body_weight: float = 1.0) -> void:
	_poses.pose_tool_swing(blade, delta, body_weight)

func capture_get_up_pose(source: PlayerModel) -> void:
	_poses.capture_get_up_pose(source._skel if source else null)

func pose_get_up(time: float, delta: float) -> void:
	_poses.pose_get_up(time, delta)

func pose_drowning(water_height: float, eye_height: float, breath: float, intensity: float, time: float, delta: float) -> void:
	_poses.pose_drowning(water_height, eye_height, breath, intensity, time, delta)

func pose_partner_pull(contact: Vector3, normal: Vector3, helper: bool, load: float, ground: bool, delta: float) -> void:
	_poses.pose_partner_pull(contact, normal, helper, load, ground, delta)

func pose_partner_throw(contacts: Dictionary, helper: bool, load: float, drive: float, turn: float, ground: bool, delta: float) -> void:
	_poses.pose_partner_throw(contacts, helper, load, drive, turn, ground, delta)

func pose_partner_release(elapsed: float, duration: float, delta: float) -> void:
	_poses.pose_partner_release(elapsed, duration, delta)

func pose_drag_grip(surface: Vector3, normal: Vector3, delta: float, brace := []) -> void:
	_poses.pose_drag_grip(surface, normal, delta, brace)

# ------------------------------------------------------------------ hands

## Apply grip targets after the normal locomotion pose. The solve preserves bone lengths.
## A side may carry a surface contact (an Array) or a HandHold around part of an item.
func pose_grip(contacts: Dictionary, delta: float, avoid_torso: bool = true, steady_elbows: bool = false, shaft_grip: bool = true, support_load: bool = false) -> void:
	_grip.pose_grip(contacts, delta, avoid_torso, steady_elbows, shaft_grip, support_load)

func pose_item_grip(contacts: Dictionary, delta: float, avoid_torso: bool, steady_elbows: bool, support_load: bool = false, shaft_grip: bool = true) -> void:
	_grip.pose_item_grip(contacts, delta, avoid_torso, steady_elbows, support_load, shaft_grip)

## The shift that brings a held item within reach of both hands. With `toward_face` set the
## item is never pulled that way (a gun stock or binoculars into the face): it drops lower.
func fit_grip(contacts: Dictionary, toward_face := Vector3.ZERO, front_margin: float = -1.0, wrist_above_shoulder: float = INF) -> Vector3:
	return _grip.fit_grip(contacts, toward_face, front_margin, wrist_above_shoulder)

func remember_throw_grip(contacts: Dictionary) -> void:
	_grip.remember_throw_grip(contacts)

func clear_throw_grip() -> void:
	_grip.clear_throw_grip()

## Open the hands from their actual release pose, then let the arms follow through.
func pose_prop_release(elapsed: float, duration: float) -> void:
	_grip.pose_prop_release(elapsed, duration)

func left_grip_body() -> RigidBody3D:
	return _grip.left_grip_body()

func left_grip_span() -> Vector4:
	return _grip.left_grip_span()

## Moves a hand target that lies inside the torso to just outside its surface.
func clear_of_torso(point: Vector3, side: int, margin: float = 0.07) -> Vector3:
	return _grip.clear_of_torso(point, side, margin)
