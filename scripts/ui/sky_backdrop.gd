class_name SkyBackdrop
extends Control
## Screen-space dusk sky with parallax skyline silhouettes. Shared by the game
## and the menu screens. Scroll it by setting `scroll_x` (world pixels).

var hood: Dictionary = {}
var scroll_x: float = 0.0:
	set(v):
		scroll_x = v
		queue_redraw()
## Slow automatic drift for menu screens (px per second, 0 = off).
var drift: float = 0.0

var _time: float = 0.0


func _init(p_hood: Dictionary = {}) -> void:
	hood = p_hood
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_time += delta
	if drift != 0.0 and not App.reduced_motion():
		scroll_x += drift * delta
	elif not App.reduced_motion() and Engine.get_process_frames() % 6 == 0:
		queue_redraw()  # keeps the stars gently twinkling


func _hash(a: int, b: int) -> float:
	var h: int = (a * 374761393 + b * 668265263 + 1274126177) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65536.0


func _draw() -> void:
	var w := size.x
	var h := size.y
	var sky: Array = []
	for c in hood.get("sky", ["14213D", "2A3466", "6A4A7C", "FFB45E"]):
		sky.append(Pal.hex(c))
	Draw.v_gradient(self, Rect2(0, 0, w, h * 0.86), sky)
	draw_rect(Rect2(0, h * 0.86 - 1.0, w, h * 0.14 + 2.0), sky[sky.size() - 1])
	var neon := str(hood.get("id", "")) == "hood_neon"

	# stars in the upper sky
	for i in 46:
		var sx := _hash(i, 1) * w
		var sy := _hash(i, 2) * h * 0.42
		var tw := 0.55 + 0.45 * sin(_time * (0.8 + _hash(i, 3) * 1.6) + i)
		if App.reduced_motion():
			tw = 0.8
		draw_circle(Vector2(sx, sy), 0.8 + _hash(i, 4) * 1.3, Draw.alpha(Pal.SNOW, (0.25 + 0.5 * _hash(i, 5)) * tw))

	# sun (dusk) or moon (neon night)
	var orb := Vector2(w * 0.74, h * (0.3 if neon else 0.6))
	if neon:
		Draw.glow(self, orb, 120.0, Draw.alpha(Pal.CYAN, 0.16))
		draw_circle(orb, 30.0, Pal.SNOW)
		draw_circle(orb + Vector2(10, -6), 26.0, sky[1])
	else:
		Draw.glow(self, orb, w * 0.75, Draw.alpha(Pal.AMBER, 0.38))
		draw_circle(orb, 62.0, Draw.lighten(Pal.AMBER, 0.35))
		draw_circle(orb, 54.0, Draw.lighten(Pal.AMBER, 0.55))

	# drifting cloud bands
	for i in 4:
		var cw := 150.0 + _hash(i, 9) * 110.0
		var cx := fposmod(_hash(i, 10) * (w + 300.0) - scroll_x * 0.05 - _time * (0.0 if App.reduced_motion() else 3.0 + i), w + 300.0) - 150.0
		var cy := h * (0.16 + 0.11 * i)
		Draw.rounded_rect(self, Rect2(cx, cy, cw, 12.0), Draw.alpha(Pal.SNOW, 0.07), 6.0)
		Draw.rounded_rect(self, Rect2(cx + cw * 0.2, cy + 9.0, cw * 0.7, 9.0), Draw.alpha(Pal.SNOW, 0.05), 4.5)

	var far: Array = hood.get("far", ["1D2C54", "27386A"])
	_skyline(Pal.hex(far[0]), 0.12, 64.0, h * 0.30, h * 0.50, 11, neon)
	_skyline(Pal.hex(far[1]), 0.3, 86.0, h * 0.18, h * 0.38, 23, neon)
	# ground haze
	Draw.v_gradient(self, Rect2(0, h * 0.72, w, h * 0.28 + 1.0), [Draw.alpha(Pal.NAVY, 0.0), Draw.alpha(Pal.NAVY, 0.55)])


func _skyline(color: Color, parallax: float, cell: float, h_min: float, h_max: float, salt: int, neon: bool) -> void:
	var w := size.x
	var h := size.y
	var offset := scroll_x * parallax
	var first := int(floor(offset / cell)) - 1
	var count := int(ceil(w / cell)) + 3
	var window: Color = Draw.alpha(Pal.hex(hood.get("window", "FFB45E")), 0.55)
	for n in count:
		var c := first + n
		var bw := cell * (0.62 + 0.36 * _hash(c, salt))
		var bh := lerpf(h_min, h_max, _hash(c, salt + 1))
		var x := float(c) * cell - offset + (cell - bw) * _hash(c, salt + 2)
		draw_rect(Rect2(x, h - bh, bw, bh + 2.0), color)
		if _hash(c, salt + 3) < 0.35:  # a stepped top or an antenna breaks up the silhouette
			draw_rect(Rect2(x + bw * 0.2, h - bh - 12.0, bw * 0.45, 13.0), color)
		elif _hash(c, salt + 3) > 0.8:
			draw_rect(Rect2(x + bw * 0.5 - 1.0, h - bh - 22.0, 2.0, 23.0), color)
		if parallax > 0.2:
			var cols := int(bw / 13.0)
			for wx in cols:
				for wy in 6:
					if _hash(c * 31 + wx, wy + salt) < 0.22:
						draw_rect(Rect2(x + 5.0 + wx * 13.0, h - bh + 12.0 + wy * 18.0, 5.0, 7.0), window)
			if neon and _hash(c, salt + 5) < 0.4:
				draw_rect(Rect2(x + 4.0, h - bh + 5.0, bw - 8.0, 3.0), Draw.alpha(Pal.CYAN if _hash(c, salt + 6) < 0.5 else Pal.CORAL, 0.8))
