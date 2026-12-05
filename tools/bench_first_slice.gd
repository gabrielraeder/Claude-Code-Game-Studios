extends SceneTree
## First-slice budget bench (core-rebuild story 012; ADR-0003 Migration Plan step 2; Kart Physics AC-28 first half).
## DEBUG TOOL: every number here is a named bench constant (tuning-values.md allows that in tools/); it changes no game file.
##
## In a running tree, from _physics_process (a Hook node), it drives the native RaceSim with KARTS local karts (the cart,
## core data) over story 007's 48k-triangle mesh for one lap, and times the eight stage calls of every tick with
## Time.get_ticks_usec(). Rows are prebuilt (no writes per tick); the grounded check and the stage reads happen after the
## timed window. Reported per run: the whole tick (the eight bound calls from GDScript), each native stage (stage_usec),
## and the collision time inside step_bodies (collision_usec) as its own line.
##
## THE ROUTE (own call, story 012): driving has no steering yet (DriveState yaw is 0 until story 016) and walls are stubs until
## story 013, so a kart cannot follow the closed track and there is no landing before story 015. A lap is therefore LAP_SEGMENTS
## segments of SEGMENT_LENGTH m: at the start of each segment (every SEGMENT_TICKS ticks) every kart is re-placed with
## RaceSim.place() on its lane, headed along the chord of the segment, and drives straight under scripted throttle and brake
## rows. The kart never leaves the ground: the lanes stay clear of the ramp (RAMP lanes |lateral| >= LANE_MIN) and the run
## counts every grounded loss (it must be 0). place() is between ticks and outside the timed window.
##
## Run (one process at a time; the timings depend on it; use the bench DLL, see tools/bench_first_slice.sh):
##   godot --headless --path . -s res://tools/bench_first_slice.gd -- --out=PATH.txt
## Switches: --out=PATH (summary), --segments=N (lap segments; default one lap, a smaller N is a smoke run),
## --cluster (every kart starts in the same segment: the best case of story 012's first report; the default spreads kart i
## to segment i x LAP_SEGMENTS / KARTS, which is the review's fair case), --allow-any-dll (smoke runs only: without it the
## bench refuses to run unless DogworksCore.build_target() reads "bench", so a timing can never come from the wrong DLL).
## The Godot binary is the editor build (headless); the header prints it as editor_binary.
##
## STORY 024 (Kart Physics AC-28): --full turns every feature on. Contact: kart i drives lane FULL_LANE_FIRST + FULL_LANE_STEP x i,
## so neighbours start inside the cart's contact reach; spread puts pair p (karts 2p and 2p + 1) at segment p x FULL_PAIR_SEGMENTS,
## cluster puts all twelve side by side. Surfaces: the outer lanes are on the grass / sand strips. Walls: steering is live since
## story 016, so the steering karts reach the walls. Air: the middle lanes run over the ramp at s = RAMP_S. Platforms: a spinning
## disc (BenchTrackFixture.add_platform_discs) at the start of every DISC_EVERY_SEGMENTS-th segment, under the lanes near
## DISC_LATERAL; a kart placed over a disc is lifted onto it. Mover pushes: a sweeper box (BenchTrackFixture.add_sweepers) slides
## across the road at the start of every SWEEPER_EVERY_SEGMENTS-th segment (phase SWEEPER_PHASE) and pushes the karts standing in
## its path. Drift: the drift karts (i % DRIFT_EVERY == DRIFT_PHASE, all on the road) drive straight, press drift at phase
## FULL_DRIFT_PRESS_TICK (above the cart's drift_min_speed), steer while they hold it on the throttle until FULL_DRIFT_RELEASE_TICK,
## long enough to charge a tier; the release fires the drift boost,
## which is what the drift counter reads (SNAP_BOOST > 0 on a drifting kart: the snapshot has no drift state yet, TD-024, and the
## debug_drive seam is forbidden in tools/). In --full the run does not fail on airborne ticks (air is a feature); it reports them
## with the other feature counts (FEATURES line, timed ticks only), and it exits 4 naming every feature counter that read 0. The
## AIR_SUBSET line times body + drive over only the ticks where some kart is airborne or landed (p95 over all ticks does not bound
## those rarer, costlier ticks). BODY_DRIVE lines time step_drive + step_bodies per tick (collision included, and without it); the contact
## stage is STAGE name=step_contact. --require-dll=NAME (default "bench") names the DLL the timings must come from: story 024
## measures the debug DLL (the accepted upper bound until 4.8 export templates exist).

const Fixture = preload("res://tools/bench_track_fixture.gd")

## Karts (ADR-0002 / ADR-0003 budget: 12), all local slots.
const KARTS: int = 12
## Length (m) of a route segment and segments in one lap of the 1200 m mesh.
const SEGMENT_LENGTH: float = 40.0
const LAP_SEGMENTS: int = 30
## Ticks between re-placements: the cart reaches its top speed (26 m/s at 14 m/s2) in ~1.9 s and covers a segment in ~2.5 s.
const SEGMENT_TICKS: int = 150
## Ticks at the start of each segment that use the full-throttle row; the rest use the coast row (throttle off, light brake on
## odd karts), so the speed law runs its push, coast and brake branches.
const THROTTLE_TICKS: int = 110
## Lanes: kart i sits at lateral +-(LANE_MIN + LANE_STEP x (i / 2)), alternating sides, so |lateral| >= LANE_MIN keeps the
## ramp (half width 3 m) clear. The road is 7 m each side.
const LANE_MIN: float = 5.0
const LANE_STEP: float = 0.3
## Throttle of kart i on its full-throttle row: THROTTLE_TOP - THROTTLE_STEP x i.
const THROTTLE_TOP: float = 1.0
const THROTTLE_STEP: float = 0.02
## Brake on the odd karts' coast row.
const COAST_BRAKE: float = 0.3
## Steer value written into the row (driving ignores steering until story 016; the value only reaches the snapshot intent).
const STEER_AMPLITUDE: float = 0.5
## Untimed warm-up ticks before the timed lap (one segment).
const WARMUP_TICKS: int = 150
## Event capacity and seed of the race setup (not used by this slice).
const EVENT_CAPACITY: int = 16
const SEED: int = 12
## The registered budget (ms p95 per tick) and the load-probe drop (m) of the query check.
const BUDGET_MS: float = 0.3
const PROBE_MAX_DROP: float = 5.0
## Columns of the per-tick record: total, then the 8 stages, then collision.
const COL_TOTAL: int = 0
const COL_STAGE0: int = 1
const COL_COLLISION: int = 9
## Story 024 revise: 1.0 when some kart was airborne or landed on that tick (read after the timed window), else 0.0.
const COL_AIR: int = 10
const COLS: int = 11
## The only native build variant the budget numbers may come from (the release-flag DLL swapped in by build_native.sh --bench).
const REQUIRED_DLL: String = "bench"
## Story 024 (--full): a platform disc starts every DISC_EVERY_SEGMENTS segments, centred DISC_LATERAL m off the centre line.
const DISC_EVERY_SEGMENTS: int = 5
const DISC_LATERAL: float = -4.5
## Story 024 (--full): kart i drives lane FULL_LANE_FIRST + FULL_LANE_STEP x i (m). 1.5 m apart is inside the cart's contact reach
## (2 x bump_radius 0.85 = 1.7 m), so neighbours touch from the first tick; |lane| > ROAD_HALF (7 m) is grass or sand.
const FULL_LANE_FIRST: float = -8.25
const FULL_LANE_STEP: float = 1.5
## Story 024 (--full, spread): pair p (karts 2p and 2p + 1) starts at segment p x FULL_PAIR_SEGMENTS.
const FULL_PAIR_SEGMENTS: int = 5
## Story 024 (--full): karts with i % DRIFT_EVERY == DRIFT_PHASE drift (karts 2, 6, 10: on the road, not on the grass / sand
## lanes). They drive straight, press the drift button at segment phase FULL_DRIFT_PRESS_TICK (~1 s of throttle: above the cart's
## drift_min_speed of 12 m/s) and hold it with the steer at +-STEER_AMPLITUDE (alternating per drift kart), throttle on, until
## FULL_DRIFT_RELEASE_TICK (> 0.9 s of drift after the 0.4 s hop: the cart's first spark tier), then coast.
const DRIFT_EVERY: int = 4
const DRIFT_PHASE: int = 2
const FULL_DRIFT_PRESS_TICK: int = 60
const FULL_DRIFT_RELEASE_TICK: int = 148
## Story 024 revise (--full): a sweeper box at the start of every segment k with k % SWEEPER_EVERY_SEGMENTS == SWEEPER_PHASE,
## sliding across lateral +-SWEEPER_HALF_RANGE m (the road is 7 m each side).
const SWEEPER_EVERY_SEGMENTS: int = 5
const SWEEPER_PHASE: int = 2
const SWEEPER_HALF_RANGE: float = 6.0
## Exit code of a --full run with a feature that never happened (2 is a setup failure, 3 an airborne first-slice run).
const EXIT_FEATURE_MISSING: int = 4
## Story 024: the registered budgets (ms p95 per tick, architecture.md Performance Budgets): kart physics and driving (12 bodies),
## and kart-vs-kart contact.
const BODY_DRIVE_BUDGET_MS: float = 0.3
const CONTACT_BUDGET_MS: float = 0.2
const STAGE_NAMES: PackedStringArray = ["begin_tick", "apply_events", "step_drive", "step_bodies", "set_remote",
		"step_contact", "step_progress_items_hazards", "end_tick"]

var _out: String = ""
var _segments: int = LAP_SEGMENTS
var _cluster: bool = false
var _allow_any_dll: bool = false
var _full: bool = false
var _require_dll: String = REQUIRED_DLL
## --full feature counts (kart-ticks), read after the timed window.
var _feat_bumped: int = 0
var _feat_knock: int = 0
var _feat_wall: int = 0
var _feat_offroad: int = 0
var _feat_landed: int = 0
var _feat_mover_depen: int = 0
var _feat_disc_starts: int = 0
var _feat_airborne: int = 0
var _feat_drift: int = 0
var _dll: String = ""
## Start segment of kart i (see --cluster).
var _kart_offset: PackedInt32Array = PackedInt32Array()
var _fixture: RefCounted = null
var _query: CollisionQuery = null
var _sim: RaceSim = null
var _frame: PackedVector3Array = PackedVector3Array()
var _frame2: PackedVector3Array = PackedVector3Array()
var _rows_full: PackedFloat32Array = PackedFloat32Array()
var _rows_coast: PackedFloat32Array = PackedFloat32Array()
## --full only: the throttle rows with the drift karts holding drift, and the coast rows with the drift karts still on the throttle
## and holding drift (see FULL_DRIFT_PRESS_TICK).
var _rows_drift: PackedFloat32Array = PackedFloat32Array()
var _rows_drift_coast: PackedFloat32Array = PackedFloat32Array()
var _tick: int = 0
var _timed_ticks: int = 0
var _record: PackedFloat64Array = PackedFloat64Array()
var _airborne: int = 0
var _speed_max: float = 0.0
var _airborne_first: String = ""
var _done: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr("--out=".length())
		elif a.begins_with("--segments="):
			_segments = int(a.substr("--segments=".length()))
		elif a == "--cluster":
			_cluster = true
		elif a == "--allow-any-dll":
			_allow_any_dll = true
		elif a == "--full":
			_full = true
		elif a.begins_with("--require-dll="):
			_require_dll = a.substr("--require-dll=".length())
	if _segments < 1:
		printerr("[bench] --segments must be >= 1")
		quit(2)
		return
	_dll = DogworksCore.build_target()
	if _dll != _require_dll and not _allow_any_dll:
		printerr("[bench] the loaded DLL is '%s', not '%s': swap it in with tools/build_native.sh --bench, name it with --require-dll=NAME (or pass --allow-any-dll for a smoke run)" % [_dll, _require_dll])
		quit(2)
		return
	if Engine.physics_ticks_per_second != DogworksCore.sim_hz():
		printerr("[bench] physics_ticks_per_second %d is not the native SIM_HZ %d" % [Engine.physics_ticks_per_second, DogworksCore.sim_hz()])
		quit(2)
		return
	for i in KARTS:
		if _full:
			@warning_ignore("integer_division")
			_kart_offset.append(0 if _cluster else (i / 2) * FULL_PAIR_SEGMENTS)
		else:
			@warning_ignore("integer_division")
			_kart_offset.append(0 if _cluster else i * LAP_SEGMENTS / KARTS)
	var settings_problem: String = CollisionBootCheck.assert_boot_settings()
	if not settings_problem.is_empty():
		printerr("[bench] boot settings: %s" % settings_problem)
		quit(2)
		return
	_fixture = Fixture.new()
	_fixture.build()
	if _full:
		var arcs: PackedFloat32Array = PackedFloat32Array()
		for k in range(0, LAP_SEGMENTS, DISC_EVERY_SEGMENTS):
			arcs.append(SEGMENT_LENGTH * float(k))
		_fixture.add_platform_discs(arcs, DISC_LATERAL)
		var sweep_arcs: PackedFloat32Array = PackedFloat32Array()
		for k in range(SWEEPER_PHASE, LAP_SEGMENTS, SWEEPER_EVERY_SEGMENTS):
			sweep_arcs.append(SEGMENT_LENGTH * float(k))
		_fixture.add_sweepers(sweep_arcs, SWEEPER_HALF_RANGE)
	_frame.resize(4)
	_frame2.resize(4)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(_fixture.data, surfaces, walls, PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		printerr("[bench] load check failed: %s" % checked.problem)
		quit(2)
		return
	_query = checked.query
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	var roles: PackedInt32Array = PackedInt32Array()
	var vehicles: Array = []
	for i in KARTS:
		roles.append(RaceLayout.ROLE_LOCAL)
		vehicles.append(stats.pack_native())
	_sim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": KARTS, "slot_roles": roles,
		"seeds": PackedInt64Array([SEED]), "event_capacity": EVENT_CAPACITY,
		"slot_vehicles": vehicles, "config": config.pack_native(), "surfaces": surfaces.pack_native(), "walls": walls.pack_native(),
		"query": _query,
	})
	if _sim == null:
		printerr("[bench] RaceSim.create failed")
		_query.dispose()
		_query = null
		quit(2)
		return
	_build_rows()
	_timed_ticks = _segments * SEGMENT_TICKS
	_record.resize(_timed_ticks * COLS)
	print("[bench] karts=%d lap_segments=%d segment_ticks=%d timed_ticks=%d ground_tris=%d movers=%d physics_ticks=%d dll=%s start=%s full=%s editor_binary=%s editor_debug=%s" % [
		KARTS, _segments, SEGMENT_TICKS, _timed_ticks, _fixture.data.ground_triangle_count(), _fixture.data.movers.size(), Engine.physics_ticks_per_second,
		_dll, "cluster" if _cluster else "spread", _full, OS.has_feature("editor"), OS.is_debug_build()])
	var hook: Hook = Hook.new()
	hook.name = &"BenchFirstSliceHook"
	hook.on_tick = _on_tick
	root.add_child(hook)


## The two scripted driver rows of every kart: full throttle, and coast (odd karts brake lightly).
func _build_rows() -> void:
	_rows_full.resize(KARTS * RaceLayout.DRIVER_STRIDE)
	_rows_full.fill(0.0)
	_rows_coast.resize(KARTS * RaceLayout.DRIVER_STRIDE)
	_rows_coast.fill(0.0)
	for i in KARTS:
		var base: int = i * RaceLayout.DRIVER_STRIDE
		var steer: float = STEER_AMPLITUDE if i % 3 == 0 else (-STEER_AMPLITUDE if i % 3 == 1 else 0.0)
		_rows_full[base + RaceLayout.DRIVER_STEER] = steer
		_rows_full[base + RaceLayout.DRIVER_THROTTLE] = THROTTLE_TOP - THROTTLE_STEP * float(i)
		_rows_coast[base + RaceLayout.DRIVER_STEER] = steer
		_rows_coast[base + RaceLayout.DRIVER_BRAKE] = COAST_BRAKE if i % 2 == 1 else 0.0
	_rows_drift = _rows_full.duplicate()
	_rows_drift_coast = _rows_coast.duplicate()
	if not _full:
		return
	for i in KARTS:
		if not _drifts(i):
			continue
		var base: int = i * RaceLayout.DRIVER_STRIDE
		@warning_ignore("integer_division")
		var drift_steer: float = STEER_AMPLITUDE if (i / DRIFT_EVERY) % 2 == 0 else -STEER_AMPLITUDE
		_rows_full[base + RaceLayout.DRIVER_STEER] = 0.0
		_rows_coast[base + RaceLayout.DRIVER_STEER] = 0.0
		_rows_drift[base + RaceLayout.DRIVER_STEER] = drift_steer
		_rows_drift_coast[base + RaceLayout.DRIVER_STEER] = drift_steer
		_rows_drift[base + RaceLayout.DRIVER_DRIFT] = 1.0
		_rows_drift_coast[base + RaceLayout.DRIVER_THROTTLE] = _rows_full[base + RaceLayout.DRIVER_THROTTLE]
		_rows_drift_coast[base + RaceLayout.DRIVER_BRAKE] = 0.0
		_rows_drift_coast[base + RaceLayout.DRIVER_DRIFT] = 1.0


## True for a --full drift kart (see DRIFT_PHASE).
static func _drifts(i: int) -> bool:
	return i % DRIFT_EVERY == DRIFT_PHASE


## Places every kart at the start of segment [param segment] on its lane, heading along the segment chord. Between ticks.
## [param timed] true counts the disc starts (the warm-up placement is not counted).
func _place_segment(segment: int, timed: bool) -> void:
	for i in KARTS:
		var s0: float = SEGMENT_LENGTH * float((segment + _kart_offset[i]) % LAP_SEGMENTS)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		@warning_ignore("integer_division")
		var lateral: float = side * (LANE_MIN + LANE_STEP * float(i / 2))
		if _full:
			lateral = FULL_LANE_FIRST + FULL_LANE_STEP * float(i)
		_fixture.frame_at(s0, lateral, _frame)
		_fixture.frame_at(s0 + SEGMENT_LENGTH, lateral, _frame2)
		var up: Vector3 = _frame[2]
		var chord: Vector3 = _frame2[0] - _frame[0]
		var heading: Vector3 = (chord - up * chord.dot(up)).normalized()
		var basis: Basis = Basis(up.cross(-heading), up, -heading)
		var p: Vector3 = _frame[0]
		if _full and _on_disc(s0, lateral):
			p += up * Fixture.DISC_LIFT
			_feat_disc_starts += 1 if timed else 0
		_sim.place(i, PackedFloat32Array([p.x, p.y, p.z, basis.x.x, basis.x.y, basis.x.z, basis.y.x, basis.y.y, basis.y.z, basis.z.x, basis.z.y, basis.z.z]))


## True when a kart placed at arc [param s0] and lane [param lateral] stands over a platform disc (--full layout).
func _on_disc(s0: float, lateral: float) -> bool:
	var segment: int = roundi(s0 / SEGMENT_LENGTH)
	return segment % DISC_EVERY_SEGMENTS == 0 and absf(lateral - DISC_LATERAL) < Fixture.DISC_RADIUS


## --full: counts this tick's features from the published snapshot (after the timed window; one array reference per tick).
func _count_features() -> void:
	var snaps: PackedFloat32Array = _sim.snapshots()
	for i in KARTS:
		var base: int = i * RaceLayout.SNAP_STRIDE
		var ev: int = int(snaps[base + RaceLayout.SNAP_EVENTS])
		var surface: int = int(snaps[base + RaceLayout.SNAP_SURFACE])
		_feat_bumped += 1 if (int(snaps[base + RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_BUMPED) != 0 else 0
		_feat_knock += 1 if snaps[base + RaceLayout.SNAP_KNOCK] > 0.0 else 0
		_feat_wall += 1 if (ev & (KartBody.EV_WALL_TOUCH | KartBody.EV_WALL_IMPACT)) != 0 else 0
		_feat_landed += 1 if (ev & KartBody.EV_LANDED) != 0 else 0
		_feat_mover_depen += 1 if (ev & KartBody.EV_DEPEN_MOVER) != 0 else 0
		_feat_offroad += 1 if surface == Fixture.SURF_GRASS or surface == Fixture.SURF_SAND else 0
		_feat_airborne += 1 if snaps[base + RaceLayout.SNAP_GROUNDED] == 0.0 else 0
		_feat_drift += 1 if (_drifts(i) and snaps[base + RaceLayout.SNAP_BOOST] > 0.0) else 0


func _on_tick() -> void:
	if _done:
		return
	var measured: int = _tick - WARMUP_TICKS
	if measured >= _timed_ticks:
		_finish()
		return
	# The warm-up segment is the lap's last one, so the first timed tick starts segment 0 (WARMUP_TICKS == SEGMENT_TICKS).
	var segment_index: int = LAP_SEGMENTS - 1
	if measured >= 0:
		@warning_ignore("integer_division")
		segment_index = (measured / SEGMENT_TICKS) % LAP_SEGMENTS
	var phase: int = (_tick % SEGMENT_TICKS)
	if phase == 0:
		_place_segment(segment_index, measured >= 0)
	var rows: PackedFloat32Array = _rows_full if phase < THROTTLE_TICKS else _rows_coast
	if _full and phase >= FULL_DRIFT_PRESS_TICK and phase < FULL_DRIFT_RELEASE_TICK:
		rows = _rows_drift if phase < THROTTLE_TICKS else _rows_drift_coast
	var t0: int = Time.get_ticks_usec()
	_sim.begin_tick(_tick)
	_sim.apply_events(_no_headers, _no_payload)
	_sim.step_drive(rows)
	_sim.step_bodies()
	_sim.set_remote(_no_payload, 0)
	_sim.step_contact()
	_sim.step_progress_items_hazards()
	_sim.end_tick()
	var us: int = Time.get_ticks_usec() - t0
	if measured >= 0:
		var base: int = measured * COLS
		var stages: PackedFloat64Array = _sim.stage_usec()
		_record[base + COL_TOTAL] = float(us)
		for s in STAGE_NAMES.size():
			_record[base + COL_STAGE0 + s] = stages[s]
		_record[base + COL_COLLISION] = _sim.collision_usec()
	_speed_max = maxf(_speed_max, _sim.snapshot_speed(0))
	if _full and measured >= 0:
		_count_features()
		_record[measured * COLS + COL_AIR] = 1.0 if _air_tick() else 0.0
	for i in KARTS:
		if not _sim.slot_grounded(i):
			_airborne += 1
			if _airborne_first.is_empty():
				_airborne_first = "tick %d kart %d at %s" % [_tick, i, _sim.snapshot_position(i)]
	_tick += 1


## True when some kart is airborne in the published snapshot or landed on this tick (EV_LANDED).
func _air_tick() -> bool:
	var snaps: PackedFloat32Array = _sim.snapshots()
	for i in KARTS:
		var base: int = i * RaceLayout.SNAP_STRIDE
		if snaps[base + RaceLayout.SNAP_GROUNDED] == 0.0 or (int(snaps[base + RaceLayout.SNAP_EVENTS]) & KartBody.EV_LANDED) != 0:
			return true
	return false


var _no_headers: PackedInt32Array = PackedInt32Array()
var _no_payload: PackedFloat32Array = PackedFloat32Array()


## Value at quantile [param q] (0..1) of sorted [param v]: the ceil(q n)-th smallest.
static func _pct(v: PackedFloat64Array, q: float) -> float:
	return v[clampi(int(ceil(q * float(v.size()))) - 1, 0, v.size() - 1)]


## Sorted copy of column [param col] of the record.
func _column(col: int) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(_timed_ticks)
	for k in _timed_ticks:
		out[k] = _record[k * COLS + col]
	out.sort()
	return out


## The summary line of an already sorted per-tick series [param v].
func _sorted_line(label: String, v: PackedFloat64Array) -> String:
	var sum: float = 0.0
	for x in v:
		sum += x
	return "%s median_us=%.2f p95_us=%.2f p99_us=%.2f max_us=%.2f mean_us=%.2f" % [label, _pct(v, 0.5), _pct(v, 0.95), _pct(v, 0.99), v[v.size() - 1], sum / float(v.size())]


func _line(label: String, col: int) -> String:
	var v: PackedFloat64Array = _column(col)
	var sum: float = 0.0
	for x in v:
		sum += x
	return "%s median_us=%.2f p95_us=%.2f p99_us=%.2f max_us=%.2f mean_us=%.2f" % [label, _pct(v, 0.5), _pct(v, 0.95), _pct(v, 0.99), v[v.size() - 1], sum / float(v.size())]


func _finish() -> void:
	_done = true
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[bench] first slice karts=%d timed_ticks=%d engine=%s dll=%s start=%s editor_binary=%s editor_debug=%s" % [KARTS, _timed_ticks, Engine.get_version_info()["string"], _dll, "cluster" if _cluster else "spread", OS.has_feature("editor"), OS.is_debug_build()])
	lines.append(_line("BENCH section=whole_tick", COL_TOTAL))
	for s in STAGE_NAMES.size():
		lines.append(_line("STAGE name=%s" % STAGE_NAMES[s], COL_STAGE0 + s))
	lines.append(_line("COLLISION section=inside_step_bodies", COL_COLLISION))
	var sums: PackedFloat64Array = PackedFloat64Array()
	sums.resize(_timed_ticks)
	for k in _timed_ticks:
		for st in STAGE_NAMES.size():
			sums[k] += _record[k * COLS + COL_STAGE0 + st]
	sums.sort()
	lines.append("STAGE_SUM section=sum_of_the_8_native_stages median_us=%.2f p95_us=%.2f max_us=%.2f (whole tick minus this is the GDScript call cost)" % [_pct(sums, 0.5), _pct(sums, 0.95), sums[sums.size() - 1]])
	var bodies: PackedFloat64Array = PackedFloat64Array()
	bodies.resize(_timed_ticks)
	for k in _timed_ticks:
		bodies[k] = _record[k * COLS + COL_STAGE0 + 3] - _record[k * COLS + COL_COLLISION]
	bodies.sort()
	lines.append("BODY_OTHER section=step_bodies_minus_collision median_us=%.2f p95_us=%.2f" % [_pct(bodies, 0.5), _pct(bodies, 0.95)])
	# Story 024: body + drive() per tick (stages step_drive and step_bodies, the collision queries inside step_bodies included), and
	# the same without the collision time (which has its own 0.3 ms row in architecture.md).
	var body_drive: PackedFloat64Array = PackedFloat64Array()
	var body_drive_nc: PackedFloat64Array = PackedFloat64Array()
	body_drive.resize(_timed_ticks)
	body_drive_nc.resize(_timed_ticks)
	for k in _timed_ticks:
		var bd: float = _record[k * COLS + COL_STAGE0 + RaceLayout.STAGE_STEP_DRIVE] + _record[k * COLS + COL_STAGE0 + RaceLayout.STAGE_STEP_BODIES]
		body_drive[k] = bd
		body_drive_nc[k] = bd - _record[k * COLS + COL_COLLISION]
	body_drive.sort()
	body_drive_nc.sort()
	lines.append(_sorted_line("BODY_DRIVE section=step_drive_plus_step_bodies", body_drive))
	lines.append(_sorted_line("BODY_DRIVE section=step_drive_plus_step_bodies_minus_collision", body_drive_nc))
	var contact: PackedFloat64Array = _column(COL_STAGE0 + RaceLayout.STAGE_STEP_CONTACT)
	var missing: PackedStringArray = PackedStringArray()
	if _full:
		lines.append("FEATURES kart_ticks=%d bumped=%d knock=%d wall=%d offroad=%d airborne=%d landed=%d mover_depenetrations=%d disc_starts=%d drift=%d movers=%d (kart-ticks of the timed window; drift = drift-kart ticks with SNAP_BOOST > 0)" % [
			_timed_ticks * KARTS, _feat_bumped, _feat_knock, _feat_wall, _feat_offroad, _feat_airborne, _feat_landed, _feat_mover_depen,
			_feat_disc_starts, _feat_drift, _fixture.data.movers.size()])
		var counters: Dictionary = {"bumped": _feat_bumped, "wall": _feat_wall, "offroad": _feat_offroad, "landed": _feat_landed,
				"mover_depen": _feat_mover_depen, "airborne": _feat_airborne, "disc_starts": _feat_disc_starts, "drift": _feat_drift}
		for key: String in counters:
			if int(counters[key]) == 0:
				missing.append(key)
		var air_bd: PackedFloat64Array = PackedFloat64Array()
		for k in _timed_ticks:
			if _record[k * COLS + COL_AIR] != 0.0:
				air_bd.append(_record[k * COLS + COL_STAGE0 + RaceLayout.STAGE_STEP_DRIVE] + _record[k * COLS + COL_STAGE0 + RaceLayout.STAGE_STEP_BODIES])
		air_bd.sort()
		if air_bd.is_empty():
			lines.append("AIR_SUBSET section=step_drive_plus_step_bodies ticks=0 of %d (no tick with a kart airborne or landing)" % _timed_ticks)
		else:
			lines.append(_sorted_line("AIR_SUBSET section=step_drive_plus_step_bodies ticks=%d of %d (%.1f%%)" % [air_bd.size(), _timed_ticks, 100.0 * float(air_bd.size()) / float(_timed_ticks)], air_bd))
		if not missing.is_empty():
			lines.append("FEATURES_MISSING %s (each read 0 kart-ticks: the --full run did not exercise it)" % ",".join(missing))
	lines.append("BUDGET_INPUTS dll=%s start=%s full=%s body_drive_p95_us=%.2f body_drive_budget_us=%d contact_p95_us=%.2f contact_budget_us=%d" % [
		_dll, "cluster" if _cluster else "spread", _full, _pct(body_drive, 0.95), int(BODY_DRIVE_BUDGET_MS * 1000.0), _pct(contact, 0.95),
		int(CONTACT_BUDGET_MS * 1000.0)])
	lines.append("SPEED kart0_max_mps=%.2f (the cart's top speed is 26 m/s on road)" % _speed_max)
	lines.append("GROUNDED airborne_kart_ticks=%d %s" % [_airborne, "ok" if _airborne == 0 else "TOOK_OFF " + _airborne_first])
	var whole: PackedFloat64Array = _column(COL_TOTAL)
	lines.append("VERDICT_INPUTS dll=%s start=%s whole_tick_p95_us=%.2f collision_p95_us=%.2f budget_us=%d" % [_dll, "cluster" if _cluster else "spread", _pct(whole, 0.95), _pct(_column(COL_COLLISION), 0.95), int(BUDGET_MS * 1000.0)])
	var text: String = "\n".join(lines)
	print(text)
	if not _out.is_empty():
		var file: FileAccess = FileAccess.open(_out, FileAccess.WRITE)
		if file == null:
			printerr("[bench] cannot write %s" % _out)
		else:
			file.store_string(text + "\n")
			file.close()
	_sim.dispose()
	_sim = null
	_query.dispose()
	_query = null
	if not missing.is_empty():
		printerr("[bench] --full: no %s in the timed window" % ", ".join(missing))
		quit(EXIT_FEATURE_MISSING)
		return
	quit(0 if (_airborne == 0 or _full) else 3)


## Calls [member on_tick] every physics tick.
class Hook extends Node:
	var on_tick: Callable

	func _physics_process(_delta: float) -> void:
		on_tick.call()
