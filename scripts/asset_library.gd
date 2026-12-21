class_name AssetLibrary
## Models from the Blender team, and the rules every model must pass.
##
##   assets-src/<area>/<asset>.py + .blend   Blender sources (headless generator + scene). Godot skips
##                                         this folder (assets-src/.gdignore), so .blend files never import.
##   assets/<area>/<asset>.glb             the glTF export the game loads. One file per asset, snake_case.
##
## model(area, asset) gives a fresh instance, or null when the file is missing, so the game keeps its
## code-built mesh until the .glb lands. tests/asset_library_test.gd runs problems() on every .glb:
##   area      triangles   materials   textures   markers
##   notes        500          2        1024²
##   sabers     5 000          2        1024²     blade_base, blade_tip (empties; tip straight down -Z)
##   stage      5 000          2        1024²
##   terrain   20 000          2        1024²
## A .glb in any other area fails: add the area here, with its budget, first.
##
## Wiring a model: model() it, then recolour by material name (the names come from Blender):
##   AssetLibrary.override(root, "emissive", AssetLibrary.tinted(root, "emissive", color, energy))
## part_mesh() lifts one named part out of a model, for code that needs a single MeshInstance3D
## (sliced notes). Set `enabled = false` before anything loads to see the built-in fallbacks.

const ROOT := "res://assets"
const TRIANGLES := {"notes": 500, "sabers": 5000, "stage": 5000, "terrain": 20000}
const MAX_MATERIALS := 2
const MAX_TEXTURE := 1024
const MARKERS := {"sabers": ["blade_base", "blade_tip"]}
const BLADE_MAX_TILT := 2.0    # degrees between blade_base→blade_tip and -Z (the blade Saber draws)

## false: model() returns null, so every builder uses its built-in mesh (tests, comparisons).
static var enabled := true
static var _scenes: Dictionary = {}     # path -> PackedScene, loaded once


static func path(area: String, asset: String) -> String:
	return ROOT.path_join(area).path_join(asset + ".glb")


## A new instance of assets/<area>/<asset>.glb, or null when there is no such file.
static func model(area: String, asset: String) -> Node3D:
	var p := path(area, asset)
	if not enabled:
		return null
	if not _scenes.has(p):
		if not ResourceLoader.exists(p):
			return null
		_scenes[p] = load(p)
	var scene: PackedScene = _scenes[p]
	return scene.instantiate() as Node3D if scene else null


## Areas that hold at least one model (folders under assets/), sorted.
static func areas() -> PackedStringArray:
	var out := PackedStringArray()
	if DirAccess.dir_exists_absolute(ROOT):
		for entry in ResourceLoader.list_directory(ROOT):
			if entry.ends_with("/"):
				out.append(entry.trim_suffix("/"))
	out.sort()
	return out


## Asset names (without .glb) in one area, sorted. Works in exported builds too.
static func assets(area: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := ROOT.path_join(area)
	if DirAccess.dir_exists_absolute(dir):
		for entry in ResourceLoader.list_directory(dir):
			if entry.get_extension() == "glb":
				out.append(entry.get_basename())
	out.sort()
	return out


## Every rule `root` breaks as a member of `area`; empty when it passes.
static func problems(area: String, root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if not TRIANGLES.has(area):
		out.append("unknown area '%s' (known: %s)" % [area, ", ".join(PackedStringArray(TRIANGLES.keys()))])
		return out
	var tris := 0
	var materials: Array[Material] = []
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false) \
			+ ([root] if root is MeshInstance3D else []):
		if mi.mesh == null:
			continue
		tris += mi.mesh.get_faces().size() / 3
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m and m not in materials:
				materials.append(m)
	if tris > TRIANGLES[area]:
		out.append("%d triangles, %s allows %d" % [tris, area, TRIANGLES[area]])
	if materials.size() > MAX_MATERIALS:
		out.append("%d materials, max %d" % [materials.size(), MAX_MATERIALS])
	for m in materials:
		for tex in _textures(m):
			if tex.get_width() > MAX_TEXTURE or tex.get_height() > MAX_TEXTURE:
				out.append("texture %s is %dx%d, max %d²" % [
					tex.resource_path.get_file(), tex.get_width(), tex.get_height(), MAX_TEXTURE])
	for marker: String in MARKERS.get(area, []):
		if root.find_child(marker, true, false) == null:
			out.append("missing marker node '%s'" % marker)
	if area == "sabers":
		var base := root.find_child("blade_base", true, false) as Node3D
		var tip := root.find_child("blade_tip", true, false) as Node3D
		if base and tip:
			var axis := local_transform(root, tip).origin - local_transform(root, base).origin
			var tilt := rad_to_deg(axis.angle_to(Vector3.FORWARD)) if axis.length() > 0.01 else 180.0
			if tilt > BLADE_MAX_TILT:
				out.append("blade axis blade_base→blade_tip is %.1f° off -Z, max %.0f°" % [tilt, BLADE_MAX_TILT])
	return out


## Transform of `node` in `root`'s space; works before either is in the scene tree.
static func local_transform(root: Node, node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n := node
	while n and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## The first material named `material_name` in the model, or null.
static func find_material(root: Node, material_name: String) -> Material:
	for mi in _mesh_instances(root):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m and m.resource_name == material_name:
				return m
	return null


## A copy of the model's `material_name` material in `color`: albedo, and emission when it glows.
## Null when the model has no such material.
static func tinted(root: Node, material_name: String, color: Color, emission_energy := 1.0) -> StandardMaterial3D:
	var src := find_material(root, material_name) as StandardMaterial3D
	if src == null:
		return null
	var m := src.duplicate() as StandardMaterial3D
	m.albedo_color = color
	if m.emission_enabled:
		m.emission = color
		m.emission_energy_multiplier = emission_energy
	return m


## Puts `mat` on every surface whose own material is named `material_name`; returns how many.
static func override(root: Node, material_name: String, mat: Material) -> int:
	var count := 0
	if mat == null:
		return count
	for mi in _mesh_instances(root):
		for s in mi.mesh.get_surface_count():
			var own := mi.mesh.surface_get_material(s)
			if own and own.resource_name == material_name:
				mi.set_surface_override_material(s, mat)
				count += 1
	return count


## The mesh of the part named `part`, in the model root's space; null when there is no such part.
static func part_mesh(root: Node, part: String) -> Mesh:
	var mi := root.find_child(part, true, false) as MeshInstance3D
	if mi == null or mi.mesh == null:
		return null
	var t := local_transform(root, mi)
	if t.is_equal_approx(Transform3D.IDENTITY):
		return mi.mesh
	var st := SurfaceTool.new()
	for s in mi.mesh.get_surface_count():
		st.append_from(mi.mesh, s, t)
	return st.commit()


static func _mesh_instances(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in [root] + root.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			out.append(n)
	return out


static func _textures(m: Material) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if m is BaseMaterial3D:
		for t in BaseMaterial3D.TEXTURE_MAX:
			var tex: Texture2D = (m as BaseMaterial3D).get_texture(t)
			if tex:
				out.append(tex)
	elif m is ShaderMaterial and (m as ShaderMaterial).shader:
		for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
			var v: Variant = (m as ShaderMaterial).get_shader_parameter(u.name)
			if v is Texture2D:
				out.append(v)
	return out
