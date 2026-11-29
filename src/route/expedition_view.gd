class_name ExpeditionView extends Camera3D
## One camera for the walking orbit, narrow passages and cabin viewpoints.

var first_person := false
var camera_aim := false
var _blend := 0.0
var _obstruction := 0.0
var _bob := 0.0
var _amplitude := 0.0

func follow(focus: Vector3, eye: Vector3, yaw: float, pitch: float, distance: float, seated: bool, speed: float, running: bool, grounded: bool, delta: float) -> void:
	var angles := Basis.from_euler(Vector3(pitch, yaw, 0))
	var orbit := focus + angles * Vector3(0, 0.56, distance)
	var open := _clear_position(focus, orbit)
	var clearance := open.distance_to(focus)
	if seated or camera_aim:
		first_person = true
	else:
		var blocked := clearance < (1.65 if first_person else 1.05)
		_obstruction = move_toward(_obstruction, 1.0 if blocked else 0.0, delta * (6.0 if blocked else 3.0))
		if _obstruction > 0.82:
			first_person = true
		elif _obstruction < 0.18:
			first_person = false
	_blend = move_toward(_blend, 1.0 if first_person else 0.0, delta * 4.8)
	var target := open.lerp(eye, smoothstep(0.0, 1.0, _blend))
	var smooth := 1.0 - exp(-delta * (25.0 if seated else 13.0))
	var step := target if position.distance_to(target) > 8.0 else position.lerp(target, smooth)
	position = step if seated and _blend > 0.95 else _clear_position(focus, step)
	var forward := -angles.z
	var toward := (focus - position).normalized().lerp(forward, _blend).normalized()
	if not toward.is_zero_approx():
		look_at(global_position + toward)
	# Original Expedition footstep timing, dip, sway and roll.
	var moving := grounded and not seated and speed > 0.4
	if moving:
		_bob += delta * speed * 1.45
	var intensity := clampf(speed / (ExpeditionMovement.RUN if running else ExpeditionMovement.WALK), 0.0, 1.0)
	_amplitude = lerpf(_amplitude, (0.085 if running else 0.04) * intensity if moving else 0.0, 1.0 - exp(-delta * 5.0))
	v_offset = (cos(_bob * 2.0) - 1.0) * 0.5 * _amplitude
	h_offset = sin(_bob) * _amplitude * 0.45
	rotate_object_local(Vector3.FORWARD, sin(_bob) * _amplitude * 0.16)
	fov = lerpf(fov, (50.0 if camera_aim else 68.0 + (9.0 if running and moving else 0.0)), 1.0 - exp(-delta * 6.0))

func _clear_position(origin: Vector3, desired: Vector3) -> Vector3:
	if origin.is_equal_approx(desired):
		return desired
	var query := PhysicsRayQueryParameters3D.create(origin, desired, 17)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return desired
	var point: Vector3 = hit["position"]
	return point.move_toward(origin, 0.16)
