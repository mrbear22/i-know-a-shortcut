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
var _phase := 0.0
var _blink := 2.0
var _tumble := 0.0
var _land := 0.0
var _prev_anim := 0
var _lie := 0.0
var _squash := 0.0
var _grip_blend := {}
var _grip_points := {}

func _init(p_look := {}) -> void:
	look = CosmeticDB.sanitize(p_look)
	_build()

func set_look(p_look: Dictionary) -> void:
	var nl := CosmeticDB.sanitize(p_look)
	if nl == look:
		return
	look = nl
	if _glb and _glb.get_meta("path", "") == _glb_path():
		_apply_wardrobe()
		return
	_glb = null
	_skel = null
	_bones.clear()
	for c in get_children():
		c.queue_free()
	eyes.clear()
	_build()

func _p(parent: Node3D, mesh: Mesh, col: Color, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	return MK.part(parent, mesh, col, pos, rot, scl, "toy")

# ------------------------------------------------------------------ rigged character (GLB)
## assets/characters/explorer.glb: clean T-pose body + every wardrobe piece as its own mesh, one
## skeleton (tools/blender/base_body.py + clothes.py). We show/tint pieces from the look and drive
## the bones from the same invisible pivots the procedural animation code moves.
const GLB := "res://assets/characters/man1.glb"
const BODY_SCALE := 1.18        # generated bodies read too small next to the jungle props
const GLB_YAW := PI             # Blender front (-Y) exports to +Z; the game faces -Z
const HAT_MESH := {"pith": "Hat_pith", "pith_goggles": "Hat_pith", "ranger": "Hat_ranger", "bucket": "Hat_bucket", "navy": "Hat_navy", "cap": "Hat_cap"}
var _skel: Skeleton3D = null
var _glb: Node3D = null
var _bones := {}                 # name -> [idx, rest local quat, model-space rest basis]
const GROUNDED := [A.IDLE, A.WALK, A.RUN, A.CARRY, A.CROUCH, A.AIM, A.WAVE, A.PUNCH, A.PANIC]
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
	return ResourceLoader.exists(GLB)

func _glb_path() -> String:
	var p: String = CosmeticDB.get_def("body", look.get("body", "")).get("glb", GLB)
	return p if Content.has_model(p) else GLB

var _eye_y := 1.3

func _build_glb() -> void:
	var path := _glb_path()
	_glb = Content.model(path).instantiate()
	_glb.set_meta("path", path)
	_glb.rotation.y = GLB_YAW
	_glb.scale = Vector3.ONE * BODY_SCALE
	add_child(_glb)
	var sk := _glb.find_children("*", "Skeleton3D", true, false)
	_skel = sk[0] if sk.size() > 0 else null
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
	for i in _skel.get_bone_count():
		var g := _skel.get_bone_global_rest(i)
		_bones[_skel.get_bone_name(i)] = [i, _skel.get_bone_rest(i).basis.get_rotation_quaternion(), (ib * g.basis).orthonormalized(), (_glb.transform * g).origin]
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
		_eye_y = (neck_y + (maxf(top, neck_y + 0.3) - neck_y) * 0.2) * BODY_SCALE
	var hb := _skel.find_bone("hand." + _right)
	if hb >= 0:
		var att := BoneAttachment3D.new()
		att.bone_idx = hb
		_skel.add_child(att)
		hand_r = MK.pivot(att, Vector3(0, 0, 0), "Hand")

## Where held cameras sit while filming (chest for sculpted toys, face otherwise), model space.
func aim_anchor() -> Vector3:
	if fused:
		return Vector3(0.0, 0.95, -0.5)
	return Vector3(0.0, _eye_y if _glb else 1.5, -0.42)

func _mesh(name: String) -> MeshInstance3D:
	var n := _glb.find_child(name, true, false)
	return n as MeshInstance3D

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
	var hat_mesh: String = HAT_MESH.get(hat["style"], "Hat_pith")
	for h in ["Hat_pith", "Hat_ranger", "Hat_bucket", "Hat_navy", "Hat_cap"]:
		var selected: bool = h == hat_mesh and hat["style"] != "none"
		_show(h, selected)
		_show(h + "_buckle", selected)
	_show("Hat_cap_visor", hat["style"] == "cap")
	_show("Hat_cap_logo", hat["style"] == "cap")
	_show("Hat_goggles", hat["style"] == "pith_goggles")
	_show("Hat_goggles_bridge", hat["style"] == "pith_goggles")
	var style: String = look["shirt"]
	var jacket := style in ["raincoat", "hoodie"]
	_show("Bandana", true, band["color"])
	_show("Bandana_flap", true, band["color"])
	_show("Bandana_pattern", look["bandana"] in ["red", "blue", "green"], band["dots"])
	_show("Bandana_checks", look["bandana"] == "orange")
	_show("Bandana_skull", look["bandana"] == "skull")
	_show("Shirt", not jacket, shirt["color"])
	_show("Shirt_long", jacket, shirt["color"])
	_show("Shirt_collar", not jacket and style != "yellow", shirt["color"].darkened(0.10))
	_show("Shirt_cuffs", not jacket, shirt["color"].darkened(0.10))
	_show("Shirt_placket", not jacket and style != "yellow", shirt["color"].darkened(0.12))
	_show("Jacket_cuffs", jacket, shirt["trim"])
	_show("Explorer_under_uniform", false)
	_show("Explorer_under_long_sleeves", not jacket)
	_show("Hip_pouches", style in ["khaki", "vest"])
	_show("Jacket_hood", jacket, shirt["color"])
	_show("Jacket_zip", jacket, shirt["trim"])
	_show("Shirt_details", style in ["khaki", "vest", "yellow"], shirt["color"])
	_show("Shirt_flowers", style == "hawaii")
	_show("Vest", shirt["vest"], shirt["trim"])
	_show("Vest_details", shirt["vest"], shirt["trim"])
	_show("Vest_binding_L", shirt["vest"])
	_show("Vest_binding_R", shirt["vest"])
	_show("Shorts", pants["shorts"], pants["color"])
	_show("Pants", not pants["shorts"], pants["color"])
	_show("Pants_cargo_pockets", look["pants"] == "khaki_cargo", pants["color"])
	_show("Boots", true, pants["boots"])
	_show("Boot_soles", true)
	_show("Shoe_laces", look["pants"] == "navy_boots")
	_show("Belt", true)
	_show("Belt_buckle", true)
	_show("Glasses_round", gl["style"] == "round", gl.get("color", Color.BLACK))
	_show("Glasses_round_bridge", gl["style"] == "round")
	_show("Glasses_sun", gl["style"] == "sun")
	_show("Glasses_sun_bridge", gl["style"] == "sun")
	_show("Body", true, skin, 0)
	# generated base (textured): calm the saturated skin a touch under the jungle grading
	for base in _glb.find_children("*", "MeshInstance3D", true, false):
		if not base.mesh or not String(base.name) in ["Explorer", "Explorer_under_long_sleeves"]:
			continue
		for i in base.mesh.get_surface_count():
			var mat: Material = base.mesh.surface_get_material(i)
			if mat is StandardMaterial3D:
				var mm: StandardMaterial3D = mat.duplicate()
				# baked textures read too dark under ACES
				mm.albedo_color = Color(1.16, 1.10, 1.05)
				# the generator bakes a metallic map: skin must be dielectric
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
		tr = Vector3(clampf(tr.x, -0.18, 0.18), 0.0, clampf(tr.z, -0.08, 0.08))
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
		var hip_index := _skel.find_bone("thigh." + leg[0])
		var knee_index := _skel.find_bone("shin." + leg[0])
		var ankle_index := _skel.find_bone("foot." + leg[0])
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
	if has_glb():
		_build_glb()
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
func animate(anim: int, a0: float, a1: float, dt: float, holding := false) -> void:
	_blink -= dt
	var blink_s := 1.0
	if _blink < 0.0:
		blink_s = 0.1
		if _blink < -0.12:
			_blink = randf_range(2.0, 5.0)
	for e in eyes:
		e.scale.y = lerpf(e.scale.y, blink_s, 0.6)
	if _prev_anim == A.AIR and anim != A.AIR:
		_land = 1.0
	_prev_anim = anim
	_land = maxf(0.0, _land - dt * 4.0)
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
			_phase += dt * (7.0 + sp * 1.7)
			swing = sin(_phase) * (1.0 if run else 0.7)
			bob = absf(sin(_phase)) * (0.08 if run else 0.045)
			lean = 0.25 if run else 0.05
			waddle = sin(_phase) * (0.08 if run else 0.06)
			leg_l_r = swing
			leg_r_r = -swing
			arm_l_r = Vector3(-swing * 1.1, 0, -0.25)
			arm_r_r = Vector3(swing * 1.1, 0, 0.25)
			elbow = 1.35 if run else 0.55
			# the leg that swings forward folds at the knee
			knee_l = (0.3 if run else 0.12) + maxf(0.0, -cos(_phase)) * (1.4 if run else 0.8)
			knee_r = (0.3 if run else 0.12) + maxf(0.0, cos(_phase)) * (1.4 if run else 0.8)
		A.IDLE:
			_phase += dt * 2.0
			bob = sin(_phase) * 0.01
			arm_l_r = Vector3(0, 0, -0.16 + sin(_phase) * 0.03)
			arm_r_r = Vector3(0, 0, 0.16 - sin(_phase) * 0.03)
		A.CROUCH:
			_phase += dt * (2.0 + sp * 2.5)
			hip_y = HIP_Y - 0.16
			lean = 0.3
			var step := sin(_phase) * 0.25 * minf(sp, 1.0)
			leg_l_r = -1.0 + step
			leg_r_r = -1.0 - step
			knee_l = 1.75 + maxf(0.0, -cos(_phase)) * 0.3 * minf(sp, 1.0)
			knee_r = 1.75 + maxf(0.0, cos(_phase)) * 0.3 * minf(sp, 1.0)
			elbow = 0.9
			arm_l_r = Vector3(-0.4, 0, -0.1)
			arm_r_r = Vector3(-0.4, 0, 0.1)
		A.AIR:
			leg_l_r = 0.4
			leg_r_r = -0.7
			knee_l = 0.9
			knee_r = 1.1
			elbow = 0.4
			arm_l_r = Vector3(0, 0, -2.2)
			arm_r_r = Vector3(0, 0, 2.2)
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
	var k := 1.0 - exp(-dt * 14.0)
	_grounded = anim in GROUNDED and _lie < 0.05
	if _grounded:   # landing is absorbed by the knees
		leg_l_r += _land * 0.5
		leg_r_r += _land * 0.5
		knee_l += _land * 0.9
		knee_r += _land * 0.9
	_hop = lerpf(_hop, bob * 0.5 if anim in [A.RUN, A.PANIC] else 0.0, k)
	_elbow = lerpf(_elbow, elbow, k)
	_knee_l = lerpf(_knee_l, knee_l, k)
	_knee_r = lerpf(_knee_r, knee_r, k)
	_lie = lerpf(_lie, lie_target, 1.0 - exp(-dt * 6.0))
	hips.position.y = lerpf(hips.position.y, hip_y + bob - _land * 0.1 - _lie * 0.25, k)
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
	# squash & stretch on landing / bounce on steps
	_squash = lerpf(_squash, _land * 0.18 - bob * 0.6, k)
	scale = Vector3(1.0 + _squash, 1.0 - _squash, 1.0 + _squash)
	head.rotation.x = lerpf(head.rotation.x, head_pitch, k)
	head.rotation.z = lerpf(head.rotation.z, -waddle * 0.6, k)
	arm_l.rotation = arm_l.rotation.lerp(arm_l_r, k)
	arm_r.rotation = arm_r.rotation.lerp(arm_r_r, k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, leg_l_r, k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, leg_r_r, k)
	_apply_skeleton()

## Apply grip targets after the normal locomotion pose. The solve preserves bone lengths.
func pose_grip(contacts: Dictionary, delta: float) -> void:
	if not _skel:
		return
	for side in [1, -1]:
		var suffix: String = _right if side > 0 else _left
		var contact: Array = contacts.get(side, [])
		var previous: Array = _grip_points.get(side, [])
		if not contact.is_empty():
			_grip_points[side] = contact
		var weight := move_toward(float(_grip_blend.get(side, 0.0)), 0.0 if contact.is_empty() else 1.0, delta * 9.0)
		_grip_blend[side] = weight
		if weight > 0.0:
			_solve_grip_arm(suffix, side, contact if not contact.is_empty() else previous, weight)
		_pose_digits(suffix, weight * float(_grip_points.get(side, [null, null, 0.0])[2]))

func _solve_grip_arm(suffix: String, side: int, contact: Array, weight: float) -> void:
	var upper := _skel.find_bone("upper_arm." + suffix)
	var lower := _skel.find_bone("forearm." + suffix)
	var hand := _skel.find_bone("hand." + suffix)
	if mini(upper, mini(lower, hand)) < 0:
		return
	_skel.force_update_all_bone_transforms()
	var shoulder := _skel.get_bone_global_pose(upper)
	var elbow := _skel.get_bone_global_pose(lower)
	var wrist := _skel.get_bone_global_pose(hand)
	var to_skeleton := _skel.global_transform.affine_inverse()
	var surface_normal: Vector3 = contact[1]
	var normal := (to_skeleton.basis * surface_normal).normalized()
	var contact_position: Vector3 = contact[0]
	var aim := to_skeleton * contact_position + normal * 0.045
	var upper_length := shoulder.origin.distance_to(elbow.origin)
	var lower_length := elbow.origin.distance_to(wrist.origin)
	if minf(upper_length, lower_length) < 0.001:
		return
	var toward := aim - shoulder.origin
	var direction := toward.normalized()
	if direction.is_zero_approx():
		return
	var distance := clampf(toward.length(), absf(upper_length - lower_length) + 0.002, upper_length + lower_length - 0.002)
	var across := (to_skeleton.basis * (global_basis * Vector3(side * 0.56, -1.0, 0.18))).normalized()
	var axis := (across - direction * across.dot(direction)).normalized()
	if axis.is_zero_approx():
		return
	var projection := (upper_length * upper_length + distance * distance - lower_length * lower_length) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, upper_length * upper_length - projection * projection))
	var joint := shoulder.origin + direction * projection + axis * bend
	var end := shoulder.origin + direction * distance
	_aim_bone(upper, shoulder.basis, elbow.origin - shoulder.origin, joint - shoulder.origin, weight)
	_skel.force_update_all_bone_transforms()
	var posed_lower := _skel.get_bone_global_pose(lower)
	var posed_hand := _skel.get_bone_global_pose(hand)
	_aim_bone(lower, posed_lower.basis, posed_hand.origin - posed_lower.origin, end - posed_lower.origin, weight)
	_skel.force_update_all_bone_transforms()
	var palm_axis := (end - joint).normalized()
	var palm_normal := (normal - palm_axis * normal.dot(palm_axis)).normalized()
	if not palm_normal.is_zero_approx():
		_set_bone_basis(hand, Basis(palm_axis.cross(palm_normal), palm_axis, palm_normal), weight)

func _aim_bone(index: int, current: Basis, from: Vector3, to: Vector3, weight: float) -> void:
	if not from.is_zero_approx() and not to.is_zero_approx():
		var rotation := Basis(Quaternion(from.normalized(), to.normalized()))
		_set_bone_basis(index, rotation * current, weight)

func _set_bone_basis(index: int, target: Basis, weight: float) -> void:
	var parent := _skel.get_bone_parent(index)
	var parent_basis := Basis.IDENTITY if parent < 0 else _skel.get_bone_global_pose(parent).basis.orthonormalized()
	var next := (parent_basis.inverse() * target.orthonormalized()).get_rotation_quaternion()
	_skel.set_bone_pose_rotation(index, _skel.get_bone_pose_rotation(index).slerp(next, weight))

func _pose_digits(suffix: String, curl: float) -> void:
	for digit in ["index", "middle", "ring", "pinky", "thumb"]:
		var thumb: bool = digit == "thumb"
		for segment in range(1, 3 if thumb else 4):
			var data: Array = _bones.get("%s.%02d.%s" % [digit, segment, suffix], [])
			if data.is_empty():
				continue
			var rest: Quaternion = data[1]
			var angle: float = curl * (0.43 if thumb else [0.62, 0.78, 0.53][segment - 1])
			var opposition := curl * (0.19 if suffix == "L" else -0.19) if thumb and segment == 1 else 0.0
			_skel.set_bone_pose_rotation(data[0], rest * Quaternion.from_euler(Vector3(-angle, opposition, 0.0)))
