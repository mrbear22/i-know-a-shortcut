class_name Decor extends RefCounted
## Procedural prop library. Vegetation types return vertex-coloured ArrayMeshes that
## MapBuilder instances through MultiMesh; structures return ready Node3D (with collision).
## New biome = add builders here + reference their type names in BiomeDB.

const LEAF := [Color("3f8a35"), Color("4e9c3a"), Color("5daf41"), Color("468f2f")]
const TRUNK := Color("7a5236")

## Collision hint per decor type: [radius, height] for trunks/rocks (scaled by instance scale).
const COLLIDE := {"tree_big": [0.55, 6.0], "palm": [0.3, 5.0], "tree_small": [0.28, 3.0], "fruit_tree": [0.35, 3.5], "rock": [0.9, 1.2], "log": [0.45, 0.9]}

static func rigid(c: Color) -> Color:
	return Color(c.r, c.g, c.b, 0.0)

static func leafc(rng: RandomNumberGenerator, light := 0.0) -> Color:
	var c: Color = LEAF[rng.randi() % LEAF.size()]
	return c.lightened(light)

static func build(type: String, rng: RandomNumberGenerator) -> ArrayMesh:
	match type:
		"tree_big": return tree_big(rng)
		"palm": return palm(rng)
		"tree_small": return tree_small(rng, false)
		"fruit_tree": return tree_small(rng, true)
		"bush": return bush(rng)
		"fern": return fern(rng)
		"flower": return flower(rng)
		"rock": return rock(rng)
		"log": return log_mesh(rng)
	return bush(rng)

static func sway_of(type: String) -> float:
	match type:
		"tree_big": return 0.12
		"palm": return 0.18
		"tree_small", "fruit_tree": return 0.1
		"bush": return 0.06
		"fern", "flower": return 0.12
	return 0.0

# ------------------------------------------------------------------ vegetation
static func _trunk(st: SurfaceTool, rng: RandomNumberGenerator, h: float, r0: float, r1: float, segs: int, col: Color, bend := 0.15) -> Transform3D:
	var xf := Transform3D()
	var dir := rng.randf() * TAU
	for i in segs:
		var t0 := float(i) / segs
		var t1 := float(i + 1) / segs
		var ra := lerpf(r0, r1, t0)
		var rb := lerpf(r0, r1, t1)
		var sh := h / segs
		MK.st_cyl(st, xf, ra, rb, sh, rigid(col.darkened(0.08 * (i % 2))), 9, rigid(col), false)
		xf = xf.translated_local(Vector3(0, sh, 0))
		xf.basis = xf.basis.rotated(Vector3(cos(dir), 0, sin(dir)), rng.randf_range(-bend, bend))
	return xf

static func tree_big(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var h := rng.randf_range(8.5, 12.0)
	var top := _trunk(st, rng, h, 0.62, 0.32, 4, TRUNK, 0.08)
	for k in 5:  # buttress roots
		var a := TAU * k / 5.0 + rng.randf() * 0.4
		var b := Basis(Vector3(-sin(a), 0, cos(a)), 0.9)
		MK.st_cyl(st, Transform3D(b, Vector3(cos(a) * 0.35, 0, sin(a) * 0.35)), 0.28, 0.04, 1.7, rigid(TRUNK.darkened(0.1)), 5, rigid(TRUNK), false)
	for k in 3:  # branches
		var a := rng.randf() * TAU
		var b := Basis(Vector3(-sin(a), 0, cos(a)), rng.randf_range(0.7, 1.0))
		var o := top.origin - Vector3(0, rng.randf_range(0.5, 1.8), 0)
		MK.st_cyl(st, Transform3D(b, o), 0.18, 0.08, 2.8, rigid(TRUNK), 6, rigid(TRUNK), false)
	var c := top.origin + Vector3(0, 0.6, 0)
	var n := rng.randi_range(6, 8)
	for k in n:
		var a := TAU * k / n + rng.randf() * 0.5
		var rr := rng.randf_range(1.6, 2.8) if k > 0 else 0.0
		var p := c + Vector3(cos(a) * rr, rng.randf_range(-0.3, 0.9), sin(a) * rr)
		var r := Vector3(rng.randf_range(2.0, 2.8), rng.randf_range(0.9, 1.3), rng.randf_range(2.0, 2.8))
		var lc := leafc(rng, 0.12)
		MK.st_ellipsoid(st, Transform3D(Basis(), p), r, lc.lightened(0.1), lc.darkened(0.35), 11, 6, 0.08, rng)
	for k in rng.randi_range(2, 4):  # hanging vines
		var a := rng.randf() * TAU
		var p := c + Vector3(cos(a) * 2.6, -0.4, sin(a) * 2.6)
		var l := rng.randf_range(2.5, 5.0)
		MK.st_cyl(st, Transform3D(Basis(Vector3.RIGHT, PI), p), 0.05, 0.04, l, Color(0.3, 0.5, 0.2, 1.0), 4, Color(0.35, 0.6, 0.25, 1.0), false)
	return MK.commit(st, MK.vc_mat(sway_of("tree_big")))

static func palm(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var h := rng.randf_range(5.5, 8.5)
	var segs := 7
	var lean := rng.randf_range(0.05, 0.12)
	var dir := rng.randf() * TAU
	var axis := Vector3(cos(dir), 0, sin(dir))
	var xf := Transform3D()
	for i in segs:
		var sh := h / segs
		var col := Color("9a7650") if i % 2 == 0 else Color("7d5a3a")
		MK.st_cyl(st, xf, lerpf(0.3, 0.2, float(i) / segs) + 0.04, lerpf(0.3, 0.2, float(i + 1) / segs), sh, rigid(col), 8, rigid(col.lightened(0.1)), false)
		xf = xf.translated_local(Vector3(0, sh, 0))
		xf.basis = xf.basis.rotated(axis, lean * (0.6 + float(i) / segs))
	var top := xf.origin
	var nf := rng.randi_range(8, 10)
	for k in nf:
		var yaw := TAU * k / nf + rng.randf() * 0.3
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.55, -0.15), yaw, 0))
		var lc := Color("4f9a35").lerp(Color("3d7f2b"), rng.randf())
		MK.st_frond(st, Transform3D(b, top), rng.randf_range(2.8, 3.8), rng.randf_range(0.45, 0.6), rng.randf_range(0.9, 1.2), lc, Color("8cc84f"), 7, 0.55)
	for k in 3:
		var a := TAU * k / 3.0
		MK.st_ellipsoid(st, Transform3D(Basis(), top + Vector3(cos(a) * 0.25, -0.2, sin(a) * 0.25)), Vector3.ONE * 0.2, rigid(Color("6b4a2a")), rigid(Color("4a3220")), 7, 5)
	return MK.commit(st, MK.vc_mat(sway_of("palm")))

static func tree_small(rng: RandomNumberGenerator, fruit: bool) -> ArrayMesh:
	var st := MK.begin()
	var h := rng.randf_range(3.5, 5.5)
	var top := _trunk(st, rng, h, 0.3, 0.16, 3, TRUNK.lightened(0.05), 0.15)
	var n := rng.randi_range(3, 4)
	var lc := leafc(rng, 0.15 if fruit else 0.05)
	var blobs := []
	for k in n:
		var a := TAU * k / n + rng.randf()
		var p := top.origin + Vector3(cos(a) * 0.9, rng.randf_range(0.1, 0.8), sin(a) * 0.9) * (0.0 if k == 0 else 1.0) + Vector3(0, 0.4, 0)
		var r := Vector3(1.0, 0.75, 1.0) * rng.randf_range(1.2, 1.7)
		MK.st_ellipsoid(st, Transform3D(Basis(), p), r, lc.lightened(0.08), lc.darkened(0.3), 10, 6, 0.07, rng)
		blobs.append([p, r])
	if fruit:
		for k in 14:
			var bl = blobs[rng.randi() % blobs.size()]
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
			var p: Vector3 = bl[0] + dir * bl[1] * 0.95
			var fc := Color("f39a2b") if rng.randf() < 0.6 else Color("f2d03b")
			MK.st_ellipsoid(st, Transform3D(Basis(), p), Vector3(0.17, 0.2, 0.17), Color(fc.r, fc.g, fc.b, 1.0), fc.darkened(0.25), 7, 5)
	return MK.commit(st, MK.vc_mat(sway_of("fruit_tree" if fruit else "tree_small")))

static func bush(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var n := rng.randi_range(3, 5)
	var lc := leafc(rng, -0.05)
	for k in n:
		var a := TAU * k / n + rng.randf()
		var d := 0.0 if k == 0 else rng.randf_range(0.4, 0.8)
		var r := Vector3.ONE * rng.randf_range(0.55, 0.95)
		r.y *= 0.8
		var p := Vector3(cos(a) * d, r.y * 0.7, sin(a) * d)
		var c := Color(lc.r, lc.g, lc.b, 0.6)
		MK.st_ellipsoid(st, Transform3D(Basis(), p), r, c.lightened(0.05), lc.darkened(0.35), 9, 5, 0.1, rng)
	return MK.commit(st, MK.vc_mat(sway_of("bush")))

static func fern(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var broad := rng.randf() < 0.35
	var n := rng.randi_range(5, 7) if broad else rng.randi_range(7, 10)
	for k in n:
		var yaw := TAU * k / n + rng.randf() * 0.4
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.9, -0.5), yaw, 0))
		var lc := Color("4caa3c").lerp(Color("2f7d2c"), rng.randf())
		if broad:
			MK.st_frond(st, Transform3D(b, Vector3.ZERO), rng.randf_range(1.1, 1.6), rng.randf_range(0.35, 0.5), 0.9, lc.darkened(0.1), lc.lightened(0.15), 5, 0.6)
		else:
			MK.st_frond(st, Transform3D(b, Vector3.ZERO), rng.randf_range(0.9, 1.5), rng.randf_range(0.14, 0.2), 1.1, lc, Color("7cc24a"), 6, 0.7)
	return MK.commit(st, MK.vc_mat(sway_of("fern")))

static func flower(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	for k in 5:
		var b := Basis.from_euler(Vector3(-0.6, TAU * k / 5.0 + rng.randf() * 0.3, 0))
		MK.st_frond(st, Transform3D(b, Vector3.ZERO), 0.8, 0.22, 1.0, Color("3f8f34"), Color("6fbf4a"), 4, 0.6)
	var heads := rng.randi_range(1, 2)
	var pc: Color = [Color("e8402e"), Color("f06a2a"), Color("d93a5a")][rng.randi() % 3]
	for hh in heads:
		var base := Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.45, 0.7), rng.randf_range(-0.2, 0.2))
		MK.st_cyl(st, Transform3D(), 0.025, 0.02, base.y, Color(0.3, 0.55, 0.2, 0.5), 4, Color(0.3, 0.55, 0.2, 1.0), false)
		for p in 5:
			var a := TAU * p / 5.0
			var b := Basis.from_euler(Vector3(0.0, a, 0.5))
			var c := Color(pc.r, pc.g, pc.b, 1.0)
			MK.st_ellipsoid(st, Transform3D(b, base + Vector3(cos(a) * 0.14, 0.03, sin(a) * 0.14)), Vector3(0.14, 0.03, 0.08), c.lightened(0.1), c.darkened(0.2), 7, 4)
		MK.st_ellipsoid(st, Transform3D(Basis(), base + Vector3(0, 0.05, 0)), Vector3.ONE * 0.06, Color(0.98, 0.85, 0.2, 1.0), Color(0.9, 0.6, 0.1, 1.0), 6, 4)
	return MK.commit(st, MK.vc_mat(sway_of("flower")))

static func rock(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var r := Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.2))
	var top := Color("8f9a6a").lerp(Color("9c968a"), rng.randf_range(0.3, 0.8))
	MK.st_ellipsoid(st, Transform3D(Basis(), Vector3(0, r.y * 0.45, 0)), r, rigid(top), rigid(Color("857b6e")), 9, 6, 0.18, rng)
	if rng.randf() < 0.5:
		var r2 := r * 0.55
		MK.st_ellipsoid(st, Transform3D(Basis(), Vector3(r.x * 0.8, r2.y * 0.4, 0.2)), r2, rigid(top), rigid(Color("7d7468")), 8, 5, 0.2, rng)
	return MK.commit(st, MK.vc_mat(0.0))

static func log_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := MK.begin()
	var l := rng.randf_range(3.0, 4.5)
	var b := Basis(Vector3.FORWARD, PI / 2)
	MK.st_cyl(st, Transform3D(b, Vector3(l * 0.5, 0.4, 0)), 0.42, 0.38, l, rigid(Color("6e4a2f")), 9, rigid(Color("7a5538")), true)
	MK.st_ellipsoid(st, Transform3D(Basis(), Vector3(rng.randf_range(-0.8, 0.8), 0.78, 0)), Vector3(0.9, 0.12, 0.35), rigid(Color("5e9a3a")), rigid(Color("4a7a2e")), 8, 4)
	MK.st_cyl(st, Transform3D(Basis(Vector3.RIGHT, 0.9), Vector3(0.4, 0.6, 0.2)), 0.1, 0.05, 0.8, rigid(Color("6e4a2f")), 5, rigid(Color("6e4a2f")), true)
	return MK.commit(st, MK.vc_mat(0.0))

# ------------------------------------------------------------------ structures
static func _body(root: Node3D) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	root.add_child(b)
	return b

static func _col_box(body: StaticBody3D, xf: Transform3D, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf
	body.add_child(cs)

static func _solid_box(st: SurfaceTool, body: StaticBody3D, xf: Transform3D, size: Vector3, col: Color) -> void:
	MK.st_box(st, xf, size, rigid(col))
	if body:
		_col_box(body, xf, size)

static func _finish(root: Node3D, st: SurfaceTool) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MK.commit(st, MK.vc_mat(0.0, false))
	root.add_child(mi)
	return root

const WOOD := Color("9a6a40")
const WOOD_D := Color("6e4a2c")
const STONE := Color("9d9686")
const STONE_D := Color("7d776a")
const MOSS := Color("6f9a45")

## Base camp with jeep, radio mast, notice board, crates and the paw flag.
static func camp(rng: RandomNumberGenerator, with_collision := true) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	var body := _body(root) if with_collision else null
	# jeep (extraction point)
	var jx := Transform3D(Basis(), Vector3(4.5, 0, 1.5))
	var olive := Color("6e7a45")
	_solid_box(st, body, jx.translated_local(Vector3(0, 0.95, 0)), Vector3(1.9, 0.9, 3.8), olive)
	MK.st_box(st, jx.translated_local(Vector3(0, 1.5, -0.4)), Vector3(1.85, 0.12, 1.0), rigid(olive.darkened(0.2)))
	MK.st_box(st, jx.translated_local(Vector3(0, 1.85, -0.85)), Vector3(1.8, 0.7, 0.08), rigid(Color("b8d8e8")))
	for sx in [-0.85, 0.85]:
		MK.st_box(st, jx.translated_local(Vector3(sx, 2.0, 0.4)), Vector3(0.08, 1.0, 0.08), rigid(Color("3a3a3a")))
	MK.st_box(st, jx.translated_local(Vector3(0, 2.5, 0.4)), Vector3(1.8, 0.08, 0.08), rigid(Color("3a3a3a")))
	for w in [Vector3(-0.95, 0.45, 1.2), Vector3(0.95, 0.45, 1.2), Vector3(-0.95, 0.45, -1.2), Vector3(0.95, 0.45, -1.2)]:
		MK.st_cyl(st, jx * Transform3D(Basis(Vector3.FORWARD, PI / 2), w + Vector3(0.2, 0, 0)), 0.45, 0.45, 0.4, rigid(Color("252525")), 12, rigid(Color("3a3a3a")), true)
	MK.st_cyl(st, jx * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(0, 1.0, 2.0)), 0.42, 0.42, 0.25, rigid(Color("252525")), 12, rigid(Color("3a3a3a")), true)
	MK.st_box(st, jx.translated_local(Vector3(0, 1.45, 1.1)), Vector3(1.6, 0.35, 1.2), rigid(Color("8a6a3a")))
	# wooden watch platform with orange roof
	var px := Transform3D(Basis(), Vector3(-5.5, 0, -3.5))
	for c in [Vector3(-1.5, 0, -1.5), Vector3(1.5, 0, -1.5), Vector3(-1.5, 0, 1.5), Vector3(1.5, 0, 1.5)]:
		_solid_box(st, body, px.translated_local(c + Vector3(0, 2.2, 0)), Vector3(0.3, 4.4, 0.3), WOOD_D)
	_solid_box(st, body, px.translated_local(Vector3(0, 2.4, 0)), Vector3(3.6, 0.2, 3.6), WOOD)
	for c in [Vector3(0, 2.9, -1.7), Vector3(0, 2.9, 1.7)]:
		MK.st_box(st, px.translated_local(c), Vector3(3.4, 0.12, 0.12), rigid(WOOD_D))
	MK.st_box(st, px.translated_local(Vector3(0, 4.5, 0)), Vector3(4.2, 0.18, 4.2), rigid(Color("d9532b")))
	MK.st_box(st, px.translated_local(Vector3(0, 4.68, 0)), Vector3(3.2, 0.18, 3.2), rigid(Color("c0461f")))
	# satellite dish
	MK.st_cyl(st, px.translated_local(Vector3(1.0, 4.6, 1.0)), 0.06, 0.06, 1.4, rigid(Color("777777")), 6)
	MK.st_ellipsoid(st, Transform3D(Basis(Vector3.RIGHT, -0.9), px.origin + Vector3(1.0, 6.1, 1.0)), Vector3(0.8, 0.18, 0.8), rigid(Color("e0e0dc")), rigid(Color("b0b0aa")), 12, 5)
	# notice board with map and notes
	var bx := Transform3D(Basis(Vector3.UP, 0.3), Vector3(-1.5, 0, -6.0))
	_solid_box(st, body, bx.translated_local(Vector3(0, 1.4, 0)), Vector3(2.8, 1.8, 0.15), WOOD)
	for sx in [-1.45, 1.45]:
		MK.st_box(st, bx.translated_local(Vector3(sx, 1.0, 0)), Vector3(0.18, 2.6, 0.2), rigid(WOOD_D))
	MK.st_box(st, bx.translated_local(Vector3(0.3, 1.45, 0.09)), Vector3(1.1, 0.8, 0.02), rigid(Color("e6d6a0")))
	MK.st_box(st, bx.translated_local(Vector3(0.2, 1.5, 0.1)), Vector3(0.6, 0.45, 0.02), rigid(Color("6aa84f")))
	for k in 4:
		MK.st_box(st, bx.translated_local(Vector3(-0.9 + (k % 2) * 0.45, 1.75 - (k / 2) * 0.6, 0.1)), Vector3(0.35, 0.45, 0.02), rigid(Color("f4f0e6")))
	# radio table (interactable is added by Expedition at this spot)
	_solid_box(st, body, Transform3D(Basis(), Vector3(0.5, 0.45, -3.0)), Vector3(1.6, 0.9, 0.9), WOOD)
	MK.st_box(st, Transform3D(Basis(), Vector3(0.5, 1.1, -3.0)), Vector3(0.7, 0.4, 0.45), rigid(Color("4a4f3a")))
	MK.st_box(st, Transform3D(Basis(), Vector3(0.6, 1.15, -2.76)), Vector3(0.4, 0.15, 0.02), rigid(Color("e8c040")))
	MK.st_cyl(st, Transform3D(Basis(), Vector3(0.75, 1.3, -3.1)), 0.02, 0.01, 1.2, rigid(Color("222222")), 4)
	# crates
	for k in 5:
		var cp := Vector3(rng.randf_range(-3.0, 2.5), 0, rng.randf_range(2.5, 5.0))
		var s := rng.randf_range(0.7, 1.0)
		var cx := Transform3D(Basis(Vector3.UP, rng.randf() * 0.6), cp + Vector3(0, s * 0.5, 0))
		_solid_box(st, body, cx, Vector3.ONE * s, Color("b07a45"))
		MK.st_box(st, cx, Vector3(s * 1.02, s * 0.15, s * 1.02), rigid(Color("7a5230")))
	# flag with paw
	MK.st_cyl(st, Transform3D(Basis(), Vector3(-2.5, 0, -7.0)), 0.07, 0.06, 5.0, rigid(WOOD_D), 6)
	MK.st_box(st, Transform3D(Basis(), Vector3(-1.75, 4.3, -7.0)), Vector3(1.5, 1.0, 0.05), rigid(Color("e8792e")))
	for p in [Vector3(-1.75, 4.15, -6.97), Vector3(-2.05, 4.5, -6.97), Vector3(-1.75, 4.6, -6.97), Vector3(-1.45, 4.5, -6.97)]:
		MK.st_ellipsoid(st, Transform3D(Basis(), p), Vector3(0.14 if p.y < 4.2 else 0.08, 0.13 if p.y < 4.2 else 0.09, 0.02), rigid(Color("f4f0e6")), rigid(Color("f4f0e6")), 8, 4)
	# lanterns
	for lp in [Vector3(2.0, 0, -5.0), Vector3(-4.0, 0, 3.0)]:
		MK.st_box(st, Transform3D(Basis(), lp + Vector3(0, 0.6, 0)), Vector3(0.6, 1.2, 0.6), rigid(Color("8a5a35")))
		var lamp := MeshInstance3D.new()
		lamp.mesh = MK.box(Vector3(0.22, 0.3, 0.22))
		lamp.material_override = MK.mat(Color("ffd27a"), 0.5, "glow")
		lamp.position = lp + Vector3(0, 1.38, 0)
		root.add_child(lamp)
	return _finish(root, st)

## Stepped jungle temple with a stone face on top. Front stairs face local +Z.
static func ruins(rng: RandomNumberGenerator, with_collision := true) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	var body := _body(root) if with_collision else null
	var tiers := 4
	var th := 1.5
	for i in tiers:
		var s := 13.0 - i * 2.8
		var c := STONE.lerp(STONE_D, rng.randf() * 0.5)
		_solid_box(st, body, Transform3D(Basis(), Vector3(0, th * i + th * 0.5, 0)), Vector3(s, th, s), c)
		MK.st_box(st, Transform3D(Basis(), Vector3(0, th * (i + 1) + 0.04, 0)), Vector3(s - 0.2, 0.1, s - 0.2), rigid(MOSS.darkened(rng.randf() * 0.2)))
	# stairs (visual steps + one ramp collider)
	var steps := 12
	for k in steps:
		var y := (k + 0.5) * (th * tiers / steps)
		var z := 6.5 + 4.5 - k * (4.5 / steps) * 2.0
		MK.st_box(st, Transform3D(Basis(), Vector3(0, y * 0.5, z - 3.2)), Vector3(2.6, y, 0.8), rigid(STONE.lightened(0.05)))
	if body:
		var blen := sqrt(pow(th * tiers, 2) + pow(9.0, 2))
		var ang := atan2(th * tiers, 9.0)
		_col_box(body, Transform3D(Basis(Vector3.RIGHT, ang), Vector3(0, th * tiers * 0.5 - 0.15, 6.5 + 1.0 - 3.2)), Vector3(2.6, 0.3, blen))
	# shrine with face
	var top := th * tiers
	_solid_box(st, body, Transform3D(Basis(), Vector3(0, top + 1.5, -0.8)), Vector3(3.2, 3.0, 2.4), STONE_D)
	MK.st_box(st, Transform3D(Basis(), Vector3(-0.7, top + 2.1, 0.42)), Vector3(0.7, 0.35, 0.1), rigid(Color("4a453c")))
	MK.st_box(st, Transform3D(Basis(), Vector3(0.7, top + 2.1, 0.42)), Vector3(0.7, 0.35, 0.1), rigid(Color("4a453c")))
	MK.st_box(st, Transform3D(Basis(), Vector3(0, top + 1.6, 0.48)), Vector3(0.45, 0.8, 0.25), rigid(STONE))
	MK.st_box(st, Transform3D(Basis(), Vector3(0, top + 0.85, 0.42)), Vector3(1.4, 0.3, 0.1), rigid(Color("4a453c")))
	MK.st_box(st, Transform3D(Basis(), Vector3(0, top + 3.15, -0.8)), Vector3(3.6, 0.3, 2.8), rigid(STONE.lightened(0.05)))
	for k in 6:  # vines and moss blobs
		var a := rng.randf() * TAU
		var p := Vector3(cos(a) * rng.randf_range(3, 6), rng.randf_range(1, top), sin(a) * rng.randf_range(3, 6))
		MK.st_ellipsoid(st, Transform3D(Basis(), p), Vector3(0.8, 0.4, 0.8), rigid(MOSS), rigid(MOSS.darkened(0.3)), 8, 4)
	for k in 5:  # fallen pillars
		var a := rng.randf() * TAU
		var p := Vector3(cos(a) * rng.randf_range(8.5, 11.0), 0, sin(a) * rng.randf_range(8.5, 11.0))
		var tall := rng.randf() < 0.5
		if tall:
			_solid_box(st, body, Transform3D(Basis(Vector3.UP, rng.randf()), p + Vector3(0, 1.3, 0)), Vector3(0.9, 2.6, 0.9), STONE)
		else:
			_solid_box(st, body, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p + Vector3(0, 0.4, 0)), Vector3(2.4, 0.8, 0.8), STONE_D)
	return _finish(root, st)

## Wooden lookout tower with a walkable ramp (ramp extends along local +Z).
static func tower(_rng: RandomNumberGenerator, with_collision := true) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	var body := _body(root) if with_collision else null
	var h := 5.5
	for c in [Vector3(-1.6, 0, -1.6), Vector3(1.6, 0, -1.6), Vector3(-1.6, 0, 1.6), Vector3(1.6, 0, 1.6)]:
		_solid_box(st, body, Transform3D(Basis(), c + Vector3(0, (h + 2.5) * 0.5, 0)), Vector3(0.3, h + 2.5, 0.3), WOOD_D)
	for y in [1.5, 3.5]:
		MK.st_box(st, Transform3D(Basis(), Vector3(0, y, -1.6)), Vector3(3.2, 0.15, 0.15), rigid(WOOD_D))
		MK.st_box(st, Transform3D(Basis(), Vector3(-1.6, y, 0)), Vector3(0.15, 0.15, 3.2), rigid(WOOD_D))
	_solid_box(st, body, Transform3D(Basis(), Vector3(0, h, 0)), Vector3(3.8, 0.25, 3.8), WOOD)
	for s in [Vector3(0, h + 0.8, -1.8), Vector3(-1.8, h + 0.8, 0), Vector3(1.8, h + 0.8, 0)]:
		var sz := Vector3(3.6, 0.12, 0.12) if s.x == 0 else Vector3(0.12, 0.12, 3.6)
		_solid_box(st, body, Transform3D(Basis(), s), sz + Vector3(0, 0.9, 0) * 0.0, WOOD_D)
	MK.st_box(st, Transform3D(Basis(), Vector3(0, h + 2.6, 0)), Vector3(4.4, 0.2, 4.4), rigid(Color("b8913a")))
	# ramp
	var rl := 11.5
	var ang := asin(h / rl)
	var rxf := Transform3D(Basis(Vector3.RIGHT, ang), Vector3(1.1, h * 0.5, 1.9 + cos(ang) * rl * 0.5))
	_solid_box(st, body, rxf, Vector3(1.4, 0.18, rl), WOOD)
	for k in 10:
		MK.st_box(st, rxf.translated_local(Vector3(0, 0.1, -rl * 0.5 + (k + 0.5) * rl / 10.0)), Vector3(1.45, 0.06, 0.12), rigid(WOOD_D))
	return _finish(root, st)

## Rope bridge between a and b (world points, same height ideally).
static func bridge(a: Vector3, b: Vector3, with_collision := true) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	var body := _body(root) if with_collision else null
	var d := b - a
	var flat := Vector3(d.x, 0, d.z)
	var blen := flat.length()
	var yaw := atan2(flat.x, flat.z)
	var basis := Basis(Vector3.UP, yaw)
	var n := maxi(4, int(blen / 0.55))
	var prev := Vector3.ZERO
	for k in n + 1:
		var t := float(k) / n
		var p := a.lerp(b, t) + Vector3(0, -sin(t * PI) * 0.35, 0)
		if k < n:
			MK.st_box(st, Transform3D(basis, p + Vector3(0, -0.05, 0)), Vector3(1.6, 0.08, 0.42), rigid(WOOD.lerp(WOOD_D, float(k % 3) / 3.0)))
		if k > 0 and body:
			var mid := (prev + p) * 0.5
			var seg := p - prev
			var cb := Basis.looking_at(seg.normalized(), Vector3.UP)
			_col_box(body, Transform3D(cb, mid + Vector3(0, -0.12, 0)), Vector3(1.7, 0.2, seg.length() + 0.05))
		for side in [-0.85, 0.85]:
			var rp := p + basis * Vector3(side, 0.9, 0)
			if k % 3 == 0:
				MK.st_cyl(st, Transform3D(basis, p + basis * Vector3(side, -0.1, 0)), 0.05, 0.05, 1.0, rigid(WOOD_D), 4)
			if k > 0:
				var pp := prev + basis * Vector3(side, 0.9, 0)
				var sb := Basis.looking_at((rp - pp).normalized(), Vector3.UP) * Basis(Vector3.RIGHT, -PI / 2)
				MK.st_cyl(st, Transform3D(sb, pp), 0.03, 0.03, (rp - pp).length(), rigid(Color("c8b07a")), 4)
		prev = p
	for e in [a, b]:
		for side in [-0.95, 0.95]:
			var pp: Vector3 = e + basis * Vector3(side, -0.5, 0)
			_solid_box(st, body, Transform3D(basis, pp + Vector3(0, 1.0, 0)), Vector3(0.25, 2.0, 0.25), WOOD_D)
	return _finish(root, st)

static func nest(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	for k in 22:
		var a := TAU * k / 22.0
		var b := Basis(Vector3.UP, a + PI / 2) * Basis(Vector3.FORWARD, PI / 2 + rng.randf_range(-0.3, 0.3))
		MK.st_cyl(st, Transform3D(b, Vector3(cos(a) * 0.9, 0.15, sin(a) * 0.9)), 0.07, 0.05, 1.0, rigid(Color("8a6a3a").darkened(rng.randf() * 0.3)), 4)
	MK.st_ellipsoid(st, Transform3D(Basis(), Vector3(0, 0.02, 0)), Vector3(0.9, 0.1, 0.9), rigid(Color("6e5634")), rigid(Color("5a4428")), 10, 4)
	for k in 3:
		var a := TAU * k / 3.0
		MK.st_ellipsoid(st, Transform3D(Basis(Vector3.FORWARD, 1.2), Vector3(cos(a) * 0.28, 0.2, sin(a) * 0.28)), Vector3(0.14, 0.2, 0.14), rigid(Color("6fa35a")), rigid(Color("4d7d3c")), 8, 5)
	return _finish(root, st)

static func crash_site(rng: RandomNumberGenerator, with_collision := true) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	var body := _body(root) if with_collision else null
	# collapsed tent
	MK.st_box(st, Transform3D(Basis(Vector3.FORWARD, 0.5), Vector3(-1.5, 0.6, 0)), Vector3(3.0, 0.08, 2.4), rigid(Color("c89a48")))
	MK.st_box(st, Transform3D(Basis(Vector3.FORWARD, -0.2), Vector3(0.4, 0.3, 0.2)), Vector3(1.6, 0.08, 2.2), rigid(Color("b88a3a")))
	for k in 4:
		var p := Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
		var s := rng.randf_range(0.5, 0.8)
		_solid_box(st, body, Transform3D(Basis.from_euler(Vector3(rng.randf() * 0.6, rng.randf() * TAU, rng.randf() * 0.6)), p + Vector3(0, s * 0.4, 0)), Vector3.ONE * s, Color("a8743f"))
	for k in 8:
		MK.st_box(st, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-3, 3), 0.03, rng.randf_range(-3, 3))), Vector3(0.3, 0.02, 0.4), rigid(Color("f4f0e6")))
	# warning sign
	MK.st_box(st, Transform3D(Basis(), Vector3(2.5, 0.8, -2.0)), Vector3(0.1, 1.6, 0.1), rigid(WOOD_D))
	MK.st_box(st, Transform3D(Basis(Vector3.FORWARD, 0.15), Vector3(2.5, 1.55, -1.94)), Vector3(0.9, 0.6, 0.06), rigid(Color("f2c21b")))
	return _finish(root, st)

static func signpost(icon_dir := 1.0) -> Node3D:
	var root := Node3D.new()
	var st := MK.begin()
	MK.st_box(st, Transform3D(Basis(), Vector3(0, 0.9, 0)), Vector3(0.16, 1.8, 0.16), rigid(WOOD_D))
	MK.st_box(st, Transform3D(Basis(), Vector3(0.3 * icon_dir, 1.5, 0)), Vector3(1.0, 0.45, 0.1), rigid(WOOD))
	MK.st_box(st, Transform3D(Basis(), Vector3(0.2 * icon_dir, 1.5, 0.06)), Vector3(0.3, 0.2, 0.02), rigid(Color("f4f0e6")))
	MK.st_ellipsoid(st, Transform3D(Basis(), Vector3(0.2 * icon_dir, 1.5, 0.075)), Vector3(0.06, 0.06, 0.01), rigid(Color("6e4a2c")), rigid(Color("6e4a2c")), 8, 4)
	return _finish(root, st)
