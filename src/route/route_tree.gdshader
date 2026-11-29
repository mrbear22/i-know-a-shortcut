shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform sampler2D brush_masks : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 pigment : source_color = vec4(0.32,0.47,0.27,1.0);
uniform bool foliage = true;
varying vec3 local_point;
varying vec3 local_normal;
varying float tree_hue;

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
	vec3 anchor = MODEL_MATRIX[3].xyz;
	tree_hue = fract(sin(dot(anchor.xz,vec2(21.73,41.59)))*43758.5);
}

void fragment() {
	vec3 n = abs(normalize(local_normal));
	vec3 p = local_point;
	float facing = smoothstep(0.20,0.80,n.x);
	float across = mix(p.x,p.z,facing);
	vec3 paint;
	if (foliage) {
		vec2 uv = vec2(across + p.y*0.43,p.y-p.z*0.32);
		vec4 strokes = texture(brush_masks,uv*0.46);
		float sunleaf = smoothstep(0.12,0.78,strokes.r)*(0.34+0.66*n.y);
		float olive = smoothstep(0.22,0.76,strokes.g)*0.66;
		paint = pigment.rgb * mix(vec3(0.69,0.75,0.84),vec3(1.25,0.99,0.73),tree_hue);
		paint = mix(paint,paint*vec3(1.39,1.21,0.78),sunleaf);
		paint = mix(paint,paint*vec3(0.80,1.15,0.91),olive);
	} else {
		vec4 strokes = texture(brush_masks,vec2(p.y*0.32,across*1.34));
		float ridge = smoothstep(0.12,0.74,strokes.a);
		float moss = smoothstep(0.36,0.76,strokes.g)*(1.0-smoothstep(0.12,1.20,p.y));
		paint = pigment.rgb * mix(vec3(0.70,0.68,0.65),vec3(1.22,1.16,1.08),ridge);
		paint = mix(paint,vec3(0.115,0.15,0.055),moss*0.69);
	}
	ALBEDO = paint;
	ROUGHNESS = 0.96;
}
