extends Node3D
## PICO Saber: cubes fly in on the beat, slice them with the matching saber.
## Red cube = left saber, blue cube = right saber. Swing through it; direction doesn't matter.
## A/X button restarts. Without a headset it runs in autoplay so the desktop shows a demo.
## The scene is built in code (same approach as VRMIDIPiano/godot-app) to keep diffs readable.

const SPAWN_DIST := 20.0       # metres the cubes travel
const SPEED := 8.0             # m/s, so a cube is visible 2.5 s before its beat
const HIT_Z := -0.7            # where a cube sits exactly on the beat
const CUBE := 0.38             # cube edge
const HIT_RADIUS := 0.3        # blade-to-cube-centre distance that counts
const MIN_SWING := 1.2         # m/s at the blade tip
const LANES_X := [-0.5, -0.17, 0.17, 0.5]
const LANES_Y := [0.85, 1.2, 1.55]
const INTRO_BEATS := 4
const COLORS := [Color(1.0, 0.2, 0.25), Color(0.15, 0.55, 1.0)]  # left, right

var xr_interface: OpenXRInterface
var xr_active := false
var autoplay := false

var music: BeatSynth
var sabers: Array[Node3D] = []           # 0 left, 1 right
var controllers: Array[XRController3D] = []
var _prev_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

var cubes: Array[Dictionary] = []        # {node, hand, arrive}
var debris: Array[Dictionary] = []       # {node, vel, spin, age}
var next_beat := INTRO_BEATS
var rng := RandomNumberGenerator.new()

var score := 0
var combo := 0
var hits := 0
var misses := 0
var hud: Label3D
var _cube_mesh := BoxMesh.new()
var _cube_mats: Array[StandardMaterial3D] = []


func _ready() -> void:
	rng.seed = 1984
	_init_xr()
	autoplay = not xr_active
	_build_world()
	_build_rig()
	_build_hud()
	music = BeatSynth.new()
	add_child(music)
	_cube_mesh.size = Vector3.ONE * CUBE
	for c in COLORS:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c * 0.6
		_cube_mats.append(m)
	print("PICO Saber ready xr=%s autoplay=%s bpm=%s" % [xr_active, autoplay, music.bpm])


func _process(delta: float) -> void:
	var now := music.song_time()
	_spawn_until(now + SPAWN_DIST / SPEED)
	if autoplay:
		_autoplay(now)
	_move_cubes(now)
	_check_hits(delta)
	_update_debris(delta)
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
func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.7)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.03, 0.12)
	env.fog_density = 0.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 20, 0)
	add_child(sun)
	# runway the cubes travel along
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.4, SPAWN_DIST + 4.0)
	floor_mi.mesh = plane
	floor_mi.position = Vector3(0, 0, -SPAWN_DIST / 2.0)
	floor_mi.material_override = _unshaded(Color(0.06, 0.05, 0.12))
	add_child(floor_mi)
	for x in [-1.2, 1.2]:
		var rail := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.03, 0.03, SPAWN_DIST + 4.0)
		rail.mesh = box
		rail.position = Vector3(x, 0.02, -SPAWN_DIST / 2.0)
		rail.material_override = _unshaded(COLORS[0] if x < 0 else COLORS[1])
		add_child(rail)
	# thin line where the beat lands
	var line := MeshInstance3D.new()
	var lb := BoxMesh.new()
	lb.size = Vector3(2.4, 0.01, 0.02)
	line.mesh = lb
	line.position = Vector3(0, 0.01, HIT_Z)
	line.material_override = _unshaded(Color(1, 1, 1, 0.5))
	add_child(line)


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
		holder.add_child(_make_saber(COLORS[i]))
		sabers.append(holder)


func _make_saber(c: Color) -> Node3D:
	var s := Node3D.new()
	var handle := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.018
	hm.bottom_radius = 0.018
	hm.height = 0.16
	handle.mesh = hm
	handle.rotation_degrees.x = -90
	handle.position.z = 0.04
	handle.material_override = _unshaded(Color(0.25, 0.25, 0.3))
	s.add_child(handle)
	var blade := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.012
	bm.bottom_radius = 0.016
	bm.height = 1.0
	blade.mesh = bm
	blade.rotation_degrees.x = -90             # cylinder Y axis -> controller -Z (pointing forward)
	blade.position.z = -0.55
	blade.material_override = _unshaded(c.lightened(0.3))
	s.add_child(blade)
	return s


func _build_hud() -> void:
	hud = Label3D.new()
	hud.position = Vector3(0, 2.4, -3.0)
	hud.font_size = 64
	hud.pixel_size = 0.004
	hud.outline_size = 8
	add_child(hud)


func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


# Map: one decision per beat, made SPAWN_DIST/SPEED seconds ahead --------
func _spawn_until(horizon: float) -> void:
	while next_beat * music.beat_len() <= horizon:
		var arrive := next_beat * music.beat_len()
		var roll := rng.randf()
		if roll < 0.15:
			pass                                   # rest
		elif roll < 0.3:
			_spawn(0, arrive, rng.randi_range(0, 1))
			_spawn(1, arrive, rng.randi_range(2, 3))
		else:
			var hand := rng.randi_range(0, 1)
			_spawn(hand, arrive, rng.randi_range(0, 2) + hand)  # mostly own side, sometimes centre
		next_beat += 1


func _spawn(hand: int, arrive: float, lane: int) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _cube_mesh
	mi.material_override = _cube_mats[hand]
	var dot := MeshInstance3D.new()                # white face so the cube reads at a distance
	var dm := BoxMesh.new()
	dm.size = Vector3(0.12, 0.12, 0.01)
	dot.mesh = dm
	dot.position.z = CUBE / 2.0 + 0.006
	dot.material_override = _unshaded(Color(1, 1, 1))
	mi.add_child(dot)
	mi.position = Vector3(LANES_X[lane], LANES_Y[rng.randi_range(0, LANES_Y.size() - 1)], -SPAWN_DIST)
	add_child(mi)
	cubes.append({"node": mi, "hand": hand, "arrive": arrive})


func _move_cubes(now: float) -> void:
	for i in range(cubes.size() - 1, -1, -1):
		var c: Dictionary = cubes[i]
		var n: Node3D = c.node
		n.position.z = HIT_Z - SPEED * (c.arrive - now)
		if now > c.arrive + 0.35:                  # flew past the player
			n.queue_free()
			cubes.remove_at(i)
			_miss()


# Hits -------------------------------------------------------------------
func _blade(i: int) -> Array[Vector3]:
	var t := sabers[i].global_transform
	return [t * Vector3(0, 0, -0.05), t * Vector3(0, 0, -1.05)]


func _check_hits(delta: float) -> void:
	for i in 2:
		var seg := _blade(i)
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
					_hit(c, swing, i)
				else:
					(c.node as Node3D).queue_free()
					_miss()


func _dist_to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _hit(c: Dictionary, swing: Vector3, hand: int) -> void:
	combo += 1
	hits += 1
	score += 100 * mini(1 + combo / 8, 4)
	var n: Node3D = c.node
	var side := swing.cross(Vector3.FORWARD).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	for s in [-1.0, 1.0]:                          # two halves fly apart
		var half := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(CUBE, CUBE * 0.5, CUBE)
		half.mesh = hm
		half.material_override = _cube_mats[c.hand]
		half.position = n.position + side * s * 0.1
		add_child(half)
		debris.append({"node": half, "vel": side * s * 2.0 + Vector3(0, 1.0, 2.5), "spin": s * 6.0, "age": 0.0})
	n.queue_free()
	if hand < controllers.size():
		controllers[hand].trigger_haptic_pulse("haptic", 0.0, 0.7, 0.06, 0.0)


func _miss() -> void:
	combo = 0
	misses += 1


func _update_debris(delta: float) -> void:
	for i in range(debris.size() - 1, -1, -1):
		var d: Dictionary = debris[i]
		var n: Node3D = d.node
		d.age += delta
		d.vel += Vector3.DOWN * 9.8 * delta
		n.position += d.vel * delta
		n.rotate_z(d.spin * delta)
		if d.age > 1.0:
			n.queue_free()
			debris.remove_at(i)


func _refresh_hud() -> void:
	hud.text = "%d\ncombo %d  ×%d\n%d / %d" % [score, combo, mini(1 + combo / 8, 4), hits, hits + misses]


func _on_button(name: String) -> void:
	if name == "ax_button":
		restart()


func restart() -> void:
	for c in cubes:
		(c.node as Node3D).queue_free()
	cubes.clear()
	score = 0
	combo = 0
	hits = 0
	misses = 0
	next_beat = int(music.song_time() / music.beat_len()) + INTRO_BEATS


# Desktop demo: each saber swings down through its next cube on the beat --
func _autoplay(now: float) -> void:
	for i in 2:
		var target: Dictionary = {}
		for c in cubes:
			if c.hand == i and c.arrive >= now - 0.05 and (target.is_empty() or c.arrive < target.arrive):
				target = c
		if target.is_empty():
			continue
		var p: Vector3 = (target.node as Node3D).position
		var y := LANES_Y[1]
		if target.arrive - now < 0.25:
			y = (target.node as Node3D).position.y + clampf((target.arrive - now) * 6.0, -0.6, 0.6)
		sabers[i].position = Vector3(p.x, y, HIT_Z + 0.55)
