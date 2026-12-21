extends SceneTree
## Headless smoke test: autoplay plays the built-in level (arrows, dots, bombs, walls),
## must slice cubes in their direction, avoid bombs, dodge walls and keep energy.
## Runs on song time, so a slow runner plays the same stretch of the song as a fast PC.
##   godot --headless --xr-mode off --path . -s res://tests/smoke.gd
## Reads only these fields of main: music, hits, misses, score, max_score, max_combo,
## bomb_hits, energy, _next_wall.

const SONG_SECONDS := 28.0     # built-in level: first wall arrives at 24 s and is gone by 26 s
const WALL_CLOCK_LIMIT := 120.0  # real seconds before giving up on a stalled song clock

var main
var _started_ms := 0


func _init() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	_started_ms = Time.get_ticks_msec()


func _process(_d: float) -> bool:
	OS.delay_msec(11)                        # ~90 fps, like the headset
	var now: float = main.music.song_time() if main.music else 0.0
	var waited := (Time.get_ticks_msec() - _started_ms) / 1000.0
	if now < SONG_SECONDS:
		if waited < WALL_CLOCK_LIMIT:
			return false
		push_error("SMOKE FAIL: song clock reached %.1f s after %.0f s of real time" % [now, waited])
		quit(1)
		return true
	print("SMOKE song=%.1fs hits=%d misses=%d score=%d max=%d combo=%d bombs=%d energy=%.2f walls_seen=%d" % [
		now, main.hits, main.misses, main.score, main.max_score, main.max_combo, main.bomb_hits, main.energy, main._next_wall])
	if main.hits < 15 or main.misses > main.hits / 8 or main.bomb_hits > 0 or main.energy <= 0.0 \
			or main.score < main.max_score / 3 or main._next_wall < 1:
		push_error("SMOKE FAIL")
		quit(1)
	return true
