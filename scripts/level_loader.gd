class_name LevelLoader
## Reads community custom levels in the open BeatSaver map format from <root>/<folder>/ (see roots()):
## Info.dat (v2 or v4) + difficulty .dat (v2 `_notes`/`_obstacles`, v3 `colorNotes`/`bombNotes`/`obstacles`)
## + the song (.ogg/.egg). Only the Standard characteristic is played; BPM changes, arcs and chains are ignored.
## Push a level with:  adb push <folder> /sdcard/Android/data/com.sparesparrow.picosaber/files/levels/
## No maps or songs ship with the game.

const ROOT := "user://levels"
const ANDROID_ROOT := "/sdcard/Android/data/com.sparesparrow.picosaber/files/levels"   # app storage adb can write
const DIFFICULTY_ORDER := ["Easy", "Normal", "Hard", "Expert", "ExpertPlus"]
## cutDirection 0..8: up, down, left, right, up-left, up-right, down-left, down-right, any
const CUT_DIRS := [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0),
	Vector2(-0.7071, 0.7071), Vector2(0.7071, 0.7071), Vector2(-0.7071, -0.7071), Vector2(0.7071, -0.7071), Vector2.ZERO]


## Folders searched for levels on this platform.
static func roots() -> Array[String]:
	var out: Array[String] = [ROOT]
	if OS.has_feature("android"):
		out.append(ANDROID_ROOT)
	return out


## Every playable song: {folder, title, artist, bpm, song_path, difficulties: [{name, file}]}, sorted by title.
static func list_songs(root: String = ROOT) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return out
	for folder in DirAccess.get_directories_at(root):
		var info := read_info(root.path_join(folder))
		if not info.is_empty() and not info.difficulties.is_empty() and FileAccess.file_exists(info.song_path):
			out.append(info)
	out.sort_custom(func(a, b): return String(a.title).naturalnocasecmp_to(b.title) < 0)
	return out


static func read_info(dir: String) -> Dictionary:
	var path := ""
	for name in ["Info.dat", "info.dat"]:
		if FileAccess.file_exists(dir.path_join(name)):
			path = dir.path_join(name)
	if path == "":
		return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(j) != TYPE_DICTIONARY:
		return {}
	var info := {"folder": dir, "difficulties": []}
	if j.has("_songName"):                                  # v2 / v2.1
		info.title = str(j.get("_songName", dir.get_file()))
		info.artist = str(j.get("_songAuthorName", ""))
		info.bpm = float(j.get("_beatsPerMinute", 120.0))
		info.song_path = dir.path_join(str(j.get("_songFilename", "song.ogg")))
		for bset in j.get("_difficultyBeatmapSets", []):
			if bset.get("_beatmapCharacteristicName", "") != "Standard":
				continue
			for d in bset.get("_difficultyBeatmaps", []):
				info.difficulties.append({"name": str(d.get("_difficulty", "?")), "file": dir.path_join(str(d.get("_beatmapFilename", "")))})
	elif j.has("song"):                                     # v4
		info.title = str(j.song.get("title", dir.get_file()))
		info.artist = str(j.song.get("author", ""))
		info.bpm = float(j.get("audio", {}).get("bpm", 120.0))
		info.song_path = dir.path_join(str(j.get("audio", {}).get("songFilename", "song.ogg")))
		for d in j.get("difficultyBeatmaps", []):
			if d.get("characteristic", "") == "Standard":
				info.difficulties.append({"name": str(d.get("difficulty", "?")), "file": dir.path_join(str(d.get("beatmapDataFilename", "")))})
	else:
		return {}
	info.difficulties = info.difficulties.filter(func(d): return FileAccess.file_exists(d.file))
	info.difficulties.sort_custom(func(a, b): return DIFFICULTY_ORDER.find(a.name) < DIFFICULTY_ORDER.find(b.name))
	return info


## Builds a Level from a song entry and one of its difficulties.
static func load_level(info: Dictionary, difficulty: Dictionary) -> Level:
	var lv := Level.new()
	lv.title = info.title
	lv.artist = info.artist
	lv.difficulty = difficulty.name
	lv.bpm = info.bpm
	lv.song_path = info.song_path
	lv.go_time = 0.0
	var j = JSON.parse_string(FileAccess.get_file_as_string(difficulty.file))
	if typeof(j) == TYPE_DICTIONARY:
		parse_beatmap(lv, j)
	lv.finish()
	return lv


## Fills `lv` from a parsed difficulty file, v2 or v3. Times are in beats at lv.bpm.
static func parse_beatmap(lv: Level, j: Dictionary) -> void:
	var bl := 60.0 / lv.bpm
	if j.has("colorNotes") or j.has("bombNotes"):           # v3
		for n in j.get("colorNotes", []):
			lv.add_note(float(n.get("b", 0)) * bl, _lane(n.get("x", 0)), _layer(n.get("y", 0)), clampi(int(n.get("c", 0)), 0, 1), _cut(n.get("d", 8)))
		for n in j.get("bombNotes", []):
			lv.add_bomb(float(n.get("b", 0)) * bl, _lane(n.get("x", 0)), _layer(n.get("y", 0)))
		for o in j.get("obstacles", []):
			lv.add_wall(float(o.get("b", 0)) * bl, float(o.get("d", 0)) * bl, int(o.get("x", 0)), maxi(int(o.get("w", 1)), 1), int(o.get("y", 0)), maxi(int(o.get("h", 5)), 1))
	else:                                                   # v2
		for n in j.get("_notes", []):
			var t := float(n.get("_time", 0)) * bl
			var kind := int(n.get("_type", 0))
			if kind == 3:
				lv.add_bomb(t, _lane(n.get("_lineIndex", 0)), _layer(n.get("_lineLayer", 0)))
			elif kind == 0 or kind == 1:
				lv.add_note(t, _lane(n.get("_lineIndex", 0)), _layer(n.get("_lineLayer", 0)), kind, _cut(n.get("_cutDirection", 8)))
		for o in j.get("_obstacles", []):
			var crouch := int(o.get("_type", 0)) == 1
			lv.add_wall(float(o.get("_time", 0)) * bl, float(o.get("_duration", 0)) * bl, int(o.get("_lineIndex", 0)),
				maxi(int(o.get("_width", 1)), 1), 2 if crouch else 0, 3 if crouch else 5)


static func _lane(v) -> int:
	return clampi(int(v), 0, 3)


static func _layer(v) -> int:
	return clampi(int(v), 0, 2)


static func _cut(v) -> Vector2:
	var i := int(v)
	return CUT_DIRS[i] if i >= 0 and i < CUT_DIRS.size() else Vector2.ZERO
