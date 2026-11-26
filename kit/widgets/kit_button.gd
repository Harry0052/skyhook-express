class_name KitButton
extends Button
## Chunky rounded button with press animation, tap sound and optional haptic.
## kinds: primary | accent | secondary | ghost | danger

var kind: String = "primary"
var icon_name: String = ""
var is_round: bool = false
## Sound played on press ("" for silent).
var sound: String = "tap"
var icon_scale: float = 0.5
## Shrink the label to fit the button instead of making the button (and its row) wider. Switched on
## by itself for buttons that share a row (SIZE_EXPAND): "Larger text" on a narrow phone would
## otherwise push two side-by-side buttons off the screen. Set it by hand for any other button.
var fit_text: bool = false

var _icon: KitIcon
var _tween: Tween
var _fitted_for: String = ""
var _wanted_px: int = 0


func _init(p_text: String = "", p_kind: String = "primary", p_icon: String = "") -> void:
	text = p_text
	kind = p_kind
	icon_name = p_icon
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(UI.MIN_TOUCH + 8.0, UI.MIN_TOUCH + 8.0)
	clip_text = false
	button_down.connect(_on_down)
	button_up.connect(_on_up)
	pressed.connect(_on_pressed)
	resized.connect(_layout)


func _ready() -> void:
	if size_flags_horizontal & Control.SIZE_EXPAND:
		fit_text = true
	restyle()
	_layout()


func _draw() -> void:
	if fit_text and text != _fitted_for:
		_fit.call_deferred()  # the text was changed after the last fit


## Picks the largest font size (up to the normal one) at which the label fits the button.
func _fit() -> void:
	clip_text = fit_text
	if not fit_text or text.is_empty() or UI.font_bold == null:
		return
	_fitted_for = text
	var base := UI.fs(20)
	var room := size.x - (54.0 if not icon_name.is_empty() else 24.0) - 24.0
	if room <= 8.0:
		return
	var need := UI.font_bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, base).x + 2.0
	_wanted_px = base if need <= room else maxi(12, int(floor(float(base) * room / need)))
	# buttons that share a row share a text size (the smallest any of them needs)
	var row_px := _wanted_px
	var mates: Array[KitButton] = [self]
	var parent := get_parent()
	if parent is HBoxContainer:
		for sib in parent.get_children():
			var mate := sib as KitButton
			if mate != null and mate != self and mate.fit_text and mate.visible and mate._wanted_px > 0:
				mates.append(mate)
				row_px = mini(row_px, mate._wanted_px)
	for mate in mates:
		if mate.get_theme_font_size("font_size") != row_px:
			mate.add_theme_font_size_override("font_size", row_px)


func set_kind(p_kind: String) -> void:
	kind = p_kind
	if is_inside_tree():
		restyle()


func set_icon(p_icon: String) -> void:
	icon_name = p_icon
	if is_inside_tree():
		restyle()
		_layout()


func restyle() -> void:
	var bg: Color
	var fg: Color
	match kind:
		"accent":
			bg = UI.pal["accent"]
			fg = UI.pal["on_accent"]
		"secondary":
			bg = UI.pal["surface_alt"]
			fg = UI.pal["text"]
		"ghost":
			bg = Color(0, 0, 0, 0)
			fg = UI.pal["text"]
		"danger":
			bg = UI.pal["danger"]
			fg = Color("2A0A0A")
		_:
			bg = UI.pal["primary"]
			fg = UI.pal["on_primary"]
	var corner := 999.0 if is_round else UI.radius
	var has_text := not text.is_empty()
	var left_pad := (54.0 if not icon_name.is_empty() else 24.0) if has_text else 8.0
	add_theme_stylebox_override("normal", _box(bg, corner, 4, left_pad))
	add_theme_stylebox_override("hover", _box(bg, corner, 4, left_pad))
	add_theme_stylebox_override("pressed", _box(Draw.darken(bg, 0.12) if bg.a > 0.0 else Draw.alpha(UI.pal["text"], 0.08), corner, 2, left_pad))
	add_theme_stylebox_override("disabled", _box(Draw.alpha(bg.lerp(UI.pal["surface"], 0.6), bg.a * 0.9), corner, 2, left_pad))
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	add_theme_font_override("font", UI.font_bold)
	add_theme_font_size_override("font_size", UI.fs(20))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		add_theme_color_override(key, fg)
	add_theme_color_override("font_disabled_color", Draw.alpha(fg, 0.45))
	if not icon_name.is_empty():
		if _icon == null:
			_icon = KitIcon.new(icon_name, fg, 26)
			add_child(_icon)
		_icon.icon = icon_name
		_icon.color = Draw.alpha(fg, 0.45) if disabled else fg
	elif _icon != null:
		_icon.queue_free()
		_icon = null
	_fit()


func _box(bg: Color, corner: float, lip: int, left_pad: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(corner))
	sb.corner_detail = 8
	sb.anti_aliasing = true
	if kind == "ghost":
		sb.border_color = UI.pal["outline"]
		sb.set_border_width_all(2)
	elif bg.a > 0.0:
		sb.border_color = Draw.darken(bg, 0.28)
		sb.border_width_bottom = lip
	sb.content_margin_left = left_pad
	sb.content_margin_right = 24.0 if not text.is_empty() else 8.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0 + lip
	return sb


func _layout() -> void:
	pivot_offset = size * 0.5
	_fit()
	if _icon == null:
		return
	if text.is_empty():
		var d := minf(size.x, size.y) * icon_scale
		_icon.size = Vector2(d, d)
		_icon.position = (size - _icon.size) * 0.5 - Vector2(0, 2)
	else:
		_icon.size = Vector2(26, 26)
		_icon.position = Vector2(20, (size.y - 26.0) * 0.5 - 2.0)


func _on_down() -> void:
	_scale_to(0.95, 0.06)


func _on_up() -> void:
	_scale_to(1.0, 0.12)


func _on_pressed() -> void:
	if not sound.is_empty():
		Audio.play(sound)
	App.haptic(12)


func _scale_to(target: float, secs: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if App.reduced_motion():
		scale = Vector2.ONE
		return
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(self, "scale", Vector2(target, target), secs).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
