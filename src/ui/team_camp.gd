extends SubViewportContainer

const Clips := preload("res://src/route/expedition_camera.gd")
var _screen: StandardMaterial3D
var _screen_texture: ImageTexture
var _frames: Array = []
var _speaker: AudioStreamPlayer
var _audio_title: Label3D
var _index := -1
var _cursor := -1
var _time := 0.0
var _assets: RouteTerrain

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	var camp := Node3D.new()
	viewport.add_child(camp)
	_assets = RouteTerrain.new(RoutePlan.new(1642),0.0)
	camp.add_child(_assets)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for point in [Vector3(-60,0,-60),Vector3(60,0,-60),Vector3(60,0,60),
			Vector3(-60,0,-60),Vector3(60,0,60),Vector3(-60,0,60)]:
		surface.set_color(Color("66683e").srgb_to_linear())
		surface.set_uv(Vector2(point.x,point.z))
		surface.add_vertex(point)
	surface.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = surface.commit()
	ground.material_override = _assets._terrain_material
	camp.add_child(ground)
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("687e65")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8d6ac")
	env.ambient_light_energy = 0.52
	env.fog_enabled = true
	env.fog_density = 0.029
	env.fog_light_color = Color("758f67")
	sky.environment = env
	camp.add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffe2ac")
	sun.light_energy = 1.35
	sun.rotation_degrees = Vector3(-39,-31,0)
	sun.shadow_enabled = true
	camp.add_child(sun)
	var camera := Camera3D.new()
	camp.add_child(camera)
	camera.position = Vector3(3.75,2.70,6.55)
	camera.look_at(Vector3(1.15,1.25,-0.6))
	camera.fov = 49.0
	camera.current = true
	_prop(camp,"Tent",Vector3(-3.0,0,-1.75),1.30,-0.3)
	_prop(camp,"Backpack",Vector3(-1.84,0,1.04),1.0,0.66)
	_prop(camp,"Bonfire_Fire",Vector3(1.43,0,1.75),0.72,0.0)
	_prop(camp,"Pot",Vector3(0.87,0,2.12),1.0,0.4)
	_prop(camp,"GasCan",Vector3(1.76,0,0.46),0.85,0.4)
	_prop(camp,"Radio",Vector3(1.26,0.72,-0.20),0.88,0.33)
	for i in 10:
		var at := Vector3(float(i%5)*3.3-7.0,0,-4.1-float(i/5)*3.6)
		_prop(camp,"PalmTree_1" if i%3 == 0 else "CommonTree_4",at,0.91+(i%3)*0.13,i*1.74)
		_prop(camp,"Plant_4" if i%2 else "Rock_Moss_3",at+Vector3(0.7,0,1.6),1.0,i)
	for i in 18:
		var angle := float(i)*TAU/18.0
		var ring := i%3
		var at := Vector3(cos(angle)*(8.0+ring),0.0,sin(angle)*(7.0+ring)-3.7)
		if at.z < 3.2:
			_prop(camp,"Bush_2" if i%2 else "Plant_5",at,1.1+ring*0.32,angle)
	MK.part(camp,MK.box(Vector3(2.65,0.14,0.9)),Color("725336"),Vector3(0.13,0.69,-0.25))
	for x in [-0.93,1.19]:
		MK.part(camp,MK.box(Vector3(0.20,0.68,0.72)),Color("514230"),Vector3(x,0.30,-0.25))
	MK.part(camp,MK.box(Vector3(2.35,1.43,0.34)),Color("242823"),Vector3(0.1,1.48,-0.23))
	var picture := MK.part(camp,MK.box(Vector3(2.06,1.15,0.014)),Color.BLACK,Vector3(0.1,1.50,-0.05))
	var quad := QuadMesh.new()
	quad.size = Vector2(2.06,1.15)
	picture.mesh = quad
	_screen = StandardMaterial3D.new()
	_screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen.albedo_color = Color("263d34")
	picture.material_override = _screen
	_audio_title = Label3D.new()
	_audio_title.text = "ЗАПИС МІКРОФОНА"
	_audio_title.font_size = 23
	_audio_title.pixel_size = 0.0028
	_audio_title.position = Vector3(0.10,1.50,-0.03)
	_audio_title.hide()
	camp.add_child(_audio_title)
	_speaker = AudioStreamPlayer.new()
	_speaker.volume_db = -3.0
	add_child(_speaker)
	visibility_changed.connect(_sync_audio)
	next_clip()

func _prop(camp: Node3D, model_id: String, at: Vector3, size: float, yaw: float) -> void:
	var root := Node3D.new()
	camp.add_child(root)
	root.position = at
	root.scale = Vector3.ONE * size
	root.rotation.y = yaw
	for part in _assets._asset(model_id):
		var mesh := MeshInstance3D.new()
		mesh.mesh = part[0]
		root.add_child(mesh)
		mesh.transform = part[1]

func next_clip() -> void:
	var paths := Clips.latest()
	if paths.is_empty():
		return
	_index = (_index+1) % paths.size()
	var clip := Clips.load_clip(paths[_index])
	_frames = clip.get("frames",[])
	_speaker.stop()
	_speaker.stream = Clips.audio_stream(clip.get("audio",PackedByteArray()))
	_audio_title.visible = clip.get("sound_only",false)
	if _audio_title.visible:
		_screen.albedo_texture = null
		_screen.albedo_color = Color("263d34")
	elif _screen_texture != null:
		_screen.albedo_texture = _screen_texture
		_screen.albedo_color = Color.WHITE
	_sync_audio()
	_cursor = -1
	_time = 0.0

func _sync_audio() -> void:
	if is_visible_in_tree() and _speaker.stream:
		if not _speaker.playing:
			_speaker.play()
	else:
		_speaker.stop()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		next_clip()

func _process(delta: float) -> void:
	if _frames.is_empty() or not is_visible_in_tree():
		return
	_time += delta
	var clock := _speaker.get_playback_position() if _speaker.playing else _time
	var frame := int(clock * Clips.FRAME_RATE) % _frames.size()
	if frame == _cursor:
		return
	_cursor = frame
	var image := Image.new()
	if image.load_jpg_from_buffer(_frames[frame]) == OK:
		if _screen_texture == null or Vector2i(_screen_texture.get_size()) != image.get_size():
			_screen_texture = ImageTexture.create_from_image(image)
			_screen.albedo_texture = _screen_texture
			_screen.albedo_color = Color.WHITE
		else:
			_screen_texture.update(image)
