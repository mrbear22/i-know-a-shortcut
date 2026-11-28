shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
void fragment() {
	float n = vnoise(vec2(UV.x * 14.0, UV.y * 4.0 - TIME * 3.5));
	vec3 c = mix(vec3(0.55, 0.85, 0.95), vec3(1.0), smoothstep(0.45, 0.8, n));
	ALBEDO = c;
	ALPHA = 0.75 + n * 0.25;
}
