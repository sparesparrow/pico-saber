class_name SliceFx
extends Node3D
## What a hit looks like: the cube splits along the swing plane into two halves that fly apart
## with glowing cut faces, plus a burst of sparks in the swing direction.

const HALF_LIFE := 0.9
const SPARK_POOL := 4

var _halves: Array[Dictionary] = []          # {node, vel, axis, spin, age, scale}
var _sparks: Array[CPUParticles3D] = []
var _next_spark := 0


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.012, 0.07)            # streak, aligned with its velocity
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.disable_fog = true
	quad.material = mat
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	for i in SPARK_POOL:
		var p := CPUParticles3D.new()
		p.mesh = quad
		p.emitting = false
		p.one_shot = true
		p.amount = 28
		p.lifetime = 0.4
		p.explosiveness = 1.0
		p.spread = 40.0
		p.initial_velocity_min = 2.5
		p.initial_velocity_max = 6.0
		p.gravity = Vector3(0, -7.0, 0)
		p.damping_min = 2.0
		p.damping_max = 4.0
		p.particle_flag_align_y = true
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.4
		p.color_ramp = fade
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.08
		add_child(p)
		_sparks.append(p)


## Splits `cube` along the plane through its centre with world normal `normal`; `swing` is the blade velocity.
func slice(cube: MeshInstance3D, normal: Vector3, swing: Vector3, color: Color) -> void:
	var xf := cube.global_transform
	var local_n := (xf.basis.inverse() * normal).normalized()
	var push := swing.normalized() if swing.length() > 0.01 else Vector3.DOWN
	for s in [-1.0, 1.0]:
		var mat := (cube.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		mat.set_shader_parameter("cut_plane", Vector4(local_n.x * s, local_n.y * s, local_n.z * s, 0.0))
		var half := MeshInstance3D.new()
		half.mesh = cube.mesh
		half.material_override = mat
		half.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(half)
		half.global_transform = xf
		var axis := push.cross(normal * s)
		_halves.append({
			"node": half,
			"vel": normal * s * 2.0 + push * 1.5 + Vector3(0, 0.8, 0.8),
			"axis": axis.normalized() if axis.length() > 0.01 else Vector3.RIGHT,
			"spin": 7.0,
			"age": 0.0,
			"scale": half.scale,
		})
	sparks(xf.origin, push, color)
	cube.queue_free()


func sparks(at: Vector3, dir: Vector3, color: Color) -> void:
	var p := _sparks[_next_spark]
	_next_spark = (_next_spark + 1) % _sparks.size()
	p.global_position = at
	p.direction = dir
	p.color = color.lerp(Color.WHITE, 0.4)
	p.restart()
	p.emitting = true


func _process(delta: float) -> void:
	for i in range(_halves.size() - 1, -1, -1):
		var h: Dictionary = _halves[i]
		var n: Node3D = h.node
		h.age += delta
		h.vel += Vector3.DOWN * 9.8 * delta
		n.position += h.vel * delta
		n.rotate(h.axis, h.spin * delta)
		var left: float = HALF_LIFE - h.age
		if left < 0.3:
			n.scale = h.scale * maxf(left / 0.3, 0.01)
		if left <= 0.0:
			n.queue_free()
			_halves.remove_at(i)


func clear() -> void:
	for h in _halves:
		(h.node as Node3D).queue_free()
	_halves.clear()
