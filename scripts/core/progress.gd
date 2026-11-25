class_name Progress
extends RefCounted
## Persistent progression rules (SessionManager + wardrobe economy).
## Every function works on the plain save Dictionary, so the rules are unit
## tested without the scene tree. Rewards are idempotent: a run can be banked
## once, an item can be bought once.

const SAVE_VERSION := 1

const DEFAULTS := {
	"stamps": 0,
	"lifetime_stamps": 0,
	"total_runs": 0,
	"total_deliveries": 0,
	"best_score": 0,
	"best_distance": 0,
	"best_chain": 0,
	"equipped": {"outfit": "outfit_classic", "grapple": "grapple_standard", "hood": "hood_dusk"},
	"unlocked_content_ids": ["outfit_classic", "grapple_standard", "hood_dusk"],
	"next_run_id": 1,
	"last_banked_run_id": 0,
	"hints": {"dive": false},
	"session": {
		"active": false, "run_id": 0, "seed": 1, "hood": "hood_dusk", "roof": 0, "score": 0,
		"deliveries": 0, "chain": 0, "best_chain": 0, "carried": 0, "blocks": 0, "meters": 0,
		"perfect_landings": 0, "perfect_releases": 0, "landings": 0,
	},
}
const FREE_IDS: PackedStringArray = ["outfit_classic", "grapple_standard", "hood_dusk"]
const SESSION_COUNTERS: PackedStringArray = ["roof", "score", "deliveries", "chain", "best_chain", "carried", "blocks", "meters", "perfect_landings", "perfect_releases", "landings"]
const SLOT_LISTS := {"outfit": "outfits", "grapple": "grapples", "hood": "hoods"}


## Domain rules applied on every load/save: no negative currency, defaults
## always owned, equipped items must exist and be owned.
static func sanitize(d: Dictionary) -> void:
	for key in ["stamps", "lifetime_stamps", "total_runs", "total_deliveries", "best_score", "best_distance", "best_chain", "last_banked_run_id"]:
		d[key] = maxi(0, int(d[key]))
	d["next_run_id"] = maxi(int(d["last_banked_run_id"]) + 1, int(d["next_run_id"]))
	var unlocked: Array = d["unlocked_content_ids"]
	for id in FREE_IDS:
		if not unlocked.has(id):
			unlocked.append(id)
	GameData.ensure_loaded()
	var equipped: Dictionary = d["equipped"]
	for slot in SLOT_LISTS:
		var id := str(equipped.get(slot, ""))
		if find_item(id).is_empty() or not unlocked.has(id) or slot_of(id) != slot:
			equipped[slot] = str((DEFAULTS["equipped"] as Dictionary)[slot])
	var session: Dictionary = d["session"]
	for key in SESSION_COUNTERS + PackedStringArray(["run_id"]):
		session[key] = maxi(0, int(session[key]))
	if bool(session["active"]) and int(session["run_id"]) <= int(d["last_banked_run_id"]):
		session["active"] = false  # that run was already paid out


# ---- catalog ------------------------------------------------------------------
static func find_item(id: String) -> Dictionary:
	GameData.ensure_loaded()
	for list_name in SLOT_LISTS.values():
		for item in GameData.catalog.get(list_name, []):
			if str(item["id"]) == id:
				return item
	return {}


static func slot_of(id: String) -> String:
	GameData.ensure_loaded()
	for slot in SLOT_LISTS:
		for item in GameData.catalog.get(SLOT_LISTS[slot], []):
			if str(item["id"]) == id:
				return slot
	return ""


static func items_in(slot: String) -> Array:
	GameData.ensure_loaded()
	return GameData.catalog.get(str(SLOT_LISTS.get(slot, "")), [])


static func owns(d: Dictionary, id: String) -> bool:
	return (d["unlocked_content_ids"] as Array).has(id)


static func equipped_item(d: Dictionary, slot: String) -> Dictionary:
	return find_item(str((d["equipped"] as Dictionary)[slot]))


## Cheapest item the player could buy right now ({} if none) - drives the
## "new unlock available" hint.
static func affordable_item(d: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	for slot in SLOT_LISTS:
		for item in items_in(slot):
			if not owns(d, str(item["id"])) and int(item["cost"]) <= int(d["stamps"]):
				if best.is_empty() or int(item["cost"]) < int(best["cost"]):
					best = item
	return best


## Buys an item with stamps. Returns "ok", "owned", "poor" or "unknown".
static func purchase(d: Dictionary, id: String) -> String:
	var item := find_item(id)
	if item.is_empty():
		return "unknown"
	if owns(d, id):
		return "owned"
	var cost := int(item["cost"])
	if int(d["stamps"]) < cost:
		return "poor"
	d["stamps"] = int(d["stamps"]) - cost
	(d["unlocked_content_ids"] as Array).append(id)
	return "ok"


## Equips an owned item. Returns false if it is not owned / unknown.
static func equip(d: Dictionary, id: String) -> bool:
	var slot := slot_of(id)
	if slot.is_empty() or not owns(d, id):
		return false
	(d["equipped"] as Dictionary)[slot] = id
	return true


# ---- runs -----------------------------------------------------------------------
## Seeds come from a fixed pool whose every gap is verified by the test suite.
static func seed_for_run(run_id: int) -> int:
	GameData.ensure_loaded()
	var pool := int(GameData.tuning["seed_pool"])
	return 1 + ((run_id * 7 + 3) % pool)


## Starts a new run and records it as the active session. Returns the run id.
static func begin_run(d: Dictionary) -> int:
	var run_id := int(d["next_run_id"])
	d["next_run_id"] = run_id + 1
	var hood := str((d["equipped"] as Dictionary)["hood"])
	d["session"] = {
		"active": true, "run_id": run_id, "seed": seed_for_run(run_id), "hood": hood, "roof": 0, "score": 0,
		"deliveries": 0, "chain": 0, "best_chain": 0, "carried": 0, "blocks": 0, "meters": 0,
		"perfect_landings": 0, "perfect_releases": 0, "landings": 0,
	}
	return run_id


## Updates the active session after a landing so an interrupted run can resume.
static func checkpoint(d: Dictionary, run_id: int, cp: Dictionary) -> void:
	var session: Dictionary = d["session"]
	if not bool(session["active"]) or int(session["run_id"]) != run_id:
		return
	for key in SESSION_COUNTERS:
		session[key] = int(cp.get(key, session[key]))


static func has_resumable_session(d: Dictionary) -> bool:
	var session: Dictionary = d["session"]
	return bool(session["active"]) and int(session["run_id"]) > int(d["last_banked_run_id"]) and int(session["roof"]) > 0


## Pays out a finished run exactly once (keyed by run id).
## summary = {run_id, score, meters, deliveries, best_chain}
## Returns {banked, stamps, new_best, best_score, delivered}.
static func bank_run(d: Dictionary, summary: Dictionary) -> Dictionary:
	var run_id := int(summary.get("run_id", 0))
	if run_id <= int(d["last_banked_run_id"]):
		return {"banked": false, "stamps": 0, "new_best": false, "best_score": int(d["best_score"]), "delivered": 0}
	var delivered := maxi(0, int(summary.get("deliveries", 0)))
	var score := maxi(0, int(summary.get("score", 0)))
	d["last_banked_run_id"] = run_id
	d["stamps"] = int(d["stamps"]) + delivered
	d["lifetime_stamps"] = int(d["lifetime_stamps"]) + delivered
	d["total_deliveries"] = int(d["total_deliveries"]) + delivered
	d["total_runs"] = int(d["total_runs"]) + 1
	var new_best := score > int(d["best_score"])
	d["best_score"] = maxi(int(d["best_score"]), score)
	d["best_distance"] = maxi(int(d["best_distance"]), int(summary.get("meters", 0)))
	d["best_chain"] = maxi(int(d["best_chain"]), int(summary.get("best_chain", 0)))
	var session: Dictionary = d["session"]
	if int(session["run_id"]) == run_id:
		session["active"] = false
	return {"banked": true, "stamps": delivered, "new_best": new_best, "best_score": int(d["best_score"]), "delivered": delivered}


## Banks a run that was interrupted (app closed mid-run) from its last
## checkpoint, e.g. when the player chooses "New run" instead of resuming.
static func bank_interrupted(d: Dictionary) -> Dictionary:
	var session: Dictionary = d["session"]
	if not bool(session["active"]):
		return {"banked": false, "stamps": 0, "new_best": false, "best_score": int(d["best_score"]), "delivered": 0}
	return bank_run(d, {"run_id": int(session["run_id"]), "score": int(session["score"]), "meters": int(session["meters"]),
		"deliveries": int(session["deliveries"]), "best_chain": int(session["best_chain"])})
