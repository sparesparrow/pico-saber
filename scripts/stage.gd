class_name Stage
extends Node3D
## Neon tunnel the cubes fly through: scrolling grid floor, frames rushing toward the player,
## side lasers and a horizon sun. Everything brightens on the kick (beat(song_time, beat_len)).
## flash() tints the lasers for a moment, used when the combo breaks.
## Blender set pieces join when their .glb exists (AssetLibrary): the player's platform, a skyline beyond
## the fog, PILLARS_PER_SIDE beat pillars per side glowing in the saber colours, and arches whose ring
## swells 1.0–1.0 + RING_KICK on the kick. A missing model just leaves the built-in tunnel.

const LENGTH := 48.0            # how far the tunnel reaches
const FRAME_GAP := 4.0
const WIDTH := 6.0
const HEIGHT := 4.4
const PLATFORM_POS := Vector3(0, 0, 0.4)   # under the player's feet (camera z)
const PILLARS_PER_SIDE := 6
const PILLAR_X := 4.2                      # outside the 6 m tunnel; pillars are 0.97 m wide
const PILLAR_FIRST_Z := -6.0
const PILLAR_GAP := 7.0
const ARCHES_Z := [-20.0, -40.0]           # the first stands where notes appear (NoteSpawner.SPAWN_DIST at most)
const RING_KICK := 0.08
const SKYLINE_TINT := Color(0.5, 0.42, 0.78)   # multiplies the ridge's vertex colours toward the violet sky

var speed := 8.0                # m/s, the cube speed, so the world moves with the notes
var hit_z := -0.7
var colors: Array = [Color.RED, Color.BLUE]
var accent := Color(0.6, 0.3, 1.0)

var _floor_mat := ShaderMaterial.new()
var _neon_mat := ShaderMaterial.new()
var _sun_mat := ShaderMaterial.new()
var _frames: Array[MeshInstance3D] = []
var _flash := 0.0
var platform: Node3D                             # null without its model, like each set piece
var skyline: Node3D
var pillars: Array[Node3D] = []
var rings: Array[Node3D] = []                    # the arches' rings, scaled on the kick
var _glow_mats: Array[StandardMaterial3D] = []   # pillar and arch glow, brightened on the kick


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
	_sun_mat.set_shader_parameter("glow", accent)
	_sun_mat.set_shader_parameter("radial", true)
	_sun_mat.set_shader_parameter("falloff", 1.6)
	var sun := QuadMesh.new()
	sun.size = Vector2(26, 26)
	_add_mesh(sun, _sun_mat, Vector3(0, 3.0, -LENGTH - 2.0))
	_add_set_pieces()


## Call every frame with the music clock.
func beat(song_time: float, beat_len: float, delta: float) -> void:
	var since_kick := fposmod(song_time, beat_len)
	var pulse := exp(-since_kick * 7.0)
	var scroll := song_time * speed
	_floor_mat.set_shader_parameter("scroll", scroll)
	_floor_mat.set_shader_parameter("pulse", pulse)
	_neon_mat.set_shader_parameter("pulse", pulse)
	_flash = maxf(_flash - delta * 2.5, 0.0)
	_neon_mat.set_shader_parameter("flash", _flash)
	_sun_mat.set_shader_parameter("intensity", 0.35 + 0.25 * pulse)
	var shift := fposmod(scroll, FRAME_GAP)
	for i in _frames.size():
		_frames[i].position.z = -LENGTH + i * FRAME_GAP + shift
	for r in rings:
		r.scale = Vector3.ONE * (1.0 + RING_KICK * pulse)
	for m in _glow_mats:
		m.emission_energy_multiplier = 0.4 + 2.0 * pulse


func flash(c: Color) -> void:
	_neon_mat.set_shader_parameter("flash_color", c)
	_flash = 1.0


func _add_set_pieces() -> void:
	platform = AssetLibrary.model("terrain", "stage_platform")
	if platform:
		platform.position = PLATFORM_POS
		AssetLibrary.override(platform, "emissive", AssetLibrary.tinted(platform, "emissive", accent, 1.2))
		_add_model(platform)

	skyline = AssetLibrary.model("terrain", "skyline_ridge")
	if skyline:
		for name in ["body", "emissive"]:          # far beyond the fog's end: draw it unfogged
			var m := AssetLibrary.find_material(skyline, name) as BaseMaterial3D
			if m:
				var clear := m.duplicate() as BaseMaterial3D
				clear.disable_fog = true
				if name == "body":
					clear.albedo_color = SKYLINE_TINT
				AssetLibrary.override(skyline, name, clear)
		_add_model(skyline)

	for side in [0, 1]:
		var glow: StandardMaterial3D = null
		for i in PILLARS_PER_SIDE:
			var pillar := AssetLibrary.model("stage", "beat_pillar")
			if pillar == null:
				break
			if glow == null:
				glow = _glow(pillar, colors[side])
			AssetLibrary.override(pillar, "emissive", glow)
			pillar.position = Vector3((side * 2 - 1) * PILLAR_X, 0, PILLAR_FIRST_Z - i * PILLAR_GAP)
			pillars.append(pillar)
			_add_model(pillar)

	var arch_glow: StandardMaterial3D = null
	for z: float in ARCHES_Z:
		var arch := AssetLibrary.model("stage", "pulse_arch")
		if arch == null:
			break
		if arch_glow == null:
			arch_glow = _glow(arch, accent)
		AssetLibrary.override(arch, "emissive", arch_glow)
		arch.position = Vector3(0, 0, z)
		var ring := arch.find_child("ring", true, false) as Node3D
		if ring:
			rings.append(ring)
		_add_model(arch)


## One shared copy of the model's emissive material in `color`, pulsed by beat().
func _glow(model: Node3D, color: Color) -> StandardMaterial3D:
	var m := AssetLibrary.tinted(model, "emissive", color, 1.0)
	if m:
		_glow_mats.append(m)
	return m


func _add_model(model: Node3D) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)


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
	var purple := accent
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
