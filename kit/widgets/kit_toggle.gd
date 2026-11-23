class_name KitToggle
extends Control
## On/off switch. State is shown by knob position and a check mark, not only by colour.

signal toggled(on: bool)

var on: bool = false:
	set(v):
		if on == v:
			return
		on = v
		_animate()

var _t: float = 0.0
var _tween: Tween


func _init(p_on: bool = false) -> void:
	on = p_on
	_t = 1.0 if p_on else 0.0
	custom_minimum_size = Vector2(72, UI.MIN_TOUCH)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		on = not on
		Audio.play("toggle_on" if on else "toggle_off")
		App.haptic(10)
		toggled.emit(on)
		accept_event()


func _animate() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var target := 1.0 if on else 0.0
	if not is_inside_tree() or App.reduced_motion():
		_t = target
		queue_redraw()
		return
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(_set_t, _t, target, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_t(v: float) -> void:
	_t = v
	queue_redraw()


func _draw() -> void:
	var w := 60.0
	var h := 34.0
	var r := Rect2((size.x - w) * 0.5, (size.y - h) * 0.5, w, h)
	var off_col: Color = UI.pal["outline"]
	var on_col: Color = UI.pal["primary"]
	Draw.rounded_rect(self, r, off_col.lerp(on_col, _t), h * 0.5)
	var knob := Vector2(r.position.x + h * 0.5 + (w - h) * _t, r.position.y + h * 0.5)
	draw_circle(knob + Vector2(0, 1.5), h * 0.5 - 4.0, Color(0, 0, 0, 0.18))
	draw_circle(knob, h * 0.5 - 4.0, UI.pal["text"])
	if _t > 0.5:
		var c: Color = Draw.alpha(UI.pal["on_primary"], (_t - 0.5) * 2.0)
		draw_polyline(PackedVector2Array([knob + Vector2(-5, 0), knob + Vector2(-1.5, 3.5), knob + Vector2(5, -3.5)]), c, 2.4, true)
