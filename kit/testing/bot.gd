class_name Bot
extends Node
## Scripted play-tester. It drives the real game with real touch events,
## captures screenshots as evidence and fails on any engine/script error.
##
## Launch (debug builds only):
##   godot --path . --fixed-fps 60 --resolution 390x844 -- \
##         --bot=res://tests/bot_smoke.gd --shots=/abs/output/dir --save=user://bot_save.json
##
## Subclass and override `run()`. All positions are logical viewport coordinates.

var shots_dir: String = ""
var failures: PackedStringArray = PackedStringArray()
var steps: PackedStringArray = PackedStringArray()
var trap: ErrorTrap

var _shot_index: int = 0
var _down: Dictionary = {}


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	shots_dir = str(App.args.get("shots", ""))
	if not shots_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(shots_dir)
	trap = ErrorTrap.new()
	OS.add_logger(trap)
	_start.call_deferred()


func _start() -> void:
	await wait_frames(4)
	await wait_until(func() -> bool: return not App.transitioning, 5.0)
	await run()
	_finish()


## Override with the scenario.
func run() -> void:
	pass


# ---- touch input --------------------------------------------------------------
func _to_window(logical: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * logical


func touch_down(pos: Vector2, index: int = 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = _to_window(pos)
	ev.pressed = true
	_down[index] = pos
	Input.parse_input_event(ev)


func touch_move(pos: Vector2, index: int = 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = _to_window(pos)
	var prev: Vector2 = _down.get(index, pos)
	ev.relative = _to_window(pos) - _to_window(prev)
	_down[index] = pos
	Input.parse_input_event(ev)


func touch_up(pos: Vector2, index: int = 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = _to_window(pos)
	ev.pressed = false
	_down.erase(index)
	Input.parse_input_event(ev)


func tap(pos: Vector2, hold_secs: float = 0.05) -> void:
	touch_down(pos)
	await wait(hold_secs)
	touch_up(pos)
	await wait_frames(2)


func hold(pos: Vector2, secs: float) -> void:
	touch_down(pos)
	await wait(secs)
	touch_up(pos)
	await wait_frames(1)


func drag(from: Vector2, to: Vector2, secs: float = 0.3, segments: int = 12) -> void:
	touch_down(from)
	await wait_frames(1)
	for i in range(1, segments + 1):
		touch_move(from.lerp(to, float(i) / float(segments)))
		await wait(secs / float(segments))
	touch_up(to)
	await wait_frames(2)


## Taps the centre of a named Control anywhere in the tree. Fails if missing/hidden.
func tap_node(node_name: String, timeout: float = 4.0) -> bool:
	var c := await wait_for(node_name, timeout)
	if c == null:
		return false
	if c is BaseButton and (c as BaseButton).disabled:
		fail("'%s' is disabled" % node_name)
		return false
	await tap((c as Control).get_global_rect().get_center())
	return true


# ---- waiting -----------------------------------------------------------------
func wait(secs: float) -> void:
	await get_tree().create_timer(maxf(secs, 0.0), true, false, false).timeout


func wait_frames(count: int = 1) -> void:
	for i in count:
		await get_tree().process_frame


func wait_until(cond: Callable, timeout: float = 5.0) -> bool:
	var frames_left := int(timeout * 60.0)
	while frames_left > 0:
		if cond.call():
			return true
		await get_tree().process_frame
		frames_left -= 1
	return bool(cond.call())


func wait_state(state: String, timeout: float = 6.0) -> bool:
	var reached := await wait_until(func() -> bool: return App.state == state and not App.transitioning, timeout)
	if not reached:
		fail("timed out waiting for state %s (state is %s, screen %s)" % [state, App.state, App.screen_name])
	return reached


func wait_screen(screen: String, timeout: float = 6.0) -> bool:
	var reached := await wait_until(func() -> bool: return App.screen_name == screen and not App.transitioning, timeout)
	if not reached:
		fail("timed out waiting for screen %s (screen is %s)" % [screen, App.screen_name])
	return reached


## Waits for a visible Control with this node name; returns it (or null + failure).
func wait_for(node_name: String, timeout: float = 4.0) -> Control:
	var found: Array = [null]
	await wait_until(func() -> bool:
		found[0] = find(node_name)
		return found[0] != null, timeout)
	if found[0] == null:
		fail("control '%s' not found/visible" % node_name)
	return found[0]


## Visible Control with this name, or null.
func find(node_name: String) -> Control:
	for n in get_tree().root.find_children(node_name, "Control", true, false):
		var c := n as Control
		if c.is_visible_in_tree() and not c.is_queued_for_deletion():
			return c
	return null


# ---- evidence ----------------------------------------------------------------
func step(msg: String) -> void:
	steps.append(msg)
	print("[bot] ", msg)


func expect(cond: bool, msg: String) -> bool:
	if cond:
		steps.append("ok: " + msg)
	else:
		fail(msg)
	return cond


func fail(msg: String) -> void:
	failures.append(msg)
	steps.append("FAIL: " + msg)
	print("[bot] FAIL: ", msg)


## Saves a screenshot named NN_label.png into the shots directory.
func shot(label: String) -> void:
	if shots_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_shot_index += 1
	var path := shots_dir.path_join("%02d_%s.png" % [_shot_index, label])
	img.save_png(path)
	steps.append("shot: " + path.get_file())


## Checks that every visible, enabled button is on screen and big enough to touch.
func audit_touch_targets(min_size: float = 44.0) -> void:
	var vp := App.viewport_size()
	var view := Rect2(Vector2.ZERO, vp).grow(1.0)
	for n in get_tree().root.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if not b.is_visible_in_tree() or b.disabled:
			continue
		var r := b.get_global_rect()
		if not view.encloses(r):
			fail("button '%s' is partly off-screen: %s (viewport %s)" % [b.name, r, vp])
		if r.size.x < min_size or r.size.y < min_size:
			fail("button '%s' is too small to touch: %s" % [b.name, r.size])


func _finish() -> void:
	for e in trap.snapshot_errors():
		failures.append("engine error: " + e)
	OS.remove_logger(trap)
	var report := {
		"bot": str(App.args.get("bot", "")),
		"viewport": [App.viewport_size().x, App.viewport_size().y],
		"window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"passed": failures.is_empty(),
		"failures": Array(failures),
		"steps": Array(steps),
		"state_log": App.state_log,
		"warnings": Array(trap.warnings),
	}
	if not shots_dir.is_empty():
		var f := FileAccess.open(shots_dir.path_join("report.json"), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "  "))
			f.close()
	print("[bot] %s - %d steps, %d failures" % ["PASS" if failures.is_empty() else "FAIL", steps.size(), failures.size()])
	for fl in failures:
		print("[bot]   - ", fl)
	Save.flush()
	get_tree().quit(0 if failures.is_empty() else 1)
