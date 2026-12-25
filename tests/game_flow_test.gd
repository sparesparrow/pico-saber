extends SceneTree
## A bare song through the game: GameFlow lists it, the song menu starts it as a live map, the
## SongPlayer generates notes on its beats and the spawner flies them in; a retry keeps the map
## made so far and carries on after it. The clock is simulated (headless audio never plays).
##   godot --headless --xr-mode off --path . -s res://tests/game_flow_test.gd

const SONGS := "res://tests/fixtures/songs"
const BPM := 132.0
const FIRST_BEAT := 2.0
const FPS := 90.0

var failures := 0
var main


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("FLOW FAIL: " + what)


func _init() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)


func _process(_d: float) -> bool:
	_run()
	return true


func _run() -> void:
	var bare := GameFlow.bare_songs(SONGS)
	check(bare.size() == 2 and bare[0].title == "groove_132" and bare[0].live, "bare songs listed: %s" % [bare.map(func(s): return s.title)])
	check(GameFlow.bare_songs("res://tests/fixtures/levels").is_empty(), "folders with a map are not bare songs")

	var flow: GameFlow = main.flow
	flow._songs = bare
	flow._show_songs(0)
	flow.on_menu_chosen(0)                        # the first song …
	flow.on_menu_chosen(0)                        # … difficulty "Live map"
	var lv := flow.level
	var player := flow.music as SongPlayer
	check(LevelGenerator.is_live(lv) and lv.notes.is_empty(), "a live level starts empty")
	check(player != null and player.analyzer != null, "SongPlayer generates the map")
	check(absf(lv.length - 30.0) < 0.5 and lv.song_offset == 0.0, "level ends with the song, chart time = song time")

	var spawned := _play(flow, player, 12.0)
	var kept := lv.notes.size()
	print("FLOW live map: %d notes by 12 s, %d spawned, worst beat error %.0f ms, beat_len %.4f s" % [
		kept, spawned, _worst(lv) * 1000.0, player.beat_len()])
	check(spawned >= 12, "only %d cubes flew in" % spawned)
	check(_worst(lv) <= 0.04, "a note is off the beat")
	check(absf(player.beat_len() - 60.0 / BPM) < 0.005, "beat_len follows the song")

	flow.start_level(lv)                          # retry
	player = flow.music as SongPlayer
	check(player.analyzer != null and lv.notes.size() == kept, "retry keeps the %d notes" % kept)
	_play(flow, player, 20.0)
	var ordered := true
	for i in range(1, lv.notes.size()):
		ordered = ordered and lv.notes[i].time >= lv.notes[i - 1].time
	print("FLOW retry: %d notes by 20 s, in order %s" % [lv.notes.size(), ordered])
	check(lv.notes.size() > kept and ordered, "retry carries on after the kept notes")
	main.free()
	print("FLOW %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


## Runs the live map and the spawner from the lead-in to `until` song seconds; returns cubes spawned.
func _play(flow: GameFlow, player: SongPlayer, until: float) -> int:
	var spawned := 0
	var frame := 0
	var now := -SongPlayer.LEAD_IN
	while now < until:
		player.advance_live(now)
		var before := flow.spawner.next_note
		flow.spawner.spawn_until(GameFlow.chart_time(now, flow.level) + flow.spawner.spawn_time())
		spawned += flow.spawner.next_note - before
		frame += 1
		now = -SongPlayer.LEAD_IN + frame / FPS
	return spawned


func _worst(lv: Level) -> float:
	var beat := 60.0 / BPM
	var worst := 0.0
	for n in lv.notes:
		worst = maxf(worst, absf(n.time - (FIRST_BEAT + roundf((n.time - FIRST_BEAT) / beat) * beat)))
	return worst
