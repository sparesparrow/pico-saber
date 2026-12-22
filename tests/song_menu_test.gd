extends SceneTree
## Song list, controller buttons, pause and zipped levels, driven the way a headset drives them:
## no autoplay, buttons through GameFlow.on_button, the right saber aimed at menu panels.
##   godot --headless --xr-mode off --path . -s res://tests/song_menu_test.gd

const RIGHT := 1
const ZIPS := "user://song_menu_test"
const FIXTURE := "res://tests/fixtures/levels/v2_demo"

var failures := 0
var main
var flow: GameFlow


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("MENU FAIL: " + what)


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_zip()
	_test_omitted_fields()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	flow = main.flow
	flow.autoplay = false
	flow._songs = LevelLoader.list_songs("res://tests/fixtures/levels")

	flow.open_songs()
	check(flow.state == GameFlow.State.MENU and flow.music == null, "the song list opens without a song playing")
	flow._songs = LevelLoader.list_songs("res://tests/fixtures/levels")
	flow._show_songs(0)
	check(labels().size() == 4 and labels()[-1].begins_with("Built-in"), "three songs, built-in last: %s" % [labels()])
	await press("trigger_click", "Fixture Two")
	check(labels() == ["Easy", "Expert", "◂ BACK"], "difficulties: %s" % [labels()])
	flow.on_button("by_button", RIGHT)
	check(labels().size() == 4, "B goes back to the songs")
	await press("trigger_click", "Fixture Two")
	await press("ax_button", "Expert")
	await seconds(0.3)                          # loads in the background
	check(flow.state == GameFlow.State.PLAYING and flow.level.difficulty == "Expert", "a picked difficulty plays")

	await seconds(0.3)
	flow.on_button("by_button", RIGHT)
	check(flow.state == GameFlow.State.PAUSED and labels() == ["RESUME", "RESTART", "SONGS"], "B pauses")
	var held: float = flow.music.song_time()
	await seconds(0.5)
	check(is_equal_approx(flow.music.song_time(), held), "song time holds while paused")
	await press("trigger_click", "RESUME")
	check(flow.state == GameFlow.State.PAUSED and not flow.menu.visible, "a moment to get ready")
	await seconds(GameFlow.RESUME_DELAY + 0.3)
	check(flow.state == GameFlow.State.PLAYING, "then the song goes on")
	var now: float = flow.music.song_time()
	check(now > held and now < held + 0.8, "from where it stopped (lead-in included): %.2f -> %.2f" % [held, now])

	flow.on_button("menu_button", 0)
	await press("trigger_click", "SONGS")
	check(flow.state == GameFlow.State.MENU and flow.music == null and flow.spawner.is_empty(), "SONGS ends the song and clears the lane")

	# The last note is on the last moment of a short song: the level must still finish.
	var lv := Level.new()
	lv.song_path = FIXTURE + "/song.egg"
	lv.go_time = 0.0
	flow.start_level(lv)
	lv.length = flow.music.get_stream_length()
	await seconds(SongPlayer.LEAD_IN + lv.length + 2.0)
	check(flow.state == GameFlow.State.RESULTS, "a level that ends with its song reaches the results")

	print("MENU %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)


func _test_zip() -> void:
	DirAccess.make_dir_recursive_absolute(ZIPS)
	var zip := ZIPPacker.new()
	zip.open(ZIPS + "/demo.zip")
	for f in ["Info.dat", "Easy.dat", "Expert.dat", "song.egg"]:
		zip.start_file("../../" + f)                # a hostile path must not leave the level folder
		zip.write_file(FileAccess.get_file_as_bytes(FIXTURE.path_join(f)))
		zip.close_file()
	zip.start_file("cover.jpg")
	zip.write_file(PackedByteArray([1]))
	zip.close_file()
	zip.close()
	LevelLoader.unpack_zips(ZIPS, ZIPS)
	var songs := LevelLoader.list_songs(ZIPS)
	check(songs.size() == 1 and songs[0].title == "Fixture Two" and songs[0].difficulties.size() == 2, "a zipped level is listed")
	check(DirAccess.get_files_at(ZIPS + "/demo").size() == 4, "only map and song files are unpacked")
	for f in DirAccess.get_files_at(ZIPS + "/demo"):
		DirAccess.remove_absolute(ZIPS + "/demo/" + f)
	DirAccess.remove_absolute(ZIPS + "/demo")
	DirAccess.remove_absolute(ZIPS + "/demo.zip")
	DirAccess.remove_absolute(ZIPS)


func _test_omitted_fields() -> void:
	for j in [{"version": "3.3.0", "colorNotes": [{"b": 1.0}]},
			{"version": "4.0.0", "colorNotes": [{"b": 1.0}], "colorNotesData": [{}]}]:
		var lv := Level.new()
		LevelLoader.parse_beatmap(lv, j)
		check(lv.notes.size() == 1 and lv.notes[0].cut == Vector2(0, 1), "v%s: a left-out direction is 0, up" % j.version)


func labels() -> Array:
	return flow.menu._panels.map(func(p): return (p.label as Label3D).text)


## Aims the right saber at the panel whose label starts with `text` and presses `button`.
func press(button: String, text: String) -> void:
	for p in flow.menu._panels:
		if (p.label as Label3D).text.begins_with(text):
			var holder: Node3D = main.rig.holders[RIGHT]
			holder.look_at_from_position(Vector3(0.3, 1.0, 0.6), (p.node as Node3D).global_position)
			await process_frame
			flow.on_button(button, RIGHT)
			return
	check(false, "no menu item %s in %s" % [text, labels()])


func seconds(s: float) -> void:
	await create_timer(s).timeout
