extends SceneTree
# Debug: run (2 phases), walk, crouch, crouch-walk (side / 3-4), idle, aim on a floor plane.  -- out.png body
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var root := Node3D.new()
	get_root().add_child(root)
	MapBuilder.environment(root)
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	g.mesh = pm
	g.material_override = MK.mat(Color("7fae62"))
	root.add_child(g)
	var P := PlayerModel.A
	var plan := [[P.RUN, 6.5, 30, -1.57], [P.RUN, 6.5, 33, -1.57], [P.WALK, 3.0, 31, -1.57], [P.CROUCH, 0.0, 30, -1.57], [P.CROUCH, 1.8, 34, -0.5], [P.IDLE, 0.0, 30, 0.0], [P.AIM, 0.0, 30, 0.4]]
	var guys := []
	for i in plan.size():
		var m := PlayerModel.new({"body": a[1], "hat": "none"})
		root.add_child(m)
		m.position = Vector3(4.8 - i * 1.6, 0, 0)
		m.rotation.y = plan[i][3]
		guys.append(m)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 18
	cam.look_at_from_position(Vector3(0, 1.1, -11.5), Vector3(0, 0.95, 0))
	cam.current = true
	for f in 40:
		for i in guys.size():
			if f < plan[i][2]:
				guys[i].animate(plan[i][0], 0.0, plan[i][1], 0.033)
		await process_frame
	get_root().get_texture().get_image().save_png(a[0])
	quit()
