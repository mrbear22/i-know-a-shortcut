extends RefCounted
## Firearms of one crew world: shots, magazines, reloads and their effects.
##
## State: the host owns every gun's magazine (by item id) and each shooter's next allowed
## shot. Each peer owns its local view of the gun in its hands, which the host corrects.
## Lifetime: one per world; it dies with the world.
## Dependencies: reads the world's crew roster, held items and clocks, and reports hits back
## through the world's damage and sound events. The world keeps the RPC entry points.

var _world: CrewWorld
## Host: rounds and reload end (physics clock, 0 = none) per gun item id. Guns start full.
var _magazines: Dictionary = {}
## Host: the physics clock at which each peer may fire again.
var _next_shot: Dictionary = {}
## Local: the gun in hand, rounds left, and the local clock (seconds) at which a running
## reload ends or the next shot is allowed.
var _gun_id: String = ""
var _gun_rounds: int = 0
var _gun_reload_end: float = 0.0
var _gun_ready_at: float = 0.0

func _init(world: CrewWorld) -> void:
	_world = world

## Local: keep the ammo counter about the gun currently in hand.
func update_hud(hud: Node) -> void:
	var id: String = _world.held.get(Net.my_id(), "")
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_world._held_item(id)))
	if spec.is_empty():
		hud.set_ammo(-1, 0, 0.0)
		return
	if id != _gun_id:
		_gun_id = id
		_gun_rounds = int(spec["rounds"])
		_gun_reload_end = 0.0
		# Someone else may have fired this gun; the host answers with its magazine.
		_world._send_action("gun_state")
	var now: float = _world._local_clock()
	if _gun_reload_end > 0.0 and now >= _gun_reload_end:
		_gun_reload_end = 0.0
		_gun_rounds = int(spec["rounds"])
	var progress := 1.0 - (_gun_reload_end - now) / float(spec["reload"]) if _gun_reload_end > 0.0 else -1.0
	hud.set_ammo(_gun_rounds, int(spec["rounds"]), progress)

func start_local_reload() -> void:
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_world._held_item(_gun_id)))
	if spec.is_empty() or _gun_reload_end > 0.0 or _gun_rounds >= int(spec["rounds"]):
		return
	_gun_reload_end = _world._local_clock() + float(spec["reload"])
	_world._send_action("reload")
	Sfx.ui(String(spec["reload_sound"]), -8.0)

## Local: pulls the trigger of the raised gun. Returns the view kick of a shot, or 0.
func fire(raise: float) -> float:
	var item: RigidBody3D = _world._held_item(_world.held.get(Net.my_id(), ""))
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(item))
	if spec.is_empty() or raise < 0.85:
		return 0.0
	var now: float = _world._local_clock()
	# No kick while the gun cannot fire: between shots, while reloading or when empty.
	if now < _gun_ready_at or _gun_reload_end > 0.0:
		return 0.0
	if _gun_rounds <= 0:
		Sfx.ui("dry_fire", -6.0)
		start_local_reload()
		return 0.0
	_gun_rounds -= 1
	_gun_ready_at = now + float(spec["cooldown"])
	if _gun_rounds == 0:
		_gun_reload_end = now + float(spec["cooldown"]) + float(spec["reload"])
		_world.get_tree().create_timer(float(spec["cooldown"])).timeout.connect(Sfx.ui.bind(String(spec["reload_sound"]), -8.0))
	_world._send_action("shoot")
	return float(spec["kick"])

## Local: the host's answer about the gun in hand.
func apply_state(id: String, rounds: int, reload_left: float, ready_in: float) -> void:
	var now: float = _world._local_clock()
	_gun_id = id
	_gun_rounds = rounds
	_gun_reload_end = now + reload_left if reload_left > 0.0 else 0.0
	_gun_ready_at = maxf(_gun_ready_at, now + ready_in)

## Host: a shot along the shooter's view. Explorers are not physics bodies, so the
## bullet is tested against their capsules and against the world separately.
func shoot(peer: int, look: Vector2, raised: float) -> void:
	var clock: float = _world._physics_clock
	var item: RigidBody3D = _world._held_item(_world.held.get(peer, ""))
	var item_kind: String = RouteWeapons.kind(item)
	var spec: Dictionary = RouteWeapons.firearm(item_kind)
	if spec.is_empty() or raised < 0.6:
		return
	var id: String = _world.held[peer]
	var rounds: int = _magazine(id, spec)
	if clock < float(_next_shot.get(peer, 0.0)) or rounds <= 0:
		send_state(peer, id)
		return
	_next_shot[peer] = clock + float(spec["cooldown"])
	rounds -= 1
	_magazines[id] = [rounds, clock + float(spec["cooldown"]) + float(spec["reload"]) if rounds == 0 else 0.0]
	var body: CharacterBody3D = _world._peers[peer]
	var eye := body.global_position + Vector3.UP * _world._eye_height(peer)
	var muzzle := item.to_global(Vector3(0, 0, -ExpeditionGrip.dimensions(item).z * 0.5))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([peer, clock])
	var ends: Array = []
	var hits: Dictionary = {}
	for pellet in int(spec["pellets"]):
		var spread: float = float(spec["spread"])
		var direction := (Basis(Vector3.UP, look.x + rng.randfn(0.0, spread)) * Basis(Vector3.RIGHT, look.y + rng.randfn(0.0, spread))) * Vector3.FORWARD
		ends.append(_trace_shot(peer, eye, direction, float(spec["range"]), float(spec["damage"]), item, hits))
	# Pellets of one blast land as one hit, so a close shotgun blast knocks a person over.
	for victim: int in hits:
		var hit: Array = hits[victim]
		_world._health.hurt(victim, hit[0], (hit[1] as Vector3).limit_length(8.0) + Vector3.UP * 0.8, float(hit[0]) >= 50.0, "shot")
	var flare: bool = bool(spec.get("flare", false))
	_world._shot_effect(_world.seed_value, item_kind, muzzle, ends, flare)
	if Net.players.size() > 1:
		_world._shot_effect.rpc(_world.seed_value, item_kind, muzzle, ends, flare)

## Host: starts reloading the gun in the peer's hands.
func reload(peer: int) -> void:
	var id: String = _world.held.get(peer, "")
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_world._held_item(id)))
	if spec.is_empty():
		return
	var rounds: int = _magazine(id, spec)
	if rounds >= 0 and rounds < int(spec["rounds"]):
		_magazines[id] = [rounds, _world._physics_clock + float(spec["reload"])]
	send_state(peer, id)

## Host: tells the peer the magazine of the gun it holds.
func send_state(peer: int, id: String) -> void:
	var spec: Dictionary = RouteWeapons.firearm(RouteWeapons.kind(_world._held_item(id)))
	if spec.is_empty():
		return
	var clock: float = _world._physics_clock
	var rounds: int = _magazine(id, spec)
	var state: Array = _magazines.get(id, [int(spec["rounds"]), 0.0])
	var remaining := maxf(float(state[1]) - clock, 0.0) if rounds < 0 else 0.0
	var ready: float = maxf(float(_next_shot.get(peer, 0.0)) - clock, 0.0)
	if peer == Net.my_id():
		_world._gun_state(_world.seed_value, id, maxi(rounds, 0), remaining, ready)
	else:
		_world._gun_state.rpc_id(peer, _world.seed_value, id, maxi(rounds, 0), remaining, ready)

func _magazine(id: String, spec: Dictionary) -> int:
	var state: Array = _magazines.get(id, [int(spec["rounds"]), 0.0])
	if float(state[1]) > 0.0 and _world._physics_clock >= float(state[1]):
		state = [int(spec["rounds"]), 0.0]
		_magazines[id] = state
	return -1 if float(state[1]) > 0.0 else int(state[0])

func _trace_shot(shooter: int, eye: Vector3, direction: Vector3, reach: float, damage: float, gun: RigidBody3D, hits: Dictionary) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(eye, eye + direction * reach, 1 | 2 | 16 | 32, [gun.get_rid()])
	var hit := _world.get_world_3d().direct_space_state.intersect_ray(query)
	var distance := reach if hit.is_empty() else eye.distance_to(hit["position"])
	var victim: int = 0
	for peer: int in _world._peers:
		if peer == shooter or not _world.walkers.get(peer, false) or _world._vehicle.boarding(peer):
			continue
		var other: CharacterBody3D = _world._peers[peer]
		var feet := other.global_position + Vector3.UP * 0.25
		var head := other.global_position + Vector3.UP * float(other.get_meta("eye_height", 1.45))
		var closest := Geometry3D.get_closest_points_between_segments(eye, eye + direction * distance, feet, head)
		if closest[0].distance_to(closest[1]) < 0.33:
			distance = eye.distance_to(closest[0])
			victim = peer
	var end := eye + direction * distance
	if victim != 0:
		var tally: Array = hits.get(victim, [0.0, Vector3.ZERO])
		hits[victim] = [float(tally[0]) + damage, (tally[1] as Vector3) + direction * clampf(damage * 0.09, 1.2, 7.0)]
		_world._sound_event("hit", end, -6.0)
	elif not hit.is_empty():
		var prop := hit.get("collider") as RigidBody3D
		if prop and not prop.freeze:
			prop.apply_impulse(direction * clampf(damage * 0.12, 1.5, 9.0), end - prop.global_position)
	return end

## Every peer: muzzle flash, tracers and impact puffs (or a burning flare) of one shot.
func play_shot_effect(item_kind: String, muzzle: Vector3, ends: Array, flare: bool, audio: Node) -> void:
	var spec: Dictionary = RouteWeapons.firearm(item_kind)
	Sfx.play_at(String(spec.get("sound", "gunshot")), muzzle, -6.0 if spec.get("flare", false) else -2.0, 1.0, audio, 140.0)
	var flash: OmniLight3D = OmniLight3D.new()
	flash.light_color = Color("ffd38a") if not flare else Color("ff5a3c")
	flash.light_energy = 6.0
	flash.omni_range = 4.5
	_world.add_child(flash)
	flash.global_position = muzzle
	_world.create_tween().tween_property(flash, "light_energy", 0.0, 0.09).finished.connect(flash.queue_free)
	for end: Vector3 in ends:
		var tracer: MeshInstance3D = MeshInstance3D.new()
		var line: CylinderMesh = CylinderMesh.new()
		var length := muzzle.distance_to(end)
		line.top_radius = 0.012 if not flare else 0.04
		line.bottom_radius = line.top_radius
		line.height = maxf(length, 0.01)
		tracer.mesh = line
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1.0, 0.86, 0.55, 0.55) if not flare else Color(1.0, 0.35, 0.22, 0.85)
		tracer.material_override = material
		_world.add_child(tracer)
		if length > 0.02:
			var axis := (end - muzzle) / length
			var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
			tracer.global_transform = Transform3D(Basis(side, axis, side.cross(axis)), muzzle.lerp(end, 0.5))
		_world.create_tween().tween_property(material, "albedo_color:a", 0.0, 0.12 if not flare else 0.5).finished.connect(tracer.queue_free)
		if flare:
			_light_flare(end - (end - muzzle).normalized() * 0.2)
		else:
			var puff: MeshInstance3D = MeshInstance3D.new()
			var ball: SphereMesh = SphereMesh.new()
			ball.radius = 0.07
			ball.height = 0.14
			puff.mesh = ball
			var dust: StandardMaterial3D = StandardMaterial3D.new()
			dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dust.albedo_color = Color(0.82, 0.78, 0.66, 0.8)
			puff.material_override = dust
			_world.add_child(puff)
			puff.global_position = end
			var fade := _world.create_tween().set_parallel()
			fade.tween_property(puff, "scale", Vector3.ONE * 3.0, 0.45)
			fade.tween_property(dust, "albedo_color:a", 0.0, 0.45)
			fade.chain().tween_callback(puff.queue_free)

func _light_flare(at: Vector3) -> void:
	var flare: Node3D = Node3D.new()
	_world.add_child(flare)
	flare.global_position = at
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = Color("ff4a2e")
	light.light_energy = 3.5
	light.omni_range = 16.0
	flare.add_child(light)
	var glow: MeshInstance3D = MeshInstance3D.new()
	var ball: SphereMesh = SphereMesh.new()
	ball.radius = 0.06
	ball.height = 0.12
	glow.mesh = ball
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("ffd0b8")
	material.emission_enabled = true
	material.emission = Color("ff5a3c")
	material.emission_energy_multiplier = 6.0
	glow.material_override = material
	flare.add_child(glow)
	var burn := _world.create_tween()
	burn.tween_interval(8.5)
	burn.tween_property(light, "light_energy", 0.0, 1.5)
	burn.tween_callback(flare.queue_free)
