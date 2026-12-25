extends SceneTree
## Custom level loader: v2, v3 and v4 difficulty files from handmade fixtures (no real maps in the repo).
## Every expected time is worked out by hand in the comment next to it.
##   godot --headless --xr-mode off --path . -s res://tests/level_loader_test.gd
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("LOADER FAIL: " + what)

func near(a: float, b: float, what: String) -> void:
	check(absf(a - b) < 1e-4, "%s: expected %s, got %s" % [what, b, a])

func song(songs: Array[Dictionary], title: String) -> Dictionary:
	for s in songs:
		if s.title == title:
			return s
	check(false, "song %s missing" % title)
	return {}

func _init() -> void:
	var songs := LevelLoader.list_songs("res://tests/fixtures/levels")
	check(songs.size() == 3, "three songs, got %d" % songs.size())
	var two := song(songs, "Fixture Two")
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

	near(lv.song_offset, 0.25, "v2 _songTimeOffset")
	near(lv.note_jump_speed, 16.0, "v2 NJS")
	near(lv.reaction_time, 0.75, "NJS 16 @120: 16*0.5*4=32>18 -> 2 beats, -0.5 offset = 1.5 beats * 0.5 s")
	check(lv.bpm_changes.size() == 1 and lv.bpm_changes[0].bpm == 120.0, "no BPM events -> one segment at Info BPM")

	# Easy: _events type 100 switches 120 -> 60 BPM at beat 9 (4.5 s); after it a beat is 1 s.
	var easy := LevelLoader.load_level(two, two.difficulties[0])
	check(easy.bpm_changes.size() == 2, "v2 BPM change segment")
	near(easy.bpm_changes[1].time, 4.5, "beat 9 at 120 BPM")
	near(easy.notes[-1].time, 3.0, "beat 6 is before the change")
	near(easy.walls[0].time, 4.0, "wall at beat 8")
	near(easy.walls[0].duration, 1.5, "wall beats 8..10 straddles the change: 0.5 s + 1 s")
	near(easy.walls[1].time, 7.5, "beat 12 = 4.5 + 3 beats at 60")
	near(easy.length, 8.5, "Easy ends at beat 13")
	near(easy.note_jump_speed, 10.0, "NJS 0 -> Easy default 10")
	near(easy.reaction_time, 1.0, "NJS 10 @120: 20>18 -> 2 beats * 0.5 s")

	var three := song(songs, "Fixture Three")
	var lv3 := LevelLoader.load_level(three, three.difficulties[0])
	check(lv3.note_count() == 2 and lv3.notes.size() == 3, "v3 notes + bomb")
	check(is_equal_approx(lv3.notes[0].time, 0.8), "beat 2 at 150 BPM = 0.8 s")
	check(lv3.notes[0].cut.is_equal_approx(Vector2(-0.7071, -0.7071)), "cut 6 = down-left")
	check(lv3.walls.size() == 1 and lv3.walls[0].height == 5, "v3 wall")
	# bpmEvents: beat 0 at 150 (same as Info, merged), beat 3 -> 300 BPM at 1.2 s.
	check(lv3.bpm_changes.size() == 2, "v3 bpmEvents: b0 merged, b3 added")
	near(lv3.notes[2].time, 1.2, "beat 3 at the change")
	near(lv3.walls[0].time, 1.4, "beat 4 = 1.2 + 0.2")
	near(lv3.walls[0].duration, 0.2, "one beat at 300 BPM")
	near(lv3.reaction_time, 0.8, "ExpertPlus default NJS 16 @150: 25.6>18 -> 2 beats * 0.4 s")
	near(lv3.song_offset, 0.0, "no offset")

	check(lv3.arcs.size() == 1 and not lv3.arcs[0].added, "v3 arc, none added")
	near(lv3.arcs[0].time, 0.8, "arc head at beat 2")
	near(lv3.arcs[0].tail_time, 1.4, "arc tail at beat 4")
	check(lv3.arcs[0].tail_x == 3 and lv3.arcs[0].tail_y == 2 and lv3.arcs[0].tail_pull.is_equal_approx(Vector2(0, -0.5 * NoteArc.HANDLE)), "arc tail cell and pull")
	check(lv.arcs.all(func(a): return a.added), "a map without arcs gets added ones")

	# v4: notes point into colorNotesData by index; timing from AudioData bpmData regions
	# (listed out of order): beats 0..4 over 0..2 s (120 BPM), beats 4..8 over 2..3 s (240 BPM).
	var four := song(songs, "Fixture Four")
	check(four.difficulties.size() == 1 and four.difficulties[0].name == "Hard", "v4 Standard only")
	var lv4 := LevelLoader.load_level(four, four.difficulties[0])
	check(lv4.note_count() == 4 and lv4.notes.size() == 5, "v4: 4 notes (bad index dropped) + bomb, got %d/%d" % [lv4.note_count(), lv4.notes.size()])
	near(lv4.notes[0].time, 1.0, "beat 2 in the 120 region")
	check(lv4.notes[0].x == 1 and lv4.notes[0].y == 0 and lv4.notes[0].hand == 0 and lv4.notes[0].cut == Vector2(0, -1), "v4 note data via i=0")
	check(lv4.notes[1].kind == "bomb" and lv4.notes[1].x == 0 and lv4.notes[1].y == 2, "v4 bomb data")
	near(lv4.notes[1].time, 1.5, "bomb at beat 3")
	near(lv4.notes[2].time, 2.0, "beat 4 starts the 240 region")
	near(lv4.notes[3].time, 2.5, "beat 6 = 2 + 2 * 0.25")
	check(lv4.notes[3].hand == 1 and lv4.notes[3].x == 3 and lv4.notes[3].cut == Vector2.ZERO, "v4 note data via i=1")
	near(lv4.notes[4].time, 3.5, "beat 10 past the last region keeps 240 BPM")
	check(lv4.walls.size() == 1 and lv4.walls[0].x == 3 and lv4.walls[0].height == 5, "v4 wall data")
	near(lv4.walls[0].duration, 0.75, "wall beats 3..5 = 0.5 + 0.25 s")
	check(lv4.bpm_changes.size() == 2 and is_equal_approx(lv4.bpm_changes[1].bpm, 240.0), "v4 regions as segments")
	check(lv4.arcs.size() == 1 and lv4.arcs[0].x == 1 and lv4.arcs[0].tail_x == 3 and lv4.arcs[0].hand == 0, "v4 arc through its side tables")
	near(lv4.arcs[0].tail_time, 2.5, "v4 arc tail at beat 6")
	near(lv4.length, 3.5, "v4 length")
	near(lv4.note_jump_speed, 18.0, "v4 NJS")
	near(lv4.reaction_time, 0.6, "NJS 18 @100 (Info BPM): 43.2, 21.6 > 18 -> 1 beat * 0.6 s")

	var built_in := LevelGenerator.procedural(120.0)
	check(built_in.bpm_changes.is_empty() and built_in.reaction_time == 0.0, "built-in level keeps the timing defaults")

	var broken := "user://loader_test_zero_bpm"
	DirAccess.make_dir_recursive_absolute(broken)
	var info := FileAccess.open(broken.path_join("Info.dat"), FileAccess.WRITE)
	info.store_string('{"_songName": "Zero", "_beatsPerMinute": 0}')
	info.close()
	check(LevelLoader.read_info(broken).get("bpm") == 120.0, "a tempo of 0 falls back to 120, or the song never ends")
	DirAccess.remove_absolute(broken.path_join("Info.dat"))
	DirAccess.remove_absolute(broken)

	var gen := LevelGenerator.procedural(120.0)
	check(gen.note_count() > 80 and gen.walls.size() >= 2, "built-in level has notes and walls")
	check(gen.notes.any(func(n): return n.kind == "bomb"), "built-in level has bombs")
	print("LOADER %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
