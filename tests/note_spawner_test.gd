extends SceneTree
## NoteSpawner timing: every cube reaches HIT_Z exactly on its beat at the level's note speed,
## jumps lead_time() ahead, and the song offset shifts the chart against the song clock (GameFlow.chart_time).
##   godot --headless --xr-mode off --path . -s res://tests/note_spawner_test.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("SPAWNER FAIL: " + what)


func near(a: float, b: float, what: String, tol := 1e-4) -> void:
	check(absf(a - b) < tol, "%s: expected %s, got %s" % [what, b, a])


## Plays `lv` on `sp` at 72-90 fps from `from` to `to` chart seconds, reading the song clock through
## GameFlow.chart_time. Records how far each frame is off a cube that moves at `njs` and hits HIT_Z
## exactly on its beat, plus spawn positions and per-frame speeds.
func play(sp: NoteSpawner, lv: Level, from: float, to: float, njs: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	sp.reset(lv)
	var spawn_z := {}
	var beat_err := 0.0
	var speeds: Array[float] = []
	var last := {}                       # node -> [song_time, z]
	var song := from + lv.song_offset
	while song < to + lv.song_offset:
		song += 1.0 / rng.randf_range(72.0, 90.0)
		var now := GameFlow.chart_time(song, lv)
		sp.spawn_until(now + sp.spawn_time())
		sp.move(now, 0.0)
		for c in sp.cubes:
			if c.arrive - now > sp.lead_time():
				continue                  # still rushing in
			var z: float = (c.node as Node3D).position.z
			if not spawn_z.has(c.node):
				spawn_z[c.node] = z
			if last.has(c.node) and song > last[c.node][0]:
				speeds.append((z - last[c.node][1]) / (song - last[c.node][0]))
			last[c.node] = [song, z]
			# extrapolate this frame at the expected NJS to the beat's song time (chart beat + song offset)
			beat_err = maxf(beat_err, absf(z + njs * (c.arrive + lv.song_offset - song) - NoteSpawner.HIT_Z))
	return {"spawn_z": spawn_z.values(), "beat_err": beat_err, "speeds": speeds}


func _initialize() -> void:
	var sp := NoteSpawner.new()
	root.add_child(sp)

	# Built-in level: unchanged, 8 m/s from 20 m out, 2.5 s ahead.
	var built_in := LevelGenerator.procedural(120.0)
	sp.reset(built_in)
	near(sp.speed, NoteSpawner.SPEED, "built-in speed")
	near(sp.lead_time(), 2.5, "built-in lead 20 m / 8 m/s")

	# v2 fixture Expert: NJS 16, reaction 0.75 s (see level_loader_test), song offset 0.25 s.
	var two: Dictionary = LevelLoader.list_songs("res://tests/fixtures/levels").filter(func(s): return s.title == "Fixture Two")[0]
	var lv := LevelLoader.load_level(two, two.difficulties[1])
	sp.reset(lv)
	near(sp.speed, 16.0, "custom level flies at its NJS")
	near(sp.lead_time(), 0.75, "lead = reaction time")
	var r := play(sp, lv, -1.0, 4.0, 16.0)
	near(r.beat_err, 0.0, "every cube on HIT_Z exactly on its beat")
	check(r.spawn_z.size() >= 4, "notes and bomb spawned, got %d" % r.spawn_z.size())
	for z in r.spawn_z:
		# spawned within one frame of the horizon: 16 m/s * 0.75 s = 12 m before HIT_Z, minus ≤ 1/72 s of travel
		check(z <= NoteSpawner.HIT_Z - 12.0 + 16.0 / 72.0 + 1e-4 and z >= NoteSpawner.HIT_Z - 12.0 - 1e-4, "jump starts 12 m out, got %s" % z)
	var steady: bool = r.speeds.all(func(v): return absf(v - 16.0) < 1e-3)
	check(steady and not r.speeds.is_empty(), "cubes move at 16 m/s every frame")

	# Song offset: the audio runs 0.25 s ahead of the chart, so the note on beat 4 (chart 2.0 s)
	# is on HIT_Z when the song clock reads 2.25 s.
	near(GameFlow.chart_time(2.25, lv), 2.0, "song 2.25 s = chart 2.0 s")
	sp.reset(lv)
	var now := GameFlow.chart_time(2.25, lv)
	sp.spawn_until(now + sp.lead_time())
	sp.move(now, 0.0)
	var first: Dictionary = sp.cubes.filter(func(c): return is_equal_approx(c.arrive, 2.0))[0]
	near((first.node as Node3D).position.z, NoteSpawner.HIT_Z, "beat-4 note on HIT_Z at song 2.25 s")
	near(GameFlow.chart_time(1.0, built_in), 1.0, "no offset on the built-in level")

	# A note rises from the bottom row to its own, and is there, upright and larger, on its beat.
	near(NoteSpawner.height_at(1.8, 0.0), NoteSpawner.LANES_Y[0], "flight starts at the bottom row")
	near(NoteSpawner.height_at(1.8, NoteSpawner.RISE), 1.8, "risen before the beat")
	var cube: Node3D = first.node
	near(cube.position.y, first.at.y, "at its height on the beat")
	near(cube.rotation.z, NoteCube.cut_rotation(first.cut), "upright on the beat")
	check(cube.scale.x > NoteCube.SCALE * (1.0 + NoteSpawner.POP), "swells as its beat comes")
	sp.reset(lv)
	sp.spawn_until(2.0)
	sp.move(2.0 - sp.spawn_time(), 0.0)
	near((sp.cubes[0].node as Node3D).position.z, NoteSpawner.HIT_Z - 16.0 * sp.spawn_time() - NoteSpawner.RUSH_DIST, "appears far out")

	# Flow lines start on their first note's beat and leave after their second.
	var flow := Level.new()
	for t in [1.0, 1.5, 4.0]:
		flow.add_note(t, 1, 0, 0, Vector2.DOWN)
	flow.add_note(1.5, 2, 0, 1, Vector2.DOWN)
	flow.finish()
	check(flow.arcs.size() == 1 and flow.arcs[0].added, "joins one hand's notes, not over a pause: %d" % flow.arcs.size())
	sp.reset(flow)
	sp.spawn_until(1.2)
	sp.move(1.0, 0.0)
	near((sp.arcs[0].node as Node3D).position.z, NoteSpawner.HIT_Z, "line starts on its note")
	sp.move(1.9, 0.0)
	check(sp.arcs.is_empty(), "line gone after its second note")

	# Walls are as deep as their duration at this speed and their front reaches HIT_Z on their beat.
	sp.reset(lv)
	sp.spawn_until(lv.walls[0].time + 0.01)
	var w: Dictionary = sp.walls[0]
	near((w.node as Node3D).scale.z, lv.walls[0].duration * 16.0, "wall depth = duration × NJS")
	near(sp.wall_front(w, w.time), NoteSpawner.HIT_Z, "wall front on HIT_Z on its beat")

	# A slow level is capped: NJS 5 with a 5 s reaction time would start 25 m out; lead shrinks to 20 m / 5 m/s.
	var slow := Level.new()
	slow.note_jump_speed = 5.0
	slow.reaction_time = 5.0
	sp.reset(slow)
	near(sp.lead_time(), 4.0, "lead capped at SPAWN_DIST")

	print("SPAWNER %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
