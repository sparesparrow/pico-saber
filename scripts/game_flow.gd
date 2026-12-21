class_name GameFlow
extends Node
## One run, from the song list through countdown and play to the results, and the frame order the
## systems run in (tick). It also decides what each judged cube means: score, energy, effects, sound.
## A/X restarts, B/Y opens the song list. Autoplay (no headset) replays the built-in level forever.

enum State { MENU, PLAYING, RESULTS }

const SONGS_PER_PAGE := 5
const BUILT_IN_BPM := 120.0

var autoplay := false
var music: Node                          # BeatSynth or SongPlayer: song_time(), beat_len()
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
var _menu_kind := ""
var _menu_page := 0
var _menu_song: Dictionary = {}


## Finds the custom levels and bare songs and opens the song list, or starts the built-in level.
func begin() -> void:
	for root in LevelLoader.roots():
		_songs.append_array(LevelLoader.list_songs(root))
		_songs.append_array(bare_songs(root))
	if autoplay or _songs.is_empty():
		start_level(LevelGenerator.procedural(BUILT_IN_BPM))
	else:
		_show_songs(0)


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
		if LevelLoader.read_info(dir).is_empty():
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


func tick(delta: float) -> void:
	var song: float = music.song_time() if music else 0.0
	var now: float = chart_time(song, level) if music else 0.0
	if music is SongPlayer and music.is_live():
		music.advance_live(song)                 # place the notes of a song without a map
	if music:
		stage.beat(now, music.beat_len(), delta)
	if state == State.PLAYING:
		spawner.spawn_until(now + spawner.lead_time())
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
		State.MENU, State.RESULTS:
			menu.handle(rig.segments(), rig.tip_speed, SaberRig.MIN_SWING, delta)
			if state == State.RESULTS and autoplay:
				_results_t += delta
				if _results_t > 5.0:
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
	if LevelGenerator.is_live(lv):                # a retry keeps the notes made so far
		(music as SongPlayer).generate_into(lv, spawner.lead_time())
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
	if not cleared:
		music.stream_paused = true              # the world freezes on a fail
		for n in spawner.remove_notes():
			fx.sparks(n.global_position, Vector3.DOWN, Color(1, 0.3, 0.3))
			n.queue_free()
	state = State.RESULTS
	_results_t = 0.0
	hud.set_veil(0.0)
	var acc := keeper.accuracy()
	var body := "%s%s\n\nScore %d    Rank %s\nAccuracy %.1f %%    Max combo %d\nNotes %d / %d" % [
		level.title, "" if level.difficulty == "" else "  ·  " + level.difficulty,
		keeper.score, ScoreKeeper.rank(acc) if cleared else "–", acc, keeper.max_combo, keeper.hits, level.note_count()]
	_menu_kind = "results"
	menu.show_menu("LEVEL CLEARED" if cleared else "LEVEL FAILED", body, ["RETRY", "SONGS"])


func _show_songs(page: int) -> void:
	state = State.MENU
	hud.show_panels(false)
	_menu_kind = "songs"
	_menu_page = page
	var items: Array = ["Built-in beat · 120 BPM"]
	var first := page * SONGS_PER_PAGE
	for i in range(first, mini(first + SONGS_PER_PAGE, _songs.size())):
		items.append("%s – %s" % [_songs[i].title, _songs[i].artist])
	if first + SONGS_PER_PAGE < _songs.size():
		items.append("MORE ▸")
	elif page > 0:
		items.append("◂ FIRST PAGE")
	menu.show_menu("PICO SABER", "Slice a song to play it", items)


func on_menu_chosen(index: int) -> void:
	match _menu_kind:
		"results":
			if index == 0:
				start_level(level)
			elif _songs.is_empty():
				start_level(LevelGenerator.procedural(BUILT_IN_BPM))
			else:
				_show_songs(_menu_page)
		"songs":
			var first := _menu_page * SONGS_PER_PAGE
			var shown := mini(SONGS_PER_PAGE, _songs.size() - first)
			if index == 0:
				start_level(LevelGenerator.procedural(BUILT_IN_BPM))
			elif index <= shown:
				_menu_song = _songs[first + index - 1]
				_menu_kind = "difficulty"
				var items: Array = []
				for d in _menu_song.difficulties:
					items.append(d.name)
				items.append("◂ BACK")
				menu.show_menu(_menu_song.title, _menu_song.artist, items)
			else:
				_show_songs(_menu_page + 1 if first + SONGS_PER_PAGE < _songs.size() else 0)
		"difficulty":
			if index < _menu_song.difficulties.size() and _menu_song.get("live", false):
				start_level(LevelGenerator.live(_menu_song.song_path))
			elif index < _menu_song.difficulties.size():
				start_level(LevelLoader.load_level(_menu_song, _menu_song.difficulties[index]))
			else:
				_show_songs(_menu_page)


func on_button(name: String) -> void:
	if name == "ax_button" and level:
		start_level(level)
	elif name == "by_button" and not _songs.is_empty():
		if music:
			music.stream_paused = true
		_show_songs(0)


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
