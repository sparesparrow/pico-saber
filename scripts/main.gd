extends Node3D
## PICO Saber: cubes fly in on the beat, slice them with the matching saber.
## Orange cube = left saber, teal cube = right saber. Cut arrow cubes the way the arrow points,
## dot cubes any way; don't touch bombs; dodge walls with your head. Misses drain energy, at zero the level fails.
## Without a headset it runs the built-in level in autoplay so the desktop shows a demo.
##
## main only builds the systems and wires their signals; each one lives in its own script:
##   SaberRig     XR session, head, sabers, swing tracking, autoplay
##   NoteSpawner  notes, bombs and walls in flight, hit tests
##   ScoreKeeper  score, combo, multiplier, energy, rank
##   GameFlow     menus, level start/finish, frame order, what each judged cube means
##   Stage · Hud · SliceFx · SliceSound · SliceMenu   what the player sees and hears

var stage: Stage
var rig: SaberRig
var hud: Hud
var fx: SliceFx
var sfx: SliceSound
var menu: SliceMenu
var keeper: ScoreKeeper
var spawner: NoteSpawner
var flow: GameFlow

# Read by tests/smoke.gd.
var music: Node:
	get: return flow.music
var hits: int:
	get: return keeper.hits
var misses: int:
	get: return keeper.misses
var score: int:
	get: return keeper.score
var max_score: int:
	get: return keeper.max_score
var max_combo: int:
	get: return keeper.max_combo
var bomb_hits: int:
	get: return keeper.bomb_hits
var energy: float:
	get: return keeper.energy
var _next_wall: int:
	get: return spawner.next_wall


func _ready() -> void:
	stage = Stage.new()
	stage.speed = NoteSpawner.SPEED
	stage.hit_z = NoteSpawner.HIT_Z
	stage.colors = SaberRig.COLORS
	add_child(stage)
	rig = SaberRig.new()
	add_child(rig)
	hud = Hud.new()
	add_child(hud)
	hud.attach_veil(rig.camera)
	fx = SliceFx.new()
	add_child(fx)
	sfx = SliceSound.new()
	add_child(sfx)
	menu = SliceMenu.new()
	add_child(menu)
	keeper = ScoreKeeper.new()
	add_child(keeper)
	spawner = NoteSpawner.new()
	add_child(spawner)
	flow = GameFlow.new()
	flow.autoplay = not rig.xr_active
	flow.rig = rig
	flow.spawner = spawner
	flow.keeper = keeper
	flow.stage = stage
	flow.hud = hud
	flow.fx = fx
	flow.sfx = sfx
	flow.menu = menu
	add_child(flow)

	rig.button_pressed.connect(flow.on_button)
	rig.focus_lost.connect(flow.pause)
	rig.teleported.connect(keeper.reset_scorer)
	menu.chosen.connect(flow.on_menu_chosen)
	spawner.note_cut.connect(flow.on_note_cut)
	spawner.note_wrong_saber.connect(flow.on_note_wrong_saber)
	spawner.note_bad_cut.connect(flow.on_note_bad_cut)
	spawner.bomb_cut.connect(flow.on_bomb_cut)
	spawner.note_missed.connect(flow.on_note_missed)
	keeper.points_scored.connect(flow.on_points_scored)
	keeper.combo_broken.connect(stage.flash.bind(Color(1, 0.1, 0.1)))
	keeper.combo_broken.connect(hud.combo_break)

	flow.begin()
	print("PICO Saber ready xr=%s autoplay=%s songs=%d" % [rig.xr_active, flow.autoplay, flow.song_count()])


func _process(delta: float) -> void:
	flow.tick(delta)
