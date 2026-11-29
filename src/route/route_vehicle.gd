class_name RouteVehicle extends CharacterBody3D

const TOP_SPEED := 4.65
const GEAR_LIMITS := {-1: 2.8, 0: 0.0, 1: 4.65, 2: 8.5, 3: 13.0}
const PARTS := {
	"hood": ["Капот",Vector3(2.43,0.29,0.78),6.0,Vector3.ZERO,48.0],
	"wheel_fl": ["Переднє ліве колесо",Vector3(0.40,0.97,0.97),8.0,Vector3.ZERO,66.0],
	"wheel_fr": ["Переднє праве колесо",Vector3(0.40,0.97,0.97),8.0,Vector3.ZERO,66.0],
	"wheel_rl": ["Заднє ліве колесо",Vector3(0.40,0.97,0.97),8.0,Vector3.ZERO,66.0],
	"wheel_rr": ["Заднє праве колесо",Vector3(0.40,0.97,0.97),8.0,Vector3.ZERO,66.0],
	"door_0": ["Передні ліві двері",Vector3(0.15,0.47,0.88),5.0,Vector3(0,0,0.44),46.0],
	"door_1": ["Передні праві двері",Vector3(0.15,0.47,0.88),5.0,Vector3(0,0,0.44),46.0],
	"door_2": ["Задні ліві двері",Vector3(0.15,0.47,0.88),5.0,Vector3(0,0,0.44),46.0],
	"door_3": ["Задні праві двері",Vector3(0.15,0.47,0.88),5.0,Vector3(0,0,0.44),46.0],
}
var missing_parts: Array[String] = []
var _part_meshes := {}
var _part_damage := {}
var gear := 1:
	set(value):
		gear = value
		if _gear_display:
			_gear_display.text = "R" if gear < 0 else ("N" if gear == 0 else str(gear))
var _gear_display: Label3D
var falling_speed := 0.0
const SIZE := Vector3(2.76, 1.72, 5.13)
const CABIN_CAPACITY := 6
const SEATS := [Vector3(-0.87,0.51,-0.48), Vector3(0.87,0.51,-0.48), Vector3(0,0.51,-0.48),
	Vector3(0.87,0.51,0.66), Vector3(-0.87,0.51,0.66), Vector3(0,0.51,0.66)]
var progress := 5.0
var speed := 0.0
var lateral := 0.0
var blocking_body: Object
var impact := Vector3.ZERO
var glass_broken := false
var _glass: MeshInstance3D
var _glass_shape: CollisionShape3D
var _last_velocity := Vector3.ZERO
var _door_pivots: Array[Node3D] = []
var _door_colliders: Array[CollisionShape3D] = []
var cabin_motion := Vector3.ZERO
var _visual: Node3D
var _rear_wheels: Array[Node3D] = []
var _front_wheels: Array[Node3D] = []
var _last_wheel_position := Vector3.ZERO
var _wheel_position_known := false
var _bed: AnimatableBody3D
const BED_CENTER := Vector3(0.0, 0.97, 1.97)
const BED_LAYER := 4
const CARGO_LAYER := 8

func _ready() -> void:
	collision_layer = 0
	collision_mask = 18
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position = Vector3(0, 0.96, 0.56)
	add_child(shape)
	_visual = Node3D.new()
	add_child(_visual)
	var olive := Color("7c8050")
	var dark := Color("30352b")
	MK.part(_visual, MK.box(Vector3(2.71, 0.32, 5.0)), olive, Vector3(0, 0.64, 0.56))
	_part_meshes["hood"] = MK.part(_visual,MK.box(PARTS["hood"][1]),olive.lightened(0.10),Vector3(0,0.98,-1.53))
	MK.part(_visual, MK.box(Vector3(2.62, 0.12, 2.32)), Color("9c9068"), Vector3(0, 2.54, -0.05))
	_glass = MK.part(_visual, MK.box(Vector3(2.48, 1.22, 0.028)), Color("83b6ad"), Vector3(0, 1.90, -1.13))
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.63, 0.81, 0.79, 0.16)
	_glass.material_override = glass
	MK.part(_visual, MK.box(Vector3(2.53, 0.20, 0.31)), dark, Vector3(0, 1.19, -1.03))
	for x in [-0.98, -0.75, -0.54]:
		var dial := Vector3(x, 1.27, -0.86)
		MK.part(_visual, MK.cyl(0.071, 0.076, 0.015, 16), Color("ad9b6f"), dial, Vector3(90, 0, 0))
		MK.part(_visual, MK.cyl(0.055, 0.057, 0.020, 16), Color("26312b"), dial + Vector3.BACK * 0.008, Vector3(90, 0, 0))
		MK.part(_visual, MK.box(Vector3(0.012, 0.055, 0.013)), Color("ebc887"), dial + Vector3.BACK * 0.024, Vector3(0, 0, -38))
	for z in [-1.16, 0.98]:
		MK.part(_visual, MK.box(Vector3(2.60, 0.055, 0.055)), dark, Vector3(0, 2.45, z))
	for x in [-1.28, 1.28]:
		for z in [-1.16, 0.94]:
			MK.part(_visual, MK.box(Vector3(0.065, 1.54, 0.065)), dark, Vector3(x, 1.74, z))
		for z in [-1.29, 2.24]:
			var wheel := MK.pivot(_visual, Vector3(x, 0.46, z))
			var part := ("wheel_f" if z < 0.0 else "wheel_r") + ("l" if x < 0.0 else "r")
			_part_meshes[part] = wheel
			MK.part(wheel, MK.cyl(0.48, 0.48, 0.36, 14), dark, Vector3.ZERO, Vector3(0, 0, 90))
			var axle := Vector3(signf(x) * 0.184, 0, 0)
			MK.part(wheel,MK.cyl(0.23,0.23,0.033,10),Color("67614c"),axle,Vector3(0,0,90))
			for lug in 5:
				var angle := float(lug) * TAU / 5.0
				MK.part(wheel,MK.sphere(0.024,-1.0,6),Color("99876b"),
					axle + Vector3(signf(x)*0.027,0.13*cos(angle),0.13*sin(angle)))
			if z < 0.0:
				_front_wheels.append(wheel)
			else:
				_rear_wheels.append(wheel)
		MK.part(_visual, MK.sphere(0.15, -1.0, 10), Color("f5df9f"), Vector3(x * 0.83, 0.97, -1.96))
		MK.part(_visual, MK.box(Vector3(0.18, 0.13, 0.08)), Color("a73f31"), Vector3(x * 0.85, 0.83, 3.05))
	for seat in SEATS:
		MK.part(_visual, MK.box(Vector3(0.81, 0.13, 0.70)), Color("695b43"), seat + Vector3(0, 0.33, 0))
		MK.part(_visual, MK.box(Vector3(0.78, 0.66, 0.15)), Color("695b43"), seat + Vector3(0, 0.60, 0.29))
	MK.part(_visual, MK.torus(0.19, 0.226), dark, Vector3(-0.87, 1.27, -0.88), Vector3(68, 0, 0))
	MK.part(_visual, MK.box(Vector3(0.38, 0.054, 0.054)), dark, Vector3(-0.87, 1.27, -0.88))
	MK.part(_visual, MK.box(Vector3(2.72, 0.17, 0.18)), dark, Vector3(0, 0.53, -2.02))
	MK.part(_visual, MK.box(Vector3(2.72, 0.15, 0.22)), dark, Vector3(0, 0.55, 3.07))
	MK.part(_visual, MK.box(Vector3(2.6, 0.37, 0.12)), olive, Vector3(0, 0.9, 3.04))
	MK.part(_visual, MK.cyl(0.34, 0.34, 0.23, 12), dark, Vector3(0.05, 1.0, 3.15), Vector3(90, 0, 0))
	MK.part(_visual, MK.box(Vector3(0.74, 0.36, 0.12)), Color("363b34"), Vector3(0, 0.79, -1.94))
	for x in range(-3, 4):
		MK.part(_visual, MK.box(Vector3(0.028, 0.31, 0.13)), Color("777862"), Vector3(x * 0.087, 0.79, -1.95))

	_gear_display = _dash_label("1",Vector3(-0.39,1.43,-1.01),34)
	_dash_label("W / S   газ / гальмо\nA / D   кермо\nZ / X   передачі",Vector3(-0.68,1.45,-1.01),16)
	_dash_label("E   вихід",Vector3(0.66,1.39,-1.01),18)

	_bed = AnimatableBody3D.new()
	_bed.collision_layer = BED_LAYER
	_bed.collision_mask = 0
	_bed.sync_to_physics = false
	add_child(_bed)
	_bed_box(Vector3(2.61, 0.10, 2.10), BED_CENTER - Vector3.UP * 0.05)
	for side in [-1.0, 1.0]:
		var rail := Vector3(side * 1.29, 1.14, 1.97)
		_bed_box(Vector3(0.11, 0.38, 2.12), rail)
		MK.part(_visual, MK.box(Vector3(0.11, 0.38, 2.12)), olive, rail)
	_bed_box(Vector3(2.60, 0.30, 0.12), Vector3(0, 1.12, 3.04))
	_bed_box(Vector3(2.60, 0.36, 0.12), Vector3(0, 1.15, 0.91))
	MK.part(_visual, MK.box(Vector3(2.60, 0.36, 0.12)), olive, Vector3(0, 1.15, 0.91))
	_glass_shape = _bed_box(Vector3(2.48, 1.22, 0.04), Vector3(0, 1.90, -1.13))
	_bed_box(Vector3(2.54, 0.12, 2.10), Vector3(0, 0.59, -0.08))
	_bed_box(Vector3(2.53, 0.21, 0.28), Vector3(0, 1.17, -1.05))
	for row in 2:
		for side in [-1.0, 1.0]:
			var hinge := Node3D.new()
			_visual.add_child(hinge)
			hinge.position = Vector3(side * 1.28, 0.93, -1.09 + row * 1.08)
			MK.part(hinge, MK.box(Vector3(0.08, 0.41, 0.88)), olive, Vector3(0, 0, 0.44))
			MK.part(hinge, MK.box(Vector3(0.097, 0.055, 0.13)), dark, Vector3(0, 0.13, 0.70))
			_part_meshes["door_%d" % _door_pivots.size()] = hinge
			_door_pivots.append(hinge)
			_door_colliders.append(_bed_box(Vector3(0.08, 0.42, 0.87), hinge.position + Vector3(0, 0, 0.44)))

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
		if _part_damage[id] >= float(PARTS[id][4]):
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
	return source.to_global(PARTS[id][3])

func make_loose_part(id: String, authority: bool) -> RigidBody3D:
	var body := RigidBody3D.new()
	var data: Array = PARTS[id]
	body.mass = data[2]
	body.collision_layer = 2
	body.collision_mask = 15
	body.continuous_cd = true
	body.freeze = not authority
	body.set_meta("kind","vehicle_part")
	var source: Node3D = _part_meshes[id]
	var visual := source.duplicate(0) as Node3D
	visual.visible = true
	visual.transform = Transform3D(Basis.IDENTITY,-(data[3] as Vector3))
	body.add_child(visual)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = data[1]
	shape.shape = box
	body.add_child(shape)
	return body

func drive_condition() -> float:
	var tires := 0
	for id in missing_parts:
		tires += int(id.begins_with("wheel_"))
	if tires >= 2:
		return 0.0
	return (0.39 if tires == 1 else 1.0) * (0.72 if "hood" in missing_parts else 1.0)

func _dash_label(caption: String, at: Vector3, font: int) -> Label3D:
	var label := Label3D.new()
	label.text = caption
	label.font_size = font
	label.pixel_size = 0.0016
	label.outline_size = 3
	label.modulate = Color("efd9a8")
	_visual.add_child(label)
	label.position = at
	return label

func _bed_box(size: Vector3, at: Vector3) -> CollisionShape3D:
	var bounds := BoxShape3D.new()
	bounds.size = size
	var shape := CollisionShape3D.new()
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

func seat_pose(slot: int) -> Transform3D:
	return _visual.global_transform * Transform3D(Basis.IDENTITY, SEATS[slot] + cabin_motion)

func seat_eye(slot: int, eye_height: float) -> Vector3:
	var seat := seat_pose(slot)
	return seat * Vector3(0, clampf(eye_height - 0.11, 1.24, 1.70), -0.15)

func steering_grip() -> Dictionary:
	return {
		-1: [_visual.to_global(Vector3(-1.052, 1.28, -0.88)), _visual.global_basis.z, 0.71],
		1: [_visual.to_global(Vector3(-0.688, 1.28, -0.88)), _visual.global_basis.z, 0.71],
	}

func passenger_grip(slot: int) -> Dictionary:
	var pose := seat_pose(slot)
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
	var local := _bed.to_local(world) - BED_CENTER
	return absf(local.x) < 1.44 and absf(local.z) < 1.25 and local.y > -0.12 and local.y < 0.87

func loading_spot(world: Vector3) -> bool:
	var local := to_local(world)
	return absf(local.x) < 2.5 and local.z > 0.60 and local.z < 3.9

func load_cargo(item: RigidBody3D) -> void:
	var side := clampf(to_local(item.position).x, -0.48, 0.48)
	item.global_position = _bed.to_global(BED_CENTER + Vector3(side, 0.54, 0.0))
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
	var local := _bed.to_local(item.global_position) - BED_CENTER
	if absf(local.x) > 1.57 or absf(local.z) > 1.48 or local.y < -0.23 or local.y > 1.0:
		item.collision_layer = 2
		return
	var offset := Vector3(local.x, 0.0, local.z)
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
	if _wheel_position_known:
		var traveled := (position - _last_wheel_position).dot(-basis.z)
		if absf(traveled) < 7.0:
			var spin := -traveled / 0.48
			spin_rear_wheels(spin)
			for wheel in _front_wheels:
				wheel.rotate_object_local(Vector3.RIGHT,spin)
	_last_wheel_position = position
	_wheel_position_known = true
	_visual.rotation.x = atan2(plan.grade(s + 1.0) - plan.grade(s - 1.0), 2.0)
	_visual.rotation.z = 0.0 if deck else atan2(plan.height(s, x + 0.85) - plan.height(s, x - 0.85), 1.7)
	_bed.rotation = _visual.rotation

func advance(plan: RoutePlan, s: float, x: float, deck: bool, heading := NAN, height_override := NAN) -> bool:
	var target := _position(plan, s, x, deck)
	if not is_nan(height_override):
		target.y = height_override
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
		var approach := maxf(0.0, -travel.dot(normal))
		var prop := blocking_body as RigidBody3D
		var resistance := clampf(prop.mass / 16.0, 0.19, 1.0) if prop else 1.0
		impact = -normal * absf(speed) * approach * resistance
		speed = 0.0
		return false
	place(plan, s, x, deck)
	position.y = target.y
	if not is_nan(heading):
		rotation.y = heading
	return true

func _position(plan: RoutePlan, s: float, x: float, deck: bool) -> Vector3:
	var destination := plan.point(s, x)
	if deck:
		destination.y = plan.grade(s) + 0.08
	return destination
