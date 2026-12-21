class_name Stage
extends Node3D
## Neon tunnel the cubes fly through: scrolling grid floor, frames rushing toward the player,
## side lasers and a horizon sun. Everything brightens on the kick (beat(song_time, beat_len)).
## flash() tints the lasers for a moment, used when the combo breaks.

const LENGTH := 48.0            # how far the tunnel reaches
const FRAME_GAP := 4.0
const WIDTH := 6.0
const HEIGHT := 4.4

var speed := 8.0                # m/s, the cube speed, so the world moves with the notes
var hit_z := -0.7
var colors: Array = [Color.RED, Color.BLUE]

var _floor_mat := ShaderMaterial.new()
var _neon_mat := ShaderMaterial.new()
var _sun_mat := ShaderMaterial.new()
var _frames: Array[MeshInstance3D] = []
var _flash := 0.0


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.008, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.4, 0.7)
	env.ambient_light_energy = 0.5
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.04, 0.015, 0.09)
	env.fog_density = 1.0
	env.fog_depth_begin = 6.0
	env.fog_depth_end = LENGTH
	env.fog_depth_curve = 1.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 25, 0)
	key.light_color = Color(0.85, 0.8, 1.0)
	add_child(key)

	_floor_mat.shader = preload("res://shaders/stage_floor.gdshader")
	_floor_mat.set_shader_parameter("left_color", colors[0])
	_floor_mat.set_shader_parameter("right_color", colors[1])
	_floor_mat.set_shader_parameter("hit_z", hit_z)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(WIDTH, LENGTH + 4.0)
	_add_mesh(floor_mesh, _floor_mat, Vector3(0, 0, -LENGTH / 2.0 + 2.0))

	_neon_mat.shader = preload("res://shaders/stage_neon.gdshader")
	var frame_mesh := _frame_mesh()
	var z := -LENGTH
	while z < 2.0:
		_frames.append(_add_mesh(frame_mesh, _neon_mat, Vector3(0, 0, z)))
		z += FRAME_GAP
	_add_mesh(_laser_mesh(), _neon_mat, Vector3.ZERO)

	_sun_mat.shader = preload("res://shaders/additive_glow.gdshader")
	_sun_mat.set_shader_parameter("glow", Color(0.75, 0.2, 0.9))
	_sun_mat.set_shader_parameter("radial", true)
	_sun_mat.set_shader_parameter("falloff", 1.6)
	var sun := QuadMesh.new()
	sun.size = Vector2(26, 26)
	_add_mesh(sun, _sun_mat, Vector3(0, 3.0, -LENGTH - 2.0))


## Call every frame with the music clock.
func beat(song_time: float, beat_len: float, delta: float) -> void:
	var since_kick := fmod(song_time, beat_len)
	var pulse := exp(-since_kick * 7.0)
	var scroll := song_time * speed
	_floor_mat.set_shader_parameter("scroll", scroll)
	_floor_mat.set_shader_parameter("pulse", pulse)
	_neon_mat.set_shader_parameter("pulse", pulse)
	_flash = maxf(_flash - delta * 2.5, 0.0)
	_neon_mat.set_shader_parameter("flash", _flash)
	_sun_mat.set_shader_parameter("intensity", 0.35 + 0.25 * pulse)
	var shift := fmod(scroll, FRAME_GAP)
	for i in _frames.size():
		_frames[i].position.z = -LENGTH + i * FRAME_GAP + shift


func flash(c: Color) -> void:
	_neon_mat.set_shader_parameter("flash_color", c)
	_flash = 1.0


func _add_mesh(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## One tunnel frame: a rectangle with chamfered top corners, red on the left, blue on the right.
func _frame_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := WIDTH / 2.0
	var top := HEIGHT
	var c := 0.8
	var purple: Color = colors[0].lerp(colors[1], 0.5)
	_bar(st, Vector3(-w, 0, 0), Vector3(-w, top - c, 0), colors[0])
	_bar(st, Vector3(w, 0, 0), Vector3(w, top - c, 0), colors[1])
	_bar(st, Vector3(-w, top - c, 0), Vector3(-w + c, top, 0), colors[0].lerp(purple, 0.5))
	_bar(st, Vector3(w, top - c, 0), Vector3(w - c, top, 0), colors[1].lerp(purple, 0.5))
	_bar(st, Vector3(-w + c, top, 0), Vector3(w - c, top, 0), purple)
	return st.commit()


## Long beams along the tunnel edges.
func _laser_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := WIDTH / 2.0
	for s in [-1.0, 1.0]:
		var col: Color = colors[0] if s < 0.0 else colors[1]
		_bar(st, Vector3(s * w, 0.02, 2.0), Vector3(s * w, 0.02, -LENGTH), col)
		_bar(st, Vector3(s * 1.25, 0.015, 2.0), Vector3(s * 1.25, 0.015, -LENGTH), col.darkened(0.3))
	return st.commit()


## Square beam from a to b, 6 cm thick.
func _bar(st: SurfaceTool, a: Vector3, b: Vector3, col: Color) -> void:
	var dir := (b - a).normalized()
	var up := Vector3.FORWARD if absf(dir.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP
	var u := dir.cross(up).normalized() * 0.03
	var v := dir.cross(u).normalized() * 0.03
	var corners := [u + v, u - v, -u - v, -u + v]
	st.set_color(col)
	for i in 4:
		var c0: Vector3 = corners[i]
		var c1: Vector3 = corners[(i + 1) % 4]
		for p in [a + c0, b + c0, b + c1, a + c0, b + c1, a + c1]:
			st.add_vertex(p)
