shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 shallow : source_color = vec3(0.36, 0.86, 0.86);
uniform vec3 deep : source_color = vec3(0.07, 0.48, 0.62);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(TIME * 1.3 + wpos.x * 0.45) * 0.035 + cos(TIME * 1.1 + wpos.z * 0.5) * 0.035;
}
void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	float diff = clamp(-v.z - (-VERTEX.z), 0.0, 50.0);
	float t = smoothstep(0.0, 2.6, diff);
	vec3 col = mix(shallow, deep, t);
	float ripple = vnoise(wpos.xz * 0.8 + vec2(TIME * 0.35, TIME * 0.2)) * vnoise(wpos.xz * 1.3 - vec2(TIME * 0.25, 0.0));
	float foam = (1.0 - smoothstep(0.05, 0.45, diff)) * (0.6 + 0.4 * sin(TIME * 2.0 + wpos.x * 2.0 + wpos.z));
	col += vec3(ripple * 0.25);
	col = mix(col, vec3(0.95, 0.98, 1.0), clamp(foam, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = mix(0.55, 0.9, t) + foam * 0.3;
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
	NORMAL = normalize(NORMAL + vec3(sin(wpos.x * 2.0 + TIME * 2.0) * 0.04, 0.0, cos(wpos.z * 2.2 + TIME * 1.7) * 0.04));
}
