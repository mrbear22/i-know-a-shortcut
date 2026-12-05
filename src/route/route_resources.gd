class_name RouteResources extends Node3D

signal impact_sound(cue: String, at: Vector3, volume: float)

const PROP_MODELS := {"log":"WoodLog_Moss", "branch":"WoodLog", "stone":"Rock_Moss_5",
	"barrel":"PropaneTank", "shovel":"Shovel", "axe":"Axe",
	"torch":"Torch", "paddle":"Raft_Paddle"}
## Pack models whose working end points up (+Y) and so turns the other way onto -Z.
const HEAD_UP := {"Axe": -1}
const MATERIALS := {
	"log": {"size": Vector3(0.47, 0.48, 4.1), "mass": 18.0, "color": "745033", "impact": "wood_hit", "hard_impact": "heavy_fall", "place": "plank_place"},
	"plank": {"size": Vector3(0.93, 0.15, 6.0), "mass": 8.0, "color": "a47946", "impact": "wood_hit", "hard_impact": "plank_snap", "place": "plank_place"},
	"branch": {"size": Vector3(0.19, 0.20, 2.4), "mass": 3.0, "color": "865f3c", "impact": "wood_hit", "place": "plank_place"},
	"stone": {"size": Vector3(0.46, 0.38, 0.60), "mass": 6.0, "color": "858174", "grip_surface": "ellipsoid", "impact": "thud", "hard_impact": "heavy_fall"},
	"crate": {"size": Vector3(0.82, 0.62, 0.64), "mass": 4.0, "color": "99724d", "impact": "wood_hit", "hard_impact": "thud", "place": "plank_place"},
	"barrel": {"size": Vector3(0.55, 0.72, 0.55), "mass": 5.0, "color": "956752", "grip_surface": "cylinder", "impact": "metal_hit", "hard_impact": "thud"},
	"shovel": {"size":Vector3(0.23,0.14,1.32),"mass":3.3,"color":"8c8977", "impact":"metal_hit"},
	"axe": {"size":Vector3(0.24,0.11,0.82),"mass":2.8,"color":"857866", "impact":"metal_hit"},
	"torch": {"size":Vector3(0.16,0.17,0.32),"mass":0.8,"color":"73693b","grip_surface":"cylinder"},
	"paddle": {"size":Vector3(0.25,0.10,1.75),"mass":2.8,"color":"8e724c", "impact":"wood_hit"},
}

var plan: RoutePlan
var authoritative := true
var active := {}
var saved := {}
var sockets := {}
var specs := {}
var equipment := {}
var equipment_remaining: Dictionary = {}
var asset_parts: Callable
var surface_height: Callable
var _window := -999
var _equipment_spawns: Dictionary = {}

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
		if plan.side_gap(section) > 0.0:
			var near := branch_at - 6.0
			var far := branch_at + 5.8
			_define(i, "spur_plank", "plank", near, side*plan.branch_width(near, section), 0.15)
			_define(i, "spur_reward", "crate", far, side*plan.branch_width(far, section), 0.7)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(section["seed"])
		for j in clampi(stash_count, 0, 8):
			var pool := ["branch","stone","crate","plank","log","barrel","shovel","axe","torch","paddle"]
			var kind: String = pool[rng.randi_range(0,pool.size()-1)]
			var s := branch_at - 6.0 + j * 2.6
			var x := side * (plan.branch_width(s, section) + rng.randf_range(4.3, 6.5))
			_define(i, "stash%d" % j, kind, s, x, rng.randf_range(-PI, PI))
		for j in clampi(verge_count, 0, 7):
			var pocket := float(section["start"]) + 54.0 + j * 46.0
			_define(i, "pocket%d" % j, ["branch","plank","shovel","crate","barrel","log","paddle"][j], pocket, side * 5.2, float(j)*0.7)
		for j in clampi(verge_count, 0, 7):
			var s := at - 23.0 - j * 8.0
			var kinds := ["plank", "crate", "log", "branch", "stone", "barrel", "plank"]
			_define(i, "verge%d" % j, kinds[j], s, (3.7 + j * 0.4) * side, 0.2 * j)

func load_course(supplies: Node3D) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = plan.seed_value
	for site: Node3D in supplies.get_children():
		var layouts: Array[Node] = site.get_children()
		if layouts.is_empty():
			continue
		var layout: Node = layouts[rng.randi_range(0, layouts.size() - 1)]
		for marker: Marker3D in layout.get_children():
			var kind: String = marker.get_meta("kind")
			var id: String = "course/%s/%s" % [site.name, marker.name]
			specs[id] = [0, kind, marker.global_transform, marker]
			_spawn(id)

func recover_course(floor_y: float, held: Dictionary) -> void:
	for id in active:
		if _installed(id) or equipment_spent(id) or id in held.values() or (not specs.has(id) and not _equipment_spawns.has(id)):
			continue
		var spawn: Transform3D = specs[id][2] if specs.has(id) else _equipment_spawns.get(id, Transform3D.IDENTITY)
		var body: RigidBody3D = active[id]
		if body.position.y < floor_y:
			body.global_transform = spawn
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO

## Lays the team's gear on the ground at the camps under `camps`. Each camp is a node whose
## Marker3D children are ground slots: an item lies along its slot's -Z axis. The first unit of
## every item waits at the first camp; further units are spread over the later camps in turn.
func load_equipment(camps: Node, loadout: Dictionary) -> void:
	var sites: Array[Array] = []
	for camp: Node in camps.get_children():
		var slots: Array[Marker3D] = []
		for slot: Node in camp.get_children():
			if slot is Marker3D:
				slots.append(slot)
		if not slots.is_empty():
			sites.append([slots, []])
	if sites.is_empty():
		return
	var turn := 0
	for id in loadout:
		var def := Content.definition("item", id)
		if def.is_empty() or not ItemDB.is_gear(id) or def.get("use", "") == "vehicle":
			continue
		# Identical surplus units travel as a single stack once the camps are crowded.
		var count := TeamRules.quantity(loadout[id])
		for unit in mini(count, 5):
			var key := "gear/%s/%d" % [id, unit]
			var site := 0
			if unit > 0 and sites.size() > 1:
				site = 1 + turn % (sites.size() - 1)
				turn += 1
			var slots: Array[Marker3D] = sites[site][0]
			var body: RigidBody3D = _spawn_equipment(key, id, slots[0].global_transform, count - 4 if unit == 4 else 1, float(def.get("mass", 1.0)))
			sites[site][1].append([key, body])
	for site: Array in sites:
		var slots: Array[Marker3D] = site[0]
		var stacked: Array[float] = []
		stacked.resize(slots.size())
		stacked.fill(0.0)
		for index: int in site[1].size():
			var key: String = site[1][index][0]
			var body: RigidBody3D = site[1][index][1]
			var slot: int = index % slots.size()
			var extent: Vector3 = ExpeditionGrip.dimensions(body)
			# Gear lies on the ground: a tall bundle tips over, a long one lies on its side.
			var basis := Basis.IDENTITY
			var height := extent.y
			if extent.y > maxf(extent.x, extent.z) * 2.0:
				basis = Basis(Vector3.RIGHT, PI * 0.5)
				height = extent.z
			elif extent.z > extent.x * 3.0 and extent.y > extent.x * 1.5:
				basis = Basis(Vector3.BACK, PI * 0.5)
				height = extent.x
			var at: Transform3D = slots[slot].global_transform
			body.global_transform = Transform3D(at.basis * basis, at.origin + Vector3.UP * (stacked[slot] + height * 0.5 + 0.02))
			stacked[slot] += height + 0.02
			_equipment_spawns[key] = body.global_transform

func load_checkpoint_supplies(checkpoints: Node3D) -> void:
	if not checkpoints:
		return
	for station: Node in checkpoints.get_children():
		for marker: Node in station.get_children():
			if marker is not Marker3D or not marker.has_meta("item"):
				continue
			var id: String = marker.get_meta("item")
			var definition: Dictionary = Content.definition("item", id)
			if definition.is_empty():
				continue
			var at: Transform3D = marker.global_transform.translated(Vector3.UP * 0.025)
			_spawn_equipment("checkpoint/%s/%s" % [station.name, marker.name], id, at, 1, float(definition.get("mass", 1.0)))

func _spawn_equipment(key: String, id: String, base: Transform3D, quantity: int, mass: float) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.set_meta("kind", id)
	body.set_meta("quantity", quantity)
	body.mass = mass
	body.continuous_cd = true
	body.collision_layer = 2
	body.collision_mask = 15
	var model: Array = ItemModels.build(id)
	var visual: Node3D = model[0]
	visual.name = "Visual"
	# Hands and the first-person view nudge the visual every frame; it rides the body's
	# interpolated motion instead of being interpolated on its own.
	visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.add_child(visual)
	var grips: Dictionary = {}
	for side: int in [1, -1]:
		var socket: Node3D = visual.find_child("GripRight" if side > 0 else "GripLeft", true, false) as Node3D
		if socket:
			grips[side] = socket
	if not grips.is_empty():
		body.set_meta("grip_markers", grips)
	var shape: BoxShape3D = BoxShape3D.new()
	var model_size: Vector3 = (model[1] as Vector3).max(Vector3.ONE * 0.01)
	body.set_meta("grip_dimensions", model_size)
	shape.size = model_size.max(Vector3.ONE * 0.025)
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	body.global_transform = base.translated(Vector3.UP * shape.size.y * 0.5)
	body.freeze = true
	_equipment_spawns[key] = body.global_transform
	active[key] = body
	equipment[key] = id
	return body

func equipment_spent(id: String) -> bool:
	return equipment_remaining.get(id, 1) <= 0

func consume_equipment(id: String) -> bool:
	var body: RigidBody3D = active[id]
	_set_equipment_quantity(id, maxi(0, int(body.get_meta("quantity")) - 1))
	return equipment_spent(id)

func apply_equipment_usage(remaining: Dictionary) -> void:
	for id: String in remaining:
		if active.has(id) and equipment_remaining.get(id, -1) != remaining[id]:
			_set_equipment_quantity(id, int(remaining[id]))

func _set_equipment_quantity(id: String, count: int) -> void:
	equipment_remaining[id] = count
	var body: RigidBody3D = active[id]
	body.set_meta("quantity", count)
	if count == 0:
		body.hide()
		body.freeze = true
		body.collision_layer = 0

func item_name(id: String) -> String:
	if id.begins_with("jeep/"):
		return RouteVehicle.PARTS.get(id.trim_prefix("jeep/"),[""])[0]
	if equipment.has(id):
		return String(Content.definition("item", equipment[id]).get("name",equipment[id]))
	if not specs.has(id):
		return ""
	var names := {"plank":"дошку", "log":"колоду", "branch":"гілку", "crate":"ящик", "barrel":"балон", "stone":"камінь", "shovel":"лопату", "axe":"сокиру", "torch":"ліхтар", "paddle":"весло"}
	return names.get(specs[id][1], "")

func _define(index: int, label: String, kind: String, s: float, x: float, yaw: float) -> void:
	var size: Vector3 = MATERIALS[kind]["size"]
	var origin := plan.point(s, x)
	var basis := Basis(Vector3.UP, yaw + plan.heading(s))
	if label.begins_with("stash") or label.begins_with("verge") or label.begins_with("pocket"):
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
	var authored: Marker3D = spec[3] if spec.size() > 3 else null
	var body := RigidBody3D.new()
	body.name = id.replace("/", "_")
	body.set_meta("kind", kind)
	body.set_meta("place_length",minf(float(MATERIALS[kind]["size"].z)*0.55,2.7))
	body.set_meta("grip_surface", MATERIALS[kind].get("grip_surface", "box"))
	body.can_sleep = true
	body.mass = MATERIALS[kind]["mass"]
	body.collision_layer = 2
	body.collision_mask = 15
	body.continuous_cd = true
	body.freeze = not authoritative or not id.ends_with("/blocker")
	var size: Vector3 = MATERIALS[kind]["size"]
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	if authored:
		size = authored.get_meta("dimensions")
		body.set_meta("grip_dimensions", size)
		if authored.has_meta("mud_bearing"):
			body.set_meta("mud_bearing", authored.get_meta("mud_bearing"))
		if authored.has_meta("water_displacement"):
			body.set_meta("water_displacement", authored.get_meta("water_displacement"))
		body.mass = authored.get_meta("mass")
		body.physics_material_override = authored.get_meta("material")
		body.freeze = not authoritative
		collision.shape = authored.get_meta("shape")
		collision.rotation = authored.get_meta("shape_rotation", Vector3.ZERO)
	body.add_child(collision)
	var visual := Node3D.new()
	visual.name = "Visual"
	visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.add_child(visual)
	var color := Color(MATERIALS[kind]["color"])
	var model_id: String = PROP_MODELS.get(kind, "")
	if authored:
		model_id = authored.get_meta("model", model_id)
	if not _add_pack_model(visual, model_id, size):
		match kind:
			"log", "branch":
				MK.part(visual, MK.cyl(size.x * 0.5, size.x * 0.45, size.z, 8), color, Vector3.ZERO, Vector3(90, 0, 0))
				for z in [-size.z * 0.498, size.z * 0.498]:
					MK.part(visual, MK.cyl(size.x * 0.42, size.x * 0.42, 0.016, 8), color.lightened(0.27), Vector3(0, 0, z), Vector3(90, 0, 0))
			"stone":
				MK.part(visual, MK.sphere(0.5, 1.0, 7), color, Vector3.ZERO, Vector3.ZERO, size)
			"barrel":
				MK.part(visual, MK.cyl(size.x * 0.46, size.x * 0.5, size.y, 9), color)
				for y in [-0.21, 0.21]:
					MK.part(visual, MK.cyl(size.x * 0.52, size.x * 0.52, 0.055, 9), Color("4b5141"), Vector3(0, y, 0))
			_:
				MK.part(visual, MK.box(size), color)
				if kind == "crate":
					for x in [-0.26, 0.26]:
						MK.part(visual, MK.box(Vector3(0.09, size.y + 0.02, size.z + 0.026)), color.darkened(0.16), Vector3(x, 0, 0))
	add_child(body)
	body.transform = saved.get(id, spec[2])
	if not saved.has(id) and surface_height.is_valid():
		var origin := body.position
		var center := origin - Vector3.UP*size.y*0.5
		var correction: float = surface_height.call(center) - _floor_at(center)
		body.position.y += correction
	if _installed(id):
		_fix_in_place(body)
	body.sleeping = not authored and not id.ends_with("/blocker")
	active[id] = body
	if authoritative and MATERIALS[kind].has("impact"):
		body.contact_monitor = true
		body.max_contacts_reported = 2
		body.body_entered.connect(_impact_contact.bind(body,kind))

func _add_pack_model(parent: Node3D, id: String, size: Vector3) -> bool:
	if id.is_empty() or not asset_parts.is_valid():
		return false
	var parts: Array = asset_parts.call(id)
	if parts.is_empty():
		return false
	var bounds := AABB()
	for index in parts.size():
		var part: Array = parts[index]
		var mesh: Mesh = part[0]
		var basis: Transform3D = part[1]
		var box := basis*mesh.get_aabb()
		bounds = box if index == 0 else bounds.merge(box)
	var turn := Basis.IDENTITY
	if size.z > maxf(size.x,size.y)*1.85:
		match bounds.size.max_axis_index():
			Vector3.AXIS_X: turn = Basis(Vector3.UP,PI*0.5)
			# Tools point their working end to -Z, the end the hands are kept away from.
			Vector3.AXIS_Y: turn = Basis(Vector3.RIGHT,PI*0.5 * float(HEAD_UP.get(id, 1)))
	var measured := Transform3D(turn,Vector3.ZERO)*bounds
	var conversion := Basis.from_scale(size/measured.size.max(Vector3.ONE*0.01))
	var setup := Transform3D(conversion*turn,-(conversion*measured.get_center()))
	for part in parts:
		var instance := MeshInstance3D.new()
		instance.mesh = part[0]
		parent.add_child(instance)
		instance.transform = setup*part[1]
	return true

## Course objects sound by their material: "impact" names the sound of an ordinary knock,
## "hard_impact" the one for a fast hit (a snapping plank, a heavy fall).
func _impact_contact(_surface: Node, body: RigidBody3D, kind: String) -> void:
	if body.freeze or body.sleeping:
		return
	var speed: float = body.linear_velocity.length()
	var now: int = Time.get_ticks_msec()
	if speed < 1.3 or now - int(body.get_meta("last_impact", -300)) < 240:
		return
	body.set_meta("last_impact",now)
	var material: Dictionary = MATERIALS[kind]
	var cue: String = material.get("hard_impact", material["impact"]) if speed > 5.4 else material["impact"]
	impact_sound.emit(cue,body.position,clampf(-20.0 + speed * 1.8,-17.0,-7.0))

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
		if _installed(id) or equipment_spent(id) or id in held.values():
			continue
		var dist := body.position.distance_to(pos)
		if dist < range_m:
			best = id
			range_m = dist
	return best

func mount(id: String, index: int, pos: Vector3) -> bool:
	if not active.has(id) or not specs.has(id):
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
		if not specs.has(id):
			continue
		if _installed(id) or equipment_spent(id) or id in held.values():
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
