extends RefCounted
## The local player's recording: video or audio capture from the camera or mic in hand,
## the lens zoom and selfie view of camera and binoculars, and the listener a mic moves.
##
## State: local to each peer; nothing here is replicated. The host learns what a peer
## filmed only through moment reports (see crew_moments.gd).
## Lifetime: one per world. `mount` adds the mic listener to the world when play starts;
## `close` ends recording for good when the expedition settles.

const ExpeditionCamera := preload("res://src/route/expedition_camera.gd")

var capture: ExpeditionCamera = ExpeditionCamera.new()
## No more recording in this world: the expedition is being settled.
var closed: bool = false
var recording: bool = false
var lens_zoom: float = 1.0
var selfie: bool = false
## The camera or binoculars the lens zoom belongs to.
var zoom_gear: String = ""
var _mic_listener: AudioListener3D

func mount(world: Node3D) -> void:
	_mic_listener = AudioListener3D.new()
	world.add_child(_mic_listener)
	# Godot makes the first listener of a viewport current on its own. Left that way,
	# every 3D sound and voice was heard from the route start, fading out and then
	# going silent as the crew travelled; only the 2D music stayed audible.
	_mic_listener.clear_current()

func close(main: Node) -> void:
	closed = true
	recording = false
	finish(main)

## Ends the running clip and hands it to the session (or saves it when there is none).
func finish(main: Node, continues: bool = false) -> void:
	if _mic_listener and _mic_listener.is_current():
		_mic_listener.clear_current()
	var clip: Dictionary = capture.finish(continues)
	if clip.is_empty():
		return
	if main and main.has_method("share_clip"):
		main.share_clip(clip)
	else:
		ExpeditionCamera.save_clip(clip)

## Picks up the lens of a newly held camera or binoculars ("" for anything else).
func select_gear(gear: String, behavior: String) -> void:
	if gear != zoom_gear:
		zoom_gear = gear
		lens_zoom = 1.0 if behavior != "binoculars" else 3.0
		selfie = false

## Multiplies the lens zoom within the gear's limit. Returns whether it changed.
func zoom(factor: float, limit: float) -> bool:
	var value: float = clampf(lens_zoom * factor, 1.0, limit)
	var changed: bool = not is_equal_approx(value, lens_zoom)
	lens_zoom = value
	return changed

## Runs one frame of recording. A mic moves the listener to itself while it records.
func record(main: Node, active: bool, mic_active: bool, mic: RigidBody3D, view: Basis, viewport: Viewport, delta: float) -> void:
	if active:
		if capture.running and capture.audio_only != mic_active:
			finish(main)
		elif capture.limit_reached():
			finish(main, true)
		if mic_active and mic:
			_mic_listener.global_transform = Transform3D(view, mic.to_global(Vector3(0, 0, -1.25)))
			if not _mic_listener.is_current():
				_mic_listener.make_current()
		capture.begin(mic_active)
		capture.tick(viewport, delta)
	elif recording:
		finish(main)
	recording = active

## The point is inside the recording camera's view, near enough and not behind terrain.
static func in_shot(camera: Camera3D, at: Vector3) -> bool:
	var eye: Vector3 = camera.global_position
	if eye.distance_to(at) > 60.0 or not camera.is_position_in_frustum(at):
		return false
	var hit: Dictionary = camera.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, at, 1))
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(at) < 1.2
