class_name MK extends RefCounted
## Mesh kit: cached materials/primitives for animated models, and SurfaceTool builders
## (vertex coloured, explicit normals) for static decor merged into single meshes.
## Vertex colour alpha = wind sway weight (0 = rigid, 1 = leaf tip).

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}
static var _shaders: Dictionary = {}

# ------------------------------------------------------------------ materials
static func mat(c: Color, rough: float = 0.8, kind := "") -> Material:
	var key := "%s|%.2f|%s" % [c.to_html(), rough, kind]
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	match kind:
		"glow":
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 2.0
		"unshaded":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"glass":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.3
			m.roughness = 0.05
		"rim":
			m.rim_enabled = true
			m.rim = 0.35
			m.rim_tint = 0.6
		"twosided":
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"toy":
			m.roughness = 0.62
			m.rim_enabled = true
			m.rim = 0.12
			m.rim_tint = 0.9
	_mats[key] = m
	return m

static func shader(path: String) -> Shader:
	if not _shaders.has(path):
		_shaders[path] = load(path)
	return _shaders[path]

static func vc_mat(sway: float = 0.0, two_sided: bool = true) -> ShaderMaterial:
	var key := "vc|%.2f|%s" % [sway, two_sided]
	if _mats.has(key):
		return _mats[key]
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = shader("res://src/world/foliage.gdshader" if two_sided else "res://src/world/solid_vc.gdshader")
	m.set_shader_parameter("sway", sway)
	_mats[key] = m
	return m

# ------------------------------------------------------------------ primitive meshes (cached)
static func sphere(r: float, h: float = -1.0, seg: int = 16) -> SphereMesh:
	var key := "s%.3f_%.3f_%d" % [r, h, seg]
	if not _meshes.has(key):
		var m: SphereMesh = SphereMesh.new()
		m.radius = r
		m.height = (r * 2.0) if h < 0 else h
		m.radial_segments = seg
		m.rings = maxi(6, seg / 2)
		_meshes[key] = m
	return _meshes[key]

static func hemi(r: float) -> SphereMesh:
	var key := "hemi%.3f" % r
	if not _meshes.has(key):
		var m: SphereMesh = SphereMesh.new()
		m.radius = r
		m.height = r
		m.is_hemisphere = true
		m.radial_segments = 18
		m.rings = 8
		_meshes[key] = m
	return _meshes[key]

static func capsule(r: float, h: float) -> CapsuleMesh:
	var key := "c%.3f_%.3f" % [r, h]
	if not _meshes.has(key):
		var m: CapsuleMesh = CapsuleMesh.new()
		m.radius = r
		m.height = maxf(h, r * 2.0)
		m.radial_segments = 14
		m.rings = 6
		_meshes[key] = m
	return _meshes[key]

static func box(s: Vector3) -> BoxMesh:
	var key := "b%s" % s
	if not _meshes.has(key):
		var m: BoxMesh = BoxMesh.new()
		m.size = s
		_meshes[key] = m
	return _meshes[key]

static func cyl(top: float, bottom: float, h: float, seg: int = 14) -> CylinderMesh:
	var key := "y%.3f_%.3f_%.3f_%d" % [top, bottom, h, seg]
	if not _meshes.has(key):
		var m: CylinderMesh = CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		_meshes[key] = m
	return _meshes[key]

static func torus(inner: float, outer: float) -> TorusMesh:
	var key := "t%.3f_%.3f" % [inner, outer]
	if not _meshes.has(key):
		var m := TorusMesh.new()
		m.inner_radius = inner
		m.outer_radius = outer
		m.rings = 20
		m.ring_segments = 8
		_meshes[key] = m
	return _meshes[key]

static func prism(s: Vector3) -> PrismMesh:
	var key := "p%s" % s
	if not _meshes.has(key):
		var m := PrismMesh.new()
		m.size = s
		_meshes[key] = m
	return _meshes[key]

static func _spow(v: float, k: float) -> float:
	return signf(v) * pow(absf(v), k)

## Soft "vinyl toy" superellipsoid. e < 1 = boxier, e = 1 = ellipsoid. Analytic smooth normals.
static func blob(size: Vector3, e: float = 0.5, seg: int = 22, rings: int = 14) -> ArrayMesh:
	var key := "blob%s_%.2f_%d" % [size, e, seg]
	if _meshes.has(key):
		return _meshes[key]
	var st: SurfaceTool = begin()
	var h := size * 0.5
	var pts: Array = []
	var nrm: Array = []
	for i in rings + 1:
		var phi := -PI * 0.5 + PI * float(i) / rings
		var rp: Array = []
		var rn: Array = []
		for j in seg + 1:
			var th := -PI + TAU * float(j) / seg
			var cp: float = cos(phi)
			var sp: float = sin(phi)
			var ct: float = cos(th)
			var s2: float = sin(th)
			rp.append(Vector3(h.x * _spow(cp, e) * _spow(ct, e), h.y * _spow(sp, e), h.z * _spow(cp, e) * _spow(s2, e)))
			var n: Vector3 = Vector3(_spow(cp, 2.0 - e) * _spow(ct, 2.0 - e) / h.x, _spow(sp, 2.0 - e) / h.y, _spow(cp, 2.0 - e) * _spow(s2, 2.0 - e) / h.z)
			if n.length() < 0.0001:
				n = Vector3(0, signf(sp), 0)
			rn.append(n.normalized())
		pts.append(rp)
		nrm.append(rn)
	var w: Color = Color.WHITE
	for i in rings:
		for j in seg:
			var a: Vector3 = pts[i][j]
			var b: Vector3 = pts[i][j + 1]
			var c: Vector3 = pts[i + 1][j + 1]
			var d: Vector3 = pts[i + 1][j]
			if i > 0:
				tri(st, a, b, c, nrm[i][j], nrm[i][j + 1], nrm[i + 1][j + 1], w, w, w)
			if i < rings - 1:
				tri(st, a, c, d, nrm[i][j], nrm[i + 1][j + 1], nrm[i + 1][j], w, w, w)
	var m := st.commit()
	_meshes[key] = m
	return m

## Adds a coloured primitive part to parent and returns it.
static func part(parent: Node3D, mesh: Mesh, color: Color, pos := Vector3.ZERO, rot_deg := Vector3.ZERO, scl := Vector3.ONE, kind := "") -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(color, 0.8, kind)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	parent.add_child(mi)
	return mi

static func pivot(parent: Node3D, pos := Vector3.ZERO, pname := "") -> Node3D:
	var n: Node3D = Node3D.new()
	n.position = pos
	if pname != "":
		n.name = pname
	parent.add_child(n)
	return n

# ------------------------------------------------------------------ SurfaceTool builders
static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

static func commit(st: SurfaceTool, material: Material = null) -> ArrayMesh:
	var m := st.commit()
	if material and m.get_surface_count() > 0:
		m.surface_set_material(0, material)
	return m

## Triangle with per-vertex normals/colours; fixes winding to Godot's clockwise front faces.
static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var t := b; b = c; c = t
		var tn := nb; nb = nc; nc = tn
		var tc := cb; cb = cc; cc = tc
	st.set_color(ca); st.set_normal(na); st.add_vertex(a)
	st.set_color(cb); st.set_normal(nb); st.add_vertex(b)
	st.set_color(cc); st.set_normal(nc); st.add_vertex(c)

static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
	tri(st, a, b, c, n, n, n, col, col, col)
	tri(st, a, c, d, n, n, n, col, col, col)

static func st_box(st: SurfaceTool, xf: Transform3D, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var faces: Array = [
		[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
		[Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var c := n * h
		var uu := u * h
		var vv := v * h
		var shade := col.darkened(0.12) if n.y < 0.0 else col
		quad(st, xf * (c - uu - vv), xf * (c + uu - vv), xf * (c + uu + vv), xf * (c - uu + vv), (xf.basis * n).normalized(), shade)

static func st_ellipsoid(st: SurfaceTool, xf: Transform3D, r: Vector3, col: Color, col_bottom := Color(0, 0, 0, -1), seg: int = 10, rings: int = 6, jitter: float = 0.0, rng: RandomNumberGenerator = null) -> void:
	var cb := col_bottom if col_bottom.a >= 0.0 else col.darkened(0.25)
	cb.a = col.a
	var pts: Array = []
	var nrm: Array = []
	var cols: Array = []
	for i in rings + 1:
		var v := float(i) / rings
		var phi := PI * v
		var row_p: Array = []
		var row_n: Array = []
		for j in seg:
			var th := TAU * float(j) / seg
			var unit: Vector3 = Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var k: float = 1.0
			if jitter > 0.0 and rng and i > 0 and i < rings:
				k = 1.0 + rng.randf_range(-jitter, jitter)
			row_p.append(xf * (unit * r * k))
			row_n.append((xf.basis * (unit / (r * r))).normalized())
		pts.append(row_p)
		nrm.append(row_n)
		cols.append(col.lerp(cb, v))
	for i in rings:
		for j in seg:
			var j2 := (j + 1) % seg
			var a: Vector3 = pts[i][j]
			var b: Vector3 = pts[i][j2]
			var c: Vector3 = pts[i + 1][j2]
			var d: Vector3 = pts[i + 1][j]
			if i > 0:
				tri(st, a, b, c, nrm[i][j], nrm[i][j2], nrm[i + 1][j2], cols[i], cols[i], cols[i + 1])
			if i < rings - 1:
				tri(st, a, c, d, nrm[i][j], nrm[i + 1][j2], nrm[i + 1][j], cols[i], cols[i + 1], cols[i + 1])

## Tapered cylinder along local +Y from 0 to h.
static func st_cyl(st: SurfaceTool, xf: Transform3D, r0: float, r1: float, h: float, col: Color, seg: int = 8, col_top := Color(0, 0, 0, -1), cap: bool = true) -> void:
	var ct := col_top if col_top.a >= 0.0 else col
	var slope := (r0 - r1) / maxf(h, 0.001)
	for j in seg:
		var a0 := TAU * float(j) / seg
		var a1 := TAU * float(j + 1) / seg
		var d0: Vector3 = Vector3(cos(a0), 0, sin(a0))
		var d1: Vector3 = Vector3(cos(a1), 0, sin(a1))
		var n0 := (xf.basis * (d0 + Vector3(0, slope, 0))).normalized()
		var n1 := (xf.basis * (d1 + Vector3(0, slope, 0))).normalized()
		var p00 := xf * (d0 * r0)
		var p10 := xf * (d1 * r0)
		var p01 := xf * (d0 * r1 + Vector3(0, h, 0))
		var p11 := xf * (d1 * r1 + Vector3(0, h, 0))
		tri(st, p00, p10, p11, n0, n1, n1, col, col, ct)
		tri(st, p00, p11, p01, n0, n1, n0, col, ct, ct)
		if cap and r1 > 0.001:
			var up := (xf.basis * Vector3.UP).normalized()
			var top := xf * Vector3(0, h, 0)
			tri(st, top, p01, p11, up, up, up, ct, ct, ct)

## A drooping leaf/frond strip along local +Z, curving down. Two-sided via shader.
static func st_frond(st: SurfaceTool, xf: Transform3D, length: float, width: float, droop: float, col: Color, col_tip: Color, segs: int = 6, rise: float = 0.35) -> void:
	var prev_l: Vector3 = Vector3.ZERO
	var prev_r: Vector3 = Vector3.ZERO
	var prev_c: Vector3 = Vector3.ZERO
	for i in segs + 1:
		var t := float(i) / segs
		var z := t * length
		var y := rise * length * t - droop * length * t * t
		var w := width * sin(PI * clampf(t * 0.9 + 0.1, 0.0, 1.0)) * (1.0 - 0.3 * t)
		var c := xf * Vector3(0, y, z)
		var l := xf * Vector3(-w, y - w * 0.25, z)
		var r := xf * Vector3(w, y - w * 0.25, z)
		if i > 0:
			var n := (xf.basis * Vector3(0, 1, -(rise - 2.0 * droop * t))).normalized()
			var c0 := col.lerp(col_tip, float(i - 1) / segs)
			var c1 := col.lerp(col_tip, t)
			c0.a = float(i - 1) / segs
			c1.a = t
			tri(st, prev_l, prev_c, c, n, n, n, c0.darkened(0.1), c0, c1)
			tri(st, prev_l, c, l, n, n, n, c0.darkened(0.1), c1, c1.darkened(0.1))
			tri(st, prev_c, prev_r, r, n, n, n, c0, c0.darkened(0.1), c1.darkened(0.1))
			tri(st, prev_c, r, c, n, n, n, c0, c1.darkened(0.1), c1)
		prev_l = l
		prev_r = r
		prev_c = c
