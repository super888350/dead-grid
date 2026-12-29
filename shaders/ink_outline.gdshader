shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque;

uniform vec4 outline_color : source_color = vec4(0.05, 0.06, 0.09, 1.0);
uniform float outline_thickness : hint_range(0.0, 0.12) = 0.028;

void vertex() {
	// Distance-friendly crisp inverted-hull comic ink outline
	VERTEX += NORMAL * outline_thickness;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
