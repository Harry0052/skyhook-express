extends TestCase
## Every script in the project must compile. (The importer does not check
## this, and a screen that is never opened by another test would otherwise
## only fail on a player's device.)


func test_every_script_compiles() -> void:
	var files := _scripts("res://")
	gt(files.size(), 20, "found the project's scripts (%d)" % files.size())
	for path in files:
		var script: GDScript = load(path)
		ok(script != null and script.can_instantiate(), "%s compiles" % path)


func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".gd"):
			out.append(dir.path_join(name))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and sub != "build" and sub != "addons":
			out.append_array(_scripts(dir.path_join(sub)))
	return out
