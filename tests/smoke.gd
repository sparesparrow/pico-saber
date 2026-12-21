extends SceneTree
## Headless smoke test: autoplay plays the built-in level (arrows, dots, bombs, walls),
## must slice cubes in their direction, avoid bombs, dodge walls and keep energy.
##   godot --headless --xr-mode off --path . -s res://tests/smoke.gd
var main
var frames := 0

func _init() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	OS.delay_msec(11)
	frames += 1
	if frames < 1800:          # ~20 s: countdown, then ~30 beats incl. the first wall
		return false
	print("SMOKE hits=%d misses=%d score=%d max=%d combo=%d bombs=%d energy=%.2f walls_seen=%d" % [
		main.hits, main.misses, main.score, main.max_score, main.max_combo, main.bomb_hits, main.energy, main._next_wall])
	if main.hits < 15 or main.misses > main.hits / 8 or main.bomb_hits > 0 or main.energy <= 0.0 or main.score < main.max_score / 3:
		push_error("SMOKE FAIL")
		quit(1)
	return true
