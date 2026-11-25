extends SceneTree
## Rasterises the hand-authored SVG icons into the PNG sizes the stores need.
##   godot --headless --path . --script res://tools/make_icons.gd


func _initialize() -> void:
	_render("res://icon.svg", "res://icon.png", 1024, false)
	_render("res://icon.svg", "res://assets/icons/icon_192.png", 192, true)
	_render("res://assets/icons/icon_foreground.svg", "res://assets/icons/icon_foreground.png", 432, true)
	_render("res://assets/icons/icon_background.svg", "res://assets/icons/icon_background.png", 432, false)
	_render("res://assets/icons/icon_foreground.svg", "res://assets/icons/boot_splash.png", 512, true)
	quit(0)


func _render(src: String, dst: String, px: int, keep_alpha: bool) -> void:
	var img := Image.new()
	var err := img.load_svg_from_string(FileAccess.get_file_as_string(src), float(px) / 1024.0)
	if err != OK:
		push_error("could not rasterise %s: %s" % [src, error_string(err)])
		return
	if not keep_alpha:
		img.convert(Image.FORMAT_RGB8)  # store icons must be opaque
	img.save_png(dst)
	print("%s -> %s (%dx%d)" % [src, dst, img.get_width(), img.get_height()])
