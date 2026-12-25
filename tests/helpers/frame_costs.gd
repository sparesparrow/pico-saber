extends RefCounted
## Tells slow code from a busy PC. A test runs the same frames PASSES times and add()s what each one took; only the
## cheapest pass of every frame counts. Other programs preempting the test only ever add time, now to this
## frame, now to that one, while slow code is slow in every pass.
## Not a test: CI runs tests/*.gd only, so helpers live in this folder.

const PASSES := 5

var _best := PackedInt64Array()   # us per frame


## Frame numbers start at 0 and rise by one in the first pass.
func add(frame: int, usec: int) -> void:
	if frame == _best.size():
		_best.append(usec)
	else:
		_best[frame] = mini(_best[frame], usec)


func size() -> int:
	return _best.size()


## How many frames took `usec` or longer.
func over(usec: int) -> int:
	var n := 0
	for c in _best:
		n += int(c >= usec)
	return n


## The cost that `share` (0..1) of the frames stay under.
func percentile(share: float) -> int:
	var sorted := _best.duplicate()
	sorted.sort()
	return sorted[mini(int(sorted.size() * share), sorted.size() - 1)]


func total() -> int:
	var sum := 0
	for c in _best:
		sum += c
	return sum


func summary() -> String:
	return "mean %.0f us, median %d us, p99 %d us, max %d us over %d frames, best of %d passes" % [
		float(total()) / size(), percentile(0.5), percentile(0.99), percentile(1.0), size(), PASSES]
