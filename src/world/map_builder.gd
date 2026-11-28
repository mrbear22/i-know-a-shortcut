class_name MapBuilder extends RefCounted
## Turns MapData into nodes: terrain mesh + collision, water, multimeshed vegetation,
## structures, bridges, waterfall and boundary walls. Used both by the live expedition
## and by the documentary replay (visual_only = true skips collisions).

static var _variant_cache := {}   # "type:v" -> ArrayMesh (shared between maps)

static func environment(parent: Node, sun_angle := -48.0) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = MK.shader("res://src/world/sky.gdshader")
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color("ffe6c4")
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.glow_enabled = false
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_light_color = Color("bfe0f2")
	env.fog_density = 0.0028
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.2
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(sun_angle, 35.0, 0)
	sun.light_color = Color("fff2d6")
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_blur = 1.5
	parent.add_child(sun)

static func build(m: MapData, parent: Node3D, visual_only := false) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = m.seed + 1234
	_terrain(m, parent, visual_only)
	_water(m, parent)
	_vegetation(m, parent, visual_only)
	_structures(m, parent, visual_only, rng)
	if not visual_only:
		_walls(m, parent)

static func _terrain(m: MapData, parent: Node3D, visual_only: bool) -> void:
	var cols: Dictionary = m.biome["colors"]
	var st := MK.begin()
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var nz := FastNoiseLite.new()
	nz.seed = m.seed
	nz.frequency = 0.05
	var cnt := (m.n + 1) * (m.n + 1)
	verts.resize(cnt)
	colors.resize(cnt)
	var pc: Vector3 = m.plateau["center"]
	for j in m.n + 1:
		for i in m.n + 1:
			var idx := m.vi(i, j)
			var x := m.vx(i)
			var z := m.vx(j)
			var hv := m.h[idx]
			verts[idx] = Vector3(x, hv, z)
			var c: Color = cols["grass"].lerp(cols["grass2"], clampf(nz.get_noise_2d(x, z) * 0.8 + 0.5, 0.0, 1.0))
			c = c.lerp(cols["dark"], clampf((m.dens[idx] - 0.55) * 2.5, 0.0, 0.7))
			var sl := m.slope_at(x, z)
			if Vector2(x - pc.x, z - pc.z).length() < m.plateau["r"] - 1.0 and hv > m.plateau["top"] - 1.0:
				c = c.lerp(cols["stone"], 0.25 + 0.2 * nz.get_noise_2d(z, x))
			if sl > 0.55:
				c = c.lerp(cols["rock"], clampf((sl - 0.55) * 2.5, 0.0, 1.0))
			if m.pathv[idx] > 0.0:
				c = c.lerp(cols["dirt"], clampf(m.pathv[idx] * 1.2, 0.0, 0.95))
			if hv < m.wl + 0.7:
				c = c.lerp(cols["sand"], clampf((m.wl + 0.7 - hv) * 1.6, 0.0, 1.0))
			if hv < m.wl - 0.2:
				c = c.lerp(cols["mud"], clampf((m.wl - 0.2 - hv) * 0.8, 0.0, 0.85))
			colors[idx] = c
	var normals := PackedVector3Array()
	normals.resize(cnt)
	for j in m.n + 1:
		for i in m.n + 1:
			var l := m.h[m.vi(maxi(i - 1, 0), j)]
			var r := m.h[m.vi(mini(i + 1, m.n), j)]
			var d := m.h[m.vi(i, maxi(j - 1, 0))]
			var u := m.h[m.vi(i, mini(j + 1, m.n))]
			normals[m.vi(i, j)] = Vector3(l - r, 2.0 * m.cell, d - u).normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var idxs := PackedInt32Array()
	for j in m.n:
		for i in m.n:
			var a := m.vi(i, j)
			var b := m.vi(i + 1, j)
			var c := m.vi(i, j + 1)
			var d := m.vi(i + 1, j + 1)
			# clockwise when seen from above (Godot front faces)
			idxs.append_array([a, b, d, a, d, c])
	arrays[Mesh.ARRAY_INDEX] = idxs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = MK.shader("res://src/world/terrain.gdshader")
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	parent.add_child(mi)
	if not visual_only:
		var body := StaticBody3D.new()
		body.name = "TerrainBody"
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var hs := HeightMapShape3D.new()
		hs.map_width = m.n + 1
		hs.map_depth = m.n + 1
		# uniform scale (Jolt dislikes non-uniform): store heights / cell, scale by cell
		var scaled := m.h.duplicate()
		for k in scaled.size():
			scaled[k] /= m.cell
		hs.map_data = scaled
		cs.shape = hs
		cs.scale = Vector3.ONE * m.cell
		body.add_child(cs)
		parent.add_child(body)

static func _water(m: MapData, parent: Node3D) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(m.half * 2.4, m.half * 2.4)
	pm.subdivide_width = 80
	pm.subdivide_depth = 80
	var mat := ShaderMaterial.new()
	mat.shader = MK.shader("res://src/world/water.gdshader")
	pm.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = pm
	mi.position = Vector3(0, m.wl, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	# waterfall ribbon + foam
	var f := m.falls
	var top: Vector3 = f["top"]
	var bottom: Vector3 = f["bottom"]
	var dir: Vector3 = f["dir"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side: Vector3 = Vector3(-dir.z, 0, dir.x) * f["width"] * 0.5
	var segs := 8
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for k in segs + 1:
		var t := float(k) / segs
		var p := top.lerp(bottom, t) + dir * sin(t * PI * 0.5) * 2.5
		p.y = lerpf(top.y, bottom.y, t * t)
		var l := p - side
		var r := p + side
		if k > 0:
			for v in [[prev_l, Vector2(0, t - 1.0 / segs)], [prev_r, Vector2(1, t - 1.0 / segs)], [r, Vector2(1, t)], [prev_l, Vector2(0, t - 1.0 / segs)], [r, Vector2(1, t)], [l, Vector2(0, t)]]:
				st.set_uv(v[1])
				st.set_normal(dir)
				st.add_vertex(v[0])
		prev_l = l
		prev_r = r
	var wm := st.commit()
	var wmat := ShaderMaterial.new()
	wmat.shader = MK.shader("res://src/world/waterfall.gdshader")
	wm.surface_set_material(0, wmat)
	var wmi := MeshInstance3D.new()
	wmi.mesh = wm
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(wmi)
	var foam := GPUParticles3D.new()
	foam.amount = 40
	foam.lifetime = 1.4
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(f["width"] * 0.5, 0.2, 1.0)
	pmat.direction = Vector3(0, 1, 0)
	pmat.spread = 40.0
	pmat.initial_velocity_min = 1.0
	pmat.initial_velocity_max = 2.5
	pmat.gravity = Vector3(0, -2.0, 0)
	pmat.scale_min = 0.6
	pmat.scale_max = 1.4
	foam.process_material = pmat
	foam.draw_pass_1 = MK.sphere(0.35, -1, 8)
	foam.material_override = MK.mat(Color(1, 1, 1, 1), 0.9, "unshaded")
	foam.position = bottom + dir * 2.5 + Vector3(0, 0.1, 0)
	parent.add_child(foam)

static func _variant(key: String) -> ArrayMesh:
	if not _variant_cache.has(key):
		var p := key.split(":")
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(key) + 17
		_variant_cache[key] = Decor.build(p[0], rng)
	return _variant_cache[key]

static func _vegetation(m: MapData, parent: Node3D, visual_only: bool) -> void:
	for key in m.decor:
		var xfs: Array = m.decor[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _variant(key)
		mm.instance_count = xfs.size()
		for k in xfs.size():
			mm.set_instance_transform(k, xfs[k])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var type: String = key.split(":")[0]
		if type in ["fern", "flower"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 70.0
		elif type == "bush":
			mmi.visibility_range_end = 120.0
		parent.add_child(mmi)
	if visual_only:
		return
	var body := StaticBody3D.new()
	body.name = "DecorBody"
	body.collision_layer = 1
	body.collision_mask = 0
	parent.add_child(body)
	for c in m.colliders:
		var type: String = c[0]
		var xf: Transform3D = c[1]
		var info: Array = Decor.COLLIDE[type]
		var s := xf.basis.get_scale().x
		var cs := CollisionShape3D.new()
		if type == "log":
			var bs := BoxShape3D.new()
			bs.size = Vector3(3.8, 0.8, 0.8) * s
			cs.shape = bs
			cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin + xf.basis.orthonormalized() * Vector3(1.8 * s, 0.4 * s, 0))
		elif type == "rock":
			var sp := SphereShape3D.new()
			sp.radius = info[0] * s
			cs.shape = sp
			cs.position = xf.origin + Vector3(0, info[0] * s * 0.4, 0)
		else:
			var cy := CylinderShape3D.new()
			cy.radius = info[0] * s
			cy.height = info[1] * s
			cs.shape = cy
			cs.position = xf.origin + Vector3(0, info[1] * s * 0.5, 0)
		body.add_child(cs)

static func _structures(m: MapData, parent: Node3D, visual_only: bool, rng: RandomNumberGenerator) -> void:
	var col := not visual_only
	var camp := Decor.camp(rng, col)
	camp.position = m.camp
	parent.add_child(camp)
	var r: Dictionary = m.poi("ruins")
	var ruins := Decor.ruins(rng, col)
	ruins.position = r["pos"] - Vector3(0, 0.3, 0)
	ruins.rotation.y = r["yaw"]
	parent.add_child(ruins)
	for t in m.pois_of("tower"):
		var tw := Decor.tower(rng, col)
		tw.position = t["pos"] - Vector3(0, 0.1, 0)
		tw.rotation.y = t["yaw"]
		parent.add_child(tw)
	for t in m.pois_of("territory"):
		var ns := Decor.nest(rng)
		ns.position = t["pos"] + Vector3(2.0, 0.0, 1.0)
		ns.position.y = m.height_at(ns.position.x, ns.position.z)
		parent.add_child(ns)
	for t in m.pois_of("crash"):
		var cs := Decor.crash_site(rng, col)
		cs.position = t["pos"]
		cs.rotation.y = t["yaw"]
		parent.add_child(cs)
	for br in m.bridges:
		parent.add_child(Decor.bridge(br[0], br[1], col))
	# signposts along the first part of the paths around camp
	for k in 3:
		var a := TAU * k / 3.0 + 0.5
		var p := m.camp + Vector3(cos(a) * 14.0, 0, sin(a) * 14.0)
		if m.walkable(p.x, p.z):
			var sp := Decor.signpost(1.0 if k % 2 == 0 else -1.0)
			sp.position = m.ground(p)
			sp.rotation.y = a
			parent.add_child(sp)

static func _walls(m: MapData, parent: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	parent.add_child(body)
	var lim := m.half * 0.8
	for k in 4:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(m.half * 2.0, 60.0, 2.0)
		cs.shape = bs
		var ang := k * PI * 0.5
		cs.transform = Transform3D(Basis(Vector3.UP, ang), Vector3(sin(ang), 0, cos(ang)) * (lim + 1.0))
		body.add_child(cs)

## Top-down map image for the HUD map screen.
static func map_image(m: MapData, size := 256) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for py in size:
		for px in size:
			var x := (float(px) / size - 0.5) * m.half * 2.0
			var z := (float(py) / size - 0.5) * m.half * 2.0
			var hv := m.height_at(x, z)
			var c := Color("6aa84f")
			if hv < m.wl - 0.15:
				c = Color("4fb8c9")
			elif m.path_at(x, z) > 0.3:
				c = Color("d6a86a")
			elif m.slope_at(x, z) > 0.6:
				c = Color("8a8070")
			else:
				c = c.darkened(clampf((hv - 2.0) * -0.03, -0.2, 0.2))
			if not m.in_bounds(x, z, 0.8):
				c = c.darkened(0.45)
			img.set_pixel(px, py, c)
	return img
