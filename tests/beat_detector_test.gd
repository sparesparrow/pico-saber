extends SceneTree
## BeatDetector on synthetic drum tracks with noise, fed at jittery VR frame rates (72-90 fps).
##   godot --headless --xr-mode off --path . -s res://tests/beat_detector_test.gd
## Each track must read within ±1 BPM by 8 s and stay there; the beat grid must land within 40 ms,
## and onsets must catch 90 % of the accented drum hits.

const FrameCosts := preload("res://tests/helpers/frame_costs.gd")
const BANDS := 4                # sub, low-mid, mid, high
const LOCK_BY := 8.0
const RUN := 14.0
const NOISE := 0.15             # uniform noise added to every band, every frame
const GHOSTS_PER_S := 2.0       # off-grid random hits
const JITTER := 0.004           # s, humanised hit timing
const PUSH_BUDGET_US := 1000    # no single push() may take longer (desktop; frame is 11-14 ms)

## instrument: band profile and decay (s)
const KIT := {
	"kick": {"bands": [1.0, 0.35, 0.05, 0.0], "decay": 0.12},
	"snare": {"bands": [0.2, 0.8, 0.6, 0.35], "decay": 0.10},
	"hat": {"bands": [0.0, 0.0, 0.2, 0.7], "decay": 0.04},
}

## 16 steps per bar; digit = velocity in tenths, "." = rest
const TRACKS := [
	{"name": "hip-hop", "bpm": 90.0, "kick": "9.....7.9.6.....", "snare": "....9.......9...", "hat": "5.5.5.5.5.5.5.5."},
	{"name": "house", "bpm": 128.0, "kick": "9...9...9...9...", "snare": "....7.......7...", "hat": "2.7.2.7.2.7.2.7."},
	{"name": "drum and bass", "bpm": 174.0, "kick": "9.........7.....", "snare": "....9.......9...", "hat": "4.4.4.4.4.4.4.4."},
]

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("BEAT FAIL: " + what)


func _init() -> void:
	var costs := FrameCosts.new()
	for track in TRACKS:
		_run(track, costs)
	print("BEAT cost per push: %s" % costs.summary())
	# work per push is bounded; allow one in a thousand for a push preempted in every pass
	var slow := costs.over(PUSH_BUDGET_US)
	check(slow <= costs.size() / 1000, "%d pushes over %d us" % [slow, PUSH_BUDGET_US])
	print("BEAT %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


func _run(track: Dictionary, costs: FrameCosts) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(track.bpm) * 7919
	var hits := _schedule(track, rng)
	var det := BeatDetector.new()
	var levels := PackedFloat32Array()
	levels.resize(BANDS)
	var t := 0.0
	var locked_at := -1.0
	var at_lock := 0.0
	var phase_err := INF
	var onsets := PackedFloat32Array()
	var first := costs.size()
	var fed: Array[PackedFloat32Array] = []
	var fed_at := PackedFloat64Array()
	while t < RUN:
		_levels_at(t, hits, rng, levels)
		fed.append(levels.duplicate())
		fed_at.append(t)
		var t0 := Time.get_ticks_usec()
		if det.push(levels, t):
			onsets.append(t)
		costs.add(costs.size(), Time.get_ticks_usec() - t0)
		var on := absf(det.bpm - track.bpm) <= 1.0
		if on and locked_at < 0.0:
			locked_at = t
		elif not on:
			locked_at = -1.0
		if t < LOCK_BY:
			at_lock = det.bpm
			var nb := det.next_beat_time(t)
			if nb >= 0.0:
				var beat: float = 60.0 / track.bpm
				phase_err = absf(nb - roundf(nb / beat) * beat)
		t += rng.randf_range(1.0 / 90.0, 1.0 / 72.0)
	for i in FrameCosts.PASSES - 1:
		var again := BeatDetector.new()
		for k in fed.size():
			var t0 := Time.get_ticks_usec()
			again.push(fed[k], fed_at[k])
			costs.add(first + k, Time.get_ticks_usec() - t0)
	var recall := _recall(hits, onsets)
	print("BEAT %-14s true %5.1f  at %.0f s %6.2f  end %6.2f  conf %.2f  locked from %.2f s  beat grid off by %2.0f ms  onsets %d, accents caught %.0f %%" % [
		track.name, track.bpm, LOCK_BY, at_lock, det.bpm, det.confidence, locked_at, phase_err * 1000.0, onsets.size(), recall * 100.0])
	check(absf(at_lock - track.bpm) <= 1.0, "%s: %.2f BPM at %.0f s" % [track.name, at_lock, LOCK_BY])
	check(locked_at >= 0.0 and locked_at <= LOCK_BY, "%s: not locked within ±1 BPM from %.0f s on" % [track.name, LOCK_BY])
	check(phase_err <= 0.04, "%s: beat grid off by %.0f ms" % [track.name, phase_err * 1000.0])
	check(recall >= 0.9, "%s: onsets caught %.0f %% of accented hits" % [track.name, recall * 100.0])


## Share of accented kicks and snares (after the 1 s threshold warm-up) with an onset within 30 ms.
func _recall(hits: Array[Dictionary], onsets: PackedFloat32Array) -> float:
	var accents := 0
	var caught := 0
	for h in hits:
		if h.vel < 0.9 or h.inst == "hat" or h.time < 1.5 or h.time > RUN - 0.1:
			continue
		accents += 1
		for o in onsets:
			if o >= h.time and o <= h.time + 0.03:
				caught += 1
				break
	return float(caught) / maxi(accents, 1)


## Hit list [{time, vel, inst}] for the whole run, plus random ghost hits off the grid.
func _schedule(track: Dictionary, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var step: float = 60.0 / track.bpm / 4.0
	for s in int(RUN / step) + 1:
		for inst in KIT:
			var c: String = track[inst][s % 16]
			if c != ".":
				hits.append({"time": s * step + rng.randf_range(-JITTER, JITTER), "vel": int(c) / 10.0, "inst": inst})
	for i in int(RUN * GHOSTS_PER_S):
		hits.append({"time": rng.randf() * RUN, "vel": rng.randf_range(0.2, 0.5), "inst": KIT.keys()[rng.randi() % 3]})
	hits.sort_custom(func(a, b): return a.time < b.time)
	return hits


## Band magnitudes at time t: decaying drum hits, a slowly swelling pad, white noise.
func _levels_at(t: float, hits: Array[Dictionary], rng: RandomNumberGenerator, out: PackedFloat32Array) -> void:
	var pad := 0.15 * (1.0 + sin(TAU * 0.2 * t))
	for b in BANDS:
		out[b] = pad * (1.0 if b < 2 else 0.3) + rng.randf() * NOISE
	for h in hits:
		var age: float = t - h.time
		if age > 0.6:
			continue
		if age < 0.0:
			break
		var kit: Dictionary = KIT[h.inst]
		var env: float = h.vel * exp(-age / kit.decay)
		for b in BANDS:
			out[b] += env * kit.bands[b]
