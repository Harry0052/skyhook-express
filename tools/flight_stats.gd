extends SceneTree
## Measures how high successful launches fly just after the release point, per
## anchor kind. Design aid used to place delivery rings on real flight paths.
##   godot --headless --path . --script res://tools/flight_stats.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	GameData.load_all()
	var t := GameData.tuning
	var plane_dx := 262.0
	var stats := {"fixed": {"all": [], "pad": []}, "mover": {"all": [], "pad": []}, "boost": {"all": [], "pad": []}}
	var flight: Array[float] = []
	for seed_value in [1, 2]:
		var gen := GameData.make_world(seed_value, "hood_dusk", false)
		for i in 56:
			var seg := gen.get_segment(i)
			var kind := str(seg["anchors"][0]["type"])
			var plane := float(seg["x1"]) + plane_dx
			for delay in [0, 4, 8]:
				var s := SkySim.new(t, gen, i)
				s.pruning = false
				s.pos.x = maxf(s.pos.x, float(seg["x1"]) - 30.0)
				s.time = 0.37
				var lit_ticks := 0
				var swing_ticks := 0
				for k in 300:
					if s.dead or (s.on_ground and s.roof_i != i):
						break
					if s.attached and not s.on_ground:
						swing_ticks += 1
						if s.vel.x > 0.0 and swing_ticks <= 80 and s.pos.x < plane:
							var p := s.pos
							var v := s.vel
							var tm := s.time
							var h := NAN
							for st in 170:
								v.y += float(t["gravity"]) * SkySim.DT
								var p1 := p + v * SkySim.DT
								tm += SkySim.DT
								if p.x < plane and p1.x >= plane:
									h = float(seg["y"]) - lerpf(p.y, p1.y, (plane - p.x) / maxf(0.001, p1.x - p.x))
								s.resolve_move(p, p1, v, tm, s.roof_i)
								p = s.hit_pos
								v = s.hit_vel
								if s.hit == SkySim.Hit.LAND and s.hit_roof > i:
									if not is_nan(h):
										(stats[kind]["all"] as Array).append(h)
										var roof: Dictionary = gen.get_segment(s.hit_roof)["roof"]
										if p.x >= float(roof["pad0"]) and p.x <= float(roof["pad1"]):
											(stats[kind]["pad"] as Array).append(h)
									flight.append(float(st) * SkySim.DT)
									break
								if s.hit != SkySim.Hit.NONE and s.hit != SkySim.Hit.BONK:
									break
					elif not s.attached and not s.on_ground and not s.lit.is_empty():
						lit_ticks += 1
						if lit_ticks > delay:
							s.press()
					s.step()
	for kind in stats:
		for which in ["all", "pad"]:
			var arr: Array = stats[kind][which]
			arr.sort()
			var n := arr.size()
			if n == 0:
				continue
			print("%-6s %-4s height above departing roof %d px past the edge: n=%-5d p5 %6.1f p20 %6.1f p50 %6.1f p80 %6.1f p95 %6.1f" % [kind, which, int(plane_dx), n, arr[int(n * 0.05)], arr[int(n * 0.2)], arr[int(n * 0.5)], arr[int(n * 0.8)], arr[int(n * 0.95)]])
	flight.sort()
	print("flight seconds: p20 %.2f p50 %.2f p80 %.2f" % [flight[int(flight.size() * 0.2)], flight[int(flight.size() * 0.5)], flight[int(flight.size() * 0.8)]])
	quit(0)
