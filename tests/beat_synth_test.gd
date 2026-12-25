extends SceneTree
## The generator stream must outlive the BeatSynth that played it: Godot's playback holds a bare
## pointer to it and the audio thread mixes that playback once more after the player is gone. With a
## freed generator it reads a garbage sample rate, loops nearly forever and takes the game with it.
##   godot --headless --xr-mode off --path . -s res://tests/beat_synth_test.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("SYNTH FAIL: " + what)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var synth := BeatSynth.new()
	root.add_child(synth)
	check(synth.stream != null, "the synth is playing")
	var stream: WeakRef = weakref(synth.stream)
	synth.free()
	check(stream.get_ref() != null, "the stream outlives its player")
	print("SYNTH %s" % ("OK" if failures == 0 else "FAIL %d" % failures))
	quit(1 if failures else 0)
