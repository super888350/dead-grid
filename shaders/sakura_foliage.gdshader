shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Style 4: Painterly cel-shaded cherry-blossom (sakura) foliage shader.
// Gentle Tokyo breeze vertex sway, lush blush-pink to rose-magenta gradient (calibrated for
// gl_compatibility sunset lighting so crowns stay unmistakably anime PINK, never dark plum or whiteout!),
// optional alpha-cutout canopy texture, and subtle sunset rose backlight glow.

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float use_texture : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.35;
uniform vec2 uv_scale = vec2(1.0, 1.0);

uniform vec4 color_tip : source_color = vec4(0.99, 0.60, 0.75, 1.0);
uniform vec4 color_base : source_color = vec4(0.79, 0.34, 0.52, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.60, 0.38, 0.62, 1.0);
uniform vec4 sss_color : source_color = vec4(1.00, 0.58, 0.70, 1.0);
uniform float sss_strength : hint_range(0.0, 1.5) = 0.18;

uniform float sway_strength : hint_range(0.0, 0.4) = 0.11;
uniform float sway_speed : hint_range(0.1, 4.0) = 1.55;
uniform float emission_energy : hint_range(0.0, 1.35) = 0.08;

varying float v_local_y;

void vertex() {
	v_local_y = VERTEX.y;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = world_pos.x * 0.55 + world_pos.z * 0.42 + world_pos.y * 0.25;
	float gust = sin(TIME * sway_speed + phase) * 0.65 + sin(TIME * sway_speed * 2.1 + phase * 1.7) * 0.35;
	float tip_weight = clamp((VERTEX.y + 0.8) * 0.55, 0.0, 1.0);
	VERTEX.x += gust * sway_strength * tip_weight;
	VERTEX.z += cos(TIME * sway_speed * 0.85 + phase * 1.3) * sway_strength * 0.55 * tip_weight;
	VERTEX.y += sin(TIME * sway_speed * 1.4 + phase) * sway_strength * 0.22 * tip_weight;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV * uv_scale);
	float alpha_val = mix(1.0, tex.a, use_texture);
	if (use_texture > 0.5 && alpha_val < alpha_scissor) {
		discard;
	}

	// Height gradient oriented top-bright (1.0 - UV.y for quads, v_local_y for puffs).
	float top_t = mix(clamp(v_local_y * 0.55 + 0.52, 0.0, 1.0), 1.0 - UV.y, use_texture);
	vec3 blossom_grad = mix(color_base.rgb, color_tip.rgb, top_t);
	// Soft rose tint preserves painted white petal detail without bleaching to white or turning maroon.
	vec3 blush_tint = mix(vec3(0.95, 0.58, 0.72), vec3(1.00, 0.74, 0.84), top_t);
	vec3 tex_col = tex.rgb * mix(vec3(1.0), blush_tint, 0.50);
	vec3 final_col = mix(blossom_grad, tex_col, use_texture);
	final_col = min(final_col, vec3(0.96, 0.72, 0.82));

	ALBEDO = final_col;
	ROUGHNESS = 0.84;
	METALLIC = 0.0;
	ALPHA = 1.0;

	// Soft anime pink self-glow (clamped so dusk sky never clips foliage white).
	float safe_em = min(max(emission_energy, 0.0), 0.14);
	EMISSION = final_col * safe_em;
}

void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);
	vec3 v = normalize(VIEW);

	float ndl = dot(n, l);
	float atten = clamp(ATTENUATION, 0.0, 1.0);
	float soft_wrap = clamp(ndl * 0.45 + 0.55, 0.0, 1.0);
	float cel_step = smoothstep(0.06, 0.38, ndl * atten);

	vec3 shade_col = mix(shadow_tint.rgb * 0.78, vec3(1.05, 0.88, 0.90), soft_wrap * 0.52 + cel_step * 0.48);
	vec3 contrib = ALBEDO * LIGHT_COLOR * (shade_col * 0.96) / PI;

	// Subtle warm rose subsurface backlight through petals.
	float safe_sss = min(max(sss_strength, 0.0), 0.24);
	float back = pow(max(dot(-v, l), 0.0), 2.8);
	contrib += sss_color.rgb * LIGHT_COLOR * (back * safe_sss * (0.45 + 0.55 * atten)) / PI;

	// Also apply a soft pink-preserving ceiling so stacked sun + sky never blow out white.
	DIFFUSE_LIGHT = min(DIFFUSE_LIGHT + contrib, vec3(1.12, 0.76, 0.88));
}
