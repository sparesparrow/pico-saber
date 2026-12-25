extends SceneTree
## Can a person play it? A fallible player aims every swing at the note as it LOOKS half a second before its beat,
## with human errors in place, angle and timing, on a fast chart made here. A note still rising or tilted by then
## sends the swing astray. Autoplay (smoke.gd) can't notice: it knows where every note ends up.
##   godot --headless --xr-mode off --path . -s res://tests/playability_test.gd

const DT := 1.0 / 90.0
const DECIDE := 0.5             # s before the beat at which the player takes aim
const AIM_ERROR := 0.07         # m, standard deviation in x and y
const ANGLE_ERROR := 0.25       # rad
const TIME_ERROR := 0.025       # s
const REACH := 0.5              # m the swing starts before the note and ends after it
const SWING := 0.09             # s from its start to the note
const WIND_UP := 0.35           # s to the start of the next swing

const NOTES := 300
const STEP := 0.2               # s between notes; hands take turns
const JUMP_SPEED := 18.0        # m/s, a fast Expert+ chart
const REACTION := 0.45          # s; a slower chart shows its notes long enough to hide the fault
## Measured on 8 seeds: 99-100 % with notes risen and upright early (NoteSpawner RISE 0.4, TURN 0.35, TILT 0.5),
## 85-88 % when they rose and turned almost up to the beat (0.95, 0.9, 0.9).
const MIN_HIT := 0.95

var failures := 0
var tally := {}


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("PLAYABILITY FAIL: " + what)


func _initialize() -> void:
	var rig := SaberRig.new()
	root.add_child(rig)
	var sp := NoteSpawner.new()
	root.add_child(sp)
	for s: String in ["note_cut", "note_wrong_saber", "note_bad_cut"]:
		sp.connect(s, func(node: Node3D, _hand: int) -> void: _judged(s, node))
	sp.note_missed.connect(func(_at: Vector3) -> void: _judged("note_missed"))
	await process_frame                      # SaberRig builds its sabers in _ready()
	_play(rig, sp, _chart())
	var hit: float = tally.get("note_cut", 0) / float(NOTES)
	print("PLAYABILITY hit %.1f %% of %d notes, aiming %.1f s before the beat: %s" % [hit * 100.0, NOTES, DECIDE, tally])
	check(hit >= MIN_HIT, "a fallible player hits only %.1f %%, wanted %.0f %%" % [hit * 100.0, MIN_HIT * 100.0])
	print("PLAYABILITY %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


func _judged(result: String, node: Node3D = null) -> void:
	tally[result] = tally.get(result, 0) + 1
	if node:
		node.queue_free()


## Each hand on its own two lanes, any row, swinging down and up in turn with the arrow up to 45° off.
func _chart() -> Level:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lv := Level.new()
	lv.note_jump_speed = JUMP_SPEED
	lv.reaction_time = REACTION
	for i in NOTES:
		var hand := i % 2
		var cut := Vector2.DOWN if i % 4 >= 2 else Vector2.UP
		lv.add_note(2.0 + i * STEP, rng.randi_range(0, 1) + hand * 2, rng.randi_range(0, 2), hand,
			-cut.rotated(rng.randi_range(-1, 1) * PI / 4.0))
	lv.finish()
	return lv


func _play(rig: SaberRig, sp: NoteSpawner, lv: Level) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# per hand: where it aims and when, {time, at, swing: is it cutting on the way there}
	var paths: Array[Array] = [[{"time": 0.0, "at": Vector2(-0.3, 1.0), "swing": false}],
		[{"time": 0.0, "at": Vector2(0.3, 1.0), "swing": false}]]
	var aimed: Array[float] = [0.0, 0.0]     # beat of the last note each hand took aim at
	var now := 0.0
	sp.reset(lv)
	while now < lv.length + 0.6:
		now += DT
		sp.spawn_until(now + sp.spawn_time())
		sp.move(now, 0.4)
		for c in sp.cubes:
			if c.arrive - now <= DECIDE and c.arrive > aimed[c.hand]:
				aimed[c.hand] = c.arrive
				_take_aim(paths[c.hand], c, now, rng)
		for hand in 2:
			_point(rig.holders[hand], hand, _aim_at(paths[hand], now))
		rig.track(DT)
		sp.judge(rig)


## Plans the swing through a note from its place and tilt on screen right now.
func _take_aim(path: Array, c: Dictionary, now: float, rng: RandomNumberGenerator) -> void:
	var node: Node3D = c.node
	var seen := Vector2(node.position.x, node.position.y) + Vector2(rng.randfn(0.0, AIM_ERROR), rng.randfn(0.0, AIM_ERROR))
	var arrow: Vector2 = c.cut.rotated(node.rotation.z - c.turn + rng.randfn(0.0, ANGLE_ERROR))
	var beat: float = c.arrive + rng.randfn(0.0, TIME_ERROR)
	path[-1].time = maxf(path[-1].time, now)     # a waiting hand sets off now
	path.append({"time": beat - SWING, "at": seen - arrow * REACH, "swing": false})
	path.append({"time": beat + SWING, "at": seen + arrow * REACH, "swing": true})


## Where the hand's path is at `now`; it hurries to the start of a swing and waits there.
func _aim_at(path: Array, now: float) -> Vector2:
	while path.size() > 1 and path[1].time <= now:
		path.pop_front()
	if path.size() == 1:
		return path[0].at
	var gone: float = now - path[0].time
	var span: float = path[1].time - path[0].time
	var way := gone / span if path[1].swing else smoothstep(0.0, minf(span, WIND_UP), gone)
	return path[0].at.lerp(path[1].at, way)


## Blade through `at` on the plane where notes are due, from a hand that follows it halfway.
func _point(holder: Node3D, hand: int, at: Vector2) -> void:
	var grip := Vector2(-0.2 if hand == 0 else 0.2, 1.1).lerp(at, 0.45)
	holder.look_at_from_position(Vector3(grip.x, grip.y, -0.05), Vector3(at.x, at.y, NoteSpawner.HIT_Z), Vector3(0.01, 1.0, 0.02))
