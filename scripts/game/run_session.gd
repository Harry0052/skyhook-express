class_name RunSession
extends RefCounted
## SessionManager: one run from start (or resume) to the banked result.
## Owns the world + simulation and talks to Progress, so screens stay thin and
## the whole life cycle is testable headless.

var sim: SkySim
var world: WorldGen
var run_id: int = 0
var seed_value: int = 0
var hood: String = "hood_dusk"
var with_tutorial: bool = false
var resumed: bool = false
var banked: Dictionary = {}

var _finished: bool = false


## Begins a brand-new run (any interrupted run is banked first, exactly once).
static func start_new(save: Dictionary, with_tutorial_segments: bool = false) -> RunSession:
	GameData.ensure_loaded()
	Progress.bank_interrupted(save)
	var s := RunSession.new()
	s.run_id = Progress.begin_run(save)
	var session: Dictionary = save["session"]
	s.seed_value = int(session["seed"])
	s.hood = str(session["hood"])
	s.with_tutorial = with_tutorial_segments
	s.world = GameData.make_world(s.seed_value, s.hood, with_tutorial_segments)
	s.sim = SkySim.new(GameData.tuning, s.world, 0)
	return s


## Continues the saved session from its last rooftop checkpoint.
static func resume(save: Dictionary) -> RunSession:
	GameData.ensure_loaded()
	if not Progress.has_resumable_session(save):
		return start_new(save)
	var session: Dictionary = save["session"]
	var s := RunSession.new()
	s.resumed = true
	s.run_id = int(session["run_id"])
	s.seed_value = int(session["seed"])
	s.hood = str(session["hood"])
	s.world = GameData.make_world(s.seed_value, s.hood, false)
	s.sim = SkySim.new(GameData.tuning, s.world, int(session["roof"]))
	s.sim.apply_checkpoint(session)
	s.sim.furthest_landed = int(session["roof"])
	s.world.prune(int(session["roof"]) - 2)
	return s


## Fresh run after a game over. Nothing carries over from the old simulation.
func retry(save: Dictionary) -> RunSession:
	finish(save)
	return RunSession.start_new(save, false)


## Records a rooftop checkpoint in the save data (call after each landing).
func checkpoint(save: Dictionary) -> void:
	if not _finished:
		Progress.checkpoint(save, run_id, sim.checkpoint())


func summary() -> Dictionary:
	return {"run_id": run_id, "score": sim.score, "meters": sim.meters, "deliveries": sim.deliveries,
		"best_chain": sim.best_chain, "perfect_landings": sim.perfect_landings, "perfect_releases": sim.perfect_releases,
		"landings": sim.landings, "reason": sim.death_reason, "blocks": sim.blocks_cleared}


## Banks the run. Safe to call any number of times: only the first call pays.
func finish(save: Dictionary) -> Dictionary:
	if _finished:
		return banked
	_finished = true
	banked = Progress.bank_run(save, summary())
	return banked


func is_finished() -> bool:
	return _finished
