class_name TestRunner
extends RefCounted
## Discovers and runs res://tests/test_*.gd. Used by tests/run_tests.gd:
##
##   godot --headless --path . --script res://tests/run_tests.gd
##   godot --headless --path . --script res://tests/run_tests.gd -- --only=save
##
## Engine errors and script errors raised while a test runs fail that test.
## Returns the number of failed tests (the caller turns it into the exit code).

static func run(tree: SceneTree, dir: String = "res://tests") -> int:
	var only := ""
	for raw in OS.get_cmdline_user_args():
		if raw.begins_with("--only="):
			only = raw.trim_prefix("--only=")
	var trap := ErrorTrap.new()
	OS.add_logger(trap)
	var files: Array[String] = []
	for f in ResourceLoader.list_directory(dir):
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()

	var passed := 0
	var failed := 0
	var checks := 0
	var started := Time.get_ticks_msec()
	print("\n=== %s tests (Godot %s) ===" % [ProjectSettings.get_setting("application/config/name", "game"), Engine.get_version_info()["string"]])
	if files.is_empty():
		print("FAIL  no test files found in %s" % dir)
		failed += 1
	for f in files:
		var script: Variant = load(dir.path_join(f))
		if not (script is GDScript) or not (script as GDScript).can_instantiate():
			print("FAIL  %s  (script failed to load)" % f)
			failed += 1
			continue
		var names: Array[String] = []
		for m in (script as GDScript).get_script_method_list():
			var n := str(m["name"])
			if n.begins_with("test_") and not names.has(n):
				names.append(n)
		for n in names:
			var label := "%s::%s" % [f, n]
			if not only.is_empty() and not label.contains(only):
				continue
			var tc: TestCase = (script as GDScript).new()
			tc.tree = tree
			trap.clear()
			var t0 := Time.get_ticks_msec()
			await tc.before_each()
			await tc.call(n)
			await tc.after_each()
			tc.cleanup()
			await tree.process_frame
			var problems := tc.failures.duplicate()
			if not tc.allow_errors:
				for e in trap.snapshot_errors():
					problems.append("engine error: " + e)
			if tc.checks == 0 and problems.is_empty():
				problems.append("test made no assertions")
			checks += tc.checks
			var ms := Time.get_ticks_msec() - t0
			if problems.is_empty():
				passed += 1
				print("PASS  %s  (%d checks, %d ms)" % [label, tc.checks, ms])
			else:
				failed += 1
				print("FAIL  %s  (%d checks, %d ms)" % [label, tc.checks, ms])
				for p in problems:
					print("        - " + p)
	OS.remove_logger(trap)
	var secs := float(Time.get_ticks_msec() - started) / 1000.0
	print("\nRESULT: %d passed, %d failed, %d checks, %.2f s" % [passed, failed, checks, secs])
	print("STATUS: %s\n" % ("PASS" if failed == 0 and passed > 0 else "FAIL"))
	return failed if passed > 0 else maxi(1, failed)
