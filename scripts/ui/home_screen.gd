extends Screen
## Title screen: one prominent PLAY / CONTINUE button, a compact progress
## badge, and secondary entries for the wardrobe and settings.

var _vignette: Control
var _time: float = 0.0


func _enter() -> void:
	App.set_state("HOME")
	Audio.play_music("theme")
	var hood := Progress.equipped_item(Save.data, "hood")
	var backdrop := SkyBackdrop.new(hood)
	backdrop.drift = 16.0
	add_child(backdrop)

	_vignette = Control.new()
	_vignette.name = "Vignette"
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.draw.connect(_draw_vignette)
	add_child(_vignette)

	var safe := UI.safe_area(20.0, 520.0)
	add_child(safe)
	var col := UI.vbox(10)
	safe.add_child(col)

	# top row: wallet + settings
	var top := UI.hbox(8)
	col.add_child(top)
	var wallet := UI.card(0.0, Draw.alpha(Pal.NAVY, 0.7), false)
	wallet.name = "Wallet"
	var wsb := wallet.get_theme_stylebox("panel") as StyleBoxFlat
	wsb.set_corner_radius_all(26)
	wsb.content_margin_left = 14
	wsb.content_margin_right = 16
	wsb.content_margin_top = 8
	wsb.content_margin_bottom = 8
	var wrow := UI.hbox(8)
	wrow.add_child(StampIcon.new(26))
	wrow.add_child(UI.label("%d stamps" % int(Save.data["stamps"]), 18, Pal.SNOW, true))
	wallet.add_child(wrow)
	wallet.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(wallet)
	top.add_child(UI.spacer(true))
	var settings := UI.icon_button("gear", 52.0, "secondary")
	settings.name = "SettingsButton"
	settings.pressed.connect(func() -> void: Panels.open_settings())
	top.add_child(settings)

	col.add_child(UI.spacer(false, Vector2(0, 18)))
	# the logo keeps its size with "Larger text" (it is big already) and shrinks to fit a narrow screen
	var t1 := UI.fit(UI.title("SKYHOOK", 62.0 / UI.text_scale, Pal.SNOW))
	_shadowed(t1)
	col.add_child(t1)
	var t2 := UI.fit(UI.title("EXPRESS", 44.0 / UI.text_scale, Pal.AMBER))
	_shadowed(t2)
	col.add_child(t2)
	col.add_child(UI.label("Swing. Deliver. Chain.", 17, Pal.SNOW))
	col.add_child(UI.spacer(true))

	# progress badge
	var best := int(Save.data["best_score"])
	if best > 0:
		var badge := UI.card(12.0, Draw.alpha(Pal.NAVY, 0.72), false)
		badge.name = "BestBadge"
		var brow := UI.hbox(10)
		brow.alignment = BoxContainer.ALIGNMENT_CENTER
		brow.add_child(KitIcon.new("trophy", Pal.AMBER, 24))
		brow.add_child(UI.label("Best %d   |   %d m   |   chain %d" % [best, int(Save.data["best_distance"]), int(Save.data["best_chain"])], 16, Pal.SNOW, true))
		badge.add_child(brow)
		col.add_child(badge)

	# the one prominent call to action
	var resumable := Progress.has_resumable_session(Save.data)
	var play := UI.button("CONTINUE RUN" if resumable else "PLAY", "primary", "play")
	play.name = "PlayButton"
	play.custom_minimum_size.y = 68
	play.pressed.connect(func() -> void: App.go("game", {"resume": resumable}))
	col.add_child(play)
	if resumable:
		var session: Dictionary = Save.data["session"]
		col.add_child(UI.label("Last rooftop: %d m, score %d" % [int(session["meters"]), int(session["score"])], 14, Pal.SNOW))
		var fresh := UI.button("New run", "secondary", "retry")
		fresh.name = "NewRunButton"
		fresh.pressed.connect(func() -> void: App.go("game", {"resume": false}))
		col.add_child(fresh)

	var wardrobe := UI.button("Wardrobe", "secondary", "shirt")
	wardrobe.name = "WardrobeButton"
	wardrobe.pressed.connect(func() -> void: App.go("wardrobe"))
	col.add_child(wardrobe)
	var offer := Progress.affordable_item(Save.data)
	if not offer.is_empty():
		var tip := UI.label("New: %s is ready to unlock" % str(offer["name"]), 14, Pal.AMBER, true)
		tip.name = "UnlockTip"
		col.add_child(tip)
	col.add_child(UI.spacer(false, Vector2(0, 4)))

	Fx.rise_in(play, 0.05)
	Fx.rise_in(wardrobe, 0.12)


func _shadowed(l: Label) -> void:
	l.add_theme_color_override("font_shadow_color", Draw.alpha(Pal.NAVY, 0.75))
	l.add_theme_constant_override("shadow_offset_y", 5)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_color_override("font_outline_color", Pal.NAVY)
	l.add_theme_constant_override("outline_size", 10)


func _process(delta: float) -> void:
	_time += delta
	if _vignette != null and not App.reduced_motion():
		_vignette.queue_redraw()


## A courier swinging from a crane behind the menu: the core move, on show.
func _draw_vignette() -> void:
	var w := size.x
	var h := size.y
	var pivot := Vector2(w * 0.5, h * 0.36)
	var steel := Color("4A5F99")
	_vignette.draw_line(Vector2(-10, pivot.y - 18), Vector2(w * 0.62, pivot.y - 18), steel, 6.0)
	_vignette.draw_line(Vector2(w * 0.1, pivot.y - 46), Vector2(w * 0.6, pivot.y - 20), Draw.alpha(steel, 0.7), 2.0, true)
	_vignette.draw_line(pivot + Vector2(0, -18), pivot, steel, 3.0)
	var swing := 0.35 if App.reduced_motion() else sin(_time * 1.9) * 0.85
	var length := minf(h * 0.24, 210.0)
	var dir := Vector2(sin(swing), cos(swing))
	var body := pivot + dir * length
	var outfit := Progress.equipped_item(Save.data, "outfit")
	var vel := Vector2(cos(swing), -sin(swing)) * (cos(_time * 1.9) * 420.0)
	var hand := CourierArt.hand_point(body, -dir, 2.1)
	Draw.glow(_vignette, pivot, 40.0, Draw.alpha(Pal.CYAN, 0.4), 18)
	_vignette.draw_line(hand, pivot, CourierArt.OUTLINE, 7.0, true)
	_vignette.draw_line(hand, pivot, Pal.SNOW, 4.0, true)
	_vignette.draw_circle(pivot, 12.0, CourierArt.OUTLINE)
	_vignette.draw_circle(pivot, 9.0, Pal.CYAN)
	_vignette.draw_circle(pivot, 4.0, Pal.SNOW)
	CourierArt.draw(_vignette, body, outfit, "swing", _time, vel, -dir, 1, 2.1)


func on_back() -> bool:
	return false
