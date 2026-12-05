extends RefCounted
## The base pose of every frame: a procedural pose per animation state (PlayerModel.A) on the
## pivots, carried to the bones, the rig's walk and idle clips blended over it, the hips kept
## on the supporting foot, landings absorbed by the knees, blinking and the bandana drape.
## Also plays the rig's one-shot impact clips over the current pose.
##
## State: gait phases and clip weights, the smoothed limb and knee angles, the landing and
## lying blends and the drape's motion. It survives a body change, so a new look keeps its
## stride. Local to each peer: the world passes the state, speeds and look angles it
## interpolates from replicated walkers.
## Dependencies: the rig and its motion clips.

const ModelRig = preload("res://src/entities/player/model_rig.gd")

var _rig: ModelRig

func _init(rig: ModelRig) -> void:
	_rig = rig

var _phase: float = 0.0
var _blink: float = 2.0
var _tumble: float = 0.0
var _land: float = 0.0
var _prev_anim: int = 0
var _lie: float = 0.0
var _air_fall: float = 0.0
var _air_pose_speed: float = 0.0
var _walk_cycle: float = 0.0
var _walk_weight: float = 0.0
var _idle_cycle: float = 0.0
var _idle_weight: float = 0.0
var _stride_speed: float = 0.0
var _sprint_weight: float = 0.0
var _look_yaw: float = 0.0
var _support_offset: float = 0.0
const GROUNDED := [PlayerModel.A.IDLE, PlayerModel.A.WALK, PlayerModel.A.RUN, PlayerModel.A.CARRY, PlayerModel.A.CROUCH, PlayerModel.A.AIM, PlayerModel.A.WAVE, PlayerModel.A.PUNCH, PlayerModel.A.PANIC]

## Per-second rates of the locomotion blends: stride speed and clip weights, the limb pose
## chasing its target, the head turn, and how fast a landing crouch springs back.
const GAIT_BLEND_RATE: float = 14.0
const POSE_BLEND_RATE: float = 20.0
const LOOK_BLEND_RATE: float = 8.0
const LANDING_RECOVERY: float = 5.5

## Playback speed of every gait and idle cycle relative to real time.
const ANIMATION_TEMPO: float = 1.12

## Fall speed (m/s) at which a landing is absorbed fully; slower drops bend the knees less.
const HARD_LANDING_SPEED: float = 7.0
var _elbow: float = 0.0
var _knee_l: float = 0.0
var _knee_r: float = 0.0
var _grounded: bool = true
var _hop: float = 0.0
var _hips_dy: float = 0.0

## The smoothed knee bends of the current pose, left and right.
func knees() -> Vector2:
	return Vector2(_knee_l, _knee_r)

func _arm(side: String, pivot: Node3D, sign_x: float) -> void:
	# T-pose rigs: first drop the arm along the body; arms-down rigs (generated art) need no drop
	var down: Basis = Basis()
	var r := pivot.rotation
	if _rig.fused:
		# Sculpted arms keep their conservative locomotion swing.
		_rig.pose("forearm." + side, Basis.IDENTITY)
		_rig.pose("hand." + side, Basis.IDENTITY)
		_rig.pose("upper_arm." + side, Basis.from_euler(Vector3(clampf(r.x * 0.3, -0.3, 0.3), 0.0, clampf(r.z * 0.12, -0.15, 0.15))))
		return
	# the drop from the T-pose is shared by clavicle and shoulder so neither joint bends sharply
	var clav: bool = _rig.clavicle
	if _rig.bones.has("upper_arm." + side):
		if clav:   # raised arms (filming) use the plain shoulder so the hands still meet
			var up: float = clampf(absf(r.x) - 0.8, 0.0, 1.0)
			_rig.pose("shoulder." + side, Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(24.0 * (1.0 - up))))
			down = Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(lerpf(44.0, 62.0, up)))
		else:
			down = Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(62.0))
	# arms raised forward (aiming/filming) also turn in so the hands meet in front of the face
	var raised: float = clampf(absf(r.x) - 0.8, 0.0, 1.0)
	var inward := -r.z * raised * 1.7
	var swing := Basis.from_euler(Vector3(r.x, inward, r.z * 0.6 * (1.0 - clampf(absf(r.x) - 0.8, 0.0, 1.0))))
	_rig.pose("upper_arm." + side, swing * down)
	# T-pose forearm lies along X: the elbow bends forward around the vertical axis
	var bend: float = maxf(_elbow, lerpf(_elbow, 0.95, raised))
	_rig.pose("forearm." + side, Basis(Vector3.UP, sign_x * bend))
	_rig.pose("hand." + side, Basis.IDENTITY)

func apply_skeleton() -> void:
	if _rig.skeleton == null:
		return
	var tr := _rig.torso.rotation * 0.5
	if _rig.fused:
		tr = Vector3(clampf(tr.x, -0.18, 0.18), clampf(tr.y, -0.16, 0.16), clampf(tr.z, -0.08, 0.08))
	_rig.pose("hips", Basis.IDENTITY)
	_rig.pose("spine", Basis.from_euler(tr))
	_rig.pose("chest", Basis.from_euler(tr))
	_rig.pose("head", Basis.from_euler(_rig.head.rotation * (0.5 if _rig.fused else 1.0)))
	_arm(_rig.right, _rig.arm_r, 1.0)
	_arm(_rig.left, _rig.arm_l, -1.0)
	# legs: knees bend back, feet stay level; on the ground the hips follow the leg that carries
	# the weight, so feet never sink into (or float above) the floor
	var reach: float = 0.0
	var full: float = 0.0
	for leg in [[_rig.right, _rig.leg_r.rotation.x, _knee_r], [_rig.left, _rig.leg_l.rotation.x, _knee_l]]:
		var lx: float = leg[1]
		var kn: float = leg[2]
		_rig.pose("thigh." + leg[0], Basis(Vector3.RIGHT, lx))
		_rig.pose("shin." + leg[0], Basis(Vector3.RIGHT, -kn))
		_rig.pose("foot." + leg[0], Basis(Vector3.RIGHT, (kn - lx) * (1.0 if _grounded else 0.3)))
		var hip_index: int = _rig.bone("thigh." + leg[0])
		var knee_index: int = _rig.bone("shin." + leg[0])
		var ankle_index: int = _rig.bone("foot." + leg[0])
		if mini(hip_index, mini(knee_index, ankle_index)) < 0:
			continue
		var hp := _rig.skeleton.get_bone_global_rest(hip_index).origin
		var kp := _rig.skeleton.get_bone_global_rest(knee_index).origin
		var ap := _rig.skeleton.get_bone_global_rest(ankle_index).origin
		var l1 := hp.y - kp.y
		var l2 := kp.y - ap.y
		full = l1 + l2
		reach = maxf(reach, l1 * cos(lx) + l2 * cos(lx - kn))
	if _rig.bones.has("hips"):
		var b: Array = _rig.bones["hips"]
		var dy := (reach - full + _hop) if _grounded else clampf(_rig.hips.position.y - PlayerModel.HIP_Y, -0.26 if _prev_anim == PlayerModel.A.SIT else -0.1, 0.1)
		_hips_dy = lerpf(_hips_dy, dy, 0.8 if _grounded else 0.2)
		_rig.skeleton.set_bone_pose_position(b[0], _rig.skeleton.get_bone_rest(b[0]).origin + Vector3(0, _hips_dy, 0))

## anim: A enum, a0 = look pitch (rad), a1 = horizontal speed.
func _walk_arm_swing() -> float:
	if _rig.motion.is_empty():
		return sin(_phase)
	var clip: Dictionary = _rig.motion[_rig.definition["clips"]["walk"]["clip"]]
	var tracks: Dictionary = clip["tracks"]
	var frame: float = _walk_cycle * (int(clip["count"]) - 1)
	var index: int = floori(frame)
	var following: int = mini(index + 1, int(clip["count"]) - 1)
	var left: Array = tracks["thigh.L"]
	var right: Array = tracks["thigh.R"]
	var lead := lerpf(left[index * 4] - right[index * 4],
		left[following * 4] - right[following * 4], frame - index)
	return clampf(-lead * 1.7, -0.72, 0.72)

func _motion_track(track: Array, index: int, width: int) -> Vector3:
	var at := index * width
	return Vector3(track[at], track[at + 1], track[at + 2])

func _blend_clip(role: String, normalized: float, weight: float) -> void:
	if weight < 0.002 or not _rig.skeleton:
		return
	var binding: Dictionary = _rig.definition["clips"].get(role, {})
	if binding.is_empty():
		return
	var clip: Dictionary = _rig.motion[binding["clip"]]
	var axes: Array = binding["offset"]
	var offset_axes: Vector3 = Vector3(axes[0], axes[1], axes[2])
	var sample := clampf(normalized, 0.0, 1.0) * (int(clip["count"]) - 1)
	var first: int = floori(sample)
	var last: int = mini(first + 1, int(clip["count"]) - 1)
	var fraction := sample - first
	var tracks: Dictionary = clip["tracks"]
	for part: String in binding["bones"]:
		var target := part
		if part.ends_with(".L"):
			target = part.get_slice(".", 0) + "." + _rig.left
		elif part.ends_with(".R"):
			target = part.get_slice(".", 0) + "." + _rig.right
		if not _rig.bones.has(target) or not tracks.has(part):
			continue
		var bone: Array = _rig.bones[target]
		var track: Array = tracks[part]
		var xyz: Vector3 = _motion_track(track, first, 4)
		var a := Quaternion(xyz.x, xyz.y, xyz.z, track[first * 4 + 3]).normalized()
		xyz = _motion_track(track, last, 4)
		var b := Quaternion(xyz.x, xyz.y, xyz.z, track[last * 4 + 3]).normalized()
		var rest_world: Basis = bone[2]
		var offset := (rest_world.inverse() * Basis(a.slerp(b, fraction)) * rest_world).get_rotation_quaternion()
		var rest: Quaternion = bone[1]
		var current := _rig.skeleton.get_bone_pose_rotation(bone[0])
		_rig.skeleton.set_bone_pose_rotation(bone[0], current.slerp(rest * offset, weight))
	if _rig.bones.has("hips") and tracks.has("offset"):
		var hips_index: int = _rig.bones["hips"][0]
		var track: Array = tracks["offset"]
		var displacement := _motion_track(track, first, 3).lerp(_motion_track(track, last, 3), fraction)
		displacement -= _motion_track(track, 0, 3)
		var parent_index := _rig.skeleton.get_bone_parent(hips_index)
		var model_basis := _rig.scene.transform.basis
		if parent_index >= 0:
			model_basis *= _rig.skeleton.get_bone_global_rest(parent_index).basis
		var local := model_basis.inverse() * (displacement * offset_axes * (_rig.leg_span / 0.83))
		var origin := _rig.skeleton.get_bone_pose_position(hips_index)
		_rig.skeleton.set_bone_pose_position(hips_index, origin + local * weight)

func _settle_walk_support(delta: float) -> void:
	if not _rig.skeleton or not _rig.bones.has("hips"):
		return
	var target: float = 0.0
	if _grounded and _walk_weight > 0.015:
		_rig.skeleton.force_update_all_bone_transforms()
		var lowest: float = INF
		for side in [_rig.left, _rig.right]:
			var bone: Array = _rig.bones.get("foot." + side, [])
			if bone.is_empty():
				continue
			var foot := _rig.scene.transform * _rig.skeleton.get_bone_global_pose(bone[0]).origin
			var rest: Vector3 = bone[3]
			lowest = minf(lowest, foot.y - rest.y)
		if is_finite(lowest):
			target = clampf(-lowest, -0.14, 0.19) * _walk_weight
	_support_offset = lerpf(_support_offset, target, 1.0 - exp(-delta * 26.0))
	if absf(_support_offset) > 0.0001:
		var index: int = _rig.bones["hips"][0]
		var parent_index := _rig.skeleton.get_bone_parent(index)
		var model_basis := _rig.scene.transform.basis
		if parent_index >= 0:
			model_basis *= _rig.skeleton.get_bone_global_rest(parent_index).basis
		_rig.skeleton.set_bone_pose_position(index, _rig.skeleton.get_bone_pose_position(index)
			+ model_basis.inverse() * (Vector3.UP * _support_offset))

func pose_impact(key: String, progress: float, strength: float = 1.0) -> void:
	var time: float = clampf(progress, 0.0, 1.0)
	var weight := smoothstep(0.0, 0.17, time) * (1.0 - smoothstep(0.72, 1.0, time)) * strength
	_blend_clip(key, time, weight)

var _scarf_motion: Vector3 = Vector3.ZERO
var _scarf_velocity: Vector3 = Vector3.ZERO
var _scarf_phase: float = 0.0

func animate(anim: int, a0: float, a1: float, dt: float, holding: bool = false, look_yaw: float = 0.0, sprint: bool = false, vertical_speed: float = 0.0) -> void:
	_blink -= dt
	var blink_s: float = 1.0
	if _blink < 0.0:
		blink_s = 0.1
		if _blink < -0.12:
			_blink = randf_range(2.0, 5.0)
	for e in _rig.eyes:
		e.scale.y = lerpf(e.scale.y, blink_s, 0.6)
	if _prev_anim == PlayerModel.A.AIR and anim != PlayerModel.A.AIR:
		_land = clampf((-_air_fall - 1.0) / (HARD_LANDING_SPEED - 1.0), 0.0, 1.0)
	if anim == PlayerModel.A.AIR:
		_air_pose_speed = vertical_speed if _prev_anim != PlayerModel.A.AIR else lerpf(_air_pose_speed, vertical_speed, 1.0 - exp(-dt * POSE_BLEND_RATE))
	_air_fall = minf(_air_fall, vertical_speed) if anim == PlayerModel.A.AIR else 0.0
	_prev_anim = anim
	_land = maxf(0.0, _land - dt * LANDING_RECOVERY)
	var tempo := dt * ANIMATION_TEMPO
	var blend := 1.0 - exp(-dt * GAIT_BLEND_RATE)
	_stride_speed = lerpf(_stride_speed, a1, blend)
	_sprint_weight = lerpf(_sprint_weight, 1.0 if sprint and anim == PlayerModel.A.RUN else 0.0, blend)
	_look_yaw = lerpf(_look_yaw, clampf(look_yaw, -0.20, 0.20), 1.0 - exp(-dt * LOOK_BLEND_RATE))
	_walk_weight = lerpf(_walk_weight, smoothstep(0.12, 1.4, _stride_speed) if anim in [PlayerModel.A.WALK, PlayerModel.A.CARRY] else 0.0, blend)
	_idle_weight = lerpf(_idle_weight, 0.48 if anim == PlayerModel.A.IDLE else 0.0, blend)
	_idle_cycle = fposmod(_idle_cycle + tempo * 0.21, 2.0)
	if _walk_weight > 0.005:
		var stride: float = clampf(_rig.leg_span * 2.95, 0.72, 1.8)
		_walk_cycle = fposmod(_walk_cycle + tempo * clampf(_stride_speed / stride, 0.25, 2.1), 1.0)
	var sp := a1
	var swing: float = 0.0
	var bob: float = 0.0
	var lean: float = 0.0
	var arm_l_r: Vector3 = Vector3(0, 0, -0.15)
	var arm_r_r: Vector3 = Vector3(0, 0, 0.15)
	var leg_l_r: float = 0.0
	var leg_r_r: float = 0.0
	var head_pitch: float = clampf(-a0 * 0.35, -0.35, 0.45)
	var lie_target: float = 0.0
	var hip_y := PlayerModel.HIP_Y
	var waddle: float = 0.0
	var elbow: float = 0.15
	var knee_l: float = 0.06
	var knee_r: float = 0.06
	match anim:
		PlayerModel.A.WALK, PlayerModel.A.RUN, PlayerModel.A.CARRY:
			var run := anim == PlayerModel.A.RUN
			_phase = _phase + tempo * (7.0 + sp * 1.7) if run else _walk_cycle * TAU
			swing = sin(_phase) if run else _walk_arm_swing() * smoothstep(0.12, 1.4, _stride_speed)
			bob = absf(sin(_phase)) * (0.08 if run else 0.045)
			lean = lerpf(0.18, 0.40, _sprint_weight) if run else 0.055
			waddle = sin(_phase) * (0.08 if run else 0.06)
			leg_l_r = swing
			leg_r_r = -swing
			arm_l_r = Vector3(-swing * (1.1 if run else 0.66), 0, -0.22)
			arm_r_r = Vector3(swing * (1.1 if run else 0.66), 0, 0.22)
			elbow = lerpf(0.98, 1.37, _sprint_weight) if run else 0.37
			# the leg that swings forward folds at the knee
			knee_l = (0.3 if run else 0.12) + maxf(0.0, -cos(_phase)) * (1.4 if run else 0.8)
			knee_r = (0.3 if run else 0.12) + maxf(0.0, cos(_phase)) * (1.4 if run else 0.8)
		PlayerModel.A.IDLE:
			_phase += tempo * 2.0
			bob = sin(_phase) * 0.01
			arm_l_r = Vector3(0, 0, -0.16 + sin(_phase) * 0.03)
			arm_r_r = Vector3(0, 0, 0.16 - sin(_phase) * 0.03)
		PlayerModel.A.CROUCH:
			var pace: float = smoothstep(0.10, 1.45, _stride_speed)
			_phase = fposmod(_phase + tempo * 6.4 * pace, TAU)
			var swing_step := sin(_phase) * pace
			var flight: float = cos(_phase)
			hip_y = PlayerModel.HIP_Y - 0.16
			# A deeper fold tears the skinned shorts at the seat and knees, so the
			# squat stays moderate and the torso leans further forward instead.
			# The shin stays nearly upright: tilting it forward bent the boot at the
			# ankle until its lining showed through the leg below the knee.
			# A deeper fold at the hip stretched the seat of the shorts open.
			lean = 0.46 + 0.045 * pace
			waddle = swing_step * 0.045
			leg_l_r = -0.70 + swing_step * 0.30
			leg_r_r = -0.70 - swing_step * 0.30
			knee_l = 0.98 + maxf(0.0, -flight) * 0.22 * pace
			knee_r = 0.98 + maxf(0.0, flight) * 0.22 * pace
			elbow = lerpf(0.90, 0.54, pace)
			# The unloaded arm balances the opposite step. A held contact
			# can replace either arm after this locomotion pose is evaluated.
			arm_l_r = Vector3(-0.31 - swing_step * 0.48, 0.0, -0.13 - 0.09 * maxf(0.0, -swing_step))
			arm_r_r = Vector3(-0.31 + swing_step * 0.48, 0.0, 0.13 + 0.09 * maxf(0.0, swing_step))
		PlayerModel.A.AIR:
			# Three body poses follow the arc: the push-off just after leaving the ground
			# (legs trailing and straight, arms swung up), the tuck around the peak (knees
			# drawn up), and the reach for the ground on the way down (legs extended,
			# arms out for balance). Bones only turn; the body is never scaled.
			var push: float = smoothstep(2.0, 5.5, _air_pose_speed)
			var reach: float = smoothstep(0.5, 5.5, -_air_pose_speed)
			var tuck: float = maxf(0.0, 1.0 - push - reach)
			leg_l_r = 0.30 * push - 0.55 * tuck - 0.32 * reach
			leg_r_r = 0.08 * push - 0.30 * tuck - 0.12 * reach
			knee_l = 0.18 * push + 1.12 * tuck + 0.38 * reach
			knee_r = 0.42 * push + 0.88 * tuck + 0.28 * reach
			lean = 0.20 * push + 0.24 * tuck - 0.06 * reach
			elbow = 0.55 * push + 0.80 * tuck + 0.35 * reach
			head_pitch = -0.10 * push + 0.12 * reach
			arm_l_r = Vector3(-1.15 * push - 0.55 * tuck - 0.25 * reach, 0, -0.22 * push - 0.42 * tuck - 0.95 * reach)
			arm_r_r = Vector3(-0.95 * push - 0.45 * tuck - 0.20 * reach, 0, 0.22 * push + 0.42 * tuck + 0.95 * reach)
		PlayerModel.A.SWIM:
			_phase += dt * 5.0
			lean = 0.9
			bob = -0.3
			arm_l_r = Vector3(-2.4 + sin(_phase) * 1.2, 0, -0.4)
			arm_r_r = Vector3(-2.4 - sin(_phase) * 1.2, 0, 0.4)
			leg_l_r = sin(_phase * 1.5) * 0.5
			leg_r_r = -sin(_phase * 1.5) * 0.5
		PlayerModel.A.KNOCKED:
			_tumble += dt * 9.0
			arm_l_r = Vector3(sin(_tumble * 2.0), 0, -2.2)
			arm_r_r = Vector3(cos(_tumble * 2.0), 0, 2.2)
			leg_l_r = sin(_tumble * 3.0) * 0.9
			leg_r_r = cos(_tumble * 3.0) * 0.9
		PlayerModel.A.DOWNED:
			lie_target = 1.0
			_phase += dt * 3.0
			arm_l_r = Vector3(0, 0, -1.4)
			arm_r_r = Vector3(0, 0, 1.4 + sin(_phase) * 0.15)
			leg_l_r = 0.15
			leg_r_r = -0.1
		PlayerModel.A.AIM:
			arm_l_r = Vector3(-1.5 - a0 * 0.8, 0, 0.45)
			arm_r_r = Vector3(-1.5 - a0 * 0.8, 0, -0.45)
			head_pitch = clampf(-a0 * 0.6, -0.5, 0.6)
			if sp > 0.3:
				_phase += dt * 6.0
				leg_l_r = sin(_phase) * 0.4
				leg_r_r = -sin(_phase) * 0.4
				bob = absf(sin(_phase)) * 0.025
		PlayerModel.A.WAVE:
			_phase += dt * 10.0
			arm_r_r = Vector3(0, 0, 2.7 + sin(_phase) * 0.35)
		PlayerModel.A.PUNCH:
			arm_r_r = Vector3(-1.7, 0, -0.1)
			arm_l_r = Vector3(-0.6, 0, -0.3)
			lean = 0.25
		PlayerModel.A.SIT:
			hip_y = 0.26
			leg_l_r = -1.4
			leg_r_r = -1.4
			knee_l = 1.4
			knee_r = 1.4
		PlayerModel.A.PANIC:
			_phase += dt * 16.0
			swing = sin(_phase) * 1.2
			leg_l_r = swing
			leg_r_r = -swing
			arm_l_r = Vector3(sin(_phase * 1.3), 0, -2.7)
			arm_r_r = Vector3(cos(_phase * 1.3), 0, 2.7)
			bob = absf(sin(_phase)) * 0.12
			elbow = 0.6
			knee_l = 0.3 + maxf(0.0, -cos(_phase)) * 1.4
			knee_r = 0.3 + maxf(0.0, cos(_phase)) * 1.4
	if holding and anim in [PlayerModel.A.IDLE, PlayerModel.A.WALK, PlayerModel.A.RUN, PlayerModel.A.CARRY, PlayerModel.A.AIR, PlayerModel.A.CROUCH]:
		arm_r_r = Vector3(-1.0 - a0 * 0.4, 0, 0.1)
	# poses above are authored with "negative X = forward"; Godot's +X rotation swings a
	# hanging limb forward, so flip limbs (and the head nod) once here
	arm_l_r.x = -arm_l_r.x
	arm_r_r.x = -arm_r_r.x
	leg_l_r = -leg_l_r
	leg_r_r = -leg_r_r
	head_pitch = -head_pitch
	var k := 1.0 - exp(-dt * POSE_BLEND_RATE)
	_grounded = anim in GROUNDED and _lie < 0.05
	if _grounded:   # a landing is absorbed by the knees and hips, the spine leaning over them
		var absorb: float = smoothstep(0.0, 1.0, _land)
		leg_l_r += absorb * 0.55
		leg_r_r += absorb * 0.55
		knee_l += absorb * 1.0
		knee_r += absorb * 1.0
		lean += absorb * 0.30
		arm_l_r += Vector3(absorb * 0.35, 0.0, -absorb * 0.18)
		arm_r_r += Vector3(absorb * 0.35, 0.0, absorb * 0.18)
	_hop = lerpf(_hop, bob * 0.5 if anim in [PlayerModel.A.RUN, PlayerModel.A.PANIC] else 0.0, k)
	_elbow = lerpf(_elbow, elbow, k)
	_knee_l = lerpf(_knee_l, knee_l, k)
	_knee_r = lerpf(_knee_r, knee_r, k)
	_lie = lerpf(_lie, lie_target, 1.0 - exp(-dt * 6.0))
	_rig.hips.position.y = lerpf(_rig.hips.position.y, hip_y + bob - smoothstep(0.0, 1.0, _land) * 0.14 - _lie * 0.25, k)
	_rig.torso.rotation.x = lerpf(_rig.torso.rotation.x, -lean, k)
	_rig.torso.rotation.z = lerpf(_rig.torso.rotation.z, waddle, k)
	if anim == PlayerModel.A.KNOCKED:
		_rig.model.rotation.x = sin(_tumble) * 0.9
		_rig.model.rotation.z = cos(_tumble * 0.7) * 0.6
	else:
		_rig.model.rotation.x = lerpf(_rig.model.rotation.x, -_lie * PI * 0.5, k)
		# a sculpted toy can't swing its limbs much, so the whole body rocks instead
		_rig.model.rotation.z = lerpf(_rig.model.rotation.z, 0.0, k)
		_tumble = 0.0
	_rig.model.position.y = _lie * 0.25
	_rig.head.rotation.x = lerpf(_rig.head.rotation.x, head_pitch, k)
	_rig.head.rotation.z = lerpf(_rig.head.rotation.z, -waddle * 0.6, k)
	_rig.head.rotation.y = _look_yaw
	_scarf_phase = fposmod(_scarf_phase + dt * (4.0 + _stride_speed * 1.4), TAU)
	var flutter: float = clampf(_stride_speed * 0.009, 0.012, 0.052)
	var fabric_target := Vector3(-sin(_scarf_phase) * flutter + _land * 0.09,
		-_look_yaw * 0.24, cos(_scarf_phase * 2.0) * flutter * 0.65)
	var cloth_step: float = minf(dt, 1.0 / 30.0)
	_scarf_velocity = (_scarf_velocity + (fabric_target - _scarf_motion) * 112.0 * cloth_step) * exp(-8.0 * cloth_step)
	_scarf_motion += _scarf_velocity * cloth_step
	_rig.arm_l.rotation = _rig.arm_l.rotation.lerp(arm_l_r, k)
	_rig.arm_r.rotation = _rig.arm_r.rotation.lerp(arm_r_r, k)
	_rig.leg_l.rotation.x = lerpf(_rig.leg_l.rotation.x, leg_l_r, k)
	_rig.leg_r.rotation.x = lerpf(_rig.leg_r.rotation.x, leg_r_r, k)
	apply_skeleton()
	_rig.pose("bandana_drape", Basis.from_euler(_scarf_motion))
	if anim in [PlayerModel.A.IDLE, PlayerModel.A.WALK, PlayerModel.A.CARRY, PlayerModel.A.RUN]:
		_blend_clip("walk", _walk_cycle, _walk_weight)
		var idle_sample := 1.0 - absf(1.0 - _idle_cycle)
		_blend_clip("idle", idle_sample, _idle_weight)
	_settle_walk_support(dt)

func pose_upper_body(offset: Vector3) -> void:
	var base := _rig.torso.rotation
	_rig.torso.rotation += offset
	apply_skeleton()
	_rig.torso.rotation = base
