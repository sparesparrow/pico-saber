// Tunnel frames and side lasers: vertex colour, brightened on the kick,
// tinted by flash_color for a moment when the combo breaks.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float pulse = 0.0;
uniform vec3 flash_color : source_color = vec3(1.0, 0.1, 0.1);
uniform float flash = 0.0;

void fragment() {
	vec3 c = mix(COLOR.rgb, flash_color, flash);
	ALBEDO = c * (0.3 + 1.3 * pulse + 0.8 * flash);
}
