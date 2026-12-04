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
##         test_routes_fails_on_a_fork_cycle, test_areas_fails_on_each_unusable_area
##   AC 2  Structure
##         test_structure_passes_on_the_legal_courses, test_structure_fails_on_each_rule,
##         test_structure_fails_on_an_unreachable_gate
##   AC 3  Respawn invariants
##         test_gate_0_default_wraps_and_passes_progress_and_line,
##         test_respawn_progress_fails_on_a_respawn_ahead_of_its_gate,
##         test_respawn_line_fails_on_a_respawn_across_the_line,
##         test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp,
##         test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume,
##         test_respawn_main_fails_on_a_branch_respawn_in_a_min_speed_run_up,
##         test_respawn_main_fails_without_a_main_fallback,
##         test_respawn_drop_fails_beyond_the_limit_on_a_drop_route, test_respawn_drop_limit_boundary,
##         test_sectors_and_fallback_are_baked
##   AC 4  Grid invariants and watched-failing lines
##         test_grid_behind_fails_on_a_pose_past_the_line, test_grid_ground_fails_off_the_ground,
##         test_grid_spacing_uses_the_largest_vehicle_radius, test_grid_spacing_margin_boundary,
##         test_first_corner_boundary_and_angle, test_input_context_fails_on_an_unusable_vehicle,
##         test_missing_inputs_are_not_assessed_never_pass, test_every_new_line_passes_on_the_legal_shortcut
##   Settings (owner decision 2026-12-04)
##         test_settings_defaults_and_the_shipped_tres_hold_the_owner_values,
##         test_settings_validate_names_each_new_field_when_unusable,
##         test_settings_first_corner_angle_range_is_open_and_margin_may_be_zero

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
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = PackedVector3Array()
	data.surface_of_face = PackedInt32Array()
	var h: float = BF.GROUND_HALF
	var south_half: float = (HOLE_Z + h) / 2.0
	BF.add_patch(data, Vector3(0.0, BF.ROAD_Y, HOLE_Z - south_half), Vector3.RIGHT, h, south_half, 0.0, 0.0, BF.ROAD_ID)
	var north_half: float = (h - HOLE_Z) / 2.0
	var side_half: float = (h - HOLE_HALF_X) / 2.0
	for sx in [-1.0, 1.0]:
		BF.add_patch(data, Vector3(sx * (HOLE_HALF_X + side_half), BF.ROAD_Y, HOLE_Z + north_half), Vector3.RIGHT, side_half,
				north_half, 0.0, 0.0, BF.ROAD_ID)
	return data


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
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_CLEAR, FAIL, "respawn 20 is inside hazard area 0")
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
	_expect(_build(a), CourseBuilder.CHECK_RESPAWN_MAIN, PASS, "3 gate(s) on min_speed branches")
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


func test_grid_spacing_uses_the_largest_vehicle_radius() -> void:
	# Slots 0 and 1 are 2 x GRID_LATERAL = 5 m apart: radii (1.0, 1.6) need 3.7 m, (1.0, 2.4) need 5.3 m.
	var ok_radii: Array[float] = [1.0, 1.6]
	var wide_radii: Array[float] = [1.0, 2.4]
	_expect(_build(BF.shortcut(), null, BF.context(ok_radii)), CourseBuilder.CHECK_GRID_SPACING, PASS, "3.700 m")
	_expect(_build(BF.shortcut(), null, BF.context(wide_radii)), CourseBuilder.CHECK_GRID_SPACING, FAIL,
			"grid slots 0 and 1 are 5.000 m apart (min 5.300 m)")


func test_grid_spacing_margin_boundary() -> void:
	# Radius 1: 2 + margin against the 5 m pair.
	_settings.grid_spacing_margin_m = 2.9
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_GRID_SPACING, PASS)
	_settings.grid_spacing_margin_m = 3.1
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_GRID_SPACING, FAIL, "min 5.100 m")


func test_first_corner_boundary_and_angle() -> void:
	# Gate 1 turns 45 deg at 4 c = 62.72 m.
	var four: float = _chord() * 4.0
	_settings.first_corner_min_m = four - 0.05
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, PASS, "1 first corner(s)")
	_settings.first_corner_min_m = four + 0.05
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, FAIL, "gate 1 turns 45.0 deg from gate 0")
	# Above 45 deg gate 1 is no corner; gate 2 (90 deg, 8 c = 125 m) is.
	_settings.first_corner_angle_deg = 46.0
	_expect(_build(BF.shortcut()), CourseBuilder.CHECK_FIRST_CORNER, PASS, "1 first corner(s)")


func test_input_context_fails_on_an_unusable_vehicle() -> void:
	var zero: Array[float] = [1.0, 0.0]
	var result: CourseBuildResult = _build(BF.shortcut(), null, BF.context(zero))
	_expect(result, CourseBuilder.CHECK_INPUT_CONTEXT, FAIL, "radius is not finite and > 0")
	_expect(result, CourseBuilder.CHECK_GRID_SPACING, NA)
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
	# Determinism: a second build gives the same routes.
	var again: CourseData = _build(BF.shortcut(), _features_ground()).course
	for f in ["pos", "tangent", "up", "half_left", "half_right", "clear_left", "clear_right", "edge_flags", "s_main",
			"span_from", "span_to", "span_kind", "span_ref", "span_next"]:
		assert_bool(c.routes[0].get(f) == again.routes[0].get(f)).override_failure_message(f).is_true()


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
