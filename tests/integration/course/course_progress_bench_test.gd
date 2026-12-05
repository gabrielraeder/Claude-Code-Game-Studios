extends GdUnitTestSuite
## Core-rebuild story 033: progress determinism and the in-tree course benchmark (ADR-0004 Validation Criteria
## "Determinism" and "Benchmark"; architecture.md Performance Budgets row "Race logic, lap/progress, net send", 0.15 ms
## p95). The scenario is tools/bench_course_fixture.gd: 12 grid karts on a 300-gate ring, KartRanking, 11 bots' route reads,
## then all 12 off course with staggered full searches. The retained measured report is tools/bench_course.gd's
## (production/qa/evidence/core-rebuild-story-033/).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BenchCourse = preload("res://tools/bench_course_fixture.gd")

## Determinism run: ticks on course (every kart crosses the line), then REVERSE_SLOT drives backwards (wrong way) while
## the others go on, then everyone off course, then back on course.
const TRACE_ON_TICKS: int = 360
const TRACE_REVERSE_TICKS: int = 60
const REVERSE_SLOT: int = 0
const TRACE_OFF_TICKS: int = 60
const TRACE_BACK_TICKS: int = 60
## Timed ticks per phase of the in-tree run (physics frames).
const BENCH_TICKS: int = 300
## Gross-regression ceiling (microseconds, p95 per tick): 3 x the architecture.md race-logic row (150 us). Not the budget
## gate: the retained tools/bench_course.gd report (production/qa/evidence/core-rebuild-story-033/bench/) is, because a
## gdUnit run shares the machine with other work. This only catches an order-of-magnitude regression.
const CEILING_US: int = 450
const P95: float = 0.95


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


## One whole scenario run: per tick, every kart's BenchCourse.trace_row and the ranking.
static func trace_run() -> PackedFloat64Array:
	var b = BenchCourse.new()
	assert(b.setup() == "")
	b.reverse_slot = REVERSE_SLOT
	b.reverse_from = TRACE_ON_TICKS
	var out: PackedFloat64Array = PackedFloat64Array()
	var t: int = 0
	for phase: Array in [[TRACE_ON_TICKS, false], [TRACE_REVERSE_TICKS, false], [TRACE_OFF_TICKS, true], [TRACE_BACK_TICKS, false]]:
		for i in int(phase[0]):
			b.step(t, bool(phase[1]))
			t += 1
			for k: CourseProgress in b.karts:
				out.append_array(BenchCourse.trace_row(k))
			for s in b.order:
				out.append(s)
	b.dispose()
	return out


func test_two_runs_give_identical_progress_traces() -> void:
	# Act
	var a: PackedFloat64Array = trace_run()
	var b: PackedFloat64Array = trace_run()
	# Assert: identical, and the run covered a line crossing, off course with full searches, and recovery.
	assert_array(b).is_equal(a)
	var row: int = BenchCourse.KARTS * BenchCourse.TRACE_STRIDE + BenchCourse.KARTS
	var ticks: int = TRACE_ON_TICKS + TRACE_REVERSE_TICKS + TRACE_OFF_TICKS + TRACE_BACK_TICKS
	assert_int(a.size()).is_equal(row * ticks)
	var laps_on: int = 0
	var off: int = 0
	var full: int = 0
	var wrong_way_ticks: int = 0
	for t in ticks:
		for k in BenchCourse.KARTS:
			var i: int = t * row + k * BenchCourse.TRACE_STRIDE
			if t == TRACE_ON_TICKS - 1 and int(a[i + 2]) == 1:
				laps_on += 1
			off += int(a[i + 7])
			full += int(a[i + 9])
			if k == REVERSE_SLOT and t >= TRACE_ON_TICKS and t < TRACE_ON_TICKS + TRACE_REVERSE_TICKS:
				wrong_way_ticks += int(a[i + 8])
	assert_int(laps_on).is_equal(BenchCourse.KARTS)
	assert_int(off).is_greater(BenchCourse.KARTS * (TRACE_OFF_TICKS / 2))
	assert_int(full).is_greater(0)
	assert_int(wrong_way_ticks).is_greater(0)
	var last: int = (ticks - 1) * row
	for k in BenchCourse.KARTS:
		assert_float(a[last + k * BenchCourse.TRACE_STRIDE + 7]).is_equal(0.0)


## p95 of [param s] (nearest rank).
static func p95(s: PackedInt64Array) -> int:
	var c: PackedInt64Array = s.duplicate()
	c.sort()
	return c[int(float(c.size()) * P95)]


func test_bench_in_a_running_tree_staggers_full_searches_under_a_gross_ceiling() -> void:
	# Arrange: the scenario stepped from physics frames of the running tree.
	var b = BenchCourse.new()
	assert_str(b.setup()).is_empty()
	var totals: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array()]
	var per_tick_full_max: int = 0
	var searched: PackedInt32Array = PackedInt32Array()
	searched.resize(BenchCourse.KARTS)
	var interval: int = CourseTuning.new().offcourse_search_interval_ticks
	var t: int = 0
	# Act
	for phase in 2:
		for i in BENCH_TICKS:
			await get_tree().physics_frame
			b.step(t, phase == 1)
			assert_int(b.order.size()).is_equal(BenchCourse.KARTS)
			totals[phase].append(b.last_total_us)
			if phase == 1:
				var n: int = 0
				for k in BenchCourse.KARTS:
					if b.karts[k].was_full_searched():
						n += 1
						searched[k] += 1
						assert_int((t + k) % interval).is_equal(0)
				per_tick_full_max = maxi(per_tick_full_max, n)
			t += 1
	b.dispose()
	# Assert: under the gross-regression ceiling in both phases; in the off-course phase every kart searched, staggered by slot.
	assert_int(p95(totals[0])).is_less_equal(CEILING_US)
	assert_int(p95(totals[1])).is_less_equal(CEILING_US)
	assert_int(per_tick_full_max).is_less_equal(int(ceil(float(BenchCourse.KARTS) / float(interval))))
	for k in BenchCourse.KARTS:
		assert_int(searched[k]).is_greater_equal(BENCH_TICKS / interval - 1)
