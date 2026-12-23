extends SceneTree
## Zipped levels that are damaged, replaced or too big: LevelLoader.unpack_zips.
##   godot --headless --xr-mode off --path . -s res://tests/level_zip_test.gd

const DIR := "user://level_zip_test"
const FIXTURE := "res://tests/fixtures/levels/v2_demo"
const FILES := ["Info.dat", "Easy.dat", "Expert.dat", "song.egg"]
const MB := 1024 * 1024

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("ZIP FAIL: " + what)


func _init() -> void:
	LevelLoader.remove_level(DIR)
	DirAccess.make_dir_recursive_absolute(DIR)
	_test_damaged("song.egg")
	_test_damaged("Info.dat")
	_test_replaced()
	_test_too_big()
	print("ZIP %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


## A damaged file rejects the whole zip, and a good zip under the same name then goes in.
func _test_damaged(entry: String) -> void:
	var name := "damaged_" + entry.get_basename()
	make_zip(name, {"cover.jpg": 1})
	damage(name, entry)
	unpack()
	check(not DirAccess.dir_exists_absolute(DIR.path_join(name)), "damaged %s: not taken as complete" % entry)
	check(not DirAccess.dir_exists_absolute(DIR.path_join(name + ".part")), "damaged %s: no half level stays" % entry)
	check(GameFlow.bare_songs(DIR).is_empty(), "damaged %s: its song is not offered as a live map" % entry)
	check(rejection(name).contains("damaged"), "damaged %s: says so: %s" % [entry, LevelLoader.rejected])
	make_zip(name, {})
	unpack()
	check(playable(name), "damaged %s: a good zip under the same name replaces it" % entry)
	check(rejection(name) == "", "damaged %s: the message goes with it" % entry)
	clear(name)


func _test_replaced() -> void:
	make_zip("again", {})
	unpack()
	var mark := DIR.path_join("again/mark.dat")
	FileAccess.open(mark, FileAccess.WRITE).store_string("x")
	unpack()
	check(FileAccess.file_exists(mark), "the same zip is unpacked once")
	make_zip("again", {"new.dat": 10})
	unpack()
	check(playable("again") and FileAccess.file_exists(DIR.path_join("again/new.dat")), "a changed zip is unpacked again")
	check(not FileAccess.file_exists(mark), "files of the old one are gone")
	make_zip("again", {"cover.jpg": 1})
	damage("again", "song.egg")
	unpack()
	check(playable("again") and rejection("again") != "", "a damaged update leaves the working level alone")
	clear("again")


func _test_too_big() -> void:
	make_zip("long", {"long.egg": 80 * MB})
	unpack()
	check(playable("long"), "an 80 MB song, far over an ordinary map, is fine: %s" % LevelLoader.rejected)
	clear("long")
	make_zip("bomb", {"bomb.egg": LevelLoader.MAX_FILE_BYTES + 1})
	unpack()
	check(not DirAccess.dir_exists_absolute(DIR.path_join("bomb")), "one huge file: not unpacked")
	check(rejection("bomb").contains("MB"), "one huge file: says so: %s" % LevelLoader.rejected)
	clear("bomb")
	make_zip("many", {"a.dat": 90 * MB, "b.dat": 90 * MB, "c.dat": 90 * MB})
	unpack()
	check(not DirAccess.dir_exists_absolute(DIR.path_join("many")), "many big files: not unpacked")
	clear("many")


func unpack() -> void:
	Engine.print_error_messages = false        # the engine reports the damage as an ERROR, which CI would count
	LevelLoader.unpack_zips(DIR, DIR)
	Engine.print_error_messages = true


func rejection(name: String) -> String:
	var r: Dictionary = LevelLoader.rejected.get(DIR.path_join(name + ".zip"), {})
	return r.get("why", "")


func playable(name: String) -> bool:
	for s in LevelLoader.list_songs(DIR):
		if s.folder == DIR.path_join(name):
			return FileAccess.get_file_as_bytes(s.song_path) == FileAccess.get_file_as_bytes(FIXTURE + "/song.egg")
	return false


## The demo level, a folder entry as BeatSaver zips may have, and extra files of zeros {name: bytes}.
func make_zip(name: String, extra: Dictionary) -> void:
	var zip := ZIPPacker.new()
	zip.open(DIR.path_join(name + ".zip"))
	zip.start_file("folder.dat/")
	zip.close_file()
	for f in FILES:
		zip.start_file(f)
		zip.write_file(FileAccess.get_file_as_bytes(FIXTURE.path_join(f)))
		zip.close_file()
	var zeros := PackedByteArray()
	zeros.resize(MB)
	for f in extra:
		zip.start_file(f)
		var left: int = extra[f]
		while left > 0:
			zip.write_file(zeros.slice(0, mini(left, MB)))
			left -= MB
		zip.close_file()
	zip.close()


## Flips bytes in the middle of an entry's packed data; the entry before the next local header.
func damage(name: String, entry: String) -> void:
	var path := DIR.path_join(name + ".zip")
	var b := FileAccess.get_file_as_bytes(path)
	var i := 0
	while b.slice(i, i + 4) != PackedByteArray([0x50, 0x4b, 3, 4]) or b.slice(i + 30, i + 30 + entry.length()) != entry.to_utf8_buffer():
		i = b.find(0x50, i + 1)
	i += 30 + entry.length() + 60
	for k in 8:
		b[i + k] ^= 0xff
	FileAccess.open(path, FileAccess.WRITE).store_buffer(b)


func clear(name: String) -> void:
	LevelLoader.remove_level(DIR.path_join(name))
	DirAccess.remove_absolute(DIR.path_join(name + ".zip"))
