class_name SkyFixtures
extends RefCounted
## Shared builders for the Skyhook Express tests.


static func tuning() -> Dictionary:
	GameData.ensure_loaded()
	return GameData.tuning


## Three level roofs with a standard fixed anchor over each gap.
static func flat_world(gap: float = 232.0, dy: float = 0.0, first: Dictionary = {}) -> WorldGen:
	var a := {"x0": 0.0, "w": 300.0, "y": -400.0, "anchor": "fixed"}
	for k in first:
		a[k] = first[k]
	var b := {"x0": 300.0 + gap, "w": 300.0, "y": -400.0 + dy, "anchor": "fixed"}
	var c := {"x0": float(b["x0"]) + 300.0 + gap, "w": 300.0, "y": -400.0 + dy, "anchor": "fixed"}
	return WorldGen.synthetic(tuning(), [a, b, c])


## A simulation with the courier running, `back` px before the edge of roof 0.
static func sim_near_edge(world: WorldGen, back: float = 30.0) -> SkySim:
	var s := SkySim.new(tuning(), world, 0)
	s.pruning = false
	s.pos.x = float(world.get_segment(0)["x1"]) - back
	return s


## Steps until `cond` is true (or max ticks). Returns ticks used, -1 on timeout.
static func step_until(sim: SkySim, cond: Callable, max_ticks: int = 900) -> int:
	for i in max_ticks:
		if cond.call():
			return i
		sim.step()
	return -1 if not cond.call() else max_ticks


## Hop off roof 0, grab the anchor and hang on until the rope is taut and the
## courier is past the anchor on the forward upswing.
static func swing_forward(sim: SkySim) -> bool:
	if step_until(sim, func() -> bool: return not sim.on_ground and not sim.lit.is_empty()) < 0:
		return false
	sim.press()
	return step_until(sim, func() -> bool:
		if not sim.attached or sim.on_ground:
			return false
		var ap := sim.anchor_pos(sim.anchor)
		return sim.pos.x > ap.x + 20.0 and sim.vel.y < 0.0 and sim.vel.x > 0.0 and sim.pos.distance_to(ap) >= sim.current_rope_len() - 0.5) >= 0


## Plays `roofs` crossings with the reference auto-player. Returns ticks used.
static func autopilot_run(sim: SkySim, target_roof: int, max_ticks: int = 40000) -> int:
	var bot := Autopilot.new(sim, 4)
	for i in max_ticks:
		if sim.dead or (sim.on_ground and sim.roof_i >= target_roof):
			return i
		bot.act()
		sim.step()
	return max_ticks


static func count_events(sim: SkySim, type: String) -> int:
	var n := 0
	for e in sim.events:
		if str(e["type"]) == type:
			n += 1
	return n
