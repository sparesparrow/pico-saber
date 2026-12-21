class_name LevelGenerator
## The built-in chart for the procedural BeatSynth track: one decision per beat
## (rest, single, pair, dot), plus the odd bomb and wall. Seeded, so every run is the same song.
##
## Live generation for a song without a map: an instance appends notes to a Level on the beats a
## BeatDetector finds, while the song plays. SongAnalyzer runs a few seconds ahead of the audio,
## so each note is placed before it has to fly in. Quiet passages rest, loud ones get pairs.
##
##   song --SongAnalyzer, ~3 s ahead--> BeatDetector --beats + loudness--> extend() --> level.notes

const GO_BEAT := 8              # countdown runs over the bar before this
const BEATS := 128
const LIVE_MIN_CONFIDENCE := 0.15   # below this the detector is guessing: no notes yet
const LIVE_SETTLE := 0.15       # s the analysis must be past a beat before it is placed
const LIVE_SIDEWAYS := 0.15     # share of left/right cuts among the down/up flow

const LIVE_META := &"live_map"  # Level metadata: notes are generated while the song plays

var level: Level
var _rng := RandomNumberGenerator.new()
var _last_beat := -INF          # song time of the last beat decided
var _flow: Array[bool] = [true, true]   # per hand: next swing goes down


func _init(lv: Level = null, seed_value: int = 1984) -> void:
	level = lv
	_rng.seed = seed_value


## An empty level for a song without a map; SongPlayer.generate_into() fills it while it plays.
## Its chart time is the song time (no song offset), the countdown ends as the song starts.
static func live(song_path: String) -> Level:
	var lv := Level.new()
	lv.title = song_path.get_file().get_basename()
	lv.artist = "live map"
	lv.difficulty = "Live map"
	lv.song_path = song_path
	lv.go_time = 0.0
	lv.set_meta(LIVE_META, true)
	return lv


static func is_live(lv: Level) -> bool:
	return lv.has_meta(LIVE_META)


## Decides every beat the detector has placed up to `heard` (song seconds analysed so far, ahead of
## the player); `loudness` 0..1 sets the density. Beats before `not_before` are skipped: a note
## there could no longer fly in (pass the player's time plus the notes' flight time).
## Returns the number of notes added.
func extend(det: BeatDetector, heard: float, loudness: float, not_before: float = -INF) -> int:
	if det.bpm <= 0.0 or det.confidence < LIVE_MIN_CONFIDENCE:
		return 0
	var period := 60.0 / det.bpm
	var before := level.notes.size()
	var after := _last_beat
	if not level.notes.is_empty():
		after = maxf(after, level.notes[-1].time)        # a retry keeps the notes made so far
	var beat := det.next_beat_time(maxf(after + period * 0.5, maxf(level.go_time, not_before)))
	while beat >= 0.0 and beat <= heard - LIVE_SETTLE:
		_decide(beat, loudness)
		_last_beat = beat
		beat = det.next_beat_time(beat + period * 0.5)
	return level.notes.size() - before


func _decide(t: float, loudness: float) -> void:
	var roll := _rng.randf()
	if roll < clampf(1.1 - 1.2 * loudness, 0.08, 0.9):
		return                                             # rest: most beats of a quiet passage
	if roll > 1.0 - clampf((loudness - 0.55) * 0.8, 0.0, 0.25):
		var cut := _flow_cut(0)                            # a pair swings the same way
		_flow[1] = _flow[0]
		_live_note(t, 0, _rng.randi_range(0, 1), cut)
		_live_note(t, 1, _rng.randi_range(2, 3), cut)
		return
	var hand := _rng.randi_range(0, 1)
	var cell := _live_note(t, hand, _rng.randi_range(0, 2) + hand, _flow_cut(hand))
	if loudness > 0.3 and _rng.randf() < 0.08:
		_bomb_clear_of(level, _rng, t, cell, -1)


## Next cut for a hand: down and up alternate so swings flow, with the odd sideways cut.
func _flow_cut(hand: int) -> Vector2:
	var down := _flow[hand]
	_flow[hand] = not down
	if _rng.randf() < LIVE_SIDEWAYS:
		return NoteCube.CUTS.left if hand == 0 else NoteCube.CUTS.right
	return NoteCube.CUTS.down if down else NoteCube.CUTS.up


## Down cuts sit in the upper rows, up cuts in the lower ones, where the swing starts.
func _live_note(t: float, hand: int, x: int, cut: Vector2) -> Vector2i:
	var y := _rng.randi_range(1, 2) if cut.y < 0.0 else _rng.randi_range(0, 1)
	level.add_note(t, x, y, hand, cut)
	return Vector2i(x, y)


static func procedural(bpm: float, seed_value: int = 1984) -> Level:
	var lv := Level.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var bl := 60.0 / bpm
	lv.bpm = bpm
	lv.go_time = GO_BEAT * bl
	var wall_until := -1          # beat when the current wall ends
	var wall_lane := -1           # lane the wall blocks, 4 = crouch wall over all lanes
	for beat in range(GO_BEAT + 2, GO_BEAT + BEATS):
		var t := beat * bl
		var section := beat % 32
		if section == 16 and beat > GO_BEAT + 16:
			wall_lane = [0, 3, 4][rng.randi_range(0, 2)]
			if wall_lane == 4:
				lv.add_wall(t, bl, 0, 4, 2, 3)              # duck under it
				wall_until = beat + 1
			else:
				lv.add_wall(t, bl * 4, wall_lane, 1, 0, 5)  # full-height wall on one side
				wall_until = beat + 4
		var walled := beat <= wall_until
		if walled and wall_lane == 4:
			continue                                       # nothing to slice while ducking
		var roll := rng.randf()
		var used: Array[Vector2i] = []
		if roll < 0.12:
			pass                                           # rest
		elif roll < 0.27:
			var cut := _pick_cut(rng)                      # a pair swings the same way
			used.append(_place(lv, rng, t, 0, rng.randi_range(0, 1), cut, wall_lane if walled else -1))
			used.append(_place(lv, rng, t, 1, rng.randi_range(2, 3), cut, wall_lane if walled else -1))
		else:
			var hand := rng.randi_range(0, 1)
			var cut := Vector2.ZERO if roll < 0.36 else _pick_cut(rng)
			used.append(_place(lv, rng, t, hand, rng.randi_range(0, 2) + hand, cut, wall_lane if walled else -1))
		if rng.randf() < 0.12 and used.size() == 1:
			_bomb_clear_of(lv, rng, t, used[0], wall_lane if walled else -1)
	lv.finish()
	return lv


static func _pick_cut(rng: RandomNumberGenerator) -> Vector2:
	var roll := rng.randf()
	if roll < 0.5:
		return NoteCube.CUTS.down
	if roll < 0.7:
		return NoteCube.CUTS.up
	return NoteCube.CUTS.left if roll < 0.85 else NoteCube.CUTS.right


## Adds a note, nudging it out of a walled lane; returns its cell.
static func _place(lv: Level, rng: RandomNumberGenerator, t: float, hand: int, x: int, cut: Vector2, blocked: int) -> Vector2i:
	if x == blocked:
		x = 1 if x == 0 else 2
	var y := rng.randi_range(0, 2)
	lv.add_note(t, x, y, hand, cut)
	return Vector2i(x, y)


## Bomb in a row and column the note doesn't use, so a clean swing never touches it.
static func _bomb_clear_of(lv: Level, rng: RandomNumberGenerator, t: float, note: Vector2i, blocked: int) -> void:
	var cells: Array[Vector2i] = []
	for x in 4:
		for y in 3:
			if x != note.x and y != note.y and x != blocked:
				cells.append(Vector2i(x, y))
	var c := cells[rng.randi_range(0, cells.size() - 1)]
	lv.add_bomb(t, c.x, c.y)
