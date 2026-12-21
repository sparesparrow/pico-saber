extends Node3D
## PICO Saber: cubes fly in on the beat, slice them with the matching saber.
## Orange cube = left saber, teal cube = right saber. Cut arrow cubes the way the arrow points,
## dot cubes any way; don't touch bombs; dodge walls with your head. Misses drain energy, at zero the level fails.
## A cut scores up to 115 × multiplier for a big swing through the cube's centre (see CutScorer).
## A/X restarts, B/Y opens the song list (custom levels, see LevelLoader).
## Without a headset it runs the built-in level in autoplay so the desktop shows a demo.
## The scene is built in code (same approach as VRMIDIPiano/godot-app) to keep diffs readable.

enum State { MENU, PLAYING, RESULTS }

const SPAWN_DIST := 20.0       # metres the cubes travel
const SPEED := 8.0             # m/s, so a cube is visible 2.5 s before its beat
const HIT_Z := -0.7            # where a cube sits exactly on the beat
const CUBE := NoteCube.SIZE
const HIT_RADIUS := 0.3        # blade-to-cube-centre distance that counts
const MIN_SWING := 1.2         # m/s at the blade tip
const CUT_LENIENCY := 0.42     # cos of the widest angle (65°) between swing and arrow that still counts
const LANE_W := 0.45
const LANES_X := [-0.675, -0.225, 0.225, 0.675]
const LANES_Y := [0.8, 1.22, 1.64]
const WALL_LAYERS := [0.0, 0.6, 1.3]   # bottom of a wall starting at layer y
const WALL_UNIT := 0.5         # metres per wall height unit (full height = 5)
const HEAD_R := 0.1
const COLORS := [Color(1.0, 0.42, 0.1), Color(0.1, 0.9, 0.75)]  # left, right
const ENERGY_HIT := 0.01
const ENERGY_MISS := 0.12
const ENERGY_BAD_CUT := 0.1
const ENERGY_BOMB := 0.15
const ENERGY_WALL := 0.6       # per second inside a wall
const SONGS_PER_PAGE := 5

var xr_interface: OpenXRInterface
var xr_active := false
var autoplay := false

var music: Node                          # BeatSynth or SongPlayer: song_time(), beat_len()
var level: Level
var state := State.MENU
var camera: XRCamera3D
var sabers: Array[Node3D] = []           # holders, 0 left, 1 right
var blades: Array[Saber] = []
var controllers: Array[XRController3D] = []
var scorers: Array[CutScorer] = [CutScorer.new(), CutScorer.new()]
var _prev_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_tip2: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _swing: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _tip_speed: Array[float] = [0.0, 0.0]
var _mid_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

var cubes: Array[Dictionary] = []        # {node, kind, hand, arrive, cut}
var walls: Array[Dictionary] = []        # {node, time, duration, x0, x1, y0, y1}
var _next_note := 0
var _next_wall := 0

var score := 0
var max_score := 0                       # what a perfect run would have scored so far
var combo := 0
var max_combo := 0
var hits := 0
var misses := 0
var bomb_hits := 0
var energy := 0.5
var _judged := 0
var _in_wall := false
var _countdown := 99
var _results_t := 0.0
var _songs: Array[Dictionary] = []
var _menu_kind := ""
var _menu_page := 0
var _menu_song: Dictionary = {}
var _auto_swing: Array[Dictionary] = [{}, {}]   # autoplay: {arrive, x, y, cut} per hand

var stage: Stage
var hud: Hud
var fx: SliceFx
var sfx: SliceSound
var menu: SliceMenu


func _ready() -> void:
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
	hud.attach_veil(camera)
	fx = SliceFx.new()
	add_child(fx)
	sfx = SliceSound.new()
	add_child(sfx)
	menu = SliceMenu.new()
	add_child(menu)
	menu.chosen.connect(_on_menu_chosen)
	for root in LevelLoader.roots():
		_songs.append_array(LevelLoader.list_songs(root))
	if autoplay or _songs.is_empty():
		start_level(LevelGenerator.procedural(120.0))
	else:
		_show_songs(0)
	print("PICO Saber ready xr=%s autoplay=%s songs=%d" % [xr_active, autoplay, _songs.size()])


func _process(delta: float) -> void:
	var now: float = music.song_time() if music else 0.0
	if music:
		stage.beat(now, music.beat_len(), delta)
	if state == State.PLAYING:
		_spawn_until(now + SPAWN_DIST / SPEED)
		if autoplay:
			_autoplay(now)
		_move_cubes(now)
		_move_walls(now)
	_track_sabers(delta)
	match state:
		State.PLAYING:
			_check_hits()
			_check_head(delta)
			_run_countdown(now)
			_refresh_hud()
			if energy <= 0.0 and not autoplay:
				_finish(false)
			elif now > level.length + 1.0 and cubes.is_empty() and walls.is_empty():
				_finish(true)
		State.MENU, State.RESULTS:
			menu.handle([blades[0].segment(), blades[1].segment()], _tip_speed, MIN_SWING, delta)
			if state == State.RESULTS and autoplay:
				_results_t += delta
				if _results_t > 5.0:
					start_level(level)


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
	camera = XRCamera3D.new()
	camera.position = Vector3(0, 1.6, 0.4)
	camera.near = 0.02
	origin.add_child(camera)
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


# Level flow --------------------------------------------------------------
func start_level(lv: Level) -> void:
	level = lv
	if music:
		music.queue_free()
	if lv.song_path == "":
		var synth := BeatSynth.new()
		synth.bpm = lv.bpm
		music = synth
	else:
		music = SongPlayer.from_file(lv.song_path, lv.bpm)
	add_child(music)
	for c in cubes:
		(c.node as Node3D).queue_free()
	cubes.clear()
	for w in walls:
		(w.node as Node3D).queue_free()
	walls.clear()
	fx.clear()
	for s in scorers:
		s.flush()
		s.reset()
	_next_note = 0
	_next_wall = 0
	score = 0
	max_score = 0
	combo = 0
	max_combo = 0
	hits = 0
	misses = 0
	bomb_hits = 0
	energy = 0.5
	_judged = 0
	_in_wall = false
	_countdown = 99
	_auto_swing = [{}, {}]
	state = State.PLAYING
	menu.hide_menu()
	hud.show_panels(true)
	hud.set_veil(0.0)
	hud.show_title(lv.title if lv.difficulty == "" else "%s\n%s" % [lv.title, lv.difficulty], 1.5)


func _run_countdown(now: float) -> void:
	var left := level.go_time - now
	if left > 0.0 and left <= 3.0:
		var n := ceili(left)
		if n != _countdown:
			_countdown = n
			hud.show_title(str(n), 0.9)
	elif left <= 0.0 and _countdown > 0 and _countdown <= 3:
		_countdown = 0
		hud.show_title("GO!", 0.8)


func _finish(cleared: bool) -> void:
	for s in scorers:
		for done in s.flush():
			_add_cut_score(done)
	if not cleared:
		music.stream_paused = true              # the world freezes on a fail
		for c in cubes:
			fx.sparks((c.node as Node3D).global_position, Vector3.DOWN, Color(1, 0.3, 0.3))
			(c.node as Node3D).queue_free()
		cubes.clear()
	state = State.RESULTS
	_results_t = 0.0
	hud.set_veil(0.0)
	var acc := 100.0 * score / maxf(max_score, 1.0)
	var body := "%s%s\n\nScore %d    Rank %s\nAccuracy %.1f %%    Max combo %d\nNotes %d / %d" % [
		level.title, "" if level.difficulty == "" else "  ·  " + level.difficulty,
		score, _rank(acc) if cleared else "–", acc, max_combo, hits, level.note_count()]
	_menu_kind = "results"
	menu.show_menu("LEVEL CLEARED" if cleared else "LEVEL FAILED", body, ["RETRY", "SONGS"])


func _rank(acc: float) -> String:
	for r in [[95.0, "S+"], [90.0, "S"], [80.0, "A"], [65.0, "B"], [50.0, "C"]]:
		if acc >= r[0]:
			return r[1]
	return "D"


func _show_songs(page: int) -> void:
	state = State.MENU
	hud.show_panels(false)
	_menu_kind = "songs"
	_menu_page = page
	var items: Array = ["Built-in beat · 120 BPM"]
	var first := page * SONGS_PER_PAGE
	for i in range(first, mini(first + SONGS_PER_PAGE, _songs.size())):
		items.append("%s – %s" % [_songs[i].title, _songs[i].artist])
	if first + SONGS_PER_PAGE < _songs.size():
		items.append("MORE ▸")
	elif page > 0:
		items.append("◂ FIRST PAGE")
	menu.show_menu("PICO SABER", "Slice a song to play it", items)


func _on_menu_chosen(index: int) -> void:
	match _menu_kind:
		"results":
			if index == 0:
				start_level(level)
			elif _songs.is_empty():
				start_level(LevelGenerator.procedural(120.0))
			else:
				_show_songs(_menu_page)
		"songs":
			var first := _menu_page * SONGS_PER_PAGE
			var shown := mini(SONGS_PER_PAGE, _songs.size() - first)
			if index == 0:
				start_level(LevelGenerator.procedural(120.0))
			elif index <= shown:
				_menu_song = _songs[first + index - 1]
				_menu_kind = "difficulty"
				var items: Array = []
				for d in _menu_song.difficulties:
					items.append(d.name)
				items.append("◂ BACK")
				menu.show_menu(_menu_song.title, _menu_song.artist, items)
			else:
				_show_songs(_menu_page + 1 if first + SONGS_PER_PAGE < _songs.size() else 0)
		"difficulty":
			if index < _menu_song.difficulties.size():
				start_level(LevelLoader.load_level(_menu_song, _menu_song.difficulties[index]))
			else:
				_show_songs(_menu_page)


# Map: spawn what the level holds, SPAWN_DIST/SPEED seconds ahead ----------
func _spawn_until(horizon: float) -> void:
	while _next_note < level.notes.size() and level.notes[_next_note].time <= horizon:
		var e: Dictionary = level.notes[_next_note]
		_next_note += 1
		if e.kind == "bomb":
			_spawn_bomb(e)
		else:
			_spawn(e)
	while _next_wall < level.walls.size() and level.walls[_next_wall].time <= horizon:
		_spawn_wall(level.walls[_next_wall])
		_next_wall += 1


func _spawn(e: Dictionary) -> void:
	var mi := NoteCube.make(e.hand, COLORS, e.cut)
	mi.position = Vector3(LANES_X[e.x], LANES_Y[e.y], -SPAWN_DIST)
	add_child(mi)
	cubes.append({"node": mi, "kind": "note", "hand": e.hand, "arrive": e.time, "cut": e.cut})


func _spawn_bomb(e: Dictionary) -> void:
	var mi := NoteBomb.make()
	mi.position = Vector3(LANES_X[e.x], LANES_Y[e.y], -SPAWN_DIST)
	add_child(mi)
	cubes.append({"node": mi, "kind": "bomb", "hand": -1, "arrive": e.time, "cut": Vector2.ZERO})


func _spawn_wall(e: Dictionary) -> void:
	var x0: float = LANES_X[0] - LANE_W / 2.0 + e.x * LANE_W
	var x1: float = x0 + e.width * LANE_W
	var y0: float = WALL_LAYERS[clampi(e.y, 0, 2)] + maxf(e.y - 2, 0) * 0.35
	var y1: float = minf(y0 + e.height * WALL_UNIT, 3.0)
	var depth: float = maxf(e.duration * SPEED, 0.05)
	var mi := ObstacleWall.make(Vector3(x1 - x0, y1 - y0, depth))
	mi.position = Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, -SPAWN_DIST - depth / 2.0)
	add_child(mi)
	walls.append({"node": mi, "time": e.time, "duration": e.duration, "x0": x0, "x1": x1, "y0": y0, "y1": y1})


func _move_cubes(now: float) -> void:
	for i in range(cubes.size() - 1, -1, -1):
		var c: Dictionary = cubes[i]
		var n: Node3D = c.node
		n.position.z = HIT_Z - SPEED * (c.arrive - now)
		if now > c.arrive + 0.35:                  # flew past the player
			n.queue_free()
			cubes.remove_at(i)
			if c.kind == "note":
				_miss(Vector3(n.position.x, n.position.y, HIT_Z - 0.4), "MISS", ENERGY_MISS)


func _move_walls(now: float) -> void:
	for i in range(walls.size() - 1, -1, -1):
		var w: Dictionary = walls[i]
		var front: float = _wall_front(w, now)
		var n: Node3D = w.node
		n.position.z = front - n.scale.z / 2.0
		if front - n.scale.z > camera.global_position.z + 1.0:
			n.queue_free()
			walls.remove_at(i)


func _wall_front(w: Dictionary, now: float) -> float:
	return HIT_Z - SPEED * (w.time - now)


# Hits -------------------------------------------------------------------
## Blade motion this frame; feeds hit tests, the menu and the cut scorers.
func _track_sabers(delta: float) -> void:
	for i in 2:
		var seg := blades[i].segment()
		_swing[i] = seg[1] - _prev_tip2[i]          # two frames: steadier direction
		_tip_speed[i] = (seg[1] - _prev_tip[i]).length() / maxf(delta, 1e-4)
		_mid_tip[i] = (seg[1] + _prev_tip[i]) * 0.5   # catches fast swings that jump over a cube
		_prev_tip2[i] = _prev_tip[i]
		_prev_tip[i] = seg[1]
		for done in scorers[i].update((seg[1] - seg[0]).normalized(), delta):
			_add_cut_score(done)


func _check_hits() -> void:
	for i in 2:
		var seg := blades[i].segment()
		if _tip_speed[i] < MIN_SWING:
			continue
		for k in range(cubes.size() - 1, -1, -1):
			var c: Dictionary = cubes[k]
			var p: Vector3 = (c.node as Node3D).global_position
			if absf(p.z - HIT_Z) > 1.2:
				continue
			var d := minf(_dist_to_segment(p, seg[0], seg[1]), _dist_to_segment(p, seg[0], _mid_tip[i]))
			if c.kind == "bomb":
				if d < NoteBomb.RADIUS + 0.05:
					cubes.remove_at(k)
					_bomb(c, i)
				continue
			if d < HIT_RADIUS:
				cubes.remove_at(k)
				if c.hand != i:
					fx.sparks(p, _swing[i].normalized(), Color.WHITE)
					(c.node as Node3D).queue_free()
					_miss(p, "WRONG SABER", ENERGY_MISS)
				elif c.cut != Vector2.ZERO and Vector2(_swing[i].x, _swing[i].y).normalized().dot(c.cut) < CUT_LENIENCY:
					fx.slice(c.node, _cut_normal(seg, i), _swing[i], Color(0.6, 0.6, 0.6))
					_miss(p, "BAD CUT", ENERGY_BAD_CUT)
				else:
					_hit(c, seg, i)


func _dist_to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Normal of the plane the blade swept through.
func _cut_normal(seg: Array[Vector3], i: int) -> Vector3:
	var n := (seg[1] - seg[0]).cross(_swing[i]).normalized()
	return n if n != Vector3.ZERO else Vector3.RIGHT


func _hit(c: Dictionary, seg: Array[Vector3], hand: int) -> void:
	var n: MeshInstance3D = c.node
	var normal := _cut_normal(seg, hand)
	var off_centre := absf((n.global_position - seg[0]).dot(normal))
	combo += 1
	max_combo = maxi(max_combo, combo)
	hits += 1
	_count_note()
	energy = minf(energy + ENERGY_HIT, 1.0)
	scorers[hand].cut(off_centre, n.position + Vector3(0, 0.3, 0), _multiplier())
	fx.slice(n, normal, _swing[hand], COLORS[hand])
	sfx.hit(off_centre < 0.08)
	if hand < controllers.size():
		controllers[hand].trigger_haptic_pulse("haptic", 0.0, 0.8, 0.07, 0.0)


func _add_cut_score(done: Dictionary) -> void:
	score += done.points * done.multiplier
	var col := Color(0.6, 0.6, 0.65)
	if done.points >= 110:
		col = Color(1, 0.85, 0.35)
	elif done.points >= 100:
		col = Color.WHITE
	elif done.points >= 80:
		col = Color(0.8, 0.85, 0.95)
	hud.popup(str(done.points), col, done.at)


func _miss(at: Vector3, text: String, cost: float) -> void:
	_break_combo()
	misses += 1
	_count_note()
	energy = maxf(energy - cost, 0.0)
	hud.popup(text, Color(1, 0.3, 0.3), at)
	sfx.miss()


func _bomb(c: Dictionary, hand: int) -> void:
	var p: Vector3 = (c.node as Node3D).global_position
	fx.sparks(p, _swing[hand].normalized(), Color(1, 0.55, 0.2))
	fx.sparks(p, -_swing[hand].normalized(), Color(0.9, 0.9, 1))
	(c.node as Node3D).queue_free()
	bomb_hits += 1
	_break_combo()
	energy = maxf(energy - ENERGY_BOMB, 0.0)
	hud.popup("BOMB", Color(1, 0.4, 0.2), p)
	sfx.miss()
	if hand < controllers.size():
		controllers[hand].trigger_haptic_pulse("haptic", 0.0, 1.0, 0.2, 0.0)


## Head inside a wall drains energy and breaks the combo once on the way in.
func _check_head(delta: float) -> void:
	var h := camera.global_position
	var now: float = music.song_time()
	var inside := false
	for w in walls:
		var front: float = _wall_front(w, now)
		var back: float = front - (w.node as Node3D).scale.z
		if h.x > w.x0 - HEAD_R and h.x < w.x1 + HEAD_R and h.y > w.y0 - HEAD_R and h.y < w.y1 + HEAD_R \
				and h.z > back - HEAD_R and h.z < front + HEAD_R:
			inside = true
			break
	if inside:
		if not _in_wall:
			_break_combo()
		energy = maxf(energy - ENERGY_WALL * delta, 0.0)
	_in_wall = inside
	hud.set_veil(1.0 if inside else 0.0)
	ObstacleWall.set_hot(1.0 if inside else 0.0)


func _break_combo() -> void:
	if combo >= 4:
		stage.flash(Color(1, 0.1, 0.1))
		hud.combo_break()
	combo = 0


## Each judged note adds what a perfect run would have scored, for accuracy.
func _count_note() -> void:
	_judged += 1
	max_score += CutScorer.MAX_POINTS * mini(1 + _judged / 8, 4)   # same multiplier a full combo has


func _multiplier() -> int:
	return mini(1 + combo / 8, 4)


func _refresh_hud() -> void:
	var mult := _multiplier()
	hud.set_state(score, combo, mult, 1.0 if mult == 4 else (combo % 8) / 8.0, hits, hits + misses)
	hud.set_energy(energy)


func _on_button(name: String) -> void:
	if name == "ax_button" and level:
		start_level(level)
	elif name == "by_button" and not _songs.is_empty():
		if music:
			music.stream_paused = true
		_show_songs(0)


# Desktop demo: each saber swings through its next cube along the arrow, on the beat,
# and the head ducks or leans out of walls --
func _autoplay(now: float) -> void:
	for i in 2:
		var sw: Dictionary = _auto_swing[i]
		if sw.is_empty() or now > sw.arrive + 0.08:  # finish the follow-through before moving on
			sw = {}
			for c in cubes:
				if c.hand == i and c.arrive >= now - 0.05 and (sw.is_empty() or c.arrive < sw.arrive):
					var p: Vector3 = (c.node as Node3D).position
					sw = {"arrive": c.arrive, "x": p.x, "y": p.y, "cut": c.cut if c.cut != Vector2.ZERO else Vector2.DOWN}
			if sw.is_empty():
				continue
			_auto_swing[i] = sw
			_place_auto_saber(i, sw, now)
			_prev_tip[i] = blades[i].segment()[1]    # jumped to a new cube: not a swing
			_prev_tip2[i] = _prev_tip[i]
			scorers[i].reset()
		_place_auto_saber(i, sw, now)
	var dodge := Vector3(0, 1.6, 0.4)
	for cand in [Vector3(0, 1.6, 0.4), Vector3(0, 1.0, 0.4), Vector3(0.45, 1.6, 0.4), Vector3(-0.45, 1.6, 0.4)]:
		if not _wall_near(cand, now):
			dodge = cand
			break
	camera.position = camera.position.move_toward(dodge, 4.0 * get_process_delta_time())


## Wrist swing: the blade rotates from behind the arrow, through the cube, and follows through.
func _place_auto_saber(i: int, sw: Dictionary, now: float) -> void:
	var theta := deg_to_rad(clampf((now - sw.arrive) * 900.0, -110.0, 70.0))
	var axis := Vector3.FORWARD.cross(Vector3(sw.cut.x, sw.cut.y, 0)).normalized()
	sabers[i].transform = Transform3D(Basis(axis, theta), Vector3(sw.x, sw.y, HIT_Z + 0.55))


func _wall_near(head: Vector3, now: float) -> bool:
	for w in walls:
		var front := _wall_front(w, now + 0.3)      # look 0.3 s ahead
		var back: float = _wall_front(w, now) - (w.node as Node3D).scale.z
		if head.x > w.x0 - HEAD_R and head.x < w.x1 + HEAD_R and head.y > w.y0 - HEAD_R and head.y < w.y1 + HEAD_R \
				and head.z > back - HEAD_R - 0.3 and head.z < front + HEAD_R:
			return true
	return false
