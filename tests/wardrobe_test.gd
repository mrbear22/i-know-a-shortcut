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
		if not model._skel or model._skel.get_bone_count() != 47:
			_fail("%s lost part of its skeleton" % id)
			return
		for hat in HATS.keys() + ["none"]:
			model.set_look({"body":id, "hat":hat})
			for name in HATS.values():
				if not _expect(model, name, HATS.get(hat, "") == name):
					return
			if not _expect(model, "Hat_cap_visor", hat == "cap") or not _expect(model, "Hat_goggles", hat == "pith_goggles"):
				return
		for shirt in ["khaki", "vest", "yellow", "hawaii", "raincoat", "hoodie"]:
			model.set_look({"body":id, "shirt":shirt})
			var jacket: bool = shirt in ["raincoat", "hoodie"]
			if not _expect(model, "Shirt", not jacket) or not _expect(model, "Shirt_long", jacket) 				or not _expect(model, "Vest", shirt == "vest") or not _expect(model, "Shirt_flowers", shirt == "hawaii"):
				return
		for pants in ["green_shorts", "khaki_cargo", "dark", "navy_boots"]:
			model.set_look({"body":id, "pants":pants})
			var shorts: bool = pants in ["green_shorts", "navy_boots"]
			if not _expect(model, "Pants", not shorts) or not _expect(model, "Shorts", shorts) or not _expect(model, "Boots", true):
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
	print("Wardrobe: 4 rigs, all hats, shirts and pants selections, 7 animation states")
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
