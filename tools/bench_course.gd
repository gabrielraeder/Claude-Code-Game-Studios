extends SceneTree
## Course runtime benchmark (core-rebuild story 033; ADR-0004 Validation Criteria "Benchmark", architecture.md Performance
## Budgets row "Race logic, lap/progress, net send", 0.15 ms p95). DEBUG TOOL: numbers are named bench constants.
##
## In a running tree, from _physics_process (a Hook node), every tick runs tools/bench_course_fixture.gd step(): the 12
## karts' CourseRuntime.progress in slot order, KartRanking.rank, and the 11 bots' route reads (a GDScript stand-in until
## the native route_sample exists), each timed. Phases: on_course (WARMUP_TICKS untimed, then --ticks timed) and off_course
## (all 12 karts off course, full searches staggered by slot; --ticks timed). Net send is not built in the new core, so it
## is not in the measured block.
##
## Run (one process at a time; the timings depend on it):
##   godot --headless --path . -s res://tools/bench_course.gd -- --out=PATH.txt [--ticks=N]
## Output lines: INFO (machine and build), PHASE (median/p95/max per part, full searches, off-course karts), BUDGET.

const BenchCourse = preload("res://tools/bench_course_fixture.gd")

## Timed ticks per phase by default, and untimed ticks before the first phase.
const DEFAULT_TICKS: int = 3600
const WARMUP_TICKS: int = 120
## architecture.md Performance Budgets: race logic, lap/progress and net send together, p95 per tick (microseconds).
const BUDGET_US: int = 150
const PARTS: Array[String] = ["progress", "rank", "bots", "total"]


class Hook:
	extends Node
	var tool_ref: WeakRef

	func _physics_process(_delta: float) -> void:
		var t: Object = tool_ref.get_ref()
		if t != null:
			t.call("_tick")


var _bench = null
var _ticks: int = DEFAULT_TICKS
var _out: String = ""
var _t: int = 0
var _phase: int = 0
var _phase_start: int = 0
var _series: Dictionary = {}
var _full: int = 0
var _off: int = 0
var _lines: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			_ticks = int(a.get_slice("=", 1))
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
	_bench = BenchCourse.new()
	var problem: String = _bench.setup()
	if problem != "":
		push_error("bench_course: " + problem)
		quit(1)
		return
	var info: Dictionary = Engine.get_version_info()
	_lines.append("INFO engine=%s debug_build=%s os=%s cpu=%s cores=%d ticks_per_phase=%d gates=%d karts=%d bots=%d" % [
		info["string"], OS.is_debug_build(), OS.get_name(), OS.get_processor_name().strip_edges(),
		OS.get_processor_count(), _ticks, BenchCourse.GATES, BenchCourse.KARTS, BenchCourse.BOTS])
	_reset_series()
	var hook: Hook = Hook.new()
	hook.tool_ref = weakref(self)
	root.add_child(hook)


func _reset_series() -> void:
	for p in PARTS:
		_series[p] = PackedInt64Array()
	_full = 0
	_off = 0


func _tick() -> void:
	var off: bool = _phase == 1
	_bench.step(_t, off)
	_t += 1
	if _bench.order.size() != BenchCourse.KARTS:
		push_error("bench_course: KartRanking.rank refused at tick %d; a refusal must never be timed" % _t)
		quit(1)
		return
	if _phase == 0 and _t <= WARMUP_TICKS:
		_phase_start = _t
		return
	_series["progress"].append(_bench.last_progress_us)
	_series["rank"].append(_bench.last_rank_us)
	_series["bots"].append(_bench.last_bots_us)
	_series["total"].append(_bench.last_total_us)
	for k: CourseProgress in _bench.karts:
		_full += int(k.was_full_searched())
		_off += int(k.is_off_course())
	if _t - _phase_start >= _ticks:
		_report(["on_course", "off_course"][_phase])
		_phase += 1
		_phase_start = _t
		_reset_series()
		if _phase == 2:
			_finish()


func _report(name: String) -> void:
	var parts: PackedStringArray = PackedStringArray()
	for p in PARTS:
		var s: PackedInt64Array = _series[p].duplicate()
		s.sort()
		parts.append("%s_p50_us=%d %s_p95_us=%d %s_max_us=%d" % [p, s[s.size() >> 1], p, s[int(s.size() * 0.95)], p, s[-1]])
	var total: PackedInt64Array = _series["total"].duplicate()
	total.sort()
	var p95: int = total[int(total.size() * 0.95)]
	_lines.append("PHASE %s ticks=%d %s full_searches=%d off_course_kart_ticks=%d" % [name, total.size(),
		" ".join(parts), _full, _off])
	_lines.append("BUDGET %s total_p95_us=%d budget_us=%d within=%s (net send not measured)" % [name, p95, BUDGET_US,
		p95 <= BUDGET_US])


func _finish() -> void:
	_bench.dispose()
	for l in _lines:
		print(l)
	if _out != "":
		var f: FileAccess = FileAccess.open(_out, FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(_lines) + "\n")
			f.close()
	quit(0)
