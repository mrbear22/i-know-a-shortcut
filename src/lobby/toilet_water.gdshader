shader_type spatial;
render_mode diffuse_burley;

uniform float flush_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 basin = UV * 2.0 - 1.0;
	float radius = length(basin);
	float angle = atan(basin.y, basin.x + 0.0001);
	float spiral = angle * 3.0 + radius * 21.0 + TIME * 11.0;
	float rings = sin(radius * 42.0 - TIME * 16.0);
	float foam = smoothstep(0.41, 0.94, cos(spiral) * 0.83 + rings * 0.17);
	float churn = flush_strength * smoothstep(0.08, 0.70, radius);
	ALBEDO = mix(vec3(0.20, 0.37, 0.37), vec3(0.61, 0.73, 0.69), foam * churn);
	ALBEDO *= 1.0 - 0.29 * flush_strength * (1.0 - smoothstep(0.0, 0.44, radius));
	ROUGHNESS = mix(0.27, 0.55, churn);
	SPECULAR = 0.53;
}
