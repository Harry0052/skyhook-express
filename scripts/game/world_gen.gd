class_name WorldGen
extends RefCounted
## RoofChunkSpawner: deterministic, seeded skyline generator.
##
## The city is an endless row of "segments": one rooftop plus the gap after it
## (anchor, optional hazard, parcel and delivery ring). Segments come from the
## authored chunks in data/chunks.json, lightly jittered by a hash of
## (seed, index), so the same seed always produces the same city on every
## device.
##
## Gap widths are not authored by hand: each one is derived from the measured
## swing reach (data/reach.json, produced by tools/calibrate_reach.gd) so that
## the ideal release lands `depth` pixels onto the next roof, right on its
## perfect-landing pad. After the difficulty ramp the pattern repeats with a
## fixed period, which lets the test suite verify every gap a player can meet.

const Y_HIGHEST := -540.0
const Y_LOWEST := -250.0
const START_Y := -360.0

var seed_value: int
var hood: String
var tutorial: bool

var _t: Dictionary
var _data: Dictionary
var _reach: Dictionary
var _segs: Array[Dictionary] = []
var _first: int = 0
var _cursor_x: float = 0.0
var _cursor_y: float = START_Y
var _next_pad: Vector2 = Vector2(-1.0, -1.0)  # (offset from roof x0, width) decided by the gap before it
var _tut_count: int = 0
var _fixed: bool = false


func _init(p_seed: int, tuning: Dictionary, chunk_data: Dictionary, reach_table: Dictionary, p_hood: String = "hood_dusk", p_tutorial: bool = false) -> void:
	seed_value = p_seed
	_t = tuning
	_data = chunk_data
	_reach = reach_table
	if not chunk_data.is_empty():
		hood = p_hood if (chunk_data["neighborhoods"] as Dictionary).has(p_hood) else "hood_dusk"
		tutorial = p_tutorial
		_tut_count = (chunk_data["tutorial"] as Array).size() if tutorial else 0


## A hand-built world (unit tests, reach calibration). `roofs` is an array of
## {x0, w, y, anchor?, hazard?, parcel?, ring?, speed?}; anchors/hazards are
## placed in the gap after each roof exactly as the generator would.
static func synthetic(tuning: Dictionary, roofs: Array) -> WorldGen:
	var g := WorldGen.new(0, tuning, {}, {})
	g._fixed = true
	for i in roofs.size():
		var r: Dictionary = roofs[i]
		var has_next := i + 1 < roofs.size()
		var nxt: Dictionary = roofs[i + 1] if has_next else {"x0": float(r["x0"]) + float(r["w"]) + 6000.0, "y": float(r["y"])}
		var spec := {
			"anchor": str(r.get("anchor", "fixed")) if has_next else "none",
			"hazard": str(r.get("hazard", "none")), "parcel": str(r.get("parcel", "none")), "ring": str(r.get("ring", "none")),
			"speed": float(r.get("speed", tuning["run_speed_min"])), "pad": r.get("pad", Vector2(-1.0, -1.0)),
			"amp": r.get("amp", Vector2.ZERO), "phase": float(r.get("phase", 0.0)), "hazard_phase": float(r.get("hazard_phase", 0.0)),
		}
		g._segs.append(build_segment(tuning, i, float(r["x0"]), float(r["w"]), float(r["y"]), float(nxt["x0"]), float(nxt["y"]), spec))
	return g


## Stable pseudo-random float in [0, 1) for (seed, index, salt).
func rnd(index: int, salt: int) -> float:
	var h: int = ((seed_value & 0x7FFFFFFF) * 374761393 + index * 668265263 + salt * 1013904223) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


func tutorial_count() -> int:
	return _tut_count


## Index used for pattern lookups: identical to `i` during the ramp, then
## cycling with a fixed period so late-game layouts are a verified, finite set.
func pattern_index(i: int) -> int:
	var cap := _tut_count + int(_t["speed_ramp_roofs"])
	if i < cap:
		return i
	return cap + (i - cap) % int(_t["loop_period_roofs"])


## Number of distinct segments a player can ever meet with this seed.
func distinct_count() -> int:
	return _tut_count + int(_t["speed_ramp_roofs"]) + int(_t["loop_period_roofs"])


func speed_for(i: int) -> float:
	var k := clampf(float(i - _tut_count) / float(_t["speed_ramp_roofs"]), 0.0, 1.0)
	return lerpf(float(_t["run_speed_min"]), float(_t["run_speed_max"]), k)


func chunk_id_for(i: int) -> String:
	if i < _tut_count:
		return "tutorial"
	var chunk_n := (pattern_index(i) - _tut_count) / int(_t["roofs_per_block"])
	var info: Dictionary = _data["neighborhoods"][hood]
	if chunk_n == 0:
		return str(info["first"])
	var mix: Array = info["mix"]
	return str(mix[int(rnd(chunk_n, 11) * mix.size()) % mix.size()])


func slot_for(i: int) -> Dictionary:
	if i < _tut_count:
		return _data["tutorial"][i]
	var slots: Array = _data["chunks"][chunk_id_for(i)]["slots"]
	return slots[(pattern_index(i) - _tut_count) % slots.size()]


## Horizontal distance from a roof's edge to where the ideal release lands,
## for an anchor of `kind`, at run speed `speed`, onto a roof `dy` lower.
func reach_for(kind: String, speed: float, dy: float) -> float:
	var table: Array = _reach["boost"] if kind == "boost" else _reach["fixed"]
	var speeds: Array = _reach["speeds"]
	var dys: Array = _reach["dys"]
	var si := _bracket(speeds, speed)
	var di := _bracket(dys, dy)
	var sk := clampf((speed - float(speeds[si])) / maxf(0.001, float(speeds[si + 1]) - float(speeds[si])), 0.0, 1.0)
	var dk := clampf((dy - float(dys[di])) / maxf(0.001, float(dys[di + 1]) - float(dys[di])), 0.0, 1.0)
	var a := lerpf(float(table[si][di]), float(table[si][di + 1]), dk)
	var b := lerpf(float(table[si + 1][di]), float(table[si + 1][di + 1]), dk)
	return lerpf(a, b, sk)


func _bracket(axis: Array, value: float) -> int:
	var i := 0
	while i < axis.size() - 2 and value > float(axis[i + 1]):
		i += 1
	return i


## Segment `i` (generated on demand, in order). i must not be older than the pruned window.
func get_segment(i: int) -> Dictionary:
	assert(i >= _first, "segment %d was already pruned" % i)
	while _first + _segs.size() <= i:
		_segs.append(_generate(_first + _segs.size()))
	return _segs[i - _first]


func first_index() -> int:
	return _first


func generated_count() -> int:
	return _first + _segs.size()


## Drops segments older than `keep_from` so memory stays bounded on long runs.
func prune(keep_from: int) -> void:
	while _first < keep_from and _segs.size() > 1:
		_segs.pop_front()
		_first += 1


func window_size() -> int:
	return _segs.size()


func _generate(i: int) -> Dictionary:
	if _fixed:  # synthetic worlds end in empty, far-away filler roofs
		var last: Dictionary = _segs.back()
		var fx0 := float(last["x1"]) + 6000.0
		return build_segment(_t, i, fx0, 400.0, float(last["y"]), fx0 + 6400.0, float(last["y"]),
			{"anchor": "none", "hazard": "none", "parcel": "none", "ring": "none", "speed": float(last["speed"]), "pad": Vector2(-1.0, -1.0), "amp": Vector2.ZERO, "phase": 0.0, "hazard_phase": 0.0})
	var slot := slot_for(i)
	var k := pattern_index(i)
	var is_tut := i < _tut_count
	var jitter := 0.0 if is_tut else 1.0
	var speed := speed_for(i)

	var w := float(slot["w"]) * (1.0 + jitter * (rnd(k, 1) - 0.5) * 0.14)
	var x0 := _cursor_x
	var y := _cursor_y
	# Heights are authored (no jitter) and sum to zero per chunk, so the skyline
	# never drifts and late-game layouts repeat exactly.
	var next_y := clampf(y + float(slot["dy"]), Y_HIGHEST, Y_LOWEST)
	next_y = maxf(next_y, y - float(_t["max_climb"]))  # a swing can only gain so much height
	var kind := str(slot["anchor"])
	var depth := float(slot["depth"]) + jitter * (rnd(k, 2) - 0.5) * 12.0
	var gap := maxf(float(_t["min_gap"]), reach_for(kind, speed, next_y - y) - depth)
	var next_x0 := x0 + w + gap

	var amp := Vector2.ZERO
	if kind == "mover":
		amp = Vector2(0.0, 22.0) if rnd(k, 4) < 0.5 else Vector2(24.0, 0.0)
	var spec := {
		"anchor": kind, "hazard": str(slot["hazard"]), "parcel": str(slot["parcel"]), "ring": str(slot["ring"]),
		"speed": speed, "pad": _next_pad, "amp": amp, "phase": rnd(k, 5), "hazard_phase": rnd(k, 6),
	}
	var seg := build_segment(_t, i, x0, w, y, next_x0, next_y, spec)
	seg["style"] = int(rnd(k, 7) * 4.0) % 4
	seg["props"] = int(rnd(k, 8) * 6.0) % 6
	seg["chunk"] = chunk_id_for(i)
	seg["tutorial"] = is_tut
	var extra := float(_t["pad_extra_mover"]) if kind == "mover" else 0.0
	_next_pad = Vector2(depth - float(_t["pad_before"]) - extra, float(_t["pad_before"]) + float(_t["pad_after"]) + extra * 2.0)
	_cursor_x = next_x0
	_cursor_y = next_y
	return seg


## Lays out one segment. Everything that touches gameplay geometry is here, so
## generated cities, hand-built test worlds and calibration share one code path.
static func build_segment(t: Dictionary, i: int, x0: float, w: float, y: float, next_x0: float, next_y: float, spec: Dictionary) -> Dictionary:
	var x1 := x0 + w
	var gap := next_x0 - x1
	var pad: Vector2 = spec["pad"]
	if pad.x < 0.0:
		pad = Vector2(w * 0.2, clampf(w * 0.3, 40.0, 80.0))
	var roof := {"x0": x0, "x1": x1, "y": y, "pad0": x0 + pad.x, "pad1": minf(x1 - 6.0, x0 + pad.x + pad.y)}

	var anchors: Array[Dictionary] = []
	var kind := str(spec["anchor"])
	# Anchors hang at a fixed offset from the roof being left, so every swing
	# starts the same way whatever the next roof's height.
	var base := Vector2(x1 + float(t["anchor_dx"]), y - float(t["anchor_h"]))
	if kind != "none":
		anchors.append({"id": i, "type": kind, "base": base, "amp": spec["amp"], "period": 2.6, "phase": float(spec["phase"])})

	var hazards: Array[Dictionary] = []
	match str(spec["hazard"]):
		"billboard":
			# A sign on a pole at the far roof's near edge: come in under it or sail over it.
			hazards.append({"kind": "billboard", "rect": Rect2(next_x0 + 34.0, next_y - 214.0, 24.0, 84.0), "pole_y": next_y})
		"drone":
			# Patrols up and down across the approach: time the launch or keep the arc low.
			# (never paired with a moving anchor in the authored chunks: two independent
			# moving parts in one gap made some timings unfair - see docs/seed_pool_report.txt)
			hazards.append({"kind": "drone", "base": Vector2(next_x0 - 52.0, next_y - 146.0), "amp": Vector2(0.0, 42.0), "period": 2.3, "phase": float(spec["hazard_phase"]), "r": 14.0})

	var parcels: Array[Dictionary] = []
	match str(spec["parcel"]):
		"roof":
			parcels.append({"pos": Vector2(x0 + w * 0.64, y - float(t["feet_offset"]) - 8.0)})
		"air":
			parcels.append({"pos": Vector2(base.x + 20.0, base.y + 196.0)})  # at the bottom of the swing

	var rings: Array[Dictionary] = []
	var heights: Dictionary = t["ring_heights"]
	if heights.has(str(spec["ring"])):
		# Rings sit just past the release point, on the measured flight band
		# (tools/flight_stats.gd): low / mid / high ask for different timings.
		var lift := float(t["ring_boost_lift"]) if kind == "boost" else 0.0
		rings.append({"pos": Vector2(x1 + float(t["ring_dx"]), y - float(heights[str(spec["ring"])]) - lift), "r": float(t["ring_radius"]), "level": str(spec["ring"])})

	return {
		"i": i, "roof": roof, "x0": x0, "x1": x1, "y": y,
		"anchors": anchors, "hazards": hazards, "parcels": parcels, "rings": rings,
		"speed": float(spec["speed"]), "gap": gap, "chunk": "", "tutorial": false, "style": 0, "props": 0,
	}
