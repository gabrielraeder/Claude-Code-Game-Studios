extends SceneTree
## Race-logic stage benchmark (core-rebuild story 051; architecture.md Performance Budgets row "Race logic, lap/progress,
## net send", 0.15 ms p95). DEBUG TOOL: numbers are named bench constants. Same method as tools/bench_course.gd (story 033):
## a running tree, one tick per _physics_process of a Hook node, WARMUP_TICKS untimed, then --ticks timed, p50/p95/max.
##
## Each tick is one RaceMain.run_tick of a 12-kart race on TRACK with every slot autopiloted (tests/integration/race/
## race_autopilot.gd). Two native stage timers, RaceSim.stage_usec(), per tick:
## - STAGE_PROGRESS_ITEMS_HAZARDS ("stage 7"): lap of record and KartRanking over the 12 slots;
## - STAGE_STEP_BODIES ("stage 3"): the CourseProgress update of every kart (hook_progress_update), and ALSO the body
##   physics step, which is not separable without native instrumentation (story 051 revise, G1/LP3: none added).
## The per-tick sum stage 3 + stage 7 is therefore an UPPER BOUND of "race logic + lap/progress"; net send is not built in
## the new core, so it is not measured. With no remote slots, the remote CourseProgress (stage set_remote) does not run.
##
## Run (one process at a time; the timings depend on it):
##   godot --headless --path . -s res://tools/bench_race_stage7.gd -- --out=PATH.txt [--ticks=N] [--track=ID]
## (--track: a core track package id with a race_autopilot.gd PROFILES entry; default TRACK. Story 051 Castle: castle_circuit.)
## Output lines: INFO (machine, engine, loaded dogworks_core DLL), PHASE (p50/p95/max per figure), BUDGET.

const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")

## Default track; --track= overrides it.
const TRACK: StringName = &"test_track"
const KARTS: int = 12
const SEED: int = 51
const DEFAULT_TICKS: int = 3600
const WARMUP_TICKS: int = 120
## architecture.md Performance Budgets: race logic, lap/progress and net send together, p95 per tick (microseconds).
const BUDGET_US: float = 150.0


class Hook:
	extends Node
	var tool_ref: WeakRef

	func _physics_process(_delta: float) -> void:
		var t: Object = tool_ref.get_ref()
		if t != null:
			t.call("_tick")


var _race: RaceMain = null
var _pilot: RefCounted = null
var _ticks: int = DEFAULT_TICKS
var _out: String = ""
var _t: int = 0
var _series: PackedFloat64Array = PackedFloat64Array()
var _series_bodies: PackedFloat64Array = PackedFloat64Array()
var _series_sum: PackedFloat64Array = PackedFloat64Array()
var _lines: PackedStringArray = PackedStringArray()
var _track: StringName = TRACK


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			_ticks = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--track="):
			_track = StringName(a.get_slice("=", 1))
	var roles := PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_LOCAL)
	_race = RaceMain.new()
	var problem: String = _race.setup_race(_track, false, roles, SEED)
	if problem != "":
		push_error("bench_race_stage7: " + problem)
		_race.free()
		quit(1)
		return
	var profile: Dictionary = _Autopilot.profile(_track)
	if profile.is_empty():
		push_error("bench_race_stage7: no autopilot profile for %s (race_autopilot.gd PROFILES)" % _track)
		_race.dispose_race()
		_race.free()
		quit(1)
		return
	_pilot = _Autopilot.new(_race.loaded.course, _race.registry.slots_with_role(RaceLayout.ROLE_LOCAL), profile)
	_race.input_source = _pilot.fill.bind(_race)
	var info: Dictionary = Engine.get_version_info()
	_lines.append("INFO engine=%s debug_build=%s os=%s cpu=%s cores=%d track=%s karts=%d warmup_after_go=%d ticks=%d" % [
		info["string"], OS.is_debug_build(), OS.get_name(), OS.get_processor_name().strip_edges(),
		OS.get_processor_count(), _track, KARTS, WARMUP_TICKS, _ticks])
	# G7: which DLL ran (the build marker tools/build_native.sh writes; compare with addons/dogworks_core/bin/build_hash.txt).
	_lines.append("INFO dll_target=%s dll_build_hash=%s" % [DogworksCore.build_target(), DogworksCore.build_hash()])
	var hook: Hook = Hook.new()
	hook.tool_ref = weakref(self)
	root.add_child(hook)


func _tick() -> void:
	if _race == null:
		return
	_race.run_tick(_t)
	_t += 1
	if _t <= _race.go_tick + WARMUP_TICKS:
		return
	var stages: PackedFloat64Array = _race.sim.stage_usec()
	_series.append(stages[RaceLayout.STAGE_PROGRESS_ITEMS_HAZARDS])
	_series_bodies.append(stages[RaceLayout.STAGE_STEP_BODIES])
	_series_sum.append(stages[RaceLayout.STAGE_STEP_BODIES] + stages[RaceLayout.STAGE_PROGRESS_ITEMS_HAZARDS])
	if _series.size() >= _ticks:
		_finish()


## Appends one PHASE line for [param series] and returns its p95.
func _phase(label: String, series: PackedFloat64Array) -> float:
	var s: PackedFloat64Array = series.duplicate()
	s.sort()
	var p95: float = s[int(s.size() * 0.95)]
	_lines.append("PHASE %s ticks=%d p50_us=%.2f p95_us=%.2f max_us=%.2f" % [label, s.size(), s[s.size() >> 1], p95, s[-1]])
	return p95


func _finish() -> void:
	var p95_7: float = _phase("stage7_laps_ranking", _series)
	_phase("stage3_bodies_and_progress", _series_bodies)
	var p95_sum: float = _phase("stage3_plus_stage7_per_tick", _series_sum)
	_lines.append("BUDGET stage7_only_p95_us=%.2f stage7_only_within=%s" % [p95_7, p95_7 <= BUDGET_US])
	_lines.append(("BUDGET upper_bound_p95_us=%.2f (per-tick stage 3 + stage 7; stage 3 includes body physics) budget_us=%.0f "
			+ "upper_bound_within=%s; lap/progress share alone not separated; net send not built") % [p95_sum, BUDGET_US,
			p95_sum <= BUDGET_US])
	if p95_sum > BUDGET_US:
		_lines.append("BUDGET lap/progress share NOT MEASURED (the upper bound exceeds the budget)")
	_race.input_source = Callable()
	_race.dispose_race()
	_race.free()
	_race = null
	_pilot = null
	for l in _lines:
		print(l)
	if _out != "":
		var f: FileAccess = FileAccess.open(_out, FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(_lines) + "\n")
			f.close()
	quit(0)
