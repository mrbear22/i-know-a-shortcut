extends Animal
## Crocodile: basks on the shore, swims, lurks with only eyes above water, stalks prey
## that comes to drink (monkeys, cassowaries, careless camera crews, meat bait), lunges,
## hisses at intruders and attacks anyone who comes too close.

const A := CrocModel.A

var prey := 0               # entity id
var cd := 0.0               # attack cooldown
var in_water := true
var gape_t := 0.0
var _sub := 0.0             # extra submersion (lurk)

func _build(_data: Dictionary) -> void:
	species = "croc"
	size = 0.9
	model = CrocModel.new()
	add_child(model)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.9, 0.5, 3.0)
	cs.shape = bs
	cs.position = Vector3(0, 0.3, 0.2)
	add_child(cs)
	ASPECTS = {"bask": "bask", "swim": "swim", "lurk": "lurk", "stalk": "hunt", "lunge": "hunt", "threat": "threat", "attack": "hunt"}

func _enter_initial() -> void:
	set_state("swim", rng.randf_range(4.0, 10.0))
	target = _water_target()

func _idle_state() -> String:
	return "swim"

func can_enter_water() -> bool:
	return true

func center() -> Vector3:
	return global_position + Vector3(0, 0.4, 0)

func startle(from: Vector3) -> void:
	super(from)
	target = _water_target()
	set_state("swim", 5.0)

## Poking a crocodile is a bad idea: it bites back.
func shoved(by: Node) -> void:
	if by.get("kind") == "player":
		prey = by.net_id
		cd = 0.0
		vocalize("hiss", 1.6)
		set_state("attack", 1.0)

func _water_target() -> Vector3:
	var m := map()
	return m.random_water_near(home, 14.0, rng) if m else home

# Crocs move kinematically (no slide physics) so they glide between land and water.
func _move(delta: float) -> void:
	var m := map()
	if m == null:
		return
	var w := _want
	var p := global_position
	var nxt := p + w * delta
	if not m.in_bounds(nxt.x, nxt.z, 0.79):
		w = Vector3.ZERO
		nxt = p
	var ground_h := m.height_at(nxt.x, nxt.z)
	in_water = ground_h < m.wl - 0.55
	var ty := (m.wl - 0.45 - _sub) if in_water else ground_h
	if in_water and ground_h > ty - 0.2:
		ty = ground_h
	nxt.y = lerpf(p.y, ty, 1.0 - exp(-6.0 * delta))
	velocity = (nxt - p) / maxf(delta, 0.0001)
	global_position = nxt
	if w.length() > 0.1:
		_yaw = atan2(-w.x, -w.z)
	rotation.y = lerp_angle(rotation.y, _yaw, 1.0 - exp(-(10.0 if state == "lunge" else 3.0) * delta))
	speed = w.length()

func _prey_candidates() -> Array:
	var out := []
	for p in Sync.players():
		if not p.downed:
			out.append(p)
	for a in Sync.of_kind("monkey") + Sync.of_kind("cassowary"):
		if a.state == "drink":
			out.append(a)
	for it in get_tree().get_nodes_in_group("items"):
		if it.type == "meat" and it.holder_id() == 0:
			out.append(it)
	return out

func _near_water(p: Vector3) -> bool:
	var m := map()
	if m == null:
		return false
	for o in [Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5), Vector3.ZERO]:
		if m.is_water(p.x + o.x, p.z + o.z):
			return true
	return false

func _think(delta: float) -> void:
	cd = maxf(0.0, cd - delta)
	a1 = lerpf(a1, 0.0, 1.0 - exp(-4.0 * delta))
	_sub = lerpf(_sub, 0.2 if state == "lurk" or state == "stalk" else 0.0, 1.0 - exp(-2.0 * delta))
	if startle_t > 0.0 and state in ["threat", "attack", "stalk", "lunge"]:
		set_state("swim", 4.0)
	# defensive: someone close on land or in water
	if state not in ["lunge", "attack", "threat"] and cd <= 0.0:
		var p := nearest_player(5.5)
		if p:
			var d: float = p.global_position.distance_to(global_position)
			prey = p.net_id
			if d < 2.6:
				set_state("attack", 1.0)
			else:
				set_state("threat", rng.randf_range(2.5, 3.5))
				vocalize("hiss", 1.5)
	match state:
		"swim":
			anim = A.SWIM if in_water else A.WALK
			if go(target, 1.6, 1.5) or st_t > st_len:
				_choose_next()
			_look_for_prey(9.0)
		"bask":
			anim = A.BASK
			if not go(target, 1.2, 0.8):
				anim = A.WALK
			else:
				gape_t -= delta
				if gape_t < 0.0:
					gape_t = rng.randf_range(3.0, 7.0)
				if gape_t < 2.0:
					a1 = 0.7
			if st_t > st_len:
				target = _water_target()
				set_state("swim", rng.randf_range(8.0, 14.0))
		"lurk":
			anim = A.LURK
			stop()
			_look_for_prey(10.0)
			if st_t > st_len:
				_choose_next()
		"stalk":
			var pr := Sync.get_e(prey)
			if pr == null or st_t > st_len or (pr.get("downed") == true):
				set_state("lurk", 6.0)
				return
			anim = A.SWIM if in_water else A.WALK
			var d: float = pr.global_position.distance_to(global_position)
			go(pr.global_position, 1.3 if in_water else 1.0, 0.5)
			if d < 4.5:
				set_state("lunge", 0.7)
				vocalize("snap", 1.2)
				event("croc_lunge", {})
		"lunge":
			var pr := Sync.get_e(prey)
			anim = A.LUNGE
			a1 = 1.0
			if pr:
				go(pr.global_position, 9.5, 0.2)
				if pr.global_position.distance_to(global_position + (-global_transform.basis.z) * 1.4) < 1.6:
					_bite(pr)
			if st_t > st_len:
				cd = 5.0
				target = _water_target()
				set_state("swim", 6.0)
		"threat":
			var pr := Sync.get_e(prey)
			stop()
			anim = A.HISS
			a1 = 0.85
			if pr:
				face(pr.global_position)
				if pr.global_position.distance_to(global_position) < 2.6:
					set_state("attack", 0.9)
			if st_t > st_len:
				cd = 3.0
				_choose_next()
		"attack":
			var pr := Sync.get_e(prey)
			anim = A.LUNGE
			a1 = 1.0
			if pr:
				go(pr.global_position, 7.5, 0.2)
				if pr.global_position.distance_to(global_position + (-global_transform.basis.z) * 1.4) < 1.6:
					_bite(pr)
			if st_t > st_len:
				cd = 4.0
				target = _water_target()
				set_state("swim", 6.0)
		_:
			set_state("swim", 5.0)

func _bite(pr: Node) -> void:
	Sync.get_node("/root/Main").fx_all("snap", global_position)
	if pr.get("kind") == "player":
		hit_player(pr, 1, 9.0, "croc")
	elif pr.get("kind") == "item":
		get_node("/root/Main").actions.srv_consume(pr)
		event("croc_hunt", {})
	elif pr is Animal:
		pr.startle(global_position)
		event("croc_hunt", {})
	prey = 0
	cd = 6.0
	target = _water_target()
	set_state("swim", 6.0)

func _look_for_prey(r: float) -> void:
	if cd > 0.0:
		return
	for c in _prey_candidates():
		var d: float = c.global_position.distance_to(global_position)
		if d < r and _near_water(c.global_position):
			prey = c.net_id
			set_state("stalk", 12.0)
			return

func _choose_next() -> void:
	var m := map()
	var r := rng.randf()
	if r < 0.35 and m:
		var s := m.nearest_shore(home + Vector3(rng.randf_range(-10, 10), 0, rng.randf_range(-10, 10)))
		if s != Vector3.INF and s.distance_to(home) < 22.0:
			target = s
			set_state("bask", rng.randf_range(15.0, 28.0))
			return
	if r < 0.7 and m:
		var s := m.nearest_shore(home + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-12, 12)))
		if s != Vector3.INF:
			var dir := (s - home)
			dir.y = 0
			target = Vector3(s.x, m.wl, s.z) - dir.normalized() * 2.5
			if m.is_water(target.x, target.z):
				set_state("swim", 8.0)
				_pending_lurk = true
				return
	target = _water_target()
	set_state("swim", rng.randf_range(8.0, 14.0))

var _pending_lurk := false

func _on_blocked() -> void:
	target = _water_target()

func _process(_delta: float) -> void:
	# after reaching a lurk spot, switch to lurking
	if Net.is_server() and state == "swim" and _pending_lurk and global_position.distance_to(Vector3(target.x, global_position.y, target.z)) < 1.6:
		_pending_lurk = false
		set_state("lurk", rng.randf_range(15.0, 28.0))
