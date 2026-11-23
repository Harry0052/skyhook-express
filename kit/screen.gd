class_name Screen
extends Control
## Base class for full-screen views managed by App.go().
## Override `_enter()` for setup that needs the navigation args, `on_back()`
## to intercept the back button, and build the UI in `_ready()`.

var screen_args: Dictionary = {}


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Called by App right after the screen is added to the tree.
func enter(p_args: Dictionary) -> void:
	screen_args = p_args
	_enter()


func _enter() -> void:
	pass


## Return true if the screen handled the back button itself.
func on_back() -> bool:
	return false
