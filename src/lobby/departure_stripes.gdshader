shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

uniform vec2 corners[32];
uniform int corner_count;
varying vec2 meters;
uniform bool ready = false;

void vertex() {
	meters = VERTEX.xz;
}

void fragment() {
	float distance_to_edge = 1000.0;
	for (int i = 0; i < corner_count; i++) {
		vec2 start = corners[i];
		vec2 edge = corners[(i + 1) % corner_count] - start;
		float t = clamp(dot(meters - start, edge) / max(dot(edge, edge), 0.000001), 0.0, 1.0);
		distance_to_edge = min(distance_to_edge, length(meters - start - t * edge));
	}
	float border = 1.0 - smoothstep(0.026, 0.053, distance_to_edge);
	float strip = fract((meters.y + meters.x * 0.62) * 2.25 - TIME * (ready ? 1.65 : 0.8));
	float stripe = smoothstep(0.0, 0.06, strip) * (1.0 - smoothstep(0.26, 0.34, strip));
	ALBEDO = ready ? vec3(0.63, 0.91, 0.39) : vec3(1.0, 0.65, 0.27);
	ALPHA = max(border * 0.78, stripe * (ready ? 0.40 : 0.27));
}
