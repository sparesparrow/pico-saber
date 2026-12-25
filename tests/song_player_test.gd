extends SceneTree
## SongPlayer's live map on a 3-minute song at a steady 90 fps: the analysis must stay at least
## 2 s ahead of the player for the whole song, notes must sit on the real beats, and a retry must
## keep the notes already made. The clock is simulated (headless audio never plays), and every
## frame's analysis + generation cost is measured.
##   godot --headless --xr-mode off --path . -s res://tests/song_player_test.gd

const FrameCosts := preload("res://tests/helpers/frame_costs.gd")
const SONG := "res://tests/fixtures/songs/groove_132_3min.ogg"   # made by groove_132.py
const BPM := 132.0
const FIRST_BEAT := 2.0
const FPS := 90.0
const FLIGHT := 2.0             # s a note is in view before its beat
const MIN_AHEAD := 2.0
const TOLERANCE := 0.04
const FRAME_BUDGET_US := 1000

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("SONGPLAYER FAIL: " + what)


func _init() -> void:
	var p := SongPlayer.from_file(SONG, 120.0)
	var length := p.get_stream_length()
	check(length > 170.0, "3-minute fixture loads (%.1f s)" % length)
	var lv := Level.new()
	lv.go_time = 0.0
	lv.song_path = SONG
	p.generate_into(lv, FLIGHT)
	check(is_equal_approx(lv.length, length), "live level ends with the song")

	var costs := FrameCosts.new()
	var min_ahead := INF
	var min_ahead_at := 0.0
	var frame := 0
	var now := -SongPlayer.LEAD_IN
	while now < length:
		var t0 := Time.get_ticks_usec()
		p.advance_live(now)
		costs.add(frame, Time.get_ticks_usec() - t0)
		var ahead := p.analyzer.heard - now
		if now >= 0.0 and not p.analyzer.is_done() and ahead < min_ahead:
			min_ahead = ahead
			min_ahead_at = now
		frame += 1
		now = -SongPlayer.LEAD_IN + frame / FPS
	for i in FrameCosts.PASSES - 1:
		_time_again(costs)

	var beat := 60.0 / BPM
	var worst := 0.0
	for n in lv.notes:
		var k := roundf((n.time - FIRST_BEAT) / beat)
		worst = maxf(worst, absf(n.time - (FIRST_BEAT + k * beat)))
	var notes := lv.note_count()
	print("SONGPLAYER %.0f s song at %.0f fps: analysis at least %.2f s ahead (tightest at %.1f s)  bpm %.2f  notes %d  worst beat error %.0f ms" % [
		length, FPS, min_ahead, min_ahead_at, p.bpm, notes, worst * 1000.0])
	print("SONGPLAYER cost per frame: %s; total %.2f s CPU for %.0f s of song" % [costs.summary(), costs.total() / 1e6, length])
	check(min_ahead >= MIN_AHEAD, "analysis fell to %.2f s ahead at %.1f s" % [min_ahead, min_ahead_at])
	check(absf(p.bpm - BPM) <= 1.0, "beat_len follows the detected tempo (%.2f)" % p.bpm)
	check(notes > 250, "only %d notes in 3 minutes" % notes)
	check(worst <= TOLERANCE, "a note is %.0f ms off the beat" % (worst * 1000.0))
	# frames are capped by time (ANALYSIS_USEC), not by work: judge the 99th percentile
	check(costs.percentile(0.99) < FRAME_BUDGET_US, "p99 frame over %d us" % FRAME_BUDGET_US)

	# retry: the notes made so far stay, the rest is generated after them
	var kept := lv.notes.size()
	p.restart()
	now = -SongPlayer.LEAD_IN
	while now < 20.0:
		p.advance_live(now)
		now += 1.0 / FPS
	check(lv.notes.size() == kept, "retry changed the finished map (%d -> %d)" % [kept, lv.notes.size()])
	p.free()
	print("SONGPLAYER %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


## The same song and frames on a fresh player and level, only to time them.
func _time_again(costs: FrameCosts) -> void:
	var p := SongPlayer.from_file(SONG, 120.0)
	p.generate_into(Level.new(), FLIGHT)
	for frame in costs.size():
		var t0 := Time.get_ticks_usec()
		p.advance_live(-SongPlayer.LEAD_IN + frame / FPS)
		costs.add(frame, Time.get_ticks_usec() - t0)
	p.free()
