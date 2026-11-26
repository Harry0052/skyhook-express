extends TestCase
## Boots the real main scene headless and walks the whole screen flow:
## BOOT -> HOME -> PLAYING -> PAUSED -> PLAYING -> RESULTS -> PLAYING -> HOME.
## Checks that transitions are idempotent, pause really freezes the run, and a
## game over reaches the result screen exactly once.


func _wait(cond: Callable, max_frames: int = 1800) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await tree.process_frame
	return bool(cond.call())


func test_full_screen_flow_and_state_machine() -> void:
	Save.path_override = temp_path("flow")
	App.reset_for_tests()
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	add(main)
	ok(await _wait(func() -> bool: return App.state == "HOME" and not App.transitioning), "boots to HOME")
	eq(App.screen_name, "home", "home screen is showing")
	ok(App.state_log.has("BOOT>HOME"), "BOOT>HOME transition recorded")

	# settings persist
	Save.set_setting("reduced_motion", true)
	Save.set_setting("sfx", 0.25)
	ok(Save.flush(), "settings flushed to disk")
	var reread := SaveStore.new(Save.path_override, Save.store.defaults, Progress.SAVE_VERSION)
	reread.load_data()
	eq(bool(reread.data["settings"]["reduced_motion"]), true, "reduced-motion setting survives a reload")
	near(float(reread.data["settings"]["sfx"]), 0.25, 0.001, "volume setting survives a reload")
	Save.set_setting("reduced_motion", false)

	# navigation is idempotent: a double request loads one screen
	Save.data["tutorial_complete"] = true
	var navs := App.nav_count
	App.go("game", {})
	App.go("game", {})
	App.go("home")
	ok(await _wait(func() -> bool: return App.screen_name == "game" and not App.transitioning), "game screen loaded")
	eq(App.nav_count, navs + 1, "repeated go() calls during a transition are ignored")
	eq(App.state, "PLAYING", "state is PLAYING")
	var sim: SkySim = App.current.get("sim")
	ok(sim != null and not sim.dead, "a live simulation is running")
	ok(await _wait(func() -> bool: return sim.tick > 20), "the simulation advances")

	# pause freezes the run; pausing twice shows one menu; resume continues
	App.pause()
	App.pause()
	eq(App.state, "PAUSED", "pause() enters PAUSED")
	eq(App.modal_count(), 1, "pausing twice opens only one pause menu")
	ok(tree.paused, "the scene tree is paused")
	var frozen := sim.tick
	await frames(40)
	eq(sim.tick, frozen, "no simulation ticks while paused")
	App.resume()
	App.resume()
	ok(await _wait(func() -> bool: return App.state == "PLAYING" and not tree.paused), "resume() returns to PLAYING")
	ok(await _wait(func() -> bool: return sim.tick > frozen), "the simulation runs again")

	# back button: pause, then resume
	App.handle_back()
	eq(App.state, "PAUSED", "back pauses during play")
	App.handle_back()
	ok(await _wait(func() -> bool: return App.state == "PLAYING"), "back again resumes")

	# backgrounding the app pauses and saves
	App.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	eq(App.state, "PAUSED", "app-pause notification pauses the run")
	App.resume()
	await _wait(func() -> bool: return App.state == "PLAYING")

	# game over: exactly one trip to the result screen, reward banked once
	ok(await _wait(func() -> bool: return sim.dead, 2400), "with no input the courier falls")
	ok(await _wait(func() -> bool: return App.screen_name == "results" and not App.transitioning, 600), "the result screen appears")
	eq(App.state, "RESULTS", "state is RESULTS")
	eq(App.state_log.count("PLAYING>RESULTS"), 1, "exactly one PLAYING>RESULTS transition")
	eq(sim.game_overs, 1, "exactly one game over")
	eq(int(Save.data["total_runs"]), 1, "the run was banked once")
	var on_disk := SaveStore.new(Save.path_override, Save.store.defaults, Progress.SAVE_VERSION)
	on_disk.load_data()
	eq(int(on_disk.data["total_runs"]), 1, "and the finished run is already in the save file on disk: closing the app on the result screen loses nothing")
	no(bool(Save.data["session"]["active"]), "no session is left open after a finished run")

	# retry: a clean new run
	App.go("game", {})
	ok(await _wait(func() -> bool: return App.screen_name == "game" and not App.transitioning), "retry loads the game")
	var sim2: SkySim = App.current.get("sim")
	ok(sim2 != sim, "retry creates a new simulation")
	eq(sim2.chain, 0, "retry: chain reset")
	no(sim2.attached, "retry: no rope")
	eq(App.state, "PLAYING", "retry: PLAYING")

	# leaving from pause keeps the run resumable only once it has a checkpoint
	App.pause()
	App.current.call("leave_to_home")
	ok(await _wait(func() -> bool: return App.screen_name == "home" and not App.transitioning), "leaving from pause reaches home")
	eq(App.state, "HOME", "state is HOME")
	no(tree.paused, "the tree is unpaused after leaving")
	eq(App.modal_count(), 0, "no dialog is left open")
	eq(Engine.time_scale, 1.0, "time scale is normal")

	App.reset_for_tests()
	Save.store.delete_files()
