class_name SafeArea
extends MarginContainer
## Full-screen container whose margins track the device safe area (notches,
## rounded corners, home indicator) plus a fixed padding. Put HUD/menu content
## inside it so nothing is clipped on any phone.

var pad: float = 16.0


func _init(p_pad: float = 16.0) -> void:
	pad = p_pad
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	App.safe_area_changed.connect(apply)
	apply()


func apply() -> void:
	var m: Dictionary = App.safe_margins()
	add_theme_constant_override("margin_left", int(m["left"] + pad))
	add_theme_constant_override("margin_top", int(m["top"] + pad))
	add_theme_constant_override("margin_right", int(m["right"] + pad))
	add_theme_constant_override("margin_bottom", int(m["bottom"] + pad))
