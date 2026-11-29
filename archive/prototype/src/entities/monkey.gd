extends Animal
## Capuchin: group life around a fruit grove, curiosity, theft (incl. cameras that keep
## recording in its paws), fruit throwing, alarm calls, drinking (croc prey), baby care.

const A := MonkeyModel.A
const STEAL_PREF := {"camera": 3.0, "camera_pro": 3.5, "mic": 2.0, "binoculars": 1.5, "banana": 2.5, "airhorn": 1.0, "medkit": 1.0, "tape_std": 0.8, "tape_long": 0.8, "tape_rec": 0.8, "orchid": 1.0, "lost_case": 0.3, "meat": 0.5}

var has_baby := false
var held := 0
var annoy := 0.0
var steal_cd := 25.0
var curious_cd := 8.0
var flee_count := 0
var partner := 0
var target_item := 0
var target_player := 0
var throws := 0
var throw_t := 0.0
var threat := Vector3.ZERO
var arrived := false

func _build(data: Dictionary) -> void:
	species = "monkey"
	size = 0.8
	has_baby = data.get("baby", false)
	model = MonkeyModel.new(has_baby)
	add_child(model)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 0.8
	cs.shape = cap
	cs.position = Vector3(0, 0.42, 0)
	add_child(cs)
	steal_cd = rng.randf_range(15.0, 45.0)
	ASPECTS = {"eat": "forage", "forage": "forage", "groom": "social", "groomed": "social", "play": "social", "curious": "curious",
		"steal": "steal", "flee_item": "steal", "throw": "throw", "bait": "forage"}

func aspect() -> String:
	if has_baby and state in ["sit", "groom", "groomed", "eat", "curious"]:
		return "monkey.baby"
	return super()

func _enter_initial() -> void:
	set_state("sit", rng.randf_range(1.0, 5.0))

func _idle_state() -> String:
	return "sit"

func hold_transform(item: Node) -> Transform3D:
	var hp: Vector3 = model.get_hand().global_position
	var t := Time.get_ticks_msec() / 1000.0
	var yb := Basis(Vector3.UP, rotation.y)
	if state == "play_item" and item.is_camera():
		# turning the camera around and inspecting it: a monkey selfie
		var selfie := sin(t * 0.7) > 0.0
		var b := yb * Basis(Vector3.UP, PI if selfie else 0.0) * Basis(Vector3.RIGHT, sin(t * 2.3) * 0.4) * Basis(Vector3.FORWARD, sin(t * 1.7) * 0.5)
		return Transform3D(b, hp + yb * Vector3(0, 0.15, -0.25))
	var wob := Basis.from_euler(Vector3(sin(t * 9.0) * 0.25, sin(t * 7.0) * 0.3, sin(t * 11.0) * 0.3))
	return Transform3D(yb * wob, hp + Vector3(0, 0.1, 0))

func startle(from: Vector3) -> void:
	super(from)
	_drop_held(Vector3(0, 2, 0))
	threat = from
	vocalize("screech", 1.6)
	target = flee_point(from, 18.0)
	set_state("flee", 4.0)

func _drop_held(impulse: Vector3) -> void:
	if held:
		var it := Sync.get_e(held)
		held = 0
		if it:
			get_node("/root/Main").actions.srv_release(it, impulse)

func _free_bait(r: float) -> Node:
	for it in get_tree().get_nodes_in_group("items"):
		if it.def.get("use") == "bait" and "monkey" in it.def.get("bait", []) and it.holder_id() == 0 and it.global_position.distance_to(global_position) < r:
			return it
	return null

func _think(delta: float) -> void:
	annoy = maxf(0.0, annoy - delta * 0.04)
	steal_cd -= delta
	curious_cd -= delta
	if held and Sync.get_e(held) == null:
		held = 0
	# predators nearby -> alarm
	if state not in ["flee", "alarm", "flee_item", "steal"]:
		for c in Sync.of_kind("croc"):
			if c.global_position.distance_to(global_position) < 5.5 and c.state in ["lunge", "stalk", "threat"]:
				threat = c.global_position
				set_state("alarm", 1.2)
				vocalize("screech", 1.6)
				break
		for c in Sync.of_kind("cassowary"):
			if c.global_position.distance_to(global_position) < 5.0:
				threat = c.global_position
				set_state("alarm", 1.0)
				vocalize("screech", 1.4)
				break
	# bait beats almost everything
	if state in ["sit", "wander", "forage", "play_item", "curious"]:
		var b := _free_bait(22.0)
		if b:
			_drop_held(Vector3(0, 1, 0))
			target_item = b.net_id
			set_state("bait", 15.0)
	match state:
		"sit":
			stop()
			anim = A.SIT
			if vocal_cd <= 0.0 and rng.randf() < 0.3:
				vocalize("ook", 1.0)
			var p := nearest_player(10.0)
			if p and curious_cd <= 0.0 and rng.randf() < delta * 0.5:
				target_player = p.net_id
				curious_cd = rng.randf_range(15.0, 30.0)
				set_state("curious", rng.randf_range(6.0, 9.0))
			elif st_t > st_len:
				_choose_next()
		"wander":
			anim = A.WALK
			if go(target, 2.0) or st_t > 14.0:
				set_state("sit", rng.randf_range(3.0, 6.0))
		"forage":
			anim = A.WALK
			if go(target, 2.2, 1.0) or st_t > 12.0:
				set_state("eat", rng.randf_range(6.0, 9.0))
		"eat":
			stop()
			anim = A.EAT
			if vocal_cd <= 0.0:
				vocalize("ook", 0.8)
			if st_t > st_len:
				set_state("sit", rng.randf_range(2.0, 5.0))
		"groom":
			var pm := Sync.get_e(partner)
			if pm == null or pm.state != "groomed":
				set_state("sit", 2.0)
				return
			if go(pm.global_position, 1.8, 0.8):
				face(pm.global_position)
				anim = A.GROOM
			else:
				anim = A.WALK
			if st_t > st_len:
				pm.set_state("sit", rng.randf_range(2.0, 4.0))
				set_state("sit", rng.randf_range(2.0, 4.0))
		"groomed":
			stop()
			anim = A.SIT
			if st_t > st_len + 2.0:
				set_state("sit", 2.0)
		"play":
			var pm := Sync.get_e(partner)
			if pm == null or st_t > st_len:
				set_state("sit", rng.randf_range(2.0, 4.0))
				return
			var ang := Time.get_ticks_msec() / 700.0 + net_id
			go(pm.global_position + Vector3(cos(ang), 0, sin(ang)) * 1.8, 4.2, 0.3)
			anim = A.PLAY if rng.randf() < 0.5 and speed < 1.0 else A.RUN
			if vocal_cd <= 0.0:
				vocalize("ook", 1.0)
		"drink":
			if not arrived:
				anim = A.WALK
				arrived = go(target, 2.0, 0.9)
				if st_t > 18.0:
					set_state("sit", 2.0)
			else:
				stop()
				anim = A.DRINK
				if st_t > st_len:
					arrived = false
					set_state("sit", rng.randf_range(2.0, 4.0))
		"curious":
			var p := Sync.get_e(target_player)
			if p == null or p.downed or st_t > st_len:
				set_state("sit", rng.randf_range(2.0, 4.0))
				return
			if p.global_position.distance_to(global_position) > 2.8:
				anim = A.WALK
				go(p.global_position, 2.2, 2.4)
			else:
				stop()
				face(p.global_position)
				anim = A.CURIOUS
				if st_t > 2.5 and steal_cd <= 0.0:
					_try_steal(p)
		"steal":
			var it := Sync.get_e(target_item)
			if it == null or (it.holder() != null and it.holder().kind != "player") or st_t > 9.0:
				set_state("sit", 2.0)
				return
			anim = A.RUN
			if go(it.global_position, 5.2, 1.3):
				var victim: Node = it.holder()
				get_node("/root/Main").actions.srv_monkey_grab(self, it)
				held = it.net_id
				flee_count = 0
				steal_cd = rng.randf_range(40.0, 80.0)
				vocalize("screech", 1.5)
				var from: Vector3 = victim.global_position if victim else global_position - (-global_transform.basis.z)
				target = flee_point(from, rng.randf_range(24.0, 34.0))
				set_state("flee_item", 12.0)
		"flee_item":
			anim = A.CARRY
			if held == 0:
				set_state("flee", 2.0)
				return
			if go(target, 6.3, 1.2) or st_t > st_len:
				set_state("play_item", rng.randf_range(8.0, 12.0))
		"play_item":
			stop()
			anim = A.EAT
			if held == 0:
				set_state("sit", 2.0)
				return
			var p := nearest_player(5.0)
			if p:
				annoy += 1.0
				if flee_count < 2:
					flee_count += 1
					target = flee_point(p.global_position, rng.randf_range(18.0, 26.0))
					vocalize("screech", 1.4)
					set_state("flee_item", 10.0)
				else:
					_drop_held(Vector3(0, 2.5, 0))
					target_player = p.net_id
					throws = 0
					set_state("throw", 6.0)
			elif st_t > st_len:
				_drop_held(Vector3(0, 1.5, 0))
				set_state("sit", 3.0)
		"throw":
			var p := Sync.get_e(target_player)
			if p == null or p.downed or p.global_position.distance_to(global_position) > 16.0 or throws >= 3:
				target = flee_point(p.global_position if p else global_position, 14.0)
				set_state("flee", 4.0)
				return
			stop()
			face(p.global_position)
			anim = A.THROW
			throw_t -= delta
			if throw_t <= 0.0:
				throw_t = 1.2
				throws += 1
				_throw_fruit(p)
		"alarm":
			stop()
			anim = A.SCREECH
			if st_t > st_len:
				target = flee_point(threat, 12.0)
				set_state("flee", 4.0)
		"flee":
			anim = A.RUN
			if go(target, 5.4) or st_t > st_len:
				set_state("sit", rng.randf_range(2.0, 4.0))
		"bait":
			var it := Sync.get_e(target_item)
			if it == null or it.holder_id() != 0 or st_t > st_len:
				set_state("sit", 2.0)
				return
			anim = A.WALK
			if go(it.global_position, 3.0, 0.9):
				get_node("/root/Main").actions.srv_consume(it)
				set_state("eat", rng.randf_range(7.0, 10.0))
		_:
			set_state("sit", 2.0)

func _choose_next() -> void:
	var m := map()
	var r := rng.randf()
	if r < 0.28:
		target = m.random_land_near(home, 6.0, rng) if m else home
		set_state("forage", 10.0)
	elif r < 0.45:
		target = m.random_land_near(home, 13.0, rng) if m else home
		set_state("wander", 10.0)
	elif r < 0.7:
		var pm := _idle_partner()
		if pm:
			partner = pm.net_id
			var dur := rng.randf_range(7.0, 11.0)
			if rng.randf() < 0.65 or has_baby or pm.has_baby:
				pm.set_state("groomed", dur)
				pm.partner = net_id
				set_state("groom", dur)
			else:
				pm.partner = net_id
				pm.set_state("play", dur)
				set_state("play", dur)
		else:
			set_state("sit", rng.randf_range(2.0, 5.0))
	elif r < 0.84 and m:
		var s := m.nearest_shore(home)
		if s != Vector3.INF and s.distance_to(home) < 35.0:
			target = s
			arrived = false
			set_state("drink", rng.randf_range(5.0, 8.0))
		else:
			set_state("sit", 3.0)
	else:
		set_state("sit", rng.randf_range(3.0, 6.0))

func _idle_partner() -> Node:
	for o in Sync.of_kind("monkey"):
		if o != self and o.home.distance_to(home) < 1.0 and o.state in ["sit", "eat"] and o.global_position.distance_to(global_position) < 14.0:
			return o
	return null

func _try_steal(p: Node) -> void:
	if "--no_steal" in OS.get_cmdline_user_args():
		steal_cd = 9999.0
		return
	var best: Node = null
	var bw := 0.0
	var hi: Node = p.held_item()
	if hi and rng.randf() < 0.6:
		best = hi
		bw = STEAL_PREF.get(hi.type, 0.3)
	for it in get_tree().get_nodes_in_group("items"):
		if it.holder_id() == 0 and it.mount_id() == 0 and it.global_position.distance_to(global_position) < 12.0:
			var w: float = STEAL_PREF.get(it.def.get("model_template", it.type), 0.0) * 0.8
			if w > bw:
				bw = w
				best = it
	if best and rng.randf() < 0.55:
		target_item = best.net_id
		set_state("steal", 9.0)
	else:
		steal_cd = rng.randf_range(10.0, 25.0)

func _throw_fruit(p: Node) -> void:
	var from: Vector3 = global_position + Vector3(0, 1.0, 0)
	var to: Vector3 = p.global_position + Vector3(0, 1.2, 0) + p.velocity * 0.4
	var d := to - from
	var t := clampf(d.length() / 11.0, 0.35, 1.2)
	var v := d / t + Vector3(0, 0.5 * 9.8 * t, 0)
	get_node("/root/Main").actions.srv_spawn_projectile("fruit", from, v, net_id)
	vocalize("screech", 1.3)
	Sync.get_node("/root/Main").fx_all("whoosh", from)
