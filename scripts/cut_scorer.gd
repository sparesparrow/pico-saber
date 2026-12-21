class_name CutScorer
extends RefCounted
## Scores one saber's cuts by how big the swing was and how centred the cut.
## A cut is worth up to 115 before the multiplier:
##   up to 70 for the blade's rotation leading into the cube (full at PRE_FULL degrees),
##   up to 30 for the follow-through after it (full at POST_FULL degrees),
##   up to 15 for slicing through the cube's centre.
## The follow-through is still being measured after the hit, so finished cuts come out of update() a moment later.

const PRE_POINTS := 70
const POST_POINTS := 30
const CENTRE_POINTS := 15
const MAX_POINTS := PRE_POINTS + POST_POINTS + CENTRE_POINTS
const PRE_FULL := 90.0
const POST_FULL := 60.0
const CENTRE_RANGE := 0.25     # metres off-centre that earn nothing
const MIN_TURN := 1.5          # rad/s; slower blade rotation ends the swing
const POST_WINDOW := 0.35      # seconds the follow-through is measured

var _prev_dir := Vector3.ZERO
var _prev_axis := Vector3.ZERO
var _swing := 0.0              # degrees rotated in the current swing
var _pending: Array[Dictionary] = []


## Call every frame with the blade direction; returns cuts that just finished:
## [{points, pre, post, centre, at, multiplier}].
func update(blade_dir: Vector3, delta: float) -> Array[Dictionary]:
	var turned := 0.0
	var same_swing := false
	if _prev_dir != Vector3.ZERO:
		turned = rad_to_deg(_prev_dir.angle_to(blade_dir))
		var axis := _prev_dir.cross(blade_dir)
		if axis.length() > 1e-5:
			axis = axis.normalized()
			same_swing = deg_to_rad(turned) / maxf(delta, 1e-4) >= MIN_TURN and (_prev_axis == Vector3.ZERO or axis.dot(_prev_axis) > 0.3)
			_prev_axis = axis
	_prev_dir = blade_dir
	_swing = _swing + turned if same_swing else 0.0

	var done: Array[Dictionary] = []
	for i in range(_pending.size() - 1, -1, -1):
		var p: Dictionary = _pending[i]
		p.age += delta
		if same_swing:
			p.post += turned
		if not same_swing or p.age >= POST_WINDOW:
			done.append(_finish(p))
			_pending.remove_at(i)
	return done


## Registers a cut; `off_centre` is the distance from the cube centre to the cut plane.
func cut(off_centre: float, at: Vector3, multiplier: int) -> void:
	_pending.append({"pre": _swing, "post": 0.0, "off": off_centre, "at": at, "mult": multiplier, "age": 0.0})


## Forget the current swing (the saber teleported, e.g. autoplay or restart).
func reset() -> void:
	_prev_dir = Vector3.ZERO
	_prev_axis = Vector3.ZERO
	_swing = 0.0


func flush() -> Array[Dictionary]:
	var done: Array[Dictionary] = []
	for p in _pending:
		done.append(_finish(p))
	_pending.clear()
	return done


func _finish(p: Dictionary) -> Dictionary:
	var pre := roundi(PRE_POINTS * clampf(p.pre / PRE_FULL, 0.0, 1.0))
	var post := roundi(POST_POINTS * clampf(p.post / POST_FULL, 0.0, 1.0))
	var centre := roundi(CENTRE_POINTS * clampf(1.0 - p.off / CENTRE_RANGE, 0.0, 1.0))
	return {"points": pre + post + centre, "pre": pre, "post": post, "centre": centre, "at": p.at, "multiplier": p.mult}
