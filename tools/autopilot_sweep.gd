extends SceneTree
## Plays every pooled city with the reference auto-player and reports deaths.
##   godot --headless --path . --script res://tools/autopilot_sweep.gd -- --roofs=130


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	GameData.load_all()
	var roofs := 130
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--roofs="):
			roofs = int(a.trim_prefix("--roofs="))
	var t := GameData.tuning
	var deaths: Array[String] = []
	var t0 := Time.get_ticks_msec()
	for hood in ["hood_dusk", "hood_neon"]:
		for seed_value in range(1, int(t["seed_pool"]) + 1):
			var world := GameData.make_world(seed_value, hood, false)
			var sim := SkySim.new(t, world, 0)
			var bot := Autopilot.new(sim, 4)
			for i in 60000:
				if sim.dead or (sim.on_ground and sim.roof_i >= roofs):
					break
				bot.act()
				sim.step()
			if sim.dead:
				var seg := world.get_segment(sim.roof_i)
				var haz := "-" if (seg["hazards"] as Array).is_empty() else str(seg["hazards"][0]["kind"])
				deaths.append("%s seed %2d: died (%s) after roof %3d  [%s anchor, hazard %s, gap %d, speed %d]" % [hood, seed_value, sim.death_reason, sim.roof_i, seg["anchors"][0]["type"], haz, int(seg["gap"]), int(seg["speed"])])
	for d in deaths:
		print(d)
	print("auto-player sweep: %d cities x %d roofs, %d deaths, %d ms" % [int(t["seed_pool"]) * 2, roofs, deaths.size(), Time.get_ticks_msec() - t0])
	quit(1 if not deaths.is_empty() else 0)
