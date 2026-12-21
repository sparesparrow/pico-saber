class_name BeatDetector
extends RefCounted
## Tempo, beat phase and onsets from frequency-band levels, refined while the song plays.
## Input is one array of band magnitudes per frame (e.g. read from AudioEffectSpectrumAnalyzer),
## not an audio bus, so it runs headless and in tests.
##
##   levels --log--> spectral flux --resample--> 100 Hz onset envelope --> running autocorrelation
##                         |                                                  |
##                      onset?                         comb over every beat lag up to ~2.7 s
##                                                     -> bpm, confidence, next_beat_time()
##
## Tempo is folded into one octave [min_bpm, 2 * min_bpm): 87 and 174 BPM read the same, and the
## octave decides which. The default 88..176 BPM suits a slicing game.

const RATE := 100.0             # onset-envelope samples per second
const SPAN := 4                 # comb reaches 4 of the slowest beats; faster tempos get more teeth
const MEMORY := 10.0            # s, autocorrelation time constant: older beats fade out
const MEAN_MEMORY := 2.0        # s, running mean removed from the envelope
const ESTIMATE_EVERY := 25      # envelope samples (0.25 s) between tempo estimates
const COMPRESS := 100.0         # log(1 + COMPRESS * level): loud and quiet bands weigh alike
const MAX_GAP := 0.5            # s; a longer pause between pushes restarts the flux
const ONSET_MEMORY := 1.0       # s, adaptive onset threshold window
const ONSET_SIGMA := 2.0        # flux above mean + 2 sd counts as an onset

var min_bpm := 88.0
var bpm := 0.0                  # 0 until enough song has been heard (about 3 s)
var confidence := 0.0           # normalised autocorrelation at the beat period, 0..1
var onset_strength := 0.0       # flux of the last push

var _lo := 0.0                  # shortest period in envelope samples
var _hi := 0.0                  # longest period
var _lags := 0
var _decay := 0.0
var _mean_decay := 0.0
var _acf := PackedFloat32Array()        # running autocorrelation, index = lag
var _hist := PackedFloat32Array()       # envelope written twice so lag reads need no modulo
var _raw1 := 0.0                        # last two envelope samples, for the smoothing kernel
var _raw2 := 0.0
var _head := 0
var _count := 0
var _mean := 0.0
var _prev := PackedFloat32Array()       # compressed levels of the last push
var _prev_time := 0.0
var _bin := 0                           # envelope sample still being filled
var _bin_acc := 0.0
var _flux_mean := 0.0
var _flux_var := 0.0
var _period := 0.0                      # s
var _anchor := 0.0                      # song time of the last beat found


func _init(min_tempo: float = 88.0) -> void:
	min_bpm = min_tempo
	_lo = RATE * 60.0 / (2.0 * min_bpm)
	_hi = RATE * 60.0 / min_bpm
	_lags = ceili(SPAN * _hi) + 2
	_decay = exp(-1.0 / (RATE * MEMORY))
	_mean_decay = exp(-1.0 / (RATE * MEAN_MEMORY))
	reset()


func reset() -> void:
	_acf.resize(_lags + 1)
	_acf.fill(0.0)
	_hist.resize(2 * (_lags + 1))
	_hist.fill(0.0)
	_head = 0
	_count = 0
	_mean = 0.0
	_raw1 = 0.0
	_raw2 = 0.0
	_prev = PackedFloat32Array()
	bpm = 0.0
	confidence = 0.0
	onset_strength = 0.0
	_flux_mean = 0.0
	_flux_var = 0.0
	_period = 0.0


## Feed one frame of band magnitudes at song time `time` (seconds, rising). Returns true on an onset.
## Any frame rate works; going back in time (restart, seek) starts over.
func push(levels: PackedFloat32Array, time: float) -> bool:
	if not _prev.is_empty() and time < _prev_time:
		reset()
	if _prev.size() != levels.size() or time - _prev_time > MAX_GAP:
		_prev.resize(levels.size())
		for b in levels.size():
			_prev[b] = log(1.0 + COMPRESS * levels[b])
		_prev_time = time
		_bin = floori(time * RATE)
		_bin_acc = 0.0
		return false
	var span := time - _prev_time
	if span <= 0.0:
		return false
	var flux := 0.0
	for b in levels.size():
		var c := log(1.0 + COMPRESS * levels[b])
		if c > _prev[b]:
			flux += c - _prev[b]
		_prev[b] = c
	onset_strength = flux
	# spread the flux over the envelope samples this frame covers
	var start := _prev_time
	while true:
		var bin_end := (_bin + 1) / RATE
		if bin_end > time:
			_bin_acc += flux * (time - start) / span
			break
		_bin_acc += flux * (bin_end - start) / span
		_commit(_bin_acc)
		_bin_acc = 0.0
		_bin += 1
		start = bin_end
	_prev_time = time
	return _onset(flux, span)


## The first beat at or after `after` (song seconds), or -1 while the tempo is unknown.
func next_beat_time(after: float) -> float:
	if _period <= 0.0:
		return -1.0
	return _anchor + ceilf((after - _anchor) / _period - 1e-6) * _period


func _onset(flux: float, span: float) -> bool:
	var k := 1.0 - exp(-span / ONSET_MEMORY)
	var d := flux - _flux_mean
	var hit := d > ONSET_SIGMA * sqrt(_flux_var) and _count > RATE * ONSET_MEMORY
	_flux_mean += k * d
	_flux_var = (1.0 - k) * (_flux_var + k * d * d)
	return hit


func _commit(raw: float) -> void:
	# [1 2 1] / 4 widens each onset to 3 samples, so autocorrelation peaks interpolate without
	# pulling the tempo toward whole-sample periods; it delays the envelope by one sample
	var smooth := 0.25 * raw + 0.5 * _raw1 + 0.25 * _raw2
	_raw2 = _raw1
	_raw1 = raw
	_mean = _mean * _mean_decay + smooth * (1.0 - _mean_decay)
	var x := smooth - _mean
	var n := _lags + 1
	_hist[_head] = x
	_hist[_head + n] = x
	var base := _head + n                    # _hist[base - lag] = sample `lag` steps ago
	for lag in n:
		_acf[lag] = _acf[lag] * _decay + x * _hist[base - lag]
	_head = (_head + 1) % n
	_count += 1
	if _count >= _lags and _count % ESTIMATE_EVERY == 0:
		_estimate()


func _estimate() -> void:
	var best := _lo
	var best_s := -INF
	var c := _lo
	while c <= _hi:                                        # coarse: half a sample, under a peak's width
		var s := _comb(c)
		if s > best_s:
			best_s = s
			best = c
		c += 0.5
	var centre := best
	var f := maxf(_lo, centre - 0.5)
	while f <= minf(_hi, centre + 0.5):                    # fine: 1/20 sample
		var s := _comb(f)
		if s > best_s:
			best_s = s
			best = f
		f += 0.05
	var l := _comb(best - 0.05)                            # parabola through the peak
	var r := _comb(best + 0.05)
	var curve := l - 2.0 * best_s + r
	if curve < 0.0:
		best += 0.05 * clampf(0.5 * (l - r) / curve, -0.5, 0.5)
	bpm = 60.0 * RATE / best
	confidence = clampf(best_s / maxf(_acf[0], 1e-9), 0.0, 1.0)
	_period = best / RATE
	_find_phase(best)


## Mean autocorrelation over every multiple of `period` within the same span for all tempos, so a
## period that only fits part of the bar (a 3:2 cross-rhythm) can't hide behind a few teeth.
func _comb(period: float) -> float:
	var s := 0.0
	var teeth := 0
	var lag := period
	while lag <= _lags - 1:
		var i := int(lag)
		s += lerpf(_acf[i], _acf[i + 1], lag - i)
		teeth += 1
		lag += period
	return s / teeth


## Places the beat grid: the offset (in samples back from now) whose beats line up with most flux.
func _find_phase(period: float) -> void:
	var n := _lags + 1
	var newest := _head - 1 + n                            # _hist index of the newest sample
	var scores := PackedFloat32Array()
	scores.resize(ceili(period))
	for phi in scores.size():
		var s := 0.0
		var teeth := 0
		var back := float(phi)
		while back < n - 1:
			var i := int(back)
			s += lerpf(_hist[newest - i], _hist[newest - i - 1], back - i)
			teeth += 1
			back += period
		scores[phi] = s / teeth
	var phi := 0
	for i in scores.size():
		if scores[i] > scores[phi]:
			phi = i
	var m := scores.size()
	var l := scores[(phi - 1 + m) % m]
	var r := scores[(phi + 1) % m]
	var offset := float(phi)
	var curve := l - 2.0 * scores[phi] + r
	if curve < 0.0:
		offset += clampf(0.5 * (l - r) / curve, -0.5, 0.5)
	# the newest finished sample covers [_bin - 1, _bin) / RATE (centre _bin - 0.5), and the
	# smoothing kernel has delayed it by one more sample
	_anchor = (_bin - 1.5 - offset) / RATE
