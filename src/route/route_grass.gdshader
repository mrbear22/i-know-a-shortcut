shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

varying float tip;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	tip = clamp(VERTEX.y*1.55, 0.0, 1.0);
	float time = TIME*1.78;
	float gust = 0.57*sin(origin.x*0.51+origin.z*0.39-time) + 0.43*sin(origin.z*0.86+origin.x*0.29-time*1.43);
	vec2 bend = vec2(0.13*gust,0.07*gust+0.04*sin(origin.x*1.03-time));
	VERTEX.xz += bend*tip*tip;
}

void fragment() {
	ALBEDO = COLOR.rgb * mix(0.60, 1.12, tip);
	ROUGHNESS = 0.98;
}
