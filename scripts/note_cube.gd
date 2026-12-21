class_name NoteCube
## Builds note cubes: one shared box mesh and one shader material per saber colour.
## The arrow on the cube face shows the cut direction; aim it with cut_rotation().

const SIZE := 0.38
const CUTS := {"down": Vector2(0, -1), "up": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}

static var _mesh: BoxMesh
static var _mats: Array[ShaderMaterial] = []


static func make(hand: int, colors: Array, cut: Vector2) -> MeshInstance3D:
	if _mesh == null:
		_mesh = BoxMesh.new()
		_mesh.size = Vector3.ONE * SIZE
		for c in colors:
			var m := ShaderMaterial.new()
			m.shader = preload("res://shaders/note_cube.gdshader")
			m.set_shader_parameter("tint", c)
			m.set_shader_parameter("half_size", SIZE / 2.0)
			_mats.append(m)
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mats[hand]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.z = cut_rotation(cut)
	return mi


## Z rotation that turns the arrow (local -Y) toward `cut` in the XY plane.
static func cut_rotation(cut: Vector2) -> float:
	return atan2(cut.x, -cut.y)
