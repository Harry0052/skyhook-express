class_name WorldClock
extends RefCounted
## The game's idea of "now", in seconds since the Unix epoch.
##
## Games with timers that keep running while the app is closed (hatching,
## growing, time-away rewards) must read the time from here and never from the
## system clock directly. A synthetic clock only moves with rendered frames, so
## play-test bots and tests are deterministic and can act out "eight hours
## later" with travel().

const SYNTHETIC_EPOCH := 1900000000.0

## True: time is frames since start (bots, tests). False: the device clock.
var synthetic: bool = false

var _synthetic_now: float = SYNTHETIC_EPOCH
var _shift: float = 0.0


func now() -> float:
	if synthetic:
		return _synthetic_now
	return Time.get_unix_time_from_system() + _shift


## Call once per frame; only a synthetic clock is moved by it.
func tick(delta: float) -> void:
	if synthetic and delta > 0.0:
		_synthetic_now += delta


## Pretends this many seconds passed (negative: the clock was set back).
func travel(seconds: float) -> void:
	if synthetic:
		_synthetic_now += seconds
	else:
		_shift += seconds


## Test hook: back to the starting point of a synthetic clock.
func reset() -> void:
	_synthetic_now = SYNTHETIC_EPOCH
	_shift = 0.0
