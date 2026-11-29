shader_type spatial;

uniform sampler2D brush_masks : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 paint : source_color;
uniform vec4 mud : source_color = vec4(0.41, 0.29, 0.17, 1.0);
uniform float grime = 0.65;
uniform bool rubber = false;
instance uniform float variation = 0.0;
varying vec3 surface_point;
varying vec3 surface_normal;

void vertex() {
	surface_point = VERTEX;
	surface_normal = NORMAL;
}

void fragment() {
	vec3 axis = pow(abs(normalize(surface_normal)), vec3(5.0));
	axis /= axis.x + axis.y + axis.z;
	vec3 p = surface_point + vec3(variation, 0.0, -variation);
	vec4 brush = texture(brush_masks, p.zy * vec2(0.73, 2.2)) * axis.x
		+ texture(brush_masks, p.xz * vec2(0.72, 1.02)) * axis.y
		+ texture(brush_masks, p.xy * vec2(0.81, 2.0)) * axis.z;
	float feather = smoothstep(0.22, 0.71, brush.g * 0.72 + brush.b * 0.28);
	float apron = rubber ? 1.0 : 1.0 - smoothstep(0.72, 1.32, surface_point.y);
	float soil = smoothstep(0.48, 0.82, brush.r) * grime * apron;
	vec3 worn = paint.rgb * (0.98 + 0.045 * brush.a);
	worn = mix(worn, paint.rgb * 1.08, feather * 0.15);
	vec3 dirt = mud.rgb * (0.67 + 0.39 * brush.b);
	ALBEDO = mix(worn, dirt, soil);
	ROUGHNESS = mix(rubber ? 0.96 : 0.88, 0.98, soil);
	SPECULAR = rubber ? 0.09 : 0.18;
}
