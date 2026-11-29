shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 deep : source_color = vec4(0.20, 0.46, 0.43, 1.0);
uniform vec4 froth : source_color = vec4(0.87, 0.98, 0.89, 1.0);
uniform float rush = 1.0;

float freckles(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898,78.233))) * 43758.5453);
}

float texture_noise(vec2 p) {
	vec2 base = floor(p);
	vec2 fade = smoothstep(vec2(0), vec2(1), fract(p));
	return mix(mix(freckles(base), freckles(base + vec2(1,0)), fade.x),
		mix(freckles(base + vec2(0,1)), freckles(base + vec2(1,1)), fade.x), fade.y);
}

void fragment() {
	float t = TIME * (3.1 + rush);
	vec2 flow = vec2(UV.x * 18.0, UV.y * 3.9 - t);
	float strand = texture_noise(flow + vec2(texture_noise(flow * 0.67) * 1.4, 0));
	float streak = texture_noise(vec2(UV.x * 44.0, UV.y * 7.4 - t * 1.62));
	float broken = smoothstep(0.38, 0.85, 0.67 * strand + 0.45 * streak);
	float spray = smoothstep(0.73, 1.0, UV.y);
	float white = clamp(0.08 + 0.46 * broken + spray * 0.46, 0.0, 0.94);
	ALBEDO = mix(deep.rgb, froth.rgb, white);
	EMISSION = froth.rgb * white * (0.025 + rush * 0.014);
	ROUGHNESS = 0.31;
	SPECULAR = 0.46;
}
