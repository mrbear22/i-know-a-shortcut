extends RefCounted
## The rendered frame of a crew world: places the camera, poses every explorer and held item
## between physics ticks, and fills the HUD (aim, inventory, hints, results).
##
## State: local and per frame only. `seat_yaw` and `_seated` follow the view in and out of
## the vehicle, `air_pose_time` keeps a short lost contact from showing as a jump, the
## `_fall_speed`, `_slap_reaction` and `_crouch` smooth the view, `optic_hidden` is the item a
## scope or binoculars hide, `melee_kick` the recoil of a blade hit, `_fitted_visuals` the
## held models shifted to fit hands, and `_over_for` the result screen's countdown.
## Lifetime: one per world, updated from `CrewWorld._process`.
## Authority: none; it reads simulation state and writes only visuals, the local aim
## (`_aimed_*`) and the local look. The host ends the expedition after the countdown.

var seat_yaw: float = 0.0
## A brief lost contact on a bump or step keeps the walking pose; a real jump (rising
## faster than AIR_POSE_RISE) shows at once.
const AIR_POSE_DELAY: float = 0.09
const AIR_POSE_RISE: float = 1.2

var air_pose_time: Dictionary = {}
var optic_hidden: RigidBody3D
var melee_kick: float = 0.0
var _over_for: float = 0.0
var _fall_speed: float = 0.0
var _slap_reaction: float = -1.0
var _crouch: float = 0.0
var _seated: bool = false
var _melee_visual: Node3D
## Per peer, the held model shifted this frame so that player's arms reach its grips.
var _fitted_visuals: Dictionary = {}
var _world: CrewWorld

func _init(world: CrewWorld) -> void:
	_world = world

func update(delta: float) -> void:
	var me := Net.my_id()
	var is_driving := me == _world._vehicle.driver
	var local: CharacterBody3D = _world._peers.get(me)
	var state: ExpeditionMovement = _world._movement.get(me)
	var seated := _world._vehicle.seat_slots.has(me)
	if seated != _seated:
		_world._yaw = 0.0 if seated else wrapf(_world._yaw + _world.jeep.rotation.y + seat_yaw, -PI, PI)
		_seated = seated
	var on_foot: bool = _world.walkers.get(me, false) and local != null
	var local_pose: Transform3D = local.get_global_transform_interpolated() if local else Transform3D.IDENTITY
	var jeep_pose: Transform3D = _world.jeep.get_global_transform_interpolated() if _world.jeep else Transform3D.IDENTITY
	_world._camera.carry_view = on_foot and not seated and (ExpeditionGrip.placeable(_world._held_item(_world.held.get(me, ""))) or _world._carry.carrying_body(me))
	var grounded: bool = on_foot and _world._walker_grounded(me)
	var speed_m := Vector2(local.velocity.x, local.velocity.z).length() if on_foot else 0.0
	var running := state != null and state.running
	var focus: Vector3 = (jeep_pose.origin if _world.jeep else _world._start) + Vector3.UP * 1.48
	var eye := focus
	var orientation := (_world.jeep.rotation.y if _world.jeep else 0.0) + _world._yaw
	var distance: float = 5.0
	var view_pitch := _world._pitch
	if seated:
		seat_yaw = _world.jeep.seat_yaw(int(_world._vehicle.seat_slots[me]))
		var jeep_visual: Node3D = _world.jeep._visual
		var seat_eye: Vector3 = _world.jeep.seat_eye(int(_world._vehicle.seat_slots[me]), float(local.get_meta("eye_height", 1.45)))
		eye = jeep_visual.get_global_transform_interpolated() * jeep_visual.to_local(seat_eye)
		if _world._vehicle.boarding(me):
			eye = local_pose.origin + Vector3.UP * minf(float(local.get_meta("eye_height", 1.45)), 1.55)
		focus = eye
		orientation = jeep_pose.basis.get_euler().y + seat_yaw + clampf(wrapf(_world._yaw, -PI, PI), -1.4, 1.4)
		view_pitch = clampf(_world._pitch, -0.53, 0.42)
	elif _world.rescue.bodies.has(me):
		var downed: RigidBody3D = _world.rescue.bodies[me]
		focus = downed.get_global_transform_interpolated().origin + Vector3.UP * 0.45
		eye = focus
		orientation = _world._yaw
	elif on_foot or _world._vehicle.boarding(me):
		_crouch = lerpf(_crouch, 1.0 if state and state.crouching and on_foot else 0.0, 1.0 - exp(-delta * 10.0))
		var eye_height: float = float(local.get_meta("eye_height", 1.45)) - 0.42 * _crouch
		var recovery: Array = _world._actions.actions.get(me, [])
		if not recovery.is_empty() and recovery[0] == "get_up":
			eye_height = lerpf(0.51, eye_height, smoothstep(0.0, CrewWorld.BODY_GET_UP_TIME, float(recovery[1])))
		focus = local_pose.origin + Vector3.UP * (eye_height - 0.20)
		# The eye point is the middle of the big toy head; first person looks from nearer the
		# eyes at its front, so the folded neck stays behind the camera.
		eye = local_pose.origin + Vector3.UP * eye_height + Basis(Vector3.UP, _world._yaw) * Vector3.FORWARD * CrewWorld.FIRST_PERSON_FORWARD
		orientation = _world._yaw
		distance = 3.65
		if _world._field_rescue.helping(me):
			var patient: RigidBody3D = _world.rescue.bodies.get(int(_world._field_rescue.attempts[me][0]))
			if patient:
				orientation = local_pose.basis.get_euler().y - 2.54
				view_pitch = -0.34
				distance = 2.85
				var midpoint: Vector3 = local_pose.origin.lerp(patient.get_global_transform_interpolated().origin, 0.58)
				var orbit_offset: Vector3 = Basis.from_euler(Vector3(view_pitch, orientation, 0.0)) * Vector3(0.92, 0.43, 0.0)
				focus = midpoint + Vector3.UP * 0.56 - orbit_offset
	if grounded and _fall_speed < -2.3:
		_world._camera.impact(clampf((-_fall_speed - 2.0) * 0.065, 0.0, 0.48))
	_fall_speed = local.velocity.y if on_foot and not grounded else 0.0
	if _world._camera.view_mode == ExpeditionView.ViewMode.FRONT and on_foot:
		orientation = local_pose.basis.get_euler().y
		view_pitch = 0.0
	var reaction: float = _world._slaps.reaction(me)
	if reaction >= 0.0 and (_slap_reaction < 0.0 or reaction < _slap_reaction):
		_world._camera.impact(0.24)
	_slap_reaction = reaction
	_update_camera_recording(me,delta)
	var ride: float = 0.0
	if seated and not _world._vehicle.boarding(me):
		var roll: float = absf(_world.jeep._visual.rotation.z)
		var pitch_incline: float = absf(_world.jeep._visual.rotation.x)
		ride = smoothstep(0.35, 4.6, absf(_world.jeep.speed)) * clampf(0.09 + (roll + pitch_incline) * 0.48, 0.09, 0.29)
	_world._camera.follow(focus, eye, orientation, view_pitch, distance, seated, speed_m, running, grounded, delta, ride)
	var own_view: bool = _world._camera.hides_walker(eye)
	var drawn_items: Dictionary = {}
	var local_item: RigidBody3D = _world._held_item(_world.held.get(me, ""))
	var melee_visual: Node3D = local_item.get_node_or_null("Visual") if local_item and _world._aim_mode == RouteWeapons.Mode.SWING else null
	if _melee_visual != melee_visual:
		_melee_visual = melee_visual
		melee_kick = 0.0
	melee_kick *= exp(-delta * 19.0)
	for patient: RigidBody3D in _world.rescue.bodies.values():
		var proxy: RouteRagdoll = RouteRescue.ragdoll(patient)
		proxy.limb_reactions.clear()
		proxy.torso_press = 0.0
	for attempt: Array in _world._field_rescue.attempts.values():
		var patient: RigidBody3D = _world.rescue.bodies.get(attempt[0])
		if patient:
			RouteRescue.pose_field_patient(RouteRescue.ragdoll(patient), float(attempt[1]))
	_world._health.pose_shot_bodies(delta)
	for peer in _world._peers:
		var body: CharacterBody3D = _world._peers[peer]
		var in_cabin := _world._vehicle.seat_slots.has(peer)
		var local_blade: bool = peer == me and is_instance_valid(_melee_visual)
		var melee_view: bool = local_blade and own_view
		# In first person the own body stays in view without its head, so hands and _world.held items show.
		body.visible = _world.walkers.get(peer, false) or in_cabin or _world._vehicle.boarding(peer)
		var model: PlayerModel = body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
		if model:
			model.set_headless(peer == me and own_view)
			# Through binoculars or a scope the view is the lens alone: no hands at its edges.
			model.visible = not (peer == me and is_instance_valid(optic_hidden) and not optic_hidden.visible)
		if not body.visible or not model:
			continue
		model.set_pack_items(_world._inventory.stowed_kinds(peer))
		var speed := Vector2(body.velocity.x, body.velocity.z).length()
		var on_ground: bool = _world._walker_grounded(peer)
		var airborne: float = 0.0 if on_ground else float(air_pose_time.get(peer, 0.0)) + delta
		air_pose_time[peer] = airborne
		var anim := PlayerModel.A.IDLE
		if in_cabin and not _world._vehicle.boarding(peer):
			anim = PlayerModel.A.SIT
		elif _world._vehicle.boarding(peer) or _world._field_rescue.helping(peer) or (_world._movement[peer].crouching and on_ground):
			anim = PlayerModel.A.CROUCH
		elif _world._carry.drags.has(peer):
			anim = PlayerModel.A.WALK if speed > 0.45 else PlayerModel.A.IDLE
		elif not on_ground and (airborne >= AIR_POSE_DELAY or body.velocity.y > AIR_POSE_RISE):
			anim = PlayerModel.A.AIR
		elif speed > 0.45:
			anim = PlayerModel.A.RUN if _world._movement[peer].running or speed > ExpeditionMovement.WALK + 0.35 else PlayerModel.A.WALK
		# The visual inherits the interpolated parent, so view-relative yaw uses that same basis.
		var look_yaw: float = wrapf(_world._yaw - local_pose.basis.get_euler().y, -PI, PI) if peer == me and not in_cabin else 0.0
		var follows_view: bool = peer == me and not in_cabin and _world._aim_mode != RouteWeapons.Mode.NONE
		model.rotation.y = look_yaw if follows_view else 0.0
		model.animate(anim, 0.0, speed, delta, false, 0.0 if follows_view else look_yaw, _world._movement[peer].running, body.velocity.y)
		var get_up: Array = _world._actions.actions.get(peer, [])
		if not get_up.is_empty() and get_up[0] == "get_up":
			model.pose_get_up(float(get_up[1]) / CrewWorld.BODY_GET_UP_TIME, delta)
			continue
		if _pose_water_struggle(peer, body, model, delta):
			continue
		var partner: Variant = _world._allies.handholds.get(peer, _world._allies.handholds.find_key(peer))
		if partner != null and _world._peers.has(partner):
			_pose_ally_hand(peer, int(partner), model, delta)
			continue
		if _pose_reaching_for_ledge(peer, body, model, delta):
			continue
		var item := _world._held_item(_world.held[peer]) if _world.held.has(peer) else null
		var weapon_mode: int = RouteWeapons.mode_for(RouteWeapons.kind(item))
		var melee_item: bool = weapon_mode == RouteWeapons.Mode.SWING
		var visual: Node3D = item.get_node_or_null("Visual") if item else null
		var item_pose: Transform3D = item.global_transform if item else Transform3D.IDENTITY
		var pickup: Variant = _world._carry.anchors.get(_world.held.get(peer, ""))
		if melee_view and item:
			var low: Transform3D = RouteWeapons.melee_carry_pose(body.global_transform, item, _world._eye_height(peer))
			var raised: Transform3D = _world._camera.get_camera_transform() * RouteWeapons.melee_view_pose(item, _world._swing, melee_kick)
			item_pose = low.interpolate_with(raised, smoothstep(0.0, 1.0, _world._raise))
		var grip: Dictionary = {}
		if item:
			var grip_frame: Transform3D = model.global_transform if melee_item else body.global_transform
			grip = RouteWeapons.contacts(item, grip_frame.basis, item_pose) if melee_view else ExpeditionGrip.contacts(item, grip_frame, pickup)
		var limb: RigidBody3D = _world._carry.dragged_limb(peer)
		if limb and _world._allies.pulling.has(peer):
			var now: float = _world._physics_clock if Net.is_server() else _world._playback.time()
			var load: float = smoothstep(0.0, CrewWorld.HOIST_TIME * 0.5, now - float(_world._allies.pulling[peer]))
			var reach: Vector3 = (limb.global_position - body.global_position) * Vector3(1, 0, 1)
			model.pose_partner_pull(limb.global_position, Vector3.UP.cross(-reach.normalized()), true, load, on_ground, delta)
			continue
		if limb:
			var throw_action: Array = _world._actions.actions.get(peer, [])
			var throwing_body: bool = not throw_action.is_empty() and throw_action[0] in ["body_windup", "body_throw"]
			if throwing_body:
				var pose_time: float = minf(float(throw_action[1]), CrewWorld.BODY_WINDUP_TIME) if throw_action[0] == "body_windup" else float(throw_action[1])
				var load: float = smoothstep(CrewWorld.BODY_TURN_TIME, CrewWorld.BODY_WINDUP_TIME, pose_time)
				var drive: float = smoothstep(CrewWorld.BODY_WINDUP_TIME, CrewWorld.BODY_THROW_RELEASE, pose_time)
				var contacts: Dictionary = _world._carry.body_hold_contacts(body, limb) if pose_time >= CrewWorld.BODY_TURN_TIME else {}
				model.pose_partner_throw(contacts, true, load, drive, 1.0, on_ground, delta)
				continue
			if _world._movement[peer].crouching:
				model.pose_rescue_stance(Vector3(0.11, 0.0, 0.0), 0.36, 0.0)
			else:
				model.pose_rescue_stance(Vector3(0.16, 0.0, 0.0), 0.08, 0.0)
			var approach := body.global_position + Vector3.UP * (0.56 if _world._movement[peer].crouching else 0.78)
			var right: Array = _world._carry.limb_contact(limb, approach + body.global_basis.x * 0.30)
			model.pose_drag_grip(right[0], right[1], delta)
			continue
		if in_cabin and not _world._vehicle.boarding(peer):
			grip = _world.jeep.steering_grip() if peer == _world._vehicle.driver else _world.jeep.passenger_grip(int(_world._vehicle.seat_slots[peer]))
		if _world._field_rescue.helping(peer):
			var attempt: Array = _world._field_rescue.attempts[peer]
			var patient: RigidBody3D = _world.rescue.bodies.get(attempt[0])
			if patient:
				RouteRescue.pose_field_rescuer(model, body.global_transform, RouteRescue.ragdoll(patient), float(attempt[1]), delta)
				continue
		var prop_action: Array = _world._actions.actions.get(peer, [])
		var prop_throw: bool = not prop_action.is_empty() and prop_action[0] in ["prop_windup", "throw"]
		if not prop_throw:
			model.clear_throw_grip()
		var releasing_prop: bool = prop_throw and prop_action[0] == "throw" and not item
		var throw_drive: float = 0.0
		if not prop_action.is_empty():
			var elapsed: float = prop_action[1]
			if prop_action[0] == "lift":
				var load := smoothstep(0.0, 0.10, elapsed) * (1.0 - smoothstep(0.12, CrewWorld.PROP_LIFT_TIME, elapsed))
				model.pose_rescue_stance(Vector3(-0.35, 0.0, 0.0) * load, load * 0.70, 0.0)
			elif prop_action[0] == "body_throw":
				model.pose_partner_release(elapsed - CrewWorld.BODY_THROW_RELEASE, CrewWorld.BODY_THROW_TIME - CrewWorld.BODY_THROW_RELEASE, delta)
				continue
			elif prop_throw:
				var phase: Vector2 = _world._actions.prop_throw_phase(elapsed, prop_action[0] == "throw")
				throw_drive = phase.y
				var follow: float = phase.y * (1.0 - smoothstep(CrewWorld.PROP_THROW_RELEASE, CrewWorld.PROP_THROW_TIME, elapsed))
				model.pose_rescue_stance(Vector3(0.24 * phase.x - 0.43 * follow, -0.12 * phase.x + 0.10 * follow, 0.09 * phase.x), 0.32 * phase.x + 0.10 * follow, -0.38 * phase.x + 0.65 * follow)
				model.twist_upper_body(-0.28 * phase.x + 0.22 * follow)
		var recoil: float = _world._slaps.reaction(peer)
		if recoil >= 0.0:
			model.pose_impact("hit", recoil)
		if _world._slaps.swings.has(peer):
			var slap_time: float = float(_world._slaps.swings[peer][1])
			model.pose_impact("slap", slap_time / CrewWorld.CrewSlaps.MOTION_DURATION, CrewWorld.CrewSlaps.body_weight(slap_time))
			model.twist_upper_body(CrewWorld.CrewSlaps.shoulder_turn(slap_time))
			grip = _world._slaps.grip(peer)
		if melee_item and prop_action.is_empty() and not in_cabin:
			var height: float = _world._eye_height(peer)
			var rise: float = item_pose.origin.y - body.global_position.y
			var raise: float = _world._raise if peer == me else float(_world._raises.get(peer, smoothstep(height * 0.52, height * 0.68, rise)))
			model.pose_tool_swing(model.global_basis.inverse() * RouteWeapons.swing_direction(item, item_pose), delta, smoothstep(0.0, 1.0, raise) * (0.85 if melee_view else 1.0))
		# Spine, chest and head follow a raised gun or binoculars.
		elif item and prop_action.is_empty() and not in_cabin:
			RouteWeapons.pose_body(model, body.global_transform, item, _world._eye_height(peer))
		# Fit the hold after the load has moved the shoulders.
		if item and not RouteWeapons.handled(item) and prop_action.is_empty() and not in_cabin and not _world._carry.drags.has(peer):
			var load_at: Vector3 = item_pose * (pickup as Transform3D).origin if pickup is Transform3D else item_pose.origin
			model.pose_carry_posture(load_at, clampf(item.mass / 30.0, 0.0, 1.0), delta)
		var item_grip: bool = item != null and not in_cabin and not _world._slaps.swings.has(peer)
		var building_grip: bool = item_grip and ExpeditionGrip.placeable(item)
		var loose_grip: bool = item_grip and not RouteWeapons.handled(item) and not prop_throw
		var fitted_grip: bool = false
		if item_grip and visual:
			if not building_grip and (prop_action.is_empty() or prop_throw) and not ExpeditionGrip.held_high(item, body.global_transform):
				var front_margin: float = -1.0
				var authored_pose: bool = Content.item_value(RouteWeapons.kind(item), "hold_position") is Array
				if melee_item or (weapon_mode == RouteWeapons.Mode.NONE and not authored_pose):
					front_margin = 0.10
				elif weapon_mode == RouteWeapons.Mode.AIM:
					front_margin = 0.075
				var wrist_above_shoulder: float = INF
				if melee_item and not prop_throw and grip.has(1) and grip.has(-1):
					wrist_above_shoulder = lerpf(-0.13, 0.16, smoothstep(0.15, 0.90, -item_pose.basis.z.y))
				var offset: Vector3 = model.fit_grip(grip, RouteWeapons.face_side(item, item_pose), front_margin, wrist_above_shoulder)
				# At launch the displayed item must meet the actual rigid body.
				offset *= 1.0 - smoothstep(0.55, 1.0, throw_drive)
				item_pose.origin += offset
				ExpeditionGrip.shift_contacts(grip, offset)
				fitted_grip = front_margin >= 0.0
			# Held visuals follow the same render frame as the hands. The rigid body
			# stays at the host's collision pose and takes over again on release.
			var holder_motion: Transform3D = body.get_global_transform_interpolated() * body.global_transform.affine_inverse()
			if not visual.top_level:
				visual.top_level = true
			visual.global_transform = holder_motion * item_pose
			drawn_items[peer] = visual
		var steady_elbows: bool = item_grip and melee_item and (prop_action.is_empty() or prop_throw) and grip.has(1) and grip.has(-1)
		if releasing_prop:
			model.pose_prop_release(maxf(0.0, float(prop_action[1]) - CrewWorld.PROP_THROW_RELEASE), CrewWorld.PROP_THROW_TIME - CrewWorld.PROP_THROW_RELEASE)
		elif loose_grip:
			model.pose_item_grip(grip, delta, false, true, building_grip and pickup is Transform3D, false)
		elif item_grip and (prop_throw or (melee_item and prop_action.is_empty())):
			model.pose_item_grip(grip, delta, not fitted_grip and not melee_view, steady_elbows, building_grip and pickup is Transform3D)
			if prop_throw:
				model.remember_throw_grip(grip)
		else:
			var firearm_elbows: bool = item_grip and weapon_mode == RouteWeapons.Mode.AIM and prop_action.is_empty()
			model.pose_grip(grip, delta, not fitted_grip and not melee_view, firearm_elbows, false)
	for fitted: Node3D in _fitted_visuals.values():
		if is_instance_valid(fitted) and fitted not in drawn_items.values():
			fitted.top_level = false
			fitted.transform = Transform3D.IDENTITY
	_fitted_visuals = drawn_items
	_update_player_tags()
	_over_for = _over_for + delta if _world.failed or _world.finished else 0.0
	var result_text: String = ""
	if not _world.settlement_error.is_empty():
		result_text = _world.settlement_error
	elif _world._filming.closed:
		result_text = "Зберігаємо відео експедиції…"
	elif _world.failed or _world.finished:
		var result: String = "Команда загинула" if _world.failed else "Рівень %d пройдено" % _world.level_number
		result_text = result if _world.failed else result + " · повернення за %d с" % ceili(maxf(0.0, CrewWorld.RETURN_DELAY - _over_for))
		if Net.is_server() and _over_for >= CrewWorld.RETURN_DELAY:
			_world.get_parent().end_journey.call_deferred()
	var can_return: bool = _world.failed or _world.finished or _world._filming.closed or not _world.settlement_error.is_empty()
	_world._hud.set_result(result_text, can_return, not _world.settlement_error.is_empty())
	if can_return:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_world._aimed_item = ""
	_world._aimed_prop_point = Vector3.INF
	_world._aimed_limb = ""
	var hints: Array = []
	var can_aim := on_foot and not _world.failed and not _world.finished and not _world.rescue.down(me) and not _world._camera.camera_aim and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var rescue_attempt: Array = _world._field_rescue.attempts.get(me, [])
	var rescuing: bool = can_aim and not rescue_attempt.is_empty()
	if can_aim:
		if _world._allies.handholds.has(me):
			hints.append(["F","Відпустити руку"])
			hints.append(["Q","Утримуй для підготовки, відпусти для кидка"])
		elif me in _world._allies.handholds.values() or _world._allies.pulling.has(me):
			hints.append(["F","Відпустити руку"])
		elif rescuing:
			hints.append(["F","Продовжуй утримувати для реанімації"])
		elif _world._carry.drags.has(me):
			hints.append(["F","Відпустити"])
			var windup: Array = _world._actions.actions.get(me, [])
			hints.append(["Q","Відпусти, щоб кинути" if not windup.is_empty() and windup[0] == "body_windup" else "Утримуй для кидка"])
		elif _world.held.has(me):
			if _world._holds_camera(me):
				hints.append(["ПКМ","Видошукач"])
				hints.append(["ЛКМ","Запис"])
				hints.append(["C","Селфі"])
			else:
				var holding: RigidBody3D = _world._held_item(_world.held[me])
				match RouteWeapons.mode_for(RouteWeapons.kind(holding)):
					RouteWeapons.Mode.SWING:
						hints.append(["ЛКМ","Утримуй і замахуйся мишею" if _world._aim_mode != RouteWeapons.Mode.SWING else "Замах мишею"])
					RouteWeapons.Mode.AIM:
						hints.append(["ПКМ","Прицілитися"])
						if _world._aim_mode == RouteWeapons.Mode.AIM:
							hints.append(["ЛКМ","Постріл"])
					RouteWeapons.Mode.LOOK:
						hints.append(["ЛКМ","Дивитися"])
						if _world._aim_mode == RouteWeapons.Mode.LOOK:
							hints.append(["Колесо","Зум"])
					_:
						if RouteWeapons.can_rotate(holding, _world.held[me]):
							if CrewWorld.CrewHeldTurn.turning():
								hints.append(["Миша","Нахиляти" if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else "Повертати"])
								hints.append(["Ctrl","Кроком 15°"])
							else:
								hints.append(["ЛКМ + миша","Нахиляти"])
								hints.append(["ПКМ + миша","Повертати"])
								hints.append(["СКМ","Вирівняти"])
							hints.append(["Колесо","Далі / ближче, на голову"])
				if _world._held_behavior(me) == "mic":
					hints.append(["ЛКМ","Запис звуку"])
			hints.append(["G","Покласти"])
			var windup: Array = _world._actions.actions.get(me, [])
			hints.append(["Q","Відпусти, щоб кинути" if not windup.is_empty() and windup[0] == "prop_windup" else "Утримуй для кидка"])
		else:
			_world._aimed_item = _world._carry.aimed_pickup(local)
			if not _world._aimed_item.is_empty():
				if _world._aimed_item.begins_with(CrewWorld.ALLY_TARGET):
					hints.append(["F","Підняти друга"])
				else:
					var label := _world.resources.item_name(_world._aimed_item)
					hints.append(["F","Волочити напарника" if not _world._aimed_limb.is_empty() else "Підняти " + label])
			elif _world.jeep and local.position.distance_to(_world.jeep.position) < 4.4 and absf(_world.jeep.speed) < 0.8:
				hints.append(["E","Сісти в джип"])
		if not _world.held.has(me) and not _world._allies.linked(me) and _world._slaps.aimed_target(me) != 0:
			hints.append(["ЛКМ","Ляпас"])
		if not rescuing and _world._held_behavior(me) == "medkit" and _world._field_rescue.nearby_patient(me) != 0:
			hints.push_front(["F","Утримуй, щоб реанімувати"])
		if not rescuing and _world._camps.station_at(local.position, _world.plan if _world.terrain else null) >= 0:
			hints.append(["H","Відпочити"])
		if not rescuing and not _world.rescue.lost.is_empty() and _world._camps.campfire_at(local.position):
			hints.append(["E","Повернути втрачених напарників"])
	_world._hud.set_inventory(_world._inventory.names(me),_world._inventory.active(me),on_foot and not _world.failed and not _world.finished and not _world._filming.recording,_world._inventory.kinds(me))
	var throw_charge: Array = _world._actions.actions.get(me, [])
	var charging: bool = can_aim and not throw_charge.is_empty() and throw_charge[0] == "body_windup" and float(throw_charge[1]) >= CrewWorld.BODY_CHARGE_DELAY
	var interaction_progress: float = _world._actions.body_throw_power(float(throw_charge[1])) if charging else -1.0
	if can_aim and not throw_charge.is_empty() and throw_charge[0] == "prop_windup":
		interaction_progress = _world._actions.prop_throw_power(float(throw_charge[1]))
	if rescuing:
		interaction_progress = clampf(float(rescue_attempt[1]) / RouteRescue.FIELD_TIME, 0.0, 1.0)
	_world._hud.set_interaction_progress(interaction_progress, rescuing)
	if can_aim:
		_world._append_place_hints(hints)
	_world._hud.update_status(float(_world._health.points.get(me,CrewWorld.MAX_HEALTH))/CrewWorld.MAX_HEALTH,state.stamina if state else 1.0,on_foot,can_aim and _world._camera.view_mode != ExpeditionView.ViewMode.FRONT,not _world._aimed_item.is_empty(),hints,delta)

func _pose_water_struggle(peer: int, body: CharacterBody3D, model: PlayerModel, delta: float) -> bool:
	var zone: Marker3D = _world._water.zone_at(body.global_position)
	var breath: float = float(zone.get_meta("breath_seconds", 0.0)) if zone else 0.0
	if breath <= 0.0:
		return false
	var water_height: float = zone.global_position.y
	var depth: float = water_height - body.global_position.y
	var eyes: float = float(body.get_meta("eye_height", 1.45))
	var intensity: float = smoothstep(eyes * 0.59, eyes * 0.95, depth)
	if intensity <= 0.0:
		return false
	var elapsed: float = float(_world._health.drowning.get(peer, 0.0))
	model.pose_drowning(water_height, eyes, clampf(elapsed / breath, 0.0, 1.0), intensity, _world._physics_clock, delta)
	return true

func _pose_ally_hand(peer: int, partner: int, model: PlayerModel, delta: float) -> void:
	var is_helper: bool = _world._allies.handholds.has(peer)
	var helper: int = peer if is_helper else partner
	var lifter: CharacterBody3D = _world._peers[helper]
	var ally: CharacterBody3D = _world._peers[partner if is_helper else peer]
	var gap: Vector3 = ally.global_position - lifter.global_position
	var toward: Vector3 = (gap * Vector3(1, 0, 1)).normalized()
	var across: Vector3 = Vector3.UP.cross(-toward)
	var grounded: bool = _world._walker_grounded(peer)
	var center: Vector3 = lifter.position.lerp(ally.position, 0.50) + Vector3.UP * 0.94
	var hands: Dictionary = {}
	for side: int in [1, -1]:
		var contact: Vector3 = center + across * (side if is_helper else -side) * 0.19
		hands[side] = [contact, toward if is_helper else -toward, 0.95, 0.022, false]
	model.pose_partner_throw(hands, is_helper, 0.0, 0.0, 0.0, grounded, delta)

func _pose_reaching_for_ledge(peer: int, body: CharacterBody3D, model: PlayerModel, delta: float) -> bool:
	var grounded: bool = _world._walker_grounded(peer)
	if _world.held.has(peer) or (not grounded and body.velocity.y < -1.0):
		return false
	for other: int in _world._peers:
		if other == peer or not _world.walkers.get(other, false) or _world.held.has(other):
			continue
		var partner: CharacterBody3D = _world._peers[other]
		var other_grounded: bool = _world._walker_grounded(other)
		var offset: Vector3 = body.position - partner.position
		var is_helper: bool = grounded and not other_grounded and partner.velocity.y > -1.0 and offset.y > 0.55
		var is_jumping: bool = not grounded and other_grounded and offset.y < -0.55
		if not (is_helper or is_jumping) or absf(offset.y) > 2.48 or Vector2(offset.x, offset.z).length() > 1.32:
			continue
		var high: CharacterBody3D = body if is_helper else partner
		var low: CharacterBody3D = partner if is_helper else body
		var aim: Vector3 = partner.position - body.position
		var facing: Vector3 = -Basis(Vector3.UP, _world._yaw).z if peer == Net.my_id() else -body.basis.z
		if is_helper and facing.dot(Vector3(aim.x, 0.0, aim.z).normalized()) < 0.28:
			continue
		var yaw: float = atan2(-aim.x, -aim.z)
		model.rotation.y = angle_difference(body.rotation.y, yaw)
		var across: Vector3 = Vector3.UP.cross((high.position - low.position) * Vector3(1, 0, 1)).normalized()
		model.pose_partner_pull(_world._allies.ledge_wrist_target(high, low), across if is_helper else -across, is_helper, 0.0, grounded, delta)
		return true
	return false

## First-person view for a raised blade, a gun at the shoulder or binoculars at the eyes.
func _update_weapon_view(peer: int) -> void:
	var item: RigidBody3D = _world._held_item(_world.held.get(peer, ""))
	var item_kind: String = RouteWeapons.kind(item)
	var optic: int = 0
	_world._camera.immediate_look = _world._aim_mode == RouteWeapons.Mode.SWING
	_world._camera.aim_rate = 8.0 if _world._aim_mode == RouteWeapons.Mode.NONE else 32.0
	match _world._aim_mode:
		RouteWeapons.Mode.SWING:
			_world._camera.camera_aim = true
			_world._camera.fov_override = 72.0
		RouteWeapons.Mode.AIM:
			var spec: Dictionary = RouteWeapons.firearm(item_kind)
			# The view goes to the sights once the gun is most of the way up.
			_world._camera.camera_aim = _world._raise > 0.55
			_world._camera.optical_zoom = lerpf(1.0, float(spec.get("zoom", 1.2)), smoothstep(0.55, 1.0, _world._raise))
			if spec.get("scope", false) and _world._raise > 0.9:
				optic = 2
		RouteWeapons.Mode.LOOK:
			_world._camera.camera_aim = _world._raise > 0.75
			_world._camera.optical_zoom = lerpf(1.0, _world._filming.lens_zoom, smoothstep(0.75, 1.0, _world._raise))
			if _world._raise > 0.75:
				optic = 1
	if _world._camera.uses_external_view() and _world._aim_mode in [RouteWeapons.Mode.AIM, RouteWeapons.Mode.LOOK]:
		_world._camera.camera_aim = false
		_world._camera.optical_zoom = 1.0
		optic = 0
	# Binoculars and a scope fill the view; the item itself would only block it.
	var hide := item if optic != 0 else null
	if optic_hidden != hide:
		if is_instance_valid(optic_hidden):
			optic_hidden.show()
		if hide:
			hide.hide()
		optic_hidden = hide
	_world._hud.set_optic(optic, _world._camera.optical_zoom, _world._aim_mode == RouteWeapons.Mode.AIM and _world._raise > 0.55 and optic == 0)
	_world._firearms.update_hud(_world._hud)

func _update_camera_recording(peer: int, delta: float) -> void:
	var mode: String = _world._held_behavior(peer)
	_world._filming.select_gear(_world.held.get(peer,"") if mode in ["camera", "binoculars"] else "", mode)
	var available: bool = DisplayServer.get_name() != "headless" and mode in ["camera", "mic"] and not _world._filming.closed and not _world.failed and not _world.finished and not _world.rescue.down(peer) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var active := available and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var mic_active := active and mode == "mic"
	var preview := available and mode == "camera" and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_world._camera.camera_aim = (active and mode == "camera") or preview
	_world._camera.optical_zoom = _world._filming.lens_zoom
	_world._camera.selfie = _world._filming.selfie
	_world._camera.fov_override = 0.0
	_world._hud.set_viewfinder(_world._filming.lens_zoom if _world._camera.camera_aim else 0.0)
	_update_weapon_view(peer)
	var mic: RigidBody3D = _world._held_item(_world.held[peer]) if mic_active else null
	_world._filming.record(_world.get_parent(), active, mic_active, mic, _world._camera.global_basis, _world.get_viewport(), delta)
	_world._hud.set_recording(active)

func _update_player_tags() -> void:
	for peer: int in _world._player_tags:
		var tag: Node3D = _world._player_tags[peer]
		var marker: Sprite3D = tag.get_node("VoiceMarker")
		var body: CharacterBody3D = _world._peers[peer]
		var downed: RigidBody3D = _world.rescue.bodies.get(peer)
		marker.visible = Voice.is_speaking(peer) and not Voice.peer_muted(peer)
		tag.visible = (body.visible or downed != null) and (peer != Net.my_id() or marker.visible)
		if not tag.visible:
			continue
		marker.position.y = 0.24 if peer != Net.my_id() else 0.0
		if downed:
			var head: RigidBody3D = RouteRescue.ragdoll(downed).drag_segment("head")
			tag.global_position = (head if head else downed).global_position + Vector3.UP * 0.65
		else:
			var model: PlayerModel = body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
			var head: int = model.rig_bone("head") if model and model._skel else -1
			var at: Vector3 = body.global_position + Vector3.UP * _world._eye_height(peer)
			if head >= 0:
				at = model._skel.to_global(model._skel.get_bone_global_pose(head).origin)
			tag.global_position = at + Vector3.UP * 0.89
