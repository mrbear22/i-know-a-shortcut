extends RefCounted
## Poses layered over the base pose for actions: the upper body following a raised weapon or
## a carried load, tool swings, rescue and partner stances (throw, pull, release, drag) with
## the feet planted, getting up from a captured lying pose, and struggling in deep water.
## Each pose places the body and then hands its contacts to the hand grip.
##
## State: the smoothed carry posture and tool swing, the captured get-up pose and the rig's
## partner curves. It survives a body change. Local to each peer: the world drives it every
## frame from replicated state.
## Dependencies: the rig, the locomotion pose it bends and the hand grip.

const ModelRig = preload("res://src/entities/player/model_rig.gd")
const Locomotion = preload("res://src/entities/player/locomotion.gd")
const HandGrip = preload("res://src/entities/player/hand_grip.gd")

## Partner throw and pull curves of the rig, authored in Blender (see the rig's partner_motion).
var partner_motion: AnimationLibrary
var _rig: ModelRig
var _locomotion: Locomotion
var _grip: HandGrip

func _init(rig: ModelRig, locomotion: Locomotion, grip: HandGrip) -> void:
	_rig = rig
	_locomotion = locomotion
	_grip = grip

## Turn the shoulders about the vertical axis on top of the current pose. Positive
## brings the right shoulder forward. Spine and chest share the turn.
func twist_upper_body(yaw: float) -> void:
	_rig.turn_bones(_rig.model.global_basis.y, {"spine": yaw * 0.5, "chest": yaw * 0.5})

## Bend the spine, chest and head after a raised weapon: `pitch` > 0 follows an aim
## upwards. `weight` 0..1 is how far the weapon is raised; the head also drops a little
## onto the stock or the eyepieces.
func pose_aim(pitch: float, weight: float) -> void:
	if weight < 0.01:
		return
	var tilt := pitch * weight
	# The three shares add up to the whole aim, so the face points where the weapon does.
	_rig.turn_bones(_rig.model.global_basis.x, {"spine": tilt * 0.10, "chest": tilt * 0.20, "head": tilt * 0.70 - 0.08 * weight})

## Smoothed body response to a carried load: x twist toward it, y bend toward its height,
## z lean back against its weight. Reset when a carry starts.
var _carry_posture: Vector3 = Vector3.ZERO
var _carry_posture_frame: int = -10

## The body follows what the hands carry: the shoulders turn toward the load, the back bends
## down to a low one and straightens for a high one, a heavy load makes the explorer lean back
## to balance it, and the head looks at it. `load_at` is the item's centre in world space,
## `heaviness` 0..1.
func pose_carry_posture(load_at: Vector3, heaviness: float, delta: float) -> void:
	if not _rig.skeleton:
		return
	var frame := Engine.get_process_frames()
	if frame - _carry_posture_frame > 2:
		_carry_posture = Vector3.ZERO
	_carry_posture_frame = frame
	var local := _rig.model.global_transform.affine_inverse() * load_at
	var ahead: float = maxf(0.25, -local.z)
	var twist := clampf(atan2(-local.x, ahead), -0.95, 0.95) * 0.55
	var chest_height := (_rig.eye_y if _rig.eye_y > 0.0 else 1.3) * 0.72
	var bend: float = clampf(atan2(local.y - chest_height, ahead), -0.9, 0.6)
	var goal: Vector3 = Vector3(twist, bend, 0.11 * clampf(heaviness, 0.0, 1.0))
	_carry_posture = _carry_posture.lerp(goal, 1.0 - exp(-delta * 7.0))
	var turn: float = _carry_posture.x
	var reach: float = _carry_posture.y
	var lean: float = _carry_posture.z
	_rig.turn_bones(_rig.model.global_basis.y, {"spine": turn * 0.40, "chest": turn * 0.45, "head": turn * 0.25})
	# Bending down comes mostly from the lower back; looking up mostly from the head.
	var lower: float = minf(reach, 0.0)
	var upper: float = maxf(reach, 0.0)
	_rig.turn_bones(_rig.model.global_basis.x, {"spine": lower * 0.30 + upper * 0.08 + lean, "chest": lower * 0.20 + upper * 0.12 + lean * 0.5,
		"head": lower * 0.30 + upper * 0.55 - lean * 1.2})

## Layer an action over the current pose before solving its hand contacts.
func pose_rescue_stance(upper: Vector3, compression: float, transfer: float) -> void:
	_locomotion.pose_upper_body(upper)
	if not _rig.skeleton or not _rig.bones.has("hips"):
		return
	var pelvis: Array = _rig.bones["hips"]
	var index: int = pelvis[0]
	var shift := Vector3(transfer * 0.15, -compression * 0.14, -compression * 0.12) * _rig.leg_span
	var parent := _rig.skeleton.get_bone_parent(index)
	var frame := _rig.scene.transform.basis
	if parent >= 0:
		frame *= _rig.skeleton.get_bone_global_rest(parent).basis
	_rig.skeleton.set_bone_pose_position(index, _rig.skeleton.get_bone_pose_position(index) + frame.inverse() * shift)
	_rig.pose("hips", Basis.from_euler(Vector3(-compression * 0.12, upper.y * 0.36, -transfer * 0.12)))
	_rig.pose("thigh." + _rig.left, Basis(Vector3.RIGHT, _rig.leg_l.rotation.x + compression * 0.26 - transfer * 0.13))
	_rig.pose("thigh." + _rig.right, Basis(Vector3.RIGHT, _rig.leg_r.rotation.x + compression * 0.26 + transfer * 0.13))
	_rig.pose("shin." + _rig.left, Basis(Vector3.RIGHT, -_locomotion.knees().x - compression * 0.34))
	_rig.pose("shin." + _rig.right, Basis(Vector3.RIGHT, -_locomotion.knees().y - compression * 0.34))

var _tool_load: float = 0.0
var _tool_follow: float = 0.0
var _blade_height: float = 0.0

func pose_tool_swing(blade: Vector3, delta: float, body_weight: float = 1.0) -> void:
	var lift: float = smoothstep(0.07, 0.90, blade.y)
	var down: float = smoothstep(0.05, 0.80, -blade.y)
	var descent: float = maxf(0.0, (_blade_height - blade.y) / maxf(delta, 0.001))
	var drive := smoothstep(0.8, 5.6, descent) * (1.0 - lift)
	_blade_height = blade.y
	_tool_load = lerpf(_tool_load, lift, 1.0 - exp(-19.0 * delta))
	_tool_follow = lerpf(_tool_follow, maxf(down * 0.71, drive), 1.0 - exp(-delta * (23.0 if drive > _tool_follow else 10.0)))
	var traverse: float = clampf(blade.x, -1.0, 1.0)
	var coil := _tool_load * (1.0 - _tool_follow)
	var finish := _tool_follow
	var twist: float = (-traverse * 0.56 - coil * 0.24 + finish * 0.14) * body_weight
	_rig.head.rotation.y -= twist * 0.46
	pose_rescue_stance(Vector3((coil * 0.46 - finish * 0.67) * body_weight, twist * 0.4,
		(-coil * 0.23 + finish * 0.19) * body_weight), (coil * 0.33 + finish * 0.73) * body_weight, (-0.78 * coil + 0.89 * finish) * body_weight)
	twist_upper_body(twist * 0.72)
	_rig.head.rotation.y += twist * 0.46

var _get_up_pose: Array[Transform3D] = []

## Remember the pose of `source`, the skeleton of the body lying on the ground, to rise from.
func capture_get_up_pose(source: Skeleton3D) -> void:
	_get_up_pose.clear()
	if not source or not _rig.skeleton or source.get_bone_count() != _rig.skeleton.get_bone_count():
		return
	source.force_update_all_bone_transforms()
	for index: int in source.get_bone_count():
		_get_up_pose.append(source.global_transform * source.get_bone_global_pose(index))

func pose_get_up(time: float, delta: float) -> void:
	if not _rig.skeleton:
		return
	var stand: float = smoothstep(0.42, 1.0, time)
	_pose_team_stance(Vector3(-0.94 * (1.0 - stand), 0.18 * (1.0 - stand), -0.15 * (1.0 - stand)),
		2.2 * (1.0 - stand), 0.42 * (1.0 - stand), 0.17 * (1.0 - stand), true)
	var hands: Dictionary = {}
	if stand < 0.69:
		var brace: Vector3 = _rig.model.to_global(Vector3(0.34, 0.10 + stand * 0.30, -0.52))
		hands[1] = [brace, Vector3.UP, 0.1, 0.018, false]
	_grip.pose_grip(hands, delta)
	var blend: float = 1.0 - smoothstep(0.0, 0.52, time)
	if blend <= 0.0:
		_get_up_pose.clear()
		return
	var frame: Transform3D = _rig.skeleton.global_transform.affine_inverse()
	for index: int in _get_up_pose.size():
		_rig.skeleton.set_bone_global_pose_override(index, frame * _get_up_pose[index], blend, false)

func pose_drowning(water_height: float, eye_height: float, breath: float, intensity: float, time: float, delta: float) -> void:
	var exhaustion: float = smoothstep(0.40, 0.95, breath)
	var strength: float = intensity * (1.0 - exhaustion)
	var stroke: float = time * 8.6
	var face_height: float = water_height + 0.025 + 0.076 * sin(stroke * 0.58) - 0.40 * exhaustion
	var natural_height: float = _rig.model.global_position.y + eye_height
	var head_bone: int = _rig.bone("head")
	if _rig.skeleton and head_bone >= 0:
		_rig.skeleton.force_update_all_bone_transforms()
		natural_height = _rig.skeleton.to_global(_rig.skeleton.get_bone_global_pose(head_bone).origin).y + 0.15
	# Out of their depth they still fight up to the surface; only exhaustion pulls them under.
	_rig.model.position.y += clampf(face_height - natural_height, -0.32, 1.6) * intensity
	var base_head: Vector3 = _rig.head.rotation
	_rig.head.rotation.x += (0.37 * (1.0 - exhaustion) - 0.18 * exhaustion) * intensity
	_rig.head.rotation.z += sin(stroke * 0.48) * 0.08 * strength
	pose_rescue_stance(Vector3(0.19 * strength - 0.31 * exhaustion, sin(stroke * 0.56) * 0.12 * strength,
		sin(stroke * 0.49) * 0.18 * strength), 0.22 * intensity, 0.0)
	_rig.head.rotation = base_head
	_rig.pose("hips", Basis.from_euler(Vector3(-0.12 * strength, sin(stroke * 0.57) * 0.18 * strength, sin(stroke * 0.47) * 0.15 * strength)))
	var contacts: Dictionary = {}
	for side: int in [1, -1]:
		var suffix: String = _rig.right if side > 0 else _rig.left
		var kick: float = sin(stroke * (1.05 if side > 0 else 0.85) + side * 1.5)
		_rig.pose("thigh." + suffix, Basis.from_euler(Vector3(-0.27 * strength + 0.50 * kick * strength, 0.0, side * 0.16 * strength)))
		_rig.pose("shin." + suffix, Basis(Vector3.RIGHT, -0.13 - (0.32 + maxf(0.0, -kick) * 0.82) * strength))
		_rig.pose("foot." + suffix, Basis(Vector3.RIGHT, (0.32 + kick * 0.17) * strength))
		var press: float = smoothstep(-0.48, 0.91, sin(stroke + side * 1.09)) * strength
		var at: Vector3 = _rig.model.to_global(Vector3(side * (0.25 + 0.29 * strength - 0.16 * press), 0.78,
			-0.13 - 0.26 * strength + press * 0.21))
		# Hands thrash above the surface and slap down into it.
		at.y = water_height + (0.17 - 0.25 * press) * strength - 0.43 * exhaustion
		contacts[side] = [at, Vector3.UP, 0.05, 0.012, false]
	_grip.pose_grip(contacts, delta)

func _pose_team_stance(upper: Vector3, compression: float, transfer: float, stagger: float, ground: bool) -> void:
	if not _rig.skeleton:
		return
	var feet: Dictionary = {}
	if ground:
		_rig.skeleton.force_update_all_bone_transforms()
		for side: int in [1, -1]:
			var suffix: String = _rig.right if side > 0 else _rig.left
			var foot: int = _rig.bone("foot." + suffix)
			if foot >= 0:
				var at: Transform3D = _rig.skeleton.get_bone_global_pose(foot)
				var spread: Vector3 = _rig.model.global_basis * Vector3(side * 0.075, 0.0, side * stagger)
				at.origin += _rig.skeleton.global_basis.inverse() * spread
				feet[suffix] = at
	pose_rescue_stance(upper, compression, transfer)
	for suffix: String in feet:
		_plant_drag_foot(suffix, feet[suffix])

func pose_partner_pull(contact: Vector3, normal: Vector3, helper: bool, load: float, ground: bool, delta: float) -> void:
	var sign: int = 1 if helper else -1
	if helper and partner_motion:
		var motion: Animation = partner_motion.get_animation(&"pull")
		var upper: Vector3 = motion.value_track_interpolate(0, load)
		var stance: Vector3 = motion.value_track_interpolate(1, load)
		_pose_team_stance(upper, stance.x, stance.y, stance.z, ground)
		_lower_drag_stance(contact)
	else:
		_pose_team_stance(Vector3(0.25 - 0.38 * load, 0.0, 0.12), 0.24 + 0.32 * load, 0.19, 0.0, ground)
	var hands: Dictionary = {sign: [contact, normal, 0.91, 0.018, false]}
	if helper and load < 0.72:
		var brace: Vector3 = _rig.model.to_global(Vector3(-0.37, 0.10 + 0.19 * load, -0.35))
		hands[-sign] = [brace, Vector3.UP, 0.08, 0.013, false]
	_grip.pose_linked(hands, delta)

func pose_partner_throw(contacts: Dictionary, helper: bool, load: float, drive: float, turn: float, ground: bool, delta: float) -> void:
	if not partner_motion:
		return
	var motion: Animation = partner_motion.get_animation(&"throw_drive" if drive > 0.0 else &"throw_load")
	var at: float = drive if drive > 0.0 else load
	var upper: Vector3 = motion.value_track_interpolate(0, at)
	var stance: Vector3 = motion.value_track_interpolate(1, at)
	var weight: float = 1.0 if helper else 0.68
	_pose_team_stance(upper * Vector3(weight, turn, turn), stance.x * weight, stance.y * turn, stance.z, ground)
	_grip.pose_linked(contacts, delta)

func pose_partner_release(elapsed: float, duration: float, delta: float) -> void:
	var extension: float = 1.0 - smoothstep(0.0, duration, elapsed)
	_pose_team_stance(Vector3(0.49 * extension, 0.0, 0.10 * extension), 0.22, 0.42 * extension, 0.19, true)
	var hands: Dictionary = {}
	for side: int in [1, -1]:
		hands[side] = [_rig.model.to_global(Vector3(side * 0.24, 0.96 + 0.62 * extension, -0.23 - 0.36 * extension)),
			-_rig.model.global_basis.z, 0.05, 0.0, false]
	_grip.pose_grip(hands, delta)

func _lower_drag_stance(surface: Vector3) -> void:
	var shoulder_index: int = _rig.bone("upper_arm." + _rig.right)
	var elbow_index: int = _rig.bone("forearm." + _rig.right)
	var hand_index: int = _rig.bone("hand." + _rig.right)
	var pelvis: int = _rig.bone("hips")
	if mini(mini(shoulder_index, elbow_index), mini(hand_index, pelvis)) < 0:
		return
	_rig.skeleton.force_update_all_bone_transforms()
	var shoulder := _rig.skeleton.get_bone_global_pose(shoulder_index).origin
	var elbow := _rig.skeleton.get_bone_global_pose(elbow_index).origin
	var hand := _rig.skeleton.get_bone_global_pose(hand_index).origin
	var reach := shoulder.distance_to(elbow) + elbow.distance_to(hand)
	var gap := shoulder - _rig.skeleton.to_local(surface)
	var vertical: float = sqrt(maxf(0.0, pow(reach * 0.98, 2.0) - Vector2(gap.x, gap.z).length_squared()))
	var drop: float = clampf(gap.y - vertical, 0.0, _rig.leg_span * 0.34)
	if drop < 0.003:
		return
	var feet: Dictionary = {}
	for suffix in [_rig.left, _rig.right]:
		var index: int = _rig.bone("foot." + suffix)
		if index >= 0:
			feet[suffix] = _rig.skeleton.get_bone_global_pose(index)
	var parent := _rig.skeleton.get_bone_parent(pelvis)
	var frame := Basis.IDENTITY if parent < 0 else _rig.skeleton.get_bone_global_pose(parent).basis
	var origin := _rig.skeleton.get_bone_pose_position(pelvis)
	_rig.skeleton.set_bone_pose_position(pelvis, origin - frame.inverse() * Vector3.UP * drop)
	for suffix in feet:
		_plant_drag_foot(suffix, feet[suffix])

func _plant_drag_foot(suffix: String, target: Transform3D) -> void:
	var thigh: int = _rig.bone("thigh." + suffix)
	var shin: int = _rig.bone("shin." + suffix)
	var foot: int = _rig.bone("foot." + suffix)
	if mini(thigh, mini(shin, foot)) < 0:
		return
	_rig.skeleton.force_update_all_bone_transforms()
	var hip := _rig.skeleton.get_bone_global_pose(thigh)
	var knee := _rig.skeleton.get_bone_global_pose(shin)
	var ankle := _rig.skeleton.get_bone_global_pose(foot)
	var top := hip.origin.distance_to(knee.origin)
	var lower := knee.origin.distance_to(ankle.origin)
	var axis := (target.origin - hip.origin).normalized()
	if axis.is_zero_approx() or minf(top, lower) < 0.002:
		return
	var distance: float = clampf(target.origin.distance_to(hip.origin), absf(top - lower) + 0.002, top + lower - 0.002)
	var ahead := -_rig.model.global_basis.z
	ahead = (_rig.skeleton.global_basis.inverse() * ahead).normalized()
	var bend := (ahead - axis * ahead.dot(axis)).normalized()
	if bend.is_zero_approx():
		return
	var along := (top * top + distance * distance - lower * lower) / (2.0 * distance)
	var joint := hip.origin + axis * along + bend * sqrt(maxf(0.0, top * top - along * along))
	_rig.aim_bone(thigh, hip.basis, knee.origin - hip.origin, joint - hip.origin, 1.0)
	_rig.skeleton.force_update_all_bone_transforms()
	knee = _rig.skeleton.get_bone_global_pose(shin)
	ankle = _rig.skeleton.get_bone_global_pose(foot)
	_rig.aim_bone(shin, knee.basis, ankle.origin - knee.origin, target.origin - knee.origin, 1.0)
	_rig.skeleton.force_update_all_bone_transforms()
	_rig.set_bone_basis(foot, target.basis, 1.0)

func pose_drag_grip(surface: Vector3, normal: Vector3, delta: float, brace := []) -> void:
	if not _rig.skeleton:
		return
	_lower_drag_stance(surface + normal * 0.022)
	# The pelvis lowers through the knees while the torso keeps its own pose.
	_grip.set_blend(1, 1.0)
	var contacts := {1: [surface, normal, 0.96, 0.022, true]}
	if brace.is_empty():
		_grip.set_blend(-1, 0.0)
		_grip.drop_contact(-1)
	else:
		contacts[-1] = brace
	_grip.pose_grip(contacts, delta)
