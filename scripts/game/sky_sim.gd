class_name SkySim
extends RefCounted
## The whole Skyhook Express run as a deterministic fixed-step simulation.
## No nodes and no rendering: the view reads this state and drains `events`.
##
## Subsystems from the blueprint live here as plain methods:
##   GrappleController  -> press / release / _attach / _constrain_rope
##   AnchorRegistry     -> anchor_pos / _update_lit
##   CourierState       -> pos / vel / on_ground / attached / dead
##   ScoreCombo         -> chain / mult / score
##   DeliveryPickup     -> _collect

const DT := 1.0 / 60.0
const MAX_EVENTS := 256

## resolve_move() outcomes.
enum Hit { NONE, LAND, LEDGE, BONK, STREET, BILLBOARD, DRONE }
const HIT_NAMES: PackedStringArray = ["", "land", "ledge", "bonk", "street", "billboard", "drone"]

var t: Dictionary
var gen: WorldGen

# --- courier ---------------------------------------------------------------
var pos: Vector2 = Vector2.ZERO      ## body centre
var vel: Vector2 = Vector2.ZERO
var on_ground: bool = true
var attached: bool = false
var dead: bool = false
var roof_i: int = 0                  ## roof being run on / last touched
var anchor: Dictionary = {}
var rope_len: float = 0.0
var attach_time: float = 0.0

# --- input -----------------------------------------------------------------
var held: bool = false
var press_armed: bool = false        ## the current press may still attach
var buffer_left: float = 0.0

## The single anchor the player may grab right now ({} if none).
var lit: Dictionary = {}
## True while letting go right now would land on a perfect-landing pad.
## The view shows it as a glow on the rope: the release cue.
var sweet: bool = false

# --- run stats -------------------------------------------------------------
var time: float = 0.0
var tick: int = 0
var score: int = 0
var start_x: float = 0.0
var max_x: float = 0.0
var meters: int = 0
var carried: int = 0
var deliveries: int = 0
var chain: int = 0
var best_chain: int = 0
var attaches: int = 0
var misses: int = 0
var landings: int = 0
var perfect_landings: int = 0
var perfect_releases: int = 0
var game_overs: int = 0
var death_reason: String = ""
var blocks_cleared: int = 0
var furthest_landed: int = 0
var events: Array[Dictionary] = []

## Look-ahead copies switch this off so they never trim the shared world.
var pruning: bool = true

# Result of the last resolve_move() call (members instead of a Dictionary so
# the hot path allocates nothing).
var hit: int = Hit.NONE
var hit_pos: Vector2 = Vector2.ZERO
var hit_vel: Vector2 = Vector2.ZERO
var hit_roof: int = -1

var _taken: Dictionary = {}          ## "seg:idx" of collected parcels
var _used: Dictionary = {}           ## "seg:idx" of rings already flown through
var _g: float
var _feet: float
var _radius: float
var _ledge: float
var _bounce: float
var _street: float


func _init(tuning: Dictionary, world: WorldGen, start_roof: int = 0) -> void:
	t = tuning
	gen = world
	_g = float(t["gravity"])
	_feet = float(t["feet_offset"])
	_radius = float(t["body_radius"])
	_ledge = float(t["ledge_assist"])
	_bounce = float(t["wall_bounce"])
	_street = float(t["street_y"])
	place_on_roof(gen.first_index())
	start_x = pos.x
	if start_roof != gen.first_index():
		place_on_roof(start_roof)
	max_x = pos.x
	meters = int((max_x - start_x) / float(t["px_per_meter"]))
	furthest_landed = start_roof


## Puts the courier, running, near the start of roof `index` (start, respawn, resume).
func place_on_roof(index: int) -> void:
	var roof: Dictionary = gen.get_segment(index)["roof"]
	roof_i = index
	pos = Vector2(float(roof["x0"]) + minf(44.0, (float(roof["x1"]) - float(roof["x0"])) * 0.2), float(roof["y"]) - _feet)
	vel = Vector2(float(gen.get_segment(index)["speed"]), 0.0)
	on_ground = true
	attached = false
	anchor = {}
	rope_len = 0.0
	press_armed = false
	lit = {}


## Tutorial assist: stand the courier back up on a rooftop after a fall
## (there is no game over while the player is still learning).
func revive(index: int) -> void:
	dead = false
	death_reason = ""
	held = false
	chain = 0
	sweet = false
	events.clear()
	place_on_roof(index)


# ---- world queries ----------------------------------------------------------
func anchor_pos(a: Dictionary, at_time: float = -1.0) -> Vector2:
	var amp: Vector2 = a["amp"]
	if amp == Vector2.ZERO:
		return a["base"]
	var tm := time if at_time < 0.0 else at_time
	return (a["base"] as Vector2) + amp * sin(TAU * (tm / float(a["period"]) + float(a["phase"])))


func hazard_pos(h: Dictionary, at_time: float = -1.0) -> Vector2:
	var tm := time if at_time < 0.0 else at_time
	return (h["base"] as Vector2) + (h["amp"] as Vector2) * sin(TAU * (tm / float(h["period"]) + float(h["phase"])))


func current_rope_len() -> float:
	if attached and str(anchor.get("type", "")) == "boost":
		var k := clampf((time - attach_time) / float(t["boost_reel_time"]), 0.0, 1.0)
		return rope_len * (1.0 - float(t["boost_reel"]) * k)
	return rope_len


func mult() -> int:
	var tiers: Array = t["chain_tiers"]
	var mults: Array = t["chain_mult"]
	var m := int(mults[0])
	for i in tiers.size():
		if chain >= int(tiers[i]):
			m = int(mults[i + 1])
	return m


## 0..3: how many chain tiers (3 / 5 / 10 perfect moves) are active.
func chain_tier() -> int:
	var tier := 0
	for limit in t["chain_tiers"]:
		if chain >= int(limit):
			tier += 1
	return tier


func is_parcel_taken(seg_index: int, item: int) -> bool:
	return _taken.has("%d:%d" % [seg_index, item])


func is_ring_used(seg_index: int, item: int) -> bool:
	return _used.has("%d:%d" % [seg_index, item])


## Recomputes `sweet`: would a release at this instant fly to a later roof and
## touch down on its pad?
func update_sweet() -> bool:
	sweet = false
	if attached and not on_ground and not dead and vel.x > 0.0:
		var pred := predict_release()
		sweet = str(pred["result"]) == "land" and int(pred["roof"]) > roof_i and bool(pred["perfect"])
	return sweet


# ---- input ------------------------------------------------------------------------
## Finger down. Grabs the lit anchor at once; a slightly early press is
## buffered for a moment so near-misses still connect.
func press() -> void:
	if dead or held:
		return
	held = true
	press_armed = true
	buffer_left = float(t["press_buffer"])
	if not attached:
		_update_lit()
		if not lit.is_empty():
			_attach(lit)


## Finger up. Lets go of the rope, keeping all current momentum.
func release() -> void:
	held = false
	press_armed = false
	if dead or not attached:
		return
	var perfect := update_sweet()
	_detach()
	sweet = false
	if perfect:
		perfect_releases += 1
		score += int(t["score"]["perfect_release"]) * mult()
		_emit("perfect_release")
	else:
		_emit("release")


## Swipe down: drop the rope and dive.
func fast_drop() -> void:
	if dead or on_ground:
		return
	if attached:
		_detach()
	press_armed = false
	vel = Vector2(vel.x * float(t["fast_drop_keep_x"]), maxf(vel.y, float(t["fast_drop_speed"])))
	_emit("fastdrop")


# ---- stepping -----------------------------------------------------------------------
func step(dt: float = DT) -> void:
	if dead:
		return
	time += dt
	tick += 1
	_update_lit()
	if held and press_armed and not attached:
		if not lit.is_empty():
			_attach(lit)
		else:
			buffer_left -= dt
			if buffer_left <= 0.0:
				press_armed = false
				misses += 1
				_emit("miss")
	var prev := pos
	if on_ground:
		_step_ground(dt)
	else:
		_step_air(dt, prev)
	if dead:
		return
	_collect(prev)
	_track_progress()
	update_sweet()


func _step_ground(dt: float) -> void:
	var seg := gen.get_segment(roof_i)
	var roof: Dictionary = seg["roof"]
	vel = Vector2(float(seg["speed"]), 0.0)
	pos.x += vel.x * dt
	pos.y = float(roof["y"]) - _feet
	if attached:
		attach_time = time  # a boost anchor starts reeling when the swing starts
		var ap := anchor_pos(anchor)
		var d := pos - ap
		var dist := d.length()
		if dist > rope_len:
			if d.x <= 0.0:
				# still approaching the anchor: the slack rope simply pays out
				if dist > float(t["rope_max"]):
					_detach()
					_emit("release")
				else:
					rope_len = dist
			else:
				# ran past the anchor and the rope went taut: the swing starts here
				on_ground = false
				var n := d / dist
				pos = ap + n * rope_len
				var radial := vel.dot(n)
				if radial > 0.0:
					vel -= n * radial
	if on_ground and pos.x >= float(roof["x1"]):
		on_ground = false
		vel = Vector2(float(seg["speed"]), -float(t["hop_speed"]) * (0.5 if attached else 1.0))
		_emit("hop")


func _step_air(dt: float, prev: Vector2) -> void:
	vel.y += _g * dt
	if attached:
		var d := pos - anchor_pos(anchor)
		var dist := d.length()
		if dist > 1.0:
			var n := d / dist
			if n.y > 0.15:  # under the anchor: lean into the forward swing
				var forward := Vector2(n.y, -n.x)
				if vel.dot(forward) > 0.0 and vel.length() < float(t["max_speed"]):
					var boost := float(t["boost_pump_mult"]) if str(anchor["type"]) == "boost" and time - attach_time < float(t["boost_reel_time"]) else 1.0
					vel += forward * float(t["pump_accel"]) * boost * dt
	var speed := vel.length()
	if speed > float(t["max_speed"]):
		vel = vel * (float(t["max_speed"]) / speed)
	var target := pos + vel * dt
	if attached:
		target = _constrain_rope(target)
	resolve_move(prev, target, vel, time, roof_i)
	pos = hit_pos
	vel = hit_vel
	if attached and hit == Hit.BONK:
		pos = _constrain_rope(pos)  # a wall bump must not leave the rope over-length
	match hit:
		Hit.LAND:
			_land(hit_roof, true)
		Hit.LEDGE:
			_land(hit_roof, false)
			_emit("ledge")
		Hit.BONK:
			_emit("bonk")
		Hit.STREET, Hit.BILLBOARD, Hit.DRONE:
			_die(HIT_NAMES[hit])


## Keeps the courier within rope length of the anchor (tension only) and
## removes the outward radial speed, leaving pure tangential motion.
func _constrain_rope(target: Vector2) -> Vector2:
	var ap := anchor_pos(anchor)
	var d := target - ap
	var dist := d.length()
	var length := current_rope_len()
	if dist > length and dist > 0.001:
		var n := d / dist
		target = ap + n * length
		var radial := vel.dot(n)
		if radial > 0.0:
			vel -= n * radial
	return target


## Resolves one airborne move p0 -> p1. It changes no run state (only the
## hit_* result members), so the same rules drive the real run, the
## auto-player's look-ahead and the tests.
func resolve_move(p0: Vector2, p1: Vector2, v: Vector2, at_time: float, near_roof: int) -> int:
	hit = Hit.NONE
	hit_pos = p1
	hit_vel = v
	hit_roof = -1
	var feet0 := p0.y + _feet
	var feet1 := p1.y + _feet
	var lo := minf(p0.x, p1.x) - _radius - 4.0
	var hi := maxf(p0.x, p1.x) + _radius + 4.0
	var first := maxi(gen.first_index(), near_roof - 1)
	for j in range(first, near_roof + 4):
		var seg := gen.get_segment(j)
		var rx0: float = seg["x0"]
		if hi < rx0:
			break  # roofs are ordered left to right: nothing further can be touched
		var rx1: float = seg["x1"]
		if lo <= rx1:
			var ry: float = seg["y"]
			# landing on the roof top
			if v.y >= 0.0 and feet0 <= ry + 0.01 and feet1 >= ry:
				var s := 0.0 if feet1 - feet0 < 0.0001 else (ry - feet0) / (feet1 - feet0)
				var xc := lerpf(p0.x, p1.x, s)
				if xc >= rx0 - 4.0 and xc <= rx1 + 4.0:
					hit_pos = Vector2(clampf(xc, rx0 + 1.0, rx1 - 0.5), ry - _feet)
					hit = Hit.LAND
					hit_roof = j
					return hit
				# Coming down on the very lip, with only part of the body over the roof:
				# scramble up. (Without this the body sank through the corner of the building.)
				if xc + _radius > rx0 and xc - _radius < rx1:
					hit_pos = Vector2(rx0 + 8.0 if xc < rx0 else rx1 - 8.0, ry - _feet)
					hit = Hit.LEDGE
					hit_roof = j
					return hit
			# left wall (flying right into the building face)
			if p0.x + _radius <= rx0 and p1.x + _radius > rx0:
				var sw := (rx0 - (p0.x + _radius)) / maxf(0.0001, p1.x - p0.x)
				var feet_c := lerpf(feet0, feet1, sw)
				if feet_c > ry + 0.01:
					if feet_c <= ry + _ledge:
						hit_pos = Vector2(rx0 + 8.0, ry - _feet)
						hit = Hit.LEDGE
						hit_roof = j
						return hit
					hit_pos = Vector2(rx0 - _radius, lerpf(p0.y, p1.y, sw))
					hit_vel = Vector2(-absf(v.x) * _bounce, v.y)
					hit = Hit.BONK
					hit_roof = j
					p1 = hit_pos
					feet1 = p1.y + _feet
			# right wall (swinging back into the building just left)
			elif p0.x - _radius >= rx1 and p1.x - _radius < rx1:
				var sb := ((p0.x - _radius) - rx1) / maxf(0.0001, p0.x - p1.x)
				if lerpf(feet0, feet1, sb) > ry + 0.01:
					hit_pos = Vector2(rx1 + _radius, lerpf(p0.y, p1.y, sb))
					hit_vel = Vector2(absf(v.x) * _bounce, v.y)
					hit = Hit.BONK
					hit_roof = j
					p1 = hit_pos
					feet1 = p1.y + _feet
		for h in seg["hazards"]:
			if str(h["kind"]) == "billboard":
				var rect: Rect2 = h["rect"]
				var nearest := Vector2(clampf(p1.x, rect.position.x, rect.end.x), clampf(p1.y, rect.position.y, rect.end.y))
				if nearest.distance_squared_to(p1) < _radius * _radius:
					hit = Hit.BILLBOARD
					return hit
			else:
				var reach := float(h["r"]) + _radius * 0.85
				if hazard_pos(h, at_time).distance_squared_to(p1) < reach * reach:
					hit = Hit.DRONE
					return hit
	if feet1 >= _street:
		hit = Hit.STREET
	return hit


## What would happen if the rope were released right now (free flight only).
## Returns {result: land|ledge|street|billboard|drone|timeout, roof, perfect, ring, steps}.
func predict_release(max_steps: int = 170, want_ring: bool = false) -> Dictionary:
	var p := pos
	var v := vel
	var tm := time
	var ring := false
	for s in max_steps:
		v.y += _g * DT
		var p1 := p + v * DT
		tm += DT
		if want_ring and not ring:
			ring = _crosses_ring(p, p1)
		resolve_move(p, p1, v, tm, roof_i)
		p = hit_pos
		v = hit_vel
		if hit == Hit.LAND or hit == Hit.LEDGE:
			var seg := gen.get_segment(hit_roof)
			var roof: Dictionary = seg["roof"]
			return {"result": HIT_NAMES[hit], "roof": hit_roof, "ring": ring, "steps": s, "x": p.x,
				"perfect": hit == Hit.LAND and p.x >= float(roof["pad0"]) and p.x <= float(roof["pad1"])}
		if hit >= Hit.STREET:
			return {"result": HIT_NAMES[hit], "roof": -1, "perfect": false, "ring": ring, "steps": s, "x": p.x}
	return {"result": "timeout", "roof": -1, "perfect": false, "ring": ring, "steps": max_steps, "x": p.x}


# ---- internals ------------------------------------------------------------------------
func _update_lit() -> void:
	if attached or dead:
		lit = {}
		return
	var best: Dictionary = {}
	var best_cost := INF
	var reach := float(t["rope_max"])
	var first := maxi(gen.first_index(), roof_i - 1)
	for j in range(first, roof_i + 3):
		for a in gen.get_segment(j)["anchors"]:
			var d := anchor_pos(a) - pos
			var dist := d.length()
			if dist > reach or d.y > -float(t["lit_min_up"]) or d.x < -float(t["lit_back"]):
				continue
			var cost := dist
			if not lit.is_empty() and int(lit["id"]) == int(a["id"]):
				cost -= float(t["lit_hysteresis"])  # stickiness prevents flicker between two anchors
			if cost < best_cost:
				best_cost = cost
				best = a
	lit = best


func _attach(a: Dictionary) -> void:
	attached = true
	anchor = a
	rope_len = clampf(pos.distance_to(anchor_pos(a)), float(t["rope_min"]), float(t["rope_max"]))
	attach_time = time
	press_armed = false
	attaches += 1
	lit = {}
	_emit("attach", {"anchor": int(a["id"]), "kind": str(a["type"]), "at": anchor_pos(a)})


func _detach() -> void:
	attached = false
	anchor = {}
	rope_len = 0.0


func _land(index: int, may_be_perfect: bool) -> void:
	on_ground = true
	var came_from := roof_i
	roof_i = index
	vel = Vector2(float(gen.get_segment(index)["speed"]), 0.0)
	if attached:
		_detach()
	press_armed = false  # a held finger must lift before it can grab again
	landings += 1
	var roof: Dictionary = gen.get_segment(index)["roof"]
	var advanced := index > came_from
	var perfect := may_be_perfect and advanced and pos.x >= float(roof["pad0"]) and pos.x <= float(roof["pad1"])
	if perfect:
		perfect_landings += 1
		_bump_chain()
		score += int(t["score"]["perfect_land"]) * mult()
		_emit("perfect_land", {"roof": index})
	else:
		if chain > 0:
			_emit("chain_break", {"lost": chain})
		chain = 0
		if advanced:
			score += int(t["score"]["land"])
		_emit("land", {"roof": index})
	if index > furthest_landed:
		var per_block := int(t["roofs_per_block"])
		var tut := gen.tutorial_count()
		for r in range(furthest_landed + 1, index + 1):
			if r > tut and (r - tut) % per_block == 0:
				blocks_cleared += 1
				score += int(t["score"]["block"])
				_emit("block", {"block": blocks_cleared})
		furthest_landed = index
	if pruning:
		gen.prune(roof_i - 2)


func _bump_chain() -> void:
	var before := chain_tier()
	chain += 1
	best_chain = maxi(best_chain, chain)
	if chain_tier() > before:
		_emit("tier", {"tier": chain_tier()})


func _die(reason: String) -> void:
	if dead:
		return
	dead = true
	game_overs += 1
	death_reason = reason
	attached = false
	anchor = {}
	held = false
	press_armed = false
	lit = {}
	sweet = false
	_emit("die", {"reason": reason})


func _collect(prev: Vector2) -> void:
	var first := maxi(gen.first_index(), roof_i - 1)
	var pick_r := float(t["pickup_radius"])
	for j in range(first, roof_i + 3):
		var seg := gen.get_segment(j)
		var parcels: Array = seg["parcels"]
		for k in parcels.size():
			var key := "%d:%d" % [j, k]
			if _taken.has(key) or carried >= int(t["carry_max"]):
				continue
			if (parcels[k]["pos"] as Vector2).distance_squared_to(pos) <= pick_r * pick_r:
				_taken[key] = true
				carried += 1
				_emit("pickup", {"at": parcels[k]["pos"]})
		var rings: Array = seg["rings"]
		for k in rings.size():
			var key := "%d:%d" % [j, k]
			if _used.has(key):
				continue
			var rp: Vector2 = rings[k]["pos"]
			if prev.x < rp.x and pos.x >= rp.x:
				var s := (rp.x - prev.x) / maxf(0.0001, pos.x - prev.x)
				if absf(lerpf(prev.y, pos.y, s) - rp.y) <= float(rings[k]["r"]):
					_used[key] = true
					if carried > 0:
						var count := carried
						carried = 0
						deliveries += count
						_bump_chain()
						score += int(t["score"]["delivery"]) * count * mult()
						_emit("deliver", {"count": count, "at": rp})
					else:
						_emit("ring_empty", {"at": rp})


func _crosses_ring(p0: Vector2, p1: Vector2) -> bool:
	var first := maxi(gen.first_index(), roof_i - 1)
	for j in range(first, roof_i + 3):
		for ring in gen.get_segment(j)["rings"]:
			var rp: Vector2 = ring["pos"]
			if p0.x < rp.x and p1.x >= rp.x:
				var s := (rp.x - p0.x) / maxf(0.0001, p1.x - p0.x)
				if absf(lerpf(p0.y, p1.y, s) - rp.y) <= float(ring["r"]):
					return true
	return false


func _track_progress() -> void:
	if pos.x > max_x:
		max_x = pos.x
		var now := int((max_x - start_x) / float(t["px_per_meter"]))
		if now > meters:
			score += (now - meters) * int(t["score"]["meter"])
			meters = now


func _emit(type: String, extra: Dictionary = {}) -> void:
	var e := {"type": type, "pos": pos, "tick": tick}
	for k in extra:
		e[k] = extra[k]
	events.append(e)
	if events.size() > MAX_EVENTS:
		events.remove_at(0)


# ---- snapshots (auto-player look-ahead, session resume) ----------------------------------
func snapshot() -> Dictionary:
	return {
		"pos": pos, "vel": vel, "on_ground": on_ground, "attached": attached, "dead": dead, "roof_i": roof_i,
		"anchor": anchor, "rope_len": rope_len, "attach_time": attach_time, "held": held,
		"press_armed": press_armed, "buffer_left": buffer_left, "lit": lit, "sweet": sweet, "time": time, "tick": tick,
		"score": score, "max_x": max_x, "meters": meters, "carried": carried, "deliveries": deliveries,
		"chain": chain, "best_chain": best_chain, "attaches": attaches, "misses": misses, "landings": landings,
		"perfect_landings": perfect_landings, "perfect_releases": perfect_releases, "game_overs": game_overs,
		"death_reason": death_reason, "blocks_cleared": blocks_cleared, "furthest_landed": furthest_landed,
		"taken": _taken.duplicate(), "used": _used.duplicate(),
	}


func restore(s: Dictionary) -> void:
	pos = s["pos"]
	vel = s["vel"]
	on_ground = s["on_ground"]
	attached = s["attached"]
	dead = s["dead"]
	roof_i = s["roof_i"]
	anchor = s["anchor"]
	rope_len = s["rope_len"]
	attach_time = s["attach_time"]
	held = s["held"]
	press_armed = s["press_armed"]
	buffer_left = s["buffer_left"]
	lit = s["lit"]
	sweet = s["sweet"]
	time = s["time"]
	tick = s["tick"]
	score = s["score"]
	max_x = s["max_x"]
	meters = s["meters"]
	carried = s["carried"]
	deliveries = s["deliveries"]
	chain = s["chain"]
	best_chain = s["best_chain"]
	attaches = s["attaches"]
	misses = s["misses"]
	landings = s["landings"]
	perfect_landings = s["perfect_landings"]
	perfect_releases = s["perfect_releases"]
	game_overs = s["game_overs"]
	death_reason = s["death_reason"]
	blocks_cleared = s["blocks_cleared"]
	furthest_landed = s["furthest_landed"]
	_taken = (s["taken"] as Dictionary).duplicate()
	_used = (s["used"] as Dictionary).duplicate()
	events.clear()


## Restores banked progress when a saved session is resumed on a rooftop.
func apply_checkpoint(cp: Dictionary) -> void:
	score = int(cp.get("score", 0))
	deliveries = int(cp.get("deliveries", 0))
	chain = int(cp.get("chain", 0))
	best_chain = maxi(chain, int(cp.get("best_chain", 0)))
	carried = clampi(int(cp.get("carried", 0)), 0, int(t["carry_max"]))
	blocks_cleared = int(cp.get("blocks", 0))
	perfect_landings = int(cp.get("perfect_landings", 0))
	perfect_releases = int(cp.get("perfect_releases", 0))
	landings = int(cp.get("landings", 0))


func checkpoint() -> Dictionary:
	return {"roof": roof_i, "score": score, "deliveries": deliveries, "chain": chain, "best_chain": best_chain,
		"carried": carried, "blocks": blocks_cleared, "meters": meters,
		"perfect_landings": perfect_landings, "perfect_releases": perfect_releases, "landings": landings}
