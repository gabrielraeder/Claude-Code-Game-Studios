extends GdUnitTestSuite
## I18 sector coverage and metric (core-rebuild story 069 AC6; ADR-0005 section 5 I18 v3.6, ADR-0003 section 7 v5):
## check_i18_sector_metric on courses CourseBuilder builds from code-made authorings (the story 030 fixtures), and
## the data test of the I18 bound.

const Limits = preload("res://src/pipeline/track_import_limits.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Bake = preload("res://src/pipeline/track_checks_bake.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const KART_PHYSICS_PATH: String = "res://assets/data/core/kart_physics.tres"

## Stadium fixture: straights along +-Z at x = +-STADIUM_R, from z = -STADIUM_HALF to +STADIUM_HALF, joined by two
## half circles of radius STADIUM_R cut into ARC_POINTS pieces. The line is at (STADIUM_R, 0) heading +Z; the grid
## sits on the straight behind it, inside the last sector (CourseRuntime.create needs that).
const STADIUM_R: float = 40.0
const STADIUM_HALF: float = 60.0
const ARC_POINTS: int = 16
## Arc gates on every arc point: sectors of 11.25 deg, whose road edges bulge under sector_outside_max_m.
const DENSE_ARC_STEP: int = 1
## Arc gates on every fourth arc point: sectors of 45 deg, whose fraction runs far from metric.
const STRETCHED_ARC_STEP: int = 4
## Road half width of the fixture ground strip (m): the gate half width, so the road edges run on the gate ends.
const ROAD_HALF: float = 5.0
## Square POLY course: half side (m); corner gates on the bisector, wide enough to span the corner of the road.
const SQUARE_HALF: float = 60.0
## first_corner_min_m of the fixture builds: every fixture turns within the shipped 60 m (not what I18 tests).
const FIRST_CORNER_M: float = 1.0
## Respawn distance (m) behind or after the line on its straight.
const RESPAWN_BACK: float = 20.0
## The (a) fixture: factor on the main route's baked half_left, pushing the left edge out of every gate box.
const EDGE_STRETCH: float = 3.0
## The (c) fixture: grid slot 0 (2.5 m right of the line's centre) moves this far (m) further right, past the 5 m gate end.
const GRID_SHIFT: float = 4.0
## A hairpin stadium: inner road edge at TIGHT_R - ROAD_HALF, so the inner edge ratio is about TIGHT_R / 5 = 2 > 1.7.
const TIGHT_R: float = 10.0
## Square corner layouts measured (story 069 AC6, coordinator 2026-12-11): leg gate distances (m) from each corner
## (0: none). Legs of 3 m are refused by CourseBuilder gate_sectors (10 m gates cross at the corner), so not here.
const CORNER_LEGS: Array[float] = [0.0, 10.0]
const MAIN_ID: StringName = &"main"
## How far (m) the grass plane lies under the road strip (under max_step_up, so it is one ground).
const GRASS_DROP: float = 0.05
## Fork fixture (story 069 D9): extra main vertices every FORK_STEP m on the first straight (z = FORK_STEP ...
## STADIUM_HALF - FORK_STEP), each a gate. The fork is main gate FORK_K (z = 20, a key), the merge main gate
## FORK_K + 2 (z = 40); the branch leaves the fork, bends out to x = BRANCH_X and back, with one gate (kk_index
## BRANCH_INDEX, before main gate FORK_K + 1 in kk order, not a key) at BRANCH_GATE_Z.
const FORK_STEP: float = 10.0
const FORK_K: int = 2
const BRANCH_ID: StringName = &"detour"
const BRANCH_X: float = 30.0
const BRANCH_GATE_Z: float = 26.0
const BRANCH_INDEX: int = 25
## Grass plane margin (m) past the farthest course point, for the large regular polygons of the corner measurement.
const GRASS_MARGIN: float = 50.0
## The corner window disabled (story 069 AC6): no vertex turns more than 180 deg (TrackImportLimits.STRAIGHT_ANGLE_DEG).
const WINDOW_OFF_DEG: float = 180.0
## Corner measurement (story 069 AC6, owner decision 2026-12-11): regular polygons of side 2 x SQUARE_HALF, whose every
## vertex is one POLY turn of 360 / sides deg: 15, 30, 36, 40, 45, 51.4, 60, 72 and 90 deg.
const MEASURED_SIDES: Array[int] = [24, 12, 10, 9, 8, 7, 6, 5, 4]
## A regular nonagon: every vertex turns 40 deg, just under the shipped sector_corner_turn_deg (45), so it is
## measured, not windowed. (A polygon at exactly the threshold is float-fragile: its computed turn can land just over.)
const NONAGON: int = 9
## sector_corner_turn_deg of the copy that windows the nonagon's 40 deg vertices (just under them).
const UNDER_NONAGON_DEG: float = 39.0

var _queries: Array = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for q in _queries:
		if q != null:
			q.dispose()
	_queries.clear()


## The ctx I18 reads: the shipped limits.
func _ctx() -> Dictionary:
	return {Checks.CTX_LIMITS: load(Limits.CORE_PATH)}


## Road ground along the closed polyline [param pts]: a ROAD_HALF strip per segment and a square patch on every
## vertex (fills the outside of a corner), over a grass plane GRASS_DROP lower, so the baked half widths stop at
## the road edge (grass is off-road, not a drop).
func _road_ground(pts: PackedVector3Array) -> TrackCollisionData:
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = PackedVector3Array()
	data.surface_of_face = PackedInt32Array()
	var grass: float = BF.GROUND_HALF
	for p: Vector3 in pts:
		grass = maxf(grass, maxf(absf(p.x), absf(p.z)) + GRASS_MARGIN)
	BF.add_patch(data, Vector3(0.0, BF.ROAD_Y - GRASS_DROP, 0.0), Vector3.BACK, grass, grass, 0.0, 0.0, BF.GRASS_ID)
	for i in pts.size():
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % pts.size()]
		BF.add_patch(data, (a + b) / 2.0, b - a, a.distance_to(b) / 2.0, ROAD_HALF, 0.0, 0.0, BF.ROAD_ID)
		BF.add_patch(data, a, b - a, ROAD_HALF, ROAD_HALF, 0.0, 0.0, BF.ROAD_ID)
	return data


func _build(a: CourseAuthoring) -> CourseData:
	var data: TrackCollisionData = _road_ground(a.routes[0].points)
	for route: CourseAuthoring.Route in a.routes:
		if route.kind == CourseRoute.KIND_BRANCH:
			for i in route.points.size() - 1:
				var p0: Vector3 = route.points[i]
				var p1: Vector3 = route.points[i + 1]
				BF.add_patch(data, (p0 + p1) / 2.0, p1 - p0, p0.distance_to(p1) / 2.0, ROAD_HALF, 0.0, 0.0, BF.ROAD_ID)
				BF.add_patch(data, p1, p1 - p0, ROAD_HALF, ROAD_HALF, 0.0, 0.0, BF.ROAD_ID)
	var q: CollisionQuery = CollisionQuery.create(data.pack_native())
	_queries.append(q)
	var settings: CourseBuildSettings = CourseBuildSettings.new()
	settings.first_corner_min_m = FIRST_CORNER_M
	var result: CourseBuildResult = CourseBuilder.new().build(a, q, settings, BF.context())
	for line: CourseCheckLine in result.lines:
		if line.verdict != CourseCheckLine.Verdict.PASS:
			print("I18 fixture builder line: %s %s" % [line.check_id, line.message])
	return result.course


## A pose at [param p] facing [param dir] (XZ), Y up.
func _pose(p: Vector3, dir: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(Vector3(dir.x, 0.0, dir.z).normalized(), Vector3.UP), p)


## A closed course on [param pts] (the line at pts[0]): a gate on every point whose index is in [param gate_at]
## (facing the central difference, width [param widths][k] or GATE_WIDTH), group k, kk_index 10 k, key on even k;
## respawns after the line, half way and behind the line; the grid on the straight behind the line (+Z travel).
func _course(pts: PackedVector3Array, gate_at: Array[int], widths: Dictionary = {}) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	var n: int = pts.size()
	for k in gate_at.size():
		var i: int = gate_at[k]
		var dir: Vector3 = pts[(i + 1) % n] - pts[posmod(i - 1, n)]
		a.add_gate(_pose(pts[i], dir), k * BF.RING_INDEX_STEP, k, float(widths.get(i, BF.GATE_WIDTH)), BF.GATE_HEIGHT,
				PackedInt32Array(), k % 2 == 0)
	a.add_route(MAIN_ID, CourseRoute.KIND_MAIN, pts).closed = true
	var line: Vector3 = pts[0]
	a.add_respawn(_pose(line + Vector3.BACK * RESPAWN_BACK, Vector3.BACK), BF.RING_INDEX_STEP)
	@warning_ignore("integer_division")
	var half: Vector3 = pts[n / 2]
	a.add_respawn(_pose(half, pts[n / 2 + 1] - half), 2 * BF.RING_INDEX_STEP)
	a.add_respawn(_pose(line - Vector3.BACK * RESPAWN_BACK, Vector3.BACK), 3 * BF.RING_INDEX_STEP)
	for slot in CourseData.GRID_SLOTS:
		var gp: CourseAuthoring.GridPose = CourseAuthoring.GridPose.new()
		gp.slot = slot
		@warning_ignore("integer_division")
		var back: float = BF.GRID_FRONT + (slot / 2) * BF.GRID_ROW
		var lateral: float = BF.GRID_LATERAL if slot % 2 == 0 else -BF.GRID_LATERAL
		gp.pose = _pose(line + Vector3(lateral, 0.0, -back), Vector3.BACK)
		a.grid.append(gp)
	return a


## The stadium polyline from the line (STADIUM_R, 0); its arc points are indices [arc_first, arc_first + ARC_POINTS).
func _stadium_points(r: float = STADIUM_R) -> PackedVector3Array:
	var y: float = BF.ROAD_Y
	var pts: PackedVector3Array = PackedVector3Array([Vector3(r, y, 0.0)])
	for k in ARC_POINTS + 1:
		var ang: float = PI * k / ARC_POINTS
		pts.append(Vector3(r * cos(ang), y, STADIUM_HALF + r * sin(ang)))
	pts.append(Vector3(-r, y, 0.0))
	for k in ARC_POINTS + 1:
		var ang: float = PI + PI * k / ARC_POINTS
		pts.append(Vector3(r * cos(ang), y, -STADIUM_HALF + r * sin(ang)))
	return pts


## The stadium with a gate on the line, the straights' ends and mid, and every [param arc_step]-th arc point.
func _stadium(arc_step: int, r: float = STADIUM_R) -> CourseAuthoring:
	var pts: PackedVector3Array = _stadium_points(r)
	var gates: Array[int] = []
	for i in pts.size():
		var arc: int = (i - 1) % (ARC_POINTS + 2)
		if i == 0 or i == ARC_POINTS + 2 or arc == 0 or arc == ARC_POINTS or arc % arc_step == 0:
			gates.append(i)
	return _course(pts, gates)


## The square POLY course (corners at +-SQUARE_HALF; travel counter-clockwise from the line at (SQUARE_HALF, 0)):
## a gate at every side mid; with [param leg] > 0 a gate [param leg] m before and after every corner; with
## [param bisector] a gate on every corner, on its bisector and GATE_WIDTH x sqrt 2 wide (spans the road's corner).
## Gate positions are polyline vertices (collinear ones change nothing).
func _square(leg: float, bisector: bool) -> CourseAuthoring:
	return _polygon(4, leg, bisector)


## The regular [param sides]-gon POLY course of side 2 x SQUARE_HALF (so the grid fits behind the line on its side),
## the line at the mid of the side at (apothem, 0) heading +Z, travel counter-clockwise; every vertex turns
## 360 / sides deg. Gates as _square(), the bisector gate GATE_WIDTH / cos(turn / 2) wide. _square() is the 4-gon.
func _polygon(sides: int, leg: float, bisector: bool) -> CourseAuthoring:
	var y: float = BF.ROAD_Y
	var rad: float = SQUARE_HALF / sin(PI / sides)
	var corners: Array[Vector3] = []
	for k in sides:
		var ang: float = PI / sides + TAU * k / sides
		corners.append(Vector3(rad * cos(ang), y, rad * sin(ang)))
	var pts: PackedVector3Array = PackedVector3Array([Vector3(SQUARE_HALF / tan(PI / sides), y, 0.0)])
	var gates: Array[int] = [0]
	var widths: Dictionary = {}
	for k in corners.size():
		var c: Vector3 = corners[k]
		var prev: Vector3 = pts[pts.size() - 1]
		var nxt: Vector3 = corners[(k + 1) % corners.size()]
		var into: Vector3 = (c - prev).normalized()
		var out: Vector3 = (nxt - c).normalized()
		if leg > 0.0:
			pts.append(c - into * leg)
			gates.append(pts.size() - 1)
		pts.append(c)
		if bisector:
			gates.append(pts.size() - 1)
			widths[pts.size() - 1] = BF.GATE_WIDTH / cos(PI / sides)
		if leg > 0.0:
			pts.append(c + out * leg)
			gates.append(pts.size() - 1)
		if k < corners.size() - 1:
			pts.append((c + nxt) / 2.0)
			gates.append(pts.size() - 1)
	return _course(pts, gates, widths)


## The dense stadium with FORK_STEP vertices (all gates) on its first straight and a branch from main gate FORK_K
## to FORK_K + 2 whose one gate lies BRANCH_X off main and before main gate FORK_K + 1 in kk order. The fork's
## authored next lists the branch first, so near the fork a main centre sample inside both sectors takes the
## branch sector by the full search's tie rule (lowest link), and past the branch gate the branch sector by the
## lowest gate: the legacy pattern (story 069 D9) where s is read on the branch's scale.
func _fork() -> CourseAuthoring:
	var base: PackedVector3Array = _stadium_points()
	var pts: PackedVector3Array = PackedVector3Array([base[0]])
	var z: float = FORK_STEP
	while z < STADIUM_HALF - 1e-3:
		pts.append(Vector3(STADIUM_R, BF.ROAD_Y, z))
		z += FORK_STEP
	for i in range(1, base.size()):
		pts.append(base[i])
	var gates: Array[int] = []
	for i in pts.size():
		gates.append(i)
	var a: CourseAuthoring = _course(pts, gates)
	var y: float = BF.ROAD_Y
	# The first respawn moves from z = RESPAWN_BACK to FORK_STEP / 2, behind the first straight gate.
	for rs: CourseAuthoring.Respawn in a.respawns:
		if rs.index == BF.RING_INDEX_STEP:
			rs.pose = _pose(pts[0] + Vector3.BACK * (FORK_STEP / 2.0), Vector3.BACK)
	var fork_z: float = FORK_K * FORK_STEP
	var merge_z: float = (FORK_K + 2) * FORK_STEP
	for g: CourseAuthoring.Gate in a.gates:
		if g.index == FORK_K * BF.RING_INDEX_STEP:
			g.next = PackedInt32Array([BRANCH_INDEX, (FORK_K + 1) * BF.RING_INDEX_STEP])
	a.add_gate(_pose(Vector3(BRANCH_X, y, BRANCH_GATE_Z), Vector3.BACK), BRANCH_INDEX, FORK_K + 1, BF.GATE_WIDTH,
			BF.GATE_HEIGHT, PackedInt32Array([(FORK_K + 2) * BF.RING_INDEX_STEP]), false, BF.RING_INDEX_STEP)
	var mid: float = (fork_z + merge_z) / 2.0
	a.add_route(BRANCH_ID, CourseRoute.KIND_BRANCH, PackedVector3Array([Vector3(STADIUM_R, y, fork_z),
			Vector3(BRANCH_X, y, mid - FORK_STEP / 2.0), Vector3(BRANCH_X, y, mid + FORK_STEP / 2.0),
			Vector3(STADIUM_R, y, merge_z)])).branch_type = &"shortcut"
	return a


func _check(a: CourseAuthoring, course: CourseData, blocked: String = "") -> Dictionary:
	return Bake.check_i18_sector_metric(_ctx(), a, course, blocked)


func _show(name: String, r: Dictionary) -> void:
	print("I18 %s verdict %s PASS %s" % [name, Checks.verdict(r), r[Checks.PASS]])
	for v in [Checks.FAIL, Checks.WARN, Checks.NOT_ASSESSED]:
		print("I18 %s %s count %d first %s" % [name, v, r[v].size(), r[v][0] if not r[v].is_empty() else ""])
		for m in r[v]:
			if m.contains("metric"):
				print("I18 %s %s first metric line %s" % [name, v, m])
				break


func _count(r: Dictionary, verdict: String, needle: String) -> int:
	var n: int = 0
	for m: String in r[verdict]:
		n += 1 if m.contains(needle) else 0
	return n


func _has(r: Dictionary, verdict: String, needles: Array) -> bool:
	for m: String in r[verdict]:
		var all: bool = true
		for n: String in needles:
			all = all and m.contains(n)
		if all:
			return true
	return false


func test_dense_stadium_passes() -> void:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var r: Dictionary = _check(a, _build(a))
	assert_str(Checks.verdict(r)).is_equal(Checks.PASS)
	assert_str(String(r[Checks.PASS])).contains("main metric")
	# Smooth 11.25 deg arc vertices are never a sharp corner (story 069 AC6).
	assert_str(String(r[Checks.PASS])).contains("; 0 main steps skipped in 0 sharp-corner windows")


func test_stretched_sectors_fail_the_metric() -> void:
	var a: CourseAuthoring = _stadium(STRETCHED_ARC_STEP)
	var r: Dictionary = _check(a, _build(a))
	assert_bool(_has(r, Checks.FAIL, ["route main line centre", "metric", "outside [0.9, 1.1]"])).is_true()


func test_road_edge_outside_its_sector_fails() -> void:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var course: CourseData = _build(a)
	var main: CourseRoute = course.routes[0]
	for i in main.half_left.size():
		main.half_left[i] *= EDGE_STRETCH
	var r: Dictionary = _check(a, course)
	assert_bool(_has(r, Checks.FAIL, ["route main line left", "outside sector", "over sector_outside_max_m 0.5"])).is_true()
	assert_bool(_has(r, Checks.FAIL, ["line centre"])).is_false()


## Story 069 review fix 4: check_i18_sector_metric itself reads (a)'s limit through the legacy waiver of the baked
## track (i18_outside_limit(), ADR-0004 s14 v3.6): the stretched edges of the test above, judged for castle_circuit
## under the shipped waivers, are measured against the Castle row, and the PASS line names the waiver.
func test_road_edge_outside_limit_is_the_waiver_row_of_the_baked_track() -> void:
	# Arrange
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var course: CourseData = _build(a)
	var main: CourseRoute = course.routes[0]
	for i in main.half_left.size():
		main.half_left[i] *= EDGE_STRETCH
	var ctx: Dictionary = _ctx()
	ctx[Bake.CTX_WAIVERS] = load("res://assets/data/core/legacy_track_waivers.tres")
	ctx[Bake.CTX_TRACK_ID] = "castle_circuit"
	var row: float = Bake.i18_outside_limit(ctx)
	# Act
	var r: Dictionary = Bake.check_i18_sector_metric(ctx, a, course, "")
	# Assert: the row, not the shared value, is the (a) limit of the check.
	assert_float(row).is_not_equal((ctx[Checks.CTX_LIMITS] as Limits).sector_outside_max_m)
	assert_str(String(r[Checks.PASS])).contains("(max %s m, legacy waiver;" % row)
	assert_bool(_has(r, Checks.FAIL, ["over sector_outside_max_m %s m)" % (ctx[Checks.CTX_LIMITS] as Limits).sector_outside_max_m])).is_false()


func test_grid_pose_outside_its_sector_fails() -> void:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var course: CourseData = _build(a)
	# CourseRuntime refuses a grid sector that does not end on the line, so the pose moves, not its sector.
	course.grid_pose[0].origin.x += GRID_SHIFT
	var r: Dictionary = _check(a, course)
	assert_bool(_has(r, Checks.FAIL, ["grid slot 0", "outside its baked sector"])).is_true()
	assert_bool(_has(r, Checks.FAIL, ["grid slot 1"])).is_false()


func test_hairpin_inner_edge_warns() -> void:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP, TIGHT_R)
	var r: Dictionary = _check(a, _build(a))
	assert_bool(_has(r, Checks.WARN, ["route main line", "edge ratio", "over sector_edge_metric_warn 1.7"])).is_true()
	assert_bool(_has(r, Checks.WARN, ["line centre"])).is_false()


## The ctx of [param base] (_ctx() or _road_ctx()) with a limits copy whose sector_corner_turn_deg is [param turn_deg].
func _with_turn(base: Dictionary, turn_deg: float) -> Dictionary:
	var limits: Limits = (base[Checks.CTX_LIMITS] as Limits).duplicate() as Limits
	limits.sector_corner_turn_deg = turn_deg
	base[Checks.CTX_LIMITS] = limits
	return base


## I18 of [param a] with the D12 road test on the fixture ground and the corner window at [param turn_deg].
func _check_road(a: CourseAuthoring, turn_deg: float) -> Dictionary:
	var course: CourseData = _build(a)
	return Bake.check_i18_sector_metric(_with_turn(_road_ctx(), turn_deg), a, course, "", _queries[_queries.size() - 1])


## Story 069 AC6, owner decision 2026-12-11 (ADR-0005 I18 v3.6): the sharp 90 deg POLY square FAILs the main
## metric in every measured gate layout without the corner window (sector_corner_turn_deg 180; bisector gates only
## 0.7088..1.4093, 10 m legs 0.5128..1.9048, 10 m legs + bisector 0.7176..1.3855; proposals/adr-0005-i18-corner-
## metric.md). With the shipped window the steps in its four corner windows are skipped and counted in the line, and
## the best layout (10 m legs + bisector) has no FAIL left (only the inner edge ratio WARN). A layout whose sectors
## distort beyond the window (bisector gates only: the whole side-mid-to-corner sector reads off) still FAILs.
func test_sharp_square_corner_passes_the_metric_with_the_corner_window_and_fails_without() -> void:
	var turn: float = (_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg
	for leg: float in CORNER_LEGS:
		for bisector: bool in [false, true]:
			if leg == 0.0 and not bisector:
				continue
			# Arrange
			var a: CourseAuthoring = _square(leg, bisector)
			# Act
			var off: Dictionary = _check_road(a, WINDOW_OFF_DEG)
			var on: Dictionary = _check_road(a, turn)
			_show("square leg %s bisector %s window off" % [leg, bisector], off)
			_show("square leg %s bisector %s window on" % [leg, bisector], on)
			# Assert
			assert_bool(_has(off, Checks.FAIL, ["line centre", "metric", "outside [0.9, 1.1]"])).is_true()
			assert_str(String(off[Checks.PASS])).contains("; 0 main steps skipped in 0 sharp-corner windows")
			assert_int(_count(on, Checks.FAIL, "outside [0.9, 1.1]")).is_less(_count(off, Checks.FAIL, "outside [0.9, 1.1]"))
			assert_str(String(on[Checks.PASS])).contains("main steps skipped in 4 sharp-corner windows (turn over %s deg)" % turn)
			assert_str(String(on[Checks.PASS])).not_contains("; 0 main steps skipped")
			if leg > 0.0 and bisector:
				assert_array(on[Checks.FAIL]).is_empty()
				assert_str(Checks.verdict(on)).is_equal(Checks.WARN)
				assert_str(String(on[Checks.PASS])).contains("main metric 1.0000..1.0000")


## A corner just under the threshold is measured, not windowed (the window needs a turn over
## sector_corner_turn_deg): the regular nonagon (40 deg vertices) with side-mid gates only FAILs the metric under the
## shipped value exactly as with the window off (0 windows), and a copy at UNDER_NONAGON_DEG windows its 9 vertices
## and skips steps there (fewer FAILs).
func test_corner_just_under_the_threshold_is_still_measured() -> void:
	# Arrange
	var a: CourseAuthoring = _polygon(NONAGON, 0.0, false)
	# Act
	var shipped: Dictionary = _check_road(a, (_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg)
	var off: Dictionary = _check_road(a, WINDOW_OFF_DEG)
	var under: Dictionary = _check_road(a, UNDER_NONAGON_DEG)
	_show("nonagon shipped", shipped)
	_show("nonagon under", under)
	# Assert
	assert_int(_count(shipped, Checks.FAIL, "outside [0.9, 1.1]")).is_greater(0)
	assert_int(_count(shipped, Checks.FAIL, "outside [0.9, 1.1]")).is_equal(_count(off, Checks.FAIL, "outside [0.9, 1.1]"))
	assert_str(String(shipped[Checks.FAIL][0])).contains("; 0 main steps skipped in 0 sharp-corner windows")
	assert_int(_count(under, Checks.FAIL, "outside [0.9, 1.1]")).is_less(_count(off, Checks.FAIL, "outside [0.9, 1.1]"))
	var under_text: String = String(under[Checks.FAIL][0]) if not (under[Checks.FAIL] as Array).is_empty() else String(under[Checks.PASS])
	assert_str(under_text).contains("in %d sharp-corner windows (turn over %s deg)" % [NONAGON, UNDER_NONAGON_DEG])
	assert_str(under_text).not_contains("; 0 main steps skipped")


## Coverage (a) still runs inside a corner window: the square's left (outer) edge pushed EDGE_STRETCH times out FAILs
## (a) on the same samples with the window on as with it off, and the first FAIL line counts the skipped steps.
func test_coverage_still_fails_inside_a_corner_window() -> void:
	# Arrange
	var a: CourseAuthoring = _square(0.0, true)
	var course: CourseData = _build(a)
	var main: CourseRoute = course.routes[0]
	for i in main.half_left.size():
		main.half_left[i] *= EDGE_STRETCH
	var windows: PackedVector3Array = Bake.i18_corner_windows(Bake.i18_distinct(a.routes[0].points, true), main,
			(_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg)
	# Act
	var on: Dictionary = Bake.check_i18_sector_metric(_ctx(), a, course, "")
	var off: Dictionary = Bake.check_i18_sector_metric(_with_turn(_ctx(), WINDOW_OFF_DEG), a, course, "")
	# Assert: four windows of the stretched half width; (a) FAIL lines identical with and without them.
	assert_int(windows.size()).is_equal(4)
	var inside: int = 0
	var on_a: Array = []
	for m: String in on[Checks.FAIL]:
		if m.contains("outside sector"):
			on_a.append(m.get_slice(" [I18 total", 0))
	var off_a: Array = []
	for m: String in off[Checks.FAIL]:
		if m.contains("outside sector"):
			off_a.append(m.get_slice(" [I18 total", 0))
	assert_array(on_a).is_not_empty()
	assert_array(on_a).is_equal(off_a)
	# The left edge as the check samples it (lifted), and the (a) FAILs among those inside a window.
	var limits: Limits = _ctx()[Checks.CTX_LIMITS] as Limits
	var left: PackedVector3Array = Bake.i18_resample(Bake.i18_distinct(Bake.i18_edges(main)[0], true), limits.sector_sample_step_m, true)
	for p: Vector3 in left:
		var lifted: Vector3 = p + Vector3.UP * limits.sector_sample_lift_m
		if Bake.i18_in_corner_window(windows, lifted) and _has(on, Checks.FAIL, ["line left at %s" % Checks.blender(lifted), "outside sector"]):
			inside += 1
	assert_int(inside).is_greater(0)
	assert_str(String(on[Checks.FAIL][0])).contains("main steps skipped in 4 sharp-corner windows")


## The measurement behind sector_corner_turn_deg (story 069 AC6): regular polygons whose every vertex is one POLY turn
## (MEASURED_SIDES), each in four gate layouts (side mids; + bisector; + 10 m legs; + both), window off. With the
## best layout a turn up to the shipped value keeps the metric in [0.9, 1.1]; every measured turn over it FAILs in
## every layout (the window is needed exactly there). The table goes to the log (evidence ac6_corner/).
func test_single_vertex_turn_measurement_brackets_the_shipped_corner_turn() -> void:
	var shipped: float = (_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg
	for sides: int in MEASURED_SIDES:
		var turn: float = 360.0 / sides
		var best: int = -1
		for leg: float in CORNER_LEGS:
			for bisector: bool in [false, true]:
				var r: Dictionary = _check_road(_polygon(sides, leg, bisector), WINDOW_OFF_DEG)
				var fails: int = _count(r, Checks.FAIL, "outside [0.9, 1.1]")
				best = fails if best < 0 else mini(best, fails)
				print("I18 CORNER turn %.2f deg sides %d leg %s bisector %s: %s; metric FAILs %d; (a)/(c) FAILs %d" % [turn, sides,
						leg, bisector, String(r[Checks.PASS]).get_slice(" (bounds", 0), fails, r[Checks.FAIL].size() - fails])
		print("I18 CORNER turn %.2f deg best layout metric FAILs %d" % [turn, best])
		if turn > shipped:
			var on: Dictionary = _check_road(_polygon(sides, 10.0, true), shipped)
			print("I18 CORNER turn %.2f deg legs 10 + bisector WINDOW ON: %s; metric FAILs %d" % [turn,
					String(on[Checks.PASS]).get_slice(" (bounds", 0), _count(on, Checks.FAIL, "outside [0.9, 1.1]")])
		if turn <= shipped:
			assert_int(best).override_failure_message("turn %s deg" % turn).is_equal(0)
		else:
			assert_int(best).override_failure_message("turn %s deg" % turn).is_greater(0)


## D9 (ADR-0005 I18 amended v3.5): at a fork a main centre sample is located for the metric in main's own lane.
## The full search puts main samples near the fork in the branch's sectors (s on the branch's scale), which FAILs
## the metric (the pre-D9 choice; mutant D9-1 restores it); located in main's lane they pass. Coverage keeps the
## full search.
func test_fork_main_samples_are_measured_in_main_lane() -> void:
	var a: CourseAuthoring = _fork()
	var course: CourseData = _build(a)
	assert_object(course).is_not_null()
	if course == null:
		return
	var off: Dictionary = Bake.i18_off_main_sectors(course, Bake.i18_distinct(a.routes[0].points, true))
	var r: Dictionary = _check(a, course)
	_show("fork", r)
	for m: String in r[Checks.FAIL]:
		print("I18 fork FAIL line %s" % m)
	# The branch lane (fork link 0 and the branch gate's link) is off main; main's lane is not.
	assert_int(off.size()).is_equal(2)
	assert_int(_count(r, Checks.FAIL, "metric")).override_failure_message(str(r[Checks.FAIL])).is_equal(0)
	assert_str(String(r[Checks.PASS])).contains("main metric")
	assert_bool(String(r[Checks.PASS]).contains("; 0 main samples located")).is_false()


func test_not_assessed_when_i15_did_not_pass() -> void:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var r: Dictionary = _check(a, _build(a), "I15 did not pass")
	assert_str(Checks.verdict(r)).is_equal(Checks.NOT_ASSESSED)
	assert_str(Checks.verdict(_check(a, null))).is_equal(Checks.NOT_ASSESSED)


## Max reach of the shipped core vehicles: the largest bump_half_length + bump_radius (ADR-0003 section 7 step 3).
func _max_reach(vehicles: Array) -> float:
	var reach: float = 0.0
	for v: Object in vehicles:
		reach = maxf(reach, float(v.get("bump_half_length")) + float(v.get("bump_radius")))
	return reach


func test_sector_metric_bounds_times_twice_max_reach_fit_the_contact_window() -> void:
	# Arrange: the contact window is 2 x max reach + broadphase_margin (ADR-0003 section 7 step 3, 4.7 m today).
	var limits: Limits = load(Limits.CORE_PATH) as Limits
	var physics: Resource = load(KART_PHYSICS_PATH)
	var vehicles: Array = PostImport.load_vehicles()
	assert_array(vehicles).is_not_empty()
	var reach: float = _max_reach(vehicles)
	# Act
	var window: float = 2.0 * reach + float(physics.get("broadphase_margin"))
	# Assert: s may run sector_metric_max (FAIL bound) or sector_edge_metric_warn (WARN bound) units per metre.
	assert_float(limits.sector_metric_max * 2.0 * reach).is_less_equal(window)
	assert_float(limits.sector_edge_metric_warn * 2.0 * reach).is_less_equal(window)


# --- story 069 D12: an edge sample counts for (a) only on road ground ------------------------------------------

## The ctx with the edge road test inputs: the fixtures' SurfaceSet (road neutral, grass not) and build settings.
func _road_ctx() -> Dictionary:
	var ctx: Dictionary = _ctx()
	ctx[Bake.CTX_SURFACE_SET] = BF.surfaces()
	ctx[Bake.CTX_BUILD_SETTINGS] = CourseBuildSettings.new()
	return ctx


## [authoring, course, the fixture ground's query]: the dense stadium with the inner (right) edge of every arc
## sample pushed EDGE_STRETCH times out, past the road onto the grass inside the bend and outside its sectors
## (the test_track inner-corner case: the baked edge projected past the road's inner edge).
func _inner_edges_off_road() -> Array:
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var course: CourseData = _build(a)
	var q: CollisionQuery = _queries[_queries.size() - 1]
	var main: CourseRoute = course.routes[0]
	for i in main.half_right.size():
		if absf(main.pos[i].z) > STADIUM_HALF:
			main.half_right[i] *= EDGE_STRETCH
	return [a, course, q]


func test_inner_corner_edge_samples_off_the_road_are_not_tested() -> void:
	var c: Array = _inner_edges_off_road()
	# Without the road test (no query) the pushed edge samples FAIL (a): the case D12 fixes.
	var before: Dictionary = Bake.check_i18_sector_metric(_road_ctx(), c[0], c[1], "")
	assert_bool(_has(before, Checks.FAIL, ["route main line right", "outside sector", "over sector_outside_max_m 0.5"])).is_true()
	var after: Dictionary = Bake.check_i18_sector_metric(_road_ctx(), c[0], c[1], "", c[2])
	_show("d12_off_road", after)
	assert_str(Checks.verdict(after)).is_equal(Checks.PASS)
	assert_str(String(after[Checks.PASS])).contains("edge samples off the road not tested for (a)")
	assert_str(String(after[Checks.PASS])).not_contains(" 0 edge samples off the road")


func test_edge_sample_on_the_road_outside_its_sector_still_fails() -> void:
	var c: Array = _inner_edges_off_road()
	# The same pushed edges over ground that is road everywhere: every one is tested and FAILs as before.
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = PackedVector3Array()
	data.surface_of_face = PackedInt32Array()
	BF.add_patch(data, Vector3(0.0, BF.ROAD_Y, 0.0), Vector3.BACK, BF.GROUND_HALF, BF.GROUND_HALF, 0.0, 0.0, BF.ROAD_ID)
	var all_road: CollisionQuery = CollisionQuery.create(data.pack_native())
	_queries.append(all_road)
	var before: Dictionary = Bake.check_i18_sector_metric(_road_ctx(), c[0], c[1], "")
	var r: Dictionary = Bake.check_i18_sector_metric(_road_ctx(), c[0], c[1], "", all_road)
	_show("d12_on_road", r)
	assert_str(Checks.verdict(r)).is_equal(Checks.FAIL)
	assert_int(_count(r, Checks.FAIL, "route main line right")).is_equal(_count(before, Checks.FAIL, "route main line right"))
	assert_str(String(r[Checks.FAIL][0])).contains("[I18 total: 0 edge samples off the road not tested for (a); 0 main steps skipped")

# --- TD-038 (story 069 reviewer suggestions) -------------------------------------------------------------------

## Polygon sides whose every vertex turns more than the shipped 45 deg but whose metric still FAILs with the corner window
## (51.4 and 60 deg; ADR-0005 note 0099dd13, story 069 deviation): a characterization, so a change that makes them pass
## (or stop being windowed) is seen.
const STILL_FAILING_SIDES: Array[int] = [7, 6]
## How far (deg) the measured turn of the hand-built 45 deg vertex may sit from 45 (float32 points; measured 1.3e-6).
const TURN_EPS: float = 1e-4


## The rule is "turn MORE than sector_corner_turn_deg": a vertex turning exactly the threshold gets no window (a `>=`
## mutant windows it), and a threshold a hair under it does. The vertex at (100, 0) turns from +x to the +x+z diagonal;
## its measured turn is used as the threshold, so the boundary is exact whatever the float rounding of 45 (it measures
## 45.0000013 deg: the float32 points put an authored "45" a hair over the shipped value, so such a vertex IS windowed).
func test_vertex_turning_exactly_the_threshold_gets_no_corner_window() -> void:
	# Arrange
	var y: float = BF.ROAD_Y
	var pts := PackedVector3Array([Vector3(0.0, y, 0.0), Vector3(100.0, y, 0.0), Vector3(200.0, y, 100.0), Vector3(0.0, y, 100.0)])
	var turn: float = Bake.i18_vertex_turn_deg(pts, 1)
	var at_vertex := func(ws: PackedVector3Array) -> int:
		return Array(ws).filter(func(w: Vector3) -> bool: return w.x == 100.0 and w.y == 0.0).size()
	# Act
	var at: PackedVector3Array = Bake.i18_corner_windows(pts, null, turn)
	var under: PackedVector3Array = Bake.i18_corner_windows(pts, null, turn - 1e-6)
	var shipped: float = (_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg
	print("I18 TD038 exact turn %.17f shipped %s windows at=%d under=%d" % [turn, shipped, at_vertex.call(at), at_vertex.call(under)])
	# Assert
	assert_float(turn).is_equal_approx(shipped, TURN_EPS)
	assert_int(at_vertex.call(at)).override_failure_message("a vertex turning exactly %.17f deg got a window" % turn).is_equal(0)
	assert_int(at_vertex.call(under)).is_equal(1)


## Characterization: 51.4 and 60 deg regular polygons in their best measured layout (10 m legs + bisector gates) are
## windowed at every vertex under the shipped threshold and still FAIL the metric; each metric FAIL line names its
## Blender position, and that position lies within CORNER_FAIL_NEAR m of a polygon corner (the FAIL is the corner's:
## measured 9.5..10.0 m, the 10 m leg gates either side of each windowed vertex, 2026-12-14).
const CORNER_FAIL_NEAR: float = 10.5


func test_turns_of_51_and_60_deg_still_fail_the_metric_with_the_corner_window() -> void:
	var shipped: float = (_ctx()[Checks.CTX_LIMITS] as Limits).sector_corner_turn_deg
	for sides: int in STILL_FAILING_SIDES:
		# Arrange
		var rad: float = SQUARE_HALF / sin(PI / sides)
		var corners := PackedVector3Array()
		for k in sides:
			var ang: float = PI / sides + TAU * k / sides
			corners.append(Vector3(rad * cos(ang), BF.ROAD_Y, rad * sin(ang)))
		# Act
		var on: Dictionary = _check_road(_polygon(sides, 10.0, true), shipped)
		_show("td038 sides %d window on" % sides, on)
		# Assert
		assert_float(360.0 / sides).is_greater(shipped)
		var metric: Array = (on[Checks.FAIL] as Array).filter(func(m: String) -> bool: return m.contains("outside [0.9, 1.1]"))
		assert_int(metric.size()).override_failure_message("%d sides: no metric FAIL with the window" % sides).is_greater(0)
		var text: String = String(on[Checks.FAIL][0]) if not (on[Checks.FAIL] as Array).is_empty() else String(on[Checks.PASS])
		assert_str(text).contains("in %d sharp-corner windows (turn over %s deg)" % [sides, shipped])
		for m: String in metric:
			assert_str(m).contains("route main line centre at (")
			var xyz: PackedStringArray = m.get_slice(" at (", 1).get_slice(") (Blender)", 0).split(", ")
			assert_int(xyz.size()).is_equal(3)
			# Blender (x, y, z) is Godot (x, -z, y).
			var p := Vector3(float(xyz[0]), float(xyz[2]), -float(xyz[1]))
			var near: float = INF
			for c: Vector3 in corners:
				near = minf(near, Vector2(p.x - c.x, p.z - c.z).length())
			print("I18 TD038 sides %d metric FAIL %.3f m from the nearest corner: %s" % [sides, near, m])
			assert_float(near).override_failure_message("%d sides: metric FAIL %.3f m from every corner: %s" % [sides, near, m]).is_less_equal(CORNER_FAIL_NEAR)


## Steps of the 10 m legs + bisector square's main centre line the shipped corner window skips (story 069 AC6; measured
## 2026-12-14, TD-038). The test also recounts them from the sampled line, so a change to either is seen.
const SQUARE_SKIPPED_STEPS: int = 488


## A branch longer than main between the fork and the merge does not FAIL the metric (story 069 AC6 PASS case; branch
## routes are exempt, ADR-0005 I18): _fork()'s detour runs more than 1 / sector_metric_min times main's span, so on
## main's s scale its centre would read under the bound, yet no metric FAIL names the branch's centre (neither a ratio
## nor "outside every sector of main's lanes", the metric's own FAIL) and no metric FAIL is left at all. The fixture's
## coverage (a) FAILs (detour samples up to 1.3 m outside sector 3>5, edges without a road test) are not the metric
## and are left as test_fork_main_samples_are_measured_in_main_lane leaves them.
func test_branch_longer_than_main_does_not_fail_the_metric() -> void:
	# Arrange
	var a: CourseAuthoring = _fork()
	var course: CourseData = _build(a)
	assert_object(course).is_not_null()
	if course == null:
		return
	var limits: Limits = _ctx()[Checks.CTX_LIMITS] as Limits
	var branch_len: float = 0.0
	for route: CourseAuthoring.Route in a.routes:
		if route.id == BRANCH_ID:
			branch_len = Bake.i18_length(route.points, false)
	var main_span: float = 2.0 * FORK_STEP
	# Act
	var r: Dictionary = _check(a, course)
	_show("td038 long branch", r)
	print("I18 TD038 branch %.3f m over main %.3f m (ratio %.4f)" % [branch_len, main_span, main_span / branch_len])
	# Assert: the fixture is a branch longer than main by more than the metric allows, and nothing FAILs on it.
	assert_float(main_span / branch_len).is_less(limits.sector_metric_min)
	var branch_metric: Array = (r[Checks.FAIL] as Array).filter(func(m: String) -> bool:
		return m.contains("route %s line centre" % BRANCH_ID) and (m.contains("metric") or m.contains("main's lanes")))
	assert_array(branch_metric).is_empty()
	assert_int(_count(r, Checks.FAIL, "metric")).override_failure_message(str(r[Checks.FAIL])).is_equal(0)


## An I18 (c) grid FAIL line names the pose's Blender position ((x, -z, y) of the Godot origin, Checks.blender()),
## right after the slot: "grid slot 0 at (x, y, z) (Blender): ...".
func test_grid_fail_line_names_the_blender_position_of_the_pose() -> void:
	# Arrange
	var a: CourseAuthoring = _stadium(DENSE_ARC_STEP)
	var course: CourseData = _build(a)
	course.grid_pose[0].origin.x += GRID_SHIFT
	var gp: Vector3 = course.grid_pose[0].origin
	var godot_text: String = "(%.3f, %.3f, %.3f)" % [gp.x, gp.y, gp.z]
	# Act
	var r: Dictionary = _check(a, course)
	# Assert: the Godot and Blender forms differ for this pose, and the line carries the Blender one.
	assert_str(Checks.blender(gp)).is_not_equal(godot_text)
	assert_bool(_has(r, Checks.FAIL, ["grid slot 0 at %s (Blender): " % Checks.blender(gp), "outside its baked sector"])) \
			.override_failure_message(str(r[Checks.FAIL])).is_true()


## The skipped-step count in the I18 line is the number of main centre steps with either end in a corner window:
## recounted here from the sampled line (i18_resample of the authored main, lifted, and the closing step) and
## pinned to SQUARE_SKIPPED_STEPS for the 10 m legs + bisector square under the shipped window.
func test_skipped_step_count_is_the_steps_with_an_end_in_a_corner_window() -> void:
	# Arrange
	var a: CourseAuthoring = _square(10.0, true)
	var course: CourseData = _build(a)
	var q: CollisionQuery = _queries[_queries.size() - 1]
	var limits: Limits = _ctx()[Checks.CTX_LIMITS] as Limits
	var main_line: PackedVector3Array = Bake.i18_distinct(a.routes[0].points, true)
	var windows: PackedVector3Array = Bake.i18_corner_windows(main_line, course.routes[0], limits.sector_corner_turn_deg)
	var step: float = limits.sector_sample_step_m
	var samples: PackedVector3Array = Bake.i18_resample(main_line, step, true)
	var n: int = samples.size()
	var total: float = Bake.i18_length(main_line, true)
	var lift: Vector3 = Vector3.UP * limits.sector_sample_lift_m
	var expected: int = 0
	for i in range(1, n + 1):
		var dw: float = step if i < n else total - step * (n - 1)
		var inside: bool = Bake.i18_in_corner_window(windows, samples[i % n] + lift) \
				or Bake.i18_in_corner_window(windows, samples[i - 1] + lift)
		expected += 1 if dw > Bake.I18_MIN_PIECE_M and inside else 0
	# Act
	var r: Dictionary = Bake.check_i18_sector_metric(_with_turn(_road_ctx(), limits.sector_corner_turn_deg), a, course, "", q)
	var text: String = String(r[Checks.FAIL][0]) if not (r[Checks.FAIL] as Array).is_empty() else String(r[Checks.PASS])
	print("I18 TD038 skipped steps expected %d (pinned %d); %s" % [expected, SQUARE_SKIPPED_STEPS, text])
	# Assert
	assert_int(windows.size()).is_equal(4)
	assert_int(expected).is_equal(SQUARE_SKIPPED_STEPS)
	assert_str(text).contains("; %d main steps skipped in 4 sharp-corner windows (turn over %s deg)" % [expected, limits.sector_corner_turn_deg])
