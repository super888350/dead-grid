shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 albedo_color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 rim_color : source_color = vec4(0.35, 0.48, 0.72, 1.0);
uniform float rim_power : hint_range(1.0, 8.0) = 3.0;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.22;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.72;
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
	// Rich stylized 3D shading (soft wrap + gentle cel contour) so geometry reads unmistakably 3D
	float ndl = dot(NORMAL, LIGHT);
	float soft_lambert = clamp(ndl * 0.62 + 0.38, 0.0, 1.0);
	float step_accent = smoothstep(0.08, 0.36, ndl) * 0.32;
	float atten = clamp(ATTENUATION, 0.0, 1.0);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (0.16 + (soft_lambert * 0.68 + step_accent) * atten) / PI;

	vec3 h = normalize(LIGHT + VIEW);
	float spec_pow = mix(8.0, 72.0, 1.0 - roughness_val);
	float spec = pow(max(0.0, dot(NORMAL, h)), spec_pow) * (0.18 + metallic_val * 0.55) * (1.0 - roughness_val * 0.7);
	SPECULAR_LIGHT += LIGHT_COLOR * spec * atten;
}
