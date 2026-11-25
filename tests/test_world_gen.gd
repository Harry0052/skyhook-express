extends TestCase
## RoofChunkSpawner: determinism, bounds, memory and - most importantly -
## proof that generated gaps can be crossed (no impossible procedural gaps).


func _signature(world: WorldGen, count: int) -> String:
	var parts: PackedStringArray = []
	for i in count:
		var seg := world.get_segment(i)
		var haz := "-" if (seg["hazards"] as Array).is_empty() else str(seg["hazards"][0]["kind"])
		parts.append("%.2f/%.2f/%.2f/%s/%s/%d/%d" % [float(seg["x0"]), float(seg["x1"]), float(seg["y"]), seg["anchors"][0]["type"], haz,
			(seg["parcels"] as Array).size(), (seg["rings"] as Array).size()])
	return "|".join(parts)


func test_same_seed_builds_the_same_city() -> void:
	var a := _signature(GameData.make_world(9, "hood_dusk", false), 90)
	var b := _signature(GameData.make_world(9, "hood_dusk", false), 90)
	eq(a, b, "same seed, same city")
	ne(a, _signature(GameData.make_world(10, "hood_dusk", false), 90), "different seed, different city")
	ne(a, _signature(GameData.make_world(9, "hood_neon", false), 90), "different neighbourhood, different city")


func test_geometry_stays_inside_design_limits() -> void:
	var t := SkyFixtures.tuning()
	for seed_value in [1, 17, 33]:
		for hood in ["hood_dusk", "hood_neon"]:
			var world := GameData.make_world(seed_value, hood, seed_value == 1)
			var prev_end := -INF
			for i in world.distinct_count() + 20:
				var seg := world.get_segment(i)
				var roof: Dictionary = seg["roof"]
				var nxt := world.get_segment(i + 1)
				gt(float(seg["x0"]), prev_end, "roofs are ordered left to right")
				prev_end = float(seg["x1"])
				ge(float(seg["x1"]) - float(seg["x0"]), 150.0, "roof %d is wide enough to land on" % i)
				ge(float(nxt["x0"]) - float(seg["x1"]), float(t["min_gap"]) - 0.01, "gap %d is at least the minimum" % i)
				ge(float(nxt["y"]), float(seg["y"]) - float(t["max_climb"]) - 0.01, "climb after roof %d is within reach" % i)
				ok(float(seg["y"]) >= WorldGen.Y_HIGHEST and float(seg["y"]) <= WorldGen.Y_LOWEST, "roof %d height in range" % i)
				ok(float(roof["pad0"]) >= float(seg["x0"]) and float(roof["pad1"]) <= float(seg["x1"]) and float(roof["pad1"]) - float(roof["pad0"]) >= 20.0, "pad of roof %d lies on the roof" % i)
				eq((seg["anchors"] as Array).size(), 1, "one anchor per gap")
				le(float(seg["speed"]), float(t["run_speed_max"]) + 0.01, "speed is capped")


func test_run_speed_ramps_then_caps() -> void:
	var t := SkyFixtures.tuning()
	var world := GameData.make_world(4, "hood_dusk", false)
	near(world.speed_for(0), float(t["run_speed_min"]), 0.01, "starts at the minimum speed")
	var last := 0.0
	for i in 200:
		ge(world.speed_for(i), last, "speed never drops")
		last = world.speed_for(i)
	near(world.speed_for(int(t["speed_ramp_roofs"])), float(t["run_speed_max"]), 0.01, "reaches the cap at the end of the ramp")
	near(world.speed_for(5000), float(t["run_speed_max"]), 0.01, "and stays there")


func test_late_game_layout_is_periodic() -> void:
	var t := SkyFixtures.tuning()
	var world := GameData.make_world(6, "hood_neon", false)
	var cap := int(t["speed_ramp_roofs"])
	var period := int(t["loop_period_roofs"])
	for n in period:
		var a := world.get_segment(cap + n)
		var b := world.get_segment(cap + n + period)
		var c := world.get_segment(cap + n + period * 3)
		for other in [b, c]:
			near(float(other["x1"]) - float(other["x0"]), float(a["x1"]) - float(a["x0"]), 0.001, "width repeats")
			near(float(other["gap"]), float(a["gap"]), 0.001, "gap repeats")
			eq(str(other["anchors"][0]["type"]), str(a["anchors"][0]["type"]), "anchor kind repeats")
			eq((other["hazards"] as Array).size(), (a["hazards"] as Array).size(), "hazards repeat")
	eq(world.distinct_count(), cap + period, "the verified set is finite")


func test_memory_stays_bounded_on_very_long_runs() -> void:
	var world := GameData.make_world(3, "hood_dusk", false)
	for i in 3000:
		world.get_segment(i + 4)
		world.prune(i - 2)
	le(float(world.window_size()), 10.0, "only a small window of roofs is kept (got %d)" % world.window_size())
	eq(world.first_index(), 2997, "old roofs were dropped")
	ge(world.generated_count(), 3004, "generation kept going")


func test_reach_table_is_monotonic() -> void:
	GameData.ensure_loaded()
	var reach := GameData.reach
	for kind in ["fixed", "boost"]:
		var table: Array = reach[kind]
		for s in table.size():
			for d in range(1, (table[s] as Array).size()):
				gt(float(table[s][d]), float(table[s][d - 1]), "%s: a lower landing roof is reachable from further away" % kind)
			if s > 0:
				for d in (table[s] as Array).size():
					gt(float(table[s][d]), float(table[s - 1][d]), "%s: faster runs reach further" % kind)
	for s in (reach["fixed"] as Array).size():
		for d in (reach["fixed"][s] as Array).size():
			gt(float(reach["boost"][s][d]), float(reach["fixed"][s][d]) + 40.0, "boost anchors fling further than fixed ones")


func test_authored_chunks_follow_the_content_rules() -> void:
	GameData.ensure_loaded()
	var chunks: Dictionary = GameData.chunks["chunks"]
	eq(chunks.size(), 3, "three authored skyline chunks")
	var kinds := {}
	var hazards := {}
	var rings := {}
	for id in chunks:
		var slots: Array = chunks[id]["slots"]
		eq(slots.size(), 8, "%s has eight rooftops" % id)
		var dy_sum := 0.0
		for slot in slots:
			dy_sum += float(slot["dy"])
			kinds[slot["anchor"]] = true
			hazards[slot["hazard"]] = true
			rings[slot["ring"]] = true
			ge(float(slot["dy"]), -float(SkyFixtures.tuning()["max_climb"]), "%s: climbs stay within swing reach" % id)
			# two independent moving parts in one gap proved unfair in the seed sweep
			no(str(slot["anchor"]) == "mover" and str(slot["hazard"]) == "drone", "%s: a moving anchor is never paired with a drone" % id)
			no(str(slot["hazard"]) == "billboard" and str(slot["ring"]) == "high", "%s: a billboard never blocks a high ring" % id)
		near(dy_sum, 0.0, 0.001, "%s: heights sum to zero so the skyline never drifts" % id)
	for kind in ["fixed", "mover", "boost"]:
		ok(kinds.has(kind), "anchor type '%s' is used" % kind)
	for hazard in ["billboard", "drone"]:
		ok(hazards.has(hazard), "hazard type '%s' is used" % hazard)
	for ring in ["low", "mid", "high"]:
		ok(rings.has(ring), "delivery ring position '%s' is used" % ring)


func test_every_gap_is_crossable_dusk_with_tutorial() -> void:
	_verify_city(1, "hood_dusk", true)


func test_every_gap_is_crossable_neon() -> void:
	_verify_city(2, "hood_neon", false)


func test_tutorial_gaps_are_roomy() -> void:
	var world := GameData.make_world(1, "hood_dusk", true)
	eq(world.tutorial_count(), 3, "three tutorial rooftops")
	for i in world.tutorial_count():
		var seg := world.get_segment(i)
		ok(bool(seg["tutorial"]), "segment %d is flagged as tutorial" % i)
		ok((seg["hazards"] as Array).is_empty(), "no hazards in the tutorial")
		eq(str(seg["anchors"][0]["type"]), "fixed", "only plain anchors in the tutorial")
		var check := Autopilot.check_gap(SkyFixtures.tuning(), world, i)
		ge(float(check["worst_window"]), 30.0, "tutorial gap %d has a release window of at least half a second" % i)
		ok(bool(check["perfect"]), "a perfect landing is possible in tutorial gap %d" % i)


func test_autoplayer_survives_a_long_real_run() -> void:
	var world := GameData.make_world(8, "hood_dusk", true)
	var sim := SkySim.new(SkyFixtures.tuning(), world, 0)
	var ticks := SkyFixtures.autopilot_run(sim, 140, 60000)
	no(sim.dead, "the reference player crosses 140 roofs without dying (died: %s at roof %d)" % [sim.death_reason, sim.roof_i])
	ge(float(sim.roof_i), 140.0, "reached roof 140 in %d ticks" % ticks)
	gt(float(sim.perfect_landings), 60.0, "and lands many perfects (%d)" % sim.perfect_landings)
	gt(float(sim.blocks_cleared), 15.0, "block bonuses were awarded")
	gt(float(sim.meters), 2500.0, "distance accumulated (%d m)" % sim.meters)


func _verify_city(seed_value: int, hood: String, with_tutorial: bool) -> void:
	var world := GameData.make_world(seed_value, hood, with_tutorial)
	var t := SkyFixtures.tuning()
	var bad: PackedStringArray = []
	var no_perfect: PackedStringArray = []
	var no_ring: PackedStringArray = []
	var worst := 9999
	var count := world.distinct_count()
	for i in count:
		var check := Autopilot.check_gap(t, world, i)
		worst = mini(worst, int(check["worst_window"]))
		if not bool(check["ok"]):
			bad.append("gap %d (%s): %s" % [i, world.get_segment(i)["chunk"], ", ".join(check["failures"])])
		if not bool(check["perfect"]):
			no_perfect.append(str(i))
		if not bool(check["ring"]):
			no_ring.append(str(i))
	ok(bad.is_empty(), "%s seed %d: every one of %d gaps has a comfortable release window. Failures: %s" % [hood, seed_value, count, "; ".join(bad)])
	ok(no_perfect.is_empty(), "%s seed %d: a perfect landing is possible in every gap. Missing in: %s" % [hood, seed_value, ", ".join(no_perfect)])
	ok(no_ring.is_empty(), "%s seed %d: every delivery ring can be flown through. Unreachable after roofs: %s" % [hood, seed_value, ", ".join(no_ring)])
	ge(float(worst), float(Autopilot.MIN_WINDOW_TICKS), "%s seed %d: tightest release window is %d ticks" % [hood, seed_value, worst])
