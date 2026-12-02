extends Control
## An orthographic tabletop route choice, told entirely through motion.

signal completed

const BACKDROP: Color = Color("#f4d9b5")
const ENTRY: Vector3 = Vector3(-4.45, 0.0, -0.55)
const FORK: Vector3 = Vector3(-2.60, 0.0, -0.55)
const MERGE: Vector3 = Vector3(2.60, 0.0, -0.55)
const EXIT: Vector3 = Vector3(4.45, 0.0, -0.55)
const GAP: Vector3 = Vector3(0.14, 0.0, -0.55)

var kind: String = "outbound"
var elapsed: float = 0.0
var _done: bool = false
var _table: Node3D
var _camera: Camera3D
var _intro: Curve3D
var _exit: Curve3D
var _road: Curve3D
var _shortcut: Curve3D
var _arrow: Node3D
var _board: Node3D
var _sparks: Array[MeshInstance3D] = []
var _fade: ColorRect

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	resized.connect(_frame_camera)

func _exit_tree() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func duration() -> float:
	return 3.2 if kind == "return" else 2.89

func _process(delta: float) -> void:
	elapsed += delta
	_animate()
	if not _done and elapsed >= duration():
		_done = true
		completed.emit()

func _build() -> void:
	var holder: SubViewportContainer = SubViewportContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.stretch = true
	add_child(holder)
	var viewport: SubViewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	holder.add_child(viewport)

	_table = Node3D.new()
	viewport.add_child(_table)
	var lights: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKDROP
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#fff0d9")
	environment.ambient_light_energy = 0.63
	lights.environment = environment
	_table.add_child(lights)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -33, 0)
	sun.light_color = Color("#fff0d9")
	sun.light_energy = 1.08
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 21.0
	_table.add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_table.add_child(_camera)
	_camera.position = Vector3(2.15, 10.25, 10.6)
	_camera.look_at(Vector3(0, -0.25, 0.30))
	_camera.make_current()
	_frame_camera()

	_intro = _curve([ENTRY, FORK])
	_exit = _curve([MERGE, EXIT])
	_shortcut = _curve([FORK, MERGE])
	_road = _curve([FORK, Vector3(-1.7, 0, 0.55), Vector3(0, 0, 0.90), Vector3(1.7, 0, 0.55), MERGE])

	_box(_table, Vector3(0, -0.70, 0.12), Vector3(10.50, 0.54, 4.85), Color("#b4724f"))
	_box(_table, Vector3(0, -0.27, 0.12), Vector3(10.64, 0.54, 5.0), Color("#a7b973"))
	_box(_table, Vector3(0, -1.04, 0), Vector3(100, 0.1, 100), BACKDROP)

	var dirt: Color = Color("#dfb681")
	_ribbon(_intro, dirt)
	_ribbon(_exit, dirt)
	_ribbon(_road, dirt)
	_ribbon(_shortcut, Color("#c6875b"), 0.023)

	# A dark recess and a loose board give the straight route a readable hazard.
	_box(_table, GAP + Vector3(0, 0.046, 0), Vector3(0.98, 0.07, 0.64), Color("#6c4737"))
	_board = Node3D.new()
	_table.add_child(_board)
	_board.position = GAP + Vector3.UP * 0.115
	_box(_board, Vector3.ZERO, Vector3(0.94, 0.09, 0.40), Color("#e3a85d"))
	for mark: float in [-0.28, 0.24]:
		_box(_board, Vector3(mark, 0.048, 0), Vector3(0.016, 0.009, 0.374), Color("#a6693f"))

	_bush(Vector3(-3.75, 0, -1.56), 0.63)
	_bush(Vector3(-2.72, 0, 1.51), 0.81)
	_bush(Vector3(1.84, 0, -1.56), 0.68)
	_bush(Vector3(3.77, 0, 1.54), 0.78)
	_bush(Vector3(-0.65, 0, -1.74), 0.49)
	for stone: Vector3 in [Vector3(-0.54, 0.12, 0.01), Vector3(0.80, 0.12, -1.03), Vector3(0.93, 0.10, -0.11)]:
		_oval(_table, stone, Vector3(0.23, 0.14, 0.20), Color("#b0a489"))
	for end: Vector3 in [ENTRY, EXIT]:
		_oval(_table, end + Vector3.UP * 0.055, Vector3(0.42, 0.12, 0.42), Color("#fff0ca"))

	_arrow = Node3D.new()
	_table.add_child(_arrow)
	_arrow_mesh()
	for i in 4:
		var spark: MeshInstance3D = _box(_table, Vector3.ZERO, Vector3.ONE * 0.115, Color("#ffd27d"))
		spark.rotation = Vector3(0.61, 0.62 + i * 0.24, 0.55)
		_sparks.append(spark)

	_fade = ColorRect.new()
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	_animate()

func _frame_camera() -> void:
	if _camera:
		_camera.size = maxf(7.65, 12.65 * size.y / maxf(size.x, 1.0))

func _animate() -> void:
	var home: bool = kind == "return"
	var at: Vector3
	var forward: Vector3
	var jump: float = 0.0
	var bank: float = 0.0
	if home:
		if elapsed < 0.52:
			var u: float = smoothstep(0.0, 0.52, elapsed)
			at = _sample(_exit, 1.0 - u)
			forward = Vector3.LEFT
		elif elapsed < 2.52:
			var u: float = smoothstep(0.52, 2.52, elapsed)
			at = _sample(_road, 1.0 - u)
			forward = _direction(_road, 1.0 - u, true)
		else:
			at = _sample(_intro, 1.0 - smoothstep(2.52, 2.97, elapsed))
			forward = Vector3.LEFT
	else:
		if elapsed < 0.73:
			at = _sample(_intro, smoothstep(0.0, 0.73, elapsed))
			forward = Vector3.RIGHT
		elif elapsed < 1.64:
			# Look at the bend, hesitate, then turn back toward the shortcut.
			at = FORK
			var glance: float = sin(PI * clampf((elapsed - 0.73) / 0.91, 0.0, 1.0))
			forward = Vector3(1.0, 0.0, 1.05 * glance).normalized()
			bank = glance * 0.13
		else:
			# Cut to the playable level at the top of the toss.
			var u: float = clampf((minf(elapsed, duration()) - 1.64) / 2.15, 0.0, 1.0)
			at = _sample(_shortcut, u)
			forward = Vector3.RIGHT
			var toss: float = clampf((u - 0.43) / 0.30, 0.0, 1.0)
			jump = sin(PI * toss) * 0.92
			bank = sin(TAU * toss) * 0.57
	_arrow.position = at + Vector3.UP * (0.16 + jump)
	_arrow.rotation = Vector3(0, atan2(-forward.z, forward.x), bank)

	var recoil: float = 0.0 if home else clampf((elapsed - 2.51) / 0.72, 0.0, 1.0)
	_board.rotation.z = -sin(recoil * TAU) * (1.0 - recoil) * 0.88
	for i in _sparks.size():
		var spark: MeshInstance3D = _sparks[i]
		spark.visible = recoil > 0.09 and recoil < 0.83
		var angle: float = float(i) * TAU / float(_sparks.size())
		spark.position = GAP + Vector3(cos(angle) * recoil, 0.13 + sin(PI * recoil) * 0.63, sin(angle) * recoil)
		spark.scale = Vector3.ONE * sin(PI * recoil)
	var fade_in: float = 1.0 - smoothstep(0.0, 0.18, elapsed)
	var fade_out: float = smoothstep(duration() - 0.27, duration(), elapsed) if home else 0.0
	_fade.color = Color(BACKDROP, maxf(fade_in, fade_out))

func _sample(path: Curve3D, u: float) -> Vector3:
	return path.sample_baked(u * path.get_baked_length())

func _direction(path: Curve3D, u: float, reverse: bool) -> Vector3:
	var along: Vector3 = _sample(path, minf(u + 0.02, 1.0)) - _sample(path, maxf(u - 0.02, 0.0))
	return along.normalized() * (-1.0 if reverse else 1.0)

func _curve(points: Array[Vector3]) -> Curve3D:
	var path: Curve3D = Curve3D.new()
	path.bake_interval = 0.07
	for i in points.size():
		var tangent: Vector3 = (points[mini(i + 1, points.size() - 1)] - points[maxi(0, i - 1)]) * 0.17
		path.add_point(points[i], -tangent, tangent)
	return path

func _ribbon(path: Curve3D, tint: Color, height: float = 0.017) -> void:
	var points: PackedVector3Array = path.get_baked_points()
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in points.size():
		var direction: Vector3 = (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side: Vector3 = Vector3.UP.cross(direction) * 0.29
		for offset: Vector3 in [side, -side]:
			surface.set_normal(Vector3.UP)
			surface.add_vertex(points[i] + offset + Vector3.UP * height)
	_mesh(_table, surface.commit(), Vector3.ZERO, tint)

func _arrow_mesh() -> void:
	# An extruded pointer with a rounded base and a broad head that reads from above.
	_box(_arrow, Vector3(-0.105, 0.0, 0.0), Vector3(0.40, 0.18, 0.26), Color("#df843f"))
	var head: PrismMesh = PrismMesh.new()
	# PrismMesh's triangle faces XY. Rotate it so the triangular face looks up.
	head.size = Vector3(0.60, 0.49, 0.18)
	var point: MeshInstance3D = _mesh(_arrow, head, Vector3(0.185, 0, 0), Color("#f2a64e"))
	point.rotation = Vector3(-PI * 0.5, -PI * 0.5, 0)
	_oval(_arrow, Vector3(-0.29, 0.0, 0), Vector3(0.11, 0.18, 0.26), Color("#df843f"))

func _bush(at: Vector3, size_factor: float) -> void:
	for i in 3:
		var offset: Vector3 = Vector3((i - 1) * 0.35, 0.35 + 0.14 * float(i % 2), 0.12 * float(i % 2))
		var tint: Color = [Color("#73955e"), Color("#8eac64"), Color("#688d58")][i]
		_oval(_table, at + offset * size_factor, Vector3(0.64, 0.92, 0.64) * size_factor, tint)

func _oval(parent: Node3D, at: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
	var oval: SphereMesh = SphereMesh.new()
	oval.radius = 0.5
	oval.height = 1.0
	oval.radial_segments = 16
	oval.rings = 8
	var part: MeshInstance3D = _mesh(parent, oval, at, tint)
	part.scale = dimensions
	return part

func _box(parent: Node3D, at: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
	var box: BoxMesh = BoxMesh.new()
	box.size = dimensions
	return _mesh(parent, box, at, tint)

func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, tint: Color) -> MeshInstance3D:
	var part: MeshInstance3D = MeshInstance3D.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.84
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	part.mesh = mesh
	part.material_override = material
	part.position = at
	parent.add_child(part)
	return part
