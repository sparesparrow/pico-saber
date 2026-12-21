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


func add_note(time: float, x: int, y: int, hand: int, cut: Vector2) -> void:
	notes.append({"time": time, "x": x, "y": y, "kind": "note", "hand": hand, "cut": cut})


func add_bomb(time: float, x: int, y: int) -> void:
	notes.append({"time": time, "x": x, "y": y, "kind": "bomb", "hand": -1, "cut": Vector2.ZERO})


func add_wall(time: float, duration: float, x: int, width: int, y: int, height: int) -> void:
	walls.append({"time": time, "duration": duration, "x": x, "width": width, "y": y, "height": height})


func note_count() -> int:
	var n := 0
	for e in notes:
		if e.kind == "note":
			n += 1
	return n


func finish() -> void:
	notes.sort_custom(func(a, b): return a.time < b.time)
	walls.sort_custom(func(a, b): return a.time < b.time)
	length = 0.0
	if not notes.is_empty():
		length = notes[-1].time
	for w in walls:
		length = maxf(length, w.time + w.duration)
