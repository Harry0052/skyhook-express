class_name KitBar
extends Control
## Rounded progress / meter bar (value 0..1). Optional tick marks make levels
## readable without relying on colour.

var value: float = 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()
var fill: Color = Color.WHITE:
	set(v):
		fill = v
		queue_redraw()
var track: Color = Color(1, 1, 1, 0.15):
	set(v):
		track = v
		queue_redraw()
var ticks: int = 0


func _init(p_value: float = 0.0, p_fill: Variant = null, height: float = 14.0) -> void:
	value = p_value
	fill = p_fill if p_fill != null else UI.pal["primary"]
	custom_minimum_size = Vector2(60, height)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := size.y * 0.5
	Draw.rounded_rect(self, Rect2(Vector2.ZERO, size), track, r)
	if value > 0.0:
		var w := maxf(size.y, size.x * value)
		Draw.rounded_rect(self, Rect2(0, 0, w, size.y), fill, r)
	for i in range(1, ticks):
		var x := size.x * float(i) / float(ticks)
		draw_line(Vector2(x, 2), Vector2(x, size.y - 2), Color(0, 0, 0, 0.3), 1.5)
