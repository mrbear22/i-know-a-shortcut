class_name RouteResources extends Node3D

const MATERIALS := {
	"log": {"size": Vector3(0.47, 0.48, 4.1), "mass": 18.0, "color": "745033"},
	"plank": {"size": Vector3(0.93, 0.15, 6.0), "mass": 8.0, "color": "a47946"},
	"branch": {"size": Vector3(0.19, 0.20, 2.4), "mass": 3.0, "color": "865f3c"},
	"stone": {"size": Vector3(0.46, 0.38, 0.60), "mass": 6.0, "color": "858174", "grip_surface": "ellipsoid"},
	"crate": {"size": Vector3(0.82, 0.62, 0.64), "mass": 4.0, "color": "99724d"},
	"barrel": {"size": Vector3(0.55, 0.72, 0.55), "mass": 5.0, "color": "956752", "grip_surface": "cylinder"},
}

var plan: RoutePlan
var authoritative := true
var active := {}
var saved := {}
var sockets := {}
var specs := {}
var _window := -999

func _init(route: RoutePlan, authority: bool, stash_count: int = 8, verge_count: int = 5) -> void:
	plan = route
	authoritative = authority
	for i in plan.segments.size():
		var section := plan.segments[i]
		var at := float(section["obstacle_at"])
		var side := float(section["side"])
		if section["challenge"] == "debris":
			_define(i, "blocker", "log", at, 0.0, PI * 0.5)
			_define(i, "debris", "crate", at + 2.3, 1.0, 0.3)
		if section["challenge"] in ["bridge", "traction"]:
			var plank_kind := "plank" if section["challenge"] == "bridge" else "log"
			_define(i, "repair_a", plank_kind, at - 10.0, side * 4.7, 0.0)
			_define(i, "repair_b", plank_kind, at - 15.0, -side * 4.7, 0.0)
		var branch_at := float(section["branch_at"])
		var rng := RandomNumberGenerator.new()
		rng.seed = int(section["seed"])
		for j in clampi(stash_count, 0, 8):
			var kind: String = ["branch", "stone", "crate", "plank", "log", "barrel"][rng.randi_range(0, 5)]
			var s := branch_at - 6.0 + j * 2.6
			var x := side * (plan.branch_width(s, section) + rng.randf_range(4.3, 6.5))
			_define(i, "stash%d" % j, kind, s, x, rng.randf_range(-PI, PI))
		for j in clampi(verge_count, 0, 7):
			var s := at - 45.0 - j * 8.0
			_define(i, "verge%d" % j, "branch" if j % 2 else "stone", s, (5.5 + j * 0.4) * side, 0.2 * j)

func _define(index: int, label: String, kind: String, s: float, x: float, yaw: float) -> void:
	var size: Vector3 = MATERIALS[kind]["size"]
	var origin := plan.point(s, x)
	var basis := Basis(Vector3.UP, yaw + plan.heading(s))
	if label.begins_with("stash") or label.begins_with("verge"):
		var tangent := basis.z * size.z * 0.45
		var a := _floor_at(origin - tangent)
		var b := _floor_at(origin + tangent)
		var forward := Vector3(tangent.x * 2.0, b - a, tangent.z * 2.0).normalized()
		var right := Vector3.UP.cross(forward).normalized()
		basis = Basis(right, forward.cross(right), forward)
		origin.y = maxf(origin.y, (a + b) * 0.5)
	origin.y += size.y * 0.5 + 0.018
	specs["%d/%s" % [index, label]] = [index, kind, Transform3D(basis, origin)]

func _floor_at(world: Vector3) -> float:
	var s := -world.z
	return plan.height(s, world.x - plan.center_x(s))

func stream(s: float, held: Dictionary) -> void:
	var section := clampi(floori(s / RouteTerrain.CHUNK), 0, RouteTerrain.CHUNKS - 1)
	if section == _window:
		return
	_window = section
	for id in specs:
		var spawn: Transform3D = saved.get(id, specs[id][2])
		var index := floori(-spawn.origin.z / RouteTerrain.CHUNK)
		if index >= section - 2 and index <= section + 3 or id in held.values():
			if not active.has(id):
				_spawn(id)
		elif active.has(id):
			var body: RigidBody3D = active[id]
			saved[id] = body.transform
			active.erase(id)
			remove_child(body)
			body.queue_free()

func _spawn(id: String) -> void:
	var spec: Array = specs[id]
	var kind: String = spec[1]
	var body := RigidBody3D.new()
	body.name = id.replace("/", "_")
	body.set_meta("kind", kind)
	body.set_meta("grip_surface", MATERIALS[kind].get("grip_surface", "box"))
	body.can_sleep = true
	body.mass = MATERIALS[kind]["mass"]
	body.collision_layer = 2
	body.collision_mask = 15
	body.freeze = not authoritative or not id.ends_with("/blocker")
	var size: Vector3 = MATERIALS[kind]["size"]
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	var color := Color(MATERIALS[kind]["color"])
	match kind:
		"log", "branch":
			MK.part(body, MK.cyl(size.x * 0.5, size.x * 0.45, size.z, 8), color, Vector3.ZERO, Vector3(90, 0, 0))
			for z in [-size.z * 0.498, size.z * 0.498]:
				MK.part(body, MK.cyl(size.x * 0.42, size.x * 0.42, 0.016, 8), color.lightened(0.27), Vector3(0, 0, z), Vector3(90, 0, 0))
		"stone":
			MK.part(body, MK.sphere(0.5, 1.0, 7), color, Vector3.ZERO, Vector3.ZERO, size)
		"barrel":
			MK.part(body, MK.cyl(size.x * 0.46, size.x * 0.5, size.y, 9), color)
			for y in [-0.21, 0.21]:
				MK.part(body, MK.cyl(size.x * 0.52, size.x * 0.52, 0.055, 9), Color("4b5141"), Vector3(0, y, 0))
		_:
			MK.part(body, MK.box(size), color)
			if kind == "crate":
				for x in [-0.26, 0.26]:
					MK.part(body, MK.box(Vector3(0.09, size.y + 0.02, size.z + 0.026)), color.darkened(0.16), Vector3(x, 0, 0))
	add_child(body)
	body.transform = saved.get(id, spec[2])
	if _installed(id):
		_fix_in_place(body)
	body.sleeping = not id.ends_with("/blocker")
	active[id] = body

func _installed(id: String) -> bool:
	for placement in sockets.values():
		if id in placement:
			return true
	return false

func _fix_in_place(body: RigidBody3D) -> void:
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.collision_layer = 1

func find_near(pos: Vector3, range_m: float = 3.5, held: Dictionary = {}) -> String:
	var best := ""
	for id in active:
		var body: RigidBody3D = active[id]
		if _installed(id) or id in held.values():
			continue
		var dist := body.position.distance_to(pos)
		if dist < range_m:
			best = id
			range_m = dist
	return best

func mount(id: String, index: int, pos: Vector3) -> bool:
	if not active.has(id):
		return false
	var section := plan.segments[index]
	var at := float(section["obstacle_at"])
	var kind: String = specs[id][1]
	if id.contains("/repair_") and int(specs[id][0]) != index:
		return false
	if absf(pos.z + at) > 5.6 or absf(pos.x - plan.center_x(at)) > 5.4:
		return false
	if section["challenge"] == "bridge" and kind != "plank":
		return false
	if section["challenge"] == "traction" and kind not in ["plank", "log", "stone", "branch"]:
		return false
	if section["challenge"] not in ["bridge", "traction"]:
		return false
	var used: Array = sockets.get(index, [])
	if used.size() >= 2:
		return false
	var body: RigidBody3D = active[id]
	var x := -0.85 if used.is_empty() else 0.85
	if section["challenge"] == "traction":
		x *= 1.25
	body.position = Vector3(plan.center_x(at) + x, plan.grade(at) + 0.01, -at)
	body.rotation = Vector3(0.0, plan.heading(at), 0.0)
	_fix_in_place(body)
	used.append(id)
	sockets[index] = used
	return true

func repaired(index: int) -> bool:
	return sockets.get(index, []).size() >= 2

func recover(s: float, held: Dictionary) -> void:
	for id in active:
		if _installed(id) or id in held.values():
			continue
		var body: RigidBody3D = active[id]
		var longitudinal := -body.position.z
		if absf(body.position.x - plan.center_x(longitudinal)) > RoutePlan.WIDTH - 1.0 or body.position.y < plan.height(longitudinal, 0.0) - 6.0 or absf(longitudinal - s) > 420.0:
			body.transform = specs[id][2]
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO

func restore_material(id: String) -> void:
	if not specs.has(id) or _installed(id):
		return
	saved.erase(id)
	if not active.has(id):
		_spawn(id)
	var item: RigidBody3D = active[id]
	item.transform = specs[id][2]
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	item.sleeping = false
