class_name StampIcon
extends Control
## The delivery-stamp currency icon: a little perforated postage stamp.

var tint: Color = Pal.AMBER


func _init(px: float = 24.0, p_tint: Color = Pal.AMBER) -> void:
	tint = p_tint
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _draw() -> void:
	paint(self, size * 0.5, minf(size.x, size.y), tint)


static func paint(ci: CanvasItem, center: Vector2, px: float, color: Color) -> void:
	var s := px / 24.0
	var r := Rect2(center - Vector2(9, 10) * s, Vector2(18, 20) * s)
	Draw.rounded_rect(ci, r, color, 2.5 * s)
	for i in 4:  # perforations
		var t := (float(i) + 0.5) / 4.0
		ci.draw_circle(Vector2(lerpf(r.position.x, r.end.x, t), r.position.y), 1.5 * s, Pal.NAVY)
		ci.draw_circle(Vector2(lerpf(r.position.x, r.end.x, t), r.end.y), 1.5 * s, Pal.NAVY)
		ci.draw_circle(Vector2(r.position.x, lerpf(r.position.y, r.end.y, t)), 1.5 * s, Pal.NAVY)
		ci.draw_circle(Vector2(r.end.x, lerpf(r.position.y, r.end.y, t)), 1.5 * s, Pal.NAVY)
	Draw.star(ci, center, 5.6 * s, Pal.NAVY)
