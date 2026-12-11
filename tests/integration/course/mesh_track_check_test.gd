extends GdUnitTestSuite
## Core-rebuild story 035: the mesh track_check (tools/track_check_mesh.gd; ADR-0004 section 13, ADR-0003 section 5
## step-up rule, Course Data AC4 and AC5).
##
## AC -> tests:
##   AC1 Checks: test_fixture_track_passes_with_builder_and_mesh_lines, test_step_up_rise_over_probe_lift_fails_and_names_the_sample,
##       test_step_up_of_exactly_probe_lift_passes, test_step_up_limit_is_the_smallest_vehicle_probe_lift,
##       test_step_up_road_verdict_is_the_config_key, test_slope_is_not_assessed_without_a_slope_field,
##       test_slope_field_in_data_is_picked_up_and_checked, test_slope_is_measured_against_the_route_up,
##       test_steep_kerb_no_taller_than_probe_lift_passes_slope, test_steep_face_taller_than_probe_lift_fails_slope
##       (story 069 D10: ADR-0003 section 5's height test),
##       test_load_check_fails_on_gate_0_out_of_group_0, test_span_next_and_hint_arrays_fail_on_inconsistent_tables,
##       test_route_tables_fail_on_a_short_table, test_mover_hits_and_off_road_lanes_are_not_ground_samples,
##       test_parse_args_refuses_bad_values_and_unknown_flags (the process exit codes: mesh_track_check_cli_test.gd)
##   AC2 Proposal lines: test_key_groups_warns_below_three_and_passes_at_three,
##       test_main_gate_gap_warns_over_25_m, test_main_gate_gap_of_exactly_25_m_passes, test_main_gate_turn_warns_over_45_deg,
##       test_main_gate_turn_at_the_limit_passes_and_just_over_warns, test_main_gate_chain_follows_main_at_a_fork,
##       test_main_gate_chain_moves_forward_and_warns_when_short
##   AC3 Both tracks and broken copies: test_fixture_removed_gate_copy_fails, test_fixture_stripped_gate_copy_passes_the_builder,
##       test_fixture_ledge_copy_fails_step_up_and_a_low_ledge_passes,
##       test_castle_passes_every_builder_line_and_fails_only_the_drop_face_slope_in_fresh_retained_output,
##       test_dungeon_fails_only_lane_key_separation_at_the_story_061_gates_in_fresh_retained_output
##       (story 069 AC10 re-run: Castle's mesh.slope FAIL and Dungeon's lane_key_separation FAIL are pinned tripwires),
##       test_real_track_broken_copies_fail_on_the_named_line_in_fresh_retained_outputs
##   AC4 Regression: test_regression_sh_runs_the_mesh_track_check_per_track_and_gates_builder_lines
## Real-track runs: the collision bake takes about 100 s per track, past the per-test timeout, so (story 026 and 034
## precedent) the tool runs outside gdUnit inside the Godot lock and this suite reads its retained outputs. Each
## retained output carries the tool's "# stamp" line; the suite recomputes it and fails "stale evidence" when a source
## changed since the run of record (the input JSON, absent on a fresh clone, is reported, not asserted). The live
## real-track check is tools/regression.sh's track_check_mesh line, which runs the tool on both tracks.

const Check = preload("res://tools/track_check_mesh.gd")
const Bake = preload("res://tools/legacy_test_bake.gd")
## The shared stadium fixture (extractor JSON: two 130 m straights, a branch, 3 checkpoints).
const Docs = preload("res://tests/integration/course/course_fixture_docs.gd")
## Story 066 guard: refuses a stale dogworks_core DLL.
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## Retained tool outputs of the run of record (see the evidence README).
const TOOL_DIR: String = "res://production/qa/evidence/core-rebuild-story-035/tool"
const REGRESSION_SH: String = "res://tools/regression.sh"
const TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
## PASS builder lines of each real track's run of record (story 069 AC10 re-run): Castle every CourseBuilder.CHECK_ORDER
## line; Dungeon every line but lane_key_separation (story 034 D6, Dungeon's key gates go to story 061).
const BUILDER_PASS_LINES: Dictionary = {"castle_circuit": 27, "dungeon_depths": 26}
## Story 069 AC10 measurement on the frozen Castle generator bake: its one FAIL, the 9.620 m drop face at main sample
## 767 (story 069 D10/D11: the import puts this face in walls_standard_wide, so the package passes; the generator bake
## of the legacy JSON keeps it as ground). A changed FAIL list turns this red: re-run tool/ and AC10.
const CASTLE_SLOPE_FAIL: String = "FAIL mesh.slope route main sample 767 lateral -9.0 m: ground 85.0 deg steep, the steep run 9.620 m tall"
## Story-061 tripwire (as generator_course_equivalence_test.gd, story 034 D6): Dungeon's only FAIL is
## lane_key_separation at these [fork, key gate] pairs. When story 061 changes the course or the check this goes red.
const DUNGEON_LANE_KEY_FAILS: Array = [[36, 38], [36, 188], [36, 204], [144, 175], [144, 260]]
## The standing proposal WARN of each real track (the grid stretch between the last main gate and gate 0).
const STANDING_GAP: Dictionary = {"castle_circuit": "gates 202 -> 0 47.5 m apart", "dungeon_depths": "gates 187 -> 0 51.5 m apart"}
## The real-track broken copies: retained file, the exact FAIL line start and RESULT line start of the run of record.
const BROKEN_COPIES: Array = [
	["castle_circuit_remove_gate", "\nFAIL builder.next_links gate 1: next 2 is not a gate\n", "RESULT FAIL: track_check_mesh castle_circuit (copy: gate 2 removed),"],
	["castle_circuit_ledge", "\nFAIL mesh.step_up route main sample 11 lateral +0.0 m", "RESULT FAIL: track_check_mesh castle_circuit (copy: ledge main:10:0.6),"],
]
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
## Story 069 D10 risers (RiserGround): face angle (deg, over the 26.5 deg limit), a kerb under probe_lift and a face
## over it (m), and how far before sample STEP_X + 0.5 the face starts (m), so that sample's cast lands on the face.
const RISER_DEG: float = 60.0
const KERB_HEIGHT: float = 0.3
const FACE_HEIGHT: float = 1.0
const RISER_LEAD: float = 0.05
## A span on the straight route (along m).
const SPAN_FROM: float = 5.0
const SPAN_TO: float = 10.0
## Synthetic ring for the gate-chain lines: gate half extents (m).
const GATE_HALF: Vector2 = Vector2(4.0, 1.0)
## Proposal thresholds the synthetic cases are built around (the tool reads them from tools/track_check_mesh.json).
const CONFIG: Dictionary = {"min_key_groups": 3, "max_main_gate_gap_m": 25.0, "max_main_gate_turn_deg": 45.0}
## Turns (deg) just under and just over the 45 deg proposal limit, and the route-up tilt (deg) of the slope test.
const TURN_UNDER: float = 44.9
const TURN_OVER: float = 45.1
const ROUTE_TILT: float = 40.0

var _surfaces: SurfaceSet
var _walls: WallAttrSet


## Flat ground at [member low] before x = [member step_x] and [member high] from it; normal tilted [member tilt_deg]
## about z (the ground is then the plane of that normal through (0, low or high, 0), hit where the cast meets it);
## [member mover_from_x]: hits at or past it report collider 1 (a mover).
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

	func cast_ground(_cursor: Object, from: Vector3, dir: Vector3, _max_dist: float, _t: float, hit: Object) -> bool:
		casts += 1
		var n: Vector3 = Vector3.UP.rotated(Vector3.BACK, deg_to_rad(tilt_deg))
		var base: float = low if from.x < step_x else high
		var along: float = (Vector3(0.0, base, 0.0) - from).dot(n) / dir.dot(n)
		var p: Vector3 = from + dir * along
		hit.set_point(p)
		hit.set_normal(n)
		hit.set_collider_id(1 if p.x >= mover_from_x else 0)
		return true


## Story 069 D10: flat ground at y 0 before x = [member x0], a face rising [member angle_deg] deg in +x to
## [member height] at x1 = x0 + height / tan(angle), flat at [member height] past x1. Casts are straight down.
class RiserGround extends RefCounted:
	var x0: float = 0.0
	var height: float = 0.0
	var angle_deg: float = 0.0

	func _init(at_x: float, h: float, deg: float) -> void:
		x0 = at_x
		height = h
		angle_deg = deg

	func cast_ground(_cursor: Object, from: Vector3, _dir: Vector3, _max_dist: float, _t: float, hit: Object) -> bool:
		var x1: float = x0 + height / tan(deg_to_rad(angle_deg))
		var y: float = 0.0
		var n: Vector3 = Vector3.UP
		if from.x >= x1:
			y = height
		elif from.x >= x0:
			y = (from.x - x0) * tan(deg_to_rad(angle_deg))
			n = Vector3.UP.rotated(Vector3.BACK, deg_to_rad(angle_deg))
		hit.set_point(Vector3(from.x, y, from.z))
		hit.set_normal(n)
		hit.set_collider_id(0)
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
	return Check.check_doc(Docs.fixture_doc(), "", _surfaces, _walls, breaks)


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
	# ADR-0003 v5 section 5 (story 069): TrackImportLimits.ground_max_slope_deg exists, so mesh.slope is checked; the
	# fixture road is flat.
	assert_str(str(report.verdicts.get(String(Check.CHECK_SLOPE)))).override_failure_message(text).is_equal("PASS")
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


func test_step_up_of_exactly_probe_lift_passes() -> void:
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), StepGround.new(STEP_X, 0.0, PROBE_LIFT), _limits(PROBE_LIFT), _settings())
	assert_str(_verdict(lines, Check.CHECK_STEP_UP)).override_failure_message(_line(lines, Check.CHECK_STEP_UP).message).is_equal("PASS")
	assert_str(_line(lines, Check.CHECK_STEP_UP).message).contains("rise at most 0.500 m")
	assert_str(_verdict(lines, Check.CHECK_STEP_UP_ROAD)).is_equal("PASS")


func test_step_up_road_verdict_is_the_config_key() -> void:
	var c: CourseData = _straight_course()
	for v: String in ["WARN", "FAIL"]:
		var cfg: Dictionary = CONFIG.duplicate()
		cfg[Check.ROAD_VERDICT_KEY] = v
		var lines: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LEDGE), Check.Limits.from_data([FakeVehicle.new()], cfg), _settings())
		assert_str(_verdict(lines, Check.CHECK_STEP_UP_ROAD)).is_equal(v)
		# The verdict comes from the key, not from the refusal of an unknown value.
		assert_str(_line(lines, Check.CHECK_STEP_UP_ROAD).message).contains("off-line road sample steps rise over max_step_up")
	var absent: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, LEDGE), Check.Limits.from_data([FakeVehicle.new()], CONFIG), _settings())
	assert_str(_verdict(absent, Check.CHECK_STEP_UP_ROAD)).is_equal("WARN")
	var bad: Dictionary = CONFIG.duplicate()
	bad[Check.ROAD_VERDICT_KEY] = "MAYBE"
	var refused: Array[CourseCheckLine] = Check.check_ground(c, StepGround.new(STEP_X, 0.0, 0.0), Check.Limits.from_data([FakeVehicle.new()], bad), _settings())
	assert_str(_verdict(refused, Check.CHECK_STEP_UP_ROAD)).is_equal("FAIL")
	assert_str(_line(refused, Check.CHECK_STEP_UP_ROAD).message).contains("'MAYBE'")
	# The shipped config keeps the frozen tracks' WARN.
	assert_str(str(Bake.load_doc(Check.CONFIG_PATH).get(Check.ROAD_VERDICT_KEY))).is_equal("WARN")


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
	# Arrange: limits read from an object with no SLOPE_FIELD (the shipped TrackImportLimits has the field since
	# ADR-0003 v5 section 5, story 069, so it is checked by test_shipped_slope_field_is_picked_up_from_the_core_limits).
	var limits: Check.Limits = Check.Limits.from_data(Check.load_vehicles(), CONFIG, RefCounted.new())
	assert_bool(is_nan(limits.slope_limit_deg)).is_true()
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), StepGround.new(STEP_X, 0.0, 0.0), limits, _settings())
	assert_str(_verdict(lines, Check.CHECK_SLOPE)).is_equal("NOT_ASSESSED")
	assert_str(_line(lines, Check.CHECK_SLOPE).message).contains("no slope limit in data/ADR")


func test_shipped_slope_field_is_picked_up_from_the_core_limits() -> void:
	# Arrange
	var shipped: TrackImportLimits = load(TrackImportLimits.CORE_PATH)
	# Act
	var limits: Check.Limits = Check.Limits.from_data(Check.load_vehicles(), CONFIG, shipped)
	# Assert: ADR-0003 v5 section 5 gives the value; mesh.slope runs on it (story 069).
	assert_float(limits.slope_limit_deg).is_equal(shipped.ground_max_slope_deg)
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), StepGround.new(STEP_X, 0.0, 0.0), limits, _settings())
	assert_str(_verdict(lines, Check.CHECK_SLOPE)).is_equal("PASS")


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


func test_slope_is_measured_against_the_route_up() -> void:
	# Arrange: a route whose up leans ROUTE_TILT deg; ground tilted the same way is level for it, world-flat ground is not.
	var c: CourseData = _straight_course()
	for i in STRAIGHT_SAMPLES:
		c.main_route().up[i] = Vector3.UP.rotated(Vector3.BACK, deg_to_rad(ROUTE_TILT))
	var limits: Check.Limits = Check.Limits.from_data([FakeVehicle.new()], CONFIG, FakeImportLimits.new())
	var banked: StepGround = StepGround.new(STEP_X, 0.0, 0.0)
	banked.tilt_deg = ROUTE_TILT
	# Act / assert
	assert_str(_verdict(Check.check_ground(c, banked, limits, _settings()), Check.CHECK_SLOPE)).is_equal("PASS")
	assert_str(_verdict(Check.check_ground(c, StepGround.new(STEP_X, 0.0, 0.0), limits, _settings()), Check.CHECK_SLOPE)).is_equal("FAIL")


func test_steep_kerb_no_taller_than_probe_lift_passes_slope() -> void:
	# Arrange: a 60 deg riser KERB_HEIGHT tall (under probe_lift) across the road; sample STEP_X + 0.5 lands on it.
	var limits: Check.Limits = Check.Limits.from_data([FakeVehicle.new()], CONFIG, FakeImportLimits.new())
	var kerb: RiserGround = RiserGround.new(STEP_X + 0.5 - RISER_LEAD, KERB_HEIGHT, RISER_DEG)
	# Act
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), kerb, limits, _settings())
	# Assert: ADR-0003 section 5 (D10): a steep riser no taller than probe_lift is a kerb and stays ground.
	assert_float(RISER_DEG).is_greater(FakeImportLimits.new().ground_max_slope_deg)
	assert_float(KERB_HEIGHT).is_less(FakeVehicle.new().probe_lift)
	assert_str(_verdict(lines, Check.CHECK_SLOPE)).override_failure_message(_line(lines, Check.CHECK_SLOPE).message).is_equal("PASS")
	assert_str(_line(lines, Check.CHECK_SLOPE).message).contains("60.0 deg steep")
	assert_str(_line(lines, Check.CHECK_SLOPE).message).contains("kerbs, tallest %.3f m" % KERB_HEIGHT)


func test_steep_face_taller_than_probe_lift_fails_slope() -> void:
	# Arrange: the same 60 deg riser FACE_HEIGHT tall (over probe_lift).
	var limits: Check.Limits = Check.Limits.from_data([FakeVehicle.new()], CONFIG, FakeImportLimits.new())
	var face: RiserGround = RiserGround.new(STEP_X + 0.5 - RISER_LEAD, FACE_HEIGHT, RISER_DEG)
	# Act
	var lines: Array[CourseCheckLine] = Check.check_ground(_straight_course(), face, limits, _settings())
	# Assert: FAIL names the sample, the angle and the measured run height.
	assert_float(FACE_HEIGHT).is_greater(FakeVehicle.new().probe_lift)
	assert_str(_verdict(lines, Check.CHECK_SLOPE)).is_equal("FAIL")
	assert_str(_line(lines, Check.CHECK_SLOPE).message).contains("route main sample 11 lateral +0.0 m: ground 60.0 deg steep, the steep run %.3f m tall" % FACE_HEIGHT)


func test_parse_args_refuses_bad_values_and_unknown_flags() -> void:
	var ok: Dictionary = Check.parse_args(PackedStringArray(["--track=t", "--in=user://x", "--remove-gate=2", "--ledge=main:10:0.6:3"]))
	assert_str(String(ok["problem"])).is_empty()
	assert_int(int(ok["breaks"]["remove_gate"])).is_equal(2)
	assert_bool(bool(ok["breaks"]["stripped"])).is_false()
	assert_str(String(ok["breaks"]["ledge"])).is_equal("main:10:0.6:3")
	assert_str(String(ok["in_dir"])).is_equal("user://x")
	assert_bool(bool(Check.parse_args(PackedStringArray(["--track=t", "--remove-gate-stripped=2"]))["breaks"]["stripped"])).is_true()
	for bad: Array in [["--track=t", "--remove-gate=abc"], ["--track=t", "--legde=x"], ["--track=t", "--ledge=main:x:0.6"],
			["--track=t", "--ledge=main:10"], ["--remove-gate=2"], ["--track=t", "--verbose"]]:
		assert_str(String(Check.parse_args(PackedStringArray(bad))["problem"])).override_failure_message(str(bad)).is_not_empty()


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
	var doc: Dictionary = Docs.fixture_doc()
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


func test_main_gate_gap_of_exactly_25_m_passes() -> void:
	# Radius 40 m (lap 251.3 m): gates every 25.0 m to 225, then 240 (15 m) and back to 0 (11.3 m); turns 35.8 deg.
	var s_list: Array[float] = []
	for k in 10:
		s_list.append(25.0 * k)
	s_list.append(240.0)
	var lines: Array[CourseCheckLine] = Check.check_main_gates(_ring_course(40.0, s_list, PackedInt32Array([2, 4, 6])), Check.Limits.from_data([], CONFIG))
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_GAP)).override_failure_message(_line(lines, Check.CHECK_MAIN_GATE_GAP).message).is_equal("PASS")
	assert_str(_line(lines, Check.CHECK_MAIN_GATE_GAP).message).contains("at most 25.0 m apart")


## Gates on a ring of [param radius] every [param deg] degrees of turn, while short of the lap's end.
func _even_s(radius: float, deg: float) -> Array[float]:
	var out: Array[float] = []
	var s: float = 0.0
	while s < TAU * radius - 0.1:
		out.append(s)
		s += radius * deg_to_rad(deg)
	return out


func test_main_gate_turn_at_the_limit_passes_and_just_over_warns() -> void:
	var limits: Check.Limits = Check.Limits.from_data([], CONFIG)
	var under: CourseData = _ring_course(20.0, _even_s(20.0, TURN_UNDER), PackedInt32Array([2, 4, 6]))
	var over: CourseData = _ring_course(20.0, _even_s(20.0, TURN_OVER), PackedInt32Array([2, 4, 6]))
	var u: Array[CourseCheckLine] = Check.check_main_gates(under, limits)
	assert_str(_verdict(u, Check.CHECK_MAIN_GATE_TURN)).override_failure_message(_line(u, Check.CHECK_MAIN_GATE_TURN).message).is_equal("PASS")
	var o: Array[CourseCheckLine] = Check.check_main_gates(over, limits)
	assert_str(_verdict(o, Check.CHECK_MAIN_GATE_TURN)).is_equal("WARN")
	assert_str(_line(o, Check.CHECK_MAIN_GATE_TURN).message).contains("turn 45.1 deg")
	# At the limit: the limit set to the course's own largest turn (the tool's formula) still passes.
	var chain: PackedInt32Array = Check.main_gate_chain(under)
	var worst: float = 0.0
	for k in chain.size():
		worst = maxf(worst, Check.gate_turn_deg(under, chain[k], chain[(k + 1) % chain.size()]))
	var at: Check.Limits = Check.Limits.from_data([], CONFIG)
	at.max_main_gate_turn_deg = worst
	var a: Array[CourseCheckLine] = Check.check_main_gates(under, at)
	assert_str(_verdict(a, Check.CHECK_MAIN_GATE_TURN)).override_failure_message(_line(a, Check.CHECK_MAIN_GATE_TURN).message).is_equal("PASS")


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


func test_main_gate_chain_moves_forward_and_warns_when_short() -> void:
	# Gate 2 links back to gate 1 (as near main, a smaller lap distance) and on to gate 3: the chain goes forward.
	var c: CourseData = _ring_course(40.0, [0.0, 20.0, 40.0, 60.0] as Array[float], PackedInt32Array([2, 4, 6]))
	c.gate_next = PackedInt32Array([1, 2, 1, 3, 0])
	c.gate_next_start = PackedInt32Array([0, 1, 2, 4, 5])
	assert_array(Array(Check.main_gate_chain(c))).is_equal([0, 1, 2, 3])
	# Gate 4 stands on the main line at s 50 but no link reaches it: the gap line WARNs that it is not checked.
	c.gate_xform.append(_gate_at(40.0, 50.0, 0.0))
	c.gate_half.append(GATE_HALF)
	c.gate_s.append(50.0)
	c.gate_next.append(0)
	c.gate_next_start.append(6)
	var lines: Array[CourseCheckLine] = Check.check_main_gates(c, Check.Limits.from_data([], CONFIG))
	assert_str(_verdict(lines, Check.CHECK_MAIN_GATE_GAP)).is_equal("WARN")
	assert_str(_line(lines, Check.CHECK_MAIN_GATE_GAP).message).contains("the main gate chain has 4 gates but 5 gates stand on the main line")


# --- AC3: both tracks and broken copies --------------------------------------------------------------------------

func test_fixture_removed_gate_copy_fails() -> void:
	var report: Check.Report = _fixture_report({"remove_gate": REMOVED_GATE})
	var text: String = _text(report)
	assert_int(report.exit_code()).override_failure_message(text).is_equal(Check.EXIT_FAIL)
	assert_str(text).contains("\nFAIL builder.next_links gate 1: next %d is not a gate\n" % REMOVED_GATE)
	report.finish("removed")
	assert_str(report.lines[report.lines.size() - 1]).starts_with("RESULT FAIL")


func test_fixture_stripped_gate_copy_passes_the_builder() -> void:
	# Gate REMOVED_GATE deleted and stripped from every next list: the fixture's gates stand 5 m apart, so the rest
	# still cover the lap and every builder line passes (the copy is a valid track, not a broken one).
	var report: Check.Report = _fixture_report({"remove_gate": REMOVED_GATE, "stripped": true})
	var text: String = _text(report)
	assert_int(report.exit_code()).override_failure_message(text).is_equal(Check.EXIT_PASS)
	assert_str(text).not_contains("is not a gate")
	for id: StringName in CourseBuilder.CHECK_ORDER:
		assert_str(str(report.verdicts.get(Check.BUILDER_PREFIX + String(id), "missing"))).override_failure_message(text).is_equal("PASS")


func test_fixture_ledge_copy_fails_step_up_and_a_low_ledge_passes() -> void:
	var high: Check.Report = _fixture_report({"ledge": "main:%s:%s" % [LEDGE_ALONG, LEDGE]})
	assert_int(high.exit_code()).override_failure_message(_text(high)).is_equal(Check.EXIT_FAIL)
	assert_str(str(high.verdicts.get(String(Check.CHECK_STEP_UP)))).override_failure_message(_text(high)).is_equal("FAIL")
	var low: Check.Report = _fixture_report({"ledge": "main:%s:%s" % [LEDGE_ALONG, LOW_LEDGE]})
	assert_str(str(low.verdicts.get(String(Check.CHECK_STEP_UP)))).override_failure_message(_text(low)).is_equal("PASS")


## The "# stamp" fields of retained output [param out].
func _stamp_of(out: String) -> Dictionary:
	var fields: Dictionary = {}
	for line in out.split("\n"):
		if line.begins_with("# stamp "):
			for part in line.substr(8).split(" "):
				var kv: PackedStringArray = part.split("=")
				if kv.size() == 2:
					fields[kv[0]] = kv[1]
	return fields


## Fails "stale evidence" when retained output [param name] no longer matches its sources; the input JSON (not in git,
## absent on a fresh clone) is reported and skipped when it is not on this machine.
func _assert_fresh(name: String, out: String, track: String) -> void:
	var stamp: Dictionary = _stamp_of(out)
	var now: Dictionary = Check.stamp_fields(Bake.DEFAULT_IN.path_join("%s.json" % track))
	for key: String in Check.STAMP_KEYS:
		if key == "input" and str(now[key]) == "missing":
			print("%s: the input JSON is not on this machine; its stamp %s is not compared" % [name, stamp.get(key, "none")])
			continue
		assert_str(str(stamp.get(key, "none"))).override_failure_message(
				"stale evidence: %s: %s changed since the run of record; re-run tool/ (see the story-035 evidence README)" % [name, key]).is_equal(str(now[key]))


func _count_lines(out: String, prefix: String) -> int:
	var n: int = 0
	for line in out.split("\n"):
		if line.begins_with(prefix):
			n += 1
	return n


## Every FAIL / NOT_ASSESSED line of retained output [param out].
func _bad_lines(out: String) -> PackedStringArray:
	var bad: PackedStringArray = PackedStringArray()
	for line in out.split("\n"):
		if line.begins_with("FAIL ") or line.begins_with("NOT_ASSESSED "):
			bad.append(line)
	return bad


func test_castle_passes_every_builder_line_and_fails_only_the_drop_face_slope_in_fresh_retained_output() -> void:
	# Arrange: the generator bake of the frozen Castle (story 069 AC10 re-run, ground_max_slope_deg in data).
	var t: String = "castle_circuit"
	var codes: String = _read(TOOL_DIR.path_join("exit_codes.txt"))
	var out: String = _read(TOOL_DIR.path_join("%s.txt" % t))
	_assert_fresh(t, out, t)
	# Act
	var bad: PackedStringArray = _bad_lines(out)
	# Assert: every builder line PASS, the mesh lines of story 035 as before; the one FAIL is the 9.62 m drop face.
	assert_int(_count_lines(out, "PASS " + Check.BUILDER_PREFIX)).override_failure_message(t).is_equal(int(BUILDER_PASS_LINES[t]))
	assert_int(int(BUILDER_PASS_LINES[t])).is_equal(CourseBuilder.CHECK_ORDER.size())
	for v: String in ["WARN ", "NOT_ASSESSED ", "FAIL "]:
		assert_int(_count_lines(out, v + Check.BUILDER_PREFIX)).override_failure_message("%s: %sbuilder lines" % [t, v]).is_equal(0)
	for id: StringName in [Check.CHECK_STEP_UP, Check.CHECK_LOAD]:
		assert_bool(out.contains("\nPASS %s " % id)).override_failure_message("%s: %s not PASS" % [t, id]).is_true()
	for id: StringName in [Check.CHECK_KEY_GROUPS, Check.CHECK_MAIN_GATE_TURN, Check.CHECK_STEP_UP_ROAD]:
		assert_bool(out.contains("\nPASS %s " % id) or out.contains("\nWARN %s " % id)).override_failure_message("%s: no %s line" % [t, id]).is_true()
	assert_str(out).contains("\nWARN %s %s" % [Check.CHECK_MAIN_GATE_GAP, STANDING_GAP[t]])
	var tripwire: String = "Castle mesh.slope tripwire: the generator bake's FAIL lines changed (%s); re-run tool/ and story 069 AC10" % [bad]
	assert_int(bad.size()).override_failure_message(tripwire).is_equal(1)
	assert_str(bad[0] if bad.size() > 0 else "").override_failure_message(tripwire).starts_with(CASTLE_SLOPE_FAIL)
	assert_str(out).contains("RESULT FAIL: track_check_mesh %s," % t)
	assert_bool(codes.contains("%s 1\n" % t)).override_failure_message(codes).is_true()


func test_dungeon_fails_only_lane_key_separation_at_the_story_061_gates_in_fresh_retained_output() -> void:
	# Arrange
	var t: String = "dungeon_depths"
	var codes: String = _read(TOOL_DIR.path_join("exit_codes.txt"))
	var out: String = _read(TOOL_DIR.path_join("%s.txt" % t))
	_assert_fresh(t, out, t)
	# Act: the FAIL lines, and the [fork, key gate] pairs of the lane_key_separation line.
	var fails: PackedStringArray = PackedStringArray()
	for line in _bad_lines(out):
		if line.begins_with("FAIL "):
			fails.append(line)
	var pairs: Array = []
	var re: RegEx = RegEx.create_from_string("key gate (\\d+) on lane \\d+ of fork (\\d+)")
	for m: RegExMatch in re.search_all(out):
		pairs.append([int(m.get_string(2)), int(m.get_string(1))])
	# Assert: every other builder line PASS; the course is refused, so every mesh line is NOT_ASSESSED.
	var tripwire: String = "story-061 tripwire: Dungeon's FAIL lines changed (%s); re-run tool/ and the story 034 D6 run" % [fails]
	assert_int(fails.size()).override_failure_message(tripwire).is_equal(1)
	assert_str(fails[0] if fails.size() > 0 else "").override_failure_message(tripwire).starts_with(
			"FAIL %s%s " % [Check.BUILDER_PREFIX, CourseBuilder.CHECK_LANE_KEY_SEPARATION])
	assert_array(pairs).override_failure_message(tripwire).is_equal(DUNGEON_LANE_KEY_FAILS)
	assert_int(_count_lines(out, "PASS " + Check.BUILDER_PREFIX)).override_failure_message(t).is_equal(int(BUILDER_PASS_LINES[t]))
	assert_int(int(BUILDER_PASS_LINES[t])).is_equal(CourseBuilder.CHECK_ORDER.size() - 1)
	for id: StringName in [Check.CHECK_LOAD, Check.CHECK_STEP_UP, Check.CHECK_SLOPE]:
		assert_bool(out.contains("\nNOT_ASSESSED %s no course: " % id)).override_failure_message("%s: %s" % [t, id]).is_true()
	assert_str(out).contains("RESULT FAIL: track_check_mesh %s," % t)
	assert_bool(codes.contains("%s 1\n" % t)).override_failure_message(codes).is_true()


func test_real_track_broken_copies_fail_on_the_named_line_in_fresh_retained_outputs() -> void:
	var codes: String = _read(TOOL_DIR.path_join("exit_codes.txt"))
	for copy: Array in BROKEN_COPIES:
		var out: String = _read(TOOL_DIR.path_join("%s.txt" % copy[0]))
		_assert_fresh(copy[0], out, "castle_circuit")
		assert_str(out).override_failure_message("%s: no line %s" % [copy[0], copy[1]]).contains(copy[1])
		assert_str(out).contains(copy[2])
		assert_bool(codes.contains("%s 1\n" % copy[0])).override_failure_message(codes).is_true()
	# The stripped copy (--remove-gate-stripped=2) is retained for the record: fresh, no dangling link, a RESULT line.
	var stripped: String = _read(TOOL_DIR.path_join("castle_circuit_remove_gate_stripped.txt"))
	_assert_fresh("castle_circuit_remove_gate_stripped", stripped, "castle_circuit")
	assert_str(stripped).not_contains("is not a gate")
	assert_str(stripped).contains("RESULT ")
	assert_str(stripped).contains("(copy: gate 2 removed, stripped from every next list),")


# --- AC4: regression -------------------------------------------------------------------------------------------

func test_regression_sh_runs_the_mesh_track_check_per_track_and_gates_builder_lines() -> void:
	var sh: String = _read(REGRESSION_SH)
	assert_str(sh).contains("res://tools/track_check_mesh.gd -- --track=\"$track\"")
	assert_str(sh).contains("result \"track_check_mesh $track\"")
	assert_str(sh).contains("log=\"$OUT/track_check_mesh_$track.log\"")
	assert_str(sh).contains("track_check track_check_mesh bot_race")
	assert_str(sh).contains("builder_bad=$(grep -cE '^(WARN|NOT_ASSESSED|FAIL) builder\\.' \"$log\")")
	assert_str(sh).contains("[ \"$builder_bad\" = 0 ]")
