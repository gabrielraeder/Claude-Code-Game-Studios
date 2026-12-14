extends GdUnitTestSuite
## Core-rebuild story 031: the native CourseRuntime progress rule and CourseProgress state (ADR-0004 sections 3-4, ADR-0007
## section 1 "Course runtime"; design/gdd/course-data.md 3.3.1, 3.3.3, 4.1, 4.3, 4.6, E12-E15, E17). Fixture courses are
## built in code, no file I/O: a ring of 8 main gates (non-parallel, 45 degrees apart) with a chord branch that forks after
## gate 2 and merges at gate 4, and a straight of parallel gates 20 m apart where s is exact.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const FL = preload("res://tests/unit/course/fork_lane_fixtures.gd")
const RP = preload("res://tests/unit/course/route_pack_fixtures.gd")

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
# Fine step (m) for the fork and merge continuity check, and its bound: |ds - r x moved| per fine step, r from the fixture.
const FINE_STEP_M: float = 0.1
const CONT_TOL: float = 0.06
# The line-crossing tick's dd is within this fraction of the mean dd of the 3 ticks either side.
const LINE_DD_REL_TOL: float = 0.05
# A gate_s past lap_length by less than this is float32 rounding the loader tolerates (GATE_S_LAP_TOLERANCE is 1e-3).
const S_FLOAT32_SLOP: float = 5e-4
const TOL: float = 1e-4
const LOOSE_TOL: float = 1e-3
# Kart B of the determinism trace drives this far (m) outside kart A's line, inside the corridor.
const TRACE_LANE_M: float = 2.0
## Story 034 lane fixtures (parallel_course): the long branch's fork, merge, offset and the main gate the cursor sits on,
## and the tie fixtures' lane offset (> HALF.x, so a kart on the centre line is outside every lane).
const LONG_FORK: int = 1
const LONG_MERGE: int = 10
const LONG_BRANCH_X: float = 30.0
const LONG_CURSOR_GATE: int = 6
const TIE_LANE_X: float = 20.0
# Story 032 (schema 2): fixture respawns sit this far (m) behind their gate; the grid follows the frozen GDD 4.4 layout.
const RESPAWN_BACK_M: float = 1.0
const GRID_BEHIND_M: float = 6.0
const GRID_ROW_M: float = 8.0
const GRID_LATERAL_M: float = 2.5

const EXPECTED_COURSE_KEYS: Array[String] = ["schema_version", "lap_length", "gate_origin", "gate_right", "gate_up", "gate_fwd",
	"gate_half", "gate_s", "gate_group", "gate_next_start", "gate_next", "gate_prev_start", "gate_prev", "key_groups",
	"gate_respawn", "respawn_origin", "respawn_x", "respawn_y", "respawn_z", "respawn_sector_gate", "respawn_sector_link",
	"respawn_fallback", "grid_origin", "grid_sector_gate", "grid_sector_link", "route_closed", "route_length", "route_spacing",
	"route_fork", "route_merge", "route_fork_along", "route_merge_along", "route_min_speed", "route_min_boost",
	"route_lane_count", "route_sample_start", "route_pos", "route_tangent", "route_up", "route_half_left", "route_half_right",
	"route_clear_left", "route_clear_right", "route_edge_flags", "route_s_main", "route_span_next", "route_lane_start",
	"route_lane_offset", "route_hint_start", "route_hint_flags", "route_cap_start", "route_speed_cap", "route_span_start",
	"span_from", "span_to", "span_lat_lo", "span_lat_hi", "span_value", "span_kind", "span_ref", "span_side", "route_kind",
	"box_origin", "box_x", "box_y", "box_z", "box_route", "box_along"]
## The keys schema 3 added (story 054 Part A): every one is refused when missing or of the wrong type.
const SCHEMA3_KEYS: Array[String] = ["route_closed", "route_length", "route_spacing", "route_fork", "route_merge",
	"route_fork_along", "route_merge_along", "route_min_speed", "route_min_boost", "route_lane_count", "route_sample_start",
	"route_pos", "route_tangent", "route_up", "route_half_left", "route_half_right", "route_clear_left", "route_clear_right",
	"route_edge_flags", "route_s_main", "route_span_next", "route_lane_start", "route_lane_offset", "route_hint_start",
	"route_hint_flags", "route_cap_start", "route_speed_cap", "route_span_start", "span_from", "span_to", "span_lat_lo",
	"span_lat_hi", "span_value", "span_kind", "span_ref", "span_side", "route_kind", "box_origin", "box_x", "box_y", "box_z",
	"box_route", "box_along"]
const EXPECTED_COURSE_TYPES: Array[int] = [TYPE_INT, TYPE_FLOAT, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	# schema 3: route_closed .. route_lane_count
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY,
	# route_sample_start .. route_span_next
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY,
	# route_lane_start .. route_span_start
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY,
	# span_from .. span_side, route_kind
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
	TYPE_PACKED_INT32_ARRAY,
	# box_origin .. box_along
	TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY]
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
	add_respawns_and_grid(c)
	RP.attach(c)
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
	add_respawns_and_grid(c)
	RP.attach(c)
	return c


## The first sector (gate, link) that ends at gate [param g]: its first previous gate's link to g.
static func sector_into(c: CourseData, g: int) -> Vector2i:
	var a: int = c.gate_prev[c.gate_prev_start[g]]
	for k in c.gate_next_start[a + 1] - c.gate_next_start[a]:
		if c.gate_next[c.gate_next_start[a] + k] == g:
			return Vector2i(a, k)
	return Vector2i(-1, -1)


## Story 032 (schema 2): one respawn RESPAWN_BACK_M behind each gate on the road, in the first sector ending at the gate,
## each its own fallback, and GRID_SLOTS grid poses behind gate 0 (frozen layout, GDD 4.4) in the first sector ending there.
static func add_respawns_and_grid(c: CourseData) -> void:
	var rp: Array[Transform3D] = []
	for g in c.gate_xform.size():
		var x: Transform3D = c.gate_xform[g]
		var sec: Vector2i = sector_into(c, g)
		rp.append(Transform3D(x.basis, x.origin + x.basis.z * RESPAWN_BACK_M - Vector3.UP * (GATE_Y - DRIVE_Y)))
		c.respawn_sector_gate.append(sec.x)
		c.respawn_sector_link.append(sec.y)
		c.respawn_fallback.append(g)
		c.gate_respawn.append(g)
	c.respawn_pose = rp
	var x0: Transform3D = c.gate_xform[0]
	var line: Vector2i = sector_into(c, 0)
	var gp: Array[Transform3D] = []
	for k in CourseData.GRID_SLOTS:
		var back: float = GRID_BEHIND_M + GRID_ROW_M * float(k >> 1)
		var side: float = GRID_LATERAL_M * (1.0 if k % 2 == 0 else -1.0)
		gp.append(Transform3D(x0.basis, x0.origin + x0.basis.z * back + x0.basis.x * side))
		c.grid_sector_gate.append(line.x)
		c.grid_sector_link.append(line.y)
	c.grid_pose = gp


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


## One progress call at the running tick. The tick advances before the call, so a refused runtime (null rt: a script
## error aborts this function) still ends the callers' "while _tick % T_INTERVAL" loops instead of spinning forever
## (story 054 Part A: a mutant that refuses every fixture course hung those loops for two hours).
func step(rt: CourseRuntime, p: CourseProgress, pos: Vector3, moved: float, slot: int = 0, safe: bool = true) -> Dictionary:
	var tick: int = _tick
	_tick += 1
	var before_d: float = p.get_distance()
	var before_s: float = p.get_s()
	rt.progress(p, pos, moved, safe, tick, slot)
	var rec: Dictionary = {"tick": tick, "moved": moved, "d": p.get_distance(), "dd": p.get_distance() - before_d,
		"s": p.get_s(), "ds": p.get_s() - before_s, "gate": p.get_gate(), "link": p.get_link(), "lap": p.get_lap(),
		"key": p.get_key_next(), "snap": p.was_snapped(), "off": p.is_off_course(), "line": p.get_line_crossed(),
		"rejected": p.is_crossing_rejected(), "full": p.was_full_searched(), "safe_gate": p.get_safe_gate(),
		"ww": p.is_wrong_way(), "back": p.get_back_run(), "fwd": p.get_forward_run()}
	return rec


## Drives the ring from angle th0 to th1 (radians) in steps of about step_m; one record per tick.
func drive_ring(rt: CourseRuntime, p: CourseProgress, th0: float, th1: float, radius: float = RING_R, slot: int = 0,
		step_m: float = STEP_M) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(absf(th1 - th0) * radius / step_m))
	var last: Vector3 = ring_point(th0, radius)
	for i in range(1, n + 1):
		var pos: Vector3 = ring_point(lerpf(th0, th1, float(i) / float(n)), radius)
		out.append(step(rt, p, pos, last.distance_to(pos), slot))
		last = pos
	return out


## Drives the straight line from a to b in steps of about step_m.
func drive_line(rt: CourseRuntime, p: CourseProgress, a: Vector3, b: Vector3, step_m: float = STEP_M) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = maxi(1, ceili(a.distance_to(b) / step_m))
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
	assert_array(CourseData.NATIVE_ROUTE_KEYS).is_equal(SCHEMA3_KEYS.slice(0, CourseData.NATIVE_ROUTE_KEYS.size()))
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
	# Schema 3 (story 054 Part A): every new key, missing or of the wrong type, is refused by name.
	for key: String in SCHEMA3_KEYS:
		var gone: Dictionary = ring_course().pack_native()
		gone.erase(key)
		var msg: String = CourseRuntime.validate_packed(gone)
		assert_str(msg).override_failure_message("missing %s gave '%s'" % [key, msg]).contains("packed key '%s' is missing" % key)
		var typed: Dictionary = ring_course().pack_native()
		typed[key] = 1
		msg = CourseRuntime.validate_packed(typed)
		assert_str(msg).override_failure_message("wrong type %s gave '%s'" % [key, msg]).contains("packed key '%s' has type int" % key)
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
	# Arrange: drive the arc to gate 2, the chord branch through gate 8, and merge at gate 4, in fine steps.
	var c: CourseData = ring_course()
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	var recs: Array[Dictionary] = drive_ring(rt, p, 0.0, ring_angle(2), RING_R, 0, FINE_STEP_M)
	recs.append_array(drive_line(rt, p, ring_point(ring_angle(2)), ring_point(ring_angle(4)), FINE_STEP_M))
	recs.append_array(drive_ring(rt, p, ring_angle(4), ring_angle(4) + 0.25, RING_R, 0, FINE_STEP_M))
	# Assert: every tick: no snap, |dd| within allow; s moves at the sector's rate r within CONT_TOL per fine step (over the
	# distance driven since the last tick not held: the fork costs one held tick, then the local search takes the branch),
	# including the ticks where the cursor moves to gate 8 and to gate 4. The cursor took the branch.
	var held_run: int = 0
	var pending: float = 0.0
	var checked_transitions: int = 0
	var last_gate: int = 0
	for r in recs:
		pending += float(r["moved"])
		assert_bool(r["snap"]).is_false()
		assert_float(absf(r["dd"])).is_less_equal(allow(r["moved"]) + TOL)
		held_run = held_run + 1 if r["off"] else 0
		assert_int(held_run).is_less_equal(1)
		if r["off"]:
			continue
		var rate: float = sector_rate(c, r["gate"], r["link"])
		assert_float(absf(float(r["ds"]) - rate * pending)).is_less_equal(CONT_TOL * pending / FINE_STEP_M)
		if int(r["gate"]) != last_gate and (int(r["gate"]) == BRANCH_GATE or int(r["gate"]) == 4):
			checked_transitions += 1
		last_gate = int(r["gate"])
		pending = 0.0
	assert_int(checked_transitions).is_equal(2)
	assert_array(gate_sequence(recs)).is_equal([0, 1, 2, BRANCH_GATE, 4])
	assert_int(p.get_key_next()).is_equal(2)
	# And the main road through the same fork is continuous too.
	var q: CourseProgress = CourseProgress.new()
	var main: Array[Dictionary] = drive_ring(rt, q, 0.0, ring_angle(4) + 0.25, RING_R, 0, FINE_STEP_M)
	for r in main:
		assert_bool(r["off"]).is_false()
		assert_float(absf(float(r["ds"]) - sector_rate(c, r["gate"], r["link"]) * float(r["moved"]))).is_less_equal(CONT_TOL)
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
	for i in recs.size():
		var r: Dictionary = recs[i]
		assert_bool(r["snap"]).is_false()
		assert_bool(r["off"]).is_false()
		assert_float(absf(r["dd"])).is_less_equal(allow(r["moved"]) + TOL)
		assert_float(r["dd"]).is_greater(0.0)
		assert_int(r["safe_gate"]).is_equal(r["gate"])
		if r["line"] == 1:
			lines += 1
			# Continuous: the crossing tick's dd is within 5 % of the mean dd of the 3 ticks either side.
			var mean: float = 0.0
			for j: int in [i - 3, i - 2, i - 1, i + 1, i + 2, i + 3]:
				mean += float(recs[j]["dd"]) / 6.0
			assert_float(absf(float(r["dd"]) - mean)).is_less_equal(LINE_DD_REL_TOL * mean)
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
	# Arrange: slot 3; off course at the ring centre, then reappearing at 200 degrees, four links from the cursor. Held at 30
	# degrees, so the jump is 170 degrees: under half a lap, where story 032's search-recovery line rule does not run.
	var slot: int = 3
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(30.0), RING_R, slot)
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


# --- story 031 revise -----------------------------------------------------------------------------------------------------

func test_a_crossing_that_snaps_then_gets_lost_holds_distance() -> void:
	# Arrange: keys 2 and 4 only, relocated behind the line at 340 degrees (a forward line crossing will be rejected).
	var c: CourseData = ring_course()
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(200.0))
	assert_bool(rt.relocate(p, 7, 0, ring_point(deg_to_rad(340.0)))).is_true()
	var held_d: float = p.get_distance()
	# 30 m past gate 1 along its travel normal: inside gate 1's corridor (so gate 0 is crossed, rejected, a snap), but
	# about 11 m from sector (1, 0)'s centre line (so the walk gets lost at gate 1).
	var x1: Transform3D = c.gate_xform[1]
	var target: Vector3 = Vector3(x1.origin.x, DRIVE_Y, x1.origin.z) - x1.basis.z * 30.0
	# Act
	var r: Dictionary = step(rt, p, target, STEP_M)
	# Assert: the rejected crossing is counted, but the off-course tick holds distance (no snap applied).
	assert_bool(r["rejected"]).is_true()
	assert_bool(r["off"]).is_true()
	assert_bool(r["snap"]).is_false()
	assert_int(r["gate"]).is_equal(0)
	assert_float(r["d"]).is_equal(held_d)


func test_relocate_resets_the_wrong_way_state() -> void:
	# Arrange: wrong way set, then 1 m forward (back_run 9, forward_run 1).
	var rt: CourseRuntime = runtime(straight_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 2, 0, straight_point(-50.0))).is_true()
	for i in range(1, 11):
		step(rt, p, straight_point(-50.0 + float(i)), 1.0)
	step(rt, p, straight_point(-41.0), 1.0)
	assert_bool(p.is_wrong_way()).is_true()
	assert_float(p.get_forward_run()).is_greater(0.0)
	# Act
	assert_bool(rt.relocate(p, 3, 0, straight_point(-70.0))).is_true()
	# Assert
	assert_bool(p.is_wrong_way()).is_false()
	assert_float(p.get_back_run()).is_equal(0.0)
	assert_float(p.get_forward_run()).is_equal(0.0)


func test_off_course_search_ties_go_to_the_lowest_gate_then_link() -> void:
	# Arrange: cursor gate 2, off course; slot 0 on a tick that is not its full-search tick.
	var c: CourseData = ring_course()
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(100.0))
	var centre: Vector3 = Vector3(0.0, DRIVE_Y, 0.0)
	step(rt, p, centre, STEP_M)
	while _tick % T_INTERVAL == 0:
		step(rt, p, centre, STEP_M)
	# On gate 2's plane and centre line: sectors (1, 0), (2, 0) and (2, 1) are all inside (outside 0). The local search
	# evaluates gate 2 first; the tie still goes to the lowest gate, then link, as in the full search and the builder.
	var on_plane: Vector3 = ring_point(ring_angle(2))
	for sec: Vector2i in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1)]:
		assert_float(rt.sector_outside(sec.x, sec.y, on_plane)).is_equal(0.0)
	# Act
	var r: Dictionary = step(rt, p, on_plane, STEP_M)
	# Assert
	assert_bool(r["off"]).is_false()
	assert_bool(r["full"]).is_false()
	assert_that(Vector2i(r["gate"], r["link"])).is_equal(Vector2i(1, 0))
	assert_that(rt.sector_of(on_plane)).is_equal(Vector2i(1, 0))
	assert_that(ref_sector_of(c, on_plane)).is_equal(Vector2i(1, 0))


func test_queries_refuse_a_non_finite_position() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	# Act / Assert: -1.0 and (-1, -1), never NaN.
	for bad: Vector3 in [Vector3(NAN, DRIVE_Y, 0.0), Vector3(INF, DRIVE_Y, 0.0), Vector3(0.0, -INF, 0.0)]:
		assert_float(rt.sector_fraction(0, 0, bad)).is_equal(-1.0)
		assert_float(rt.sector_outside(0, 0, bad)).is_equal(-1.0)
		assert_that(rt.sector_of(bad)).is_equal(Vector2i(-1, -1))


func test_validation_refuses_unknown_key_groups_duplicate_and_self_links() -> void:
	# Arrange
	var unknown_key: Dictionary = ring_course().pack_native()
	unknown_key["key_groups"] = PackedInt32Array([2, 4, 42])
	var duplicate: Dictionary = ring_course().pack_native()
	var dup_next: Array[PackedInt32Array] = csr([[1], [2], [3, 3], [4], [5], [6], [7], [0], [4]])
	duplicate["gate_next_start"] = dup_next[0]
	duplicate["gate_next"] = dup_next[1]
	var self_link: Dictionary = ring_course().pack_native()
	var self_next: Array[PackedInt32Array] = csr([[1], [2], [3, BRANCH_GATE], [4], [5], [6, 5], [7], [0], [4]])
	self_link["gate_next_start"] = self_next[0]
	self_link["gate_next"] = self_next[1]
	var near_lap: CourseData = ring_course()
	near_lap.gate_s[7] = near_lap.lap_length + S_FLOAT32_SLOP
	var past_lap: CourseData = ring_course()
	past_lap.gate_s[7] = past_lap.lap_length + 0.01
	# Act / Assert
	assert_str(CourseRuntime.validate_packed(unknown_key)).contains("key_groups")
	assert_str(CourseRuntime.validate_packed(unknown_key)).contains("42")
	assert_str(CourseRuntime.validate_packed(duplicate)).contains("twice")
	assert_str(CourseRuntime.validate_packed(self_link)).contains("itself")
	# gate_s is float32 against a double lap_length: within the tolerance it passes, beyond it is refused.
	assert_float(float(near_lap.pack_native()["gate_s"][7])).is_greater(near_lap.lap_length)
	assert_str(CourseRuntime.validate_packed(near_lap.pack_native())).is_empty()
	assert_str(CourseRuntime.validate_packed(past_lap.pack_native())).contains("gate_s")


func test_backward_walk_through_ordinary_gates_and_a_merge() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(200.0))
	assert_int(p.get_key_next()).is_equal(2)
	# Act 1: backward on the main road, 200 to 100 degrees.
	var back: Array[Dictionary] = drive_ring(rt, p, deg_to_rad(200.0), deg_to_rad(100.0))
	# Assert: gates 4, 3, 2 in turn (at the merge the tie goes to gate 3, the lowest); no snap, every step within allow;
	# key 4 un-crossed; wrong way set on the tick the backward distance first reaches wrong_way_distance.
	assert_array(gate_sequence(back)).is_equal([4, 3, 2])
	var back_sum: float = 0.0
	var set_seen: bool = false
	for r in back:
		assert_bool(r["snap"]).is_false()
		assert_bool(r["off"]).is_false()
		assert_float(absf(r["dd"])).is_less_equal(allow(r["moved"]) + TOL)
		back_sum -= float(r["dd"])
		if r["ww"] and not set_seen:
			set_seen = true
			assert_float(back_sum).is_greater_equal(T_WW_DISTANCE)
			assert_float(back_sum + float(r["dd"])).is_less(T_WW_DISTANCE)
		assert_bool(r["ww"]).is_equal(back_sum >= T_WW_DISTANCE)
	assert_bool(set_seen).is_true()
	assert_int(p.get_key_next()).is_equal(1)
	# Act 2: a plane crossed backward far outside the gate (gate 2, a key) credits nothing.
	var far: Dictionary = step(rt, p, ring_point(deg_to_rad(85.0), RING_R + 20.0), 1.0)
	assert_bool(far["off"]).is_true()
	assert_int(far["gate"]).is_equal(2)
	assert_int(far["key"]).is_equal(1)
	# Act 3: backward through the merge along the chord: from past gate 4 back to near gate 2.
	var q: CourseProgress = CourseProgress.new()
	drive_ring(rt, q, 0.0, deg_to_rad(200.0))
	var chord: Array[Dictionary] = drive_ring(rt, q, deg_to_rad(200.0), ring_angle(4))
	chord.append_array(drive_line(rt, q, ring_point(ring_angle(4)), ring_point(ring_angle(2)).lerp(ring_point(ring_angle(4)), 0.1)))
	# Assert: at the merge both predecessor sectors contain the crossing point (outside 0), so ADR-0004's tie rule takes
	# gate 3; one tick off course on the chord, then the local search (links taken either way) finds the branch sector.
	assert_array(gate_sequence(chord)).is_equal([4, 3, BRANCH_GATE, 2])
	var held_run: int = 0
	for r in chord:
		assert_bool(r["snap"]).is_false()
		assert_float(absf(r["dd"])).is_less_equal(allow(r["moved"]) + TOL)
		held_run = held_run + 1 if r["off"] else 0
		assert_int(held_run).is_less_equal(1)
	assert_int(q.get_key_next()).is_equal(1)


func test_full_search_recovers_onto_the_branch_and_reads_the_wrap() -> void:
	# Arrange (a): lap 1, no key, cursor gate 0, off course at the centre.
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, deg_to_rad(20.0))
	var centre: Vector3 = Vector3(0.0, DRIVE_Y, 0.0)
	step(rt, p, centre, STEP_M)
	# Act (a): reappear on the chord past gate 8 (sector (8, 0)), more than 2 links from gate 0.
	var on_branch: Vector3 = ring_point(ring_angle(2)).lerp(ring_point(ring_angle(4)), 0.75)
	var found: Dictionary = recover(rt, p, on_branch, 0)
	# Assert (a): the full search found it; nothing credited.
	assert_bool(found["full"]).is_true()
	assert_that(Vector2i(found["gate"], found["link"])).is_equal(Vector2i(BRANCH_GATE, 0))
	assert_int(found["key"]).is_equal(0)
	assert_int(found["lap"]).is_equal(1)
	assert_int(found["line"]).is_equal(0)
	# Arrange (b): lap 1, key_next 0, cursor gate 3 (placed there), off course.
	var q: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(q, 3, 0, ring_point(deg_to_rad(150.0)))).is_true()
	var held_d: float = q.get_distance()
	step(rt, q, centre, STEP_M)
	# Act (b): reappear behind the line at 340 degrees, sector (7, 0), only by the full search.
	var behind: Dictionary = recover(rt, q, ring_point(deg_to_rad(340.0)), 0)
	assert_bool(behind["full"]).is_true()
	assert_that(Vector2i(behind["gate"], behind["link"])).is_equal(Vector2i(7, 0))
	# Assert (b): s is read across the wrap (s - lap_length): distance moves down towards it and never climbs.
	var target: float = float(behind["s"]) - TAU * RING_R
	assert_float(float(behind["d"])).is_less_equal(held_d)
	var last: float = float(behind["d"])
	for i in 20:
		var r: Dictionary = step(rt, q, ring_point(deg_to_rad(340.0)), 10.0)
		assert_float(float(r["d"])).is_less_equal(last)
		last = float(r["d"])
	assert_float(last).is_equal_approx(target, TOL)
	assert_int(q.get_lap()).is_equal(1)


func test_progress_trace_is_identical_across_runs_and_slot_orders() -> void:
	# Arrange: three karts through the fork, the merge, off course, a full search and a local search; wrong way on one.
	var paths: Array[PackedVector3Array] = trace_paths()
	var orders: Array = [[0, 1, 2], [2, 0, 1]]
	var traces: Array = []
	# Act: one shared runtime per run; run 2 steps the karts in another slot order.
	for order: Array in orders:
		var rt: CourseRuntime = runtime(ring_course())
		var karts: Array[CourseProgress] = [CourseProgress.new(), CourseProgress.new(), CourseProgress.new()]
		var run: Array[PackedFloat64Array] = [PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()]
		for t in paths[0].size():
			for slot: int in order:
				var pos: Vector3 = paths[slot][t]
				var moved: float = 0.0 if t == 0 else paths[slot][t - 1].distance_to(pos)
				var k: CourseProgress = karts[slot]
				rt.progress(k, pos, moved, true, t, slot)
				run[slot].append_array(PackedFloat64Array([k.get_gate(), k.get_link(), k.get_key_next(), k.get_lap(),
					k.get_s(), k.get_distance(), k.get_back_run(), k.get_forward_run(), k.get_invalid_wraps(),
					k.get_rejected_crossings(), k.get_safe_gate(), k.get_line_crossed(), float(k.is_wrong_way()),
					float(k.is_off_course()), float(k.is_crossing_rejected()), float(k.was_snapped()),
					float(k.was_full_searched())]))
		traces.append(run)
	# Assert: per slot, identical traces; and the scripted events happened.
	for slot in 3:
		assert_array(traces[1][slot]).is_equal(traces[0][slot])
	var a: PackedFloat64Array = traces[0][0]
	var stride: int = 17
	var saw: Dictionary = {"branch": false, "full": false, "off": false}
	for i in range(0, a.size(), stride):
		saw["branch"] = saw["branch"] or int(a[i]) == BRANCH_GATE
		saw["off"] = saw["off"] or a[i + 13] > 0.5
		saw["full"] = saw["full"] or a[i + 16] > 0.5
	assert_dict(saw).is_equal({"branch": true, "full": true, "off": true})
	var c3: PackedFloat64Array = traces[0][2]
	var wrong: bool = false
	for i in range(0, c3.size(), stride):
		wrong = wrong or c3[i + 12] > 0.5
	assert_bool(wrong).is_true()


# --- revise helpers -------------------------------------------------------------------------------------------------------

## Distinct consecutive cursor gates of [param recs].
static func gate_sequence(recs: Array[Dictionary]) -> Array[int]:
	var out: Array[int] = []
	for r in recs:
		if out.is_empty() or out[-1] != int(r["gate"]):
			out.append(int(r["gate"]))
	return out


## ds per metre for sector (g, link k) from the fixture: (s_b - s_a) / |o_b - o_a| (s_b = lap_length on the line).
static func sector_rate(c: CourseData, g: int, k: int) -> float:
	var b: int = c.gate_next[c.gate_next_start[g] + k]
	var s_b: float = c.lap_length if c.gate_group[b] == CourseData.LAP_GROUP else float(c.gate_s[b])
	var oa: Vector3 = c.gate_xform[g].origin
	var ob: Vector3 = c.gate_xform[b].origin
	return (s_b - float(c.gate_s[g])) / Vector2(ob.x - oa.x, ob.z - oa.z).length()


## Steps [param p] at [param pos] until it is back on course (at most two search intervals); the record of that tick.
func recover(rt: CourseRuntime, p: CourseProgress, pos: Vector3, slot: int) -> Dictionary:
	for i in 2 * T_INTERVAL:
		var r: Dictionary = step(rt, p, pos, STEP_M, slot)
		if not r["off"]:
			return r
	assert_bool(true).override_failure_message("never recovered").is_false()
	return {}


## Three scripted paths of equal length (ring points, padded with the last point).
static func trace_paths() -> Array[PackedVector3Array]:
	var a: PackedVector3Array = PackedVector3Array()
	for i in 181:
		a.append(ring_point(ring_angle(2) * float(i) / 180.0))
	for i in range(1, 227):
		a.append(ring_point(ring_angle(2)).lerp(ring_point(ring_angle(4)), float(i) / 226.0))
	for i in range(1, 41):
		a.append(ring_point(ring_angle(4) + deg_to_rad(20.0) * float(i) / 40.0))
	for i in 3:
		a.append(Vector3(0.0, DRIVE_Y, 0.0))
	for i in 12:
		a.append(ring_point(deg_to_rad(320.0)))
	for i in 2:
		a.append(Vector3(0.0, DRIVE_Y, 0.0))
	for i in 4:
		a.append(ring_point(deg_to_rad(330.0)))
	var b: PackedVector3Array = PackedVector3Array()
	for v in a:
		var h: float = Vector2(v.x, v.z).length()
		b.append(v if h < 1.0 else Vector3(v.x * (h + TRACE_LANE_M) / h, v.y, v.z * (h + TRACE_LANE_M) / h))
	var c: PackedVector3Array = PackedVector3Array()
	for i in 361:
		c.append(ring_point(deg_to_rad(300.0) * float(i) / 360.0))
	for i in range(1, 61):
		c.append(ring_point(deg_to_rad(300.0 - 50.0 * float(i) / 60.0)))
	for i in 3:
		c.append(Vector3(0.0, DRIVE_Y, 0.0))
	while c.size() < a.size():
		c.append(ring_point(deg_to_rad(100.0)))
	return [a, b, c]


# --- story 034: fork lanes and step 2b (ADR-0004 v3.5 section 4) ----------------------------------------------------------

## The straight course with a fork at gate [param fork] and its merge at gate [param merge]. Lane 0 is the main gates
## fork + 1 .. merge - 1, moved to x = lane_x[0]; lane j >= 1 adds a parallel gate per main gate (same group and s) at
## x = lane_x[j], numbered from STRAIGHT_GATES in lane order (see parallel_gate). Only gate 0 is a key gate.
static func parallel_course(lane_x: Array[float], fork: int, merge: int) -> CourseData:
	var c: CourseData = straight_course()
	var xf: Array[Transform3D] = c.gate_xform
	var nxt: Array = []
	var prv: Array = []
	for i in STRAIGHT_GATES:
		nxt.append([(i + 1) % STRAIGHT_GATES])
		prv.append([(i + STRAIGHT_GATES - 1) % STRAIGHT_GATES])
	for g in range(fork + 1, merge):
		var moved: Transform3D = xf[g]
		moved.origin.x = lane_x[0]
		xf[g] = moved
	for j in range(1, lane_x.size()):
		for g in range(fork + 1, merge):
			var id: int = parallel_gate(j, g, fork, merge)
			xf.append(gate_frame(Vector3(lane_x[j], GATE_Y, -STRAIGHT_SPACING * float(g)), Vector3.FORWARD))
			c.gate_half.append(HALF)
			c.gate_group.append(g)
			c.gate_s.append(STRAIGHT_SPACING * float(g))
			c.gate_key.append(0)
			nxt.append([merge if g == merge - 1 else id + 1])
			prv.append([fork if g == fork + 1 else id - 1])
		nxt[fork].append(parallel_gate(j, fork + 1, fork, merge))
		prv[merge].append(parallel_gate(j, merge - 1, fork, merge))
	c.gate_xform = xf
	var n: Array[PackedInt32Array] = csr(nxt)
	var pv: Array[PackedInt32Array] = csr(prv)
	c.gate_next_start = n[0]
	c.gate_next = n[1]
	c.gate_prev_start = pv[0]
	c.gate_prev = pv[1]
	c.respawn_pose = []
	c.respawn_sector_gate = PackedInt32Array()
	c.respawn_sector_link = PackedInt32Array()
	c.respawn_fallback = PackedInt32Array()
	c.gate_respawn = PackedInt32Array()
	c.grid_pose = []
	c.grid_sector_gate = PackedInt32Array()
	c.grid_sector_link = PackedInt32Array()
	add_respawns_and_grid(c)
	return c


## The gate of parallel_course's lane [param lane] (>= 1) beside main gate [param g].
static func parallel_gate(lane: int, g: int, fork: int, merge: int) -> int:
	return STRAIGHT_GATES + (lane - 1) * (merge - fork - 1) + (g - fork - 1)


## A point on the chord branch, fraction [param f] of the way from gate 2 to gate 4 (gate 8 sits at f = 0.5).
static func chord_point(f: float) -> Vector3:
	return ring_point(ring_angle(2)).lerp(ring_point(ring_angle(4)), f)


func test_ring_fork_lanes_match_the_shared_fixture() -> void:
	# Arrange
	var rt: CourseRuntime = runtime(ring_course())
	# Act
	var table: Array = rt.fork_lanes()
	# Assert: fork 2, merge 4, lane 0 the main arc, lane 1 the chord (tests/unit/course/fork_lane_fixtures.gd RING).
	assert_array(FL.as_plain(table)).is_equal(FL.as_plain(FL.RING))
	assert_array(CourseRuntime.new().fork_lanes()).is_empty()


func test_a_kart_driving_the_branch_is_reassigned_to_the_branch_lane_and_never_goes_off_course() -> void:
	# Arrange: up to the fork on the main arc; the tie at the fork mouth puts the cursor on link 0 (main).
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	drive_ring(rt, p, 0.0, ring_angle(2), RING_R, 0, FINE_STEP_M)
	# Act: the chord branch to the merge, in fine steps.
	var recs: Array[Dictionary] = drive_line(rt, p, ring_point(ring_angle(2)), chord_point(0.9), FINE_STEP_M)
	# Assert: never off course (before step 2b the fork cost a held tick), the cursor reached the branch lane (2, 1) while
	# the main sector was still within lost_distance, and nothing was snapped.
	var switched: bool = false
	for i in recs.size():
		var r: Dictionary = recs[i]
		assert_bool(r["off"]).is_false()
		assert_bool(r["snap"]).is_false()
		if not switched and int(r["gate"]) == 2 and int(r["link"]) == 1:
			switched = true
			var pos: Vector3 = chord_point(0.0).lerp(chord_point(0.9), float(i + 1) / float(recs.size()))
			assert_float(rt.sector_outside(2, 0, pos)).is_less_equal(T_LOST)
	assert_bool(switched).is_true()
	assert_int(p.get_gate()).is_equal(BRANCH_GATE)


func test_lane_reassignment_credits_no_key() -> void:
	# Arrange: a kart placed in main sector (2, 0) by relocate, so key group 2 (gate 2) was never crossed (key_next 0).
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 2, 0, chord_point(0.02))).is_true()
	assert_int(p.get_key_next()).is_equal(0)
	# Act: drive the chord until the cursor is on the branch lane (before gate 8).
	var recs: Array[Dictionary] = drive_line(rt, p, chord_point(0.02), chord_point(0.4), FINE_STEP_M)
	# Assert: the switch to (2, 1) happened, and no key was credited by it (gate 2 is a key gate of group 2). Without step 2b
	# the cursor still reaches (2, 1), by another path: main (2, 0)'s outside passes lost_distance, the kart is held off
	# course for a tick, and step 3's local search finds (2, 1) the next tick. The walk cannot switch lanes here (the kart
	# never leaves (2, 0)'s span). So every tick must be on course, and the switch tick's main outside within lost_distance:
	# only step 2b moves the cursor that way.
	var switched: bool = false
	for i in recs.size():
		var r: Dictionary = recs[i]
		assert_bool(r["off"]).is_false()
		assert_bool(r["full"]).is_false()
		if not switched and int(r["gate"]) == 2 and int(r["link"]) == 1:
			switched = true
			var pos: Vector3 = chord_point(0.02).lerp(chord_point(0.4), float(i + 1) / float(recs.size()))
			assert_float(rt.sector_outside(2, 0, pos)).is_less_equal(T_LOST)
		assert_int(r["key"]).is_equal(0)
		assert_int(r["line"]).is_equal(0)
	assert_bool(switched).is_true()


func test_a_kart_past_the_end_plane_is_a_crossing_not_a_lane_change() -> void:
	# Arrange: cursor on main sector (2, 0), then a point past gate 3's plane (on the chord past gate 8), far outside gate 3's
	# next sector but inside branch sector (8, 0)'s span and corridor.
	var rt: CourseRuntime = runtime(ring_course())
	var p: CourseProgress = CourseProgress.new()
	assert_bool(rt.relocate(p, 2, 0, ring_point(ring_angle(3) - 0.05))).is_true()
	var q: Vector3 = chord_point(0.55)
	assert_float(rt.sector_outside(BRANCH_GATE, 0, q)).is_equal(0.0)
	assert_float(rt.sector_outside(3, 0, q)).is_greater(T_LOST)
	# Act
	var r: Dictionary = step(rt, p, q, ring_point(ring_angle(3) - 0.05).distance_to(q))
	# Assert: step 2's crossing of gate 3 fails (off course, cursor held on (2, 0)); step 2b never moves a kart that is past
	# its sector's end plane.
	assert_bool(r["off"]).is_true()
	assert_int(r["gate"]).is_equal(2)
	assert_int(r["link"]).is_equal(0)


func test_an_off_course_kart_inside_the_other_lane_is_recovered_by_reassignment_without_a_search() -> void:
	# Arrange: fork at gate 1, merge at gate 10, main lane on the centre line, branch lane LONG_BRANCH_X to the side. Cursor on
	# main sector (6, 0), marked off course by a point far on the side away from the branch (so step 2b keeps main).
	var c: CourseData = parallel_course([0.0, LONG_BRANCH_X], LONG_FORK, LONG_MERGE)
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	var z: float = -STRAIGHT_SPACING * (float(LONG_CURSOR_GATE) + 0.5)
	assert_bool(rt.relocate(p, LONG_CURSOR_GATE, 0, straight_point(z))).is_true()
	var r0: Dictionary = step(rt, p, straight_point(z, -LONG_BRANCH_X * 4.0), 0.0, 1)
	assert_bool(r0["off"]).is_true()
	assert_that(Vector2i(r0["gate"], r0["link"])).is_equal(Vector2i(LONG_CURSOR_GATE, 0))
	# The branch sector beside the cursor is more than LOCAL_SEARCH_LINKS (2) links from gate 6 (6-5-4-3-2-1-branch), so
	# only step 2b reaches it on a tick that is not this slot's full-search tick.
	var target: Vector2i = Vector2i(parallel_gate(1, LONG_CURSOR_GATE, LONG_FORK, LONG_MERGE), 0)
	var q: Vector3 = straight_point(z, LONG_BRANCH_X)
	assert_float(rt.sector_outside(LONG_CURSOR_GATE, 0, q)).is_greater(T_LOST)
	assert_float(rt.sector_outside(target.x, target.y, q)).is_equal(0.0)
	while (_tick + 1) % T_INTERVAL == 0:
		step(rt, p, straight_point(z, -LONG_BRANCH_X * 4.0), 0.0, 1)
	# Act
	var r: Dictionary = step(rt, p, q, 1.0, 1)
	# Assert: recovered onto the branch lane with no full search and no key or lap change.
	assert_bool(r["off"]).is_false()
	assert_bool(r["full"]).is_false()
	assert_that(Vector2i(r["gate"], r["link"])).is_equal(target)
	assert_int(r["key"]).is_equal(r0["key"])
	assert_int(r["lap"]).is_equal(r0["lap"])


func test_a_lane_reassignment_tie_with_the_current_sector_keeps_it() -> void:
	# Arrange: fork at gate 1, merge at gate 4; main lane at -TIE_LANE_X, branch at +TIE_LANE_X (mirror images). On the centre
	# line both lanes' sectors are exactly TIE_LANE_X - HALF.x outside.
	var c: CourseData = parallel_course([-TIE_LANE_X, TIE_LANE_X], 1, 4)
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	var q: Vector3 = straight_point(-STRAIGHT_SPACING * 2.5)
	var other: int = parallel_gate(1, 2, 1, 4)
	assert_float(rt.sector_outside(2, 0, q)).is_greater(0.0)
	assert_float(rt.sector_outside(other, 0, q)).is_equal(rt.sector_outside(2, 0, q))
	assert_bool(rt.relocate(p, 2, 0, q)).is_true()
	# Act
	var r: Dictionary = step(rt, p, q, 0.0)
	# Assert: step 2b needs a strictly smaller outside; a tie keeps the current sector.
	assert_that(Vector2i(r["gate"], r["link"])).is_equal(Vector2i(2, 0))


func test_a_lane_reassignment_tie_between_other_lanes_goes_to_the_lowest_sector() -> void:
	# Arrange: fork at gate 1, merge at gate 4; main lane far to the side (3 x TIE_LANE_X), branch lanes 1 and 2 at
	# -TIE_LANE_X and +TIE_LANE_X. On the centre line lanes 1 and 2 tie, both nearer than main.
	var c: CourseData = parallel_course([3.0 * TIE_LANE_X, -TIE_LANE_X, TIE_LANE_X], 1, 4)
	var rt: CourseRuntime = runtime(c)
	var p: CourseProgress = CourseProgress.new()
	var q: Vector3 = straight_point(-STRAIGHT_SPACING * 2.5)
	var lane1: int = parallel_gate(1, 2, 1, 4)
	var lane2: int = parallel_gate(2, 2, 1, 4)
	assert_int(lane1).is_less(lane2)
	assert_float(rt.sector_outside(lane1, 0, q)).is_equal(rt.sector_outside(lane2, 0, q))
	assert_float(rt.sector_outside(lane1, 0, q)).is_less(rt.sector_outside(2, 0, q))
	assert_bool(rt.relocate(p, 2, 0, q)).is_true()
	# Act
	var r: Dictionary = step(rt, p, q, 0.0)
	# Assert: ties go to the lowest sector id (ascending gate, then link), as in the searches.
	assert_that(Vector2i(r["gate"], r["link"])).is_equal(Vector2i(lane1, 0))
