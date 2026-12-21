extends SceneTree
## SongClock: smooth, never-backwards song time from a raw audio position that steps once per mix chunk
## and jitters, sampled at jittery VR frame rates (72-90 fps). Then BeatSynth and SongPlayer run live for a moment.
##   godot --headless --xr-mode off --path . -s res://tests/song_clock_test.gd

const CHUNK := 1024.0 / 44100.0  # s per mix chunk
const RUN := 20.0                # s of simulated play per case
const LIVE_FRAMES := 60

var failures := 0
var rng := RandomNumberGenerator.new()
var _synth: BeatSynth
var _player: SongPlayer
var _last := {}                  # node -> last song_time()
var _frames := 0
var _report := ""


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("CLOCK FAIL: " + what)


## Feeds `raw_at(true_time)` to a fresh clock at 72-90 fps for RUN seconds.
## Returns {backwards, max_err (after the first second, vs true time), max_step (s per frame)}.
func simulate(raw_at: Callable, start_true := 0.0) -> Dictionary:
	var clock := SongClock.new()
	var t := start_true
	var prev := -INF
	var out := {"backwards": 0, "max_err": 0.0, "max_step": 0.0}
	while t < start_true + RUN:
		var dt := 1.0 / rng.randf_range(72.0, 90.0)
		t += dt
		var now := clock.update(raw_at.call(t), int(t * 1e6))
		if now < prev:
			out.backwards += 1
		if prev > -INF:
			out.max_step = maxf(out.max_step, now - prev)
		if t > start_true + 1.0:
			out.max_err = maxf(out.max_err, absf(now - t))
		prev = now
	return out


func _initialize() -> void:
	rng.seed = 7

	# Audio position that only moves per chunk, plus time-since-last-mix with ±3 ms scheduling jitter.
	var chunky := simulate(func(t): return floorf(t / CHUNK) * CHUNK + fmod(t, CHUNK) + rng.randf_range(-0.003, 0.003))
	check(chunky.backwards == 0, "jittery raw: clock ran backwards %d times" % chunky.backwards)
	check(chunky.max_err < 0.002, "jittery raw: within 2 ms of true time, got %.4f" % chunky.max_err)
	check(chunky.max_step < 0.016, "jittery raw: no frame jumps more than ~1 frame, got %.4f" % chunky.max_step)

	# Raw that only steps once per chunk (no time-since-last-mix): lags by half a chunk on average.
	var stair := simulate(func(t): return floorf(t / CHUNK) * CHUNK)
	check(stair.backwards == 0, "stepped raw: never backwards")
	check(stair.max_err < CHUNK, "stepped raw: within one chunk, got %.4f" % stair.max_err)

	# Raw 0.1 s behind (an output latency that just got reported): the clock eases back, never backwards.
	var late := simulate(func(t): return t - (0.1 if t > 5.0 else 0.0))
	check(late.backwards == 0, "raw falls behind: never backwards")
	_report = "jitter_err=%.2fms stair_err=%.2fms max_step=%.2fms" % [chunky.max_err * 1e3, stair.max_err * 1e3, chunky.max_step * 1e3]

	var c := SongClock.new()
	c.update(1.0, 1_000_000)
	var after_step := c.update(0.98, 1_011_000)
	check(after_step >= 1.0 and after_step < 1.011, "a raw step back of 20 ms slows the clock, never reverses it, got %s" % after_step)
	near(c.update(3.0, 1_022_000), 3.0, "a forward gap over SNAP (song end, stall) is taken at once")
	near(c.update(3.0, 1_100_000, true), 3.0, "paused: holds")
	near(c.update(3.0, 3_100_000, true), 3.0, "paused 2 s: still holds")
	near(c.update(3.011, 3_111_000), 3.011, "resume: continues from the held time, not 2 s later")
	c.reset()
	near(c.update(-4.0, 3_122_000), -4.0, "reset (restart): may go back")

	# A raw that is exactly true time is followed exactly.
	var exact := simulate(func(t): return t, -4.0)
	check(exact.backwards == 0 and exact.max_err < 1e-5, "exact raw is followed exactly, got %.7f" % exact.max_err)

	_synth = BeatSynth.new()
	root.add_child(_synth)
	_player = SongPlayer.new()             # no stream: just the lead-in clock
	root.add_child(_player)


func near(a: float, b: float, what: String) -> void:
	check(absf(a - b) < 1e-4, "%s: expected %s, got %s" % [what, b, a])


func _process(_d: float) -> bool:
	OS.delay_msec(11)
	for node in [_synth, _player]:
		var now: float = node.song_time()
		check(now >= _last.get(node, -INF), "%s ran backwards: %s -> %s" % [node.get_class(), _last.get(node), now])
		_last[node] = now
	_frames += 1
	if _frames == 1:
		check(_last[_player] < -SongPlayer.LEAD_IN + 0.5, "SongPlayer starts in the lead-in, got %s" % _last[_player])
	if _frames < LIVE_FRAMES:
		return false
	check(_last[_synth] > 0.3, "BeatSynth advanced, got %s" % _last[_synth])
	check(_last[_player] > -SongPlayer.LEAD_IN + 0.3, "SongPlayer lead-in advanced, got %s" % _last[_player])
	print("CLOCK %s  %s" % ["OK" if failures == 0 else "FAIL %d" % failures, _report])
	quit(1 if failures else 0)
	return true
