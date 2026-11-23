class_name Autopilot
extends RefCounted
## Reference player. It plays through the same press/release API as a human,
## using SkySim.predict_release() to look ahead. Used by:
##   - the test suite, to prove every generated gap can be crossed, and
##   - the play-test bot, to produce a real unattended playthrough.

## Smallest release window (in 60 Hz ticks) we accept as humanly comfortable.
const MIN_WINDOW_TICKS := 7

var sim: SkySim
## Ticks to wait after an anchor lights up before grabbing it.
var press_delay: int = 0

var _lit_ticks: int = 0


func _init(p_sim: SkySim, p_press_delay: int = 0) -> void:
	sim = p_sim
	press_delay = p_press_delay


## Applies this tick's input. Call once per tick, before sim.step().
func act() -> void:
	if sim.dead:
		return
	if sim.attached:
		_lit_ticks = 0
		if sim.on_ground:
			return
		var q := quality(sim, sim.predict_release())
		if q >= 3:
			sim.release()
		elif q >= 1 and _next_quality() < q:
			sim.release()
		return
	if sim.held:
		sim.release()
	if sim.on_ground:
		_lit_ticks = 0
		return
	if not sim.lit.is_empty():
		_lit_ticks += 1
		if _lit_ticks > press_delay:
			sim.press()


## 0 = would not make it, 1 = scrapes onto a later roof, 2 = clean landing, 3 = lands on the pad.
static func quality(s: SkySim, pred: Dictionary) -> int:
	if int(pred["roof"]) <= s.roof_i:
		return 0
	match str(pred["result"]):
		"land":
			return 3 if bool(pred["perfect"]) else 2
		"ledge":
			return 1
	return 0


func _next_quality() -> int:
	var snap := sim.snapshot()
	var was_pruning := sim.pruning
	sim.pruning = false
	sim.step()
	var q := 0
	if not sim.dead and sim.attached and not sim.on_ground:
		q = quality(sim, sim.predict_release())
	sim.restore(snap)
	sim.pruning = was_pruning
	return q


## Checks the gap after roof `index`, arriving at clock time `start_time`
## (which sets the phase of moving anchors and drones) and grabbing the anchor
## `delay` ticks after it lights up. Holds through the first swing and measures
## how long a successful release is available.
## Returns {ok, window, perfect, ring, attached, first_good_tick}.
static func measure_gap(tuning: Dictionary, world: WorldGen, index: int, start_time: float, delay: int) -> Dictionary:
	var s := SkySim.new(tuning, world, index)
	s.pruning = false
	var roof: Dictionary = world.get_segment(index)["roof"]
	s.pos.x = maxf(s.pos.x, float(roof["x1"]) - 30.0)
	s.time = start_time
	var out := {"ok": false, "window": 0, "perfect": false, "ring": false, "attached": false, "first_good_tick": -1}
	var lit_ticks := 0
	var run := 0
	var best := 0
	var swing_ticks := 0
	for i in 360:
		if s.dead or (s.on_ground and s.roof_i != index):
			break
		if s.attached and not s.on_ground:
			swing_ticks += 1
			var q := 0
			var pred := {}
			if s.vel.x > 0.0:
				pred = s.predict_release(170, true)
				q = quality(s, pred)
			if q >= 1:
				run += 1
				best = maxi(best, run)
				if int(out["first_good_tick"]) < 0:
					out["first_good_tick"] = swing_ticks
				if q >= 3:
					out["perfect"] = true
				if bool(pred["ring"]):
					out["ring"] = true
			else:
				if best >= MIN_WINDOW_TICKS:
					break  # the first comfortable window has closed
				run = 0
			if swing_ticks > 150:
				break
		elif not s.attached and not s.on_ground and not s.lit.is_empty():
			lit_ticks += 1
			if lit_ticks > delay:
				s.press()
				out["attached"] = s.attached
		s.step()
	out["window"] = best
	out["ok"] = best >= MIN_WINDOW_TICKS
	return out


## A gap is fair when a comfortable release exists for at least one natural
## grab timing, whatever the phase of its moving parts (bobbing anchors,
## patrolling drones). Static gaps need a single check.
## Returns {ok, worst_window, perfect, ring, failures}.
static func check_gap(tuning: Dictionary, world: WorldGen, index: int, phases: int = 4) -> Dictionary:
	var seg := world.get_segment(index)
	var moving := false
	for a in seg["anchors"]:
		if (a["amp"] as Vector2) != Vector2.ZERO:
			moving = true
	for h in seg["hazards"]:
		if str(h["kind"]) == "drone":
			moving = true
	var has_ring := not (seg["rings"] as Array).is_empty()
	var count := phases if moving else 1
	var worst := 9999
	var perfect_any := false
	var ring_any := false
	var failures: Array[String] = []
	for p in count:
		var start_time := 0.37 + 5.98 * float(p) / float(count)
		var best_for_phase := 0
		for delay in [4, 0, 8, 13]:
			var m := measure_gap(tuning, world, index, start_time, delay)
			best_for_phase = maxi(best_for_phase, int(m["window"]))
			perfect_any = perfect_any or bool(m["perfect"])
			ring_any = ring_any or bool(m["ring"])
			if best_for_phase >= MIN_WINDOW_TICKS and perfect_any and (ring_any or not has_ring):
				break
		worst = mini(worst, best_for_phase)
		if best_for_phase < MIN_WINDOW_TICKS:
			failures.append("phase %d: best window %d ticks" % [p, best_for_phase])
	return {"ok": failures.is_empty(), "worst_window": worst, "perfect": perfect_any, "ring": ring_any or not has_ring, "failures": failures}
