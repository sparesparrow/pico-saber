extends SceneTree
## Every builder that uses a model still works when no model loads (AssetLibrary.enabled = false):
## the built-in saber hilt, box notes, sphere bombs and the bare tunnel.
##   godot --headless --xr-mode off --path . -s res://tests/asset_library_fallback_test.gd
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("FALLBACK FAIL: " + what)

func _init() -> void:
	AssetLibrary.enabled = false                                  # before any builder caches a model


## Builders need a running tree (_ready), so everything runs on the first frame.
func _process(_d: float) -> bool:
	check(AssetLibrary.model("sabers", "saber_hilt") == null, "disabled library gives null")

	var saber := Saber.new(SaberRig.COLORS[0])
	root.add_child(saber)
	check(saber.find_child("blade_base", true, false) == null, "built-in hilt")
	var seg := saber.segment()
	check(seg[0].is_equal_approx(Vector3(0, 0, Saber.BASE_Z)) and seg[1].is_equal_approx(Vector3(0, 0, Saber.BASE_Z - Saber.LENGTH)),
		"blade along -Z from BASE_Z")
	saber.free()

	var note := NoteCube.make(0, SaberRig.COLORS, Vector2.LEFT)
	check(note.mesh is BoxMesh and note.get_child_count() == 0, "box note, mark painted by the shader")
	note.free()
	var bomb := NoteBomb.make()
	check(bomb.mesh is SphereMesh and bomb.get_child_count() == 0, "sphere bomb")
	bomb.free()

	var stage := Stage.new()
	root.add_child(stage)
	stage.beat(1.0, 0.5, 0.016)
	check(stage.pillars.is_empty() and stage.rings.is_empty() and stage.platform == null and stage.skyline == null,
		"bare tunnel")
	stage.free()
	print("FALLBACK %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
	return true
