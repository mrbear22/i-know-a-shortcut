shader_type spatial;

uniform sampler2D brush_masks : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 dry_ochre : source_color = vec4(0.54,0.38,0.25,1.0);
uniform vec4 leaf_litter : source_color = vec4(0.72,0.53,0.29,1.0);
uniform vec4 moss : source_color = vec4(0.38,0.49,0.23,1.0);
uniform vec4 mineral : source_color = vec4(0.38,0.42,0.35,1.0);
uniform float track_strength : hint_range(0.0, 1.0) = 1.0;
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 facet = normalize(cross(dFdx(world_position),dFdy(world_position)));
	float cliff = max(
		smoothstep(0.34,0.73,1.0-abs(normalize(world_normal).y)),
		smoothstep(0.43,0.88,1.0-abs(facet.y))*0.96
	);
	vec2 p = world_position.xz;
	vec4 broad = texture(brush_masks,p*0.10);
	vec4 smaller = texture(brush_masks,mat2(vec2(0.81,0.59),vec2(-0.59,0.81))*p*0.22+vec2(0.38,0.07));
	float on_track = (1.0 - smoothstep(0.58,1.95,abs(UV.x))) * track_strength;
	float dry = (1.0 - COLOR.a*0.83);
	float undercoat = smoothstep(0.09,0.66,broad.r);
	float scrub = smoothstep(0.11,0.63,smaller.g);
	float litter = smoothstep(0.22,0.72,smaller.b) * (0.29 + 0.71*undercoat);
	float rut_brush = texture(brush_masks,vec2(UV.y*0.152,UV.x*0.25)).a;
	vec3 floor_color = COLOR.rgb * (0.78 + 0.29*undercoat);
	floor_color = mix(floor_color, mix(dry_ochre.rgb,COLOR.rgb,0.18), undercoat*(0.27+on_track*0.16)*dry);
	floor_color = mix(floor_color,mix(moss.rgb,COLOR.rgb,0.30), scrub*(0.48-on_track*0.21));
	floor_color = mix(floor_color,leaf_litter.rgb, litter*0.44*dry);
	floor_color = mix(floor_color,dry_ochre.rgb*0.58,smoothstep(0.16,0.76,rut_brush)*on_track*0.36);
	float rock_u = mix(world_position.x, world_position.z, smoothstep(0.22,0.78,abs(facet.x)));
	vec4 stone_brush = texture(brush_masks,vec2(rock_u*0.10,world_position.y*0.19));
	vec3 stone = mix(mineral.rgb*0.52,mineral.rgb*1.42,smoothstep(0.1,0.73,stone_brush.a));
	stone = mix(stone,moss.rgb*0.70,smoothstep(0.25,0.73,stone_brush.g)*0.47);
	float wet = COLOR.a * (0.61 + 0.36*broad.g);
	ALBEDO = mix(floor_color,stone,cliff*0.96) * (1.0-wet*0.25);
	ROUGHNESS = mix(0.97,0.53,wet);
	SPECULAR = mix(0.13,0.39,wet);
}
