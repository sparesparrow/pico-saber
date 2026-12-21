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
##   sabers     5 000          2        1024²     blade_base, blade_tip (empties; blade runs along -Z)
##   stage      5 000          2        1024²
##   terrain   20 000          2        1024²
## A .glb in any other area fails: add the area here, with its budget, first.

const ROOT := "res://assets"
const TRIANGLES := {"notes": 500, "sabers": 5000, "stage": 5000, "terrain": 20000}
const MAX_MATERIALS := 2
const MAX_TEXTURE := 1024
const MARKERS := {"sabers": ["blade_base", "blade_tip"]}

static var _scenes: Dictionary = {}     # path -> PackedScene, loaded once


static func path(area: String, asset: String) -> String:
	return ROOT.path_join(area).path_join(asset + ".glb")


## A new instance of assets/<area>/<asset>.glb, or null when there is no such file.
static func model(area: String, asset: String) -> Node3D:
	var p := path(area, asset)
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
