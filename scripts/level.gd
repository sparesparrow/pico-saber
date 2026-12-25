class_name Level
extends RefCounted
## One playable chart: notes, bombs and walls in song seconds, plus the song to play.
## Grid follows the common community format: x = lane 0..3 (left→right), y = layer 0..2 (bottom→top).
## A generator may keep appending events ahead of the player, as long as `notes`/`walls` stay sorted by time.

var title := "Built-in beat"
var artist := "PICO Saber"
var difficulty := ""
var bpm := 120.0
var song_path := ""             # "" = procedural BeatSynth
var go_time := 4.0              # countdown ends here, in song seconds
var length := 60.0              # last event time; results appear after it

## {time, x, y, kind: "note"|"bomb", hand: 0|1, cut: Vector2 (ZERO = dot, any direction)}
var notes: Array[Dictionary] = []
## {time, duration, x, width, y, height}: lanes and layers; height in half-metre units
var walls: Array[Dictionary] = []
## Flow lines {time, x, y, tail_time, tail_x, tail_y, hand, pull, tail_pull: Vector2 metres along each end's cut,
## added: bool}. `added` = drawn by add_flow(), not by the map.
var arcs: Array[Dictionary] = []

const FLOW_BEATS := 2.0         # a longer gap between two notes is a pause, not a movement
const FLOW_MIN := 0.1           # seconds; closer notes belong to one swing
const FLOW_PULL := 0.35         # how far added lines swing out, against NoteArc.HANDLE


func add_note(time: float, x: int, y: int, hand: int, cut: Vector2) -> void:
	notes.append({"time": time, "x": x, "y": y, "kind": "note", "hand": hand, "cut": cut})


func add_bomb(time: float, x: int, y: int) -> void:
	notes.append({"time": time, "x": x, "y": y, "kind": "bomb", "hand": -1, "cut": Vector2.ZERO})


func add_wall(time: float, duration: float, x: int, width: int, y: int, height: int) -> void:
	walls.append({"time": time, "duration": duration, "x": x, "width": width, "y": y, "height": height})


func add_arc(time: float, cell: Vector2i, cut: Vector2, tail_time: float, tail_cell: Vector2i, tail_cut: Vector2, hand: int, added := false) -> void:
	if tail_time > time:
		arcs.append({"time": time, "x": cell.x, "y": cell.y, "tail_time": tail_time, "tail_x": tail_cell.x, "tail_y": tail_cell.y,
			"hand": hand, "pull": cut * NoteArc.HANDLE, "tail_pull": tail_cut * NoteArc.HANDLE, "added": added})


## Most maps draw no lines: joins each note to the same hand's next one. Needs sorted notes.
func add_flow() -> void:
	var last: Array[Dictionary] = [{}, {}]
	for e in notes:
		if e.kind != "note":
			continue
		var from: Dictionary = last[e.hand]
		if not from.is_empty():
			var gap: float = e.time - from.time
			if gap < FLOW_MIN:
				continue
			if gap <= FLOW_BEATS * 60.0 / bpm_at(e.time) + 0.001:
				add_arc(from.time, Vector2i(from.x, from.y), from.cut * FLOW_PULL, e.time, Vector2i(e.x, e.y), e.cut * FLOW_PULL, e.hand, true)
		last[e.hand] = e


func bpm_at(time: float) -> float:
	return _tempo_at(time).bpm


## How far `time` is into its beat, 0..1.
func beat_phase(time: float) -> float:
	var s := _tempo_at(time)
	return fposmod((time - s.time) * s.bpm / 60.0 + s.beat, 1.0)


func _tempo_at(time: float) -> Dictionary:
	if bpm_changes.is_empty():
		return {"beat": 0.0, "time": 0.0, "bpm": bpm}
	var i := bpm_changes.bsearch_custom({"time": time}, func(a, b): return a.time < b.time, false)   # first segment after `time`
	return bpm_changes[maxi(i - 1, 0)]


func note_count() -> int:
	var n := 0
	for e in notes:
		if e.kind == "note":
			n += 1
	return n


func finish() -> void:
	notes.sort_custom(func(a, b): return a.time < b.time)
	walls.sort_custom(func(a, b): return a.time < b.time)
	if arcs.is_empty():
		add_flow()
	arcs.sort_custom(func(a, b): return a.time < b.time)
	length = 0.0
	if not notes.is_empty():
		length = notes[-1].time
	for w in walls:
		length = maxf(length, w.time + w.duration)


# Timing from a custom level's files (filled by LevelLoader; the built-in level leaves the defaults).
## v2 `_songTimeOffset`: how far the audio is ahead of the chart. Audio position = chart seconds + song_offset.
## Event times above stay in chart seconds; the player applies the offset.
var song_offset := 0.0
## Tempo the event times were computed with: {beat, time, bpm}, sorted by beat. Empty = constant `bpm`.
var bpm_changes: Array[Dictionary] = []
## NJS in m/s: from the map, or the usual default for its difficulty when the map leaves it at 0. 0 = not a custom level.
var note_jump_speed := 0.0
## Start beat offset that lengthens (+) or shortens (-) a note's flight.
var note_jump_offset := 0.0
## Seconds a note is in flight before its beat (half the jump), from NJS, offset and `bpm`. 0 = not set.
var reaction_time := 0.0
