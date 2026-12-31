shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Style 4: Modern Anime Multi-Band Cel Shader (Genshin Impact / Guilty Gear Strive)
// Warm golden sunlight vs cool violet-blue shadow tinting, crisp anime specular band,
// subtle rim glow, optional albedo texture, and clamped emission for gl_compatibility.

uniform vec4 albedo_color : source_color = vec4(0.85, 0.85, 0.88, 1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float use_texture : hint_range(0.0, 1.0) = 0.0;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec2 uv_offset = vec2(0.0, 0.0);

uniform vec4 sun_tint : source_color = vec4(1.06, 0.98, 0.87, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.56, 0.52, 0.78, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.82, 0.72, 1.0);
uniform float rim_power : hint_range(1.0, 8.0) = 3.2;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.28;

uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.65;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.0;

uniform float specular_strength : hint_range(0.0, 1.5) = 0.36;
uniform float specular_size : hint_range(0.01, 0.5) = 0.14;
uniform float cel_softness : hint_range(0.01, 0.25) = 0.045;
uniform float shadow_threshold : hint_range(-0.3, 0.5) = 0.06;
uniform float highlight_threshold : hint_range(0.2, 0.95) = 0.54;

void fragment() {
	vec2 uv_t = UV * uv_scale + uv_offset;
	vec3 tex_rgb = texture(albedo_tex, uv_t).rgb;
	vec3 base_rgb = mix(albedo_color.rgb, albedo_color.rgb * tex_rgb, use_texture);

	ALBEDO = base_rgb;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;

	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	float rim = pow(1.0 - ndv, rim_power) * rim_strength;
	// Clamp emission cleanly so glowing anime details pop without blowing out white.
	float safe_emission = min(max(emission_energy, 0.0), 1.35);
	float safe_rim = min(rim, 0.85);
	EMISSION = emission_color.rgb * safe_emission + rim_color.rgb * safe_rim;
}

void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);
	vec3 v = normalize(VIEW);

	float ndl = dot(n, l);
	float atten = clamp(ATTENUATION, 0.0, 1.0);
	float lit_ndl = mix(-0.35, ndl, atten);

	// Crisp 3-band anime ramp: cool violet shadow -> warm midtone -> bright golden highlight.
	float mid_band = smoothstep(shadow_threshold - cel_softness, shadow_threshold + cel_softness, lit_ndl);
	float hi_band = smoothstep(highlight_threshold - cel_softness, highlight_threshold + cel_softness, lit_ndl);

	vec3 shadow_col = shadow_tint.rgb * 0.52;
	vec3 mid_col = mix(shadow_tint.rgb * 0.72, sun_tint.rgb * 0.86, 0.68);
	vec3 hi_col = sun_tint.rgb * 1.12;
	vec3 cel_tint = mix(shadow_col, mix(mid_col, hi_col, hi_band), mid_band);

	if (LIGHT_IS_DIRECTIONAL) {
		// Subtle cool-to-warm bounce even on shadow faces so anime forms stay luminous.
		float bounce = clamp(-ndl * 0.35 + 0.35, 0.0, 0.5);
		vec3 bounced = mix(cel_tint, cel_tint + shadow_tint.rgb * 0.16 * bounce, 1.0 - mid_band);
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * bounced / PI;
	} else {
		// Local lights (vending machines, streetlamps, muzzle flashes) illuminate without raising dark ambient.
		float local_band = smoothstep(0.0, 0.22, ndl) * 0.72 + smoothstep(0.45, 0.68, ndl) * 0.38;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (local_band * atten * sun_tint.rgb) / PI;
	}

	// Crisp stepped anime specular band (hair/jacket/metal highlight feel).
	vec3 h_raw = l + v;
	float h_len = length(h_raw);
	if (h_len > 0.0001) {
		vec3 h = h_raw / h_len;
		float ndh = max(0.0, dot(n, h));
		float gloss = 1.0 - roughness_val * 0.78;
		float spec_thresh = clamp(1.0 - specular_size * (0.35 + gloss * 0.85), 0.55, 0.992);
		float spec_band = smoothstep(spec_thresh - 0.025, spec_thresh + 0.025, ndh);
		float spec_amp = specular_strength * (0.28 + metallic_val * 0.72) * (0.45 + gloss * 0.55);
		vec3 spec_tint = mix(vec3(1.0, 0.96, 0.90), ALBEDO * 1.15, metallic_val * 0.6);
		SPECULAR_LIGHT += LIGHT_COLOR * spec_tint * (spec_band * spec_amp * mid_band * atten);
	}
}
