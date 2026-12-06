extends GdUnitTestSuite
## Core-rebuild story 035: the mesh track_check (tools/track_check_mesh.gd; ADR-0004 section 13, ADR-0003 section 5
## step-up rule, Course Data AC4 and AC5).
##
## AC -> tests:
##   AC1 Checks: test_fixture_track_passes_with_builder_and_mesh_lines, test_step_up_rise_over_probe_lift_fails_and_names_the_sample,
##       test_step_up_limit_is_the_smallest_vehicle_probe_lift, test_slope_is_not_assessed_without_a_slope_field,
##       test_slope_field_in_data_is_picked_up_and_checked, test_load_check_fails_on_gate_0_out_of_group_0,
##       test_span_next_and_hint_arrays_fail_on_inconsistent_tables, test_route_tables_fail_on_a_short_table,
##       test_mover_hits_and_off_road_lanes_are_not_ground_samples
##   AC2 Proposal lines: test_key_groups_warns_below_three_and_passes_at_three,
##       test_main_gate_gap_warns_over_25_m, test_main_gate_turn_warns_over_45_deg, test_main_gate_chain_follows_main_at_a_fork
##   AC3 Both tracks and broken copies: test_fixture_removed_gate_copy_fails, test_fixture_ledge_copy_fails_step_up_and_a_low_ledge_passes,
##       test_real_tracks_pass_and_broken_copies_fail_in_the_retained_outputs
##   AC4 Regression: test_regression_sh_has_one_mesh_track_check_line_per_track
## Real-track runs: the collision bake takes about 100 s per track, past the per-test timeout, so (story 026 and 034
## precedent) the tool runs outside gdUnit inside the Godot lock and this suite reads its retained outputs.

const Check = preload("res://tools/track_check_mesh.gd")
const Bake = preload("res://tools/legacy_test_bake.gd")
## The story-034 suite's stadium fixture (extractor JSON: two 130 m straights, a branch, 3 checkpoints).
const Stadium = preload("res://tests/integration/course/generator_course_equivalence_test.gd")
## Story 066 guard: refuses a stale dogworks_core DLL.
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## Retained tool outputs of the run of record (see the evidence README).
const TOOL_DIR: String = "res://production/qa/evidence/core-rebuild-story-035/tool"
const REGRESSION_SH: String = "res://tools/regression.sh"
const TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
## ADR-0003 probe_lift of the shipped vehicles (m), and the story's broken-copy ledge (m).
const PROBE_LIFT: float = 0.5
const LEDGE: float = 0.6
## A ledge under the step-up limit (m) and where the fixture ledges go (main route, along m: on the first straight).
const LOW_LEDGE: float = 0.4
const LEDGE_ALONG: float = 10.0
## The fixture gate the removed-gate copy drops (a main gate named by its predecessor's next link).
const REMOVED_GATE: int = 2
## Synthetic straight route: samples (1 m apart), half width (m), the x of the step.
const STRAIGHT_SAMPLES: int = 21
const STRAIGHT_HALF: float = 2.0
const STEP_X: float = 10.5
## A span on the straight route (along m).
const SPAN_FROM: float = 5.0
const SPAN_TO: float = 10.0
## Synthetic ring for the gate-chain lines: gate half extents (m).
const GATE_HALF: Vector2 = Vector2(4.0, 1.0)
## Proposal thresholds the synthetic cases are built around (the tool reads them from tools/track_check_mesh.json).
const CONFIG: Dictionary = {"min_key_groups": 3, "max_main_gate_gap_m": 25.0, "max_main_gate_turn_deg": 45.0}

var _surfaces: SurfaceSet
var _walls: WallAttrSet


## Flat ground at [member low] before x = [member step_x] and [member high] from it; normal tilted [member tilt_deg]
## about z; [member mover_from_x]: hits at or past it report collider 1 (a mover).
class StepGround extends RefCounted:
	var step_x: float = 0.0
	var low: float = 0.0
	var high: float = 0.0
	var tilt_deg: float = 0.0
	var mover_from_x: float = INF
	var casts: int = 0

	func _init(at_x: float, low_y: float, high_y: float) -> void:
		step_x = at_x
		low = low_y
		high = high_y

	func cast_ground(_cursor: Object, from: Vector3, _dir: Vector3, _max_dist: float, _t: float, hit: Object) -> bool:
		casts += 1
		hit.set_point(Vector3(from.x, low if from.x < step_x else high, from.z))
		hit.set_normal(Vector3.UP.rotated(Vector3.BACK, deg_to_rad(tilt_deg)))
		hit.set_collider_id(1 if from.x >= mover_from_x else 0)
		return true


## A vehicle stand-in with the field Limits.from_data reads.
class FakeVehicle extends RefCounted:
	var probe_lift: float = 0.5


## A TrackImportLimits stand-in that has the proposed optional slope field.
class FakeImportLimits extends RefCounted:
	var ground_max_slope_deg: float = 26.5


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)


# --- helpers --------------------------------------------------------------------------------------------------

func _settings() -> CourseBuildSettings:
	return load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings


func _limits(step: float, slope: float = NAN) -> Check.Limits:
	var l: Check.Limits = Check.Limits.from_data([], CONFIG)
	l.max_step_up = step
	l.slope_limit_deg = slope
	return l


func _line(lines: Array[CourseCheckLine], id: StringName) -> CourseCheckLine:
	for l in lines:
		if l.check_id == id:
			return l
	return null


func _verdict(lines: Array[CourseCheckLine], id: StringName) -> String:
	var l: CourseCheckLine = _line(lines, id)
	return "missing" if l == null else CourseCheckLine.Verdict.keys()[l.verdict]


## A straight main route along +x: STRAIGHT_SAMPLES samples 1 m apart, STRAIGHT_HALF each side.
func _straight_course() -> CourseData:
	var c: CourseData = CourseData.new()
	var r: CourseRoute = CourseRoute.new()
	r.id = &"main"
	r.kind = CourseRoute.KIND_MAIN
	r.spacing = 1.0
	r.length = float(STRAIGHT_SAMPLES - 1)
	for i in STRAIGHT_SAMPLES:
		r.pos.append(Vector3(float(i), 0.0, 0.0))
		r.tangent.append(Vector3.RIGHT)
		r.up.append(Vector3.UP)
		r.half_left.append(STRAIGHT_HALF)
		r.half_right.append(STRAIGHT_HALF)
	c.routes.append(r)
	return c


## A closed ring of radius [param radius] (1 m samples) with gates at [param s_list] (gate 0 first) chained in order,
## key groups [param keys].
func _ring_course(radius: float, s_list: Array[float], keys: PackedInt32Array) -> CourseData:
	var c: CourseData = CourseData.new()
	var r: CourseRoute = CourseRoute.new()
	r.id = &"main"
	r.kind = CourseRoute.KIND_MAIN
	r.closed = true
	r.spacing = 1.0
	r.length = TAU * radius
	var n: int = int(ceil(r.length))
	for i in n + 1:
		var a: float = minf(float(i), r.length) / radius
		r.pos.append(Vector3(radius * cos(a), 0.0, radius * sin(a)))
		r.tangent.append(Vector3(-sin(a), 0.0, cos(a)))
		r.up.append(Vector3.UP)
		r.half_left.append(GATE_HALF.x)
		r.half_right.append(GATE_HALF.x)
	c.routes.append(r)
	c.lap_length = r.length
	for k in s_list.size():
		c.gate_xform.append(_gate_at(radius, s_list[k], 0.0))
		c.gate_half.append(GATE_HALF)
		c.gate_s.append(s_list[k])
		c.gate_next_start.append(k)
		c.gate_next.append((k + 1) % s_list.size())
	c.gate_next_start.append(s_list.size())
	c.key_groups = keys
	return c


## A gate pose at lap distance [param s] on the ring, pushed [param out_m] outward from the line.
func _gate_at(radius: float, s: float, out_m: float) -> Transform3D:
	var a: float = s / radius
	var fwd: Vector3 = Vector3(-sin(a), 0.0, cos(a))
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var origin: Vector3 = Vector3((radius + out_m) * cos(a), GATE_HALF.y, (radius + out_m) * sin(a))
	return Transform3D(Basis(right, Vector3.UP, -fwd), origin)


func _fixture_report(breaks: Dictionary) -> Check.Report:
	return Check.check_doc(Stadium._fixture_doc(), "", _surfaces, _walls, breaks)


func _text(report: Check.Report) -> String:
	return "\n".join(report.lines)


func _read(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	return "" if f == null else f.get_as_text().replace("\r", "")


# --- AC1: checks ------------------------------------------------------------------------------------------------

func test_fixture_track_passes_with_builder_and_mesh_lines() -> void:
	var report: Check.Report = _fixture_report({})
	var text: String = _text(report)
	assert_int(report.exit_code()).override_failure_message(text).is_equal(Check.EXIT_PASS)
	assert_int(int(report.counts["FAIL"])).override_failure_message(text).is_equal(0)
	for id: StringName in CourseBuilder.CHECK_ORDER:
		assert_str(str(report.verdicts.get(Check.BUILDER_PREFIX + String(id), "missing"))).override_failure_message(text).is_equal("PASS")
	for id: StringName in [Check.CHECK_LOAD, Check.CHECK_ROUTE_TABLES, Check.CHECK_SPAN_NEXT, Check.CHECK_HINT_ARRAYS, Check.CHECK_STEP_UP,
			Check.CHECK_KEY_GROUPS]:
		assert_str(str(report.verdicts.get(String(id), "missing"))).override_failure_message(text).is_equal("PASS")
	assert_str(str(report.verdicts.get(String(Check.CHECK_SLOPE)))).is_equal("NOT_ASSESSED")
	report.finish("fixture")
	assert_str(report.lines[report.lines.size() - 1]).starts_with("RESULT PASS: fixture")


func test_step_up_rise_over_probe_lift_fails_and_names_the_sample() -> void:
	var c: CourseData = _straight_course()
	var lines: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LEDGE), _limits(PROBE_LIFT), _settings())
	assert_str(_verdict(lines, Check.CHECK_STEP_UP)).is_equal("FAIL")
	assert_str(_line(lines, Check.CHECK_STEP_UP).message).contains("route main sample 11")
	assert_str(_line(lines, Check.CHECK_STEP_UP).message).contains("rises 0.600 m")
	assert_str(_line(lines, Check.CHECK_STEP_UP).message).contains("lateral +0.0 m")
	assert_str(_verdict(lines, Check.CHECK_STEP_UP_ROAD)).is_equal("WARN")
	var low: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LOW_LEDGE), _limits(PROBE_LIFT), _settings())
	assert_str(_verdict(low, Check.CHECK_STEP_UP)).is_equal("PASS")
	assert_str(_verdict(low, Check.CHECK_STEP_UP_ROAD)).is_equal("PASS")
	# A drop is not a rise.
	var drop: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, LEDGE, 0.0), _limits(PROBE_LIFT), _settings())
	assert_str(_verdict(drop, Check.CHECK_STEP_UP)).is_equal("PASS")


func test_step_up_limit_is_the_smallest_vehicle_probe_lift() -> void:
	var tall: FakeVehicle = FakeVehicle.new()
	tall.probe_lift = LEDGE + PROBE_LIFT
	var short: FakeVehicle = FakeVehicle.new()
	short.probe_lift = PROBE_LIFT
	assert_float(Check.Limits.from_data([tall, short], CONFIG).max_step_up).is_equal(PROBE_LIFT)
	var c: CourseData = _straight_course()
	var lines: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LEDGE), Check.Limits.from_data([tall], CONFIG), _settings())
	assert_str(_verdict(lines, Check.CHECK_STEP_UP)).is_equal("PASS")
	# The shipped vehicles: probe_lift 0.5 from assets/data/core/vehicles.
	assert_float(Check.Limits.from_data(Check.load_vehicles(), CONFIG).max_step_up).is_equal(PROBE_LIFT)
	var none: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LEDGE), Check.Limits.from_data([], CONFIG), _settings())
	assert_str(_verdict(none, Check.CHECK_STEP_UP)).is_equal("NOT_ASSESSED")


func test_slope_is_not_assessed_without_a_slope_field() -> void:
	var limits: Check.Limits = Check.Limits.from_data(Check.load_vehicles(), CONFIG, load(TrackImportLimits.CORE_PATH))
	assert_bool(is_nan(limits.slope_limit_deg)).is_true()
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), StepGround.new(STEP_X, 0.0, 0.0), limits, _settings())
	assert_str(_verdict(lines, Check.CHECK_SLOPE)).is_equal("NOT_ASSESSED")
	assert_str(_line(lines, Check.CHECK_SLOPE).message).contains("no slope limit in data/ADR")


func test_slope_field_in_data_is_picked_up_and_checked() -> void:
	var v: FakeImportLimits = FakeImportLimits.new()
	var limits: Check.Limits = Check.Limits.from_data([FakeVehicle.new()], CONFIG, v)
	assert_float(limits.slope_limit_deg).is_equal(v.ground_max_slope_deg)
	var steep: StepGround = StepGround.new(STEP_X, 0.0, 0.0)
	steep.tilt_deg = v.ground_max_slope_deg + 10.0
	assert_str(_verdict(Check.check_ground(_straight_course(), steep, limits, _settings()), Check.CHECK_SLOPE)).is_equal("FAIL")
	var gentle: StepGround = StepGround.new(STEP_X, 0.0, 0.0)
	gentle.tilt_deg = v.ground_max_slope_deg - 10.0
	assert_str(_verdict(Check.check_ground(_straight_course(), gentle, limits, _settings()), Check.CHECK_SLOPE)).is_equal("PASS")


func test_mover_hits_and_off_road_lanes_are_not_ground_samples() -> void:
	# Past the step every hit is a mover: no pair crosses the step, so it passes.
	var g: StepGround = StepGround.new(STEP_X, 0.0, LEDGE)
	g.mover_from_x = STEP_X
	assert_str(_verdict(Check.check_ground(_straight_course(), g, _limits(PROBE_LIFT), _settings()), Check.CHECK_STEP_UP)).is_equal("PASS")
	# Lanes stay on the road: half_left 2 and half_right 1 at spacing 1 give lanes -2 ... +1, 4 per sample (the lane
	# range reaches +2 on the wider side, so the +2 lane must be dropped on the right).
	var narrow_right: CourseData = _straight_course()
	for i in STRAIGHT_SAMPLES:
		narrow_right.main_route().half_right[i] = STRAIGHT_HALF - 1.0
	var flat: StepGround = StepGround.new(STEP_X, 0.0, 0.0)
	Check.check_ground(narrow_right, flat, _limits(PROBE_LIFT), _settings())
	assert_int(flat.casts).is_equal(STRAIGHT_SAMPLES * (2 * int(STRAIGHT_HALF)))


func test_load_check_fails_on_gate_0_out_of_group_0() -> void:
	var report: Check.Report = _fixture_report({})
	assert_int(report.exit_code()).is_equal(Check.EXIT_PASS)
	var cb: CourseData = _fixture_course()
	assert_str(_verdict([Check.check_load(cb)] as Array[CourseCheckLine], Check.CHECK_LOAD)).is_equal("PASS")
	cb.gate_group[0] = 1
	assert_str(_verdict([Check.check_load(cb)] as Array[CourseCheckLine], Check.CHECK_LOAD)).is_equal("FAIL")
	var old: CourseData = _fixture_course()
	old.format_version = CourseData.FORMAT_VERSION + 1
	assert_str(_verdict([Check.check_load(old)] as Array[CourseCheckLine], Check.CHECK_LOAD)).is_equal("FAIL")


func test_span_next_and_hint_arrays_fail_on_inconsistent_tables() -> void:
	# The straight route with one span over along SPAN_FROM - SPAN_TO: samples up to SPAN_TO point at it, later ones at
	# span_count (none left).
	var c: CourseData = _straight_course()
	var r: CourseRoute = c.main_route()
	r.span_from = PackedFloat32Array([SPAN_FROM])
	r.span_to = PackedFloat32Array([SPAN_TO])
	for i in r.sample_count():
		r.span_next.append(0 if float(i) <= SPAN_TO else 1)
	assert_str(_verdict([Check.check_span_next(c)] as Array[CourseCheckLine], Check.CHECK_SPAN_NEXT)).is_equal("PASS")
	r.span_next[int(SPAN_TO) + 1] = 0
	assert_str(_verdict([Check.check_span_next(c)] as Array[CourseCheckLine], Check.CHECK_SPAN_NEXT)).is_equal("FAIL")
	var h: CourseData = _fixture_course()
	assert_str(_verdict([Check.check_hint_arrays(h)] as Array[CourseCheckLine], Check.CHECK_HINT_ARRAYS)).is_equal("PASS")
	h.main_route().hint_flags = PackedInt32Array([0, 0, 0])
	assert_str(_verdict([Check.check_hint_arrays(h)] as Array[CourseCheckLine], Check.CHECK_HINT_ARRAYS)).is_equal("FAIL")


func test_route_tables_fail_on_a_short_table() -> void:
	var c: CourseData = _fixture_course()
	assert_str(_verdict([Check.check_route_tables(c)] as Array[CourseCheckLine], Check.CHECK_ROUTE_TABLES)).is_equal("PASS")
	c.main_route().half_left.resize(c.main_route().sample_count() - 1)
	assert_str(_verdict([Check.check_route_tables(c)] as Array[CourseCheckLine], Check.CHECK_ROUTE_TABLES)).is_equal("FAIL")
	var d: CourseData = _fixture_course()
	d.main_route().s_main[2] = d.main_route().s_main[1] - 1.0
	assert_str(_verdict([Check.check_route_tables(d)] as Array[CourseCheckLine], Check.CHECK_ROUTE_TABLES)).is_equal("FAIL")


## The fixture's baked course (a deep copy, free to mutate); disposes its query.
func _fixture_course() -> CourseData:
	var doc: Dictionary = Stadium._fixture_doc()
	var baked: Bake.BakeResult = Bake.bake_doc(doc, _surfaces, _walls)
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	var cb: Bake.CourseBuild = Bake.build_course(doc, baked, checked.query, _surfaces)
	checked.query.dispose()
	assert_bool(cb.result.ok()).is_true()
	return cb.result.course.duplicate(true) as CourseData


# --- AC2: proposal lines ----------------------------------------------------------------------------------------

func test_key_groups_warns_below_three_and_passes_at_three() -> void:
	var limits: Check.Limits = Check.Limits.from_data([], CONFIG)
	var two: CourseData = _ring_course(40.0, [0.0, 20.0] as Array[float], PackedInt32Array([2, 4]))
	var line: CourseCheckLine = Check.check_key_groups(two, limits)
	assert_str(CourseCheckLine.Verdict.keys()[line.verdict]).is_equal("WARN")
	assert_str(line.message).contains("2 key groups besides group 0")
	var three: CourseData = _ring_course(40.0, [0.0, 20.0] as Array[float], PackedInt32Array([2, 4, 6]))
	assert_str(CourseCheckLine.Verdict.keys()[Check.check_key_groups(three, limits).verdict]).is_equal("PASS")


func test_main_gate_gap_warns_over_25_m() -> void:
	var limits: Check.Limits = Check.Limits.from_data([], CONFIG)
	# Radius 40 m: lap 251.3 m. Gates 20 m apart except one 30 m gap, the last 21.3 m from the line; turns at most 43.0 deg.
	var s_list: Array[float] = []
	var s: float = 0.0
	while s < TAU * 40.0 - 20.0:
		s_list.append(s)
		s += 30.0 if s_list.size() == 3 else 20.0
	var c: CourseData = _ring_course(40.0, s_list, PackedInt32Array([2, 4, 6]))
	var lines: Array[CourseCheckLine] = Check.check_main_gates(c, limits)
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_GAP)).override_failure_message(_line(lines, Check.CHECK_MAIN_GATE_GAP).message).is_equal("WARN")
	assert_str(_line(lines, Check.CHECK_MAIN_GATE_GAP).message).contains("gates 2 -> 3 30.0 m apart")
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_TURN)).override_failure_message(_line(lines, Check.CHECK_MAIN_GATE_TURN).message).is_equal("PASS")


func test_main_gate_turn_warns_over_45_deg() -> void:
	var limits: Check.Limits = Check.Limits.from_data([], CONFIG)
	# Radius 20 m (lap 125.7 m): 6 gates evenly spaced (20.9 m) turn 60 deg; 9 gates (14.0 m) turn 40 deg.
	var wide: Array[float] = []
	var narrow: Array[float] = []
	for k in 6:
		wide.append(TAU * 20.0 * k / 6.0)
	for k in 9:
		narrow.append(TAU * 20.0 * k / 9.0)
	var lines: Array[CourseCheckLine] = Check.check_main_gates(_ring_course(20.0, wide, PackedInt32Array([2, 4, 6])), limits)
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_TURN)).is_equal("WARN")
	assert_str(_line(lines, Check.CHECK_MAIN_GATE_TURN).message).contains("gates 0 -> 1 turn 60.0 deg")
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_GAP)).is_equal("PASS")
	var ok: Array[CourseCheckLine] = Check.check_main_gates(_ring_course(20.0, narrow, PackedInt32Array([2, 4, 6])), limits)
	assert_str(_verdict(ok, Check.CHECK_MAIN_GATE_TURN)).override_failure_message(_line(ok, Check.CHECK_MAIN_GATE_TURN).message).is_equal("PASS")


func test_main_gate_chain_follows_main_at_a_fork() -> void:
	# Gate 1 forks to gate 4 (off main, 20 m outward) and gate 2; the chain stays on main: 0 1 2 3.
	var c: CourseData = _ring_course(40.0, [0.0, 20.0, 40.0, 60.0] as Array[float], PackedInt32Array([2, 4, 6]))
	c.gate_xform.append(_gate_at(40.0, 30.0, 20.0))
	c.gate_half.append(GATE_HALF)
	c.gate_s.append(30.0)
	c.gate_next = PackedInt32Array([1, 4, 2, 3, 0, 2])
	c.gate_next_start = PackedInt32Array([0, 1, 3, 4, 5, 6])
	assert_array(Array(Check.main_gate_chain(c))).is_equal([0, 1, 2, 3])


# --- AC3: both tracks and broken copies --------------------------------------------------------------------------

func test_fixture_removed_gate_copy_fails() -> void:
	var report: Check.Report = _fixture_report({"remove_gate": REMOVED_GATE})
	var text: String = _text(report)
	assert_int(report.exit_code()).override_failure_message(text).is_equal(Check.EXIT_FAIL)
	assert_str(str(report.verdicts.get(Check.BUILDER_PREFIX + String(CourseBuilder.CHECK_NEXT_LINKS)))).override_failure_message(text).is_equal("FAIL")
	report.finish("removed")
	assert_str(report.lines[report.lines.size() - 1]).starts_with("RESULT FAIL")


func test_fixture_ledge_copy_fails_step_up_and_a_low_ledge_passes() -> void:
	var high: Check.Report = _fixture_report({"ledge": "main:%s:%s" % [LEDGE_ALONG, LEDGE]})
	assert_int(high.exit_code()).override_failure_message(_text(high)).is_equal(Check.EXIT_FAIL)
	assert_str(str(high.verdicts.get(String(Check.CHECK_STEP_UP)))).override_failure_message(_text(high)).is_equal("FAIL")
	var low: Check.Report = _fixture_report({"ledge": "main:%s:%s" % [LEDGE_ALONG, LOW_LEDGE]})
	assert_str(str(low.verdicts.get(String(Check.CHECK_STEP_UP)))).override_failure_message(_text(low)).is_equal("PASS")


func test_real_tracks_pass_and_broken_copies_fail_in_the_retained_outputs() -> void:
	var codes: String = _read(TOOL_DIR.path_join("exit_codes.txt"))
	for t in TRACKS:
		var out: String = _read(TOOL_DIR.path_join("%s.txt" % t))
		assert_str(out).override_failure_message("no retained output for %s" % t).contains("RESULT PASS: track_check_mesh %s," % t)
		assert_bool(codes.contains("%s 0\n" % t)).override_failure_message(codes).is_true()
		for id: StringName in [Check.CHECK_STEP_UP, Check.CHECK_LOAD]:
			assert_bool(out.contains("\nPASS %s " % id)).override_failure_message("%s: %s not PASS" % [t, id]).is_true()
		assert_bool(out.contains("\nNOT_ASSESSED %s no slope limit in data/ADR" % Check.CHECK_SLOPE)).is_true()
		for id: StringName in [Check.CHECK_KEY_GROUPS, Check.CHECK_MAIN_GATE_GAP, Check.CHECK_MAIN_GATE_TURN, Check.CHECK_STEP_UP_ROAD]:
			assert_bool(out.contains("\nPASS %s " % id) or out.contains("\nWARN %s " % id)).override_failure_message("%s: no %s line" % [t, id]).is_true()
	var removed: String = _read(TOOL_DIR.path_join("castle_circuit_remove_gate.txt"))
	assert_str(removed).contains("\nFAIL builder.")
	assert_str(removed).contains("RESULT FAIL")
	assert_bool(codes.contains("castle_circuit_remove_gate 1\n")).override_failure_message(codes).is_true()
	var ledge: String = _read(TOOL_DIR.path_join("castle_circuit_ledge.txt"))
	assert_str(ledge).contains("\nFAIL %s " % Check.CHECK_STEP_UP)
	assert_str(ledge).contains("RESULT FAIL")
	assert_bool(codes.contains("castle_circuit_ledge 1\n")).override_failure_message(codes).is_true()


# --- AC4: regression -------------------------------------------------------------------------------------------

func test_regression_sh_has_one_mesh_track_check_line_per_track() -> void:
	var sh: String = _read(REGRESSION_SH)
	assert_str(sh).contains("res://tools/track_check_mesh.gd -- --track=\"$track\"")
	assert_str(sh).contains("result \"track_check_mesh $track\"")
	assert_str(sh).contains("for track in castle_circuit dungeon_depths; do\n\tlog=\"$OUT/track_check_mesh_$track.log\"")
	assert_str(sh).contains("track_check track_check_mesh bot_race")
