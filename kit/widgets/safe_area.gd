class_name SafeArea
extends MarginContainer
## Full-screen container whose margins track the device safe area (notches,
## rounded corners, home indicator) plus a fixed padding. Put HUD/menu content
## inside it so nothing is clipped on any phone. `max_width` (0 = no limit)
## keeps menus a comfortable width on tablets by centring the content.

var pad: float = 16.0
var max_width: float = 0.0


func _init(p_pad: float = 16.0, p_max_width: float = 0.0) -> void:
	pad = p_pad
	max_width = p_max_width
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	App.safe_area_changed.connect(apply)
	apply()


func apply() -> void:
	var m: Dictionary = App.safe_margins()
	var left: float = float(m["left"]) + pad
	var right: float = float(m["right"]) + pad
	if max_width > 0.0:
		var spare := App.viewport_size().x - left - right - max_width
		if spare > 0.0:
			left += spare * 0.5
			right += spare * 0.5
	add_theme_constant_override("margin_left", int(left))
	add_theme_constant_override("margin_top", int(float(m["top"]) + pad))
	add_theme_constant_override("margin_right", int(right))
	add_theme_constant_override("margin_bottom", int(float(m["bottom"]) + pad))
