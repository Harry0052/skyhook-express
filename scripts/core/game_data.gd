class_name GameData
extends RefCounted
## Loads the authored JSON content (tuning, skyline chunks, wardrobe catalog)
## and the generated swing-reach table.

static var tuning: Dictionary = {}
static var chunks: Dictionary = {}
static var catalog: Dictionary = {}
static var reach: Dictionary = {}


static func load_all() -> void:
	tuning = read_json("res://data/tuning.json")
	chunks = read_json("res://data/chunks.json")
	catalog = read_json("res://data/catalog.json")
	reach = read_json("res://data/reach.json")


static func ensure_loaded() -> void:
	if tuning.is_empty():
		load_all()


static func read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GameData: %s is missing or not a JSON object" % path)
		return {}
	return parsed


## A fresh city for one run.
static func make_world(seed_value: int, hood: String = "hood_dusk", with_tutorial: bool = false) -> WorldGen:
	ensure_loaded()
	return WorldGen.new(seed_value, tuning, chunks, reach, hood, with_tutorial)
