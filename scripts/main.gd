extends Node3D
## PICO Saber: cubes fly in on the beat, slice them with the matching saber.
## Red cube = left saber, blue cube = right saber. Swing through it; following the arrow scores more,
## any other direction still counts. Stage, sabers, HUD, slice effects and sounds live in their own scripts.
## A/X button restarts. Without a headset it runs in autoplay so the desktop shows a demo.
## The scene is built in code (same approach as VRMIDIPiano/godot-app) to keep diffs readable.

const SPAWN_DIST := 20.0       # metres the cubes travel
const SPEED := 8.0             # m/s, so a cube is visible 2.5 s before its beat
const HIT_Z := -0.7            # where a cube sits exactly on the beat
const CUBE := NoteCube.SIZE
const HIT_RADIUS := 0.3        # blade-to-cube-centre distance that counts
const MIN_SWING := 1.2         # m/s at the blade tip
const LANES_X := [-0.5, -0.17, 0.17, 0.5]
const LANES_Y := [0.85, 1.2, 1.55]
const INTRO_BEATS := 4
const COLORS := [Color(1.0, 0.2, 0.25), Color(0.15, 0.55, 1.0)]  # left, right
const PERFECT_DZ := 0.6        # metres from the beat line that still count as on time
const POINTS := {"PERFECT": 115, "GREAT": 100, "GOOD": 50}

var xr_interface: OpenXRInterface
var xr_active := false
var autoplay := false

var music: BeatSynth
var sabers: Array[Node3D] = []           # holders, 0 left, 1 right
var blades: Array[Saber] = []
var controllers: Array[XRController3D] = []
var _prev_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

var cubes: Array[Dictionary] = []        # {node, hand, arrive, cut}
var next_beat := INTRO_BEATS
var rng := RandomNumberGenerator.new()

var score := 0
var combo := 0
var hits := 0
var misses := 0
var stage: Stage
var hud: Hud
var fx: SliceFx
var sfx: SliceSound


func _ready() -> void:
	rng.seed = 1984
	_init_xr()
	autoplay = not xr_active
	stage = Stage.new()
	stage.speed = SPEED
	stage.hit_z = HIT_Z
	stage.colors = COLORS
	add_child(stage)
	_build_rig()
	hud = Hud.new()
	add_child(hud)
	fx = SliceFx.new()
	add_child(fx)
	sfx = SliceSound.new()
	add_child(sfx)
	music = BeatSynth.new()
	add_child(music)
	print("PICO Saber ready xr=%s autoplay=%s bpm=%s" % [xr_active, autoplay, music.bpm])


func _process(delta: float) -> void:
	var now := music.song_time()
	_spawn_until(now + SPAWN_DIST / SPEED)
	if autoplay:
		_autoplay(now)
	_move_cubes(now)
	_check_hits(delta)
	stage.beat(now, music.beat_len(), delta)
	_refresh_hud()


# XR --------------------------------------------------------------------
func _init_xr() -> void:
	xr_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr_interface and xr_interface.is_initialized():
		xr_active = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		xr_interface.session_begun.connect(_on_session_begun)
	else:
		push_warning("OpenXR not initialised; running desktop autoplay")


func _on_session_begun() -> void:
	var best := 0.0
	for r in xr_interface.get_available_display_refresh_rates():
		if r <= 90.5 and r > best:
			best = r
	if best > 0.0:
		xr_interface.display_refresh_rate = best
		Engine.physics_ticks_per_second = int(round(best))


# Scene -----------------------------------------------------------------
func _build_rig() -> void:
	var origin := XROrigin3D.new()
	add_child(origin)
	var cam := XRCamera3D.new()
	cam.position = Vector3(0, 1.6, 0.4)
	cam.near = 0.02
	origin.add_child(cam)
	for i in 2:
		var holder: Node3D
		if xr_active:
			var ctrl := XRController3D.new()
			ctrl.tracker = "left_hand" if i == 0 else "right_hand"
			ctrl.pose = "aim"
			ctrl.button_pressed.connect(_on_button)
			controllers.append(ctrl)
			holder = ctrl
		else:
			holder = Node3D.new()
			holder.position = Vector3(-0.3 if i == 0 else 0.3, 1.0, 0.0)
		origin.add_child(holder)
		var blade := Saber.new(COLORS[i])
		holder.add_child(blade)
		blades.append(blade)
		sabers.append(holder)


# Map: one decision per beat, made SPAWN_DIST/SPEED seconds ahead --------
func _spawn_until(horizon: float) -> void:
	while next_beat * music.beat_len() <= horizon:
		var arrive := next_beat * music.beat_len()
		var roll := rng.randf()
		if roll < 0.15:
			pass                                   # rest
		elif roll < 0.3:
			var cut := _pick_cut()                     # a pair swings the same way
			_spawn(0, arrive, rng.randi_range(0, 1), cut)
			_spawn(1, arrive, rng.randi_range(2, 3), cut)
		else:
			var hand := rng.randi_range(0, 1)
			_spawn(hand, arrive, rng.randi_range(0, 2) + hand, _pick_cut())  # mostly own side, sometimes centre
		next_beat += 1


func _pick_cut() -> Vector2:
	var roll := rng.randf()
	if roll < 0.5:
		return NoteCube.CUTS.down
	if roll < 0.7:
		return NoteCube.CUTS.up
	return NoteCube.CUTS.left if roll < 0.85 else NoteCube.CUTS.right


func _spawn(hand: int, arrive: float, lane: int, cut: Vector2) -> void:
	var mi := NoteCube.make(hand, COLORS, cut)
	mi.position = Vector3(LANES_X[lane], LANES_Y[rng.randi_range(0, LANES_Y.size() - 1)], -SPAWN_DIST)
	add_child(mi)
	cubes.append({"node": mi, "hand": hand, "arrive": arrive, "cut": cut})


func _move_cubes(now: float) -> void:
	for i in range(cubes.size() - 1, -1, -1):
		var c: Dictionary = cubes[i]
		var n: Node3D = c.node
		n.position.z = HIT_Z - SPEED * (c.arrive - now)
		if now > c.arrive + 0.35:                  # flew past the player
			n.queue_free()
			cubes.remove_at(i)
			_miss(Vector3(n.position.x, n.position.y, HIT_Z - 0.4), "MISS")


# Hits -------------------------------------------------------------------
func _check_hits(delta: float) -> void:
	for i in 2:
		var seg := blades[i].segment()
		var swing := seg[1] - _prev_tip[i]
		var tip_speed := swing.length() / maxf(delta, 1e-4)
		var mid_tip := (seg[1] + _prev_tip[i]) * 0.5   # catches fast swings that jump over a cube
		_prev_tip[i] = seg[1]
		if tip_speed < MIN_SWING:
			continue
		for k in range(cubes.size() - 1, -1, -1):
			var c: Dictionary = cubes[k]
			var p: Vector3 = (c.node as Node3D).global_position
			if absf(p.z - HIT_Z) > 1.2:
				continue
			var d := minf(_dist_to_segment(p, seg[0], seg[1]), _dist_to_segment(p, seg[0], mid_tip))
			if d < HIT_RADIUS:
				cubes.remove_at(k)
				if c.hand == i:
					_hit(c, swing, seg[1] - seg[0], i)
				else:
					fx.sparks(p, swing.normalized(), Color.WHITE)
					(c.node as Node3D).queue_free()
					_miss(p, "WRONG SABER")


func _dist_to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _hit(c: Dictionary, swing: Vector3, blade: Vector3, hand: int) -> void:
	var n: MeshInstance3D = c.node
	var cut: Vector2 = c.cut
	var with_arrow := Vector2(swing.x, swing.y).normalized().dot(cut) > 0.4
	var on_time := absf(n.position.z - HIT_Z) < PERFECT_DZ
	var grade := "GOOD"
	if with_arrow:
		grade = "PERFECT" if on_time else "GREAT"
	combo += 1
	hits += 1
	score += POINTS[grade] * _multiplier()
	var color: Color = COLORS[hand]
	hud.popup(grade, {"PERFECT": Color(1, 0.9, 0.4), "GREAT": color.lightened(0.5), "GOOD": Color(0.8, 0.8, 0.8)}[grade], n.position + Vector3(0, 0.3, 0))
	var normal := blade.cross(swing).normalized()   # the plane the blade swept through
	if normal == Vector3.ZERO:
		normal = Vector3.RIGHT
	fx.slice(n, normal, swing, color)
	sfx.hit(grade == "PERFECT")
	if hand < controllers.size():
		controllers[hand].trigger_haptic_pulse("haptic", 0.0, 1.0 if grade == "PERFECT" else 0.6, 0.07, 0.0)


func _miss(at: Vector3, text: String) -> void:
	if combo >= 4:
		stage.flash(Color(1, 0.1, 0.1))
		hud.combo_break()
	combo = 0
	misses += 1
	hud.popup(text, Color(1, 0.3, 0.3), at)
	sfx.miss()


func _multiplier() -> int:
	return mini(1 + combo / 8, 4)

func _refresh_hud() -> void:
	var mult := _multiplier()
	hud.set_state(score, combo, mult, 1.0 if mult == 4 else (combo % 8) / 8.0, hits, hits + misses)


func _on_button(name: String) -> void:
	if name == "ax_button":
		restart()


func restart() -> void:
	for c in cubes:
		(c.node as Node3D).queue_free()
	cubes.clear()
	fx.clear()
	hud.show_title("GO!")
	score = 0
	combo = 0
	hits = 0
	misses = 0
	next_beat = int(music.song_time() / music.beat_len()) + INTRO_BEATS


# Desktop demo: each saber swings through its next cube along the arrow, on the beat --
func _autoplay(now: float) -> void:
	for i in 2:
		var target: Dictionary = {}
		for c in cubes:
			if c.hand == i and c.arrive >= now - 0.05 and (target.is_empty() or c.arrive < target.arrive):
				target = c
		if target.is_empty():
			continue
		var p: Vector3 = (target.node as Node3D).position
		var cut: Vector2 = target.cut
		var k := clampf((target.arrive - now) * 6.0, -0.6, 0.6)   # wind up against the arrow, then sweep along it
		sabers[i].position = Vector3(p.x - cut.x * k, p.y - cut.y * k, HIT_Z + 0.55)
