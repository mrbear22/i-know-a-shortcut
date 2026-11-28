shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Vertex-coloured stylised foliage. COLOR.a = sway weight.
uniform float sway = 0.0;

vec3 to_linear(vec3 c) { return pow(c, vec3(2.2)); }

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float w = COLOR.a * sway;
	float t = TIME;
	VERTEX.x += sin(t * 1.4 + wp.x * 0.35 + wp.z * 0.21 + VERTEX.y * 0.3) * w;
	VERTEX.z += cos(t * 1.1 + wp.z * 0.31 + VERTEX.y * 0.2) * w * 0.7;
	VERTEX.y += sin(t * 1.7 + wp.x * 0.5) * w * 0.3;
}

void fragment() {
	float near_fade = smoothstep(0.6, 1.8, length(VERTEX));
	float dither = fract(dot(FRAGCOORD.xy, vec2(0.0671, 0.00584)) * 52.98);
	if (near_fade < dither) discard;
	vec3 c = to_linear(COLOR.rgb);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	BACKLIGHT = c * 0.35;
}
