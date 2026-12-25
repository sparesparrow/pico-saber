class_name BeatSynth
extends AudioStreamPlayer
## Procedural backing track at a fixed BPM (kick, hi-hat, bass), so the game needs no song file.
## song_time() is the clock the whole game runs on: cubes arrive exactly when the kick sounds.

const RATE := 44100.0
const BASS_NOTES := [55.0, 55.0, 65.41, 49.0]  # A1 A1 C2 G1, one per bar

var bpm := 120.0
## One generator for every BeatSynth, kept past the end of the audio thread: its playback holds a bare
## pointer to it, and that thread mixes the playback once more after the player is freed. A freed
## generator gave it a garbage sample rate and a mix loop that never ended, so the game froze.
static var _gen := _new_generator()
var _pb: AudioStreamGeneratorPlayback
var _written := 0
var _wall_start := 0
var _noise := RandomNumberGenerator.new()
var _clock := SongClock.new()


func _ready() -> void:
	_gen.mix_rate = RATE
	_gen.buffer_length = 0.1
	stream = _gen
	volume_db = -4.0
	play()
	_pb = get_stream_playback()
	_wall_start = Time.get_ticks_usec()
	_fill()


func _process(_d: float) -> void:
	_fill()


## Freezes or continues the track; same call as SongPlayer.
func set_held(on: bool) -> void:
	stream_paused = on


func beat_len() -> float:
	return 60.0 / bpm


## Seconds since the music started, as heard by the player: smooth, never backwards, held while paused (SongClock).
func song_time() -> float:
	return _clock.update(_audio_time(), Time.get_ticks_usec(), stream_paused)


## Godot clears static variables while the audio thread still runs, so quitting could freeze too. The
## AudioServer is deleted only after that thread has ended, and its metadata with it.
static func _new_generator() -> AudioStreamGenerator:
	var generator := AudioStreamGenerator.new()
	AudioServer.set_meta(&"beat_synth_generator", generator)
	return generator


func _audio_time() -> float:
	var queued := int(_gen.buffer_length * RATE) - _pb.get_frames_available()
	var t := (_written - queued) / RATE - AudioServer.get_output_latency()
	if _written <= int(_gen.buffer_length * RATE):  # headless / dummy driver never drains: use the wall clock
		t = (Time.get_ticks_usec() - _wall_start) / 1e6
	return t


func _fill() -> void:
	var n := _pb.get_frames_available()
	for i in n:
		var t := (_written + i) / RATE
		var v := _sample(t)
		_pb.push_frame(Vector2(v, v))
	_written += n


func _sample(t: float) -> float:
	var bl := beat_len()
	var tb := fmod(t, bl)                       # time since last beat
	var th := fmod(t + bl * 0.5, bl)            # time since last off-beat
	var bar := int(t / (bl * 4.0)) % BASS_NOTES.size()
	var kick := sin(TAU * (50.0 + 90.0 * exp(-tb * 30.0)) * tb) * exp(-tb * 9.0)
	var hat := (_noise.randf() * 2.0 - 1.0) * exp(-th * 60.0) * 0.25
	var f: float = BASS_NOTES[bar]
	var bass := (fmod(t * f, 1.0) * 2.0 - 1.0) * 0.18 * (0.6 + 0.4 * exp(-tb * 4.0))
	return clampf(kick * 0.8 + hat + bass, -1.0, 1.0)
