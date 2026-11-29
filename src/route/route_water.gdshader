shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec4 water_color : source_color = vec4(0.24, 0.62, 0.63, 1.0);
uniform float current = 0.45;
uniform float foam_strength = 0.6;
uniform sampler2D landscape : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D landscape_depth : hint_depth_texture, repeat_disable, filter_nearest;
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
	return mix(mix(hash_at(cell), hash_at(cell + vec2(1,0)), w.x),
		mix(hash_at(cell + vec2(0,1)), hash_at(cell + vec2(1,1)), w.x), w.y);
}

float view_depth(vec2 uv, float raw_depth, mat4 inv_projection) {
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw_depth);
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		ndc.z = raw_depth * 2.0 - 1.0;
	#endif
	vec4 projected = inv_projection * vec4(ndc, 1.0);
	return -projected.z / projected.w;
}

void fragment() {
	vec2 p = world_position.xz;
	float t = TIME * current;
	float wave_a = p.x*3.1 + p.y*4.2 + sin(p.y*1.12) - t*4.0;
	float wave_b = p.x*7.2 - p.y*4.5 + sin(p.x*1.7) - t*5.7;
	float a = cos(wave_a);
	float b = cos(wave_b);
	vec2 ripples = vec2(a + 0.43*b, 0.71*a - b);
	float water_depth = -VERTEX.z;
	float bed_depth = view_depth(SCREEN_UV, texture(landscape_depth, SCREEN_UV).r, INV_PROJECTION_MATRIX);
	float thickness = max(0.0, bed_depth - water_depth);
	float shore = (1.0 - smoothstep(0.045,0.28,thickness));
	float flow = noise_at(vec2(p.x*0.94-t*2.0,p.y*3.6) + sin(p.yx*1.4)*0.48);
	float threads = noise_at(vec2(p.x*2.9-t*4.3,p.y*8.2)+vec2(flow*1.34,flow*0.88));
	float foam = foam_strength * max(shore*smoothstep(0.34,0.72,threads),smoothstep(0.62,0.88,flow*0.68 + threads*0.32)*0.68);
	vec2 warped_uv = clamp(SCREEN_UV + ripples*0.005*smoothstep(0.05,0.67,thickness),vec2(0.001),vec2(0.999));
	float warped_depth = view_depth(warped_uv,texture(landscape_depth,warped_uv).r,INV_PROJECTION_MATRIX);
	vec3 bed = texture(landscape, warped_depth > water_depth ? warped_uv : SCREEN_UV).rgb;
	float clear_water = smoothstep(0.25,0.75,foam_strength);
	float absorption = 1.0-exp(-thickness*mix(4.3,1.65,clear_water));
	vec3 depth_tint = water_color.rgb * (0.44 + flow*0.32);
	vec3 surface = mix(bed*mix(vec3(0.53,0.41,0.27),vec3(0.60,0.85,0.76),clear_water),depth_tint,absorption);
	vec3 wave_normal = normalize(vec3(-ripples.x*0.10,1.0,-ripples.y*0.087));
	vec3 world_view = normalize((INV_VIEW_MATRIX*vec4(VIEW,0.0)).xyz);
	float fresnel = pow(1.0-clamp(dot(world_view,wave_normal),0.0,1.0),4.0);
	vec3 reflected = mix(water_color.rgb*0.69,vec3(0.19,0.29,0.28),clear_water);
	vec3 albedo = mix(surface,reflected,fresnel*mix(0.45,0.81,clear_water));
	ALBEDO = mix(albedo,mix(vec3(0.27,0.22,0.14),vec3(0.61,0.75,0.66),clear_water), foam);
	NORMAL = normalize((VIEW_MATRIX*vec4(wave_normal,0.0)).xyz);
	SPECULAR = mix(0.14,0.39,clear_water);
	ROUGHNESS = mix(0.54,0.33,clear_water) + foam*0.23;
	ALPHA = 1.0;
}
