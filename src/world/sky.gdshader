shader_type sky;
// Bright cartoon sky with soft procedural cumulus clouds.
uniform vec3 top : source_color = vec3(0.24, 0.55, 0.92);
uniform vec3 horizon : source_color = vec3(0.70, 0.87, 0.97);
uniform vec3 ground : source_color = vec3(0.35, 0.55, 0.30);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * vnoise(p); p *= 2.03; a *= 0.5; } return v; }

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon, top, pow(clamp(h, 0.0, 1.0), 0.6));
	if (h < 0.0) col = mix(horizon, ground, clamp(-h * 4.0, 0.0, 1.0));
	if (h > 0.02) {
		vec2 uv = d.xz / (h + 0.25) * 1.6 + vec2(TIME * 0.006, 0.0);
		float c = smoothstep(0.52, 0.75, fbm(uv));
		float shade = fbm(uv + vec2(0.15, 0.1));
		vec3 cc = mix(vec3(1.0), vec3(0.78, 0.84, 0.93), smoothstep(0.4, 0.8, shade));
		col = mix(col, cc, c * smoothstep(0.02, 0.2, h));
	}
	float sun = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col += vec3(1.0, 0.95, 0.8) * (pow(sun, 600.0) * 4.0 + pow(sun, 12.0) * 0.18);
	COLOR = col;
}
