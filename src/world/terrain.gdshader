shader_type spatial;
render_mode diffuse_burley;
// Terrain: vertex colours + world-space noise breakup so large areas don't look flat.
uniform float sway = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float n = vnoise(wpos.xz * 0.35) * 0.6 + vnoise(wpos.xz * 1.7) * 0.4;
	c *= 0.86 + n * 0.28;
	ALBEDO = c;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
