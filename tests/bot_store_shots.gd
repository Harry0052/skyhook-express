extends Bot
## Captures the store-listing screenshots at full device resolution.
##   tools/run_bot.sh bot_store_shots.gd store/screenshots 430x932
## (430x932 has the same aspect ratio as the 1290x2796 output.)

const SIZE := Vector2i(1290, 2796)


func run() -> void:
	await wait_state("HOME")
	await wait(1.2)
	await shot_hires("01_home", SIZE)

	await tap_node("PlayButton")
	await wait_screen("game")
	await tap_node("GoButton")
	var sim: SkySim = App.current.get("sim")
	await wait_until(func() -> bool: return not sim.lit.is_empty() and not sim.on_ground, 8.0)
	await wait(0.25)
	await shot_hires("02_tutorial", SIZE)

	# finish the tutorial quickly with the auto-player, then keep playing
	App.current.set("autoplay", true)
	await wait_until(func() -> bool: return App.state == "PLAYING" or sim.dead, 30.0)
	await wait_until(func() -> bool: return sim.chain >= 3 and sim.attached and sim.sweet, 60.0)
	await shot_hires("03_swing", SIZE)
	var delivered := sim.deliveries
	await wait_until(func() -> bool: return sim.deliveries > delivered or sim.dead, 60.0)
	await wait(0.12)
	await shot_hires("04_delivery", SIZE)
	await wait_until(func() -> bool: return sim.roof_i >= 14 or sim.dead, 60.0)
	expect(not sim.dead, "auto-player alive for the screenshots")

	App.current.set("autoplay", false)
	await wait_screen("results", 40.0)
	await wait(0.9)
	await shot_hires("05_results", SIZE)

	await tap_node("HomeButton")
	await wait_screen("home")
	Save.data["stamps"] = maxi(int(Save.data["stamps"]), 9)
	await tap_node("WardrobeButton")
	await wait_screen("wardrobe")
	await wait(0.6)
	await shot_hires("06_wardrobe", SIZE)
