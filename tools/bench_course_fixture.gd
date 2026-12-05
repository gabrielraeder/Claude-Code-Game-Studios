extends RefCounted
## Course runtime bench scenario (core-rebuild story 033; ADR-0004 Validation Criteria "Benchmark" and "Determinism",
## architecture.md Performance Budgets row "Race logic, lap/progress, net send"). DEBUG TOOL: every number here is a named
## bench constant (tuning-values.md allows that in tools/); the progress tuning comes from the game's CourseTuning .tres.
##
## The course is built in code (no file I/O, no randomness): a ring of GATES main gates on radius RADIUS (about 300 sectors,
## the ADR's full-search size), key groups KEY_GROUPS, one respawn behind each gate, 12 grid poses behind gate 0, and a
## closed main CourseRoute sampled every SAMPLE_SPACING_M with a span every SPAN_EVERY_M. Twelve karts start on the grid
## (CourseRuntime.init_grid_progress) and drive the ring at KART_SPEED + slot x SPEED_STEP with a lateral weave inside the
## gate. In the off-course phase every kart drives OFF_COURSE_M outside the ring, so all 12 are off course and their full
## searches are staggered by slot. step() is one tick: progress for the 12 karts in slot order, KartRanking.rank, and the
## route reads of the 11 bots (slots 1 ... 11), each timed.
##
## Route reads are a GDScript stand-in: the native route_sample / spans_ahead / RouteCursor are a later story (ADR-0007
## section 1 lists them on CourseRuntime). Each bot reads three samples ahead (lerped tables) and walks the spans ahead.
## [codeblock]
## const BenchCourse = preload("res://tools/bench_course_fixture.gd")
## var b = BenchCourse.new()
## b.setup()
## for t in 600: b.step(t, false)
## b.dispose()
## [/codeblock]

## Main gates on the ring (ADR-0004 Performance Implications: "about 300 sectors").
const GATES: int = 300
## Ring radius (m): lap = TAU x RADIUS, about 1.5 km, gates about 5 m apart.
const RADIUS: float = 240.0
## Gate centre height and kart drive height (m); the gate is lifted half a height above the road.
const GATE_Y: float = 2.0
const DRIVE_Y: float = 1.0
## Gate half width and half height (m).
const GATE_HALF: Vector2 = Vector2(8.0, 2.0)
## Key groups besides the line (gate index = group id).
const KEY_GROUPS: Array[int] = [75, 150, 225]
## Respawn distance behind its gate (m), and the grid layout behind gate 0 (frozen GDD 4.4 shape).
const RESPAWN_BACK_M: float = 1.0
const GRID_BEHIND_M: float = 6.0
const GRID_ROW_M: float = 8.0
const GRID_LATERAL_M: float = 2.5
## Route sample spacing (m), road half widths and wall clearances (m).
const SAMPLE_SPACING_M: float = 1.0
const ROAD_HALF_M: float = 8.0
const CLEAR_M: float = 12.0
## A span SPAN_LENGTH_M long starts every SPAN_EVERY_M along the route.
const SPAN_EVERY_M: float = 50.0
const SPAN_LENGTH_M: float = 10.0
## Kart speed (m/s): slot i drives KART_SPEED + i x SPEED_STEP.
const KART_SPEED: float = 25.0
const SPEED_STEP: float = 0.5
## Lateral weave: amplitude (m), rate (rad/s) and per-slot phase step (rad).
const WEAVE_M: float = 3.0
const WEAVE_RATE: float = 1.3
const WEAVE_PHASE_STEP: float = 0.9
## Off-course phase: karts drive this far (m) outside the ring line (past the gate half width plus lost_distance).
const OFF_COURSE_M: float = 20.0
## Bot route reads: the three look-ahead distances (m) and the span horizon (m).
const LOOK_AHEAD_M: Array[float] = [0.0, 8.0, 20.0]
const SPAN_HORIZON_M: float = 60.0
## Karts and bots (architecture.md: 12 karts, 1 human or autopilot + 11 bots).
const KARTS: int = 12
const BOTS: int = 11
## ADR-0001 tick length (s).
const SIM_DT: float = 1.0 / 60.0
## Trace fields recorded per kart per tick by trace_row().
const TRACE_STRIDE: int = 11

var course: CourseData
var route: CourseRoute
var runtime: CourseRuntime
var karts: Array[CourseProgress] = []
var finish_tick: PackedInt64Array = PackedInt64Array()
var order: PackedInt32Array = PackedInt32Array()
## Per kart: start angle (rad) and lateral offset (m) from its grid pose; last position.
var _theta0: PackedFloat64Array = PackedFloat64Array()
var _lat0: PackedFloat64Array = PackedFloat64Array()
var _last: PackedVector3Array = PackedVector3Array()
var _samples: Array[RouteSample] = []
## Microseconds of the last step(): progress, ranking, bot reads, all three.
var last_progress_us: int = 0
var last_rank_us: int = 0
var last_bots_us: int = 0
var last_total_us: int = 0
## Spans the bots saw in the last step (keeps the reads observable).
var last_spans_seen: int = 0
## Determinism trace only: slot reverse_slot drives its path backwards (time mirrored) after tick reverse_from, so it turns
## wrong way. -1 (the bench phases) means no kart reverses.
var reverse_slot: int = -1
var reverse_from: int = 0


## Builds the course, the runtime (tuning from CourseTuning.CORE_PATH) and the 12 karts on the grid. "" on success.
func setup() -> String:
	course = build_course()
	route = course.routes[0]
	runtime = CourseRuntime.create(course.pack_native())
	if runtime == null:
		return "CourseRuntime.create refused the bench course"
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	if tuning == null:
		return "no CourseTuning at %s" % CourseTuning.CORE_PATH
	var problem: String = runtime.reload_config(tuning.pack_native())
	if problem != "":
		return problem
	karts.clear()
	finish_tick = PackedInt64Array()
	_theta0 = PackedFloat64Array()
	_lat0 = PackedFloat64Array()
	_last = PackedVector3Array()
	for slot in KARTS:
		var p: CourseProgress = CourseProgress.new()
		if not runtime.init_grid_progress(p, slot):
			return "init_grid_progress refused slot %d" % slot
		karts.append(p)
		finish_tick.append(-1)
		var o: Vector3 = course.grid_pose[slot].origin
		_theta0.append(atan2(o.z, o.x))
		_lat0.append(Vector2(o.x, o.z).length() - RADIUS)
		_last.append(Vector3(o.x, DRIVE_Y, o.z))
	_samples.clear()
	for i in LOOK_AHEAD_M.size():
		_samples.append(RouteSample.new())
	return ""


## Drops the runtime's tables (ADR-0007 dispose rule).
func dispose() -> void:
	if runtime != null:
		runtime.dispose()
	runtime = null


## Kart [param slot]'s position at tick [param t]; [param off] puts it OFF_COURSE_M outside the ring.
func position_at(slot: int, t: int, off: bool) -> Vector3:
	var te: int = t
	if slot == reverse_slot and t > reverse_from:
		te = 2 * reverse_from - t
	var time: float = float(te) * SIM_DT
	var speed: float = KART_SPEED + SPEED_STEP * float(slot)
	var lat: float = _lat0[slot] + WEAVE_M * sin(WEAVE_RATE * time + WEAVE_PHASE_STEP * float(slot))
	if off:
		lat = OFF_COURSE_M
	var r: float = RADIUS + lat
	var th: float = _theta0[slot] + speed * time / RADIUS
	return Vector3(r * cos(th), DRIVE_Y, r * sin(th))


## One tick at [param t]: the 12 karts' progress in slot order, the ranking, and the 11 bots' route reads, each timed
## with Time.get_ticks_usec() (positions are computed before the timed block).
func step(t: int, off: bool) -> void:
	var pos: PackedVector3Array = PackedVector3Array()
	pos.resize(KARTS)
	var moved: PackedFloat64Array = PackedFloat64Array()
	moved.resize(KARTS)
	for slot in KARTS:
		pos[slot] = position_at(slot, t, off)
		moved[slot] = _last[slot].distance_to(pos[slot])
	var t0: int = Time.get_ticks_usec()
	for slot in KARTS:
		runtime.progress(karts[slot], pos[slot], moved[slot], not off, t, slot)
	var t1: int = Time.get_ticks_usec()
	order = KartRanking.rank(karts, finish_tick)
	var t2: int = Time.get_ticks_usec()
	last_spans_seen = 0
	for b in BOTS:
		last_spans_seen += bot_reads(karts[b + 1].get_s())
	var t3: int = Time.get_ticks_usec()
	last_progress_us = t1 - t0
	last_rank_us = t2 - t1
	last_bots_us = t3 - t2
	last_total_us = t3 - t0
	_last = pos


## One bot's route reads at main-route along [param along]: LOOK_AHEAD_M samples (lerped tables into reused RouteSample
## objects) and the spans within SPAN_HORIZON_M. Returns the span count seen.
func bot_reads(along: float) -> int:
	var n: int = route.sample_count()
	var length: float = route.length
	for k in LOOK_AHEAD_M.size():
		var a: float = fposmod(along + LOOK_AHEAD_M[k], length)
		var f: float = a / route.spacing
		var i: int = mini(int(f), n - 2)
		var w: float = f - float(i)
		var out: RouteSample = _samples[k]
		out.position = route.pos[i].lerp(route.pos[i + 1], w)
		out.tangent = route.tangent[i].lerp(route.tangent[i + 1], w).normalized()
		out.up = route.up[i].lerp(route.up[i + 1], w).normalized()
		out.right = out.tangent.cross(out.up)
		out.half_left = lerpf(route.half_left[i], route.half_left[i + 1], w)
		out.half_right = lerpf(route.half_right[i], route.half_right[i + 1], w)
		out.clear_left = lerpf(route.clear_left[i], route.clear_left[i + 1], w)
		out.clear_right = lerpf(route.clear_right[i], route.clear_right[i + 1], w)
		out.edge_flags = route.edge_flags[i]
		out.s_main = lerpf(route.s_main[i], route.s_main[i + 1], w)
	var a0: float = fposmod(along, length)
	var j: int = route.span_next[mini(int(a0 / route.spacing), n - 1)]
	var seen: int = 0
	var spans: int = route.span_count()
	while seen < spans and route.span_from[(j + seen) % spans] < a0 + SPAN_HORIZON_M and j + seen < spans:
		seen += 1
	return seen


## The kart's state at the current tick as TRACE_STRIDE numbers, for the determinism trace.
static func trace_row(p: CourseProgress) -> PackedFloat64Array:
	return PackedFloat64Array([p.get_gate(), p.get_link(), p.get_lap(), p.get_max_lap(), p.get_key_next(), p.get_s(),
		p.get_distance(), float(p.is_off_course()), float(p.is_wrong_way()), float(p.was_full_searched()),
		p.get_rejected_crossings()])


## The bench CourseData (see the file comment). Load time only (allocates).
static func build_course() -> CourseData:
	var c: CourseData = CourseData.new()
	c.lap_length = TAU * RADIUS
	var xf: Array[Transform3D] = []
	var nxt: PackedInt32Array = PackedInt32Array()
	var prv: PackedInt32Array = PackedInt32Array()
	var start: PackedInt32Array = PackedInt32Array()
	for i in GATES:
		var th: float = TAU * float(i) / float(GATES)
		xf.append(_frame(_ring(th, RADIUS, GATE_Y), _tangent(th)))
		c.gate_half.append(GATE_HALF)
		c.gate_group.append(i)
		c.gate_s.append(RADIUS * th)
		c.gate_key.append(1 if i == 0 or KEY_GROUPS.has(i) else 0)
		start.append(i)
		nxt.append((i + 1) % GATES)
		prv.append((i + GATES - 1) % GATES)
	start.append(GATES)
	c.gate_xform = xf
	c.gate_next_start = start
	c.gate_next = nxt
	c.gate_prev_start = start.duplicate()
	c.gate_prev = prv
	c.key_groups = PackedInt32Array(KEY_GROUPS)
	var rp: Array[Transform3D] = []
	for g in GATES:
		var x: Transform3D = xf[g]
		rp.append(Transform3D(x.basis, x.origin + x.basis.z * RESPAWN_BACK_M - Vector3.UP * (GATE_Y - DRIVE_Y)))
		c.respawn_sector_gate.append((g + GATES - 1) % GATES)
		c.respawn_sector_link.append(0)
		c.respawn_fallback.append(g)
		c.gate_respawn.append(g)
	c.respawn_pose = rp
	var x0: Transform3D = xf[0]
	var gp: Array[Transform3D] = []
	for k in CourseData.GRID_SLOTS:
		var back: float = GRID_BEHIND_M + GRID_ROW_M * float(k >> 1)
		var side: float = GRID_LATERAL_M * (1.0 if k % 2 == 0 else -1.0)
		gp.append(Transform3D(x0.basis, x0.origin + x0.basis.z * back + x0.basis.x * side - Vector3.UP * (GATE_Y - DRIVE_Y)))
		c.grid_sector_gate.append(GATES - 1)
		c.grid_sector_link.append(0)
	c.grid_pose = gp
	var routes: Array[CourseRoute] = [build_route()]
	c.routes = routes
	return c


## The closed main route on the ring. Load time only (allocates).
static func build_route() -> CourseRoute:
	var r: CourseRoute = CourseRoute.new()
	r.id = &"main"
	r.kind = CourseRoute.KIND_MAIN
	r.closed = true
	r.length = TAU * RADIUS
	r.spacing = SAMPLE_SPACING_M
	var n: int = int(floor(r.length / SAMPLE_SPACING_M)) + 1
	var span_total: int = int(floor(r.length / SPAN_EVERY_M))
	for k in span_total:
		r.span_from.append(SPAN_EVERY_M * float(k))
		r.span_to.append(SPAN_EVERY_M * float(k) + SPAN_LENGTH_M)
		r.span_lat_lo.append(-ROAD_HALF_M)
		r.span_lat_hi.append(ROAD_HALF_M)
		r.span_value.append(0.0)
		r.span_kind.append(CourseRoute.SPAN_SURFACE)
		r.span_ref.append(0)
		r.span_side.append(CourseRoute.SIDE_NONE)
	for i in n:
		var a: float = minf(float(i) * SAMPLE_SPACING_M, r.length)
		var th: float = a / RADIUS
		r.pos.append(_ring(th, RADIUS, 0.0))
		r.tangent.append(_tangent(th))
		r.up.append(Vector3.UP)
		r.half_left.append(ROAD_HALF_M)
		r.half_right.append(ROAD_HALF_M)
		r.clear_left.append(CLEAR_M)
		r.clear_right.append(CLEAR_M)
		r.edge_flags.append(CourseRoute.EDGE_WALL | (CourseRoute.EDGE_WALL << CourseRoute.EDGE_RIGHT_SHIFT))
		r.s_main.append(a)
		r.span_next.append(mini(int(floor(a / SPAN_EVERY_M)), span_total - 1))
	return r


static func _ring(th: float, radius: float, y: float) -> Vector3:
	return Vector3(radius * cos(th), y, radius * sin(th))


static func _tangent(th: float) -> Vector3:
	return Vector3(-sin(th), 0.0, cos(th))


## A gate pose: travel along [param fwd], up +Y, right = fwd x up (basis.z = -fwd).
static func _frame(origin: Vector3, fwd: Vector3) -> Transform3D:
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	return Transform3D(Basis(right, Vector3.UP, -fwd), origin)
