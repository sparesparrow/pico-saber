class_name SongPlayer
extends AudioStreamPlayer
## Plays a song file with a lead-in for the countdown; same clock API as BeatSynth.
## song_time() is negative during the lead-in and then follows what the player hears:
## smooth, never backwards, held while paused (SongClock).
## Before the song starts, after it ends and when the file cannot be decoded, the wall clock carries on,
## so notes near the end still arrive and the level can finish.
##
## A song without a map gets one live: after generate_into(), each advance_live() (GameFlow.tick,
## once a frame) analyses the song LOOKAHEAD seconds ahead (SongAnalyzer) and places notes on the
## detected beats (LevelGenerator).

const LEAD_IN := 4.0
const LOOKAHEAD := 3.0          # s the analysis runs ahead of what the player hears
const ANALYSIS_HOPS := 4        # 10 ms slices per frame: 4x real time while catching up
const ANALYSIS_USEC := 500      # no new slice after this much of a frame (11 ms at 90 fps)

var bpm := 120.0
var _start_usec := 0
var _started := false
var _ended := false
var _held := false              # stream_paused only sticks once the stream plays, not in the lead-in
var _last_usec := 0
var _clock := SongClock.new()
var analyzer: SongAnalyzer      # only while generating a live map
var _generator: LevelGenerator
var _flight := 0.0
var _lookahead := LOOKAHEAD
var _path := ""


static func from_file(path: String, song_bpm: float) -> SongPlayer:
	var p := SongPlayer.new()
	p.bpm = song_bpm
	p._path = path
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
	if _generator:
		analyzer = SongAnalyzer.new(_analysis_stream())  # the detector starts over; notes made so far stay


## Fills `lv` with notes while the song plays. `flight` = seconds a note is in view before its beat,
## so no note is placed where it could no longer fly in; the analysis runs at least half a second
## further ahead than that. The level ends with the song. Its chart time must be the song time
## (song_offset 0): the beats come from the audio itself, latency is song_time()'s business.
func generate_into(lv: Level, flight: float) -> void:
	_generator = LevelGenerator.new(lv, hash(lv.song_path))
	_flight = flight
	_lookahead = maxf(LOOKAHEAD, flight + 0.5)
	lv.length = get_stream_length()
	lv.song_offset = 0.0
	analyzer = SongAnalyzer.new(_analysis_stream())


## Its own copy of the song: decoding a second playback of the stream the audio thread is playing
## hung the game now and then (PulseAudio, studio PC).
func _analysis_stream() -> AudioStream:
	return AudioStreamOggVorbis.load_from_file(_path) if _path != "" else stream


func is_live() -> bool:
	return _generator != null


## One frame of live generation at song time `now` (GameFlow.tick passes the song time it already
## read: every song_time() call takes the audio driver's lock): analyse ahead, place the beats heard
## so far, and let beat_len() follow the detected tempo.
func advance_live(now: float) -> void:
	analyzer.analyse_until(maxf(now, 0.0) + _lookahead, ANALYSIS_HOPS, ANALYSIS_USEC)
	_generator.extend(analyzer.detector, analyzer.heard, analyzer.loudness, now + _flight)
	if analyzer.detector.confidence >= LevelGenerator.LIVE_MIN_CONFIDENCE:
		bpm = analyzer.detector.bpm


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
