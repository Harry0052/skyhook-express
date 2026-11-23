class_name Burst
extends Node2D
## Lightweight pooled particle layer (confetti, sparks, dust, bubbles).
## One node draws every particle in a single _draw(), with a hard cap so a busy
## moment can never tank the frame rate. With "Reduce motion" on, bursts are
## thinned out heavily.

const MAX_PARTICLES := 220
enum Shape { CIRCLE, SQUARE, STAR, STREAK }

var _p: Array[Dictionary] = []


func _init() -> void:
	z_index = 40


## Emits `count` particles from `pos` (local coordinates).
func emit(pos: Vector2, count: int, colors: Array, speed: float = 220.0, life: float = 0.7, gravity: float = 500.0, shape: int = Shape.CIRCLE, size: float = 5.0, spread: float = TAU, direction: float = -PI / 2.0) -> void:
	if App.reduced_motion():
		count = int(ceil(count * 0.25))
	for i in count:
		if _p.size() >= MAX_PARTICLES:
			_p.remove_at(0)
		var a := direction + randf_range(-spread * 0.5, spread * 0.5)
		var v := randf_range(0.35, 1.0) * speed
		_p.append({
			"pos": pos, "vel": Vector2(cos(a), sin(a)) * v, "life": life * randf_range(0.6, 1.0), "max": life,
			"col": colors[randi() % colors.size()], "size": size * randf_range(0.6, 1.25),
			"g": gravity, "shape": shape, "rot": randf() * TAU, "spin": randf_range(-8.0, 8.0),
		})
	set_process(true)
	queue_redraw()


func confetti(pos: Vector2, colors: Array, count: int = 40) -> void:
	emit(pos, count, colors, 420.0, 1.3, 620.0, Shape.SQUARE, 7.0, PI * 0.9)


func sparkle(pos: Vector2, color: Color, count: int = 10) -> void:
	emit(pos, count, [color, Draw.lighten(color, 0.5)], 160.0, 0.5, 0.0, Shape.STAR, 6.0)


func dust(pos: Vector2, color: Color, count: int = 8) -> void:
	emit(pos, count, [color], 90.0, 0.4, -40.0, Shape.CIRCLE, 6.0, PI, -PI / 2.0)


func clear() -> void:
	_p.clear()
	queue_redraw()


func active_count() -> int:
	return _p.size()


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	var i := _p.size() - 1
	while i >= 0:
		var p := _p[i]
		p["life"] -= delta
		if p["life"] <= 0.0:
			_p.remove_at(i)
		else:
			p["vel"] = p["vel"] + Vector2(0, p["g"]) * delta
			p["vel"] = p["vel"] * (1.0 - 1.2 * delta)
			p["pos"] = p["pos"] + p["vel"] * delta
			p["rot"] += p["spin"] * delta
		i -= 1
	if _p.is_empty():
		set_process(false)
	queue_redraw()


func _draw() -> void:
	for p in _p:
		var k: float = clampf(p["life"] / p["max"], 0.0, 1.0)
		var c: Color = p["col"]
		c.a *= minf(1.0, k * 2.2)
		var s: float = p["size"] * (0.5 + 0.5 * k)
		var pos: Vector2 = p["pos"]
		match p["shape"]:
			Shape.SQUARE:
				draw_set_transform(pos, p["rot"], Vector2(1.0, 0.45 + 0.55 * absf(sin(p["rot"] * 1.7))))
				draw_rect(Rect2(-s, -s * 0.6, s * 2.0, s * 1.2), c)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			Shape.STAR:
				Draw.star(self, pos, s * 1.4, c, s * 0.5, 4, p["rot"])
			Shape.STREAK:
				var v: Vector2 = p["vel"]
				draw_line(pos, pos - v.normalized() * s * 3.0, c, maxf(1.5, s * 0.5), true)
			_:
				draw_circle(pos, s, c)
