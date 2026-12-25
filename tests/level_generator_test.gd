extends SceneTree
## Live map generation from a bare song: SongAnalyzer decodes groove_132.ogg ahead of a simulated
## player (lead-in, then 72-90 fps frames), LevelGenerator places notes on the detected beats.
##   godot --headless --xr-mode off --path . -s res://tests/level_generator_test.gd
## Notes must land within 40 ms of the song's real beats, be placed at least 2 s before they're
## due, thin out in the quiet breakdown, and the per-frame cost is printed.

const FrameCosts := preload("res://tests/helpers/frame_costs.gd")
const SONG := "res://tests/fixtures/songs/groove_132.ogg"   # made by groove_132.py next to it
const BPM := 132.0
const FIRST_BEAT := 2.0
const GROOVE := [8.0, 18.0]     # s, full drums (after the detector has warmed up)
const BREAKDOWN := [18.5, 22.0] # s, hats and pad only
const LEAD_IN := 4.0            # s before the song starts, as SongPlayer does
const LOOKAHEAD := 3.0          # s the analysis runs ahead of the player
const MAX_HOPS := 4             # analysis slices per frame: 4x real time while catching up
const TOLERANCE := 0.04         # s
const MIN_LEAD := 2.0           # s a note must be known before its beat
const FRAME_BUDGET_US := 1000

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("GENERATOR FAIL: " + what)


func _init() -> void:
	var stream := AudioStreamOggVorbis.load_from_file(SONG)
	check(stream != null and stream.get_length() > 25.0, "fixture song loads")
	var lv := Level.new()
	lv.song_path = SONG
	var an := SongAnalyzer.new(stream)
	var costs := FrameCosts.new()
	var leads := _play(lv, an, costs)
	for i in FrameCosts.PASSES - 1:
		_play(Level.new(), SongAnalyzer.new(stream), costs)

	var beat := 60.0 / BPM
	var worst := 0.0
	var times := PackedFloat32Array()
	for n in lv.notes:
		var k := roundf((n.time - FIRST_BEAT) / beat)
		worst = maxf(worst, absf(n.time - (FIRST_BEAT + k * beat)))
		if times.is_empty() or n.time - times[-1] > 0.001:
			times.append(n.time)
	var gaps_ok := true
	for i in range(1, times.size()):
		gaps_ok = gaps_ok and times[i] - times[i - 1] > beat * 0.6
	var min_lead := INF
	for l in leads:
		min_lead = minf(min_lead, l)
	var groove := _per_beat(times, GROOVE, beat)
	var quiet := _per_beat(times, BREAKDOWN, beat)
	print("GENERATOR bpm %.2f conf %.2f  notes %d (%d bombs)  first at %.2f s  worst beat error %.0f ms  min lead %.2f s" % [
		an.detector.bpm, an.detector.confidence, lv.note_count(), lv.notes.size() - lv.note_count(),
		times[0] if times.size() else -1.0, worst * 1000.0, min_lead])
	print("GENERATOR beats with notes: groove %.0f %%, breakdown %.0f %%" % [groove * 100.0, quiet * 100.0])
	print("GENERATOR cost per frame (analysis + generation): %s" % costs.summary())
	check(absf(an.detector.bpm - BPM) <= 1.0, "tempo %.2f" % an.detector.bpm)
	check(lv.note_count() >= 25, "only %d notes" % lv.note_count())
	check(times.size() > 0 and times[0] < 6.0, "first note too late")
	check(worst <= TOLERANCE, "a note is %.0f ms off the beat" % (worst * 1000.0))
	check(gaps_ok, "two decisions for one beat")
	check(min_lead >= MIN_LEAD, "a note was placed only %.2f s before its beat" % min_lead)
	check(groove > quiet + 0.2, "breakdown not sparser: %.2f vs %.2f" % [quiet, groove])
	# frames are capped by time (SongAnalyzer max_usec), not by work: judge the 99th percentile
	check(costs.percentile(0.99) < FRAME_BUDGET_US, "p99 frame over %d us" % FRAME_BUDGET_US)
	print("GENERATOR %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


## Runs the whole song past `an` into `lv` and times every frame. Returns how long before its beat each note was placed.
func _play(lv: Level, an: SongAnalyzer, costs: FrameCosts) -> PackedFloat32Array:
	lv.go_time = 0.0
	var gen := LevelGenerator.new(lv, 7)
	var rng := RandomNumberGenerator.new()
	rng.seed = 132
	var leads := PackedFloat32Array()
	var frame := 0
	var now := -LEAD_IN
	while now < an.length:
		var t0 := Time.get_ticks_usec()
		an.analyse_until(now + LOOKAHEAD, MAX_HOPS)
		var added := gen.extend(an.detector, an.heard, an.loudness, now + MIN_LEAD)
		costs.add(frame, Time.get_ticks_usec() - t0)
		for i in range(lv.notes.size() - added, lv.notes.size()):
			leads.append(lv.notes[i].time - now)
		frame += 1
		now += rng.randf_range(1.0 / 90.0, 1.0 / 72.0)
	return leads


## Share of the song's beats in [from, to) that got a note.
func _per_beat(times: PackedFloat32Array, span: Array, beat: float) -> float:
	var hit := 0
	for t in times:
		if t >= span[0] and t < span[1]:
			hit += 1
	return hit / ((span[1] - span[0]) / beat)
