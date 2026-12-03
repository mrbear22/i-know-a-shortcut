shader_type canvas_item;
// Trailer post effects: whip-pan blur, impact aberration, flash, fade, grade.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 blur_dir = vec2(0.0);
uniform float zoom_blur = 0.0;
uniform float aberration = 0.0;
uniform float flash = 0.0;
uniform float fade = 0.0;
uniform float vignette = 0.42;
uniform float saturation = 1.14;
uniform float contrast = 1.06;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = vec3(0.0);
	const int N = 14;
	for (int i = 0; i < N; i++) {
		float k = float(i) / float(N - 1) - 0.5;
		vec2 p = uv + blur_dir * k + (uv - 0.5) * zoom_blur * k;
		vec2 ca = (uv - 0.5) * aberration * 0.025;
		col.r += texture(screen_tex, p + ca).r;
		col.g += texture(screen_tex, p).g;
		col.b += texture(screen_tex, p - ca).b;
	}
	col /= float(N);
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	float v = smoothstep(0.95, 0.25, length((uv - 0.5) * vec2(1.25, 1.0)));
	col *= mix(1.0, v, vignette);
	col = mix(col, vec3(1.0), flash);
	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(col, 1.0);
}
