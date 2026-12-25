class_name GameFlow
extends Node
## One run, from the song list through countdown and play to the results, and the frame order the
## systems run in (tick). It also decides what each judged cube means: score, energy, effects, sound.
## Face buttons pause; menus take a slice, or a trigger press on the panel a saber points at. Autoplay (no headset) replays the built-in level forever.

enum State { MENU, PLAYING, PAUSED, RESULTS }

const SONGS_PER_PAGE := 5
const BUILT_IN_BPM := 120.0
const RESUME_DELAY := 1.5       # seconds between RESUME and the song going on

var autoplay := false
var music: Node                          # BeatSynth or SongPlayer: song_time(), beat_len(), set_held()
var level: Level
var state := State.MENU

var rig: SaberRig
var spawner: NoteSpawner
var keeper: ScoreKeeper
var stage: Stage
var hud: Hud
var fx: SliceFx
var sfx: SliceSound
var menu: SliceMenu

var _in_wall := false
var _countdown := 99
var _results_t := 0.0
var _songs: Array[Dictionary] = []
var _menu_actions: Array[Callable] = []   # what each shown item does
var _menu_back: Callable
var _resume_in := 0.0
var _loading := false
var _pause_loaded := false               # focus was lost while loading: start the song paused
var _demo: DemoRun                       # plays the installed maps by itself when asked on the command line


## Opens the song list; the desktop demo starts the built-in level.
func begin() -> void:
	_demo = DemoRun.from_args(OS.get_cmdline_user_args())
	if _demo:
		_songs = LevelLoader.find_songs()
		autoplay = true
		_demo.pick(_songs)
		_next_demo()
	elif autoplay:
		_start_built_in()
	else:
		open_songs()


func song_count() -> int:
	return _songs.size()


## Songs without a map in a level root: `<root>/<name>.ogg`, or a folder with an .ogg and no Info.dat.
## Each plays with a map generated while it plays (difficulty "Live map").
static func bare_songs(root: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return out
	var files: Array[String] = []
	for f in DirAccess.get_files_at(root):
		files.append(root.path_join(f))
	for folder in DirAccess.get_directories_at(root):
		var dir := root.path_join(folder)
		if not folder.ends_with(".part") and LevelLoader.read_info(dir).is_empty():    # .part: a zip half unpacked
			for f in DirAccess.get_files_at(dir):
				files.append(dir.path_join(f))
	for path in files:
		if path.get_extension().to_lower() in ["ogg", "egg"]:
			out.append({"title": path.get_file().get_basename(), "artist": "live map", "song_path": path,
				"live": true, "difficulties": [{"name": "Live map"}]})
	out.sort_custom(func(a, b): return String(a.title).naturalnocasecmp_to(b.title) < 0)
	return out


## Chart seconds for a song-clock reading: the level's song offset says how far the audio runs ahead of the chart.
static func chart_time(song_seconds: float, lv: Level) -> float:
	return song_seconds - (lv.song_offset if lv else 0.0)


## The demo's next level; the song list once all were played.
func _next_demo() -> void:
	var lv := _demo.next_level()
	if lv:
		start_level(lv)
	else:
		_end_demo()


func _end_demo() -> void:
	_demo = null
	autoplay = not rig.xr_active
	open_songs()


func tick(delta: float) -> void:
	var song: float = music.song_time() if music else 0.0
	var now: float = chart_time(song, level) if music else 0.0
	if music is SongPlayer and music.is_live():
		music.advance_live(song)                 # place the notes of a song without a map
	if music:
		stage.beat(now, music.beat_len(), delta)
	if state == State.PLAYING:
		spawner.run_log.frame(delta)
		spawner.spawn_until(now + spawner.spawn_time())
		if autoplay:
			rig.autoplay(now, spawner)
		spawner.move(now, rig.camera.global_position.z)
	rig.track(delta)
	for i in 2:
		keeper.track(i, rig.blade_dir(i), delta)
	match state:
		State.PLAYING:
			spawner.judge(rig)
			_check_head(delta)
			_run_countdown(now)
			_refresh_hud()
			if keeper.energy <= 0.0 and not autoplay:
				_finish(false)
			elif now > level.length + 1.0 and spawner.is_empty():
				_finish(true)
			elif _demo and _demo.is_over(now, delta):
				_finish(true)
		State.MENU, State.PAUSED, State.RESULTS:
			_run_resume(delta)
			menu.handle(rig.segments(), rig.tip_speed, delta)
			if state == State.RESULTS and autoplay:
				_results_t += delta
				if _results_t > (1.0 if _demo else 5.0):
					if _demo:
						_next_demo()
					else:
						start_level(level)


# Level flow --------------------------------------------------------------
func start_level(lv: Level) -> void:
	level = lv
	if music:
		music.queue_free()
	if lv.song_path == "":
		var synth := BeatSynth.new()
		synth.bpm = lv.bpm
		music = synth
	else:
		music = SongPlayer.from_file(lv.song_path, lv.bpm)
	add_child(music)
	spawner.reset(lv)
	spawner.run_log.reset()
	if LevelGenerator.is_live(lv):                # a retry keeps the notes made so far
		(music as SongPlayer).generate_into(lv, spawner.spawn_time())
	stage.speed = spawner.speed                # the floor scrolls with the cubes
	fx.clear()
	keeper.reset()
	_in_wall = false
	_countdown = 99
	rig.reset_autoplay()
	state = State.PLAYING
	menu.hide_menu()
	hud.show_panels(true)
	hud.set_veil(0.0)
	hud.show_title(lv.title if lv.difficulty == "" else "%s\n%s" % [lv.title, lv.difficulty], 1.5)


func _run_countdown(now: float) -> void:
	var left := level.go_time - now
	if left > 0.0 and left <= 3.0:
		var n := ceili(left)
		if n != _countdown:
			_countdown = n
			hud.show_title(str(n), 0.9)
	elif left <= 0.0 and _countdown > 0 and _countdown <= 3:
		_countdown = 0
		hud.show_title("GO!", 0.8)


func _finish(cleared: bool) -> void:
	keeper.flush()
	spawner.run_log.save(level)
	if not cleared:
		music.set_held(true)              # the world freezes on a fail
		for n in spawner.remove_notes():
			fx.sparks(n.global_position, Vector3.DOWN, Color(1, 0.3, 0.3))
			n.queue_free()
	state = State.RESULTS
	_results_t = 0.0
	if _demo:
		_demo.report(level, keeper)
	hud.set_veil(0.0)
	var acc := keeper.accuracy()
	var body := "%s%s\n\nScore %d    Rank %s\nAccuracy %.1f %%    Max combo %d\nNotes %d / %d" % [
		level.title, "" if level.difficulty == "" else "  ·  " + level.difficulty,
		keeper.score, ScoreKeeper.rank(acc) if cleared else "–", acc, keeper.max_combo, keeper.hits, level.note_count()]
	_open_menu("LEVEL CLEARED" if cleared else "LEVEL FAILED", body, [["RETRY", _restart], ["SONGS", open_songs]], open_songs)


# Menus -------------------------------------------------------------------
## Shows a menu whose items are [label, what picking it does]; `back` is what B/Y does here.
func _open_menu(title: String, body: String, items: Array, back: Callable) -> void:
	_menu_actions.assign(items.map(func(it): return it[1]))
	_menu_back = back
	hud.show_title("", 0.0)                    # nothing shines through the menu
	menu.show_menu(title, body, items.map(func(it): return it[0]))


## Ends whatever is playing and lists the songs. Looks for new maps each time, so one copied over
## while the game runs shows up.
func open_songs() -> void:
	_songs = LevelLoader.find_songs()           # unpacks new zips before bare songs are looked for
	for root in LevelLoader.roots():
		_songs.append_array(bare_songs(root))
	if music:
		music.queue_free()
		music = null
	level = null
	spawner.clear()
	fx.clear()
	hud.show_panels(false)
	hud.set_veil(0.0)
	state = State.MENU
	_show_songs(0)


func _show_songs(page: int) -> void:
	var items: Array = []
	for i in range(page * SONGS_PER_PAGE, mini((page + 1) * SONGS_PER_PAGE, _songs.size())):
		items.append(["%s – %s" % [_songs[i].title, _songs[i].artist], _show_difficulties.bind(_songs[i], page)])
	var last := (page + 1) * SONGS_PER_PAGE >= _songs.size()
	if last:
		items.append(["Built-in beat · %d BPM" % BUILT_IN_BPM, _start_built_in])
	else:
		items.append(["MORE ▸", _show_songs.bind(page + 1)])
	var back := _show_songs.bind(maxi(page - 1, 0))
	if page > 0:
		items.append(["◂ BACK", back])
	var body := "Slice a song, or point at it and pull the trigger"
	if _songs.is_empty():
		body = "No maps yet: copy BeatSaver .zip files to\n" + LevelLoader.roots()[-1].trim_prefix("/sdcard/")
	if not LevelLoader.rejected.is_empty():
		var path: String = LevelLoader.rejected.keys()[0]
		var more := LevelLoader.rejected.size() - 1
		body += "\nSkipped %s: %s%s" % [path.get_file().left(40), LevelLoader.rejected[path].why, " (+%d more)" % more if more else ""]
	_open_menu("PICO SABER", body, items, back)


func _show_difficulties(song: Dictionary, page: int) -> void:
	var items: Array = []
	for d in song.difficulties:
		items.append([String(d.name).replace("Plus", "+"), _start_song.bind(song, d)])
	var back := _show_songs.bind(page)
	items.append(["◂ BACK", back])
	_open_menu(song.title, song.artist, items, back)


## Loads on a worker thread: a map full of light effects takes seconds on the headset, which must keep rendering.
func _start_song(song: Dictionary, difficulty: Dictionary) -> void:
	if song.get("live", false):               # nothing to load: the map is made while it plays
		start_level(LevelGenerator.live(song.song_path))
		return
	_loading = true
	_pause_loaded = false
	menu.hide_menu()
	hud.show_title("LOADING", 60.0)
	var loaded: Array[Level] = [null]
	var task := WorkerThreadPool.add_task(func(): loaded[0] = LevelLoader.load_level(song, difficulty))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	_loading = false
	start_level(loaded[0])
	if _pause_loaded:
		pause()


func _start_built_in() -> void:
	start_level(LevelGenerator.procedural(BUILT_IN_BPM))


## Freezes the song and offers to go on, start over or pick another one. Also called when the headset
## loses focus, which can happen while a song loads or in the resume delay: neither may start it unattended.
func pause() -> void:
	if _loading:
		_pause_loaded = true
		return
	if (state != State.PLAYING and _resume_in <= 0.0) or autoplay:
		return
	state = State.PAUSED
	spawner.run_log.save(level)
	_resume_in = 0.0
	music.set_held(true)
	hud.set_veil(0.0)
	_open_menu("PAUSED", level.title, [["RESUME", resume], ["RESTART", _restart], ["SONGS", open_songs]], resume)


## Closes the menu and lets the song go on after RESUME_DELAY, time to raise the sabers.
func resume() -> void:
	menu.hide_menu()
	hud.show_title("READY", RESUME_DELAY)
	_resume_in = RESUME_DELAY


func _run_resume(delta: float) -> void:
	if _resume_in <= 0.0:
		return
	_resume_in -= delta
	if _resume_in <= 0.0:
		music.set_held(false)
		state = State.PLAYING


func _restart() -> void:
	start_level(level)


func on_menu_chosen(index: int) -> void:
	_menu_actions[index].call()


## Playing: any face button pauses. In a menu: trigger or A/X picks what that saber points at, B/Y goes back.
func on_button(name: String, hand: int) -> void:
	if _demo:
		_end_demo()                             # somebody wants to play
		return
	var back := name in ["by_button", "menu_button"]
	if state == State.PLAYING:
		if back or name == "ax_button":
			pause()
	elif not menu.visible:
		return                                  # the resume delay
	elif back:
		_menu_back.call()
	elif name in ["ax_button", "trigger_click"]:
		menu.pick(rig.blades[hand].segment())


# What a judged cube means -------------------------------------------------
func on_note_cut(node: MeshInstance3D, hand: int) -> void:
	var seg := rig.blades[hand].segment()
	var normal := rig.cut_normal(hand)
	var off_centre := absf((node.global_position - seg[0]).dot(normal))
	keeper.hit(hand, off_centre, node.position + Vector3(0, 0.3, 0))
	fx.slice(node, normal, rig.swing[hand], SaberRig.COLORS[hand])
	sfx.hit(off_centre < 0.08)
	rig.haptic(hand, 0.8, 0.07)


func on_note_wrong_saber(node: MeshInstance3D, hand: int) -> void:
	var p := node.global_position
	fx.sparks(p, rig.swing[hand].normalized(), Color.WHITE)
	node.queue_free()
	_miss(p, "WRONG SABER", ScoreKeeper.ENERGY_MISS)


func on_note_bad_cut(node: MeshInstance3D, hand: int) -> void:
	var p := node.global_position
	fx.slice(node, rig.cut_normal(hand), rig.swing[hand], Color(0.6, 0.6, 0.6))
	_miss(p, "BAD CUT", ScoreKeeper.ENERGY_BAD_CUT)


func on_note_missed(at: Vector3) -> void:
	_miss(at, "MISS", ScoreKeeper.ENERGY_MISS)


func on_bomb_cut(node: MeshInstance3D, hand: int) -> void:
	var p := node.global_position
	fx.sparks(p, rig.swing[hand].normalized(), Color(1, 0.55, 0.2))
	fx.sparks(p, -rig.swing[hand].normalized(), Color(0.9, 0.9, 1))
	node.queue_free()
	keeper.bomb()
	hud.popup("BOMB", Color(1, 0.4, 0.2), p)
	sfx.miss()
	rig.haptic(hand, 1.0, 0.2)


## A finished cut: gold from 110, white from 100, pale blue from 80.
func on_points_scored(points: int, at: Vector3) -> void:
	var col := Color(0.6, 0.6, 0.65)
	if points >= 110:
		col = Color(1, 0.85, 0.35)
	elif points >= 100:
		col = Color.WHITE
	elif points >= 80:
		col = Color(0.8, 0.85, 0.95)
	hud.popup(str(points), col, at)


func _miss(at: Vector3, text: String, cost: float) -> void:
	keeper.miss(cost)
	hud.popup(text, Color(1, 0.3, 0.3), at)
	sfx.miss()


## Head inside a wall drains energy and breaks the combo once on the way in.
func _check_head(delta: float) -> void:
	var inside := spawner.head_in_wall(rig.camera.global_position, chart_time(music.song_time(), level))
	if inside:
		keeper.in_wall(delta, not _in_wall)
	_in_wall = inside
	hud.set_veil(1.0 if inside else 0.0)
	ObstacleWall.set_hot(1.0 if inside else 0.0)


func _refresh_hud() -> void:
	hud.set_state(keeper.score, keeper.combo, keeper.multiplier(), keeper.multiplier_fill(), keeper.hits, keeper.hits + keeper.misses)
	hud.set_energy(keeper.energy)
