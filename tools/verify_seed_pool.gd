extends SceneTree
## Full fairness sweep: checks every gap a player can ever meet, in every pooled
## city and both neighbourhoods, and writes docs/seed_pool_report.txt.
##
##   godot --headless --path . --script res://tools/verify_seed_pool.gd
##
## A gap passes when, for every phase of its moving parts, some natural grab
## timing leaves a release window of at least Autopilot.MIN_WINDOW_TICKS, a
## perfect landing is possible and any delivery ring can be flown through.
## Exit status is non-zero if any gap fails. Takes several minutes.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	GameData.load_all()
	var t := GameData.tuning
	var pool := int(t["seed_pool"])
	var lines: PackedStringArray = []
	var bad := 0
	var total := 0
	var worst_overall := 9999
	var histogram := {}
	var started := Time.get_ticks_msec()
	for hood in ["hood_dusk", "hood_neon"]:
		for seed_value in range(1, pool + 1):
			var world := GameData.make_world(seed_value, hood, false)
			var worst := 9999
			var failures: PackedStringArray = []
			for i in world.distinct_count():
				var c := Autopilot.check_gap(t, world, i)
				total += 1
				worst = mini(worst, int(c["worst_window"]))
				var bucket := mini(int(c["worst_window"]) / 5 * 5, 45)
				histogram[bucket] = int(histogram.get(bucket, 0)) + 1
				if not (bool(c["ok"]) and bool(c["perfect"]) and bool(c["ring"])):
					bad += 1
					failures.append("gap %d [%s] window %d perfect %s ring %s" % [i, world.get_segment(i)["chunk"], c["worst_window"], c["perfect"], c["ring"]])
			worst_overall = mini(worst_overall, worst)
			var line := "%-10s seed %2d: %3d gaps, tightest window %2d ticks, %s" % [hood, seed_value, world.distinct_count(), worst, "OK" if failures.is_empty() else "FAIL: " + "; ".join(failures)]
			lines.append(line)
			print(line)
	# the tutorial segments are the same for every seed: check them once
	var tut_world := GameData.make_world(1, "hood_dusk", true)
	for i in tut_world.tutorial_count():
		var c := Autopilot.check_gap(t, tut_world, i)
		total += 1
		if not (bool(c["ok"]) and bool(c["perfect"]) and bool(c["ring"])):
			bad += 1
		lines.append("tutorial gap %d: window %d ticks, perfect %s, ring %s" % [i, c["worst_window"], c["perfect"], c["ring"]])
	var secs := float(Time.get_ticks_msec() - started) / 1000.0
	var summary := "SEED POOL: %d gaps checked across %d cities, %d failed, tightest release window %d ticks (%.0f ms), %.0f s" % [total, pool * 2, bad, worst_overall, worst_overall * 1000.0 / 60.0, secs]
	var hist: PackedStringArray = []
	var keys := histogram.keys()
	keys.sort()
	for k in keys:
		hist.append("  %2d-%2d%s ticks: %d gaps" % [k, k + 4, "+" if k == 45 else "", histogram[k]])
	var report := "Skyhook Express - seed pool fairness sweep\nGodot %s, %s\nMinimum accepted window: %d ticks (%.0f ms)\n\n%s\n\nWorst-phase release window per gap:\n%s\n\n%s\n" % [
		Engine.get_version_info()["string"], Time.get_datetime_string_from_system(true), Autopilot.MIN_WINDOW_TICKS, Autopilot.MIN_WINDOW_TICKS * 1000.0 / 60.0,
		summary, "\n".join(hist), "\n".join(lines)]
	var f := FileAccess.open("res://docs/seed_pool_report.txt", FileAccess.WRITE)
	f.store_string(report)
	f.close()
	print(summary)
	quit(1 if bad > 0 else 0)
