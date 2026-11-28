extends Animal
## Cassowary: patrols its territory, forages, sits on its nest, drinks; warns intruders
## with a puffed-up display and booming, then charges and kicks if they don't leave.

const A := CassModel.A
const TERRITORY := 20.0

var intruder := 0
var calm_t := 0.0
var nest := Vector3.ZERO
var arrived := false

func _build(_data: Dictionary) -> void:
	species = "cassowary"
	size = 1.7
	model = CassModel.new()
	add_child(model)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.7
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)
	nest = home + Vector3(2.0, 0, 1.0)
	ASPECTS = {"wander": "wander", "forage": "forage", "eat_bait": "forage", "display": "display", "charge": "charge", "kick": "charge", "nest": "nest"}

func _enter_initial() -> void:
	set_state("nest" if rng.randf() < 0.5 else "wander", rng.randf_range(6.0, 12.0))
	target = nest

func _idle_state() -> String:
	return "wander"

func startle(from: Vector3) -> void:
	super(from)
	if state in ["charge", "kick", "display"]:
		calm_t = 6.0
		target = flee_point(from, 12.0)
		set_state("flee", 3.0)

## Provoked: straight to charging, no warning display.
func shoved(by: Node) -> void:
	if by.get("kind") == "player":
		intruder = by.net_id
		calm_t = 0.0
		vocalize("boom", 1.8)
		set_state("charge", 5.0)

func _think(delta: float) -> void:
	calm_t = maxf(0.0, calm_t - delta)
	a1 = lerpf(a1, 1.0 if state in ["display", "charge"] else 0.0, 1.0 - exp(-4.0 * delta))
	# territorial response
	if calm_t <= 0.0 and state not in ["display", "charge", "kick", "flee"]:
		for p in Sync.players():
			if p.downed:
				continue
			if p.global_position.distance_to(home) < TERRITORY and p.global_position.distance_to(global_position) < 13.0:
				intruder = p.net_id
				set_state("display", rng.randf_range(3.0, 4.0))
				vocalize("boom", 1.8)
				break
	match state:
		"wander":
			anim = A.WALK
			if go(target, 1.5, 1.0) or st_t > 15.0:
				_choose_next()
		"forage":
			stop()
			anim = A.PECK
			if st_t > st_len:
				_choose_next()
		"nest":
			if not arrived:
				anim = A.WALK
				arrived = go(nest, 1.4, 0.4)
				if st_t > 12.0:
					arrived = true
			else:
				stop()
				anim = A.SIT
				if vocal_cd <= 0.0 and rng.randf() < 0.2:
					vocalize("boom", 1.0)
				if st_t > st_len:
					arrived = false
					_choose_next()
		"drink":
			if not arrived:
				anim = A.WALK
				arrived = go(target, 1.6, 1.0)
				if st_t > 25.0:
					_choose_next()
			else:
				stop()
				anim = A.DRINK
				if st_t > st_len:
					arrived = false
					_choose_next()
		"eat_bait":
			var it := Sync.get_e(intruder)
			if it == null or it.holder_id() != 0 or st_t > 15.0:
				_choose_next()
				return
			anim = A.WALK
			if go(it.global_position, 2.0, 1.0):
				get_node("/root/Main").actions.srv_consume(it)
				set_state("forage", 6.0)
		"display":
			var p := Sync.get_e(intruder)
			stop()
			anim = A.DISPLAY
			if p == null or p.downed or p.global_position.distance_to(home) > TERRITORY + 6.0:
				calm_t = 4.0
				_choose_next()
				return
			face(p.global_position)
			if st_t > 1.5 and int(st_t * 2.0) % 2 == 0 and vocal_cd <= 0.0:
				vocalize("stomp", 1.2)
			var d: float = p.global_position.distance_to(global_position)
			if d < 7.0 or st_t > st_len:
				if d < 12.0:
					set_state("charge", rng.randf_range(4.5, 6.0))
					event("cass_charge", {"player": p.peer})
				else:
					calm_t = 5.0
					_choose_next()
		"charge":
			var p := Sync.get_e(intruder)
			if p == null or p.downed or st_t > st_len or p.global_position.distance_to(home) > TERRITORY + 14.0:
				calm_t = 8.0
				target = home
				set_state("wander", 6.0)
				return
			anim = A.RUN
			go(p.global_position, 7.6, 0.5)
			if vocal_cd <= 0.0:
				vocalize("boom", 1.6)
			if p.global_position.distance_to(global_position) < 1.6:
				set_state("kick", 0.6)
		"kick":
			var p := Sync.get_e(intruder)
			stop()
			anim = A.KICK
			if p and st_t > 0.25 and st_t - get_physics_process_delta_time() <= 0.25 and p.global_position.distance_to(global_position) < 2.4:
				hit_player(p, 1, 11.0, "cassowary")
				Sync.get_node("/root/Main").fx_all("stomp", global_position)
			if st_t > st_len:
				calm_t = 8.0
				target = home
				set_state("wander", 6.0)
		"flee":
			anim = A.RUN
			if go(target, 6.0) or st_t > st_len:
				_choose_next()
		_:
			_choose_next()

func _choose_next() -> void:
	var m := map()
	for it in get_tree().get_nodes_in_group("items"):
		if it.type == "banana" and it.holder_id() == 0 and it.global_position.distance_to(global_position) < 18.0:
			intruder = it.net_id
			set_state("eat_bait", 15.0)
			return
	var r := rng.randf()
	arrived = false
	if r < 0.35:
		target = m.random_land_near(home, 16.0, rng) if m else home
		set_state("wander", 12.0)
	elif r < 0.6:
		set_state("forage", rng.randf_range(5.0, 8.0))
	elif r < 0.85:
		set_state("nest", rng.randf_range(12.0, 22.0))
	elif m:
		var s := m.nearest_shore(global_position)
		if s != Vector3.INF and s.distance_to(home) < 45.0:
			target = s
			set_state("drink", rng.randf_range(5.0, 8.0))
		else:
			set_state("forage", 5.0)
