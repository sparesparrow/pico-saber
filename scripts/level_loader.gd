class_name LevelLoader
## Reads community custom levels in the open BeatSaver map format from <root>/<folder>/ (see roots()):
## Info.dat (v2 or v4) + difficulty .dat (v2 `_notes`/`_obstacles`, v3 `colorNotes`/`bombNotes`/`obstacles`,
## v4 the same lists with their `…Data` side tables) + the song (.ogg/.egg).
## Timing: BPM changes (v2 `_events` type 100, v3 `bpmEvents`, v4 audio-data `bpmData` regions) are baked into the
## event times; song offset and note jump speed are stored on the Level for the player to use.
## Only the Standard characteristic is played; chain links are ignored. Arcs (v2.6 `_sliders`, v3 `sliders`,
## v4 `arcs`) become Level.arcs; a map without any gets them from Level.add_flow().
## A level may also stay the .zip BeatSaver serves: unpack_zips() opens it into ROOT.
## Push a level with:  adb push <folder or .zip> /sdcard/Android/data/com.sparesparrow.picosaber/files/levels/
## v3/v4 files leave out fields that are 0, so every default below is 0 (cut direction 0 = up).
## No maps or songs ship with the game.

const ROOT := "user://levels"
const ANDROID_ROOT := "/sdcard/Android/data/com.sparesparrow.picosaber/files/levels"   # app storage adb can write
const DIFFICULTY_ORDER := ["Easy", "Normal", "Hard", "Expert", "ExpertPlus"]
## cutDirection 0..8: up, down, left, right, up-left, up-right, down-left, down-right, any
const CUT_DIRS := [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0),
	Vector2(-0.7071, 0.7071), Vector2(0.7071, 0.7071), Vector2(-0.7071, -0.7071), Vector2(0.7071, -0.7071), Vector2.ZERO]
## NJS (m/s) a map gets when it leaves `noteJumpMovementSpeed` at 0.
const DEFAULT_NJS := {"Easy": 10.0, "Normal": 10.0, "Hard": 10.0, "Expert": 12.0, "ExpertPlus": 16.0}
const ZIP_TYPES := ["dat", "egg", "ogg"]
const MAX_HALF_JUMP := 17.999   # metres: the half jump is halved until it fits
## Unpacking limits. A BeatSaver map is mostly 5-20 MB; an hour of music is about 60-80 MB of Ogg.
const MAX_FILE_BYTES := 128 * 1024 * 1024
const MAX_ZIP_BYTES := 256 * 1024 * 1024
const STAMP := ".zip_stamp"     # in an unpacked level: time and size of the zip it came from

static var rejected := {}       # zip path -> {stamp, why}: not tried again until the zip changes


## Every playable song on this platform, newly added zips included.
static func find_songs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for root in roots():
		DirAccess.make_dir_recursive_absolute(root)     # the app must own the folder adb pushes into
		unpack_zips(root, ROOT)
	for path in rejected.keys():
		if not FileAccess.file_exists(path):
			rejected.erase(path)
	for root in roots():
		out.append_array(list_songs(root))
	return out


## Unpacks each <from>/<name>.zip into <to>/<name>/ once, and again when the zip changes; the zip stays where it is.
## Only the map and song files are taken, by bare file name, so no entry can land outside its folder.
## A zip that is damaged or too big leaves nothing behind but an entry in `rejected`.
static func unpack_zips(from: String, to: String) -> void:
	for file in DirAccess.get_files_at(from):
		if file.get_extension().to_lower() != "zip" or file.begins_with("."):   # "..zip" would name the levels folder itself
			continue
		var path := from.path_join(file)
		var dir := to.path_join(file.get_basename())
		var stamp := "%d %d" % [FileAccess.get_modified_time(path), FileAccess.get_size(path)]
		if _is_unpacked(path, dir, stamp) or rejected.get(path, {}).get("stamp", "") == stamp:
			continue
		var part := dir + ".part"                       # renamed when complete, so a crash leaves no half level
		remove_level(part)
		DirAccess.make_dir_recursive_absolute(part)
		var why := _unpack(path, part)
		if why == "":
			var f := FileAccess.open(part.path_join(STAMP), FileAccess.WRITE)
			if f:
				f.store_string(stamp)
				f.close()
			remove_level(dir)
			DirAccess.rename_absolute(part, dir)
			rejected.erase(path)
		else:
			remove_level(part)
			rejected[path] = {"stamp": stamp, "why": why}
			push_warning("%s: %s" % [file, why])


## Is `dir` what this zip unpacked to? A folder without a stamp is kept unless the zip is newer.
static func _is_unpacked(path: String, dir: String, stamp: String) -> bool:
	if not DirAccess.dir_exists_absolute(dir):
		return false
	if FileAccess.file_exists(dir.path_join(STAMP)):
		return FileAccess.get_file_as_string(dir.path_join(STAMP)) == stamp
	return FileAccess.get_modified_time(path) <= FileAccess.get_modified_time(dir)


## Unpacks the map and song files of one zip; returns what is wrong with it, or "". Sizes are checked
## before anything is read, because ZIPReader takes each file into memory whole.
static func _unpack(path: String, part: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return "not a readable zip"
	var entries := zip.get_files()
	var sizes := _zip_sizes(path)
	if sizes.size() != entries.size():
		return "not a readable zip"
	var wanted: Array[int] = []
	var total := 0
	for i in entries.size():
		if entries[i].get_extension().to_lower() in ZIP_TYPES:
			wanted.append(i)
			total += sizes[i]
			if sizes[i] > MAX_FILE_BYTES:
				return "a file in it is over %d MB" % (MAX_FILE_BYTES / 1048576)
	if total > MAX_ZIP_BYTES:
		return "over %d MB unpacked" % (MAX_ZIP_BYTES / 1048576)
	for i in wanted:
		var data := zip.read_file(entries[i]) if sizes[i] > 0 else PackedByteArray()
		if data.size() != sizes[i]:                     # read_file gives nothing when the checksum is wrong
			return "damaged, copy it again"
		var f := FileAccess.open(part.path_join(entries[i].get_file()), FileAccess.WRITE)
		if f == null or not f.store_buffer(data):
			return "could not be saved"
	return ""


## Unpacked size of every entry, in the order of ZIPReader.get_files(), which does not tell sizes.
## Read from the zip's central directory; empty if there is none.
static func _zip_sizes(path: String) -> PackedInt64Array:
	var out := PackedInt64Array()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	f.seek(maxi(f.get_length() - 65557, 0))             # end record: 22 bytes and a comment of up to 65535
	var tail := f.get_buffer(65557)
	var end := tail.size() - 22
	while end >= 0 and tail.decode_u32(end) != 0x06054b50:
		end -= 1
	if end < 0:
		return out
	f.seek(tail.decode_u32(end + 16))
	for i in tail.decode_u16(end + 10):
		var head := f.get_buffer(46)
		if head.size() < 46 or head.decode_u32(0) != 0x02014b50:
			return PackedInt64Array()
		out.append(head.decode_u32(24))
		f.seek(f.get_position() + head.decode_u16(28) + head.decode_u16(30) + head.decode_u16(32))
	return out


## Deletes a level folder; levels have no folders inside.
static func remove_level(dir: String) -> void:
	var d := DirAccess.open(dir) if DirAccess.dir_exists_absolute(dir) else null
	if d:
		d.include_hidden = true                         # STAMP
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(dir)


## Folders searched for levels on this platform.
static func roots() -> Array[String]:
	var out: Array[String] = [ROOT]
	if OS.has_feature("android"):
		out.append(ANDROID_ROOT)
	return out


## Every playable song: {folder, title, artist, bpm, song_path, song_offset, audio_data,
## difficulties: [{name, file, njs, njs_offset}]}, sorted by title.
static func list_songs(root: String = ROOT) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return out
	for folder in DirAccess.get_directories_at(root):
		if folder.ends_with(".part"):                   # an unpack that never finished
			continue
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
	var info := {"folder": dir, "difficulties": [], "song_offset": 0.0, "audio_data": ""}
	if j.has("_songName"):                                  # v2 / v2.1
		info.title = str(j.get("_songName", dir.get_file()))
		info.artist = str(j.get("_songAuthorName", ""))
		info.bpm = _bpm(j.get("_beatsPerMinute", 120.0))
		info.song_path = dir.path_join(str(j.get("_songFilename", "song.ogg")))
		info.song_offset = float(j.get("_songTimeOffset", 0.0))
		for bset in j.get("_difficultyBeatmapSets", []):
			if bset.get("_beatmapCharacteristicName", "") != "Standard":
				continue
			for d in bset.get("_difficultyBeatmaps", []):
				info.difficulties.append({"name": str(d.get("_difficulty", "?")), "file": dir.path_join(str(d.get("_beatmapFilename", ""))),
					"njs": float(d.get("_noteJumpMovementSpeed", 0.0)), "njs_offset": float(d.get("_noteJumpStartBeatOffset", 0.0))})
	elif j.has("song"):                                     # v4 (no song offset: timing lives in the audio data)
		var audio: Dictionary = j.get("audio", {})
		info.title = str(j.song.get("title", dir.get_file()))
		info.artist = str(j.song.get("author", ""))
		info.bpm = _bpm(audio.get("bpm", 120.0))
		info.song_path = dir.path_join(str(audio.get("songFilename", "song.ogg")))
		if str(audio.get("audioDataFilename", "")) != "":
			info.audio_data = dir.path_join(str(audio.audioDataFilename))
		for d in j.get("difficultyBeatmaps", []):
			if d.get("characteristic", "") == "Standard":
				info.difficulties.append({"name": str(d.get("difficulty", "?")), "file": dir.path_join(str(d.get("beatmapDataFilename", ""))),
					"njs": float(d.get("noteJumpMovementSpeed", 0.0)), "njs_offset": float(d.get("noteJumpStartBeatOffset", 0.0))})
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
	lv.song_offset = info.get("song_offset", 0.0)
	lv.note_jump_speed = difficulty.get("njs", 0.0)
	if lv.note_jump_speed <= 0.0:
		lv.note_jump_speed = DEFAULT_NJS.get(difficulty.name, 10.0)
	lv.note_jump_offset = difficulty.get("njs_offset", 0.0)
	lv.reaction_time = reaction_time(lv.bpm, lv.note_jump_speed, lv.note_jump_offset)
	var audio_data := {}
	if info.get("audio_data", "") != "" and FileAccess.file_exists(info.audio_data):
		var a = JSON.parse_string(FileAccess.get_file_as_string(info.audio_data))
		if typeof(a) == TYPE_DICTIONARY:
			audio_data = a
	var j = JSON.parse_string(FileAccess.get_file_as_string(difficulty.file))
	if typeof(j) == TYPE_DICTIONARY:
		parse_beatmap(lv, j, audio_data)
	lv.finish()
	return lv


## Fills `lv` from a parsed difficulty file, v2, v3 or v4. Beats become seconds through the tempo map,
## which also lands in lv.bpm_changes. `audio_data` is a parsed v4 audio-data file, used when the
## difficulty itself has no BPM events.
static func parse_beatmap(lv: Level, j: Dictionary, audio_data: Dictionary = {}) -> void:
	var tempo := tempo_map(lv.bpm, j, audio_data)
	lv.bpm_changes = tempo
	if j.has("colorNotesData") or j.has("bombNotesData") or j.has("obstaclesData") or str(j.get("version", "")).begins_with("4"):   # v4
		var nd: Array = j.get("colorNotesData", [])
		for n in j.get("colorNotes", []):
			var d := _meta(nd, n)
			if not d.is_empty():
				lv.add_note(beat_time(tempo, float(n.get("b", 0))), _lane(d.get("x", 0)), _layer(d.get("y", 0)), clampi(int(d.get("c", 0)), 0, 1), _cut(d.get("d", 0)))
		var ad: Array = j.get("arcsData", [])
		for a in j.get("arcs", []):
			var from := _meta(nd, {"i": a.get("hi", 0)})
			var to := _meta(nd, {"i": a.get("ti", 0)})
			var d := _meta(ad, {"i": a.get("ai", 0)})
			if not (from.is_empty() or to.is_empty() or d.is_empty()):
				_add_arc(lv, tempo, from.get("c", 0), [a.get("hb", 0), from.get("x", 0), from.get("y", 0), from.get("d", 0), d.get("m", 0)],
					[a.get("tb", 0), to.get("x", 0), to.get("y", 0), to.get("d", 0), d.get("tm", 0)])
		var bd: Array = j.get("bombNotesData", [])
		for n in j.get("bombNotes", []):
			var d := _meta(bd, n)
			if not d.is_empty():
				lv.add_bomb(beat_time(tempo, float(n.get("b", 0))), _lane(d.get("x", 0)), _layer(d.get("y", 0)))
		var od: Array = j.get("obstaclesData", [])
		for o in j.get("obstacles", []):
			var d := _meta(od, o)
			if not d.is_empty():
				_add_wall(lv, tempo, float(o.get("b", 0)), float(d.get("d", 0)), int(d.get("x", 0)), int(d.get("w", 1)), int(d.get("y", 0)), int(d.get("h", 5)))
	elif j.has("colorNotes") or j.has("bombNotes"):         # v3
		for n in j.get("colorNotes", []):
			lv.add_note(beat_time(tempo, float(n.get("b", 0))), _lane(n.get("x", 0)), _layer(n.get("y", 0)), clampi(int(n.get("c", 0)), 0, 1), _cut(n.get("d", 0)))
		for n in j.get("bombNotes", []):
			lv.add_bomb(beat_time(tempo, float(n.get("b", 0))), _lane(n.get("x", 0)), _layer(n.get("y", 0)))
		for o in j.get("obstacles", []):
			_add_wall(lv, tempo, float(o.get("b", 0)), float(o.get("d", 0)), int(o.get("x", 0)), int(o.get("w", 1)), int(o.get("y", 0)), int(o.get("h", 5)))
		for a in j.get("sliders", []):
			_add_arc(lv, tempo, a.get("c", 0), [a.get("b", 0), a.get("x", 0), a.get("y", 0), a.get("d", 0), a.get("mu", 0)],
				[a.get("tb", 0), a.get("tx", 0), a.get("ty", 0), a.get("tc", 0), a.get("tmu", 0)])
	else:                                                   # v2
		for n in j.get("_notes", []):
			var t := beat_time(tempo, float(n.get("_time", 0)))
			var kind := int(n.get("_type", 0))
			if kind == 3:
				lv.add_bomb(t, _lane(n.get("_lineIndex", 0)), _layer(n.get("_lineLayer", 0)))
			elif kind == 0 or kind == 1:
				lv.add_note(t, _lane(n.get("_lineIndex", 0)), _layer(n.get("_lineLayer", 0)), kind, _cut(n.get("_cutDirection", 8)))
		for a in j.get("_sliders", []):                     # v2.6
			_add_arc(lv, tempo, a.get("_colorType", 0),
				[a.get("_headTime", 0), a.get("_headLineIndex", 0), a.get("_headLineLayer", 0), a.get("_headCutDirection", 8), a.get("_headControlPointLengthMultiplier", 1)],
				[a.get("_tailTime", 0), a.get("_tailLineIndex", 0), a.get("_tailLineLayer", 0), a.get("_tailCutDirection", 8), a.get("_tailControlPointLengthMultiplier", 1)])
		for o in j.get("_obstacles", []):
			var crouch := int(o.get("_type", 0)) == 1
			_add_wall(lv, tempo, float(o.get("_time", 0)), float(o.get("_duration", 0)), int(o.get("_lineIndex", 0)),
				int(o.get("_width", 1)), 2 if crouch else 0, 3 if crouch else 5)


## A tempo of zero would put every note at an infinite time, and the song would never end.
static func _bpm(value: Variant) -> float:
	var bpm := float(value)
	return bpm if bpm > 0.0 else 120.0


## Tempo segments {beat, time, bpm}, sorted by beat. From the difficulty's BPM events (v2 `_events` type 100,
## v3 `bpmEvents`); without any, from v4 audio-data `bpmData` regions (sample range si..ei holds beats sb..eb);
## without those either, one segment at `bpm`. Each segment holds until the next; the first also covers earlier beats.
static func tempo_map(bpm: float, j: Dictionary, audio_data: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var changes: Array = []                                 # [beat, bpm]
	for e in j.get("bpmEvents", []):
		changes.append([float(e.get("b", 0)), float(e.get("m", 0))])
	for e in j.get("_events", []):
		if int(e.get("_type", -1)) == 100:
			changes.append([float(e.get("_time", 0)), float(e.get("_floatValue", 0))])
	if changes.is_empty():
		var freq := float(audio_data.get("songFrequency", 0))
		for r in audio_data.get("bpmData", []):
			var si := float(r.get("si", 0))
			var ei := float(r.get("ei", 0))
			var sb := float(r.get("sb", 0))
			var eb := float(r.get("eb", 0))
			if freq > 0.0 and ei > si and eb > sb:
				out.append({"beat": sb, "time": si / freq, "bpm": 60.0 * (eb - sb) * freq / (ei - si)})
		out.sort_custom(func(a, b): return a.beat < b.beat)
		if not out.is_empty():
			return out
	out.append({"beat": 0.0, "time": 0.0, "bpm": bpm})
	changes.sort_custom(func(a, b): return a[0] < b[0])
	for c in changes:
		if c[1] <= 0.0 or c[0] < 0.0:
			continue
		if is_equal_approx(c[0], out[-1].beat):
			out[-1].bpm = c[1]                              # a change on the same beat replaces it
		else:
			out.append({"beat": c[0], "time": beat_time(out, c[0]), "bpm": c[1]})
	return out


## Seconds at `beat` under a tempo map from tempo_map(). Binary search: maps can hold thousands of changes.
static func beat_time(tempo: Array[Dictionary], beat: float) -> float:
	var lo := 0
	var hi := tempo.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if tempo[mid].beat <= beat:
			lo = mid
		else:
			hi = mid - 1
	var s: Dictionary = tempo[lo]
	return s.time + (beat - s.beat) * 60.0 / s.bpm


## Seconds a note is in flight before its beat (half the jump), by the usual community formula:
## start at 4 beats, halve while NJS × that time exceeds MAX_HALF_JUMP metres, add the offset, floor at 1/4 beat.
static func reaction_time(bpm: float, njs: float, offset: float) -> float:
	var one := 60.0 / bpm
	var half := 4.0
	while njs * one * half > MAX_HALF_JUMP:
		half /= 2.0
	return one * maxf(half + offset, 0.25)


static func _add_wall(lv: Level, tempo: Array[Dictionary], beat: float, beats: float, x: int, w: int, y: int, h: int) -> void:
	var t := beat_time(tempo, beat)
	lv.add_wall(t, beat_time(tempo, beat + beats) - t, x, maxi(w, 1), y, maxi(h, 1))


## `head` and `tail` are [beat, lane, layer, cut direction, how strongly the cut bends the line].
static func _add_arc(lv: Level, tempo: Array[Dictionary], hand, head: Array, tail: Array) -> void:
	lv.add_arc(beat_time(tempo, float(head[0])), Vector2i(_lane(head[1]), _layer(head[2])), _cut(head[3]) * clampf(float(head[4]), 0.0, 2.0),
		beat_time(tempo, float(tail[0])), Vector2i(_lane(tail[1]), _layer(tail[2])), _cut(tail[3]) * clampf(float(tail[4]), 0.0, 2.0), clampi(int(hand), 0, 1))


## v4 side-table entry an object points at with `i`, never empty (an all-zero entry may be written {});
## {} if the index is out of range.
static func _meta(table: Array, obj: Dictionary) -> Dictionary:
	var i := int(obj.get("i", 0))
	if i >= 0 and i < table.size() and typeof(table[i]) == TYPE_DICTIONARY:
		return (table[i] as Dictionary).merged({"x": 0})
	return {}


static func _lane(v) -> int:
	return clampi(int(v), 0, 3)


static func _layer(v) -> int:
	return clampi(int(v), 0, 2)


static func _cut(v) -> Vector2:
	var i := int(v)
	return CUT_DIRS[i] if i >= 0 and i < CUT_DIRS.size() else Vector2.ZERO
