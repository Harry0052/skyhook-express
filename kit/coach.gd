class_name Coach
extends Control
## Tutorial hint: a speech bubble plus an animated finger showing the gesture.
## It never blocks input (mouse_filter = IGNORE), so the player can simply do
## the thing it describes. gestures: tap | hold | drag_h | drag_v | swipe_down | none

var text: String = ""
var gesture: String = "tap"
var anchor: Vector2 = Vector2.ZERO
## Where the bubble sits relative to the anchor ("above" or "below").
var side: String = "above"
## Widest the text may run before it wraps, text size, and the room kept clear at the bottom of the screen.
var max_width: float = 300.0
var font_size: float = 18.0
var margin_bottom: float = 16.0

var _time: float = 0.0
var _alpha: float = 0.0
var _target_alpha: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 60


func show_hint(p_text: String, p_anchor: Vector2, p_gesture: String = "tap", p_side: String = "above") -> void:
	if text == p_text and _target_alpha > 0.0:
		anchor = p_anchor
		return
	text = p_text
	anchor = p_anchor
	gesture = p_gesture
	side = p_side
	_target_alpha = 1.0
	_time = 0.0
	queue_redraw()


func hide_hint() -> void:
	_target_alpha = 0.0


func is_showing() -> bool:
	return _target_alpha > 0.0


func _process(delta: float) -> void:
	_time += delta
	var before := _alpha
	_alpha = move_toward(_alpha, _target_alpha, delta * 5.0)
	if _alpha > 0.0 or before > 0.0:  # one last redraw at zero, or a faint ghost of the bubble stays on screen
		queue_redraw()


func _draw() -> void:
	if _alpha <= 0.01 or text.is_empty():
		return
	var font: Font = UI.font_bold
	var fsize := UI.fs(font_size)
	var max_w := minf(size.x - 48.0, max_width)
	var lines := _wrap(font, fsize, max_w)
	var line_h := font.get_height(fsize)
	var text_w := 0.0
	for l in lines:
		text_w = maxf(text_w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
	var box := Vector2(text_w + 36.0, lines.size() * line_h + 24.0)
	var bob := 0.0 if App.reduced_motion() else sin(_time * 3.0) * 3.0
	var y := anchor.y - 96.0 - box.y + bob if side == "above" else anchor.y + 96.0 + bob
	var x := clampf(anchor.x - box.x * 0.5, 16.0, size.x - box.x - 16.0)
	var rect := Rect2(Vector2(x, clampf(y, 16.0, size.y - box.y - margin_bottom)), box)
	var bg: Color = Draw.alpha(UI.pal["text"], 0.96 * _alpha)
	var fg: Color = Draw.alpha(UI.pal["bg"], _alpha)
	Draw.shadow(self, rect, 16.0, Vector2(0, 4), 8.0, 0.25 * _alpha)
	Draw.rounded_rect(self, rect, bg, 16.0)
	for i in lines.size():
		var w := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		draw_string(font, Vector2(rect.position.x + (box.x - w) * 0.5, rect.position.y + 12.0 + font.get_ascent(fsize) + i * line_h), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, fg)
	_draw_gesture()


func _draw_gesture() -> void:
	if gesture == "none":
		return
	var t := fposmod(_time, 1.6) / 1.6
	if App.reduced_motion():
		t = 0.3
	var p := anchor
	var pressed := false
	match gesture:
		"tap":
			pressed = t < 0.25
		"hold":
			pressed = t < 0.75
		"drag_h":
			p.x += sin(t * TAU) * 54.0
			pressed = true
		"drag_v":
			p.y += sin(t * TAU) * 54.0
			pressed = true
		"swipe_down":
			p.y += clampf(t * 2.0, 0.0, 1.0) * 80.0 - 20.0
			pressed = t < 0.5
	var c: Color = Draw.alpha(UI.pal["text"], _alpha)
	if pressed:
		Draw.ring(self, p, 22.0 + (4.0 if App.reduced_motion() else sin(_time * 10.0) * 3.0), Draw.alpha(UI.pal["primary"], 0.9 * _alpha), 3.0)
		draw_circle(p, 12.0, Draw.alpha(UI.pal["primary"], 0.35 * _alpha))
	var s := 1.9 if pressed else 2.15
	draw_set_transform(p + Vector2(-9, 2) * s * 0.5, 0.0, Vector2(s, s))
	KitIcon.paint(self, "hand", Draw.alpha(Color(0, 0, 0), 0.35 * _alpha))
	draw_set_transform(p + Vector2(-10, 0) * s * 0.5, 0.0, Vector2(s, s))
	KitIcon.paint(self, "hand", c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _wrap(font: Font, fsize: int, max_w: float) -> PackedStringArray:
	var out: PackedStringArray = []
	for para in text.split("\n"):
		var line := ""
		for word in para.split(" "):
			var trial := word if line.is_empty() else line + " " + word
			if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > max_w and not line.is_empty():
				out.append(line)
				line = word
			else:
				line = trial
		out.append(line)
	return out
