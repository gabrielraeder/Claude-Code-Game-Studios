extends GdUnitTestSuite
## Core-rebuild story 032: the native CourseRuntime lap rule with max_lap, respawn, relocate by search and grid setup
## (ADR-0004 sections 4, 5, 9 and 10, ADR-0007 section 1 "Course runtime"; design/gdd/course-data.md 3.1.4, 3.1.5, 3.3.2,
## 3.3.5, 4.4, E1-E4, AC10, AC12, AC13). Every frozen LapCounter case (src/legacy/test_track/lap_counter.gd, read as
## reference only) is ported here. The ring fixture comes from story 031's suite (8 gates 45 degrees apart, keys on groups
## 2, 4 and 6, a chord branch through gate 8 from gate 2 to gate 4); this suite puts the grid on the arc behind the line and
## gives the branch respawn a fallback on main. Built in code: no file I/O, no randomness, no time.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const _P = preload("res://tests/unit/course/course_progress_test.gd")

# Grid on the arc (frozen layout, GDD 4.4): row r sits GRID_BEHIND_M + r x GRID_ROW_M behind the line, +-GRID_LATERAL_M.
const GRID_BEHIND_M: float = 6.0
const GRID_ROW_M: float = 8.0
const GRID_LATERAL_M: float = 2.5
# The branch gate's respawn (index 8 in the fixture) falls back to main respawn 2, 1 m behind gate 2.
const BRANCH_RESPAWN: int = 8
const MAIN_FALLBACK: int = 2
# Validation boundary (m): a respawn this far past or behind its gate along the travel normal.
const ORDER_PROBE_M: float = 0.01
const STEP_M: float = 0.5
const TOL: float = 1e-4

var _tick: int = 0
var _runtimes: Array[CourseRuntime] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_tick = 0
	_runtimes.clear()


func after_test() -> void:
	for rt in _runtimes:
		rt.dispose()
	_runtimes.clear()


# --- fixtures -------------------------------------------------------------------------------------------------------------

static func deg(d: float) -> float:
	return deg_to_rad(d)


static func lap_len() -> float:
	return TAU * _P.RING_R


## Angle (rad) of grid slot k on the arc behind the line (negative: before gate 0).
static func grid_angle(k: int) -> float:
	return -(GRID_BEHIND_M + GRID_ROW_M * float(k >> 1)) / _P.RING_R


## Ring angle (rad) of a point (atan2 of z over x, as ring_point places it).
static func angle_of(v: Vector3) -> float:
	return atan2(v.z, v.x)


## Story 031's ring, with the grid on the arc in sector (7, 0) and the branch respawn falling back to main respawn 2.
static func laps_course(keys: bool = true) -> CourseData:
	var c: CourseData = _P.ring_course()
	var gp: Array[Transform3D] = []
	for k in CourseData.GRID_SLOTS:
		var th: float = grid_angle(k)
		var r: float = _P.RING_R + GRID_LATERAL_M * (1.0 if k % 2 == 0 else -1.0)
		gp.append(_P.gate_frame(_P.ring_point(th, r), _P.ring_tangent(th)))
	c.grid_pose = gp
	c.respawn_fallback[BRANCH_RESPAWN] = MAIN_FALLBACK
	if not keys:
		c.key_groups = PackedInt32Array()
	return c


func runtime(c: CourseData) -> CourseRuntime:
	var rt: CourseRuntime = CourseRuntime.create(c.pack_native())
	assert_object(rt).is_not_null()
	_runtimes.append(rt)
	assert_str(rt.reload_config(_P.tuning().pack_native())).is_empty()
	return rt


## A progress on grid slot [param slot].
func grid_kart(rt: CourseRuntime, slot: int = 0) -> CourseProgress:
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.init_grid_progress(p, slot)).is_true()
	return p


func record(p: CourseProgress, before_d: float) -> Dictionary:
	return {"d": p.get_distance(), "dd": p.get_distance() - before_d, "s": p.get_s(), "gate": p.get_gate(),
		"link": p.get_link(), "lap": p.get_lap(), "max": p.get_max_lap(), "new": p.was_new_lap(), "key": p.get_key_next(),
		"inv": p.get_invalid_wraps(), "rej_n": p.get_rejected_crossings(), "rejected": p.is_crossing_rejected(),
		"line": p.get_line_crossed(), "snap": p.was_snapped(), "off": p.is_off_course(), "safe_gate": p.get_safe_gate()}


func step(rt: CourseRuntime, p: CourseProgress, pos: Vector3, moved: float, safe: bool = true) -> Dictionary:
	var before_d: float = p.get_distance()
	rt.progress(p, pos, moved, safe, _tick, 0)
	_tick += 1
	return record(p, before_d)


## Drives the ring arc from th0 to th1 (rad), forward or backward, in steps of about STEP_M.
func drive_ring(rt: CourseRuntime, p: CourseProgress, th0: float, th1: float, radius: float = _P.RING_R,
		safe: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(absf(th1 - th0) * radius / STEP_M))
	var last: Vector3 = _P.ring_point(th0, radius)
	for i in range(1, n + 1):
		var pos: Vector3 = _P.ring_point(lerpf(th0, th1, float(i) / float(n)), radius)
		out.append(step(rt, p, pos, last.distance_to(pos), safe))
		last = pos
	return out


func drive_line(rt: CourseRuntime, p: CourseProgress, a: Vector3, b: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(a.distance_to(b) / STEP_M))
	var last: Vector3 = a
	for i in range(1, n + 1):
		var pos: Vector3 = a.lerp(b, float(i) / float(n))
		out.append(step(rt, p, pos, last.distance_to(pos)))
		last = pos
	return out


## Puts the kart off course at the ring centre, then steps at [param pos] until a search recovers it (at most one full
## search interval). Returns the recovery tick's record.
func lose_and_recover(rt: CourseRuntime, p: CourseProgress, pos: Vector3) -> Dictionary:
	var lost: Dictionary = step(rt, p, Vector3(0.0, _P.DRIVE_Y, 0.0), STEP_M)
	assert_bool(lost["off"]).is_true()
	for i in _P.T_INTERVAL + 1:
		var r: Dictionary = step(rt, p, pos, STEP_M)
		if not r["off"]:
			return r
	fail("the kart was not recovered within one full search interval")
	return {}


static func only(recs: Array, key: String) -> Array:
	return recs.filter(func(r: Dictionary) -> bool: return bool(r[key]) if r[key] is bool else int(r[key]) != 0)


# --- packed schema 2 ------------------------------------------------------------------------------------------------------

func test_pack_native_v2_carries_the_respawn_and_grid_tables() -> void:
	# Arrange
	var c: CourseData = laps_course()
	# Act
	var packed: Dictionary = c.pack_native()
	# Assert: schema 3 on both sides (story 054 Part A; the respawn and grid tables are unchanged since 2); the tables equal CourseData's, poses split into origin and basis columns.
	assert_int(CourseData.NATIVE_SCHEMA_VERSION).is_equal(3)
	assert_int(CourseRuntime.COURSE_SCHEMA_VERSION).is_equal(CourseData.NATIVE_SCHEMA_VERSION)
	assert_int(CourseRuntime.GRID_SLOTS).is_equal(CourseData.GRID_SLOTS)
	assert_array(packed["gate_respawn"]).is_equal(c.gate_respawn)
	assert_array(packed["respawn_fallback"]).is_equal(c.respawn_fallback)
	assert_array(packed["respawn_sector_gate"]).is_equal(c.respawn_sector_gate)
	assert_array(packed["respawn_sector_link"]).is_equal(c.respawn_sector_link)
	assert_array(packed["grid_sector_gate"]).is_equal(c.grid_sector_gate)
	assert_array(packed["grid_sector_link"]).is_equal(c.grid_sector_link)
	for r in c.respawn_pose.size():
		assert_vector(packed["respawn_origin"][r]).is_equal(c.respawn_pose[r].origin)
		assert_vector(packed["respawn_x"][r]).is_equal(c.respawn_pose[r].basis.x)
		assert_vector(packed["respawn_y"][r]).is_equal(c.respawn_pose[r].basis.y)
		assert_vector(packed["respawn_z"][r]).is_equal(c.respawn_pose[r].basis.z)
	for k in CourseData.GRID_SLOTS:
		assert_vector(packed["grid_origin"][k]).is_equal(c.grid_pose[k].origin)
	var rt: CourseRuntime = runtime(c)
	assert_int(rt.respawn_count()).is_equal(c.respawn_pose.size())


func test_validation_refuses_bad_respawn_and_grid_tables() -> void:
	# Arrange: one defect per copy.
	var cases: Dictionary = {}
	var p: Dictionary = laps_course().pack_native()
	p["gate_respawn"][3] = 99
	cases["gate_respawn"] = p
	p = laps_course().pack_native()
	p["respawn_fallback"][MAIN_FALLBACK] = BRANCH_RESPAWN  # 2 -> 8 -> 2: a fallback that is not its own fallback
	cases["respawn_fallback"] = p
	p = laps_course().pack_native()
	p["respawn_sector_link"][1] = 5
	cases["respawn_sector_gate"] = p
	p = laps_course().pack_native()
	p["respawn_origin"][1] = Vector3(NAN, 0.0, 0.0)
	cases["respawn_origin"] = p
	p = laps_course().pack_native()
	for key: String in ["respawn_origin", "respawn_x", "respawn_y", "respawn_z"]:
		p[key] = PackedVector3Array()
	for key: String in ["respawn_sector_gate", "respawn_sector_link", "respawn_fallback"]:
		p[key] = PackedInt32Array()
	cases["no respawn"] = p
	p = laps_course().pack_native()
	p["grid_origin"].remove_at(11)
	cases["has 11"] = p
	p = laps_course().pack_native()
	p["grid_origin"].append(Vector3.ZERO)
	cases["has 13"] = p
	p = laps_course().pack_native()
	p["respawn_fallback"][3] = 4  # gate 3's respawn falls back to respawn 4 (behind gate 4, so ahead of gate 3)
	cases["is ahead of the gate"] = p
	p = laps_course().pack_native()
	p["grid_sector_gate"][4] = 6  # sector (6, 0) ends on gate 7, not on the line
	cases["does not end on the line"] = p
	p = laps_course().pack_native()
	p["gate_respawn"][0] = 1  # the line gate using a respawn past the line
	cases["not behind the line"] = p
	# Schema 3 (story 054 Part A): the route and box tables, one defect per copy.
	p = laps_course().pack_native()
	p["route_kind"][1] = 0  # two mains
	cases["routes of kind 0 (main), expected exactly 1"] = p
	p = laps_course().pack_native()
	p["route_sample_start"][0] = 1
	cases["route_sample_start"] = p
	p = laps_course().pack_native()
	p["route_lane_offset"].remove_at(0)
	cases["route_lane_start"] = p
	p = laps_course().pack_native()
	p["route_span_next"][0] = 9
	cases["route_span_next"] = p
	p = laps_course().pack_native()
	p["route_fork_along"][1] = 99.0
	cases["route_fork_along"] = p
	p = laps_course().pack_native()
	p["box_along"].remove_at(0)
	cases["box_along"] = p
	p = laps_course().pack_native()
	p["box_route"][0] = 9
	cases["box_route"] = p
	# Act / Assert: every copy is refused with a message naming its key or reason; create refuses too.
	for expected: String in cases:
		var msg: String = CourseRuntime.validate_packed(cases[expected])
		assert_str(msg).override_failure_message("case '%s' gave '%s'" % [expected, msg]).contains(expected)
	assert_object(CourseRuntime.create(cases["gate_respawn"])).is_null()
	assert_str(CourseRuntime.validate_packed(laps_course().pack_native())).is_empty()


func test_validation_refuses_a_respawn_ahead_of_its_gate_and_accepts_one_on_it() -> void:
	# Arrange: respawn 3 moved into sector (3, 0), ORDER_PROBE_M past gate 3 (ahead) or behind it (clamped to gate 3's s).
	var c: CourseData = laps_course()
	var x3: Transform3D = c.gate_xform[3]
	var ahead: Dictionary = c.pack_native()
	ahead["respawn_sector_gate"][3] = 3
	ahead["respawn_origin"][3] = x3.origin - x3.basis.z * ORDER_PROBE_M
	var on_gate: Dictionary = c.pack_native()
	on_gate["respawn_sector_gate"][3] = 3
	on_gate["respawn_origin"][3] = x3.origin + x3.basis.z * ORDER_PROBE_M
	# Act / Assert
	assert_str(CourseRuntime.validate_packed(ahead)).contains("is ahead of the gate")
	assert_str(CourseRuntime.validate_packed(on_gate)).is_empty()


func test_new_bound_methods_refuse_when_unbuilt_or_given_null() -> void:
	# Arrange
	var rt: CourseRuntime = CourseRuntime.new()
	var p: CourseProgress = CourseProgress.new()
	var built: CourseRuntime = runtime(laps_course())
	# Act / Assert: unbuilt.
	assert_int(rt.respawn_index(p, false)).is_equal(-1)
	assert_that(rt.respawn_pose(p, false)).is_equal(Transform3D())
	assert_that(rt.respawn_sector(p, false)).is_equal(Vector2i(-1, -1))
	assert_bool(rt.respawn(p, false)).is_false()
	assert_bool(rt.relocate_search(p, _P.ring_point(0.0))).is_false()
	assert_bool(rt.init_grid_progress(p, 0)).is_false()
	assert_int(rt.respawn_count()).is_equal(-1)
	# Null progress.
	assert_int(built.respawn_index(null, false)).is_equal(-1)
	assert_bool(built.respawn(null, true)).is_false()
	assert_bool(built.relocate_search(null, _P.ring_point(0.0))).is_false()
	assert_bool(built.init_grid_progress(null, 0)).is_false()
	# A fresh CourseProgress: lap 1, max_lap 1, no new lap.
	assert_int(p.get_max_lap()).is_equal(1)
	assert_bool(p.was_new_lap()).is_false()


# --- grid (ADR-0004 section 10) -------------------------------------------------------------------------------------------

func test_every_grid_slot_starts_at_lap_0_and_its_first_crossing_gives_lap_1() -> void:
	# Arrange
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	for k in CourseData.GRID_SLOTS:
		var p: CourseProgress = CourseProgress.new()
		# Act
		assert_bool(rt.init_grid_progress(p, k)).is_true()
		# Assert: lap 0, every key counted, distance = s - lap_length (negative), placed in the line sector.
		var r0: Dictionary = record(p, p.get_distance())
		assert_that(Vector2i(r0["gate"], r0["link"])).is_equal(Vector2i(c.grid_sector_gate[k], c.grid_sector_link[k]))
		assert_int(r0["lap"]).is_equal(0)
		assert_int(r0["max"]).is_equal(0)
		assert_int(r0["key"]).is_equal(c.key_groups.size())
		assert_float(r0["d"]).is_equal_approx(float(r0["s"]) - lap_len(), TOL)
		assert_float(r0["d"]).is_less(0.0)
		assert_bool(r0["snap"]).is_true()
		assert_bool(r0["off"]).is_false()
		assert_int(r0["safe_gate"]).is_equal(c.grid_sector_gate[k])
		# Act: drive over the line.
		var recs: Array[Dictionary] = drive_ring(rt, p, grid_angle(k), deg(5.0), Vector2(c.grid_pose[k].origin.x, c.grid_pose[k].origin.z).length())
		# Assert: exactly one crossing, lap 1, a new lap, no rejection, distance continuous through it.
		var crossings: Array = only(recs, "line")
		assert_int(crossings.size()).is_equal(1)
		assert_int(crossings[0]["line"]).is_equal(1)
		assert_int(crossings[0]["lap"]).is_equal(1)
		assert_bool(crossings[0]["new"]).is_true()
		assert_bool(crossings[0]["snap"]).is_false()
		assert_int(only(recs, "new").size()).is_equal(1)
		assert_int(only(recs, "rejected").size()).is_equal(0)
		assert_int(p.get_max_lap()).is_equal(1)
		for r in recs:
			assert_float(r["dd"]).is_greater_equal(0.0)


func test_grid_setup_refuses_slots_outside_0_to_11_and_resets_a_used_progress() -> void:
	# Arrange: a used progress (lap 1, a refused crossing on record).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt, 3)
	drive_ring(rt, p, grid_angle(3), deg(100.0))
	assert_bool(rt.relocate(p, 6, 0, _P.ring_point(deg(300.0)))).is_true()
	drive_ring(rt, p, deg(300.0), deg(370.0))
	assert_int(p.get_rejected_crossings()).is_equal(1)
	var held: Dictionary = record(p, p.get_distance())
	# Act / Assert: -1 and GRID_SLOTS are refused and leave the state as it was.
	assert_bool(rt.init_grid_progress(p, -1)).is_false()
	assert_bool(rt.init_grid_progress(p, CourseData.GRID_SLOTS)).is_false()
	assert_that(record(p, p.get_distance())).is_equal(held)
	# Slot 11 (the last) resets everything.
	assert_bool(rt.init_grid_progress(p, CourseData.GRID_SLOTS - 1)).is_true()
	assert_int(p.get_lap()).is_equal(0)
	assert_int(p.get_max_lap()).is_equal(0)
	assert_int(p.get_rejected_crossings()).is_equal(0)
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_bool(p.is_wrong_way()).is_false()


# --- lap rule: the frozen LapCounter cases (ADR-0004 section 5, GDD 3.3.2) -----------------------------------------------

func test_forward_laps_from_the_grid_give_lap_1_2_3_4_at_four_crossings() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	# Act: three full laps and a bit (GDD AC10).
	var recs: Array[Dictionary] = drive_ring(rt, p, grid_angle(0), 3.0 * TAU + deg(10.0))
	# Assert
	var crossings: Array = only(recs, "line")
	assert_array(crossings.map(func(r: Dictionary) -> int: return r["lap"])).is_equal([1, 2, 3, 4])
	assert_array(crossings.map(func(r: Dictionary) -> int: return r["max"])).is_equal([1, 2, 3, 4])
	assert_int(only(recs, "new").size()).is_equal(4)
	assert_int(p.get_rejected_crossings()).is_equal(0)
	for r in recs:
		assert_float(r["dd"]).is_greater_equal(0.0)


func test_reverse_over_the_line_and_forward_again_goes_n_n_minus_1_n_with_no_new_lap() -> void:
	for n in [1, 2]:
		# Arrange: lap n, 10 degrees past the line.
		_tick = 0
		var rt: CourseRuntime = runtime(laps_course())
		var p: CourseProgress = grid_kart(rt)
		drive_ring(rt, p, grid_angle(0), float(n - 1) * TAU + deg(10.0))
		assert_int(p.get_lap()).is_equal(n)
		assert_int(p.get_max_lap()).is_equal(n)
		var base: float = float(n - 1) * TAU
		# Act (back): reverse over the line.
		var back: Array[Dictionary] = drive_ring(rt, p, base + deg(10.0), base - deg(10.0))
		# Assert: n - 1, max_lap unchanged, every key counted again, one backward crossing (a snap).
		var b: Array = only(back, "line")
		assert_int(b.size()).is_equal(1)
		assert_int(b[0]["line"]).is_equal(-1)
		assert_bool(b[0]["snap"]).is_true()
		assert_int(p.get_lap()).is_equal(n - 1)
		assert_int(p.get_max_lap()).is_equal(n)
		assert_int(p.get_key_next()).is_equal(RING_KEY_COUNT())
		# Act (forward): over the line again.
		var fwd: Array[Dictionary] = drive_ring(rt, p, base - deg(10.0), base + deg(10.0))
		# Assert: n again, max_lap unchanged, no new lap emitted (GDD AC13, E1).
		var f: Array = only(fwd, "line")
		assert_int(f.size()).is_equal(1)
		assert_int(f[0]["line"]).is_equal(1)
		assert_int(p.get_lap()).is_equal(n)
		assert_int(p.get_max_lap()).is_equal(n)
		assert_int(only(back + fwd, "new").size()).is_equal(0)
		assert_int(only(back + fwd, "rejected").size()).is_equal(0)


static func RING_KEY_COUNT() -> int:
	return _P.RING_KEYS.size()


func test_backward_over_a_key_gate_uncounts_it_and_forward_counts_it_again() -> void:
	# Arrange: lap 1, past key 2 (gate 2 at 90 degrees).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(100.0))
	assert_int(p.get_key_next()).is_equal(1)
	# Act / Assert: back over gate 2, then forward again (frozen _pass_backward / _pass_forward).
	drive_ring(rt, p, deg(100.0), deg(80.0))
	assert_int(p.get_key_next()).is_equal(0)
	drive_ring(rt, p, deg(80.0), deg(100.0))
	assert_int(p.get_key_next()).is_equal(1)
	assert_int(p.get_lap()).is_equal(1)


func test_an_illegal_cut_missing_a_key_is_refused_undone_by_reversing_and_recoverable() -> void:
	# Arrange: lap 1 at 250 degrees (keys 2 and 4 crossed), then teleported past key 6 without crossing it (relocate keeps the
	# key state: the frozen resync case, GDD E4).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(250.0))
	assert_int(p.get_key_next()).is_equal(2)
	assert_bool(rt.relocate(p, 6, 0, _P.ring_point(deg(300.0)))).is_true()
	assert_int(p.get_key_next()).is_equal(2)
	# Act: over the line.
	var cut: Array[Dictionary] = drive_ring(rt, p, deg(300.0), deg(365.0))
	# Assert: refused (GDD AC12): rejected_crossings + 1, invalid_wraps + 1, lap and max_lap unchanged, a snap, no new lap.
	var refused: Array = only(cut, "rejected")
	assert_int(refused.size()).is_equal(1)
	assert_bool(refused[0]["snap"]).is_true()
	assert_int(refused[0]["line"]).is_equal(0)
	assert_int(refused[0]["key"]).is_equal(0)
	assert_int(p.get_rejected_crossings()).is_equal(1)
	assert_int(p.get_invalid_wraps()).is_equal(1)
	assert_int(p.get_lap()).is_equal(1)
	assert_int(p.get_max_lap()).is_equal(1)
	assert_int(only(cut, "new").size()).is_equal(0)
	# Act: reverse over the line: the invalid wrap is undone, the lap is not lowered (GDD E3).
	var undo: Array[Dictionary] = drive_ring(rt, p, deg(365.0), deg(355.0))
	assert_int(only(undo, "line").size()).is_equal(0)
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_lap()).is_equal(1)
	# Recover: back over key 6, then a legal run over key 6 and the line counts lap 2.
	drive_ring(rt, p, deg(355.0), deg(260.0))
	assert_int(p.get_key_next()).is_equal(2)
	var legal: Array[Dictionary] = drive_ring(rt, p, deg(260.0), deg(365.0))
	assert_int(only(legal, "rejected").size()).is_equal(0)
	assert_int(p.get_lap()).is_equal(2)
	assert_int(p.get_max_lap()).is_equal(2)
	assert_int(only(legal, "new").size()).is_equal(1)
	assert_int(p.get_rejected_crossings()).is_equal(1)


func test_a_legal_shortcut_crossing_the_shared_key_groups_counts_the_lap() -> void:
	# Arrange: lap 1 at gate 2 (key 2).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), _P.ring_angle(2) + deg(0.5))
	# Act: the chord through branch gate 8 to gate 4 (key 4), then main to the line.
	var a: Vector3 = _P.ring_point(_P.ring_angle(2) + deg(0.5))
	var b: Vector3 = _P.ring_point(_P.ring_angle(4) - deg(0.5))
	var chord: Array[Dictionary] = drive_line(rt, p, a, b)
	var rest: Array[Dictionary] = drive_ring(rt, p, _P.ring_angle(4) - deg(0.5), TAU + deg(5.0))
	# Assert: the branch was taken, the lap counted, no rejection.
	assert_bool(chord.any(func(r: Dictionary) -> bool: return r["gate"] == _P.BRANCH_GATE)).is_true()
	assert_int(only(chord + rest, "rejected").size()).is_equal(0)
	assert_int(p.get_lap()).is_equal(2)
	assert_int(p.get_max_lap()).is_equal(2)


# --- search recovery across the line (story 031 L5, decided here) ---------------------------------------------------------

func test_search_recovery_forward_over_the_line_with_every_key_counts_the_lap() -> void:
	# Arrange: lap 1 at 350 degrees, every key crossed.
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), TAU - deg(10.0))
	assert_int(p.get_key_next()).is_equal(RING_KEY_COUNT())
	var held: float = p.get_distance()
	# Act: lost, then found past the line.
	var r: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(10.0)))
	# Assert: the line rule ran forward: lap 2, a new lap, no snap; distance moves up from where it was held.
	assert_int(r["line"]).is_equal(1)
	assert_int(r["lap"]).is_equal(2)
	assert_int(r["max"]).is_equal(2)
	assert_bool(r["new"]).is_true()
	assert_int(r["key"]).is_equal(0)
	assert_bool(r["snap"]).is_false()
	assert_float(r["d"]).is_greater_equal(held)


func test_search_recovery_forward_over_the_line_with_a_key_missing_is_refused() -> void:
	# Arrange: lap 1 at 260 degrees (key 6 not crossed).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(260.0))
	assert_int(p.get_key_next()).is_equal(2)
	# Act: lost, then found past the line (an illegal jump).
	var r: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(10.0)))
	# Assert: refused: lap unchanged, invalid wrap and rejection counted, snapped to the raw value of lap 1.
	assert_bool(r["rejected"]).is_true()
	assert_int(r["line"]).is_equal(0)
	assert_int(r["key"]).is_equal(0)
	assert_int(r["lap"]).is_equal(1)
	assert_int(r["inv"]).is_equal(1)
	assert_int(r["rej_n"]).is_equal(1)
	assert_bool(r["new"]).is_false()
	assert_bool(r["snap"]).is_true()
	assert_float(r["d"]).is_equal_approx(r["s"], TOL)


func test_search_recovery_line_rule_runs_only_past_half_a_lap() -> void:
	# Arrange: lap 1 at 175 degrees: found at 10 degrees is a jump of about -0.46 lap (backwards within the lap, no line).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(175.0))
	var jump: float = _P.RING_R * deg(10.0) - p.get_distance()
	assert_float(jump).is_greater(-0.5 * lap_len())
	# Act
	var r: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(10.0)))
	# Assert: no line rule; lap and keys as they were.
	assert_int(r["line"]).is_equal(0)
	assert_bool(r["rejected"]).is_false()
	assert_int(r["lap"]).is_equal(1)
	assert_int(r["key"]).is_equal(1)
	assert_int(r["inv"]).is_equal(0)


func test_search_recovery_backward_over_the_line_lowers_the_lap() -> void:
	# Arrange: no key groups (no wrap allowance); lap 2 at 10 degrees.
	var rt: CourseRuntime = runtime(laps_course(false))
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), TAU + deg(10.0))
	assert_int(p.get_lap()).is_equal(2)
	# Act: lost, then found behind the line.
	var r: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(350.0)))
	# Assert: the backward line rule: lap 1, max_lap 2, a snap.
	assert_int(r["line"]).is_equal(-1)
	assert_int(r["lap"]).is_equal(1)
	assert_int(r["max"]).is_equal(2)
	assert_bool(r["snap"]).is_true()


func test_search_recovery_behind_the_line_reads_the_story_030_wrap_allowance_and_keeps_the_lap() -> void:
	# Arrange: keys present, lap 2 at 10 degrees (key_next 0: the wrap allowance applies behind the line).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), TAU + deg(10.0))
	var held: float = p.get_distance()
	# Act
	var r: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(350.0)))
	# Assert: as the gate-0 wrapped respawn: lap 2, nothing crossed, distance not up.
	assert_int(r["line"]).is_equal(0)
	assert_int(r["lap"]).is_equal(2)
	assert_bool(r["rejected"]).is_false()
	assert_float(r["d"]).is_less_equal(held)


# --- respawn and relocate (ADR-0004 sections 4 and 9) ---------------------------------------------------------------------

func test_respawn_uses_the_safe_gate_respawn_never_ahead_of_it_and_keeps_lap_and_keys() -> void:
	var c: CourseData = laps_course()
	for g in range(1, _P.RING_GATES):
		# Arrange: lap 1, safe just past gate g, then 15 degrees on unsafe (safe_gate stays g).
		_tick = 0
		var rt: CourseRuntime = runtime(c)
		var p: CourseProgress = grid_kart(rt)
		drive_ring(rt, p, grid_angle(0), _P.ring_angle(g) + deg(2.0))
		drive_ring(rt, p, _P.ring_angle(g) + deg(2.0), _P.ring_angle(g) + deg(17.0), _P.RING_R, false)
		assert_int(p.get_safe_gate()).is_equal(g)
		var before: Dictionary = record(p, p.get_distance())
		var at_gate: float = float(p.get_lap() - 1) * lap_len() + c.gate_s[g]
		var r: int = c.gate_respawn[g]
		# Act
		assert_int(rt.respawn_index(p, false)).is_equal(r)
		assert_that(rt.respawn_pose(p, false)).is_equal(c.respawn_pose[r])
		assert_that(rt.respawn_sector(p, false)).is_equal(Vector2i(c.respawn_sector_gate[r], c.respawn_sector_link[r]))
		assert_bool(rt.respawn(p, false)).is_true()
		# Assert: in the respawn's sector, never ahead of the safe gate, lap and key state kept, nothing credited.
		var after: Dictionary = record(p, before["d"])
		assert_that(Vector2i(after["gate"], after["link"])).is_equal(rt.respawn_sector(p, false))
		assert_float(after["d"]).is_less_equal(at_gate)
		assert_float(after["d"]).is_less(before["d"])
		for key: String in ["lap", "max", "key", "inv", "rej_n"]:
			assert_int(after[key]).is_equal(before[key])
		assert_int(after["line"]).is_equal(0)
		assert_bool(after["snap"]).is_true()


func test_fallback_respawn_is_on_main_and_a_main_respawn_is_its_own_fallback() -> void:
	# Arrange: safe on the branch (cursor gate 8), lap 1, key 2 crossed.
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), _P.ring_angle(2) + deg(0.5))
	var on_branch: Vector3 = _P.ring_point(_P.ring_angle(2)).lerp(_P.ring_point(_P.ring_angle(4)), 0.75)
	drive_line(rt, p, _P.ring_point(_P.ring_angle(2) + deg(0.5)), on_branch)
	assert_int(p.get_safe_gate()).is_equal(_P.BRANCH_GATE)
	var lap: int = p.get_lap()
	var key: int = p.get_key_next()
	# Act / Assert: the branch respawn, its fallback. That the fallback lies on main is verified at bake (story 030's
	# track_check); the runtime only checks it structurally (a fallback is its own fallback), and this fixture puts it on main.
	assert_int(rt.respawn_index(p, false)).is_equal(BRANCH_RESPAWN)
	assert_int(rt.respawn_index(p, true)).is_equal(MAIN_FALLBACK)
	assert_bool(rt.respawn(p, true)).is_true()
	assert_that(Vector2i(p.get_gate(), p.get_link())).is_equal(
		Vector2i(c.respawn_sector_gate[MAIN_FALLBACK], c.respawn_sector_link[MAIN_FALLBACK]))
	assert_int(p.get_gate()).is_not_equal(_P.BRANCH_GATE)
	assert_int(p.get_link()).is_equal(0)
	assert_int(p.get_lap()).is_equal(lap)
	assert_int(p.get_key_next()).is_equal(key)
	# A main gate's respawn is its own fallback.
	drive_ring(rt, p, _P.ring_angle(2) - deg(1.0), _P.ring_angle(3) + deg(2.0))
	assert_int(p.get_safe_gate()).is_equal(3)
	assert_int(rt.respawn_index(p, true)).is_equal(rt.respawn_index(p, false))


func test_gate0_wrapped_respawn_keeps_lap_and_distance_and_the_next_crossing_earns_no_lap() -> void:
	# Arrange: lap 2, safe at gate 0, then on unsafe (ADR-0004 section 9 runtime half, story 030 carry-over).
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), TAU + deg(5.0))
	drive_ring(rt, p, TAU + deg(5.0), TAU + deg(25.0), _P.RING_R, false)
	assert_int(p.get_safe_gate()).is_equal(0)
	assert_int(p.get_lap()).is_equal(2)
	var before_d: float = p.get_distance()
	for fallback in [false, true]:
		# Act
		assert_bool(rt.respawn(p, fallback)).is_true()
		# Assert: behind the line in sector (7, 0); lap 2 and max_lap 2 kept; distance at most the line's, not increased.
		assert_that(Vector2i(p.get_gate(), p.get_link())).is_equal(Vector2i(7, 0))
		assert_int(p.get_lap()).is_equal(2)
		assert_int(p.get_max_lap()).is_equal(2)
		assert_int(p.get_key_next()).is_equal(0)
		assert_float(p.get_distance()).is_less_equal(lap_len())
		assert_float(p.get_distance()).is_less(before_d)
	# Act: drive forward over the line.
	var origin: Vector3 = c.respawn_pose[0].origin
	var th: float = atan2(origin.z, origin.x) + TAU
	var recs: Array[Dictionary] = drive_ring(rt, p, th, TAU + deg(10.0))
	# Assert: refused (the keys were not crossed again): no lap, no new lap, max_lap unchanged, key_next back to 0.
	assert_int(only(recs, "rejected").size()).is_equal(1)
	assert_int(only(recs, "rejected")[0]["key"]).is_equal(0)
	assert_int(only(recs, "line").size()).is_equal(0)
	assert_int(only(recs, "new").size()).is_equal(0)
	assert_int(p.get_lap()).is_equal(2)
	assert_int(p.get_max_lap()).is_equal(2)


func test_relocate_search_places_by_full_search_and_keeps_lap_and_keys() -> void:
	# Arrange: lap 1 at 100 degrees (key_next 1).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(100.0))
	var held: Dictionary = record(p, p.get_distance())
	# Act / Assert: a non-finite position is refused and changes nothing.
	assert_bool(rt.relocate_search(p, Vector3(NAN, 0.0, 0.0))).is_false()
	assert_that(record(p, p.get_distance())).is_equal(held)
	# A teleport to 300 degrees lands in the full-search sector, credits nothing and keeps the key state.
	var target: Vector3 = _P.ring_point(deg(300.0))
	assert_bool(rt.relocate_search(p, target)).is_true()
	assert_that(Vector2i(p.get_gate(), p.get_link())).is_equal(rt.sector_of(target))
	assert_int(p.get_key_next()).is_equal(1)
	assert_int(p.get_lap()).is_equal(1)
	assert_int(p.get_line_crossed()).is_equal(0)
	assert_bool(p.was_snapped()).is_true()
	# So its line crossing is refused (key 6 never crossed).
	var recs: Array[Dictionary] = drive_ring(rt, p, deg(300.0), deg(365.0))
	assert_int(only(recs, "rejected").size()).is_equal(1)
	assert_int(p.get_lap()).is_equal(1)


func test_respawn_refuses_a_progress_whose_safe_gate_is_not_a_gate_of_this_course() -> void:
	# Arrange: a progress safe at gate 10 of story 031's 12-gate straight; the ring has 9 gates.
	var straight: CourseRuntime = runtime(_P.straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(straight.relocate(p, 10, 0, Vector3(0.0, _P.DRIVE_Y, -_P.STRAIGHT_SPACING * 10.5))).is_true()
	straight.progress(p, Vector3(0.0, _P.DRIVE_Y, -_P.STRAIGHT_SPACING * 10.5), 0.0, true, 0, 0)
	assert_int(p.get_safe_gate()).is_equal(10)
	var ring: CourseRuntime = runtime(laps_course())
	# Act / Assert
	assert_int(ring.respawn_index(p, false)).is_equal(-1)
	assert_bool(ring.respawn(p, false)).is_false()
	assert_int(p.get_gate()).is_equal(10)


# --- story 032 revise -----------------------------------------------------------------------------------------------------

## The wiggle rule (owner decision 2026-12-05, option (a)): undoing a refused crossing restores the key state saved at the
## refusal, so reversing over the line and crossing it again earns no lap; the kart must cross the key it missed, then the lap
## counts. Path A: a plain line wiggle after a cut past key 6.
func test_refused_crossing_wiggle_earns_no_lap_until_the_missed_key_is_crossed() -> void:
	# Arrange: lap 1 at 250 degrees (keys 2 and 4 crossed), teleported past key 6 (never crossed).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(250.0))
	assert_bool(rt.relocate(p, 6, 0, _P.ring_point(deg(300.0)))).is_true()
	# Act: over the line (refused), back over it (undo), over it again.
	var a1: Array[Dictionary] = drive_ring(rt, p, deg(300.0), deg(365.0))
	var undo: Array[Dictionary] = drive_ring(rt, p, deg(365.0), deg(355.0))
	var key_after_undo: int = p.get_key_next()
	var a2: Array[Dictionary] = drive_ring(rt, p, deg(355.0), deg(365.0))
	# Assert: the undo restores key_next 2 (not every key), so the second crossing is refused too: no lap, no new lap.
	assert_int(only(a1, "rejected").size()).is_equal(1)
	assert_int(only(undo, "line").size()).is_equal(0)
	assert_int(key_after_undo).is_equal(2)
	assert_int(only(a2, "rejected").size()).is_equal(1)
	assert_int(only(a2, "line").size()).is_equal(0)
	assert_int(only(a1 + undo + a2, "new").size()).is_equal(0)
	assert_int(p.get_lap()).is_equal(1)
	assert_int(p.get_max_lap()).is_equal(1)
	assert_int(p.get_rejected_crossings()).is_equal(2)
	# Act: undo again, back past key 6, then a legal run over key 6 and the line.
	drive_ring(rt, p, deg(365.0), deg(260.0))
	assert_int(p.get_key_next()).is_equal(2)
	var legal: Array[Dictionary] = drive_ring(rt, p, deg(260.0), deg(365.0))
	# Assert: now the lap counts.
	assert_int(only(legal, "rejected").size()).is_equal(0)
	assert_int(p.get_lap()).is_equal(2)
	assert_int(only(legal, "new").size()).is_equal(1)
	assert_int(p.get_invalid_wraps()).is_equal(0)


## The wiggle rule, path B: from the gate-0 wrapped respawn (lap n, safe gate 0, every key crossed before the fall), forward
## (refused), back (undo restores key_next 0), forward again (refused again): no lap; a full lap of keys earns lap n + 1.
func test_gate0_wrapped_respawn_wiggle_earns_no_lap_until_a_full_lap_of_keys() -> void:
	# Arrange: lap 2, safe at gate 0, then on unsafe; respawn behind the line.
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	var q: CourseProgress = grid_kart(rt)
	drive_ring(rt, q, grid_angle(0), TAU + deg(5.0))
	drive_ring(rt, q, TAU + deg(5.0), TAU + deg(25.0), _P.RING_R, false)
	assert_bool(rt.respawn(q, false)).is_true()
	# Act: forward (refused), back (undo), forward again.
	var b1: Array[Dictionary] = drive_ring(rt, q, angle_of(c.respawn_pose[0].origin) + TAU, TAU + deg(5.0))
	drive_ring(rt, q, TAU + deg(5.0), TAU - deg(5.0))
	var key_after_undo: int = q.get_key_next()
	var b2: Array[Dictionary] = drive_ring(rt, q, TAU - deg(5.0), TAU + deg(5.0))
	# Assert: still lap 2, max_lap 2, no new lap; the undo restored key_next 0.
	assert_int(only(b1, "rejected").size()).is_equal(1)
	assert_int(key_after_undo).is_equal(0)
	assert_int(only(b2, "rejected").size()).is_equal(1)
	assert_int(only(b1 + b2, "new").size()).is_equal(0)
	assert_int(q.get_lap()).is_equal(2)
	assert_int(q.get_max_lap()).is_equal(2)
	# Act / Assert: a full lap over keys 2, 4 and 6 and the line counts lap 3.
	var lap: Array[Dictionary] = drive_ring(rt, q, TAU + deg(5.0), 2.0 * TAU + deg(5.0))
	assert_int(only(lap, "rejected").size()).is_equal(0)
	assert_int(q.get_lap()).is_equal(3)
	assert_int(only(lap, "new").size()).is_equal(1)


## The documented limit of the single refused_key_next field: with two refusals stacked, the second save holds 0 (key_next is
## 0 after the first refusal), so undoing either restores 0, not the 2 keys the kart had before the first refusal. Never more
## keys than the kart had.
func test_stacked_refusals_restore_key_next_0_the_single_field_limit() -> void:
	# Arrange: lap 1 at 250 degrees (key_next 2), cut past key 6, refused; relocated behind the line, refused again.
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(250.0))
	assert_bool(rt.relocate(p, 6, 0, _P.ring_point(deg(300.0)))).is_true()
	drive_ring(rt, p, deg(300.0), deg(365.0))
	assert_bool(rt.relocate(p, 7, 0, _P.ring_point(deg(340.0)))).is_true()
	drive_ring(rt, p, deg(340.0), deg(365.0))
	assert_int(p.get_invalid_wraps()).is_equal(2)
	# Act / Assert: the first undo restores 0.
	drive_ring(rt, p, deg(365.0), deg(355.0))
	assert_int(p.get_invalid_wraps()).is_equal(1)
	assert_int(p.get_key_next()).is_equal(0)
	# Placed past the line with no crossing, the second undo restores 0 as well (not 2).
	assert_bool(rt.relocate(p, 0, 0, _P.ring_point(deg(5.0)))).is_true()
	drive_ring(rt, p, deg(5.0), deg(-5.0))
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_key_next()).is_equal(0)
	assert_int(p.get_lap()).is_equal(1)


func test_two_refused_crossings_need_two_reverses_before_the_lap_lowers() -> void:
	# Arrange: lap 1, two refused crossings (relocated behind the line between them, which keeps key_next 0).
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	drive_ring(rt, p, grid_angle(0), deg(250.0))
	assert_bool(rt.relocate(p, 6, 0, _P.ring_point(deg(300.0)))).is_true()
	drive_ring(rt, p, deg(300.0), deg(365.0))
	assert_bool(rt.relocate(p, 7, 0, _P.ring_point(deg(340.0)))).is_true()
	drive_ring(rt, p, deg(340.0), deg(365.0))
	assert_int(p.get_invalid_wraps()).is_equal(2)
	assert_int(p.get_rejected_crossings()).is_equal(2)
	assert_int(p.get_lap()).is_equal(1)
	# Act / Assert: the first reverse undoes one refusal.
	var r1: Array[Dictionary] = drive_ring(rt, p, deg(365.0), deg(355.0))
	assert_int(p.get_invalid_wraps()).is_equal(1)
	assert_int(p.get_lap()).is_equal(1)
	assert_int(only(r1, "line").size()).is_equal(0)
	# Placed past the line again with no crossing, the second reverse undoes the other.
	assert_bool(rt.relocate(p, 0, 0, _P.ring_point(deg(5.0)))).is_true()
	var r2: Array[Dictionary] = drive_ring(rt, p, deg(5.0), deg(-5.0))
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_lap()).is_equal(1)
	assert_int(only(r2, "line").size()).is_equal(0)
	# Only the third reverse lowers the lap.
	assert_bool(rt.relocate(p, 0, 0, _P.ring_point(deg(5.0)))).is_true()
	var r3: Array[Dictionary] = drive_ring(rt, p, deg(5.0), deg(-5.0))
	assert_int(p.get_lap()).is_equal(0)
	assert_int(only(r3, "line").size()).is_equal(1)
	assert_int(p.get_max_lap()).is_equal(1)


## Probes of the search-recovery line rule just inside and just past half a lap (0.49 and 0.51 lap), both ways, on the keyless
## ring (no wrap allowance, so raw = (lap - 1) x L + s). A jump of exactly 0.5 lap needs a double exactly equal to L / 2 and
## is unreachable in practice, so `<` against `<=` in the rule is equivalent and is not probed.
func test_search_recovery_line_rule_threshold_probes_at_0_49_and_0_51_lap_both_ways() -> void:
	for frac: float in [0.49, 0.51]:
		var past: bool = frac > 0.5
		# Forward: lap 1 held at 10 degrees + frac x 360, found at 10 degrees (jump = -frac x L).
		_tick = 0
		var rt: CourseRuntime = runtime(laps_course(false))
		var p: CourseProgress = grid_kart(rt)
		drive_ring(rt, p, grid_angle(0), deg(10.0) + frac * TAU)
		var jump_f: float = (_P.RING_R * deg(10.0) - p.get_distance()) / lap_len()
		assert_float(jump_f).is_equal_approx(-frac, 0.005)
		var f: Dictionary = lose_and_recover(rt, p, _P.ring_point(deg(10.0)))
		assert_int(f["line"]).is_equal(1 if past else 0)
		assert_int(f["lap"]).is_equal(2 if past else 1)
		# Backward: lap 2 held at 10 degrees, found at 10 degrees + frac x 360 (jump = +frac x L).
		_tick = 0
		var rt2: CourseRuntime = runtime(laps_course(false))
		var q: CourseProgress = grid_kart(rt2)
		drive_ring(rt2, q, grid_angle(0), TAU + deg(10.0))
		var target: float = deg(10.0) + frac * TAU
		var jump_b: float = (lap_len() + _P.RING_R * target - q.get_distance()) / lap_len()
		assert_float(jump_b).is_equal_approx(frac, 0.005)
		var b: Dictionary = lose_and_recover(rt2, q, _P.ring_point(target))
		assert_int(b["line"]).is_equal(-1 if past else 0)
		assert_int(b["lap"]).is_equal(1 if past else 2)


func test_respawn_order_tolerance_probes_at_2x_refused_and_0_5x_accepted() -> void:
	# Arrange: respawn 3 moved into sector (3, 0) just past gate 3, where s = s_3 + (s_4 - s_3) t; the offset per metre of s
	# comes from the runtime's own fraction.
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	var x3: Transform3D = c.gate_xform[3]
	var fwd: Vector3 = -x3.basis.z
	var tol: float = CourseRuntime.s_tolerance(c.gate_s[3])
	var span: float = c.gate_s[4] - c.gate_s[3]
	var rate: float = span * rt.sector_fraction(3, 0, x3.origin + fwd * ORDER_PROBE_M) / ORDER_PROBE_M
	for mult: float in [2.0, 0.5]:
		var pos: Vector3 = x3.origin + fwd * (mult * tol / rate)
		var ahead: float = span * rt.sector_fraction(3, 0, pos)
		assert_float(ahead / tol).is_between(mult * 0.8, mult * 1.2)
		var packed: Dictionary = c.pack_native()
		packed["respawn_sector_gate"][3] = 3
		packed["respawn_origin"][3] = pos
		# Act / Assert
		var msg: String = CourseRuntime.validate_packed(packed)
		if mult > 1.0:
			assert_str(msg).contains("is ahead of the gate")
		else:
			assert_str(msg).is_empty()


func test_s_tolerance_scales_with_the_float32_ulp_so_long_laps_load() -> void:
	# 9000 m lies in [8192, 16384), where ulp32 = 2^(13 - 23) = 1 / 1024 m.
	const ULP_9000: float = 1.0 / 1024.0
	const LONG_LAP: float = 9000.0
	# Arrange / Act / Assert: the floor below about 2 km, 4 ulps above it.
	assert_float(CourseRuntime.s_tolerance(100.0)).is_equal(1e-3)
	assert_float(CourseRuntime.s_tolerance(LONG_LAP)).is_equal(4.0 * ULP_9000)
	# A 9000 m lap: a gate_s 2 ulps past lap_length (over the old fixed 1e-3 m) loads; 5 ulps is refused.
	for ulps: int in [2, 5]:
		var packed: Dictionary = laps_course().pack_native()
		packed["lap_length"] = LONG_LAP
		packed["gate_s"][7] = LONG_LAP + ulps * ULP_9000
		var msg: String = CourseRuntime.validate_packed(packed)
		if ulps == 2:
			assert_str(msg).is_empty()
		else:
			assert_str(msg).contains("gate_s")


func test_each_grid_slot_is_placed_at_its_own_pose_and_rows_step_back() -> void:
	# Arrange
	var c: CourseData = laps_course()
	var rt: CourseRuntime = runtime(c)
	var s_by_slot: Array[float] = []
	for k in CourseData.GRID_SLOTS:
		# Act: the grid kart against a plain relocate of a fresh progress to that slot's pose.
		var p: CourseProgress = grid_kart(rt, k)
		var q: CourseProgress = CourseProgress.new()
		assert_bool(rt.relocate(q, c.grid_sector_gate[k], c.grid_sector_link[k], c.grid_pose[k].origin)).is_true()
		# Assert: same s, so the kart stands at its own slot.
		assert_float(p.get_s()).is_equal(q.get_s())
		s_by_slot.append(p.get_s())
	# Each row stands behind the one before it, on both sides.
	for row in range(1, CourseData.GRID_SLOTS / 2):
		assert_float(s_by_slot[2 * row]).is_less(s_by_slot[2 * row - 2])
		assert_float(s_by_slot[2 * row + 1]).is_less(s_by_slot[2 * row - 1])


## The lap is not clamped, as in the frozen LapCounter (lap starts at 0 and a backward wrap does lap -= 1): a grid kart that
## drives the whole lap backwards and crosses the line backwards is on lap -1. Pinned deliberately (story 032 revise E6).
func test_grid_kart_driving_a_whole_lap_backwards_reaches_lap_minus_1_unclamped() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt)
	# Act: backwards through every key and over the line backwards.
	var back: Array[Dictionary] = drive_ring(rt, p, grid_angle(0), -TAU - deg(10.0))
	# Assert: lap -1, max_lap 0, every key counted again.
	assert_int(only(back, "line").size()).is_equal(1)
	assert_int(only(back, "line")[0]["line"]).is_equal(-1)
	assert_int(p.get_lap()).is_equal(-1)
	assert_int(p.get_max_lap()).is_equal(0)
	assert_int(p.get_key_next()).is_equal(RING_KEY_COUNT())
	# Forward over the line again: lap 0, still no new lap.
	var fwd: Array[Dictionary] = drive_ring(rt, p, -TAU - deg(10.0), -TAU + deg(10.0))
	assert_int(p.get_lap()).is_equal(0)
	assert_int(p.get_max_lap()).is_equal(0)
	assert_int(only(back + fwd, "new").size()).is_equal(0)


# --- determinism ----------------------------------------------------------------------------------------------------------

func scripted_run() -> Array[Dictionary]:
	_tick = 0
	var rt: CourseRuntime = runtime(laps_course())
	var p: CourseProgress = grid_kart(rt, 5)
	var out: Array[Dictionary] = drive_ring(rt, p, grid_angle(5), TAU + deg(20.0))
	out.append_array(drive_ring(rt, p, TAU + deg(20.0), TAU - deg(5.0)))
	rt.respawn(p, false)
	out.append(record(p, 0.0))
	out.append_array(drive_ring(rt, p, TAU - deg(10.0), TAU + deg(40.0)))
	out.append(lose_and_recover(rt, p, _P.ring_point(deg(60.0))))
	return out


func test_lap_respawn_and_grid_trace_is_identical_across_runs() -> void:
	# Arrange / Act
	var a: Array[Dictionary] = scripted_run()
	var b: Array[Dictionary] = scripted_run()
	# Assert: bit-identical records (var_to_str keeps every float bit).
	assert_int(a.size()).is_equal(b.size())
	assert_str(var_to_str(a)).is_equal(var_to_str(b))
