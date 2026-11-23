extends SceneTree
## Prints how comfortable each generated gap is to cross (release-window sizes).
##   godot --headless --path . --script res://tools/gap_report.gd -- --seed=1 --roofs=40 --tutorial


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var seed_value := 1
	var roofs := 40
	var tut := false
	var hood := "hood_dusk"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_value = int(a.trim_prefix("--seed="))
		elif a.begins_with("--roofs="):
			roofs = int(a.trim_prefix("--roofs="))
		elif a.begins_with("--hood="):
			hood = a.trim_prefix("--hood=")
		elif a == "--tutorial":
			tut = true
	GameData.load_all()
	var gen := GameData.make_world(seed_value, hood, tut)
	print("seed %d hood %s tutorial %s" % [seed_value, hood, tut])
	print(" i chunk        anchor  haz        gap  dy   speed | window per delay 0/4/8/13 (phase 0) | worst over phases | perfect ring")
	var t0 := Time.get_ticks_msec()
	for i in roofs:
		var seg := gen.get_segment(i)
		var nxt := gen.get_segment(i + 1)
		var wins: Array[String] = []
		for delay in [0, 4, 8, 13]:
			var m := Autopilot.measure_gap(GameData.tuning, gen, i, 0.37, delay)
			wins.append("%2d%s" % [m["window"], "" if m["attached"] else "!"])
		var c := Autopilot.check_gap(GameData.tuning, gen, i, 4)
		var haz := "-" if (seg["hazards"] as Array).is_empty() else str(seg["hazards"][0]["kind"])
		print("%2d %-12s %-6s %-9s %4d %4d %5d | %s | %3d %s | %s %s" % [i, seg["chunk"], seg["anchors"][0]["type"], haz, int(seg["gap"]),
			int(float(nxt["roof"]["y"]) - float(seg["roof"]["y"])), int(seg["speed"]), " ".join(wins), c["worst_window"], "ok " if c["ok"] else "BAD",
			"P" if c["perfect"] else ".", ("R" if c["ring"] else ".") if not (seg["rings"] as Array).is_empty() else " "])
	print("took %d ms" % (Time.get_ticks_msec() - t0))
	quit(0)
