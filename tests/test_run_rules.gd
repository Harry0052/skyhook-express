extends TestCase
## CourierState, ScoreCombo, DeliveryPickup and failure rules (blueprint tests T04-T05)
## plus determinism, frame-rate independence and randomised stress.


func test_t04_falling_triggers_exactly_one_game_over() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.dead), 0, "running off the roof without grappling ends the run")
	eq(sim.game_overs, 1, "one game over")
	eq(sim.death_reason, "street", "the reason is recorded for the result screen")
	eq(SkyFixtures.count_events(sim, "die"), 1, "one die event")
	var score := sim.score
	var tick := sim.tick
	for i in 300:  # keep stepping and mashing every input after death
		sim.press()
		sim.step()
		sim.release()
		sim.fast_drop()
	eq(sim.game_overs, 1, "still exactly one game over")
	eq(SkyFixtures.count_events(sim, "die"), 1, "no extra die events")
	eq(sim.score, score, "score is frozen after death")
	eq(sim.tick, tick, "a dead run does not advance")
	no(sim.attached, "nothing is attached after death")
	no(sim.held, "input is cleared after death")


func test_t05_retry_resets_rope_and_combo() -> void:
	var save := Progress.DEFAULTS.duplicate(true)
	var first := RunSession.start_new(save)
	# earn a chain and die while attached to a rope
	first.sim.pruning = false
	SkyFixtures.autopilot_run(first.sim, 4)
	gt(first.sim.landings, 0, "made some landings")
	first.sim.chain = 4
	first.sim.carried = 2
	SkyFixtures.step_until(first.sim, func() -> bool: return not first.sim.on_ground and not first.sim.lit.is_empty())
	first.sim.press()
	ok(first.sim.attached, "attached before the crash")
	first.sim._die("street")
	var second := first.retry(save)
	ne(second.run_id, first.run_id, "retry starts a new run id")
	no(second.sim.attached, "no rope after retry")
	eq(second.sim.rope_len, 0.0, "rope length reset")
	ok(second.sim.anchor.is_empty(), "no anchor reference kept")
	eq(second.sim.chain, 0, "combo chain reset")
	eq(second.sim.best_chain, 0, "best chain of the new run reset")
	eq(second.sim.carried, 0, "no parcels carried over")
	eq(second.sim.score, 0, "score reset")
	no(second.sim.held, "input not held")
	no(second.sim.dead, "courier is alive")
	ok(second.sim.on_ground, "courier starts on a rooftop")
	eq(second.sim.game_overs, 0, "game-over counter reset")
	ok(first.is_finished(), "the old run was banked before the retry")


func test_perfect_landing_builds_chain_and_sloppy_landing_breaks_it() -> void:
	var world := GameData.make_world(2, "hood_dusk", false)
	var sim := SkySim.new(SkyFixtures.tuning(), world, 0)
	sim.pruning = false
	var bot := Autopilot.new(sim, 4)
	var best_chain_seen := 0
	for i in 6000:
		if sim.dead or sim.perfect_landings >= 3:
			break
		bot.act()
		sim.step()
		best_chain_seen = maxi(best_chain_seen, sim.chain)
	no(sim.dead, "auto-player alive")
	ge(sim.perfect_landings, 3, "auto-player hit perfect pads")
	ge(best_chain_seen, 1, "perfect landings raise the chain")
	gt(SkyFixtures.count_events(sim, "perfect_land"), 0, "perfect_land events emitted")
	# force a sloppy landing: land back on the roof we started from
	sim.chain = 5
	var here := sim.roof_i
	sim._land(here, true)
	eq(sim.chain, 0, "a landing that is not on the pad of a new roof resets the chain")


func test_chain_tiers_and_multiplier() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	var expect := {0: 1, 2: 1, 3: 2, 4: 2, 5: 3, 9: 3, 10: 5, 25: 5}
	for chain in expect:
		sim.chain = chain
		eq(sim.mult(), expect[chain], "multiplier at chain %d" % chain)
	sim.chain = 2
	sim._bump_chain()
	eq(sim.chain_tier(), 1, "tier 1 at 3 perfect moves")
	eq(SkyFixtures.count_events(sim, "tier"), 1, "tier-up event fires once")
	sim._bump_chain()
	eq(SkyFixtures.count_events(sim, "tier"), 1, "no tier event at 4")
	sim._bump_chain()
	eq(sim.chain_tier(), 2, "tier 2 at 5")
	sim.chain = 9
	sim._bump_chain()
	eq(sim.chain_tier(), 3, "tier 3 at 10")
	eq(sim.best_chain, 10, "best chain tracked")


func test_perfect_release_requires_the_sweet_cue() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ok(SkyFixtures.swing_forward(sim), "swing started")
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.sweet, 120), 0, "the swing reaches a sweet release point")
	var pred := sim.predict_release()
	ok(bool(pred["perfect"]), "sweet means the predicted landing is on the pad")
	sim.release()
	eq(sim.perfect_releases, 1, "releasing on the cue is a perfect release")
	eq(SkyFixtures.count_events(sim, "perfect_release"), 1, "perfect_release event (drives slow-mo + zip)")
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.on_ground), 0, "lands")
	eq(sim.roof_i, 1, "on the next roof")
	eq(sim.perfect_landings, 1, "and the prediction was right: a perfect landing")
	eq(sim.chain, 1, "chain is 1")
	# a release well before the cue is an ordinary release
	var early := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	SkyFixtures.swing_forward(early)
	no(early.sweet, "not sweet at the start of the forward swing")
	early.release()
	eq(early.perfect_releases, 0, "an off-cue release is not perfect")


func test_parcel_pickup_and_ring_delivery_award_once() -> void:
	var world := SkyFixtures.flat_world(232.0, 0.0, {"parcel": "roof", "ring": "mid"})
	var sim := SkySim.new(SkyFixtures.tuning(), world, 0)
	sim.pruning = false
	var bot := Autopilot.new(sim, 4)
	# the auto-player aims for the pad, not the ring, so steer the release with the ring prediction
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.carried == 1, 400), 0, "running through the parcel picks it up")
	eq(SkyFixtures.count_events(sim, "pickup"), 1, "one pickup event")
	SkyFixtures.step_until(sim, func() -> bool: return not sim.on_ground and not sim.lit.is_empty())
	sim.press()
	var found := SkyFixtures.step_until(sim, func() -> bool:
		if not sim.attached or sim.on_ground or sim.vel.x <= 0.0:
			return false
		var pred := sim.predict_release(170, true)
		return bool(pred["ring"]) and str(pred["result"]) == "land" and int(pred["roof"]) == 1, 200)
	ge(found, 0, "a release exists that flies through the ring and lands")
	var score_before := sim.score
	sim.release()
	ge(SkyFixtures.step_until(sim, func() -> bool: return sim.on_ground), 0, "landed")
	eq(sim.deliveries, 1, "parcel delivered through the ring")
	eq(sim.carried, 0, "bag is empty again")
	eq(SkyFixtures.count_events(sim, "deliver"), 1, "one deliver event")
	ge(float(sim.score - score_before), float(sim.t["score"]["delivery"]), "delivery bonus paid")
	ok(sim.is_ring_used(0, 0), "ring marked used")
	ok(sim.is_parcel_taken(0, 0), "parcel marked taken")
	# flying back through the same ring plane cannot pay again
	var prev := sim.pos
	sim.carried = 1
	sim.pos = (world.get_segment(0)["rings"][0]["pos"] as Vector2) + Vector2(5, 0)
	sim._collect(prev - Vector2(400, 0))
	eq(sim.deliveries, 1, "a used ring never pays twice")
	bot.act()
	gt(float(sim.chain), 0.0, "a delivery counts as a perfect move")


func test_bag_capacity_is_respected() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world(232.0, 0.0, {"parcel": "roof"}), 280.0)
	sim.carried = int(sim.t["carry_max"])
	SkyFixtures.step_until(sim, func() -> bool: return not sim.on_ground, 300)
	eq(sim.carried, int(sim.t["carry_max"]), "a full bag leaves the parcel where it is")
	no(sim.is_parcel_taken(0, 0), "parcel not consumed")


func test_hazards_end_the_run_with_a_reason() -> void:
	for kind in ["billboard", "drone"]:
		var world := SkyFixtures.flat_world(232.0, 0.0, {"hazard": kind})
		var sim := SkyFixtures.sim_near_edge(world)
		var h: Dictionary = world.get_segment(0)["hazards"][0]
		var target: Vector2 = (h["rect"] as Rect2).get_center() if kind == "billboard" else sim.hazard_pos(h, sim.time + SkySim.DT)
		sim.on_ground = false
		sim.pos = target - Vector2(6, 0)
		sim.vel = Vector2(200, 0)
		sim.step()
		ok(sim.dead, "%s kills on contact" % kind)
		eq(sim.death_reason, kind, "reason is %s" % kind)
		eq(sim.game_overs, 1, "one game over from %s" % kind)


func test_ledge_assist_and_wall_bounce() -> void:
	var t := SkyFixtures.tuning()
	var world := SkyFixtures.flat_world()
	var wall_x := float(world.get_segment(1)["x0"])
	var roof_y := float(world.get_segment(1)["y"])
	# just below the lip: forgiving ledge grab (lands, but never as a perfect)
	var sim := SkyFixtures.sim_near_edge(world)
	sim.on_ground = false
	sim.pos = Vector2(wall_x - float(t["body_radius"]) - 3.0, roof_y - float(t["feet_offset"]) + 12.0)
	sim.vel = Vector2(300, 0)
	sim.chain = 3
	sim.step()
	ok(sim.on_ground and sim.roof_i == 1, "a near miss pulls up onto the roof")
	eq(sim.chain, 0, "but a ledge grab breaks the chain")
	eq(SkyFixtures.count_events(sim, "ledge"), 1, "ledge event")
	# well below the lip: bounce off the wall, no tunnelling
	var low := SkyFixtures.sim_near_edge(world)
	low.on_ground = false
	low.pos = Vector2(wall_x - float(t["body_radius"]) - 3.0, roof_y + 120.0)
	low.vel = Vector2(900, 0)
	low.step()
	no(low.on_ground, "no landing against the wall")
	le(low.pos.x, wall_x - float(t["body_radius"]) + 0.01, "courier is kept outside the building")
	lt(low.vel.x, 0.0, "and bounces back")
	eq(SkyFixtures.count_events(low, "bonk"), 1, "bonk event")
	ge(SkyFixtures.step_until(low, func() -> bool: return low.dead), 0, "then falls to the street")
	eq(low.game_overs, 1, "exactly one game over")


## Regression: diving onto the very lip of a roof used to sink the courier
## through the corner of the building (found by the random-input stress test).
func test_coming_down_on_a_roof_corner_never_sinks_into_the_building() -> void:
	var t := SkyFixtures.tuning()
	var r := float(t["body_radius"])
	var world := SkyFixtures.flat_world()
	var seg := world.get_segment(1)
	var top := float(seg["y"])
	var landed := 0
	var missed := 0
	for edge in ["left", "right"]:
		var edge_x := float(seg["x0"]) if edge == "left" else float(seg["x1"])
		var outward := -1.0 if edge == "left" else 1.0
		for step_i in 29:
			var out_by := -6.0 + float(step_i)  # centre from 6 px inside the edge to 22 px outside it
			for speed in [Vector2(0, 300), Vector2(110, 950), Vector2(-110, 950), Vector2(40, 1400)]:
				var sim := SkyFixtures.sim_near_edge(world)
				sim.on_ground = false
				sim.pos = Vector2(edge_x + outward * out_by, top - float(t["feet_offset"]) - 60.0)
				sim.vel = speed
				var ticks := SkyFixtures.step_until(sim, func() -> bool: return sim.on_ground or sim.dead or _inside_a_building(sim), 400)
				var label := "%s corner, centre %.0f px out, velocity %s" % [edge, out_by, speed]
				ge(ticks, 0, "%s: comes to rest" % label)
				no(_inside_a_building(sim), "%s: never inside the building" % label)
				if sim.on_ground:
					landed += 1
					eq(sim.roof_i, 1, "%s: stands on that roof" % label)
				else:
					missed += 1
					eq(sim.death_reason, "street", "%s: a clean miss falls to the street" % label)
	gt(float(landed), 40.0, "lip landings are forgiven (%d)" % landed)
	gt(float(missed), 40.0, "clear misses still fall (%d)" % missed)


func test_missed_roof_is_recoverable_with_a_grapple() -> void:
	var world := SkyFixtures.flat_world()
	var sim := SkyFixtures.sim_near_edge(world)
	# fall short on purpose: let go immediately after attaching
	SkyFixtures.step_until(sim, func() -> bool: return not sim.on_ground and not sim.lit.is_empty())
	sim.press()
	for i in 6:
		sim.step()
	sim.release()
	for i in 4:
		sim.step()
	no(sim.on_ground, "falling in the gap")
	ok(not sim.lit.is_empty(), "the anchor is still in range while falling")
	sim.press()
	ok(sim.attached, "re-grab during the fall")
	var bot := Autopilot.new(sim, 0)
	SkyFixtures.step_until(sim, func() -> bool:
		bot.act()
		return sim.dead or (sim.on_ground and sim.roof_i == 1), 600)
	no(sim.dead, "the second swing saves the run")
	eq(sim.roof_i, 1, "made it across")


func test_distance_score_cannot_rise_by_hanging_on_a_rope() -> void:
	var sim := SkyFixtures.sim_near_edge(SkyFixtures.flat_world())
	ok(SkyFixtures.swing_forward(sim), "swing started")
	for i in 240:
		sim.step()  # let the pendulum reach its furthest point at least once
	var score := sim.score
	var meters := sim.meters
	for i in 1200:  # then dangle for 20 more seconds
		sim.step()
		if sim.dead or sim.on_ground:
			break
	if not sim.dead and not sim.on_ground:
		le(float(sim.meters - meters), 2.0, "hanging does not farm distance")
		le(float(sim.score - score), 2.0, "hanging does not farm score")
	else:
		ok(true, "the pendulum ended by itself (landed or fell)")


func test_same_seed_and_inputs_give_identical_runs() -> void:
	var results: Array[Dictionary] = []
	for attempt in 2:
		var world := GameData.make_world(11, "hood_dusk", false)
		var sim := SkySim.new(SkyFixtures.tuning(), world, 0)
		var bot := Autopilot.new(sim, 4)
		for i in 3000:
			if sim.dead:
				break
			bot.act()
			sim.step()
		var snap := sim.snapshot()
		snap.erase("anchor")
		snap.erase("lit")
		results.append(snap)
	eq(JSON.stringify(results[0]), JSON.stringify(results[1]), "replaying a seed reproduces the run exactly")
	gt(float(results[0]["score"]), 100.0, "the run made real progress")
	var other := SkySim.new(SkyFixtures.tuning(), GameData.make_world(12, "hood_dusk", false), 0)
	var other_bot := Autopilot.new(other, 4)
	for i in 3000:
		if other.dead:
			break
		other_bot.act()
		other.step()
	ne(other.score, int(results[0]["score"]), "a different seed is a different city")


func test_frame_rate_independence_30_vs_60_fps() -> void:
	var ticks := {}
	for fps in [30, 60, 120, 47]:
		var clock := SimClock.new()
		var total := 0
		for frame in int(10.0 * fps):  # ten seconds of frames
			total += clock.advance(1.0 / float(fps))
		ticks[fps] = total
	for fps in ticks:
		near(float(ticks[fps]), 600.0, 2.0, "%d fps runs the same number of simulation ticks in 10 s" % fps)
	var clock := SimClock.new()
	eq(clock.advance(3.0), SimClock.MAX_STEPS_PER_FRAME, "a long hitch is capped (no spiral of death)")
	eq(clock.advance(0.0), 0, "and the backlog is dropped")
	var slow := SimClock.new()
	var slow_total := 0
	for frame in 600:
		slow_total += slow.advance(1.0 / 60.0, 0.3)
	near(float(slow_total), 180.0, 2.0, "tutorial slow-motion scales simulated time")


func test_random_input_stress_keeps_every_invariant() -> void:
	var t := SkyFixtures.tuning()
	var rng := RandomNumberGenerator.new()
	var total_ticks := 0
	var deaths := 0
	var runs := 0
	var deepest := 0
	var seed_value := 0
	while total_ticks < 40000 and runs < 400:
		seed_value += 1
		runs += 1
		rng.seed = seed_value * 7919
		var world := GameData.make_world(1 + seed_value % 48, "hood_dusk" if seed_value % 2 == 0 else "hood_neon", seed_value % 5 == 0)
		var sim := SkySim.new(t, world, 0)
		var bot := Autopilot.new(sim, rng.randi_range(0, 10))
		var chaos_levels: Array[float] = [0.004, 0.02, 0.1, 0.5]
		var chaos: float = chaos_levels[seed_value % 4]  # share of ticks with random input
		var last_score := 0
		for i in 4200:  # up to 70 s per run, so lightly disturbed runs reach the late-game content
			if sim.dead:
				break
			var roll := rng.randf()
			if roll >= chaos:
				bot.act()
			elif roll < chaos * 0.45:
				sim.press()
			elif roll < chaos * 0.9:
				sim.release()
			else:
				sim.fast_drop()
			sim.step()
			total_ticks += 1
			if not (is_finite(sim.pos.x) and is_finite(sim.pos.y) and is_finite(sim.vel.x) and is_finite(sim.vel.y)):
				fail("seed %d tick %d: non-finite state" % [seed_value, i])
				break
			if sim.vel.length() > float(t["max_speed"]) + float(t["fast_drop_speed"]):
				fail("seed %d tick %d: speed spike %s" % [seed_value, i, sim.vel.length()])
				break
			if sim.score < last_score:
				fail("seed %d tick %d: score went down" % [seed_value, i])
				break
			last_score = sim.score
			if sim.attached and not sim.on_ground and sim.pos.distance_to(sim.anchor_pos(sim.anchor)) > sim.current_rope_len() + 0.05:
				fail("seed %d tick %d: rope overstretched by %.2f px (%s anchor)" % [seed_value, i, sim.pos.distance_to(sim.anchor_pos(sim.anchor)) - sim.current_rope_len(), sim.anchor["type"]])
				break
			if _inside_a_building(sim):
				fail("seed %d tick %d: courier tunnelled into a building at %s" % [seed_value, i, sim.pos])
				break
			if sim.chain < 0 or sim.carried < 0 or sim.carried > int(t["carry_max"]):
				fail("seed %d tick %d: counters out of range" % [seed_value, i])
				break
		deepest = maxi(deepest, sim.roof_i)
		if sim.dead:
			deaths += 1
			if sim.game_overs != 1 or sim.attached or sim.death_reason.is_empty():
				fail("seed %d: bad death state" % seed_value)
		if sim.events.size() > SkySim.MAX_EVENTS:
			fail("seed %d: event queue grew past its cap" % seed_value)
		if world.window_size() > 12:
			fail("seed %d: world window grew to %d" % [seed_value, world.window_size()])
	ge(float(total_ticks), 40000.0, "stress simulated %d ticks over %d runs" % [total_ticks, runs])
	gt(float(deaths), 5.0, "random play dies often enough to exercise failure paths (%d deaths)" % deaths)
	gt(float(deepest), 20.0, "and some runs get deep into the city (deepest roof %d)" % deepest)


func _inside_a_building(sim: SkySim) -> bool:
	var r := float(sim.t["body_radius"])
	var feet := sim.pos.y + float(sim.t["feet_offset"])
	for j in range(maxi(sim.gen.first_index(), sim.roof_i - 1), sim.roof_i + 4):
		var seg := sim.gen.get_segment(j)
		if sim.pos.x > float(seg["x0"]) + r + 0.5 and sim.pos.x < float(seg["x1"]) - r - 0.5 and feet > float(seg["y"]) + 2.0:
			return true
	return false
