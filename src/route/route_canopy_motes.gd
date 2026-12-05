extends Node3D
## A bounded, camera-local layer of drifting seeds and humid canopy motes.

func _ready() -> void:
	var motes := GPUParticles3D.new()
	motes.amount = 54
	motes.lifetime = 8.0
	motes.preprocess = 8.0
	motes.local_coords = false
	motes.visibility_aabb = AABB(Vector3(-25.0,-12.0,-25.0),Vector3(50.0,26.0,50.0))
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wind := ParticleProcessMaterial.new()
	wind.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	wind.emission_box_extents = Vector3(8.6,3.8,11.0)
	wind.direction = Vector3(0.83,0.18,-0.5)
	wind.spread = 47.0
	wind.initial_velocity_min = 0.17
	wind.initial_velocity_max = 0.57
	wind.gravity = Vector3(0.018,-0.017,0.0)
	wind.scale_min = 0.24
	wind.scale_max = 1.0
	wind.turbulence_enabled = true
	wind.turbulence_noise_strength = 1.4
	wind.turbulence_influence_min = 0.06
	wind.turbulence_influence_max = 0.25
	var lifetime := Gradient.new()
	lifetime.offsets = PackedFloat32Array([0.0,0.21,0.68,1.0])
	lifetime.colors = PackedColorArray([Color(0.87,0.92,0.67,0),Color(0.91,0.94,0.64,0.50),Color(0.83,0.90,0.67,0.38),Color(0.78,0.90,0.57,0)])
	var fade := GradientTexture1D.new()
	fade.gradient = lifetime
	wind.color_ramp = fade
	motes.process_material = wind
	var softness := Gradient.new()
	softness.offsets = PackedFloat32Array([0.0,0.37,1.0])
	softness.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.78),Color(1,1,1,0)])
	var shape := GradientTexture2D.new()
	shape.gradient = softness
	shape.fill = GradientTexture2D.FILL_RADIAL
	shape.fill_from = Vector2(0.5,0.5)
	shape.fill_to = Vector2(1,0.5)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = shape
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.075,0.045)
	quad.material = material
	motes.draw_pass_1 = quad
	add_child(motes)

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera:
		global_position = camera.global_position - camera.global_basis.z * 7.0
