extends Node3D

const HATS := {"pith":"Hat_pith", "pith_goggles":"Hat_pith", "bucket":"Hat_bucket",
	"navy":"Hat_navy", "ranger":"Hat_ranger", "cap":"Hat_cap"}
const MOTIONS := [PlayerModel.A.WALK, PlayerModel.A.RUN, PlayerModel.A.CROUCH,
	PlayerModel.A.AIR, PlayerModel.A.AIM, PlayerModel.A.KNOCKED, PlayerModel.A.DOWNED]

func _ready() -> void:
	call_deferred("_check")

func _check() -> void:
	for id in ["man1", "man3", "man4", "man5"]:
		var model := PlayerModel.new({"body":id})
		add_child(model)
		if not model._skel or model._skel.get_bone_count() != 48 or model._skel.find_bone("bandana_drape") < 0:
			_fail("%s lost part of its skeleton" % id)
			return
		for hat in HATS.keys() + ["none"]:
			model.set_look({"body":id, "hat":hat})
			for name in HATS.values():
				if not _expect(model, name, HATS.get(hat, "") == name):
					return
			if not _expect(model, "Hat_cap_visor", hat == "cap") or not _expect(model, "Hat_goggles", hat == "pith_goggles"):
				return
		for shirt in ["khaki", "field_safari", "vest", "yellow", "hawaii", "raincoat", "hoodie"]:
			model.set_look({"body":id, "shirt":shirt})
			var jacket: bool = shirt in ["raincoat", "hoodie"]
			if not _expect(model, "Shirt", not jacket) or not _expect(model, "Shirt_long", jacket) 				or not _expect(model, "Vest", shirt == "vest") or not _expect(model, "Shirt_flowers", shirt == "hawaii"):
				return
			if not _expect(model, "Field_shirt_panel", shirt == "field_safari"):
				return
			if not _expect(model, "Shirt_tree", shirt == "yellow") or not _expect(model, "Pack_straps_vest", shirt == "vest"):
				return
		var bandana_meshes := {"red":"Bandana_flowers", "blue":"Bandana_pattern", "green":"Bandana_leaves",
			"orange":"Bandana_checks", "skull":"Bandana_skull"}
		for bandana in bandana_meshes.keys() + ["white"]:
			model.set_look({"body":id, "bandana":bandana})
			for piece in ["Bandana", "Bandana_knot", "Bandana_tails"]:
				if not _expect(model, piece, true):
					return
			for motif in bandana_meshes:
				if not _expect(model, bandana_meshes[motif], motif == bandana):
					return
		for pants in ["green_shorts", "brown_shorts", "khaki_cargo", "dark", "navy_boots"]:
			model.set_look({"body":id, "pants":pants})
			var shorts: bool = pants in ["green_shorts", "brown_shorts", "navy_boots"]
			if not _expect(model, "Pants", not shorts) or not _expect(model, "Shorts", shorts):
				return
			var shoe: String = CosmeticDB.get_def("pants", pants)["footwear"]
			for variant in ["field", "hiker", "sneaker"]:
				if not _expect(model, "Footwear_" + variant, variant == shoe):
					return
		if not model._backpack or not _expect(model, "Backpack", false):
			_fail("Failed to attach the pack on %s" % id)
			return
		var foot := model._skel.find_bone("foot.L")
		model.animate(PlayerModel.A.IDLE, 0.0, 0.0, 0.2)
		var idle_foot := model._skel.get_bone_pose_rotation(foot)
		var changed := false
		for frame in 48:
			model.animate(PlayerModel.A.WALK, 0.0, 3.4, 1.0 / 60.0)
			changed = changed or idle_foot.angle_to(model._skel.get_bone_pose_rotation(foot)) > 0.12
		if not changed:
			_fail("Walk clip did not reach the foot on %s" % id)
			return
		for anim in MOTIONS:
			for frame in 18:
				model.animate(anim, 0.21, 3.4, 1.0 / 60.0)
				model._skel.force_update_all_bone_transforms()
				for bone in model._skel.get_bone_count():
					if not model._skel.get_bone_global_pose(bone).is_finite():
						_fail("Invalid wardrobe rig pose for %s, animation %d" % [id, anim])
						return
		model.free()
	print("Wardrobe: 4 rigs, all hats, bandanas, shirts and pants selections, 7 animation states")
	get_tree().quit()

func _expect(model: PlayerModel, name: String, on: bool) -> bool:
	var mesh := model._mesh(name)
	if mesh and mesh.visible == on:
		return true
	_fail("Unexpected visibility for %s on %s" % [name, model.look["body"]])
	return false

func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
