extends TestCase
## Progression, banking and wardrobe rules (blueprint test T06) - rewards are
## granted exactly once and everything survives an app restart.


func _fresh() -> Dictionary:
	return Progress.DEFAULTS.duplicate(true)


func test_t06_best_score_survives_restart() -> void:
	var path := temp_path("best")
	var store := SaveStore.new(path, Progress.DEFAULTS, Progress.SAVE_VERSION)
	store.sanitize_fn = Progress.sanitize
	eq(store.load_data(), SaveStore.STATUS_NEW, "first launch starts from defaults")
	var run := RunSession.start_new(store.data)
	run.sim.score = 1234
	run.sim.meters = 321
	run.sim.best_chain = 7
	run.sim.deliveries = 3
	var result := run.finish(store.data)
	ok(bool(result["banked"]) and bool(result["new_best"]), "run banked as a new best")
	ok(store.save_data(), "save written")
	# "restart the app": a brand new store object reading the same file
	var reloaded := SaveStore.new(path, Progress.DEFAULTS, Progress.SAVE_VERSION)
	reloaded.sanitize_fn = Progress.sanitize
	eq(reloaded.load_data(), SaveStore.STATUS_OK, "save file loads cleanly after restart")
	eq(int(reloaded.data["best_score"]), 1234, "best score survived the restart")
	eq(int(reloaded.data["best_distance"]), 321, "best distance survived")
	eq(int(reloaded.data["best_chain"]), 7, "best chain survived")
	eq(int(reloaded.data["stamps"]), 3, "banked stamps survived")
	eq(int(reloaded.data["total_runs"]), 1, "run count survived")
	no(bool(reloaded.data["session"]["active"]), "the finished run is not offered for resume")
	# a worse run later must not lower the best
	var second := RunSession.start_new(reloaded.data)
	second.sim.score = 50
	var r2 := second.finish(reloaded.data)
	no(bool(r2["new_best"]), "a lower score is not a new best")
	eq(int(reloaded.data["best_score"]), 1234, "best score is kept")
	store.delete_files()


func test_a_run_is_banked_exactly_once() -> void:
	var d := _fresh()
	var run := RunSession.start_new(d)
	run.sim.deliveries = 4
	run.sim.score = 300
	var first := run.finish(d)
	eq(int(first["stamps"]), 4, "four deliveries pay four stamps")
	eq(int(d["stamps"]), 4, "wallet credited")
	var again := run.finish(d)
	eq(int(d["stamps"]), 4, "finishing the same run again pays nothing more")
	eq(int(again["stamps"]), 4, "the same result is reported back")
	# even a direct second bank with the same run id is refused
	var forced := Progress.bank_run(d, run.summary())
	no(bool(forced["banked"]), "duplicate bank refused by run id")
	eq(int(d["stamps"]), 4, "wallet unchanged")
	eq(int(d["total_runs"]), 1, "one run counted")
	eq(int(d["total_deliveries"]), 4, "deliveries counted once")


func test_interrupted_run_can_resume_from_its_checkpoint() -> void:
	var d := _fresh()
	var run := RunSession.start_new(d)
	SkyFixtures.autopilot_run(run.sim, 6)
	no(run.sim.dead, "reached roof 6")
	run.sim.deliveries = 2
	run.sim.carried = 1
	run.checkpoint(d)
	ok(Progress.has_resumable_session(d), "a mid-run save can be resumed")
	var saved_score := run.sim.score
	var saved_roof := run.sim.roof_i
	var saved_meters := run.sim.meters
	# app killed here; later:
	var back := RunSession.resume(d)
	ok(back.resumed, "resumed session")
	eq(back.run_id, run.run_id, "same run id (so it can only be banked once)")
	eq(back.sim.roof_i, saved_roof, "back on the checkpoint roof")
	eq(back.sim.score, saved_score, "score restored")
	eq(back.sim.deliveries, 2, "deliveries restored")
	eq(back.sim.carried, 1, "carried parcels restored")
	eq(back.sim.perfect_landings, run.sim.perfect_landings, "perfect-landing count restored (shown on the result screen)")
	near(float(back.sim.meters), float(saved_meters), 8.0, "distance restored (to the start of the roof)")
	ok(back.sim.on_ground and not back.sim.dead, "courier is standing on the roof")
	# the resumed city is the same city: the same roof geometry
	near(float(back.world.get_segment(saved_roof)["x0"]), float(run.world.get_segment(saved_roof)["x0"]), 0.001, "same seed, same roofs")
	SkyFixtures.autopilot_run(back.sim, saved_roof + 3)
	no(back.sim.dead, "play continues normally after resuming")
	back.sim._die("street")
	back.finish(d)
	eq(int(d["stamps"]), back.sim.deliveries, "stamps banked once for the whole interrupted + resumed run")
	no(Progress.has_resumable_session(d), "nothing left to resume")


func test_starting_a_new_run_banks_an_abandoned_one_once() -> void:
	var d := _fresh()
	var run := RunSession.start_new(d)
	SkyFixtures.autopilot_run(run.sim, 3)
	run.sim.deliveries = 2
	run.sim.score = 500
	run.checkpoint(d)
	var next_run := RunSession.start_new(d)  # player picked "New run" instead of resuming
	eq(int(d["stamps"]), 2, "the abandoned run's stamps were banked")
	eq(int(d["best_score"]), 500, "and its score counted")
	gt(float(next_run.run_id), float(run.run_id), "new run id")
	var late := run.finish(d)  # the stale session object finishing later changes nothing
	eq(int(d["stamps"]), 2, "no double payment from the stale session")
	no(bool(late["banked"]), "stale bank refused")


func test_wardrobe_purchase_rules() -> void:
	var d := _fresh()
	eq(Progress.purchase(d, "outfit_night"), "poor", "cannot buy without stamps")
	no(Progress.owns(d, "outfit_night"), "still locked")
	eq(int(d["stamps"]), 0, "stamps untouched (never negative)")
	no(Progress.equip(d, "outfit_night"), "cannot equip a locked item")
	d["stamps"] = 9
	eq(str(Progress.affordable_item(d).get("id", "")), "grapple_comet", "the cheapest affordable unlock is suggested")
	eq(Progress.purchase(d, "outfit_night"), "ok", "purchase succeeds")
	eq(int(d["stamps"]), 1, "cost deducted")
	ok(Progress.owns(d, "outfit_night"), "unlocked")
	eq(Progress.purchase(d, "outfit_night"), "owned", "second purchase is refused")
	eq(int(d["stamps"]), 1, "and costs nothing")
	ok(Progress.equip(d, "outfit_night"), "can equip what is owned")
	eq(str(d["equipped"]["outfit"]), "outfit_night", "equipped")
	eq(Progress.purchase(d, "no_such_item"), "unknown", "unknown ids are rejected")
	ok(Progress.equip(d, "outfit_classic"), "the free default can always be equipped")


func test_every_catalog_item_is_reachable() -> void:
	GameData.ensure_loaded()
	var ids := {}
	var total_cost := 0
	for slot in Progress.SLOT_LISTS:
		var items := Progress.items_in(slot)
		ge(float(items.size()), 2.0, "%s has at least two options" % slot)
		var free := 0
		for item in items:
			no(ids.has(item["id"]), "unique id %s" % item["id"])
			ids[item["id"]] = true
			eq(Progress.slot_of(str(item["id"])), slot, "%s belongs to %s" % [item["id"], slot])
			no(str(item["name"]).is_empty(), "%s has a display name" % item["id"])
			if int(item["cost"]) == 0:
				free += 1
				ok(Progress.FREE_IDS.has(str(item["id"])), "free item %s is a default" % item["id"])
			total_cost += int(item["cost"])
		eq(free, 1, "%s has exactly one free default" % slot)
	# buying everything with exactly the total cost leaves zero stamps
	var d := _fresh()
	d["stamps"] = total_cost
	for id in ids:
		if not Progress.owns(d, str(id)):
			eq(Progress.purchase(d, str(id)), "ok", "bought %s" % id)
	eq(int(d["stamps"]), 0, "all launch content is purchasable with earned stamps only")
	ok(Progress.affordable_item(d).is_empty(), "nothing left to buy")
	ok((GameData.chunks["neighborhoods"] as Dictionary).has("hood_neon"), "the unlockable neighbourhood has authored content")


func test_sanitize_repairs_bad_save_data() -> void:
	var d := _fresh()
	d["stamps"] = -50
	d["best_score"] = -1
	d["equipped"]["outfit"] = "outfit_night"       # not owned
	d["equipped"]["grapple"] = "does_not_exist"
	d["equipped"]["hood"] = "outfit_classic"        # wrong slot
	d["unlocked_content_ids"] = []
	d["session"]["active"] = true
	d["session"]["run_id"] = 3
	d["last_banked_run_id"] = 5
	d["next_run_id"] = 2
	Progress.sanitize(d)
	eq(int(d["stamps"]), 0, "negative currency clamped to zero")
	eq(int(d["best_score"]), 0, "negative best clamped")
	eq(str(d["equipped"]["outfit"]), "outfit_classic", "unowned outfit falls back to the default")
	eq(str(d["equipped"]["grapple"]), "grapple_standard", "unknown item falls back")
	eq(str(d["equipped"]["hood"]), "hood_dusk", "wrong-slot item falls back")
	for id in Progress.FREE_IDS:
		ok(Progress.owns(d, id), "default %s is always owned" % id)
	no(bool(d["session"]["active"]), "a session that was already banked cannot be resumed (no double reward)")
	gt(float(d["next_run_id"]), 5.0, "run ids keep increasing")


func test_run_seeds_come_from_the_verified_pool() -> void:
	var pool := int(SkyFixtures.tuning()["seed_pool"])
	var seen := {}
	for run_id in range(1, 400):
		var s := Progress.seed_for_run(run_id)
		ok(s >= 1 and s <= pool, "seed %d inside pool" % s)
		seen[s] = true
	eq(seen.size(), pool, "every pooled city gets used")
