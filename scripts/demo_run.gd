class_name DemoRun
extends RefCounted
## Unattended test drive of the installed maps: autoplay plays them one after another and each prints one
## DEMO line with hits, misses and frame times, so a build can be tried on a headset nobody wears.
##   --demo[=<part of the title>]     which songs (default all)
##   --demo-seconds=<n>               play only the first n chart seconds of each (default the whole song)
## On the headset:  adb shell am start -n <package>/com.godot.game.GodotAppLauncher \
##                    --esa command_line_params "--,--demo,--demo-seconds=40"
## Any controller button ends it and opens the song list.

var _title := ""
var _seconds := INF
var _queue: Array[Dictionary] = []       # songs still to play, each at its hardest difficulty
var _frames := PackedFloat32Array()      # s per frame of the current level


## null unless the arguments ask for a demo.
static func from_args(args: PackedStringArray) -> DemoRun:
	var run: DemoRun = null
	for a in args:
		if a == "--demo" or a.begins_with("--demo="):
			run = DemoRun.new()
			run._title = a.trim_prefix("--demo").trim_prefix("=")
	if run:
		for a in args:
			if a.begins_with("--demo-seconds="):
				run._seconds = a.get_slice("=", 1).to_float()
	return run


func pick(songs: Array[Dictionary]) -> void:
	_queue = songs.filter(func(s): return _title == "" or String(s.title).containsn(_title))
	print("DEMO songs=%d of %d" % [_queue.size(), songs.size()])


## The next song's level, or null when all were played.
func next_level() -> Level:
	_frames.clear()
	if _queue.is_empty():
		print("DEMO done")
		return null
	var song: Dictionary = _queue.pop_front()
	return LevelLoader.load_level(song, song.difficulties[-1])


## Counts this frame; true once the level was played long enough.
func is_over(now: float, delta: float) -> bool:
	_frames.append(delta)
	return now > _seconds


func report(lv: Level, keeper: ScoreKeeper) -> void:
	var sorted := _frames.duplicate()
	sorted.sort()
	var n := maxi(sorted.size(), 1)
	var total := 0.0
	for f in sorted:
		total += f
	var p99 := sorted[int(n * 0.99)] if sorted.size() > 0 else 0.0
	print("DEMO %s | %s | hits=%d misses=%d bombs=%d max_combo=%d accuracy=%.0f%% fps=%.1f p99=%.1fms worst=%.1fms" % [
		lv.title, lv.difficulty, keeper.hits, keeper.misses, keeper.bomb_hits, keeper.max_combo, keeper.accuracy(),
		n / maxf(total, 0.001), p99 * 1e3, (sorted[-1] if sorted.size() > 0 else 0.0) * 1e3])
