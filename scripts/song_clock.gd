class_name SongClock
extends RefCounted
## Smooth song time that never runs backwards, built from a raw audio position.
## The raw position only moves once per mix chunk and jitters by a few ms, which makes cubes stutter.
## Between updates the clock runs on the wall clock and is pulled toward the raw position
## (time constant PULL_TIME). If the raw position races ahead by more than SNAP (a stall, the song ending),
## the clock jumps to it. If it falls behind, the clock slows or holds until the raw position catches up.
## Only reset() may move it back (restart, seek).

const PULL_TIME := 0.2          # s: how quickly drift is corrected
const SNAP := 0.15              # s: forward gap that is taken at once

var time := 0.0
var _usec := -1


## Forget the history: the next update() takes the raw position as is.
func reset() -> void:
	_usec = -1


## Song seconds at `now_usec` (Time.get_ticks_usec()). While `paused` the clock holds.
func update(raw: float, now_usec: int, paused := false) -> float:
	if _usec < 0:
		time = raw
	elif not paused:
		var dt := maxf((now_usec - _usec) / 1e6, 0.0)
		var predicted := time + dt
		var err := raw - predicted
		if err > SNAP:
			predicted = raw
		else:
			predicted += err * (1.0 - exp(-dt / PULL_TIME))
		time = maxf(time, predicted)
	_usec = now_usec
	return time
