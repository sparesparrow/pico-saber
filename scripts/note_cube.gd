class_name NoteCube
## Builds note cubes: one shared mesh and a shader material per saber colour and face (arrow/dot).
## The arrow shows the cut direction (aim it with cut_rotation()); a dot cube may be cut any way.
## With assets/notes/note_cube.glb the cube is the model's `body` under the note shader (so SliceFx can still
## split it) plus its `arrow` or `dot` part as a glowing child; without it, a box with the mark painted on.

const SIZE := 0.38             # edge of the model
const SCALE := 1.2             # in play: 0.46 m
const CUTS := {"down": Vector2(0, -1), "up": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}

static var _mesh: Mesh
static var _mats: Array[ShaderMaterial] = []
static var _marks: Array[Mesh] = []               # model only: [arrow, dot]
static var _mark_mat: Material


static func make(hand: int, colors: Array, cut: Vector2) -> MeshInstance3D:
	if _mesh == null:
		_load(colors)
	var dot := cut == Vector2.ZERO
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mats[hand * 2 + (1 if dot else 0)]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.z = cut_rotation(cut)
	if not _marks.is_empty():
		var mark := MeshInstance3D.new()
		mark.name = "dot" if dot else "arrow"
		mark.mesh = _marks[1 if dot else 0]
		mark.material_override = _mark_mat
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(mark)
	return mi


## Z rotation that turns the arrow (local -Y) toward `cut` in the XY plane.
static func cut_rotation(cut: Vector2) -> float:
	return atan2(cut.x, -cut.y)


static func _load(colors: Array) -> void:
	var model := AssetLibrary.model("notes", "note_cube")
	var from_model := false
	if model:
		var body := AssetLibrary.part_mesh(model, "body")
		var arrow := AssetLibrary.part_mesh(model, "arrow")
		var dot := AssetLibrary.part_mesh(model, "dot")
		if body and arrow and dot:
			_mesh = body
			_marks = [arrow, dot]
			_mark_mat = (model.find_child("arrow", true, false) as MeshInstance3D).get_active_material(0)
			from_model = true
		model.free()
	if not from_model:
		var box := BoxMesh.new()
		box.size = Vector3.ONE * SIZE
		_mesh = box
	for c in colors:
		for dot in [false, true]:
			var m := ShaderMaterial.new()
			m.shader = preload("res://shaders/note_cube.gdshader")
			m.set_shader_parameter("tint", c)
			m.set_shader_parameter("half_size", SIZE / 2.0)
			m.set_shader_parameter("dot_note", dot)
			_mats.append(m)
