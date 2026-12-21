class_name SliceSound
extends Node
## Procedural sound effects, baked once at start: a bright "shing" for a slice
## (noise swish + metallic ping + low thump) and a dull buzz for a miss.

const RATE := 44100

var _hit := AudioStreamPlayer.new()
var _miss := AudioStreamPlayer.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_hit.stream = _bake(0.3, _hit_sample)
	_hit.max_polyphony = 6
	_hit.volume_db = -3.0
	add_child(_hit)
	_miss.stream = _bake(0.18, _miss_sample)
	_miss.max_polyphony = 2
	_miss.volume_db = -9.0
	add_child(_miss)


func hit(perfect: bool) -> void:
	_hit.pitch_scale = (1.08 if perfect else 0.97) + _rng.randf_range(-0.03, 0.03)
	_hit.play()


func miss() -> void:
	_miss.play()


func _hit_sample(t: float, noise: float) -> float:
	var swish := noise * exp(-t * 28.0) * 0.55
	var ping := (sin(TAU * 2093.0 * t) + 0.6 * sin(TAU * 3150.0 * t) + 0.35 * sin(TAU * 4710.0 * t)) * exp(-t * 14.0) * 0.22
	var thump := sin(TAU * (90.0 + 160.0 * exp(-t * 40.0)) * t) * exp(-t * 22.0) * 0.5
	return swish + ping + thump


func _miss_sample(t: float, _noise: float) -> float:
	var saw := fmod(t * 82.0, 1.0) * 2.0 - 1.0
	return saw * exp(-t * 16.0) * 0.5


func _bake(seconds: float, sample: Callable) -> AudioStreamWAV:
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev := 0.0
	for i in n:
		var white := _rng.randf() * 2.0 - 1.0
		var hp := white - prev                  # first difference: brighter, airier noise
		prev = white
		var v: float = sample.call(i / float(RATE), hp * 0.5)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
