class_name RouteVehicle extends CharacterBody3D

const TOP_SPEED: float = 4.65
const GEAR_LIMITS := {-1: 2.8, 0: 0.0, 1: 4.65, 2: 8.5, 3: 13.0}
var size: Vector3
var seat_order: Array[int] = []
var _seats: Array[Transform3D] = []
var _parts: Dictionary
var _rig: Dictionary
var missing_parts: Array[String] = []
var _part_meshes: Dictionary = {}
var _part_damage: Dictionary = {}
var gear: int = 1:
	set(value):
		gear = value
		if _gear_display:
			_gear_display.text = "R" if gear < 0 else ("N" if gear == 0 else str(gear))
var _gear_display: Label3D
var falling_speed: float = 0.0
var progress: float = 5.0
var speed: float = 0.0
var lateral: float = 0.0
var blocking_body: Object
var impact: Vector3 = Vector3.ZERO
var glass_broken: bool = false
var _glass: MeshInstance3D
var _glass_shape: CollisionShape3D
var _last_velocity: Vector3 = Vector3.ZERO
var _door_pivots: Array[Node3D] = []
var _door_colliders: Array[CollisionShape3D] = []
var cabin_motion: Vector3 = Vector3.ZERO
var _visual: Node3D
var _chassis: CollisionShape3D
var _rear_wheels: Array[Node3D] = []
var _front_wheels: Array[Node3D] = []
var _last_wheel_position: Vector3 = Vector3.ZERO
var _wheel_position_known: bool = false
var _bed: AnimatableBody3D
var _bed_center: Vector3
const BED_LAYER: int = 4
const CARGO_LAYER: int = 8
const FINISH := preload("res://src/route/route_vehicle_finish.gdshader")
const BRUSH_MASKS := preload("res://assets/route/ground_brush_masks.png")
static var _finishes: Dictionary = {}

func _init(rig_id: String = "jeep") -> void:
	_rig = Content.definition("vehicle_rig", rig_id)
	if rig_id != "jeep":
		_rig.merge(Content.definition("vehicle_rig", "jeep"), false)
	size = _vector(_rig["size"])
	_bed_center = _vector(_rig["bed"])
	for slot: float in _rig["seat_order"]:
		seat_order.append(int(slot))
	for seat: Dictionary in _rig["seats"]:
		_seats.append(Transform3D(Basis(Vector3.UP, deg_to_rad(float(seat["yaw"]))), _vector(seat["position"])))
	_parts = _rig["parts"]

static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

static func _finish(paint: Color, grime: float, rubber: bool = false) -> ShaderMaterial:
	var key := [paint, grime, rubber]
	if not _finishes.has(key):
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = FINISH
		material.set_shader_parameter("brush_masks", BRUSH_MASKS)
		material.set_shader_parameter("paint", paint)
		material.set_shader_parameter("grime", grime)
		material.set_shader_parameter("rubber", rubber)
		_finishes[key] = material
	return _finishes[key]

func _panel(parent: Node3D, size: Vector3, paint: Color, at: Vector3, grime: float) -> MeshInstance3D:
	var mesh: MeshInstance3D = MK.part(parent, MK.box(size), paint, at)
	mesh.material_override = _finish(paint, grime)
	if DisplayServer.get_name() != "headless":
		mesh.set_instance_shader_parameter("variation", (at.x * 0.27 + at.z * 0.19))
	return mesh

func _mount_wheel(parent: Node3D, side: float) -> void:
	var scene: PackedScene = Content.prop(_rig["wheel_model"])
	if not scene:
		return
	var art := scene.instantiate() as Node3D
	parent.add_child(art)
	if side < 0.0:
		art.rotation.y = PI
	for child in art.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		for surface in mesh.get_surface_override_material_count():
			var raw := mesh.mesh.surface_get_material(surface)
			var steel := raw and raw.resource_name == "PressedSteel"
			mesh.set_surface_override_material(surface, _finish(Color("67675a") if steel else Color("30322d"),
				0.30 if steel else 0.52, not steel))

func _build_body(paint: Color, dark: Color) -> void:
	var scene: PackedScene = Content.prop(_rig["body_model"])
	if not scene:
		return
	var body := scene.instantiate() as Node3D
	_visual.add_child(body)
	for child in body.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = child as MeshInstance3D
		var hood: bool = mesh.name == _rig["hood_mesh"]
		if hood:
			_part_meshes["hood"] = mesh
		for surface in mesh.mesh.get_surface_count():
			var material_name := mesh.mesh.surface_get_material(surface).resource_name
			match material_name:
				"Lamp":
					mesh.set_surface_override_material(surface, MK.mat(Color("f0dca0"), 0.64))
				"TailLamp":
					mesh.set_surface_override_material(surface, MK.mat(Color("934832"), 0.71))
				"DarkSteel":
					mesh.set_surface_override_material(surface, _finish(dark, 0.24))
				_:
					var grime: float = 0.02 if hood else 0.24
					mesh.set_surface_override_material(surface, _finish(paint, grime))

func _ready() -> void:
	collision_layer = 0
	collision_mask = 19
	_chassis = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	_chassis.shape = box
	_chassis.position = _vector(_rig["chassis"])
	add_child(_chassis)
	_visual = Node3D.new()
	add_child(_visual)
	var paint: Color = Color("be953e")
	var dark: Color = Color("414344")
	_build_body(paint, dark)
	var windshield: Dictionary = _rig["windshield"]
	var windshield_size: Vector3 = _vector(windshield["size"])
	_glass = MK.part(_visual, MK.box(windshield_size), Color("83b6ad"), _vector(windshield["position"]))
	var glass: StandardMaterial3D = StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.63, 0.81, 0.79, 0.16)
	_glass.material_override = glass
	_glass.rotation_degrees.x = float(windshield["pitch"])
	for part: String in ["wheel_fl", "wheel_rl", "wheel_fr", "wheel_rr"]:
		var wheel: Node3D = MK.pivot(_visual, _vector(_parts[part]["pivot"]))
		_part_meshes[part] = wheel
		_mount_wheel(wheel, -1.0 if part.ends_with("l") else 1.0)
		if part.begins_with("wheel_f"):
			_front_wheels.append(wheel)
		else:
			_rear_wheels.append(wheel)

	_gear_display = _dash_label("1",Vector3(-0.39,1.43,-1.01),34)
	_dash_label("W / S   газ / гальмо\nA / D   кермо\nZ / X   передачі",Vector3(-0.68,1.45,-1.01),16)
	_dash_label("E   вихід",Vector3(0.66,1.39,-1.01),18)

	_bed = AnimatableBody3D.new()
	_bed.collision_layer = BED_LAYER
	_bed.collision_mask = 0
	_bed.sync_to_physics = false
	add_child(_bed)
	for cargo: Dictionary in _rig["bed_boxes"]:
		var position: Vector3 = _vector(cargo["position"]) if cargo.has("position") else _bed_center + _vector(cargo["offset"])
		_bed_box(_vector(cargo["size"]), position)
	windshield_size.z = float(windshield["collision_depth"])
	_glass_shape = _bed_box(windshield_size, _glass.position)
	_glass_shape.rotation = _glass.rotation
	for row in 2:
		for side in [-1.0, 1.0]:
			var hinge: Node3D = Node3D.new()
			_visual.add_child(hinge)
			var id: String = "door_%d" % _door_pivots.size()
			var mount: Vector3 = _vector(_parts[id]["mount"])
			hinge.position = _vector(_parts[id]["pivot"])
			var door: MeshInstance3D = _panel(hinge, Vector3(0.07, 0.21, 0.88), paint, mount, 0.76)
			if DisplayServer.get_name() != "headless":
				door.set_instance_shader_parameter("variation", row * 0.38 + side * 0.23)
			_panel(hinge, Vector3(0.022,0.11,0.69), paint.lightened(0.07), Vector3(side * 0.044,-0.01,0.45), 0.69)
			MK.part(hinge, MK.box(Vector3(0.097, 0.055, 0.13)), dark, Vector3(0, 0.13, 0.70))
			_part_meshes[id] = hinge
			_door_pivots.append(hinge)
			_door_colliders.append(_bed_box(Vector3(0.08, 0.22, 0.87), hinge.position + mount))

func damage_parts(strike: Vector3) -> Array[String]:
	var severity := strike.length()
	var local_hit := global_basis.inverse() * strike.normalized()
	var side := "r" if local_hit.x >= 0.0 else "l"
	var candidates: Dictionary
	if local_hit.y < -0.55:
		candidates = {"wheel_fl": 0.77,"wheel_rr": 0.64}
	elif absf(local_hit.x) > 0.55:
		var door := 1 if side == "r" else 0
		candidates = {"door_%d" % door: 1.0,"door_%d" % (door+2): 0.64,"wheel_f"+side: 0.72}
	elif local_hit.z < 0.0:
		candidates = {"hood": 1.0,"wheel_f"+side: 0.76}
	else:
		candidates = {"wheel_r"+side: 1.0,"door_%d" % (3 if side == "r" else 2): 0.67}
	var torn: Array[String] = []
	for id: String in candidates:
		if id in missing_parts:
			continue
		_part_damage[id] = float(_part_damage.get(id,0.0)) + severity*severity*float(candidates[id])
		if _part_damage[id] >= float(_parts[id]["damage_limit"]):
			torn.append(id)
	return torn

func set_part_missing(id: String, missing: bool) -> void:
	if missing and id not in missing_parts:
		missing_parts.append(id)
	elif not missing:
		missing_parts.erase(id)
		_part_damage.erase(id)
	_part_meshes[id].visible = not missing

func part_mount(id: String) -> Vector3:
	var source: Node3D = _part_meshes[id]
	return source.to_global(_vector(_parts[id]["mount"]))

func release_part(body: RigidBody3D, id: String, hit: Vector3, travel: Vector3) -> void:
	var mount: Vector3 = part_mount(id)
	var outward := ((mount - global_position) * Vector3(1, 0, 1)).normalized()
	body.global_transform = Transform3D(_visual.global_basis, mount + outward * 0.32 + Vector3.UP * 0.18)
	if not body.freeze:
		body.linear_velocity = travel + hit * 0.36 + outward * 2.3 + Vector3.UP * 2.0
		body.angular_velocity = _visual.global_basis * Vector3(5.5, 0.9, 1.8)
	set_part_missing(id, true)

static func wheel_crosses_player(from: Vector3, to: Vector3, feet: Vector3, center_height: float = 0.90) -> bool:
	var core := feet + Vector3.UP * center_height
	var nearest := Geometry3D.get_closest_point_to_segment(core, from, to)
	var person := nearest
	person.y = clampf(nearest.y, feet.y + 0.25, feet.y + center_height + 0.24)
	person.x = core.x
	person.z = core.z
	return nearest.distance_squared_to(person) <= 0.59 * 0.59

func make_loose_part(id: String, authority: bool) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	var data: Dictionary = _parts[id]
	body.mass = data["mass"]
	body.collision_layer = 2
	body.collision_mask = 15
	body.continuous_cd = true
	body.freeze = not authority
	body.set_meta("kind","vehicle_part")
	body.set_meta("part_name", data["name"])
	body.set_meta("wheel", id.begins_with("wheel_"))
	var source: Node3D = _part_meshes[id]
	var visual := source.duplicate(0) as Node3D
	visual.visible = true
	visual.transform = Transform3D(Basis.IDENTITY, -_vector(data["mount"]))
	var visual_root: Node3D = Node3D.new()
	visual_root.name = "Visual"
	visual_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.add_child(visual_root)
	visual_root.add_child(visual)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = _vector(data["size"])
	shape.shape = box
	body.add_child(shape)
	return body

func drive_condition() -> float:
	var tires: int = 0
	for id in missing_parts:
		tires += int(id.begins_with("wheel_"))
	if tires >= 2:
		return 0.0
	return (0.39 if tires == 1 else 1.0) * (0.72 if "hood" in missing_parts else 1.0)

func _dash_label(caption: String, at: Vector3, font: int) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = caption
	label.font_size = font
	label.pixel_size = 0.0016
	label.outline_size = 3
	label.modulate = Color("efd9a8")
	_visual.add_child(label)
	label.position = at
	return label

func _bed_box(size: Vector3, at: Vector3) -> CollisionShape3D:
	var bounds: BoxShape3D = BoxShape3D.new()
	bounds.size = size
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = bounds
	_bed.add_child(shape)
	shape.position = at
	return shape

func animate_doors(open_doors: Array, delta: float) -> void:
	for i in _door_pivots.size():
		var missing := ("door_%d" % i) in missing_parts
		var opened := not missing and i in open_doors
		var target := (1.2 if i % 2 else -1.2) if opened else 0.0
		_door_pivots[i].rotation.y = move_toward(_door_pivots[i].rotation.y, target, delta * 9.0)
		var collision := _door_colliders[i]
		if collision.disabled != (opened or missing):
			collision.set_deferred("disabled", opened or missing)

func seat_yaw(slot: int) -> float:
	return _seats[slot].basis.get_euler().y

func seat_position(slot: int) -> Vector3:
	return _seats[slot].origin

func seat_pose(slot: int) -> Transform3D:
	return _visual.global_transform * _seats[slot].translated(cabin_motion)

func seat_eye(slot: int, eye_height: float) -> Vector3:
	var seat: Transform3D = seat_pose(slot)
	return seat * Vector3(0, clampf(eye_height - 0.11, 1.24, 1.70), -0.15)

func steering_grip() -> Dictionary:
	return {
		-1: [_visual.to_global(Vector3(-0.78, 1.93, -0.48)), _visual.global_basis.z, 0.71],
		1: [_visual.to_global(Vector3(-0.40, 1.93, -0.48)), _visual.global_basis.z, 0.71],
	}

func passenger_grip(slot: int) -> Dictionary:
	if slot == 3 or slot == 4:
		var at: Vector3 = seat_position(slot)
		var side := 1 if at.x > 0.0 else -1
		var rail := _visual.to_global(Vector3(side * 1.17, 1.975, at.z + 0.28))
		var normal := (_visual.global_basis * Vector3(-side * 0.32, 0.95, 0.0)).normalized()
		return {-side: [rail, normal, 0.91, 0.021]}
	var pose: Transform3D = seat_pose(slot)
	return {
		-1: [pose * Vector3(-0.235, 0.58, -0.31), pose.basis.y, 0.19],
		1: [pose * Vector3(0.235, 0.58, -0.31), pose.basis.y, 0.19],
	}

func set_glass_broken(value: bool) -> void:
	if glass_broken == value:
		return
	glass_broken = value
	_glass.visible = not value
	_glass_shape.set_deferred("disabled", value)

func settle_cabin(delta: float) -> void:
	var next_velocity := -global_basis.z * speed
	var acceleration := (next_velocity - _last_velocity).limit_length(0.7)
	cabin_motion = cabin_motion.lerp((global_basis.inverse() * acceleration) * -0.105, 1.0 - exp(-delta * 7.0))
	_last_velocity = next_velocity


func in_bed(world: Vector3) -> bool:
	var local := _bed.to_local(world) - _bed_center
	return absf(local.x) < 1.16 and absf(local.z) < 0.68 and local.y > -0.12 and local.y < 0.87

func loading_spot(world: Vector3) -> bool:
	var local := to_local(world)
	return absf(local.x) < 2.5 and local.z > 0.60 and local.z < 3.9

func cargo_throw_target() -> Vector3:
	return _bed.to_global(_bed_center + Vector3.UP * 0.32)

func load_cargo(item: RigidBody3D) -> void:
	var side: float = clampf(to_local(item.position).x, -0.48, 0.48)
	item.global_position = _bed.to_global(_bed_center + Vector3(side, 0.54, 0.0))
	item.global_basis = _bed.global_basis
	item.linear_velocity = -global_basis.z * speed
	item.angular_velocity = Vector3.ZERO
	item.collision_layer = CARGO_LAYER

func update_cargo(item: RigidBody3D) -> void:
	if item.freeze:
		return
	if item.collision_layer != CARGO_LAYER:
		if not in_bed(item.global_position):
			return
		item.collision_layer = CARGO_LAYER
	var local := _bed.to_local(item.global_position) - _bed_center
	if absf(local.x) > 1.30 or absf(local.z) > 0.93 or local.y < -0.23 or local.y > 1.0:
		item.collision_layer = 2
		return
	var offset: Vector3 = Vector3(local.x, 0.0, local.z)
	var pull := -offset.limit_length(0.85) * 2.3
	var relative := item.linear_velocity + global_basis.z * speed
	var damping := Vector3(relative.x, 0.0, relative.z) * 1.35
	item.apply_central_force((_bed.global_basis * pull - damping).limit_length(5.0) * item.mass)

func spin_rear_wheels(radians: float) -> void:
	for wheel in _rear_wheels:
		wheel.rotate_object_local(Vector3.RIGHT,radians)

func place(plan: RoutePlan, s: float, x: float, deck: bool) -> void:
	progress = s
	lateral = x
	position = _position(plan, s, x, deck)
	rotation.y = plan.heading(s)
	_update_wheels()
	set_lean(Vector2(atan2(plan.grade(s + 1.0) - plan.grade(s - 1.0), 2.0),
		0.0 if deck else atan2(plan.height(s, x + 0.85) - plan.height(s, x - 0.85), 1.7)))

func set_road_pose(at: Vector3, heading: float, lean: Vector2) -> void:
	position = at
	rotation.y = heading
	set_lean(lean)
	_update_wheels()

func set_lean(lean: Vector2) -> void:
	_visual.rotation = Vector3(lean.x, 0.0, lean.y)
	_chassis.rotation = _visual.rotation
	_chassis.position = _chassis.basis * Vector3(0.0, 1.23, 0.0)
	_bed.rotation = _visual.rotation

func road_lean() -> Vector2:
	return Vector2(_visual.rotation.x, _visual.rotation.z)

func _update_wheels() -> void:
	if _wheel_position_known:
		var traveled := (position - _last_wheel_position).dot(-basis.z)
		if absf(traveled) < 7.0:
			var spin := -traveled / 0.604
			spin_rear_wheels(spin)
			for wheel in _front_wheels:
				wheel.rotate_object_local(Vector3.RIGHT,spin)
	_last_wheel_position = position
	_wheel_position_known = true

func advance_to(target: Vector3, heading: float, lean: Vector2) -> bool:
	set_lean(lean)
	var ignored: Array[RigidBody3D] = []
	var collision := move_and_collide(target - position, true, 0.002)
	while collision and ignored.size() < 8:
		var light := collision.get_collider() as RigidBody3D
		if not light or light.mass > 3.2 or light.freeze:
			break
		if absf(speed) > 0.15:
			light.apply_central_impulse((-global_basis.z * speed + Vector3.UP * 0.9) * light.mass)
		add_collision_exception_with(light)
		ignored.append(light)
		collision = move_and_collide(target-position,true,0.002)
	for light in ignored:
		remove_collision_exception_with(light)
	blocking_body = collision.get_collider() if collision else null
	impact = Vector3.ZERO
	if collision:
		var step := target - position
		var travel := Vector3(step.x, 0.0, step.z).normalized()
		var normal := collision.get_normal()
		var approach: float = maxf(0.0, -travel.dot(normal))
		var prop := blocking_body as RigidBody3D
		var resistance := clampf(prop.mass / 16.0, 0.19, 1.0) if prop else 1.0
		impact = -normal * absf(speed) * approach * resistance
		speed = 0.0
		return false
	set_road_pose(target, heading, lean)
	return true

func _position(plan: RoutePlan, s: float, x: float, deck: bool) -> Vector3:
	var destination := plan.point(s, x)
	if deck:
		destination.y = plan.grade(s) + 0.08
	return destination
