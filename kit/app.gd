extends Node
## Autoload "App": screen flow, game-state machine, pause/back handling,
## modals, safe area and the debug overlay.
##
## Flow states: BOOT -> HOME -> TUTORIAL -> PLAYING -> PAUSED -> RESULTS.
## All transitions are idempotent: asking for the current state, or navigating
## while a navigation is already running, is ignored.

signal state_changed(from: String, to: String)
signal screen_changed(screen: String)
signal paused_changed(paused: bool)
signal safe_area_changed

const STATES: PackedStringArray = ["BOOT", "HOME", "TUTORIAL", "PLAYING", "PAUSED", "RESULTS"]

var state: String = "BOOT"
## Every state change as "FROM>TO", oldest first (debug overlay + tests).
var state_log: Array[String] = []
var screen_name: String = ""
var current: Control
var transitioning: bool = false
var nav_count: int = 0
## Parsed command-line user args (after "--"): {"bot": "...", "shots": "...", ...}
var args: Dictionary = {}
var haptic_count: int = 0
## The game's clock for timers that keep running while the app is closed. Synthetic (frame-driven)
## when a play-test bot is attached or with `-- --synthetic-clock`, the device clock otherwise.
var clock: WorldClock = WorldClock.new()
var debug_overlay: bool = false:
	set(v):
		debug_overlay = v
		if _debug != null:
			_debug.visible = v

var _cfg: Dictionary = {}
var _screens: Dictionary = {}
var _host: Control
var _modal_host: Control
var _fade: ColorRect
var _debug: Label
var _toast: PanelContainer
var _modals: Array[KitModal] = []
var _pause_modal: KitModal
var _resume_state: String = "PLAYING"
var _safe_override: Dictionary = {}
var _started: bool = false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	for raw in OS.get_cmdline_user_args():
		var a := raw.trim_prefix("--")
		var eq := a.find("=")
		if eq >= 0:
			args[a.substr(0, eq)] = a.substr(eq + 1)
		else:
			args[a] = "1"
	if args.has("save"):
		Save.path_override = str(args["save"])
		if args.has("fresh-save"):  # play-test bots start from a clean slate
			for suffix in ["", ".bak", ".tmp"]:
				var stale: String = str(args["save"]) + suffix
				if FileAccess.file_exists(stale):
					DirAccess.remove_absolute(ProjectSettings.globalize_path(stale))
	if args.has("safe"):
		var parts := str(args["safe"]).split(",")
		if parts.size() == 4:
			_safe_override = {"top": float(parts[0]), "bottom": float(parts[1]), "left": float(parts[2]), "right": float(parts[3])}
	debug_overlay = args.has("debug-overlay")
	clock.synthetic = args.has("bot") or args.has("synthetic-clock")
	get_viewport().size_changed.connect(func() -> void: safe_area_changed.emit())


## Called once by the main scene. cfg keys:
##   screens: {name: PackedScene | GDScript}   first: String   bg: Color
##   pause_modal: Callable() -> KitModal (optional custom pause menu)
func start(root: Node, cfg: Dictionary) -> void:
	if _started:
		return
	_started = true
	_cfg = cfg
	_screens = cfg.get("screens", {})
	get_tree().root.theme = UI.make_theme()

	var back_layer := CanvasLayer.new()
	back_layer.layer = -10
	root.add_child(back_layer)
	var backdrop := ColorRect.new()
	backdrop.color = cfg.get("bg", UI.pal["bg"])
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back_layer.add_child(backdrop)

	_host = Control.new()
	_host.name = "ScreenHost"
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_host)

	var modal_layer := CanvasLayer.new()
	modal_layer.layer = 50
	modal_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(modal_layer)
	_modal_host = Control.new()
	_modal_host.name = "ModalHost"
	_modal_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_layer.add_child(_modal_host)

	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 90
	fade_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(fade_layer)
	_fade = ColorRect.new()
	_fade.color = cfg.get("bg", UI.pal["bg"])
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.modulate.a = 0.0
	fade_layer.add_child(_fade)

	var debug_layer := CanvasLayer.new()
	debug_layer.layer = 100
	debug_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(debug_layer)
	_debug = Label.new()
	_debug.name = "DebugOverlay"
	_debug.position = Vector2(8, 8)
	_debug.add_theme_font_size_override("font_size", 12)
	_debug.add_theme_color_override("font_color", Color(1, 1, 0.6))
	_debug.add_theme_color_override("font_outline_color", Color.BLACK)
	_debug.add_theme_constant_override("outline_size", 4)
	_debug.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug.visible = debug_overlay
	debug_layer.add_child(_debug)

	go(str(cfg.get("first", "home")), {}, true)
	if args.has("bot") and OS.is_debug_build():
		var script: Variant = load(str(args["bot"]))
		if script is GDScript:
			var bot: Node = (script as GDScript).new()
			bot.name = "Bot"
			add_child(bot)
		else:
			push_error("App: cannot load bot script %s" % args["bot"])


## Value from the config passed to start() (see Panels for the keys it reads).
func cfg(key: String, fallback: Variant = null) -> Variant:
	return _cfg.get(key, fallback)


func _exit_tree() -> void:
	_cfg.clear()  # drop callables that point at nodes before the engine shuts down
	_screens.clear()


## Test hook: forget the running session so a test can boot the main scene again.
func reset_for_tests() -> void:
	_close_all_modals()
	get_tree().paused = false
	Engine.time_scale = 1.0
	_started = false
	current = null
	screen_name = ""
	state = "BOOT"
	state_log.clear()
	transitioning = false
	nav_count = 0
	_pause_modal = null
	_cfg.clear()
	_screens.clear()


# ---- navigation -------------------------------------------------------------
## Switches screen with a short fade. Re-entrant calls are ignored.
func go(screen: String, screen_args: Dictionary = {}, instant: bool = false) -> void:
	if transitioning:
		return
	if not _screens.has(screen):
		push_error("App: unknown screen '%s'" % screen)
		return
	transitioning = true
	nav_count += 1
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var dur := 0.0 if instant else (0.06 if reduced_motion() else 0.15)
	if current != null and dur > 0.0:
		var t := create_tween()
		t.tween_property(_fade, "modulate:a", 1.0, dur)
		await t.finished
	_close_all_modals()
	_pause_modal = null
	if _toast != null and is_instance_valid(_toast):
		_toast.queue_free()
		_toast = null
	if get_tree().paused:
		get_tree().paused = false
		paused_changed.emit(false)
		Audio.duck_music(false)
	Engine.time_scale = 1.0
	if current != null:
		current.queue_free()
		current = null
	var res: Variant = _screens[screen]
	var node: Control = (res as PackedScene).instantiate() if res is PackedScene else (res as GDScript).new()
	node.name = screen.to_pascal_case() + "Screen"
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_host.add_child(node)
	current = node
	screen_name = screen
	if node.has_method("enter"):
		node.call("enter", screen_args)
	screen_changed.emit(screen)
	if dur > 0.0:
		var t2 := create_tween()
		t2.tween_property(_fade, "modulate:a", 0.0, dur)
		await t2.finished
	else:
		_fade.modulate.a = 0.0
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transitioning = false


func set_state(new_state: String) -> void:
	if new_state == state:
		return
	assert(STATES.has(new_state), "unknown flow state " + new_state)
	var old := state
	state = new_state
	state_log.append("%s>%s" % [old, new_state])
	if state_log.size() > 200:
		state_log.remove_at(0)
	state_changed.emit(old, new_state)


# ---- pause / resume / back -----------------------------------------------------
func is_paused() -> bool:
	return state == "PAUSED"


## Freezes the scene tree and shows the pause menu. Only valid during play.
func pause() -> void:
	if state != "PLAYING" and state != "TUTORIAL":
		return
	if transitioning or get_tree().paused:
		return
	_resume_state = state
	get_tree().paused = true
	set_state("PAUSED")
	Audio.duck_music(true)
	var builder: Variant = _cfg.get("pause_modal")
	_pause_modal = (builder as Callable).call() if builder is Callable and (builder as Callable).is_valid() else Panels.pause()
	_pause_modal.name = "PauseModal"
	push_modal(_pause_modal)
	_pause_modal.closed.connect(_on_pause_closed)
	paused_changed.emit(true)


func resume() -> void:
	if state != "PAUSED":
		return
	if _pause_modal != null and is_instance_valid(_pause_modal) and not _pause_modal.is_closing():
		_pause_modal.close("resume")  # -> _on_pause_closed
		return
	_finish_resume()


func _on_pause_closed(result: String) -> void:
	_pause_modal = null
	if result in ["resume", "dismiss"] and state == "PAUSED":
		_finish_resume()


func _finish_resume() -> void:
	get_tree().paused = false
	set_state(_resume_state)
	Audio.duck_music(false)
	paused_changed.emit(false)


## Android back button / Esc. Closes the top dialog, else asks the screen,
## else pauses during play, else returns home (or leaves the app from home).
func handle_back() -> void:
	if transitioning:
		return
	if not _modals.is_empty():
		var top: KitModal = _modals.back()
		if top == _pause_modal:
			resume()
		elif top.dismissible:
			top.close("dismiss")
		return
	if current != null and current.has_method("on_back") and current.call("on_back"):
		return
	match state:
		"PLAYING", "TUTORIAL":
			pause()
		"HOME":
			Save.flush()
			if OS.has_feature("android"):
				quit_app()
		_:
			go(str(_cfg.get("first", "home")))


## Saves, silences audio and exits. Use this instead of get_tree().quit().
func quit_app(exit_code: int = 0) -> void:
	Save.flush()
	Audio.shutdown()
	Engine.time_scale = 1.0
	# take the interface down first: nothing may draw text once the fonts are released
	if _host != null:
		_host.visible = false
	if _modal_host != null:
		_modal_host.visible = false
	# give the audio thread a moment of real time to let go of its streams
	var until := Time.get_ticks_msec() + 120
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	UI.release()
	get_tree().quit(exit_code)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		handle_back()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			handle_back()
		NOTIFICATION_APPLICATION_PAUSED:
			pause()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if not args.has("bot"):
				pause()


# ---- modals -----------------------------------------------------------------------
func push_modal(m: KitModal) -> KitModal:
	_modals.append(m)
	_modal_host.add_child(m)
	m.closed.connect(func(_r: String) -> void: _modals.erase(m))
	return m


func modal_count() -> int:
	return _modals.size()


func top_modal() -> KitModal:
	return _modals.back() if not _modals.is_empty() else null


func _close_all_modals() -> void:
	for m in _modals.duplicate():
		if is_instance_valid(m):
			m.close("navigate")
	_modals.clear()


## Yes/no dialog. Usage: `if await App.confirm("Restart?", "This run will be lost."):`
func confirm(title: String, text: String, yes: String = "OK", no: String = "Cancel", danger: bool = false) -> bool:
	var m := KitModal.new(title)
	m.name = "ConfirmModal"
	if not text.is_empty():
		m.add_text(text)
	m.add_button(yes, "danger" if danger else "primary", "yes")
	m.add_button(no, "secondary", "no")
	push_modal(m)
	var result: String = await m.closed
	return result == "yes"


## Small message that fades away by itself.
func toast(text: String, secs: float = 1.8) -> void:
	if _modal_host == null:
		return
	if _toast != null and is_instance_valid(_toast):
		_toast.queue_free()
	_toast = UI.card(14.0, UI.pal["surface_alt"])
	_toast.name = "Toast"
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text, 16)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = minf(300.0, viewport_size().x - 80.0)
	_toast.add_child(l)
	_modal_host.add_child(_toast)
	_toast.reset_size()
	var top: float = safe_margins()["top"]
	_toast.position = Vector2((viewport_size().x - _toast.size.x) * 0.5, top + 84.0)
	_toast.modulate.a = 0.0
	var t := _toast.create_tween()  # bound to the toast: it dies with it
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(_toast, "modulate:a", 1.0, 0.15)
	t.tween_interval(secs)
	t.tween_property(_toast, "modulate:a", 0.0, 0.25)
	t.tween_callback(_toast.queue_free)


# ---- device helpers ------------------------------------------------------------------
func viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size


## Safe-area insets in logical (viewport) units: {left, top, right, bottom}.
func safe_margins() -> Dictionary:
	if not _safe_override.is_empty():
		return _safe_override
	var zero := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if not OS.has_feature("mobile"):
		return zero
	var win := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0.0 or win.y <= 0.0 or safe.size.x <= 0 or safe.size.y <= 0:
		return zero
	var scale := viewport_size() / win
	return {
		"left": clampf(float(safe.position.x), 0.0, win.x * 0.2) * scale.x,
		"top": clampf(float(safe.position.y), 0.0, win.y * 0.2) * scale.y,
		"right": clampf(win.x - float(safe.end.x), 0.0, win.x * 0.2) * scale.x,
		"bottom": clampf(win.y - float(safe.end.y), 0.0, win.y * 0.2) * scale.y,
	}


func reduced_motion() -> bool:
	return bool(Save.setting("reduced_motion", false))


func haptic(msec: int = 15) -> void:
	if not bool(Save.setting("haptics", true)):
		return
	haptic_count += 1
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(msec)


func _process(delta: float) -> void:
	clock.tick(delta)  # runs while paused too: time passes behind a pause menu, as it does on a device
	if _debug != null and _debug.visible:
		var tail := state_log.slice(maxi(0, state_log.size() - 5))
		_debug.text = "state %s | screen %s | %d fps%s\n%s" % [state, screen_name, Engine.get_frames_per_second(), " | PAUSED" if get_tree().paused else "", "\n".join(tail)]
