class_name PlayerModel extends Node3D
## Chunky "vinyl toy" explorer modelled after the reference sheet: big rounded tofu head,
## tiny close-set eyes, bandana over the lower face with a hanging triangle, stocky torso,
## short thick arms with mitten fists, stubby legs and big boots. Faces -Z.
## Built from soft superellipsoids (MK.blob) + procedural animation.

enum A { IDLE, WALK, RUN, AIR, SWIM, KNOCKED, DOWNED, AIM, WAVE, CARRY, SIT, PANIC, CROUCH, PUNCH }

const HIP_Y := 0.5

var look := {}
var hips: Node3D
var torso: Node3D
var head: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var hand_r: Node3D
var eyes: Array = []
## A load held out in front or lifted over the head may lie past the short arms. While this
## is set for the frame, each gripping arm reaches toward its hold as far as it goes, straight
## at most, instead of letting go. animate() clears it.
var _phase := 0.0
var _blink := 2.0
var _tumble := 0.0
var _land := 0.0
var _prev_anim := 0
var _lie := 0.0
var _air_fall := 0.0
var _grip_blend := {}
var _grip_points := {}
var _hold_blend := {}
var _elbow_axes: Dictionary = {}
var _forearm_rolls: Dictionary = {}
var _handle_palm_axes: Dictionary = {}
var _holds := {}
var _throw_grip: Dictionary = {}
var _rest_finger_curl := 0.0
var _headless: bool = false
var _wearable_hat: BoneAttachment3D
var _hat_model_path: String = ""
var _hat_head_points := PackedVector3Array()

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
	var head_index: int = rig_bone("head")
	if head_index < 0:
		if head:
			head.visible = not active
		return
	var parent: int = _skel.get_bone_parent(head_index)
	var neck: float = _skel.get_bone_rest(head_index).origin.length()
	for index: int in _skel.get_bone_count():
		if index != head_index and (_skel.get_bone_parent(index) != parent or _skel.get_bone_rest(index).origin.y < _skel.get_bone_rest(head_index).origin.y - 0.01):
			continue
		var rest: Transform3D = _skel.get_bone_rest(index)
		_skel.set_bone_pose_scale(index, rest.basis.get_scale() * (0.025 if active else 1.0))
		_skel.set_bone_pose_position(index, rest.origin * 0.3 + Vector3.BACK * -neck * 0.9 if active else rest.origin)
		if neck <= 0.0:
			break

func _init(p_look := {}) -> void:
	look = CosmeticDB.sanitize(p_look)
	_build()

func set_look(p_look: Dictionary) -> void:
	var nl := CosmeticDB.sanitize(p_look)
	if nl == look:
		return
	var same_body: bool = nl.get("body") == look.get("body")
	look = nl
	if _glb and same_body:
		_apply_wardrobe()
		return
	_glb = null
	_rig = {}
	_motion = {}
	_backpack = null
	_wearable_hat = null
	_hat_model_path = ""
	_hat_head_points.clear()
	_pack_items = null
	_pack_kinds = []
	_skel = null
	_bones.clear()
	_fists.clear()
	_torso_bounds = Vector4.ZERO
	_elbow_axes.clear()
	_forearm_rolls.clear()
	_handle_palm_axes.clear()
	_grip_blend.clear()
	_grip_points.clear()
	_hold_blend.clear()
	_holds.clear()
	_support_arm_positions.clear()
	_throw_grip.clear()
	_headless = false
	for c in get_children():
		remove_child(c)
		c.queue_free()
	eyes.clear()
	_build()

func _p(parent: Node3D, mesh: Mesh, col: Color, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	return MK.part(parent, mesh, col, pos, rot, scl, "toy")

# ------------------------------------------------------------------ rigged character (GLB)
## assets/characters/explorer.glb: clean T-pose body + every wardrobe piece as its own mesh, one
## skeleton (tools/blender/base_body.py + clothes.py). We show/tint pieces from the look and drive
## the bones from the same invisible pivots the procedural animation code moves.
const HAT_MESH := {"pith": "Hat_pith", "pith_goggles": "Hat_pith", "ranger": "Hat_ranger", "bucket": "Hat_bucket", "navy": "Hat_navy", "cap": "Hat_cap"}
var _skel: Skeleton3D = null
var _glb: Node3D = null
var _bones := {}                 # name -> [idx, rest local quat, model-space rest basis]
var _backpack: BoneAttachment3D

var _rig: Dictionary = {}
var _motion: Dictionary = {}
var _walk_cycle := 0.0
var _walk_weight := 0.0
var _idle_cycle := 0.0
var _idle_weight := 0.0
var _stride_speed := 0.0
var _sprint_weight := 0.0
var _look_yaw := 0.0
var _leg_span := 0.55
var _support_offset := 0.0

const GROUNDED := [A.IDLE, A.WALK, A.RUN, A.CARRY, A.CROUCH, A.AIM, A.WAVE, A.PUNCH, A.PANIC]
## Per-second rates of the locomotion blends: stride speed and clip weights, the limb pose
## chasing its target, the head turn, and how fast a landing crouch springs back.
const GAIT_BLEND_RATE := 14.0
const POSE_BLEND_RATE := 20.0
const LOOK_BLEND_RATE := 8.0
const LANDING_RECOVERY := 5.5
## Playback speed of every gait and idle cycle relative to real time.
const ANIMATION_TEMPO := 1.12
## Fall speed (m/s) at which a landing is absorbed fully; slower drops bend the knees less.
const HARD_LANDING_SPEED := 7.0
var _elbow := 0.0
var _knee_l := 0.0
var _knee_r := 0.0
var _grounded := true
var _hop := 0.0
var _hips_dy := 0.0
var fused := false              # one-piece sculpted model (image-to-3D): limited limb range
var _right := "R"                # which Blender side ends up at the character's right (+X)
var _left := "L"

static func has_glb() -> bool:
	return not Content.ids("body").is_empty()

func rig_bone(role: String) -> int:
	if not _skel:
		return -1
	var names: Dictionary = _rig.get("bones", {})
	return _skel.find_bone(names.get(role, role))

var _eye_y: float = 1.3

func _build_glb(scene: PackedScene, body: Dictionary) -> void:
	_rig = Content.definition("rig", body["rig"])
	_motion = Content.motion(_rig["motion"])
	_partner_motion = load(_rig["partner_motion"]) as AnimationLibrary if _rig.has("partner_motion") else null
	var scale_factor: float = float(body["scale"])
	_glb = scene.instantiate() as Node3D
	_glb.rotation.y = deg_to_rad(float(body["yaw"]))
	_glb.scale = Vector3.ONE * scale_factor
	add_child(_glb)
	_skel = _glb.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_show_cloth_inside(_glb)
	hips = MK.pivot(self, Vector3(0, HIP_Y, 0), "Hips")
	torso = MK.pivot(hips, Vector3.ZERO, "Torso")
	head = MK.pivot(torso, Vector3(0, 0.66, 0), "Head")
	arm_l = MK.pivot(torso, Vector3(-0.39, 0.5, 0))
	arm_r = MK.pivot(torso, Vector3(0.39, 0.5, 0))
	leg_l = MK.pivot(hips, Vector3(-0.15, 0, 0))
	leg_r = MK.pivot(hips, Vector3(0.15, 0, 0))
	hand_r = MK.pivot(arm_r, Vector3(0.03, -0.33, -0.1), "Hand")
	_apply_wardrobe()
	if _skel == null:
		return
	var top := 0.0
	for mi in _glb.find_children("*", "MeshInstance3D", true, false):
		if not String(mi.name).begins_with("Hat_"):
			top = maxf(top, (mi as MeshInstance3D).get_aabb().end.y)
	var ib := _glb.transform.basis
	var names: Dictionary = _rig.get("bones", {})
	var roles: Dictionary = {}
	for role in names:
		roles[names[role]] = role
	for i in _skel.get_bone_count():
		var g := _skel.get_bone_global_rest(i)
		var bone_name: String = _skel.get_bone_name(i)
		_bones[roles.get(bone_name, bone_name)] = [i, _skel.get_bone_rest(i).basis.get_rotation_quaternion(), (ib * g.basis).orthonormalized(), (_glb.transform * g).origin]
	if _bones.has("upper_arm.L"):
		fused = (_bones["upper_arm.L"][2] * Vector3.UP).normalized().y < -0.5
	if _bones.has("upper_arm.L") and _bones["upper_arm.L"][3].x < 0.0:
		_right = "R"
		_left = "L"
	else:
		_right = "L"
		_left = "R"
	if _bones.has("head"):
		var neck_y: float = _bones["head"][3].y
		_eye_y = (neck_y + (maxf(top, neck_y + 0.3) - neck_y) * 0.2) * scale_factor
	if _bones.has("thigh." + _left) and _bones.has("foot." + _left):
		var hip: Vector3 = _bones["thigh." + _left][3]
		var ankle: Vector3 = _bones["foot." + _left][3]
		_leg_span = maxf(0.15, hip.distance_to(ankle))

	_fit_backpack()

	var hb := rig_bone("hand." + _right)
	if hb >= 0:
		var att := BoneAttachment3D.new()
		att.bone_idx = hb
		_skel.add_child(att)
		hand_r = MK.pivot(att, Vector3(0, 0, 0), "Hand")

## A raised arm or a deep knee bend folds thin shirt and shorts panels inside out at the
## armpit and knee. With back faces culled those folds read as holes in the cloth, so
## every surface of the character also draws its inside. The materials are shared by all
## characters, so this runs once per material.
## Skin under a raised arm or a bent knee also slides a few centimetres outside the cloth,
## so shirts, shorts and trousers are pushed out slightly along their normals to stay on top.
## Base panels move out a centimetre; everything sewn or strapped on top of them moves a
## little further so the layers keep their order.
const CLOTH_GROW := {
	"Shirt": 0.010, "Shirt_long": 0.010, "Shorts": 0.032, "Pants": 0.032, "Trouser_turnups": 0.010,
	"Shirt_details": 0.013, "Shirt_placket": 0.013, "Shirt_collar": 0.013, "Shirt_cuffs": 0.013,
	"Shirt_flowers": 0.013, "Shirt_tree": 0.013, "Field_shirt_panel": 0.013, "Pants_cargo_pockets": 0.035,
	"Vest": 0.015, "Vest_details": 0.017, "Vest_binding_L": 0.017, "Vest_binding_R": 0.017,
	"Jacket_cuffs": 0.013, "Jacket_zip": 0.013, "Jacket_hood": 0.013,
	"Footwear_field": 0.026, "Footwear_hiker": 0.026, "Footwear_sneaker": 0.026,
	"Pack_straps": 0.016, "Pack_straps_vest": 0.019, "Belt": 0.036, "Belt_buckle": 0.038, "Hip_pouches": 0.037,
}

static func _show_cloth_inside(root: Node) -> void:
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

func _model_transform(part: Node3D) -> Transform3D:
	var pose := Transform3D.IDENTITY
	while part and part != self:
		pose = part.transform * pose
		part = part.get_parent() as Node3D
	return pose

## Model-space frame of the fitted backpack: centre and size. Items carried in the pockets
## hang from it (see set_pack_items).
var _pack_center := Vector3.ZERO
var _pack_size := Vector3.ZERO
var _pack_items: Node3D
var _pack_kinds: Array = []

## The modelled "Backpack" mesh only marks where the pack goes. The canvas rucksack prop
## is fitted into that space, its straps towards the back, and follows the chest bone.
func _fit_backpack() -> void:
	var marker := _mesh("Backpack")
	var chest := rig_bone("chest")
	var source: PackedScene = Content.prop("backpack")
	if chest < 0 or not marker or not source:
		return
	var slot: AABB = _model_transform(marker) * marker.get_aabb()
	var pack := source.instantiate() as Node3D
	var bounds := AABB()
	var first := true
	for node in pack.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = ItemModels._relative(pack, node as Node3D) * (node as MeshInstance3D).get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	if first:
		pack.free()
		return
	# Uniform scale: as wide as the marked slot and a little taller, so it reads as a real
	# rucksack rather than a flat box.
	var fit := minf(slot.size.x * 1.30 / bounds.size.x, slot.size.y * 1.45 / bounds.size.y)
	var turn := Basis(Vector3.UP, PI)
	_pack_size = (turn * (bounds.size * fit)).abs()
	# The front face sits where the slot's front face is, so the pack rests on the back.
	_pack_center = slot.get_center() + Vector3(0.0, slot.size.y * 0.10, (_pack_size.z - slot.size.z) * 0.5)
	_pack_center.x = 0.0
	var model_pose := Transform3D(turn.scaled(Vector3.ONE * fit), _pack_center - turn * (bounds.get_center() * fit))
	var to_bone := _skel.get_bone_global_rest(chest).affine_inverse() * _model_transform(_skel).affine_inverse()
	_backpack = BoneAttachment3D.new()
	_backpack.bone_idx = chest
	_skel.add_child(_backpack)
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
	var long_count := 0
	var top_count := 0
	var side_count := 0
	for item_kind: String in kinds:
		if item_kind.is_empty() or Content.definition("item", item_kind).is_empty():
			continue
		var built: Array = ItemModels.build(item_kind)
		var visual: Node3D = built[0]
		var size: Vector3 = built[1]
		var length := maxf(size.z, maxf(size.x, size.y))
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

## Where held cameras sit while filming (chest for sculpted toys, face otherwise), model space.
func aim_anchor() -> Vector3:
	if fused:
		return Vector3(0.0, 0.95, -0.5)
	return Vector3(0.0, _eye_y if _glb else 1.5, -0.42)

func _mesh(name: String) -> MeshInstance3D:
	var n := _glb.find_child(name, true, false)
	return n as MeshInstance3D

func supports_wardrobe_item(item: Dictionary) -> bool:
	var mesh_name := str(item.get("mesh", ""))
	return mesh_name.is_empty() or (_glb != null and _mesh(mesh_name) != null)

func _wears_backpack() -> bool:
	var shirt: Dictionary = CosmeticDB.get_def("shirt", look["shirt"])
	return look["shirt"] != "field_safari" and (str(shirt.get("mesh", "")).is_empty() or not supports_wardrobe_item(shirt))

func _load_hat(hat: Dictionary) -> bool:
	var path: String = hat.get("glb", "")
	if is_instance_valid(_wearable_hat):
		if _hat_model_path == path:
			return true
		_wearable_hat.hide()
		_wearable_hat.queue_free()
		_wearable_hat = null
	_hat_model_path = ""
	var index: int = rig_bone("head")
	var scene: PackedScene = Content.model(path) if not path.is_empty() else null
	if index < 0 or not scene:
		return false
	var rest: Transform3D = ItemModels._relative(_glb, _skel) * _skel.get_bone_global_rest(index)
	if _hat_head_points.is_empty():
		for node in _glb.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := node as MeshInstance3D
			var label := String(mesh_node.name)
			if not mesh_node.mesh or label.begins_with("Hat_") or label.begins_with("Glasses_") or label.begins_with("Bandana"):
				continue
			var local: Transform3D = ItemModels._relative(_glb, mesh_node)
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
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for point: Vector3 in _hat_head_points:
		if absf(point.y - seat) <= maxf(0.026, height * 0.10):
			var xz := Vector2(point.x, point.z)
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
	_skel.add_child(_wearable_hat)
	_wearable_hat.add_child(instance)
	instance.transform = rest.affine_inverse() * fitted
	_wearable_hat.visible = not _headless
	_hat_model_path = path
	return true

func _show(name: String, on: bool, tint := Color(0, 0, 0, 0), surface := 0) -> void:
	var m := _mesh(name)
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

func _apply_wardrobe() -> void:
	var hat: Dictionary = CosmeticDB.get_def("hat", look["hat"])
	var shirt: Dictionary = CosmeticDB.get_def("shirt", look["shirt"])
	var pants: Dictionary = CosmeticDB.get_def("pants", look["pants"])
	var band: Dictionary = CosmeticDB.get_def("bandana", look["bandana"])
	var gl: Dictionary = CosmeticDB.get_def("glasses", look["glasses"])
	var skin: Color = CosmeticDB.get_def("skin", look["skin"])["color"]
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
	var style: String = look["shirt"]
	if not supports_wardrobe_item(shirt):
		style = CosmeticDB.DEFAULT_LOOK["shirt"]
		shirt = CosmeticDB.get_def("shirt", style)
	var custom_shirt := str(shirt.get("mesh", ""))
	var standard_shirt: bool = custom_shirt.is_empty()
	var jacket := style in ["raincoat", "hoodie"]
	var wearing_bandana: bool = look["bandana"] != "none"
	_show("Bandana", wearing_bandana, band["color"])
	_show("Bandana_knot", wearing_bandana, band["color"])
	_show("Bandana_tails", wearing_bandana, band["color"])
	_show("Bandana_pattern", look["bandana"] == "blue", band["dots"])
	_show("Bandana_flowers", look["bandana"] == "red", band["dots"])
	_show("Bandana_leaves", look["bandana"] == "green", band["dots"])
	_show("Bandana_checks", look["bandana"] == "orange")
	_show("Bandana_skull", look["bandana"] == "skull")
	for id: String in CosmeticDB.ids("shirt"):
		var variant_mesh := str(CosmeticDB.get_def("shirt", id).get("mesh", ""))
		if not variant_mesh.is_empty():
			_show(variant_mesh, custom_shirt == variant_mesh)
	_show("Shirt", standard_shirt and not jacket, shirt["color"])
	_show("Shirt_long", jacket, shirt["color"])
	_show("Shirt_collar", standard_shirt and not jacket and style != "yellow", shirt["color"].darkened(0.10))
	_show("Shirt_cuffs", standard_shirt and not jacket, shirt["color"].darkened(0.10))
	_show("Shirt_placket", standard_shirt and not jacket and style not in ["yellow", "field_safari"], shirt["trim"])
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
	_show("Hip_pouches", style in ["khaki", "vest", "field_safari"])
	_show("Jacket_hood", jacket, shirt["color"])
	_show("Jacket_zip", jacket, shirt["trim"])
	_show("Shirt_details", style in ["khaki", "vest", "field_safari"], shirt["color"])
	_show("Shirt_flowers", style == "hawaii")
	_show("Shirt_tree", style == "yellow", shirt["trim"])
	_show("Vest", shirt["vest"], shirt["trim"])
	_show("Vest_details", shirt["vest"], shirt["trim"])
	_show("Vest_binding_L", shirt["vest"])
	_show("Vest_binding_R", shirt["vest"])
	_show("Shorts", pants["shorts"], pants["color"])
	_show("Fitted_shorts", pants["shorts"], pants["color"])
	_show("Pants", not pants["shorts"], pants["color"])
	_show("Trouser_turnups", look["pants"] == "dark", pants["color"].lightened(0.075))
	_show("Pants_cargo_pockets", look["pants"] == "khaki_cargo", pants["color"])
	for footwear in ["field", "hiker", "sneaker"]:
		_show("Footwear_" + footwear, pants.get("footwear", "field") == footwear, pants["boots"])
	_show("Belt", standard_shirt)
	_show("Belt_buckle", standard_shirt)
	_show("Glasses_round", gl["style"] == "round", gl.get("color", Color.BLACK))
	_show("Glasses_round_bridge", gl["style"] == "round")
	_show("Glasses_sun", gl["style"] == "sun")
	_show("Glasses_sun_bridge", gl["style"] == "sun")
	_show("Body", true, skin, 0)
	# Skin can use an authored vertex palette or a legacy baked texture.
	for base: MeshInstance3D in _glb.find_children("*", "MeshInstance3D", true, false):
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

## Rotate a bone by a rotation expressed in model space (relative to its rest pose).
func _pose(name: String, model_rot: Basis) -> void:
	if not _bones.has(name):
		return
	var b: Array = _bones[name]
	var bg: Basis = b[2]
	_skel.set_bone_pose_rotation(b[0], b[1] * (bg.inverse() * model_rot * bg).get_rotation_quaternion())

func _arm(side: String, pivot: Node3D, sign_x: float) -> void:
	# T-pose rigs: first drop the arm along the body; arms-down rigs (generated art) need no drop
	var down := Basis()
	var r := pivot.rotation
	if fused:
		# Sculpted arms keep their conservative locomotion swing.
		_pose("forearm." + side, Basis.IDENTITY)
		_pose("hand." + side, Basis.IDENTITY)
		_pose("upper_arm." + side, Basis.from_euler(Vector3(clampf(r.x * 0.3, -0.3, 0.3), 0.0, clampf(r.z * 0.12, -0.15, 0.15))))
		return
	# the drop from the T-pose is shared by clavicle and shoulder so neither joint bends sharply
	var clav: bool = CosmeticDB.get_def("body", look.get("body", "")).get("clavicle", false)
	if _bones.has("upper_arm." + side):
		if clav:   # raised arms (filming) use the plain shoulder so the hands still meet
			var up := clampf(absf(r.x) - 0.8, 0.0, 1.0)
			_pose("shoulder." + side, Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(24.0 * (1.0 - up))))
			down = Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(lerpf(44.0, 62.0, up)))
		else:
			down = Basis(Vector3(0, 0, 1), -sign_x * deg_to_rad(62.0))
	# arms raised forward (aiming/filming) also turn in so the hands meet in front of the face
	var raised := clampf(absf(r.x) - 0.8, 0.0, 1.0)
	var inward := -r.z * raised * 1.7
	var swing := Basis.from_euler(Vector3(r.x, inward, r.z * 0.6 * (1.0 - clampf(absf(r.x) - 0.8, 0.0, 1.0))))
	_pose("upper_arm." + side, swing * down)
	# T-pose forearm lies along X: the elbow bends forward around the vertical axis
	var bend := maxf(_elbow, lerpf(_elbow, 0.95, raised))
	_pose("forearm." + side, Basis(Vector3.UP, sign_x * bend))
	_pose("hand." + side, Basis.IDENTITY)

func _apply_skeleton() -> void:
	if _skel == null:
		return
	var tr := torso.rotation * 0.5
	if fused:
		tr = Vector3(clampf(tr.x, -0.18, 0.18), clampf(tr.y, -0.16, 0.16), clampf(tr.z, -0.08, 0.08))
	_pose("hips", Basis.IDENTITY)
	_pose("spine", Basis.from_euler(tr))
	_pose("chest", Basis.from_euler(tr))
	_pose("head", Basis.from_euler(head.rotation * (0.5 if fused else 1.0)))
	_arm(_right, arm_r, 1.0)
	_arm(_left, arm_l, -1.0)
	# legs: knees bend back, feet stay level; on the ground the hips follow the leg that carries
	# the weight, so feet never sink into (or float above) the floor
	var reach := 0.0
	var full := 0.0
	for leg in [[_right, leg_r.rotation.x, _knee_r], [_left, leg_l.rotation.x, _knee_l]]:
		var lx: float = leg[1]
		var kn: float = leg[2]
		_pose("thigh." + leg[0], Basis(Vector3.RIGHT, lx))
		_pose("shin." + leg[0], Basis(Vector3.RIGHT, -kn))
		_pose("foot." + leg[0], Basis(Vector3.RIGHT, (kn - lx) * (1.0 if _grounded else 0.3)))
		var hip_index := rig_bone("thigh." + leg[0])
		var knee_index := rig_bone("shin." + leg[0])
		var ankle_index := rig_bone("foot." + leg[0])
		if mini(hip_index, mini(knee_index, ankle_index)) < 0:
			continue
		var hp := _skel.get_bone_global_rest(hip_index).origin
		var kp := _skel.get_bone_global_rest(knee_index).origin
		var ap := _skel.get_bone_global_rest(ankle_index).origin
		var l1 := hp.y - kp.y
		var l2 := kp.y - ap.y
		full = l1 + l2
		reach = maxf(reach, l1 * cos(lx) + l2 * cos(lx - kn))
	if _bones.has("hips"):
		var b: Array = _bones["hips"]
		var dy := (reach - full + _hop) if _grounded else clampf(hips.position.y - HIP_Y, -0.26 if _prev_anim == A.SIT else -0.1, 0.1)
		_hips_dy = lerpf(_hips_dy, dy, 0.8 if _grounded else 0.2)
		_skel.set_bone_pose_position(b[0], _skel.get_bone_rest(b[0]).origin + Vector3(0, _hips_dy, 0))

func _build() -> void:
	var body: Dictionary = CosmeticDB.get_def("body", look.get("body", ""))
	var scene: PackedScene = Content.model(body.get("glb", ""))
	if scene:
		_build_glb(scene, body)
		return
	var skin: Color = CosmeticDB.get_def("skin", look["skin"])["color"]
	var shirt: Dictionary = CosmeticDB.get_def("shirt", look["shirt"])
	var pants: Dictionary = CosmeticDB.get_def("pants", look["pants"])
	var band: Dictionary = CosmeticDB.get_def("bandana", look["bandana"])
	var hat: Dictionary = CosmeticDB.get_def("hat", look["hat"])
	var gl: Dictionary = CosmeticDB.get_def("glasses", look["glasses"])
	var sc: Color = shirt["color"]
	var pc: Color = pants["color"]
	var boot: Color = pants["boots"]
	var leather := Color("5a3e26")
	hips = MK.pivot(self, Vector3(0, HIP_Y, 0), "Hips")
	# ---- legs + boots
	for s in [-1, 1]:
		var leg := MK.pivot(hips, Vector3(0.15 * s, -0.02, 0))
		if pants["shorts"]:
			_p(leg, MK.blob(Vector3(0.27, 0.24, 0.29), 0.6), pc, Vector3(0, -0.06, 0))
			_p(leg, MK.blob(Vector3(0.15, 0.2, 0.16), 0.8), skin, Vector3(0, -0.24, 0))
		else:
			_p(leg, MK.blob(Vector3(0.25, 0.34, 0.27), 0.6), pc, Vector3(0, -0.13, 0))
			_p(leg, MK.blob(Vector3(0.27, 0.08, 0.29), 0.6), Color(pc).darkened(0.12), Vector3(0, -0.29, 0))
		_p(leg, MK.blob(Vector3(0.25, 0.17, 0.34), 0.45), boot, Vector3(0, -0.38, -0.04))
		_p(leg, MK.blob(Vector3(0.27, 0.06, 0.36), 0.35), Color(boot).darkened(0.45), Vector3(0, -0.455, -0.045))
		_p(leg, MK.blob(Vector3(0.22, 0.06, 0.1), 0.6), Color(boot).lightened(0.12), Vector3(0, -0.31, -0.02))
		if s < 0:
			leg_l = leg
		else:
			leg_r = leg
	# ---- torso
	torso = MK.pivot(hips, Vector3.ZERO, "Torso")
	_p(torso, MK.blob(Vector3(0.66, 0.26, 0.48), 0.55), pc, Vector3(0, 0.02, 0))
	_p(torso, MK.blob(Vector3(0.74, 0.56, 0.5), 0.5), sc, Vector3(0, 0.36, 0))
	_p(torso, MK.blob(Vector3(0.75, 0.085, 0.51), 0.4), leather, Vector3(0, 0.12, 0))
	_p(torso, MK.blob(Vector3(0.12, 0.09, 0.04), 0.4), Color("c9a95b"), Vector3(0, 0.12, -0.26))
	# collar wings
	for s in [-1, 1]:
		_p(torso, MK.blob(Vector3(0.16, 0.05, 0.12), 0.6), Color(shirt["trim"]).lerp(sc, 0.4), Vector3(0.09 * s, 0.62, -0.19), Vector3(-20, 25 * s, 30 * s))
	if shirt["vest"]:
		for s in [-1, 1]:
			_p(torso, MK.blob(Vector3(0.27, 0.42, 0.05), 0.4), shirt["trim"], Vector3(0.19 * s, 0.36, -0.235))
			_p(torso, MK.blob(Vector3(0.15, 0.12, 0.05), 0.35), Color(shirt["trim"]).darkened(0.2), Vector3(0.19 * s, 0.27, -0.265))
			_p(torso, MK.blob(Vector3(0.15, 0.04, 0.055), 0.35), Color(shirt["trim"]).darkened(0.3), Vector3(0.19 * s, 0.335, -0.27))
	else:
		for s in [-1, 1]:
			_p(torso, MK.blob(Vector3(0.15, 0.12, 0.035), 0.35), Color(sc).darkened(0.08), Vector3(0.17 * s, 0.44, -0.25))
			_p(torso, MK.blob(Vector3(0.155, 0.04, 0.04), 0.35), Color(sc).darkened(0.18), Vector3(0.17 * s, 0.5, -0.255))
		for k in 3:
			_p(torso, MK.sphere(0.017, -1, 8), Color(shirt["trim"]), Vector3(0, 0.24 + k * 0.11, -0.255))
	if look["shirt"] == "hawaii":
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		for k in 12:
			var a := rng.randf_range(-1.3, 1.3)
			_p(torso, MK.blob(Vector3(0.07, 0.07, 0.02), 0.8), shirt["trim"], Vector3(sin(a) * 0.36, rng.randf_range(0.18, 0.56), -cos(a) * 0.245), Vector3(0, rad_to_deg(-a), 0))
	if look["shirt"] == "yellow":
		_p(torso, MK.prism(Vector3(0.14, 0.17, 0.02)), shirt["trim"], Vector3(0.13, 0.36, -0.255))
	# backpack + straps
	_p(torso, MK.blob(Vector3(0.5, 0.52, 0.26), 0.45), Color("6b5a3a"), Vector3(0, 0.38, 0.32))
	_p(torso, MK.blob(Vector3(0.44, 0.18, 0.16), 0.45), Color("5a4a2e"), Vector3(0, 0.2, 0.46))
	for s in [-1, 1]:
		_p(torso, MK.blob(Vector3(0.07, 0.5, 0.04), 0.5), leather, Vector3(0.2 * s, 0.38, -0.25))
	# ---- arms (short sleeve + forearm + mitten fist)
	for s in [-1, 1]:
		var sh := MK.pivot(torso, Vector3(0.39 * s, 0.5, 0))
		var long_sleeve: bool = look["shirt"] in ["raincoat", "hoodie"]
		_p(sh, MK.blob(Vector3(0.21, 0.22, 0.22), 0.7), sc, Vector3(0.02 * s, -0.04, 0))
		_p(sh, MK.blob(Vector3(0.16, 0.24, 0.16), 0.75), sc if long_sleeve else skin, Vector3(0.03 * s, -0.19, 0))
		var hand := MK.pivot(sh, Vector3(0.035 * s, -0.33, -0.01))
		_p(hand, MK.blob(Vector3(0.2, 0.19, 0.2), 0.7), skin)
		_p(hand, MK.blob(Vector3(0.08, 0.1, 0.08), 0.8), skin, Vector3(-0.07 * s, 0.03, -0.07))
		if s < 0:
			arm_l = sh
		else:
			arm_r = sh
			hand_r = MK.pivot(hand, Vector3(0, -0.04, -0.1), "Hand")
	# ---- head: big tofu block
	head = MK.pivot(torso, Vector3(0, 0.66, 0), "Head")
	_p(head, MK.blob(Vector3(0.76, 0.66, 0.66), 0.42), skin, Vector3(0, 0.31, 0))
	for s in [-1, 1]:
		var e := _p(head, MK.blob(Vector3(0.068, 0.125, 0.03), 0.9), Color("17171b"), Vector3(0.1 * s, 0.37, -0.328))
		_p(e, MK.sphere(0.016, -1, 8), Color.WHITE, Vector3(0.01, 0.032, -0.014))
		eyes.append(e)
		_p(head, MK.blob(Vector3(0.07, 0.14, 0.12), 0.8), skin.darkened(0.04), Vector3(0.38 * s, 0.31, 0))
	# bandana: wrap + hanging triangle + knot
	var bc: Color = band["color"]
	_p(head, MK.blob(Vector3(0.79, 0.32, 0.69), 0.42), bc, Vector3(0, 0.13, 0))
	var tri_n := MK.pivot(head, Vector3(0, 0.02, -0.32))
	tri_n.rotation_degrees = Vector3(14, 0, 0)
	_p(tri_n, MK.prism(Vector3(0.6, 0.34, 0.05)), bc, Vector3(0, -0.07, 0), Vector3(0, 0, 180))
	_p(head, MK.blob(Vector3(0.12, 0.1, 0.09), 0.8), bc, Vector3(0, 0.17, 0.35))
	_p(head, MK.blob(Vector3(0.07, 0.15, 0.03), 0.8), bc, Vector3(0.05, 0.07, 0.37), Vector3(0, 0, 20))
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = hash(look["bandana"])
	if look["bandana"] == "skull":
		_p(head, MK.blob(Vector3(0.11, 0.1, 0.02), 0.8), band["dots"], Vector3(0, 0.15, -0.35))
		for s in [-1, 1]:
			_p(head, MK.sphere(0.016, -1, 8), bc.darkened(0.5), Vector3(0.024 * s, 0.16, -0.362))
	else:
		for k in 6:
			var a := rng2.randf_range(-0.9, 0.9)
			_p(head, MK.blob(Vector3(0.05, 0.035, 0.012), 0.6), band["dots"], Vector3(sin(a) * 0.33, rng2.randf_range(0.04, 0.22), -cos(a) * 0.345), Vector3(0, rad_to_deg(-a), rng2.randf_range(0, 90)))
	_build_hat(hat)
	_build_glasses(gl)

func _build_hat(hat: Dictionary) -> void:
	var c: Color = hat["color"]
	var b: Color = hat["band"]
	var hp := MK.pivot(head, Vector3(0, 0.6, 0.01), "Hat")
	hp.rotation_degrees = Vector3(-8, 0, 0)
	hp.scale = Vector3.ONE * 1.16
	match hat["style"]:
		"pith", "pith_goggles":
			_p(hp, MK.blob(Vector3(0.66, 0.44, 0.68), 0.85), c, Vector3(0, 0.08, 0))
			_p(hp, MK.blob(Vector3(1.04, 0.07, 1.08), 0.35), c.darkened(0.06), Vector3(0, -0.06, 0))
			_p(hp, MK.blob(Vector3(0.67, 0.08, 0.69), 0.4), b, Vector3(0, 0.0, 0))
			_p(hp, MK.blob(Vector3(0.11, 0.08, 0.03), 0.4), Color("c9a95b"), Vector3(0, 0.0, -0.345))
			_p(hp, MK.blob(Vector3(0.08, 0.05, 0.08), 0.8), c.darkened(0.1), Vector3(0, 0.3, 0))
			if hat["style"] == "pith_goggles":
				for s in [-1, 1]:
					_p(hp, MK.blob(Vector3(0.16, 0.13, 0.08), 0.7), Color("2a2a2e"), Vector3(0.1 * s, 0.13, -0.3), Vector3(-25, 0, 0))
					MK.part(hp, MK.blob(Vector3(0.11, 0.09, 0.05), 0.8), Color("7fb5d0"), Vector3(0.1 * s, 0.13, -0.335), Vector3(-25, 0, 0), Vector3.ONE, "glass")
		"ranger":
			_p(hp, MK.blob(Vector3(0.56, 0.36, 0.6), 0.6), c, Vector3(0, 0.12, 0))
			_p(hp, MK.blob(Vector3(0.1, 0.12, 0.5), 0.7), c.darkened(0.18), Vector3(0, 0.27, 0))
			_p(hp, MK.blob(Vector3(1.12, 0.06, 1.12), 0.3), c.darkened(0.05), Vector3(0, -0.04, 0))
			_p(hp, MK.blob(Vector3(0.58, 0.08, 0.62), 0.4), b, Vector3(0, 0.0, 0))
		"bucket":
			_p(hp, MK.blob(Vector3(0.6, 0.34, 0.62), 0.65), c, Vector3(0, 0.1, 0))
			_p(hp, MK.cyl(0.33, 0.48, 0.12, 24), c.darkened(0.08), Vector3(0, -0.06, 0))
			_p(hp, MK.blob(Vector3(0.63, 0.06, 0.65), 0.4), b, Vector3(0, 0.0, 0))
			var rng := RandomNumberGenerator.new()
			rng.seed = 11
			for k in 8:
				var a := rng.randf() * TAU
				_p(hp, MK.blob(Vector3(0.12, 0.08, 0.04), 0.8), b, Vector3(cos(a) * 0.29, rng.randf_range(0.04, 0.2), sin(a) * 0.3), Vector3(0, rad_to_deg(-a) + 90, 0))
		"cap":
			_p(hp, MK.blob(Vector3(0.64, 0.36, 0.64), 0.8), c, Vector3(0, 0.02, 0.02))
			_p(hp, MK.blob(Vector3(0.62, 0.3, 0.32), 0.8), b, Vector3(0, 0.0, 0.17))
			_p(hp, MK.blob(Vector3(0.46, 0.04, 0.28), 0.5), c, Vector3(0, -0.12, -0.38), Vector3(-6, 0, 0))
			_p(hp, MK.prism(Vector3(0.14, 0.16, 0.02)), Color("3f7d3a"), Vector3(0, 0.08, -0.31), Vector3(-25, 0, 0))

func _build_glasses(gl: Dictionary) -> void:
	if gl["style"] == "none":
		return
	var c: Color = gl["color"]
	for s in [-1, 1]:
		if gl["style"] == "round":
			MK.part(head, MK.torus(0.075, 0.1), c, Vector3(0.11 * s, 0.37, -0.345), Vector3(90, 0, 0), Vector3.ONE, "toy")
		else:
			_p(head, MK.blob(Vector3(0.2, 0.12, 0.03), 0.5), c, Vector3(0.105 * s, 0.37, -0.345))
	_p(head, MK.blob(Vector3(0.06, 0.025, 0.025), 0.6), c, Vector3(0, 0.38, -0.345))

## anim: A enum, a0 = look pitch (rad), a1 = horizontal speed.
func _walk_arm_swing() -> float:
	if _motion.is_empty():
		return sin(_phase)
	var clip: Dictionary = _motion[_rig["clips"]["walk"]["clip"]]
	var tracks: Dictionary = clip["tracks"]
	var frame: float = _walk_cycle * (int(clip["count"]) - 1)
	var index := floori(frame)
	var following := mini(index + 1, int(clip["count"]) - 1)
	var left: Array = tracks["thigh.L"]
	var right: Array = tracks["thigh.R"]
	var lead := lerpf(left[index * 4] - right[index * 4],
		left[following * 4] - right[following * 4], frame - index)
	return clampf(-lead * 1.7, -0.72, 0.72)

func _motion_track(track: Array, index: int, width: int) -> Vector3:
	var at := index * width
	return Vector3(track[at], track[at + 1], track[at + 2])

func _blend_clip(role: String, normalized: float, weight: float) -> void:
	if weight < 0.002 or not _skel:
		return
	var binding: Dictionary = _rig["clips"].get(role, {})
	if binding.is_empty():
		return
	var clip: Dictionary = _motion[binding["clip"]]
	var axes: Array = binding["offset"]
	var offset_axes: Vector3 = Vector3(axes[0], axes[1], axes[2])
	var sample := clampf(normalized, 0.0, 1.0) * (int(clip["count"]) - 1)
	var first := floori(sample)
	var last := mini(first + 1, int(clip["count"]) - 1)
	var fraction := sample - first
	var tracks: Dictionary = clip["tracks"]
	for part: String in binding["bones"]:
		var target := part
		if part.ends_with(".L"):
			target = part.get_slice(".", 0) + "." + _left
		elif part.ends_with(".R"):
			target = part.get_slice(".", 0) + "." + _right
		if not _bones.has(target) or not tracks.has(part):
			continue
		var bone: Array = _bones[target]
		var track: Array = tracks[part]
		var xyz := _motion_track(track, first, 4)
		var a := Quaternion(xyz.x, xyz.y, xyz.z, track[first * 4 + 3]).normalized()
		xyz = _motion_track(track, last, 4)
		var b := Quaternion(xyz.x, xyz.y, xyz.z, track[last * 4 + 3]).normalized()
		var rest_world: Basis = bone[2]
		var offset := (rest_world.inverse() * Basis(a.slerp(b, fraction)) * rest_world).get_rotation_quaternion()
		var rest: Quaternion = bone[1]
		var current := _skel.get_bone_pose_rotation(bone[0])
		_skel.set_bone_pose_rotation(bone[0], current.slerp(rest * offset, weight))
	if _bones.has("hips") and tracks.has("offset"):
		var hips_index: int = _bones["hips"][0]
		var track: Array = tracks["offset"]
		var displacement := _motion_track(track, first, 3).lerp(_motion_track(track, last, 3), fraction)
		displacement -= _motion_track(track, 0, 3)
		var parent_index := _skel.get_bone_parent(hips_index)
		var model_basis := _glb.transform.basis
		if parent_index >= 0:
			model_basis *= _skel.get_bone_global_rest(parent_index).basis
		var local := model_basis.inverse() * (displacement * offset_axes * (_leg_span / 0.83))
		var origin := _skel.get_bone_pose_position(hips_index)
		_skel.set_bone_pose_position(hips_index, origin + local * weight)

func _settle_walk_support(delta: float) -> void:
	if not _skel or not _bones.has("hips"):
		return
	var target := 0.0
	if _grounded and _walk_weight > 0.015:
		_skel.force_update_all_bone_transforms()
		var lowest := INF
		for side in [_left, _right]:
			var bone: Array = _bones.get("foot." + side, [])
			if bone.is_empty():
				continue
			var foot := _glb.transform * _skel.get_bone_global_pose(bone[0]).origin
			var rest: Vector3 = bone[3]
			lowest = minf(lowest, foot.y - rest.y)
		if is_finite(lowest):
			target = clampf(-lowest, -0.14, 0.19) * _walk_weight
	_support_offset = lerpf(_support_offset, target, 1.0 - exp(-delta * 26.0))
	if absf(_support_offset) > 0.0001:
		var index: int = _bones["hips"][0]
		var parent_index := _skel.get_bone_parent(index)
		var model_basis := _glb.transform.basis
		if parent_index >= 0:
			model_basis *= _skel.get_bone_global_rest(parent_index).basis
		_skel.set_bone_pose_position(index, _skel.get_bone_pose_position(index)
			+ model_basis.inverse() * (Vector3.UP * _support_offset))

func pose_impact(key: String, progress: float, strength := 1.0) -> void:
	var time := clampf(progress, 0.0, 1.0)
	var weight := smoothstep(0.0, 0.17, time) * (1.0 - smoothstep(0.72, 1.0, time)) * strength
	_blend_clip(key, time, weight)

## Turn the shoulders about the vertical axis on top of the current pose. Positive
## brings the right shoulder forward. Spine and chest share the turn.
func twist_upper_body(yaw: float) -> void:
	_turn_bones(global_basis.y, {"spine": yaw * 0.5, "chest": yaw * 0.5})

## Bend the spine, chest and head after a raised weapon: `pitch` > 0 follows an aim
## upwards. `weight` 0..1 is how far the weapon is raised; the head also drops a little
## onto the stock or the eyepieces.
func pose_aim(pitch: float, weight: float) -> void:
	if weight < 0.01:
		return
	var tilt := pitch * weight
	# The three shares add up to the whole aim, so the face points where the weapon does.
	_turn_bones(global_basis.x, {"spine": tilt * 0.10, "chest": tilt * 0.20, "head": tilt * 0.70 - 0.08 * weight})

## Smoothed body response to a carried load: x twist toward it, y bend toward its height,
## z lean back against its weight. Reset when a carry starts.
var _carry_posture := Vector3.ZERO
var _carry_posture_frame := -10

## The body follows what the hands carry: the shoulders turn toward the load, the back bends
## down to a low one and straightens for a high one, a heavy load makes the explorer lean back
## to balance it, and the head looks at it. `load_at` is the item's centre in world space,
## `heaviness` 0..1.
func pose_carry_posture(load_at: Vector3, heaviness: float, delta: float) -> void:
	if not _skel:
		return
	var frame := Engine.get_process_frames()
	if frame - _carry_posture_frame > 2:
		_carry_posture = Vector3.ZERO
	_carry_posture_frame = frame
	var local := global_transform.affine_inverse() * load_at
	var ahead := maxf(0.25, -local.z)
	var twist := clampf(atan2(-local.x, ahead), -0.95, 0.95) * 0.55
	var chest_height := (_eye_y if _eye_y > 0.0 else 1.3) * 0.72
	var bend := clampf(atan2(local.y - chest_height, ahead), -0.9, 0.6)
	var goal := Vector3(twist, bend, 0.11 * clampf(heaviness, 0.0, 1.0))
	_carry_posture = _carry_posture.lerp(goal, 1.0 - exp(-delta * 7.0))
	var turn: float = _carry_posture.x
	var reach: float = _carry_posture.y
	var lean: float = _carry_posture.z
	_turn_bones(global_basis.y, {"spine": turn * 0.40, "chest": turn * 0.45, "head": turn * 0.25})
	# Bending down comes mostly from the lower back; looking up mostly from the head.
	var lower := minf(reach, 0.0)
	var upper := maxf(reach, 0.0)
	_turn_bones(global_basis.x, {"spine": lower * 0.30 + upper * 0.08 + lean, "chest": lower * 0.20 + upper * 0.12 + lean * 0.5,
		"head": lower * 0.30 + upper * 0.55 - lean * 1.2})

## Rotate the named bones about one model-space axis on top of their current pose,
## parents first, so each child adds its share.
func _turn_bones(axis_global: Vector3, angles: Dictionary) -> void:
	if not _skel:
		return
	var axis := (_skel.global_transform.basis.inverse() * axis_global).normalized()
	for role: String in angles:
		var angle: float = angles[role]
		var index := rig_bone(role)
		if index < 0 or absf(angle) < 0.0005:
			continue
		_skel.force_update_all_bone_transforms()
		_set_bone_basis(index, Basis(axis, angle) * _skel.get_bone_global_pose(index).basis, 1.0)
	_skel.force_update_all_bone_transforms()

var _scarf_motion := Vector3.ZERO
var _scarf_velocity := Vector3.ZERO
var _scarf_phase := 0.0
var _support_arm_positions: Dictionary = {}

func animate(anim: int, a0: float, a1: float, dt: float, holding := false, look_yaw := 0.0, sprint := false, vertical_speed := 0.0) -> void:
	for bone: int in _support_arm_positions:
		_skel.set_bone_pose_position(bone, _support_arm_positions[bone])
	_support_arm_positions.clear()
	_blink -= dt
	var blink_s := 1.0
	if _blink < 0.0:
		blink_s = 0.1
		if _blink < -0.12:
			_blink = randf_range(2.0, 5.0)
	for e in eyes:
		e.scale.y = lerpf(e.scale.y, blink_s, 0.6)
	if _prev_anim == A.AIR and anim != A.AIR:
		_land = clampf(-_air_fall / HARD_LANDING_SPEED, 0.35, 1.0)
	_air_fall = minf(_air_fall, vertical_speed) if anim == A.AIR else 0.0
	_prev_anim = anim
	_land = maxf(0.0, _land - dt * LANDING_RECOVERY)
	var tempo := dt * ANIMATION_TEMPO
	var blend := 1.0 - exp(-dt * GAIT_BLEND_RATE)
	_stride_speed = lerpf(_stride_speed, a1, blend)
	_sprint_weight = lerpf(_sprint_weight, 1.0 if sprint and anim == A.RUN else 0.0, blend)
	_look_yaw = lerpf(_look_yaw, clampf(look_yaw, -0.20, 0.20), 1.0 - exp(-dt * LOOK_BLEND_RATE))
	_walk_weight = lerpf(_walk_weight, smoothstep(0.12, 1.4, _stride_speed) if anim in [A.WALK, A.CARRY] else 0.0, blend)
	_idle_weight = lerpf(_idle_weight, 0.48 if anim == A.IDLE else 0.0, blend)
	_idle_cycle = fposmod(_idle_cycle + tempo * 0.21, 2.0)
	if _walk_weight > 0.005:
		var stride := clampf(_leg_span * 2.95, 0.72, 1.8)
		_walk_cycle = fposmod(_walk_cycle + tempo * clampf(_stride_speed / stride, 0.25, 2.1), 1.0)
	var sp := a1
	var swing := 0.0
	var bob := 0.0
	var lean := 0.0
	var arm_l_r := Vector3(0, 0, -0.15)
	var arm_r_r := Vector3(0, 0, 0.15)
	var leg_l_r := 0.0
	var leg_r_r := 0.0
	var head_pitch := clampf(-a0 * 0.35, -0.35, 0.45)
	var lie_target := 0.0
	var hip_y := HIP_Y
	var waddle := 0.0
	var elbow := 0.15
	var knee_l := 0.06
	var knee_r := 0.06
	match anim:
		A.WALK, A.RUN, A.CARRY:
			var run := anim == A.RUN
			_phase = _phase + tempo * (7.0 + sp * 1.7) if run else _walk_cycle * TAU
			swing = sin(_phase) if run else _walk_arm_swing() * smoothstep(0.12, 1.4, _stride_speed)
			bob = absf(sin(_phase)) * (0.08 if run else 0.045)
			lean = lerpf(0.18, 0.40, _sprint_weight) if run else 0.055
			waddle = sin(_phase) * (0.08 if run else 0.06)
			leg_l_r = swing
			leg_r_r = -swing
			arm_l_r = Vector3(-swing * (1.1 if run else 0.66), 0, -0.22)
			arm_r_r = Vector3(swing * (1.1 if run else 0.66), 0, 0.22)
			elbow = lerpf(0.98, 1.37, _sprint_weight) if run else 0.37
			# the leg that swings forward folds at the knee
			knee_l = (0.3 if run else 0.12) + maxf(0.0, -cos(_phase)) * (1.4 if run else 0.8)
			knee_r = (0.3 if run else 0.12) + maxf(0.0, cos(_phase)) * (1.4 if run else 0.8)
		A.IDLE:
			_phase += tempo * 2.0
			bob = sin(_phase) * 0.01
			arm_l_r = Vector3(0, 0, -0.16 + sin(_phase) * 0.03)
			arm_r_r = Vector3(0, 0, 0.16 - sin(_phase) * 0.03)
		A.CROUCH:
			var pace := smoothstep(0.10, 1.45, _stride_speed)
			_phase = fposmod(_phase + tempo * 6.4 * pace, TAU)
			var swing_step := sin(_phase) * pace
			var flight := cos(_phase)
			hip_y = HIP_Y - 0.16
			# A deeper fold tears the skinned shorts at the seat and knees, so the
			# squat stays moderate and the torso leans further forward instead.
			# The shin stays nearly upright: tilting it forward bent the boot at the
			# ankle until its lining showed through the leg below the knee.
			# A deeper fold at the hip stretched the seat of the shorts open.
			lean = 0.46 + 0.045 * pace
			waddle = swing_step * 0.045
			leg_l_r = -0.70 + swing_step * 0.30
			leg_r_r = -0.70 - swing_step * 0.30
			knee_l = 0.98 + maxf(0.0, -flight) * 0.22 * pace
			knee_r = 0.98 + maxf(0.0, flight) * 0.22 * pace
			elbow = lerpf(0.90, 0.54, pace)
			# The unloaded arm balances the opposite step. A held contact
			# can replace either arm after this locomotion pose is evaluated.
			arm_l_r = Vector3(-0.31 - swing_step * 0.48, 0.0, -0.13 - 0.09 * maxf(0.0, -swing_step))
			arm_r_r = Vector3(-0.31 + swing_step * 0.48, 0.0, 0.13 + 0.09 * maxf(0.0, swing_step))
		A.AIR:
			# Three body poses follow the arc: the push-off just after leaving the ground
			# (legs trailing and straight, arms swung up), the tuck around the peak (knees
			# drawn up), and the reach for the ground on the way down (legs extended,
			# arms out for balance). Bones only turn; the body is never scaled.
			var push := smoothstep(2.0, 5.5, vertical_speed)
			var reach := smoothstep(0.5, 5.5, -vertical_speed)
			var tuck := maxf(0.0, 1.0 - push - reach)
			leg_l_r = 0.30 * push - 0.55 * tuck - 0.32 * reach
			leg_r_r = 0.08 * push - 0.30 * tuck - 0.12 * reach
			knee_l = 0.18 * push + 1.12 * tuck + 0.38 * reach
			knee_r = 0.42 * push + 0.88 * tuck + 0.28 * reach
			lean = 0.20 * push + 0.24 * tuck - 0.06 * reach
			elbow = 0.55 * push + 0.80 * tuck + 0.35 * reach
			head_pitch = -0.10 * push + 0.12 * reach
			arm_l_r = Vector3(-1.15 * push - 0.55 * tuck - 0.25 * reach, 0, -0.22 * push - 0.42 * tuck - 0.95 * reach)
			arm_r_r = Vector3(-0.95 * push - 0.45 * tuck - 0.20 * reach, 0, 0.22 * push + 0.42 * tuck + 0.95 * reach)
		A.SWIM:
			_phase += dt * 5.0
			lean = 0.9
			bob = -0.3
			arm_l_r = Vector3(-2.4 + sin(_phase) * 1.2, 0, -0.4)
			arm_r_r = Vector3(-2.4 - sin(_phase) * 1.2, 0, 0.4)
			leg_l_r = sin(_phase * 1.5) * 0.5
			leg_r_r = -sin(_phase * 1.5) * 0.5
		A.KNOCKED:
			_tumble += dt * 9.0
			arm_l_r = Vector3(sin(_tumble * 2.0), 0, -2.2)
			arm_r_r = Vector3(cos(_tumble * 2.0), 0, 2.2)
			leg_l_r = sin(_tumble * 3.0) * 0.9
			leg_r_r = cos(_tumble * 3.0) * 0.9
		A.DOWNED:
			lie_target = 1.0
			_phase += dt * 3.0
			arm_l_r = Vector3(0, 0, -1.4)
			arm_r_r = Vector3(0, 0, 1.4 + sin(_phase) * 0.15)
			leg_l_r = 0.15
			leg_r_r = -0.1
		A.AIM:
			arm_l_r = Vector3(-1.5 - a0 * 0.8, 0, 0.45)
			arm_r_r = Vector3(-1.5 - a0 * 0.8, 0, -0.45)
			head_pitch = clampf(-a0 * 0.6, -0.5, 0.6)
			if sp > 0.3:
				_phase += dt * 6.0
				leg_l_r = sin(_phase) * 0.4
				leg_r_r = -sin(_phase) * 0.4
				bob = absf(sin(_phase)) * 0.025
		A.WAVE:
			_phase += dt * 10.0
			arm_r_r = Vector3(0, 0, 2.7 + sin(_phase) * 0.35)
		A.PUNCH:
			arm_r_r = Vector3(-1.7, 0, -0.1)
			arm_l_r = Vector3(-0.6, 0, -0.3)
			lean = 0.25
		A.SIT:
			hip_y = 0.26
			leg_l_r = -1.4
			leg_r_r = -1.4
			knee_l = 1.4
			knee_r = 1.4
		A.PANIC:
			_phase += dt * 16.0
			swing = sin(_phase) * 1.2
			leg_l_r = swing
			leg_r_r = -swing
			arm_l_r = Vector3(sin(_phase * 1.3), 0, -2.7)
			arm_r_r = Vector3(cos(_phase * 1.3), 0, 2.7)
			bob = absf(sin(_phase)) * 0.12
			elbow = 0.6
			knee_l = 0.3 + maxf(0.0, -cos(_phase)) * 1.4
			knee_r = 0.3 + maxf(0.0, cos(_phase)) * 1.4
	if holding and anim in [A.IDLE, A.WALK, A.RUN, A.CARRY, A.AIR, A.CROUCH]:
		arm_r_r = Vector3(-1.0 - a0 * 0.4, 0, 0.1)
	# poses above are authored with "negative X = forward"; Godot's +X rotation swings a
	# hanging limb forward, so flip limbs (and the head nod) once here
	arm_l_r.x = -arm_l_r.x
	arm_r_r.x = -arm_r_r.x
	leg_l_r = -leg_l_r
	leg_r_r = -leg_r_r
	head_pitch = -head_pitch
	var k := 1.0 - exp(-dt * POSE_BLEND_RATE)
	_grounded = anim in GROUNDED and _lie < 0.05
	if _grounded:   # a landing is absorbed by the knees and hips, the spine leaning over them
		var absorb := smoothstep(0.0, 1.0, _land)
		leg_l_r += absorb * 0.55
		leg_r_r += absorb * 0.55
		knee_l += absorb * 1.0
		knee_r += absorb * 1.0
		lean += absorb * 0.30
		arm_l_r += Vector3(absorb * 0.35, 0.0, -absorb * 0.18)
		arm_r_r += Vector3(absorb * 0.35, 0.0, absorb * 0.18)
	_hop = lerpf(_hop, bob * 0.5 if anim in [A.RUN, A.PANIC] else 0.0, k)
	_elbow = lerpf(_elbow, elbow, k)
	_knee_l = lerpf(_knee_l, knee_l, k)
	_knee_r = lerpf(_knee_r, knee_r, k)
	_lie = lerpf(_lie, lie_target, 1.0 - exp(-dt * 6.0))
	hips.position.y = lerpf(hips.position.y, hip_y + bob - smoothstep(0.0, 1.0, _land) * 0.14 - _lie * 0.25, k)
	torso.rotation.x = lerpf(torso.rotation.x, -lean, k)
	torso.rotation.z = lerpf(torso.rotation.z, waddle, k)
	if anim == A.KNOCKED:
		rotation.x = sin(_tumble) * 0.9
		rotation.z = cos(_tumble * 0.7) * 0.6
	else:
		rotation.x = lerpf(rotation.x, -_lie * PI * 0.5, k)
		# a sculpted toy can't swing its limbs much, so the whole body rocks instead
		rotation.z = lerpf(rotation.z, 0.0, k)
		_tumble = 0.0
	position.y = _lie * 0.25
	head.rotation.x = lerpf(head.rotation.x, head_pitch, k)
	head.rotation.z = lerpf(head.rotation.z, -waddle * 0.6, k)
	head.rotation.y = _look_yaw
	_scarf_phase = fposmod(_scarf_phase + dt * (4.0 + _stride_speed * 1.4), TAU)
	var flutter := clampf(_stride_speed * 0.009, 0.012, 0.052)
	var fabric_target := Vector3(-sin(_scarf_phase) * flutter + _land * 0.09,
		-_look_yaw * 0.24, cos(_scarf_phase * 2.0) * flutter * 0.65)
	var cloth_step := minf(dt, 1.0 / 30.0)
	_scarf_velocity = (_scarf_velocity + (fabric_target - _scarf_motion) * 112.0 * cloth_step) * exp(-8.0 * cloth_step)
	_scarf_motion += _scarf_velocity * cloth_step
	arm_l.rotation = arm_l.rotation.lerp(arm_l_r, k)
	arm_r.rotation = arm_r.rotation.lerp(arm_r_r, k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, leg_l_r, k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, leg_r_r, k)
	_apply_skeleton()
	_pose("bandana_drape", Basis.from_euler(_scarf_motion))
	if anim in [A.IDLE, A.WALK, A.CARRY, A.RUN]:
		_blend_clip("walk", _walk_cycle, _walk_weight)
		var idle_sample := 1.0 - absf(1.0 - _idle_cycle)
		_blend_clip("idle", idle_sample, _idle_weight)
	_settle_walk_support(dt)
	_rest_finger_curl = lerpf(_rest_finger_curl, 0.54 if anim == A.RUN else 0.33, k)
	_pose_digits(_left, _rest_finger_curl)
	_pose_digits(_right, _rest_finger_curl)

## Layer an action over the current pose before solving its hand contacts.
func pose_rescue_stance(upper: Vector3, compression: float, transfer: float) -> void:
	pose_upper_body(upper)
	if not _skel or not _bones.has("hips"):
		return
	var pelvis: Array = _bones["hips"]
	var index: int = pelvis[0]
	var shift := Vector3(transfer * 0.15, -compression * 0.14, -compression * 0.12) * _leg_span
	var parent := _skel.get_bone_parent(index)
	var frame := _glb.transform.basis
	if parent >= 0:
		frame *= _skel.get_bone_global_rest(parent).basis
	_skel.set_bone_pose_position(index, _skel.get_bone_pose_position(index) + frame.inverse() * shift)
	_pose("hips", Basis.from_euler(Vector3(-compression * 0.12, upper.y * 0.36, -transfer * 0.12)))
	_pose("thigh." + _left, Basis(Vector3.RIGHT, leg_l.rotation.x + compression * 0.26 - transfer * 0.13))
	_pose("thigh." + _right, Basis(Vector3.RIGHT, leg_r.rotation.x + compression * 0.26 + transfer * 0.13))
	_pose("shin." + _left, Basis(Vector3.RIGHT, -_knee_l - compression * 0.34))
	_pose("shin." + _right, Basis(Vector3.RIGHT, -_knee_r - compression * 0.34))

var _tool_load := 0.0
var _tool_follow := 0.0
var _blade_height := 0.0

func pose_tool_swing(blade: Vector3, delta: float, body_weight: float = 1.0) -> void:
	var lift := smoothstep(0.07, 0.90, blade.y)
	var down := smoothstep(0.05, 0.80, -blade.y)
	var descent := maxf(0.0, (_blade_height - blade.y) / maxf(delta, 0.001))
	var drive := smoothstep(0.8, 5.6, descent) * (1.0 - lift)
	_blade_height = blade.y
	_tool_load = lerpf(_tool_load, lift, 1.0 - exp(-19.0 * delta))
	_tool_follow = lerpf(_tool_follow, maxf(down * 0.71, drive), 1.0 - exp(-delta * (23.0 if drive > _tool_follow else 10.0)))
	var traverse := clampf(blade.x, -1.0, 1.0)
	var coil := _tool_load * (1.0 - _tool_follow)
	var finish := _tool_follow
	var twist: float = (-traverse * 0.56 - coil * 0.24 + finish * 0.14) * body_weight
	head.rotation.y -= twist * 0.46
	pose_rescue_stance(Vector3((coil * 0.46 - finish * 0.67) * body_weight, twist * 0.4,
		(-coil * 0.23 + finish * 0.19) * body_weight), (coil * 0.33 + finish * 0.73) * body_weight, (-0.78 * coil + 0.89 * finish) * body_weight)
	twist_upper_body(twist * 0.72)
	head.rotation.y += twist * 0.46

## Partner throw and pull curves of the rig, authored in Blender (see the rig's partner_motion).
var _partner_motion: AnimationLibrary
var _get_up_pose: Array[Transform3D] = []

func capture_get_up_pose(source: PlayerModel) -> void:
	_get_up_pose.clear()
	if not source or not source._skel or not _skel or source._skel.get_bone_count() != _skel.get_bone_count():
		return
	source._skel.force_update_all_bone_transforms()
	for index: int in source._skel.get_bone_count():
		_get_up_pose.append(source._skel.global_transform * source._skel.get_bone_global_pose(index))

func pose_get_up(time: float, delta: float) -> void:
	if not _skel:
		return
	var stand: float = smoothstep(0.42, 1.0, time)
	_pose_team_stance(Vector3(-0.94 * (1.0 - stand), 0.18 * (1.0 - stand), -0.15 * (1.0 - stand)),
		2.2 * (1.0 - stand), 0.42 * (1.0 - stand), 0.17 * (1.0 - stand), true)
	var hands: Dictionary = {}
	if stand < 0.69:
		var brace: Vector3 = to_global(Vector3(0.34, 0.10 + stand * 0.30, -0.52))
		hands[1] = [brace, Vector3.UP, 0.1, 0.018, false]
	pose_grip(hands, delta)
	var blend: float = 1.0 - smoothstep(0.0, 0.52, time)
	if blend <= 0.0:
		_get_up_pose.clear()
		return
	var frame: Transform3D = _skel.global_transform.affine_inverse()
	for index: int in _get_up_pose.size():
		_skel.set_bone_global_pose_override(index, frame * _get_up_pose[index], blend, false)

func pose_drowning(water_height: float, eye_height: float, breath: float, intensity: float, time: float, delta: float) -> void:
	var exhaustion: float = smoothstep(0.40, 0.95, breath)
	var strength: float = intensity * (1.0 - exhaustion)
	var stroke: float = time * 8.6
	var face_height: float = water_height + 0.025 + 0.076 * sin(stroke * 0.58) - 0.40 * exhaustion
	var natural_height: float = global_position.y + eye_height
	var head_bone: int = rig_bone("head")
	if _skel and head_bone >= 0:
		_skel.force_update_all_bone_transforms()
		natural_height = _skel.to_global(_skel.get_bone_global_pose(head_bone).origin).y + 0.15
	# Out of their depth they still fight up to the surface; only exhaustion pulls them under.
	position.y += clampf(face_height - natural_height, -0.32, 1.6) * intensity
	var base_head: Vector3 = head.rotation
	head.rotation.x += (0.37 * (1.0 - exhaustion) - 0.18 * exhaustion) * intensity
	head.rotation.z += sin(stroke * 0.48) * 0.08 * strength
	pose_rescue_stance(Vector3(0.19 * strength - 0.31 * exhaustion, sin(stroke * 0.56) * 0.12 * strength,
		sin(stroke * 0.49) * 0.18 * strength), 0.22 * intensity, 0.0)
	head.rotation = base_head
	_pose("hips", Basis.from_euler(Vector3(-0.12 * strength, sin(stroke * 0.57) * 0.18 * strength, sin(stroke * 0.47) * 0.15 * strength)))
	var contacts: Dictionary = {}
	for side: int in [1, -1]:
		var suffix: String = _right if side > 0 else _left
		var kick: float = sin(stroke * (1.05 if side > 0 else 0.85) + side * 1.5)
		_pose("thigh." + suffix, Basis.from_euler(Vector3(-0.27 * strength + 0.50 * kick * strength, 0.0, side * 0.16 * strength)))
		_pose("shin." + suffix, Basis(Vector3.RIGHT, -0.13 - (0.32 + maxf(0.0, -kick) * 0.82) * strength))
		_pose("foot." + suffix, Basis(Vector3.RIGHT, (0.32 + kick * 0.17) * strength))
		var press: float = smoothstep(-0.48, 0.91, sin(stroke + side * 1.09)) * strength
		var at: Vector3 = to_global(Vector3(side * (0.25 + 0.29 * strength - 0.16 * press), 0.78,
			-0.13 - 0.26 * strength + press * 0.21))
		# Hands thrash above the surface and slap down into it.
		at.y = water_height + (0.17 - 0.25 * press) * strength - 0.43 * exhaustion
		contacts[side] = [at, Vector3.UP, 0.05, 0.012, false]
	pose_grip(contacts, delta)

func _pose_team_stance(upper: Vector3, compression: float, transfer: float, stagger: float, ground: bool) -> void:
	if not _skel:
		return
	var feet: Dictionary = {}
	if ground:
		_skel.force_update_all_bone_transforms()
		for side: int in [1, -1]:
			var suffix: String = _right if side > 0 else _left
			var foot: int = rig_bone("foot." + suffix)
			if foot >= 0:
				var at: Transform3D = _skel.get_bone_global_pose(foot)
				var spread: Vector3 = global_basis * Vector3(side * 0.075, 0.0, side * stagger)
				at.origin += _skel.global_basis.inverse() * spread
				feet[suffix] = at
	pose_rescue_stance(upper, compression, transfer)
	for suffix: String in feet:
		_plant_drag_foot(suffix, feet[suffix])

func pose_partner_pull(contact: Vector3, normal: Vector3, helper: bool, load: float, ground: bool, delta: float) -> void:
	var sign: int = 1 if helper else -1
	if helper and _partner_motion:
		var motion: Animation = _partner_motion.get_animation(&"pull")
		var upper: Vector3 = motion.value_track_interpolate(0, load)
		var stance: Vector3 = motion.value_track_interpolate(1, load)
		_pose_team_stance(upper, stance.x, stance.y, stance.z, ground)
		_lower_drag_stance(contact)
	else:
		_pose_team_stance(Vector3(0.25 - 0.38 * load, 0.0, 0.12), 0.24 + 0.32 * load, 0.19, 0.0, ground)
	var hands: Dictionary = {sign: [contact, normal, 0.91, 0.018, false]}
	if helper and load < 0.72:
		var brace: Vector3 = to_global(Vector3(-0.37, 0.10 + 0.19 * load, -0.35))
		hands[-sign] = [brace, Vector3.UP, 0.08, 0.013, false]
	_pose_link_grip(hands, delta)

func pose_partner_throw(contacts: Dictionary, helper: bool, load: float, drive: float, turn: float, ground: bool, delta: float) -> void:
	if not _partner_motion:
		return
	var motion: Animation = _partner_motion.get_animation(&"throw_drive" if drive > 0.0 else &"throw_load")
	var at: float = drive if drive > 0.0 else load
	var upper: Vector3 = motion.value_track_interpolate(0, at)
	var stance: Vector3 = motion.value_track_interpolate(1, at)
	var weight: float = 1.0 if helper else 0.68
	_pose_team_stance(upper * Vector3(weight, turn, turn), stance.x * weight, stance.y * turn, stance.z, ground)
	_pose_link_grip(contacts, delta)

func _pose_link_grip(contacts: Dictionary, delta: float) -> void:
	for side: int in contacts:
		_grip_blend[side] = 1.0
	pose_grip(contacts, delta, false)

func pose_partner_release(elapsed: float, duration: float, delta: float) -> void:
	var extension: float = 1.0 - smoothstep(0.0, duration, elapsed)
	_pose_team_stance(Vector3(0.49 * extension, 0.0, 0.10 * extension), 0.22, 0.42 * extension, 0.19, true)
	var hands: Dictionary = {}
	for side: int in [1, -1]:
		hands[side] = [to_global(Vector3(side * 0.24, 0.96 + 0.62 * extension, -0.23 - 0.36 * extension)),
			-global_basis.z, 0.05, 0.0, false]
	pose_grip(hands, delta)

func pose_upper_body(offset: Vector3) -> void:
	var base := torso.rotation
	torso.rotation += offset
	_apply_skeleton()
	torso.rotation = base

func _lower_drag_stance(surface: Vector3) -> void:
	var shoulder_index := rig_bone("upper_arm." + _right)
	var elbow_index := rig_bone("forearm." + _right)
	var hand_index := rig_bone("hand." + _right)
	var pelvis := rig_bone("hips")
	if mini(mini(shoulder_index, elbow_index), mini(hand_index, pelvis)) < 0:
		return
	_skel.force_update_all_bone_transforms()
	var shoulder := _skel.get_bone_global_pose(shoulder_index).origin
	var elbow := _skel.get_bone_global_pose(elbow_index).origin
	var hand := _skel.get_bone_global_pose(hand_index).origin
	var reach := shoulder.distance_to(elbow) + elbow.distance_to(hand)
	var gap := shoulder - _skel.to_local(surface)
	var vertical := sqrt(maxf(0.0, pow(reach * 0.98, 2.0) - Vector2(gap.x, gap.z).length_squared()))
	var drop := clampf(gap.y - vertical, 0.0, _leg_span * 0.34)
	if drop < 0.003:
		return
	var feet := {}
	for suffix in [_left, _right]:
		var index := rig_bone("foot." + suffix)
		if index >= 0:
			feet[suffix] = _skel.get_bone_global_pose(index)
	var parent := _skel.get_bone_parent(pelvis)
	var frame := Basis.IDENTITY if parent < 0 else _skel.get_bone_global_pose(parent).basis
	var origin := _skel.get_bone_pose_position(pelvis)
	_skel.set_bone_pose_position(pelvis, origin - frame.inverse() * Vector3.UP * drop)
	for suffix in feet:
		_plant_drag_foot(suffix, feet[suffix])

func _plant_drag_foot(suffix: String, target: Transform3D) -> void:
	var thigh := rig_bone("thigh." + suffix)
	var shin := rig_bone("shin." + suffix)
	var foot := rig_bone("foot." + suffix)
	if mini(thigh, mini(shin, foot)) < 0:
		return
	_skel.force_update_all_bone_transforms()
	var hip := _skel.get_bone_global_pose(thigh)
	var knee := _skel.get_bone_global_pose(shin)
	var ankle := _skel.get_bone_global_pose(foot)
	var top := hip.origin.distance_to(knee.origin)
	var lower := knee.origin.distance_to(ankle.origin)
	var axis := (target.origin - hip.origin).normalized()
	if axis.is_zero_approx() or minf(top, lower) < 0.002:
		return
	var distance := clampf(target.origin.distance_to(hip.origin), absf(top - lower) + 0.002, top + lower - 0.002)
	var ahead := -global_basis.z
	ahead = (_skel.global_basis.inverse() * ahead).normalized()
	var bend := (ahead - axis * ahead.dot(axis)).normalized()
	if bend.is_zero_approx():
		return
	var along := (top * top + distance * distance - lower * lower) / (2.0 * distance)
	var joint := hip.origin + axis * along + bend * sqrt(maxf(0.0, top * top - along * along))
	_aim_bone(thigh, hip.basis, knee.origin - hip.origin, joint - hip.origin, 1.0)
	_skel.force_update_all_bone_transforms()
	knee = _skel.get_bone_global_pose(shin)
	ankle = _skel.get_bone_global_pose(foot)
	_aim_bone(shin, knee.basis, ankle.origin - knee.origin, target.origin - knee.origin, 1.0)
	_skel.force_update_all_bone_transforms()
	_set_bone_basis(foot, target.basis, 1.0)

func left_grip_body() -> RigidBody3D:
	var contact: Array = _grip_points.get(-1, [])
	return contact[5] as RigidBody3D if contact.size() > 5 and is_instance_valid(contact[5]) else null

func left_grip_span() -> Vector4:
	if not _skel:
		return Vector4.ZERO
	var upper := rig_bone("upper_arm." + _left)
	var lower := rig_bone("forearm." + _left)
	var hand := rig_bone("hand." + _left)
	if mini(upper, mini(lower, hand)) < 0:
		return Vector4.ZERO
	_skel.force_update_all_bone_transforms()
	var shoulder := _skel.to_global(_skel.get_bone_global_pose(upper).origin)
	var elbow := _skel.to_global(_skel.get_bone_global_pose(lower).origin)
	var wrist := _skel.to_global(_skel.get_bone_global_pose(hand).origin)
	return Vector4(shoulder.x, shoulder.y, shoulder.z, shoulder.distance_to(elbow) + elbow.distance_to(wrist))

func pose_drag_grip(surface: Vector3, normal: Vector3, delta: float, brace := []) -> void:
	if not _skel:
		return
	_lower_drag_stance(surface + normal * 0.022)
	# The pelvis lowers through the knees while the torso keeps its own pose.
	_grip_blend[1] = 1.0
	var contacts := {1: [surface, normal, 0.96, 0.022, true]}
	if brace.is_empty():
		_grip_blend[-1] = 0.0
		_grip_points.erase(-1)
	else:
		contacts[-1] = brace
	pose_grip(contacts, delta)

var _torso_bounds := Vector4.ZERO

## Model-space torso as an elliptic column: x radius, z radius, bottom and top height.
func torso_bounds() -> Vector4:
	if _torso_bounds != Vector4.ZERO:
		return _torso_bounds
	var shoulder := 0.22
	var bottom := 0.62
	var top := 1.40
	if _bones.has("upper_arm." + _right):
		shoulder = maxf(0.12, absf(float(_bones["upper_arm." + _right][3].x)))
	if _bones.has("hips"):
		bottom = float(_bones["hips"][3].y)
	if _bones.has("head"):
		top = float(_bones["head"][3].y)
	_torso_bounds = Vector4(shoulder * 1.05, shoulder * 0.72, bottom, top)
	return _torso_bounds

## Moves a hand target that lies inside the torso to just outside its surface.
## Points in front of the chest are pushed forward, the rest outward to the side.
func clear_of_torso(point: Vector3, side: int, margin := 0.07) -> Vector3:
	var bounds := torso_bounds()
	var local := global_transform.affine_inverse() * point
	if local.y < bounds.z - 0.05 or local.y > bounds.w + 0.05:
		return point
	var rx := bounds.x + margin
	var rz := bounds.y + margin
	var radial := Vector2(local.x / rx, local.z / rz)
	if radial.length_squared() >= 1.0:
		return point
	if radial.length_squared() < 0.0001:
		radial = Vector2(0.0, -1.0)
	if radial.y > -0.35 and radial.y < 0.35:
		radial.x = float(side) * maxf(absf(radial.x), 0.35)
	radial = radial.normalized()
	local.x = radial.x * rx
	local.z = radial.y * rz
	return global_transform * local

func pose_item_grip(contacts: Dictionary, delta: float, avoid_torso: bool, steady_elbows: bool, support_load: bool = false) -> void:
	for side: int in contacts:
		var uses_handle: bool = contacts[side] is HandHold
		_grip_blend[side] = 0.0 if uses_handle else 1.0
		_hold_blend[side] = 1.0 if uses_handle else 0.0
	pose_grip(contacts, delta, avoid_torso, steady_elbows, true, support_load)

func remember_throw_grip(contacts: Dictionary) -> void:
	_throw_grip.clear()
	if not _skel:
		return
	_skel.force_update_all_bone_transforms()
	var to_model: Transform3D = global_transform.affine_inverse() * _skel.global_transform
	for side: int in contacts:
		var suffix: String = _right if side > 0 else _left
		var wrist: int = rig_bone("hand." + suffix)
		var elbow: int = rig_bone("forearm." + suffix)
		if mini(wrist, elbow) >= 0:
			_throw_grip[side] = [to_model * _skel.get_bone_global_pose(wrist), to_model * _skel.get_bone_global_pose(elbow).origin]

func clear_throw_grip() -> void:
	_throw_grip.clear()

## Open the hands from their actual release pose, then let the arms follow through.
func pose_prop_release(elapsed: float, duration: float) -> void:
	if not _skel:
		return
	var weight: float = 1.0 - smoothstep(0.08, duration, elapsed)
	var reach: float = smoothstep(0.0, 0.09, elapsed) * weight
	_hold_blend.clear()
	_grip_blend.clear()
	_holds.clear()
	_grip_points.clear()
	var into_skeleton: Transform3D = _skel.global_transform.affine_inverse() * global_transform
	for side: int in _throw_grip:
		var suffix: String = _right if side > 0 else _left
		var arm: int = rig_bone("upper_arm." + suffix)
		if arm < 0:
			continue
		var wrist: Transform3D = _throw_grip[side][0]
		wrist.origin += Vector3(side * 0.04, -0.14, -0.16) * reach
		var shoulder: Vector3 = _skel.get_bone_global_pose(arm).origin
		var direction: Vector3 = (into_skeleton * wrist.origin - shoulder).normalized()
		var elbow: Vector3 = into_skeleton * (_throw_grip[side][1] as Vector3)
		var axis: Vector3 = (elbow - shoulder).slide(direction).normalized() if not direction.is_zero_approx() else Vector3.ZERO
		_reach_wrist(suffix, side, global_transform * wrist, weight, 0.0, axis)
		_pose_digits(suffix, lerpf(_rest_finger_curl, 0.0, weight * smoothstep(0.0, 0.08, elapsed)))

## Apply grip targets after the normal locomotion pose. The solve preserves bone lengths.
## A side may carry a surface contact (an Array) or a HandHold around part of an item.
func pose_grip(contacts: Dictionary, delta: float, avoid_torso: bool = true, steady_elbows: bool = false, shaft_grip: bool = true, support_load: bool = false) -> void:
	if not _skel:
		return
	var closed: Array = []
	for side in [1, -1]:
		var suffix: String = _right if side > 0 else _left
		var entry: Variant = contacts.get(side)
		if not steady_elbows or not entry is HandHold:
			_elbow_axes.erase(side)
			_forearm_rolls.erase(side)
			_handle_palm_axes.erase(side)
		var contact: Array = entry if entry is Array else []
		var previous: Array = _grip_points.get(side, [])
		if not contact.is_empty():
			contact = contact.duplicate()
			if avoid_torso:
				contact[0] = clear_of_torso(contact[0], side)
			_grip_points[side] = contact
		var weight := move_toward(float(_grip_blend.get(side, 0.0)), 0.0 if contact.is_empty() else 1.0, delta * 9.0)
		_grip_blend[side] = weight
		if weight > 0.0 and not (contact.is_empty() and previous.is_empty()):
			_solve_grip_arm(suffix, side, contact if not contact.is_empty() else previous, weight, support_load)
		var grip_curl := float(_grip_points.get(side, [null, null, 0.0])[2])
		var wraps: float = weight if not contact.is_empty() and contact.size() > 5 else 0.0
		_pose_digits(suffix, lerpf(_rest_finger_curl, grip_curl, weight), wraps)
		var hold: HandHold = entry as HandHold if entry is HandHold else null
		if hold:
			_holds[side] = hold
		var hold_weight: float = move_toward(float(_hold_blend.get(side, 0.0)), 1.0 if hold else 0.0, delta * 9.0)
		_hold_blend[side] = hold_weight
		if hold_weight > 0.0 and _holds.has(side):
			closed.append_array(_pose_hold(suffix, side, _holds[side], hold_weight, closed, delta if steady_elbows else 0.0, shaft_grip, support_load))
		elif hold_weight <= 0.0:
			_holds.erase(side)

## The shift that brings a held item within reach of both hands. With `toward_face` set the
## item is never pulled that way (a gun stock or binoculars into the face): it drops lower.
func fit_grip(contacts: Dictionary, toward_face := Vector3.ZERO, front_margin: float = -1.0, wrist_above_shoulder: float = INF) -> Vector3:
	if not _skel:
		return Vector3.ZERO
	_skel.force_update_all_bone_transforms()
	var keep_in_front: bool = front_margin >= 0.0
	var forward: Vector3 = -global_basis.z.normalized() if keep_in_front else Vector3.ZERO
	var chest: float = global_position.dot(forward) + torso_bounds().y + front_margin
	var reach_limits: Array = []
	var min_forward: float = -INF
	var max_up: float = INF
	for side: int in contacts:
		var suffix: String = _right if side > 0 else _left
		var upper: int = rig_bone("upper_arm." + suffix)
		var lower: int = rig_bone("forearm." + suffix)
		var hand: int = rig_bone("hand." + suffix)
		if mini(upper, mini(lower, hand)) < 0:
			continue
		var wrist: Transform3D = _skel.get_bone_global_pose(hand)
		var shoulder: Vector3 = _skel.to_global(_skel.get_bone_global_pose(upper).origin)
		var elbow: Vector3 = _skel.to_global(_skel.get_bone_global_pose(lower).origin)
		var wrist_at: Vector3 = _skel.to_global(wrist.origin)
		var entry: Variant = contacts[side]
		var target: Vector3
		if entry is HandHold:
			# The near end must be reachable. Keep the entire sliding grip outside the chest.
			target = _hold_wrist(suffix, (entry as HandHold).slid(1.0), []).origin
			if keep_in_front:
				min_forward = maxf(min_forward, chest - _hold_wrist(suffix, entry, []).origin.dot(forward))
		else:
			target = _skel.to_global(_wrist_goal(suffix, entry, wrist)[0])
		if keep_in_front:
			min_forward = maxf(min_forward, chest - target.dot(forward))
		max_up = minf(max_up, maxf(-0.24, shoulder.y + wrist_above_shoulder - target.y))
		reach_limits.append([target - shoulder, (shoulder.distance_to(elbow) + elbow.distance_to(wrist_at)) * 0.96])
	# Give the wrists extra space when both arms can reach without stretching.
	var correction: Vector3 = forward * clampf(min_forward + 0.07, 0.0, 0.07)
	for pass_index: int in (2 if forward.is_zero_approx() and toward_face.is_zero_approx() else 8):
		for reach: Array in reach_limits:
			var span: Vector3 = reach[0] + correction
			var budget: float = reach[1]
			var step: Vector3 = span.limit_length(budget) - span
			if step.dot(toward_face) > 0.0:
				step = (step - toward_face * step.dot(toward_face)).normalized() * step.length()
			correction += step
		if keep_in_front:
			correction += forward * maxf(0.0, min_forward - correction.dot(forward))
		correction.y = minf(correction.y, max_up)
	return correction

func _wrist_goal(suffix: String, contact: Array, wrist: Transform3D) -> Array:
	var to_skeleton := _skel.global_transform.affine_inverse()
	var surface_normal: Vector3 = contact[1]
	var normal := (to_skeleton.basis * surface_normal).normalized()
	var contact_position: Vector3 = contact[0]
	var clearance := float(contact[3]) if contact.size() > 3 else 0.045
	var aim := to_skeleton * contact_position + normal * clearance
	var finger_direction := Vector3.ZERO
	if contact.size() > 5:
		var preferred: Vector3 = contact[5]
		finger_direction = (to_skeleton.basis * preferred).slide(normal).normalized()
		if not finger_direction.is_zero_approx():
			var knuckle: int = rig_bone("middle.01." + suffix)
			var palm_offset: float = 0.050
			if knuckle >= 0:
				palm_offset = clampf(wrist.origin.distance_to(_skel.get_bone_global_pose(knuckle).origin) * 0.57, 0.015, 0.095)
			aim -= finger_direction * palm_offset
	return [aim, normal, finger_direction]

## Extend the toy arms by just the missing reach, distributing it across both segments.
## The unmodified lengths are restored before the next base animation pose.
func _extend_support_arm(lower: int, hand: int, length: float, distance: float) -> float:
	var ratio: float = clampf((distance + 0.006) / length, 1.0, 1.6)
	if ratio > 1.0:
		for bone: int in [lower, hand]:
			var original: Vector3 = _support_arm_positions.get(bone, _skel.get_bone_pose_position(bone))
			_support_arm_positions[bone] = original
			_skel.set_bone_pose_position(bone, original * ratio)
		_skel.force_update_all_bone_transforms()
	return ratio

func _solve_grip_arm(suffix: String, side: int, contact: Array, weight: float, support_load: bool) -> void:
	var upper: int = rig_bone("upper_arm." + suffix)
	var lower: int = rig_bone("forearm." + suffix)
	var hand: int = rig_bone("hand." + suffix)
	if mini(upper, mini(lower, hand)) < 0:
		return
	_skel.force_update_all_bone_transforms()
	var shoulder: Transform3D = _skel.get_bone_global_pose(upper)
	var elbow: Transform3D = _skel.get_bone_global_pose(lower)
	var wrist: Transform3D = _skel.get_bone_global_pose(hand)
	var to_skeleton := _skel.global_transform.affine_inverse()
	var goal: Array = _wrist_goal(suffix, contact, wrist)
	var aim: Vector3 = goal[0]
	var normal: Vector3 = goal[1]
	var finger_direction: Vector3 = goal[2]
	var handle_grip: bool = contact.size() > 6 and bool(contact[6]) and not finger_direction.is_zero_approx()
	var upper_length := shoulder.origin.distance_to(elbow.origin)
	var lower_length := elbow.origin.distance_to(wrist.origin)
	if minf(upper_length, lower_length) < 0.001:
		return
	var toward := aim - shoulder.origin
	var direction := toward.normalized()
	if direction.is_zero_approx():
		return
	var dragging: bool = contact.size() > 4 and contact[4]
	if support_load and not contact.is_empty():
		var ratio: float = _extend_support_arm(lower, hand, upper_length + lower_length, toward.length())
		elbow = _skel.get_bone_global_pose(lower)
		wrist = _skel.get_bone_global_pose(hand)
		upper_length *= ratio
		lower_length *= ratio
	var minimum := absf(upper_length - lower_length) + 0.002
	var maximum := upper_length + lower_length - 0.002
	if dragging:
		var squared := upper_length * upper_length + lower_length * lower_length
		var cross_term := 2.0 * upper_length * lower_length
		minimum = sqrt(squared + cross_term * cos(deg_to_rad(135.0)))
		maximum = sqrt(squared + cross_term * cos(deg_to_rad(9.0)))
	var distance := clampf(toward.length(), minimum, maximum)
	var across := (to_skeleton.basis * (global_basis * Vector3(side * 0.56, -1.0, 0.18))).normalized()
	if dragging:
		across = (to_skeleton.basis * (global_basis * Vector3(side * 0.71, -0.34, -0.38))).normalized()
	elif handle_grip and finger_direction.dot(global_basis.y.normalized()) > 0.7:
		# A hand steadying a load overhead, fingers up its side, keeps the elbow out wide to
		# its side and a little down, the forearm standing beside the head.
		across = (to_skeleton.basis * (global_basis * Vector3(side, -0.35, 0.0))).normalized()
	elif handle_grip:
		across = across.lerp(-finger_direction, 0.36).normalized()
	var axis := (across - direction * across.dot(direction)).normalized()
	if axis.is_zero_approx():
		return
	var projection := (upper_length * upper_length + distance * distance - lower_length * lower_length) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, upper_length * upper_length - projection * projection))
	var end := shoulder.origin + direction * distance
	if handle_grip and not dragging:
		axis = _relaxed_elbow(suffix, side, axis, direction, shoulder.origin + direction * projection, bend, end, Basis(finger_direction.cross(normal), finger_direction, normal))
	var joint := shoulder.origin + direction * projection + axis * bend
	if dragging:
		var old_upper := (elbow.origin - shoulder.origin).normalized()
		var new_upper := (joint - shoulder.origin).normalized()
		var swing := Basis(Quaternion(old_upper, new_upper))
		var old_plane := swing * old_upper.cross(wrist.origin - elbow.origin)
		var new_plane := new_upper.cross(end - joint)
		var twist := 0.0
		if old_plane.length_squared() > 0.00001 and new_plane.length_squared() > 0.00001:
			twist = sin(old_plane.signed_angle_to(new_plane, new_upper)) * 1.05
		_set_bone_basis(upper, Basis(new_upper, twist) * swing * shoulder.basis, weight)
	else:
		_aim_bone(upper, shoulder.basis, elbow.origin - shoulder.origin, joint - shoulder.origin, weight)
	_skel.force_update_all_bone_transforms()
	var posed_lower := _skel.get_bone_global_pose(lower)
	var posed_hand := _skel.get_bone_global_pose(hand)
	_aim_bone(lower, posed_lower.basis, posed_hand.origin - posed_lower.origin, end - posed_lower.origin, weight)
	_skel.force_update_all_bone_transforms()
	var palm_axis := (end - joint).normalized()
	if handle_grip:
		palm_axis = finger_direction
	elif not finger_direction.is_zero_approx():
		var flex: float = palm_axis.angle_to(finger_direction)
		palm_axis = palm_axis.slerp(finger_direction, minf(1.0, 0.79 / maxf(flex, 0.001))).normalized()
	var palm_normal := (normal - palm_axis * normal.dot(palm_axis)).normalized()
	if dragging:
		# Preserve the inherited wrist frame. The surface may turn almost 180°
		# as the patient rolls, so only limited axial rotation follows it.
		var inherited := _skel.get_bone_global_pose(hand).basis.orthonormalized()
		var wrist_axis := inherited.y
		var desired := normal - wrist_axis * normal.dot(wrist_axis)
		var twist := 0.0 if desired.length_squared() < 0.0001 else inherited.z.signed_angle_to(desired, wrist_axis)
		_set_bone_basis(hand, Basis(wrist_axis, sin(twist) * 0.43) * inherited, weight)
	elif not palm_normal.is_zero_approx():
		# The forearm turns to face the palm the right way, as a real one does; the wrist
		# itself only bends.
		var hand_basis := Basis(palm_axis.cross(palm_normal), palm_axis, palm_normal)
		var forearm: Basis = _skel.get_bone_global_pose(lower).basis.orthonormalized()
		var rest: Quaternion = _skel.get_bone_rest(hand).basis.get_rotation_quaternion()
		var relative: Quaternion = (rest.inverse() * (forearm.inverse() * hand_basis).get_rotation_quaternion()).normalized()
		_set_bone_basis(lower, forearm * Basis(Vector3.UP, wrapf(2.0 * atan2(relative.y, relative.w), -PI, PI)), weight)
		_skel.force_update_all_bone_transforms()
		_set_bone_basis(hand, _wrist_within_limits(suffix, hand_basis), weight)

## How far a wrist bends past its natural range (1 at the limit) when the forearm runs along
## `forearm_dir` and the hand takes `hand_basis` (skeleton space), the forearm free to turn
## so the wrist never twists. The palm faces the hand's -Z and the thumb lies to one side
## along X: about 75° toward the palm, 65° back, 20° toward the thumb and 35° away.
func _wrist_strain(suffix: String, forearm_dir: Vector3, hand_basis: Basis) -> float:
	var hand: int = rig_bone("hand." + suffix)
	var lower: int = rig_bone("forearm." + suffix)
	var thumb: int = rig_bone("thumb.01." + suffix)
	if mini(hand, lower) < 0:
		return 0.0
	var rest: Transform3D = _skel.get_bone_global_rest(hand).orthonormalized()
	var neutral: Vector3 = (rest.basis.inverse() * (rest.origin - _skel.get_bone_global_rest(lower).origin)).normalized()
	var thumb_side: float = signf((rest.affine_inverse() * _skel.get_bone_global_rest(thumb).origin).x) if thumb >= 0 else 1.0
	var seen: Vector3 = (hand_basis.orthonormalized().inverse() * forearm_dir).normalized()
	var flex: float = asin(clampf(seen.z, -1.0, 1.0)) - asin(clampf(neutral.z, -1.0, 1.0))
	var toward_thumb: float = (asin(clampf(seen.x, -1.0, 1.0)) - asin(clampf(neutral.x, -1.0, 1.0))) * -thumb_side
	var flex_limit: float = deg_to_rad(75.0 if flex > 0.0 else 65.0)
	var side_limit: float = deg_to_rad(20.0 if toward_thumb > 0.0 else 35.0)
	return Vector2(flex / flex_limit, toward_thumb / side_limit).length()

## `hand_basis` (skeleton space) as far as a wrist on the posed forearm can take it. The
## forearm makes the turn of the palm; whatever turn it could not make the wrist adds only up
## to MAX_WRIST_TWIST, and the wrist bends no further than _wrist_strain allows.
func _wrist_within_limits(suffix: String, hand_basis: Basis) -> Basis:
	var hand: int = rig_bone("hand." + suffix)
	var lower: int = rig_bone("forearm." + suffix)
	if mini(hand, lower) < 0:
		return hand_basis
	var forearm: Transform3D = _skel.get_bone_global_pose(lower)
	var frame: Basis = forearm.basis.orthonormalized() * _skel.get_bone_rest(hand).basis.orthonormalized()
	var relative: Quaternion = (frame.inverse() * hand_basis.orthonormalized()).get_rotation_quaternion()
	var twist := Quaternion(0.0, relative.y, 0.0, relative.w)
	if twist.length_squared() > 0.000001:
		twist = twist.normalized()
		var angle: float = wrapf(2.0 * atan2(twist.y, twist.w), -PI, PI)
		relative = relative * twist.inverse() * Quaternion(Vector3.UP, clampf(angle, -MAX_WRIST_TWIST, MAX_WRIST_TWIST))
	var along: Vector3 = (_skel.get_bone_global_pose(hand).origin - forearm.origin).normalized()
	return _within_wrist_range(suffix, along, frame * Basis(relative))

## How far a wrist itself turns about the forearm: the forearm bones make the rest.
const MAX_WRIST_TWIST: float = 0.26

## `hand_basis` (skeleton space) turned toward the forearm, along `forearm_dir`, just enough
## that the wrist bends no further than it can. An arm at full length short of its hold
## points the hand at it instead of kinking the wrist to lay the palm on.
func _within_wrist_range(suffix: String, forearm_dir: Vector3, hand_basis: Basis) -> Basis:
	if _wrist_strain(suffix, forearm_dir, hand_basis) <= 1.0:
		return hand_basis
	var hand: int = rig_bone("hand." + suffix)
	var rest: Transform3D = _skel.get_bone_global_rest(hand).orthonormalized()
	var neutral: Vector3 = (rest.basis.inverse() * (rest.origin - _skel.get_bone_global_rest(rig_bone("forearm." + suffix)).origin)).normalized()
	var seen: Vector3 = (hand_basis.orthonormalized().inverse() * forearm_dir).normalized()
	var bent: Quaternion = hand_basis.orthonormalized().get_rotation_quaternion()
	var straight: Quaternion = (hand_basis.orthonormalized() * Basis(Quaternion(neutral, seen))).get_rotation_quaternion()
	var low: float = 0.0
	var high: float = 1.0
	for _step: int in 8:
		var middle: float = (low + high) * 0.5
		if _wrist_strain(suffix, forearm_dir, Basis(bent.slerp(straight, middle))) > 1.0:
			low = middle
		else:
			high = middle
	return Basis(bent.slerp(straight, high))

## The elbow swings round the shoulder-to-wrist line, from `axis` (toward the elbow, skeleton
## space), to where the wrist bends least toward the hand's `hand_basis`: a real arm turns
## the elbow out or down rather than kink the wrist. It keeps near `axis`, never tucks in
## across the body and stays below the shoulder line, so a forearm raised to the face comes
## up from below.
func _relaxed_elbow(suffix: String, side: int, axis: Vector3, direction: Vector3, center: Vector3, radius: float, end: Vector3, hand_basis: Basis) -> Vector3:
	var turn: Basis = _skel.global_basis.orthonormalized().inverse()
	var outward: Vector3 = (turn * (global_basis * Vector3(side, 0.0, 0.0))).normalized()
	var up: Vector3 = (turn * global_basis.y).normalized()
	var best: Vector3 = axis
	var lowest: float = INF
	for step: int in range(-6, 7):
		var swing: float = step * deg_to_rad(15.0)
		var candidate: Vector3 = axis.rotated(direction, swing)
		var strain: float = _wrist_strain(suffix, (end - (center + candidate * radius)).normalized(), hand_basis)
		var cost: float = maxf(0.0, strain - 1.0) * 3.0 + strain * 0.1 + absf(swing) / PI * 0.6 			+ maxf(0.0, -candidate.dot(outward) - 0.2) * 2.0 + maxf(0.0, candidate.dot(up) + 0.2) * 4.0
		if cost < lowest:
			lowest = cost
			best = candidate
	return best

func _aim_bone(index: int, current: Basis, from: Vector3, to: Vector3, weight: float) -> void:
	if not from.is_zero_approx() and not to.is_zero_approx():
		var rotation := Basis(Quaternion(from.normalized(), to.normalized()))
		_set_bone_basis(index, rotation * current, weight)

func _set_bone_basis(index: int, target: Basis, weight: float) -> void:
	var parent := _skel.get_bone_parent(index)
	var parent_basis := Basis.IDENTITY if parent < 0 else _skel.get_bone_global_pose(parent).basis.orthonormalized()
	var next := (parent_basis.inverse() * target.orthonormalized()).get_rotation_quaternion()
	_skel.set_bone_pose_rotation(index, _skel.get_bone_pose_rotation(index).slerp(next, weight))

func _pose_digits(suffix: String, curl: float, wrap: float = 0.0) -> void:
	for digit in ["index", "middle", "ring", "pinky", "thumb"]:
		var thumb: bool = digit == "thumb"
		for segment in range(1, 3 if thumb else 4):
			var data: Array = _bones.get("%s.%02d.%s" % [digit, segment, suffix], [])
			if data.is_empty():
				continue
			var rest: Quaternion = data[1]
			var angle: float = curl * (lerpf(0.43, 0.61, wrap) if thumb else [0.62, 0.78, 0.53][segment - 1])
			if not thumb:
				angle *= 1.0 + wrap * (0.16 if digit in ["ring", "pinky"] else 0.07)
			var opposition: float = curl * lerpf(0.19, 0.48, wrap) * (1.0 if suffix == "L" else -1.0) if thumb and segment == 1 else 0.0
			_skel.set_bone_pose_rotation(data[0], rest * Quaternion.from_euler(Vector3(-angle, opposition, 0.0)))

# --------------------------------------------------------------- holding items in the fist
## The fist, measured on each hand in palm lengths (wrist to the middle knuckle). A handle
## crosses the palm on a slant, from the root of the index finger down to the heel of the
## hand, and rests on the palm skin; so a knife in a fist points almost along the forearm.
const FIST_SLANT: float = 0.62
## The palm skin's depth below the hand bone and the digits' radii, used only when the hand
## mesh cannot be measured (_hand_skin).
const PALM_SKIN: float = 0.17
const FINGER_RADIUS: float = 0.115
const THUMB_RADIUS: float = 0.13
## How far each finger joint may close, in radians at full closure, and the thumb's tip joint.
const FINGER_REACH: Array[float] = [1.55, 1.7, 1.25]
const THUMB_CURL: float = 0.95

var _fists := {}
## Hand skins measured per character scene and side: see _hand_skin.
static var _hand_skins: Dictionary = {}

## One hand's fist in its bone space (skeleton units): the palm length, the palm point a
## handle rests on and the frame of a handle through the fist (x toward the thumb, z out of
## the back of the hand).
func _fist(suffix: String) -> Dictionary:
	if _fists.has(suffix):
		return _fists[suffix]
	var fist: Dictionary = {}
	var hand: int = rig_bone("hand." + suffix)
	var index: int = rig_bone("index.01." + suffix)
	var middle: int = rig_bone("middle.01." + suffix)
	var thumb: int = rig_bone("thumb.01." + suffix)
	if mini(mini(hand, index), mini(middle, thumb)) >= 0:
		var index_root: Vector3 = _skel.get_bone_rest(index).origin
		var middle_root: Vector3 = _skel.get_bone_rest(middle).origin
		var length: float = middle_root.length()
		var thumb_side: float = signf(_skel.get_bone_rest(thumb).origin.x)
		var along: Vector3 = Vector3(thumb_side * cos(FIST_SLANT), sin(FIST_SLANT), 0.0)
		var knuckles: Array = []
		for digit: String in ["index", "middle", "ring", "pinky"]:
			var knuckle: int = rig_bone("%s.01.%s" % [digit, suffix])
			if knuckle >= 0 and _skel.get_bone_rest(knuckle).origin.length() >= length * 0.5:
				knuckles.append(_skel.get_bone_rest(knuckle).origin)
		var skin: Dictionary = _hand_skin(suffix, hand, middle_root, length)
		fist = {
			"knuckles": knuckles,
			"length": length,
			"index": index_root,
			"middle": middle_root,
			"along": along,
			"frame": Basis(along, Vector3.BACK.cross(along), Vector3.BACK),
			"palm": skin.get("palm", length * PALM_SKIN),
			"radii": skin.get("radii", {}),
		}
	_fists[suffix] = fist
	return fist

## The real hand of the character mesh, in skeleton units: how deep the palm skin lies below
## the hand bone (the most raised skin under the middle of the palm), and the radius of each
## digit bone (the median distance of its skin from the bone's axis). A held item is laid on
## that skin and the fingers stop where their own skin meets it, so a chunky toy hand does
## not swallow what it holds. Measured once per character scene and side.
func _hand_skin(suffix: String, hand: int, middle_root: Vector3, length: float) -> Dictionary:
	var key: String = "%s:%s" % [_glb.scene_file_path if _glb else "", suffix]
	if _hand_skins.has(key):
		return _hand_skins[key]
	var digits: Dictionary = {}
	for digit: String in ["index", "middle", "ring", "pinky", "thumb"]:
		for segment: int in range(1, 4):
			var bone: int = rig_bone("%s.%02d.%s" % [digit, segment, suffix])
			if bone >= 0:
				digits[bone] = PackedFloat32Array()
	var palm: float = -1.0
	for node: Node in _skel.find_children("*", "MeshInstance3D", true, false):
		var shown: MeshInstance3D = node as MeshInstance3D
		if not shown.skin or not shown.mesh:
			continue
		var binds: Dictionary = {}
		for bind: int in shown.skin.get_bind_count():
			var bone: int = shown.skin.get_bind_bone(bind)
			binds[bind] = bone if bone >= 0 else _skel.find_bone(shown.skin.get_bind_name(bind))
		for surface: int in shown.mesh.get_surface_count():
			var arrays: Array = shown.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			if bones.is_empty() or points.is_empty():
				continue
			var per: int = bones.size() / points.size()
			for vertex: int in points.size():
				# The bone that carries most of the vertex, when it carries most of it.
				var bind: int = -1
				var weight: float = 0.6
				for k: int in per:
					if weights[vertex * per + k] > weight:
						weight = weights[vertex * per + k]
						bind = bones[vertex * per + k]
				var bone: int = binds.get(bind, -1)
				if bone != hand and not digits.has(bone):
					continue
				var local: Vector3 = shown.skin.get_bind_pose(bind) * points[vertex]
				if bone == hand:
					if absf(local.x - middle_root.x) < length * 0.3 and local.y > length * 0.35 and local.y < length * 0.85:
						palm = maxf(palm, -local.z)
				else:
					(digits[bone] as PackedFloat32Array).append(Vector2(local.x, local.z).length())
	var radii: Dictionary = {}
	for bone: int in digits:
		var spread: PackedFloat32Array = digits[bone]
		if spread.size() >= 8:
			spread.sort()
			radii[bone] = spread[spread.size() / 2]
	var measured: Dictionary = {"radii": radii}
	if palm > 0.0:
		measured["palm"] = palm
	_hand_skins[key] = measured
	return measured

## The radius of a digit in world units: its bones' measured skin, or `fallback` palm lengths.
func _digit_radius(fist: Dictionary, chain: Array, fallback: float) -> float:
	var radii: Dictionary = fist["radii"]
	var sum: float = 0.0
	var count: int = 0
	for joint: Dictionary in chain:
		if radii.has(joint["bone"]):
			sum += float(radii[joint["bone"]])
			count += 1
	var radius: float = sum / count if count > 0 else fallback * float(fist["length"])
	return radius * _skel.global_basis.get_scale().x

## The point of the palm laid on the held part, in hand space: on the line the part runs along
## through the fist, under the middle finger, `hold.seat` palm lengths from the wrist.
static func _fist_palm(fist: Dictionary, hold: HandHold) -> Vector3:
	var length: float = fist["length"]
	var index_root: Vector3 = fist["index"]
	var along: Vector3 = fist["along"]
	var root: Vector3 = Vector3(index_root.x, length * hold.seat, -float(fist["palm"]))
	return root - along * ((index_root.x - (fist["middle"] as Vector3).x) / along.x)

## Hold one hand on an item: slide it where the arm reaches, lay the fist on the hold, then
## close every finger joint on the item. Returns the finger capsules [from, to, radius] in
## world space, which a second hand closes over instead of passing through.
func _pose_hold(suffix: String, side: int, hold: HandHold, weight: float, obstacles: Array, elbow_delta: float, shaft_grip: bool, support_load: bool) -> Array:
	if _fist(suffix).is_empty() or mini(rig_bone("upper_arm." + suffix), rig_bone("forearm." + suffix)) < 0:
		return []
	_skel.force_update_all_bone_transforms()
	var reached: HandHold = _reachable_hold(suffix, hold, obstacles)
	var elbow_axis := Vector3.ZERO
	if elbow_delta > 0.0 and shaft_grip:
		var choice: Array = _shaft_hand_pose(suffix, side, reached, obstacles, elbow_delta)
		reached = choice[0]
		elbow_axis = choice[1]
	_reach_wrist(suffix, side, _hold_wrist(suffix, reached, obstacles), weight, elbow_delta, elbow_axis, support_load)
	return _close_hand(suffix, reached, weight, obstacles)

## Choose both the palm's place around a shaft and the elbow that supports it.
func _shaft_hand_pose(suffix: String, side: int, hold: HandHold, obstacles: Array, delta: float) -> Array:
	var shoulder: Vector3 = _skel.get_bone_global_pose(rig_bone("upper_arm." + suffix)).origin
	var elbow: Vector3 = _skel.get_bone_global_pose(rig_bone("forearm." + suffix)).origin
	var hand: Vector3 = _skel.get_bone_global_pose(rig_bone("hand." + suffix)).origin
	var upper: float = shoulder.distance_to(elbow)
	var lower: float = elbow.distance_to(hand)
	if minf(upper, lower) < 0.003:
		return [hold, Vector3.ZERO]
	var to_skeleton: Transform3D = _skel.global_transform.affine_inverse()
	var to_model: Transform3D = global_transform.affine_inverse() * _skel.global_transform
	var elbow_pole: Vector3 = to_skeleton.basis * (global_basis * Vector3(side * 0.72, -1.0, 0.12))
	var into_handle: Basis = hold.space.basis.inverse() * global_basis
	var previous: Vector3 = (into_handle * (_handle_palm_axes.get(side, Vector3.ZERO) as Vector3)).slide(hold.thumb).normalized()
	var last_elbow: Vector3 = _elbow_axes.get(side, Vector3.ZERO)
	var candidate: HandHold = hold.slid(0.0)
	var best_back: Vector3 = hold.back
	var best_axis := Vector3.ZERO
	var best_score: float = -INF
	var continuing: bool = not previous.is_zero_approx()
	var palm_step: float = delta * 16.0
	var samples: Array[float] = [0.0, PI / 6.0, -PI / 6.0, PI / 3.0, -PI / 3.0, PI / 2.0, -PI / 2.0, 2.0 * PI / 3.0, -2.0 * PI / 3.0, 5.0 * PI / 6.0, -5.0 * PI / 6.0, PI]
	if continuing:
		samples.append_array([-palm_step, -palm_step * 0.5, palm_step * 0.5, palm_step])
	for sample: float in samples:
		candidate.back = (previous if continuing else hold.back).rotated(hold.thumb, sample)
		var wrist: Transform3D = to_skeleton * _hold_wrist(suffix, candidate, obstacles)
		var reach: Array = _arm_circle(shoulder, wrist.origin, upper, lower)
		if reach.is_empty():
			continue
		var direction: Vector3 = reach[0]
		var end: Vector3 = reach[1]
		var center: Vector3 = reach[2]
		var radius: float = reach[3]
		var hand_axis: Vector3 = wrist.basis.y.normalized()
		var axis: Vector3 = elbow_pole.slide(direction).normalized()
		var old: Vector3 = last_elbow.slide(direction).normalized()
		if axis.is_zero_approx():
			axis = old
		axis = _clear_elbow_axis(center, direction, axis, radius, end, shoulder, true)
		var joint: Vector3 = center + axis * radius
		var alignment: float = (end - joint).normalized().dot(hand_axis)
		var score: float = alignment - 2.0 * maxf(0.0, 0.38 - alignment) - 5.0 * end.distance_to(wrist.origin)
		score += 0.72 * axis.dot(old) + 0.90 * candidate.back.dot(previous)
		var elbow_height: float = (to_model * joint).y
		var ceiling: float = minf((to_model * shoulder).y - 0.025, (to_model * end).y + 0.07)
		score -= 24.0 * maxf(0.0, elbow_height - ceiling)
		var clearance: float = _torso_segment_clearance(to_model * joint, to_model * end)
		score -= 5.0 * maxf(0.0, 1.0 - clearance)
		if score > best_score:
			best_score = score
			best_back = candidate.back
			best_axis = axis
	candidate.back = best_back
	_handle_palm_axes[side] = into_handle.inverse() * best_back
	return [candidate, best_axis]

## Where the wrist goes for a hold, in world space: the fist frame laid on the hold's frame,
## the palm on the first surface met coming in from the back of the hand.
func _hold_wrist(suffix: String, hold: HandHold, obstacles: Array) -> Transform3D:
	var fist: Dictionary = _fist(suffix)
	if fist.is_empty():
		return Transform3D(Basis.IDENTITY, hold.space * hold.origin)
	var turn: Basis = hold.frame() * (fist["frame"] as Basis).transposed()
	var palm: Vector3 = _fist_palm(fist, hold)
	var scale: float = _skel.global_basis.get_scale().x
	var wrist: Transform3D = Transform3D(turn, _palm_point(hold, obstacles) - turn * palm * scale)
	return wrist

func _palm_point(hold: HandHold, obstacles: Array) -> Vector3:
	var back: Vector3 = (hold.space.basis * hold.back).normalized()
	var start: Vector3 = hold.space * hold.origin + back * 0.16
	var travelled: float = 0.0
	while travelled <= 0.26:
		var point: Vector3 = start - back * travelled
		var gap: float = minf(hold.gap(point), _obstacle_gap(point, obstacles))
		if gap <= 0.002:
			return point
		travelled += clampf(gap * 0.8, 0.0015, 0.012)
	return hold.space * hold.origin

static func _obstacle_gap(point: Vector3, capsules: Array) -> float:
	var nearest: float = GripField.FAR
	for capsule: Array in capsules:
		var from: Vector3 = capsule[0]
		var span: Vector3 = (capsule[1] as Vector3) - from
		var t: float = clampf((point - from).dot(span) / maxf(span.length_squared(), 0.0000001), 0.0, 1.0)
		nearest = minf(nearest, point.distance_to(from + span * t) - float(capsule[2]))
	return nearest

func _arm_reach(suffix: String) -> Array:
	var shoulder: Vector3 = _skel.to_global(_skel.get_bone_global_pose(rig_bone("upper_arm." + suffix)).origin)
	var elbow: Vector3 = _skel.to_global(_skel.get_bone_global_pose(rig_bone("forearm." + suffix)).origin)
	var wrist: Vector3 = _skel.to_global(_skel.get_bone_global_pose(rig_bone("hand." + suffix)).origin)
	return [shoulder, (shoulder.distance_to(elbow) + elbow.distance_to(wrist)) * 0.97]

## A hold that may slide (a support hand along a fore-end or handle) stops at the first point
## the arm reaches.
func _reachable_hold(suffix: String, hold: HandHold, obstacles: Array) -> HandHold:
	if hold.slide_to.is_equal_approx(hold.origin):
		return hold
	var reach: Array = _arm_reach(suffix)
	var shoulder: Vector3 = reach[0]
	var budget: float = reach[1]
	if shoulder.distance_to(_hold_wrist(suffix, hold, obstacles).origin) <= budget:
		return hold
	var low: float = 0.0
	var high: float = 1.0
	for step: int in 8:
		var middle: float = (low + high) * 0.5
		if shoulder.distance_to(_hold_wrist(suffix, hold.slid(middle), obstacles).origin) <= budget:
			high = middle
		else:
			low = middle
	return hold.slid(high)

## Bring the wrist to `wrist` (world). The elbow goes where the forearm runs on into the hand,
## so the wrist stays nearly straight, leaning down and out like a resting arm; the forearm
## then rolls with the hand, as a real forearm does, and the wrist only bends.
func _reach_wrist(suffix: String, side: int, wrist: Transform3D, weight: float, elbow_delta: float, planned_elbow: Vector3, support_load: bool = false) -> void:
	var upper: int = rig_bone("upper_arm." + suffix)
	var lower: int = rig_bone("forearm." + suffix)
	var hand: int = rig_bone("hand." + suffix)
	var to_skeleton: Transform3D = _skel.global_transform.affine_inverse()
	var turn: Basis = _skel.global_basis.orthonormalized().inverse()
	var shoulder: Transform3D = _skel.get_bone_global_pose(upper)
	var elbow: Transform3D = _skel.get_bone_global_pose(lower)
	var palm: Transform3D = _skel.get_bone_global_pose(hand)
	var upper_length: float = shoulder.origin.distance_to(elbow.origin)
	var lower_length: float = elbow.origin.distance_to(palm.origin)
	if minf(upper_length, lower_length) < 0.001:
		return
	var goal: Vector3 = to_skeleton * wrist.origin
	var hand_basis: Basis = turn * wrist.basis
	if support_load:
		var ratio: float = _extend_support_arm(lower, hand, upper_length + lower_length, shoulder.origin.distance_to(goal))
		elbow = _skel.get_bone_global_pose(lower)
		palm = _skel.get_bone_global_pose(hand)
		upper_length *= ratio
		lower_length *= ratio
	var reach: Array = _arm_circle(shoulder.origin, goal, upper_length, lower_length)
	if reach.is_empty():
		return
	var direction: Vector3 = reach[0]
	var end: Vector3 = reach[1]
	var elbow_center: Vector3 = reach[2]
	var bend_radius: float = reach[3]
	var resting: Vector3 = (turn * (global_basis * Vector3(side * 0.56, -1.0, 0.18))).normalized()
	var in_line: Vector3 = (end - hand_basis.y * lower_length - shoulder.origin).normalized()
	var across: Vector3 = resting * 0.45 + in_line * 0.55
	var axis: Vector3 = (across - direction * across.dot(direction)).normalized()
	var resting_axis: Vector3 = resting.slide(direction).normalized()
	var steady_elbows: bool = elbow_delta > 0.0
	if axis.is_zero_approx():
		axis = resting_axis
	elif steady_elbows and not resting_axis.is_zero_approx():
		var bend_turn: float = resting_axis.signed_angle_to(axis, direction)
		axis = resting_axis.rotated(direction, _limited_arm_roll(bend_turn, deg_to_rad(36.0)))
	axis = _relaxed_elbow(suffix, side, axis, direction, elbow_center, bend_radius, end, hand_basis)
	if not planned_elbow.is_zero_approx():
		axis = _relaxed_elbow(suffix, side, planned_elbow, direction, elbow_center, bend_radius, end, hand_basis)
	elif steady_elbows:
		var last_axis: Vector3 = _elbow_axes.get(side, axis)
		last_axis = last_axis.slide(direction).normalized()
		if not last_axis.is_zero_approx() and not axis.is_zero_approx():
			var change: float = last_axis.signed_angle_to(axis, direction)
			var max_step: float = elbow_delta * TAU
			axis = last_axis.rotated(direction, clampf(change, -max_step, max_step))
	if steady_elbows:
		axis = _clear_elbow_axis(elbow_center, direction, axis, bend_radius, end, shoulder.origin, not planned_elbow.is_zero_approx())
		_elbow_axes[side] = axis
	var joint: Vector3 = elbow_center + axis * bend_radius
	var upper_from: Vector3 = (elbow.origin - shoulder.origin).normalized()
	var upper_to: Vector3 = (joint - shoulder.origin).normalized()
	_aim_bone(upper, shoulder.basis, upper_from, upper_to, weight)
	_skel.force_update_all_bone_transforms()
	var posed_lower: Transform3D = _skel.get_bone_global_pose(lower)
	var rest: Quaternion = _skel.get_bone_rest(hand).basis.get_rotation_quaternion()
	_aim_bone(lower, posed_lower.basis, _skel.get_bone_global_pose(hand).origin - posed_lower.origin, end - posed_lower.origin, weight)
	_skel.force_update_all_bone_transforms()
	var forearm: Basis = _skel.get_bone_global_pose(lower).basis.orthonormalized()
	var relative: Quaternion = (rest.inverse() * (forearm.inverse() * hand_basis).get_rotation_quaternion()).normalized()
	var twist: float = wrapf(2.0 * atan2(relative.y, relative.w), -PI, PI)
	var forearm_roll: float = _limited_arm_roll(twist, deg_to_rad(85.0)) if steady_elbows else twist
	var roll_axis: Vector3 = Vector3.UP
	if steady_elbows:
		var previous_roll: float = _forearm_rolls.get(side, forearm_roll)
		forearm_roll = move_toward(previous_roll, forearm_roll, elbow_delta * TAU)
		_forearm_rolls[side] = forearm_roll
		# Roll about the actual forearm, so smoothing the twist never moves the wrist.
		var arm_span: Vector3 = _skel.get_bone_global_pose(hand).origin - _skel.get_bone_global_pose(lower).origin
		roll_axis = (forearm.inverse() * arm_span).normalized()
	_set_bone_basis(lower, forearm * Basis(roll_axis, forearm_roll), weight)
	_skel.force_update_all_bone_transforms()
	_set_bone_basis(hand, _wrist_within_limits(suffix, hand_basis), weight)

static func _arm_circle(shoulder: Vector3, wrist: Vector3, upper: float, lower: float) -> Array:
	var toward: Vector3 = wrist - shoulder
	if toward.is_zero_approx():
		return []
	var direction: Vector3 = toward.normalized()
	var distance: float = clampf(toward.length(), absf(upper - lower) + 0.002, upper + lower - 0.002)
	var projection: float = (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var radius: float = sqrt(maxf(0.0, upper * upper - projection * projection))
	return [direction, shoulder + direction * distance, shoulder + direction * projection, radius]

static func _limited_arm_roll(angle: float, limit: float) -> float:
	# Both sides of the signed angle wrap converge to the same pose at 180 degrees.
	return clampf(angle, -limit, limit) * (1.0 - smoothstep(deg_to_rad(120.0), PI, absf(angle)))

## Search the circle of valid elbow positions so the wrist stays put and both bones keep
## their length. Start from the previous bend to stay on the same side of the body.
func _clear_elbow_axis(center: Vector3, direction: Vector3, axis: Vector3, radius: float, wrist: Vector3, shoulder: Vector3, elbows_low: bool) -> Vector3:
	var model_space: Transform3D = global_transform.affine_inverse() * _skel.global_transform
	var wrist_at: Vector3 = model_space * wrist
	var shoulder_at: Vector3 = model_space * shoulder
	var ceiling: float = minf(shoulder_at.y - 0.025, wrist_at.y + 0.07) if elbows_low else INF
	var start: Vector3 = model_space * (center + axis * radius)
	if radius < 0.001 or axis.is_zero_approx():
		return axis
	var start_clearance: float = _arm_torso_clearance(shoulder_at, start, wrist_at)
	if start_clearance >= 1.0 and start.y <= ceiling:
		return axis
	var fallback: Vector3 = axis
	var fallback_cost: float = _elbow_fallback_cost(start, wrist_at, ceiling, start_clearance)
	var step: float = PI / 12.0
	for index: int in range(1, 13):
		for turn_sign: float in [1.0, -1.0]:
			var far_angle: float = index * step
			var candidate: Vector3 = axis.rotated(direction, far_angle * turn_sign)
			var point: Vector3 = model_space * (center + candidate * radius)
			var clearance: float = _arm_torso_clearance(shoulder_at, point, wrist_at)
			var cost: float = _elbow_fallback_cost(point, wrist_at, ceiling, clearance)
			if cost < fallback_cost:
				fallback = candidate
				fallback_cost = cost
			if clearance < 1.0 or point.y > ceiling:
				continue
			var near_angle: float = far_angle - step
			for refinement: int in 5:
				var middle: float = (near_angle + far_angle) * 0.5
				var test: Vector3 = axis.rotated(direction, middle * turn_sign)
				var test_point: Vector3 = model_space * (center + test * radius)
				if test_point.y <= ceiling and _arm_clears_torso(shoulder_at, test_point, wrist_at):
					far_angle = middle
				else:
					near_angle = middle
			return axis.rotated(direction, far_angle * turn_sign)
	return fallback

func _elbow_fallback_cost(elbow: Vector3, wrist: Vector3, ceiling: float, arm_clearance: float) -> float:
	var forearm_clearance: float = _torso_segment_clearance(elbow, wrist)
	return maxf(0.0, elbow.y - ceiling) * 8.0 + maxf(0.0, 1.0 - forearm_clearance) * 2.0 + maxf(0.0, 1.0 - arm_clearance)

func _arm_clears_torso(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> bool:
	return _arm_torso_clearance(shoulder, elbow, wrist) >= 1.0

func _arm_torso_clearance(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> float:
	# The upper sleeve starts at the shoulder seam. Test the part beyond that seam.
	return minf(_torso_segment_clearance(elbow, wrist), _torso_segment_clearance(shoulder.lerp(elbow, 0.68), elbow))

## Squared distance from the torso axis in units of the padded torso radii.
func _torso_segment_clearance(elbow: Vector3, wrist: Vector3) -> float:
	var bounds: Vector4 = torso_bounds()
	var span: Vector3 = wrist - elbow
	var first: float = 0.0
	var last: float = 1.0
	if absf(span.y) > 0.0001:
		var a: float = (bounds.z - elbow.y) / span.y
		var b: float = (bounds.w - elbow.y) / span.y
		first = maxf(first, minf(a, b))
		last = minf(last, maxf(a, b))
		if first > last:
			return INF
	elif elbow.y < bounds.z or elbow.y > bounds.w:
		return INF
	var radii := Vector2(bounds.x, bounds.y) + Vector2.ONE * 0.035
	var start: Vector2 = Vector2(elbow.x, elbow.z) / radii
	var travel: Vector2 = Vector2(span.x, span.z) / radii
	var nearest: float = clampf(-start.dot(travel) / maxf(travel.length_squared(), 0.000001), first, last)
	return (start + travel * nearest).length_squared()

## The joints of one digit from its root: bone index, rest origin and rotation, and the
## length of the segment it moves.
func _digit_chain(digit: String, suffix: String, count: int) -> Array:
	var chain: Array = []
	for segment: int in range(1, count + 1):
		var bone: int = rig_bone("%s.%02d.%s" % [digit, segment, suffix])
		if bone < 0:
			return []
		var rest: Transform3D = _skel.get_bone_rest(bone)
		chain.append({"bone": bone, "origin": rest.origin, "rotation": rest.basis.get_rotation_quaternion(), "length": 0.0})
	for segment: int in count:
		var next: float = (chain[segment + 1]["origin"] as Vector3).length() if segment + 1 < count else float(chain[segment - 1]["length"]) * 0.85
		chain[segment]["length"] = next
	return chain

func _digit_segments(palm: Transform3D, chain: Array, rotations: Array, radius: float) -> Array:
	var at: Transform3D = palm
	var segments: Array = []
	for joint: int in chain.size():
		at = at * Transform3D(Basis(rotations[joint] as Quaternion), chain[joint]["origin"])
		segments.append([at.origin, at * Vector3(0.0, float(chain[joint]["length"]), 0.0), radius])
	return segments

## The first segment from `start` on that touches the item or an obstacle, or -1.
func _touching(segments: Array, start: int, hold: HandHold, obstacles: Array) -> int:
	for joint: int in range(start, segments.size()):
		var segment: Array = segments[joint]
		for along: float in [0.35, 0.7, 1.0]:
			var point: Vector3 = (segment[0] as Vector3).lerp(segment[1], along)
			if minf(hold.gap(point), _obstacle_gap(point, obstacles)) < float(segment[2]):
				return joint
	return -1

static func _curled(chain: Array, angles: PackedFloat32Array) -> Array:
	var rotations: Array = []
	for joint: int in chain.size():
		rotations.append((chain[joint]["rotation"] as Quaternion) * Quaternion(Vector3.RIGHT, -angles[joint]))
	return rotations

## Close a finger the way a hand closes on a shape: all joints together until a segment
## meets the item, then the joints past it go on until they meet it too or are fully bent.
func _close_finger(palm: Transform3D, chain: Array, hold: HandHold, obstacles: Array, radius: float) -> PackedFloat32Array:
	var angles: PackedFloat32Array = PackedFloat32Array()
	angles.resize(chain.size())
	var start: int = 0
	while start < chain.size():
		var from: PackedFloat32Array = angles.duplicate()
		var to: PackedFloat32Array = angles.duplicate()
		for joint: int in range(start, chain.size()):
			to[joint] = FINGER_REACH[joint] * hold.closure
		if _touching(_digit_segments(palm, chain, _curled(chain, to), radius), start, hold, obstacles) < 0:
			return to
		var blocked: int = _touching(_digit_segments(palm, chain, _curled(chain, from), radius), start, hold, obstacles)
		if blocked < 0:
			var low: float = 0.0
			var high: float = 1.0
			for step: int in 7:
				var middle: float = (low + high) * 0.5
				if _touching(_digit_segments(palm, chain, _curled(chain, _between(from, to, middle)), radius), start, hold, obstacles) >= 0:
					high = middle
				else:
					low = middle
			angles = _between(from, to, low)
			blocked = maxi(start, _touching(_digit_segments(palm, chain, _curled(chain, _between(from, to, high)), radius), start, hold, obstacles))
		start = blocked + 1
	return angles

static func _between(from: PackedFloat32Array, to: PackedFloat32Array, t: float) -> PackedFloat32Array:
	var mixed: PackedFloat32Array = from.duplicate()
	for joint: int in mixed.size():
		mixed[joint] = lerpf(from[joint], to[joint], t)
	return mixed

## Close the fingers on the hold, then bring the thumb across from the other side of the
## item over the closed fingers until it meets them or the item.
func _close_hand(suffix: String, hold: HandHold, weight: float, obstacles: Array) -> Array:
	var fist: Dictionary = _fist(suffix)
	_skel.force_update_all_bone_transforms()
	var palm: Transform3D = _skel.global_transform * _skel.get_bone_global_pose(rig_bone("hand." + suffix))
	var scale: float = _skel.global_basis.get_scale().x
	var length: float = fist["length"]
	var capsules: Array = []
	for digit: String in ["index", "middle", "ring", "pinky"]:
		var chain: Array = _digit_chain(digit, suffix, 3)
		# A stub that never left the palm (the hands have four digits) holds nothing.
		if chain.is_empty() or (chain[0]["origin"] as Vector3).length() < length * 0.5:
			continue
		var radius: float = _digit_radius(fist, chain, FINGER_RADIUS)
		var rotations: Array = _curled(chain, _close_finger(palm, chain, hold, obstacles, radius))
		capsules.append_array(_digit_segments(palm, chain, rotations, radius))
		_apply_digit(chain, rotations, weight)
	var thumb: Array = _digit_chain("thumb", suffix, 2)
	if thumb.size() < 2:
		return capsules
	var radius: float = _digit_radius(fist, thumb, THUMB_RADIUS)
	var finger: float = capsules[0][2] if not capsules.is_empty() else FINGER_RADIUS * length * scale
	var frame: Basis = hold.frame()
	var palm_at: Vector3 = palm * _fist_palm(fist, hold)
	# Across the item from the palm, laid over the fingers toward the index side.
	var through: float = 0.004
	while through < 0.16 and hold.gap(palm_at - frame.z * through) <= 0.0:
		through += 0.003
	var target: Vector3 = palm_at - frame.z * (through + finger * 2.0) + frame.x * length * scale * 0.3
	# Over the middle joints of the first two closed fingers, as a fist locks round a handle.
	if capsules.size() >= 5:
		target = ((capsules[1][0] as Vector3) + (capsules[1][1] as Vector3) + (capsules[4][0] as Vector3) + (capsules[4][1] as Vector3)) * 0.25
	var root_rotation: Quaternion = thumb[0]["rotation"]
	var toward: Vector3 = (palm.affine_inverse() * target - (thumb[0]["origin"] as Vector3)).normalized()
	var opposed: Quaternion = Quaternion((Basis(root_rotation) * Vector3.UP).normalized(), toward) * root_rotation
	# Only the tip stops the thumb: its root sits beside the index knuckle from the start.
	var blockers: Array = obstacles + capsules
	var closing: float = 1.0
	if _touching(_digit_segments(palm, thumb, _thumb_rotations(thumb, opposed, 1.0, hold.closure), radius), 1, hold, blockers) >= 0:
		var low: float = 0.0
		var high: float = 1.0
		for step: int in 7:
			var middle: float = (low + high) * 0.5
			if _touching(_digit_segments(palm, thumb, _thumb_rotations(thumb, opposed, middle, hold.closure), radius), 1, hold, blockers) >= 0:
				high = middle
			else:
				low = middle
		closing = low
	var rotations: Array = _thumb_rotations(thumb, opposed, closing, hold.closure)
	capsules.append_array(_digit_segments(palm, thumb, rotations, radius))
	_apply_digit(thumb, rotations, weight)
	return capsules

static func _thumb_rotations(thumb: Array, opposed: Quaternion, t: float, closure: float) -> Array:
	return [(thumb[0]["rotation"] as Quaternion).slerp(opposed, t), (thumb[1]["rotation"] as Quaternion) * Quaternion(Vector3.RIGHT, -t * THUMB_CURL * closure)]

func _apply_digit(chain: Array, rotations: Array, weight: float) -> void:
	for joint: int in chain.size():
		var bone: int = chain[joint]["bone"]
		_skel.set_bone_pose_rotation(bone, _skel.get_bone_pose_rotation(bone).slerp(rotations[joint], weight))
