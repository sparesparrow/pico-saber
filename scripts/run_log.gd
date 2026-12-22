class_name RunLog
extends RefCounted
## What happened to every note of the last run, and how fast it rendered, so play on the headset can be examined
## afterwards. Stays on the device, overwritten by the next run:
##   adb shell run-as com.sparesparrow.picosaber cat files/last_run.csv

const PATH := "user://last_run.csv"

var _notes: Array[String] = []
var _frames := PackedFloat32Array()


func reset() -> void:
	_notes.clear()
	_frames.clear()


func frame(delta: float) -> void:
	_frames.append(delta)


## `c` is the spawner's cube; near… describe the moment its own saber came closest.
func note(result: String, c: Dictionary) -> void:
	_notes.append("%.3f,%s,%d,%.2f,%.2f,%.2f,%.2f,%.1f,%.0f" % [c.arrive, result, c.hand, c.at.x, c.at.y,
		c.near, c.near_early, c.near_speed, c.near_angle])


func save(lv: Level) -> void:
	if _notes.is_empty():
		return
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return
	var sorted := _frames.duplicate()
	sorted.sort()
	var total := 0.0
	for d in sorted:
		total += d
	f.store_line("# %s | %s | fps %.1f | p99 %.1f ms | worst %.1f ms" % [lv.title, lv.difficulty, sorted.size() / maxf(total, 0.001),
		sorted[int(sorted.size() * 0.99)] * 1e3 if sorted.size() > 0 else 0.0, sorted[-1] * 1e3 if sorted.size() > 0 else 0.0])
	f.store_line("beat_s,result,hand,x,y,near_m,early_s,tip_m_s,angle_deg")
	for n in _notes:
		f.store_line(n)
