extends SceneTree
## Asset rules (see AssetLibrary): every .glb under assets/ must pass them. With no assets it still
## checks the rules themselves on code-built models, so an empty assets/ folder passes for a reason.
##   godot --headless --xr-mode off --path . -s res://tests/asset_library_test.gd
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("ASSET FAIL: " + what)

func _init() -> void:
	_check_rules()
	var count := 0
	for area in AssetLibrary.areas():
		for asset in AssetLibrary.assets(area):
			count += 1
			var node := AssetLibrary.model(area, asset)
			check(node != null, "%s does not load" % AssetLibrary.path(area, asset))
			if node:
				for p in AssetLibrary.problems(area, node):
					check(false, "%s: %s" % [AssetLibrary.path(area, asset), p])
				node.free()
	print("ASSETS %s (%d models)" % ["OK" if failures == 0 else "FAIL %d" % failures, count])
	quit(1 if failures else 0)


func _check_rules() -> void:
	check(AssetLibrary.model("notes", "no_such_asset") == null, "missing file gives null")
	check(AssetLibrary.path("sabers", "hilt") == "res://assets/sabers/hilt.glb", "path layout")

	var cube := _model([BoxMesh.new()])                            # 12 triangles
	check(AssetLibrary.problems("notes", cube).is_empty(), "small cube passes: %s" % AssetLibrary.problems("notes", cube))
	check(AssetLibrary.problems("props", cube).size() == 1, "unknown area fails")
	check(AssetLibrary.problems("sabers", cube).size() == 2, "saber without both markers fails")
	for marker in AssetLibrary.MARKERS.sabers:
		var m := Node3D.new()
		m.name = marker
		cube.get_child(0).add_child(m)                             # markers may sit anywhere below the root
	check(AssetLibrary.problems("sabers", cube).is_empty(), "saber with markers passes")
	cube.free()

	var sphere := SphereMesh.new()                                 # 64 x 32 segments: ~4 000 triangles
	var heavy := _model([sphere])
	check(AssetLibrary.problems("notes", heavy).size() == 1, "4k triangles fail as a note")
	check(AssetLibrary.problems("stage", heavy).is_empty(), "4k triangles pass as stage")
	heavy.free()

	var three := _model([BoxMesh.new(), BoxMesh.new(), BoxMesh.new()], true)
	check(AssetLibrary.problems("terrain", three).size() == 1, "three materials fail")
	three.free()

	var big := _model([BoxMesh.new()])
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(Image.create_empty(2048, 1024, false, Image.FORMAT_RGB8))
	(big.get_child(0) as MeshInstance3D).material_override = mat
	check(AssetLibrary.problems("stage", big).size() == 1, "2048 texture fails")
	big.free()


## A root with one MeshInstance3D per mesh; each gets its own material when `own_materials`.
func _model(meshes: Array, own_materials := false) -> Node3D:
	var root := Node3D.new()
	for mesh: Mesh in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		if own_materials:
			mi.material_override = StandardMaterial3D.new()
		root.add_child(mi)
	return root
