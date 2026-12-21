class_name NoteBomb
## Builds bombs: a shared orb under the bomb shader (dark metal, pulsing rim). Cutting one breaks the combo
## and drains energy. With assets/notes/note_bomb.glb the orb is the model's `body`, and its glowing `band`
## and `fuse` ride along as children; without it, a low-poly sphere.

const RADIUS := 0.15

static var _mesh: Mesh
static var _mat: ShaderMaterial
static var _parts: Array[Dictionary] = []          # model only: {mesh, material}


static func make() -> MeshInstance3D:
	if _mesh == null:
		_load()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for p in _parts:
		var part := MeshInstance3D.new()
		part.mesh = p.mesh
		part.material_override = p.material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(part)
	return mi


static func _load() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/note_bomb.gdshader")
	var model := AssetLibrary.model("notes", "note_bomb")
	if model:
		_mesh = AssetLibrary.part_mesh(model, "body")
		if _mesh:
			for name in ["band", "fuse"]:
				var mesh := AssetLibrary.part_mesh(model, name)
				if mesh:
					var mat := (model.find_child(name, true, false) as MeshInstance3D).get_active_material(0)
					_parts.append({"mesh": mesh, "material": mat})
		model.free()
	if _mesh == null:
		var sphere := SphereMesh.new()
		sphere.radius = RADIUS
		sphere.height = RADIUS * 2.0
		sphere.radial_segments = 16
		sphere.rings = 8
		_mesh = sphere
