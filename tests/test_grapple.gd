extends TestCase
## GrappleController + AnchorRegistry rules (blueprint tests T01-T03).


func test_t01_hold_while_anchor_lit_attaches_only_once() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ge(SkyFixtures.step_until(sim, func() -> bool: return not sim.lit.is_empty()), 0, "an anchor lights up near the edge")
	sim.press()
	eq(sim.attaches, 1, "press grabs the lit anchor immediately")
	ok(sim.attached, "courier is attached")
	sim.press()
	sim.press()
	eq(sim.attaches, 1, "repeated press calls during one hold do nothing")
	for i in 360:  # six seconds of holding: swings, maybe lands, never re-grabs
		sim.step()
	eq(sim.attaches, 1, "a long hold never attaches a second time")
	eq(SkyFixtures.count_events(sim, "attach"), 1, "exactly one attach event was emitted")


func test_t01_landing_while_holding_does_not_regrab() -> void:
	var world := SkyFixtures.flat_world()
	var sim := SkyFixtures.sim_near_edge(world)
	ok(SkyFixtures.swing_forward(sim), "swing started")
	var bot := Autopilot.new(sim, 0)
	# let the auto-player choose the release, then hold the finger down again at once
	ge(SkyFixtures.step_until(sim, func() -> bool:
		bot.act()
		return not sim.attached), 0, "released")
	sim.press()  # finger goes down in mid-flight: no anchor is lit there
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.on_ground and sim.roof_i == 1), 0, "landed on the next roof")
	var attaches_at_landing := sim.attaches
	ok(sim.held, "the finger is still down on landing")
	no(sim.press_armed, "but that press is spent")
	# keep holding all the way along roof 1 and past its anchor
	var saw_lit := [false]
	SkyFixtures.step_until(sim, func() -> bool:
		saw_lit[0] = saw_lit[0] or not sim.lit.is_empty()
		return sim.dead or sim.roof_i > 1, 600)
	ok(saw_lit[0], "the next anchor did light up within reach")
	eq(sim.attaches, attaches_at_landing, "a finger held since before landing cannot grab the next anchor")
	ok(sim.dead, "so the courier runs off the roof: the player must lift and press again")


func test_t02_release_preserves_tangential_momentum() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ok(SkyFixtures.swing_forward(sim), "swing started")
	var n := (sim.pos - sim.anchor_pos(sim.anchor)).normalized()
	var before := sim.vel
	near(before.dot(n), 0.0, 25.0, "on a taut rope the speed is tangential (radial part ~0)")
	gt(before.length(), 300.0, "the swing carries real speed")
	sim.release()
	eq(sim.vel, before, "release leaves velocity untouched")
	no(sim.attached, "rope is gone")
	sim.step()
	var g := float(SkyFixtures.tuning()["gravity"])
	near(sim.vel.x, before.x, 0.001, "horizontal momentum carries into flight")
	near(sim.vel.y, before.y + g * SkySim.DT, 0.001, "only gravity acts after release")


func test_t03_missing_an_anchor_does_not_lock_controls() -> void:
	var world := SkyFixtures.flat_world()
	var sim := SkySim.new(SkyFixtures.tuning(), world, 0)
	sim.pruning = false
	ok(sim.lit.is_empty(), "no anchor in range at the start of the roof")
	sim.press()
	no(sim.attached, "nothing to grab")
	for i in 30:
		sim.step()
	eq(sim.misses, 1, "one miss is reported after the early-press buffer runs out")
	eq(SkyFixtures.count_events(sim, "miss"), 1, "exactly one miss event")
	no(sim.attached, "still not attached")
	# the stale press must not grab later by itself...
	SkyFixtures.step_until(sim, func() -> bool: return not sim.lit.is_empty())
	for i in 5:
		sim.step()
	no(sim.attached, "a finger that missed does not auto-grab when an anchor appears")
	# ...but lifting and pressing again works straight away
	sim.release()
	sim.press()
	ok(sim.attached, "a fresh press grabs the anchor: controls are not locked")
	eq(sim.attaches, 1, "one attach")


func test_early_press_is_buffered() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world(), 400.0)
	sim.pos.x = float(sim.gen.get_segment(0)["x0"]) + 10.0
	# find the tick at which the anchor first lights up, on a twin simulation
	var twin := SkyFixtures.sim_near_edge(SkyFixtures.flat_world(), 400.0)
	twin.pos.x = sim.pos.x
	var lit_tick := SkyFixtures.step_until(twin, func() -> bool: return not twin.lit.is_empty())
	gt(lit_tick, 10, "anchor lights up some time after the start")
	for i in lit_tick - 5:  # press 5 ticks (83 ms) too early
		sim.step()
	ok(sim.lit.is_empty(), "nothing lit yet")
	sim.press()
	no(sim.attached, "not attached at the moment of the early press")
	for i in 8:
		sim.step()
	ok(sim.attached, "the buffered press connects as soon as the anchor lights up")
	eq(sim.misses, 0, "and it does not count as a miss")


func test_lit_anchor_does_not_flicker() -> void:
	GameData.ensure_loaded()
	var world := GameData.make_world(5, "hood_dusk", false)
	var sim := SkySim.new(GameData.tuning, world, 0)
	var bot := Autopilot.new(sim, 4)
	var changes := 0
	var last_id := -1
	var lit_ticks := 0
	for i in 2400:
		if sim.dead or sim.roof_i >= 12:
			break
		bot.act()
		sim.step()
		if not sim.lit.is_empty():
			lit_ticks += 1
			var id := int(sim.lit["id"])
			if id != last_id:
				changes += 1
				ge(float(id), float(last_id), "lit anchors only ever advance forward")
				last_id = id
	no(sim.dead, "auto-player survived 12 roofs")
	gt(lit_ticks, 20, "anchors were lit for a meaningful time")
	le(changes, 13, "at most one lit-anchor change per gap (no flicker)")


func test_grab_from_the_rooftop_then_swing() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world(), 120.0)
	SkyFixtures.step_until(sim, func() -> bool: return not sim.lit.is_empty())
	ok(sim.on_ground, "still running on the roof")
	sim.press()
	ok(sim.attached and sim.on_ground, "can hook on before leaving the roof")
	ge(SkyFixtures.step_until(sim, func() -> bool: return not sim.on_ground), 0, "runs off the edge into the swing")
	ok(sim.attached, "still attached in the air")
	var ap := sim.anchor_pos(sim.anchor)
	for i in 40:
		sim.step()
		le(sim.pos.distance_to(ap), sim.current_rope_len() + 0.01, "rope never stretches past its length")


func test_rope_length_is_clamped() -> void:
	var t := SkyFixtures.tuning()
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ok(SkyFixtures.swing_forward(sim), "swing started")
	ge(sim.rope_len, float(t["rope_min"]), "rope not shorter than the minimum")
	le(sim.rope_len, float(t["rope_max"]), "rope not longer than the maximum")


func test_fast_drop_cuts_rope_and_dives() -> void:
	var t := SkyFixtures.tuning()
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	sim.fast_drop()
	eq(SkyFixtures.count_events(sim, "fastdrop"), 0, "fast-drop does nothing on a rooftop")
	ok(SkyFixtures.swing_forward(sim), "swing started")
	var vx := sim.vel.x
	sim.fast_drop()
	no(sim.attached, "rope released")
	ge(sim.vel.y, float(t["fast_drop_speed"]), "diving at fast-drop speed")
	near(sim.vel.x, vx * float(t["fast_drop_keep_x"]), 0.01, "forward speed is cut")
	eq(sim.perfect_releases, 0, "a fast-drop is never a perfect release")
