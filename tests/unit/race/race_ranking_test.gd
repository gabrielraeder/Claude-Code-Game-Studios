extends GdUnitTestSuite
## Core-rebuild story 033: KartRanking (the story's RaceRanking, renamed: src/legacy holds class_name RaceRanking) (ADR-0004 section 5 "Ranking", design/gdd/course-data.md 3.3.4; ADR-0007 section 1).
## Order: finished karts first by finish tick, then lap descending, then distance descending; ties by slot. Karts are real
## CourseProgress states on the bench ring (tools/bench_course_fixture.gd, built in code), placed by CourseRuntime.relocate
## and driven by CourseRuntime.progress; the tuning is CourseTuning's defaults (no file I/O).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BenchCourse = preload("res://tools/bench_course_fixture.gd")

const NOT_FINISHED: int = -1
## Drive step (m) of the wrong-way drive, and how far past wrong_way_distance it reverses.
const STEP_M: float = 0.5
const REVERSE_EXTRA_M: float = 5.0
## Ring angles (in gate spacings) the tests place karts at.
const AT_A: float = 20.5
const AT_B: float = 40.5
const AT_C: float = 60.5
const AT_D: float = 80.5

var _rt: CourseRuntime


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_rt = CourseRuntime.create(BenchCourse.build_course().pack_native())
	assert_object(_rt).is_not_null()
	assert_str(_rt.reload_config(CourseTuning.new().pack_native())).is_empty()


func after_test() -> void:
	_rt.dispose()


## Ring point at [param gates] gate spacings past gate 0, on the line at drive height.
static func ring_at(gates: float) -> Vector3:
	var th: float = TAU * gates / float(BenchCourse.GATES)
	return Vector3(BenchCourse.RADIUS * cos(th), BenchCourse.DRIVE_Y, BenchCourse.RADIUS * sin(th))


## A fresh CourseProgress (lap 1) relocated to [param gates] gate spacings past gate 0.
func kart_at(gates: float) -> CourseProgress:
	var p: CourseProgress = CourseProgress.new()
	assert_bool(_rt.relocate(p, int(floor(gates)), 0, ring_at(gates))).is_true()
	return p


static func racing(n: int) -> PackedInt64Array:
	var out: PackedInt64Array = PackedInt64Array()
	for i in n:
		out.append(NOT_FINISHED)
	return out


func test_racing_karts_order_by_distance_descending() -> void:
	# Arrange: slot i at a different place on lap 1, out of slot order.
	var karts: Array = [kart_at(AT_B), kart_at(AT_D), kart_at(AT_A), kart_at(AT_C)]
	# Act
	var order: PackedInt32Array = KartRanking.rank(karts, racing(4))
	# Assert
	assert_array(order).is_equal(PackedInt32Array([1, 3, 0, 2]))


func test_a_higher_lap_ranks_first_even_with_less_distance() -> void:
	# Arrange: slot 1 is a lap up with less distance (the rule's lap key; values as the wire gives them).
	var lap: PackedInt64Array = PackedInt64Array([1, 2, 1])
	var dist: PackedFloat64Array = PackedFloat64Array([100.0, 50.0, 120.0])
	# Act
	var order: PackedInt32Array = KartRanking.rank_values(racing(3), lap, dist)
	# Assert
	assert_array(order).is_equal(PackedInt32Array([1, 2, 0]))


func test_grid_karts_on_lap_zero_rank_behind_lap_one() -> void:
	# Arrange: slot 0 on grid slot 0 (lap 0, distance just below 0), slot 1 just past the line on lap 1.
	var grid: CourseProgress = CourseProgress.new()
	assert_bool(_rt.init_grid_progress(grid, 0)).is_true()
	var karts: Array = [grid, kart_at(AT_A)]
	# Act
	var order: PackedInt32Array = KartRanking.rank(karts, racing(2))
	# Assert
	assert_int(grid.get_lap()).is_equal(0)
	assert_array(order).is_equal(PackedInt32Array([1, 0]))


func test_ties_go_to_the_lower_slot() -> void:
	# Arrange: three karts at the same place (identical lap and distance).
	var karts: Array = [kart_at(AT_B), kart_at(AT_B), kart_at(AT_B)]
	assert_float(karts[2].get_distance()).is_equal(karts[0].get_distance())
	# Act
	var order: PackedInt32Array = KartRanking.rank(karts, racing(3))
	var by_value: PackedInt32Array = KartRanking.rank_values(racing(3), PackedInt64Array([2, 2, 2]),
		PackedFloat64Array([7.0, 7.0, 7.0]))
	# Assert
	assert_array(order).is_equal(PackedInt32Array([0, 1, 2]))
	assert_array(by_value).is_equal(PackedInt32Array([0, 1, 2]))


func test_a_finished_kart_ranks_first_whatever_its_distance() -> void:
	# Arrange: slot 2 is behind on the course but has finished.
	var karts: Array = [kart_at(AT_C), kart_at(AT_D), kart_at(AT_A)]
	var fin: PackedInt64Array = racing(3)
	fin[2] = 3000
	# Act
	var order: PackedInt32Array = KartRanking.rank(karts, fin)
	# Assert
	assert_array(order).is_equal(PackedInt32Array([2, 1, 0]))


func test_finished_karts_order_by_finish_tick_then_slot() -> void:
	# Arrange: slots 1 and 3 finish on the same tick, slot 0 earlier, slot 2 still racing a lap up.
	var fin: PackedInt64Array = PackedInt64Array([4000, 4100, NOT_FINISHED, 4100])
	var lap: PackedInt64Array = PackedInt64Array([4, 4, 5, 4])
	var dist: PackedFloat64Array = PackedFloat64Array([10.0, 30.0, 999.0, 20.0])
	# Act
	var order: PackedInt32Array = KartRanking.rank_values(fin, lap, dist)
	# Assert
	assert_array(order).is_equal(PackedInt32Array([0, 1, 3, 2]))


func test_a_wrong_way_kart_ranks_by_its_lap_and_distance() -> void:
	# Arrange: slot 0 reverses from AT_B until wrong way; slot 1 is ahead of where it ends, slot 2 behind.
	var ww: CourseProgress = kart_at(AT_B)
	var gate_m: float = TAU * BenchCourse.RADIUS / float(BenchCourse.GATES)
	var back_m: float = CourseTuning.new().wrong_way_distance + REVERSE_EXTRA_M
	var steps: int = int(ceil(back_m / STEP_M))
	for i in steps:
		var at: float = AT_B - float(i + 1) * STEP_M / gate_m
		_rt.progress(ww, ring_at(at), STEP_M, true, i, 0)
	var end_at: float = AT_B - float(steps) * STEP_M / gate_m
	var karts: Array = [ww, kart_at(end_at + 1.0), kart_at(end_at - 1.0)]
	# Act
	var order: PackedInt32Array = KartRanking.rank(karts, racing(3))
	# Assert
	assert_bool(ww.is_wrong_way()).is_true()
	assert_array(order).is_equal(PackedInt32Array([1, 0, 2]))


func test_empty_input_gives_an_empty_order() -> void:
	assert_int(KartRanking.rank([], PackedInt64Array()).size()).is_equal(0)
	assert_int(KartRanking.rank_values(PackedInt64Array(), PackedInt64Array(), PackedFloat64Array()).size()).is_equal(0)


func test_rank_refuses_mismatched_sizes_a_foreign_element_a_bad_finish_tick_and_too_many_karts() -> void:
	var k: CourseProgress = kart_at(AT_A)
	assert_int(KartRanking.rank([k, k], racing(1)).size()).is_equal(0)
	assert_int(KartRanking.rank([k, RefCounted.new()], racing(2)).size()).is_equal(0)
	assert_int(KartRanking.rank([k], PackedInt64Array([-2])).size()).is_equal(0)
	var many: Array = []
	for i in BenchCourse.KARTS + 1:
		many.append(k)
	assert_int(KartRanking.rank(many, racing(BenchCourse.KARTS + 1)).size()).is_equal(0)
	assert_int(KartRanking.rank(many.slice(0, BenchCourse.KARTS), racing(BenchCourse.KARTS)).size()).is_equal(BenchCourse.KARTS)


func test_rank_values_refuses_mismatched_sizes_a_bad_finish_tick_and_a_non_finite_distance() -> void:
	var one: PackedInt64Array = PackedInt64Array([1])
	assert_int(KartRanking.rank_values(racing(2), one, PackedFloat64Array([1.0])).size()).is_equal(0)
	assert_int(KartRanking.rank_values(racing(1), PackedInt64Array([1, 1]), PackedFloat64Array([1.0])).size()).is_equal(0)
	assert_int(KartRanking.rank_values(PackedInt64Array([-2]), one, PackedFloat64Array([1.0])).size()).is_equal(0)
	assert_int(KartRanking.rank_values(racing(1), one, PackedFloat64Array([NAN])).size()).is_equal(0)
	assert_int(KartRanking.rank_values(racing(1), one, PackedFloat64Array([INF])).size()).is_equal(0)
	assert_int(KartRanking.rank_values(racing(13), PackedInt64Array([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]),
		PackedFloat64Array([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1])).size()).is_equal(0)


func test_progress_never_gives_rank_a_non_finite_distance() -> void:
	# CourseProgress cannot hold a non-finite distance through the bound API (step_progress refuses a non-finite position or
	# moved, relocate a non-finite position), so rank()'s finite check is defensive, for RaceSim's direct state access.
	# Arrange
	var k: CourseProgress = kart_at(AT_A)
	var before: float = k.get_distance()
	# Act
	_rt.progress(k, ring_at(AT_A), NAN, true, 0, 0)
	_rt.progress(k, Vector3(NAN, 0.0, 0.0), 1.0, true, 1, 0)
	var moved: bool = _rt.relocate(k, 0, 0, Vector3(INF, 0.0, 0.0))
	# Assert
	assert_bool(moved).is_false()
	assert_float(k.get_distance()).is_equal(before)
	assert_bool(is_finite(k.get_distance())).is_true()
	assert_array(KartRanking.rank([k], racing(1))).is_equal(PackedInt32Array([0]))
