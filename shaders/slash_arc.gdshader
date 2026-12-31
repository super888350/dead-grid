shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Style 4: Crisp glowing anime melee / action crescent slash trail.
// Works on any curved ribbon or quad mesh with UV.x along arc sweep [0..1]
// and UV.y across blade width [0..1].

uniform vec4 core_color : source_color = vec4(1.00, 0.97, 0.90, 1.0);
uniform vec4 edge_color : source_color = vec4(1.00, 0.24, 0.38, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.45;
uniform float arc_power : hint_range(0.5, 5.0) = 2.2;
uniform float intensity : hint_range(0.0, 1.35) = 1.22;
uniform float flip_uv : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float u = mix(UV.x, 1.0 - UV.x, flip_uv);
	float v = UV.y;

	// Leading sweep front travels smoothly across [0..1] while trailing edge tapers off.
	float head = progress * 1.18;
	float along = smoothstep(head - 0.72, head - 0.08, u) * (1.0 - smoothstep(head - 0.04, head + 0.05, u));

	// Tapered crescent blade width curving cleanly along u with razor outer edge.
	float arc_taper = sin(clamp(u, 0.0, 1.0) * 3.14159265);
	float curve_v = 0.5 + (arc_taper - 0.5) * 0.24;
	float half_w = max(0.04, pow(arc_taper, 0.70) * 0.40);
	float across = 1.0 - smoothstep(half_w * 0.32, half_w, abs(v - curve_v));
	float core_mask = (1.0 - smoothstep(0.0, half_w * 0.42, abs(v - (curve_v + half_w * 0.14)))) * pow(arc_taper, 0.75);

	// Subtle crisp speed streaks running inside the slash ribbon.
	float streaks = 0.86 + 0.14 * sin(v * 20.0 + u * 6.0);
	float alpha_fade = pow(clamp(1.0 - progress * 0.78, 0.0, 1.0), 0.70);
	float shape = clamp(along * across * streaks, 0.0, 1.0);
	float hot = clamp(core_mask * arc_power * 0.55, 0.0, 1.0);

	float safe_int = min(max(intensity, 0.0), 1.35);
	vec3 col = mix(edge_color.rgb, core_color.rgb, hot) * safe_int;
	ALBEDO = col;
	ALPHA = clamp(shape * alpha_fade * 0.94, 0.0, 1.0);
}
