extends SceneTree
## For a few gaps, prints what each possible release tick of the first swing leads to
## (landing depth into the next roof, launch angle). Design aid for pad placement.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	GameData.load_all()
	var t := GameData.tuning
	var gen := GameData.make_world(1, "hood_dusk", true)
	for i in [0, 2, 5, 7, 9, 13, 40, 60]:
		var seg := gen.get_segment(i)
		var nxt: Dictionary = gen.get_segment(i + 1)["roof"]
		var w := float(nxt["x1"]) - float(nxt["x0"])
		for delay in [0, 8]:
			var s := SkySim.new(t, gen, i)
			s.pruning = false
			s.pos.x = maxf(s.pos.x, float(seg["roof"]["x1"]) - 30.0)
			s.time = 0.37
			var lit_ticks := 0
			var row: Array[String] = []
			var swing := 0
			for k in 300:
				if s.dead or (s.on_ground and s.roof_i != i):
					break
				if s.attached and not s.on_ground:
					swing += 1
					if swing > 70:
						break
					if s.vel.x > 0.0:
						var pred := s.predict_release()
						var ang := int(rad_to_deg(atan2(-s.vel.y, s.vel.x)))
						if str(pred["result"]) == "land" and int(pred["roof"]) > i:
							row.append("%d@%d" % [int(float(pred["x"]) - float(nxt["x0"])) if int(pred["roof"]) == i + 1 else 999, ang])
						elif str(pred["result"]) == "ledge":
							row.append("L")
						else:
							row.append("x")
				elif not s.attached and not s.on_ground and not s.lit.is_empty():
					lit_ticks += 1
					if lit_ticks > delay:
						s.press()
				s.step()
			print("gap %2d (%s gap %d dy %d w %d spd %d) delay %2d: %s" % [i, seg["anchors"][0]["type"], int(seg["gap"]), int(float(nxt["y"]) - float(seg["roof"]["y"])), int(w), int(seg["speed"]), delay, " ".join(row)])
	quit(0)
