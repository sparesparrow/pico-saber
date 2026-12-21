extends SceneTree
## Custom level loader: v2 and v3 difficulty files from handmade fixtures (no real maps in the repo).
##   godot --headless --xr-mode off --path . -s res://tests/level_loader_test.gd
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("LOADER FAIL: " + what)

func _init() -> void:
	var songs := LevelLoader.list_songs("res://tests/fixtures/levels")
	check(songs.size() == 2, "two songs, got %d" % songs.size())
	var two: Dictionary = songs[1] if songs[0].title == "Fixture Three" else songs[0]
	check(two.title == "Fixture Two" and two.bpm == 120.0, "v2 info")
	check(two.difficulties.map(func(d): return d.name) == ["Easy", "Expert"], "Standard only, easy first")
	var lv := LevelLoader.load_level(two, two.difficulties[1])
	check(lv.note_count() == 3 and lv.notes.size() == 4, "v2 notes + bomb")
	check(is_equal_approx(lv.notes[0].time, 2.0), "beat 4 at 120 BPM = 2 s")
	check(lv.notes[0].cut == Vector2(0, -1), "cut 1 = down")
	check(lv.notes.any(func(n): return n.kind == "bomb" and n.x == 3 and n.y == 2), "bomb cell")
	check(lv.notes.any(func(n): return n.kind == "note" and n.cut == Vector2.ZERO), "cut 8 = dot")
	check(lv.walls.size() == 2 and lv.walls[1].y == 2 and lv.walls[1].width == 4, "v2 crouch wall")
	check(is_equal_approx(lv.length, 6.5), "length to end of last wall, got %s" % lv.length)

	var three: Dictionary = songs[0] if songs[0].title == "Fixture Three" else songs[1]
	var lv3 := LevelLoader.load_level(three, three.difficulties[0])
	check(lv3.note_count() == 2 and lv3.notes.size() == 3, "v3 notes + bomb")
	check(is_equal_approx(lv3.notes[0].time, 0.8), "beat 2 at 150 BPM = 0.8 s")
	check(lv3.notes[0].cut.is_equal_approx(Vector2(-0.7071, -0.7071)), "cut 6 = down-left")
	check(lv3.walls.size() == 1 and lv3.walls[0].height == 5, "v3 wall")

	var gen := LevelGenerator.procedural(120.0)
	check(gen.note_count() > 80 and gen.walls.size() >= 2, "built-in level has notes and walls")
	check(gen.notes.any(func(n): return n.kind == "bomb"), "built-in level has bombs")
	print("LOADER %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
