class_name NoteBomb
## Builds bombs: a shared low-poly orb and material. Cutting one breaks the combo and drains energy.

const RADIUS := 0.15

static var _mesh: SphereMesh
static var _mat: ShaderMaterial


static func make() -> MeshInstance3D:
	if _mesh == null:
		_mesh = SphereMesh.new()
		_mesh.radius = RADIUS
		_mesh.height = RADIUS * 2.0
		_mesh.radial_segments = 16
		_mesh.rings = 8
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://shaders/note_bomb.gdshader")
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
