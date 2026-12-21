// Soft additive glow without post-processing.
// Round meshes (blade halo): brightest where the surface faces the camera.
// Quads (horizon sun): radial falloff from the UV centre.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;

uniform vec3 glow : source_color = vec3(1.0);
uniform float intensity = 1.0;
uniform bool radial = false;
uniform float falloff = 2.0;

void fragment() {
	float a;
	if (radial) {
		a = clamp(1.0 - length(UV - 0.5) * 2.0, 0.0, 1.0);
	} else {
		a = abs(dot(NORMAL, VIEW));
	}
	ALBEDO = glow;
	ALPHA = clamp(pow(a, falloff) * intensity, 0.0, 1.0);
}
