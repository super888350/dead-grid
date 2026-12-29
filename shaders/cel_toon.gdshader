shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_toon, specular_toon;

uniform vec4 albedo_color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 rim_color : source_color = vec4(0.35, 0.45, 0.65, 1.0);
uniform float rim_power : hint_range(1.0, 8.0) = 3.2;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.25;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.78;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = albedo_color.rgb;
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;

	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - ndv, rim_power) * rim_strength;
	EMISSION = emission_color.rgb * emission_energy + rim_color.rgb * rim;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// Crisp 3-band comic cel shading that stays readable in night flashlight beams
	float band = smoothstep(-0.08, 0.02, ndl) * 0.55 + smoothstep(0.35, 0.45, ndl) * 0.45;
	float atten_band = smoothstep(0.02, 0.12, ATTENUATION) * clamp(ATTENUATION, 0.0, 1.0);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR / PI * (0.14 + band * 0.92) * atten_band;
	float spec = step(0.82, max(0.0, dot(normalize(LIGHT + VIEW), NORMAL))) * (1.0 - roughness_val) * 0.35;
	SPECULAR_LIGHT += LIGHT_COLOR * spec * atten_band;
}
