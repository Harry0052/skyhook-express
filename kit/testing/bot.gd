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
		return null
	# Dialogs lay out and animate in over a few frames: wait until the control
	# has stopped moving, as a person would, before reporting where it is.
	var c: Control = found[0]
	var last := c.get_global_rect()
	var steady := 0
	for i in 90:
		await get_tree().process_frame
		if not is_instance_valid(c) or _in_closing_modal(c):
			fail("control '%s' disappeared before it could be used" % node_name)
			return null
		var now := c.get_global_rect()
		steady = steady + 1 if now.is_equal_approx(last) and c.get_global_transform().get_scale().is_equal_approx(Vector2.ONE) else 0
		last = now
		if steady >= 6:
			break
	return c if is_instance_valid(c) else null


## Visible Control with this name, or null.
func find(node_name: String) -> Control:
	for n in get_tree().root.find_children(node_name, "Control", true, false):
		var c := n as Control
		if c.is_visible_in_tree() and not c.is_queued_for_deletion() and not _in_closing_modal(c):
			return c
	return null


func _in_closing_modal(c: Control) -> bool:
	var p: Node = c
	while p != null:
		if p is KitModal and (p as KitModal).is_closing():
			return true
		p = p.get_parent()
	return false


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


## Store-quality screenshot: freezes the game, renders one frame at `pixels`
## (e.g. 1290x2796 for a 6.7" iPhone listing) and restores the window. Run the
## bot at the same aspect ratio so the layout is identical, only sharper.
func shot_hires(label: String, pixels: Vector2i, out_dir: String = "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var win := get_window()
	var old_size := win.size
	var was_paused := get_tree().paused
	get_tree().paused = true
	win.size = pixels
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := out_dir if not out_dir.is_empty() else shots_dir
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png(dir.path_join(label + ".png"))
	steps.append("hires shot: %s.png %dx%d" % [label, img.get_width(), img.get_height()])
	win.size = old_size
	for i in 3:
		await get_tree().process_frame
	get_tree().paused = was_paused


## Checks that every visible, enabled button is on screen and big enough to touch.
func audit_touch_targets(min_size: float = 44.0) -> void:
	var vp := App.viewport_size()
	# buttons have to stay clear of the notch and the home indicator, not just on the glass
	var m := App.safe_margins()
	var view := Rect2(float(m["left"]), float(m["top"]), vp.x - float(m["left"]) - float(m["right"]), vp.y - float(m["top"]) - float(m["bottom"])).grow(1.0)
	var lists_checked := {}
	for n in get_tree().root.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if not b.is_visible_in_tree() or b.disabled:
			continue
		var r := b.get_global_rect()
		var list := _scroll_parent(b)
		if list != null:
			# Inside a scrolling list a button may be clipped (it is reached by
			# scrolling); what must fit on screen is the list itself.
			if not lists_checked.has(list):
				lists_checked[list] = true
				if not view.encloses(list.get_global_rect()):
					fail("scrolling list '%s' is partly off-screen: %s (viewport %s)" % [list.name, list.get_global_rect(), vp])
		elif not view.encloses(r):
			fail("button '%s' is partly off-screen or outside the safe area: %s (safe area %s)" % [b.name, r, view.grow(-1.0)])
		if r.size.x < min_size or r.size.y < min_size:
			fail("button '%s' is too small to touch: %s" % [b.name, r.size])


## Whole-screen layout audit: touch targets, scrolling lists and text. Use it
## on screens that are standing still (menus, dialogs, results).
func audit_layout(min_size: float = 44.0) -> void:
	var failed_before := failures.size()
	audit_touch_targets(min_size)
	var vp := App.viewport_size()
	var view := Rect2(Vector2.ZERO, vp).grow(1.5)
	for n in get_tree().root.find_children("*", "ScrollContainer", true, false):
		var list := n as ScrollContainer
		if not list.is_visible_in_tree() or _in_closing_modal(list):
			continue
		if not view.encloses(list.get_global_rect()):
			fail("scrolling list '%s' is partly off-screen: %s (viewport %s)" % [list.name, list.get_global_rect(), vp])
		if list.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			for child in list.get_children():
				if child is Control and not (child is ScrollBar) and (child as Control).size.x > list.size.x + 1.0:
					fail("the content of list '%s' is wider than the list (%.0f > %.0f px): its right edge is cut off" % [list.name, (child as Control).size.x, list.size.x])
	for n in get_tree().root.find_children("*", "Label", true, false):
		var label := n as Label
		if not label.is_visible_in_tree() or label.text.is_empty() or label.name == "DebugOverlay":
			continue
		if _scroll_parent(label) != null or _in_closing_modal(label) or label.get_global_transform().get_scale().x < 0.99:
			continue
		if not view.encloses(label.get_global_rect()):
			fail("text '%s' is partly off-screen: %s (viewport %s)" % [label.text.left(40), label.get_global_rect(), vp])
	if failures.size() > failed_before:
		_explain_overflow()


## Printed with a failed audit: which controls ask for more width than the screen has. One of them
## is what pushes everything else off the edge (a long title, a row of buttons, a label that cannot wrap).
func _explain_overflow() -> void:
	var vp := App.viewport_size()
	var root: Node = App.top_modal() if App.top_modal() != null else App.current
	if root == null:
		return
	var m := App.safe_margins()
	var room := vp.x - float(m["left"]) - float(m["right"]) - 24.0
	var wide: Array[Control] = []
	for n in root.find_children("*", "Control", true, false):
		var c := n as Control
		if c.is_visible_in_tree() and _scroll_parent(c) == null and c.get_combined_minimum_size().x > room:
			wide.append(c)
	var shown := 0
	for c in wide:
		var deepest := true
		for child in c.get_children():
			if child is Control and wide.has(child):
				deepest = false
		if not deepest or shown >= 4:
			continue
		shown += 1
		var what := ""
		if c is Label:
			what = " text '%s'" % (c as Label).text.left(40)
		elif c is Button:
			what = " text '%s'" % (c as Button).text.left(40)
		var parts: PackedStringArray = []
		for child in c.get_children():
			if child is Control and (child as Control).visible:
				parts.append("%s %.0f" % [child.name, (child as Control).get_combined_minimum_size().x])
		print("[bot]   too wide: %s '%s'%s needs %.0f px, the screen has room for %.0f%s" % [c.get_class(), c.name, what, c.get_combined_minimum_size().x, room, "" if parts.is_empty() else " (children: %s)" % ", ".join(parts)])
	var tall: Control = null
	if root is Control:
		for child in root.get_children():
			if child is Control and (child as Control).visible and (child as Control).get_combined_minimum_size().y > vp.y - float(m["top"]) - float(m["bottom"]):
				tall = child
	if tall != null:
		print("[bot]   too tall: '%s' needs %.0f px of height, the safe area has %.0f" % [tall.name, tall.get_combined_minimum_size().y, vp.y - float(m["top"]) - float(m["bottom"])])


func _scroll_parent(c: Control) -> ScrollContainer:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return p
		p = p.get_parent()
	return null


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
	App.quit_app(0 if failures.is_empty() else 1)
