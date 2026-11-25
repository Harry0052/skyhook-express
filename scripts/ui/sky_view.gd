class_name SkyView
extends Node2D
## World renderer + camera for a SkySim. Static tower art lives in pooled
## RoofNodes; everything that moves (anchors, rope, courier, hazards, pickups)
## is drawn each frame by the dynamic layer. This node's transform is the camera.

const BASE_VISIBLE_WIDTH := 527.0   ## world px across the screen (same look-ahead on every device)
const ART_SCALE := 1.3              ## the courier is drawn larger than its hit box
const MIN_VISIBLE_HEIGHT := 760.0

var sim: SkySim
var hood: Dictionary = {}
var outfit: Dictionary = {}
var grapple: Dictionary = {}
var view_size: Vector2 = Vector2(390, 844)
var zoom: float = 0.74
var cam: Vector2 = Vector2.ZERO
var anchor_frac: Vector2 = Vector2(0.26, 0.6)
var clock: float = 0.0
var fx: Burst
## Where the courier is drawn (interpolated between simulation ticks).
var draw_pos: Vector2 = Vector2.ZERO

var _roof_layer: Node2D
var _dyn: Node2D
var _nodes: Dictionary = {}
var _pool: Array[RoofNode] = []
var _trail: Array[Vector2] = []
var _shake_left: float = 0.0
var _shake_time: float = 0.3
var _shake_strength: float = 0.0
var _ghost_vel: Vector2 = Vector2.ZERO
var _was_dead: bool = false
var _font: Font


func _init() -> void:
	_roof_layer = Node2D.new()
	_roof_layer.name = "Roofs"
	add_child(_roof_layer)
	_dyn = Node2D.new()
	_dyn.name = "Dynamic"
	_dyn.draw.connect(_draw_dynamic)
	add_child(_dyn)
	fx = Burst.new()
	fx.name = "Fx"
	add_child(fx)


func setup(p_sim: SkySim, p_hood: Dictionary, p_outfit: Dictionary, p_grapple: Dictionary) -> void:
	sim = p_sim
	hood = p_hood
	outfit = p_outfit
	grapple = p_grapple
	_font = UI.font_bold
	draw_pos = sim.pos
	_was_dead = false
	_trail.clear()
	for key in _nodes.keys():
		_recycle(int(key))
	fx.clear()
	snap_camera()


func set_view_size(sz: Vector2) -> void:
	view_size = sz
	zoom = minf(sz.x / BASE_VISIBLE_WIDTH, sz.y / MIN_VISIBLE_HEIGHT)
	_apply_camera(Vector2.ZERO)


func world_to_screen(p: Vector2) -> Vector2:
	return (p - cam) * zoom + view_size * anchor_frac


func shake(strength: float, secs: float = 0.3) -> void:
	_shake_strength = strength
	_shake_time = secs
	_shake_left = secs


func snap_camera() -> void:
	if sim == null:
		return
	cam = _camera_target()
	_apply_camera(Vector2.ZERO)
	_sync_roofs()
	_dyn.queue_redraw()


## Call once per rendered frame. `alpha` blends from `prev_pos` to the current
## simulation position so motion stays smooth at any refresh rate.
func update_view(delta: float, alpha: float, prev_pos: Vector2) -> void:
	if sim == null:
		return
	clock += delta
	if sim.dead:
		if not _was_dead:
			_was_dead = true
			_ghost_vel = Vector2(-70.0, -260.0)
		_ghost_vel.y += 1500.0 * delta
		draw_pos += _ghost_vel * delta
	else:
		draw_pos = prev_pos.lerp(sim.pos, alpha)
		if not sim.on_ground:
			_trail.append(draw_pos)
			if _trail.size() > 14:
				_trail.remove_at(0)
		elif not _trail.is_empty():
			_trail.remove_at(0)
		var target := _camera_target()
		cam.x = lerpf(cam.x, target.x, 1.0 - exp(-delta * 12.0))
		cam.y = lerpf(cam.y, target.y, 1.0 - exp(-delta * 4.5))
	_shake_left = maxf(0.0, _shake_left - delta)
	_apply_camera(Fx.shake_offset(_shake_left, _shake_time, _shake_strength))
	_sync_roofs()
	_dyn.queue_redraw()


func _camera_target() -> Vector2:
	var seg := sim.gen.get_segment(sim.roof_i)
	var nxt := sim.gen.get_segment(sim.roof_i + 1)
	var k := clampf(inverse_lerp(float(seg["x1"]) - 40.0, float(nxt["x0"]) + 30.0, sim.pos.x), 0.0, 1.0)
	var roof_y := lerpf(float(seg["y"]), float(nxt["y"]), smoothstep(0.0, 1.0, k))
	var y := clampf(roof_y - 14.0, sim.pos.y - 150.0, sim.pos.y + 230.0)
	return Vector2(sim.pos.x, y)


func _apply_camera(offset: Vector2) -> void:
	scale = Vector2(zoom, zoom)
	position = view_size * anchor_frac - cam * zoom + offset


func visible_world() -> Rect2:
	var top_left := cam - view_size * anchor_frac / zoom
	return Rect2(top_left, view_size / zoom)


func _sync_roofs() -> void:
	var vis := visible_world().grow(140.0)
	var first := sim.gen.first_index()
	var wanted := {}
	var j := first
	while true:
		var seg := sim.gen.get_segment(j)
		if float(seg["x0"]) > vis.end.x:
			break
		if float(seg["x1"]) + 260.0 >= vis.position.x:  # +260: its crane reaches over the gap
			wanted[j] = true
			if not _nodes.has(j):
				var node: RoofNode = _pool.pop_back() if not _pool.is_empty() else null
				if node == null:
					node = RoofNode.new()
					_roof_layer.add_child(node)
				node.setup(seg, hood)
				_nodes[j] = node
		j += 1
		if j > first + 40:
			break
	for key in _nodes.keys():
		if not wanted.has(key):
			_recycle(int(key))


func _recycle(index: int) -> void:
	var node: RoofNode = _nodes[index]
	node.visible = false
	_nodes.erase(index)
	_pool.append(node)


func pooled_roof_count() -> int:
	return _nodes.size() + _pool.size()


# ---- dynamic layer --------------------------------------------------------------
func _draw_dynamic() -> void:
	if sim == null:
		return
	var d := _dyn
	var vis := visible_world().grow(60.0)
	_draw_street(d, vis)
	var indices: Array = _nodes.keys()
	indices.sort()
	var pulse := 0.5 + 0.5 * sin(clock * 5.0)
	if App.reduced_motion():
		pulse = 0.6
	var carrying := sim.carried > 0

	for j in indices:
		var seg: Dictionary = sim.gen.get_segment(int(j)) if int(j) >= sim.gen.first_index() else (_nodes[j] as RoofNode).seg
		var roof: Dictionary = seg["roof"]
		# landing pad glow
		var p0 := float(roof["pad0"])
		var p1 := float(roof["pad1"])
		var top := float(seg["y"])
		var ahead := int(j) > sim.roof_i
		var a_pad := (0.25 + 0.3 * pulse) if ahead else 0.12
		d.draw_polygon(PackedVector2Array([Vector2(p0, top - 12), Vector2(p1, top - 12), Vector2(p1 + 5, top - 46), Vector2(p0 - 5, top - 46)]),
			PackedColorArray([Draw.alpha(Pal.CYAN, a_pad), Draw.alpha(Pal.CYAN, a_pad), Draw.alpha(Pal.CYAN, 0.0), Draw.alpha(Pal.CYAN, 0.0)]))
		Draw.rounded_rect(d, Rect2(p0, top - 13, p1 - p0, 4), Draw.alpha(Pal.CYAN, 0.9 if ahead else 0.45), 2.0)
		if int(j) == sim.roof_i + 1:  # a bobbing arrow marks the pad to aim for
			var mid := Vector2((p0 + p1) * 0.5, top - 62.0 - (0.0 if App.reduced_motion() else 5.0 * pulse))
			Draw.triangle(d, mid + Vector2(-11, -9), mid + Vector2(11, -9), mid + Vector2(0, 8), CourierArt.OUTLINE)
			Draw.triangle(d, mid + Vector2(-7, -7), mid + Vector2(7, -7), mid + Vector2(0, 4.5), Pal.CYAN)

		for h in seg["hazards"]:
			_draw_hazard(d, h)
		var rings: Array = seg["rings"]
		for k in rings.size():
			_draw_ring(d, rings[k], sim.is_ring_used(int(j), k), carrying, true)
		var parcels: Array = seg["parcels"]
		for k in parcels.size():
			if not sim.is_parcel_taken(int(j), k):
				_draw_parcel(d, parcels[k]["pos"], float(int(j) * 3 + k))
		for a in seg["anchors"]:
			_draw_anchor(d, a, pulse)

	_draw_courier(d)

	for j in indices:
		var seg2: Dictionary = (_nodes[j] as RoofNode).seg
		var rings2: Array = seg2["rings"]
		for k in rings2.size():
			_draw_ring(d, rings2[k], sim.is_ring_used(int(j), k), carrying, false)


func _draw_street(d: Node2D, vis: Rect2) -> void:
	var street := float(sim.t["street_y"])
	if vis.end.y < street - 40.0:
		return
	d.draw_rect(Rect2(vis.position.x, street, vis.size.x, 400.0), Color("0C1429"))
	d.draw_rect(Rect2(vis.position.x, street, vis.size.x, 5.0), Color("26355F"))
	var x := floorf(vis.position.x / 90.0) * 90.0
	while x < vis.end.x:
		d.draw_rect(Rect2(x, street + 44.0, 44.0, 4.0), Color("2A3A66"))
		x += 90.0
	for i in 5:  # distant traffic: little light streaks sell the height
		var dir := 1.0 if i % 2 == 0 else -1.0
		var span := vis.size.x + 240.0
		var move := 0.0 if App.reduced_motion() else clock * (70.0 + i * 22.0) * dir
		var cx := vis.position.x - 120.0 + fposmod(float(i) * 173.0 + move, span)
		var cy := street + (22.0 if dir > 0.0 else 66.0)
		Draw.rounded_rect(d, Rect2(cx - 13, cy - 5, 26, 10), Color("1B2748"), 3.0)
		d.draw_circle(Vector2(cx + 13.0 * dir, cy), 3.0, Pal.AMBER if dir > 0.0 else Pal.CORAL)
		Draw.glow(d, Vector2(cx + 16.0 * dir, cy), 16.0, Draw.alpha(Pal.AMBER if dir > 0.0 else Pal.CORAL, 0.35), 10)


func _draw_anchor(d: Node2D, a: Dictionary, pulse: float) -> void:
	var p := sim.anchor_pos(a)
	var base: Vector2 = a["base"]
	var amp: Vector2 = a["amp"]
	var kind := str(a["type"])
	var is_lit := not sim.lit.is_empty() and int(sim.lit["id"]) == int(a["id"])
	var is_held := sim.attached and int(sim.anchor.get("id", -1)) == int(a["id"])
	var steel := Draw.lighten(Pal.hex(hood.get("tower_top", "33487C")), 0.2)
	# cable from the jib down to the hook
	d.draw_line(Vector2(p.x, base.y - 16.0 - absf(amp.y)), p + Vector2(0, -9), steel, 2.0)
	var core := Pal.CYAN
	var r := 9.0
	if is_lit or is_held:
		Draw.glow(d, p, 46.0 + 8.0 * pulse, Draw.alpha(Pal.CYAN, 0.42), 20)
		r = 11.0
	else:
		Draw.glow(d, p, 26.0, Draw.alpha(Pal.CYAN, 0.2), 16)
		core = Draw.darken(Pal.CYAN, 0.18)
	# each kind has its own silhouette, not just a colour
	match kind:
		"mover":
			Draw.regular_polygon(d, p, r + 5.0, 4, CourierArt.OUTLINE)
			Draw.regular_polygon(d, p, r + 2.0, 4, core)
		"boost":
			Draw.regular_polygon(d, p, r + 6.0, 3, CourierArt.OUTLINE)
			Draw.regular_polygon(d, p, r + 2.5, 3, Pal.AMBER if not is_held else Pal.SNOW)
			d.draw_polyline(PackedVector2Array([p + Vector2(-4, 3), p + Vector2(0, -2), p + Vector2(4, 3)]), Pal.NAVY, 2.0, true)
		_:
			d.draw_circle(p, r + 3.0, CourierArt.OUTLINE)
			d.draw_circle(p, r, core)
	if kind != "boost":
		d.draw_circle(p, r * 0.42, Pal.SNOW if (is_lit or is_held) else Draw.lighten(core, 0.5))
	if is_lit:  # reticle: "you can grab this now"
		var rr := 21.0 + 3.0 * pulse
		for q in 4:
			var a0 := q * PI * 0.5 + 0.3 + (0.0 if App.reduced_motion() else clock * 1.6)
			d.draw_arc(p, rr, a0, a0 + 0.95, 8, Pal.SNOW, 3.0, true)


func _draw_parcel(d: Node2D, p: Vector2, phase: float) -> void:
	var bob := 0.0 if App.reduced_motion() else sin(clock * 3.2 + phase) * 3.0
	var c := p + Vector2(0, bob)
	Draw.glow(d, c, 28.0, Draw.alpha(Pal.AMBER, 0.3), 14)
	Draw.rounded_rect(d, Rect2(c.x - 12, c.y - 11, 24, 22), CourierArt.OUTLINE, 5.0)
	Draw.rounded_rect(d, Rect2(c.x - 10, c.y - 9, 20, 18), Pal.AMBER, 3.5)
	d.draw_rect(Rect2(c.x - 1.6, c.y - 9, 3.2, 18), Pal.SNOW)
	d.draw_rect(Rect2(c.x - 10, c.y - 1.6, 20, 3.2), Pal.SNOW)


func _draw_ring(d: Node2D, ring: Dictionary, used: bool, carrying: bool, back_half: bool) -> void:
	var p: Vector2 = ring["pos"]
	var r := float(ring["r"])
	var col := Pal.AMBER if carrying else Draw.alpha(Pal.SNOW, 0.55)
	if used:
		col = Draw.alpha(Pal.MINT, 0.5)
	# a hoop seen edge-on: the far half is drawn behind the courier, the near half in front
	var pts := PackedVector2Array()
	var a0 := PI * 0.5 if back_half else -PI * 0.5
	for i in 17:
		var a := a0 + PI * float(i) / 16.0
		pts.append(p + Vector2(cos(a) * 11.0, sin(a) * r))
	if back_half:
		if carrying and not used:
			Draw.glow(d, p, r + 26.0, Draw.alpha(Pal.AMBER, 0.22), 18)
		d.draw_polyline(pts, CourierArt.OUTLINE, 8.0, true)
		d.draw_polyline(pts, Draw.darken(col, 0.25), 5.0, true)
	else:
		d.draw_polyline(pts, CourierArt.OUTLINE, 8.0, true)
		d.draw_polyline(pts, col, 5.0, true)
		if used:
			d.draw_polyline(PackedVector2Array([p + Vector2(-7, 0), p + Vector2(-2, 6), p + Vector2(8, -7)]), Pal.MINT, 3.5, true)
		elif carrying:  # small parcel marker: "deliver here"
			var m := p + Vector2(0, -r - 16.0)
			Draw.rounded_rect(d, Rect2(m.x - 7, m.y - 6, 14, 12), Pal.AMBER, 2.5)
			d.draw_rect(Rect2(m.x - 1.2, m.y - 6, 2.4, 12), Pal.SNOW)
			Draw.triangle(d, m + Vector2(-5, 9), m + Vector2(5, 9), m + Vector2(0, 15), Pal.AMBER)


func _draw_hazard(d: Node2D, h: Dictionary) -> void:
	if str(h["kind"]) == "billboard":
		var rect: Rect2 = h["rect"]
		var cx := rect.get_center().x
		d.draw_line(Vector2(cx, float(h["pole_y"])), Vector2(cx, rect.end.y), Color("2B3A66"), 5.0)
		Draw.glow(d, rect.get_center(), 70.0, Draw.alpha(Pal.CORAL, 0.2), 16)
		Draw.rounded_rect(d, rect.grow(4.0), CourierArt.OUTLINE, 6.0)
		Draw.rounded_rect(d, rect.grow(1.5), Pal.CORAL, 4.0)
		var y := rect.position.y + 6.0
		while y < rect.end.y - 4.0:  # hazard stripes: danger is a pattern, not only a colour
			d.draw_line(Vector2(rect.position.x + 2, y + 8), Vector2(rect.end.x - 2, y), Pal.NAVY, 4.0)
			y += 14.0
		var c := Vector2(cx, rect.position.y - 18.0)
		Draw.triangle(d, c + Vector2(-13, 10), c + Vector2(13, 10), c + Vector2(0, -12), CourierArt.OUTLINE)
		Draw.triangle(d, c + Vector2(-9, 7.5), c + Vector2(9, 7.5), c + Vector2(0, -7), Pal.AMBER)
		d.draw_line(c + Vector2(0, -2), c + Vector2(0, 3), Pal.NAVY, 2.2)
		d.draw_circle(c + Vector2(0, 5.6), 1.2, Pal.NAVY)
	else:
		var base: Vector2 = h["base"]
		var amp: Vector2 = h["amp"]
		var p := sim.hazard_pos(h)
		var r := float(h["r"])
		Draw.dashed_line(d, base - amp, base + amp, Draw.alpha(Pal.CORAL, 0.5), 2.0, 5.0, 6.0)  # patrol path is telegraphed
		d.draw_circle(base - amp, 3.0, Draw.alpha(Pal.CORAL, 0.6))
		d.draw_circle(base + amp, 3.0, Draw.alpha(Pal.CORAL, 0.6))
		Draw.glow(d, p, 42.0, Draw.alpha(Pal.CORAL, 0.28), 16)
		var blur := 15.0 if App.reduced_motion() else 13.0 + 4.0 * absf(sin(clock * 40.0))
		for side in [-1.0, 1.0]:
			d.draw_line(p + Vector2(side * 8.0, -6), p + Vector2(side * 16.0, -13), CourierArt.OUTLINE, 3.0)
			Draw.ellipse(d, p + Vector2(side * 17.0, -15), Vector2(blur, 3.0), Draw.alpha(Pal.SNOW, 0.5), 12)
		Draw.rounded_rect(d, Rect2(p.x - r - 2, p.y - r * 0.7 - 2, r * 2 + 4, r * 1.4 + 4), CourierArt.OUTLINE, 9.0)
		Draw.rounded_rect(d, Rect2(p.x - r, p.y - r * 0.7, r * 2, r * 1.4), Color("3A2A4E"), 7.0)
		d.draw_circle(p + Vector2(0, 1), 5.5, Pal.CORAL)
		d.draw_circle(p + Vector2(1.5, -0.5), 2.0, Pal.SNOW)


func _draw_courier(d: Node2D) -> void:
	var tier := sim.chain_tier()
	var rope_col := Pal.chain_color(tier)
	var pose := "run"
	var aim := Vector2.UP
	if sim.dead:
		pose = "fall"
	elif sim.attached:
		aim = (sim.anchor_pos(sim.anchor) - draw_pos).normalized()
		pose = "swing" if not sim.on_ground else "run"
	elif not sim.on_ground:
		pose = "air"

	# motion trail while airborne
	var n := _trail.size()
	if n > 2 and not sim.dead and not App.reduced_motion():
		for i in range(1, n):
			var k := float(i) / float(n)
			d.draw_line(_trail[i - 1], _trail[i], Draw.alpha(rope_col, 0.32 * k), 2.0 + 7.0 * k, true)

	# keep the feet on the roof line while scaling the art up around them
	var art_pos := draw_pos + Vector2(0, -14.0 * (ART_SCALE - 1.0))
	if sim.attached and not sim.dead:
		var ap := sim.anchor_pos(sim.anchor)
		var hand := CourierArt.hand_point(art_pos, aim, ART_SCALE) if not sim.on_ground else art_pos + Vector2(5, -20)
		if sim.sweet:  # the release cue
			d.draw_line(hand, ap, Draw.alpha(Pal.SNOW, 0.35), 13.0, true)
			Draw.ring(d, art_pos, 32.0 + (0.0 if App.reduced_motion() else 3.0 * sin(clock * 20.0)), Pal.SNOW, 3.5)
		d.draw_line(hand, ap, CourierArt.OUTLINE, 6.5, true)
		if str(grapple.get("style", "solid")) == "comet":
			Draw.dashed_line(d, hand, ap, rope_col, 4.0, 9.0, 5.0, -clock * 60.0)
			Draw.star(d, ap, 9.0, Pal.SNOW, 4.0, 4, clock * 3.0)
		else:
			d.draw_line(hand, ap, rope_col, 3.6, true)
		d.draw_circle(ap, 4.5, Pal.SNOW)

	if sim.on_ground and not sim.dead:
		Draw.ellipse(d, Vector2(draw_pos.x, draw_pos.y + 15.0), Vector2(13, 3.5), Color(0, 0, 0, 0.3), 14)
	CourierArt.draw(d, art_pos, outfit, pose, clock, sim.vel, aim, sim.carried, ART_SCALE)
