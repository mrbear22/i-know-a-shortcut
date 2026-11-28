extends SceneTree
var args_mode := ""
# Debug: render the 4 reference outfits side by side.  godot --path . --script tools/debug/render_crew.gd -- out.png
func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	args_mode = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else ""
	var root := Node3D.new()
	get_root().add_child(root)
	MapBuilder.environment(root)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	ground.material_override = MK.mat(Color("e6c79a"))
	root.add_child(ground)
	var looks := [{"body": "man1", "hat": "pith"}, {"body": "man3", "hat": "ranger"}, {"body": "man4", "hat": "cap"}, {"body": "man1", "hat": "bucket"}]
	var models := []
	for i in looks.size():
		var m := PlayerModel.new(looks[i])
		root.add_child(m)
		m.position = Vector3(-2.7 + i * 1.8, 0, 0)
		m.rotation.y = (i - 1.5) * -0.15 + (PI * 0.5 if args_mode == "side" else 0.0)
		models.append(m)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 38
	cam.look_at_from_position(Vector3(0, 1.2, -7.6), Vector3(0, 0.8, 0))
	cam.current = true
	var anims := [PlayerModel.A.IDLE, PlayerModel.A.WALK, PlayerModel.A.CROUCH, PlayerModel.A.WAVE]
	if args_mode == "rest":
		anims = [PlayerModel.A.IDLE, PlayerModel.A.IDLE, PlayerModel.A.IDLE, PlayerModel.A.IDLE]
	if args_mode == "aim":
		anims = [PlayerModel.A.AIM, PlayerModel.A.RUN, PlayerModel.A.PUNCH, PlayerModel.A.KNOCKED]
	for f in 26:
		for i in models.size():
			models[i].animate(anims[i], 0, 3.0 if anims[i] == PlayerModel.A.WALK or anims[i] == PlayerModel.A.RUN else 0.0, 0.05, i == 0 and args_mode == "")
		await process_frame
	get_root().get_texture().get_image().save_png(out)
	quit()
