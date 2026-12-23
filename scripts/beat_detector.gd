class_name BeatDetector
extends RefCounted
## Tempo, beat phase and onsets from frequency-band levels, refined while the song plays.
## Input is one array of band magnitudes per frame (e.g. from SongAnalyzer or
## AudioEffectSpectrumAnalyzer), not an audio bus, so it runs headless and in tests.
##
##   levels --log--> spectral flux --resample--> 100 Hz onset envelope --> running autocorrelation
##                         |                                                  |
##                      onset?                         comb over every beat lag up to ~2.7 s
##                                                     -> bpm, confidence, next_beat_time()
##
## Tempo is folded into one octave [min_bpm, 2 * min_bpm): 87 and 174 BPM read the same, and the
## octave decides which. The default 88..176 BPM suits a slicing game.
##
## Every push() does a bounded amount of work, so it stays well under 1 ms at 72-90 fps: at most
## MAX_COMMITS envelope samples (a long frame leaves a backlog for the next pushes) and one
## SLICE-sized step of the tempo estimate, which is spread over about ten pushes.

const RATE := 100.0             # onset-envelope samples per second
const SPAN := 4                 # comb reaches 4 of the slowest beats; faster tempos get more teeth
const MEMORY := 10.0            # s, autocorrelation time constant: older beats fade out
const MEAN_MEMORY := 2.0        # s, running mean removed from the envelope
const ESTIMATE_EVERY := 25      # envelope samples (0.25 s) between tempo estimates
const COMPRESS := 100.0         # log(1 + COMPRESS * level): loud and quiet bands weigh alike
const MAX_GAP := 0.5            # s; a longer pause between pushes restarts the flux
const ONSET_MEMORY := 1.0       # s, adaptive onset threshold window
const ONSET_SIGMA := 2.0        # flux above mean + 2 sd counts as an onset
const MAX_COMMITS := 3          # envelope samples folded into the autocorrelation per push
const SLICE := 12               # comb or phase evaluations per push
const SLACK := 24               # samples the history may move on while a phase step is spread out
## Keep the old beat grid unless a new phase beats it by half the score range, so off-beat hats
## in a breakdown don't flip the grid.
const PHASE_HOLD := 0.5

enum Job { IDLE, COARSE, FINE, PHASE }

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
var _count := 0                         # envelope samples folded in so far
var _newest_bin := 0                    # envelope bin of the newest folded-in sample
var _mean := 0.0
var _pending := PackedFloat32Array()    # finished envelope samples waiting to be folded in
var _pending_bins := PackedInt32Array()
var _prev := PackedFloat32Array()       # compressed levels of the last push
var _prev_time := 0.0
var _bin := 0                           # envelope sample still being filled
var _bin_acc := 0.0
var _flux_mean := 0.0
var _flux_var := 0.0
var _warm := 0.0                        # s of song heard since the last restart
var _period := 0.0                      # s
var _anchor := 0.0                      # song time of the last beat found

var _job := Job.IDLE                    # the tempo estimate in progress, a few pushes long
var _job_count := 0                     # _count when the last estimate started
var _job_x := 0.0                       # next period to try (samples)
var _job_end := 0.0
var _job_best := 0.0
var _job_best_s := 0.0
var _ph_scores := PackedFloat32Array()
var _ph_i := 0
var _ph_newest := 0                     # absolute index of the newest sample when the phase step began
var _ph_bin := 0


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
	_pending.clear()
	_pending_bins.clear()
	_prev = PackedFloat32Array()
	bpm = 0.0
	confidence = 0.0
	onset_strength = 0.0
	_flux_mean = 0.0
	_flux_var = 0.0
	_warm = 0.0
	_period = 0.0
	_job = Job.IDLE
	_job_count = 0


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
		_pending.append(_bin_acc)
		_pending_bins.append(_bin)
		_bin_acc = 0.0
		_bin += 1
		start = bin_end
	_prev_time = time
	var done := mini(_pending.size(), MAX_COMMITS)
	for i in done:
		_commit(_pending[i], _pending_bins[i])
	if done > 0:
		_pending = _pending.slice(done)
		_pending_bins = _pending_bins.slice(done)
	_step_job()
	_warm += span
	return _onset(flux, span)


## The first beat at or after `after` (song seconds), or -1 while the tempo is unknown.
func next_beat_time(after: float) -> float:
	if _period <= 0.0:
		return -1.0
	return _anchor + ceilf((after - _anchor) / _period - 1e-6) * _period


func _onset(flux: float, span: float) -> bool:
	var k := 1.0 - exp(-span / ONSET_MEMORY)
	var d := flux - _flux_mean
	var hit := d > ONSET_SIGMA * sqrt(_flux_var) and _warm > ONSET_MEMORY
	_flux_mean += k * d
	_flux_var = (1.0 - k) * (_flux_var + k * d * d)
	return hit


func _commit(raw: float, bin: int) -> void:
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
	_newest_bin = bin
	if _job == Job.IDLE and _count >= _lags and _count - _job_count >= ESTIMATE_EVERY:
		_job = Job.COARSE
		_job_count = _count
		_job_x = _lo
		_job_best = _lo
		_job_best_s = -INF


## One slice of the estimate: coarse scan (half a sample, under a peak's width), fine scan
## (1/20 sample) with a parabola through the peak, then the beat phase.
func _step_job() -> void:
	var budget := SLICE
	while budget > 0 and _job != Job.IDLE:
		match _job:
			Job.COARSE:
				_try(_job_x)
				_job_x += 0.5
				if _job_x > _hi:
					_job = Job.FINE
					_job_best_s = _comb(_job_best)         # rescore: the autocorrelation moved on
					_job_x = maxf(_lo, _job_best - 0.5)
					_job_end = minf(_hi, _job_best + 0.5)
			Job.FINE:
				_try(_job_x)
				_job_x += 0.05
				if _job_x > _job_end:
					_finish_tempo()
			Job.PHASE:
				_ph_scores[_ph_i] = _phase_score(float(_ph_i))
				_ph_i += 1
				if _ph_i >= _ph_scores.size():
					_finish_phase()
		budget -= 1


func _try(period: float) -> void:
	var s := _comb(period)
	if s > _job_best_s:
		_job_best_s = s
		_job_best = period


func _finish_tempo() -> void:
	var best := _job_best
	var l := _comb(best - 0.05)
	var r := _comb(best + 0.05)
	var curve := l - 2.0 * _job_best_s + r
	if curve < 0.0:
		best += 0.05 * clampf(0.5 * (l - r) / curve, -0.5, 0.5)
	bpm = 60.0 * RATE / best
	confidence = clampf(_job_best_s / maxf(_acf[0], 1e-9), 0.0, 1.0)
	_job_best = best
	_job = Job.PHASE
	_ph_scores.resize(ceili(best))
	_ph_i = 0
	_ph_newest = _count - 1
	_ph_bin = _newest_bin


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


## Mean envelope on the beat grid that sits `offset` samples before the newest sample of the
## phase step (absolute index _ph_newest), reaching back as far as the history still holds.
func _phase_score(offset: float) -> float:
	var n := _lags + 1
	var s := 0.0
	var teeth := 0
	var back := offset
	while back < n - 1 - SLACK:
		var a := _ph_newest - int(back)
		s += lerpf(_hist[a % n], _hist[(a - 1) % n], back - int(back))
		teeth += 1
		back += _job_best
	return s / maxi(teeth, 1)


## Places the beat grid on the best phase, with a parabola between whole samples. Once a grid
## exists, the phase only jumps when the new one is clearly better; otherwise it follows the
## best phase near where the old grid puts the beat.
func _finish_phase() -> void:
	var m := _ph_scores.size()
	var phi := 0
	var low := _ph_scores[0]
	for i in m:
		if _ph_scores[i] > _ph_scores[phi]:
			phi = i
		low = minf(low, _ph_scores[i])
	if _period > 0.0:
		var ref := (_ph_bin - 0.5) / RATE                 # time an offset of 0 stands for
		var last := next_beat_time(ref) - _period
		var held := posmod(roundi((ref - last) * RATE), m)
		for d in [-2, -1, 1, 2]:                           # the old grid may have drifted a little
			var i := posmod(held + d, m)
			if _ph_scores[i] > _ph_scores[held]:
				held = i
		if _ph_scores[phi] - _ph_scores[held] < PHASE_HOLD * (_ph_scores[phi] - low):
			phi = held
	var l := _ph_scores[(phi - 1 + m) % m]
	var r := _ph_scores[(phi + 1) % m]
	var offset := float(phi)
	var curve := l - 2.0 * _ph_scores[phi] + r
	if curve < 0.0:
		offset += clampf(0.5 * (l - r) / curve, -0.5, 0.5)
	# the newest sample covers bin [_ph_bin, _ph_bin + 1) / RATE (centre + 0.5), and the
	# smoothing kernel has delayed it by one more sample
	_anchor = (_ph_bin - 0.5 - offset) / RATE
	_period = _job_best / RATE
	_job = Job.IDLE
