extends SceneTree
# Debug: close-up of the camera prop alone and in a character's hands.
func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var root := Node3D.new()
	get_root().add_child(root)
	MapBuilder.environment(root)
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(20, 20); g.mesh = pm
	g.material_override = MK.mat(Color("e6c79a")); root.add_child(g)
	var cam_item: Node3D = ItemModels.build("camera")[0]
	root.add_child(cam_item)
	cam_item.position = Vector3(-0.55, 1.0, 0)
	cam_item.rotation.y = 0.6
	var guy := PlayerModel.new({"body": "man3", "hat": "ranger"})
	root.add_child(guy)
	guy.position = Vector3(0.45, 0, 0)
	guy.rotation.y = 0.3
	var held: Node3D = ItemModels.build("camera")[0]
	root.add_child(held)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 35
	cam.look_at_from_position(Vector3(0, 1.25, -3.2), Vector3(0, 1.0, 0))
	cam.current = true
	for f in 30:
		guy.animate(PlayerModel.A.AIM, 0.0, 0.0, 0.05, false)
		held.global_transform = Transform3D(guy.global_basis, guy.to_global(guy.aim_anchor()))
		await process_frame
	get_root().get_texture().get_image().save_png(out)
	quit()
