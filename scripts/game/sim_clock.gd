class_name SimClock
extends RefCounted
## Fixed-timestep accumulator: turns variable frame times into whole 60 Hz
## simulation ticks, so the game plays identically at 30, 60 or 120 fps.

const STEP := 1.0 / 60.0
const MAX_STEPS_PER_FRAME := 5  # avoids a death spiral after a long hitch

var _accumulator: float = 0.0


## Returns how many simulation ticks to run for this frame.
func advance(delta: float, time_scale: float = 1.0) -> int:
	_accumulator += maxf(0.0, delta) * time_scale
	var steps := 0
	while _accumulator >= STEP - 0.000001 and steps < MAX_STEPS_PER_FRAME:
		_accumulator -= STEP
		steps += 1
	if steps == MAX_STEPS_PER_FRAME:
		_accumulator = 0.0
	return steps


## 0..1 progress towards the next tick (for render interpolation).
func alpha() -> float:
	return clampf(_accumulator / STEP, 0.0, 1.0)


func reset() -> void:
	_accumulator = 0.0
