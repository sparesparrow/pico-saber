// Bomb: dark metal orb with a pulsing hot rim and a glowing equator band. Don't cut it.
shader_type spatial;

uniform vec3 glow : source_color = vec3(0.85, 0.85, 1.0);

varying vec3 obj;

void vertex() {
	obj = normalize(VERTEX);
}

void fragment() {
	float pulse = 0.55 + 0.45 * sin(TIME * 12.0);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float band = 1.0 - smoothstep(0.04, 0.09, abs(obj.y));
	float seam = 1.0 - smoothstep(0.03, 0.07, abs(obj.x));
	ALBEDO = vec3(0.04, 0.035, 0.05);
	METALLIC = 0.9;
	ROUGHNESS = 0.3;
	EMISSION = glow * (rim * 1.4 * pulse + max(band, seam) * 1.6 * pulse);
}
