class_name Draw
extends RefCounted
## Static vector-drawing helpers for use inside CanvasItem._draw().
## Everything is resolution independent, so art stays crisp on any screen.


static func rounded_rect(ci: CanvasItem, rect: Rect2, color: Color, radius: float = 12.0) -> void:
	# The radius stays a hair under half the short side: at exactly half, the two
	# arcs on that side meet in one point, and rounding can make them cross, which
	# the renderer rejects ("Invalid polygon data").
	var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.499)
	if r <= 0.5:
		ci.draw_rect(rect, color)
		return
	ci.draw_colored_polygon(rounded_points(rect, r), color)


static func rounded_outline(ci: CanvasItem, rect: Rect2, color: Color, radius: float = 12.0, width: float = 2.0) -> void:
	var pts := rounded_points(rect, minf(radius, minf(rect.size.x, rect.size.y) * 0.499))
	pts.append(pts[0])
	ci.draw_polyline(pts, color, width, true)


static func rounded_points(rect: Rect2, r: float, steps: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [
		[rect.position + Vector2(r, r), PI],
		[Vector2(rect.end.x - r, rect.position.y + r), PI * 1.5],
		[rect.end - Vector2(r, r), 0.0],
		[Vector2(rect.position.x + r, rect.end.y - r), PI * 0.5],
	]
	for c in corners:
		for i in steps + 1:
			var a: float = c[1] + (PI * 0.5) * float(i) / float(steps)
			pts.append(c[0] + Vector2(cos(a), sin(a)) * r)
	return pts


## Soft drop shadow built from a few translucent layers (no shaders needed).
static func shadow(ci: CanvasItem, rect: Rect2, radius: float = 12.0, offset: Vector2 = Vector2(0, 4), spread: float = 8.0, alpha: float = 0.22) -> void:
	var layers := 4
	for i in layers:
		var grow := spread * float(layers - i) / float(layers)
		var r := Rect2(rect.position + offset - Vector2(grow, grow), rect.size + Vector2(grow, grow) * 2.0)
		rounded_rect(ci, r, Color(0, 0, 0, alpha / float(layers)), radius + grow)


## Vertical gradient filling `rect` (two or more colour stops, evenly spaced).
static func v_gradient(ci: CanvasItem, rect: Rect2, colors: Array) -> void:
	var n := colors.size()
	if n == 1:
		ci.draw_rect(rect, colors[0])
		return
	for i in n - 1:
		var y0 := rect.position.y + rect.size.y * float(i) / float(n - 1)
		var y1 := rect.position.y + rect.size.y * float(i + 1) / float(n - 1)
		var c0: Color = colors[i]
		var c1: Color = colors[i + 1]
		ci.draw_polygon(
			PackedVector2Array([Vector2(rect.position.x, y0), Vector2(rect.end.x, y0), Vector2(rect.end.x, y1 + 0.5), Vector2(rect.position.x, y1 + 0.5)]),
			PackedColorArray([c0, c0, c1, c1]))


## Radial glow: bright centre fading to transparent at `radius` (one draw call).
static func glow(ci: CanvasItem, center: Vector2, radius: float, color: Color, steps: int = 24) -> void:
	var pts := PackedVector2Array([center])
	var cols := PackedColorArray([color])
	var idx := PackedInt32Array()
	var edge := Color(color.r, color.g, color.b, 0.0)
	for i in steps:
		var a := TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
		cols.append(edge)
	for i in steps:
		idx.append(0)
		idx.append(1 + i)
		idx.append(1 + (i + 1) % steps)
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, cols)


static func ring(ci: CanvasItem, center: Vector2, radius: float, color: Color, width: float = 3.0, points: int = 40) -> void:
	ci.draw_arc(center, radius, 0.0, TAU, points, color, width, true)


## Arc from angle a0 to a1 (radians) drawn as a thick stroke with round caps.
static func arc(ci: CanvasItem, center: Vector2, radius: float, a0: float, a1: float, color: Color, width: float = 4.0) -> void:
	var steps := maxi(4, int(absf(a1 - a0) / TAU * 48.0))
	ci.draw_arc(center, radius, a0, a1, steps, color, width, true)
	ci.draw_circle(center + Vector2(cos(a0), sin(a0)) * radius, width * 0.5, color)
	ci.draw_circle(center + Vector2(cos(a1), sin(a1)) * radius, width * 0.5, color)


static func capsule(ci: CanvasItem, a: Vector2, b: Vector2, width: float, color: Color) -> void:
	ci.draw_line(a, b, color, width, true)
	ci.draw_circle(a, width * 0.5, color)
	ci.draw_circle(b, width * 0.5, color)


static func dashed_line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float = 2.0, dash: float = 8.0, gap: float = 6.0, phase: float = 0.0) -> void:
	var total := a.distance_to(b)
	if total < 0.01:
		return
	var dir := (b - a) / total
	var pos := -fposmod(phase, dash + gap)
	while pos < total:
		var s := maxf(0.0, pos)
		var e := minf(total, pos + dash)
		if e > s:
			ci.draw_line(a + dir * s, a + dir * e, color, width, true)
		pos += dash + gap


static func star_points(center: Vector2, outer: float, inner: float = -1.0, spikes: int = 5, rotation: float = -PI / 2.0) -> PackedVector2Array:
	if inner < 0.0:
		inner = outer * 0.45
	var pts := PackedVector2Array()
	for i in spikes * 2:
		var r := outer if i % 2 == 0 else inner
		var a := rotation + PI * float(i) / float(spikes)
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	return pts


static func star(ci: CanvasItem, center: Vector2, outer: float, color: Color, inner: float = -1.0, spikes: int = 5, rotation: float = -PI / 2.0) -> void:
	ci.draw_colored_polygon(star_points(center, outer, inner, spikes, rotation), color)


static func regular_polygon(ci: CanvasItem, center: Vector2, radius: float, sides: int, color: Color, rotation: float = -PI / 2.0) -> void:
	var pts := PackedVector2Array()
	for i in sides:
		var a := rotation + TAU * float(i) / float(sides)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	ci.draw_colored_polygon(pts, color)


static func triangle(ci: CanvasItem, a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([a, b, c]), color)


static func ellipse(ci: CanvasItem, center: Vector2, radii: Vector2, color: Color, steps: int = 28) -> void:
	var pts := PackedVector2Array()
	for i in steps:
		var a := TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	ci.draw_colored_polygon(pts, color)


static func heart(ci: CanvasItem, center: Vector2, size: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 30:
		var t := TAU * float(i) / 30.0
		var x := 16.0 * pow(sin(t), 3.0)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		pts.append(center + Vector2(x, y) * (size / 34.0))
	ci.draw_colored_polygon(pts, color)


## Text centred on `center` (both axes).
static func text(ci: CanvasItem, font: Font, center: Vector2, string: String, size: int, color: Color, outline: int = 0, outline_color: Color = Color.BLACK) -> void:
	var dims := font.get_string_size(string, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var pos := Vector2(center.x - dims.x * 0.5, center.y + font.get_ascent(size) * 0.5 - font.get_descent(size) * 0.5)
	if outline > 0:
		ci.draw_string_outline(font, pos, string, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, outline_color)
	ci.draw_string(font, pos, string, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func lighten(c: Color, amount: float) -> Color:
	return c.lerp(Color(1, 1, 1, c.a), amount)


static func darken(c: Color, amount: float) -> Color:
	return c.lerp(Color(0, 0, 0, c.a), amount)


static func alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)
