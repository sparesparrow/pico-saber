class_name Saber
extends Node3D
## Lightsaber held at the controller's aim pose: metal hilt, white-hot core, additive halo
## and a short ribbon trail behind the swing. The blade runs along local -Z for LENGTH metres from BASE_Z.
## The hilt is the Blender model assets/sabers/saber_hilt.glb, its accent glowing in the hand colour, placed so its
## blade_base marker sits at BASE_Z; without the file it is the built-in metal cylinder and ring.

const LENGTH := 1.0
const BASE_Z := -0.05           # where the blade leaves the hilt
const HILT_GLOW := 2.0          # emission energy of the model's accent
const TRAIL_FRAMES := 10        # ~0.11 s at 90 Hz
const TRAIL_FROM := 0.25        # trail covers the blade from here to the tip

var color: Color
var _trail_mesh := ImmediateMesh.new()
var _trail: Array[PackedVector3Array] = []   # [base, tip] in world space, newest first

static var _glow_shader: Shader = preload("res://shaders/additive_glow.gdshader")


func _init(c: Color) -> void:
	color = c


func _ready() -> void:
	if not _add_hilt_model():
		var metal := StandardMaterial3D.new()
		metal.albedo_color = Color(0.22, 0.22, 0.26)
		metal.metallic = 0.8
		metal.roughness = 0.35
		_add_cylinder(0.019, 0.019, 0.17, 0.045, metal)
		var ring := StandardMaterial3D.new()
		ring.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.albedo_color = color.lightened(0.2)
		_add_cylinder(0.022, 0.022, 0.012, -0.045, ring)

	var core := StandardMaterial3D.new()
	core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.albedo_color = color.lerp(Color.WHITE, 0.7)
	_add_cylinder(0.008, 0.011, LENGTH, BASE_Z - LENGTH / 2.0, core)

	var halo := ShaderMaterial.new()
	halo.shader = _glow_shader
	halo.set_shader_parameter("glow", color)
	halo.set_shader_parameter("intensity", 0.9)
	halo.set_shader_parameter("falloff", 2.5)
	_add_cylinder(0.032, 0.036, LENGTH + 0.03, BASE_Z - LENGTH / 2.0, halo)

	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	trail_mat.disable_fog = true
	var trail := MeshInstance3D.new()
	trail.mesh = _trail_mesh
	trail.material_override = trail_mat
	trail.top_level = true                       # vertices are already in world space
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)


func _process(_delta: float) -> void:
	_update_trail()


## Hilt end and tip of the blade in world space.
func segment() -> Array[Vector3]:
	var t := global_transform
	return [t * Vector3(0, 0, BASE_Z), t * Vector3(0, 0, BASE_Z - LENGTH)]


## The Blender hilt with its accent in the hand colour; false when the model is missing.
func _add_hilt_model() -> bool:
	var hilt := AssetLibrary.model("sabers", "saber_hilt")
	if hilt == null:
		return false
	var base := hilt.find_child("blade_base", true, false)
	if base:
		hilt.position = Vector3(0, 0, BASE_Z) - AssetLibrary.local_transform(hilt, base).origin
	AssetLibrary.override(hilt, "hilt_accent", AssetLibrary.tinted(hilt, "hilt_accent", color, HILT_GLOW))
	for mi: MeshInstance3D in hilt.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hilt)
	return true


func _add_cylinder(top: float, bottom: float, height: float, z: float, mat: Material) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.rotation_degrees.x = -90                  # cylinder Y axis -> local -Z
	mi.position.z = z
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _update_trail() -> void:
	var t := global_transform
	_trail.push_front(PackedVector3Array([t * Vector3(0, 0, BASE_Z - LENGTH * TRAIL_FROM), t * Vector3(0, 0, BASE_Z - LENGTH)]))
	if _trail.size() > TRAIL_FRAMES:
		_trail.pop_back()
	_trail_mesh.clear_surfaces()
	if _trail.size() < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _trail.size():
		var k := 1.0 - float(i) / (_trail.size() - 1)
		var c := color.lerp(Color.WHITE, 0.25 * k)
		_trail_mesh.surface_set_color(Color(c.r, c.g, c.b, 0.0))
		_trail_mesh.surface_add_vertex(_trail[i][0])
		_trail_mesh.surface_set_color(Color(c.r, c.g, c.b, 0.55 * k * k))
		_trail_mesh.surface_add_vertex(_trail[i][1])
	_trail_mesh.surface_end()
