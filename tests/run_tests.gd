extends SceneTree
## Headless test entry point:
##   godot --headless --path . --fixed-fps 60 --script res://tests/run_tests.gd
## Exit status is non-zero when any test fails. Add `-- --only=<text>` to filter.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var runner: Variant = load("res://kit/testing/runner.gd")
	if runner == null:
		print("FAIL  could not load the test runner (run `godot --headless --path . --import` first)")
		quit(1)
		return
	var failed: int = await runner.run(self, "res://tests")
	# Let go of anything the tests loaded (audio, fonts) so the engine exits cleanly.
	if root.has_node("Audio"):
		root.get_node("Audio").call("shutdown")
	var ui: Variant = load("res://kit/ui.gd")
	if ui != null:
		ui.call("release")
	root.theme = null
	var until := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < until:
		await process_frame
	quit(1 if failed > 0 else 0)
