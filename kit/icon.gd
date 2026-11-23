class_name KitIcon
extends Control
## Procedurally drawn icon (no image assets). Drawn in a 24x24 design box and
## scaled to the control's size, so it is crisp at any resolution.

@export var icon: String = "play":
	set(v):
		icon = v
		queue_redraw()
@export var color: Color = Color.WHITE:
	set(v):
		color = v
		queue_redraw()


func _init(p_icon: String = "play", p_color: Color = Color.WHITE, p_size: float = 24.0) -> void:
	icon = p_icon
	color = p_color
	custom_minimum_size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y) / 24.0
	var off := (size - Vector2(24, 24) * s) * 0.5
	draw_set_transform(off, 0.0, Vector2(s, s))
	paint(self, icon, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Draws `name` into a 24x24 box at the current transform of `ci`.
static func paint(ci: CanvasItem, name: String, c: Color) -> void:
	var w := 2.4
	match name:
		"play":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(8, 4.5), Vector2(20, 12), Vector2(8, 19.5)]), c)
		"pause":
			Draw.rounded_rect(ci, Rect2(6, 5, 4.2, 14), c, 1.6)
			Draw.rounded_rect(ci, Rect2(13.8, 5, 4.2, 14), c, 1.6)
		"home":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(12, 3.5), Vector2(21, 11.5), Vector2(18.5, 11.5), Vector2(18.5, 20), Vector2(14, 20), Vector2(14, 14.5), Vector2(10, 14.5), Vector2(10, 20), Vector2(5.5, 20), Vector2(5.5, 11.5), Vector2(3, 11.5)]), c)
		"gear":
			for i in 8:
				var a := TAU * float(i) / 8.0
				ci.draw_line(Vector2(12, 12) + Vector2(cos(a), sin(a)) * 6.0, Vector2(12, 12) + Vector2(cos(a), sin(a)) * 9.6, c, 3.4, true)
			ci.draw_arc(Vector2(12, 12), 5.2, 0.0, TAU, 32, c, 3.6, true)
		"retry":
			ci.draw_arc(Vector2(12, 12.5), 7.0, deg_to_rad(-60.0), deg_to_rad(220.0), 28, c, w, true)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(11.5, 2.2), Vector2(18.8, 5.6), Vector2(12.6, 10.0)]), c)
		"back":
			ci.draw_polyline(PackedVector2Array([Vector2(14.5, 5), Vector2(7.5, 12), Vector2(14.5, 19)]), c, w + 0.4, true)
			_caps(ci, [Vector2(14.5, 5), Vector2(7.5, 12), Vector2(14.5, 19)], w + 0.4, c)
		"forward":
			ci.draw_polyline(PackedVector2Array([Vector2(9.5, 5), Vector2(16.5, 12), Vector2(9.5, 19)]), c, w + 0.4, true)
			_caps(ci, [Vector2(9.5, 5), Vector2(16.5, 12), Vector2(9.5, 19)], w + 0.4, c)
		"close":
			Draw.capsule(ci, Vector2(6, 6), Vector2(18, 18), w + 0.4, c)
			Draw.capsule(ci, Vector2(18, 6), Vector2(6, 18), w + 0.4, c)
		"check":
			ci.draw_polyline(PackedVector2Array([Vector2(5, 12.5), Vector2(10, 17.5), Vector2(19, 7)]), c, w + 0.6, true)
			_caps(ci, [Vector2(5, 12.5), Vector2(10, 17.5), Vector2(19, 7)], w + 0.6, c)
		"lock":
			ci.draw_arc(Vector2(12, 10), 4.2, PI, TAU, 16, c, w, true)
			Draw.rounded_rect(ci, Rect2(5.5, 10, 13, 10.5), c, 2.4)
		"star":
			Draw.star(ci, Vector2(12, 12.6), 9.6, c)
		"star_empty":
			var pts := Draw.star_points(Vector2(12, 12.6), 9.0)
			pts.append(pts[0])
			ci.draw_polyline(pts, c, 1.8, true)
		"sound_on", "sound_off":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(3.5, 9.5), Vector2(7.5, 9.5), Vector2(12.5, 5), Vector2(12.5, 19), Vector2(7.5, 14.5), Vector2(3.5, 14.5)]), c)
			if name == "sound_on":
				ci.draw_arc(Vector2(12.5, 12), 4.0, -0.9, 0.9, 10, c, 2.0, true)
				ci.draw_arc(Vector2(12.5, 12), 7.6, -0.9, 0.9, 14, c, 2.0, true)
			else:
				Draw.capsule(ci, Vector2(15.5, 9), Vector2(21, 15), 2.0, c)
				Draw.capsule(ci, Vector2(21, 9), Vector2(15.5, 15), 2.0, c)
		"music":
			Draw.ellipse(ci, Vector2(7.6, 17.4), Vector2(3.4, 2.7), c)
			Draw.ellipse(ci, Vector2(17.2, 15.4), Vector2(3.4, 2.7), c)
			ci.draw_line(Vector2(10.2, 17.4), Vector2(10.2, 6.2), c, 2.0, true)
			ci.draw_line(Vector2(19.8, 15.4), Vector2(19.8, 4.2), c, 2.0, true)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(9.2, 5.2), Vector2(20.8, 3.0), Vector2(20.8, 6.6), Vector2(9.2, 8.8)]), c)
		"heart":
			Draw.heart(ci, Vector2(12, 12), 19.0, c)
		"trophy":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(7, 4), Vector2(17, 4), Vector2(16.4, 11), Vector2(12, 14.6), Vector2(7.6, 11)]), c)
			ci.draw_arc(Vector2(7.2, 7.4), 3.0, PI * 0.5, PI * 1.5, 10, c, 1.8, true)
			ci.draw_arc(Vector2(16.8, 7.4), 3.0, -PI * 0.5, PI * 0.5, 10, c, 1.8, true)
			ci.draw_rect(Rect2(11, 14, 2, 3.4), c)
			Draw.rounded_rect(ci, Rect2(7.5, 17.2, 9, 3), c, 1.2)
		"book":
			Draw.rounded_rect(ci, Rect2(4, 5, 7.4, 14.5), c, 1.4)
			Draw.rounded_rect(ci, Rect2(12.6, 5, 7.4, 14.5), c, 1.4)
		"info":
			ci.draw_arc(Vector2(12, 12), 8.6, 0.0, TAU, 36, c, 2.0, true)
			ci.draw_circle(Vector2(12, 7.8), 1.4, c)
			Draw.capsule(ci, Vector2(12, 11.2), Vector2(12, 16.6), 2.4, c)
		"question":
			ci.draw_arc(Vector2(12, 9), 4.0, PI * 1.05, PI * 2.45, 16, c, w, true)
			Draw.capsule(ci, Vector2(12, 13), Vector2(12, 14.6), w, c)
			ci.draw_circle(Vector2(12, 18.8), 1.6, c)
		"bulb":
			ci.draw_circle(Vector2(12, 9.6), 6.0, c)
			Draw.rounded_rect(ci, Rect2(9.2, 14.2, 5.6, 3.4), c, 1.0)
			Draw.rounded_rect(ci, Rect2(10, 18.4, 4, 2.2), c, 1.0)
		"arrow_right":
			Draw.capsule(ci, Vector2(4.5, 12), Vector2(18, 12), w, c)
			ci.draw_polyline(PackedVector2Array([Vector2(13, 6.5), Vector2(19, 12), Vector2(13, 17.5)]), c, w, true)
		"arrow_left":
			Draw.capsule(ci, Vector2(19.5, 12), Vector2(6, 12), w, c)
			ci.draw_polyline(PackedVector2Array([Vector2(11, 6.5), Vector2(5, 12), Vector2(11, 17.5)]), c, w, true)
		"arrow_up":
			Draw.capsule(ci, Vector2(12, 19.5), Vector2(12, 6), w, c)
			ci.draw_polyline(PackedVector2Array([Vector2(6.5, 11), Vector2(12, 5), Vector2(17.5, 11)]), c, w, true)
		"arrow_down":
			Draw.capsule(ci, Vector2(12, 4.5), Vector2(12, 18), w, c)
			ci.draw_polyline(PackedVector2Array([Vector2(6.5, 13), Vector2(12, 19), Vector2(17.5, 13)]), c, w, true)
		"plus":
			Draw.capsule(ci, Vector2(12, 5), Vector2(12, 19), w + 0.4, c)
			Draw.capsule(ci, Vector2(5, 12), Vector2(19, 12), w + 0.4, c)
		"minus":
			Draw.capsule(ci, Vector2(5, 12), Vector2(19, 12), w + 0.4, c)
		"vibrate":
			Draw.rounded_rect(ci, Rect2(8, 4, 8, 16), c, 2.0)
			Draw.capsule(ci, Vector2(4.6, 8.5), Vector2(4.6, 15.5), 1.8, c)
			Draw.capsule(ci, Vector2(19.4, 8.5), Vector2(19.4, 15.5), 1.8, c)
		"undo":
			ci.draw_arc(Vector2(12.5, 13), 6.4, deg_to_rad(-150.0), deg_to_rad(90.0), 22, c, w, true)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(2.6, 9.4), Vector2(10.4, 6.4), Vector2(8.6, 14.0)]), c)
		"shirt":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(8.5, 4), Vector2(10, 4), Vector2(12, 6), Vector2(14, 4), Vector2(15.5, 4), Vector2(21, 8), Vector2(18.6, 11.6), Vector2(16.6, 10.4), Vector2(16.6, 20), Vector2(7.4, 20), Vector2(7.4, 10.4), Vector2(5.4, 11.6), Vector2(3, 8)]), c)
		"grid":
			for gx in 2:
				for gy in 2:
					Draw.rounded_rect(ci, Rect2(4.5 + gx * 8.2, 4.5 + gy * 8.2, 6.8, 6.8), c, 1.6)
		"list":
			for i in 3:
				ci.draw_circle(Vector2(5.5, 6.5 + i * 5.5), 1.5, c)
				Draw.capsule(ci, Vector2(9.5, 6.5 + i * 5.5), Vector2(19.5, 6.5 + i * 5.5), 2.2, c)
		"trash":
			Draw.rounded_rect(ci, Rect2(6.5, 8, 11, 12.5), c, 1.6)
			Draw.capsule(ci, Vector2(4.8, 6), Vector2(19.2, 6), 2.0, c)
			Draw.rounded_rect(ci, Rect2(9.6, 3, 4.8, 2.4), c, 0.8)
		"eye":
			ci.draw_arc(Vector2(12, 17.5), 10.0, deg_to_rad(-145.0), deg_to_rad(-35.0), 18, c, 2.0, true)
			ci.draw_arc(Vector2(12, 6.5), 10.0, deg_to_rad(35.0), deg_to_rad(145.0), 18, c, 2.0, true)
			ci.draw_circle(Vector2(12, 12), 3.2, c)
		"skip":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(4, 6), Vector2(11.5, 12), Vector2(4, 18)]), c)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(11.5, 6), Vector2(19, 12), Vector2(11.5, 18)]), c)
			Draw.rounded_rect(ci, Rect2(19, 6, 2.2, 12), c, 0.8)
		"motion":
			for i in 3:
				var y := 7.0 + i * 5.0
				ci.draw_polyline(PackedVector2Array([Vector2(4, y), Vector2(8, y - 2), Vector2(12, y), Vector2(16, y + 2), Vector2(20, y)]), c, 2.0, true)
		"text":
			ci.draw_polyline(PackedVector2Array([Vector2(3.5, 19), Vector2(8.5, 5), Vector2(13.5, 19)]), c, w, true)
			ci.draw_line(Vector2(5.6, 14), Vector2(11.4, 14), c, 2.0, true)
			ci.draw_arc(Vector2(18, 15.5), 3.2, 0.0, TAU, 18, c, 2.0, true)
			ci.draw_line(Vector2(21.3, 11.6), Vector2(21.3, 19), c, 2.0, true)
		"shield":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(12, 3), Vector2(19.5, 6), Vector2(19.5, 12), Vector2(16.8, 17.4), Vector2(12, 21), Vector2(7.2, 17.4), Vector2(4.5, 12), Vector2(4.5, 6)]), c)
		"doc":
			Draw.rounded_rect(ci, Rect2(5.5, 3.5, 13, 17), c, 2.0)
		"hand":
			Draw.capsule(ci, Vector2(10.6, 4.6), Vector2(10.6, 13), 3.4, c)
			Draw.rounded_rect(ci, Rect2(8.9, 10, 9.6, 10.5), c, 3.4)
			Draw.capsule(ci, Vector2(8.4, 13.4), Vector2(6.2, 11.4), 3.0, c)
		"clock":
			ci.draw_arc(Vector2(12, 12), 8.6, 0.0, TAU, 36, c, 2.0, true)
			ci.draw_polyline(PackedVector2Array([Vector2(12, 7), Vector2(12, 12), Vector2(15.6, 14.2)]), c, 2.0, true)
		"flag":
			Draw.capsule(ci, Vector2(6.5, 4), Vector2(6.5, 20.5), 2.2, c)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(7.6, 4.6), Vector2(19.5, 8.2), Vector2(7.6, 12.6)]), c)
		"map":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(3.5, 6), Vector2(9, 4), Vector2(15, 6), Vector2(20.5, 4), Vector2(20.5, 18), Vector2(15, 20), Vector2(9, 18), Vector2(3.5, 20)]), c)
		"pin":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(12, 21), Vector2(6.2, 11.6), Vector2(17.8, 11.6)]), c)
			ci.draw_circle(Vector2(12, 9.4), 6.2, c)
		_:
			ci.draw_arc(Vector2(12, 12), 8.0, 0.0, TAU, 24, c, 2.0, true)


static func _caps(ci: CanvasItem, pts: Array, w: float, c: Color) -> void:
	for p in pts:
		ci.draw_circle(p, w * 0.5, c)
