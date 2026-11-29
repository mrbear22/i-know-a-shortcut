class_name ItemModels extends RefCounted
## Visual models + collision box size for every item type. Models face -Z (lens/business end).

## Generated props (tools/blender/prop_glb.py). Blender front (-Y) arrives as +Z: turn to face -Z.
const PROP_GLB := {"camera": "res://assets/items/camera.glb", "camera_pro": "res://assets/items/camera.glb"}
static var _props := {}

static func _prop(type: String, n: Node3D) -> Vector3:
	var path: String = PROP_GLB[type]
	if not _props.has(path):
		_props[path] = load(path)
	var inst: Node3D = _props[path].instantiate()
	inst.rotation.y = PI
	var k := 1.12 if type == "camera_pro" else 1.0
	inst.scale = Vector3.ONE * k
	n.add_child(inst)
	var box := AABB()
	var first := true
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for i in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(i)
			if mat is StandardMaterial3D:
				var mm: StandardMaterial3D = mat.duplicate()
				mm.vertex_color_use_as_albedo = true      # preview-mode props carry vertex colours
				mm.vertex_color_is_srgb = true
				mm.metallic = 0.25
				mm.metallic_texture = null
				mm.roughness = 0.55
				mm.roughness_texture = null
				mm.albedo_color = Color(1.25, 1.2, 1.15)
				m.set_surface_override_material(i, mm)
		var b := m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if type == "camera_pro":
		MK.part(n, MK.box(Vector3(0.3, 0.035, 0.3)), Color("e8792e"), Vector3(0, -box.size.y * 0.5 * k + 0.01, 0))
	return box.size * k

static func build(type: String) -> Array:
	var definition := Content.definition("item", type)
	var built := _build_template(definition.get("model_template", type))
	var scene := Content.model(definition.get("glb", ""))
	if scene:
		var root: Node3D = built[0]
		for child in root.get_children():
			if child.name not in ["Led", "Mount"]:
				root.remove_child(child)
				child.queue_free()
		root.add_child(scene.instantiate())
	return built

static func _build_template(type: String) -> Array:
	var n := Node3D.new()
	var size := Vector3(0.3, 0.3, 0.3)
	if PROP_GLB.has(type) and ResourceLoader.exists(PROP_GLB[type]):
		size = _prop(type, n)
		var led := MK.part(n, MK.sphere(0.018), Color("ff2a2a"), Vector3(size.x * 0.3, size.y * 0.45, -size.z * 0.2), Vector3.ZERO, Vector3.ONE, "glow")
		led.name = "Led"
		return [n, size]
	match type:
		"camera", "camera_pro":
			var pro := type == "camera_pro"
			var body := Color("2b2d33") if not pro else Color("3a3b40")
			MK.part(n, MK.box(Vector3(0.22, 0.2, 0.36)), body)
			MK.part(n, MK.cyl(0.075, 0.085, 0.16 if not pro else 0.26), Color("1a1a1e"), Vector3(0, 0.01, -0.24 - (0.05 if pro else 0.0)), Vector3(90, 0, 0))
			MK.part(n, MK.cyl(0.06, 0.06, 0.02), Color("5aa9e6"), Vector3(0, 0.01, -0.33 - (0.1 if pro else 0.0)), Vector3(90, 0, 0), Vector3.ONE, "glass")
			MK.part(n, MK.box(Vector3(0.06, 0.1, 0.22)), body.darkened(0.3), Vector3(0, 0.14, 0.02))
			MK.part(n, MK.box(Vector3(0.02, 0.12, 0.16)), Color("44474f"), Vector3(-0.13, 0.0, -0.02))
			var led := MK.part(n, MK.sphere(0.022), Color("ff2a2a"), Vector3(0.08, 0.09, -0.17), Vector3.ZERO, Vector3.ONE, "glow")
			led.name = "Led"
			if pro:
				MK.part(n, MK.box(Vector3(0.23, 0.04, 0.37)), Color("e8792e"), Vector3(0, -0.1, 0))
			size = Vector3(0.24, 0.24, 0.5)
		"tape_std", "tape_long", "tape_rec":
			MK.part(n, MK.box(Vector3(0.16, 0.04, 0.1)), Color("202024"))
			var lc: Color = {"tape_std": Color("f4f0e6"), "tape_long": Color("f2c21b"), "tape_rec": Color("d9393b")}[type]
			MK.part(n, MK.box(Vector3(0.12, 0.042, 0.05)), lc, Vector3(0, 0.001, 0.01))
			size = Vector3(0.18, 0.06, 0.12)
		"tripod":
			for k in 3:
				var a := TAU * k / 3.0
				MK.part(n, MK.cyl(0.02, 0.025, 1.35), Color("2e2e33"), Vector3(sin(a) * 0.22, 0.62, cos(a) * 0.22), Vector3(-cos(a) * 13.0, 0, sin(a) * 13.0))
			MK.part(n, MK.cyl(0.07, 0.06, 0.1), Color("44474f"), Vector3(0, 1.3, 0))
			var mount := MK.pivot(n, Vector3(0, 1.46, 0), "Mount")
			mount.name = "Mount"
			size = Vector3(0.5, 1.36, 0.5)
		"mic":
			MK.part(n, MK.cyl(0.018, 0.022, 1.7), Color("2e2e33"), Vector3(0, 0, -0.55), Vector3(90, 0, 0))
			MK.part(n, MK.capsule(0.09, 0.42), Color("8f8f86"), Vector3(0, 0, -1.45), Vector3(90, 0, 0))
			MK.part(n, MK.box(Vector3(0.08, 0.06, 0.1)), Color("222222"), Vector3(0, -0.04, 0.25))
			size = Vector3(0.2, 0.2, 1.4)
		"binoculars":
			for s in [-1, 1]:
				MK.part(n, MK.cyl(0.05, 0.055, 0.18), Color("3a3f2e"), Vector3(0.06 * s, 0, 0), Vector3(90, 0, 0))
				MK.part(n, MK.cyl(0.04, 0.04, 0.01), Color("5aa9e6"), Vector3(0.06 * s, 0, -0.095), Vector3(90, 0, 0), Vector3.ONE, "glass")
			MK.part(n, MK.box(Vector3(0.08, 0.04, 0.08)), Color("2a2a2a"))
			size = Vector3(0.24, 0.12, 0.2)
		"banana":
			for k in 3:
				MK.part(n, MK.capsule(0.045, 0.3), Color("f2d03b"), Vector3((k - 1) * 0.06, 0, 0), Vector3(70, 0, (k - 1) * 12.0))
			MK.part(n, MK.cyl(0.02, 0.02, 0.06), Color("6b4a2a"), Vector3(0, 0.05, 0.12), Vector3(70, 0, 0))
			size = Vector3(0.22, 0.12, 0.3)
		"meat":
			MK.part(n, MK.sphere(0.14), Color("c0392b"), Vector3.ZERO, Vector3.ZERO, Vector3(1.3, 0.8, 1.0))
			MK.part(n, MK.cyl(0.03, 0.03, 0.3), Color("f4f0e6"), Vector3(0.18, 0, 0), Vector3(0, 0, 90))
			MK.part(n, MK.sphere(0.045), Color("f4f0e6"), Vector3(0.33, 0.03, 0))
			MK.part(n, MK.sphere(0.045), Color("f4f0e6"), Vector3(0.33, -0.03, 0))
			size = Vector3(0.42, 0.2, 0.26)
		"airhorn":
			MK.part(n, MK.cyl(0.06, 0.06, 0.2), Color("d9393b"), Vector3(0, 0, 0.05), Vector3(90, 0, 0))
			MK.part(n, MK.cyl(0.09, 0.02, 0.2), Color("f4f0e6"), Vector3(0, 0, -0.14), Vector3(90, 0, 0))
			size = Vector3(0.18, 0.18, 0.42)
		"medkit":
			MK.part(n, MK.box(Vector3(0.32, 0.2, 0.24)), Color("f4f0e6"))
			MK.part(n, MK.box(Vector3(0.18, 0.205, 0.05)), Color("d9393b"))
			MK.part(n, MK.box(Vector3(0.05, 0.205, 0.18)), Color("d9393b"))
			size = Vector3(0.32, 0.2, 0.24)
		"lost_case":
			MK.part(n, MK.box(Vector3(0.6, 0.42, 0.18)), Color("b8bcc4"))
			MK.part(n, MK.box(Vector3(0.62, 0.04, 0.19)), Color("6e737c"))
			MK.part(n, MK.torus(0.04, 0.07), Color("2b2d33"), Vector3(0, 0.24, 0), Vector3(90, 0, 0), Vector3(1.6, 1, 1))
			MK.part(n, MK.box(Vector3(0.16, 0.12, 0.01)), Color("e8792e"), Vector3(0.12, 0.05, -0.095))
			size = Vector3(0.62, 0.44, 0.2)
		"orchid":
			MK.part(n, MK.cyl(0.015, 0.015, 0.3), Color("4a8f34"), Vector3(0, 0, 0))
			for k in 5:
				var a := TAU * k / 5.0
				MK.part(n, MK.sphere(0.06), Color("b04ad9"), Vector3(cos(a) * 0.06, 0.15, sin(a) * 0.06), Vector3.ZERO, Vector3(1.2, 0.4, 0.8))
			MK.part(n, MK.sphere(0.03), Color("f2d03b"), Vector3(0, 0.16, 0))
			size = Vector3(0.2, 0.35, 0.2)
		"fruit":
			MK.part(n, MK.sphere(0.1), Color("f39a2b"))
			MK.part(n, MK.cyl(0.01, 0.01, 0.06), Color("4a3220"), Vector3(0, 0.1, 0))
			size = Vector3(0.2, 0.2, 0.2)
		"ball":
			MK.part(n, MK.sphere(0.22), Color("f2c21b"))
			MK.part(n, MK.torus(0.2, 0.225), Color("d9393b"))
			size = Vector3(0.44, 0.44, 0.44)
		_:
			MK.part(n, MK.box(Vector3(0.3, 0.3, 0.3)), Color("aa66aa"))
	return [n, size]
