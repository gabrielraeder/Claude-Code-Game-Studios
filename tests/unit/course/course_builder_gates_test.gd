extends GdUnitTestSuite
## Core-rebuild story 029: CourseBuilder gates, key groups and defaults (ADR-0004 sections 3, 9, 13, 14 and
## Validation Criteria "Builder tests"; design/gdd/course-data.md 3.1.1-3.1.4, E5, E7, AC3). Fixture courses are
## built in code (course_builder_fixtures.gd); the CollisionQuery is built from collision_fixtures.gd. No file
## I/O, no randomness.
##
## Story acceptance criteria -> tests:
##   AC 1  Gate lift and defaults
##         test_lifted_pose_raises_a_tilted_gate_half_its_height_along_its_up,
##         test_build_lifts_every_gate_and_halves_width_and_height,
##         test_default_next_follows_kk_index_and_wraps_last_to_first,
##         test_authored_next_keeps_order_and_prev_links_are_derived,
##         test_default_respawn_is_the_nearest_respawn_behind_the_gate,
##         test_gate_s_is_zero_at_the_line_and_grows_along_main,
##         test_build_is_deterministic
##   AC 2  Key groups
##         test_disagreeing_kk_key_in_a_group_fails,
##         test_key_coverage_passes_on_the_legal_shortcut_fixture,
##         test_key_coverage_fails_with_one_shortcut_gate_key_removed,
##         test_key_coverage_fails_on_a_link_cycle_that_never_reaches_the_line
##   AC 3  Check lines (each owned line watched failing; a missing input is NOT_ASSESSED, never PASS)
##         test_every_line_is_emitted_once_in_check_order,
##         test_gate_fields_fails_on_zero_width_and_on_a_duplicate_index,
##         test_gate_fields_fails_on_a_null_gate_and_the_rest_is_not_assessed,
##         test_next_links_fails_on_an_unknown_self_or_repeated_next,
##         test_respawn_links_fails_on_an_unknown_kk_respawn,
##         test_group_order_fails_when_a_link_goes_down_a_group,
##         test_gate_sectors_fails_on_a_reversed_gate,
##         test_respawn_default_fails_when_no_respawn_is_behind_a_gate,
##         test_input_settings_fails_on_invalid_settings_and_sectors_are_not_assessed,
##         test_null_authoring_is_not_assessed_everywhere,
##         test_no_gates_is_not_assessed_for_every_gate_line,
##         test_null_query_is_not_assessed_and_refuses_the_course,
##         test_null_settings_is_not_assessed_for_settings_and_sectors,
##         test_no_main_route_or_no_respawn_is_not_assessed_for_respawn_default,
##         test_no_group_zero_gate_is_not_assessed_for_key_coverage
##   AC 4  Boundary
##         test_builder_version_is_a_const_int, test_course_builder_scripts_are_tool_scripts;
##         the grep rule "no TrackImportLimits or src/pipeline/ reference under src/core/course/" in
##         tools/core_greps.sh, proved by the greps_course_pipeline_* cases of tools/native_negative_checks.sh.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")
const CourseBuilderScript = preload("res://src/core/course/course_builder.gd")

const PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL
## Lift boundary case (exact numbers are the point): a gate tilted so its up is (0, 0.6, 0.8).
const LIFT_ORIGIN: Vector3 = Vector3(2.0, 1.0, -5.0)
const LIFT_HEIGHT: float = 4.0
const LIFT_UP: Vector3 = Vector3(0.0, 0.6, 0.8)
const LIFT_CENTRE: Vector3 = Vector3(2.0, 2.2, -3.4)

var _query: CollisionQuery = null
var _settings: CourseBuildSettings = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_query = CollisionQuery.create(CollisionFixtures.quadrant_ground([0, 0, 0, 0]).pack_native())
	_settings = CourseBuildSettings.new()


func after_test() -> void:
	if _query != null:
		_query.dispose()
	_query = null


# --- helpers ------------------------------------------------------------------------------------

func _build(a: CourseAuthoring) -> CourseBuildResult:
	return CourseBuilder.new().build(a, _query, _settings)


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


func test_default_respawn_is_the_nearest_respawn_behind_the_gate() -> void:
	var result: CourseBuildResult = _build(BF.shortcut())
	assert_bool(result.ok()).is_true()
	var course: CourseData = result.course
	assert_array(_ints(course.gate_respawn)).is_equal(BF.SHORTCUT_GATE_RESPAWN)
	# respawn_pose is sorted by kk_index (10, 20, 30, 40 at vertices 0, 8, 16, 24).
	assert_bool(course.respawn_pose[1] == BF.vertex_pose(BF.R_MAIN, 8)).is_true()
	_expect(result, CourseBuilder.CHECK_RESPAWN_DEFAULT, PASS, "8 gate(s)")


func test_gate_s_is_zero_at_the_line_and_grows_along_main() -> void:
	var course: CourseData = _build(BF.shortcut()).course
	var chord: float = BF.vertex_point(BF.R_MAIN, 0).distance_to(BF.vertex_point(BF.R_MAIN, 1))
	assert_float(course.lap_length).is_equal_approx(chord * BF.MAIN_POINTS, 1e-3)
	assert_float(course.gate_s[0]).is_equal(0.0)
	for k in range(1, BF.MAIN_GATES):
		assert_float(course.gate_s[k]).is_equal_approx(chord * k * (BF.MAIN_POINTS / float(BF.MAIN_GATES)), 1e-3)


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
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, PASS, "[2, 4, 6]")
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


func test_key_coverage_fails_on_a_link_cycle_that_never_reaches_the_line() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 10).next = PackedInt32Array([8])
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_KEY_COVERAGE, FAIL, "never reaches group 0")


# --- AC 3: check lines --------------------------------------------------------------------------

func test_every_line_is_emitted_once_in_check_order() -> void:
	for result in [_build(BF.shortcut()), CourseBuilder.new().build(null, null, null)]:
		var ids: Array[StringName] = []
		for line in result.lines:
			ids.append(line.check_id)
		assert_array(ids).is_equal(CourseBuilder.CHECK_ORDER)
	var legal: CourseBuildResult = _build(BF.shortcut())
	for line in legal.lines:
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


func test_gate_fields_fails_on_a_null_gate_and_the_rest_is_not_assessed() -> void:
	var a: CourseAuthoring = BF.shortcut()
	a.gates.insert(2, null)
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_FIELDS, FAIL, "null")
	for id in _gate_lines().slice(1):
		_expect(result, id, NA, "gate_fields failed")


func test_next_links_fails_on_an_unknown_self_or_repeated_next() -> void:
	for c in [[[99], "next 99 is not a gate"], [[3], "next links to itself"], [[4, 4], "next 4 is listed twice"]]:
		var a: CourseAuthoring = BF.shortcut()
		BF.gate(a, 3).next = PackedInt32Array(c[0])
		var result: CourseBuildResult = _build(a)
		_expect(result, CourseBuilder.CHECK_NEXT_LINKS, FAIL, c[1])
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


func test_group_order_fails_when_a_link_goes_down_a_group() -> void:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 5).group = 1
	_expect(_build(a), CourseBuilder.CHECK_GROUP_ORDER, FAIL, "link 4 > 5 goes from group 4 down to group 1")


func test_gate_sectors_fails_on_a_reversed_gate() -> void:
	var a: CourseAuthoring = BF.shortcut()
	var g: CourseAuthoring.Gate = BF.gate(a, 3)
	g.pose = Transform3D(g.pose.basis.rotated(Vector3.UP, PI), g.pose.origin)
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_GATE_SECTORS, FAIL, "sector 2 > 3")
	assert_str(result.line(CourseBuilder.CHECK_GATE_SECTORS).message).contains("sector 3 > 4")


func test_respawn_default_fails_when_no_respawn_is_behind_a_gate() -> void:
	var a: CourseAuthoring = BF.shortcut()
	a.respawns.remove_at(BF.RESPAWN_INDICES.find(10))  # the respawn on the line
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_RESPAWN_DEFAULT, FAIL, "gate 0 (s 0.000 m): no respawn has s <= the gate's s")
	assert_str(result.line(CourseBuilder.CHECK_RESPAWN_DEFAULT).message).contains("gate 1 ")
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
		assert_bool(script.is_tool()).override_failure_message(path).is_true()
