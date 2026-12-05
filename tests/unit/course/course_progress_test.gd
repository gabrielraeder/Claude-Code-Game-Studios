extends GdUnitTestSuite
## Core-rebuild story 031: the native CourseRuntime progress rule and CourseProgress state (ADR-0004 sections 3-4, ADR-0007
## section 1 "Course runtime"; design/gdd/course-data.md 3.3.1, 3.3.3, 4.1, 4.3, 4.6, E12-E15, E17). Fixture courses are
## built in code, no file I/O: a ring of 8 main gates (non-parallel, 45 degrees apart) with a chord branch that forks after
## gate 2 and merges at gate 4, and a straight of parallel gates 20 m apart where s is exact.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

# Ring fixture: gate i at angle i x TAU / 8 on radius RING_R; group i; keys on groups 2, 4 and 6; branch gate 8 (group 3) on
# the chord from gate 2 to gate 4.
const RING_R: float = 80.0
const RING_GATES: int = 8
const BRANCH_GATE: int = 8
const BRANCH_GROUP: int = 3
const RING_KEYS: Array[int] = [2, 4, 6]
# Gate centres are lifted half a height above the road (y = 0); karts drive at DRIVE_Y.
const GATE_Y: float = 2.0
const DRIVE_Y: float = 1.0
const HALF: Vector2 = Vector2(5.0, 2.0)
# Straight fixture: gate i at z = -STRAIGHT_SPACING x i, travel -Z, no key groups.
const STRAIGHT_GATES: int = 12
const STRAIGHT_SPACING: float = 20.0
# Tuning fixture (inside the GDD section 7 safe ranges; the frozen rate cap and slack).
const T_RATE_CAP: float = 1.95
const T_SLACK: float = 0.03
const T_INTERVAL: int = 8
const T_WW_DISTANCE: float = 10.0
const T_WW_CLEAR: float = 5.0
const T_LOST: float = 4.0
const T_LOCATE: float = 20.0
# Drive step (m) and comparison tolerances.
const STEP_M: float = 0.5
const TOL: float = 1e-4
const LOOSE_TOL: float = 1e-3
# Largest ds per metre driven on the fixtures (the sector fraction of 45-degree gates, and the chord's main-covered ratio).
const S_RATE_BOUND: float = 2.0

const EXPECTED_COURSE_KEYS: Array[String] = ["schema_version", "lap_length", "gate_origin", "gate_right", "gate_up", "gate_fwd",
	"gate_half", "gate_s", "gate_group", "gate_next_start", "gate_next", "gate_prev_start", "gate_prev", "key_groups"]
const EXPECTED_COURSE_TYPES: Array[int] = [TYPE_INT, TYPE_FLOAT, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY]
const EXPECTED_TUNING_KEYS: Array[String] = ["schema_version", "progress_rate_cap", "progress_slack",
	"offcourse_search_interval_ticks", "wrong_way_distance", "wrong_way_clear", "lost_distance", "locate_window_m"]
const EXPECTED_TUNING_TYPES: Array[int] = [TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_FLOAT,
	TYPE_FLOAT]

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

static func ring_angle(i: int) -> float:
	return TAU * float(i) / float(RING_GATES)


static func ring_point(theta: float, radius: float = RING_R, y: float = DRIVE_Y) -> Vector3:
	return Vector3(radius * cos(theta), y, radius * sin(theta))


static func ring_tangent(theta: float) -> Vector3:
	return Vector3(-sin(theta), 0.0, cos(theta))


## A gate pose: travel along [param fwd], up +Y, right = fwd x up (basis.z = -fwd).
static func gate_frame(origin: Vector3, fwd: Vector3) -> Transform3D:
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	return Transform3D(Basis(right, Vector3.UP, -fwd), origin)


## [start, flat] CSR arrays of per-gate link lists.
static func csr(lists: Array) -> Array[PackedInt32Array]:
	var start: PackedInt32Array = PackedInt32Array([0])
	var flat: PackedInt32Array = PackedInt32Array()
	for links: Array in lists:
		for g: int in links:
			flat.append(g)
		start.append(flat.size())
	return [start, flat]


static func ring_course() -> CourseData:
	var c: CourseData = CourseData.new()
	c.lap_length = TAU * RING_R
	var xf: Array[Transform3D] = []
	for i in RING_GATES:
		var th: float = ring_angle(i)
		xf.append(gate_frame(ring_point(th, RING_R, GATE_Y), ring_tangent(th)))
		c.gate_half.append(HALF)
		c.gate_group.append(i)
		c.gate_s.append(RING_R * th)
		c.gate_key.append(1 if i == 0 or RING_KEYS.has(i) else 0)
	var mid: float = ring_angle(BRANCH_GROUP)
	xf.append(gate_frame(ring_point(mid, RING_R * cos(ring_angle(1)), GATE_Y), ring_tangent(mid)))
	c.gate_half.append(HALF)
	c.gate_group.append(BRANCH_GROUP)
	c.gate_s.append(RING_R * mid)
	c.gate_key.append(0)
	c.gate_xform = xf
	var nxt: Array[PackedInt32Array] = csr([[1], [2], [3, BRANCH_GATE], [4], [5], [6], [7], [0], [4]])
	var prv: Array[PackedInt32Array] = csr([[7], [0], [1], [2], [3, BRANCH_GATE], [4], [5], [6], [2]])
	c.gate_next_start = nxt[0]
	c.gate_next = nxt[1]
	c.gate_prev_start = prv[0]
	c.gate_prev = prv[1]
	c.key_groups = PackedInt32Array(RING_KEYS)
	return c


static func straight_point(z: float, x: float = 0.0) -> Vector3:
	return Vector3(x, DRIVE_Y, z)


static func straight_course() -> CourseData:
	var c: CourseData = CourseData.new()
	c.lap_length = STRAIGHT_SPACING * float(STRAIGHT_GATES)
	var xf: Array[Transform3D] = []
	var nxt: Array = []
	var prv: Array = []
	for i in STRAIGHT_GATES:
		xf.append(gate_frame(Vector3(0.0, GATE_Y, -STRAIGHT_SPACING * float(i)), Vector3.FORWARD))
		c.gate_half.append(HALF)
		c.gate_group.append(i)
		c.gate_s.append(STRAIGHT_SPACING * float(i))
		c.gate_key.append(1 if i == 0 else 0)
		nxt.append([(i + 1) % STRAIGHT_GATES])
		prv.append([(i + STRAIGHT_GATES - 1) % STRAIGHT_GATES])
	c.gate_xform = xf
	var n: Array[PackedInt32Array] = csr(nxt)
	var p: Array[PackedInt32Array] = csr(prv)
	c.gate_next_start = n[0]
	c.gate_next = n[1]
	c.gate_prev_start = p[0]
	c.gate_prev = p[1]
	return c


static func tuning() -> CourseTuning:
	var t: CourseTuning = CourseTuning.new()
	t.progress_rate_cap = T_RATE_CAP
	t.progress_slack = T_SLACK
	t.offcourse_search_interval_ticks = T_INTERVAL
	t.wrong_way_distance = T_WW_DISTANCE
	t.wrong_way_clear = T_WW_CLEAR
	t.lost_distance = T_LOST
	t.locate_window_m = T_LOCATE
	return t


func runtime(c: CourseData) -> CourseRuntime:
	var rt: CourseRuntime = CourseRuntime.create(c.pack_native())
	assert_object(rt).is_not_null()
	_runtimes.append(rt)
	assert_str(rt.reload_config(tuning().pack_native())).is_empty()
	return rt


func allow(moved: float) -> float:
	return T_RATE_CAP * moved + T_SLACK


## One progress call at the running tick.
func step(rt: CourseRuntime, p: CourseProgress, pos: Vector3, moved: float, slot: int = 0, safe: bool = true) -> Dictionary:
	var before_d: float = p.get_distance()
	var before_s: float = p.get_s()
	rt.progress(p, pos, moved, safe, _tick, slot)
	var rec: Dictionary = {"tick": _tick, "moved": moved, "d": p.get_distance(), "dd": p.get_distance() - before_d,
		"s": p.get_s(), "ds": p.get_s() - before_s, "gate": p.get_gate(), "link": p.get_link(), "lap": p.get_lap(),
		"key": p.get_key_next(), "snap": p.was_snapped(), "off": p.is_off_course(), "line": p.get_line_crossed(),
		"rejected": p.is_crossing_rejected(), "full": p.was_full_searched(), "safe_gate": p.get_safe_gate(),
		"ww": p.is_wrong_way(), "back": p.get_back_run()}
	_tick += 1
	return rec


## Drives the ring from angle th0 to th1 (radians) in steps of about STEP_M; one record per tick.
func drive_ring(rt: CourseRuntime, p: CourseProgress, th0: float, th1: float, radius: float = RING_R, slot: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(absf(th1 - th0) * radius / STEP_M))
	var last: Vector3 = ring_point(th0, radius)
	for i in range(1, n + 1):
		var pos: Vector3 = ring_point(lerpf(th0, th1, float(i) / float(n)), radius)
		out.append(step(rt, p, pos, last.distance_to(pos), slot))
		last = pos
	return out


## Drives the straight line from a to b in steps of about STEP_M.
func drive_line(rt: CourseRuntime, p: CourseProgress, a: Vector3, b: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(a.distance_to(b) / STEP_M))
	var last: Vector3 = a
	for i in range(1, n + 1):
		var pos: Vector3 = a.lerp(b, float(i) / float(n))
		out.append(step(rt, p, pos, last.distance_to(pos)))
		last = pos
	return out


## The builder's per-plane outside distance of sector (a, link k) at p (course_builder.gd _sector_of; GDD 4.1).
static func ref_outside(c: CourseData, a: int, k: int, p: Vector3) -> float:
	var b: int = c.gate_next[c.gate_next_start[a] + k]
	var xa: Transform3D = c.gate_xform[a]
	var xb: Transform3D = c.gate_xform[b]
	var da: float = (p - xa.origin).dot(-xa.basis.z.normalized())
	var db: float = (p - xb.origin).dot(-xb.basis.z.normalized())
	if is_zero_approx(da - db):
		return INF
	var denom: float = da - db
	var tc: float = clampf(da / denom, 0.0, 1.0) if denom > 0.0 else (1.0 if db > 0.0 else 0.0)
	var o: Vector3 = xa.origin.lerp(xb.origin, tc)
	var right: Vector3 = xa.basis.x.normalized().lerp(xb.basis.x.normalized(), tc).normalized()
	var up: Vector3 = xa.basis.y.normalized().lerp(xb.basis.y.normalized(), tc).normalized()
	var h: Vector2 = c.gate_half[a].lerp(c.gate_half[b], tc)
	var outside: float = maxf(0.0, absf((p - o).dot(right)) - h.x) + maxf(0.0, absf((p - o).dot(up)) - h.y)
	return outside + maxf(0.0, -da) + maxf(0.0, db)


## The builder's full search: smallest outside, ties to the lowest gate, then the lowest link; (-1, -1) when none.
static func ref_sector_of(c: CourseData, p: Vector3) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_out: float = INF
	for a in c.gate_xform.size():
		for k in c.gate_next_start[a + 1] - c.gate_next_start[a]:
			var out: float = ref_outside(c, a, k, p)
			if out < best_out:
				best_out = out
				best = Vector2i(a, k)
	return best


# --- packed schema --------------------------------------------------------------------------------------------------------

func test_course_pack_native_pins_keys_types_order_and_units() -> void:
	# Arrange
	var c: CourseData = ring_course()
	# Act
	var packed: Dictionary = c.pack_native()
	# Assert: keys in order, types, schema version on both sides, axes as basis.x, basis.y and -basis.z.
	assert_array(packed.keys()).is_equal(EXPECTED_COURSE_KEYS)
	for i in EXPECTED_COURSE_KEYS.size():
		assert_int(typeof(packed[EXPECTED_COURSE_KEYS[i]])).is_equal(EXPECTED_COURSE_TYPES[i])
	assert_int(packed["schema_version"]).is_equal(CourseData.NATIVE_SCHEMA_VERSION)
	assert_int(CourseData.NATIVE_SCHEMA_VERSION).is_equal(CourseRuntime.COURSE_SCHEMA_VERSION)
	assert_float(packed["lap_length"]).is_equal(c.lap_length)
	for g in c.gate_count():
		assert_vector(packed["gate_origin"][g]).is_equal(c.gate_xform[g].origin)
		assert_vector(packed["gate_fwd"][g]).is_equal_approx(-c.gate_xform[g].basis.z, Vector3.ONE * TOL)
		assert_vector(packed["gate_right"][g]).is_equal_approx(c.gate_xform[g].basis.x, Vector3.ONE * TOL)
		assert_vector(packed["gate_up"][g]).is_equal_approx(c.gate_xform[g].basis.y, Vector3.ONE * TOL)
	assert_array(packed["gate_next"]).is_equal(c.gate_next)
	assert_array(packed["key_groups"]).is_equal(c.key_groups)
	assert_str(CourseRuntime.validate_packed(packed)).is_empty()


func test_tuning_pack_native_pins_keys_types_order_and_values() -> void:
	# Arrange
	var t: CourseTuning = tuning()
	# Act
	var packed: Dictionary = t.pack_native()
	# Assert
	assert_array(packed.keys()).is_equal(EXPECTED_TUNING_KEYS)
	for i in EXPECTED_TUNING_KEYS.size():
		assert_int(typeof(packed[EXPECTED_TUNING_KEYS[i]])).is_equal(EXPECTED_TUNING_TYPES[i])
	assert_int(packed["schema_version"]).is_equal(CourseTuning.NATIVE_SCHEMA_VERSION)
	assert_int(CourseTuning.NATIVE_SCHEMA_VERSION).is_equal(CourseRuntime.TUNING_SCHEMA_VERSION)
	for key: String in EXPECTED_TUNING_KEYS.slice(1):
		assert_that(packed[key]).is_equal(t.get(key))
	assert_str(CourseRuntime.validate_config(packed)).is_empty()
	# The shipped defaults are usable too.
	assert_str(CourseRuntime.validate_config(CourseTuning.new().pack_native())).is_empty()


func test_validation_refuses_a_missing_key_a_wrong_type_and_a_wrong_version() -> void:
	# Arrange
	var missing: Dictionary = ring_course().pack_native()
	missing.erase("gate_next")
	var wrong_type: Dictionary = ring_course().pack_native()
	wrong_type["lap_length"] = 1
	var wrong_version: Dictionary = ring_course().pack_native()
	wrong_version["schema_version"] = CourseRuntime.COURSE_SCHEMA_VERSION + 1
	var bad_prev: Dictionary = ring_course().pack_native()
	bad_prev["gate_prev"] = PackedInt32Array([7, 0, 1, 2, 3, 3, 4, 5, 6, 2])
	var bad_tuning: Dictionary = tuning().pack_native()
	bad_tuning["lost_distance"] = 0.0
	var bad_interval: Dictionary = tuning().pack_native()
	bad_interval["offcourse_search_interval_ticks"] = 0
	# Act / Assert: each message names its key; create refuses.
	assert_str(CourseRuntime.validate_packed(missing)).contains("gate_next")
	assert_str(CourseRuntime.validate_packed(wrong_type)).contains("lap_length")
	assert_str(CourseRuntime.validate_packed(wrong_version)).contains("schema_version")
	assert_str(CourseRuntime.validate_packed(bad_prev)).contains("gate_prev")
	assert_object(CourseRuntime.create(missing)).is_null()
	assert_str(CourseRuntime.validate_config(bad_tuning)).contains("lost_distance")
	assert_str(CourseRuntime.validate_config(bad_interval)).contains("offcourse_search_interval_ticks")
	var rt: CourseRuntime = runtime(ring_course())
	assert_str(rt.reload_config(bad_tuning)).contains("lost_distance")
	assert_bool(rt.is_configured()).is_true()


func test_unbuilt_runtime_refuses_every_bound_method() -> void:
	# Arrange: .new() is unbuilt.
	var rt: CourseRuntime = CourseRuntime.new()
	var p: CourseProgress = CourseProgress.new()
	# Act / Assert
	assert_bool(rt.is_built()).is_false()
	assert_int(rt.gate_count()).is_equal(-1)
	assert_float(rt.lap_length()).is_equal(-1.0)
	assert_str(rt.reload_config(tuning().pack_native())).is_not_empty()
	assert_bool(rt.relocate(p, 0, 0, ring_point(0.1))).is_false()
	assert_that(rt.sector_of(ring_point(0.1))).is_equal(Vector2i(-1, -1))
	assert_float(rt.sector_fraction(0, 0, ring_point(0.1))).is_equal(-1.0)
	assert_float(rt.sector_outside(0, 0, ring_point(0.1))).is_equal(-1.0)
	rt.progress(p, ring_point(0.1), 1.0, true, 0, 0)
	assert_float(p.get_distance()).is_equal(0.0)
	assert_int(p.get_lap()).is_equal(1)
	rt.dispose()
	rt.dispose()
	# Built without tuning: progress refuses; a bad sector refuses relocate and the queries.
	var built: CourseRuntime = CourseRuntime.create(ring_course().pack_native())
	_runtimes.append(built)
	built.progress(p, ring_point(0.1), 1.0, true, 0, 0)
	assert_float(p.get_distance()).is_equal(0.0)
	assert_bool(built.relocate(p, 0, 1, ring_point(0.1))).is_false()
	assert_float(built.sector_fraction(RING_GATES + 1, 0, ring_point(0.1))).is_equal(-1.0)
	assert_float(built.sector_outside(2, 2, ring_point(0.1))).is_equal(-1.0)


# --- sectors --------------------------------------------------------------------------------------------------------------

func test_fraction_is_monotone_along_a_sector() -> void:
	# Arrange: non-parallel ring sectors (main, fork and merge) at three lateral and two vertical offsets, and a straight one.
	var c: CourseData = ring_course()
	var rt: CourseRuntime = runtime(c)
	var a1: float = ring_angle(1)
	var a2: float = ring_angle(2)
	for off: float in [-4.0, 0.0, 4.0]:
		for y: float in [DRIVE_Y, GATE_Y + 1.5]:
			var prev_t: float = -1.0
			for i in range(0, 51):
				var t: float = rt.sector_fraction(1, 0, ring_point(lerpf(a1, a2, float(i) / 50.0), RING_R + off, y))
				# Assert: strictly increasing, from 0 at gate 1 to 1 at gate 2.
				assert_float(t).is_greater(prev_t)
				prev_t = t
			assert_float(prev_t).is_equal_approx(1.0, TOL)
	var fork_a: Vector3 = ring_point(a2)
	var fork_b: Vector3 = ring_point(ring_angle(BRANCH_GROUP), RING_R * cos(ring_angle(1)))
	var merge_b: Vector3 = ring_point(ring_angle(4))
	for seg: Array in [[2, 1, fork_a, fork_b], [BRANCH_GATE, 0, fork_b, merge_b]]:
		var prev_t: float = -1.0
		for i in range(0, 51):
			var t: float = rt.sector_fraction(seg[0], seg[1], (seg[2] as Vector3).lerp(seg[3], float(i) / 50.0))
			assert_float(t).is_greater(prev_t)
			prev_t = t
		assert_float(prev_t).is_equal_approx(1.0, TOL)
	var st: CourseRuntime = runtime(straight_course())
	for i in range(0, 21):
		assert_float(st.sector_fraction(0, 0, straight_point(-float(i)))).is_equal_approx(float(i) / STRAIGHT_SPACING, TOL)


func test_s_is_continuous_through_a_fork_and_a_merge() -> void:
	# Arrange: drive the arc to gate 2, the chord branch through gate 8, and merge at gate 4.
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	var recs: Array[Dictionary] = drive_ring(rt, p, 0.0, ring_angle(2))
	var chord_end: Vector3 = ring_point(ring_angle(4))
	recs.append_array(drive_line(rt, p, ring_point(ring_angle(2)), chord_end))
	recs.append_array(drive_ring(rt, p, ring_angle(4), ring_angle(4) + 0.25))
	# Assert: no s step larger than the rate bound over the distance driven since the last update that was not held, never a
	# snap, never a hold longer than one tick (the fork re-picks the branch by the local search); the cursor took the branch.
	var gates: Array[int] = []
	var held_run: int = 0
	var pending: float = 0.0
	for r in recs:
		pending += float(r["moved"])
		assert_bool(r["snap"]).is_false()
		held_run = held_run + 1 if r["off"] else 0
		assert_int(held_run).is_less_equal(1)
		if not r["off"]:
			assert_float(absf(r["ds"])).is_less_equal(S_RATE_BOUND * pending + TOL)
			pending = 0.0
		if gates.is_empty() or gates[-1] != r["gate"]:
			gates.append(r["gate"])
	assert_array(gates).is_equal([0, 1, 2, BRANCH_GATE, 4])
	assert_int(p.get_key_next()).is_equal(2)
	# And the main road through the same fork is continuous too.
	var q: CourseProgress = CourseProgress.new()
	var main: Array[Dictionary] = drive_ring(rt, q, 0.0, ring_angle(4) + 0.25)
	for r in main:
		assert_float(absf(r["ds"])).is_less_equal(S_RATE_BOUND * float(r["moved"]) + TOL)
		assert_bool(r["off"]).is_false()
	assert_int(q.get_gate()).is_equal(4)


func test_a_tie_at_the_fork_goes_to_the_lowest_link() -> void:
	# Arrange: a kart on the gate-2 centre line, inside both next corridors just past gate 2 (GDD E14).
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, ring_angle(2) - 0.01)
	# Act
	var r: Dictionary = step(rt, p, ring_point(ring_angle(2) + 0.005), STEP_M)
	# Assert: both candidates are inside (outside 0), and link 0 (main) wins.
	assert_float(rt.sector_outside(2, 0, ring_point(ring_angle(2) + 0.005))).is_equal(0.0)
	assert_float(rt.sector_outside(2, 1, ring_point(ring_angle(2) + 0.005))).is_equal(0.0)
	assert_int(r["gate"]).is_equal(2)
	assert_int(r["link"]).is_equal(0)


func test_outside_is_measured_per_plane_on_non_parallel_gates() -> void:
	# Arrange: sector (1, 0) runs between the 45 and 90 degree gates. A point at 200 degrees is past both planes, where
	# d_a - d_b < 0 and t = d_a / (d_a - d_b) is negative although the point is past gate b (story 030 carry-over).
	var c: CourseData = ring_course()
	var rt: CourseRuntime = runtime(c)
	var p: Vector3 = ring_point(deg_to_rad(200.0), RING_R, GATE_Y)
	var da: float = (p - c.gate_xform[1].origin).dot(-c.gate_xform[1].basis.z)
	var db: float = (p - c.gate_xform[2].origin).dot(-c.gate_xform[2].basis.z)
	assert_float(db).is_greater(0.0)
	assert_float(da / (da - db)).is_less(0.0)
	# Act / Assert: the plane side decides (t = 1) and the outside matches the builder's per-plane formula.
	assert_float(rt.sector_fraction(1, 0, p)).is_equal(1.0)
	assert_float(rt.sector_outside(1, 0, p)).is_equal_approx(ref_outside(c, 1, 0, p), LOOSE_TOL)
	assert_float(rt.sector_outside(1, 0, p)).is_greater_equal(db)
	# The vertical term (stacked decks, GDD E12): 1 m above the quad at the sector middle.
	var mid: float = lerpf(ring_angle(1), ring_angle(2), 0.5)
	var above: Vector3 = ring_point(mid, RING_R * cos(ring_angle(1) / 2.0), GATE_Y + HALF.y + 1.0)
	assert_float(rt.sector_outside(1, 0, above)).is_equal_approx(1.0, LOOSE_TOL)
	# The full search agrees with the builder's rule everywhere, including gate 0's wrapped respawn point.
	for q: Vector3 in [ring_point(deg_to_rad(350.0)), ring_point(deg_to_rad(10.0)), ring_point(deg_to_rad(100.0), 60.0),
			ring_point(deg_to_rad(135.0), RING_R * cos(ring_angle(1))), p, above, Vector3(0.0, DRIVE_Y, 0.0),
			ring_point(deg_to_rad(250.0), 95.0, 6.0)]:
		assert_that(rt.sector_of(q)).is_equal(ref_sector_of(c, q))


# --- smoothing ------------------------------------------------------------------------------------------------------------

func test_distance_moves_at_most_allow_and_is_continuous_across_a_valid_line_crossing() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	# Act: two laps and a bit on the main road.
	var recs: Array[Dictionary] = drive_ring(rt, p, 0.0, 2.2 * TAU)
	# Assert
	var lines: int = 0
	for r in recs:
		assert_bool(r["snap"]).is_false()
		assert_bool(r["off"]).is_false()
		assert_float(absf(r["dd"])).is_less_equal(allow(r["moved"]) + TOL)
		assert_float(r["dd"]).is_greater(0.0)
		assert_int(r["safe_gate"]).is_equal(r["gate"])
		if r["line"] == 1:
			lines += 1
			# Continuous: the step across the line is an ordinary step (s rate near a 45-degree gate is about 1.11).
			assert_float(r["dd"]).is_less_equal(S_RATE_BOUND * float(r["moved"]))
	assert_int(lines).is_equal(2)
	assert_int(p.get_lap()).is_equal(3)
	assert_int(p.get_rejected_crossings()).is_equal(0)
	assert_float(p.get_distance()).is_equal_approx(2.2 * TAU * RING_R, 2.0)


func test_smoothing_clamps_to_rate_cap_times_moved_plus_slack() -> void:
	# Arrange: parallel gates, so raw distance is exact; relocate snaps to 30 m.
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 1, 0, straight_point(-30.0))).is_true()
	assert_float(p.get_distance()).is_equal_approx(30.0, TOL)
	assert_bool(p.was_snapped()).is_true()
	# Act / Assert: a 6 m jump with moved = 1 is clamped to +allow; a jump back to -allow; inside allow it follows raw.
	assert_float(step(rt, p, straight_point(-36.0), 1.0)["d"]).is_equal_approx(30.0 + allow(1.0), TOL)
	assert_float(step(rt, p, straight_point(-20.0), 1.0)["d"]).is_equal_approx(30.0, TOL)
	assert_float(step(rt, p, straight_point(-31.5), 1.0)["d"]).is_equal_approx(31.5, TOL)
	# Standing still: only the slack.
	assert_float(step(rt, p, straight_point(-31.5), 0.0)["d"]).is_equal_approx(31.5, TOL)
	assert_float(step(rt, p, straight_point(-32.5), 0.0)["d"]).is_equal_approx(31.5 + T_SLACK, TOL)


func test_rejected_line_crossing_snaps_and_sets_no_wrong_way() -> void:
	# Arrange: keys 2 and 4 crossed, key 6 skipped by a relocate to 340 degrees (no wrap: key_next is 2).
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(200.0))
	assert_int(p.get_key_next()).is_equal(2)
	assert_bool(rt.relocate(p, 7, 0, ring_point(deg_to_rad(340.0)))).is_true()
	# Act: drive over the line.
	var recs: Array[Dictionary] = drive_ring(rt, p, deg_to_rad(340.0), deg_to_rad(365.0))
	# Assert: one rejected crossing, snapped to raw (a drop of about a lap), lap unchanged, no wrong way.
	var rejected: Array[Dictionary] = recs.filter(func(r: Dictionary) -> bool: return r["rejected"])
	assert_int(rejected.size()).is_equal(1)
	var r: Dictionary = rejected[0]
	assert_bool(r["snap"]).is_true()
	assert_float(r["dd"]).is_less(-400.0)
	assert_int(r["lap"]).is_equal(1)
	assert_int(r["line"]).is_equal(0)
	# The snap tick adds nothing to the wrong-way rule (checked on that tick: later forward travel would clear it).
	assert_bool(r["ww"]).is_false()
	assert_float(r["back"]).is_equal(0.0)
	assert_int(p.get_rejected_crossings()).is_equal(1)
	assert_int(p.get_invalid_wraps()).is_equal(1)
	assert_bool(p.is_wrong_way()).is_false()
	assert_float(p.get_back_run()).is_equal(0.0)
	for other in recs:
		if not other["rejected"]:
			assert_bool(other["snap"]).is_false()
			assert_float(absf(other["dd"])).is_less_equal(allow(other["moved"]) + TOL)


func test_backward_line_crossing_snaps() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(3.0))
	# Act: reverse over the line.
	var recs: Array[Dictionary] = drive_ring(rt, p, deg_to_rad(3.0), deg_to_rad(-3.0))
	# Assert: the crossing tick is a snap event; lap 0, behind the line (negative distance), keys all "crossed".
	var crossing: Array[Dictionary] = recs.filter(func(r: Dictionary) -> bool: return r["line"] == -1)
	assert_int(crossing.size()).is_equal(1)
	assert_bool(crossing[0]["snap"]).is_true()
	assert_int(p.get_lap()).is_equal(0)
	assert_int(p.get_key_next()).is_equal(RING_KEYS.size())
	assert_float(p.get_distance()).is_less(0.0)
	assert_float(p.get_distance()).is_greater(-RING_R * deg_to_rad(4.0))


func test_walk_stops_after_max_sector_steps() -> void:
	# Arrange: a jump 10 gates ahead in one tick (GDD E15: teleports must use relocate).
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 0, 0, straight_point(-10.0))).is_true()
	# Act
	var r: Dictionary = step(rt, p, straight_point(-210.0), 200.0)
	# Assert: exactly MAX_SECTOR_STEPS crossings, then held off course (still past the next gate).
	assert_int(CourseRuntime.MAX_SECTOR_STEPS).is_equal(8)
	assert_int(r["gate"]).is_equal(CourseRuntime.MAX_SECTOR_STEPS)
	assert_bool(r["off"]).is_true()
	assert_float(r["d"]).is_equal_approx(10.0, TOL)


# --- wrong way ------------------------------------------------------------------------------------------------------------

func test_wrong_way_sets_at_wrong_way_distance_of_backward_travel() -> void:
	# Arrange: 50 m, parallel gates (exact distances).
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 2, 0, straight_point(-50.0))).is_true()
	# Standing still (turned around or not) adds nothing (GDD E17).
	for i in 5:
		step(rt, p, straight_point(-50.0), 0.0)
	assert_float(p.get_back_run()).is_equal(0.0)
	# Act: slide back 1 m per tick.
	for i in range(1, 10):
		step(rt, p, straight_point(-50.0 + float(i)), 1.0)
	# Assert: 9 m back is not enough; the 10th metre (back_run == wrong_way_distance) sets it.
	assert_float(p.get_back_run()).is_equal_approx(T_WW_DISTANCE - 1.0, TOL)
	assert_bool(p.is_wrong_way()).is_false()
	step(rt, p, straight_point(-40.0), 1.0)
	assert_float(p.get_back_run()).is_equal(T_WW_DISTANCE)
	assert_bool(p.is_wrong_way()).is_true()


func test_wrong_way_clears_after_wrong_way_clear_of_forward_travel() -> void:
	# Arrange: wrong way set after 10 m back.
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 2, 0, straight_point(-50.0))).is_true()
	for i in range(1, 11):
		step(rt, p, straight_point(-50.0 + float(i)), 1.0)
	assert_bool(p.is_wrong_way()).is_true()
	# Act / Assert: forward travel lowers back_run, but the flag holds until wrong_way_clear (5 m) of forward travel.
	for i in range(1, 5):
		step(rt, p, straight_point(-40.0 - float(i)), 1.0)
		assert_bool(p.is_wrong_way()).is_true()
		assert_float(p.get_back_run()).is_equal_approx(T_WW_DISTANCE - float(i), TOL)
	step(rt, p, straight_point(-45.0), 1.0)
	assert_float(p.get_forward_run()).is_equal_approx(T_WW_CLEAR, TOL)
	assert_bool(p.is_wrong_way()).is_false()
	assert_float(p.get_back_run()).is_equal(0.0)


# --- off course -----------------------------------------------------------------------------------------------------------

func test_off_course_threshold_is_lost_distance() -> void:
	# Arrange: half width 5, lost_distance 4: lateral 9 m is exactly 4 m outside.
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 1, 0, straight_point(-30.0))).is_true()
	# Act / Assert: outside == lost_distance stays on course; beyond it is off course and held.
	assert_float(rt.sector_outside(1, 0, straight_point(-30.0, HALF.x + T_LOST))).is_equal(T_LOST)
	assert_bool(step(rt, p, straight_point(-30.0, HALF.x + T_LOST), 9.0)["off"]).is_false()
	var r: Dictionary = step(rt, p, straight_point(-30.5, HALF.x + T_LOST + 0.01), 1.0)
	assert_bool(r["off"]).is_true()
	assert_float(r["d"]).is_equal_approx(30.0, TOL)


func test_off_course_holds_progress_and_a_full_search_credits_no_gate() -> void:
	# Arrange: slot 3; off course at the ring centre, then reappearing at 200 degrees, four links from the cursor.
	var slot: int = 3
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(20.0), RING_R, slot)
	var held_d: float = p.get_distance()
	var held_s: float = p.get_s()
	var centre: Vector3 = Vector3(0.0, DRIVE_Y, 0.0)
	for i in 3:
		var r: Dictionary = step(rt, p, centre, STEP_M, slot)
		assert_bool(r["off"]).is_true()
		assert_float(r["d"]).is_equal(held_d)
		assert_float(r["s"]).is_equal(held_s)
	# Act: tick by tick at 200 degrees until found.
	var found: Dictionary = {}
	for i in 2 * T_INTERVAL:
		var r: Dictionary = step(rt, p, ring_point(deg_to_rad(200.0)), STEP_M, slot)
		if not r["off"]:
			found = r
			break
		# Held, and no full search off this slot's tick.
		assert_float(r["d"]).is_equal(held_d)
		assert_float(r["s"]).is_equal(held_s)
		assert_bool(r["full"]).is_equal((int(r["tick"]) + slot) % T_INTERVAL == 0)
	# Assert: found by the full search on this slot's tick; keys 2 and 4 skipped are not credited, no line event, smoothed.
	assert_bool(found.is_empty()).is_false()
	assert_bool(found["full"]).is_true()
	assert_int((int(found["tick"]) + slot) % T_INTERVAL).is_equal(0)
	assert_int(found["gate"]).is_equal(4)
	assert_int(found["key"]).is_equal(0)
	assert_int(found["lap"]).is_equal(1)
	assert_int(found["line"]).is_equal(0)
	assert_bool(found["snap"]).is_false()
	assert_float(found["dd"]).is_equal_approx(allow(STEP_M), TOL)


func test_full_searches_are_staggered_by_slot() -> void:
	# Arrange: 12 karts, all off course where no sector is found.
	var rt: CourseRuntime = runtime(ring_course())
	var karts: Array[CourseProgress] = []
	for slot in 12:
		var p: CourseProgress = CourseProgress.new()
		rt.progress(p, ring_point(0.1), STEP_M, true, _tick, slot)
		karts.append(p)
	_tick += 1
	var centre: Vector3 = Vector3(0.0, DRIVE_Y, 0.0)
	for slot in 12:
		rt.progress(karts[slot], centre, STEP_M, true, _tick, slot)
		assert_bool(karts[slot].is_off_course()).is_true()
	_tick += 1
	# Act: two full intervals.
	var per_tick_max: int = 0
	for i in 2 * T_INTERVAL:
		var searched: int = 0
		for slot in 12:
			rt.progress(karts[slot], centre, STEP_M, true, _tick, slot)
			# Assert: a kart searches exactly on ticks where (tick + slot) mod N == 0.
			assert_bool(karts[slot].was_full_searched()).is_equal((_tick + slot) % T_INTERVAL == 0)
			assert_bool(karts[slot].is_off_course()).is_true()
			searched += 1 if karts[slot].was_full_searched() else 0
		per_tick_max = maxi(per_tick_max, searched)
		_tick += 1
	assert_int(per_tick_max).is_equal(ceili(12.0 / float(T_INTERVAL)))


func test_local_search_recovers_two_links_away_without_a_full_search() -> void:
	# Arrange: off course at the centre; slot 0 on a tick that is not its full-search tick.
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(20.0))
	var centre: Vector3 = Vector3(0.0, DRIVE_Y, 0.0)
	step(rt, p, centre, STEP_M)
	while _tick % T_INTERVAL == 0:
		step(rt, p, centre, STEP_M)
	# Act: reappear at 110 degrees, in sector (2, 0), two links ahead of the cursor gate 0.
	var r: Dictionary = step(rt, p, ring_point(deg_to_rad(110.0)), STEP_M)
	# Assert: found by the local search; the key gate 2 it skipped is not credited.
	assert_bool(r["off"]).is_false()
	assert_bool(r["full"]).is_false()
	assert_int(r["gate"]).is_equal(2)
	assert_int(r["key"]).is_equal(0)
	assert_int(CourseRuntime.LOCAL_SEARCH_LINKS).is_equal(2)


func test_a_plane_crossed_far_outside_the_gate_credits_nothing() -> void:
	# Arrange: in sector (1, 0) with no key crossed.
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(80.0))
	var held_d: float = p.get_distance()
	# Act: past gate 2's plane (a key gate) but 20 m outside its quad.
	var r: Dictionary = step(rt, p, ring_point(deg_to_rad(95.0), RING_R + 20.0), 1.0)
	# Assert: off course and held; the key is not credited and the cursor did not cross.
	assert_bool(r["off"]).is_true()
	assert_int(r["key"]).is_equal(0)
	assert_int(r["gate"]).is_equal(1)
	assert_float(r["d"]).is_equal(held_d)


func test_safe_gate_follows_the_cursor_only_when_safe() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(50.0))
	assert_int(p.get_safe_gate()).is_equal(1)
	# Act: unsafe ticks across gate 2.
	for th: float in [deg_to_rad(80.0), deg_to_rad(100.0)]:
		step(rt, p, ring_point(th), STEP_M, 0, false)
	# Assert
	assert_int(p.get_gate()).is_equal(2)
	assert_int(p.get_safe_gate()).is_equal(1)
	step(rt, p, ring_point(deg_to_rad(100.5)), STEP_M, 0, true)
	assert_int(p.get_safe_gate()).is_equal(2)


# --- respawn at gate 0's wrapped respawn (runtime half of the ADR-0004 section 9 test) --------------------------------------

func test_respawn_at_gate0_wrapped_respawn_changes_neither_progress_nor_lap() -> void:
	# Arrange: one full lap (all keys), 10 degrees into lap 2, safe gate 0.
	var rt: CourseRuntime = runtime(ring_course())
	var c: CourseData = ring_course()
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, TAU + deg_to_rad(10.0))
	assert_int(p.get_lap()).is_equal(2)
	assert_int(p.get_key_next()).is_equal(0)
	assert_int(p.get_safe_gate()).is_equal(0)
	var before_d: float = p.get_distance()
	# The wrapped respawn behind the line sits in sector (7, 0), as the builder bakes it.
	var respawn: Vector3 = ring_point(deg_to_rad(350.0))
	var sector: Vector2i = rt.sector_of(respawn)
	assert_that(sector).is_equal(Vector2i(7, 0))
	assert_that(sector).is_equal(ref_sector_of(c, respawn))
	# Act
	assert_bool(rt.relocate(p, sector.x, sector.y, respawn)).is_true()
	# Assert: lap unchanged; distance did not increase (s read across the wrap: s - lap_length on lap 2).
	assert_int(p.get_lap()).is_equal(2)
	assert_int(p.get_key_next()).is_equal(0)
	assert_float(p.get_distance()).is_less(before_d)
	assert_float(p.get_distance()).is_equal_approx(p.get_s(), TOL)
	assert_float(p.get_s()).is_greater(c.lap_length - RING_R * deg_to_rad(20.0))
	# Standing at the respawn changes nothing.
	var at_respawn: float = p.get_distance()
	for i in 5:
		var r: Dictionary = step(rt, p, respawn, 0.0)
		assert_float(r["d"]).is_equal(at_respawn)
		assert_int(r["lap"]).is_equal(2)
		assert_int(r["line"]).is_equal(0)
	# Driving forward over the line earns no lap (the keys were not crossed again).
	var recs: Array[Dictionary] = drive_ring(rt, p, deg_to_rad(350.0), TAU + deg_to_rad(5.0))
	assert_int(recs.filter(func(r: Dictionary) -> bool: return r["rejected"]).size()).is_equal(1)
	assert_int(p.get_lap()).is_equal(2)


func test_two_runs_give_identical_progress_traces() -> void:
	# Arrange / Act
	var traces: Array[PackedFloat64Array] = []
	for run in 2:
		_tick = 0
		var rt: CourseRuntime = runtime(ring_course())
		var p: CourseProgress = CourseProgress.new()
		var trace: PackedFloat64Array = PackedFloat64Array()
		for r in drive_ring(rt, p, 0.0, 1.3 * TAU):
			trace.append(r["d"])
			trace.append(r["s"])
		traces.append(trace)
	# Assert
	assert_array(traces[0]).is_equal(traces[1])
