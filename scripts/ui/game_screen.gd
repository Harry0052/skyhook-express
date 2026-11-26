extends Screen
## The run itself: owns the RunSession, turns touches into press / release /
## fast-drop, steps the simulation at a fixed 60 Hz and turns simulation events
## into sound, particles and HUD feedback. No game rules live here.

const SWIPE_PX := 56.0
const SWIPE_MSEC := 400
const TUTORIAL_SLOW := 0.3

var session: RunSession
var sim: SkySim
var backdrop: SkyBackdrop
var view: SkyView
var hud: GameHud
var coach: Coach
var clock: SimClock = SimClock.new()
## When true the reference auto-player drives the courier (demo / play-test bot).
var autoplay: bool = false

var _bot: Autopilot
var _prev_pos: Vector2 = Vector2.ZERO
var _touch_index: int = -1
var _touch_start: Vector2 = Vector2.ZERO
var _touch_msec: int = 0
var _dropped: bool = false
var _tutorial: bool = false
var _slow_budget: float = 0.0
var _budget_roof: int = -1
var _over: bool = false
var _over_left: float = 0.0
var _started: bool = false
var _intro: KitModal
var _hint_text: String = ""
var _hint_left: float = 0.0
var _hint_gesture: String = "none"
var _miss_hints: int = 0
var _ring_hint_done: bool = false
var _results_sent: bool = false


func _enter() -> void:
	GameData.ensure_loaded()
	var want_resume := bool(screen_args.get("resume", false)) and Progress.has_resumable_session(Save.data)
	_tutorial = not bool(Save.data["tutorial_complete"]) and not want_resume
	session = RunSession.resume(Save.data) if want_resume else RunSession.start_new(Save.data, _tutorial)
	sim = session.sim
	Save.commit()
	_bot = Autopilot.new(sim, 4)
	_prev_pos = sim.pos

	var hood := Progress.find_item(session.hood)
	backdrop = SkyBackdrop.new(hood)
	add_child(backdrop)
	view = SkyView.new()
	view.name = "SkyView"
	add_child(view)
	view.setup(sim, hood, Progress.equipped_item(Save.data, "outfit"), Progress.equipped_item(Save.data, "grapple"))
	hud = GameHud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.pause_pressed.connect(func() -> void: App.pause())
	coach = Coach.new()
	coach.name = "Coach"
	add_child(coach)
	get_viewport().size_changed.connect(_on_resized)
	App.paused_changed.connect(_on_paused_changed)
	_on_resized()
	hud.refresh(sim)

	Audio.play_music("theme")
	App.set_state("TUTORIAL" if _tutorial else "PLAYING")
	if _tutorial and not bool(screen_args.get("skip_intro", false)):
		_show_intro()
	else:
		_started = true
		if session.resumed:
			hud.banner("RUN RESUMED", Pal.CYAN)


func _on_resized() -> void:
	if view == null:
		return
	view.set_view_size(size if size.x > 0.0 else App.viewport_size())
	view.snap_camera()
	backdrop.scroll_x = view.cam.x


func _on_paused_changed(paused: bool) -> void:
	if not paused:
		_end_touch()  # a finger lifted while the pause menu was open must not stay "held"


## The 3-second onboarding card shown before the very first run.
func _show_intro() -> void:
	_intro = KitModal.new("How to deliver", true, 340.0)
	_intro.name = "IntroModal"
	for line in [["hand", "HOLD to hook a crane"], ["arrow_up", "RELEASE to launch"], ["star", "Land on glowing pads"]]:
		var row := UI.hbox(14)
		var ic := KitIcon.new(str(line[0]), Pal.CYAN, 30)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ic)
		var text := UI.label(str(line[1]), 19, Pal.SNOW, true, HORIZONTAL_ALIGNMENT_LEFT)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # wrap inside the card on narrow phones
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		_intro.add(row)
	_intro.add_button("Let's go", "primary", "go")
	App.push_modal(_intro)
	_intro.closed.connect(func(_r: String) -> void:
		_intro = null
		_started = true)
	var auto := create_tween()  # bound to this screen, so it cannot fire after the screen is gone
	auto.tween_interval(3.0)
	auto.tween_callback(func() -> void:
		if _intro != null and is_instance_valid(_intro):
			_intro.close("timeout"))


# ---- input -----------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not _started or _over or autoplay or sim == null:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _touch_index < 0:
			_touch_index = touch.index
			_touch_start = touch.position
			_touch_msec = Time.get_ticks_msec()
			_dropped = false
			sim.press()
			_drain_events()
		elif not touch.pressed and touch.index == _touch_index:
			_end_touch()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _touch_index and not _dropped:
			var d := drag.position - _touch_start
			if d.y > SWIPE_PX and d.y > absf(d.x) * 1.4 and Time.get_ticks_msec() - _touch_msec < SWIPE_MSEC:
				_dropped = true
				sim.fast_drop()
				_drain_events()


func _end_touch() -> void:
	_touch_index = -1
	if sim != null and sim.held:
		sim.release()
		_drain_events()


func on_back() -> bool:
	return false  # default handling: dialogs close first, otherwise App pauses the run


# ---- frame loop -------------------------------------------------------------------
func _process(delta: float) -> void:
	if sim == null:
		return
	if _over:
		_over_left -= delta
		view.update_view(delta, 1.0, sim.pos)
		if _over_left <= 0.0:
			_after_death()
		return
	if _started:
		var steps := clock.advance(delta, _tutorial_scale(delta))
		for i in steps:
			if autoplay:
				_bot.act()
			_prev_pos = sim.pos
			sim.step()
			_drain_events()
			if sim.dead:
				break
	view.update_view(delta, clock.alpha() if _started else 1.0, _prev_pos)
	backdrop.scroll_x = view.cam.x
	hud.refresh(sim)
	_update_coach(delta)


func _drain_events() -> void:
	if sim.events.is_empty():
		return
	var events := sim.events.duplicate()
	sim.events.clear()
	for e in events:
		_on_event(e)


func _on_event(e: Dictionary) -> void:
	var at: Vector2 = e["pos"]
	var screen := view.world_to_screen(at)
	match str(e["type"]):
		"attach":
			Audio.play("attach", -2.0, 1.0, 0.05)
			App.haptic(10)
			view.fx.sparkle(e["at"], Pal.CYAN, 6)
		"release":
			Audio.play("release", -6.0)
		"perfect_release":
			Audio.play("perfect_release")
			App.haptic(18)
			hud.pop(screen + Vector2(0, -50), "CLEAN RELEASE", Pal.SNOW, 17.0)
			view.fx.sparkle(at, Pal.SNOW, 10)
			Fx.slowmo(get_tree(), 0.35, 0.5)  # the signature half-second of slow motion
		"land":
			Audio.play("land", -3.0)
			view.fx.dust(at + Vector2(0, 14), Draw.alpha(Pal.SNOW, 0.6), 6)
			_checkpoint()
		"ledge":
			hud.pop(screen + Vector2(0, -40), "CLOSE CALL", Pal.TEXT_DIM, 18.0)
		"perfect_land":
			Audio.play("perfect_land", 0.0, 1.0 + minf(float(sim.chain), 10.0) * 0.045)
			App.haptic(22)
			view.fx.sparkle(at + Vector2(0, 12), Pal.chain_color(sim.chain_tier()), 14)
			view.fx.dust(at + Vector2(0, 14), Draw.alpha(Pal.CYAN, 0.7), 8)
			hud.pop(screen + Vector2(0, -44), "PERFECT  +%d" % (int(sim.t["score"]["perfect_land"]) * sim.mult()), Pal.chain_color(sim.chain_tier()), 22.0)
			_checkpoint()
		"tier":
			Audio.play("tier")
			hud.banner("CHAIN x%d" % sim.mult(), Pal.chain_color(int(e["tier"])))
		"pickup":
			Audio.play("pickup", -1.0)
			view.fx.sparkle(e["at"], Pal.AMBER, 8)
		"deliver":
			Audio.play("deliver")
			App.haptic(28)
			view.fx.confetti(e["at"], [Pal.AMBER, Pal.SNOW, Pal.CYAN], 26)
			hud.pop(view.world_to_screen(e["at"]) + Vector2(0, -30), "DELIVERED  +%d" % int(e["count"]), Pal.AMBER, 24.0)
		"ring_empty":
			if not _ring_hint_done:
				_ring_hint_done = true
				hud.pop(view.world_to_screen(e["at"]) + Vector2(0, -30), "Bring a parcel!", Pal.TEXT_DIM, 18.0)
		"miss":
			Audio.play("miss", -6.0)
			if _miss_hints < 3:
				_miss_hints += 1
				hud.pop(screen + Vector2(0, -44), "No crane in reach", Pal.TEXT_DIM, 17.0)
		"fastdrop":
			Audio.play("fastdrop", -3.0)
		"bonk":
			Audio.play("bonk")
			view.shake(5.0, 0.2)
		"block":
			Audio.play("block")
			hud.banner("BLOCK %d CLEARED" % int(e["block"]), Pal.MINT)
		"die":
			_on_death()


func _checkpoint() -> void:
	session.checkpoint(Save.data)
	Save.commit()
	if _tutorial and sim.roof_i >= session.world.tutorial_count():
		_tutorial = false
		Save.data["tutorial_complete"] = true
		Save.commit()
		App.set_state("PLAYING")
		coach.hide_hint()
		hud.banner("TUTORIAL DONE", Pal.MINT)


func _on_death() -> void:
	_end_touch()
	Engine.time_scale = 1.0
	Audio.play("die")
	App.haptic(60)
	view.shake(10.0, 0.4)
	view.fx.emit(sim.pos, 16, [Pal.SNOW, Pal.AMBER], 260.0, 0.6, 500.0, Burst.Shape.STAR, 6.0)
	coach.hide_hint()
	_over = true
	_over_left = 1.0 if not _tutorial else 0.8


func _after_death() -> void:
	if _tutorial:  # no game over while learning: pop back onto the last rooftop
		_over = false
		sim.revive(sim.roof_i)
		_prev_pos = sim.pos
		view.setup(sim, view.hood, view.outfit, view.grapple)
		clock.reset()
		_show_hint("No worries - try that again", 2.2, "none")
		return
	if _results_sent:
		return
	_results_sent = true
	var summary := session.summary()
	var banked := session.finish(Save.data)
	Save.flush()
	App.set_state("RESULTS")
	App.go("results", {"summary": summary, "banked": banked})


## Pause-menu actions (see main.gd for the menu itself).
func restart() -> void:
	if _results_sent:
		return
	_results_sent = true
	session.finish(Save.data)
	Save.flush()
	App.go("game", {})


func leave_to_home() -> void:
	session.checkpoint(Save.data)
	Save.flush()
	App.go("home")


# ---- tutorial / hints ----------------------------------------------------------------
func _waiting_for_hold() -> bool:
	return not sim.attached and not sim.lit.is_empty() and not sim.on_ground


func _tutorial_scale(delta: float) -> float:
	if not _tutorial or sim.dead or autoplay:
		return 1.0
	if sim.roof_i != _budget_roof:
		_budget_roof = sim.roof_i
		_slow_budget = 5.0
	var slow := _waiting_for_hold() or (sim.attached and sim.sweet)
	if slow and _slow_budget > 0.0:
		_slow_budget -= delta
		return TUTORIAL_SLOW
	return 1.0


func _show_hint(text: String, secs: float, gesture: String) -> void:
	_hint_text = text
	_hint_left = secs
	_hint_gesture = gesture


func _update_coach(delta: float) -> void:
	var anchor := Vector2(size.x * 0.5, size.y * 0.87)
	_hint_left = maxf(0.0, _hint_left - delta)
	if _tutorial and not sim.dead and _started:
		if _waiting_for_hold():
			coach.show_hint("TOUCH and HOLD to hook the crane", anchor, "hold")
			return
		if sim.attached and not sim.on_ground:
			if sim.sweet:
				coach.show_hint("LET GO now!", anchor, "none")
			else:
				coach.show_hint("Keep holding... let go when the rope glows", anchor, "hold")
			return
		if sim.on_ground and sim.roof_i == 1 and sim.carried > 0:
			coach.show_hint("Fly through the ring to deliver the parcel", anchor, "none")
			return
		if sim.on_ground and sim.roof_i >= 1 and sim.perfect_landings > 0:
			coach.show_hint("Glowing pads = PERFECT. Chain them!", anchor, "none")
			return
	if _hint_left > 0.0:
		coach.show_hint(_hint_text, anchor, _hint_gesture)
		return
	if not _tutorial and _started and not sim.dead and not bool(Save.data["hints"]["dive"]) and sim.roof_i >= 2 and not sim.on_ground and not sim.attached:
		Save.data["hints"]["dive"] = true
		Save.commit()
		_show_hint("Tip: swipe DOWN to dive", 3.0, "swipe_down")
		return
	coach.hide_hint()
