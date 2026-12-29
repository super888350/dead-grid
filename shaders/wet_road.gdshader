shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 base_color : source_color = vec4(0.11, 0.12, 0.15, 1.0);
uniform vec4 puddle_color : source_color = vec4(0.16, 0.20, 0.27, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.65;
uniform float time_scale : hint_range(0.0, 4.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 cell = floor(wp * 0.18);
	float n = hash21(cell);
	vec2 gv = fract(wp * 0.18) - 0.5;
	float puddle = smoothstep(0.45, 0.18, length(gv) + (n - 0.5) * 0.22) * wetness;
	float ripple = sin(length(gv) * 42.0 - TIME * 5.0 * time_scale + n * 12.0) * 0.04 * puddle;
	float crack = smoothstep(0.025, 0.0, abs(fract(wp.x * 0.09 + n * 0.4) - 0.5)) * 0.04;

	ALBEDO = mix(base_color.rgb - crack, puddle_color.rgb + ripple, puddle * 0.55);
	ROUGHNESS = mix(0.86, 0.12, puddle);
	METALLIC = mix(0.05, 0.35, puddle);
}
