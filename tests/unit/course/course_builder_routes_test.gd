extends GdUnitTestSuite
## Core-rebuild story 030: CourseBuilder routes, spans, respawn and grid checks (ADR-0004 sections 2, 3, 9, 10,
## 13, 14, v3.1 and v3.2; design/gdd/course-data.md AC2, AC6-AC9). Fixture courses come from
## course_builder_fixtures.gd (complete legal courses since story 030); the ground, the CollisionQuery and the
## CourseBuildContext are built in code. No file I/O except the shipped settings instance, no randomness.
## Hand-derived values say how in a comment; c is one chord of the fixture's 32-gon (15.68 m at R_MAIN 80).
##
## Story acceptance criteria -> tests:
##   AC 1  Routes and spans
##         test_main_is_sampled_every_sample_spacing_m_with_the_last_sample_at_its_length,
##         test_main_restarts_at_gate_0_so_along_equals_s,
##         test_branch_fork_merge_and_s_main_are_interpolated,
##         test_closed_cpu_route_s_main_is_unwrapped_and_non_decreasing,
##         test_pad_and_ramp_spans_come_from_surface_kinds,
##         test_pad_span_follows_the_surface_kind_not_the_id,
##         test_hazard_spans_come_from_hazard_areas,
##         test_lateral_scan_tables_edges_open_edge_and_wall_opening,
##         test_routes_fails_on_each_unusable_route, test_routes_fails_when_a_fork_is_beyond_the_tolerance,
##         test_routes_fails_on_a_fork_cycle, test_areas_fails_on_each_unusable_area,
##         test_routes_warns_when_a_cpu_route_leaves_main_road, test_gate_0_off_a_vertex_has_s_exactly_zero,
##         test_wrap_s_snaps_within_s_epsilon_of_the_lap_to_the_line
##   AC 2  Structure
##         test_structure_passes_on_the_legal_courses, test_structure_fails_on_each_rule,
##         test_structure_fails_on_an_unreachable_gate, test_structure_is_not_assessed_with_an_unknown_kk_next
##   AC 3  Respawn invariants
##         test_gate_0_default_wraps_and_passes_progress_and_line,
##         test_respawn_progress_fails_on_a_respawn_ahead_of_its_gate,
##         test_respawn_line_fails_on_a_respawn_across_the_line,
##         test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp,
##         test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume,
##         test_respawn_main_fails_on_a_branch_respawn_in_a_min_speed_run_up,
##         test_respawn_main_fails_without_a_main_fallback,
##         test_respawn_drop_fails_beyond_the_limit_on_a_drop_route, test_respawn_drop_limit_boundary,
##         test_sectors_and_fallback_are_baked, test_second_group_0_gate_may_use_a_respawn_behind_the_line,
##         test_respawn_main_allows_a_branch_respawn_past_the_speed_check,
##         test_hazard_clearance_is_inflated_by_the_kart_radius, test_footprint_reaches_the_kart_radius,
##         test_mover_clearance_margin_and_rotation, test_respawn_drop_cross_route_and_open_route,
##         test_fallback_wraps_to_the_last_main_respawn
##   AC 4  Grid invariants and watched-failing lines
##         test_grid_behind_fails_on_a_pose_past_the_line, test_grid_ground_fails_off_the_ground,
##         test_grid_behind_fails_on_each_clause_alone, test_grid_spacing_uses_the_bump_capsule,
##         test_grid_spacing_margin_boundary, test_first_corner_boundary_and_angle,
##         test_first_corner_two_links_out_and_its_boundary, test_input_context_fails_on_an_unusable_vehicle,
##         test_input_context_fails_on_each_unusable_entry, test_context_takes_the_largest_vehicle_values,
##         test_missing_inputs_are_not_assessed_never_pass, test_every_new_line_passes_on_the_legal_shortcut
##   Settings (owner decision 2026-12-04)
##         test_settings_defaults_and_the_shipped_tres_hold_the_owner_values,
##         test_settings_validate_names_each_new_field_when_unusable,
##         test_settings_first_corner_angle_range_is_open_and_margin_may_be_zero,
##         test_settings_validate_rejects_a_scan_range_under_the_spacing

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")

const PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL
## The owner's values (story 030 Implementation Notes, 2026-12-04): boundary values, the exact number is the point.
const OWNER_RESPAWN_DROP_MAX_M: float = 40.0
const OWNER_FIRST_CORNER_MIN_M: float = 60.0
const OWNER_FIRST_CORNER_ANGLE_DEG: float = 15.0
const OWNER_GRID_SPACING_MARGIN_M: float = 0.5
## first_corner_angle_deg's open range ends (degrees).
const ANGLE_LOW_END: float = 0.0
const ANGLE_HIGH_END: float = 180.0
## Lines story 030 adds.
const NEW_LINES: Array[StringName] = [
	&"input_context", &"structure", &"areas", &"routes", &"respawn_progress", &"respawn_line", &"respawn_ground",
	&"respawn_clear", &"respawn_main", &"respawn_drop", &"grid_behind", &"grid_ground", &"grid_spacing", &"first_corner",
]
## Feature patches on main: a boost pad on segment PAD_SEGMENT (vertex 12 -> 13), a trick ramp on RAMP_SEGMENT
## rising RAMP_RISE over 2 x RAMP_HALF_LEN; both lifted PATCH_LIFT above the road; half lengths and widths (m).
const PAD_SEGMENT: int = 12
const RAMP_SEGMENT: int = 20
const PATCH_LIFT: float = 0.05
const PAD_HALF_LEN: float = 2.0
const RAMP_HALF_LEN: float = 3.0
const PATCH_HALF_W: float = 3.0
const RAMP_RISE: float = 0.8
## Hazard areas: a box on segment 4 (vertex 4 -> 5) and a speed-gated cylinder on segment 28; its minimum speed.
const HAZARD_BOX_SEGMENT: int = 4
const HAZARD_CYL_SEGMENT: int = 28
const HAZARD_HALF: Vector3 = Vector3(2.0, 2.0, 2.0)
const GATED_RADIUS: float = 2.0
const GATED_MIN_SPEED: float = 24.0
## The strip: an open cpu route along +x at z = STRIP_Z from x = -STRIP_HALF to +STRIP_HALF. Road from
## STRIP_ROAD_LEFT m left (-z) to STRIP_ROAD_RIGHT m right of it (half widths 6 and 5 at a 1 m scan: the
## edges sit half a metre past them), grass beyond the right edge to STRIP_GRASS_END, nothing beyond the left
## edge (a drop), a wall STRIP_WALL m right of the line with a gap |x| < STRIP_GAP_HALF.
const STRIP_Z: float = 350.0
const STRIP_HALF: float = 100.0
const STRIP_ROAD_LEFT: float = 6.5
const STRIP_ROAD_RIGHT: float = 5.5
const STRIP_GRASS_END: float = 40.0
const STRIP_WALL: float = 15.0
const STRIP_GAP_HALF: float = 10.0
const STRIP_WALL_HEIGHT: float = 5.0
## Expected strip tables at a 1 m scan (whole metres: the hand-derived boundary values).
const STRIP_HALF_LEFT: float = 6.0
const STRIP_HALF_RIGHT: float = 5.0
const STRIP_CLEAR_LEFT: float = 7.0
## The drop hole: no ground for |x| < HOLE_HALF_X beyond z = HOLE_Z (outside main near vertex 8, 6.5 m left of it).
const HOLE_HALF_X: float = 15.0
const HOLE_Z: float = 86.5
## Fork-tolerance boundary: the shortcut's first point moved FORK_OFFSET m out from main.
const FORK_OFFSET: float = 0.9
const TOL_OK: float = 1.0
const TOL_TOO_SMALL: float = 0.85
## A point below the ground plane, out of reach of every bake cast (m below the road).
const BELOW_GROUND: float = 50.0
const WARN: CourseCheckLine.Verdict = CourseCheckLine.Verdict.WARN
## The gap: no ground in this x-z rectangle, crossing the shortcut's segment from R_SHORT vertex 16 (gate 9) to
## vertex 20 (gate 10) between about 0.38 and 0.61 of it (the min_speed jump; story 030 review O1).
const GAP_LO: Vector2 = Vector2(-29.0, -13.0)
const GAP_HI: Vector2 = Vector2(-22.0, -8.0)
## Respawns on the shortcut, by along (m) back from a branch gate's along: just behind gate 8, gate 9, gate 10.
const BRANCH_BACK: float = 3.0
const BRANCH_BACK_LONG: float = 5.0
## A lateral offset (m) from a respawn / grid slot to the near edge of a feature: inside and outside the kart
## radius (BF.KART_RADIUS = 1).
const EDGE_NEAR: float = 0.8
const EDGE_FAR: float = 1.2
## Half size (m) of the feature patches beside a footprint.
const SIDE_PATCH_HALF: float = 2.0
## Sliding box mover offsets (m) from the respawn: half extents 1 + kart radius 1 = 2 m reach.
const MOVER_NEAR: float = 1.5
const MOVER_FAR: float = 2.5
const MOVER_SLIDE: float = 15.0
const MOVER_PERIOD: float = 4.0
const MOVER_KEY_T: float = 2.0
## Rotating bar: half extents, its swing (degrees) and the respawn's distance (m) from the pivot at a 90-degree yaw.
const BAR_HALF: Vector3 = Vector3(5.0, 0.5, 0.5)
const BAR_SWING_DEG: float = 120.0
const BAR_REACH: float = 4.0
## Grid capsule cases: bump radii across slots 0 and 1 (5 m apart), a long capsule along a column (slots 0 and 2,
## about 8.2 m apart), and a collision radius that must not count.
const BUMP_ACROSS_OK: float = 2.0
const BUMP_ACROSS_WIDE: float = 2.4
const HALF_LENGTH_LONG: float = 3.5
const HALF_LENGTH_OK: float = 2.5
const WIDE_COLLISION_RADIUS: float = 3.0
const MARGIN_OK: float = 3.2
const MARGIN_WIDE: float = 3.4
## First-corner boundary step (m) and an angle above gate 1's 45-degree turn.
const CORNER_STEP: float = 0.05
const ANGLE_ABOVE_GATE_1: float = 46.0
## Gate 0 yawed (degrees) for the grid_behind clause tests; a pose 1 m behind the line, 5 m outward.
const LINE_YAW_DEG: float = 30.0
const BESIDE_LINE: Vector3 = Vector3(5.0, 0.0, -1.0)
## A main vertex half a lap and more before the line (s = 14 c) yet behind gate 0's yawed plane.
const HAIRPIN_VERTEX: int = 14
## Gate 0 moved this fraction of the way from vertex 0 to vertex 1 (off a vertex).
const LINE_OFF_VERTEX: float = 0.1
## More off-vertex fractions and lateral offsets (m, outward) for gate 0: the projection of an off-line gate onto
## the closing segment can win by float noise and read just under a full lap (story 030 review F4).
const LINE_OFF_FRACTIONS: Array[float] = [0.1, 0.37, 0.5, 0.83]
const LINE_OFF_LATERALS: Array[float] = [0.0, 0.3, -0.45, 1.1]
## first_corner_min_m for the moved line, in chords: gate 1 (4 c from vertex 0) stays past it (>= 3.17 c).
const LINE_OFF_CORNER_CHORDS: float = 3.0
## wrap_s boundary: within and beyond S_EPSILON below the lap.
const WRAP_LAP: float = 100.0
const WRAP_IN: float = 0.0005
const WRAP_OUT: float = 0.002
## The kick: a small branch from main vertex 1 to vertex 3, bulging KICK_OUT m outward at vertex 2.
const KICK_OUT: float = 10.0

var _queries: Array[CollisionQuery] = []
var _settings: CourseBuildSettings = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_settings = CourseBuildSettings.new()


func after_test() -> void:
	for q in _queries:
		if q != null:
			q.dispose()
	_queries.clear()


# --- helpers ------------------------------------------------------------------------------------

func _build(a: CourseAuthoring, ground: TrackCollisionData = null, ctx: CourseBuildContext = null) -> CourseBuildResult:
	var q: CollisionQuery = CollisionQuery.create((ground if ground != null else BF.ground()).pack_native())
	_queries.append(q)
	return CourseBuilder.new().build(a, q, _settings, ctx if ctx != null else BF.context())


func _expect(result: CourseBuildResult, id: StringName, v: CourseCheckLine.Verdict, contains: String = "") -> void:
	var line: CourseCheckLine = result.line(id)
	assert_object(line).override_failure_message("no line %s" % id).is_not_null()
	if line == null:
		return
	assert_int(line.verdict).override_failure_message("%s: %s" % [id, line.text()]).is_equal(v)
	if not contains.is_empty():
		assert_str(line.message).contains(contains)


func _all_text(result: CourseBuildResult) -> String:
	var out: PackedStringArray = PackedStringArray()
	for l in result.lines:
		out.append(l.text())
	return "\n".join(out)


func _chord() -> float:
	return BF.vertex_point(BF.R_MAIN, 0).distance_to(BF.vertex_point(BF.R_MAIN, 1))


func _vp(v: int) -> Vector3:
	return BF.vertex_point(BF.R_MAIN, v % BF.MAIN_POINTS)


## Midpoint and direction of main segment [param v] (vertex v -> v + 1).
func _mid(v: int) -> Vector3:
	return (_vp(v) + _vp(v + 1)) / 2.0


func _seg_dir(v: int) -> Vector3:
	return (_vp(v + 1) - _vp(v)).normalized()


## BF.ground() plus the pad on PAD_SEGMENT and the ramp on RAMP_SEGMENT.
func _features_ground() -> TrackCollisionData:
	var g: TrackCollisionData = BF.ground()
	BF.add_patch(g, _mid(PAD_SEGMENT), _seg_dir(PAD_SEGMENT), PAD_HALF_LEN, PATCH_HALF_W, PATCH_LIFT, PATCH_LIFT, BF.PAD_ID)
	BF.add_patch(g, _mid(RAMP_SEGMENT), _seg_dir(RAMP_SEGMENT), RAMP_HALF_LEN, PATCH_HALF_W, PATCH_LIFT,
			PATCH_LIFT + RAMP_RISE, BF.RAMP_ID)
	return g


## BF.ground() plus the strip (road, grass, the gapped wall; nothing left of the road).
func _strip_ground() -> TrackCollisionData:
	var g: TrackCollisionData = BF.ground()
	var road_mid: float = STRIP_Z + (STRIP_ROAD_RIGHT - STRIP_ROAD_LEFT) / 2.0
	var road_half_w: float = (STRIP_ROAD_RIGHT + STRIP_ROAD_LEFT) / 2.0
	var long_half: float = STRIP_HALF + STRIP_GAP_HALF
	BF.add_patch(g, Vector3(0.0, BF.ROAD_Y, road_mid), Vector3.RIGHT, long_half, road_half_w, 0.0, 0.0, BF.ROAD_ID)
	var grass_mid: float = STRIP_Z + (STRIP_ROAD_RIGHT + STRIP_GRASS_END) / 2.0
	BF.add_patch(g, Vector3(0.0, BF.ROAD_Y, grass_mid), Vector3.RIGHT, long_half, (STRIP_GRASS_END - STRIP_ROAD_RIGHT) / 2.0,
			0.0, 0.0, BF.GRASS_ID)
	var wz: float = STRIP_Z + STRIP_WALL
	var y0: float = BF.ROAD_Y - 1.0
	BF.add_wall(g, Vector3(-long_half, y0, wz), Vector3(-STRIP_GAP_HALF, y0, wz), STRIP_WALL_HEIGHT, Vector3.FORWARD)
	BF.add_wall(g, Vector3(STRIP_GAP_HALF, y0, wz), Vector3(long_half, y0, wz), STRIP_WALL_HEIGHT, Vector3.FORWARD)
	return g


## A road plane with a hole (no ground) for |x| < HOLE_HALF_X, z > HOLE_Z.
func _holed_ground() -> TrackCollisionData:
	return BF.ground_with_hole(Vector2(-HOLE_HALF_X, HOLE_Z), Vector2(HOLE_HALF_X, BF.GROUND_HALF))


## The shortcut's cumulative along (m) per polyline point (gate 8, 9, 10 sit at points 1, 2, 3).
func _short_cum() -> PackedFloat64Array:
	var pts: PackedVector3Array = BF.short_points()
	var out: PackedFloat64Array = PackedFloat64Array([0.0])
	for j in range(1, pts.size()):
		out.append(out[j - 1] + pts[j - 1].distance_to(pts[j]))
	return out


## The point at [param along] on the shortcut polyline.
func _on_short(along: float) -> Vector3:
	var pts: PackedVector3Array = BF.short_points()
	var cum: PackedFloat64Array = _short_cum()
	for j in range(1, pts.size()):
		if along <= cum[j]:
			return pts[j - 1].lerp(pts[j], (along - cum[j - 1]) / (cum[j] - cum[j - 1]))
	return pts[pts.size() - 1]


## The shortcut's s at [param along] (its s_main runs from 8 c to 24 c in proportion to along).
func _short_s(along: float) -> float:
	var cum: PackedFloat64Array = _short_cum()
	return _chord() * (BF.SHORT_FORK_VERTEX + along / cum[cum.size() - 1] * (BF.SHORT_MERGE_VERTEX - BF.SHORT_FORK_VERTEX))


## A box mover [param id] (half extents 1) sliding along z through [param at] + [param side] (x offset).
func _slider(id: int, at: Vector3, side: float) -> MoverDef:
	var m: MoverDef = MoverDef.new()
	m.id = id
	m.period = MOVER_PERIOD
	m.shape = MoverDef.Shape.BOX
	m.half_extents = Vector3.ONE
	m.key_t = PackedFloat32Array([0.0, MOVER_KEY_T])
	m.key_pos = PackedVector3Array([at + Vector3(side, 0.0, MOVER_SLIDE), at + Vector3(side, 0.0, -MOVER_SLIDE)])
	m.key_rot = PackedVector4Array([Vector4(0, 0, 0, 1), Vector4(0, 0, 0, 1)])
	return m


func _with_movers(movers: Array[MoverDef]) -> CourseBuildContext:
	var radii: Array[float] = [BF.KART_RADIUS]
	return BF.context(radii, movers)


## A copy of [param pose] yawed [param deg] degrees about its up axis.
func _yawed(pose: Transform3D, deg: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(deg)) * pose.basis, pose.origin)


func _respawn_pos(_course: CourseData, kk: int, a: CourseAuthoring) -> int:
	var sorted: Array[int] = []
	for r in a.respawns:
		sorted.append(r.index)
	sorted.sort()
	return sorted.find(kk)


func _hazard_area(kind: StringName, at: Vector3) -> CourseAuthoring.Area:
	var area: CourseAuthoring.Area = CourseAuthoring.Area.new()
	area.shape = CourseAuthoring.AREA_SHAPE_BOX
	area.pose = Transform3D(Basis.IDENTITY, at)
	area.half_extents = HAZARD_HALF
	area.kind = kind
	return area


func _route(c: CourseData, id: StringName) -> CourseRoute:
	for r in c.routes:
		if r.id == id:
			return r
	return null


func _spans_of(r: CourseRoute, kind: int) -> Array[int]:
	var out: Array[int] = []
	for k in r.span_count():
		if r.span_kind[k] == kind:
			out.append(k)
	return out


# --- AC 1: routes and spans ---------------------------------------------------------------------

func test_main_is_sampled_every_sample_spacing_m_with_the_last_sample_at_its_length() -> void:
	for spacing in [1.0, 2.0]:
		# Arrange
		_settings.sample_spacing_m = spacing
		# Act
		var result: CourseBuildResult = _build(BF.shortcut())
		# Assert
		assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
		var main: CourseRoute = result.course.main_route()
		var lap: float = _chord() * BF.MAIN_POINTS
		assert_float(main.length).is_equal_approx(lap, 1e-3)
		assert_float(main.spacing).is_equal(spacing)
		assert_bool(main.closed).is_true()
		# Samples at i x spacing below the length, then one at the length.
		assert_int(main.sample_count()).is_equal(ceili((lap - CourseBuilder.S_EPSILON) / spacing) + 1)
		for i in main.sample_count() - 1:
			assert_float(main.s_main[i]).is_equal_approx(i * spacing, 1e-3)
		assert_float(main.s_main[main.sample_count() - 1]).is_equal_approx(lap, 1e-3)
		for arr in [main.tangent, main.up, main.half_left, main.half_right, main.clear_left, main.clear_right,
				main.edge_flags, main.span_next]:
			assert_int(arr.size()).is_equal(main.sample_count())
		assert_bool(main.up[0].is_equal_approx(Vector3.UP)).is_true()
		assert_bool(main.tangent[0].is_equal_approx(_seg_dir(0))).override_failure_message(str(main.tangent[0])).is_true()


func test_main_restarts_at_gate_0_so_along_equals_s() -> void:
	# Arrange: main authored from vertex 8; the line is at vertex 0.
	var a: CourseAuthoring = BF.rotate_main(BF.shortcut(), 8)
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var main: CourseRoute = result.course.main_route()
	assert_bool(main.pos[0].is_equal_approx(_vp(0))).override_failure_message(str(main.pos[0])).is_true()
	var four: int = roundi(_chord() * 4.0)
	assert_bool(main.pos[four].distance_to(_vp(4)) < 1.0).is_true()
	assert_float(result.course.gate_s[1]).is_equal_approx(_chord() * 4.0, 1e-3)


func test_branch_fork_merge_and_s_main_are_interpolated() -> void:
	# Act
	var result: CourseBuildResult = _build(BF.shortcut())
	# Assert: the branch (route 1) forks from main (route 0) at vertex 8 and merges at vertex 24; s_main runs
	# from 8 c to 24 c in proportion to along.
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var br: CourseRoute = _route(result.course, BF.SHORT_ROUTE_ID)
	assert_str(String(br.kind)).is_equal(String(CourseRoute.KIND_BRANCH))
	assert_int(br.fork_route).is_equal(0)
	assert_int(br.merge_route).is_equal(0)
	assert_float(br.fork_along).is_equal_approx(_chord() * BF.SHORT_FORK_VERTEX, 1e-3)
	assert_float(br.merge_along).is_equal_approx(_chord() * BF.SHORT_MERGE_VERTEX, 1e-3)
	var s0: float = _chord() * BF.SHORT_FORK_VERTEX
	var s1: float = _chord() * BF.SHORT_MERGE_VERTEX
	for i in br.sample_count():
		var along: float = minf(i * br.spacing, br.length)
		assert_float(br.s_main[i]).is_equal_approx(s0 + along / br.length * (s1 - s0), 1e-3)


func test_closed_cpu_route_s_main_is_unwrapped_and_non_decreasing() -> void:
	# Arrange: a closed cpu route on main's circle starting at vertex 8, so it crosses the line half-way round.
	var a: CourseAuthoring = BF.shortcut()
	var pts: PackedVector3Array = PackedVector3Array()
	for j in BF.MAIN_POINTS:
		pts.append(_vp(j + 8))
	a.add_route(&"cpu_loop", CourseRoute.KIND_CPU, pts).closed = true
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert: from 8 c up to 8 c + the lap, never decreasing; no fork or merge.
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var cpu: CourseRoute = _route(result.course, &"cpu_loop")
	var lap: float = result.course.lap_length
	assert_float(cpu.s_main[0]).is_equal_approx(_chord() * 8.0, 1e-3)
	assert_float(cpu.s_main[cpu.sample_count() - 1]).is_equal_approx(_chord() * 8.0 + lap, 1e-3)
	for i in range(1, cpu.sample_count()):
		assert_bool(cpu.s_main[i] >= cpu.s_main[i - 1]).override_failure_message("sample %d" % i).is_true()
	assert_int(cpu.fork_route).is_equal(CourseRoute.NO_ROUTE)
	assert_int(cpu.merge_route).is_equal(CourseRoute.NO_ROUTE)


func test_pad_and_ramp_spans_come_from_surface_kinds() -> void:
	# Act
	var result: CourseBuildResult = _build(BF.shortcut(), _features_ground())
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var main: CourseRoute = result.course.main_route()
	var pads: Array[int] = _spans_of(main, CourseRoute.SPAN_PAD)
	var ramps: Array[int] = _spans_of(main, CourseRoute.SPAN_RAMP)
	assert_int(pads.size()).is_equal(1)
	assert_int(ramps.size()).is_equal(1)
	var p: int = pads[0]
	assert_int(main.span_ref[p]).is_equal(BF.PAD_ID)
	var pad_mid: float = _chord() * (PAD_SEGMENT + 0.5)
	assert_bool(main.span_from[p] >= pad_mid - PAD_HALF_LEN and main.span_to[p] <= pad_mid + PAD_HALF_LEN).override_failure_message(
			"%s .. %s" % [main.span_from[p], main.span_to[p]]).is_true()
	assert_bool(main.span_lat_lo[p] <= 0.0 and main.span_lat_hi[p] >= 0.0 and main.span_lat_lo[p] >= -PATCH_HALF_W
			and main.span_lat_hi[p] <= PATCH_HALF_W).is_true()
	assert_int(main.span_side[p]).is_equal(CourseRoute.SIDE_NONE)
	var r: int = ramps[0]
	assert_int(main.span_ref[r]).is_equal(BF.RAMP_ID)
	var ramp_mid: float = _chord() * (RAMP_SEGMENT + 0.5)
	assert_bool(main.span_to[r] <= ramp_mid + RAMP_HALF_LEN and main.span_to[r] > ramp_mid).is_true()
	# The lip height is the rise between the first and last ramp samples: positive, at most the ramp's rise.
	assert_bool(main.span_value[r] > 0.0 and main.span_value[r] <= RAMP_RISE).override_failure_message(str(main.span_value[r])).is_true()
	# span_next: the first span whose span_to >= the sample's along.
	var at: int = floori(pad_mid)
	assert_int(main.span_next[at]).is_equal(p)
	assert_int(main.span_next[0]).is_equal(0)


func test_pad_span_follows_the_surface_kind_not_the_id() -> void:
	# Arrange: the pad id's SurfaceType says road, so the same triangles are plain road.
	var ctx: CourseBuildContext = BF.context()
	for t in ctx.surfaces.types:
		if t.id == BF.PAD_ID:
			t.kind = &"road"
	# Act
	var result: CourseBuildResult = _build(BF.shortcut(), _features_ground(), ctx)
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	assert_int(_spans_of(result.course.main_route(), CourseRoute.SPAN_PAD).size()).is_equal(0)
	assert_int(_spans_of(result.course.main_route(), CourseRoute.SPAN_RAMP).size()).is_equal(1)


func test_hazard_spans_come_from_hazard_areas() -> void:
	# Arrange: a static box hazard on segment 4, a speed-gated cylinder on segment 28, a fall boundary (no span).
	var a: CourseAuthoring = BF.shortcut()
	a.areas.append(_hazard_area(&"hazard_static", _mid(HAZARD_BOX_SEGMENT)))
	var cyl: CourseAuthoring.Area = CourseAuthoring.Area.new()
	cyl.shape = CourseAuthoring.AREA_SHAPE_CYLINDER
	cyl.pose = Transform3D(Basis.IDENTITY, _mid(HAZARD_CYL_SEGMENT) - Vector3.UP)
	cyl.radius = GATED_RADIUS
	cyl.half_height = GATED_RADIUS
	cyl.kind = &"hazard_speed_gated"
	cyl.param = GATED_MIN_SPEED
	a.areas.append(cyl)
	a.areas.append(_hazard_area(&"fall_boundary", _mid(16)))
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var main: CourseRoute = result.course.main_route()
	var hz: Array[int] = _spans_of(main, CourseRoute.SPAN_HAZARD)
	assert_int(hz.size()).is_equal(2)
	assert_int(main.span_ref[hz[0]]).is_equal(0)
	assert_float(main.span_value[hz[0]]).is_equal(0.0)
	assert_bool(absf(main.span_from[hz[0]] - _chord() * (HAZARD_BOX_SEGMENT + 0.5)) <= HAZARD_HALF.length()).is_true()
	assert_int(main.span_ref[hz[1]]).is_equal(1)
	assert_float(main.span_value[hz[1]]).is_equal(GATED_MIN_SPEED)
	assert_bool(main.span_lat_lo[hz[1]] <= 0.0 and main.span_lat_hi[hz[1]] >= 0.0).is_true()


func test_lateral_scan_tables_edges_open_edge_and_wall_opening() -> void:
	# Arrange: the strip route (open cpu, along +x, right = +z).
	var a: CourseAuthoring = BF.shortcut()
	a.add_route(&"strip", CourseRoute.KIND_CPU, PackedVector3Array([Vector3(-STRIP_HALF, BF.ROAD_Y, STRIP_Z),
			Vector3(STRIP_HALF, BF.ROAD_Y, STRIP_Z)]))
	# Act
	var result: CourseBuildResult = _build(a, _strip_ground())
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var r: CourseRoute = _route(result.course, &"strip")
	var walled: int = 50  # x = -50: wall on the right
	var gap: int = 100  # x = 0: in the wall's gap
	assert_float(r.half_left[walled]).is_equal(STRIP_HALF_LEFT)
	assert_float(r.half_right[walled]).is_equal(STRIP_HALF_RIGHT)
	assert_float(r.clear_left[walled]).is_equal(STRIP_CLEAR_LEFT)
	assert_float(r.clear_right[walled]).is_equal_approx(STRIP_WALL, 1e-3)
	assert_float(r.clear_right[gap]).is_equal(_settings.lateral_scan_range_m)
	var left: int = r.edge_flags[walled] & CourseRoute.EDGE_SIDE_MASK
	var right: int = (r.edge_flags[walled] >> CourseRoute.EDGE_RIGHT_SHIFT) & CourseRoute.EDGE_SIDE_MASK
	assert_int(left).is_equal(CourseRoute.EDGE_DROP)
	assert_int(right).is_equal(CourseRoute.EDGE_OFFROAD | CourseRoute.EDGE_WALL)
	assert_int((r.edge_flags[gap] >> CourseRoute.EDGE_RIGHT_SHIFT) & CourseRoute.EDGE_SIDE_MASK).is_equal(CourseRoute.EDGE_OFFROAD)
	var open: Array[int] = _spans_of(r, CourseRoute.SPAN_OPEN_EDGE)
	assert_int(open.size()).is_equal(1)
	assert_int(r.span_side[open[0]]).is_equal(CourseRoute.SIDE_LEFT)
	assert_float(r.span_from[open[0]]).is_equal(0.0)
	assert_float(r.span_to[open[0]]).is_equal_approx(2.0 * STRIP_HALF, 1e-3)
	assert_float(r.span_lat_lo[open[0]]).is_equal(-STRIP_CLEAR_LEFT)
	assert_float(r.span_lat_hi[open[0]]).is_equal(-STRIP_HALF_LEFT)
	var wo: Array[int] = _spans_of(r, CourseRoute.SPAN_WALL_OPENING)
	assert_int(wo.size()).is_equal(1)
	assert_int(r.span_side[wo[0]]).is_equal(CourseRoute.SIDE_RIGHT)
	# The kart sphere (radius 1) still touches a wall end within 1 m of the gap's edge.
	var gap_from: float = STRIP_HALF - STRIP_GAP_HALF
	assert_bool(r.span_from[wo[0]] >= gap_from and r.span_from[wo[0]] <= gap_from + 2.0 * BF.KART_RADIUS).override_failure_message(
			str(r.span_from[wo[0]])).is_true()
	assert_bool(r.span_to[wo[0]] <= STRIP_HALF + STRIP_GAP_HALF and r.span_to[wo[0]] >= STRIP_HALF + STRIP_GAP_HALF - 2.0 * BF.KART_RADIUS).is_true()
	assert_float(r.span_lat_lo[wo[0]]).is_equal(STRIP_HALF_RIGHT)
	assert_float(r.span_lat_hi[wo[0]]).is_equal(_settings.lateral_scan_range_m)


func test_routes_fails_on_each_unusable_route() -> void:
	var cases: Array = [
		["null", "route entry 2 is null"],
		["one_point", "fewer than 2 points"],
		["inf_point", "fewer than 2 points, a point not finite"],
		["kind", "kind teleport is unknown"],
	]
	for c in cases:
		# Arrange
		var a: CourseAuthoring = BF.shortcut()
		match c[0]:
			"null":
				a.routes.append(null)
			"one_point":
				a.add_route(&"dot", CourseRoute.KIND_CPU, PackedVector3Array([_vp(3)]))
			"inf_point":
				a.add_route(&"inf", CourseRoute.KIND_CPU, PackedVector3Array([_vp(3), Vector3(INF, 0.0, 0.0)]))
			"kind":
				a.add_route(&"odd", &"teleport", PackedVector3Array([_vp(3), _vp(4)]))
		# Act
		var result: CourseBuildResult = _build(a)
		# Assert
		_expect(result, CourseBuilder.CHECK_ROUTES, FAIL, c[1])
		assert_object(result.course).is_null()


func test_routes_fails_when_a_fork_is_beyond_the_tolerance() -> void:
	# Arrange: the shortcut's first point FORK_OFFSET m outward from main's vertex 8.
	var a: CourseAuthoring = BF.shortcut()
	var br: CourseAuthoring.Route = a.routes[1]
	br.points[0] = br.points[0] + Vector3(0.0, 0.0, FORK_OFFSET)
	# Act / Assert
	_settings.fork_merge_tolerance_m = TOL_OK
	_expect(_build(a), CourseBuilder.CHECK_ROUTES, PASS)
	_settings.fork_merge_tolerance_m = TOL_TOO_SMALL
	_expect(_build(a), CourseBuilder.CHECK_ROUTES, FAIL, "route shortcut: no route within 0.850 m of its first point (fork; nearest 0.900 m)")


func test_routes_fails_on_a_fork_cycle() -> void:
	# Arrange: two open branches in the infield, each starting and ending on the other.
	var a: CourseAuthoring = BF.shortcut()
	var x: Vector3 = Vector3(0.0, BF.ROAD_Y, 0.0)
	var y: Vector3 = Vector3(10.0, BF.ROAD_Y, 0.0)
	a.add_route(&"loop_a", CourseRoute.KIND_BRANCH, PackedVector3Array([x, y]))
	a.add_route(&"loop_b", CourseRoute.KIND_BRANCH, PackedVector3Array([y, x]))
	# Act / Assert
	_expect(_build(a), CourseBuilder.CHECK_ROUTES, FAIL, "s_main does not resolve")


func test_areas_fails_on_each_unusable_area() -> void:
	var cases: Array = [["null", "area 0 is null"], ["kind", "kind lava_pit is not one of"], ["extent", "box half extents"],
			["shape", "shape 7 is unknown"], ["pose", "the pose or param is not finite"], ["cyl", "cylinder radius"]]
	for c in cases:
		# Arrange
		var a: CourseAuthoring = BF.shortcut()
		var area: CourseAuthoring.Area = _hazard_area(&"hazard_static", _mid(HAZARD_BOX_SEGMENT))
		match c[0]:
			"null":
				area = null
			"kind":
				area.kind = &"lava_pit"
			"extent":
				area.half_extents.y = 0.0
			"shape":
				area.shape = 7
			"pose":
				area.pose.origin.x = NAN
			"cyl":
				area.shape = CourseAuthoring.AREA_SHAPE_CYLINDER
		a.areas.append(area)
		# Act
		var result: CourseBuildResult = _build(a)
		# Assert: areas FAILs; routes and respawn_clear cannot use the areas
		_expect(result, CourseBuilder.CHECK_AREAS, FAIL, c[1])
		_expect(result, CourseBuilder.CHECK_ROUTES, NA, "areas")
		_expect(result, CourseBuilder.CHECK_RESPAWN_CLEAR, NA, "areas")


# --- AC 2: structure ------------------------------------------------------------------------------

func test_structure_passes_on_the_legal_courses() -> void:
	for a in [BF.ring(), BF.shortcut(), BF.permuted_ring(true)]:
		var result: CourseBuildResult = _build(a)
		_expect(result, CourseBuilder.CHECK_STRUCTURE, PASS, "one closed main route")
		assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
		assert_int(result.course.grid_pose.size()).is_equal(CourseData.GRID_SLOTS)
		for slot in CourseData.GRID_SLOTS:
			assert_bool(result.course.grid_pose[slot] == BF.grid_pose(BF.R_MAIN, slot)).is_true()


func test_structure_fails_on_each_rule() -> void:
	var cases: Array = [
		["open_main", "main route main is not closed"],
		["two_mains", "2 main route(s); exactly 1"],
		["gate0_group", "is in group 1, not 0"],
		["eleven", "11 grid pose(s); exactly 12"],
		["thirteen", "13 grid pose(s); exactly 12"],
		["dup_slot", "grid slot 4 is out of 0 ... 11 or not unique"],
		["slot_12", "grid slot 12 is out of 0 ... 11"],
		["null_grid", "grid entry 0 is null"],
		["nan_grid", "the pose is not finite"],
	]
	for c in cases:
		# Arrange
		var a: CourseAuthoring = BF.shortcut()
		match c[0]:
			"open_main":
				a.routes[0].closed = false
			"two_mains":
				a.add_route(&"main2", CourseRoute.KIND_MAIN, BF.main_points()).closed = true
			"gate0_group":
				BF.gate(a, 0).group = 1
			"eleven":
				a.grid.remove_at(0)
			"thirteen":
				a.grid.append(a.grid[0])
			"dup_slot":
				a.grid[0].slot = 4
			"slot_12":
				a.grid[0].slot = CourseData.GRID_SLOTS
			"null_grid":
				a.grid[0] = null
			"nan_grid":
				a.grid[3].pose.origin.y = NAN
		# Act
		var result: CourseBuildResult = _build(a)
		# Assert
		_expect(result, CourseBuilder.CHECK_STRUCTURE, FAIL, c[1])
		assert_bool(result.ok()).is_false()


func test_structure_fails_on_an_unreachable_gate() -> void:
	# Arrange: gate 99 links to the line but nothing links to it.
	var a: CourseAuthoring = BF.shortcut()
	a.add_gate(BF.vertex_pose(BF.R_MAIN, 30), 99, 7, BF.GATE_WIDTH, BF.GATE_HEIGHT, PackedInt32Array([0]))
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert
	_expect(result, CourseBuilder.CHECK_STRUCTURE, FAIL, "gate(s) 99 lie on no lap path")
	# And a gate reached from the line that never comes back (a two-gate cycle off gate 7's link) is also off the lap.
	var b: CourseAuthoring = BF.shortcut()
	BF.gate(b, 7).next = PackedInt32Array([0, 98])
	b.add_gate(BF.vertex_pose(BF.R_MAIN, 30), 98, 7, BF.GATE_WIDTH, BF.GATE_HEIGHT, PackedInt32Array([99]))
	b.add_gate(BF.vertex_pose(BF.R_MAIN, 31), 99, 7, BF.GATE_WIDTH, BF.GATE_HEIGHT, PackedInt32Array([98]))
	_expect(_build(b), CourseBuilder.CHECK_STRUCTURE, FAIL, "gate(s) 98; 99 lie on no lap path")


# --- AC 3: respawn invariants ----------------------------------------------------------------------

func test_gate_0_default_wraps_and_passes_progress_and_line() -> void:
	# ADR-0004 v3.1 section 9: gate 0 takes the last respawn of the lap (kk 40 at vertex 24, s = 24 c), read across
	# the wrap: s - lap_length = -8 c <= 0 = gate_s. The run-time half (a respawn there changes neither progress nor
	# lap) needs CourseProgress, which stories 031 and 032 build.
	var a: CourseAuthoring = BF.shortcut()
	var result: CourseBuildResult = _build(a)
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var kk40: int = _respawn_pos(result.course, 40, a)
	assert_int(result.course.gate_respawn[0]).is_equal(kk40)
	_expect(result, CourseBuilder.CHECK_RESPAWN_PROGRESS, PASS)
	_expect(result, CourseBuilder.CHECK_RESPAWN_LINE, PASS)
	# Its sector is the one ending at gate 6 or starting there (vertex 24 is gate 6's plane), on main, before the line.
	assert_bool([5, 6].has(result.course.respawn_sector_gate[kk40])).is_true()
	# Gate 0 naming a respawn just after the line (kk 20, 8 c ahead, 24 c behind) gains progress.
	BF.gate(a, 0).respawn = 20
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_PROGRESS, FAIL, "gate 0 (s 0.000 m) uses respawn 20")


func test_respawn_progress_fails_on_a_respawn_ahead_of_its_gate() -> void:
	# Gate 3 (s 12 c) names kk 30 (s 16 c): 4 c ahead, 28 c back over the line: ahead.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 3).respawn = 30
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_RESPAWN_PROGRESS, FAIL, "gate 3 (s %.3f m) uses respawn 30" % (_chord() * 12))
	_expect(result, CourseBuilder.CHECK_RESPAWN_LINE, PASS)


func test_respawn_line_fails_on_a_respawn_across_the_line() -> void:
	# Gate 1 (s 4 c) names kk 40 (s 24 c): 20 c ahead, 12 c back over the line: across the line.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 1).respawn = 40
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_RESPAWN_LINE, FAIL, "gate 1 (s %.3f m) uses respawn 40" % (_chord() * 4))
	_expect(result, CourseBuilder.CHECK_RESPAWN_PROGRESS, PASS)


func test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp() -> void:
	var grass_at: Vector3 = BF.vertex_point(BF.R_MAIN + 10.0, 2)
	var cases: Array = [
		[grass_at, "stands on surface id 1 (grass), not road ground"],
		[_vp(2) - Vector3.UP * BELOW_GROUND, "has no ground under its footprint"],
		[_mid(PAD_SEGMENT), "stands on a boost_pad"],
		[_mid(RAMP_SEGMENT), "stands on a trick_ramp"],
	]
	for c in cases:
		# Arrange: an extra respawn (kk 50) at the case's point.
		var g: TrackCollisionData = _features_ground()
		BF.add_patch(g, grass_at, Vector3.RIGHT, 3.0, 3.0, PATCH_LIFT, PATCH_LIFT, BF.GRASS_ID)
		var a: CourseAuthoring = BF.shortcut()
		a.add_respawn(Transform3D(Basis.IDENTITY, c[0]), 50)
		# Act / Assert
		_expect(_build(a, g), CourseBuilder.CHECK_RESPAWN_GROUND, FAIL, "respawn 50 " + c[1])
	_expect(_build(BF.shortcut(), _features_ground()), CourseBuilder.CHECK_RESPAWN_GROUND, PASS)


func test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume() -> void:
	# Hazard over kk 20 (vertex 8).
	var a: CourseAuthoring = BF.shortcut()
	a.areas.append(_hazard_area(&"hazard_speed_gated", _vp(8)))
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL, "respawn 20 is within 1.000 m of hazard area 0")
	# A fall boundary over it is not a hazard.
	var b: CourseAuthoring = BF.shortcut()
	b.areas.append(_hazard_area(&"fall_boundary", _vp(8)))
	_expect(_build(b), CourseBuilder.CHECK_RESPAWN_CLEAR, PASS)
	# A box sliding through kk 30 (vertex 16, x = -80) along z: 15 m away at t = 0, so only the sweep finds it.
	var at: Vector3 = _vp(16)
	var m: MoverDef = MoverDef.new()
	m.id = 3
	m.period = 4.0
	m.shape = MoverDef.Shape.BOX
	m.half_extents = Vector3.ONE
	m.key_t = PackedFloat32Array([0.0, 2.0])
	m.key_pos = PackedVector3Array([at + Vector3(0.0, 0.0, 15.0), at + Vector3(0.0, 0.0, -15.0)])
	m.key_rot = PackedVector4Array([Vector4(0, 0, 0, 1), Vector4(0, 0, 0, 1)])
	assert_str(m.layout_error()).is_empty()
	var movers: Array[MoverDef] = [m]
	var radii: Array[float] = [BF.KART_RADIUS]
	_expect(_build(BF.shortcut(), null, BF.context(radii, movers)), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL,
			"respawn 30 is inside mover 3's swept volume")
	# Non-solid movers count too (a rolling barrel still hits a respawned kart through Track Hazards).
	m.solid = false
	_expect(_build(BF.shortcut(), null, BF.context(radii, movers)), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL, "mover 3")
	# The same slide 5 m off to the side passes.
	m.key_pos = PackedVector3Array([at + Vector3(5.0, 0.0, 15.0), at + Vector3(5.0, 0.0, -15.0)])
	_expect(_build(BF.shortcut(), null, BF.context(radii, movers)), CourseBuilder.CHECK_RESPAWN_CLEAR, PASS)


func test_respawn_main_fails_on_a_branch_respawn_in_a_min_speed_run_up() -> void:
	# Arrange: the shortcut becomes speed-gated; its gates use kk 20 on main.
	var a: CourseAuthoring = BF.shortcut()
	a.routes[1].min_speed = GATED_MIN_SPEED
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_MAIN, PASS, "3 gate(s) in min_speed run-ups")
	# A respawn on the branch (between R_SHORT vertices 12 and 16) named by gate 9.
	var pts: PackedVector3Array = BF.short_points()
	var on_branch: Vector3 = (pts[1] + pts[2]) / 2.0
	a.add_respawn(Transform3D(Basis.IDENTITY, on_branch), 60)
	BF.gate(a, 9).respawn = 60
	var result: CourseBuildResult = _build(a)
	_expect(result, CourseBuilder.CHECK_RESPAWN_MAIN, FAIL, "gate 9 is in the run-up of min_speed branch shortcut but uses respawn 60")
	# Without min_speed the same layout passes, and the branch respawn's fallback is the main respawn at or behind it.
	a.routes[1].min_speed = 0.0
	var ok: CourseBuildResult = _build(a)
	assert_bool(ok.ok()).override_failure_message(_all_text(ok)).is_true()
	var cum: float = pts[0].distance_to(pts[1]) + pts[1].distance_to(on_branch)
	var total: float = 0.0
	for j in range(1, pts.size()):
		total += pts[j - 1].distance_to(pts[j])
	var s_r: float = _chord() * (8.0 + cum / total * 16.0)
	var want_kk: int = 20 if s_r < _chord() * 16.0 else 30
	var pos60: int = _respawn_pos(ok.course, 60, a)
	assert_int(ok.course.respawn_fallback[pos60]).is_equal(_respawn_pos(ok.course, want_kk, a))
	for kk in BF.RESPAWN_INDICES:
		var p: int = _respawn_pos(ok.course, kk, a)
		assert_int(ok.course.respawn_fallback[p]).is_equal(p)


func test_respawn_main_fails_without_a_main_fallback() -> void:
	# Every respawn on the branch: none can be a main fallback.
	var a: CourseAuthoring = BF.shortcut()
	a.respawns.clear()
	var pts: PackedVector3Array = BF.short_points()
	a.add_respawn(Transform3D(Basis.IDENTITY, (pts[1] + pts[2]) / 2.0), 70)
	for g in a.gates:
		g.respawn = 70
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_MAIN, FAIL, "respawn 70 has no respawn on main for respawn_fallback")


func test_respawn_drop_fails_beyond_the_limit_on_a_drop_route() -> void:
	# Arrange: the hole puts a DROP on main's left near vertex 8; the sparse respawns leave gate 1 4 c = 62.7 m
	# from its respawn.
	var result: CourseBuildResult = _build(BF.shortcut(), _holed_ground())
	_expect(result, CourseBuilder.CHECK_RESPAWN_DROP, FAIL, "gate 1 on route main (a DROP / OPEN_EDGE route) is %.3f m from respawn 10" % (_chord() * 4))
	var main_open: Array[int] = _spans_of(_dense_holed_main(), CourseRoute.SPAN_OPEN_EDGE)
	assert_int(main_open.size()).is_greater(0)
	# The same course on the plain ground (no DROP) passes.
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_RESPAWN_DROP, PASS)
	# A respawn at every gate vertex and 2 c behind the line brings every gate within 40 m.
	_expect(_build(_dense_respawns(), _holed_ground()), CourseBuilder.CHECK_RESPAWN_DROP, PASS)


func test_respawn_drop_limit_boundary() -> void:
	# Gate 0 wraps to the respawn 2 c = 31.36 m behind the line.
	var gap: float = _chord() * 2.0
	_settings.respawn_drop_max_m = gap + 0.01
	_expect(_build(_dense_respawns(), _holed_ground()), CourseBuilder.CHECK_RESPAWN_DROP, PASS)
	_settings.respawn_drop_max_m = gap - 0.01
	_expect(_build(_dense_respawns(), _holed_ground()), CourseBuilder.CHECK_RESPAWN_DROP, FAIL, "gate 0 on route main")


func test_sectors_and_fallback_are_baked() -> void:
	# kk 20 moved to vertex 10: the sector from gate 2 to gate 3 (gate 2's link 0); every grid pose lies between
	# gate 7 (vertex 28) and the line (gate 7's link 0).
	var a: CourseAuthoring = BF.shortcut()
	a.respawns[BF.RESPAWN_INDICES.find(20)].pose = BF.vertex_pose(BF.R_MAIN, 10)
	var result: CourseBuildResult = _build(a)
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var c: CourseData = result.course
	var p20: int = _respawn_pos(c, 20, a)
	assert_int(c.respawn_sector_gate[p20]).is_equal(2)
	assert_int(c.respawn_sector_link[p20]).is_equal(0)
	assert_int(c.respawn_sector_gate.size()).is_equal(a.respawns.size())
	assert_int(c.respawn_fallback.size()).is_equal(a.respawns.size())
	for slot in CourseData.GRID_SLOTS:
		assert_int(c.grid_sector_gate[slot]).is_equal(7)
		assert_int(c.grid_sector_link[slot]).is_equal(0)


## The main route of _dense_respawns() baked on the holed ground (a legal course, so the tables are readable).
func _dense_holed_main() -> CourseRoute:
	var a: CourseAuthoring = _dense_respawns()
	var ok: CourseBuildResult = _build(a, _holed_ground())
	assert_bool(ok.ok()).override_failure_message(_all_text(ok)).is_true()
	return ok.course.main_route()


## The shortcut with a respawn at every main gate vertex (kk 10 ... 40 plus 15, 25, 35, 45) and one 2 c behind the
## line (kk 5, vertex 30).
func _dense_respawns() -> CourseAuthoring:
	var a: CourseAuthoring = BF.shortcut()
	for k in [[15, 4], [25, 12], [35, 20], [45, 28], [5, 30]]:
		a.add_respawn(BF.vertex_pose(BF.R_MAIN, k[1]), k[0])
	return a


# --- AC 4: grid invariants and watched-failing lines -------------------------------------------------

func test_grid_behind_fails_on_a_pose_past_the_line() -> void:
	var a: CourseAuthoring = BF.shortcut()
	for gp in a.grid:
		if gp.slot == 3:
			gp.pose = BF.vertex_pose(BF.R_MAIN, 1)
	_expect(_build(a), CourseBuilder.CHECK_GRID_BEHIND, FAIL, "grid slot 3 is not behind gate 0")


func test_grid_ground_fails_off_the_ground() -> void:
	var a: CourseAuthoring = BF.shortcut()
	for gp in a.grid:
		if gp.slot == 5:
			gp.pose.origin.y -= BELOW_GROUND
	_expect(_build(a), CourseBuilder.CHECK_GRID_GROUND, FAIL, "grid slot 5 has no ground")
	var g: TrackCollisionData = BF.ground()
	BF.add_patch(g, BF.grid_pose(BF.R_MAIN, 8).origin, Vector3.RIGHT, 2.0, 2.0, PATCH_LIFT, PATCH_LIFT, BF.GRASS_ID)
	_expect(_build(BF.shortcut(), g), CourseBuilder.CHECK_GRID_GROUND, FAIL, "grid slot 8 stands on surface id 1 (grass)")


func test_grid_spacing_uses_the_bump_capsule() -> void:
	# Owner decision 2026-12-04: across 2 x bump_radius + margin, along a column 2 x (bump_radius + half length) +
	# margin. Slots 0 and 1 are 5 m apart across (2 x GRID_LATERAL), slots 0 and 2 about 8.2 m along.
	var ctx: CourseBuildContext = BF.context()
	ctx.vehicles[0].bump_radius = BUMP_ACROSS_OK
	_expect(_build(BF.shortcut(), null, ctx), CourseBuilder.CHECK_GRID_SPACING, PASS, "4.500 m across")
	ctx.vehicles[0].bump_radius = BUMP_ACROSS_WIDE
	_expect(_build(BF.shortcut(), null, ctx), CourseBuilder.CHECK_GRID_SPACING, FAIL,
			"5.000 m across (need 6.300 m along or 5.300 m across)")
	# Along a column: half length 3.5 needs 9.2 m along; 2.5 needs 7.2 m.
	var long_ctx: CourseBuildContext = BF.context()
	long_ctx.vehicles[0].bump_half_length = HALF_LENGTH_LONG
	_expect(_build(BF.shortcut(), null, long_ctx), CourseBuilder.CHECK_GRID_SPACING, FAIL, "grid slots 0 and 2 are")
	long_ctx.vehicles[0].bump_half_length = HALF_LENGTH_OK
	_expect(_build(BF.shortcut(), null, long_ctx), CourseBuilder.CHECK_GRID_SPACING, PASS)
	# The largest capsule over every vehicle counts; the collision radius does not.
	var two: Array[float] = [WIDE_COLLISION_RADIUS, BF.KART_RADIUS]
	var mixed: CourseBuildContext = BF.context(two)
	_expect(_build(BF.shortcut(), null, mixed), CourseBuilder.CHECK_GRID_SPACING, PASS)
	mixed.vehicles[1].bump_radius = BUMP_ACROSS_WIDE
	_expect(_build(BF.shortcut(), null, mixed), CourseBuilder.CHECK_GRID_SPACING, FAIL, "grid slots 0 and 1 are")


func test_grid_spacing_margin_boundary() -> void:
	# Bump radius 0.85: 1.7 + margin against the 5 m pair across.
	_settings.grid_spacing_margin_m = MARGIN_OK
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_GRID_SPACING, PASS)
	_settings.grid_spacing_margin_m = MARGIN_WIDE
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_GRID_SPACING, FAIL, "or 5.100 m across")


func test_first_corner_boundary_and_angle() -> void:
	# Gate 1 turns 45 deg at 4 c = 62.72 m.
	var four: float = _chord() * 4.0
	_settings.first_corner_min_m = four - CORNER_STEP
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, PASS, "1 first corner(s)")
	_settings.first_corner_min_m = four + CORNER_STEP
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, FAIL, "gate 1 turns 45.0 deg from gate 0")
	# Above 45 deg gate 1 is no corner; gate 2 (90 deg, 8 c = 125 m) is.
	_settings.first_corner_angle_deg = ANGLE_ABOVE_GATE_1
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, PASS, "1 first corner(s)")


func test_input_context_fails_on_an_unusable_vehicle() -> void:
	var zero: Array[float] = [1.0, 0.0]
	var result: CourseBuildResult = _build(BF.shortcut(), null, BF.context(zero))
	_expect(result, CourseBuilder.CHECK_INPUT_CONTEXT, FAIL, "radius is not finite and > 0")
	_expect(result, CourseBuilder.CHECK_RESPAWN_CLEAR, NA, "no usable vehicle radius")
	assert_bool(result.ok()).is_false()


func test_missing_inputs_are_not_assessed_never_pass() -> void:
	var q: CollisionQuery = CollisionQuery.create(BF.ground().pack_native())
	_queries.append(q)
	var no_surfaces: CourseBuildContext = BF.context()
	no_surfaces.surfaces = null
	var no_vehicles: CourseBuildContext = BF.context()
	no_vehicles.vehicles.clear()
	var no_movers: CourseBuildContext = BF.context()
	no_movers.movers_given = false
	var cases: Array = [
		[CourseBuilder.new().build(BF.shortcut(), q, _settings), [&"input_context", &"routes", &"respawn_ground",
				&"respawn_clear", &"grid_ground", &"grid_spacing"]],
		[CourseBuilder.new().build(BF.shortcut(), q, _settings, no_surfaces), [&"input_context", &"routes", &"respawn_ground", &"grid_ground"]],
		[CourseBuilder.new().build(BF.shortcut(), q, _settings, no_vehicles), [&"input_context", &"routes", &"respawn_ground",
				&"respawn_clear", &"grid_ground", &"grid_spacing"]],
		[CourseBuilder.new().build(BF.shortcut(), q, _settings, no_movers), [&"input_context", &"respawn_clear"]],
		[CourseBuilder.new().build(BF.shortcut(), null, _settings, BF.context()), [&"routes", &"respawn_ground", &"grid_ground", &"respawn_drop"]],
		[CourseBuilder.new().build(BF.shortcut(), q, null, BF.context()), [&"routes", &"respawn_ground", &"grid_ground",
				&"grid_spacing", &"first_corner", &"respawn_drop"]],
	]
	for c in cases:
		var result: CourseBuildResult = c[0]
		for id in c[1]:
			_expect(result, id, NA)
		assert_bool(result.ok()).is_false()
		assert_object(result.course).is_null()
	# No grid: structure FAILs and the grid lines are not assessed; no respawn: the respawn lines are not assessed.
	var no_grid: CourseAuthoring = BF.shortcut()
	no_grid.grid.clear()
	var rg: CourseBuildResult = _build(no_grid)
	_expect(rg, CourseBuilder.CHECK_STRUCTURE, FAIL)
	for id in [&"grid_behind", &"grid_ground", &"grid_spacing"]:
		_expect(rg, id, NA, "grid poses are not usable")
	var no_respawn: CourseAuthoring = BF.shortcut()
	no_respawn.respawns.clear()
	for g in no_respawn.gates:
		g.respawn = CourseAuthoring.NONE
	var rr: CourseBuildResult = _build(no_respawn)
	for id in [&"respawn_progress", &"respawn_line", &"respawn_ground", &"respawn_clear", &"respawn_main", &"respawn_drop"]:
		_expect(rr, id, NA)
	# No main route: everything that needs s is not assessed.
	var no_main: CourseAuthoring = BF.shortcut()
	no_main.routes[0].kind = CourseRoute.KIND_CPU
	var rm: CourseBuildResult = _build(no_main)
	_expect(rm, CourseBuilder.CHECK_STRUCTURE, FAIL, "0 main route(s)")
	for id in [&"routes", &"respawn_progress", &"respawn_line", &"respawn_main", &"respawn_drop", &"grid_behind", &"first_corner"]:
		_expect(rm, id, NA)


func test_every_new_line_passes_on_the_legal_shortcut() -> void:
	var result: CourseBuildResult = _build(BF.shortcut(), _features_ground())
	for id in NEW_LINES:
		_expect(result, id, PASS)
	assert_int(CourseBuilder.BUILDER_VERSION).is_equal(2)
	var c: CourseData = result.course
	assert_int(c.routes.size()).is_equal(2)
	# Determinism: a second build gives the same tables on every route.
	var again: CourseData = _build(BF.shortcut(), _features_ground()).course
	for i in c.routes.size():
		for f in ["pos", "tangent", "up", "half_left", "half_right", "clear_left", "clear_right", "edge_flags", "s_main",
				"span_from", "span_to", "span_lat_lo", "span_lat_hi", "span_value", "span_kind", "span_ref", "span_side",
				"span_next"]:
			assert_bool(c.routes[i].get(f) == again.routes[i].get(f)).override_failure_message("route %d %s" % [i, f]).is_true()


# --- story 030 review (owner decisions 2026-12-04 ~15:00; LP and QL findings) -------------------------

func test_routes_warns_when_a_cpu_route_leaves_main_road() -> void:
	# Arrange: the strip cpu route lies 270 m off main, so its s_main is read where main has no road.
	var a: CourseAuthoring = BF.shortcut()
	a.add_route(&"strip", CourseRoute.KIND_CPU, PackedVector3Array([Vector3(-STRIP_HALF, BF.ROAD_Y, STRIP_Z),
			Vector3(STRIP_HALF, BF.ROAD_Y, STRIP_Z)]))
	# Act
	var result: CourseBuildResult = _build(a, _strip_ground())
	# Assert: WARN, still a course
	_expect(result, CourseBuilder.CHECK_ROUTES, WARN, "route strip sample 0 lies")
	assert_bool(result.ok()).is_true()
	# A closed cpu route on main's line stays PASS.
	var b: CourseAuthoring = BF.shortcut()
	b.add_route(&"cpu_loop", CourseRoute.KIND_CPU, BF.main_points()).closed = true
	_expect(_build(b), CourseBuilder.CHECK_ROUTES, PASS)


func test_gate_0_off_a_vertex_has_s_exactly_zero() -> void:
	# Moving the line forward brings gate 1's first corner closer; that line is not under test here.
	_settings.first_corner_min_m = _chord() * LINE_OFF_CORNER_CHORDS
	for f in LINE_OFF_FRACTIONS:
		for lat in LINE_OFF_LATERALS:
			# Arrange: gate 0 and respawn 10 moved off vertex 0 along the first chord, lat m outward.
			var a: CourseAuthoring = BF.shortcut()
			var on_line: Vector3 = _vp(0).lerp(_vp(1), f)
			var outward: Vector3 = Vector3(on_line.x, 0.0, on_line.z).normalized()
			var at: Vector3 = on_line + outward * lat
			BF.gate(a, 0).pose.origin = at
			a.respawns[BF.RESPAWN_INDICES.find(10)].pose.origin = at
			# Act
			var result: CourseBuildResult = _build(a)
			# Assert: s 0.0 exactly (no float noise read as a full lap), and gate 1 takes respawn 10 at s 0
			var where: String = "fraction %s lateral %s: " % [f, lat]
			assert_bool(result.ok()).override_failure_message(where + _all_text(result)).is_true()
			if result.course == null:
				continue
			assert_float(result.course.gate_s[0]).override_failure_message(where + str(result.course.gate_s[0])).is_equal(0.0)
			assert_int(result.course.gate_respawn[1]).is_equal(_respawn_pos(result.course, 10, a))


func test_wrap_s_snaps_within_s_epsilon_of_the_lap_to_the_line() -> void:
	assert_float(CourseBuilder.wrap_s(WRAP_LAP - WRAP_IN, 0.0, WRAP_LAP)).is_equal(0.0)
	assert_float(CourseBuilder.wrap_s(WRAP_LAP - WRAP_OUT, 0.0, WRAP_LAP)).is_equal_approx(WRAP_LAP - WRAP_OUT, 1e-9)
	assert_float(CourseBuilder.wrap_s(WRAP_IN, 0.0, WRAP_LAP)).is_equal(0.0)
	assert_float(CourseBuilder.wrap_s(WRAP_OUT, 0.0, WRAP_LAP)).is_equal(WRAP_OUT)


func test_structure_is_not_assessed_with_an_unknown_kk_next() -> void:
	# Arrange: gate 3 links to a gate that does not exist, so reachability cannot be read.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, 3).next = PackedInt32Array([77])
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert
	_expect(result, CourseBuilder.CHECK_NEXT_LINKS, FAIL)
	_expect(result, CourseBuilder.CHECK_STRUCTURE, NA, "reachability is unknown")


func test_second_group_0_gate_may_use_a_respawn_behind_the_line() -> void:
	# Owner decision 2026-12-04: the wrap allowance covers every group-0 gate. The second line gate (s 0) names
	# respawn 40 (s 24 c): read across the wrap it is behind the line, not across it.
	var a: CourseAuthoring = BF.two_line_gates()
	BF.gate(a, BF.SECOND_LINE_INDEX).respawn = 40
	var result: CourseBuildResult = _build(a)
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	_expect(result, CourseBuilder.CHECK_RESPAWN_LINE, PASS)
	_expect(result, CourseBuilder.CHECK_RESPAWN_PROGRESS, PASS)
	# The same respawn named by a group-1 gate near the line (gate 1) is across the line.
	BF.gate(a, 1).respawn = 40
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_LINE, FAIL, "gate 1 ")


func test_respawn_main_allows_a_branch_respawn_past_the_speed_check() -> void:
	# Arrange: the shortcut is speed-gated with a gap between gate 9 and gate 10; gate 10 (past the gap) uses a
	# respawn just behind it on the branch.
	var cum: PackedFloat64Array = _short_cum()
	var a: CourseAuthoring = BF.shortcut()
	a.routes[1].min_speed = GATED_MIN_SPEED
	a.add_respawn(Transform3D(Basis.IDENTITY, _on_short(cum[3] - BRANCH_BACK)), 63)
	BF.gate(a, 10).respawn = 63
	var gap: TrackCollisionData = BF.ground_with_hole(GAP_LO, GAP_HI)
	# Act / Assert: allowed; gates 8 and 9 are the run-up
	_expect(_build(a, gap), CourseBuilder.CHECK_RESPAWN_MAIN, PASS, "2 gate(s) in min_speed run-ups")
	# Gate 9, before the gap, on a branch respawn: FAIL, and gate 10 is still not named.
	a.add_respawn(Transform3D(Basis.IDENTITY, _on_short(cum[2] - BRANCH_BACK_LONG)), 62)
	BF.gate(a, 9).respawn = 62
	var result: CourseBuildResult = _build(a, gap)
	_expect(result, CourseBuilder.CHECK_RESPAWN_MAIN, FAIL, "gate 9 is in the run-up of min_speed branch shortcut")
	assert_str(result.line(CourseBuilder.CHECK_RESPAWN_MAIN).message).not_contains("gate 10 ")
	# Without the gap the whole branch is the run-up, so gate 10 fails too.
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_MAIN, FAIL, "gate 10 is in the run-up")


func test_hazard_clearance_is_inflated_by_the_kart_radius() -> void:
	# Owner decision 2026-12-04: hazards grow by the largest kart radius for respawn_clear, as movers do.
	var at: Vector3 = _vp(2)
	var cases: Array = [
		[_box_beside(at, EDGE_NEAR), FAIL], [_box_beside(at, EDGE_FAR), PASS],
		[_cylinder_beside(at, EDGE_NEAR, 0.0), FAIL], [_cylinder_beside(at, EDGE_FAR, 0.0), PASS],
		[_cylinder_beside(at, -GATED_RADIUS, 0.0), FAIL],
		[_cylinder_beside(at, -GATED_RADIUS, EDGE_NEAR), FAIL], [_cylinder_beside(at, -GATED_RADIUS, EDGE_FAR), PASS],
	]
	for c in cases:
		# Arrange: respawn 50 at vertex 2 and the case's hazard
		var a: CourseAuthoring = BF.shortcut()
		a.add_respawn(Transform3D(Basis.IDENTITY, at), 50)
		a.areas.append(c[0])
		# Act / Assert
		_expect(_build(a), CourseBuilder.CHECK_RESPAWN_CLEAR, c[1], "respawn 50 is within 1.000 m of hazard area 0" if c[1] == FAIL else "")


## A static box hazard (half 2) whose near face lies [param gap] m to the +x side of [param at].
func _box_beside(at: Vector3, gap: float) -> CourseAuthoring.Area:
	return _hazard_area(&"hazard_static", at + Vector3(gap + HAZARD_HALF.x, 0.0, 0.0))


## A speed-gated cylinder hazard (radius 2, 4 m tall) whose side lies [param gap] m to the +x side of [param at]
## (a negative gap puts at inside its radius), its base [param above] m above at (0: 1 m below at).
func _cylinder_beside(at: Vector3, gap: float, above: float) -> CourseAuthoring.Area:
	var cyl: CourseAuthoring.Area = CourseAuthoring.Area.new()
	cyl.shape = CourseAuthoring.AREA_SHAPE_CYLINDER
	var base_y: float = above if above > 0.0 else -BF.KART_RADIUS
	cyl.pose = Transform3D(Basis.IDENTITY, at + Vector3(gap + GATED_RADIUS, base_y, 0.0))
	cyl.radius = GATED_RADIUS
	cyl.half_height = GATED_RADIUS
	cyl.kind = &"hazard_speed_gated"
	cyl.param = GATED_MIN_SPEED
	return cyl


func test_footprint_reaches_the_kart_radius() -> void:
	# A respawn on road with a boost pad EDGE_NEAR m to its right: the footprint point 1 m out is on the pad.
	for c in [[EDGE_NEAR, FAIL], [EDGE_FAR, PASS]]:
		var at: Vector3 = _vp(2)
		var g: TrackCollisionData = BF.ground()
		BF.add_patch(g, at + Vector3(c[0] + SIDE_PATCH_HALF, 0.0, 0.0), Vector3.RIGHT, SIDE_PATCH_HALF, SIDE_PATCH_HALF,
				PATCH_LIFT, PATCH_LIFT, BF.PAD_ID)
		var a: CourseAuthoring = BF.shortcut()
		a.add_respawn(Transform3D(Basis.IDENTITY, at), 50)
		_expect(_build(a, g), CourseBuilder.CHECK_RESPAWN_GROUND, c[1], "respawn 50 stands on a boost_pad" if c[1] == FAIL else "")
	# A grid slot with grass EDGE_NEAR m to its left (outward, away from slot 9 GRID_LATERAL x 2 m to its right).
	for c in [[EDGE_NEAR, FAIL], [EDGE_FAR, PASS]]:
		var pose: Transform3D = BF.grid_pose(BF.R_MAIN, 8)
		var left: Vector3 = -pose.basis.x.normalized()
		var g: TrackCollisionData = BF.ground()
		BF.add_patch(g, pose.origin + left * (c[0] + SIDE_PATCH_HALF), left, SIDE_PATCH_HALF, SIDE_PATCH_HALF, PATCH_LIFT,
				PATCH_LIFT, BF.GRASS_ID)
		_expect(_build(BF.shortcut(), g), CourseBuilder.CHECK_GRID_GROUND, c[1], "grid slot 8 stands on surface id 1" if c[1] == FAIL else "")


func test_mover_clearance_margin_and_rotation() -> void:
	# A box (half 1) sliding past respawn 30 MOVER_NEAR m to the side comes within the kart radius; MOVER_FAR does not.
	var at: Vector3 = _vp(16)
	var near: Array[MoverDef] = [_slider(3, at, MOVER_NEAR)]
	var far: Array[MoverDef] = [_slider(3, at, MOVER_FAR)]
	_expect(_build(BF.shortcut(), null, _with_movers(near)), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL, "respawn 30 is inside mover 3's")
	_expect(_build(BF.shortcut(), null, _with_movers(far)), CourseBuilder.CHECK_RESPAWN_CLEAR, PASS)
	# A 10 m bar swinging 0 -> 120 degrees about its centre: a respawn BAR_REACH m out at the 90-degree yaw is clear
	# of both key poses and is hit only between them.
	var pivot: Vector3 = _vp(20) + Vector3.UP * BAR_HALF.y
	var bar: MoverDef = MoverDef.new()
	bar.id = 4
	bar.period = MOVER_PERIOD
	bar.shape = MoverDef.Shape.BOX
	bar.half_extents = BAR_HALF
	bar.key_t = PackedFloat32Array([0.0, MOVER_KEY_T])
	bar.key_pos = PackedVector3Array([pivot, pivot])
	var q: Quaternion = Quaternion(Vector3.UP, deg_to_rad(BAR_SWING_DEG))
	bar.key_rot = PackedVector4Array([Vector4(0, 0, 0, 1), Vector4(q.x, q.y, q.z, q.w)])
	assert_str(bar.layout_error()).is_empty()
	var a: CourseAuthoring = BF.shortcut()
	a.add_respawn(Transform3D(Basis.IDENTITY, _vp(20) + Basis(Vector3.UP, deg_to_rad(90.0)) * Vector3.RIGHT * BAR_REACH), 35)
	var bars: Array[MoverDef] = [bar]
	_expect(_build(a, null, _with_movers(bars)), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL, "respawn 35 is inside mover 4's")


func test_respawn_drop_cross_route_and_open_route() -> void:
	var cum: PackedFloat64Array = _short_cum()
	# Cross-route: main (DROP) gate 5 (s 20 c) on a shortcut respawn: d = gate s - respawn s.
	var far_along: float = (cum[2] + cum[3]) / 2.0
	var near_along: float = cum[3] - BRANCH_BACK
	assert_bool(_chord() * 20.0 - _short_s(far_along) > OWNER_RESPAWN_DROP_MAX_M).is_true()
	assert_bool(_chord() * 20.0 - _short_s(near_along) < OWNER_RESPAWN_DROP_MAX_M).is_true()
	for c in [[far_along, FAIL], [near_along, PASS]]:
		var a: CourseAuthoring = _dense_respawns()
		a.add_respawn(Transform3D(Basis.IDENTITY, _on_short(c[0])), 64)
		BF.gate(a, 5).respawn = 64
		_expect(_build(a, _holed_ground()), CourseBuilder.CHECK_RESPAWN_DROP, c[1], "gate 5 on route main" if c[1] == FAIL else "")
	# Open route: the gap gives the shortcut DROP edges; its gates on respawns along it, d = |along difference|.
	var gap: TrackCollisionData = BF.ground_with_hole(GAP_LO, GAP_HI)
	var b: CourseAuthoring = BF.shortcut()
	for k in 3:
		b.add_respawn(Transform3D(Basis.IDENTITY, _on_short(cum[k + 1] - BRANCH_BACK)), 61 + k)
		BF.gate(b, BF.SHORT_INDICES[k]).respawn = 61 + k
	_expect(_build(b, gap), CourseBuilder.CHECK_RESPAWN_DROP, PASS)
	# Gate 9 on the respawn ahead of it (19.9 m, along the open route; no wrap).
	BF.gate(b, 9).respawn = 63
	_expect(_build(b, gap), CourseBuilder.CHECK_RESPAWN_DROP, PASS)
	# Gate 10 on the respawn behind gate 8 (48.9 m back).
	BF.gate(b, 10).respawn = 61
	_expect(_build(b, gap), CourseBuilder.CHECK_RESPAWN_DROP, FAIL, "gate 10 on route shortcut")


func test_fallback_wraps_to_the_last_main_respawn() -> void:
	# Arrange: no main respawn on the line (respawn 10 removed); a kick branch off vertices 1 to 3 carries respawn 5
	# (s 2 c), below every main respawn's s, so its fallback wraps to the last main respawn (40, s 24 c).
	var a: CourseAuthoring = BF.shortcut()
	a.respawns.remove_at(BF.RESPAWN_INDICES.find(10))
	var bump: Vector3 = BF.vertex_point(BF.R_MAIN + KICK_OUT, 2)
	a.add_route(&"kick", CourseRoute.KIND_BRANCH, PackedVector3Array([_vp(1), bump, _vp(3)]))
	a.add_respawn(Transform3D(Basis.IDENTITY, bump), 5)
	# Act
	var result: CourseBuildResult = _build(a)
	# Assert
	assert_bool(result.ok()).override_failure_message(_all_text(result)).is_true()
	var c: CourseData = result.course
	assert_int(c.respawn_fallback[_respawn_pos(c, 5, a)]).is_equal(_respawn_pos(c, 40, a))


func test_grid_behind_fails_on_each_clause_alone() -> void:
	# Plane clause: gate 0 yawed 30 degrees; a pose 1 m behind the line and 5 m outward is in front of its plane
	# though under half a lap before the line. With gate 0 square the same pose passes.
	var beside: Vector3 = _vp(0) + BESIDE_LINE
	var a: CourseAuthoring = BF.shortcut()
	for gp in a.grid:
		if gp.slot == 3:
			gp.pose.origin = beside
	_expect(_build(a), CourseBuilder.CHECK_GRID_BEHIND, PASS)
	BF.gate(a, 0).pose = _yawed(BF.gate(a, 0).pose, LINE_YAW_DEG)
	_expect(_build(a), CourseBuilder.CHECK_GRID_BEHIND, FAIL, "grid slot 3 is not behind gate 0 (1.")
	# Half-lap clause: with the same yawed gate 0, a pose at main vertex 14 lies behind its plane (a negative plane
	# distance) yet more than half a lap before the line.
	var b: CourseAuthoring = BF.shortcut()
	BF.gate(b, 0).pose = _yawed(BF.gate(b, 0).pose, LINE_YAW_DEG)
	for gp in b.grid:
		if gp.slot == 5:
			gp.pose = BF.vertex_pose(BF.R_MAIN, HAIRPIN_VERTEX)
	_expect(_build(b), CourseBuilder.CHECK_GRID_BEHIND, FAIL, "grid slot 5 is not behind gate 0 (-")


func test_first_corner_two_links_out_and_its_boundary() -> void:
	# Above 45 degrees gate 1 is no corner; gate 2 (90 degrees, 8 c) is, two links from gate 0.
	_settings.first_corner_angle_deg = ANGLE_ABOVE_GATE_1
	var eight: float = _chord() * 8.0
	_settings.first_corner_min_m = eight - CORNER_STEP
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, PASS, "1 first corner(s)")
	_settings.first_corner_min_m = eight + CORNER_STEP
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, FAIL, "gate 2 turns 90.0 deg from gate 0")


func test_input_context_fails_on_each_unusable_entry() -> void:
	var null_surface: CourseBuildContext = BF.context()
	null_surface.surfaces.types.append(null)
	var bad_mover: MoverDef = MoverDef.new()
	var movers: Array[MoverDef] = [bad_mover]
	var radii: Array[float] = [BF.KART_RADIUS]
	var null_vehicle: CourseBuildContext = BF.context()
	null_vehicle.vehicles.append(null)
	var bad_bump: CourseBuildContext = BF.context()
	bad_bump.vehicles[0].bump_radius = 0.0
	var cases: Array = [
		[null_surface, "a SurfaceSet entry is null"],
		[BF.context(radii, movers), "a mover entry is null or its layout is not valid"],
		[null_vehicle, "a vehicle entry is null or its radius"],
		[bad_bump, "bump_radius is not finite and > 0"],
	]
	for c in cases:
		var result: CourseBuildResult = _build(BF.shortcut(), null, c[0])
		_expect(result, CourseBuilder.CHECK_INPUT_CONTEXT, FAIL, c[1])
		assert_bool(result.ok()).is_false()


func test_context_takes_the_largest_vehicle_values() -> void:
	# Arrange: the larger vehicle first, then a smaller one, with different capsules.
	var radii: Array[float] = [BUMP_ACROSS_WIDE, BF.KART_RADIUS]
	var ctx: CourseBuildContext = BF.context(radii)
	ctx.vehicles[1].bump_radius = BUMP_ACROSS_OK
	ctx.vehicles[0].bump_half_length = HALF_LENGTH_OK
	# Assert
	assert_float(ctx.largest_kart_radius()).is_equal(BUMP_ACROSS_WIDE)
	assert_float(ctx.largest_bump_radius()).is_equal(BUMP_ACROSS_OK)
	assert_float(ctx.largest_bump_half_length()).is_equal(HALF_LENGTH_OK)
	_expect(_build(BF.shortcut(), null, ctx), CourseBuilder.CHECK_INPUT_CONTEXT, PASS, "largest radius 2.400 m")
	ctx.vehicles.append(null)
	assert_bool(is_nan(ctx.largest_kart_radius()) and is_nan(ctx.largest_bump_radius())
			and is_nan(ctx.largest_bump_half_length())).is_true()


func test_settings_validate_rejects_a_scan_range_under_the_spacing() -> void:
	var s: CourseBuildSettings = CourseBuildSettings.new()
	s.lateral_scan_range_m = s.sample_spacing_m / 2.0
	assert_str("\n".join(s.validate())).contains("lateral_scan_range_m")
	s.lateral_scan_range_m = s.sample_spacing_m
	assert_str(", ".join(s.validate())).is_empty()


# --- settings (owner decision 2026-12-04) -------------------------------------------------------

func test_settings_defaults_and_the_shipped_tres_hold_the_owner_values() -> void:
	# Arrange
	var shipped: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var defaults: CourseBuildSettings = CourseBuildSettings.new()
	# Assert
	assert_object(shipped).is_not_null()
	for s in [shipped, defaults]:
		assert_float(s.respawn_drop_max_m).is_equal(OWNER_RESPAWN_DROP_MAX_M)
		assert_float(s.first_corner_min_m).is_equal(OWNER_FIRST_CORNER_MIN_M)
		assert_float(s.first_corner_angle_deg).is_equal(OWNER_FIRST_CORNER_ANGLE_DEG)
		assert_float(s.grid_spacing_margin_m).is_equal(OWNER_GRID_SPACING_MARGIN_M)
		assert_str(", ".join(s.validate())).is_empty()


func test_settings_validate_names_each_new_field_when_unusable() -> void:
	# Arrange: one unusable value per new field
	var cases: Dictionary = {
		&"respawn_drop_max_m": 0.0,
		&"first_corner_min_m": NAN,
		&"grid_spacing_margin_m": -0.25,
		&"first_corner_angle_deg": ANGLE_HIGH_END,
	}
	for field in cases:
		var s: CourseBuildSettings = CourseBuildSettings.new()
		s.set(field, cases[field])
		# Act
		var problems: PackedStringArray = s.validate()
		# Assert: exactly one problem, naming the field
		assert_int(problems.size()).override_failure_message("%s: %s" % [field, problems]).is_equal(1)
		assert_str("\n".join(problems)).contains(String(field))


func test_settings_first_corner_angle_range_is_open_and_margin_may_be_zero() -> void:
	# Arrange
	var s: CourseBuildSettings = CourseBuildSettings.new()
	# Act / Assert: 0 and 180 are outside, a margin of 0 is allowed
	s.first_corner_angle_deg = ANGLE_LOW_END
	assert_str("\n".join(s.validate())).contains("first_corner_angle_deg")
	s.first_corner_angle_deg = OWNER_FIRST_CORNER_ANGLE_DEG
	s.grid_spacing_margin_m = 0.0
	assert_str(", ".join(s.validate())).is_empty()
