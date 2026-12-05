shader_type spatial;
render_mode diffuse_burley;
// Opaque loose powder. It reads softer and a touch bluer than the packed snow
// around it, with wind ripples and glints, and whatever sinks into it disappears.

uniform vec4 snow_color : source_color = vec4(0.93, 0.95, 0.99, 1.0);
uniform vec4 shade_color : source_color = vec4(0.7, 0.78, 0.9, 1.0);
uniform float wind = 0.05;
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
	float t = TIME * wind;
	float mounds = noise_at(p * 0.7 + vec2(t * 0.3, 0.0));
	// Wind ripples run across the drift and creep slowly downwind.
	float ripple = sin(p.x * 3.1 + p.y * 1.2 + noise_at(p * 1.4) * 4.0 - TIME * 0.12) * 0.5 + 0.5;
	float spindrift = noise_at(vec2(p.x * 0.8 - TIME * 0.9, p.y * 3.0));
	float hollow = smoothstep(0.35, 0.8, mounds);
	vec3 color = mix(snow_color.rgb, shade_color.rgb, hollow * 0.45 + ripple * 0.12);
	color = mix(color, vec3(1.0), smoothstep(0.62, 0.9, spindrift) * 0.35);
	// Sparse glints of light off ice crystals.
	vec2 sparkle_cell = floor(p * 18.0);
	float sparkle = step(0.985, hash_at(sparkle_cell + floor(TIME * 2.0 + hash_at(sparkle_cell) * 4.0)));
	vec3 bump = vec3((ripple - 0.5) * 0.12 + (mounds - 0.5) * 0.2, 1.0, (hollow - 0.5) * 0.15);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(bump), 0.0)).xyz);
	ALBEDO = color;
	EMISSION = vec3(sparkle * 0.6);
	ROUGHNESS = 0.95;
	SPECULAR = 0.3;
}
