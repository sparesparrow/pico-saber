class_name ObstacleWall
## Builds walls to dodge with the head: a shared unit box scaled to size, one shared material.
## set_hot() lights all walls red while the head is inside one.

static var _mesh: BoxMesh
static var _mat: ShaderMaterial


static func make(size: Vector3) -> MeshInstance3D:
	if _mesh == null:
		_mesh = BoxMesh.new()
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://shaders/obstacle_wall.gdshader")
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	mi.scale = size
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func set_hot(amount: float) -> void:
	if _mat:
		_mat.set_shader_parameter("hot", amount)
