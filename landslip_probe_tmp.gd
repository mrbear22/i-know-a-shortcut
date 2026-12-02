extends SceneTree

var main: Node
var route: Node
var player: CharacterBody3D
var jeep: CharacterBody3D

func _initialize() -> void:
	call_deferred("_run")

func frames(count: int) -> void:
	for index: int in count:
		await physics_frame

func button(label: String) -> Button:
	for candidate: Button in main.screen.find_children("*", "Button", true, false):
		if candidate.text == label:
			return candidate
	return null

func key(code: Key, pressed: bool) -> void:
	if Input.is_physical_key_pressed(code) == pressed:
		return
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(code: Key) -> void:
	key(code,true)
	key(code,false)

func look(at: Vector3, pitch: float) -> void:
	var offset: Vector3 = at - player.position
	var yaw: float = atan2(-offset.x, -offset.z)
	var sensitivity: float = root.get_node("Settings").get_value("mouse_sensitivity")
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.relative = Vector2(-angle_difference(route._yaw, yaw) / (0.003 * sensitivity),
		(route._pitch - pitch) / (0.0024 * sensitivity))
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func shot(name: String, target: Vector3, pitch: float) -> void:
	look(target,pitch)
	await frames(30)
	await RenderingServer.frame_post_draw
	print("FRAME ", name, " ", root.get_texture().get_image().save_png("res://docs/jungle-preview/" + name + ".png"))

func walk_to(target: Vector3, limit: int = 400) -> bool:
	for i: int in limit:
		if route.finished or Vector2(target.x - player.position.x, target.z - player.position.z).length() < 0.58:
			key(KEY_W,false)
			await frames(8)
			return true
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		look(target,-0.14)
		key(KEY_W,true)
		if i % 52 == 50:
			tap(KEY_SPACE)
		await physics_frame
	key(KEY_W,false)
	print("WALK FAIL ",target," at ",player.position)
	return false

func brake() -> void:
	key(KEY_W,false)
	key(KEY_A,false)
	key(KEY_D,false)
	key(KEY_S,true)
	await frames(38)
	key(KEY_S,false)

func drive_to(target: Vector3, limit: int = 340) -> bool:
	for i: int in limit:
		if route.finished:
			await brake()
			return true
		var offset: Vector3 = target - jeep.position
		if Vector2(offset.x, offset.z).length() < 2.15:
			await brake()
			print("DRIVE REACHED ", jeep.position, " heading ", jeep.rotation.y)
			return true
		var desired: float = atan2(-offset.x,-offset.z)
		var error: float = angle_difference(jeep.rotation.y,desired)
		key(KEY_W,true)
		key(KEY_A,error > 0.09)
		key(KEY_D,error < -0.09)
		await physics_frame
	await brake()
	print("DRIVE BLOCKED ",target," at ",jeep.position," by ",jeep.blocking_body)
	return false

func _run() -> void:
	main = load("res://src/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await frames(8)
	var create: Button = button("Створити гру")
	if not create or not button("Приєднатися"):
		quit(2)
		return
	create.pressed.emit()
	button("Створити").pressed.emit()
	var intro: bool = main._navigation != null
	for i: int in 500:
		if main.journey:
			break
		await physics_frame
	route = main.journey
	if not route or not route.jeep:
		quit(3)
		return
	player = route._peers[1]
	jeep = route.jeep
	var scene: Node = route.get_node("JunglePass")
	print("NORMAL MENU / INTRO ",intro," / EXISTING SCENE ",scene.scene_file_path)
	await frames(54)
	await shot("landslip-01-expedition",Vector3(-19,9,-11),-0.035)
	tap(KEY_E)
	await frames(49)
	if route.driver != 1:
		quit(4)
		return
	var drove: bool = await drive_to(Vector3(-6.6,0,17.4))
	var first_stop: Vector3 = jeep.position
	var first_heading: float = jeep.rotation.y
	tap(KEY_Z)
	tap(KEY_Z)
	key(KEY_W,true)
	key(KEY_D,true)
	await frames(49)
	await brake()
	var reversed: bool = jeep.gear == -1 and jeep.position.distance_to(first_stop) > 0.65
	var steered: bool = absf(angle_difference(first_heading,jeep.rotation.y)) > 0.15
	tap(KEY_E)
	await frames(45)
	var exited: bool = route.driver == 0 and player.is_on_floor()
	print("MANEUVER ",drove, " REVERSE ",reversed," STEER ",steered," EXIT ",exited," at ",player.position)
	var ground: MeshInstance3D = scene.get_node("Landscape/Ground")
	var water: MeshInstance3D = scene.get_node("Landscape/Water")
	var trunk: MeshInstance3D = scene.get_node("Landscape/FallenTrunk")
	var solid_tree: bool = trunk.get_child_count() > 0 and trunk.get_child(0) is StaticBody3D
	var relief: float = ground.get_aabb().size.y
	print("RELIEF ",relief," WATER ",water.get_aabb().size," TRUNK COLLISION ",solid_tree)
	var bank: bool = await walk_to(Vector3(-11.1,0,14.3))
	await shot("landslip-02-scar",Vector3(-19.6,8,-8.4),-0.13)
	var foot: bool = await walk_to(Vector3(-17,0,14.8))
	await shot("landslip-03-shore",Vector3(-10.9,0,0.4),-0.17)
	# Return to the same vehicle after the on-foot detour.
	var near: Vector3 = jeep.position + Vector3(-2.1,0,1.7)
	var returned: bool = await walk_to(near)
	tap(KEY_E)
	await frames(52)
	var reseated: bool = route.driver == 1
	print("BANK ",bank," EXPLORATION ",foot," SAME JEEP ",returned and reseated)
	if reseated:
		while jeep.gear < 1:
			tap(KEY_X)
		await drive_to(Vector3(3.8,0,17.2))
		await drive_to(Vector3(12.4,0,11.3))
		await drive_to(Vector3(14,0,1))
		await drive_to(Vector3(18.0,0,-11.0))
		if not route.finished:
			await drive_to(Vector3(16.8,0,-22.8))
	var finished: bool = route.finished
	if finished:
		for i: int in 600:
			if main.lobby:
				break
			await physics_frame
	var camp: bool = main.lobby != null and root.get_node("Game").next_level() == 2
	print("FINISH ",finished," NORMAL CAMP ",camp)
	quit(0 if intro and drove and reversed and steered and exited and solid_tree and relief > 12.0 and bank and foot and reseated and finished and camp else 7)

