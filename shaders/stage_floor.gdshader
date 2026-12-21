// Floor: neon grid that scrolls toward the player at cube speed, red on the left,
// blue on the right, a bright strip where the beat lands. Brightens on the kick.
shader_type spatial;
render_mode unshaded;

uniform vec3 base_color : source_color = vec3(0.015, 0.01, 0.04);
uniform vec3 left_color : source_color = vec3(1.0, 0.2, 0.25);
uniform vec3 right_color : source_color = vec3(0.15, 0.55, 1.0);
uniform float scroll = 0.0;            // metres travelled toward the player
uniform float cell = 1.0;
uniform float hit_z = -0.7;
uniform float pulse = 0.0;
uniform float fade_dist = 40.0;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 g = vec2(world.x, world.z - scroll) / cell;
	vec2 d = abs(fract(g - 0.5) - 0.5) / max(fwidth(g), vec2(1e-4)) / 1.5;
	float line = 1.0 - min(min(d.x, d.y), 1.0);
	float fade = clamp(1.0 + world.z / fade_dist, 0.0, 1.0);
	vec3 neon = mix(left_color, right_color, smoothstep(-0.6, 0.6, world.x));
	float strip = exp(-abs(world.z - hit_z) * 40.0);
	ALBEDO = base_color
		+ neon * line * fade * (0.35 + 0.9 * pulse)
		+ vec3(0.9) * strip * step(abs(world.x), 1.2);
}
