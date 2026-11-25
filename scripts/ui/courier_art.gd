class_name CourierArt
extends RefCounted
## Draws the courier from simple shapes (original art, no sprites).
## Poses: run | air | swing | fall. All coordinates are relative to the body
## centre; the feet are 14 px below it.

const OUTLINE := Color("0B1326")


## `aim` is the direction towards the anchor (only used while swinging).
static func draw(ci: CanvasItem, pos: Vector2, outfit: Dictionary, pose: String, clock: float, vel: Vector2, aim: Vector2 = Vector2.UP, carried: int = 0, scale: float = 1.0) -> void:
	var jacket := Pal.hex(outfit.get("jacket", "FFB45E"))
	var trim := Pal.hex(outfit.get("trim", "F7F8FC"))
	var scarf := Pal.hex(outfit.get("scarf", "4DD5FF"))
	var helmet := Pal.hex(outfit.get("helmet", "F7F8FC"))
	var visor := Pal.hex(outfit.get("visor", "14213D"))

	var lean := 0.1
	match pose:
		"air":
			lean = clampf(atan2(vel.y, maxf(60.0, absf(vel.x))) * 0.55, -0.55, 0.7)
		"swing":
			lean = clampf(-aim.angle_to(Vector2.UP) * 0.5, -0.6, 0.6)
		"fall":
			lean = clock * 9.0
	ci.draw_set_transform(pos, lean, Vector2(scale, scale))

	# scarf: trails behind, longer and flatter at speed
	var speed_k := clampf(vel.length() / 600.0, 0.15, 1.0)
	var wave := sin(clock * 14.0) * 2.5
	var s0 := Vector2(-3, -8)
	var s1 := Vector2(-11 - 6 * speed_k, -9 + wave)
	var s2 := Vector2(-18 - 12 * speed_k, -6 - wave * 1.4 + (1.0 - speed_k) * 6.0)
	ci.draw_polyline(PackedVector2Array([s0, s1, s2]), OUTLINE, 7.5, true)
	ci.draw_polyline(PackedVector2Array([s0, s1, s2]), scarf, 4.5, true)
	ci.draw_circle(s2, 2.6, scarf)

	# satchel + carried parcels on the back
	Draw.rounded_rect(ci, Rect2(-13.5, -8.5, 10, 14), OUTLINE, 3.0)
	Draw.rounded_rect(ci, Rect2(-12, -7, 7, 11), Draw.darken(jacket, 0.35), 2.0)
	for i in mini(carried, 3):
		var box := Rect2(-14, -17.0 - i * 8.0, 9, 7.5)
		Draw.rounded_rect(ci, box.grow(1.2), OUTLINE, 2.0)
		Draw.rounded_rect(ci, box, Pal.AMBER, 1.5)
		ci.draw_line(Vector2(box.position.x + 4.5, box.position.y), Vector2(box.position.x + 4.5, box.end.y), Pal.SNOW, 1.4)

	# legs
	var hip := Vector2(0, 4)
	var foot_a: Vector2
	var foot_b: Vector2
	match pose:
		"run":
			var ph := clock * 17.0
			foot_a = Vector2(sin(ph) * 7.5, 13.5 - maxf(0.0, cos(ph)) * 4.5)
			foot_b = Vector2(sin(ph + PI) * 7.5, 13.5 - maxf(0.0, cos(ph + PI)) * 4.5)
		"swing":
			foot_a = Vector2(-7, 11.5)
			foot_b = Vector2(-2, 13.0)
		"fall":
			foot_a = Vector2(-7, 9)
			foot_b = Vector2(7, 10)
		_:
			foot_a = Vector2(-5, 10.5)
			foot_b = Vector2(4, 12.0)
	for foot in [foot_b, foot_a]:
		Draw.capsule(ci, hip, foot, 7.5, OUTLINE)
	for foot in [foot_b, foot_a]:
		Draw.capsule(ci, hip, foot, 4.5, Color("22335E"))
		Draw.ellipse(ci, foot + Vector2(1.5, 0.5), Vector2(3.6, 2.4), trim, 12)

	# far arm (behind the body)
	var shoulder := Vector2(0.5, -6)
	var hand_far: Vector2
	var hand_near: Vector2
	match pose:
		"run":
			hand_far = shoulder + Vector2(sin(clock * 17.0) * 7.0, 8.0)
			hand_near = shoulder + Vector2(sin(clock * 17.0 + PI) * 7.0, 8.0)
		"swing":
			hand_far = shoulder + aim.rotated(-lean).normalized() * 12.0
			hand_near = shoulder + aim.rotated(-lean).normalized() * 12.5 + Vector2(2, 1)
		"fall":
			hand_far = shoulder + Vector2(-9, -7)
			hand_near = shoulder + Vector2(9, -7)
		_:
			hand_far = shoulder + Vector2(-8, 3)
			hand_near = shoulder + Vector2(-6, 6)
	Draw.capsule(ci, shoulder, hand_far, 6.5, OUTLINE)
	Draw.capsule(ci, shoulder, hand_far, 3.8, Draw.darken(jacket, 0.18))

	# body
	Draw.capsule(ci, Vector2(0, -6.5), Vector2(0, 4), 16.5, OUTLINE)
	Draw.capsule(ci, Vector2(0, -6.5), Vector2(0, 4), 13.0, jacket)
	ci.draw_line(Vector2(-5.5, -1), Vector2(5.5, -1), trim, 2.2)
	ci.draw_line(Vector2(-4, -7.5), Vector2(3, 3.5), Draw.darken(jacket, 0.3), 2.0)  # satchel strap

	# head
	ci.draw_circle(Vector2(1.5, -15), 9.3, OUTLINE)
	ci.draw_circle(Vector2(1.5, -15), 7.6, helmet)
	Draw.rounded_rect(ci, Rect2(2.2, -18.2, 7.4, 5.6), visor, 2.4)
	ci.draw_line(Vector2(3.6, -17.0), Vector2(6.4, -17.0), Draw.alpha(Pal.SNOW, 0.75), 1.3)

	# near arm (in front)
	Draw.capsule(ci, shoulder, hand_near, 6.5, OUTLINE)
	Draw.capsule(ci, shoulder, hand_near, 3.8, jacket)
	ci.draw_circle(hand_near, 2.6, trim)

	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Where the rope leaves the courier's hand, in the same space as `pos`.
static func hand_point(pos: Vector2, aim: Vector2, scale: float = 1.0) -> Vector2:
	return pos + (Vector2(0.5, -6) + aim.normalized() * 12.0) * scale
