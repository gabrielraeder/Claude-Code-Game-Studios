extends GdUnitTestSuite
## Core-rebuild story 069 AC8: CourseBuilder's fork-lane derivation and its `lane_key_separation` FAIL and
## `fork_lanes` WARN checks (ADR-0004 v3.5 section 4 "Lanes", section 13, section 14 `lane_key_margin_m`).
## The expected tables come from the shared fixture tests/unit/course/fork_lane_fixtures.gd (story 034's native
## CourseRuntime.fork_lanes() asserts the same tables). Courses come from course_builder_fixtures.gd; the ground
## and CollisionQuery are built in code. No file I/O, no randomness.
##
## Story acceptance criteria -> tests:
##   AC8 Lane key separation
##     derivation: test_fork_lanes_matches_the_nested_fixture, test_fork_lanes_merges_at_a_line_gate_every_path_reaches,
##                 test_fork_lanes_gives_no_merge_and_no_lanes_when_the_roads_end_at_two_line_gates,
##                 test_fork_lanes_of_the_built_shortcut_is_its_two_lanes
##     FAIL:       test_branch_key_gate_inside_the_main_corridor_fails_lane_key_separation
##     PASS:       test_shortcut_key_gates_pass_lane_key_separation, test_branch_key_gate_clear_of_the_main_corridor_passes
##     margin:     test_branch_key_gate_clear_at_a_small_margin_fails_at_the_2_m_margin,
##                 test_branch_key_gate_3_m_further_on_passes_at_the_2_m_margin
##     WARN:       test_fork_lanes_line_passes_on_the_shortcut,
##                 test_fork_ending_at_two_line_gates_warns_fork_lanes_in_a_built_course
##     settings:   test_lane_key_margin_defaults_to_2_m_and_must_be_positive

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const FL = preload("res://tests/unit/course/fork_lane_fixtures.gd")

const PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL
const WARN: CourseCheckLine.Verdict = CourseCheckLine.Verdict.WARN
## ADR-0004 v3.5 section 14 default of lane_key_margin_m (m).
const ADR_LANE_KEY_MARGIN_M: float = 2.0
## Radius (m) of the shortcut key gate (kk_index 9) put inside main's corridor: main gates span R_MAIN +/- 5 m
## (75-85 m), a 10 m gate at 72 m spans 67-77 m.
const R_KEY_OVERLAP: float = 72.0
## Radius (m) of the same gate clear of main's corridor: 59-69 m, 6 m inside main's inner edge.
const R_KEY_CLEAR: float = 64.0
## The margin fixture: the branch key gate (kk_index 9) stands PAST_MERGE_M (m) past the merge gate 6 (vertex 24),
## facing as gate 6 does, across main's road: past the plane of gate 6 it is outside the span of lane 0's last sector
## (5 > 6), so it is clear at SMALL_MARGIN_M; moved back the 2.0 m margin it lies inside that sector. FURTHER_M is the
## same gate 3 m further on, clear at 2.0 m.
const PAST_MERGE_M: float = 1.0
const FURTHER_M: float = PAST_MERGE_M + 3.0
## A positive margin under PAST_MERGE_M (validate() refuses 0, so "margin 0" is read as this small one).
const SMALL_MARGIN_M: float = 0.5
## The shortcut's fork / merge / lanes by gate position (kk_index 0-10, index step 1): fork main gate 2 (links 3 and
## branch gate 8), merge main gate 6.
const SHORTCUT_TABLE: Array = [
	{"fork": 2, "merge": 6, "lanes": [[Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0), Vector2i(5, 0)],
			[Vector2i(2, 1), Vector2i(8, 0), Vector2i(9, 0), Vector2i(10, 0)]]},
]

var _settings: CourseBuildSettings = null
var _queries: Array[CollisionQuery] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_settings = CourseBuildSettings.new()


func after_test() -> void:
	for q in _queries:
		if q != null:
			q.dispose()
	_queries.clear()


func _build(a: CourseAuthoring) -> CourseBuildResult:
	var q: CollisionQuery = CollisionQuery.create(BF.ground().pack_native())
	_queries.append(q)
	return CourseBuilder.new().build(a, q, _settings, BF.context())


func _expect(result: CourseBuildResult, id: StringName, v: CourseCheckLine.Verdict, contains: String) -> void:
	var line: CourseCheckLine = result.line(id)
	assert_object(line).override_failure_message("no line %s" % id).is_not_null()
	if line == null:
		return
	assert_int(line.verdict).override_failure_message("%s: %s" % [id, line.text()]).is_equal(v)
	assert_str(line.message).contains(contains)


## The shortcut with its key gate (kk_index 9, vertex 16) moved to [param radius].
func _shortcut_key_at(radius: float) -> CourseAuthoring:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, BF.SHORT_KEY_INDEX).pose = BF.vertex_pose(radius, BF.SHORT_VERTICES[1])
	return a


## The shortcut with its key gate (kk_index 9) [param along] m past the merge gate 6 along gate 6's forward.
func _shortcut_key_past_merge(along: float) -> CourseAuthoring:
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, BF.SHORT_KEY_INDEX).pose = BF.vertex_pose(BF.R_MAIN, BF.SHORT_MERGE_VERTEX).translated_local(Vector3(0.0, 0.0, -along))
	return a


func _graph(case: Dictionary) -> Array:
	return FL.as_plain(CourseBuilder.fork_lanes(case["next"], case["group"]))


# --- derivation ---------------------------------------------------------------------------------------------

func test_fork_lanes_matches_the_nested_fixture() -> void:
	assert_array(_graph(FL.NESTED)).is_equal(FL.as_plain(FL.NESTED["forks"]))


func test_fork_lanes_merges_at_a_line_gate_every_path_reaches() -> void:
	assert_array(_graph(FL.MERGE_AT_LINE)).is_equal(FL.as_plain(FL.MERGE_AT_LINE["forks"]))


func test_fork_lanes_gives_no_merge_and_no_lanes_when_the_roads_end_at_two_line_gates() -> void:
	assert_array(_graph(FL.NO_MERGE)).is_equal(FL.as_plain(FL.NO_MERGE["forks"]))


func test_fork_lanes_of_the_built_shortcut_is_its_two_lanes() -> void:
	var a: CourseAuthoring = BF.shortcut()
	# kk_index equals the sorted position here (index step 1, shortcut gates 8-10).
	var next: Array = []
	var group: Array = []
	for i in a.gates.size():
		next.append([])
		group.append(0)
	for g in a.gates:
		group[g.index] = g.group
		# No kk_next: the next gate in kk_index order (main gate 7 and branch gate 10 name theirs).
		next[g.index] = Array(g.next) if not g.next.is_empty() else [g.index + 1]
	assert_array(FL.as_plain(CourseBuilder.fork_lanes(next, group))).is_equal(FL.as_plain(SHORTCUT_TABLE))


# --- lane_key_separation -------------------------------------------------------------------------------------

func test_shortcut_key_gates_pass_lane_key_separation() -> void:
	# Two key gates on lanes: main gate 4 (lane 0) and branch gate 9 (lane 1); the fork gate 2 is on both lanes.
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_LANE_KEY_SEPARATION, PASS,
			"2 key gate(s) on fork lanes clear of the other lanes 2.000 m before the gate")


func test_branch_key_gate_inside_the_main_corridor_fails_lane_key_separation() -> void:
	_expect(_build(_shortcut_key_at(R_KEY_OVERLAP)), CourseBuilder.CHECK_LANE_KEY_SEPARATION, FAIL,
			"key gate 9 on lane 1 of fork 2, moved back 2.000 m, overlaps sector ")


func test_branch_key_gate_clear_of_the_main_corridor_passes() -> void:
	_expect(_build(_shortcut_key_at(R_KEY_CLEAR)), CourseBuilder.CHECK_LANE_KEY_SEPARATION, PASS, "2 key gate(s)")


func test_branch_key_gate_clear_at_a_small_margin_fails_at_the_2_m_margin() -> void:
	# Arrange
	var a: CourseAuthoring = _shortcut_key_past_merge(PAST_MERGE_M)
	_settings.lane_key_margin_m = SMALL_MARGIN_M
	# Act
	var small: CourseBuildResult = _build(a)
	_settings.lane_key_margin_m = ADR_LANE_KEY_MARGIN_M
	var adr: CourseBuildResult = _build(a)
	# Assert: the margin alone decides it.
	_expect(small, CourseBuilder.CHECK_LANE_KEY_SEPARATION, PASS, "2 key gate(s) on fork lanes clear of the other lanes 0.500 m")
	_expect(adr, CourseBuilder.CHECK_LANE_KEY_SEPARATION, FAIL,
			"key gate 9 on lane 1 of fork 2, moved back 2.000 m, overlaps sector 5 > 6 of lane 0 at ")


func test_branch_key_gate_3_m_further_on_passes_at_the_2_m_margin() -> void:
	_expect(_build(_shortcut_key_past_merge(FURTHER_M)), CourseBuilder.CHECK_LANE_KEY_SEPARATION, PASS,
			"2 key gate(s) on fork lanes clear of the other lanes 2.000 m before the gate")


# --- fork_lanes ------------------------------------------------------------------------------------------------

func test_fork_lanes_line_passes_on_the_shortcut() -> void:
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FORK_LANES, PASS, "1 fork(s), each with a merge")


func test_fork_ending_at_two_line_gates_warns_fork_lanes_in_a_built_course() -> void:
	# Arrange: gate 7 links to the line gate 0 and the second line gate (both group 0): no merge before group 0.
	var a: CourseAuthoring = BF.two_line_gates()
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert: a WARN, not a FAIL (the course still builds).
	_expect(result, CourseBuilder.CHECK_FORK_LANES, WARN, "fork at gate 7 has no merge before group 0: no lanes")
	assert_bool(result.ok()).override_failure_message(result.line(CourseBuilder.CHECK_FORK_LANES).text()).is_true()


# --- settings ----------------------------------------------------------------------------------------------------

func test_lane_key_margin_defaults_to_2_m_and_must_be_positive() -> void:
	assert_float(CourseBuildSettings.new().lane_key_margin_m).is_equal(ADR_LANE_KEY_MARGIN_M)
	var shipped: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	assert_float(shipped.lane_key_margin_m).is_equal(ADR_LANE_KEY_MARGIN_M)
	_settings.lane_key_margin_m = 0.0
	assert_str("\n".join(_settings.validate())).contains("CourseBuildSettings.lane_key_margin_m is 0")
