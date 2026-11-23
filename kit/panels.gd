class_name Panels
extends RefCounted
## Standard dialogs shared by every game: pause, settings, confirm-reset,
## privacy, licences and the grown-ups gate used by the kids' titles.

## Game-specific options are read from the config passed to App.start():
##   version (String)         shown in the settings footer
##   privacy_text (String)    replaces the default offline privacy note
##   credits (String)         shown above the engine licences
##   how_to_play (Callable)   adds a "How to play" row
##   extra_toggles (Array)    [{label, key, icon}] bool settings rows
##   gate_settings (bool)     kids' titles: settings open only after the grown-ups gate
##
## NOTE: this class deliberately keeps no state. A Callable held in a static
## member outlives the node it points at and corrupts memory when the engine
## shuts down, so per-game options live in the App autoload instead.

const DEFAULT_PRIVACY := "This game works fully offline.\n\nIt does not collect, store or share any personal data. There are no accounts, no ads, no analytics and no in-app purchases.\n\nYour progress and settings are saved only on this device and are removed when you delete the app."


static func pause(restart_confirm: String = "Restart? Progress in this attempt will be lost.") -> KitModal:
	var m := KitModal.new("Paused", true, 360.0)
	m.add_button("Resume", "primary", "resume", Callable(), "play")
	if not restart_confirm.is_empty():
		m.add_action("Restart", "secondary", func() -> void:
			var sure: bool = await App.confirm("Restart?", restart_confirm, "Restart", "Keep playing")
			if sure and App.current != null and App.current.has_method("restart"):
				m.close("restart")
				App.resume()
				App.current.call("restart"), "retry")
	m.add_action("Settings", "secondary", func() -> void: open_settings(), "gear")
	m.add_action("Home", "ghost", func() -> void:
		var sure: bool = await App.confirm("Leave to home?", "This attempt will end.", "Leave", "Stay")
		if sure:
			if App.current != null and App.current.has_method("abandon"):
				App.current.call("abandon")
			App.go("home"), "home")
	return m


## Opens settings (through the grown-ups gate when `gate_settings` is on).
static func open_settings() -> void:
	if bool(App.cfg("gate_settings", false)):
		var ok: bool = await parent_gate()
		if not ok:
			return
	App.push_modal(settings())


static func settings() -> KitModal:
	var m := KitModal.new("Settings", true, 400.0)
	m.name = "SettingsModal"

	var music := KitSlider.new(float(Save.setting("music", 0.7)))
	music.name = "MusicSlider"
	music.changed.connect(func(v: float) -> void: Save.set_setting("music", snappedf(v, 0.01)))
	m.add(UI.row("Music", music, "music"))

	var sfx := KitSlider.new(float(Save.setting("sfx", 1.0)))
	sfx.name = "SfxSlider"
	sfx.changed.connect(func(v: float) -> void: Save.set_setting("sfx", snappedf(v, 0.01)))
	sfx.released.connect(func(_v: float) -> void: Audio.play("tap"))
	m.add(UI.row("Sound effects", sfx, "sound_on"))

	m.add(_toggle_row("Vibration", "haptics", "vibrate"))
	m.add(_toggle_row("Reduce motion", "reduced_motion", "motion"))
	m.add(_toggle_row("Larger text", "large_text", "text"))
	for extra in App.cfg("extra_toggles", []):
		m.add(_toggle_row(str(extra["label"]), str(extra["key"]), str(extra.get("icon", ""))))

	var how: Variant = App.cfg("how_to_play", null)
	if how is Callable and (how as Callable).is_valid():
		m.add(_link_row("How to play", "question", func() -> void:
			m.close("how_to_play")
			(App.cfg("how_to_play", Callable()) as Callable).call()))
	m.add(_link_row("Privacy", "shield", func() -> void: App.push_modal(text_modal("Privacy", str(App.cfg("privacy_text", DEFAULT_PRIVACY))))))
	m.add(_link_row("Credits & licences", "doc", func() -> void: App.push_modal(licenses())))
	m.add(_link_row("Reset progress", "trash", func() -> void:
		var sure: bool = await App.confirm("Reset all progress?", "Scores, unlocks and collections on this device will be erased. Settings are kept. This cannot be undone.", "Erase", "Cancel", true)
		if sure:
			Save.reset_progress()
			m.close("reset")
			App.toast("Progress reset")
			App.go("home")))
	var version := str(App.cfg("version", ""))
	if not version.is_empty():
		m.add(UI.label(version, 13, UI.pal["text_dim"]))
	m.add_button("Done", "primary", "done")
	return m


static func _toggle_row(text: String, key: String, icon: String) -> Control:
	var t := KitToggle.new(bool(Save.setting(key, false)))
	t.name = key.to_pascal_case() + "Toggle"
	t.toggled.connect(func(on: bool) -> void:
		Save.set_setting(key, on)
		if key == "large_text":
			UI.text_scale = 1.15 if on else 1.0
			App.toast("Text size applies on the next screen"))
	return UI.row(text, t, icon)


static func _link_row(text: String, icon: String, on_press: Callable) -> Control:
	var b := UI.icon_button("forward", 48.0, "ghost")
	b.name = text.to_pascal_case() + "Link"
	b.pressed.connect(on_press)
	return UI.row(text, b, icon)


static func text_modal(title: String, text: String) -> KitModal:
	var m := KitModal.new(title, true, 420.0)
	m.add(UI.body(text, 16, UI.pal["text"], HORIZONTAL_ALIGNMENT_LEFT))
	m.add_button("Close", "primary", "close")
	return m


static func licenses() -> KitModal:
	var parts: PackedStringArray = []
	var credits := str(App.cfg("credits", ""))
	if not credits.is_empty():
		parts.append(credits)
	parts.append("This game is built with Godot Engine.\n\n" + Engine.get_license_text())
	var info := Engine.get_license_info()
	for entry in Engine.get_copyright_info():
		var lines: PackedStringArray = [str(entry["name"])]
		for part in entry["parts"]:
			for c in part["copyright"]:
				lines.append("(c) " + str(c))
			lines.append("License: " + str(part["license"]))
		parts.append("\n".join(lines))
	for key in ["MIT", "Expat", "BSD-3-clause", "Zlib", "FTL", "Apache-2.0", "OFL-1.1", "MPL-2.0"]:
		if info.has(key):
			parts.append("%s\n\n%s" % [key, str(info[key])])
	var m := KitModal.new("Credits & licences", true, 440.0)
	m.add(UI.body("\n\n----\n\n".join(parts), 12, UI.pal["text_dim"], HORIZONTAL_ALIGNMENT_LEFT))
	m.add_button("Close", "primary", "close")
	return m


## Grown-ups gate: a multiplication question a young child is unlikely to
## solve. Returns true when answered correctly.
static func parent_gate() -> bool:
	var a := randi_range(3, 9)
	var b := randi_range(3, 9)
	var answer := a * b
	var options: Array[int] = [answer]
	while options.size() < 3:
		var deltas: Array[int] = [-12, -8, -6, -4, 3, 5, 7, 9, 11]
		var wrong: int = answer + deltas[randi() % deltas.size()]
		if wrong > 0 and not options.has(wrong):
			options.append(wrong)
	options.shuffle()
	var m := KitModal.new("Grown-ups only", true, 360.0)
	m.name = "ParentGate"
	m.add_text("To continue, please answer:\n%d x %d = ?" % [a, b], 20)
	for opt in options:
		m.add_button(str(opt), "secondary", "right" if opt == answer else "wrong_%d" % opt)
	m.add_button("Cancel", "ghost", "cancel")
	m.set_meta("answer", answer)
	App.push_modal(m)
	var result: String = await m.closed
	return result == "right"
