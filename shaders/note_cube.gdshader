// Note cube: beveled dark body, glowing edges, white arrow on the face toward the player
// (or a dot for "cut any way"). The arrow points along local -Y; rotate the cube around Z to aim it.
// A sliced half sets cut_plane: fragments behind the plane are dropped and the
// back faces seen through the opening glow as the hot cut surface.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.2, 0.25);
uniform float half_size = 0.19;
uniform bool dot_note = false;
uniform vec4 cut_plane = vec4(0.0);    // xyz = object-space normal, keep dot(p, n) >= w; zero = whole cube

varying vec3 obj;

void vertex() {
	obj = VERTEX;
}

float arrow_mask(vec2 f) {
	// chevron pointing down, f in -1..1 across the face
	float w = (f.y + 0.5) * 0.85;
	float d = max(max(-0.5 - f.y, f.y - 0.22), abs(f.x) - w);
	float aa = fwidth(d);
	return 1.0 - smoothstep(-aa, aa, d);
}

float dot_mask(vec2 f) {
	float d = length(f) - 0.28;
	float aa = fwidth(d);
	return 1.0 - smoothstep(-aa, aa, d);
}

void fragment() {
	if (dot(obj, cut_plane.xyz) < cut_plane.w) {
		discard;
	}
	if (!FRONT_FACING) {
		ALBEDO = vec3(0.0);
		EMISSION = mix(tint, vec3(1.0), 0.55) * 1.8;
	} else {
		vec3 a = abs(obj) / half_size;
		float mx = max(a.x, max(a.y, a.z));
		float mn = min(a.x, min(a.y, a.z));
		float edge = a.x + a.y + a.z - mx - mn;   // 0 at a face centre, 1 on an edge
		float bevel = smoothstep(0.72, 0.88, edge);
		float rim = smoothstep(0.88, 0.96, edge);
		float arrow = (obj.z > 0.0 && a.z > 0.995) ? (dot_note ? dot_mask(obj.xy / half_size) : arrow_mask(obj.xy / half_size)) : 0.0;
		ALBEDO = mix(mix(tint * 0.5, tint * 0.18, bevel), vec3(1.0), arrow);
		ROUGHNESS = mix(0.3, 0.6, bevel);
		METALLIC = 0.25;
		EMISSION = tint * (0.18 + rim * 2.2) + vec3(arrow * 1.4);
	}
}
