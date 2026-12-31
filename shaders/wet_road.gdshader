shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Style 4: Sun-warmed cracked Tokyo asphalt with optional painted texture blend,
// subtle mossy curb edges, organic sunlit puddle sheen, and scattered fallen sakura petals.

uniform vec4 base_color : source_color = vec4(0.42, 0.39, 0.40, 1.0);
uniform vec4 puddle_color : source_color = vec4(0.46, 0.42, 0.56, 1.0);
uniform vec4 moss_color : source_color = vec4(0.32, 0.46, 0.28, 1.0);
uniform vec4 petal_color : source_color = vec4(0.98, 0.72, 0.80, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.28;
uniform float time_scale : hint_range(0.0, 4.0) = 1.0;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float use_texture : hint_range(0.0, 1.0) = 0.0;
uniform float uv_scale : hint_range(0.02, 1.0) = 0.14;
uniform float moss_amount : hint_range(0.0, 1.0) = 0.25;
uniform float petal_amount : hint_range(0.0, 1.0) = 0.42;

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

	// Warm cracked Tokyo asphalt texture (sampled in world space so chunk stretches never distort grain).
	vec3 tex_rgb = texture(albedo_tex, wp * uv_scale).rgb;
	float grain = vnoise(wp * 4.2) * 0.55 + vnoise(wp * 11.5) * 0.45;
	float patch_n = vnoise(wp * 0.13) * 0.62 + vnoise(wp * 0.31) * 0.38;
	float crack_n = abs(vnoise(wp * 0.85 + vec2(3.1, 7.4)) - 0.5);
	float fine_crack = (1.0 - smoothstep(0.0, 0.028, crack_n)) * 0.22;

	// Lift legacy dark base colors gently so the road feels warm sunlit concrete/slate, not tar mud.
	vec3 lifted_base = mix(vec3(0.36, 0.34, 0.37), base_color.rgb, 0.55);
	vec3 proc_col = lifted_base * (0.90 + grain * 0.20) - vec3(fine_crack * 0.32);
	vec3 dry_col = mix(proc_col, tex_rgb * mix(vec3(1.0), vec3(1.06, 0.99, 0.95), 0.35), use_texture);

	// Subtle anime-painted moss dusting near random curb/crack pockets.
	float moss_mask = smoothstep(0.68, 0.84, vnoise(wp * 0.28 + vec2(11.7, 2.3))) * (0.45 + fine_crack * 2.2);
	moss_mask = clamp(moss_mask * moss_amount, 0.0, 0.62);
	dry_col = mix(dry_col, moss_color.rgb * (0.85 + grain * 0.25), moss_mask);

	// Faint scattered fallen cherry blossom petals on the warm asphalt.
	vec2 pcell = floor(wp * 2.8);
	vec2 puv = fract(wp * 2.8) - 0.5;
	float rnd = hash21(pcell + vec2(17.1, 41.3));
	vec2 off = vec2(hash21(pcell + 3.7) - 0.5, hash21(pcell + 9.2) - 0.5) * 0.62;
	float petal_d = length((puv - off) * vec2(1.0, 1.6));
	float petal_on = step(0.84, rnd) * (1.0 - smoothstep(0.07, 0.14, petal_d)) * petal_amount;
	dry_col = mix(dry_col, petal_color.rgb, petal_on * 0.72);

	// Sunlit shallow puddle sheen with soft sky-tinted lavender-peach reflection.
	float puddle = smoothstep(0.58, 0.76, patch_n) * wetness;
	float ripple = (vnoise(wp * 1.45 + vec2(TIME * 0.28 * time_scale, -TIME * 0.19 * time_scale)) - 0.5) * 0.035 * puddle;
	vec3 wet_col = mix(dry_col * 0.78, puddle_color.rgb * 1.12 + vec3(ripple), 0.55);

	ALBEDO = mix(dry_col, wet_col, puddle * 0.66);
	ROUGHNESS = mix(0.84 - grain * 0.10, 0.13, puddle);
	METALLIC = mix(0.02, 0.22, puddle);
	SPECULAR = mix(0.30, 0.88, puddle);
}
