extends GdUnitTestSuite
## Core-rebuild story 029: CourseBuilder gates, key groups and defaults (ADR-0004 sections 3, 9, 13, 14 and
## Validation Criteria "Builder tests"; design/gdd/course-data.md 3.1.1-3.1.4, E5, E7, AC3). Fixture courses are
## built in code (course_builder_fixtures.gd); the CollisionQuery and CourseBuildContext too. No file I/O, no
## randomness. Values below that are hand-derived from the fixture geometry say how in a comment.
## Story 030 (owner decision 2026-12-04): the fixtures are complete legal courses, gate 0's default respawn
## wraps to the last respawn of the lap, and a shortcut gate's gate_s is s_main on its branch route.
##
## Story acceptance criteria -> tests:
##   AC 1  Gate lift and defaults
##         test_lifted_pose_raises_a_tilted_gate_half_its_height_along_its_up,
##         test_build_lifts_every_gate_and_halves_width_and_height,
##         test_default_next_follows_kk_index_and_wraps_last_to_first,
##         test_authored_next_keeps_order_and_prev_links_are_derived,
##         test_permuted_ring_sorts_by_kk_index_and_matches_the_unreversed_build,
##         test_default_respawn_is_the_nearest_respawn_behind_the_gate,
##         test_respawn_tie_picks_the_lowest_respawn_position,
##         test_gate_s_is_zero_at_the_line_and_grows_along_main,
##         test_gate_s_wraps_when_main_starts_past_the_line,
##         test_wrap_s_maps_a_result_rounded_to_lap_length_to_zero,
##         test_shortcut_gate_s_is_s_main_on_its_branch_route,
##         test_build_is_deterministic
##   AC 2  Key groups
##         test_disagreeing_kk_key_in_a_group_fails,
##         test_key_coverage_passes_on_the_legal_shortcut_fixture,
##         test_key_coverage_fails_with_one_shortcut_gate_key_removed,
##         test_key_coverage_fails_when_a_path_crosses_a_key_group_twice,
##         test_key_coverage_fails_on_a_direct_line_to_line_link,
##         test_key_coverage_fails_on_a_link_cycle_that_never_reaches_the_line,
##         test_key_walk_keeps_at_most_max_listed_plus_one_sequences,
##         test_key_walk_handles_a_ring_deeper_than_the_call_stack
##   AC 3  Check lines (each owned line watched failing; a missing input is NOT_ASSESSED, never PASS)
##         test_every_line_is_emitted_once_in_check_order,
##         test_gate_fields_fails_on_zero_width_and_on_a_duplicate_index,
##         test_gate_fields_fails_on_each_disjunct,
##         test_gate_fields_fails_on_a_non_conformal_basis,
##         test_gate_fields_fails_on_a_mirrored_basis,
##         test_gate_fields_fails_on_a_null_gate_and_the_rest_is_not_assessed,
##         test_listed_messages_cap_at_max_listed,
##         test_next_links_fails_on_an_unknown_self_or_repeated_next,
##         test_single_gate_course_fails_next_links,
##         test_respawn_links_fails_on_an_unknown_kk_respawn,
##         test_respawn_links_fails_on_an_unusable_respawn_entry,
##         test_group_order_fails_when_a_link_goes_down_a_group,
##         test_gate_sectors_fails_on_a_reversed_gate,
##         test_gate_sector_tolerance_boundary,
##         test_respawn_default_fails_when_no_respawn_is_behind_a_gate,
##         test_input_settings_fails_on_invalid_settings_and_sectors_are_not_assessed,
##         test_null_authoring_is_not_assessed_everywhere,
##         test_no_gates_is_not_assessed_for_every_gate_line,
##         test_null_query_is_not_assessed_and_refuses_the_course,
##         test_null_settings_is_not_assessed_for_settings_and_sectors,
##         test_no_main_route_or_no_respawn_is_not_assessed_for_respawn_default,
##         test_unusable_main_route_is_not_assessed_for_respawn_default,
##         test_no_group_zero_gate_is_not_assessed_for_key_coverage
##   AC 4  Boundary
##         test_builder_version_is_a_const_int, test_course_builder_scripts_are_tool_scripts;
##         the grep rule "no TrackImportLimits or src/pipeline/ reference under src/core/course/" in
##         tools/core_greps.sh, proved by the greps_course_pipeline_* cases of tools/native_negative_checks.sh.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const CourseBuilderScript = preload("res://src/core/course/course_builder.gd")

const PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL
## Lift boundary case (exact numbers are the point): a gate tilted so its up is (0, 0.6, 0.8).
const LIFT_ORIGIN: Vector3 = Vector3(2.0, 1.0, -5.0)
const LIFT_HEIGHT: float = 4.0
const LIFT_UP: Vector3 = Vector3(0.0, 0.6, 0.8)
const LIFT_CENTRE: Vector3 = Vector3(2.0, 2.2, -3.4)
## Sector-tolerance boundary: gate 3 (135 degrees) widened to 2 x (R_MAIN 80 + 5) = 170 m reaches radius -5, a
## corner 5 x sin(45 deg) = 3.536 m behind gate 2's plane and in front of gate 4's.
const WIDE_GATE_WIDTH: float = 170.0
const TOL_PASS: float = 3.6
const TOL_FAIL: float = 3.5
## wrap_s boundary: -1e-14 m below the line is under half an ulp of 300 m, so fposmod rounds up to exactly 300.
const WRAP_LAP: float = 300.0
const WRAP_BELOW: float = 1e-14
## Respawn added for the tie case: kk_index 15 on vertex 8, the same s as kk_index 20.
const TIE_RESPAWN_INDEX: int = 15
const TIE_RESPAWN_VERTEX: int = 8
## Gate 0 wraps to the last respawn of the lap (kk 40, position 4 here).
const TIE_GATE_RESPAWN: Array[int] = [4, 0, 1, 1, 3, 3, 4, 4, 2, 2, 2]
## Big ring: more gates than GDScript's default debug/settings/gdscript/max_call_stack (1024).
const BIG_RING_GATES: int = 1200
const DEFAULT_MAX_CALL_STACK: int = 1024

var _query: CollisionQuery = null
var _settings: CourseBuildSettings = null
var _context: CourseBuildContext = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_query = CollisionQuery.create(BF.ground().pack_native())
	_settings = CourseBuildSettings.new()
	_context = BF.context()


func after_test() -> void:
	if _query != null:
		_query.dispose()
	_query = null


# --- helpers ------------------------------------------------------------------------------------

func _build(a: CourseAuthoring) -> CourseBuildResult:
	return CourseBuilder.new().build(a, _query, _settings, _context)


func _verdict(result: CourseBuildResult, id: StringName) -> CourseCheckLine.Verdict:
	var line: CourseCheckLine = result.line(id)
	assert_object(line).override_failure_message("no line %s" % id).is_not_null()
	return line.verdict if line != null else NA


func _expect(result: CourseBuildResult, id: StringName, v: CourseCheckLine.Verdict, contains: String = "") -> void:
	var line: CourseCheckLine = result.line(id)
	assert_object(line).override_failure_message("no line %s" % id).is_not_null()
	if line == null:
		return
	assert_int(line.verdict).override_failure_message("%s: %s" % [id, line.text()]).is_equal(v)
	if not contains.is_empty():
		assert_str(line.message).contains(contains)


## Every gate line from CHECK_GATE_FIELDS on.
func _gate_lines() -> Array[StringName]:
	var order: Array[StringName] = CourseBuilder.CHECK_ORDER
	return order.slice(order.find(CourseBuilder.CHECK_GATE_FIELDS))


func _ints(a: PackedInt32Array) -> Array[int]:
	var out: Array[int] = []
	for v in a:
		out.append(v)
	return out


## Length (m) of one side of the fixture's main polygon.
func _chord() -> float:
	return BF.vertex_point(BF.R_MAIN, 0).distance_to(BF.vertex_point(BF.R_MAIN, 1))


# --- AC 1: gate lift and defaults ---------------------------------------------------------------

func test_lifted_pose_raises_a_tilted_gate_half_its_height_along_its_up() -> void:
	var basis: Basis = Basis(Vector3.RIGHT, atan2(LIFT_UP.z, LIFT_UP.y))
	assert_bool(basis.y.is_equal_approx(LIFT_UP)).is_true()
	var lifted: Transform3D = CourseBuilder.lifted_pose(Transform3D(basis, LIFT_ORIGIN), LIFT_HEIGHT)
	assert_bool(lifted.origin.is_equal_approx(LIFT_CENTRE)).override_failure_message(str(lifted.origin)).is_true()
	assert_bool(lifted.basis == basis).is_true()


func test_build_lifts_every_gate_and_halves_width_and_height() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var result: CourseBuildResult = _build(a)
	assert_bool(result.ok()).is_true()
	var course: CourseData = result.course
	assert_int(course.gate_count()).is_equal(a.gates.size())
	for i in course.gate_count():
		var g: CourseAuthoring.Gate = BF.gate(a, i)
		var want: Vector3 = g.pose.origin + Vector3(0.0, BF.GATE_HEIGHT / 2.0, 0.0)
		assert_bool(course.gate_xform[i].origin.is_equal_approx(want)).override_failure_message(
				"gate %d: %s, want %s" % [i, course.gate_xform[i].origin, want]).is_true()
		assert_float(course.gate_xform[i].origin.y).is_equal_approx(BF.ROAD_Y + BF.GATE_HEIGHT / 2.0, 1e-5)
		assert_bool(course.gate_xform[i].basis == g.pose.basis).is_true()
		assert_vector(course.gate_half[i]).is_equal(Vector2(BF.GATE_WIDTH / 2.0, BF.GATE_HEIGHT / 2.0))


func test_default_next_follows_kk_index_and_wraps_last_to_first() -> void:
	var result: CourseBuildResult = _build(BF.ring())
	assert_bool(result.ok()).is_true()
	var course: CourseData = result.course
	assert_array(_ints(course.gate_next_start)).is_equal([0, 1, 2, 3, 4, 5, 6, 7, 8])
	assert_array(_ints(course.gate_next)).is_equal([1, 2, 3, 4, 5, 6, 7, 0])
	assert_array(_ints(course.gate_prev_start)).is_equal([0, 1, 2, 3, 4, 5, 6, 7, 8])
	assert_array(_ints(course.gate_prev)).is_equal([7, 0, 1, 2, 3, 4, 5, 6])


func test_authored_next_keeps_order_and_prev_links_are_derived() -> void:
	var course: CourseData = _build(BF.shortcut()).course
	var g: CourseGate = CourseGate.new()
	course.checkpoint_into(2, g)
	assert_array(_ints(g.next)).is_equal([3, 8])
	course.checkpoint_into(7, g)
	assert_array(_ints(g.next)).is_equal([0])
	course.checkpoint_into(10, g)
	assert_array(_ints(g.next)).is_equal([6])
	assert_array(_ints(course.gate_prev.slice(course.gate_prev_start[6], course.gate_prev_start[7]))).is_equal([5, 10])
	assert_array(_ints(course.gate_prev.slice(course.gate_prev_start[8], course.gate_prev_start[9]))).is_equal([2])


func test_permuted_ring_sorts_by_kk_index_and_matches_the_unreversed_build() -> void:
	var reversed: CourseBuildResult = _build(BF.permuted_ring(true))
	var forward: CourseBuildResult = _build(BF.permuted_ring(false))
	assert_bool(reversed.ok()).override_failure_message(str(reversed.lines.map(func(l: CourseCheckLine) -> String: return l.text()))).is_true()
	var c: CourseData = reversed.course
	assert_array(_ints(c.gate_next_start)).is_equal([0, 1, 2, 3, 4, 5, 6, 7, 8])
	assert_array(_ints(c.gate_next)).is_equal(BF.PERMUTED_NEXT)
	assert_array(_ints(c.gate_prev_start)).is_equal([0, 1, 2, 3, 4, 5, 6, 7, 8])
	assert_array(_ints(c.gate_prev)).is_equal(BF.PERMUTED_PREV)
	assert_array(_ints(c.gate_group)).is_equal(BF.PERMUTED_GROUP)
	assert_array(_ints(c.gate_key)).is_equal(BF.PERMUTED_KEY)
	assert_array(_ints(c.gate_respawn)).is_equal(BF.PERMUTED_RESPAWN)
	assert_array(_ints(c.key_groups)).is_equal(BF.KEY_GROUPS)
	for i in BF.PERMUTED_VERTEX.size():
		assert_float(c.gate_s[i]).is_equal_approx(_chord() * BF.PERMUTED_VERTEX[i], 1e-3)
	assert_bool(forward.ok()).is_true()
	for f in ["gate_xform", "gate_half", "gate_group", "gate_s", "gate_next_start", "gate_next", "gate_prev_start",
			"gate_prev", "gate_respawn", "gate_key", "key_groups", "respawn_pose", "lap_length"]:
		assert_bool(c.get(f) == forward.course.get(f)).override_failure_message(f).is_true()


func test_default_respawn_is_the_nearest_respawn_behind_the_gate() -> void:
	var result: CourseBuildResult = _build(BF.shortcut())
	assert_bool(result.ok()).is_true()
	var course: CourseData = result.course
	assert_array(_ints(course.gate_respawn)).is_equal(BF.SHORTCUT_GATE_RESPAWN)
	# respawn_pose is sorted by kk_index (10, 20, 30, 40 at vertices 0, 8, 16, 24).
	assert_bool(course.respawn_pose[1] == BF.vertex_pose(BF.R_MAIN, 8)).is_true()
	_expect(result, CourseBuilder.CHECK_RESPAWN_DEFAULT, PASS, "8 gate(s)")


func test_respawn_tie_picks_the_lowest_respawn_position() -> void:
	# kk 15 and kk 20 both sit on vertex 8 (equal s); sorted 10, 15, 20, 30, 40, gate 2 takes kk 15 (position 1).
	# Pins the current tie rule (an owner item).
	var a: CourseAuthoring = BF.shortcut()
	a.add_respawn(BF.vertex_pose(BF.R_MAIN, TIE_RESPAWN_VERTEX), TIE_RESPAWN_INDEX)
	var result: CourseBuildResult = _build(a)
	assert_bool(result.ok()).is_true()
	assert_array(_ints(result.course.gate_respawn)).is_equal(TIE_GATE_RESPAWN)


func test_gate_s_is_zero_at_the_line_and_grows_along_main() -> void:
	var course: CourseData = _build(BF.shortcut()).course
	assert_float(course.lap_length).is_equal_approx(_chord() * BF.MAIN_POINTS, 1e-3)
	assert_float(course.gate_s[0]).is_equal(0.0)
	for k in range(1, BF.MAIN_GATES):
		assert_float(course.gate_s[k]).is_equal_approx(_chord() * k * (BF.MAIN_POINTS / float(BF.MAIN_GATES)), 1e-3)


func test_gate_s_wraps_when_main_starts_past_the_line() -> void:
	# Main starts at vertex 8, so the line (vertex 0) is at along 24 x chord and gates 2 ... 7 are reached after
	# the polyline's end: their raw difference is negative and fposmod wraps it. The result equals the
	# unrotated build.
	var plain: CourseData = _build(BF.shortcut()).course
	var result: CourseBuildResult = _build(BF.rotate_main(BF.shortcut(), 8))
	assert_bool(result.ok()).is_true()
	var c: CourseData = result.course
	assert_float(c.gate_s[0]).is_equal(0.0)
	for i in c.gate_count():
		assert_float(c.gate_s[i]).is_equal_approx(plain.gate_s[i], 1e-3)
		assert_bool(c.gate_s[i] >= 0.0 and c.gate_s[i] < c.lap_length).override_failure_message(str(c.gate_s[i])).is_true()
	assert_array(_ints(c.gate_respawn)).is_equal(BF.SHORTCUT_GATE_RESPAWN)


func test_wrap_s_maps_a_result_rounded_to_lap_length_to_zero() -> void:
	assert_float(fposmod(-WRAP_BELOW, WRAP_LAP)).is_equal(WRAP_LAP)  # the rounding case is real
	assert_float(CourseBuilder.wrap_s(0.0, WRAP_BELOW, WRAP_LAP)).is_equal(0.0)
	assert_float(CourseBuilder.wrap_s(10.0, 30.0, 100.0)).is_equal(80.0)


func test_shortcut_gate_s_is_s_main_on_its_branch_route() -> void:
	# Story 030 replaces story 029's provisional projection (ADR-0004 section 3): a shortcut gate lies on the branch
	# route (fork at main vertex 8, merge at main vertex 24), so gate_s = s_fork + along / length x (s_merge -
	# s_fork), along being the branch polyline length up to the gate's vertex.
	var c: CourseData = _build(BF.shortcut()).course
	var pts: PackedVector3Array = BF.short_points()
	var cum: PackedFloat64Array = PackedFloat64Array([0.0])
	for j in range(1, pts.size()):
		cum.append(cum[j - 1] + pts[j - 1].distance_to(pts[j]))
	var s_fork: float = _chord() * BF.SHORT_FORK_VERTEX
	var s_merge: float = _chord() * BF.SHORT_MERGE_VERTEX
	for k in BF.SHORT_INDICES.size():
		var want: float = s_fork + cum[k + 1] / cum[pts.size() - 1] * (s_merge - s_fork)
		assert_float(c.gate_s[BF.SHORT_INDICES[k]]).is_equal_approx(want, 1e-3)


func test_build_is_deterministic() -> void:
	var c1: CourseData = _build(BF.shortcut()).course
	var c2: CourseData = _build(BF.shortcut()).course
	for f in ["gate_xform", "gate_half", "gate_group", "gate_s", "gate_next_start", "gate_next", "gate_prev_start",
			"gate_prev", "gate_respawn", "gate_key", "key_groups", "respawn_pose", "lap_length"]:
		assert_bool(c1.get(f) == c2.get(f)).override_failure_message(f).is_true()


# --- AC 2: key groups ---------------------------------------------------------------------------

func test_disagreeing_kk_key_in_a_group_fails() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 8).key = true  # group 3: main gate 3 is not a key
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_AGREEMENT, FAIL, "group 3: gate 3 is key false, gate 8 is key true")
	assert_bool(result.ok()).is_false()
	assert_object(result.course).is_null()


func test_key_coverage_passes_on_the_legal_shortcut_fixture() -> void:
	var result: CourseBuildResult = _build(BF.shortcut())
	# One start link (0 > 1) and both lap paths cross the same keys: exactly one distinct key sequence was walked.
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, PASS,
			"every lap path (1 distinct key sequence(s)) crosses key groups [2, 4, 6] once each")
	_expect(result, CourseBuilder.CHECK_KEY_AGREEMENT, PASS)
	assert_array(_ints(result.course.key_groups)).is_equal(BF.KEY_GROUPS)
	assert_array(_ints(result.course.gate_key)).is_equal([1, 0, 1, 0, 1, 0, 1, 0, 0, 1, 0])


func test_key_coverage_fails_with_one_shortcut_gate_key_removed() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, BF.SHORT_KEY_INDEX).key = false
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, FAIL,
			"path 0 > 1 > 2 > 8 > 9 > 10 > 6 > 7 > 0 crosses key groups [2, 6], expected [2, 4, 6]")
	assert_str(result.line(CourseBuilder.CHECK_KEY_COVERAGE).message).not_contains("0 > 1 > 2 > 3")
	assert_bool(result.ok()).is_false()


func test_key_coverage_fails_when_a_path_crosses_a_key_group_twice() -> void:
	# Gate 5 joins key group 4: the main path crosses group 4 at gates 4 and 5. Pins "exactly once" (an owner
	# item); the equal-group link 4 > 5 is legal for group_order.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 5).group = 4
	BF.gate(a, 5).key = true
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, FAIL,
			"path 0 > 1 > 2 > 3 > 4 > 5 > 6 > 7 > 0 crosses key groups [2, 4, 4, 6], expected [2, 4, 6]")
	assert_str(result.line(CourseBuilder.CHECK_KEY_COVERAGE).message).not_contains("> 8 >")
	_expect(result, CourseBuilder.CHECK_GROUP_ORDER, PASS)
	_expect(result, CourseBuilder.CHECK_KEY_AGREEMENT, PASS)


func test_key_coverage_fails_on_a_direct_line_to_line_link() -> void:
	# Gate 7 joins group 0 (a key, like gate 0) and links straight to gate 0: the lap path 7 > 0 crosses no key.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 7).group = 0
	BF.gate(a, 7).key = true
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, FAIL, "path 7 > 0 crosses key groups [], expected [2, 4, 6]")
	_expect(result, CourseBuilder.CHECK_KEY_AGREEMENT, PASS)
	_expect(result, CourseBuilder.CHECK_GROUP_ORDER, PASS)


func test_key_coverage_fails_on_a_link_cycle_that_never_reaches_the_line() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 10).next = PackedInt32Array([8])
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, FAIL, "link cycle through gate 8 not passing through group 0")


func test_key_walk_keeps_at_most_max_listed_plus_one_sequences() -> void:
	# Position 0: the line; 1: a hub (group 1, no key) linking to 2 ... 8, key gates of groups 2 ... 8, each back
	# to the line. The hub has 7 distinct sequences; the walk keeps MAX_LISTED + 1.
	var hub_targets: int = CourseBuilder.MAX_LISTED + 2
	var walk: CourseBuilder.KeyWalk = CourseBuilder.KeyWalk.new()
	var to_hub: PackedInt32Array = PackedInt32Array([1])
	var fan: PackedInt32Array = PackedInt32Array()
	for k in hub_targets:
		fan.append(2 + k)
	walk.links.append(to_hub)
	walk.links.append(fan)
	walk.group.append_array(PackedInt32Array([0, 1]))
	walk.key.append_array(PackedInt32Array([1, 0]))
	for k in hub_targets:
		walk.links.append(PackedInt32Array([0]))
		walk.group.append(2 + k)
		walk.key.append(1)
	walk.state.resize(walk.group.size())
	walk.memo.resize(walk.group.size())
	assert_int(walk.walk(1).size()).is_equal(CourseBuilder.MAX_LISTED + 1)
	assert_int(walk.cycle_gate).is_equal(-1)


func test_key_walk_handles_a_ring_deeper_than_the_call_stack() -> void:
	var limit: int = int(ProjectSettings.get_setting("debug/settings/gdscript/max_call_stack", DEFAULT_MAX_CALL_STACK))
	assert_int(BIG_RING_GATES).is_greater(limit)
	var result: CourseBuildResult = _build(BF.big_ring(BIG_RING_GATES))
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, PASS, "crosses key groups [] once each")
	assert_bool(result.ok()).is_true()


# --- AC 3: check lines --------------------------------------------------------------------------

func test_every_line_is_emitted_once_in_check_order() -> void:
	var results: Array[CourseBuildResult] = [_build(BF.shortcut()), CourseBuilder.new().build(null, null, null)]
	for result in results:
		var ids: Array[StringName] = []
		for line in result.lines:
			ids.append(line.check_id)
		assert_array(ids).is_equal(CourseBuilder.CHECK_ORDER)
	for line in results[0].lines:
		assert_int(line.verdict).override_failure_message(line.text()).is_equal(PASS)


func test_gate_fields_fails_on_zero_width_and_on_a_duplicate_index() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 3).width = 0.0
	var r1: CourseBuildResult = _build(a)
	_expect(r1, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: width 0")
	_expect(r1, CourseBuilder.CHECK_GATE_SECTORS, NA)
	var b: CourseAuthoring = BF.shortcut()
	BF.gate(b, 10).index = 9
	var r2: CourseBuildResult = _build(b)
	_expect(r2, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "kk_index 9 is negative or not unique")
	for id in [CourseBuilder.CHECK_NEXT_LINKS, CourseBuilder.CHECK_GROUP_ORDER, CourseBuilder.CHECK_KEY_COVERAGE,
			CourseBuilder.CHECK_GATE_SECTORS]:
		_expect(r2, id, NA, "not unique" if id == CourseBuilder.CHECK_NEXT_LINKS else "not usable")


func test_gate_fields_fails_on_each_disjunct() -> void:
	var height: CourseAuthoring = BF.shortcut()
	BF.gate(height, 3).height = 0.0
	_expect(_build(height), CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: width 10.0 and height 0.0 must be finite and > 0")
	var width: CourseAuthoring = BF.shortcut()
	BF.gate(width, 3).width = INF
	_expect(_build(width), CourseBuilder.CHECK_GATE_FIELDS, FAIL, "must be finite and > 0")
	var group: CourseAuthoring = BF.shortcut()
	BF.gate(group, 3).group = -1
	_expect(_build(group), CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: group -1 is negative")
	var index: CourseAuthoring = BF.shortcut()
	BF.gate(index, 3).index = -1
	var ri: CourseBuildResult = _build(index)
	_expect(ri, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate kk_index -1 is negative or not unique")
	_expect(ri, CourseBuilder.CHECK_NEXT_LINKS, NA)
	var nan_origin: CourseAuthoring = BF.shortcut()
	var g: CourseAuthoring.Gate = BF.gate(nan_origin, 3)
	g.pose = Transform3D(g.pose.basis, Vector3(NAN, BF.ROAD_Y, 0.0))
	var rn: CourseBuildResult = _build(nan_origin)
	_expect(rn, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: the pose is not finite or its basis is not invertible")
	_expect(rn, CourseBuilder.CHECK_GATE_SECTORS, NA)
	_expect(rn, CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "a gate pose is not usable")
	var flat: CourseAuthoring = BF.shortcut()
	var h: CourseAuthoring.Gate = BF.gate(flat, 3)
	h.pose = Transform3D(Basis(Vector3.RIGHT, Vector3.RIGHT, Vector3.BACK), h.pose.origin)
	_expect(_build(flat), CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: the pose is not finite or its basis is not invertible")


func test_gate_fields_fails_on_a_non_conformal_basis() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var g: CourseAuthoring.Gate = BF.gate(a, 3)
	var sheared: Basis = Basis(g.pose.basis.x, g.pose.basis.y + g.pose.basis.x * 0.5, g.pose.basis.z)
	g.pose = Transform3D(sheared, g.pose.origin)
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: the basis is not conformal")
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, NA)


func test_gate_fields_fails_on_a_mirrored_basis() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var g: CourseAuthoring.Gate = BF.gate(a, 3)
	g.pose = Transform3D(Basis(-g.pose.basis.x, g.pose.basis.y, g.pose.basis.z), g.pose.origin)
	assert_float(g.pose.basis.determinant()).is_less(0.0)
	_expect(_build(a), CourseBuilder.CHECK_GATE_FIELDS, FAIL, "gate 3: the basis is mirrored (determinant <= 0)")


func test_gate_fields_fails_on_a_null_gate_and_the_rest_is_not_assessed() -> void:
	var a: CourseAuthoring = BF.shortcut()
	a.gates.insert(2, null)
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "null")
	for id in _gate_lines().slice(1):
		_expect(result, id, NA, "gate_fields failed")


func test_listed_messages_cap_at_max_listed() -> void:
	var all: CourseAuthoring = BF.shortcut()
	for g in all.gates:
		g.width = 0.0
	var msg: String = _build(all).line(CourseBuilder.CHECK_GATE_FIELDS).message
	assert_str(msg).ends_with("; and %d more" % (all.gates.size() - CourseBuilder.MAX_LISTED))
	assert_str(msg).contains("gate 4: width")
	assert_str(msg).not_contains("gate 5: width")
	var five: CourseAuthoring = BF.shortcut()
	for i in CourseBuilder.MAX_LISTED:
		BF.gate(five, i).width = 0.0
	var msg5: String = _build(five).line(CourseBuilder.CHECK_GATE_FIELDS).message
	assert_str(msg5).not_contains("more")
	assert_str(msg5).contains("gate 4: width")


func test_next_links_fails_on_an_unknown_self_or_repeated_next() -> void:
	for c in [[[99], "next 99 is not a gate"], [[3], "next links to itself"], [[4, 4], "next 4 is listed twice"]]:
		var a: CourseAuthoring = BF.shortcut()
		BF.gate(a, 3).next = PackedInt32Array(c[0])
		var result: CourseBuildResult = _build(a)
		_expect(result, CourseBuilder.CHECK_NEXT_LINKS, FAIL, c[1])
		_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, NA)


func test_single_gate_course_fails_next_links() -> void:
	var a: CourseAuthoring = BF.ring()
	a.gates.resize(1)  # gate 0 alone: its default next wraps to itself
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_NEXT_LINKS, FAIL, "gate 0: next links to itself")
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, NA)


func test_respawn_links_fails_on_an_unknown_kk_respawn() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 3).respawn = 99
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_LINKS, FAIL, "gate 3: kk_respawn 99 is not a respawn")
	var b: CourseAuthoring = BF.shortcut()
	b.respawns[0].index = b.respawns[1].index
	var rb: CourseBuildResult = _build(b)
	_expect(rb, CourseBuilder.CHECK_RESPAWN_LINKS, FAIL, "not unique")
	_expect(rb, CourseBuilder.CHECK_RESPAWN_DEFAULT, NA)


func test_respawn_links_fails_on_an_unusable_respawn_entry() -> void:
	# Sorted respawn positions: kk 10, 20, 30, 40 -> 0 ... 3.
	var nan_pose: CourseAuthoring = BF.shortcut()
	nan_pose.respawns[BF.RESPAWN_INDICES.find(30)].pose.origin = Vector3(NAN, BF.ROAD_Y, 0.0)
	var r1: CourseBuildResult = _build(nan_pose)
	_expect(r1, CourseBuilder.CHECK_RESPAWN_LINKS, FAIL, "respawn entry 2 is null, or its kk_index 30")
	_expect(r1, CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "the respawns are not usable")
	var negative: CourseAuthoring = BF.shortcut()
	negative.respawns[BF.RESPAWN_INDICES.find(40)].index = -5  # sorts first
	var r2: CourseBuildResult = _build(negative)
	_expect(r2, CourseBuilder.CHECK_RESPAWN_LINKS, FAIL, "respawn entry 0 is null, or its kk_index -5")
	_expect(r2, CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "the respawns are not usable")
	var with_null: CourseAuthoring = BF.shortcut()
	with_null.respawns.append(null)  # sorts last
	var r3: CourseBuildResult = _build(with_null)
	_expect(r3, CourseBuilder.CHECK_RESPAWN_LINKS, FAIL, "respawn entry 4 is null")
	_expect(r3, CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "the respawns are not usable")


func test_group_order_fails_when_a_link_goes_down_a_group() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 5).group = 1
	_expect(_build(a), CourseBuilder.CHECK_GROUP_ORDER, FAIL, "link 4 > 5 goes from group 4 down to group 1")


func test_gate_sectors_fails_on_a_reversed_gate() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var g: CourseAuthoring.Gate = BF.gate(a, 3)
	g.pose = Transform3D(g.pose.basis.rotated(Vector3.UP, PI), g.pose.origin)
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, FAIL, "sector 2 > 3: a corner of gate 2 lies")
	assert_str(result.line(CourseBuilder.CHECK_GATE_SECTORS).message).contains("sector 3 > 4: a corner of gate 4 lies")


func test_gate_sector_tolerance_boundary() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 3).width = WIDE_GATE_WIDTH
	_settings.gate_sector_tolerance_m = TOL_PASS
	_expect(_build(a), CourseBuilder.CHECK_GATE_SECTORS, PASS)
	_settings.gate_sector_tolerance_m = TOL_FAIL
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, FAIL, "sector 2 > 3: a corner of gate 3 lies 3.536 m behind gate 2's plane")
	assert_str(result.line(CourseBuilder.CHECK_GATE_SECTORS).message).contains(
			"sector 3 > 4: a corner of gate 3 lies 3.536 m in front of gate 4's plane")


func test_respawn_default_fails_when_no_respawn_is_behind_a_gate() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var on_line: int = BF.RESPAWN_INDICES.find(10)
	assert_int(on_line).is_greater_equal(0)
	a.respawns.remove_at(on_line)
	var result: CourseBuildResult = _build(a)
	# Gate 0 wraps to the last respawn of the lap (story 030), so gate 1 is the first gate with none behind it.
	_expect(result, CourseBuilder.CHECK_RESPAWN_DEFAULT, FAIL, "gate 1 (s %.3f m): no respawn has s <= the gate's s" % (_chord() * 4))
	assert_str(result.line(CourseBuilder.CHECK_RESPAWN_DEFAULT).message).not_contains("gate 0 ")
	assert_object(result.course).is_null()


func test_input_settings_fails_on_invalid_settings_and_sectors_are_not_assessed() -> void:
	_settings.gate_sector_tolerance_m = -1.0
	var result: CourseBuildResult = _build(BF.shortcut())
	_expect(result, CourseBuilder.CHECK_INPUT_SETTINGS, FAIL, "gate_sector_tolerance_m")
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, NA, "CourseBuildSettings")


func test_null_authoring_is_not_assessed_everywhere() -> void:
	var result: CourseBuildResult = CourseBuilder.new().build(null, _query, _settings)
	_expect(result, CourseBuilder.CHECK_INPUT_AUTHORING, NA)
	for id in _gate_lines():
		_expect(result, id, NA, "no CourseAuthoring")
	assert_bool(result.ok()).is_false()
	assert_object(result.course).is_null()


func test_no_gates_is_not_assessed_for_every_gate_line() -> void:
	var a: CourseAuthoring = BF.shortcut()
	a.gates.clear()
	var result: CourseBuildResult = _build(a)
	for id in _gate_lines():
		_expect(result, id, NA, "no gate is authored")
	assert_bool(result.ok()).is_false()


func test_null_query_is_not_assessed_and_refuses_the_course() -> void:
	var result: CourseBuildResult = CourseBuilder.new().build(BF.shortcut(), null, _settings)
	_expect(result, CourseBuilder.CHECK_INPUT_QUERY, NA)
	assert_bool(result.ok()).is_false()
	assert_object(result.course).is_null()


func test_null_settings_is_not_assessed_for_settings_and_sectors() -> void:
	var result: CourseBuildResult = CourseBuilder.new().build(BF.shortcut(), _query, null)
	_expect(result, CourseBuilder.CHECK_INPUT_SETTINGS, NA)
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, NA)
	assert_bool(result.ok()).is_false()


func test_no_main_route_or_no_respawn_is_not_assessed_for_respawn_default() -> void:
	var a: CourseAuthoring = BF.shortcut()
	a.routes.clear()
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "no main route")
	var b: CourseAuthoring = BF.shortcut()
	b.respawns.clear()
	for g in b.gates:
		g.respawn = CourseAuthoring.NONE
	_expect(_build(b), CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "no respawn is authored")


func test_unusable_main_route_is_not_assessed_for_respawn_default() -> void:
	var zero: CourseAuthoring = BF.shortcut()
	var same: PackedVector3Array = PackedVector3Array()
	for j in BF.MAIN_POINTS:
		same.append(BF.vertex_point(BF.R_MAIN, 0))
	zero.routes[0].points = same
	_expect(_build(zero), CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "no main route with a finite length > 0")
	var branch: CourseAuthoring = BF.shortcut()
	branch.routes[0].kind = CourseRoute.KIND_BRANCH
	_expect(_build(branch), CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "no main route with a finite length > 0")
	var inf: CourseAuthoring = BF.shortcut()
	inf.routes[0].points[3] = Vector3(INF, BF.ROAD_Y, 0.0)
	_expect(_build(inf), CourseBuilder.CHECK_RESPAWN_DEFAULT, NA, "no main route with a finite length > 0")
	var null_first: CourseAuthoring = BF.shortcut()
	null_first.routes.insert(0, null)
	_expect(_build(null_first), CourseBuilder.CHECK_RESPAWN_DEFAULT, PASS)


func test_no_group_zero_gate_is_not_assessed_for_key_coverage() -> void:
	var a: CourseAuthoring = BF.ring()
	BF.gate(a, 0).group = 1
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, NA, "no gate is in group 0")
	assert_int(_verdict(result, CourseBuilder.CHECK_KEY_COVERAGE)).is_not_equal(PASS)


# --- AC 4: boundary ------------------------------------------------------------------------------

func test_builder_version_is_a_const_int() -> void:
	var script: Script = CourseBuilderScript
	var constants: Dictionary = script.get_script_constant_map()
	assert_bool(constants.has("BUILDER_VERSION")).is_true()
	assert_int(typeof(constants.get("BUILDER_VERSION"))).is_equal(TYPE_INT)
	for p in script.get_script_property_list():
		assert_str(p["name"]).is_not_equal("BUILDER_VERSION")


func test_course_builder_scripts_are_tool_scripts() -> void:
	for path in ["res://src/core/course/course_builder.gd", "res://src/core/course/course_authoring.gd",
			"res://src/core/course/course_build_result.gd", "res://src/core/course/course_check_line.gd"]:
		var script: GDScript = load(path) as GDScript
		assert_object(script).override_failure_message(path).is_not_null()
		if script != null:
			assert_bool(script.is_tool()).override_failure_message(path).is_true()
