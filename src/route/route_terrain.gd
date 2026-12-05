class_name RouteTerrain extends Node3D

const CHUNK: float = 81.0
const CHUNKS: int = 40
const HORIZON_CHUNKS: int = 4
const SCATTER_CELL: float = 18.0
const GRASS_RANGE: float = 73.0
const HORIZON_COLUMNS := [36.0, 42.0, 51.0, 64.0, 82.0, 109.0, 143.0, 180.0, 225.0, 285.0]
const SECTIONS := [-36.0, -31.0, -26.0, -21.0, -17.0, -13.0, -9.0, -6.0, -3.6, -2.4, -1.35, -0.96, -0.5, 0.0, 0.5, 0.96, 1.35, 2.4, 3.6, 6.0, 9.0, 13.0, 17.0, 21.0, 23.3, 24.42, 25.07, 26.0, 28.5, 31.0, 36.0]
var plan: RoutePlan
var density: float = 1.0
var _chunks: Dictionary = {}
var _ground_grids: Dictionary = {}
var _ground_bodies: Dictionary = {}
var _horizon: Dictionary = {}
var _horizon_noise := FastNoiseLite.new()
var _assets: Dictionary = {}
var _jungle_meshes: Dictionary = {}
var _terrain_material: ShaderMaterial
var _tree_materials: Dictionary = {}
var _trunk_shapes: Dictionary = {}
var _solid_shapes: Dictionary = {}

func _init(route: RoutePlan, visual_density: float = 1.0) -> void:
	plan = route
	if is_finite(plan.flat_y):
		return
	density = clampf(visual_density, 0.0, 1.5)
	_horizon_noise.seed = route.seed_value
	_horizon_noise.frequency = 0.012
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = preload("res://src/route/route_ground.gdshader")
	_terrain_material.set_shader_parameter("brush_masks",preload("res://assets/route/ground_brush_masks.png"))

func stream(s: float, occupied := PackedFloat32Array(), view_at := NAN) -> void:
	if is_finite(plan.flat_y):
		return
	var center: int = clampi(floori(s / CHUNK), 0, CHUNKS - 1)
	var view := center if is_nan(view_at) else clampi(floori(view_at/CHUNK),0,CHUNKS-1)
	var visible: Dictionary = {}
	var support: Dictionary = {}
	for index in range(maxi(0, center-2), mini(CHUNKS, center+4)):
		support[index] = true
		visible[index] = true
	for index in range(maxi(0,view-2),mini(CHUNKS,view+4)):
		visible[index] = true
		support[index] = true
	for progress in occupied:
		var index: int = clampi(floori(progress / CHUNK), 0, CHUNKS - 1)
		for near in range(maxi(0,index-1),mini(CHUNKS,index+2)):
			support[near] = true
	for index in support:
		if not _ground_bodies.has(index):
			_build_ground_collision(index)
	_stream_horizon(view)
	for index in visible:
		if not _chunks.has(index):
			_chunks[index] = _build(index)
	for index in _chunks.keys():
		if not visible.has(index):
			var node: Node3D = _chunks[index]
			remove_child(node)
			node.queue_free()
			_chunks.erase(index)
	for index in _ground_bodies.keys():
		if not support.has(index):
			var body: StaticBody3D = _ground_bodies[index]
			remove_child(body)
			body.queue_free()
			_ground_bodies.erase(index)
			_ground_grids.erase(index)

func _stream_horizon(center: int) -> void:
	for index in range(center - HORIZON_CHUNKS, center + HORIZON_CHUNKS + 1):
		if not _horizon.has(index):
			_horizon[index] = _build_horizon(index)
	for index in _horizon.keys():
		if absi(index - center) > HORIZON_CHUNKS:
			var node: Node3D = _horizon[index]
			remove_child(node)
			node.queue_free()
			_horizon.erase(index)

func _build_horizon(index: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Horizon%d" % index
	add_child(root)
	var cap := index < 0 or index >= CHUNKS
	var columns: Array[float] = []
	for i in range(HORIZON_COLUMNS.size() - 1, -1, -1):
		columns.append(-HORIZON_COLUMNS[i])
	if cap:
		for x: float in SECTIONS:
			if absf(x) < RoutePlan.WIDTH:
				columns.append(x)
	for x: float in HORIZON_COLUMNS:
		columns.append(x)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 54 if not cap or index in [-1, CHUNKS] else 18
	var from := index * CHUNK
	var stride := columns.size()
	var rows: Array[float] = []
	var vertices: PackedVector3Array = PackedVector3Array()
	for row in steps + 1:
		var s := from + CHUNK * row / steps
		rows.append(s)
		var end_s: float = clampf(s, 0.0, RoutePlan.LENGTH)
		for x in columns:
			var distance: float = maxf(absf(x) - RoutePlan.WIDTH, absf(s - end_s))
			var edge_color := plan.color(end_s, clampf(x, -RoutePlan.WIDTH, RoutePlan.WIDTH))
			var color := edge_color.lerp(Color("49634b"), smoothstep(1.0, 140.0, distance))
			color.a = 0.0
			surface.set_color(color.srgb_to_linear())
			surface.set_uv(Vector2(x,s))
			var vertex: Vector3 = _horizon_point(s, x)
			vertices.append(vertex)
			surface.add_vertex(vertex)
	for row in steps:
		for col in range(stride - 1):
			if not cap and columns[col] < 0.0 and columns[col + 1] > 0.0:
				continue
			var i := row * stride + col
			for corner in [i, i + stride + 1, i + 1, i, i + stride, i + stride + 1]:
				surface.add_index(corner)
	surface.generate_normals()
	var backdrop: MeshInstance3D = MeshInstance3D.new()
	backdrop.mesh = surface.commit()
	backdrop.material_override = _terrain_material
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(backdrop)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, index, "horizon"])
	var points: Dictionary = {}
	for row in range(4, int(CHUNK), 9):
		for band in range(-7, 8):
			if not cap and band == 0:
				continue
			if rng.randf() > density:
				continue
			var x := signf(band) * (34.0 + absi(band) * 13.0) + rng.randf_range(-6.0, 6.0)
			var s := from + row + rng.randf_range(-3.5, 3.5)
			var id := "CommonTree_4" if rng.randf() < 0.68 else "PalmTree_1"
			var scale_factor := rng.randf_range(1.3, 2.7)
			var yaw := rng.randf_range(0.0, TAU)
			if absf(x) < 92.0:
				scale_factor *= 1.0 - _vista(s, x) * 0.56
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale_factor)
			if not points.has(id):
				points[id] = []
			points[id].append(Transform3D(basis, _horizon_point(s, x) - Vector3.UP * 0.9))
	_render_scatter(root, points, false, [rows, columns, vertices])
	return root

func _horizon_point(s: float, x: float) -> Vector3:
	var end_s: float = clampf(s, 0.0, RoutePlan.LENGTH)
	var edge_x: float = clampf(x, -RoutePlan.WIDTH, RoutePlan.WIDTH)
	var world_x := plan.center_x(end_s) + x
	var d: float = maxf(absf(x - edge_x), absf(s - end_s))
	var fade: float = smoothstep(0.0, 36.0, d)
	var hills := _horizon_noise.get_noise_2d(world_x * 0.76, s * 0.9) * 21.0
	var ridges := absf(_horizon_noise.get_noise_2d(world_x * 0.48 + 470.0, s * 0.55)) * 35.0
	var basin := _vista(s, x) * (1.0 - smoothstep(52.0, 135.0, d))
	var horizon_relief := 8.0 + hills + ridges + smoothstep(60.0, 220.0, d) * 21.0 - basin * 17.0
	return Vector3(world_x, plan.height(end_s, edge_x) + fade * horizon_relief, -s)

func _vista(s: float, x: float) -> float:
	var section := plan.segments[plan.index_at(s)]
	if section["id"] not in ["bluffs", "ridge", "ravine"] or signf(x) != float(section["side"]):
		return 0.0
	return 1.0 - smoothstep(12.0, 88.0, absf(s - float(section["branch_at"])))

func _build_ground_collision(index: int) -> void:
	var from := index * CHUNK
	var to := from + CHUNK
	var rows: Array[float] = []
	for i in 55:
		rows.append(lerpf(from, to, i / 54.0))
	var section := plan.segments[plan.index_at(from + 0.1)]
	var challenge_at: float = float(section["obstacle_at"])
	for offset in [-8.5, -6.0, -4.5, -3.5, -2.7, -2.25, -1.0, 0.0, 1.0, 2.25, 2.7, 3.5, 4.5, 6.0, 8.5]:
		var sample := challenge_at + float(offset)
		if sample > from and sample < to:
			rows.append(sample)
	var branch_at: float = float(section["branch_at"])
	if plan.side_gap(section) > 0.0:
		for offset in [-3.0,-2.1,-1.55,-0.7,0.0,0.7,1.55,2.1,3.0]:
			var sample := branch_at + float(offset)
			if sample > from and sample < to:
				rows.append(sample)
	rows.sort()
	var clean_rows: Array[float] = []
	for row in rows:
		if clean_rows.is_empty() or row - clean_rows.back() > 0.0001:
			clean_rows.append(row)
	var vertices: PackedVector3Array = PackedVector3Array()
	for distance in clean_rows:
		for lateral in SECTIONS:
			vertices.append(plan.point(distance,lateral))
	_ground_grids[index] = [clean_rows, SECTIONS, vertices]
	var stride := SECTIONS.size()
	var faces: PackedVector3Array = PackedVector3Array()
	for row in range(clean_rows.size()-1):
		for col in range(stride-1):
			var a := row * stride + col
			var b := a+1
			var d := a+stride
			var c := d+1
			for corner in [a,c,b,a,d,c]:
				faces.append(vertices[corner])
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "TerrainCollision%d" % index
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(collider)
	add_child(body)
	_ground_bodies[index] = body

func _build(index: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Chunk%d" % index
	add_child(root)
	var from := index * CHUNK
	var to := from + CHUNK
	var grid: Array = _ground_grids[index]
	var rows: Array = grid[0]
	var vertices: PackedVector3Array = grid[2]
	var section := plan.segments[plan.index_at(from+0.1)]
	var challenge_at: float = float(section["obstacle_at"])
	var branch_at: float = float(section["branch_at"])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stride := SECTIONS.size()
	for row in range(rows.size() - 1):
		for col in range(stride - 1):
			var a := row * stride + col
			var b := a + 1
			var d := a + stride
			var c := d + 1
			for corner in [a, c, b, a, d, c]:
				var point: Vector2 = Vector2(SECTIONS[corner % stride],rows[floori(float(corner) / stride)])
				var color := plan.color(point.y,point.x).srgb_to_linear()
				color.a = plan.wetness(point.y,point.x)
				surface.set_color(color)
				surface.set_uv(point)
				surface.add_vertex(vertices[corner])
	surface.generate_normals()
	var mesh := surface.commit()
	var ground: MeshInstance3D = MeshInstance3D.new()
	ground.mesh = mesh
	ground.material_override = _terrain_material
	root.add_child(ground)
	_scatter(root, index, from, to, section, grid)
	var roadside_trees: Dictionary = {}
	for row in range(9, 78, 13):
		var at := from + row
		var side := -1.0 if (row + index) % 2 else 1.0
		if section["id"] not in ["ridge", "grove", "canopy", "bluffs"] or _at_checkpoint(at, side * 3.9, section):
			continue
		_plant(roadside_trees, "CommonTree_2", at, side * 3.92, 0.72, float(row))

	if challenge_at >= from and challenge_at < to and section["id"] not in ["arrival", "exit"]:
		_landmark(root, section)
	if branch_at >= from and branch_at < to:
		var side: float = float(section["side"])
		var gap := plan.side_gap(section)
		var s := branch_at + (5.2 if gap > 0.0 else 0.0)
		var offset := plan.branch_width(s, section) * side
		var point := plan.point(s,offset)
		match section["id"]:
			"ridge", "bluffs", "ravine":
				_lookout(root, point)
			"canopy", "grove":
				_campsite(root, point)
			_:
				_shelter(root, point, index % 2 == 0)
		var stash: Dictionary = {}
		_plant(stash, "Radio", s-0.4, offset+0.8, 0.9, 0.25)
		_plant(stash, "GasCan", s+0.9, offset-1.1, 0.9, -0.6)
		_plant(stash, "Backpack", s+1.4, offset+1.1, 1.15, 1.1)
		_plant(stash, "Rock_Moss_3", s-1.5, offset+2.8, 1.3, 1.6)
		_render_scatter(root,stash)

	var checkpoint := floori(from / RoutePlan.SEGMENT) + 1
	var checkpoint_at: float = RouteRescue.checkpoint_s(checkpoint)
	if checkpoint < plan.segments.size() and checkpoint_at >= from and checkpoint_at < to:
		_checkpoint_camp(root, checkpoint)

	if index == CHUNKS - 1:
		_landmark(root, {"id": "exit", "challenge": "", "seed": section["seed"], "obstacle_at": RoutePlan.LENGTH - 19.0})
		_shelter(root, plan.point(RoutePlan.LENGTH - 7.0, 6.0), true)
	if index == 0:
		_checkpoint_camp(root, 0)
	_render_scatter(root, roadside_trees, true, grid)
	return root

func model_parts(id: String) -> Array:
	if _assets.has(id):
		return _assets[id]
	var data: Dictionary = Content.definition("prop", id.to_lower())
	var scene: PackedScene = Content.model(data.get("glb", ""))
	var tree: bool = data.has("trunk_radius")
	var fit_height: float = float(data.get("fit_height", 0.0))
	var parts: Array = []
	if scene:
		var root := scene.instantiate() as Node3D
		var bounds: AABB = AABB()
		for node in root.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := node as MeshInstance3D
			if not mesh_node.mesh:
				continue
			var transform := mesh_node.transform
			var parent := mesh_node.get_parent() as Node3D
			while parent and parent != root:
				transform = parent.transform * transform
				parent = parent.get_parent() as Node3D
			var box := transform * mesh_node.get_aabb()
			bounds = box if parts.is_empty() else bounds.merge(box)
			var mesh := _paint_tree(mesh_node.mesh) if tree else mesh_node.mesh
			var trunk: ConcavePolygonShape3D = _collision_mesh(mesh_node.mesh, true) if tree else null
			parts.append([mesh, transform, trunk])
		root.free()
		if not parts.is_empty() and fit_height > 0.0:
			var scale_factor: float = fit_height / maxf(bounds.size.y, 0.01)
			# The authored tree origin is at the trunk; an asymmetric crown can put
			# its bounding-box center metres away from the actual foot of the tree.
			var center := Vector3.ZERO if tree else bounds.get_center()
			var normalize: Transform3D = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale_factor), -Vector3(center.x, bounds.position.y, center.z) * scale_factor)
			for part in parts:
				part[1] = normalize * part[1]
	_assets[id] = parts
	return parts

func ground_surface_y(position: Vector3) -> float:
	var height: float = ground_sample_y(position)
	return position.y if is_nan(height) else height

func ground_sample_y(position: Vector3) -> float:
	var index: int = clampi(floori(-position.z / CHUNK),0,CHUNKS-1)
	return _sample_grid(position,_ground_grids[index]) if _ground_grids.has(index) else NAN

func _ground_height(position: Vector3, grid: Array) -> float:
	var height: float = _sample_grid(position,grid)
	return position.y if is_nan(height) else height

# Intersect the triangles in plan view, where each row has the same world Z.
# Use the projected row edges, rather than recomputing the curved centerline.
func _sample_grid(position: Vector3, grid: Array) -> float:
	var rows: Array = grid[0]
	var stride: int = grid[1].size()
	var vertices: PackedVector3Array = grid[2]
	var distance := -position.z
	if distance < float(rows.front()) or distance > float(rows.back()):
		return NAN
	var row: int = clampi(rows.bsearch(distance)-1,0,rows.size()-2)
	var t: float = inverse_lerp(rows[row],rows[row+1],distance)
	var offset := row*stride
	var left := vertices[offset].lerp(vertices[offset+stride],t)
	var right := vertices[offset+stride-1].lerp(vertices[offset+2*stride-1],t)
	if position.x < left.x or position.x > right.x:
		return NAN
	var lo: int = 0
	var hi := stride-1
	while hi-lo > 1:
		var column := (lo+hi) >> 1
		var edge := vertices[offset+column].lerp(vertices[offset+stride+column],t)
		if position.x < edge.x:
			hi = column
			right = edge
		else:
			lo = column
			left = edge
	var diagonal := vertices[offset+lo].lerp(vertices[offset+stride+hi],t)
	var a := left if position.x < diagonal.x else diagonal
	var b := diagonal if position.x < diagonal.x else right
	return lerpf(a.y,b.y,inverse_lerp(a.x,b.x,position.x)) if b.x-a.x > 0.00001 else a.y

func dress_authored(dressing: Node3D, render: bool) -> void:
	var meshes: Dictionary = {}
	var scatter: Dictionary = {}
	for placement: Node3D in dressing.get_children():
		var collision: String = placement.get_meta("collision", "")
		if placement is Marker3D:
			var model: String = placement.get_meta("model", "")
			if model.is_empty():
				continue
			if not collision.is_empty():
				for part: Array in model_parts(model):
					var shape: ConcavePolygonShape3D = part[2] if collision == "trunk" else _collision_mesh(part[0], false)
					_attach_solid(dressing, placement.transform * (part[1] as Transform3D), shape)
			if render:
				if not scatter.has(model):
					scatter[model] = []
				scatter[model].append(placement.transform)
			continue
		for node: MeshInstance3D in placement.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = node.mesh
			if not mesh is ArrayMesh:
				continue
			if not collision.is_empty():
				_attach_solid(node, Transform3D.IDENTITY, _collision_mesh(mesh, collision == "trunk"))
			if render and collision == "trunk":
				if not meshes.has(mesh):
					meshes[mesh] = _paint_tree(mesh)
				node.mesh = meshes[mesh]
	if render:
		_render_scatter(dressing, scatter)

func _collision_mesh(mesh: ArrayMesh, trunk_only: bool) -> ConcavePolygonShape3D:
	var cache: Dictionary = _trunk_shapes if trunk_only else _solid_shapes
	if cache.has(mesh):
		return cache[mesh]
	var shape: ConcavePolygonShape3D
	if not trunk_only:
		shape = mesh.create_trimesh_shape()
	else:
		var faces: PackedVector3Array = PackedVector3Array()
		for surface in mesh.get_surface_count():
			var material: Material = mesh.surface_get_material(surface)
			if not material or material.resource_name in ["Green", "DarkGreen"]:
				continue
			if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays: Array = mesh.surface_get_arrays(surface)
			var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_INDEX].is_empty():
				faces.append_array(positions)
			else:
				for index: int in arrays[Mesh.ARRAY_INDEX]:
					faces.append(positions[index])
		if not faces.is_empty():
			shape = ConcavePolygonShape3D.new()
			shape.set_faces(faces)
	cache[mesh] = shape
	return shape

func _attach_solid(parent: Node3D, pose: Transform3D, shape: ConcavePolygonShape3D) -> void:
	if not shape:
		return
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "SolidDressing"
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = pose
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)

func _paint_tree(mesh: Mesh) -> Mesh:
	var painted := mesh.duplicate() as ArrayMesh
	for surface in painted.get_surface_count():
		var source := painted.surface_get_material(surface) as StandardMaterial3D
		if not source:
			continue
		var name := source.resource_name
		if not _tree_materials.has(name):
			var brush: ShaderMaterial = ShaderMaterial.new()
			brush.shader = preload("res://src/route/route_tree.gdshader")
			brush.set_shader_parameter("brush_masks", preload("res://assets/route/ground_brush_masks.png"))
			brush.set_shader_parameter("pigment", source.albedo_color)
			brush.set_shader_parameter("foliage", name in ["Green", "DarkGreen"])
			_tree_materials[name] = brush
		painted.surface_set_material(surface, _tree_materials[name])
	return painted

func _scatter(root: Node3D, index: int, from: float, to: float, section: Dictionary, grid: Array) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([int(section["seed"]), index])
	var selections: Array = RoutePlan.THEMES[section["id"]]["plants"]
	var points: Dictionary = {}
	var tall_models: Dictionary[String, bool] = {}
	for id: String in selections:
		tall_models[id] = float(Content.definition("prop", id.to_lower()).get("fit_height", 0.0)) > 3.0
	for row in range(2, int(to - from), 4):
		for slot in range(-32, 33, 4):
			var s := from + row + rng.randf_range(-1.35, 1.35)
			var x := float(slot) + rng.randf_range(-1.15, 1.15)
			var choice := rng.randf()
			var id: String = selections[rng.randi_range(0, selections.size() - 1)]
			var tall: bool = tall_models[id]
			var scale_factor := rng.randf_range(0.72, 1.3)
			var yaw := rng.randf_range(0.0, TAU)
			var branch := plan.branch_width(s, section) * float(section["side"])
			var cluster := sin(s * 0.11 + float(slot) * 0.34) * 0.19
			if _at_checkpoint(s, x, section):
				continue
			if absf(x) < (5.25 if tall else 2.8) or absf(x - branch) < 3.6:
				continue
			if absf(s - float(section["branch_at"])) < 5.0 and absf(x - branch) < 8.0:
				continue
			if choice > clampf(density * (0.58 + cluster), 0.0, 1.0):
				continue
			if not points.has(id):
				points[id] = []
			points[id].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale_factor), plan.point(s, x)))
	_jungle_layers(points, rng, from, to, section)
	_render_scatter(root, points, true, grid)
	var grass: Dictionary = {}
	_ground_grass(grass, index, from, to, section)
	_render_scatter(root, grass, false)

func _ground_grass(points: Dictionary, index: int, from: float, to: float, section: Dictionary) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, index, "grass"])
	var obstacle: float = float(section["obstacle_at"])
	var wet: bool = section["challenge"] in ["traction", "bridge", "ford"]
	var water_level := plan.grade(obstacle) + 0.23
	for row in range(1, int(to - from)):
		for lane in range(-22, 23):
			var s := from + row + rng.randf_range(-0.42, 0.42)
			var x := float(lane) * 1.12 + rng.randf_range(-0.51, 0.51)
			if _at_checkpoint(s, x, section):
				continue
			if wet and absf(s - obstacle) < 9.7 and plan.height(s, x) < water_level:
				continue
			var branch := plan.branch_width(s, section) * float(section["side"])
			var track: float = minf(absf(x), absf(x - branch))
			var growth: float = smoothstep(1.05, 3.1, track)
			var patch := 0.79 + 0.16*sin(s*0.18+x*0.52) + 0.11*cos(s*0.42-x*0.37)
			if rng.randf() > clampf(density * patch * lerpf(0.16,1.19,growth),0.0,1.0):
				continue
			var scale := rng.randf_range(0.62,1.36) * lerpf(0.27,1.06,growth)
			var point := plan.point(s, x) - Vector3.UP*0.065
			var basis := Basis(Vector3.UP,rng.randf_range(0.0,TAU)).scaled(Vector3(scale*1.32,scale,scale*1.32))
			if not points.has("JungleGrass"):
				points["JungleGrass"] = []
			points["JungleGrass"].append(Transform3D(basis,point))

func _render_scatter(root: Node3D, points: Dictionary, shadows: bool = true, grid: Array = []) -> void:
	for id: String in points:
		var data: Dictionary = Content.definition("prop", id.to_lower())
		var trunk_radius: float = float(data.get("trunk_radius", 0.0))
		var cells: Dictionary = {}
		for placement: Transform3D in points[id]:
			if trunk_radius > 0.0 and not grid.is_empty():
				var trunk_scale := placement.basis.y.length()
				var ground: float = _ground_height(placement.origin, grid)
				var support := ground
				for offset in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
					support = minf(support,_ground_height(placement.origin + offset*0.35*trunk_scale,grid))
				var s := -placement.origin.z
				var lateral: float = absf(placement.origin.x - plan.center_x(s))
				var section: Dictionary = plan.segments[plan.index_at(s)]
				var crossing: float = float(section["obstacle_at"])
				var flooded: bool = section["challenge"] in ["ford","traction"] and absf(s-crossing) < 8.0 and lateral < 27.0
				if flooded and (support < plan.grade(crossing)+0.26 or ground-support > 0.52):
					continue
				placement.origin.y = support - 0.28 * trunk_scale
				if shadows:
					_tree_collider(root, placement, trunk_radius * trunk_scale, float(data["fit_height"]) * trunk_scale * 0.56)
			var at := placement.origin
			var cell: Vector2i = Vector2i(floori(at.x / SCATTER_CELL),floori(at.z / SCATTER_CELL))
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(placement)
		for part in _scatter_parts(id):
			for placements: Array in cells.values():
				var instances: MultiMesh = MultiMesh.new()
				instances.transform_format = MultiMesh.TRANSFORM_3D
				instances.mesh = part[0]
				instances.instance_count = placements.size()
				for i in instances.instance_count:
					instances.set_instance_transform(i, placements[i] * part[1])
				var batch: MultiMeshInstance3D = MultiMeshInstance3D.new()
				batch.multimesh = instances
				if not shadows:
					batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if id == "JungleGrass":
					batch.visibility_range_end = GRASS_RANGE
					batch.visibility_range_end_margin = 12.0
					batch.extra_cull_margin = 0.22
				root.add_child(batch)

func _tree_collider(root: Node3D, placement: Transform3D, radius: float, height: float) -> void:
	var trunk: CylinderShape3D = CylinderShape3D.new()
	trunk.radius = radius
	trunk.height = height
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = trunk
	shape.position.y = trunk.height * 0.5
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 0
	root.add_child(body)
	body.transform = Transform3D(placement.basis.orthonormalized(), placement.origin)
	body.add_child(shape)

func _jungle_layers(points: Dictionary, rng: RandomNumberGenerator, from: float, to: float, section: Dictionary) -> void:
	var cover: float = float(RoutePlan.THEMES[section["id"]].get("jungle_cover", 0.78))
	var obstacle: float = float(section["obstacle_at"])
	var crossing: bool = section["challenge"] in ["bridge", "traction", "ford"]
	for row in range(1, int(to - from), 2):
		for side in [-1.0, 1.0]:
			var s := from + row + rng.randf_range(-0.85, 0.85)
			var branch := plan.branch_width(s, section) * float(section["side"])
			var patch := 0.79 + 0.25 * sin(s * 0.21 + side * 2.1) + 0.15 * sin(s * 0.69)
			for band in 5:
				var x: float = side * (2.7 + band * 2.8 + rng.randf_range(-0.48, 1.55))
				if _at_checkpoint(s, x, section):
					continue
				if absf(branch) > 2.0 and absf(x - branch) < 2.5:
					continue
				if absf(s - float(section["branch_at"])) < 6.0 and absf(x - branch) < 7.5:
					continue
				if crossing and absf(s - obstacle) < 5.6 and absf(x) < 14.0:
					continue
				if absf(s - obstacle) < 6.0 and absf(x) < 4.5:
					continue
				if rng.randf() > density * cover * patch:
					continue
				var pool := ["Fern", "Fern", "Plant_1", "Plant_3", "Plant_4", "Plant_5", "Bush_2", "Flowers", "PalmTree_3"]
				var id: String = pool[rng.randi_range(0, 7 if band == 0 else 8)]
				var size := rng.randf_range(0.85, 1.5)
				if band == 0:
					size *= 0.76
				_plant(points, id, s, x, size, rng.randf_range(0.0, TAU))
			# Layer the canopy separately so the jeep still has a clear floor envelope.
			var trunk_x: float = side * rng.randf_range(5.8, 9.5)
			if floori(row * 0.5) % 3 != (0 if side < 0 else 1) or rng.randf() > density * cover:
				continue
			if _at_checkpoint(s, trunk_x, section) or absf(trunk_x - branch) < 3.3 or (crossing and absf(s - obstacle) < 9.0):
				continue
			var tree := "CommonTree_4" if rng.randf() < 0.72 else "PalmTree_1"
			_plant(points, tree, s, trunk_x, rng.randf_range(1.35, 2.1), rng.randf_range(0, TAU), side * rng.randf_range(0.12, 0.32))
			if tree == "CommonTree_4":
				_plant(points, "Lianas", s, trunk_x - side * 1.9, rng.randf_range(0.78, 1.18), rng.randf_range(0, TAU))
				if cover > 0.85 and rng.randf() < 0.70:
					_plant(points, "Lianas", s + 1.7, trunk_x - side * 2.68, rng.randf_range(0.68, 0.94), rng.randf_range(0, TAU))

func _at_checkpoint(s: float, x: float, section: Dictionary) -> bool:
	if section["id"] == "arrival" and absf(s - RouteRescue.checkpoint_s(0)) < 8.5 and x > 5.0 and x < 18.0:
		return true
	return section["id"] != "exit" and absf(x - RouteRescue.CHECKPOINT_SIDE * float(section["side"])) < 6.5 and absf(s - float(section["start"]) - RoutePlan.SEGMENT + RouteRescue.CHECKPOINT_LEAD) < 7.0

func _plant(points: Dictionary, id: String, s: float, x: float, size: float, yaw: float, lean: float = 0.0) -> void:
	if not points.has(id):
		points[id] = []
	var basis := (Basis(Vector3.BACK, lean) * Basis(Vector3.UP, yaw)).scaled(Vector3.ONE * size)
	points[id].append(Transform3D(basis, plan.point(s, x)))

func _scatter_parts(id: String) -> Array:
	if id not in ["Fern", "Lianas", "JungleGrass"]:
		return model_parts(id)
	if not _jungle_meshes.has(id):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		match id:
			"Fern":
				_fern(surface)
			"Lianas":
				_lianas(surface)
			"JungleGrass":
				_blades(surface)
		surface.generate_normals()
		if id == "JungleGrass":
			var wind: ShaderMaterial = ShaderMaterial.new()
			wind.shader = preload("res://src/route/route_grass.gdshader")
			surface.set_material(wind)
		else:
			var material: StandardMaterial3D = StandardMaterial3D.new()
			material.vertex_color_use_as_albedo = true
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			surface.set_material(material)
		_jungle_meshes[id] = surface.commit()
	return [[_jungle_meshes[id], Transform3D.IDENTITY]]

func _fern(surface: SurfaceTool) -> void:
	for frond in 8:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, frond * TAU / 8.0)
		var side := axis.cross(Vector3.UP)
		var reach := 1.18 + 0.23 * sin(frond * 3.2)
		var height := 0.95 + 0.36 * cos(frond * 2.3)
		for leaf in range(1, 10):
			var t := leaf * 0.1
			var center := axis * (reach * t) + Vector3.UP * (sin(t * 2.4) * height + t * 0.24)
			var width := 0.32 * sin(PI * t) + 0.048
			for direction in [-1.0, 1.0]:
				var tip: Vector3 = center + side * (width * direction) + axis * 0.145 - Vector3.UP * 0.065
				_leaf(surface, center - axis * 0.08, tip, center + axis * 0.085, Color("338147") if frond % 2 else Color("50924a"))
		_leaf(surface, Vector3.UP * 0.04, axis * reach + Vector3.UP * (sin(2.4) * height + 0.24), axis * 0.22 + side * 0.027 + Vector3.UP * height * 0.45, Color("578749"))

func _lianas(surface: SurfaceTool) -> void:
	for strand in 5:
		var start: Vector3 = Vector3(sin(strand * 2.1) * 1.1, 8.4 - strand * 0.35, cos(strand * 2.1) * 1.3)
		var previous := start
		for step in range(1, 15):
			var current := start + Vector3(sin(step * 0.6 + strand) * 0.16, -step * (0.26 + strand * 0.065), cos(step * 0.5) * 0.13)
			for axis in [Vector3.RIGHT, Vector3.BACK]:
				var width: Vector3 = axis * 0.027
				_leaf(surface, previous - width, current - width, current + width, Color("506235"))
				_leaf(surface, previous - width, current + width, previous + width, Color("506235"))
			if step % 2 == 0:
				var tip := current + Vector3(0.26 * (1 if step % 4 == 0 else -1), -0.29, 0.19)
				_leaf(surface, current, tip, current + Vector3(0.02, -0.24, 0.02), Color("47854b"))
			previous = current

func _blades(surface: SurfaceTool) -> void:
	for i in 8:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, float(i) * 2.4)
		var side := axis.cross(Vector3.UP)
		var h := 0.22 + 0.42 * absf(sin(i * 2.42 + 0.7))
		var root := axis * (0.023 + 0.14 * absf(cos(i * 1.82)))
		var waist := root + Vector3.UP * h * 0.64 + axis * h * 0.15
		var tip := root + Vector3.UP * h + axis * h * 0.37
		var width := 0.026 + 0.010 * absf(sin(i * 1.21))
		var dark := Color("416831").lerp(Color("75953f"), absf(cos(i * 3.26)))
		_leaf(surface, root - side * width, root + side * width, waist + side * width * 0.54, dark)
		_leaf(surface, root - side * width, waist + side * width * 0.54, waist - side * width * 0.54, dark)
		_leaf(surface, waist - side * width * 0.54, waist + side * width * 0.54, tip, dark.lightened(0.16))

func _leaf(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	for vertex in [a, b, c]:
		surface.set_color(color.srgb_to_linear())
		surface.add_vertex(vertex)

func _landmark(root: Node3D, section: Dictionary) -> void:
	var landmarks := RouteLandmarks.new(plan, root, section, ground_sample_y)
	landmarks.build()
	_render_scatter(root, landmarks.models)

func _shelter(root: Node3D, position: Vector3, intact: bool) -> void:
	var wood: Color = Color("74513b")
	for corner in [Vector3(-2, 1, -1.4), Vector3(2, 1, -1.4), Vector3(-2, 1, 1.4), Vector3(2, 1, 1.4)]:
		MK.part(root, MK.box(Vector3(0.2, 2.5, 0.2)), wood, position + corner)
	for row in (7 if intact else 4):
		MK.part(root, MK.box(Vector3(4.5, 0.17, 0.46)), Color("857052"), position + Vector3(0, 2.35, -1.5 + row * 0.49), Vector3(8.0, 0, 0))
	MK.part(root, MK.box(Vector3(4.2, 0.12, 3.1)), wood, position + Vector3.UP * 0.04)

func _lookout(root: Node3D, position: Vector3) -> void:
	var timber: Color = Color("997959")
	for i in 11:
		MK.part(root, MK.box(Vector3(3.6, 0.17, 0.28)), timber.lightened((i % 3) * 0.035), position + Vector3(0, 0.13, i * 0.28 - 1.4))
	for z in [-1.48, 1.48]:
		for x in [-1.65, 1.65]:
			MK.part(root, MK.box(Vector3(0.13, 1.2, 0.13)), timber.darkened(0.2), position + Vector3(x, 0.65, z))
		MK.part(root, MK.box(Vector3(3.42, 0.12, 0.14)), timber, position + Vector3(0, 1.19, z))

func _checkpoint_camp(root: Node3D, index: int) -> void:
	RouteRescue.build_checkpoint(root, plan, index)
	var s: float = RouteRescue.checkpoint_s(index)
	var side: float = RouteRescue.camp_side(plan, index)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, index, "camp"])
	var decoration: Dictionary = {}
	var fire_scene := plan.point(s + 2.7, side * 11.6)
	_plant(decoration, "Bonfire_Fire", s + 2.7, side * 11.6, 1.0, 0.0)
	for tent in (2 if index == 0 or index % 3 == 0 else 1):
		var at := s + 4.1 + tent * 3.4 + rng.randf_range(-0.8, 0.8)
		var offset := side * (12.7 + tent * 1.55 + rng.randf_range(-0.6, 0.6))
		_plant(decoration, "Tent", at, offset, rng.randf_range(0.91, 1.17), side * rng.randf_range(0.3, 1.8))
	_plant(decoration, "FirstAidKit_Hard", s-1.12, side*10.00, 1.0, 0.48)
	_plant(decoration, "Radio", s-0.63, side*10.88, 1.0, 0.29)
	_plant(decoration, "Backpack", s+3.92, side*12.38, 0.90, 0.64)
	_plant(decoration, "GasCan", s-1.72, side*9.92, 1.0, 0.87)
	_plant(decoration, "WaterBottle_2", s+1.1, side*13.32, 1.0, 0.4)
	_plant(decoration, "Pot", s+2.36, side*12.18, 1.0, -0.2)
	for i in 4:
		_plant(decoration, "Rock_Moss_4", s-2.9 + i*0.71, side*(5.5+i*0.86),0.21,0.56*i)
	_render_scatter(root, decoration)
	for i in (3 if index == 0 else 2):
		var angle := TAU * i / 3.0 + rng.randf_range(0.08, 0.72)
		var at := s + 2.7 + cos(angle) * 1.52
		var x := side * 11.6 + sin(angle) * 1.62
		var location := plan.point(at, x)
		MK.part(root, MK.cyl(0.20, 0.23, 1.04, 9), Color("74533a"), location + Vector3.UP * 0.16, Vector3(90, rad_to_deg(angle), 0))
	for i in 3:
		var x := side * (10.1 + i * 0.34)
		var at := plan.point(s - 2.55 + i * 0.31, x) + Vector3.UP * 0.24
		MK.part(root, MK.box(Vector3(0.51, 0.48, 0.49)), Color("96704c").darkened(i * 0.08), at, Vector3(0, i * 14, 0))
	var warmth: OmniLight3D = OmniLight3D.new()
	warmth.light_color = Color("ffb266")
	warmth.light_energy = 0.76
	warmth.omni_range = 4.6
	root.add_child(warmth)
	warmth.position = fire_scene + Vector3.UP * 0.62

func _campsite(root: Node3D, position: Vector3) -> void:
	for i in 7:
		var angle := TAU * i / 7.0
		var pos := position + Vector3(cos(angle) * 0.47, 0.09, sin(angle) * 0.47)
		MK.part(root, MK.sphere(0.19, 0.2, 6), Color("66655a"), pos)
	var tent: MeshInstance3D = MK.part(root, MK.prism(Vector3(2.4, 1.7, 2.8)), Color("a7875f"), position + Vector3(2, 0.81, -1.17))
	tent.rotation.y = 0.42
