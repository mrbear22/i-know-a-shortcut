class_name ExpeditionView extends Camera3D
## One camera for the walking orbit, narrow passages and cabin viewpoints.

enum ViewMode { COMBINED, FIRST_PERSON, THIRD_PERSON, FRONT }

var view_mode: ViewMode = ViewMode.COMBINED
var first_person: bool = false
var carry_view: bool = false
var camera_aim: bool = false
var immediate_look: bool = false
var optical_zoom: float = 1.0
var selfie: bool = false
## Field of view while camera_aim is on, when no lens zoom applies (a raised blade).
var fov_override: float = 0.0
## How fast an aimed view follows the mouse. Weapons and binoculars need it crisp.
var aim_rate: float = 8.0
var _blend: float = 0.0
var _obstruction: float = 0.0
var _bob: float = 0.0
var _amplitude: float = 0.0
var _aim_initialized: bool = false
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.0
var _hide_walker_head: bool = false
const HEAD_HIDE_DISTANCE: float = 0.50
const HEAD_SHOW_DISTANCE: float = 0.68

var _impact: float = 0.0
var _impact_time: float = 0.0
var _ride_time: float = 0.0
var _ride_strength: float = 0.0

func cycle_view() -> ViewMode:
	view_mode = ((view_mode + 1) % ViewMode.size()) as ViewMode
	return view_mode

func uses_external_view() -> bool:
	return view_mode in [ViewMode.THIRD_PERSON, ViewMode.FRONT]

func impact(strength: float) -> void:
	_impact = clampf(_impact + strength, 0.0, 1.0)
	if _impact_time > 0.60:
		_impact_time = 0.0

static func shake(camera: Camera3D, phase: float, strength: float) -> void:
	var sway := 0.70 * sin(phase * 13.0) + 0.30 * sin(phase * 23.0 + 0.78)
	var rise := 0.75 * sin(phase * 17.0 + 0.4) + 0.25 * sin(phase * 27.0)
	camera.h_offset += sway * strength * 0.16
	camera.v_offset += rise * strength * 0.21
	camera.rotate_object_local(Vector3.RIGHT, rise * strength * 0.047)
	camera.rotate_object_local(Vector3.UP, sway * strength * 0.031)
	camera.rotate_object_local(Vector3.FORWARD, sin(phase*11.0) * strength * 0.052)

func follow(focus: Vector3, eye: Vector3, yaw: float, pitch: float, distance: float, seated: bool, speed: float, running: bool, grounded: bool, delta: float, ride: float = 0.0) -> void:
	# A settled first-person view is the walker's own head: it turns with the mouse and moves with the eye, without lag.
	var head_locked: bool = first_person and _blend >= 1.0 and not camera_aim
	if head_locked or carry_view or immediate_look or not _aim_initialized or position.distance_to(eye) > 12.0:
		_orbit_yaw = yaw
		_orbit_pitch = pitch
		_aim_initialized = true
	else:
		var rate := aim_rate if camera_aim else (22.0 if seated else 18.0)
		var turn := 1.0 - exp(-delta*rate)
		_orbit_yaw = lerp_angle(_orbit_yaw,yaw,turn)
		_orbit_pitch = lerpf(_orbit_pitch,pitch,turn)
	var angles := Basis.from_euler(Vector3(_orbit_pitch,_orbit_yaw,0.0))
	var front: bool = view_mode == ViewMode.FRONT
	var orbit := focus + angles * (Vector3(0.0, 0.28, -distance) if front else Vector3(0.92, 0.43, distance))
	var open: Vector3 = _clear_position(focus, orbit)
	var clearance := open.distance_to(focus)
	if view_mode == ViewMode.FIRST_PERSON:
		first_person = true
	elif uses_external_view():
		first_person = false
	elif seated or camera_aim or carry_view:
		first_person = true
	else:
		var blocked := clearance < (1.65 if first_person else 1.05)
		_obstruction = move_toward(_obstruction, 1.0 if blocked else 0.0, delta * (6.0 if blocked else 3.0))
		if _obstruction > 0.82:
			first_person = true
		elif _obstruction < 0.18:
			first_person = false
	_blend = move_toward(_blend, 1.0 if first_person else 0.0, delta * (11.0 if immediate_look else (8.5 if carry_view else 4.8)))
	var target := open.lerp(eye, smoothstep(0.0, 1.0, _blend))
	var smooth := 1.0 - exp(-delta * (32.0 if carry_view else (24.0 if seated else (maxf(10.0, aim_rate) if camera_aim else 18.0))))
	var step := target if head_locked or position.distance_to(target) > 8.0 else position.lerp(target, smooth)
	if carry_view and _blend >= 1.0 and position.distance_squared_to(eye) < 0.01:
		position = eye
	elif not (camera_aim and selfie):
		position = step if seated and _blend > 0.95 else _clear_position(focus, step)
	var forward := -angles.z
	if camera_aim and selfie:
		var anchor := eye-Vector3.UP*0.23
		var selfie_position := anchor + forward*1.76 + Vector3.UP*0.15 + angles.x*0.23
		var clear: Vector3 = _clear_position(anchor,selfie_position)
		position = clear if position.distance_to(clear) > 8.0 else position.lerp(clear,1.0-exp(-delta*12.0))
		if position.distance_squared_to(anchor) > 0.008:
			look_at(anchor)
	elif front:
		if position.distance_squared_to(focus) > 0.008:
			look_at(focus)
	else:
		look_at(global_position + forward)
	# Original Expedition footstep timing, dip, sway and roll.
	var moving := grounded and not seated and speed > 0.4
	if moving:
		_bob += delta * speed * 1.45
	var intensity: float = clampf(speed / (ExpeditionMovement.RUN if running else ExpeditionMovement.WALK), 0.0, 1.0)
	if camera_aim:
		# Magnification magnifies every wobble too.
		intensity *= 0.57 / optical_zoom
	_amplitude = lerpf(_amplitude, (0.085 if running else 0.04) * intensity if moving else 0.0, 1.0 - exp(-delta * 5.0))
	v_offset = (cos(_bob * 2.0) - 1.0) * 0.5 * _amplitude
	h_offset = sin(_bob) * _amplitude * 0.45
	rotate_object_local(Vector3.FORWARD, sin(_bob) * _amplitude * 0.16)
	_ride_strength = lerpf(_ride_strength, ride, 1.0 - exp(-delta * 11.0))
	_ride_time += delta * (0.87 + _ride_strength * 0.38)
	shake(self, _ride_time, _ride_strength)
	shake(self, _impact_time, _impact * (0.55 / sqrt(optical_zoom) if camera_aim else 1.0))
	_impact_time += delta
	_impact *= exp(-delta * 6.8)
	var target_fov := (fov_override if fov_override > 0.0 else lens_fov(optical_zoom)) if camera_aim else 68.0 + (9.0 if running and moving else 0.0)
	fov = lerpf(fov,target_fov,1.0-exp(-delta*11.0))

static func lens_fov(zoom: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(50.0)*0.5)/maxf(1.0,zoom)))

func hides_walker(eye: Vector3) -> bool:
	if uses_external_view() or (camera_aim and selfie):
		_hide_walker_head = false
	else:
		# Follow the drawn camera position. A view-mode change moves the camera over several frames.
		var threshold: float = HEAD_SHOW_DISTANCE if _hide_walker_head else HEAD_HIDE_DISTANCE
		_hide_walker_head = global_position.distance_squared_to(eye) < threshold * threshold
	return _hide_walker_head

func _clear_position(origin: Vector3, desired: Vector3) -> Vector3:
	if origin.is_equal_approx(desired):
		return desired
	var query := PhysicsRayQueryParameters3D.create(origin, desired, 17)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return desired
	var point: Vector3 = hit["position"]
	return point.move_toward(origin, 0.16)
