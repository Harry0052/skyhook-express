class_name SaveStore
extends RefCounted
## Atomic, versioned JSON save file with validation and self-repair.
##
## Pure logic (no scene tree, no autoloads) so it can be unit tested headless.
## Writes go to a temporary file first, are read back, and only then replace the
## real file; the previous good file is kept as a ".bak" for recovery.

const STATUS_NEW := "new"                      ## no save existed
const STATUS_OK := "ok"                        ## loaded cleanly
const STATUS_REPAIRED := "repaired"            ## loaded, some fields were invalid and reset
const STATUS_BACKUP := "recovered_backup"      ## main file unreadable, backup used
const STATUS_RESET := "corrupt_reset"          ## nothing readable, defaults restored

var path: String
var defaults: Dictionary
var data: Dictionary = {}
var version: int = 1
## Optional `func(old: Dictionary, from_version: int) -> Dictionary`, run before validation.
var migrate_fn: Callable = Callable()
## Optional `func(data: Dictionary) -> void`, applies domain rules (clamps etc.) in place.
var sanitize_fn: Callable = Callable()
var last_status: String = STATUS_NEW
var repaired_fields: PackedStringArray = PackedStringArray()
var write_count: int = 0


func _init(p_path: String = "user://save.json", p_defaults: Dictionary = {}, p_version: int = 1) -> void:
	path = p_path
	version = p_version
	defaults = p_defaults.duplicate(true)
	defaults["save_version"] = version
	data = defaults.duplicate(true)


## Loads from disk. Always leaves `data` valid; returns one of the STATUS_* values.
func load_data() -> String:
	repaired_fields = PackedStringArray()
	var had_main := FileAccess.file_exists(path)
	var loaded: Variant = _read_dict(path)
	var status := STATUS_OK
	if loaded == null:
		var backup: Variant = _read_dict(path + ".bak")
		if backup != null:
			loaded = backup
			status = STATUS_BACKUP
		else:
			data = defaults.duplicate(true)
			_apply_sanitize()
			last_status = STATUS_RESET if had_main else STATUS_NEW
			return last_status
	var dict: Dictionary = loaded
	var from_version := int(dict.get("save_version", 0)) if typeof(dict.get("save_version", 0)) in [TYPE_INT, TYPE_FLOAT] else 0
	if from_version < version and migrate_fn.is_valid():
		var migrated: Variant = migrate_fn.call(dict.duplicate(true), from_version)
		if typeof(migrated) == TYPE_DICTIONARY:
			dict = migrated
	data = _conform(defaults, dict, "")
	data["save_version"] = version
	_apply_sanitize()
	if status == STATUS_OK and not repaired_fields.is_empty():
		status = STATUS_REPAIRED
	last_status = status
	return status


## Writes atomically. Returns true only if the new file is verified on disk.
func save_data() -> bool:
	_apply_sanitize()
	data["save_version"] = version
	var text := JSON.stringify(data, "\t")
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("SaveStore: cannot open %s (%s)" % [tmp, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(text)
	f.flush()
	f.close()
	if FileAccess.get_file_as_string(tmp) != text:
		push_warning("SaveStore: verification of %s failed" % tmp)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return false
	var abs_path := ProjectSettings.globalize_path(path)
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	if FileAccess.file_exists(path) and _read_dict(path) != null:
		DirAccess.copy_absolute(abs_path, abs_path + ".bak")
	var err := DirAccess.rename_absolute(abs_tmp, abs_path)
	if err != OK:  # some platforms refuse to rename over an existing file
		DirAccess.remove_absolute(abs_path)
		err = DirAccess.rename_absolute(abs_tmp, abs_path)
	if err != OK:
		push_warning("SaveStore: could not replace %s (%s)" % [path, error_string(err)])
		return false
	write_count += 1
	return true


## Restores defaults (optionally keeping some top-level keys, e.g. "settings").
func reset(keep_keys: PackedStringArray = PackedStringArray()) -> void:
	var kept := {}
	for k in keep_keys:
		if data.has(k):
			kept[k] = data[k]
	data = defaults.duplicate(true)
	for k in kept:
		data[k] = kept[k]
	_apply_sanitize()


func delete_files() -> void:
	for p in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _apply_sanitize() -> void:
	if sanitize_fn.is_valid():
		sanitize_fn.call(data)


func _read_dict(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	var text := FileAccess.get_file_as_string(p)
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	if typeof(json.data) != TYPE_DICTIONARY:
		return null
	return json.data


## Shapes `loaded` like `schema`: wrong-typed or missing fields fall back to the
## default, numbers are coerced to the default's numeric type, and a non-empty
## default Dictionary acts as a nested schema. Empty default containers are
## free-form (any content of the same container type is kept).
func _conform(schema: Dictionary, loaded: Dictionary, prefix: String) -> Dictionary:
	var out := {}
	for key in schema:
		var def: Variant = schema[key]
		var field := prefix + str(key)
		if not loaded.has(key):
			out[key] = _dup(def)
			continue
		var val: Variant = loaded[key]
		match typeof(def):
			TYPE_DICTIONARY:
				if typeof(val) != TYPE_DICTIONARY:
					out[key] = _dup(def)
					repaired_fields.append(field)
				elif (def as Dictionary).is_empty():
					out[key] = (val as Dictionary).duplicate(true)
				else:
					out[key] = _conform(def, val, field + ".")
			TYPE_ARRAY:
				if typeof(val) == TYPE_ARRAY:
					out[key] = (val as Array).duplicate(true)
				else:
					out[key] = _dup(def)
					repaired_fields.append(field)
			TYPE_INT:
				if typeof(val) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(val)):
					out[key] = int(val)
				else:
					out[key] = def
					repaired_fields.append(field)
			TYPE_FLOAT:
				if typeof(val) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(val)):
					out[key] = float(val)
				else:
					out[key] = def
					repaired_fields.append(field)
			TYPE_BOOL:
				if typeof(val) == TYPE_BOOL:
					out[key] = val
				else:
					out[key] = def
					repaired_fields.append(field)
			TYPE_STRING:
				if typeof(val) == TYPE_STRING:
					out[key] = val
				else:
					out[key] = def
					repaired_fields.append(field)
			_:
				out[key] = val
	return out


func _dup(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		return (v as Dictionary).duplicate(true)
	if typeof(v) == TYPE_ARRAY:
		return (v as Array).duplicate(true)
	return v
