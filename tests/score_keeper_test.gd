extends SceneTree
## Energy rules: how many mistakes in a row fail a level.
##   godot --headless --xr-mode off --path . -s res://tests/score_keeper_test.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("SCORE FAIL: " + what)


func misses_to_fail(start: float, cost: float) -> int:
	var keeper := ScoreKeeper.new()
	keeper.energy = start
	var n := 0
	while keeper.energy > 0.0 and n < 100:
		keeper.miss(cost)
		n += 1
	keeper.free()
	return n


func _initialize() -> void:
	var from_start := misses_to_fail(ScoreKeeper.ENERGY_START, ScoreKeeper.ENERGY_MISS)
	var from_full := misses_to_fail(1.0, ScoreKeeper.ENERGY_MISS)
	var bad_cuts := misses_to_fail(ScoreKeeper.ENERGY_START, ScoreKeeper.ENERGY_BAD_CUT)
	check(from_start == 6, "%d misses in a row fail at the start, not 6" % from_start)
	check(from_full == 10, "%d misses in a row fail with full energy, not 10" % from_full)
	check(bad_cuts == 8, "%d bad cuts in a row fail at the start, not 8" % bad_cuts)

	var keeper := ScoreKeeper.new()
	for i in 90:
		keeper.in_wall(1.0 / 90.0, i == 0)
	check(is_equal_approx(keeper.energy, ScoreKeeper.ENERGY_START - ScoreKeeper.ENERGY_WALL), "one second in a wall: %f" % keeper.energy)
	keeper.free()
	print("SCORE %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
