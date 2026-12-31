shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque;

// Style 4: Crisp dark-plum / espresso anime ink outline with subtle distance scaling
// so foreground characters read hand-inked without turning distant geometry muddy.

uniform vec4 outline_color : source_color = vec4(0.11, 0.08, 0.14, 1.0);
uniform float outline_thickness : hint_range(0.0, 0.05) = 0.011;
uniform float distance_scale_factor : hint_range(0.0, 0.12) = 0.028;
uniform float max_distance_mult : hint_range(1.0, 3.0) = 1.75;

void vertex() {
	if (outline_thickness > 0.0001) {
		vec3 mv_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float cam_dist = length(mv_pos);
		float dist_mult = clamp(0.78 + cam_dist * distance_scale_factor, 0.72, max_distance_mult);
		float n_len = length(NORMAL);
		if (n_len > 0.0001) {
			VERTEX += (NORMAL / n_len) * (outline_thickness * dist_mult);
		}
	}
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
