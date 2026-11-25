class_name Fx
extends RefCounted
## Small juice helpers. Everything here respects the "Reduce motion" setting.


## Quick scale punch on a Control/Node2D (e.g. when a counter changes).
static func punch(node: CanvasItem, amount: float = 0.18, secs: float = 0.22) -> void:
	if node == null or not node.is_inside_tree() or App.reduced_motion():
		return
	if node is Control:
		(node as Control).pivot_offset = (node as Control).size * 0.5
	var t := node.create_tween()
	t.tween_property(node, "scale", Vector2.ONE * (1.0 + amount), secs * 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(node, "scale", Vector2.ONE, secs * 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Fade + slide a control in from below (menus, result rows).
static func rise_in(node: Control, delay: float = 0.0, distance: float = 24.0, secs: float = 0.28) -> void:
	if node == null:
		return
	if App.reduced_motion():
		node.modulate.a = 1.0
		return
	node.modulate.a = 0.0
	var t := node.create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_interval(delay)
	t.tween_callback(func() -> void: node.position.y += distance)
	t.tween_property(node, "modulate:a", 1.0, secs * 0.6)
	t.parallel().tween_property(node, "position:y", -distance, secs).as_relative().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Floating "+10" style text that rises and fades. `parent` should be a
## CanvasItem in the same coordinate space as `pos`.
static func float_text(parent: Node, pos: Vector2, text: String, color: Color, size: float = 22.0, rise: float = 46.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var l := UI.label(text, size, color, true)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("outline_size", 6)
	l.z_index = 50
	parent.add_child(l)
	l.reset_size()
	# never wider than the screen: long banners shrink to fit narrow phones and larger text
	var room := App.viewport_size().x - 24.0
	if l.size.x > room and room > 40.0:
		l.add_theme_font_size_override("font_size", maxi(11, int(floor(float(l.get_theme_font_size("font_size")) * room / l.size.x))))
		l.reset_size()
	l.position = pos - l.size * 0.5
	if parent is Control and (parent as Control).global_position.length() < 1.0:
		l.position.x = clampf(l.position.x, 8.0, maxf(8.0, App.viewport_size().x - l.size.x - 8.0))
	var t := l.create_tween()
	var secs := 0.5 if App.reduced_motion() else 0.8
	t.tween_property(l, "position:y", l.position.y - (0.0 if App.reduced_motion() else rise), secs).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(l, "modulate:a", 0.0, secs * 0.5).set_delay(secs * 0.5)
	t.tween_callback(l.queue_free)


## Brief slow motion (skipped entirely with Reduce motion on).
static func slowmo(tree: SceneTree, scale: float = 0.35, real_secs: float = 0.5) -> void:
	if App.reduced_motion() or tree == null:
		return
	Engine.time_scale = scale
	var timer := tree.create_timer(real_secs, true, false, true)  # ignores time scale
	timer.timeout.connect(func() -> void: Engine.time_scale = 1.0)


## Decaying shake offset for cameras/layers: call each frame with the time left.
static func shake_offset(time_left: float, duration: float, strength: float) -> Vector2:
	if App.reduced_motion() or time_left <= 0.0 or duration <= 0.0:
		return Vector2.ZERO
	var k := time_left / duration
	return Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength * k * k
