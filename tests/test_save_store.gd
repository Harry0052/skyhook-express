extends TestCase
## SaveStore: atomic versioned save with validation, repair and backup recovery.

const SCHEMA := {
	"coins": 0, "volume": 0.5, "name": "courier", "flag": false,
	"nested": {"level": 1, "tags": []},
	"free_form": {},
	"list": [],
}


func _store(tag: String) -> SaveStore:
	return SaveStore.new(temp_path(tag), SCHEMA, 1)


func _write_raw(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_first_launch_uses_defaults_without_a_file() -> void:
	var s := _store("new")
	eq(s.load_data(), SaveStore.STATUS_NEW, "no file yet")
	eq(int(s.data["coins"]), 0, "defaults in place")
	eq(int(s.data["save_version"]), 1, "version stamped")
	no(FileAccess.file_exists(s.path), "loading alone does not create a file")


func test_round_trip_preserves_types_and_values() -> void:
	var s := _store("round")
	s.load_data()
	s.data["coins"] = 42
	s.data["volume"] = 0.25
	s.data["flag"] = true
	s.data["name"] = "zip"
	s.data["nested"]["level"] = 7
	s.data["nested"]["tags"] = ["a", "b"]
	s.data["free_form"] = {"level_3": 900, "level_9": 12}
	s.data["list"] = ["x", "y"]
	ok(s.save_data(), "saved")
	var r := SaveStore.new(s.path, SCHEMA, 1)
	eq(r.load_data(), SaveStore.STATUS_OK, "clean load")
	eq(r.data["coins"], 42, "int stays an int (JSON floats are coerced)")
	eq(typeof(r.data["coins"]), TYPE_INT, "coins is TYPE_INT")
	near(float(r.data["volume"]), 0.25, 0.0001, "float preserved")
	eq(typeof(r.data["nested"]["level"]), TYPE_INT, "nested ints coerced too")
	eq(r.data["flag"], true, "bool preserved")
	eq(r.data["name"], "zip", "string preserved")
	eq(r.data["nested"]["tags"], ["a", "b"], "nested array preserved")
	eq(int(r.data["free_form"]["level_3"]), 900, "free-form dictionary content preserved")
	eq(r.data["list"], ["x", "y"], "array preserved")
	s.delete_files()


func test_write_is_atomic_and_keeps_a_backup() -> void:
	var s := _store("atomic")
	s.load_data()
	s.data["coins"] = 1
	ok(s.save_data(), "first save")
	no(FileAccess.file_exists(s.path + ".tmp"), "no temp file is left behind")
	s.data["coins"] = 2
	ok(s.save_data(), "second save")
	ok(FileAccess.file_exists(s.path + ".bak"), "previous good file kept as backup")
	var bak: Variant = JSON.parse_string(FileAccess.get_file_as_string(s.path + ".bak"))
	eq(int(bak["coins"]), 1, "backup holds the previous state")
	var main: Variant = JSON.parse_string(FileAccess.get_file_as_string(s.path))
	eq(int(main["coins"]), 2, "main file holds the new state")
	eq(s.write_count, 2, "two verified writes")
	s.delete_files()


func test_corrupt_main_file_recovers_from_backup() -> void:
	var s := _store("corrupt")
	s.load_data()
	s.data["coins"] = 10
	s.save_data()
	s.data["coins"] = 20
	s.save_data()
	_write_raw(s.path, "{ this is not json")  # simulated torn write / disk corruption
	var r := SaveStore.new(s.path, SCHEMA, 1)
	eq(r.load_data(), SaveStore.STATUS_BACKUP, "falls back to the backup")
	eq(int(r.data["coins"]), 10, "progress from the last good save is back")
	s.delete_files()


func test_unreadable_save_resets_to_defaults_without_crashing() -> void:
	for garbage in ["", "null", "[1,2,3]", "\"text\"", "{\"coins\": ", "\u0000\u0001\u0002"]:
		var s := _store("garbage")
		_write_raw(s.path, garbage)
		var status := s.load_data()
		ok(status in [SaveStore.STATUS_RESET, SaveStore.STATUS_NEW], "garbage %s is handled (%s)" % [garbage.c_escape(), status])
		eq(int(s.data["coins"]), 0, "defaults restored")
		ok(s.save_data(), "and the game can save again afterwards")
		s.delete_files()


func test_invalid_fields_are_repaired_field_by_field() -> void:
	var s := _store("repair")
	_write_raw(s.path, JSON.stringify({
		"save_version": 1, "coins": "many", "volume": true, "name": 12, "flag": "yes",
		"nested": "oops", "free_form": [1], "list": {"a": 1}, "extra_key": 5,
	}))
	eq(s.load_data(), SaveStore.STATUS_REPAIRED, "bad fields are repaired, not fatal")
	eq(s.data["coins"], 0, "wrong-typed int -> default")
	near(float(s.data["volume"]), 0.5, 0.0001, "wrong-typed float -> default")
	eq(s.data["name"], "courier", "wrong-typed string -> default")
	eq(s.data["flag"], false, "wrong-typed bool -> default")
	eq(int(s.data["nested"]["level"]), 1, "wrong-typed nested dict -> default")
	eq(s.data["free_form"], {}, "wrong-typed dictionary -> default")
	eq(s.data["list"], [], "wrong-typed array -> default")
	no(s.data.has("extra_key"), "unknown keys are dropped")
	gt(float(s.repaired_fields.size()), 5.0, "the repaired fields are reported")
	s.delete_files()


func test_partially_valid_save_keeps_the_good_fields() -> void:
	var s := _store("partial")
	_write_raw(s.path, JSON.stringify({"save_version": 1, "coins": 77, "nested": {"level": "bad"}}))
	eq(s.load_data(), SaveStore.STATUS_REPAIRED, "repaired")
	eq(int(s.data["coins"]), 77, "valid field kept")
	eq(int(s.data["nested"]["level"]), 1, "invalid nested field reset")
	eq(s.data["name"], "courier", "missing field filled from defaults")
	s.delete_files()


func test_non_finite_numbers_are_rejected() -> void:
	var s := _store("nan")
	_write_raw(s.path, "{\"save_version\": 1, \"coins\": 1e999, \"volume\": -1e999}")
	s.load_data()
	eq(s.data["coins"], 0, "infinite int rejected")
	near(float(s.data["volume"]), 0.5, 0.0001, "infinite float rejected")
	s.delete_files()


func test_migration_hook_runs_for_older_versions() -> void:
	var path := temp_path("migrate")
	_write_raw(path, JSON.stringify({"save_version": 1, "gold": 30}))
	var s := SaveStore.new(path, SCHEMA, 2)
	var seen: Array = []
	s.migrate_fn = func(old: Dictionary, from_version: int) -> Dictionary:
		seen.append(from_version)
		old["coins"] = int(old.get("gold", 0)) * 2  # v1 "gold" became v2 "coins"
		return old
	s.load_data()
	eq(seen, [1], "migration called once with the old version")
	eq(int(s.data["coins"]), 60, "migrated value used")
	eq(int(s.data["save_version"]), 2, "version bumped")
	s.save_data()
	var again := SaveStore.new(path, SCHEMA, 2)
	var calls: Array = []
	again.migrate_fn = func(old: Dictionary, from_version: int) -> Dictionary:
		calls.append(from_version)
		return old
	again.load_data()
	eq(calls, [], "an up-to-date save is not migrated again")
	eq(int(again.data["coins"]), 60, "value kept")
	s.delete_files()


func test_sanitize_hook_applies_domain_rules() -> void:
	var s := _store("sanitize")
	s.sanitize_fn = func(d: Dictionary) -> void: d["coins"] = maxi(0, int(d["coins"]))
	_write_raw(s.path, JSON.stringify({"save_version": 1, "coins": -500}))
	s.load_data()
	eq(int(s.data["coins"]), 0, "negative coins clamped on load")
	s.data["coins"] = -3
	s.save_data()
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(s.path))
	eq(int(raw["coins"]), 0, "and never written to disk")
	s.delete_files()


func test_reset_can_keep_selected_keys() -> void:
	var s := _store("reset")
	s.load_data()
	s.data["coins"] = 99
	s.data["name"] = "keep me"
	s.reset(PackedStringArray(["name"]))
	eq(int(s.data["coins"]), 0, "progress wiped")
	eq(s.data["name"], "keep me", "kept key survives (used for settings)")


func test_repeated_saves_and_loads_are_stable() -> void:
	var s := _store("soak")
	s.load_data()
	for i in 150:
		s.data["coins"] = i
		s.data["free_form"]["k%d" % (i % 10)] = i
		if not s.save_data():
			fail("save %d failed" % i)
			break
		if i % 25 == 0:
			var r := SaveStore.new(s.path, SCHEMA, 1)
			eq(r.load_data(), SaveStore.STATUS_OK, "load %d is clean" % i)
			eq(int(r.data["coins"]), i, "value %d round-trips" % i)
	eq(s.write_count, 150, "150 verified writes")
	s.delete_files()
