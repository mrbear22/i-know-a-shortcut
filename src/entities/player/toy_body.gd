extends RefCounted
## The procedural "vinyl toy" body built from soft superellipsoids (MK.blob) when the look's
## body has no character scene. It creates the rig's pivots with the meshes on them; the
## procedural animation then turns those pivots directly.
##
## State: none; the nodes it builds belong to the model. Dependencies: the rig and cosmetic
## definitions.

const ModelRig = preload("res://src/entities/player/model_rig.gd")

static func _p(parent: Node3D, mesh: Mesh, col: Color, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	return MK.part(parent, mesh, col, pos, rot, scl, "toy")

static func build(rig: ModelRig, look: Dictionary, hip_y: float) -> void:
	var skin: Color = CosmeticDB.get_def("skin", look["skin"])["color"]
	var shirt: Dictionary = CosmeticDB.get_def("shirt", look["shirt"])
	var pants: Dictionary = CosmeticDB.get_def("pants", look["pants"])
	var band: Dictionary = CosmeticDB.get_def("bandana", look["bandana"])
	var hat: Dictionary = CosmeticDB.get_def("hat", look["hat"])
	var gl: Dictionary = CosmeticDB.get_def("glasses", look["glasses"])
	var sc: Color = shirt["color"]
	var pc: Color = pants["color"]
	var boot: Color = pants["boots"]
	var leather: Color = Color("5a3e26")
	rig.hips = MK.pivot(rig.model, Vector3(0, hip_y, 0), "Hips")
	# ---- legs + boots
	for s in [-1, 1]:
		var leg: Node3D = MK.pivot(rig.hips, Vector3(0.15 * s, -0.02, 0))
		if pants["shorts"]:
			_p(leg, MK.blob(Vector3(0.27, 0.24, 0.29), 0.6), pc, Vector3(0, -0.06, 0))
			_p(leg, MK.blob(Vector3(0.15, 0.2, 0.16), 0.8), skin, Vector3(0, -0.24, 0))
		else:
			_p(leg, MK.blob(Vector3(0.25, 0.34, 0.27), 0.6), pc, Vector3(0, -0.13, 0))
			_p(leg, MK.blob(Vector3(0.27, 0.08, 0.29), 0.6), Color(pc).darkened(0.12), Vector3(0, -0.29, 0))
		_p(leg, MK.blob(Vector3(0.25, 0.17, 0.34), 0.45), boot, Vector3(0, -0.38, -0.04))
		_p(leg, MK.blob(Vector3(0.27, 0.06, 0.36), 0.35), Color(boot).darkened(0.45), Vector3(0, -0.455, -0.045))
		_p(leg, MK.blob(Vector3(0.22, 0.06, 0.1), 0.6), Color(boot).lightened(0.12), Vector3(0, -0.31, -0.02))
		if s < 0:
			rig.leg_l = leg
		else:
			rig.leg_r = leg
	# ---- torso
	rig.torso = MK.pivot(rig.hips, Vector3.ZERO, "Torso")
	_p(rig.torso, MK.blob(Vector3(0.66, 0.26, 0.48), 0.55), pc, Vector3(0, 0.02, 0))
	_p(rig.torso, MK.blob(Vector3(0.74, 0.56, 0.5), 0.5), sc, Vector3(0, 0.36, 0))
	_p(rig.torso, MK.blob(Vector3(0.75, 0.085, 0.51), 0.4), leather, Vector3(0, 0.12, 0))
	_p(rig.torso, MK.blob(Vector3(0.12, 0.09, 0.04), 0.4), Color("c9a95b"), Vector3(0, 0.12, -0.26))
	# collar wings
	for s in [-1, 1]:
		_p(rig.torso, MK.blob(Vector3(0.16, 0.05, 0.12), 0.6), Color(shirt["trim"]).lerp(sc, 0.4), Vector3(0.09 * s, 0.62, -0.19), Vector3(-20, 25 * s, 30 * s))
	if shirt["vest"]:
		for s in [-1, 1]:
			_p(rig.torso, MK.blob(Vector3(0.27, 0.42, 0.05), 0.4), shirt["trim"], Vector3(0.19 * s, 0.36, -0.235))
			_p(rig.torso, MK.blob(Vector3(0.15, 0.12, 0.05), 0.35), Color(shirt["trim"]).darkened(0.2), Vector3(0.19 * s, 0.27, -0.265))
			_p(rig.torso, MK.blob(Vector3(0.15, 0.04, 0.055), 0.35), Color(shirt["trim"]).darkened(0.3), Vector3(0.19 * s, 0.335, -0.27))
	else:
		for s in [-1, 1]:
			_p(rig.torso, MK.blob(Vector3(0.15, 0.12, 0.035), 0.35), Color(sc).darkened(0.08), Vector3(0.17 * s, 0.44, -0.25))
			_p(rig.torso, MK.blob(Vector3(0.155, 0.04, 0.04), 0.35), Color(sc).darkened(0.18), Vector3(0.17 * s, 0.5, -0.255))
		for k in 3:
			_p(rig.torso, MK.sphere(0.017, -1, 8), Color(shirt["trim"]), Vector3(0, 0.24 + k * 0.11, -0.255))
	if look["shirt"] == "hawaii":
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 3
		for k in 12:
			var a := rng.randf_range(-1.3, 1.3)
			_p(rig.torso, MK.blob(Vector3(0.07, 0.07, 0.02), 0.8), shirt["trim"], Vector3(sin(a) * 0.36, rng.randf_range(0.18, 0.56), -cos(a) * 0.245), Vector3(0, rad_to_deg(-a), 0))
	if look["shirt"] == "yellow":
		_p(rig.torso, MK.prism(Vector3(0.14, 0.17, 0.02)), shirt["trim"], Vector3(0.13, 0.36, -0.255))
	# backpack + straps
	_p(rig.torso, MK.blob(Vector3(0.5, 0.52, 0.26), 0.45), Color("6b5a3a"), Vector3(0, 0.38, 0.32))
	_p(rig.torso, MK.blob(Vector3(0.44, 0.18, 0.16), 0.45), Color("5a4a2e"), Vector3(0, 0.2, 0.46))
	for s in [-1, 1]:
		_p(rig.torso, MK.blob(Vector3(0.07, 0.5, 0.04), 0.5), leather, Vector3(0.2 * s, 0.38, -0.25))
	# ---- arms (short sleeve + forearm + mitten fist)
	for s in [-1, 1]:
		var sh: Node3D = MK.pivot(rig.torso, Vector3(0.39 * s, 0.5, 0))
		var long_sleeve: bool = look["shirt"] in ["raincoat", "hoodie"]
		_p(sh, MK.blob(Vector3(0.21, 0.22, 0.22), 0.7), sc, Vector3(0.02 * s, -0.04, 0))
		_p(sh, MK.blob(Vector3(0.16, 0.24, 0.16), 0.75), sc if long_sleeve else skin, Vector3(0.03 * s, -0.19, 0))
		var hand: Node3D = MK.pivot(sh, Vector3(0.035 * s, -0.33, -0.01))
		_p(hand, MK.blob(Vector3(0.2, 0.19, 0.2), 0.7), skin)
		_p(hand, MK.blob(Vector3(0.08, 0.1, 0.08), 0.8), skin, Vector3(-0.07 * s, 0.03, -0.07))
		if s < 0:
			rig.arm_l = sh
		else:
			rig.arm_r = sh
			rig.hand_r = MK.pivot(hand, Vector3(0, -0.04, -0.1), "Hand")
	# ---- head: big tofu block
	rig.head = MK.pivot(rig.torso, Vector3(0, 0.66, 0), "Head")
	_p(rig.head, MK.blob(Vector3(0.76, 0.66, 0.66), 0.42), skin, Vector3(0, 0.31, 0))
	for s in [-1, 1]:
		var e: MeshInstance3D = _p(rig.head, MK.blob(Vector3(0.068, 0.125, 0.03), 0.9), Color("17171b"), Vector3(0.1 * s, 0.37, -0.328))
		_p(e, MK.sphere(0.016, -1, 8), Color.WHITE, Vector3(0.01, 0.032, -0.014))
		rig.eyes.append(e)
		_p(rig.head, MK.blob(Vector3(0.07, 0.14, 0.12), 0.8), skin.darkened(0.04), Vector3(0.38 * s, 0.31, 0))
	# bandana: wrap + hanging triangle + knot
	var bc: Color = band["color"]
	_p(rig.head, MK.blob(Vector3(0.79, 0.32, 0.69), 0.42), bc, Vector3(0, 0.13, 0))
	var tri_n: Node3D = MK.pivot(rig.head, Vector3(0, 0.02, -0.32))
	tri_n.rotation_degrees = Vector3(14, 0, 0)
	_p(tri_n, MK.prism(Vector3(0.6, 0.34, 0.05)), bc, Vector3(0, -0.07, 0), Vector3(0, 0, 180))
	_p(rig.head, MK.blob(Vector3(0.12, 0.1, 0.09), 0.8), bc, Vector3(0, 0.17, 0.35))
	_p(rig.head, MK.blob(Vector3(0.07, 0.15, 0.03), 0.8), bc, Vector3(0.05, 0.07, 0.37), Vector3(0, 0, 20))
	var rng2: RandomNumberGenerator = RandomNumberGenerator.new()
	rng2.seed = hash(look["bandana"])
	if look["bandana"] == "skull":
		_p(rig.head, MK.blob(Vector3(0.11, 0.1, 0.02), 0.8), band["dots"], Vector3(0, 0.15, -0.35))
		for s in [-1, 1]:
			_p(rig.head, MK.sphere(0.016, -1, 8), bc.darkened(0.5), Vector3(0.024 * s, 0.16, -0.362))
	else:
		for k in 6:
			var a := rng2.randf_range(-0.9, 0.9)
			_p(rig.head, MK.blob(Vector3(0.05, 0.035, 0.012), 0.6), band["dots"], Vector3(sin(a) * 0.33, rng2.randf_range(0.04, 0.22), -cos(a) * 0.345), Vector3(0, rad_to_deg(-a), rng2.randf_range(0, 90)))
	_build_hat(rig, hat)
	_build_glasses(rig, gl)

static func _build_hat(rig: ModelRig, hat: Dictionary) -> void:
	var c: Color = hat["color"]
	var b: Color = hat["band"]
	var hp: Node3D = MK.pivot(rig.head, Vector3(0, 0.6, 0.01), "Hat")
	hp.rotation_degrees = Vector3(-8, 0, 0)
	hp.scale = Vector3.ONE * 1.16
	match hat["style"]:
		"pith", "pith_goggles":
			_p(hp, MK.blob(Vector3(0.66, 0.44, 0.68), 0.85), c, Vector3(0, 0.08, 0))
			_p(hp, MK.blob(Vector3(1.04, 0.07, 1.08), 0.35), c.darkened(0.06), Vector3(0, -0.06, 0))
			_p(hp, MK.blob(Vector3(0.67, 0.08, 0.69), 0.4), b, Vector3(0, 0.0, 0))
			_p(hp, MK.blob(Vector3(0.11, 0.08, 0.03), 0.4), Color("c9a95b"), Vector3(0, 0.0, -0.345))
			_p(hp, MK.blob(Vector3(0.08, 0.05, 0.08), 0.8), c.darkened(0.1), Vector3(0, 0.3, 0))
			if hat["style"] == "pith_goggles":
				for s in [-1, 1]:
					_p(hp, MK.blob(Vector3(0.16, 0.13, 0.08), 0.7), Color("2a2a2e"), Vector3(0.1 * s, 0.13, -0.3), Vector3(-25, 0, 0))
					MK.part(hp, MK.blob(Vector3(0.11, 0.09, 0.05), 0.8), Color("7fb5d0"), Vector3(0.1 * s, 0.13, -0.335), Vector3(-25, 0, 0), Vector3.ONE, "glass")
		"ranger":
			_p(hp, MK.blob(Vector3(0.56, 0.36, 0.6), 0.6), c, Vector3(0, 0.12, 0))
			_p(hp, MK.blob(Vector3(0.1, 0.12, 0.5), 0.7), c.darkened(0.18), Vector3(0, 0.27, 0))
			_p(hp, MK.blob(Vector3(1.12, 0.06, 1.12), 0.3), c.darkened(0.05), Vector3(0, -0.04, 0))
			_p(hp, MK.blob(Vector3(0.58, 0.08, 0.62), 0.4), b, Vector3(0, 0.0, 0))
		"bucket":
			_p(hp, MK.blob(Vector3(0.6, 0.34, 0.62), 0.65), c, Vector3(0, 0.1, 0))
			_p(hp, MK.cyl(0.33, 0.48, 0.12, 24), c.darkened(0.08), Vector3(0, -0.06, 0))
			_p(hp, MK.blob(Vector3(0.63, 0.06, 0.65), 0.4), b, Vector3(0, 0.0, 0))
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.seed = 11
			for k in 8:
				var a := rng.randf() * TAU
				_p(hp, MK.blob(Vector3(0.12, 0.08, 0.04), 0.8), b, Vector3(cos(a) * 0.29, rng.randf_range(0.04, 0.2), sin(a) * 0.3), Vector3(0, rad_to_deg(-a) + 90, 0))
		"cap":
			_p(hp, MK.blob(Vector3(0.64, 0.36, 0.64), 0.8), c, Vector3(0, 0.02, 0.02))
			_p(hp, MK.blob(Vector3(0.62, 0.3, 0.32), 0.8), b, Vector3(0, 0.0, 0.17))
			_p(hp, MK.blob(Vector3(0.46, 0.04, 0.28), 0.5), c, Vector3(0, -0.12, -0.38), Vector3(-6, 0, 0))
			_p(hp, MK.prism(Vector3(0.14, 0.16, 0.02)), Color("3f7d3a"), Vector3(0, 0.08, -0.31), Vector3(-25, 0, 0))

static func _build_glasses(rig: ModelRig, gl: Dictionary) -> void:
	if gl["style"] == "none":
		return
	var c: Color = gl["color"]
	for s in [-1, 1]:
		if gl["style"] == "round":
			MK.part(rig.head, MK.torus(0.075, 0.1), c, Vector3(0.11 * s, 0.37, -0.345), Vector3(90, 0, 0), Vector3.ONE, "toy")
		else:
			_p(rig.head, MK.blob(Vector3(0.2, 0.12, 0.03), 0.5), c, Vector3(0.105 * s, 0.37, -0.345))
	_p(rig.head, MK.blob(Vector3(0.06, 0.025, 0.025), 0.6), c, Vector3(0, 0.38, -0.345))
