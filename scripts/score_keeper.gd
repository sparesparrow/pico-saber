class_name ScoreKeeper
extends Node
## Score, combo, multiplier, energy and accuracy of one run.
## A cut scores up to CutScorer.MAX_POINTS × multiplier (1–4, +1 every 8 combo); the points arrive
## once the follow-through is measured (points_scored). Misses drain energy; at zero the level fails.

signal points_scored(points: int, at: Vector3)
signal combo_broken                       # a combo of 4 or more ended

const ENERGY_START := 0.6      # 6 misses in a row fail at the start, 10 with full energy
const ENERGY_HIT := 0.015      # below about 87 % hits the energy runs down
const ENERGY_MISS := 0.1
const ENERGY_BAD_CUT := 0.075
const ENERGY_BOMB := 0.12
const ENERGY_WALL := 0.45      # per second inside a wall
const RANKS := [[95.0, "S+"], [90.0, "S"], [80.0, "A"], [65.0, "B"], [50.0, "C"]]

var score := 0
var max_score := 0             # what a perfect run would have scored so far
var combo := 0
var max_combo := 0
var hits := 0
var misses := 0
var bomb_hits := 0
var energy := ENERGY_START
var scorers: Array[CutScorer] = [CutScorer.new(), CutScorer.new()]
var _judged := 0


func reset() -> void:
	for s in scorers:
		s.flush()
		s.reset()
	score = 0
	max_score = 0
	combo = 0
	max_combo = 0
	hits = 0
	misses = 0
	bomb_hits = 0
	energy = ENERGY_START
	_judged = 0


## Feeds saber `hand`'s blade direction to its cut scorer; finished cuts add their points.
func track(hand: int, blade_dir: Vector3, delta: float) -> void:
	for done in scorers[hand].update(blade_dir, delta):
		_add_cut_score(done)


## Scores every cut still waiting for its follow-through (end of the level).
func flush() -> void:
	for s in scorers:
		for done in s.flush():
			_add_cut_score(done)


func reset_scorer(hand: int) -> void:
	scorers[hand].reset()


func hit(hand: int, off_centre: float, at: Vector3) -> void:
	combo += 1
	max_combo = maxi(max_combo, combo)
	hits += 1
	_count_note()
	energy = minf(energy + ENERGY_HIT, 1.0)
	scorers[hand].cut(off_centre, at, multiplier())


func miss(cost: float) -> void:
	_break_combo()
	misses += 1
	_count_note()
	_drain(cost)


func bomb() -> void:
	bomb_hits += 1
	_break_combo()
	_drain(ENERGY_BOMB)


## Head inside a wall for `delta` seconds; `entering` on the first frame breaks the combo.
func in_wall(delta: float, entering: bool) -> void:
	if entering:
		_break_combo()
	_drain(ENERGY_WALL * delta)


## Rounding must not leave a sliver of energy: 0.6 - 6 × 0.1 is 3e-17, which cost a seventh miss.
func _drain(cost: float) -> void:
	energy = snappedf(maxf(energy - cost, 0.0), 1e-6)


func multiplier() -> int:
	return mini(1 + combo / 8, 4)


## Progress toward the next multiplier step, 0..1 (full at ×4).
func multiplier_fill() -> float:
	var mult := multiplier()
	return 1.0 if mult == 4 else (combo % 8) / 8.0


func accuracy() -> float:
	return 100.0 * score / maxf(max_score, 1.0)


static func rank(acc: float) -> String:
	for r in RANKS:
		if acc >= r[0]:
			return r[1]
	return "D"


func _add_cut_score(done: Dictionary) -> void:
	score += done.points * done.multiplier
	points_scored.emit(done.points, done.at)


func _break_combo() -> void:
	if combo >= 4:
		combo_broken.emit()
	combo = 0


## Each judged note adds what a perfect run would have scored, for accuracy.
func _count_note() -> void:
	_judged += 1
	max_score += CutScorer.MAX_POINTS * mini(1 + _judged / 8, 4)   # same multiplier a full combo has
