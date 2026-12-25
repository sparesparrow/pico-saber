// Flow line between two notes: a glowing ribbon that always turns its flat side to the eye, bent along a
// cubic Bezier in lane space. UV.y runs 0..1 from the first note to the second, UV.x is the ribbon's side (0/1).
// It rises to its height exactly like the cubes do (NoteSpawner.move), so its ends stay on them.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(1.0);
uniform float intensity = 0.8;
uniform float width = 0.04;             // metres, half the ribbon
uniform vec2 p0;                        // lane positions: first note, its handle, second handle, second note
uniform vec2 p1;
uniform vec2 p2;
uniform vec2 p3;
uniform float depth = 1.0;              // metres between the two notes
uniform float hit_z = -0.7;
uniform float jump = 10.0;              // metres before hit_z where notes reach their steady speed
uniform float flight = 13.0;            // metres their whole flight would be at that speed
uniform float rise = 0.4;               // part of the flight after which it is at full height
uniform float low_y = 0.8;

varying float world_z;

vec3 along(float t, float node_z) {
	float s = 1.0 - t;
	vec2 xy = s * s * s * p0 + 3.0 * s * s * t * p1 + 3.0 * s * t * t * p2 + t * t * t * p3;
	float z = node_z - depth * t;
	float left = 1.0 - clamp((1.0 - (hit_z - z) / flight) / rise, 0.0, 1.0);
	return vec3(xy.x, xy.y - (xy.y - low_y) * left * left, z);
}

void vertex() {
	float node_z = MODEL_MATRIX[3].z;
	vec3 here = along(UV.y, node_z);
	vec3 dir = along(UV.y + 0.01, node_z) - along(UV.y - 0.01, node_z);
	vec3 side = cross(normalize(dir), normalize(CAMERA_POSITION_WORLD - here));
	here += side / max(length(side), 0.05) * width * (UV.x * 2.0 - 1.0);
	world_z = here.z;
	VERTEX = here - MODEL_MATRIX[3].xyz;
}

void fragment() {
	float core = 1.0 - abs(UV.x * 2.0 - 1.0);
	float near = 1.0 - smoothstep(hit_z, hit_z + 0.5, world_z);       // gone once it passed the player
	float far = smoothstep(hit_z - jump, hit_z - jump * 0.8, world_z);
	ALBEDO = mix(tint, vec3(1.0), core * core * 0.5);
	ALPHA = clamp(core * intensity * near * far, 0.0, 1.0);
}
