class_name RouteJourney extends "res://src/route/crew_world.gd"
## Loads a course and settles the expedition.

func setup(course: Node3D, run_seed: int, loadout: Dictionary = {}, current_level: int = 1, video_run: String = "") -> void:
	# Before anything is built: a node placed while interpolation is off keeps its first
	# drawn transform once it is turned on, so static props would show at the origin.
	SmoothMotion.enable(get_tree())
	seed_value = run_seed
	level_number = current_level
	_filming.capture.run = video_run
	add_child(course)
	var start_marker: Marker3D = course.get_node("Start") as Marker3D
	_start = start_marker.position
	_yaw = start_marker.rotation.y
	_progress = RouteProgress.new(_start, course.get_node("Finish/Volume") as CollisionShape3D)
	_water.zones = course.get_node("WetGround") as Node3D
	_camps.checkpoints = course.get_node_or_null("Checkpoints") as Node3D
	_camps.campfires = course.get_node_or_null("Campfires") as Node3D
	_recovery_y = (course.get_node("Recovery") as Marker3D).position.y
	plan = RoutePlan.new(run_seed, _start.y)
	plan.rest_position = (course.get_node("Rest") as Marker3D).position
	terrain = RouteTerrain.new(plan, 0.0)
	add_child(terrain)
	var render: bool = DisplayServer.get_name() != "headless"
	terrain.dress_authored(course.get_node("Jungle") as Node3D, render)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = run_seed
	for slot: Node3D in course.get_node("CourseModules").get_children():
		var variants: Array[Node] = slot.get_children()
		if not variants.is_empty():
			terrain.dress_authored(variants[rng.randi_range(0, variants.size() - 1)] as Node3D, render)
	if render:
		var motes: Node3D = preload("res://src/route/route_canopy_motes.gd").new()
		# The motes follow the camera every frame, not on the physics tick.
		motes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(motes)
	resources = RouteResources.new(plan, Net.is_server(), 0, 0)
	add_child(resources)
	resources.asset_parts = terrain.model_parts
	resources.impact_sound.connect(_sound_event)
	rescue = RouteRescue.new()
	add_child(rescue)
	resources.load_course(course.get_node("Supplies") as Node3D)
	var parking: Marker3D = course.get_node_or_null("VehicleSpawn") as Marker3D
	var vehicle_item: String = ""
	if parking:
		_vehicle.spawn = parking.global_transform
		if level_number == int(parking.get_meta("vehicle_level", level_number)):
			vehicle_item = parking.get_meta("vehicle_item", "")
		for id: String in loadout:
			if TeamRules.quantity(loadout[id]) > 0 and Content.definition("item", id).get("use", "") == "vehicle":
				vehicle_item = id
				break
	if not vehicle_item.is_empty() and Content.definition("item", vehicle_item).get("use", "") == "vehicle":
		_mount_vehicle(_vehicle.spawn, vehicle_item)
	resources.load_equipment(course.get_node("Equipment"), loadout)
	resources.load_checkpoint_supplies(_camps.checkpoints)
	_start_play()

func report() -> Dictionary:
	var intact := not failed
	for peer in Net.players:
		if rescue.lost.has(peer):
			intact = false
		if float(_health.points.get(peer, MAX_HEALTH)) <= 0.0:
			intact = false
	return {
		"finish": finished,
		"failed": failed,
		"level": level_number,
		"distance": _progress.distance if _progress else 0.0,
		"camps": _progress.camp_count() if _progress else 0,
		"intact": intact,
		"moments": _moments.filmed.duplicate(),
	}

func _check_failure() -> void:
	if failed or finished or not _health.crew_wiped():
		return
	failed = true
	get_parent().end_journey.call_deferred()
	if jeep:
		jeep.speed = 0.0
