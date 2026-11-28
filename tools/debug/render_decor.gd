extends SceneTree
# Debug: render one decor type to PNG.  godot --path . --script tools/debug/render_decor.gd -- palm out.png
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var root := Node3D.new()
	get_root().add_child(root)
	MapBuilder.environment(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var mi := MeshInstance3D.new()
	mi.mesh = Decor.build(args[0], rng)
	root.add_child(mi)
	var cam := Camera3D.new()
	root.add_child(cam)
	var hh := float(args[2]) if args.size() > 2 else 6.0
	cam.look_at_from_position(Vector3(0, hh, 7), Vector3(0, hh, 0))
	cam.current = true
	for i in 8:
		await process_frame
	get_root().get_texture().get_image().save_png(args[1])
	quit()
