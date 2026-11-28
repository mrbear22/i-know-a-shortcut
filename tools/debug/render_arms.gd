extends SceneTree
# Debug: close-up of a character's arms in idle, front and side.
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0]
	var body: String = a[1] if a.size() > 1 else "man1"
	var root := Node3D.new()
	get_root().add_child(root)
	MapBuilder.environment(root)
	var guys := []
	for i in 2:
		var g := PlayerModel.new({"body": body, "hat": "none"})
		root.add_child(g)
		g.position = Vector3(-0.75 + i * 1.5, 0, 0)
		g.rotation.y = PI * (0.5 * i if a.size() < 3 else 1.0 - 0.0 * i)
		guys.append(g)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 40
	cam.look_at_from_position(Vector3(0, 1.0, -3.4), Vector3(0, 0.85, 0))
	cam.current = true
	for f in 30:
		for g in guys:
			g.animate(PlayerModel.A.IDLE, 0, 0, 0.05)
		await process_frame
	get_root().get_texture().get_image().save_png(out)
	quit()
