class_name NoteSpawner
extends Node3D
## Everything that flies at the player: notes, bombs and walls from the level, spawned lead_time()
## ahead so each arrives at HIT_Z exactly on its beat, moving at the level's note speed.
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
const HIT_RADIUS := 0.3        # blade-to-cube-centre distance that counts
const WRONG_HIT_RADIUS := 0.2  # the other colour needs a clearer hit: community maps pack both colours side by side
const CUT_LENIENCY := 0.42     # cos of the widest angle (65°) between swing and arrow that still counts
const LANE_W := 0.45
const LANES_X := [-0.675, -0.225, 0.225, 0.675]
const LANES_Y := [0.8, 1.22, 1.64]
const WALL_LAYERS := [0.0, 0.6, 1.3]   # bottom of a wall starting at layer y
const WALL_UNIT := 0.5         # metres per wall height unit (full height = 5)
const HEAD_R := SaberRig.HEAD_R

var level: Level
var speed := SPEED                       # m/s for this level: its note jump speed, or SPEED
var cubes: Array[Dictionary] = []        # {node, kind, hand, arrive, cut}
var walls: Array[Dictionary] = []        # {node, time, duration, x0, x1, y0, y1}
var next_note := 0
var next_wall := 0
var _lead := SPAWN_DIST / SPEED


## Takes everything off the lane.
func clear() -> void:
	for c in cubes:
		(c.node as Node3D).queue_free()
	cubes.clear()
	for w in walls:
		(w.node as Node3D).queue_free()
	walls.clear()


## Clears the lane and starts `lv` from its first event.
func reset(lv: Level) -> void:
	clear()
	level = lv
	next_note = 0
	next_wall = 0
	speed = lv.note_jump_speed if lv.note_jump_speed > 0.0 else SPEED
	_lead = SPAWN_DIST / speed
	if lv.reaction_time > 0.0:
		_lead = minf(lv.reaction_time, _lead)


## Seconds between a spawn and its beat: the level's reaction time (half jump) when it has one,
## never more than SPAWN_DIST at `speed`.
func lead_time() -> float:
	return _lead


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


func _spawn(e: Dictionary) -> void:
	var mi := NoteCube.make(e.hand, SaberRig.COLORS, e.cut)
	mi.position = Vector3(LANES_X[e.x], LANES_Y[e.y], lane_z(e.time, e.time - _lead))
	add_child(mi)
	cubes.append({"node": mi, "kind": "note", "hand": e.hand, "arrive": e.time, "cut": e.cut})


func _spawn_bomb(e: Dictionary) -> void:
	var mi := NoteBomb.make()
	mi.position = Vector3(LANES_X[e.x], LANES_Y[e.y], lane_z(e.time, e.time - _lead))
	add_child(mi)
	cubes.append({"node": mi, "kind": "bomb", "hand": -1, "arrive": e.time, "cut": Vector2.ZERO})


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
	for i in range(cubes.size() - 1, -1, -1):
		var c: Dictionary = cubes[i]
		var n: Node3D = c.node
		n.position.z = lane_z(c.arrive, now)
		if now > c.arrive + 0.35:                  # flew past the player
			n.queue_free()
			cubes.remove_at(i)
			if c.kind == "note":
				note_missed.emit(Vector3(n.position.x, n.position.y, HIT_Z - 0.4))
	for i in range(walls.size() - 1, -1, -1):
		var w: Dictionary = walls[i]
		var front: float = wall_front(w, now)
		var n: Node3D = w.node
		n.position.z = front - n.scale.z / 2.0
		if front - n.scale.z > head_z + 1.0:
			n.queue_free()
			walls.remove_at(i)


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
			if d < (HIT_RADIUS if c.hand == i else WRONG_HIT_RADIUS):
				cubes.remove_at(k)
				if c.hand != i:
					note_wrong_saber.emit(c.node, i)
				elif c.cut != Vector2.ZERO and Vector2(rig.swing[i].x, rig.swing[i].y).normalized().dot(c.cut) < CUT_LENIENCY:
					note_bad_cut.emit(c.node, i)
				else:
					note_cut.emit(c.node, i)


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
