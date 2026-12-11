extends GdUnitTestSuite
## Core-rebuild story 034: the course half of tools/legacy_test_bake.gd (ADR-0004 section 15 consumer 1) and the
## generator-course equivalence oracle (ADR-0004 Validation Criteria "Equivalence"; Course Data AC1, AC10).
##
## In-process part: the shared stadium fixture (tests/integration/course/course_fixture_docs.gd) in the extractor's JSON
## format (two 130 m straights, the line on the first, a branch off the back straight over a checkpoint) is baked (tools/legacy_test_bake.gd bake_doc), queried through
## CollisionBootCheck.checked_query, authored and built (build_course), then CourseProgress is driven along its centre
## lines. Real-track part: the collision bake of Castle Circuit and Dungeon Depths takes about 100 s each, past the
## per-test timeout, so (story 026 precedent) the oracle runs outside gdUnit (tools/course_equivalence.gd, inside the
## Godot lock) and this suite reads its retained outputs under production/qa/evidence/core-rebuild-story-034/.

const Bake = preload("res://tools/legacy_test_bake.gd")
const Oracle = preload("res://tools/course_equivalence.gd")
## Shared fork-lane tables (ADR-0004 v3.5 section 4 Lanes).
const FL = preload("res://tests/unit/course/fork_lane_fixtures.gd")
## The shared stadium fixture (story 035; coordinator decision D8 Q4: this suite uses it, not a copy).
const Docs = preload("res://tests/integration/course/course_fixture_docs.gd")
## Story 066 guard: refuses a stale dogworks_core DLL.
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## Retained oracle runs (coordinator decision D8 Q1/Q2), each stamped with its inputs (Oracle.stamp()). Owner decision
## D14 (2026-12-11): both tracks build at HEAD with Dungeon's checkpoint override, so the run of record for both is the
## D14 run (oracle/: normal; three_laps/: AC10), checked fresh with no accepted differences.
const D14_DIR: String = "res://production/qa/evidence/core-rebuild-story-034/lanes/d14"
## The newest run per track: its oracle directory and its three-laps directory.
const RUN_DIR: Dictionary = {"castle_circuit": D14_DIR + "/oracle", "dungeon_depths": D14_DIR + "/oracle"}
const THREE_LAPS_RUN_DIR: Dictionary = {"castle_circuit": D14_DIR + "/three_laps", "dungeon_depths": D14_DIR + "/three_laps"}
## Owner decision D14: the checkpoint indices Dungeon's override row moves (index 1 to its hall fork gate, index 8 to its
## lava_gap merge gate), as recorded in the build's stats line.
const D14_DUNGEON_INDICES: Array = [1, 8]
const TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
const SOLO_TRACES: PackedStringArray = ["solo_castle_circuit_bike", "solo_castle_circuit_cart", "solo_dungeon_depths_bike",
		"solo_dungeon_depths_cart"]
const BOTS_TRACES: PackedStringArray = ["bots_castle_circuit", "bots_dungeon_depths"]

## s is the 2D centre-line arc length; flat, so 2D = 3D up to float rounding).
const DRIVE_STEP: float = 0.4
## The branch drive starts this far (m) up main before the fork and ends this far past the merge.
const DRIVE_LEAD: float = 15.0
const FIXTURE_S_TOL: float = 0.05
## Branch drive, fork mouth (coordinator decision D3, story 034): the largest outside (m) of main's corridor at the tick
## the cursor leaves main. Derived, not tuned: main's corridor on the back straight is the band |z - 2R| <= the main gate
## half width, whose outside is 1-Lipschitz in position; ADR-0004 step 2b moves the cursor on the first tick that outside
## is > 0 (a tie with C keeps C), and the tick before it was 0, so at the switch it is at most one tick's travel.
const SWITCH_OUTSIDE_MAX: float = DRIVE_STEP
## Float compare for "main's outside is 0" (m); not tuning.
const OUTSIDE_EPS: float = 1e-4
## gate_s of a gate against the oracle's frozen s (m) on the flat fixture.
const GATE_S_TOL: float = 0.01

var _surfaces: SurfaceSet
var _walls: WallAttrSet
var _query: CollisionQuery = null
var _runtime: CourseRuntime = null
## Where _drive_error saw its largest error (for the failure message).
var _worst_at: String = ""


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)


func after_test() -> void:
	if _query != null:
		_query.dispose()
		_query = null
	if _runtime != null:
		_runtime.dispose()
		_runtime = null


# --- fixture -----------------------------------------------------------------------------------------------------------

## Bakes the fixture and builds its course (the query stays in _query for after_test).
func _build() -> Bake.CourseBuild:
	var doc: Dictionary = Docs.fixture_doc()
	var baked: Bake.BakeResult = Bake.bake_doc(doc, _surfaces, _walls)
	assert_str(baked.problem).is_empty()
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	return Bake.build_course(doc, baked, _query, _surfaces)


## Drives a CourseProgress along [param pts] (relocated at the first point, then one progress call every DRIVE_STEP m)
## and returns the largest |s - frozen s|, the frozen s lerped per segment from [param s_pts] (one per point, unwrapped).
## _worst_at says where.
func _drive_error(cb: Bake.CourseBuild, pts: PackedVector2Array, s_pts: PackedFloat64Array) -> float:
	var worst: float = 0.0
	var ticks: Array[Dictionary] = _drive_ticks(cb, pts, s_pts)
	var lap: float = _runtime.lap_length()
	for t: Dictionary in ticks:
		var e: float = absf(Oracle.wrap_m(float(t["s"]) - float(t["frozen"]), lap))
		if e > worst:
			worst = e
			_worst_at = _tick_text(t)
	return worst


## One line for a failure message about tick [param t] of _drive_ticks.
static func _tick_text(t: Dictionary) -> String:
	var q: Vector2 = t["q"]
	return "tick %d (%.2f, %.2f): s %.3f, expected s %.3f, distance %.3f, gate %d link %d, off course %s" % [int(t["tick"]), q.x,
			q.y, float(t["s"]), float(t["frozen"]), float(t["distance"]), int(t["gate"]), int(t["link"]), t["off"]]


## The drive of _drive_error, one Dictionary per progress call: tick, q (Vector2), frozen (the expected s lerped from
## [param s_pts]), s, distance, gate, link, off (off course). Leaves the runtime in _runtime.
func _drive_ticks(cb: Bake.CourseBuild, pts: PackedVector2Array, s_pts: PackedFloat64Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var course: CourseData = cb.result.course
	assert_str(str(CourseRuntime.validate_packed(course.pack_native()))).is_empty()
	_runtime = CourseRuntime.create(course.pack_native())
	assert_object(_runtime).is_not_null()
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	assert_str(_runtime.reload_config(tuning.pack_native())).is_empty()
	var p: CourseProgress = CourseProgress.new()
	assert_bool(_runtime.init_grid_progress(p, 0)).is_true()
	var last: Vector3 = Vector3(pts[0].x, 0.0, pts[0].y)
	assert_bool(_runtime.relocate_search(p, last)).is_true()
	var tick: int = 0
	for i in pts.size() - 1:
		var seg: float = pts[i].distance_to(pts[i + 1])
		var k: float = 0.0
		while k < seg:
			var f: float = k / seg
			var q: Vector2 = pts[i].lerp(pts[i + 1], f)
			var pos: Vector3 = Vector3(q.x, 0.0, q.y)
			_runtime.progress(p, pos, pos.distance_to(last), true, tick, 0)
			last = pos
			tick += 1
			out.append({"tick": tick - 1, "q": q, "frozen": lerpf(s_pts[i], s_pts[i + 1], f), "s": p.get_s(),
					"distance": p.get_distance(), "gate": p.get_gate(), "link": p.get_link(), "off": p.is_off_course()})
			k += DRIVE_STEP
	return out


## Half width (m) of the main gates on the back straight between the branch mouths: main's corridor there is the band
## |z - 2R| <= this.
static func _back_straight_main_half(cb: Bake.CourseBuild) -> float:
	var course: CourseData = cb.result.course
	var half: float = INF
	for g in course.gate_count():
		var o: Vector3 = course.gate_xform[g].origin
		if cb.gate_route[g] == "main" and absf(o.z - 2.0 * Docs.RADIUS) < Docs.HALF_WIDTH and o.x > Docs.BRANCH_TO and o.x < Docs.BRANCH_FROM:
			half = minf(half, course.gate_half[g].x)
	return half


# --- in-process: the fixture -----------------------------------------------------------------------------------------

func test_fixture_course_builds_with_no_fail_or_not_assessed() -> void:
	# Arrange / Act
	var cb: Bake.CourseBuild = _build()
	# Assert
	assert_str(cb.problem).is_empty()
	var bad: PackedStringArray = PackedStringArray()
	for line in cb.result.lines:
		if line.verdict == CourseCheckLine.Verdict.FAIL or line.verdict == CourseCheckLine.Verdict.NOT_ASSESSED:
			bad.append(line.text())
	assert_array(Array(bad)).is_empty()
	assert_bool(cb.result.ok()).is_true()
	assert_int(cb.result.course.grid_pose.size()).is_equal(CourseData.GRID_SLOTS)


func test_fixture_branch_key_gate_shares_the_main_key_group() -> void:
	# Arrange
	var cb: Bake.CourseBuild = _build()
	var lap: float = float(Docs.fixture_doc()["main_length"])
	var key_s: float = lap * Docs.CHECKPOINT_FRACTIONS[1]
	# Act
	var main_group: int = -1
	var branch_groups: PackedInt32Array = PackedInt32Array()
	for g in cb.authoring.gates:
		if g.key and cb.gate_route[g.index] == "main" and absf(cb.gate_frozen_s[g.index] - key_s) < Bake.COURSE_GATE_MIN_GAP_M:
			main_group = g.group
		if g.key and cb.gate_route[g.index] == "bulge":
			branch_groups.append(g.group)
	# Assert
	assert_int(main_group).is_greater(0)
	assert_array(Array(branch_groups)).is_equal([main_group])
	assert_array(Array(cb.result.course.key_groups)).contains([main_group])


func test_fixture_gate_s_matches_the_frozen_linear_mapping() -> void:
	# Arrange
	var cb: Bake.CourseBuild = _build()
	var course: CourseData = cb.result.course
	# Act
	var worst: float = 0.0
	var where: String = ""
	for i in course.gate_count():
		var e: float = absf(Oracle.wrap_m(course.gate_s[i] - cb.gate_frozen_s[i], course.lap_length))
		if e > worst:
			worst = e
			where = "gate %d on %s: gate_s %.4f, frozen s %.4f" % [i, cb.gate_route[i], course.gate_s[i], cb.gate_frozen_s[i]]
	# Assert
	assert_float(worst).override_failure_message("worst %.4f m at %s" % [worst, where]).is_less_equal(GATE_S_TOL)


func test_fixture_main_line_drive_follows_frozen_s() -> void:
	# Arrange
	var cb: Bake.CourseBuild = _build()
	var pts: PackedVector2Array = Docs._main_points()
	pts.append(pts[0])
	var s_pts: PackedFloat64Array = PackedFloat64Array(Docs._cumulative(Docs._main_points(), true))
	# Act
	var worst: float = _drive_error(cb, pts, s_pts)
	# Assert
	assert_float(worst).override_failure_message("worst %.3f m at %s" % [worst, _worst_at]).is_less_equal(FIXTURE_S_TOL)


## Coordinator decision D3 (2026-12-11, story 034; TD-029): the expectation follows the accepted ADR-0004 v3.5 step 2b.
## Past the fork mouth the branch and main overlap for about 10 m: both corridors contain the kart, main's outside is 0,
## and a tie keeps C, so the cursor stays on main there and s is main's s (the frozen code switched at the mouth; the old
## expectation, linear branch s from the mouth, failed at 0.766 m in that overlap). So: (1) while the cursor is on main,
## main's corridor contains the kart, s follows main's s and distance follows s, continuous and non-decreasing; (2) the
## switch happens at the edge of the overlap, main's outside in (0, SWITCH_OUTSIDE_MAX]; (3) from the switch on, s is the
## linear branch s within FIXTURE_S_TOL (0.05 m, not loosened) up to the merge sector. Coordinator decision D4
## (2026-12-11): in the merge sector (branch-end gate to main gate, two non-parallel gates) the accepted ADR-0004
## interpolation of t gives up to 0.409 m against the linear branch s, which ADR-0005 v3.4 I18 accepts (s per metre in
## [sector_metric_min, sector_metric_max] in every sector). So there distance is non-decreasing; past the merge gate s
## is main's s within FIXTURE_S_TOL again, for DRIVE_LEAD. Coordinator decision D5 (2026-12-11) corrects D4's growth
## bound: the reference does not advance 1 per metre (the linear branch s advances r = span / branch arc, about 0.894,
## because main's span is spread over the longer branch arc), so on each step the error may grow by at most
## max(sector_metric_max - r, r - sector_metric_min) x the step, r measured from the reference itself on that step (the
## linear branch rate on the branch, 1 on main), both metric bounds read from the shipped track_import_limits.tres.
func test_fixture_branch_drive_stays_on_main_in_the_overlap_then_follows_the_linear_branch_s() -> void:
	# Arrange
	var cb: Bake.CourseBuild = _build()
	var branch: PackedVector2Array = Docs._branch_points()
	var cum: Array = Docs._cumulative(branch, false)
	var s_in: float = Docs._back_s(Docs.BRANCH_FROM)
	var span: float = Docs._back_s(Docs.BRANCH_TO) - s_in
	var pts: PackedVector2Array = PackedVector2Array([Vector2(Docs.BRANCH_FROM + DRIVE_LEAD, 2.0 * Docs.RADIUS)])
	var s_pts: PackedFloat64Array = PackedFloat64Array([s_in - DRIVE_LEAD])
	for i in branch.size():
		pts.append(branch[i])
		s_pts.append(s_in + float(cum[i]) / float(cum[cum.size() - 1]) * span)
	pts.append(Vector2(Docs.BRANCH_TO - DRIVE_LEAD, 2.0 * Docs.RADIUS))
	s_pts.append(Docs._back_s(Docs.BRANCH_TO) + DRIVE_LEAD)
	var main_half: float = _back_straight_main_half(cb)
	# Act
	var ticks: Array[Dictionary] = _drive_ticks(cb, pts, s_pts)
	var lap: float = _runtime.lap_length()
	# Assert
	assert_float(main_half).is_less(INF)
	var sw: int = -1
	for i in ticks.size():
		if cb.gate_route[int(ticks[i]["gate"])] == "bulge":
			sw = i
			break
	assert_int(sw).override_failure_message("the cursor never left main").is_greater(0)
	if sw <= 0:
		return
	# (1) The overlap: every tick before the switch.
	var offset: float = float(ticks[0]["distance"]) - float(ticks[0]["s"])
	var worst_out: float = 0.0
	var worst_main: float = 0.0
	var worst_drift: float = 0.0
	var drops: int = 0
	var where: String = ""
	for i in sw:
		var t: Dictionary = ticks[i]
		var q: Vector2 = t["q"]
		worst_out = maxf(worst_out, _main_outside(q, main_half))
		var e: float = absf(Oracle.wrap_m(float(t["s"]) - Docs._back_s(q.x), lap))
		if e > worst_main:
			worst_main = e
			where = _tick_text(t)
		worst_drift = maxf(worst_drift, absf(float(t["distance"]) - float(t["s"]) - offset))
		if i > 0 and float(t["distance"]) < float(ticks[i - 1]["distance"]):
			drops += 1
	assert_float(worst_out).override_failure_message("cursor on main with main's outside %.3f m" % worst_out).is_less_equal(OUTSIDE_EPS)
	assert_float(worst_main).override_failure_message("main s off by %.3f m at %s" % [worst_main, where]).is_less_equal(FIXTURE_S_TOL)
	assert_float(worst_drift).override_failure_message("distance left s by %.3f m" % worst_drift).is_less_equal(FIXTURE_S_TOL)
	assert_int(drops).override_failure_message("distance decreased on %d ticks" % drops).is_equal(0)
	# (2) The switch, at the edge of the overlap.
	var out_sw: float = _main_outside(ticks[sw]["q"], main_half)
	assert_float(out_sw).override_failure_message("switch at %s, main outside %.3f m" % [_tick_text(ticks[sw]), out_sw]).is_greater(0.0)
	assert_float(out_sw).override_failure_message("switch at %s, main outside %.3f m" % [_tick_text(ticks[sw]), out_sw]) \
			.is_less_equal(SWITCH_OUTSIDE_MAX)
	# (3) From the switch on (coordinator decision D4): the branch, the merge sector, then main.
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	var metric_min: float = limits.sector_metric_min
	var metric_max: float = limits.sector_metric_max
	var r_branch: float = span / float(cum[cum.size() - 1])
	var course: CourseData = cb.result.course
	var worst: float = 0.0
	var merge_ticks: int = 0
	var main_ticks: int = 0
	var merge_drops: int = 0
	var worst_excess: float = -INF
	var worst_after: float = 0.0
	var where_merge: String = ""
	var where_after: String = ""
	var entry_err: float = 0.0
	var travelled: float = 0.0
	var allowed: float = 0.0
	var phase: int = 0
	for i in range(sw, ticks.size()):
		var t: Dictionary = ticks[i]
		var e: float = absf(Oracle.wrap_m(float(t["s"]) - float(t["frozen"]), lap))
		var in_merge: bool = _is_merge_sector(cb, course, int(t["gate"]), int(t["link"]))
		if phase == 0 and in_merge:
			phase = 1
			entry_err = absf(Oracle.wrap_m(float(ticks[i - 1]["s"]) - float(ticks[i - 1]["frozen"]), lap))
		elif phase == 1 and not in_merge:
			phase = 2
		if phase == 0:
			# The branch: the linear branch s within FIXTURE_S_TOL (0.05 m, not loosened).
			if e > worst:
				worst = e
				where = _tick_text(t)
		elif phase == 1:
			# The merge sector (D5): distance non-decreasing, and on each step the error grows by at most
			# max(sector_metric_max - r, r - sector_metric_min) x the step, r the reference's s per metre on that step
			# (ADR-0005 v3.4 I18 bounds our rate to [sector_metric_min, sector_metric_max]).
			merge_ticks += 1
			var step: float = (t["q"] as Vector2).distance_to(ticks[i - 1]["q"] as Vector2)
			travelled += step
			if step > 0.0:
				var r: float = absf(Oracle.wrap_m(float(t["frozen"]) - float(ticks[i - 1]["frozen"]), lap)) / step
				allowed += maxf(metric_max - r, r - metric_min) * step
			if float(t["distance"]) < float(ticks[i - 1]["distance"]):
				merge_drops += 1
			var excess: float = e - entry_err - allowed
			if excess > worst_excess:
				worst_excess = excess
				where_merge = "%s, error %.3f m, entry error %.3f m, travelled %.3f m, allowed %.3f m" % [_tick_text(t), e,
						entry_err, travelled, allowed]
		else:
			# Past the merge gate: main s within FIXTURE_S_TOL again.
			# A cursor that is not on a main gate here counts as an infinite error.
			main_ticks += 1
			var e_main: float = e if _route_of(cb, int(t["gate"])) == "main" else INF
			if e_main > worst_after:
				worst_after = e_main
				where_after = _tick_text(t)
	assert_float(worst).override_failure_message("branch: worst %.3f m at %s" % [worst, where]).is_less_equal(FIXTURE_S_TOL)
	assert_int(merge_ticks).override_failure_message("the cursor never entered the merge sector").is_greater(0)
	assert_int(merge_drops).override_failure_message("distance decreased on %d merge-sector ticks" % merge_drops).is_equal(0)
	assert_float(worst_excess).override_failure_message("merge sector: error grew past the I18 bound by %.3f m at %s" % [worst_excess,
			where_merge]).is_less_equal(0.0)
	assert_int(main_ticks).override_failure_message("no tick past the merge gate").is_greater(0)
	assert_float(worst_after).override_failure_message("past the merge: worst %.3f m at %s" % [worst_after, where_after]) \
			.is_less_equal(FIXTURE_S_TOL)
	print("D5 merge sector: %d ticks, metric [%.3f, %.3f], linear branch r %.4f /m, worst excess %.4f m at %s; past the merge %d ticks, worst %.4f m"
			% [merge_ticks, metric_min, metric_max, r_branch, worst_excess, where_merge, main_ticks, worst_after])
	print("D3 branch drive: switch at %s, main outside %.4f m; overlap ticks %d" % [_tick_text(ticks[sw]), out_sw, sw])


## The route id of gate [param g].
static func _route_of(cb: Bake.CourseBuild, g: int) -> String:
	return str(cb.gate_route[g])


## True when the sector (gate [param g], link [param link]) is the merge sector: a branch gate whose link leads to a main
## gate (the fixture's single branch-end gate to main).
static func _is_merge_sector(cb: Bake.CourseBuild, course: CourseData, g: int, link: int) -> bool:
	if _route_of(cb, g) == "main":
		return false
	var k: int = course.gate_next_start[g] + link
	if link < 0 or k >= course.gate_next_start[g + 1]:
		return false
	return _route_of(cb, course.gate_next[k]) == "main"


## Outside (m) of main's corridor on the back straight at [param q].
static func _main_outside(q: Vector2, main_half: float) -> float:
	return maxf(0.0, absf(q.y - 2.0 * Docs.RADIUS) - main_half)


func test_fixture_native_fork_lanes_match_the_shared_fixture() -> void:
	# Arrange
	var cb: Bake.CourseBuild = _build()
	# Act
	_runtime = CourseRuntime.create(cb.result.course.pack_native())
	# Assert
	assert_object(_runtime).is_not_null()
	assert_array(FL.as_plain(_runtime.fork_lanes())).is_equal(FL.as_plain(FL.FIXTURE_STADIUM))


# --- retained real-track outputs ---------------------------------------------------------------------------------------

func _json(path: String) -> Dictionary:
	return Bake.load_doc(path)


## Fails "stale evidence" when the input stamp [param recorded] of retained run [param name] no longer matches the
## files now (Oracle.stamp()): a changed, added or removed input. No difference is accepted (owner decision D14 retired the
## D6 run on the pre-dc55cef3 builder files).
func _assert_fresh(name: String, recorded: Dictionary) -> void:
	var now: Dictionary = Oracle.stamp()
	var hint: String = "; re-run tools/course_equivalence.gd (story 034 evidence README, D8 Q1)"
	assert_bool(recorded.is_empty()).override_failure_message("stale evidence: %s carries no input stamp%s" % [name, hint]).is_false()
	var keys: Array = recorded.keys()
	keys.sort()
	var now_keys: Array = now.keys()
	now_keys.sort()
	assert_array(keys).override_failure_message("stale evidence: %s: the input file set changed%s" % [name, hint]).is_equal(now_keys)
	for path: String in now.keys():
		assert_str(str(recorded.get(path, "none"))).override_failure_message(
				"stale evidence: %s: %s differs from the file now%s" % [name, path, hint]).is_equal(str(now[path]))


## The summary of track [param id]'s newest run, checked fresh.
func _fresh_summary(id: String) -> Dictionary:
	var summary: Dictionary = _json(str(RUN_DIR[id]).path_join("summary.json"))
	_assert_fresh("%s summary.json" % RUN_DIR[id], summary.get("stamp", {}))
	return summary


## The traces (solo and bots) of track [param id].
static func _traces_of(id: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for trace in SOLO_TRACES + BOTS_TRACES:
		if trace.contains(id):
			out.append(trace)
	return out


func test_real_tracks_build_with_no_fail_or_not_assessed() -> void:
	for id in TRACKS:
		# Arrange
		var summary: Dictionary = _fresh_summary(id)
		var text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(str(RUN_DIR[id]).path_join("%s_build.txt" % id)))
		# Act / Assert
		assert_bool(bool(summary["tracks"][id]["build_ok"])).override_failure_message(id).is_true()
		assert_str(text).contains("PASS gate_sectors")
		assert_str(text).not_contains("\nFAIL ")
		assert_str(text).not_contains("\nNOT_ASSESSED ")


func test_real_tracks_at_head_dungeon_builds_with_lane_key_separation_passing_under_the_d14_override() -> void:
	# Arrange: the D14 run at HEAD (no accepted differences; it replaced the story-061 tripwire).
	var summary: Dictionary = _fresh_summary("dungeon_depths")
	var text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(
			str(RUN_DIR["dungeon_depths"]).path_join("dungeon_depths_build.txt")))
	var stats: Dictionary = summary["tracks"]["dungeon_depths"]["stats"]
	# Act / Assert: the override was applied (indices 1 and 8) and every CourseBuilder line passes, lane_key_separation
	# included (Course Data AC1 on Dungeon).
	var applied: Array = (stats.get("checkpoint_override", []) as Array).map(func(v: Variant) -> int: return int(v))
	assert_array(applied).is_equal(D14_DUNGEON_INDICES)
	assert_bool(bool(summary["tracks"]["dungeon_depths"]["build_ok"])).is_true()
	assert_str(text).contains("\nPASS lane_key_separation ")
	assert_str(text).not_contains("\nFAIL ")
	assert_str(text).not_contains("\nNOT_ASSESSED ")
	# Castle carries no override (its stats have no checkpoint_override key).
	assert_bool((summary["tracks"]["castle_circuit"]["stats"] as Dictionary).has("checkpoint_override")).is_false()


func test_d14_checkpoint_override_row_lists_only_dungeon_indices_1_and_8_with_a_reason() -> void:
	# Arrange
	var table: Dictionary = _json(Bake.WAIVER_PATH)["legacy_waivers"][Bake.CHECKPOINT_OVERRIDE_KEY]
	var rows: Array = table.keys().filter(func(k: String) -> bool: return not k.begins_with("_"))
	# Act / Assert
	assert_array(rows).is_equal(["dungeon_depths"])
	var row: Dictionary = table["dungeon_depths"]
	var keys: Array = (row["set"] as Dictionary).keys().map(func(k: String) -> int: return int(k))
	keys.sort()
	assert_array(keys).is_equal(D14_DUNGEON_INDICES)
	assert_str(str(row["reason"]).strip_edges()).is_not_empty()
	assert_str(str(row["decision"])).contains("D14")
	# The table as shipped is well formed: building any track id with it raises no problem.
	for id in ["castle_circuit", "", "dungeon_depths_fixture"]:
		assert_str(Bake.checkpoint_doc(Docs.fixture_doc(), id, _json(Bake.WAIVER_PATH)["legacy_waivers"]).problem).is_empty()


func test_fixture_course_is_byte_identical_with_and_without_the_checkpoint_override_for_an_unlisted_track() -> void:
	# Arrange: the shipped table, applied as for Castle (an unlisted track), against the fixture built without the
	# feature; then a table that does list the track, to show the comparison sees a moved checkpoint.
	var doc: Dictionary = Docs.fixture_doc()
	var waivers: Dictionary = _json(Bake.WAIVER_PATH)["legacy_waivers"]
	var baked: Bake.BakeResult = Bake.bake_doc(doc, _surfaces, _walls)
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	_query = checked.query
	var cps: Array = doc["checkpoint_s"]
	var listed: Dictionary = {Bake.CHECKPOINT_OVERRIDE_KEY: {"castle_circuit": {"set": {"0": float(cps[0]) + 3.0},
			"frozen": {"0": cps[0]}, "reason": "test", "decision": "test"}}}
	# Act
	var off: PackedByteArray = _course_bytes(doc, baked)
	var castle: Bake.CheckpointDoc = Bake.checkpoint_doc(doc, "castle_circuit", waivers)
	var on: PackedByteArray = _course_bytes(castle.doc, baked)
	var moved: Bake.CheckpointDoc = Bake.checkpoint_doc(doc, "castle_circuit", listed)
	# Assert
	assert_str(castle.problem).is_empty()
	assert_bool(var_to_bytes(castle.doc) == var_to_bytes(doc)).is_true()
	assert_int(off.size()).is_greater(0)
	assert_bool(on == off).override_failure_message("the unlisted track's course changed with the override").is_true()
	assert_str(moved.problem).is_empty()
	assert_bool(_course_bytes(moved.doc, baked) == off).override_failure_message("a listed row did not move a gate").is_false()


## The packed native course (CourseData.pack_native) the oracle authors from [param doc], as bytes; empty when the
## builder refuses it.
func _course_bytes(doc: Dictionary, baked: Bake.BakeResult) -> PackedByteArray:
	var cb: Bake.CourseBuild = Bake.CourseBuild.new()
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	var vehicles: Array[VehicleStats] = []
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		vehicles.append(KartDataLoader.load_vehicle(path, config))
	var movers: Array[MoverDef] = []
	movers.assign(baked.data.movers)
	var ctx: CourseBuildContext = CourseBuildContext.make(_surfaces, vehicles, movers)
	var settings: CourseBuildSettings = Bake.legacy_settings("")
	var a: CourseAuthoring = Bake.course_authoring(doc, baked, _query, ctx, settings, cb)
	if a == null:
		return PackedByteArray()
	var result: CourseBuildResult = CourseBuilder.new().build(a, _query, settings, ctx)
	if not result.ok():
		return PackedByteArray()
	return var_to_bytes(result.course.pack_native())


func test_real_tracks_solo_traces_within_the_recorded_tolerance() -> void:
	# Arrange
	var tol: float = float(_json(Oracle.TOLERANCE_PATH)["solo_norm_error_max_m"])
	# Act / Assert
	assert_float(tol).is_greater(0.0)
	for id in TRACKS:
		_fresh_summary(id)
		for trace in _traces_of(id):
			if trace.begins_with("solo"):
				var res: Dictionary = _json(str(RUN_DIR[id]).path_join("%s.json" % trace))
				assert_float(float(res["max_norm_m"])).override_failure_message(trace).is_less_equal(tol)


func test_real_tracks_native_fork_lanes_match_the_shared_fixture() -> void:
	# Arrange
	var expected: Dictionary = {"castle_circuit": FL.CASTLE_CIRCUIT, "dungeon_depths": FL.DUNGEON_DEPTHS}
	# Act / Assert: the oracle writes CourseRuntime.fork_lanes() of each built track.
	for id in TRACKS:
		var summary: Dictionary = _fresh_summary(id)
		assert_bool(summary["tracks"][id].has("fork_lanes")).is_true()
		assert_array(FL.plain_from_json(summary["tracks"][id].get("fork_lanes", []))).is_equal(FL.as_plain(expected[id]))


func test_real_tracks_lap_counts_match_exactly() -> void:
	# Arrange / Act / Assert
	for id in TRACKS:
		_fresh_summary(id)
		for trace in _traces_of(id):
			var res: Dictionary = _json(str(RUN_DIR[id]).path_join("%s.json" % trace))
			assert_bool(bool(res["laps_exact"])).override_failure_message(trace).is_true()
			for kart in res["karts"].keys():
				assert_array(res["karts"][kart]["laps"]).is_equal(res["karts"][kart]["golden_laps"])


func test_first_corner_waiver_applies_only_to_the_listed_legacy_tracks_and_the_builder_default_is_unchanged() -> void:
	# Arrange
	var shipped: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var listed: Dictionary = _json(Bake.WAIVER_PATH)["legacy_waivers"]["first_corner_min_m"]
	# Act / Assert: the builder's own default and the shipped resource stay at 60 m (GDD 3.5.5 rule 2).
	assert_float(CourseBuildSettings.new().first_corner_min_m).is_equal(60.0)
	assert_float(shipped.first_corner_min_m).is_equal(60.0)
	# Only the two frozen tracks are listed, each below the 60 m default, and the bake applies exactly those values.
	assert_array(listed.keys()).contains_exactly_in_any_order(Array(TRACKS))
	for id in TRACKS:
		assert_float(float(listed[id])).is_less(60.0)
		assert_float(Bake.legacy_settings(id).first_corner_min_m).is_equal(float(listed[id]))
	# An unlisted track, a fixture (empty id) and a name that merely contains a listed one get the shipped value.
	for other in ["", "mvp_cup_1", "castle_circuit_2", "Castle_Circuit"]:
		assert_float(Bake.legacy_first_corner_min_m(other)).is_equal(-1.0)
		assert_float(Bake.legacy_settings(other).first_corner_min_m).is_equal(60.0)
	# The shipped resource object itself was not modified by the copies.
	assert_float((load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings).first_corner_min_m).is_equal(60.0)


func test_real_tracks_three_main_line_laps_give_laps_one_to_four() -> void:
	# Arrange / Act / Assert: the D14 run of both tracks at HEAD, checked fresh.
	for id in TRACKS:
		var path: String = str(THREE_LAPS_RUN_DIR[id]).path_join("three_laps_%s.json" % id)
		var res: Dictionary = _json(path)
		_assert_fresh(path, res.get("stamp", {}))
		var laps: Array = (res["crossings"] as Array).map(func(c: Dictionary) -> int: return int(c["lap"]))
		assert_array(laps).is_equal([1, 2, 3, 4])
		assert_int(int(res["rejected_crossings"])).is_equal(0)
		assert_int(int(res["distance_decreases"])).is_equal(0)
		assert_str(str(res["result"])).is_equal("PASS")
