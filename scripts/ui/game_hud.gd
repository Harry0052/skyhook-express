class_name GameHud
extends Control
## In-run HUD: score + distance (top left), pause (top right), chain meter
## (top centre) and the parcel bag. Information sits at the top, away from the
## thumbs; the whole lower screen is the play area.

signal pause_pressed

var _score: Label
var _distance: Label
var _chain_box: PanelContainer
var _chain_label: Label
var _chain_pips: Control
var _bag: Control
var _delivered: Label
var _pause: KitButton
var _float_host: Control

var _last := {"score": -1, "meters": -1, "chain": -1, "carried": -1, "deliveries": -1, "tier": -1}
var _recent: Array[Dictionary] = []
var _carried: int = 0
var _carry_max: int = 3
var _chain: int = 0
var _tier: int = 0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_float_host = Control.new()
	_float_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_float_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_float_host)

	var safe := UI.safe_area(12.0)
	add_child(safe)
	var col := UI.vbox(6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe.add_child(col)

	var top := UI.hbox(8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)

	var left := UI.vbox(0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score = UI.title("0", 38, Pal.SNOW)
	_score.name = "ScoreLabel"
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_outline(_score)
	left.add_child(_score)
	_distance = UI.label("0 m", 17, Pal.SNOW, true, HORIZONTAL_ALIGNMENT_LEFT)
	_distance.name = "DistanceLabel"
	_outline(_distance)
	left.add_child(_distance)
	top.add_child(left)
	top.add_child(UI.spacer(true))

	_pause = UI.icon_button("pause", 52.0, "secondary")
	_pause.name = "PauseButton"
	_pause.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_pause.pressed.connect(func() -> void: pause_pressed.emit())
	top.add_child(_pause)

	var row := UI.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	_bag = Control.new()
	_bag.name = "Bag"
	_bag.custom_minimum_size = Vector2(96, 30)
	_bag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bag.draw.connect(_draw_bag)
	row.add_child(_bag)
	_delivered = UI.label("", 16, Pal.AMBER, true, HORIZONTAL_ALIGNMENT_LEFT)
	_delivered.name = "DeliveredLabel"
	_outline(_delivered)
	row.add_child(_delivered)

	_chain_box = UI.card(0.0, Draw.alpha(Pal.NAVY, 0.72), false)
	_chain_box.name = "ChainBox"
	_chain_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _chain_box.get_theme_stylebox("panel") as StyleBoxFlat
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	var chain_row := UI.hbox(10)
	chain_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chain_box.add_child(chain_row)
	_chain_label = UI.label("CHAIN", 16, Pal.SNOW, true)
	chain_row.add_child(_chain_label)
	_chain_pips = Control.new()
	_chain_pips.custom_minimum_size = Vector2(112, 18)
	_chain_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chain_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chain_pips.draw.connect(_draw_pips)
	chain_row.add_child(_chain_pips)
	var chain_center := UI.center(_chain_box)
	chain_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(chain_center)
	_chain_box.modulate.a = 0.0


func _outline(l: Label) -> void:
	l.add_theme_color_override("font_outline_color", Draw.alpha(Pal.NAVY, 0.85))
	l.add_theme_constant_override("outline_size", 7)


func refresh(sim: SkySim) -> void:
	_carry_max = int(sim.t["carry_max"])
	if sim.score != _last["score"]:
		_last["score"] = sim.score
		_score.text = str(sim.score)
	if sim.meters != _last["meters"]:
		_last["meters"] = sim.meters
		_distance.text = "%d m" % sim.meters
	if sim.carried != _last["carried"]:
		_last["carried"] = sim.carried
		_carried = sim.carried
		_bag.queue_redraw()
	if sim.deliveries != _last["deliveries"]:
		_last["deliveries"] = sim.deliveries
		_delivered.text = "" if sim.deliveries == 0 else "%d delivered" % sim.deliveries
	var tier := sim.chain_tier()
	if sim.chain != _last["chain"] or tier != _last["tier"]:
		var grew: bool = sim.chain > int(_last["chain"])
		_last["chain"] = sim.chain
		_last["tier"] = tier
		_chain = sim.chain
		_tier = tier
		var c := Pal.chain_color(tier)
		_chain_label.text = "CHAIN %d   x%d" % [sim.chain, sim.mult()] if sim.chain > 0 else "CHAIN"
		_chain_label.add_theme_color_override("font_color", c)
		_chain_pips.queue_redraw()
		var t := create_tween()
		t.tween_property(_chain_box, "modulate:a", 1.0 if sim.chain > 0 else 0.0, 0.2)
		if grew:
			Fx.punch(_chain_box, 0.12, 0.2)


## Rising feedback text at a screen position (e.g. "PERFECT +20").
func pop(screen_pos: Vector2, text: String, color: Color, size: float = 22.0) -> void:
	var sz := App.viewport_size()
	var now := Time.get_ticks_msec()
	var p := Vector2(clampf(screen_pos.x, 90.0, sz.x - 90.0), clampf(screen_pos.y, 150.0, sz.y - 60.0))
	# nudge upward past any message that appeared in the last moment, so texts never overlap
	_recent = _recent.filter(func(r: Dictionary) -> bool: return now - int(r["msec"]) < 600)
	var moved := true
	while moved:
		moved = false
		for r in _recent:
			var other: Vector2 = r["pos"]
			if absf(other.x - p.x) < 190.0 and absf(other.y - p.y) < 34.0:
				p.y = other.y - 34.0
				moved = true
	p.y = maxf(p.y, 150.0)
	_recent.append({"pos": p, "msec": now})
	Fx.float_text(_float_host, p, text, color, size)


## Big centred banner for milestone moments.
func banner(text: String, color: Color) -> void:
	var sz := App.viewport_size()
	Fx.float_text(_float_host, Vector2(sz.x * 0.5, sz.y * 0.3), text, color, 32.0, 30.0)


func pause_button() -> KitButton:
	return _pause


func _draw_bag() -> void:
	# parcel slots: filled boxes for carried parcels, outlines for free space
	for i in _carry_max:
		var r := Rect2(2.0 + i * 31.0, 3.0, 24.0, 22.0)
		if i < _carried:
			Draw.rounded_rect(_bag, r.grow(2.0), Draw.alpha(Pal.NAVY, 0.85), 6.0)
			Draw.rounded_rect(_bag, r, Pal.AMBER, 4.0)
			_bag.draw_rect(Rect2(r.position.x + 10.2, r.position.y, 3.6, r.size.y), Pal.SNOW)
			_bag.draw_rect(Rect2(r.position.x, r.position.y + 9.2, r.size.x, 3.6), Pal.SNOW)
		else:
			Draw.rounded_rect(_bag, r, Draw.alpha(Pal.NAVY, 0.45), 4.0)
			Draw.rounded_outline(_bag, r, Draw.alpha(Pal.SNOW, 0.55), 4.0, 1.6)


func _draw_pips() -> void:
	# ten pips; markers at 3 / 5 / 10 show where the chain colour deepens
	var c := Pal.chain_color(_tier)
	for i in 10:
		var x := 6.0 + i * 11.0
		var filled := i < mini(_chain, 10)
		var big := i in [2, 4, 9]
		var r := 4.6 if big else 3.2
		if filled:
			_chain_pips.draw_circle(Vector2(x, 9), r, c)
		else:
			_chain_pips.draw_arc(Vector2(x, 9), r, 0.0, TAU, 14, Draw.alpha(Pal.SNOW, 0.5), 1.4, true)
