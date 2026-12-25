class_name NoteArc
## Builds flow lines: a glowing ribbon from one note to the next of the same colour that shows where the saber
## goes in between. One shared strip; shaders/note_arc.gdshader bends it, so moving a line costs the CPU nothing.

const SEGMENTS := 24
const HANDLE := 1.1            # metres a full-strength note pulls the line along its cut
const STRONG := 0.85           # brightness of a line the map drew
const FAINT := 0.65            # and of one the game added

static var _mesh: ArrayMesh


## `arc` as in Level.arcs; `from` and `to` are its ends in lane space, `depth` the metres between them,
## `jump` and `flight` the metres a note covers at its speed in lead_time() and spawn_time().
static func make(arc: Dictionary, from: Vector2, to: Vector2, depth: float, jump: float, flight: float, colors: Array) -> MeshInstance3D:
	if _mesh == null:
		_mesh = _strip()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/note_arc.gdshader")
	mat.set_shader_parameter("tint", colors[arc.hand])
	mat.set_shader_parameter("intensity", FAINT if arc.added else STRONG)
	mat.set_shader_parameter("p0", from)
	mat.set_shader_parameter("p1", from + arc.pull)
	mat.set_shader_parameter("p2", to - arc.tail_pull)
	mat.set_shader_parameter("p3", to)
	mat.set_shader_parameter("depth", depth)
	mat.set_shader_parameter("jump", jump)
	mat.set_shader_parameter("flight", flight)
	mat.set_shader_parameter("hit_z", NoteSpawner.HIT_Z)
	mat.set_shader_parameter("rise", NoteSpawner.RISE)
	mat.set_shader_parameter("low_y", NoteSpawner.LANES_Y[0])
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-3, -1, -depth - 0.1), Vector3(6, 5, depth + 0.2))   # the shader moves the vertices
	return mi


static func _strip() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in SEGMENTS + 1:
		for side in 2:
			st.set_uv(Vector2(side, float(i) / SEGMENTS))
			st.add_vertex(Vector3(side, 0, i))
	return st.commit()
