extends SceneTree
## Headless test entry point:
##   godot --headless --path . --script res://tests/run_tests.gd
## Exit status is non-zero when any test fails.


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
	quit(1 if failed > 0 else 0)
