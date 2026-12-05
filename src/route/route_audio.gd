extends Node

var _engine: AudioStreamPlayer3D
var _heartbeat: AudioStreamPlayer
var _steps: Dictionary = {}
var _doors: Dictionary = {}

func attach(jeep: RouteVehicle = null) -> void:
	if jeep:
		_engine = AudioStreamPlayer3D.new()
		_engine.stream = Sfx.route_sample("engine")
		_engine.position = Vector3(0,0.72,-1.66)
		_engine.unit_size = 5.0
		_engine.max_distance = 58.0
		_engine.volume_db = -48.0
		_engine.bus = "SFX"
		jeep.add_child(_engine)
	_heartbeat = AudioStreamPlayer.new()
	_heartbeat.stream = Sfx.route_sample("heartbeat")
	_heartbeat.volume_db = -48.0
	_heartbeat.bus = "SFX"
	add_child(_heartbeat)

func update_engine(jeep: RouteVehicle, driving: bool, delta: float) -> void:
	var rev: float = clampf(absf(jeep.speed) / maxf(float(RouteVehicle.GEAR_LIMITS[jeep.gear]),1.0),0.0,1.0)
	var running := driving or absf(jeep.speed) > 0.15
	if running and not _engine.playing:
		_engine.play()
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.71 + rev * 0.61,1.0-exp(-delta*7.0))
	_engine.volume_db = move_toward(_engine.volume_db, -22.0 + rev * 10.0 if running else -49.0, delta * 42.0)
	if not running and _engine.playing and _engine.volume_db <= -47.0:
		_engine.stop()

func update_heartbeat(stamina: float, downed: bool, delta: float) -> void:
	var strain := 1.0-smoothstep(0.03,0.43,stamina)
	if (strain > 0.04 or downed) and not _heartbeat.playing:
		_heartbeat.play()
	var level := -22.0 if downed else lerpf(-52.0,-17.0,strain)
	_heartbeat.volume_db = move_toward(_heartbeat.volume_db,level,delta*34.0)
	_heartbeat.pitch_scale = 0.87+0.38*strain if not downed else 0.75
	if not downed and strain < 0.04 and _heartbeat.playing and _heartbeat.volume_db < -47.0:
		_heartbeat.stop()

func update_step(peer: int, body: CharacterBody3D, grounded: bool, running: bool, delta: float) -> void:
	var speed := Vector2(body.velocity.x,body.velocity.z).length()
	if not grounded or speed < 0.55:
		_steps.erase(peer)
		return
	var stride := 1.82 if running else 1.43
	var distance := float(_steps.get(peer, stride*0.48)) + speed * delta
	if distance >= stride:
		distance = fmod(distance,stride)
		var ray := PhysicsRayQueryParameters3D.create(body.position + Vector3.UP*0.28,body.position-Vector3.UP*0.65,17)
		var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
		var ground := hit.get("collider") as CollisionObject3D
		var hard := ground != null and (ground is RigidBody3D or ground.collision_layer == 16)
		Sfx.play_at("step_hard" if hard else "step_dirt",body.position,-16.0 if running else -19.0,1.08 if running else 1.0,self,15.0)
	_steps[peer] = distance

func reset_step(peer: int) -> void:
	_steps.erase(peer)

func update_doors(jeep: RouteVehicle, open: Array) -> void:
	for index in jeep._door_pivots.size():
		if index in open:
			_doors[index] = true
		elif _doors.has(index) and absf(jeep._door_pivots[index].rotation.y) < 0.09:
			_doors.erase(index)
			Sfx.play_at("door",jeep._door_pivots[index].global_position,-8.0,1.0,self,33.0)
