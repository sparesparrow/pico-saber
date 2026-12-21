class_name SongPlayer
extends AudioStreamPlayer
## Plays a song file with a lead-in for the countdown; same clock API as BeatSynth.
## song_time() is negative during the lead-in and then follows what the player hears:
## smooth, never backwards, held while paused (SongClock).

const LEAD_IN := 4.0

var bpm := 120.0
var _start_usec := 0
var _started := false
var _clock := SongClock.new()


static func from_file(path: String, song_bpm: float) -> SongPlayer:
	var p := SongPlayer.new()
	p.bpm = song_bpm
	p.stream = AudioStreamOggVorbis.load_from_file(path)   # .egg is Ogg Vorbis under another name
	return p


func _ready() -> void:
	restart()


func _process(_d: float) -> void:
	if not _started and _wall() >= LEAD_IN:
		_started = true
		play()


func restart() -> void:
	stop()
	_started = false
	_start_usec = Time.get_ticks_usec()
	_clock.reset()


func beat_len() -> float:
	return 60.0 / bpm


func song_time() -> float:
	return _clock.update(_raw_time(), Time.get_ticks_usec(), stream_paused)


## Unsmoothed position. The lead-in counts the output latency too, so it joins the audio clock without a step.
## A paused stream also reports not playing; update() holds the clock then, so only a finished song reads its length.
func _raw_time() -> float:
	var latency := AudioServer.get_output_latency()
	if not _started:
		return _wall() - LEAD_IN - latency
	if not playing:
		return get_stream_length()
	return get_playback_position() + AudioServer.get_time_since_last_mix() - latency


func get_stream_length() -> float:
	return stream.get_length() if stream else 0.0


func _wall() -> float:
	return (Time.get_ticks_usec() - _start_usec) / 1e6
