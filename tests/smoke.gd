extends SceneTree
## Headless smoke test: autoplay must slice cubes on the beat and score.
##   godot --headless --xr-mode off --path . -s res://tests/smoke.gd
var main
var frames := 0

func _init() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	OS.delay_msec(11)
	frames += 1
	if frames < 1000:          # ~11 s, about 16 beats after the intro
		return false
	print("SMOKE hits=%d misses=%d score=%d live=%d" % [main.hits, main.misses, main.score, main.cubes.size()])
	if main.hits < 8 or main.misses > main.hits / 4:
		push_error("SMOKE FAIL")
		quit(1)
	return true
