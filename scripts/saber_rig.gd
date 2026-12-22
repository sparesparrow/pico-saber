class_name SaberRig
extends Node3D
## The player: the OpenXR session, the head camera and two sabers (0 left, 1 right), and how each
## blade moved this frame (swing, tip speed) for hit tests, the cut scorers and the menu.
## Without a headset the sabers hang in front of the camera and autoplay() swings them.

## Controller button by OpenXR name ("ax_button", "by_button", "trigger_click", ...) and the hand that pressed it.
signal button_pressed(name: String, hand: int)
## The headset came off or a system menu is in front of the game.
signal focus_lost
## Autoplay jumped saber `hand` to a new cube: that motion is not a swing.
signal teleported(hand: int)

const COLORS := [Color(1.0, 0.42, 0.1), Color(0.1, 0.9, 0.75)]  # left, right
const MIN_SWING := 1.2         # m/s at the blade tip; slower blades neither cut nor pick menu items
const HEAD_R := 0.1

var xr_interface: OpenXRInterface
var xr_active := false
var camera: XRCamera3D
var holders: Array[Node3D] = []          # XRController3D with a headset, plain Node3D without
var blades: Array[Saber] = []
var controllers: Array[XRController3D] = []
var swing: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]      # tip motion over two frames
var tip_speed: Array[float] = [0.0, 0.0]
var mid_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]    # catches fast swings that jump over a cube
var _prev_tip: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _prev_tip2: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _auto_swing: Array[Dictionary] = [{}, {}]   # autoplay: {arrive, x, y, cut} per hand


func _ready() -> void:
	_init_xr()
	_build()


func _init_xr() -> void:
	xr_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr_interface and xr_interface.is_initialized():
		xr_active = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		xr_interface.session_begun.connect(_on_session_begun)
		xr_interface.session_visible.connect(focus_lost.emit)   # visible, no longer focussed
	else:
		push_warning("OpenXR not initialised; running desktop autoplay")


## Highest refresh rate up to 90 Hz, physics ticking at the same rate.
func _on_session_begun() -> void:
	var best := 0.0
	for r in xr_interface.get_available_display_refresh_rates():
		if r <= 90.5 and r > best:
			best = r
	if best > 0.0:
		xr_interface.display_refresh_rate = best
		Engine.physics_ticks_per_second = int(round(best))


func _build() -> void:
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
			ctrl.button_pressed.connect(button_pressed.emit.bind(i))
			controllers.append(ctrl)
			holder = ctrl
		else:
			holder = Node3D.new()
			holder.position = Vector3(-0.3 if i == 0 else 0.3, 1.0, 0.0)
		origin.add_child(holder)
		var blade := Saber.new(COLORS[i])
		holder.add_child(blade)
		blades.append(blade)
		holders.append(holder)


## Blade motion this frame. Call once per frame, before anything reads swing or tip_speed.
func track(delta: float) -> void:
	for i in 2:
		var seg := blades[i].segment()
		swing[i] = seg[1] - _prev_tip2[i]          # two frames: steadier direction
		tip_speed[i] = (seg[1] - _prev_tip[i]).length() / maxf(delta, 1e-4)
		mid_tip[i] = (seg[1] + _prev_tip[i]) * 0.5
		_prev_tip2[i] = _prev_tip[i]
		_prev_tip[i] = seg[1]


func segments() -> Array:
	return [blades[0].segment(), blades[1].segment()]


## Unit vector from hilt to tip.
func blade_dir(hand: int) -> Vector3:
	var seg := blades[hand].segment()
	return (seg[1] - seg[0]).normalized()


## Normal of the plane the blade swept through.
func cut_normal(hand: int) -> Vector3:
	var seg := blades[hand].segment()
	var n := (seg[1] - seg[0]).cross(swing[hand]).normalized()
	return n if n != Vector3.ZERO else Vector3.RIGHT


func haptic(hand: int, amplitude: float, seconds: float) -> void:
	if hand < controllers.size():
		controllers[hand].trigger_haptic_pulse("haptic", 0.0, amplitude, seconds, 0.0)


func reset_autoplay() -> void:
	_auto_swing = [{}, {}]


# Desktop demo: each saber swings through its next cube along the arrow, on the beat,
# and the head ducks or leans out of walls --
func autoplay(now: float, spawner: NoteSpawner) -> void:
	for i in 2:
		var sw: Dictionary = _auto_swing[i]
		if sw.is_empty() or now > sw.arrive + 0.08:  # finish the follow-through before moving on
			sw = {}
			for c in spawner.cubes:
				if c.hand == i and c.arrive >= now - 0.05 and (sw.is_empty() or c.arrive < sw.arrive):
					var p: Vector3 = (c.node as Node3D).position
					sw = {"arrive": c.arrive, "x": p.x, "y": p.y, "cut": c.cut if c.cut != Vector2.ZERO else Vector2.DOWN}
			if sw.is_empty():
				continue
			_auto_swing[i] = sw
			_place_auto_saber(i, sw, now)
			_prev_tip[i] = blades[i].segment()[1]    # jumped to a new cube: not a swing
			_prev_tip2[i] = _prev_tip[i]
			teleported.emit(i)
		_place_auto_saber(i, sw, now)
	var dodge := Vector3(0, 1.6, 0.4)
	for cand in [Vector3(0, 1.6, 0.4), Vector3(0, 1.0, 0.4), Vector3(0.45, 1.6, 0.4), Vector3(-0.45, 1.6, 0.4)]:
		if not spawner.wall_near(cand, now):
			dodge = cand
			break
	camera.position = camera.position.move_toward(dodge, 4.0 * get_process_delta_time())


## Wrist swing: the blade rotates from behind the arrow, through the cube, and follows through.
func _place_auto_saber(i: int, sw: Dictionary, now: float) -> void:
	var theta := deg_to_rad(clampf((now - sw.arrive) * 900.0, -110.0, 70.0))
	var axis := Vector3.FORWARD.cross(Vector3(sw.cut.x, sw.cut.y, 0)).normalized()
	holders[i].transform = Transform3D(Basis(axis, theta), Vector3(sw.x, sw.y, NoteSpawner.HIT_Z + 0.55))
