extends Control
## Mirror: pick hat, bandana, clothes, pants/boots, glasses, skin tone with a live 3D preview.

var preview: PlayerModel
var vp: SubViewport
var opts: VBoxContainer
var spin: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Array = UIK.modal("Гардероб", Vector2(1100, 700), "Деякі речі відкриваються з ростом популярності каналу.")
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var h: HBoxContainer = UIK.hbox(16)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.custom_minimum_size = Vector2(420, 540)
	svc.stretch = true
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.transparent_bg = true
	svc.add_child(vp)
	h.add_child(svc)
	var env: WorldEnvironment = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("fff2d6")
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	vp.add_child(sun)
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0, 1.25, 3.4)
	cam.fov = 40
	vp.add_child(cam)
	cam.look_at(Vector3(0, 1.0, 0))
	preview = PlayerModel.new(Profile.look)
	vp.add_child(preview)
	opts = UIK.vbox(8)
	h.add_child(UIK.scroll(opts))
	_fill()

func _process(delta: float) -> void:
	spin += delta * 0.6
	preview.rotation.y = PI + sin(spin) * 0.8
	preview.animate(PlayerModel.A.IDLE, 0, 0, delta)

func _fill() -> void:
	for c in opts.get_children():
		opts.remove_child(c)
		c.queue_free()
	var slots: Array = CosmeticDB.SLOTS if PlayerModel.has_glb() else CosmeticDB.SLOTS.filter(func(x): return x != "body")
	if PlayerModel.has_glb():
		opts.add_child(UIK.label("Комплекти з концепт-арту", 20, UIK.INK, true))
		var presets := HFlowContainer.new()
		for outfit in CosmeticDB.CONCEPT_LOOKS:
			var name: String = CosmeticDB.get_def("body", outfit["body"])["name"]
			presets.add_child(UIK.button(name, func(): _pick_outfit(outfit)))
		opts.add_child(presets)
	for slot in slots:
		opts.add_child(UIK.label(CosmeticDB.SLOT_NAMES[slot], 20, UIK.INK, true))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		for id in CosmeticDB.ids(slot):
			var d: Dictionary = CosmeticDB.get_def(slot, id)
			if not preview.supports_wardrobe_item(d):
				continue
			var locked := int(Game.state.get("fans", 0)) < int(d.get("fans", 0))
			var sel: bool = Profile.look.get(slot, "") == id
			var b: Button = UIK.button(str(d["name"]) + (" · від %d підп." % int(d["fans"]) if locked else ""), func(): _pick(slot, id))
			b.disabled = locked
			if sel:
				UIK.primary(b)
			flow.add_child(b)
		opts.add_child(flow)

func _pick(slot: String, id: String) -> void:
	Profile.set_look(slot, id)
	preview.set_look(Profile.look)
	_fill()

func _pick_outfit(outfit: Dictionary) -> void:
	Profile.set_outfit(outfit)
	preview.set_look(Profile.look)
	_fill()
