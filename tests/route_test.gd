extends Node

var journey: RouteJourney
var failed := false

func _ready() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> bool:
	if not condition:
		failed = true
		push_error(message)
	return condition

func _run() -> void:
	for seed_value in range(-64, 64):
		var plan := RoutePlan.new(seed_value)
		if not check(plan.segments == RoutePlan.new(seed_value).segments, "Seed changed the plan"):
			break
		var themes := {}
		for section in plan.segments:
			themes[section["id"]] = true
		check(themes.size() == 10, "Missing landscape type")
		for boundary in range(1, 10):
			var at := boundary * RoutePlan.SEGMENT
			for x in [-32.0, -3.3, 0.0, 3.3, 32.0]:
				check(absf(plan.height(at - 0.001, x) - plan.height(at + 0.001, x)) < 0.02, "Terrain seam")
			for s in range(roundi(at) - 18, roundi(at) + 18):
				check(absf(plan.grade(s + 1) - plan.grade(s)) <= 0.28, "Excessive road grade")
	if failed:
		get_tree().quit(1)
		return
	if Net.host(0) != OK:
		get_tree().quit(1)
		return
	journey = RouteJourney.new()
	add_child(journey)
	var run_seed := 1642
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			run_seed = int(arg.get_slice("=", 1))
	journey.setup(run_seed)
	for section in journey.plan.segments:
		if section["challenge"] != "ford":
			continue
		var at := float(section["obstacle_at"])
		var lip := journey.plan.falls_lip(at)
		check(absf(journey.plan.height(at, RoutePlan.FALLS_X + 1.0)-lip.y) < 0.30,
			"The waterfall lip does not connect to the river shelf")
		check(lip.y - journey.plan.height(at, RoutePlan.FALLS_X - 1.5) > 5.0,
			"The waterfall must drop into a lower pool")
		check(journey.plan.current_at(lip + Vector3.RIGHT) > 3.0, "The upper channel has no current")

	if "--preview" in OS.get_cmdline_user_args():
		await _preview()
		Net.leave()
		get_tree().quit()
		return
	journey.set_physics_process(false)
	var road_scan := PhysicsRayQueryParameters3D.create(journey.plan.point(5.0) + Vector3.UP * 3.0, journey.plan.point(5.0) - Vector3.UP, 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not journey.get_world_3d().direct_space_state.intersect_ray(road_scan).is_empty(), "Terrain ray missed the road")
	await _check_movement_and_crash()
	await _check_driving_controls()
	await _check_light_camera_and_ground()
	await _check_detached_ground()
	await _check_aimed_pickup()
	await _check_vehicle_repairs()
	await _check_cargo_and_rescue()
	var stopped := {}
	var elapsed := 0.0
	while not journey.finished and elapsed < 900.0 and not failed:
		await get_tree().physics_frame
		var old := journey.jeep.progress
		journey.terrain.stream(old)
		journey.resources.stream(old, journey.held)
		var site := journey.plan.segments[journey.plan.index_at(old)]
		var approaching_debris: bool = site["challenge"] == "debris" and absf(old - float(site["obstacle_at"])) < 13.0
		if approaching_debris:
			journey.jeep.speed = minf(journey.jeep.speed, 1.6)
		journey._drive(Vector2(0.0, 0.5 if approaching_debris else 1.0), 0.34)
		elapsed += 0.34
		if absf(old - journey.jeep.progress) > 0.001:
			continue
		var index := journey.plan.index_at(old)
		var section := journey.plan.segments[index]
		var at := float(section["obstacle_at"])
		if not check(absf(old - at) < 10.0 and not stopped.has(index), "Unexpected persistent obstruction at %.1f (%s) by %s" % [old, section["id"], journey.jeep.blocking_body]):
			break
		stopped[index] = true
		var peer: CharacterBody3D = journey._peers[1]
		journey.jeep.speed = 0.0
		_finish_seat_action()
		if section["challenge"] in ["bridge", "traction"]:
			for name in ["repair_a", "repair_b"]:
				var id := "%d/%s" % [index, name]
				var item: RigidBody3D = journey.resources.active[id]
				peer.position = item.position - Vector3.UP * 0.7
				journey.command(1, "carry")
				check(journey.held.get(1) == id, "Could not pick up repair material")
				peer.position = journey.plan.point(at - 3.1, 1.4)
				journey.command(1, "place")
			check(journey.resources.repaired(index), "Repair did not open the crossing")
		elif section["challenge"] == "debris":
			for name in ["blocker", "debris"]:
				var item: RigidBody3D = journey.resources.active["%d/%s" % [index, name]]
				peer.position = item.position - Vector3.UP * 0.7
				journey.command(1, "carry")
				check(journey.held.has(1), "Could not carry debris")
				var pullout := journey.plan.point(at, 6.4)
				item.position = pullout + Vector3.UP * 0.7
				journey.command(1, "carry")
		peer.position = journey.jeep.position + Vector3.RIGHT * 2.5
		_finish_seat_action()
		await get_tree().physics_frame
	check(journey.finished and stopped.size() >= 4, "Did not traverse all required crossings")
	print("Route test end: %.1f m, %.1f s simulated, %d obstacles cleared" % [journey.jeep.progress, elapsed, stopped.size()])
	Net.leave()
	get_tree().quit(1 if failed else 0)


func _finish_seat_action() -> void:
	journey.command(1, "seat")
	journey._update_seated(1, 0.40)

func _check_movement_and_crash() -> void:
	var host: CharacterBody3D = journey._peers[1]
	check(journey.driver == 0 and journey.walkers[1], "Team did not start on foot in camp")
	check(RouteRescue.nearest_station(journey.plan, host.position) == 0, "Spawn missed camp")
	journey._walk(1, Vector2.ZERO, 0.0, 0.05)
	await get_tree().physics_frame
	for i in 20:
		journey._walk(1, Vector2.ZERO, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
	journey.command(1, "jump")
	journey._walk(1, Vector2.ZERO, 0.0, 1.0 / 60.0)
	var movement: ExpeditionMovement = journey._movement[1]
	check(host.velocity.y > 0.0 and movement.stamina < 0.84, "Jump did not leave ground or spend stamina")
	journey.command(1, "jump")
	for i in 12:
		await get_tree().physics_frame
		journey._walk(1, Vector2.ZERO, 0.0, 1.0 / 60.0)
	check(movement.stamina > 0.80 and movement.stamina < 0.84, "Jump replenished too quickly or was repeated in air")
	for i in 52:
		await get_tree().physics_frame
		journey._walk(1, Vector2.ZERO, 0.0, 1.0 / 60.0)
	check(host.is_on_floor(), "Jump did not land")
	journey._walk(1, Vector2(0,-1), 0.0, 0.1, true)
	check(movement.running and movement.stamina < 0.91, "Sprint did not consume stamina")
	for i in 100:
		await get_tree().physics_frame
		journey._walk(1, Vector2.ZERO, 0.0, 1.0 / 60.0)
	check(movement.stamina > 0.90, "Stamina did not recover")
	host.position = RouteRescue.station_position(journey.plan, 1)
	journey.command(1, "revive")
	check(journey._last_checkpoint == 1, "Camp was not successfully activated")
	journey._last_checkpoint = 0
	host.position = journey.jeep.position + Vector3.RIGHT * 2.5
	_finish_seat_action()
	check(journey.driver == 1 and not journey.walkers[1], "Driver could not take the front seat")
	var wall := StaticBody3D.new()
	wall.collision_layer = 16
	add_child(wall)
	wall.position = journey.jeep.to_global(Vector3(0.0, 1.25, -2.85))
	var collision := CollisionShape3D.new()
	var barrier := BoxShape3D.new()
	barrier.size = Vector3(6.0, 2.7, 0.20)
	collision.shape = barrier
	wall.add_child(collision)
	await get_tree().physics_frame
	journey.jeep.speed = RouteVehicle.TOP_SPEED
	journey._drive(Vector2(0,1), 0.27)
	check(journey.jeep.glass_broken and journey.rescue.bodies.has(1), "Frontal impact did not break glass or eject driver")
	check(journey.health[1] > 0.0 and journey.health[1] < RouteJourney.MAX_HEALTH, "A typical crash must injure the driver without killing them")
	if journey.rescue.bodies.has(1):
		var doll := RouteRescue.ragdoll(journey.rescue.bodies[1])
		check(doll.poses().size() == 14, "Ejected player did not have jointed limbs")
		var start_pose: Transform3D = doll.poses()[1]
		for frame in 20:
			await get_tree().physics_frame
		var after_pose: Transform3D = doll.poses()[1]
		check(start_pose.origin.distance_to(after_pose.origin) > 0.15 and after_pose.is_finite(), "Ragdoll segment did not react to the impact")
		journey._revive(0, true)
	wall.queue_free()
	await get_tree().physics_frame
	journey.jeep.place(journey.plan, 5.0, 0.0, false)
	journey.jeep.set_glass_broken(false)
	journey.jeep.speed = 0.0

	host.position = journey.jeep.position + Vector3.RIGHT * 2.5
	_finish_seat_action()
	journey.jeep.impact = journey.jeep.global_basis.x * 3.5
	journey._crash()
	check(not journey.jeep.glass_broken and journey.rescue.bodies.has(1), "Side impact should eject without breaking the windshield")
	if journey.rescue.bodies.has(1):
		var downed: RigidBody3D = journey.rescue.bodies[1]
		check(downed.linear_velocity.dot(journey.jeep.global_basis.x) > 2.5, "Side impact launched in the wrong direction")
		host.rotation = Vector3(0.29,0.51,-0.40)
		journey._revive(0, true)
		check(host.global_basis.y.dot(Vector3.UP) > 0.9999,"Revival left the walking body tilted like the jeep")
		host.rotation = Vector3(-0.40,-0.73,0.37)
		var stunned := journey._hurt(1,10.0,Vector3.ZERO,true)
		stunned.linear_velocity = Vector3.ZERO
		journey._stunned[1] = journey._physics_clock-1.0
		journey._recover_stunned()
		check(journey.walkers[1] and host.global_basis.y.dot(Vector3.UP) > 0.9999,
			"Getting up from a ragdoll left the player tilted")
	await get_tree().physics_frame
	await _check_camera()

func _check_camera() -> void:
	var camera := journey._camera
	var focal := journey.plan.point(35.0) + Vector3.UP * 5.0
	for frame in 45:
		camera.follow(focal, focal, 0, 0, 4.2, false, 7.8, true, true, 1.0 / 60.0)
	check(not camera.first_person and camera.fov > 75.0, "Open sprint view did not stay third-person with sprint FOV")
	var wall := StaticBody3D.new()
	wall.collision_layer = 16
	add_child(wall)
	wall.position = focal + Vector3(0,0,0.65)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4,4,0.20)
	collision.shape = shape
	wall.add_child(collision)
	await get_tree().physics_frame
	for frame in 28:
		camera.follow(focal, focal, 0, 0, 4.2, false, 0.0, false, true, 1.0 / 60.0)
	check(camera.first_person and camera.position.distance_to(focal) < 0.3, "Tight passage camera did not switch to eye position")
	wall.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	for frame in 48:
		camera.follow(focal, focal, 0, 0, 4.2, false, 0.0, false, true, 1.0 / 60.0)
	check(not camera.first_person and absf(camera.h_offset) < 0.01, "Open walking view did not recover")
	var resolution := camera.get_viewport().get_visible_rect().size
	check(camera.unproject_position(focal).x < resolution.x * 0.44,"The explorer still covers the center reticle")
	var original_heading := camera.global_basis.z
	camera.follow(focal,focal,0.75,0.0,4.2,false,0.0,false,true,1.0/60.0)
	check(original_heading.angle_to(camera.global_basis.z) < 0.30,"The camera snapped through a fast turn")
	for frame in 42:
		camera.follow(focal,focal,0.75,0.0,4.2,false,0.0,false,true,1.0/60.0)
	check(absf(Vector3.BACK.angle_to(camera.global_basis.z)-0.75) < 0.05,"The camera did not settle after turning")
	camera.camera_aim = true
	camera.optical_zoom = 4.0
	for frame in 58:
		camera.follow(focal,focal,0.75,0.0,4.2,false,0.0,false,true,1.0/60.0)
	check(camera.first_person and absf(camera.fov-ExpeditionView.lens_fov(4.0)) < 0.15,"The viewfinder did not apply optical zoom")
	camera.camera_aim = false
	camera.optical_zoom = 1.0
	camera.follow(focal, focal, 0, 0, 4.2, true, 0.0, false, false, 1.0 / 60.0)
	check(camera.first_person, "Cabin did not force first person")

func _check_driving_controls() -> void:
	var host: CharacterBody3D = journey._peers[1]
	host.position = journey.jeep.to_global(Vector3(2.25,0.0,0.0))
	_finish_seat_action()
	journey.command(1, "shift_up")
	check(journey.jeep.gear == 2, "Driver could not select second gear")
	for frame in 105:
		await get_tree().physics_frame
		journey._drive(Vector2(0.85,1.0), 1.0/60.0)
	check(absf(journey.jeep.lateral) > 1.1, "Steering still locked the jeep to the trail")
	journey.jeep.place(journey.plan,5.0,0.0,false)
	journey.jeep.speed = 0.0
	journey.jeep.falling_speed = 0.0
	journey.command(1, "shift_down")
	journey.command(1, "shift_down")
	check(journey.jeep.gear == 0, "Driver could not select neutral")
	journey._drive(Vector2(0.0,1.0), 1.0/60.0)
	check(is_zero_approx(journey.jeep.speed), "Throttle accelerated in neutral")
	journey.command(1, "shift_up")
	_finish_seat_action()

func _check_light_camera_and_ground() -> void:
	var jeep := journey.jeep
	var gear := RigidBody3D.new()
	gear.mass = 1.2
	gear.collision_layer = 2
	gear.gravity_scale = 0.0
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.33,0.27,0.30)
	collision.shape = box
	gear.add_child(collision)
	journey.add_child(gear)
	gear.position = jeep.to_global(Vector3(0,0.65,-2.42))
	await get_tree().physics_frame
	await get_tree().physics_frame
	jeep.speed = 4.0
	var next := jeep.progress + 1.1
	check(jeep.advance(journey.plan,next,0.0,false) and jeep.progress >= next,
		"A light camera blocked the jeep")
	await get_tree().physics_frame
	check(gear.linear_velocity.length() > 0.4,"The jeep did not push the camera")
	gear.queue_free()
	jeep.place(journey.plan,5.0,0.0,false)
	jeep.speed = 0.0
	var player: CharacterBody3D = journey._peers[1]
	var slope := journey.plan.point(31.0,-10.0)
	slope.y = journey.terrain.ground_surface_y(slope)-0.18
	player.position = slope
	player.velocity = Vector3.ZERO
	journey._walk(1,Vector2.ZERO,0.0,1.0/60.0)
	check(player.position.y >= journey.terrain.ground_surface_y(player.position)-0.08,
		"The player remained inside a sloped terrain triangle")

func _check_detached_ground() -> void:
	var seam := RouteTerrain.CHUNK * 6.0
	journey.terrain.stream(5.0,PackedFloat32Array([seam]))
	await get_tree().physics_frame
	await get_tree().physics_frame
	for ds in [-0.19,0.0,0.19]:
		for x in [-33.1,-11.4,0.0,24.7,33.1]:
			var point := journey.plan.point(seam+ds,x)
			var sample := journey.terrain.ground_sample_y(point)
			var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*30.0,point-Vector3.UP*30.0,1)
			var hit := journey.get_world_3d().direct_space_state.intersect_ray(ray)
			check(not hit.is_empty() and is_finite(sample) and absf(sample-float(hit.get("position",point).y)) < 0.06,
				"Unloaded or mismatched ground across a remote chunk seam")
	check(is_nan(journey.terrain.ground_sample_y(journey.plan.point(seam,RoutePlan.WIDTH+0.25))),
		"Ground sampler reported support past the terrain edge")
	journey.terrain.stream(5.0)

func _check_aimed_pickup() -> void:
	var player: CharacterBody3D = journey._peers[1]
	var base := journey.plan.point(25.0,1.0)+Vector3.UP*2.0
	player.position = base
	for label: String in ["aim_left","aim_right"]:
		journey.resources._define(0,label,"crate",25.0,1.0,0.0)
		var id := "0/"+label
		journey.resources._spawn(id)
		journey.resources.active[id].position = base+Vector3(-0.75 if label == "aim_left" else 0.70,0.65,-1.6)
	var camera := journey._camera
	camera.position = base+Vector3(0,1.25,1.45)
	camera.look_at(journey.resources.active["0/aim_right"].position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var aimed := journey._aimed_pickup(player)
	check(aimed == "0/aim_right","The reticle selected something other than the item under it")
	journey.command(1,"carry",aimed)
	check(journey.held.get(1) == aimed,"The interaction picked up a different item from the reticle")
	journey.command(1,"carry",aimed)
	for id in ["0/aim_left","0/aim_right"]:
		journey.resources.active[id].queue_free()
		journey.resources.active.erase(id)
		journey.resources.specs.erase(id)

func _check_vehicle_repairs() -> void:
	var jeep := journey.jeep
	var player: CharacterBody3D = journey._peers[1]
	jeep.impact = -jeep.global_basis.z*10.0
	journey._last_part_impact = -1.0
	journey._crash()
	check("hood" in jeep.missing_parts and jeep.missing_parts.size() == 2,
		"A severe frontal crash did not detach the hood and one wheel")
	check(jeep.drive_condition() < 0.4,"The missing wheel did not reduce driving performance")
	for id in jeep.missing_parts.duplicate():
		var key: String = "jeep/"+id
		var part: RigidBody3D = journey.resources.active.get(key)
		check(part != null and not part.freeze,"A detached jeep piece was not a movable body")
		if not part:
			return
		player.position = part.position-Vector3.UP*0.7
		journey.command(1,"carry")
		check(journey.held.get(1) == key,"Could not pick up the detached piece")
		player.position = jeep.part_mount(id)+jeep.global_basis.x*0.94
		journey.command(1,"place")
		check(id not in jeep.missing_parts and not journey.resources.active.has(key),
			"The piece did not reattach to its mount")
	check(is_equal_approx(jeep.drive_condition(),1.0),"Repairs did not restore driving performance")
	await get_tree().physics_frame

func _check_cargo_and_rescue() -> void:
	var host: CharacterBody3D = journey._peers[1]
	var id := "0/cargo_test"
	journey.resources._define(0, "cargo_test", "crate", 7.5, 2.7, 0.0)
	journey.resources._spawn(id)
	var item: RigidBody3D = journey.resources.active[id]
	host.position = item.position - Vector3.UP * 0.7
	journey.command(1, "carry")
	check(journey.held.get(1) == id, "Could not pick up test cargo")
	host.position = journey.jeep.to_global(Vector3(1.9, 0.0, 1.5))
	journey.command(1, "place")
	check(item.collision_layer == RouteVehicle.CARGO_LAYER and not item.freeze, "Cargo did not enter the physical bed")
	_finish_seat_action()
	for frame in 245:
		await get_tree().physics_frame
		journey._drive(Vector2(0.6 * sin(frame * 0.023), 1), 1.0 / 60.0)
		journey.jeep.update_cargo(item)
	check(journey.jeep.progress > 13.0 and journey.jeep.in_bed(item.position), "Cargo fell out during ordinary steering")
	journey.resources.active.erase(id)
	journey.resources.specs.erase(id)
	item.queue_free()
	journey.jeep.place(journey.plan, 5.0, 0.0, false)
	journey.jeep.speed = 0.0
	_finish_seat_action()
	var downed := journey._knock_out(1)
	downed.position.y -= 20.0
	journey.rescue.update_losses(journey.plan, journey.jeep.progress, journey.held)
	check(journey.rescue.lost.has(1) and not journey.rescue.bodies.has(1), "Fallen body was not marked lost")
	journey._check_failure()
	check(journey.failed, "Losing the entire team must fail the expedition")
	journey.command(1, "revive")
	check(journey.rescue.down(1), "Failed expedition revived without returning to camp")
	journey._revive(0, true)
	journey.failed = false
	for index in journey.plan.segments.size():
		var station := RouteRescue.station_position(journey.plan, index)
		check(RouteRescue.nearest_station(journey.plan, station) == index, "Checkpoint lookup missed a transition")
	journey.jeep.place(journey.plan, 5.0, 0.0, false)
	host.position = journey.plan.point(5.0, 2.2)
	_finish_seat_action()

func _preview() -> void:
	DirAccess.make_dir_recursive_absolute("res://.godot/route-previews")
	for section in journey.plan.segments:
		var at := float(section["obstacle_at"])
		match section["id"]:
			"arrival":
				at = 18.0
			"exit":
				at = RoutePlan.LENGTH - 9.0
		journey.terrain.stream(at - 9.0)
		journey.resources.stream(at - 9.0, {})
		journey.jeep.place(journey.plan, at - 10.0, 0.0, false)
		journey.set_physics_process(false)
		var view_from := journey.plan.point(at - 14.0, 0.5) + Vector3.UP * 3.25
		var view_target := journey.plan.point(at + 1.0) + Vector3.UP * 0.9
		match section["id"]:
			"bog", "rapids", "ravine":
				view_from = journey.plan.point(at - 8.5, -1.2) + Vector3.UP * 3.0
			"ruins":
				view_target = journey.plan.point(at + 12, 9.0) + Vector3.UP
		journey._camera.position = view_from
		journey._camera.look_at(view_target)
		for frame in 8:
			await RenderingServer.frame_post_draw
		var path := "res://.godot/route-previews/%s.png" % section["id"]
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
		if section["id"] == "rapids":
			var lip := journey.plan.falls_lip(at)
			var pool := lip + Vector3(-2.7,-RoutePlan.FALLS_HEIGHT,0)
			journey._camera.position = pool + Vector3(-12.7,4.15,5.48)
			journey._camera.look_at(pool + Vector3(0.9,2.31,0))
			for frame in 30:
				await RenderingServer.frame_post_draw
			var falls_path := ProjectSettings.globalize_path("res://.godot/route-previews/waterfall.png")
			get_viewport().get_texture().get_image().save_png(falls_path)
		if section["id"] == "canopy":
			journey._camera.position = journey.plan.point(at - 25.0, 0.45) + Vector3.UP * 1.65
			journey._camera.look_at(journey.plan.point(at - 13.0) + Vector3.UP * 1.85)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var foot_path := ProjectSettings.globalize_path("res://.godot/route-previews/canopy-foot.png")
			get_viewport().get_texture().get_image().save_png(foot_path)
		if section["id"] == "bluffs":
			var lookout := float(section["branch_at"])
			var side := float(section["side"])
			var position := journey.plan.point(lookout, side * 25.0) + Vector3.UP * 2.0
			journey.terrain.stream(lookout)
			journey._camera.position = position
			journey._camera.look_at(position + Vector3(side * 55.0, 2.0, -32.0))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var view := ProjectSettings.globalize_path("res://.godot/route-previews/bluffs-lookout.png")
			get_viewport().get_texture().get_image().save_png(view)
