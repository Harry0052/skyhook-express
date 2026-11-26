extends TestCase
## Behaviour every game inherits from the kit: independent mute, the
## reduce-motion and vibration switches, larger text, "reset progress", and
## the promise that the game works with no network at all.


func _boot() -> void:
	Save.path_override = temp_path("kit")
	Save.setup(Progress.DEFAULTS, Progress.SAVE_VERSION, Callable(), Progress.sanitize)
	Audio.apply_volumes()


func _done() -> void:
	Save.store.delete_files()
	Save.path_override = ""
	Engine.time_scale = 1.0
	UI.text_scale = 1.0


func test_music_and_sound_volumes_are_independent_and_can_mute() -> void:
	_boot()
	var music := AudioServer.get_bus_index("Music")
	var sfx := AudioServer.get_bus_index("SFX")
	ok(music >= 0 and sfx >= 0 and music != sfx, "music and sound effects have their own audio buses")
	Save.set_setting("sfx", 0.0)
	ok(AudioServer.is_bus_mute(sfx), "sound effects at zero mute the SFX bus")
	no(AudioServer.is_bus_mute(music), "without touching the music")
	Save.set_setting("music", 0.0)
	ok(AudioServer.is_bus_mute(music), "music at zero mutes the music bus")
	Save.set_setting("sfx", 0.5)
	no(AudioServer.is_bus_mute(sfx), "raising the sound effects un-mutes them")
	near(AudioServer.get_bus_volume_db(sfx), linear_to_db(0.5), 0.01, "at the chosen level")
	ok(AudioServer.is_bus_mute(music), "while the music stays muted")
	Save.set_setting("music", 0.7)
	no(AudioServer.is_bus_mute(music), "and the music comes back on its own")
	Audio.play("tap")
	ok(Audio.play_log.has("tap"), "a played effect is logged (other tests rely on this)")
	ok(Audio.has_sound("tap"), "the interface tap sound exists")
	_done()


func test_reduce_motion_switch_disables_slow_motion() -> void:
	_boot()
	Save.set_setting("reduced_motion", true)
	ok(App.reduced_motion(), "the switch is visible to game code")
	Fx.slowmo(tree, 0.3, 0.05)
	eq(Engine.time_scale, 1.0, "no slow motion while reduce motion is on")
	Save.set_setting("reduced_motion", false)
	no(App.reduced_motion(), "switching it off again works")
	Fx.slowmo(tree, 0.3, 0.05)
	near(Engine.time_scale, 0.3, 0.0001, "slow motion is allowed again")
	Engine.time_scale = 1.0
	_done()


func test_vibration_switch() -> void:
	_boot()
	Save.set_setting("haptics", true)
	var before := App.haptic_count
	App.haptic(10)
	eq(App.haptic_count, before + 1, "vibration requests go through when enabled")
	Save.set_setting("haptics", false)
	App.haptic(10)
	App.haptic(30)
	eq(App.haptic_count, before + 1, "and are dropped when vibration is off")
	_done()


func test_larger_text_scales_fonts() -> void:
	UI.text_scale = 1.0
	eq(UI.fs(20.0), 20, "normal size")
	UI.text_scale = 1.15
	eq(UI.fs(20.0), 23, "larger text is 15% bigger")
	UI.text_scale = 1.0


func test_reset_progress_clears_progress_but_keeps_settings() -> void:
	_boot()
	Save.set_setting("music", 0.2)
	Save.set_setting("reduced_motion", true)
	Save.data["tutorial_complete"] = true
	(Save.data["unlocked_content_ids"] as Array).append("something_earned")
	(Save.data["completed_level_ids"] as Array).append("level_x")
	Save.commit()
	ok(Save.flush(), "progress written")
	var defaults: Dictionary = Save.store.defaults
	# what a brand-new save looks like: the defaults, as the game's own repair leaves them
	var brand_new := SaveStore.new(temp_path("brand_new"), defaults, Progress.SAVE_VERSION)
	brand_new.sanitize_fn = Progress.sanitize
	brand_new.load_data()
	Save.reset_progress()
	no(bool(Save.data["tutorial_complete"]), "tutorial flag is cleared")
	no((Save.data["unlocked_content_ids"] as Array).has("something_earned"), "earned unlocks are cleared")
	no((Save.data["completed_level_ids"] as Array).has("level_x"), "completed levels are cleared")
	for key in defaults:
		if key != "settings":
			eq(Save.data[key], brand_new.data[key], "'%s' is what a brand-new save has" % key)
	near(float(Save.setting("music")), 0.2, 0.0001, "the music volume is kept")
	ok(bool(Save.setting("reduced_motion")), "the reduce-motion choice is kept")
	# and the cleared state is what is on disk
	var reread := SaveStore.new(Save.store.path, defaults, Progress.SAVE_VERSION)
	reread.load_data()
	no(bool(reread.data["tutorial_complete"]), "the reset reached the save file")
	near(float(reread.data["settings"]["music"]), 0.2, 0.0001, "with the settings intact")
	_done()


func test_flush_saves_every_change_even_without_commit() -> void:
	_boot()
	var defaults: Dictionary = Save.store.defaults
	Save.data["tutorial_complete"] = true
	Save.commit()
	ok(Save.flush(), "a committed change is written")
	# results are banked straight into Save.data when a run ends: flush() must write them
	# whether or not commit() was called, or closing the app on the result screen would lose them
	(Save.data["unlocked_content_ids"] as Array).append("earned_at_the_last_second")
	ok(Save.flush(), "flush succeeds")
	var reread := SaveStore.new(Save.store.path, defaults, Progress.SAVE_VERSION)
	reread.load_data()
	ok((reread.data["unlocked_content_ids"] as Array).has("earned_at_the_last_second"), "a change made without commit() is on disk after flush()")
	ok(bool(reread.data["tutorial_complete"]), "next to what was saved before")
	# the same when the app is sent to the background
	(Save.data["completed_level_ids"] as Array).append("finished_just_now")
	Save.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	reread = SaveStore.new(Save.store.path, defaults, Progress.SAVE_VERSION)
	reread.load_data()
	ok((reread.data["completed_level_ids"] as Array).has("finished_just_now"), "going to the background saves an uncommitted change too")
	# and a settings change
	(Save.data["settings"] as Dictionary)["music"] = 0.33
	ok(Save.flush(), "flush succeeds again")
	reread = SaveStore.new(Save.store.path, defaults, Progress.SAVE_VERSION)
	reread.load_data()
	near(float(reread.data["settings"]["music"]), 0.33, 0.0001, "nested changes are noticed as well")
	_done()


func test_game_needs_no_network() -> void:
	# no script may talk to the network...
	var banned: PackedStringArray = ["HTTPRequest", "HTTPClient", "WebSocketPeer", "StreamPeerTCP", "PacketPeerUDP", "TCPServer", "UDPServer",
		"ENetConnection", "ENetMultiplayerPeer", "WebRTCPeerConnection", "OS.shell_open", "JavaScriptBridge"]
	var files := _scripts("res://")
	gt(float(files.size()), 15.0, "found the game's scripts (%d)" % files.size())
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		for word in banned:
			no(text.contains(word), "%s does not use %s" % [path, word])
	# ...and the Android build asks for no network permission
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	gt(float(presets.length()), 100.0, "export presets are present")
	for permission in ["permissions/internet=true", "permissions/access_network_state=true", "permissions/access_wifi_state=true"]:
		no(presets.contains(permission), "the Android export does not request %s" % permission.get_slice("=", 0).get_slice("/", 1))


## Every script that ships with the game (tests and test tooling are not exported).
func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd"):
			out.append(dir.path_join(name))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and sub not in ["build", "addons", "tests", "tools", "testing"]:
			out.append_array(_scripts(dir.path_join(sub)))
	return out
