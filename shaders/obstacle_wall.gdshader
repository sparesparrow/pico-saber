// Wall to dodge with the head: a faint translucent slab with bright edges.
// Edge width stays in metres whatever the node scale (a unit box scaled to size).
// `hot` brightens every wall while the player's head is inside one.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.75, 0.45, 1.0);
uniform float hot = 0.0;

varying vec3 obj;
varying vec3 size;

void vertex() {
	obj = VERTEX;
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
}

void fragment() {
	vec3 d = (0.5 - abs(obj)) * size;            // metres to the faces on each axis
	float mn = min(d.x, min(d.y, d.z));
	float mx = max(d.x, max(d.y, d.z));
	float edge_dist = d.x + d.y + d.z - mn - mx; // on a face: distance to its nearest edge
	float edge = 1.0 - smoothstep(0.015, 0.05, edge_dist);
	ALBEDO = mix(tint, vec3(1.0, 0.3, 0.3), hot);
	ALPHA = clamp(0.1 + 0.15 * hot + edge * 0.85, 0.0, 1.0);
}
