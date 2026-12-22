class_name SongPlayer
extends AudioStreamPlayer
## Plays a song file with a lead-in for the countdown; same clock API as BeatSynth.
## song_time() is negative during the lead-in and then follows what the player hears:
## smooth, never backwards, held while paused (SongClock).
## Before the song starts, after it ends and when the file cannot be decoded, the wall clock carries on,
## so notes near the end still arrive and the level can finish.

const LEAD_IN := 4.0

var bpm := 120.0
var _start_usec := 0
var _started := false
var _ended := false
var _held := false              # stream_paused only sticks once the stream plays, not in the lead-in
var _last_usec := 0
var _clock := SongClock.new()


static func from_file(path: String, song_bpm: float) -> SongPlayer:
	var p := SongPlayer.new()
	p.bpm = song_bpm
	p.stream = AudioStreamOggVorbis.load_from_file(path)   # .egg is Ogg Vorbis under another name
	return p


func _ready() -> void:
	finished.connect(_on_finished)
	restart()


func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _held:
		_start_usec += now - _last_usec          # the wall clock waits too
	_last_usec = now
	if not _started and not _held and _wall() >= LEAD_IN:
		_started = true
		play()


func restart() -> void:
	stop()
	_started = false
	_ended = false
	_start_usec = Time.get_ticks_usec()
	_last_usec = _start_usec
	_clock.reset()


## Freezes or continues the song, lead-in included.
func set_held(on: bool) -> void:
	_held = on
	stream_paused = on


func beat_len() -> float:
	return 60.0 / bpm


func song_time() -> float:
	return _clock.update(_raw_time(), Time.get_ticks_usec(), _held)


## Unsmoothed position. The lead-in counts the output latency too, so it joins the audio clock without a step.
func _raw_time() -> float:
	var latency := AudioServer.get_output_latency()
	if not _started or _ended or stream == null:
		return _wall() - LEAD_IN - latency
	return get_playback_position() + AudioServer.get_time_since_last_mix() - latency


func _on_finished() -> void:
	_ended = true
	_start_usec = Time.get_ticks_usec() - int((get_stream_length() + LEAD_IN) * 1e6)


func get_stream_length() -> float:
	return stream.get_length() if stream else 0.0


func _wall() -> float:
	return (Time.get_ticks_usec() - _start_usec) / 1e6
