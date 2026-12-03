extends Node
# Debug: a character holding each item, close-ups of the hands.
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0]
	var body: String = a[1]
	var kinds: Array = a[2].split(",")
	var raise: float = float(a[3])
	var root := Node3D.new()
	add_child(root)
	get_window().size = Vector2i(800, 600)
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation = Vector3(-0.9, 0.5, 0.0)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.7)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 30
	cam.current = true
	for kind: String in kinds:
		var guy := PlayerModel.new({"body": body, "hat": "none"})
		root.add_child(guy)
		var item := RigidBody3D.new()
		item.set_meta("kind", kind)
		var model: Array = ItemModels.build(kind)
		var visual: Node3D = model[0]
		visual.name = "Visual"
		item.add_child(visual)
		item.freeze = true
		root.add_child(item)
		var grips := {}
		for side: int in [1, -1]:
			var socket: Node3D = visual.find_child("GripRight" if side > 0 else "GripLeft", true, false) as Node3D
			if socket:
				grips[side] = socket
		if not grips.is_empty():
			item.set_meta("grip_markers", grips)
		item.set_meta("grip_dimensions", (model[1] as Vector3).max(Vector3.ONE * 0.01))
		var player := Transform3D.IDENTITY
		for f in 40:
			guy.animate(PlayerModel.A.IDLE, 0.0, 0.0, 0.05, false)
			if RouteWeapons.handled(item):
				item.global_transform = RouteWeapons.held_pose(player, item, 1.45, Vector2(0.0, 0.0), RouteWeapons.SWING_REST, raise)
			else:
				item.global_transform = ExpeditionGrip.carry_pose(player, item)
			RouteWeapons.pose_body(guy, player, item, 1.45)
			guy.pose_grip(ExpeditionGrip.contacts(item, player), 0.05)
			await get_tree().process_frame
		var report: Dictionary = ExpeditionGrip.contacts(item, player)
		for k: int in report:
			var sk: Skeleton3D = guy._skel
			var hb: int = guy.rig_bone("hand." + (guy._right if k > 0 else guy._left))
			var mb: int = guy.rig_bone("middle.01." + (guy._right if k > 0 else guy._left))
			var w: Vector3 = sk.to_global(sk.get_bone_global_pose(hb).origin)
			var m: Vector3 = sk.to_global(sk.get_bone_global_pose(mb).origin)
			var ub: int = guy.rig_bone("upper_arm." + (guy._right if k > 0 else guy._left))
			var lb: int = guy.rig_bone("forearm." + (guy._right if k > 0 else guy._left))
			var sh: Vector3 = sk.to_global(sk.get_bone_global_pose(ub).origin)
			var el: Vector3 = sk.to_global(sk.get_bone_global_pose(lb).origin)
			print("shoulder ", sh, " reach ", sh.distance_to(el) + el.distance_to(w), " to contact ", sh.distance_to(report[k][0]), " palm ", w.distance_to(m))
			print(kind, " side ", k, " contact ", report[k][0], " wrist ", w, " knuckle ", m, " gap ", (w.lerp(m, 0.6)).distance_to(report[k][0]))
		var hand: Vector3 = ExpeditionGrip.contacts(item, player)[1][0]
		var side: int = int(a[4]) if a.size() > 4 else 1
		if side < 0: hand = ExpeditionGrip.contacts(item, player)[-1][0]
		var views: Array = [[Vector3(0.5 * side, -0.1, -1.0), "front"], [Vector3(1.0 * side, 0.1, -0.15), "out"], [Vector3(0.35 * side, 1.0, -0.5), "top"], [Vector3(0.3 * side, -1.0, -0.5), "below"]]
		for v: Array in views:
			cam.fov = 30
			cam.look_at_from_position(hand + (v[0] as Vector3).normalized() * 0.95, hand)
			await get_tree().process_frame
			await get_tree().process_frame
			var image: Image = get_tree().root.get_texture().get_image()
			image.resize(image.get_width() / 2, image.get_height() / 2)
			image.save_png("%s/%s_%s_%s.png" % [out, kind, body, v[1]])
		guy.set_headless(true)
		cam.fov = 75
		cam.look_at_from_position(Vector3(0.0, 1.45, -0.05), Vector3(0.0, 1.43, -1.0))
		await get_tree().process_frame
		await get_tree().process_frame
		var eye: Image = get_tree().root.get_texture().get_image()
		eye.resize(eye.get_width() / 2, eye.get_height() / 2)
		eye.save_png("%s/%s_%s_eye.png" % [out, kind, body])
		guy.queue_free()
		item.queue_free()
		await get_tree().process_frame
	get_tree().quit()
