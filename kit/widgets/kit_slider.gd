class_name KitSlider
extends Control
## Horizontal 0..1 slider with a large thumb; drag anywhere on the track.

signal changed(value: float)
signal released(value: float)

var value: float = 0.5:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()

var _dragging: bool = false
const PAD := 16.0


func _init(p_value: float = 0.5) -> void:
	value = p_value
	custom_minimum_size = Vector2(150, UI.MIN_TOUCH)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_x(event.position.x)
		else:
			released.emit(value)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_x(event.position.x)
		accept_event()


func _set_from_x(x: float) -> void:
	var v := clampf((x - PAD) / maxf(1.0, size.x - PAD * 2.0), 0.0, 1.0)
	if not is_equal_approx(v, value):
		value = v
		changed.emit(value)


func _draw() -> void:
	var y := size.y * 0.5
	var x0 := PAD
	var x1 := size.x - PAD
	Draw.capsule(self, Vector2(x0, y), Vector2(x1, y), 8.0, UI.pal["outline"])
	var x := lerpf(x0, x1, value)
	if value > 0.0:
		Draw.capsule(self, Vector2(x0, y), Vector2(x, y), 8.0, UI.pal["primary"])
	draw_circle(Vector2(x, y + 1.5), 13.0, Color(0, 0, 0, 0.2))
	draw_circle(Vector2(x, y), 13.0, UI.pal["text"])
	draw_circle(Vector2(x, y), 5.0, UI.pal["primary"])
