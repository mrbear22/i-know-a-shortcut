class_name RouteLandmarks extends RefCounted
## Per-site dressing. The route plan owns terrain and the resources system owns repairs.

const TIMBER: Color = Color("65513e")
const WEATHERED: Color = Color("9d8661")
const STONE: Color = Color("68766b")
const MOSS: Color = Color("5c753f")

var _plan: RoutePlan
var _root: Node3D
var _site: Dictionary
var _at: float
var _ground_sample: Callable
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var models: Dictionary = {}
const EXPOSED_ROCKS := ["Rock_1","Rock_2","Rock_4","Rock_5","Rock_6","Rock_7"]
const MOSS_ROCKS := ["Rock_Moss_1","Rock_Moss_3","Rock_Moss_5","Rock_Moss_6","Rock_Moss_7"]

func _init(plan: RoutePlan, root: Node3D, site: Dictionary, ground_sample := Callable()) -> void:
	_plan = plan
	_root = root
	_site = site
	_at = float(site["obstacle_at"])
	_ground_sample = ground_sample
	_rng.seed = int(site["seed"])

func build() -> void:
	match _site["challenge"]:
		"traction":
			_wetland()
		"ford":
			_rapids()
		"bridge":
			_ravine()
		"narrows", "grade":
			_rock_pass()
	match _site["id"]:
		"ruins":
			_ruins()
		"arrival":
			_camp()
		"exit":
			_outpost()

func _wetland() -> void:
	_water(17.0, 7.6, 0.16, Color("52451d"), 0.12, 0.06, 1.6)
	for side in [-1.0, 1.0]:
		for i in 18:
			var x: float = side * _rng.randf_range(3.8, 16.5)
			var s := _at + _rng.randf_range(-8.0, 8.0)
			var p := _plan.point(s, x)
			_reeds(p, _rng.randf_range(0.35, 0.9))
			if i % 4 == 0:
				var root := p + Vector3.DOWN * 0.14
				_beam(root, root + Vector3(side * 2.3, 0.55, 1.2), 0.24, TIMBER.darkened(0.18))
		for i in 5:
			var x: float = side * _rng.randf_range(6.0, 15.5)
			var p := _plan.point(_at + _rng.randf_range(-6.4, 6.4), x)
			var level := _plan.grade(_at) + 0.16
			if p.y < level:
				p.y = level + 0.025
				MK.part(_root, MK.sphere(_rng.randf_range(0.22, 0.44), 0.045, 6), MOSS, p)

func _rapids() -> void:
	_water(25.0, RoutePlan.RIVER_HALF_WIDTH, RoutePlan.RIVER_SURFACE, Color("297d73"), 1.65, 0.92, 0.42)
	_waterfall()
	for side in [-1.0, 1.0]:
		for i in 14:
			var x: float = side * _rng.randf_range(4.3, 23.5)
			var s := _at + _rng.randf_range(-9.0, 9.0)
			_rock(_plan.point(s, x), Vector3(_rng.randf_range(0.6, 1.55), _rng.randf_range(0.38, 0.97), _rng.randf_range(0.46, 1.1)), i % 3 == 0)
		for bank in [-1.0, 1.0]:
			for i in 4:
				_reeds(_plan.point(_at + bank * _rng.randf_range(6.8, 9.4), side * _rng.randf_range(6.0, 21.0)), 0.6)

func _waterfall() -> void:
	var lip := _plan.falls_lip(_at)
	_falls_ribbon(lip, 0.0, 2.48, 0.0, 1.2)
	_falls_ribbon(lip, 1.93, 0.72, -0.48, 0.88)
	_falls_ribbon(lip, -1.72, 0.59, 0.34, 0.93)
	var upper: PlaneMesh = PlaneMesh.new()
	upper.size = Vector2(9.7, 4.28)
	var supply: MeshInstance3D = MeshInstance3D.new()
	supply.mesh = upper
	supply.position = lip + Vector3(4.82, 0.012, 0.0)
	var inlet: ShaderMaterial = ShaderMaterial.new()
	inlet.shader = preload("res://src/route/route_water.gdshader")
	inlet.set_shader_parameter("water_color", Color("449389"))
	inlet.set_shader_parameter("current", 1.5)
	inlet.set_shader_parameter("foam_strength", 0.61)
	supply.material_override = inlet
	supply.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(supply)
	for side in [-1.0,1.0]:
		for i in 12:
			var depth := _rng.randf_range(0.65, 4.7)
			var foot := _plan.point(_at + side * _rng.randf_range(2.3, 6.8), RoutePlan.FALLS_X - depth)
			var height := _rng.randf_range(1.3, 4.8) * (1.0 - depth * 0.106)
			_rock(foot, Vector3(1.0 + depth * 0.29, height, _rng.randf_range(1.3, 2.3)), i % 2 == 0)
	var basin_level := lip.y - RoutePlan.FALLS_HEIGHT
	for band in 3:
		for edge in 8:
			var z := (float(edge) - 3.5) * 1.49 + _rng.randf_range(-0.33,0.32)
			var wing: float = smoothstep(0.48, 2.7, absf(z))
			var x := lip.x + 0.31 + 0.22 * band - wing * (0.84 + (2 - band) * 0.51) + _rng.randf_range(-0.19,0.26)
			var y := basin_level + band * 1.44 - _rng.randf_range(0.08,0.45)
			var size: Vector3 = Vector3(_rng.randf_range(1.48,2.24), _rng.randf_range(1.56,2.32), _rng.randf_range(1.56,2.19))
			var rotation: Vector3 = Vector3(_rng.randf_range(-15,16), _rng.randf_range(-38,34), _rng.randf_range(-16,17))
			_lay_rock(Vector3(x,y-size.y*0.12,lip.z+z),size,rotation,(edge+band)%4 == 0)
	_spray(lip + Vector3(-1.53, -RoutePlan.FALLS_HEIGHT + 0.35, 0.0))

func _falls_ribbon(lip: Vector3, z_offset: float, width: float, setback: float, rush: float) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const ROWS: int = 18
	const COLUMNS: int = 14
	for row in ROWS + 1:
		var t := float(row) / ROWS
		for column in COLUMNS + 1:
			var u := float(column) / COLUMNS
			var x := setback - 0.12 - 1.57 * pow(t, 0.60) + sin(u * TAU * 2.7 + t * 2.5) * 0.12 * t
			var y := -RoutePlan.FALLS_HEIGHT * pow(t, 1.14) + 0.10
			var spread := 0.88 + t * 0.32
			var z := z_offset + (u - 0.5) * width * spread + sin(t * 6.4 + u * 11.0) * 0.12 * t
			tool.set_uv(Vector2(u,t))
			tool.add_vertex(lip + Vector3(x,y,z))
	for row in ROWS:
		for column in COLUMNS:
			var i := row * (COLUMNS + 1) + column
			for vertex in [i, i + COLUMNS + 2, i + 1, i, i + COLUMNS + 1, i + COLUMNS + 2]:
				tool.add_index(vertex)
	tool.generate_normals()
	var surface: MeshInstance3D = MeshInstance3D.new()
	surface.mesh = tool.commit()
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = preload("res://src/route/route_falls.gdshader")
	material.set_shader_parameter("rush", rush)
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(surface)

func _spray(at: Vector3) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = 44
	particles.lifetime = 1.45
	particles.preprocess = 1.3
	particles.position = at
	particles.visibility_aabb = AABB(Vector3(-8,-2,-7),Vector3(15,9,14))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(0.29,0.10,1.7)
	motion.direction = Vector3(-0.71,0.62,0)
	motion.spread = 44.0
	motion.initial_velocity_min = 0.55
	motion.initial_velocity_max = 2.35
	motion.gravity = Vector3(0,-0.45,0)
	motion.scale_min = 0.28
	motion.scale_max = 1.20
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.22,1.0])
	gradient.colors = PackedColorArray([Color(1,1,1,0),Color(1,1,1,0.46),Color(1,1,1,0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	motion.color_ramp = ramp
	particles.process_material = motion
	var softness := Gradient.new()
	softness.colors = PackedColorArray([Color("e1f4db"),Color(0.90,1.0,0.91,0)])
	var texture := GradientTexture2D.new()
	texture.gradient = softness
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5,0.5)
	texture.fill_to = Vector2(1,0.5)
	var mote: StandardMaterial3D = StandardMaterial3D.new()
	mote.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mote.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mote.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mote.vertex_color_use_as_albedo = true
	mote.albedo_texture = texture
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(2.1,1.45)
	quad.material = mote
	particles.draw_pass_1 = quad
	_root.add_child(particles)

func _ravine() -> void:
	_water(17.0, 2.5, -3.32, Color("28524c"), 0.9, 0.5, 0.16)
	for side in [-1.0, 1.0]:
		for i in 12:
			var x: float = side * _rng.randf_range(4.5, 17.0)
			var s := _at + _rng.randf_range(-4.2, 4.2)
			_rock(_plan.point(s, x), Vector3(0.75, _rng.randf_range(0.55, 1.65), 0.7), i % 4 == 0)
	var center: Vector3 = Vector3(_plan.center_x(_at), _plan.grade(_at), -_at)
	var right := Vector3.RIGHT.rotated(Vector3.UP, _plan.heading(_at))
	var forward := Vector3.FORWARD.rotated(Vector3.UP, _plan.heading(_at))
	for end in [-1.0, 1.0]:
		for row in 7:
			var p: Vector3 = center + forward * end * (2.57 + row * 0.34)
			var yaw := rad_to_deg(_plan.heading(_at)) + _rng.randf_range(-2.2, 2.2)
			MK.part(_root, MK.box(Vector3(_rng.randf_range(5.85, 6.25), 0.15, 0.30)), _wood(), p + Vector3.UP * 0.025, Vector3(0, yaw, 0))
		for side in [-1.0, 1.0]:
			var lip: Vector3 = center + right * side * 3.03 + forward * end * 2.52
			var shore: Vector3 = center + right * side * 3.15 + forward * end * 4.8
			_beam(lip + Vector3.DOWN * 0.45, shore + Vector3.DOWN * 0.56, 0.37, TIMBER)
			_beam(lip + Vector3.DOWN * 2.5, shore + Vector3.DOWN * 0.42, 0.23, TIMBER)
			_beam(lip + Vector3.DOWN * 2.7, lip + Vector3.UP * 1.12, 0.25, TIMBER)
			_beam(shore + Vector3.DOWN * 0.4, shore + Vector3.UP * 0.85, 0.21, TIMBER)
			_beam(lip + Vector3.UP * 0.82, (lip + shore) * 0.5 + Vector3.UP * 0.58, 0.055, WEATHERED)
			_beam((lip + shore) * 0.5 + Vector3.UP * 0.58, shore + Vector3.UP * 0.66, 0.055, WEATHERED)
		var splinter: Vector3 = center + right * end * 2.2 + forward * end * 2.7
		_beam(splinter, splinter - forward * end * 1.1 + Vector3.DOWN * 0.75, 0.17, _wood())

func _rock_pass() -> void:
	var stepped: bool = _site["id"] == "bluffs"
	for side in [-1.0, 1.0]:
		for i in 21:
			var s := _at - 25.0 + i * 2.5 + _rng.randf_range(-1.3, 1.3)
			var x: float = side * _rng.randf_range(6.0, 16.8)
			var base := _plan.point(s, x)
			var height := _rng.randf_range(1.5, 4.5) if stepped else _rng.randf_range(2.5, 7.2)
			var size: Vector3 = Vector3(_rng.randf_range(1.1, 2.6), height, _rng.randf_range(1.6, 3.4))
			_rock(base, size, i % 4 == 0)
			if i % 3 == 0:
				_rock(_plan.point(s + 0.7, x + side * 2.3), size * Vector3(0.65, 0.48, 0.78), true)

func _ruins() -> void:
	for side in [-1.0, 1.0]:
		var p := _plan.point(_at + side * 13.0, side * 10.0)
		for row in 4:
			for slot in 6 - row:
				var block := p + Vector3(row * 0.14 + slot * 0.66 - 1.6, (row + 0.5) * 0.31, (slot % 2) * 0.07)
				MK.part(_root, MK.box(Vector3(0.61, 0.31, 0.56)), STONE.lightened(_rng.randf_range(-0.12, 0.16)), block)
		for i in 6:
			var scatter: Vector3 = Vector3(_rng.randf_range(-2.8, 2.8), 0, _rng.randf_range(-1.6, 2.1))
			_rock(p + scatter, Vector3(0.48, 0.35, 0.55), i % 2 == 0)
		_beam(p + Vector3(-1.0, 0.3, 1.4), p + Vector3(1.3, 2.27, 0.25), 0.18, TIMBER)

func _camp() -> void:
	var p := _plan.point(_at, 7.2)
	for i in 6:
		var angle := i * TAU / 6.0
		_rock(p + Vector3(cos(angle), 0, sin(angle)) * 0.65, Vector3(0.32, 0.24, 0.28), false)
	for i in 3:
		var tip := Vector3(0.45, 0.1, 0.05).rotated(Vector3.UP, i * TAU / 3.0)
		_beam(p - tip, p + tip, 0.14, TIMBER.darkened(0.35))
	var post := p + Vector3(1.5, 0, 0.9)
	_beam(post, post + Vector3.UP * 1.3, 0.15, TIMBER)
	MK.part(_root, MK.box(Vector3(1.0, 0.29, 0.07)), WEATHERED, post + Vector3.UP * 1.2)

func _outpost() -> void:
	var p := _plan.point(_at, 6.5)
	for side in [-1.0, 1.0]:
		var footing := p + Vector3(side * 1.25, -0.45, 0)
		_beam(footing, footing + Vector3.UP * 3.7, 0.24, TIMBER)
		_beam(footing + Vector3.UP * 1.4, p + Vector3.UP * 2.9, 0.13, WEATHERED)
	MK.part(_root, MK.box(Vector3(3.0, 0.45, 0.2)), WEATHERED, p + Vector3.UP * 2.75)

func _water(half_span: float, half_width: float, offset: float, tint: Color, current: float, foam: float, irregularity: float) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var level := _plan.grade(_at) + offset
	var columns: int = ceili(half_span * 4.0)
	var rows: int = ceili(half_width * 4.0)
	var samples: PackedVector4Array = PackedVector4Array()
	for column in range(columns + 1):
		var x: float = lerpf(-half_span, half_span, float(column) / columns)
		var bank: Array[Vector3] = _water_bank(x, half_span, half_width, level, irregularity)
		for row in range(rows + 1):
			var at := bank[0].lerp(bank[1], float(row) / rows)
			samples.append(Vector4(at.x, at.y, at.z, _water_clearance(at)))
	var stride := rows + 1
	var has_water: bool = false
	for column in columns:
		for row in rows:
			var a := column * stride + row
			var b := a + stride
			has_water = _clip_water_triangle(surface, [samples[a], samples[a + 1], samples[b]]) or has_water
			has_water = _clip_water_triangle(surface, [samples[b], samples[a + 1], samples[b + 1]]) or has_water
	if not has_water:
		return
	surface.generate_normals()
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = preload("res://src/route/route_water.gdshader")
	material.set_shader_parameter("water_color", tint)
	material.set_shader_parameter("current", current)
	material.set_shader_parameter("foam_strength", foam)
	surface.set_material(material)
	var water: MeshInstance3D = MeshInstance3D.new()
	water.mesh = surface.commit()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(water)

func _water_clearance(at: Vector3) -> float:
	var ground: float = _ground_sample.call(at) if _ground_sample.is_valid() else NAN
	if not is_finite(ground):
		var progress := -at.z
		ground = _plan.height(progress, at.x - _plan.center_x(progress))
	return at.y - ground - 0.015

func _clip_water_triangle(surface: SurfaceTool, triangle: Array[Vector4]) -> bool:
	var polygon: Array[Vector4] = []
	for i in 3:
		var from := triangle[i]
		var to := triangle[(i + 1) % 3]
		if from.w >= 0.0:
			polygon.append(from)
		if (from.w >= 0.0) != (to.w >= 0.0):
			polygon.append(from.lerp(to, from.w / (from.w - to.w)))
	for i in range(1, polygon.size() - 1):
		for point: Vector4 in [polygon[0], polygon[i], polygon[i + 1]]:
			surface.add_vertex(Vector3(point.x, point.y, point.z))
	return polygon.size() >= 3

func _water_bank(x: float, half_span: float, half_width: float, y: float, irregularity: float) -> Array[Vector3]:
	var center := -_at + sin(x * 0.27) * irregularity
	var width := half_width * lerpf(1.0, 0.55, smoothstep(0.5, 1.0, absf(x) / half_span))
	var world_x := _plan.center_x(_at) + x
	return [Vector3(world_x, y, center - width), Vector3(world_x, y, center + width)]

func _rock(base: Vector3, size: Vector3, moss: bool) -> void:
	var rotation: Vector3 = Vector3(_rng.randf_range(-13, 13), _rng.randf_range(0, 360), _rng.randf_range(-15, 15))
	_lay_rock(base - Vector3.UP * size.y * 0.17, size, rotation, moss)

func _lay_rock(at: Vector3, size: Vector3, rotation: Vector3, moss: bool) -> void:
	var pool := MOSS_ROCKS if moss else EXPOSED_ROCKS
	var variant: String = pool[_rng.randi_range(0,pool.size()-1)]
	if not models.has(variant):
		models[variant] = []
	var basis := Basis.from_euler(rotation * (PI / 180.0)).scaled_local(size)
	models[variant].append(Transform3D(basis, at))

func _reeds(at: Vector3, height: float) -> void:
	for i in 3:
		var start := at + Vector3(_rng.randf_range(-0.2, 0.2), 0, _rng.randf_range(-0.2, 0.2))
		var tip := start + Vector3(_rng.randf_range(-0.32, 0.32), height * _rng.randf_range(0.64, 1.18), _rng.randf_range(-0.22, 0.22))
		_beam(start, tip, 0.032, MOSS.lightened(i * 0.09))
		if i == 1:
			MK.part(_root, MK.sphere(0.065, 0.21, 5), TIMBER, tip)

func _wood() -> Color:
	return WEATHERED.lightened(_rng.randi_range(-4, 3) * 0.045)

func _beam(start: Vector3, end: Vector3, width: float, tint: Color) -> void:
	var beam: MeshInstance3D = MK.part(_root, MK.box(Vector3.ONE), tint, (start + end) * 0.5)
	var up := Vector3.RIGHT if absf((end - start).normalized().dot(Vector3.UP)) > 0.98 else Vector3.UP
	beam.look_at(end, up)
	beam.scale = Vector3(width, width, start.distance_to(end))
