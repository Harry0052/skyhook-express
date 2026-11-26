extends Screen
## Run summary: says what happened and why, shows only rewards that were
## actually granted, and offers an instant retry.

const REASONS := {
	"street": "You fell to the street.",
	"billboard": "You hit a billboard.",
	"drone": "A patrol drone clipped you.",
}


func _enter() -> void:
	App.set_state("RESULTS")
	var summary: Dictionary = screen_args.get("summary", {})
	var banked: Dictionary = screen_args.get("banked", {})
	var delivered := int(summary.get("deliveries", 0))
	var stamps := int(banked.get("stamps", 0)) if bool(banked.get("banked", false)) else 0
	var new_best := bool(banked.get("new_best", false))

	var backdrop := SkyBackdrop.new(Progress.equipped_item(Save.data, "hood"))
	backdrop.drift = 10.0
	add_child(backdrop)
	var burst := Burst.new()
	add_child(burst)

	var safe := UI.safe_area(20.0, 520.0)
	add_child(safe)
	# the summary scrolls if a small screen (or larger text) cannot show all of it; the buttons stay pinned below
	var page := UI.scroll_page(safe, 12.0)
	var col: VBoxContainer = page["body"]
	var actions: VBoxContainer = page["actions"]

	var heading := UI.title("RUN BANKED" if delivered > 0 else "RUN OVER", 44, Pal.AMBER if delivered > 0 else Pal.SNOW)
	UI.fit(heading)  # never wider than the screen, whatever the text size
	heading.name = "Heading"
	heading.add_theme_color_override("font_outline_color", Pal.NAVY)
	heading.add_theme_constant_override("outline_size", 10)
	col.add_child(heading)
	var reason := UI.label(str(REASONS.get(str(summary.get("reason", "")), "The run has ended.")), 17, Pal.SNOW)
	reason.name = "ReasonLabel"
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(reason)

	var card := UI.card(20.0, Draw.alpha(Pal.SURFACE, 0.94))
	card.name = "SummaryCard"
	col.add_child(card)
	var body := UI.vbox(8)
	card.add_child(body)
	body.add_child(UI.label("SCORE", 14, Pal.TEXT_DIM, true))
	var score := UI.title(str(int(summary.get("score", 0))), 56, Pal.SNOW)
	UI.fit(score)  # never wider than the screen, whatever the text size
	score.name = "ScoreValue"
	body.add_child(score)
	if new_best:
		var nb := UI.center(UI.badge("NEW BEST", Pal.AMBER, Color("2A1700"), 15))
		nb.name = "NewBestBadge"
		body.add_child(nb)
	else:
		body.add_child(UI.label("Best %d" % int(Save.data["best_score"]), 15, Pal.TEXT_DIM, true))
	body.add_child(_rule())
	body.add_child(_stat("Distance", "%d m" % int(summary.get("meters", 0))))
	body.add_child(_stat("Parcels delivered", str(delivered)))
	body.add_child(_stat("Best chain", str(int(summary.get("best_chain", 0)))))
	body.add_child(_stat("Perfect landings", str(int(summary.get("perfect_landings", 0)))))
	body.add_child(_rule())
	if stamps > 0:
		var reward := UI.hbox(10)
		reward.alignment = BoxContainer.ALIGNMENT_CENTER
		reward.name = "RewardRow"
		reward.add_child(StampIcon.new(28))
		reward.add_child(UI.label("+%d stamp%s   (wallet %d)" % [stamps, "" if stamps == 1 else "s", int(Save.data["stamps"])], 18, Pal.AMBER, true))
		body.add_child(reward)
	else:
		var tip := UI.body("No stamps this run. Carry a parcel through a ring to earn one.", 15)
		tip.name = "NoRewardTip"
		body.add_child(tip)

	var offer := Progress.affordable_item(Save.data)
	if not offer.is_empty():
		var unlock := UI.button("Unlock %s" % str(offer["name"]), "accent", "shirt")
		unlock.name = "UnlockButton"
		unlock.pressed.connect(func() -> void: App.go("wardrobe"))
		actions.add_child(unlock)

	var retry := UI.button("RETRY", "primary", "retry")
	retry.name = "RetryButton"
	retry.custom_minimum_size.y = 66
	retry.pressed.connect(func() -> void: App.go("game", {}))
	actions.add_child(retry)
	var home := UI.button("Home", "secondary", "home")
	home.name = "HomeButton"
	home.pressed.connect(func() -> void: App.go("home"))
	actions.add_child(home)

	Fx.rise_in(card, 0.05)
	Fx.rise_in(retry, 0.15)
	if new_best:
		Audio.play("new_best")
		burst.confetti(Vector2(App.viewport_size().x * 0.5, App.viewport_size().y * 0.42), [Pal.AMBER, Pal.CYAN, Pal.SNOW], 46)
	elif stamps > 0:
		Audio.play("deliver")


func _stat(label_text: String, value: String) -> HBoxContainer:
	var row := UI.hbox(8)
	var l := UI.label(label_text, 17, Pal.TEXT_DIM, false, HORIZONTAL_ALIGNMENT_LEFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(UI.label(value, 18, Pal.SNOW, true, HORIZONTAL_ALIGNMENT_RIGHT))
	return row


func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Draw.alpha(Pal.SNOW, 0.12)
	r.custom_minimum_size = Vector2(0, 2)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func on_back() -> bool:
	App.go("home")
	return true
