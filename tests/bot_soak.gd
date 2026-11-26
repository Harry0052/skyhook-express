extends Bot
## Soak test: hammers the real game with random touches, button presses, back
## presses and app-pause events for N minutes of game time and fails on any
## engine error or if the game ever stops making progress.
##   tools/run_bot.sh bot_soak.gd /tmp/soak 195x422 --soak-minutes=20
## (a half-size window renders faster; the logical layout is unchanged)

const BLOCKED_BUTTONS: PackedStringArray = []


func run() -> void:
	var minutes := float(App.args.get("soak-minutes", "20"))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(App.args.get("soak-seed", "20261124"))
	var frames_total := int(minutes * 60.0 * 60.0)
	var start_frame := Engine.get_process_frames()
	var vp := App.viewport_size()
	var counts := {"tap": 0, "hold": 0, "swipe": 0, "button": 0, "back": 0, "app_pause": 0, "wait": 0}
	var screens := {}
	var states := {}
	var runs := {}
	var deaths := 0
	var last_progress_frame := start_frame
	var last_signature := ""
	var worst_stall := 0
	await wait_state("HOME")

	var half_time := false
	var last_skip := -100000
	while Engine.get_process_frames() - start_frame < frames_total:
		# Random input may never finish a tutorial, and it can switch one back on
		# ("How to play", "Reset progress"). The first half of the soak hammers the
		# tutorial; from half-time on, whenever a run is still in the tutorial it is
		# marked complete and the game restarts from its first screen, so the second
		# half hammers real runs and result screens.
		var now_frame := Engine.get_process_frames()
		if now_frame - start_frame >= frames_total / 2 and (not half_time or (App.state == "TUTORIAL" and now_frame - last_skip > 60 * 20)):
			half_time = true
			last_skip = now_frame
			if not bool(Save.data.get("tutorial_complete", true)):
				Save.data["tutorial_complete"] = true
				Save.commit()
			get_tree().paused = false
			App.go(str(App.cfg("first", "home")))
			await wait(0.6)
		var roll := rng.randf()
		var thumb := Vector2(rng.randf_range(40.0, vp.x - 40.0), rng.randf_range(vp.y * 0.45, vp.y - 60.0))
		if roll < 0.3:
			counts["tap"] += 1
			await tap(Vector2(rng.randf_range(10.0, vp.x - 10.0), rng.randf_range(10.0, vp.y - 10.0)), rng.randf_range(0.02, 0.12))
		elif roll < 0.62:
			counts["hold"] += 1
			await hold(thumb, rng.randf_range(0.15, 1.3))
		elif roll < 0.67:
			counts["swipe"] += 1
			await drag(thumb, thumb + Vector2(rng.randf_range(-20.0, 20.0), 130.0), 0.12, 4)
		elif roll < 0.85:
			var buttons := _pressable_buttons()
			if not buttons.is_empty():
				counts["button"] += 1
				var b: BaseButton = buttons[rng.randi() % buttons.size()]
				await tap(b.get_global_rect().get_center())
		elif roll < 0.9:
			counts["back"] += 1
			App.handle_back()
			await wait_frames(2)
		elif roll < 0.93:
			counts["app_pause"] += 1
			App.notification(NOTIFICATION_APPLICATION_PAUSED)
			Save.notification(NOTIFICATION_APPLICATION_PAUSED)
			await wait_frames(2)
		else:
			counts["wait"] += 1
			await wait(rng.randf_range(0.1, 0.6))

		screens[App.screen_name] = true
		states[App.state] = true
		# games that expose a fixed-step simulation as `sim` get extra checks (duck-typed, so this bot is shared)
		var sim: Variant = App.current.get("sim") if App.current != null else null
		var tick := -1
		if sim is Object and (sim as Object).get("tick") != null:
			var s := sim as Object
			tick = int(s.get("tick"))
			runs[s.get_instance_id()] = true
			if bool(s.get("dead")):
				deaths += 1
			var at: Variant = s.get("pos")
			if at is Vector2 and not (is_finite((at as Vector2).x) and is_finite((at as Vector2).y)):
				fail("non-finite position during soak")
				break
		if not App.STATES.has(App.state):
			fail("unknown app state %s" % App.state)
			break
		if App.modal_count() > 5:
			fail("dialogs are piling up (%d open)" % App.modal_count())
			break
		# watchdog: something observable must keep changing
		var signature := "%s|%s|%d|%d|%d|%d" % [App.screen_name, App.state, App.nav_count, App.state_log.size(), tick, App.modal_count()]
		var now := Engine.get_process_frames()
		if signature != last_signature:
			last_signature = signature
			last_progress_frame = now
		worst_stall = maxi(worst_stall, now - last_progress_frame)
		if now - last_progress_frame > 60 * 45:
			fail("no observable progress for 45 s of game time (stuck at %s)" % signature)
			break
		if not trap.snapshot_errors().is_empty():
			fail("engine error during soak: %s" % trap.snapshot_errors()[0])
			break

	var elapsed_min := float(Engine.get_process_frames() - start_frame) / 3600.0
	step("soak ran %.1f minutes of game time" % elapsed_min)
	step("actions: %s" % JSON.stringify(counts))
	step("screens visited: %s | states: %s" % [", ".join(screens.keys()), ", ".join(states.keys())])
	step("runs started: %d | observed dead frames: %d | navigations: %d | longest stall: %.1f s" % [runs.size(), deaths, App.nav_count, worst_stall / 60.0])
	expect(elapsed_min >= minutes - 0.1 or not failures.is_empty(), "soak reached its full duration")
	expect(screens.size() >= 3, "soak visited at least three different screens")
	expect(states.has("PLAYING"), "soak got past the tutorial into real play")
	expect(runs.size() >= 3 or runs.is_empty(), "soak played several runs")
	# leave any open dialog / pause so shutdown is clean
	get_tree().paused = false


func _pressable_buttons() -> Array:
	var out: Array = []
	for n in get_tree().root.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if b.is_visible_in_tree() and not b.disabled and not _in_closing_modal(b) and not BLOCKED_BUTTONS.has(str(b.name)):
			out.append(b)
	# only the top dialog's buttons are really reachable
	var top := App.top_modal()
	if top != null:
		out = out.filter(func(b: BaseButton) -> bool: return top.is_ancestor_of(b))
	return out
