shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 base_color : source_color = vec4(0.16, 0.17, 0.20, 1.0);
uniform vec4 puddle_color : source_color = vec4(0.11, 0.14, 0.19, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.45;
uniform float time_scale : hint_range(0.0, 4.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	// Layered natural asphalt grain + large organic wet sheen patches (no bullseye rings!)
	float grain = vnoise(wp * 5.2) * 0.55 + vnoise(wp * 14.0) * 0.45;
	float patch_n = vnoise(wp * 0.14) * 0.65 + vnoise(wp * 0.34) * 0.35;
	float puddle = smoothstep(0.62, 0.78, patch_n) * wetness;
	float tar_seam = smoothstep(0.02, 0.0, abs(fract(wp.x * 0.071 + vnoise(wp * 0.25) * 0.08) - 0.5)) * 0.04;
	float shimmer = (vnoise(wp * 1.6 + vec2(TIME * 0.35 * time_scale, -TIME * 0.22 * time_scale)) - 0.5) * 0.03 * puddle;

	vec3 dry_col = base_color.rgb * (0.86 + grain * 0.28) - vec3(tar_seam);
	vec3 wet_col = puddle_color.rgb + vec3(shimmer);
	ALBEDO = mix(dry_col, wet_col, puddle * 0.68);
	ROUGHNESS = mix(0.88 - grain * 0.1, 0.14, puddle);
	METALLIC = mix(0.02, 0.25, puddle);
	SPECULAR = mix(0.32, 0.85, puddle);
}
