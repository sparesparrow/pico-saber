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
	_models = count


var _models := 0

## Builders need a running tree (_ready), so they are checked on the first frame.
func _process(_d: float) -> bool:
	_check_wiring()
	print("ASSETS %s (%d models)" % ["OK" if failures == 0 else "FAIL %d" % failures, _models])
	quit(1 if failures else 0)
	return true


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
		m.position = Vector3(0, 0, -1.0 if marker == "blade_tip" else 0.0)
		cube.get_child(0).add_child(m)                             # markers may sit anywhere below the root
	check(AssetLibrary.problems("sabers", cube).is_empty(), "saber with markers passes")
	(cube.find_child("blade_tip", true, false) as Node3D).position = Vector3(0.2, 0, -1.0)   # 11° off -Z
	check(AssetLibrary.problems("sabers", cube).size() == 1, "tilted blade axis fails")
	cube.get_child(0).rotation_degrees.x = 90.0                   # markers inherit their parents' turn
	(cube.find_child("blade_tip", true, false) as Node3D).position = Vector3(0, -1.0, 0)   # local -Y turns to -Z
	check(AssetLibrary.problems("sabers", cube).is_empty(), "axis measured in the model root's space")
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


## The game's builders use the models that exist (every model is on main; the fallback test covers none).
func _check_wiring() -> void:
	if ResourceLoader.exists(AssetLibrary.path("sabers", "saber_hilt")):
		var saber := Saber.new(SaberRig.COLORS[1])
		saber.rotation_degrees = Vector3(30, -50, 10)
		root.add_child(saber)
		var base := saber.find_child("blade_base", true, false) as Node3D
		var tip := saber.find_child("blade_tip", true, false) as Node3D
		check(base != null and tip != null, "saber uses the hilt model")
		if base and tip:
			var seg := saber.segment()
			check(seg[0].distance_to(base.global_position) < 0.005, "blade starts at blade_base")
			check(rad_to_deg((seg[1] - seg[0]).angle_to(tip.global_position - base.global_position)) < AssetLibrary.BLADE_MAX_TILT,
				"blade runs along blade_base→blade_tip")
		var accent := AssetLibrary.find_material(saber, "hilt_accent")
		var glows := false
		for mi: MeshInstance3D in saber.find_children("*", "MeshInstance3D", true, false):
			for s in mi.get_surface_override_material_count():
				var m := mi.get_surface_override_material(s) as StandardMaterial3D
				glows = glows or (m != null and m.resource_name == "hilt_accent" and m.emission == SaberRig.COLORS[1])
		check(accent != null and glows, "hilt accent glows in the hand colour")
		saber.free()
	if ResourceLoader.exists(AssetLibrary.path("notes", "note_cube")):
		var arrow := NoteCube.make(0, SaberRig.COLORS, Vector2.DOWN)
		var dot := NoteCube.make(1, SaberRig.COLORS, Vector2.ZERO)
		check(arrow.get_child_count() == 1 and arrow.get_child(0).name == &"arrow", "arrow note shows the arrow part")
		check(dot.get_child_count() == 1 and dot.get_child(0).name == &"dot", "dot note shows the dot part")
		check(arrow.material_override is ShaderMaterial and not arrow.mesh is BoxMesh, "model body under the note shader (SliceFx)")
		arrow.free()
		dot.free()
	if ResourceLoader.exists(AssetLibrary.path("notes", "note_bomb")):
		var bomb := NoteBomb.make()
		check(not bomb.mesh is SphereMesh and bomb.get_child_count() == 2, "bomb is the model: body + band + fuse")
		bomb.free()
	var stage := Stage.new()
	root.add_child(stage)
	if ResourceLoader.exists(AssetLibrary.path("stage", "beat_pillar")):
		check(stage.pillars.size() == 2 * Stage.PILLARS_PER_SIDE, "%d pillars per side" % Stage.PILLARS_PER_SIDE)
		check(stage.pillars.all(func(p: Node3D) -> bool: return absf(p.position.x) >= 3.5), "pillars stand outside the tunnel")
	if ResourceLoader.exists(AssetLibrary.path("stage", "pulse_arch")):
		check(stage.rings.size() == Stage.ARCHES_Z.size(), "every arch has its ring")
		stage.beat(4.0, 0.5, 0.016)                               # on the kick
		check(stage.rings.all(func(r: Node3D) -> bool: return is_equal_approx(r.scale.x, 1.0 + Stage.RING_KICK)), "ring at 1.08 on the kick")
		stage.beat(4.49, 0.5, 0.016)                              # just before the next one
		check(stage.rings.all(func(r: Node3D) -> bool: return r.scale.x >= 1.0 and r.scale.x < 1.01), "ring back near 1.0")
	if ResourceLoader.exists(AssetLibrary.path("terrain", "skyline_ridge")):
		var unfogged := stage.skyline != null
		for mi: MeshInstance3D in stage.skyline.find_children("*", "MeshInstance3D", true, false) if stage.skyline else []:
			for s in mi.mesh.get_surface_count():
				var m := mi.get_active_material(s) as BaseMaterial3D
				unfogged = unfogged and m != null and m.disable_fog
		check(unfogged, "skyline ignores the fog")
	if ResourceLoader.exists(AssetLibrary.path("terrain", "stage_platform")):
		check(stage.platform != null and stage.platform.position == Stage.PLATFORM_POS, "platform under the player")
	stage.free()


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
