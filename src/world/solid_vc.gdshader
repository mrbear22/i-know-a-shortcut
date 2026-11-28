shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform float sway = 0.0;

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
