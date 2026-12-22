class_name NoteSpawner
extends Node3D
## Everything that flies at the player: notes, bombs, walls and flow lines from the level. A note rushes in from
## afar, rising from the bottom row to its own while it turns upright, and from lead_time() before its beat
## flies at the level's note speed and arrives at HIT_Z exactly on its beat. Cubes pulse with the music.
## Times here are chart seconds (GameFlow takes the level's song offset off the song clock). judge() tests the blades against the cubes and
## hands every touched cube over in a signal; the receiver disposes of the node (slice, sparks, free).
## Lanes: 4 columns × 3 rows, walls measured in lanes and WALL_UNIT heights.

signal note_cut(node: MeshInstance3D, hand: int)          # right saber, right direction
signal note_wrong_saber(node: MeshInstance3D, hand: int)
signal note_bad_cut(node: MeshInstance3D, hand: int)      # right saber, swing too far off the arrow
signal bomb_cut(node: MeshInstance3D, hand: int)
signal note_missed(at: Vector3)                           # flew past; its node is already freed

const SPAWN_DIST := 20.0       # metres the cubes travel at most
const SPEED := 8.0             # m/s for the built-in level, so a cube is visible 2.5 s before its beat
const HIT_Z := -0.7            # where a cube sits exactly on the beat
const HIT_RADIUS := 0.4        # blade-to-cube-centre distance that counts, a little outside the cube
const WRONG_HIT_RADIUS := 0.22  # the other colour needs a clearer hit: community maps pack both colours side by side
const CORE_RADIUS := 0.26      # a swing the wrong way counts only this deep in the cube, so a wind-up nearby is no bad cut
const CUT_LENIENCY := 0.42     # cos of the widest angle (65°) between swing and arrow that still counts
const LANE_W := 0.5
const LANES_X := [-0.75, -0.25, 0.25, 0.75]
const LANES_Y := [0.8, 1.27, 1.74]
const RUSH_TIME := 0.3         # seconds of the rush before the jump
const RUSH_DIST := 25.0        # metres it covers on top of the note speed
const RISE := 0.4              # part of its flight (spawn_time) after which a note is at its height: the player aims early
const TURN := 0.35             # part of its flight after which it is upright
const TILT := 0.5              # radians it starts tilted, small enough to read the arrow
const PULSE := 0.08            # how much cubes swell on every beat
const POP := 0.06              # how much a cube swells as its own beat comes
const POP_TIME := 0.3          # seconds before the beat that starts
const WALL_LAYERS := [0.0, 0.6, 1.3]   # bottom of a wall starting at layer y
const WALL_UNIT := 0.5         # metres per wall height unit (full height = 5)
const HEAD_R := SaberRig.HEAD_R

var level: Level
var speed := SPEED                       # m/s for this level: its note jump speed, or SPEED
var cubes: Array[Dictionary] = []        # {node, kind, hand, arrive, cut, at: Vector2 lane position, turn}
var walls: Array[Dictionary] = []        # {node, time, duration, x0, x1, y0, y1}
var arcs: Array[Dictionary] = []         # {node, time, tail_time}
var run_log := RunLog.new()
var next_note := 0
var next_wall := 0
var next_arc := 0
var _lead := SPAWN_DIST / SPEED


## Takes everything off the lane.
func clear() -> void:
	for c in cubes:
		(c.node as Node3D).queue_free()
	cubes.clear()
	for w in walls:
		(w.node as Node3D).queue_free()
	walls.clear()
	_clear_arcs()


func _clear_arcs() -> void:
	for a in arcs:
		(a.node as Node3D).queue_free()
	arcs.clear()


## Clears the lane and starts `lv` from its first event.
func reset(lv: Level) -> void:
	clear()
	level = lv
	next_note = 0
	next_wall = 0
	next_arc = 0
	speed = lv.note_jump_speed if lv.note_jump_speed > 0.0 else SPEED
	_lead = SPAWN_DIST / speed
	if lv.reaction_time > 0.0:
		_lead = minf(lv.reaction_time, _lead)


## Seconds between a note's jump and its beat: the level's reaction time (half jump) when it has one,
## never more than SPAWN_DIST at `speed`.
func lead_time() -> float:
	return _lead


## Seconds before its beat a note appears.
func spawn_time() -> float:
	return _lead + RUSH_TIME


## Where a cube is at `now` that arrives on HIT_Z at `arrive`.
func lane_z(arrive: float, now: float) -> float:
	return HIT_Z - speed * (arrive - now)


func is_empty() -> bool:
	return cubes.is_empty() and walls.is_empty()


## Takes every cube off the lane (a failed level); the caller frees the nodes.
func remove_notes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in cubes:
		out.append(c.node)
	cubes.clear()
	_clear_arcs()
	return out


func spawn_until(horizon: float) -> void:
	while next_note < level.notes.size() and level.notes[next_note].time <= horizon:
		var e: Dictionary = level.notes[next_note]
		next_note += 1
		if e.kind == "bomb":
			_spawn_bomb(e)
		else:
			_spawn(e)
	while next_wall < level.walls.size() and level.walls[next_wall].time <= horizon:
		_spawn_wall(level.walls[next_wall])
		next_wall += 1
	while next_arc < level.arcs.size() and level.arcs[next_arc].time <= horizon:
		_spawn_arc(level.arcs[next_arc])
		next_arc += 1


func _spawn(e: Dictionary) -> void:
	var mi := NoteCube.make(e.hand, SaberRig.COLORS, e.cut)
	add_child(mi)
	cubes.append({"node": mi, "kind": "note", "hand": e.hand, "arrive": e.time, "cut": e.cut,
		"at": Vector2(LANES_X[e.x], LANES_Y[e.y]), "turn": mi.rotation.z,
		"near": INF, "near_early": 0.0, "near_speed": 0.0, "near_angle": 0.0})


func _spawn_bomb(e: Dictionary) -> void:
	var mi := NoteBomb.make()
	add_child(mi)
	cubes.append({"node": mi, "kind": "bomb", "hand": -1, "arrive": e.time, "cut": Vector2.ZERO,
		"at": Vector2(LANES_X[e.x], LANES_Y[e.y]), "turn": 0.0})


func _spawn_arc(e: Dictionary) -> void:
	var mi := NoteArc.make(e, Vector2(LANES_X[e.x], LANES_Y[e.y]), Vector2(LANES_X[e.tail_x], LANES_Y[e.tail_y]),
		(e.tail_time - e.time) * speed, _lead * speed, spawn_time() * speed, SaberRig.COLORS)
	add_child(mi)
	arcs.append({"node": mi, "time": e.time, "tail_time": e.tail_time})


func _spawn_wall(e: Dictionary) -> void:
	var x0: float = LANES_X[0] - LANE_W / 2.0 + e.x * LANE_W
	var x1: float = x0 + e.width * LANE_W
	var y0: float = WALL_LAYERS[clampi(e.y, 0, 2)] + maxf(e.y - 2, 0) * 0.35
	var y1: float = minf(y0 + e.height * WALL_UNIT, 3.0)
	var depth: float = maxf(e.duration * speed, 0.05)
	var mi := ObstacleWall.make(Vector3(x1 - x0, y1 - y0, depth))
	mi.position = Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, lane_z(e.time, e.time - _lead) - depth / 2.0)
	add_child(mi)
	walls.append({"node": mi, "time": e.time, "duration": e.duration, "x0": x0, "x1": x1, "y0": y0, "y1": y1})


## Places everything for song time `now`; drops cubes that flew past and walls behind the head.
func move(now: float, head_z: float) -> void:
	var swell := 1.0 + PULSE * exp(-5.0 * level.beat_phase(now)) if level else 1.0
	for i in range(cubes.size() - 1, -1, -1):
		var c: Dictionary = cubes[i]
		var n: Node3D = c.node
		_place(c, now, swell)
		if now > c.arrive + 0.35:                  # flew past the player
			n.queue_free()
			cubes.remove_at(i)
			if c.kind == "note":
				run_log.note("miss", c)
				note_missed.emit(Vector3(n.position.x, n.position.y, HIT_Z - 0.4))
	for i in range(walls.size() - 1, -1, -1):
		var w: Dictionary = walls[i]
		var front: float = wall_front(w, now)
		var n: Node3D = w.node
		n.position.z = front - n.scale.z / 2.0
		if front - n.scale.z > head_z + 1.0:
			n.queue_free()
			walls.remove_at(i)
	for i in range(arcs.size() - 1, -1, -1):
		var a: Dictionary = arcs[i]
		(a.node as Node3D).position.z = lane_z(a.time, now)
		if now > a.tail_time + 0.3:
			(a.node as Node3D).queue_free()
			arcs.remove_at(i)


## One cube's or bomb's place, tilt and size at `now`.
func _place(c: Dictionary, now: float, swell: float) -> void:
	var n: Node3D = c.node
	var left: float = c.arrive - now
	var rush := clampf((left - _lead) / RUSH_TIME, 0.0, 1.0)
	var flown := clampf(1.0 - left / spawn_time(), 0.0, 1.0)
	n.position = Vector3(c.at.x, height_at(c.at.y, flown), lane_z(c.arrive, now) - RUSH_DIST * rush * rush)
	if c.kind == "note":
		n.rotation.z = c.turn + TILT * (1.0 if c.hand == 0 else -1.0) * (1.0 - smoothstep(0.0, TURN, flown))
		n.scale = Vector3.ONE * NoteCube.SCALE * (swell + POP * smoothstep(POP_TIME, 0.0, left))


## Height of a note bound for `y` after `flown` (0..1) of its flight. shaders/note_arc.gdshader does the same.
static func height_at(y: float, flown: float) -> float:
	var left := 1.0 - clampf(flown / RISE, 0.0, 1.0)
	return y - (y - LANES_Y[0]) * left * left


func wall_front(w: Dictionary, now: float) -> float:
	return lane_z(w.time, now)


## Blades against cubes; each touched cube leaves the lane through one of the signals.
func judge(rig: SaberRig) -> void:
	for i in 2:
		var seg := rig.blades[i].segment()
		if rig.tip_speed[i] < SaberRig.MIN_SWING:
			continue
		for k in range(cubes.size() - 1, -1, -1):
			var c: Dictionary = cubes[k]
			var p: Vector3 = (c.node as Node3D).global_position
			if absf(p.z - HIT_Z) > 1.2:
				continue
			var d := minf(_dist_to_segment(p, seg[0], seg[1]), _dist_to_segment(p, seg[0], rig.mid_tip[i]))
			if c.kind == "bomb":
				if d < NoteBomb.RADIUS + 0.05:
					cubes.remove_at(k)
					bomb_cut.emit(c.node, i)
				continue
			var along := 1.0                           # cos between swing and arrow
			if c.cut != Vector2.ZERO:
				along = Vector2(rig.swing[i].x, rig.swing[i].y).normalized().dot(c.cut)
			if c.hand == i and d < c.near:
				c.near = d
				c.near_early = (HIT_Z - p.z) / speed
				c.near_speed = rig.tip_speed[i]
				c.near_angle = rad_to_deg(acos(clampf(along, -1.0, 1.0)))
			if c.hand != i:
				if d < WRONG_HIT_RADIUS:
					cubes.remove_at(k)
					run_log.note("wrong_saber", c)
					note_wrong_saber.emit(c.node, i)
			elif along >= CUT_LENIENCY:
				if d < HIT_RADIUS:
					cubes.remove_at(k)
					run_log.note("cut", c)
					note_cut.emit(c.node, i)
			elif d < CORE_RADIUS:
				cubes.remove_at(k)
				run_log.note("bad_cut", c)
				note_bad_cut.emit(c.node, i)


static func _dist_to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Is a head at `h` inside a wall at song time `now`?
func head_in_wall(h: Vector3, now: float) -> bool:
	for w in walls:
		var front: float = wall_front(w, now)
		var back: float = front - (w.node as Node3D).scale.z
		if h.x > w.x0 - HEAD_R and h.x < w.x1 + HEAD_R and h.y > w.y0 - HEAD_R and h.y < w.y1 + HEAD_R \
				and h.z > back - HEAD_R and h.z < front + HEAD_R:
			return true
	return false


## Will a head at `head` be inside a wall within the next 0.3 s? (autoplay dodging)
func wall_near(head: Vector3, now: float) -> bool:
	for w in walls:
		var front := wall_front(w, now + 0.3)
		var back: float = wall_front(w, now) - (w.node as Node3D).scale.z
		if head.x > w.x0 - HEAD_R and head.x < w.x1 + HEAD_R and head.y > w.y0 - HEAD_R and head.y < w.y1 + HEAD_R \
				and head.z > back - HEAD_R - 0.3 and head.z < front + HEAD_R:
			return true
	return false
