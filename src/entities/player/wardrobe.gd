extends RefCounted
## What a rigged explorer wears: the wardrobe pieces of the character scene shown and tinted
## from the look, imported headwear fitted to the head, the rucksack fitted to its marker with
## the stowed items on it, and the head collapsed for a camera at the eyes.
##
## State: the fitted hat and backpack, the stowed item list and the headless flag. Created
## with each body (PlayerModel._build); a look change on the same body only reapplies it.
## The look itself belongs to PlayerModel. Local to each peer: the look and the stowed item
## ids arrive through the world's replicated state.
## Dependencies: the rig, cosmetic and content definitions, ItemModels.

const ModelRig = preload("res://src/entities/player/model_rig.gd")

var _rig: ModelRig
var _look: Dictionary = {}

func _init(rig: ModelRig) -> void:
	_rig = rig

var _headless: bool = false
var _wearable_hat: BoneAttachment3D
var _hat_model_path: String = ""
var _hat_head_points: PackedVector3Array = PackedVector3Array()

## Collapses the head (and the hat on it) for a camera that sits at the eyes. The head and
## whatever hangs beside it from the same parent at its height (a face mask) shrink to a point
## sunk into the chest, so the neck folds down into the collar instead of pinching into a
## spike under the camera.
func set_headless(active: bool) -> void:
	if _headless == active:
		return
	_headless = active
	if is_instance_valid(_wearable_hat):
		_wearable_hat.visible = not active
	var head_index: int = _rig.bone("head")
	if head_index < 0:
		if _rig.head:
			_rig.head.visible = not active
		return
	var parent: int = _rig.skeleton.get_bone_parent(head_index)
	var neck: float = _rig.skeleton.get_bone_rest(head_index).origin.length()
	for index: int in _rig.skeleton.get_bone_count():
		if index != head_index and (_rig.skeleton.get_bone_parent(index) != parent or _rig.skeleton.get_bone_rest(index).origin.y < _rig.skeleton.get_bone_rest(head_index).origin.y - 0.01):
			continue
		var rest: Transform3D = _rig.skeleton.get_bone_rest(index)
		_rig.skeleton.set_bone_pose_scale(index, rest.basis.get_scale() * (0.025 if active else 1.0))
		_rig.skeleton.set_bone_pose_position(index, rest.origin * 0.3 + Vector3.BACK * -neck * 0.9 if active else rest.origin)
		if neck <= 0.0:
			break

# ------------------------------------------------------------------ rigged character (GLB)
## assets/characters/explorer.glb: clean T-pose body + every wardrobe piece as its own mesh, one
## skeleton (tools/blender/base_body.py + clothes.py). We show/tint pieces from the look and drive
## the bones from the same invisible pivots the procedural animation code moves.
const HAT_MESH := {"pith": "Hat_pith", "pith_goggles": "Hat_pith", "ranger": "Hat_ranger", "bucket": "Hat_bucket", "navy": "Hat_navy", "cap": "Hat_cap"}
var _backpack: BoneAttachment3D

## A raised arm or a deep knee bend folds thin shirt and shorts panels inside out at the
## armpit and knee. With back faces culled those folds read as holes in the cloth, so
## every surface of the character also draws its inside. The materials are shared by all
## characters, so this runs once per material.
## Skin under a raised arm or a bent knee also slides a few centimetres outside the cloth,
## so shirts, shorts and trousers are pushed out slightly along their normals to stay on top.
## Base panels move out a centimetre; everything sewn or strapped on top of them moves a
## little further so the layers keep their order.
const CLOTH_GROW: Dictionary = {
	"Shirt": 0.010, "Shirt_under_vest": 0.010, "Shirt_long": 0.010, "Shorts": 0.032, "Pants": 0.032, "Trouser_turnups": 0.010,
	"Shirt_details": 0.013, "Shirt_placket": 0.013, "Shirt_collar": 0.013, "Shirt_cuffs": 0.013,
	"Shirt_flowers": 0.013, "Shirt_tree": 0.013, "Field_shirt_panel": 0.013, "Pants_cargo_pockets": 0.035,
	"Vest": 0.009, "Vest_details": 0.012, "Vest_binding_L": 0.009, "Vest_binding_R": 0.009,
	"Jacket_cuffs": 0.013, "Jacket_zip": 0.013, "Jacket_hood": 0.013,
	"Footwear_field": 0.026, "Footwear_hiker": 0.026, "Footwear_sneaker": 0.026,
	"Pack_straps": 0.003, "Pack_straps_vest": 0.003, "Belt": 0.005, "Belt_buckle": 0.007, "Hip_pouches": 0.007,
	"Belt_trousers": 0.005, "Belt_buckle_trousers": 0.007, "Hip_pouches_trousers": 0.007,
}

static func show_cloth_inside(root: Node) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (node as MeshInstance3D).mesh
		if not mesh:
			continue
		if mesh.has_meta("cloth_ready"):
			continue
		mesh.set_meta("cloth_ready", true)
		var grow: float = CLOTH_GROW.get(String(node.name), 0.0)
		if is_zero_approx(grow):
			continue
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as BaseMaterial3D
			if not material:
				continue
			# Parts can share one material but need different offsets: each mesh gets its own.
			material = material.duplicate()
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			if not is_zero_approx(grow):
				material.grow = true
				material.grow_amount = grow
			mesh.surface_set_material(surface, material)

## Model-space frame of the fitted backpack: centre and size. Items carried in the pockets
## hang from it (see set_pack_items).
var _pack_center: Vector3 = Vector3.ZERO
var _pack_size: Vector3 = Vector3.ZERO
var _pack_items: Node3D
var _pack_kinds: Array = []

## The modelled "Backpack" mesh only marks where the pack goes. The canvas rucksack prop
## is fitted into that space, its straps towards the back, and follows the chest bone.
func fit_backpack() -> void:
	var marker: MeshInstance3D = _rig.mesh("Backpack")
	var chest: int = _rig.bone("chest")
	var source: PackedScene = Content.prop("backpack")
	if chest < 0 or not marker or not source:
		return
	var slot: AABB = _rig.model_transform(marker) * marker.get_aabb()
	var pack := source.instantiate() as Node3D
	var bounds: AABB = AABB()
	var first: bool = true
	for node in pack.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = ItemModels._relative(pack, node as Node3D) * (node as MeshInstance3D).get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	if first:
		pack.free()
		return
	# Uniform scale: as wide as the marked slot and a little taller, so it reads as a real
	# rucksack rather than a flat box.
	var fit: float = minf(slot.size.x * 1.30 / bounds.size.x, slot.size.y * 1.45 / bounds.size.y)
	var turn: Basis = Basis(Vector3.UP, PI)
	_pack_size = (turn * (bounds.size * fit)).abs()
	# The front face sits where the slot's front face is, so the pack rests on the back.
	_pack_center = slot.get_center() + Vector3(0.0, slot.size.y * 0.10, (_pack_size.z - slot.size.z) * 0.5)
	_pack_center.x = 0.0
	var model_pose: Transform3D = Transform3D(turn.scaled(Vector3.ONE * fit), _pack_center - turn * (bounds.get_center() * fit))
	var to_bone := _rig.skeleton.get_bone_global_rest(chest).affine_inverse() * _rig.model_transform(_rig.skeleton).affine_inverse()
	_backpack = BoneAttachment3D.new()
	_backpack.bone_idx = chest
	_rig.skeleton.add_child(_backpack)
	_backpack.add_child(pack)
	pack.transform = to_bone * model_pose
	_tint_pack(pack)
	_pack_items = Node3D.new()
	_pack_items.name = "PackItems"
	_backpack.add_child(_pack_items)
	_pack_items.transform = to_bone * Transform3D(Basis.IDENTITY, _pack_center)
	marker.hide()
	_backpack.visible = _wears_backpack()

## The pack prop is plain grey canvas; field packs are olive drab with leather trim.
static func _tint_pack(pack: Node3D) -> void:
	for node in pack.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		for surface in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.get_active_material(surface) as StandardMaterial3D
			if not material:
				continue
			var tint := material.albedo_color
			if tint.s < 0.18 and tint.v > 0.25:
				material = material.duplicate()
				material.albedo_color = Color("6f7443").darkened(clampf(0.55 - tint.v, -0.3, 0.3))
				mesh_instance.set_surface_override_material(surface, material)

## Show what is stowed in the inventory on the backpack: long guns and tools strapped
## diagonally across it, mid-sized gear sticking out of the top, small things in the side
## pockets. `kinds` are item ids; the list is rebuilt only when it changes.
func set_pack_items(kinds: Array) -> void:
	if not _pack_items or kinds == _pack_kinds:
		return
	_pack_kinds = kinds.duplicate()
	for child in _pack_items.get_children():
		_pack_items.remove_child(child)
		child.queue_free()
	var half := _pack_size * 0.5
	var long_count: int = 0
	var top_count: int = 0
	var side_count: int = 0
	for item_kind: String in kinds:
		if item_kind.is_empty() or Content.definition("item", item_kind).is_empty():
			continue
		var built: Array = ItemModels.build(item_kind)
		var visual: Node3D = built[0]
		var size: Vector3 = built[1]
		var length: float = maxf(size.z, maxf(size.x, size.y))
		var pose: Transform3D
		if length >= 0.8:
			# Diagonal across the back, muzzle or head up over the shoulder.
			var lean := 0.62 if long_count % 2 == 0 else -0.62
			var basis := Basis(Vector3.BACK, lean) * Basis(Vector3.RIGHT, -PI * 0.5)
			pose = Transform3D(basis, Vector3(0.0, half.y * 0.45 + length * 0.08, half.z + 0.05 + long_count * 0.06))
			long_count += 1
		elif length >= 0.3:
			# Upright out of the top flap, one at each side.
			var side := 1.0 if top_count % 2 == 0 else -1.0
			var basis := Basis(Vector3.BACK, side * 0.22) * Basis(Vector3.RIGHT, PI * 0.5 if size.z >= size.y else 0.0)
			pose = Transform3D(basis, Vector3(side * half.x * 0.42, half.y * 0.70 + length * 0.22, half.z * 0.15))
			top_count += 1
		else:
			# In a side pocket.
			var side := 1.0 if side_count % 2 == 0 else -1.0
			pose = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * (half.x + size.x * 0.25), -half.y * 0.25, 0.0))
			side_count += 1
		visual.transform = pose
		_pack_items.add_child(visual)

func supports(item: Dictionary) -> bool:
	var mesh_name: String = str(item.get("mesh", ""))
	return mesh_name.is_empty() or (_rig.scene != null and _rig.mesh(mesh_name) != null)

func _wears_backpack() -> bool:
	var shirt: Dictionary = CosmeticDB.get_def("shirt", _look["shirt"])
	return _look["shirt"] != "field_safari" and (str(shirt.get("mesh", "")).is_empty() or not supports(shirt))

func _load_hat(hat: Dictionary) -> bool:
	var path: String = hat.get("glb", "")
	if is_instance_valid(_wearable_hat):
		if _hat_model_path == path:
			return true
		_wearable_hat.hide()
		_wearable_hat.queue_free()
		_wearable_hat = null
	_hat_model_path = ""
	var index: int = _rig.bone("head")
	var scene: PackedScene = Content.model(path) if not path.is_empty() else null
	if index < 0 or not scene:
		return false
	var rest: Transform3D = ItemModels._relative(_rig.scene, _rig.skeleton) * _rig.skeleton.get_bone_global_rest(index)
	if _hat_head_points.is_empty():
		for node in _rig.scene.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := node as MeshInstance3D
			var label: String = String(mesh_node.name)
			if not mesh_node.mesh or label.begins_with("Hat_") or label.begins_with("Glasses_") or label.begins_with("Bandana"):
				continue
			var local: Transform3D = ItemModels._relative(_rig.scene, mesh_node)
			for surface: int in mesh_node.mesh.get_surface_count():
				var vertices: PackedVector3Array = mesh_node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
				for vertex: Vector3 in vertices:
					var point: Vector3 = local * vertex
					if point.y > rest.origin.y + 0.08:
						_hat_head_points.append(point)
	var top: float = rest.origin.y + 0.15
	for point: Vector3 in _hat_head_points:
		top = maxf(top, point.y)
	var height: float = top - rest.origin.y
	var seat: float = top - height * float(hat.get("seat", 0.29))
	var minimum: Vector2 = Vector2(INF, INF)
	var maximum: Vector2 = Vector2(-INF, -INF)
	for point: Vector3 in _hat_head_points:
		if absf(point.y - seat) <= maxf(0.026, height * 0.10):
			var xz: Vector2 = Vector2(point.x, point.z)
			minimum = minimum.min(xz)
			maximum = maximum.max(xz)
	var span: Vector2 = (maximum - minimum) * 1.055
	var center: Vector2 = (maximum + minimum) * 0.5
	if not span.is_finite() or span.x <= 0.0 or span.y <= 0.0:
		span = Vector2.ONE * height
		center = Vector2(rest.origin.x, rest.origin.z)
	var fitted := Transform3D(
		Basis.from_scale(Vector3(span.x, sqrt(span.x * span.y), span.y)),
		Vector3(center.x, seat, center.y)
	)
	var instance := scene.instantiate() as Node3D
	_wearable_hat = BoneAttachment3D.new()
	_wearable_hat.name = "FittedHeadwear"
	_wearable_hat.bone_idx = index
	_rig.skeleton.add_child(_wearable_hat)
	_wearable_hat.add_child(instance)
	instance.transform = rest.affine_inverse() * fitted
	_wearable_hat.visible = not _headless
	_hat_model_path = path
	return true

func _show(name: String, on: bool, tint := Color(0, 0, 0, 0), surface: int = 0) -> void:
	var m: MeshInstance3D = _rig.mesh(name)
	if m == null:
		return
	m.visible = on
	if on and tint.a > 0.0 and m.mesh and m.mesh.get_surface_count() > surface:
		var mat: Material = m.mesh.surface_get_material(surface)
		if mat is StandardMaterial3D:
			var mm: StandardMaterial3D = mat.duplicate()
			mm.albedo_color = tint
			mm.roughness = maxf(mm.roughness, 0.86)
			mm.metallic_specular = minf(mm.metallic_specular, 0.26)
			m.set_surface_override_material(surface, mm)

## Show and tint the pieces the look selects.
func apply(look: Dictionary) -> void:
	_look = look
	var hat: Dictionary = CosmeticDB.get_def("hat", _look["hat"])
	var shirt: Dictionary = CosmeticDB.get_def("shirt", _look["shirt"])
	var pants: Dictionary = CosmeticDB.get_def("pants", _look["pants"])
	var band: Dictionary = CosmeticDB.get_def("bandana", _look["bandana"])
	var gl: Dictionary = CosmeticDB.get_def("glasses", _look["glasses"])
	var skin: Color = CosmeticDB.get_def("skin", _look["skin"])["color"]
	var imported_hat: bool = _load_hat(hat)
	var hat_mesh: String = HAT_MESH.get(hat["style"], "Hat_pith")
	for h in ["Hat_pith", "Hat_ranger", "Hat_bucket", "Hat_navy", "Hat_cap"]:
		var selected: bool = not imported_hat and h == hat_mesh and hat["style"] != "none"
		_show(h, selected)
		_show(h + "_buckle", selected)
	_show("Hat_cap_visor", not imported_hat and hat["style"] == "cap")
	_show("Hat_cap_logo", not imported_hat and hat["style"] == "cap")
	_show("Hat_goggles", not imported_hat and hat["style"] == "pith_goggles")
	_show("Hat_goggles_bridge", not imported_hat and hat["style"] == "pith_goggles")
	var style: String = _look["shirt"]
	if not supports(shirt):
		style = CosmeticDB.DEFAULT_LOOK["shirt"]
		shirt = CosmeticDB.get_def("shirt", style)
	var custom_shirt: String = str(shirt.get("mesh", ""))
	var standard_shirt: bool = custom_shirt.is_empty()
	var jacket := style in ["raincoat", "hoodie"]
	var covered_shoulders: bool = standard_shirt and _rig.mesh("Fitted_skin_with_sleeves") != null
	var covered_arms: bool = covered_shoulders and jacket and _rig.mesh("Fitted_skin_with_long_sleeves") != null
	_show("Fitted_skin", not covered_shoulders)
	_show("Fitted_skin_with_sleeves", covered_shoulders and not covered_arms)
	_show("Fitted_skin_with_long_sleeves", covered_arms)
	var wearing_bandana: bool = _look["bandana"] != "none"
	_show("Bandana", wearing_bandana, band["color"])
	_show("Bandana_knot", wearing_bandana, band["color"])
	_show("Bandana_tails", wearing_bandana, band["color"])
	_show("Bandana_pattern", _look["bandana"] == "blue", band["dots"])
	_show("Bandana_flowers", _look["bandana"] == "red", band["dots"])
	_show("Bandana_leaves", _look["bandana"] == "green", band["dots"])
	_show("Bandana_checks", _look["bandana"] == "orange")
	_show("Bandana_skull", _look["bandana"] == "skull")
	for id: String in CosmeticDB.ids("shirt"):
		var variant_mesh: String = str(CosmeticDB.get_def("shirt", id).get("mesh", ""))
		if not variant_mesh.is_empty():
			_show(variant_mesh, custom_shirt == variant_mesh)
	var wear_vest_lining: bool = shirt["vest"] and _rig.mesh("Shirt_under_vest") != null
	_show("Shirt", standard_shirt and not jacket and not wear_vest_lining, shirt["color"])
	_show("Shirt_under_vest", standard_shirt and not jacket and wear_vest_lining, shirt["color"])
	_show("Shirt_long", jacket, shirt["color"])
	_show("Shirt_collar", standard_shirt and not jacket and style != "yellow" and not wear_vest_lining, shirt["color"].darkened(0.10))
	_show("Shirt_cuffs", standard_shirt and not jacket, shirt["color"].darkened(0.10))
	_show("Shirt_placket", standard_shirt and not jacket and style not in ["yellow", "field_safari", "vest"], shirt["trim"])
	_show("Field_shirt_panel", style == "field_safari", shirt["trim"])
	_show("Backpack", _backpack == null and _wears_backpack())
	if _backpack:
		_backpack.visible = _wears_backpack()
	_show("Pack_straps", standard_shirt and not shirt["vest"] and style != "field_safari")
	_show("Pack_straps_vest", shirt["vest"])
	_show("Jacket_cuffs", jacket, shirt["trim"])
	_show("Explorer_under_uniform", false)
	var bare_feet: bool = pants.get("footwear", "field") == "none"
	_show("Explorer_under_footwear", bare_feet)
	_show("Fitted_legs", pants["shorts"])
	_show("Fitted_feet", bare_feet)
	_show("Explorer_under_long_sleeves", not jacket)
	_show("Jacket_hood", jacket, shirt["color"])
	_show("Jacket_zip", jacket, shirt["trim"])
	_show("Shirt_details", style in ["khaki", "field_safari"], shirt["color"])
	_show("Shirt_flowers", style == "hawaii")
	_show("Shirt_tree", style == "yellow", shirt["trim"])
	_show("Vest", shirt["vest"], shirt["trim"])
	_show("Vest_details", shirt["vest"], shirt["trim"])
	_show("Vest_binding_L", shirt["vest"])
	_show("Vest_binding_R", shirt["vest"])
	_show("Shorts", pants["shorts"], pants["color"])
	_show("Fitted_shorts", pants["shorts"], pants["color"])
	_show("Pants", not pants["shorts"], pants["color"])
	_show("Trouser_turnups", _look["pants"] == "dark", pants["color"].lightened(0.075))
	_show("Pants_cargo_pockets", _look["pants"] == "khaki_cargo", pants["color"])
	for footwear in ["field", "hiker", "sneaker"]:
		_show("Footwear_" + footwear, pants.get("footwear", "field") == footwear, pants["boots"])
	var trouser_belt: bool = not pants["shorts"] and _rig.mesh("Belt_trousers") != null
	var wants_belt: bool = standard_shirt and not jacket
	var wants_pouches: bool = style in ["khaki", "vest", "field_safari"]
	for waist_part: String in ["Belt", "Belt_buckle", "Hip_pouches"]:
		var wearing_part: bool = wants_pouches if waist_part == "Hip_pouches" else wants_belt
		_show(waist_part, wearing_part and not trouser_belt)
		_show(waist_part + "_trousers", wearing_part and trouser_belt)
	_show("Glasses_round", gl["style"] == "round", gl.get("color", Color.BLACK))
	_show("Glasses_round_bridge", gl["style"] == "round")
	_show("Glasses_sun", gl["style"] == "sun")
	_show("Glasses_sun_bridge", gl["style"] == "sun")
	_show("Body", true, skin, 0)
	# Skin can use an authored vertex palette or a legacy baked texture.
	for base: MeshInstance3D in _rig.scene.find_children("*", "MeshInstance3D", true, false):
		var skin_mesh: ArrayMesh = base.mesh as ArrayMesh
		if not skin_mesh:
			continue
		var part: String = String(base.name)
		if not part.begins_with("Explorer_arm") and not part in ["Explorer", "Explorer_head", "Explorer_hair", "Explorer_under_long_sleeves"]:
			continue
		for i: int in skin_mesh.get_surface_count():
			var mat: Material = skin_mesh.surface_get_material(i)
			if mat is StandardMaterial3D:
				var mm: StandardMaterial3D = mat.duplicate()
				if not mm.albedo_texture and (skin_mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR) != 0:
					mm.vertex_color_use_as_albedo = true
				else:
					mm.albedo_color = Color(1.16, 1.10, 1.05)
					mm.metallic = 0.0
					mm.metallic_texture = null
					mm.roughness = 0.88
					mm.roughness_texture = null
				base.set_surface_override_material(i, mm)
