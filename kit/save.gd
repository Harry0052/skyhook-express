extends Node
## Autoload "Save": persistent progress + settings for the whole game.
##
## Wraps a SaveStore. Call `Save.setup(defaults)` once at boot, mutate
## `Save.data`, then `Save.commit()` (debounced) or `Save.flush()` (immediate).
## The file is also flushed whenever the app is paused, loses focus or closes.
## flush() compares the data with what was last written, so a change is saved
## even if nobody called commit() for it.

signal settings_changed(key: String)
signal progress_reset

const KIT_DEFAULTS := {
	"settings": {
		"music": 0.7,
		"sfx": 1.0,
		"haptics": true,
		"reduced_motion": false,
		"large_text": false,
	},
	"tutorial_complete": false,
	"unlocked_content_ids": [],
	"completed_level_ids": [],
}
const DEBOUNCE_SEC := 0.4

var store: SaveStore
var data: Dictionary:
	get:
		return store.data
## Set (e.g. from the command line) before setup() to redirect the save file.
var path_override: String = ""

var _dirty: bool = false
var _written: String = ""  ## the data as it was last read from or written to the file
var _countdown: float = 0.0
var _game_sanitize: Callable = Callable()


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	store = SaveStore.new("user://save.json", KIT_DEFAULTS)


## Merges the game's defaults over the kit defaults and loads the file.
## Returns the SaveStore status string ("new", "ok", "repaired", ...).
func setup(game_defaults: Dictionary, version: int = 1, migrate: Callable = Callable(), sanitize: Callable = Callable()) -> String:
	var defaults := KIT_DEFAULTS.duplicate(true)
	for key in game_defaults:
		if key == "settings" and typeof(game_defaults[key]) == TYPE_DICTIONARY:
			for s_key in game_defaults[key]:
				defaults["settings"][s_key] = game_defaults[key][s_key]
		else:
			defaults[key] = game_defaults[key]
	var path := path_override if not path_override.is_empty() else "user://save.json"
	store = SaveStore.new(path, defaults, version)
	store.migrate_fn = migrate
	_game_sanitize = sanitize
	store.sanitize_fn = _sanitize
	var status := store.load_data()
	if status in [SaveStore.STATUS_REPAIRED, SaveStore.STATUS_BACKUP, SaveStore.STATUS_RESET]:
		push_warning("Save: load status '%s' (repaired: %s)" % [status, ", ".join(store.repaired_fields)])
		store.save_data()
	_dirty = false
	_written = JSON.stringify(store.data)
	return status


func setting(key: String, fallback: Variant = null) -> Variant:
	return (store.data["settings"] as Dictionary).get(key, fallback)


func set_setting(key: String, value: Variant) -> void:
	var settings: Dictionary = store.data["settings"]
	if settings.get(key) == value:
		return
	settings[key] = value
	commit()
	settings_changed.emit(key)


func has_unlock(id: String) -> bool:
	return (store.data["unlocked_content_ids"] as Array).has(id)


## Adds an unlock id. Returns true only the first time (so rewards fire once).
func unlock(id: String) -> bool:
	var list: Array = store.data["unlocked_content_ids"]
	if list.has(id):
		return false
	list.append(id)
	commit()
	return true


func is_completed(id: String) -> bool:
	return (store.data["completed_level_ids"] as Array).has(id)


## Marks a level/case complete. Returns true only the first time.
func complete(id: String) -> bool:
	var list: Array = store.data["completed_level_ids"]
	if list.has(id):
		return false
	list.append(id)
	commit()
	return true


## Schedules a write shortly (coalesces bursts of changes).
func commit() -> void:
	_dirty = true
	_countdown = DEBOUNCE_SEC


## Writes right now if anything changed since the last write - whether or not
## commit() was called for it. Safe to call at any time.
func flush() -> bool:
	var now := JSON.stringify(store.data)
	if not _dirty and now == _written:
		return true
	_dirty = false
	var ok := store.save_data()
	if ok:
		_written = now
	return ok


## Wipes progress but keeps the player's settings.
func reset_progress() -> void:
	store.reset(PackedStringArray(["settings"]))
	_dirty = true
	flush()
	progress_reset.emit()


func _process(delta: float) -> void:
	if _dirty:
		_countdown -= delta
		if _countdown <= 0.0:
			flush()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST:
			flush()
		NOTIFICATION_PREDELETE:
			if store != null and (_dirty or JSON.stringify(store.data) != _written):
				store.save_data()


func _sanitize(d: Dictionary) -> void:
	var settings: Dictionary = d["settings"]
	settings["music"] = clampf(float(settings["music"]), 0.0, 1.0)
	settings["sfx"] = clampf(float(settings["sfx"]), 0.0, 1.0)
	for list_key in ["unlocked_content_ids", "completed_level_ids"]:
		var seen := {}
		var clean: Array = []
		for item in d[list_key]:
			if typeof(item) == TYPE_STRING and not seen.has(item):
				seen[item] = true
				clean.append(item)
		d[list_key] = clean
	if _game_sanitize.is_valid():
		_game_sanitize.call(d)
