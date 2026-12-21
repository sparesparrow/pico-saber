class_name LevelGenerator
## The built-in chart for the procedural BeatSynth track: one decision per beat
## (rest, single, pair, dot), plus the odd bomb and wall. Seeded, so every run is the same song.

const GO_BEAT := 8              # countdown runs over the bar before this
const BEATS := 128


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
