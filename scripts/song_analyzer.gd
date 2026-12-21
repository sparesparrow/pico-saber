class_name SongAnalyzer
extends RefCounted
## Decodes a song ahead of playback and feeds its band levels to a BeatDetector, so the beats are
## known seconds before the player hears them. It decodes its own playback of the stream with
## AudioStreamPlayback.mix_audio, so it needs no audio bus and works headless.
##
##   song --mix_audio at 1/4 rate--> low < 200 Hz < mid < 2 kHz < high --RMS per 10 ms--> BeatDetector
##
## Call analyse_until(player_time + lookahead) once a frame. Each call decodes at most `max_hops`
## 10 ms slices and starts no new slice after `max_usec`, so a frame pays for a few of them at most
## (one slice is ~0.15 ms on the studio PC); a slow frame just leaves the rest to the next one.

const HOP := 0.01               # s of song per band frame
## Decode at a quarter of the mix rate: 4x less GDScript per second of song. Content above
## ~5 kHz folds down, which onsets don't mind.
const DECIMATE := 4.0
const LOW_HZ := 200.0
const HIGH_HZ := 2000.0
const LOUD_MEMORY := 1.0        # s, smoothing of the level behind `loudness`
const PEAK_MEMORY := 30.0       # s, how long the loudest passage sets the scale

var detector: BeatDetector
var heard := 0.0                # song seconds analysed so far
var length := 0.0               # song length in seconds
var loudness := 0.0             # recent level against the loudest so far, 0..1
var onset := false              # an onset in the last slice analysed

var _pb: AudioStreamPlayback
var _rate := 0.0                # decoded frames per song second
var _decoded := 0               # frames decoded so far
var _frac := 0.0
var _a_low := 0.0               # one-pole low-pass coefficients
var _a_high := 0.0
var _lp_low := 0.0
var _lp_high := 0.0
var _rms := 0.0                 # smoothed level
var _peak := 1e-6               # loudest smoothed level so far, slowly forgotten
var _levels := PackedFloat32Array([0.0, 0.0, 0.0])


func _init(stream: AudioStream, det: BeatDetector = null) -> void:
	detector = det if det else BeatDetector.new()
	length = stream.get_length()
	_rate = AudioServer.get_mix_rate() / DECIMATE
	_a_low = 1.0 - exp(-TAU * LOW_HZ / _rate)
	_a_high = 1.0 - exp(-TAU * HIGH_HZ / _rate)
	_pb = stream.instantiate_playback()
	_pb.start(0.0)


func is_done() -> bool:
	return heard >= length


## Analyses the song up to `time` (song seconds): at least one slice of HOP seconds if behind,
## at most `max_hops`, and none started after `max_usec` microseconds.
func analyse_until(time: float, max_hops: int = 4, max_usec: int = 500) -> void:
	var start := Time.get_ticks_usec()
	var hops := 0
	while hops < max_hops and heard < minf(time, length):
		if hops > 0 and Time.get_ticks_usec() - start > max_usec:
			break
		_hop()
		hops += 1


func _hop() -> void:
	_frac += _rate * HOP
	var frames := int(_frac)
	_frac -= frames
	var buf := _pb.mix_audio(DECIMATE, frames)
	var e_low := 0.0
	var e_mid := 0.0
	var e_high := 0.0
	for s in buf:
		var m := (s.x + s.y) * 0.5
		_lp_low += _a_low * (m - _lp_low)
		_lp_high += _a_high * (m - _lp_high)
		var mid := _lp_high - _lp_low
		var high := m - _lp_high
		e_low += _lp_low * _lp_low
		e_mid += mid * mid
		e_high += high * high
	var inv := 1.0 / maxi(buf.size(), 1)
	_levels[0] = sqrt(e_low * inv)
	_levels[1] = sqrt(e_mid * inv)
	_levels[2] = sqrt(e_high * inv)
	_decoded += frames
	heard = _decoded / _rate
	onset = detector.push(_levels, heard)
	var rms := sqrt((e_low + e_mid + e_high) * inv)
	_rms += (rms - _rms) * (1.0 - exp(-HOP / LOUD_MEMORY))
	_peak = maxf(_rms, _peak * exp(-HOP / PEAK_MEMORY))
	loudness = _rms / _peak
