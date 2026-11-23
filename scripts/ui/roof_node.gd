class_name RoofNode
extends Node2D
## Static art for one segment: the tower, its rooftop props, the landing pad
## base and the crane that carries the gap's anchor. Drawn once and cached by
## the renderer; nodes are pooled and re-used by SkyView as the city scrolls.

var seg: Dictionary = {}
var hood: Dictionary = {}
var index: int = -1


func setup(p_seg: Dictionary, p_hood: Dictionary) -> void:
	seg = p_seg
	hood = p_hood
	index = int(p_seg["i"])
	position = Vector2(float(p_seg["x0"]), float(p_seg["y"]))
	visible = true
	queue_redraw()


func _hash(a: int, b: int) -> float:
	var h: int = (index * 374761393 + a * 668265263 + b * 1013904223) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65536.0


func _draw() -> void:
	if seg.is_empty():
		return
	var w := float(seg["x1"]) - float(seg["x0"])
	var depth := -float(seg["y"]) + 160.0  # down past the street
	var tower := Pal.hex(hood.get("tower", "1B2B50"))
	var top := Pal.hex(hood.get("tower_top", "33487C"))
	var lit := Pal.hex(hood.get("window", "FFB45E"))
	var style := int(seg.get("style", 0))
	if style % 2 == 1:
		tower = Draw.lighten(tower, 0.05)

	# tower body with a lit left edge and a shaded right face (toy-block depth)
	draw_rect(Rect2(0, 0, w, depth), tower)
	draw_rect(Rect2(0, 0, 5, depth), Draw.lighten(tower, 0.1))
	draw_rect(Rect2(w - 14, 0, 14, depth), Draw.darken(tower, 0.22))

	# windows
	var cols := maxi(1, int((w - 34.0) / 30.0))
	var x_start := (w - 14.0 - float(cols) * 30.0 + 12.0) * 0.5 + 3.0
	var rows := int((depth - 210.0) / 38.0)
	for cx in cols:
		for ry in rows:
			var r := Rect2(x_start + cx * 30.0, 34.0 + ry * 38.0, 18.0, 24.0)
			var roll := _hash(cx, ry)
			if roll < 0.4:
				Draw.rounded_rect(self, r, Draw.alpha(lit, 0.92 if roll < 0.28 else 0.6), 3.0)
				draw_rect(Rect2(r.position.x + 2.0, r.position.y + 2.0, 6.0, 8.0), Draw.alpha(Pal.SNOW, 0.35))
			else:
				Draw.rounded_rect(self, r, Draw.lighten(tower, 0.09), 3.0)

	# rooftop props (decor only; kept clear of the landing pad and short)
	var props := int(seg.get("props", 0))
	var prop_col := Draw.lighten(top, 0.12)
	var px := w * 0.66
	match props:
		1:  # water tank
			draw_rect(Rect2(px + 2, -8, 3, 8), prop_col)
			draw_rect(Rect2(px + 21, -8, 3, 8), prop_col)
			Draw.rounded_rect(self, Rect2(px, -30, 26, 22), prop_col, 5.0)
			draw_rect(Rect2(px, -24, 26, 2), Draw.darken(prop_col, 0.25))
		2, 4:  # air-conditioning units
			for k in (2 if props == 4 else 1):
				var ax := px + k * 34.0
				if ax + 26.0 < w - 20.0:
					Draw.rounded_rect(self, Rect2(ax, -17, 26, 17), prop_col, 3.0)
					draw_circle(Vector2(ax + 13, -8.5), 5.5, Draw.darken(prop_col, 0.3))
		3:  # dish
			draw_rect(Rect2(px + 10, -14, 3, 14), prop_col)
			draw_arc(Vector2(px + 11.5, -16), 10.0, PI * 0.1, PI * 0.9, 12, prop_col, 4.0, true)
		5:  # roof hatch
			Draw.rounded_rect(self, Rect2(px, -22, 34, 22), prop_col, 3.0)
			draw_rect(Rect2(px + 12, -15, 10, 15), Draw.darken(prop_col, 0.3))

	# roof slab with an overhanging lip and a flat shadow under it
	draw_rect(Rect2(0, 4, w, 7), Color(0, 0, 0, 0.22))
	Draw.rounded_rect(self, Rect2(-5, -9, w + 10, 13), top, 4.0)
	draw_rect(Rect2(-3, -9, w + 6, 3), Draw.lighten(top, 0.18))

	# landing pad base (the animated glow is drawn by SkyView)
	var roof: Dictionary = seg["roof"]
	var p0 := float(roof["pad0"]) - float(seg["x0"])
	var p1 := float(roof["pad1"]) - float(seg["x0"])
	Draw.rounded_rect(self, Rect2(p0, -12, p1 - p0, 6), Draw.darken(Pal.CYAN, 0.25), 3.0)
	for k in 3:
		var mx := lerpf(p0, p1, (k + 0.5) / 3.0)
		draw_polyline(PackedVector2Array([Vector2(mx - 4, -11), Vector2(mx, -7.5), Vector2(mx + 4, -11)]), Draw.alpha(Pal.NAVY, 0.7), 1.6, true)

	# crane: mast on the roof's far end, jib reaching out over the gap
	var anchors: Array = seg["anchors"]
	if not anchors.is_empty():
		var a: Dictionary = anchors[0]
		var base := (a["base"] as Vector2) - position
		var amp: Vector2 = a["amp"]
		var steel := Draw.lighten(top, 0.2)
		var mast_x := w - 22.0
		var jib_y := base.y - 16.0 - absf(amp.y)
		var jib_end := base.x + 22.0 + absf(amp.x)
		draw_line(Vector2(mast_x, -9), Vector2(mast_x, jib_y - 8), steel, 5.0)
		var y := -9.0
		while y - 26.0 > jib_y:  # lattice bracing
			draw_line(Vector2(mast_x - 2.5, y), Vector2(mast_x + 2.5, y - 26.0), Draw.darken(steel, 0.3), 1.2)
			y -= 26.0
		draw_line(Vector2(mast_x - 26, jib_y), Vector2(jib_end, jib_y), steel, 4.5)
		draw_line(Vector2(mast_x, jib_y - 20), Vector2(jib_end - 6, jib_y - 2), Draw.alpha(steel, 0.7), 1.4, true)
		draw_line(Vector2(mast_x, jib_y - 20), Vector2(mast_x - 24, jib_y - 2), Draw.alpha(steel, 0.7), 1.4, true)
		draw_line(Vector2(mast_x, jib_y - 22), Vector2(mast_x, jib_y), steel, 5.0)
		Draw.rounded_rect(self, Rect2(mast_x - 34, jib_y - 3, 14, 12), Draw.darken(steel, 0.25), 2.0)  # counterweight
		if amp != Vector2.ZERO:  # the track a moving hook travels along
			Draw.dashed_line(self, base - amp, base + amp, Draw.alpha(Pal.CYAN, 0.45), 2.0, 5.0, 5.0)
