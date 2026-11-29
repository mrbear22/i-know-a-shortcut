extends Node3D

func _ready() -> void:
	call_deferred("_check")

func _check() -> void:
	var failed := false
	for id in ["man1", "man3", "man4", "man5"]:
		var model := PlayerModel.new({"body": id})
		add_child(model)
		for kind in ["stone", "crate", "plank", "log", "branch", "barrel", "camera", "mic"]:
			var data: Dictionary = RouteResources.MATERIALS.get(kind, {})
			var item := RigidBody3D.new()
			item.freeze = true
			item.mass = data.get("mass", 1.2)
			item.set_meta("kind",kind)
			var size: Vector3 = data.get("size",Vector3.ZERO)
			if size == Vector3.ZERO:
				var build := ItemModels.build(kind)
				item.add_child(build[0])
				size = build[1]
			item.set_meta("grip_surface", data.get("grip_surface", "box"))
			var collider := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = size
			collider.shape = box
			item.add_child(collider)
			add_child(item)
			item.global_transform = ExpeditionGrip.carry_pose(model.global_transform, item)
			var contacts := ExpeditionGrip.contacts(item, model.global_transform)
			if contacts.size() != (1 if kind in ["stone", "camera"] else 2):
				failed = true
				push_error("Unexpected number of hands on %s" % kind)
			for tick in 24:
				model.animate(PlayerModel.A.WALK, 0.0, 2.5, 1.0 / 60.0)
				model.pose_grip(contacts, 1.0 / 60.0)
				model._skel.force_update_all_bone_transforms()
				for side in contacts:
					var suffix: String = model._right if side > 0 else model._left
					var wrist := model._skel.find_bone("hand." + suffix)
					var point := model._skel.to_global(model._skel.get_bone_global_pose(wrist).origin)
					var separation := point.distance_to(contacts[side][0])
					if tick >= 14 and separation > 0.13:
						failed = true
						push_error("%s %s wrist missed contact by %.3f m" % [id, kind, separation])
						break
			item.free()
		for tick in 15:
			model.animate(PlayerModel.A.IDLE, 0.0, 0.0, 1.0 / 60.0)
			model.pose_grip({}, 1.0 / 60.0)
		var digit := model._skel.find_bone("index.01.L")
		var pose := model._skel.get_bone_pose_rotation(digit)
		if absf(pose.dot(model._skel.get_bone_rest(digit).basis.get_rotation_quaternion())) < 0.999:
			failed = true
			push_error("The fingers did not return to neutral after release")
		model.free()
	if not failed:
		print("Grip: all 4 characters held 8 shapes and returned to neutral")
	get_tree().quit(1 if failed else 0)
