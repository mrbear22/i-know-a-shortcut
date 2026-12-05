extends "res://src/route/crew_world.gd"
## The studio supplies its authored scene, preparation and departure rules.

const TOILET_WATER := preload("res://src/lobby/toilet_water.gdshader")
const DEPARTURE_STRIPES := preload("res://src/lobby/departure_stripes.gdshader")
const Clips := preload("res://src/route/expedition_camera.gd")
const PROMPTS: Dictionary = {
	"tv": "Перемкнути канал",
	"wardrobe": "Змінити вбрання",
	"shop": "Відкрити крамничку",
	"gear": "Переглянути спорядження",
	"board": "Прочитати завдання",
	"toilet": "Змити воду",
}
const SIGNS := {"shop": "КРАМНИЧКА", "board": "ЗАВДАННЯ", "gear": "СКЛАД"}
const REACH: float = 2.4
const REACH_HEIGHT: float = 0.85
const DEPARTURE_SECONDS: float = 3.0

var _tv: HouseTV
var _spots: Array = []
var _gear_slots: Array[Node3D] = []
var _house_supplies: Array[String] = []
var _stocked: Dictionary = {}
var _parking: Node3D
var _departure_zone: Node3D
var _departure_height: float
var _departure_polygon: PackedVector2Array
var _departure_notice_radius: float = 5.25
var _departure_overlay: ShaderMaterial
var _departure_elapsed: float = 0.0
var _departure_roster: Array = []
var departure_status: Vector3i = Vector3i.ZERO
var _toilet_water: MeshInstance3D
var _toilet_material: ShaderMaterial
var _flush_available_at: int = 0
var _studio_frames: Dictionary[String, StandardMaterial3D] = {}
var _contract_sheets: Dictionary[String, Label3D] = {}
## Camera mode the house asks for on arrival, from the Spawn marker's View extra.
var _arrival_view: String = ""

func open_studio(token: int) -> void:
	SmoothMotion.enable(get_tree())
	seed_value = token
	level_number = Game.next_level()
	_filming.capture.run = "%d-0" % seed_value
	_recovery_y = -4.0
	plan = RoutePlan.new(seed_value, 0.0)
	resources = RouteResources.new(null, Net.is_server(), 0, 0)
	add_child(resources)
	resources.impact_sound.connect(_sound_event)
	rescue = RouteRescue.new()
	add_child(rescue)
	_build_world()
	_build_house()
	_gear_slots.sort_custom(func(a: Node3D, b: Node3D) -> bool: return String(a.name) < String(b.name))
	_sync_stock()
	Game.state_changed.connect(_sync_stock)
	_update_contract_sheets()
	Game.state_changed.connect(_update_contract_sheets)
	_start_play()
	_camera.view_mode = ExpeditionView.ViewMode.get(_arrival_view.to_upper(), _camera.view_mode)
	get_parent().panel_closed.connect(_resume_view)
	show_tv(get_parent().tv_now())

func _build_world() -> void:
	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("161514")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("d9c9b7")
	e.ambient_light_energy = 0.20
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	e.glow_enabled = true
	e.glow_intensity = 0.20
	env.environment = e
	add_child(env)

func _build_house() -> void:
	var house: Node3D = Content.prop("crew_house").instantiate() as Node3D
	house.name = "House"
	add_child(house)
	for node in house.find_children("*", "Node3D", true, false):
		var id: String = String(node.name)
		var at: Vector3 = (node as Node3D).global_position
		var extras: Dictionary = node.get_meta("extras", {})
		if id == "Spawn":
			_start = at
			_yaw = (node as Node3D).global_rotation.y
			_arrival_view = str(extras.get("View", ""))
		elif id == "DepartureZone":
			_departure_zone = node as Node3D
			_departure_notice_radius = float(extras.get("NoticeRadius", _departure_notice_radius))
			_departure_height = float(extras["Height"])
			_departure_polygon = _read_departure_polygon(extras)
			_create_departure_overlay()
		elif id == "VehicleSpawn":
			_parking = node as Node3D
		elif id.begins_with("GearSlot_"):
			_gear_slots.append(node as Node3D)
		elif id.begins_with("HouseSupply_"):
			resources.add_equipment_stack(id, str(extras["Item"]), (node as Node3D).global_transform, 1)
			_house_supplies.append(id)
		elif id.begins_with("PracticeProp_"):
			resources.add_loose_prop(id, str(extras["Kind"]), (node as Node3D).global_transform)
		elif id.begins_with("ContractSheet_"):
			var sheet: Label3D = _sign_label("", Vector3.ZERO, 38)
			sheet.pixel_size = 0.00125
			sheet.width = 305
			sheet.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sheet.outline_size = 0
			node.add_child(sheet)
			_contract_sheets[id] = sheet
		elif id.begins_with("Photo_"):
			var surface: QuadMesh = QuadMesh.new()
			surface.size = Vector2(float(extras["Width"]), float(extras["Height"]))
			var picture: MeshInstance3D = MeshInstance3D.new()
			picture.mesh = surface
			picture.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var print_material: StandardMaterial3D = StandardMaterial3D.new()
			print_material.roughness = 0.93
			print_material.albedo_color = Color("c6ad83")
			picture.material_override = print_material
			node.add_child(picture)
			_studio_frames[id] = print_material
		elif id == "ToiletWater" and node is MeshInstance3D:
			_toilet_water = node as MeshInstance3D
			if DisplayServer.get_name() != "headless":
				_toilet_material = ShaderMaterial.new()
				_toilet_material.shader = TOILET_WATER
				_toilet_water.material_override = _toilet_material
		elif id == "TVScreen":
			_tv = HouseTV.new(Vector2(float(extras.get("ScreenWidth", 1.76)), float(extras.get("ScreenHeight", 0.99))))
			_tv.name = "TV"
			add_child(_tv)
			_tv.global_transform = (node as Node3D).global_transform
		elif id.begins_with("Spot_"):
			var spot := id.trim_prefix("Spot_")
			if PROMPTS.has(spot):
				_spots.append([spot, at, PROMPTS[spot], float(extras.get("Reach", REACH))])
		elif id.begins_with("Sign_"):
			var sign := id.trim_prefix("Sign_")
			var caption: String = str(extras.get("Text", SIGNS.get(sign, "")))
			if not caption.is_empty():
				var label: Label3D = _sign_label(caption, Vector3.ZERO, 64)
				label.pixel_size = float(extras.get("PixelSize", label.pixel_size))
				label.modulate = Color.from_string(str(extras.get("Ink", "")), Color("fff1d2"))
				label.outline_size = int(extras.get("Outline", 12))
				label.outline_modulate = Color("3a2716")
				add_child(label)
				label.global_transform = (node as Node3D).global_transform
				label.position += label.global_transform.basis.z * 0.02
		elif id.begins_with("Lamp_"):
			var lamp: OmniLight3D = OmniLight3D.new()
			lamp.light_color = Color.from_string(str(extras.get("Tint", "")), Color("ffc98a"))
			lamp.light_energy = float(extras.get("Energy", 1.5))
			lamp.omni_range = float(extras.get("Range", 7.5))
			lamp.omni_attenuation = 1.2
			lamp.shadow_enabled = bool(extras.get("Shadows", id == "Lamp_0"))
			add_child(lamp)
			lamp.global_position = at

## The shared TV state from Main (already advanced to now).
func show_tv(state: Dictionary) -> void:
	if _tv:
		_tv.show_state(state)

func _update_contract_sheets() -> void:
	var sheets: Array = _contract_sheets.keys()
	sheets.sort()
	var offers: Array = Game.state.get("offers", [])
	var active: String = Game.state.get("contract", "")
	for index: int in sheets.size():
		var sheet: Label3D = _contract_sheets[sheets[index]]
		sheet.text = ""
		if index >= offers.size():
			continue
		var id: String = offers[index]
		var offer: Dictionary = Content.definition("contract", id)
		if offer.is_empty():
			continue
		var heading: String = "ОБРАНО" if id == active else "ЗАВДАННЯ"
		sheet.modulate = Color("29463a") if id == active else Color("3a2716")
		sheet.text = "%s\n%s\n%s\n%s" % [
			heading, offer["name"], ContractDB.summary(offer.get("need", {})), UIK.money(int(offer["reward"]))]

func show_studio_photos(photos: Array) -> void:
	var frames: Array = _studio_frames.keys()
	frames.sort()
	for index: int in frames.size():
		var print_material: StandardMaterial3D = _studio_frames[frames[index]]
		print_material.albedo_texture = null
		print_material.albedo_color = Color("c6ad83")
		if index >= photos.size():
			continue
		var data: Variant = photos[index]
		if not data is PackedByteArray or data.is_empty() or data.size() > Clips.MAX_STILL_BYTES:
			continue
		var image: Image = Image.new()
		if image.load_jpg_from_buffer(data) == OK and image.get_size() == Vector2i(320, 180):
			print_material.albedo_color = Color.WHITE
			print_material.albedo_texture = ImageTexture.create_from_image(image)

func _sign_label(text: String, at: Vector3, size: int) -> Label3D:
	var l: Label3D = Label3D.new()
	l.text = text
	l.font = UIK.display()
	l.font_size = size
	l.pixel_size = 0.0045
	l.modulate = Color("3a2716")
	l.outline_size = 0
	l.position = at
	return l

func play_toilet_flush() -> bool:
	if not is_instance_valid(_toilet_water) or Time.get_ticks_msec() < _flush_available_at:
		return false
	_flush_available_at = Time.get_ticks_msec() + 3800
	if _toilet_material:
		_toilet_material.set_shader_parameter(&"flush_strength", 1.0)
		var tween: Tween = create_tween()
		tween.tween_method(func(strength: float) -> void:
			_toilet_material.set_shader_parameter(&"flush_strength", strength),
			1.0, 0.0, 3.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		Sfx.play_at("toilet_flush", _toilet_water.global_position, -4.0, 1.0, self, 6.5)
	return true


func _read_departure_polygon(extras: Dictionary) -> PackedVector2Array:
	var polygon := PackedVector2Array()
	for vertex: String in str(extras.get("Footprint", "")).split(";", false):
		var axes: PackedStringArray = vertex.split(",")
		if axes.size() != 2 or not axes[0].is_valid_float() or not axes[1].is_valid_float():
			polygon.clear()
			break
		polygon.append(Vector2(float(axes[0]), float(axes[1])))
	if polygon.size() >= 3 and polygon.size() <= 32 and not Geometry2D.triangulate_polygon(polygon).is_empty():
		return polygon
	var half := Vector2(float(extras["Width"]), float(extras["Depth"])) * 0.5
	return PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])

func _create_departure_overlay() -> void:
	var floor_mark := MeshInstance3D.new()
	var vertices := PackedVector3Array()
	for p: Vector2 in _departure_polygon:
		vertices.append(Vector3(p.x, 0.0, p.y))
	var indices: PackedInt32Array = Geometry2D.triangulate_polygon(_departure_polygon)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	floor_mark.mesh = mesh
	floor_mark.position.y = 0.008
	floor_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_departure_overlay = ShaderMaterial.new()
	_departure_overlay.shader = DEPARTURE_STRIPES
	var corners: PackedVector2Array = _departure_polygon.duplicate()
	corners.resize(32)
	_departure_overlay.set_shader_parameter("corners", corners)
	_departure_overlay.set_shader_parameter("corner_count", _departure_polygon.size())
	floor_mark.material_override = _departure_overlay
	_departure_zone.add_child(floor_mark)

func _inside_departure_zone(world_point: Vector3) -> bool:
	var p: Vector3 = _departure_zone.to_local(world_point)
	return p.y >= -0.10 and p.y < _departure_height - 0.10 \
		and Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), _departure_polygon)

func departure_ready() -> bool:
	return _departure_elapsed >= DEPARTURE_SECONDS and _departure_count() == Net.players.size()

func _departure_count() -> int:
	if not is_instance_valid(_departure_zone):
		return 0
	var count: int = 0
	for peer: int in Net.players:
		var body: CharacterBody3D = _peers.get(peer)
		if not is_instance_valid(body) or not walkers.get(peer, false) or rescue.down(peer):
			continue
		if _inside_departure_zone(body.global_position):
			count += 1
	return count

func show_departure_status(status: Vector3i) -> void:
	departure_status = status
	if _departure_overlay:
		_departure_overlay.set_shader_parameter("ready", status.y > 0 and status.x == status.y)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not Net.is_server():
		return
	var roster: Array = Net.players.keys()
	roster.sort()
	if _departure_roster != roster:
		_departure_roster = roster
		_departure_elapsed = 0.0
	var count: int = _departure_count()
	if roster.is_empty() or count != roster.size():
		_departure_elapsed = 0.0
	elif _departure_elapsed < DEPARTURE_SECONDS:
		_departure_elapsed += delta
		if _departure_elapsed >= DEPARTURE_SECONDS:
			get_parent().start_journey.call_deferred(randi())
	var status := Vector3i(count, roster.size(), ceili(maxf(0.0, DEPARTURE_SECONDS - _departure_elapsed)))
	if status != departure_status:
		show_departure_status(status)
		get_parent().send_departure_status(seed_value, status)

func _process(delta: float) -> void:
	super._process(delta)
	if not is_instance_valid(_hud):
		return
	var body: CharacterBody3D = _peers.get(Net.my_id())
	var message: String = ""
	if is_instance_valid(body) and is_instance_valid(_departure_zone) and departure_status.y > 0 \
			and body.global_position.distance_squared_to(_departure_zone.global_position) < pow(_departure_notice_radius, 2) \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var status: Vector3i = departure_status
		message = "До виїзду %d с   ·   %d/%d на смугах" % [status.z, status.x, status.y] if status.x == status.y \
			else "%d/%d на смугах   ·   виїзд за %d с після збору" % [status.x, status.y, status.z]
	_hud.set_activity_status(message)

func _check_failure() -> void:
	if _health.crew_wiped():
		_respawn_crew.call_deferred()

func _respawn_crew() -> void:
	if not _health.crew_wiped() or not Net.is_server():
		return
	var slot: int = 0
	for peer: int in Net.players:
		if _peers.has(peer):
			_carry.drop(peer)
			_inputs.erase(peer)
			_revive_at(peer, _spawn_position(slot), MAX_HEALTH)
			slot += 1
	for key: String in _house_supplies:
		resources.restock_equipment(key, 1)

func _sync_stock() -> void:
	var owned: Dictionary = Game.state.get("owned", {})
	var ids: Array = owned.keys()
	ids.sort()
	for id: String in ids:
		var count: int = TeamRules.quantity(owned[id])
		if count <= 0 or not ItemDB.is_gear(id):
			continue
		if Content.item_behavior(id) == "vehicle":
			if not jeep and _parking:
				_mount_vehicle(_parking.global_transform, id)
			continue
		var key: String = "house-stock/" + id
		var previous: int = int(_stocked.get(id, 0))
		if count > previous and previous > 0:
			var remaining: int = int(resources.equipment_remaining.get(key, previous))
			resources.restock_equipment(key, remaining + count - previous)
		elif previous == 0 and not _gear_slots.is_empty():
			var index: int = _stocked.size()
			var socket: Node3D = _gear_slots[index % _gear_slots.size()]
			var at: Transform3D = socket.global_transform
			at.origin.y += floorf(float(index) / _gear_slots.size()) * 0.19
			resources.add_equipment_stack(key, id, at, count)
		_stocked[id] = count

func _update_roster() -> void:
	super._update_roster()
	for peer: int in Net.players:
		var body: CharacterBody3D = _peers.get(peer)
		var look: Dictionary = Net.players[peer]["look"]
		if body == null or body.get_meta("look", {}) == look:
			continue
		var visual: PlayerModel = body.get_meta("visual") as PlayerModel if body.has_meta("visual") else null
		if visual:
			visual.set_look(look)
		_calibrate_walker(body, body.get_child(0) as CollisionShape3D, look)

func _spot_in_reach(peer: int, required: String = "") -> Array:
	var body: CharacterBody3D = _peers.get(peer)
	if body == null or not walkers.get(peer, false) or rescue.down(peer):
		return []
	var nearest: Array = []
	var best: float = REACH
	for spot: Array in _spots:
		if not required.is_empty() and required != spot[0]:
			continue
		var at: Vector3 = spot[1]
		var offset: Vector3 = at - body.position
		var distance: float = Vector2(offset.x, offset.z).length()
		if absf(offset.y) > REACH_HEIGHT or distance >= minf(best, spot[3]):
			continue
		var ray := PhysicsRayQueryParameters3D.create(body.position + Vector3.UP, at + Vector3.UP, 1)
		if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			best = distance
			nearest = spot
	return nearest

func can_flush(peer: int) -> bool:
	return not _spot_in_reach(peer, "toilet").is_empty()

func _append_place_hints(hints: Array) -> void:
	var spot: Array = _spot_in_reach(Net.my_id())
	if not spot.is_empty():
		for index: int in range(hints.size() - 1, -1, -1):
			if hints[index][0] == "E":
				hints.remove_at(index)
		hints.append(["E", spot[2]])
		if spot[0] == "tv" and _tv and not held.has(Net.my_id()):
			hints.append(["R", "Продовжити перегляд" if _tv.paused() else "Призупинити перегляд"])

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var main: Node = get_parent()
		if event.physical_keycode == KEY_ESCAPE and is_instance_valid(main.panel):
			main.close_panel()
			get_viewport().set_input_as_handled()
			return
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event.physical_keycode in [KEY_E, KEY_R]:
			var spot: Array = _spot_in_reach(Net.my_id())
			if not spot.is_empty():
				if event.physical_keycode == KEY_E:
					interact(spot[0])
					get_viewport().set_input_as_handled()
					return
				if spot[0] == "tv" and not held.has(Net.my_id()):
					main.tv_command("pause")
					get_viewport().set_input_as_handled()
					return
	super._unhandled_input(event)

func interact(id: String) -> void:
	var main: Node = get_parent()
	match id:
		"tv":
			main.tv_command("next")
		"board":
			main.open_panel(preload("res://src/ui/tasks_board.gd").new())
		"gear":
			main.open_panel(preload("res://src/ui/gear_panel.gd").new())
		"shop":
			main.open_panel(preload("res://src/ui/shop.gd").new())
		"wardrobe":
			main.open_panel(preload("res://src/ui/wardrobe.gd").new())
		"toilet":
			main.flush_lobby_toilet()
	if is_instance_valid(main.panel):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _resume_view() -> void:
	if not _hud.menu_open() and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
