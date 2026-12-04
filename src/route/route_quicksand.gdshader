shader_type spatial;
render_mode diffuse_burley;
// Opaque, slowly churning quicksand. It reads darker and wetter than the dry sand
// around it, and whatever sinks into it disappears from view.

uniform vec4 sand_color : source_color = vec4(0.56, 0.4, 0.24, 1.0);
uniform vec4 wet_color : source_color = vec4(0.33, 0.22, 0.12, 1.0);
uniform float churn = 0.06;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash_at(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise_at(vec2 p) {
	vec2 cell = floor(p);
	vec2 w = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash_at(cell), hash_at(cell + vec2(1, 0)), w.x),
		mix(hash_at(cell + vec2(0, 1)), hash_at(cell + vec2(1, 1)), w.x), w.y);
}

void fragment() {
	vec2 p = world_position.xz;
	float t = TIME * churn;
	vec2 drift = vec2(sin(t + p.y * 0.31), cos(t * 0.8 + p.x * 0.29)) * 1.5;
	float swirl = noise_at(p * 0.9 + drift);
	float folds = noise_at(p * 2.6 - drift * 0.7 + vec2(t * 0.6, -t * 0.4));
	float grain = noise_at(p * 15.0);
	float wet = smoothstep(0.3, 0.72, swirl * 0.7 + folds * 0.3);
	vec3 color = mix(sand_color.rgb, wet_color.rgb, wet * 0.9);
	color *= 0.86 + 0.18 * grain;
	// Slow rings spread from a few sinking points, and the odd bubble pops.
	vec2 cell = floor(p / 2.6);
	vec2 local = p - (cell + 0.5) * 2.6 - (vec2(hash_at(cell), hash_at(cell + 7.1)) - 0.5) * 1.4;
	float phase = fract(TIME * 0.16 + hash_at(cell + 3.3));
	float rings = (1.0 - smoothstep(0.0, 0.07, abs(length(local) - phase * 1.15))) * (1.0 - phase);
	float bubble = (1.0 - smoothstep(0.05, 0.11, length(local))) * step(0.82, fract(TIME * 0.23 + hash_at(cell + 9.4)));
	color = mix(color, wet_color.rgb * 0.7, rings * 0.55 + bubble * 0.8);
	float ridge = smoothstep(0.55, 0.7, folds) * (1.0 - smoothstep(0.7, 0.85, folds));
	color = mix(color, sand_color.rgb * 1.08, ridge * 0.3);
	vec3 bump = vec3((folds - 0.5) * 0.2 + rings * 0.08, 1.0, (swirl - 0.5) * 0.2);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(bump), 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = mix(0.9, 0.32, wet);
	SPECULAR = mix(0.12, 0.45, wet);
}
