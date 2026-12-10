extends SceneTree
## Race-logic stage benchmark (core-rebuild story 051; architecture.md Performance Budgets row "Race logic, lap/progress,
## net send", 0.15 ms p95). DEBUG TOOL: numbers are named bench constants. Same method as tools/bench_course.gd (story 033):
## a running tree, one tick per _physics_process of a Hook node, WARMUP_TICKS untimed, then --ticks timed, p50/p95/max.
##
## Each tick is one RaceMain.run_tick of a 12-kart race on TRACK with every slot autopiloted (tests/integration/race/
## race_autopilot.gd); the figure is RaceSim.stage_usec()[STAGE_PROGRESS_ITEMS_HAZARDS], the native stage 7 (lap of record
## and KartRanking over the 12 slots). The CourseProgress update itself runs inside stage 3 (step_bodies, ADR-0004 section
## 5) with the body step and is not separable here; net send is not built in the new core, so it is not measured.
##
## Run (one process at a time; the timings depend on it):
##   godot --headless --path . -s res://tools/bench_race_stage7.gd -- --out=PATH.txt [--ticks=N]
## Output lines: INFO (machine and build), PHASE (p50/p95/max), BUDGET.

const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")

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
var _lines: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			_ticks = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
	var roles := PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_LOCAL)
	_race = RaceMain.new()
	var problem: String = _race.setup_race(TRACK, false, roles, SEED)
	if problem != "":
		push_error("bench_race_stage7: " + problem)
		_race.free()
		quit(1)
		return
	_pilot = _Autopilot.new(_race.loaded.course, _race.registry.slots_with_role(RaceLayout.ROLE_LOCAL))
	_race.input_source = _pilot.fill.bind(_race)
	var info: Dictionary = Engine.get_version_info()
	_lines.append("INFO engine=%s debug_build=%s os=%s cpu=%s cores=%d track=%s karts=%d warmup_after_go=%d ticks=%d" % [
		info["string"], OS.is_debug_build(), OS.get_name(), OS.get_processor_name().strip_edges(),
		OS.get_processor_count(), TRACK, KARTS, WARMUP_TICKS, _ticks])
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
	_series.append(_race.sim.stage_usec()[RaceLayout.STAGE_PROGRESS_ITEMS_HAZARDS])
	if _series.size() >= _ticks:
		_finish()


func _finish() -> void:
	var s: PackedFloat64Array = _series.duplicate()
	s.sort()
	var p95: float = s[int(s.size() * 0.95)]
	_lines.append("PHASE stage7 ticks=%d p50_us=%.2f p95_us=%.2f max_us=%.2f" % [s.size(), s[s.size() >> 1], p95, s[-1]])
	_lines.append("BUDGET stage7_p95_us=%.2f budget_us=%.0f within=%s (stage 3 progress update and net send not in this figure)"
			% [p95, BUDGET_US, p95 <= BUDGET_US])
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
