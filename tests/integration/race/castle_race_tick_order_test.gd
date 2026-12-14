extends GdUnitTestSuite
## Core-rebuild story 050, AC1's Castle half (Held at Blocked "To finish", 2026-12-10): the RaceMain composition root runs a
## 12-kart race on story 042's Castle Circuit package, unmirrored and mirrored, in the ADR-0003 v4 tick order, and the
## criteria race_tick_order_test.gd proves on the test track (decision D1) are re-checked here where they are cheap.
## The order proof is the composition root's call order: RaceMain.run_tick logs each stage label right after it calls that
## stage, so the stage log is the order RaceMain calls RaceSim in (RaceSim's own stage-order assert refuses any other order).
##   AC1 tick order        test_castle_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order,
##                         test_castle_mirrored_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order
##   AC3 determinism       test_castle_two_headless_runs_with_same_inputs_and_seed_give_identical_traces
##   AC4 start (spawn)     the grid pose and heading asserts of the two AC1 tests
##   story 022 note        test_castle_contact_tests_every_pair_on_the_grid_stretch,
##                         test_castle_mirrored_contact_tests_every_pair_on_the_grid_stretch
##   corner contact        test_castle_corner_sweep_pairs_outside_the_old_window_are_candidates_and_touch,
##   (owner 2026-12-11)    test_castle_corner_sites_shipped_contact_matches_all_pairs (the shipped contact stage tests every
##                         pair; the course-distance window cull it replaced missed touching karts at Castle's corners)
## The Castle package (assets/tracks/core/castle_circuit/castle_circuit.track.res) is gitignored: on a fresh clone every
## case here skips with CASTLE_SKIP until `tools/track_build.sh castle_circuit` builds it (story 042 evidence README).
## The course coverage check on Castle is in tests/integration/course/course_sector_coverage_test.gd.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

const TRACK: StringName = &"castle_circuit"
const PACKAGE: String = "res://assets/tracks/core/castle_circuit/castle_circuit.track.res"
const CASTLE_SKIP: String = "the Castle package is not on this machine (gitignored): build it with tools/track_build.sh castle_circuit (story 042)"
const CASTLE_DEBUG_SKIP: String = "needs the Castle package (tools/track_build.sh castle_circuit, story 042) and the debug dogworks_core DLL (debug_* RaceSim methods)"
const SEED: int = 50
## A full grid (ADR-0004 section 10).
const GRID: int = 12
## Driving local slots in the tick-order and determinism runs (the front three of the grid; the rest are bots, idle until
## story 054).
const LOCALS: int = 3
## Ticks driven after GO (4 s), as race_tick_order_test.gd.
const RUN_TICKS: int = 240
## Least course distance (m) a driving local slot must gain from its grid distance by the end of the run: it has 3 s of
## driving after the 1 s start stall (about 40 to 50 m on 2026-12-11), so a kart that never left the grid, or whose progress
## stalled for half the run, fails.
const MIN_PROGRESS: float = 18.0
## Most course distance (m), either way, an idle bot slot (LOCALS..GRID-1, no driver until story 054) may gain: it settles on
## the grid and does not move, so its progress must not drift.
const IDLE_GAIN_MAX: float = 0.5
const STEER_PATTERN: PackedFloat32Array = [0.0, 0.35, -0.35, 0.0]
const STEER_HOLD: int = 30
## The contact runs: slots from this one drive, the front ones stand (race_tick_order_test.gd RAM_FIRST_DRIVER).
const RAM_FIRST_DRIVER: int = 6
const POS_EPS: float = 1e-4
const BASIS_EPS: float = 1e-4

var _races: Array[RaceMain] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for race in _races:
		race.dispose_race()
		race.free()
	_races.clear()


func _roles(locals: int) -> PackedInt32Array:
	var r := PackedInt32Array()
	for i in GRID:
		r.append(RaceLayout.ROLE_LOCAL if i < locals else RaceLayout.ROLE_BOT)
	return r


func _race(mirror: bool, locals: int) -> RaceMain:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, mirror, _roles(locals), SEED)).is_empty()
	return race


## Throttle held from the first tick (so the start stalls for 1 s), steering by STEER_PATTERN; every local row the same.
static func _drive_inputs(tick: int, rows: PackedFloat32Array) -> void:
	var steer: float = STEER_PATTERN[(tick / STEER_HOLD) % STEER_PATTERN.size()]
	for r in rows.size() / RaceLayout.DRIVER_STRIDE:
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = steer
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0


## Rear half of the grid drives straight, the front half stands, so real contacts occur.
static func _ram_inputs(_tick: int, rows: PackedFloat32Array) -> void:
	for r in rows.size() / RaceLayout.DRIVER_STRIDE:
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = 0.0
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0 if r >= RAM_FIRST_DRIVER else 0.0


func _assert_spawned_on_the_grid(race: RaceMain) -> void:
	assert_int(race.loaded.course.grid_pose.size()).is_equal(GRID)
	for slot in GRID:
		var pose: Transform3D = race.loaded.course.grid_pose[slot]
		assert_float(race.sim.snapshot_position(slot).distance_to(pose.origin)).override_failure_message("slot %d at %s, grid %s" % [slot, race.sim.snapshot_position(slot), pose.origin]).is_less(POS_EPS)
		var got: Basis = race.sim.snapshot_basis(slot)
		for c in 3:
			assert_float(got[c].distance_to(pose.basis[c])).override_failure_message("slot %d basis column %d: %s vs %s" % [slot, c, got[c], pose.basis[c]]).is_less(BASIS_EPS)


## A 12-kart Castle race (LOCALS driving) run tick by tick to GO + RUN_TICKS with the stage log and the send seam recorded.
func _ordered_run(mirror: bool) -> void:
	# Arrange
	var race: RaceMain = _race(mirror, LOCALS)
	assert_bool(race.sim.is_mirrored()).is_equal(mirror)
	_assert_spawned_on_the_grid(race)
	race.record_stages = true
	race.input_source = _drive_inputs
	var sent: Array[int] = []
	race.send_sink = func(tick: int, _sim: RaceSim) -> void: sent.append(tick)
	var grid_distance := PackedFloat64Array()
	var last: int = race.go_tick + RUN_TICKS
	# Act. The progress buffer is projected at end_tick, so the grid distances are read after tick 0 (held).
	for tick in last + 1:
		race.run_tick(tick)
		if tick == 0:
			for slot in GRID:
				grid_distance.append(race.sim.progress_distance(slot))
	# Assert: every tick ran the eight stages in the ADR-0003 v4 order, then the send.
	var labels: PackedStringArray = RaceMain.STAGE_LABELS
	assert_int(race.stage_log.size()).is_equal((last + 1) * labels.size())
	var first_bad: int = -1
	for tick in last + 1:
		if race.stage_log.slice(tick * labels.size(), (tick + 1) * labels.size()) != labels:
			first_bad = tick
			break
	assert_int(first_bad).override_failure_message("tick %d ran %s" % [first_bad, race.stage_log.slice(maxi(first_bad, 0) * labels.size(), (maxi(first_bad, 0) + 1) * labels.size())]).is_equal(-1)
	var want_sent: Array[int] = []
	for tick in last + 1:
		want_sent.append(tick)
	assert_array(sent).is_equal(want_sent)
	assert_int(race.sim.tick()).is_equal(last)
	# The driving karts left the grid and their course progress (stage 3, the contact key's source) followed them.
	var gained := PackedFloat64Array()
	for slot in LOCALS:
		gained.append(race.sim.progress_distance(slot) - grid_distance[slot])
		assert_float(gained[slot]).override_failure_message("slot %d gained %f m of course distance" % [slot, gained[slot]]).is_greater(MIN_PROGRESS)
	var idle := PackedFloat64Array()
	for slot in range(LOCALS, GRID):
		idle.append(race.sim.progress_distance(slot) - grid_distance[slot])
		assert_float(absf(idle[slot - LOCALS])).override_failure_message("idle bot slot %d gained %f m of course distance" % [slot, idle[slot - LOCALS]]).is_less_equal(IDLE_GAIN_MAX)
	print("RACE050_CASTLE_ORDER mirrored=%s ticks=%d go_tick=%d lap_length=%.3f gained=%s idle_gained=%s" % [mirror, last + 1, race.go_tick, race.sim.course_lap_length(), gained, idle])


func test_castle_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order(do_skip := not FileAccess.file_exists(PACKAGE), skip_reason := CASTLE_SKIP) -> void:
	_ordered_run(false)


func test_castle_mirrored_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order(do_skip := not FileAccess.file_exists(PACKAGE), skip_reason := CASTLE_SKIP) -> void:
	_ordered_run(true)


func _trace_run() -> Array[PackedByteArray]:
	var race: RaceMain = _race(false, LOCALS)
	race.record_trace = true
	race.input_source = _drive_inputs
	for tick in race.go_tick + RUN_TICKS + 1:
		race.run_tick(tick)
	return race.trace


func test_castle_two_headless_runs_with_same_inputs_and_seed_give_identical_traces(do_skip := not FileAccess.file_exists(PACKAGE), skip_reason := CASTLE_SKIP) -> void:
	# Arrange / Act
	var first: Array[PackedByteArray] = _trace_run()
	var second: Array[PackedByteArray] = _trace_run()
	# Assert: byte-identical per tick.
	assert_int(first.size()).is_equal(second.size())
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for i in first.size():
		assert_bool(first[i] == second[i]).override_failure_message("tick %d differs" % i).is_true()
		ctx.update(first[i])
	print("RACE050_CASTLE_TRACE_SHA256 ", ctx.finish().hex_encode())


## Two identical all-local 12-kart Castle races on the grid stretch (the rear six ram the front six): the shipped contact
## stage and one told explicitly to test every pair (debug_set_broadphase(false), AC-25 brute force), compared tick for tick
## through GO + RUN_TICKS. Since 2026-12-11 the shipped stage culls nothing, so it must test exactly the pairs all-pairs tests.
func _contact_cross_check(mirror: bool) -> void:
	# Arrange
	var shipped: RaceMain = _race(mirror, GRID)
	var all_pairs: RaceMain = _race(mirror, GRID)
	all_pairs.sim.debug_set_broadphase(false)
	shipped.input_source = _ram_inputs
	all_pairs.input_source = _ram_inputs
	var hits: int = 0
	var candidates: int = 0
	var full_ticks: int = 0
	# Review LP F4 / QL G4 (2026-12-13): shipped and all-pairs run the same code, so the claim is the count (all 66 pairs every
	# tick from GO); a third race under the old course-distance cull (debug_set_broadphase(true)) is the counter-evidence.
	var culled: RaceMain = _race(mirror, GRID)
	culled.sim.debug_set_broadphase(true)
	culled.input_source = _ram_inputs
	var cull_candidates: int = 0
	# Act / Assert: the same candidates, hits and snapshots every tick (zero misses), GO tick and the last tick included.
	for tick in shipped.go_tick + RUN_TICKS + 1:
		shipped.run_tick(tick)
		all_pairs.run_tick(tick)
		culled.run_tick(tick)
		cull_candidates += culled.sim.debug_contact_candidates()
		var sc: int = shipped.sim.debug_contact_candidates()
		var ac: int = all_pairs.sim.debug_contact_candidates()
		var sh: int = shipped.sim.debug_contact_hits()
		var ah: int = all_pairs.sim.debug_contact_hits()
		assert_int(sc).override_failure_message("tick %d: shipped contact tested %d pairs, all-pairs %d" % [tick, sc, ac]).is_equal(ac)
		assert_int(sh).override_failure_message("tick %d: shipped contact hits %d, all-pairs hits %d" % [tick, sh, ah]).is_equal(ah)
		assert_bool(shipped.sim.snapshots() == all_pairs.sim.snapshots()).override_failure_message("tick %d: shipped and all-pairs snapshots differ" % tick).is_true()
		hits += sh
		candidates += sc
		full_ticks += 1 if sc == GRID * (GRID - 1) / 2 else 0
	print("RACE050_CASTLE_CONTACT mirrored=%s hits=%d candidates=%d ticks_with_all_66_pairs=%d" % [mirror, hits, candidates, full_ticks])
	print("RACE050_CASTLE_CONTACT_DEBUG_CULL mirrored=%s candidates=%d (counter-evidence: the old cull on the same inputs; shipped %d)" % [mirror, cull_candidates, candidates])
	# A cross-check that sees no contact proves nothing. The karts are held (not captured) before GO; from GO on, every tick
	# tests all 66 pairs.
	assert_int(hits).is_greater(0)
	assert_int(full_ticks).override_failure_message("%d of %d ticks tested all 66 pairs" % [full_ticks, RUN_TICKS + 1]).is_equal(RUN_TICKS + 1)
	assert_int(cull_candidates).is_less(candidates)


func test_castle_contact_tests_every_pair_on_the_grid_stretch(do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_set_broadphase")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	_contact_cross_check(false)


func test_castle_mirrored_contact_tests_every_pair_on_the_grid_stretch(do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_set_broadphase")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	_contact_cross_check(true)


# --- Corner contact (owner decision 2026-12-11): contact at Castle's tight corners. -------------------------------------------
# The sweep measures the course-distance window cull the contact stage ran before 2026-12-11 (now debug-only,
# debug_set_broadphase(true)), which kept a pair only when the wrapped difference of the two contact keys (course distance, RaceSim
# broadphase_key) is within the window W = 2 * max(bump_half_length + bump_radius) + broadphase_margin. The sweep samples
# on-course poses over every main, branch and cut route, keys each one with the native CourseRuntime (relocate, then
# progress with no motion: the instant key a place gives), and checks every pair of poses within contact reach. Limit: the
# in-race key is smoothed (progress_rate_cap, progress_slack), so a driving kart's key can lag the instant key measured here.

## Sweep spacing along each route (m).
const SWEEP_ALONG: float = 0.5
## Sweep spacing across the road (m).
const SWEEP_LATERAL: float = 0.5
## Height of a swept pose above the road surface, along the route up (m).
const SWEEP_LIFT: float = 0.5
## Least spacing between two reported sites (m).
const SITE_SPACING: float = 15.0
## Sites reported and placed at run time.
const SITES: int = 5
## A runtime pair sits this much inside the contact reach (m), so the narrow phase is sure to hit.
const RUNTIME_INSET: float = 0.3
## Ticks run per site after the place.
const RUNTIME_TICKS: int = 2
## Most miss lines printed (the miss count is always complete).
const MISS_PRINT_CAP: int = 3000
## Review QL G2 (2026-12-13): slots a round does not use are parked on sweep points at least this far (xz, m) from each
## other and from the round's pairs, taken every PARK_STRIDE points (deterministic).
const PARK_SPACING: float = 15.0
const PARK_STRIDE: int = 101
## Review QL G3 (2026-12-13): pinned for the Castle package PACKAGE_SHA256 (story 042 build): MISS_SITES miss sites, 9
## placed, 3 with no pair 0.3 m inside reach. A rebuilt package that changes these counts must re-pin them.
const PLACED_MIN: int = 9
const UNPLACEABLE_MAX: int = 3
## TD-047: the counts above hold for this package only; the corner test asserts the sha256 first (and stops on a
## mismatch, before the sweep) and the miss-site count, so a rebuilt package fails loudly instead of drifting.
const PACKAGE_SHA256: String = "27ddd9de6121fb8ee95beb6cfccbd6977f61f39f9804626426519d93a7ccd983"
const MISS_SITES: int = 12

static var _sweep: Dictionary = {}


static func _v(p: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [p.x, p.y, p.z]


static func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## One sweep per run, cached: points, keys, pairs, misses, worst sites and the runtime pair of each site.
func _corner_sweep(race: RaceMain) -> Dictionary:
	if not _sweep.is_empty():
		return _sweep
	var rt: CourseRuntime = race.course_runtime
	var lap: float = rt.lap_length()
	var lost: float = (load(CourseTuning.CORE_PATH) as CourseTuning).lost_distance
	var window: float = race.sim.debug_contact_window() if ClassDB.class_has_method("RaceSim", "debug_contact_window") else 0.0
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH, config)
	var reach: float = window - config.broadphase_margin
	var max_dy: float = stats.bump_max_height_diff
	var pts := PackedVector3Array()
	var keys := PackedFloat64Array()
	var gates := PackedInt32Array()
	var off: int = 0
	for route in race.loaded.course.routes:
		if not route.kind in [CourseRoute.KIND_MAIN, CourseRoute.KIND_BRANCH, CourseRoute.KIND_CUT]:
			continue
		var n: int = route.pos.size()
		var segs: int = n if route.closed else n - 1
		for i in segs:
			var j: int = (i + 1) % n
			var steps: int = maxi(1, ceili(route.pos[i].distance_to(route.pos[j]) / SWEEP_ALONG))
			var last_k: int = steps if (not route.closed and i == segs - 1) else steps - 1
			for k in last_k + 1:
				var t: float = float(k) / steps
				var c: Vector3 = route.pos[i].lerp(route.pos[j], t)
				var tg: Vector3 = route.tangent[i].lerp(route.tangent[j], t).normalized()
				var up: Vector3 = route.up[i].lerp(route.up[j], t).normalized()
				var right: Vector3 = tg.cross(up).normalized()
				var lo: float = -minf(lerpf(route.clear_left[i], route.clear_left[j], t), lerpf(route.half_left[i], route.half_left[j], t) + lost)
				var hi: float = minf(lerpf(route.clear_right[i], route.clear_right[j], t), lerpf(route.half_right[i], route.half_right[j], t) + lost)
				for m in range(ceili(lo / SWEEP_LATERAL), floori(hi / SWEEP_LATERAL) + 1):
					var q: Vector3 = c + right * (m * SWEEP_LATERAL) + up * SWEEP_LIFT
					var p := CourseProgress.new()
					# sector_of first: relocate_search prints an error on a pose off every sector.
					if rt.sector_of(q).x < 0 or not rt.relocate_search(p, q):
						off += 1
						continue
					rt.progress(p, q, 0.0, true, 0, 0)
					if p.is_off_course() or not is_finite(p.get_distance()):
						off += 1
						continue
					pts.append(q)
					keys.append(fposmod(p.get_distance(), lap))
					gates.append(p.get_gate())
	# Pairs within reach: an xz hash with cells of the reach, then the height limit of the narrow phase.
	var grid: Dictionary = {}
	for i in pts.size():
		var cell := Vector2i(floori(pts[i].x / reach), floori(pts[i].z / reach))
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(i)
	var best_d := PackedFloat64Array()
	best_d.resize(pts.size())
	best_d.fill(-1.0)
	var best_j := PackedInt32Array()
	best_j.resize(pts.size())
	best_j.fill(-1)
	var best_dist := PackedFloat64Array()
	best_dist.resize(pts.size())
	var tight_d := best_d.duplicate()
	var tight_j := best_j.duplicate()
	var pairs: int = 0
	var misses: int = 0
	var max_dkey: float = 0.0
	for i in pts.size():
		var a: Vector3 = pts[i]
		var cell := Vector2i(floori(a.x / reach), floori(a.z / reach))
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var bucket: Variant = grid.get(Vector2i(cell.x + dx, cell.y + dz))
				if bucket == null:
					continue
				for j: int in bucket:
					if j <= i:
						continue
					var b: Vector3 = pts[j]
					if absf(a.y - b.y) > max_dy:
						continue
					var dist: float = _xz(a, b)
					if dist > reach:
						continue
					pairs += 1
					var d: float = absf(keys[i] - keys[j])
					d = minf(d, lap - d)
					max_dkey = maxf(max_dkey, d)
					if d > window:
						misses += 1
					if d > best_d[i]:
						best_d[i] = d
						best_j[i] = j
						best_dist[i] = dist
					if d > best_d[j]:
						best_d[j] = d
						best_j[j] = i
						best_dist[j] = dist
					if dist <= reach - RUNTIME_INSET:
						if d > tight_d[i]:
							tight_d[i] = d
							tight_j[i] = j
						if d > tight_d[j]:
							tight_d[j] = d
							tight_j[j] = i
	# Sites: the worst points, greedily kept SITE_SPACING apart; miss sites the same over the points with a miss.
	var order: Array = range(pts.size()).filter(func(i: int) -> bool: return best_j[i] >= 0)
	order.sort_custom(func(x: int, y: int) -> bool: return best_d[x] > best_d[y] or (best_d[x] == best_d[y] and x < y))
	var sites: Array[int] = []
	var miss_sites: Array[int] = []
	var miss_points: Array[int] = []
	for i: int in order:
		if best_d[i] > window:
			miss_points.append(i)
			if miss_sites.all(func(s: int) -> bool: return _xz(pts[s], pts[i]) >= SITE_SPACING):
				miss_sites.append(i)
		if sites.size() < SITES and sites.all(func(s: int) -> bool: return _xz(pts[s], pts[i]) >= SITE_SPACING):
			sites.append(i)
	var site_rows: Array[Dictionary] = []
	for s in sites:
		# The runtime pair: the largest key gap among pairs RUNTIME_INSET inside reach within half the site spacing (so no two
		# sites share a pair).
		var ra: int = -1
		for i in pts.size():
			if tight_j[i] >= 0 and _xz(pts[i], pts[s]) < SITE_SPACING * 0.5 and (ra < 0 or tight_d[i] > tight_d[ra]):
				ra = i
		site_rows.append({"point": s, "partner": best_j[s], "dist": best_dist[s], "dkey": best_d[s], "gate": gates[s],
			"partner_gate": gates[best_j[s]], "run_a": ra, "run_b": tight_j[ra] if ra >= 0 else -1,
			"run_dkey": tight_d[ra] if ra >= 0 else -1.0})
	# The runtime pair of each miss site: a window miss RUNTIME_INSET inside reach within half the site spacing.
	var miss_runs: Array[Vector2i] = []
	for s in miss_sites:
		var ma: int = -1
		for i in pts.size():
			if tight_j[i] >= 0 and tight_d[i] > window and _xz(pts[i], pts[s]) < SITE_SPACING * 0.5 and (ma < 0 or tight_d[i] > tight_d[ma]):
				ma = i
		miss_runs.append(Vector2i(ma, tight_j[ma] if ma >= 0 else -1))
	_sweep = {"miss_runs": miss_runs, "points": pts, "keys": keys, "gates": gates, "off": off, "pairs": pairs, "misses": misses, "max_dkey": max_dkey,
		"window": window, "reach": reach, "max_dy": max_dy, "lap": lap, "sites": site_rows, "miss_sites": miss_sites,
		"miss_points": miss_points, "best_d": best_d, "best_j": best_j, "best_dist": best_dist}
	return _sweep


func _site_line(sw: Dictionary, rank: int, i: int) -> String:
	var pts: PackedVector3Array = sw.points
	var j: int = sw.best_j[i]
	return "rank=%d gate=%d/%d a=%s key_a=%.3f b=%s key_b=%.3f dist=%.3f dkey=%.3f window=%.3f" % [rank, sw.gates[i], sw.gates[j],
		_v(pts[i]), sw.keys[i], _v(pts[j]), sw.keys[j], sw.best_dist[i], sw.best_d[i], sw.window]


func test_castle_corner_sweep_pairs_outside_the_old_window_are_candidates_and_touch(timeout := 900000, do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_contact_window")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	# TD-047: the pinned counts belong to one package build.
	var sha: String = FileAccess.get_sha256(PACKAGE)
	assert_str(sha).override_failure_message("Castle package sha256 %s, the counts are pinned for %s: re-pin PLACED_MIN, UNPLACEABLE_MAX and MISS_SITES" % [sha, PACKAGE_SHA256]).is_equal(PACKAGE_SHA256)
	if sha != PACKAGE_SHA256:
		return
	# Arrange: the sweep (an observation of the old window cull: its misses are the pairs the shipped stage must not lose).
	var race: RaceMain = _race(false, GRID)
	race.input_source = _idle_inputs
	var sw: Dictionary = _corner_sweep(race)
	var pts: PackedVector3Array = sw.points
	print("RACE050_CORNER_SWEEP points=%d off_course=%d pairs=%d misses=%d miss_points=%d miss_sites=%d max_dkey=%.3f window=%.3f reach=%.3f max_dy=%.3f lap=%.3f along=%.2f lateral=%.2f lift=%.2f" % [
		pts.size(), sw.off, sw.pairs, sw.misses, sw.miss_points.size(), sw.miss_sites.size(), sw.max_dkey, sw.window, sw.reach,
		sw.max_dy, sw.lap, SWEEP_ALONG, SWEEP_LATERAL, SWEEP_LIFT])
	for r in sw.sites.size():
		print("RACE050_CORNER_SITE ", _site_line(sw, r, sw.sites[r].point))
	var miss_site_text := PackedStringArray()
	for r in sw.miss_sites.size():
		var s: int = sw.miss_sites[r]
		var near: int = sw.miss_points.filter(func(i: int) -> bool: return _xz(pts[i], pts[s]) < SITE_SPACING).size()
		var line: String = "%s miss_points_within_%dm=%d" % [_site_line(sw, r, s), int(SITE_SPACING), near]
		print("RACE050_CORNER_MISS_SITE ", line)
		miss_site_text.append(line)
	for k in mini(sw.miss_points.size(), MISS_PRINT_CAP):
		print("RACE050_CORNER_MISS ", _site_line(sw, k, sw.miss_points[k]))
	# A sweep that found no pairs, or no pair the old window misses, has nothing to place.
	assert_int(pts.size()).is_greater(0)
	assert_int(sw.pairs).is_greater(0)
	assert_int(sw.miss_sites.size()).is_greater(0)
	assert_int(sw.miss_sites.size()).override_failure_message("%d miss sites (pinned %d for the package sha)" % [sw.miss_sites.size(), MISS_SITES]).is_equal(MISS_SITES)
	var tick: int = 0
	while tick <= race.go_tick:
		race.run_tick(tick)
		tick += 1
	# Act / Assert: the miss sites' runtime pairs, GRID / 2 at a time (slots 2k and 2k + 1), one tick each round: the shipped
	# stage tests all 66 pairs and finds every placed pair touching. A miss site whose misses all lie within RUNTIME_INSET of
	# the reach has no pair sure to touch; it is counted, not placed.
	var runs: Array[Vector2i] = sw.miss_runs.filter(func(v: Vector2i) -> bool: return v.x >= 0)
	var unplaceable: int = sw.miss_runs.size() - runs.size()
	var placed: int = 0
	var rounds := PackedStringArray()
	for first in range(0, runs.size(), GRID / 2):
		var pairs_here: int = mini(GRID / 2, runs.size() - first)
		var used := PackedVector3Array()
		for k in pairs_here:
			var run: Vector2i = runs[first + k]
			race.sim.place(2 * k, RaceMain.pose_packed(_facing(pts[run.x], pts[run.y])))
			race.sim.place(2 * k + 1, RaceMain.pose_packed(_facing(pts[run.y], pts[run.y] + (pts[run.y] - pts[run.x]))))
			used.append(pts[run.x])
			used.append(pts[run.y])
		# QL G2: park the unused slots apart, so no leftover pair from an earlier round can add a hit.
		var parks: PackedVector3Array = _park_points(pts, used, GRID - 2 * pairs_here)
		assert_int(parks.size()).is_equal(GRID - 2 * pairs_here)
		for k in parks.size():
			race.sim.place(2 * pairs_here + k, RaceMain.pose_packed(_facing(parks[k], parks[k] + Vector3.FORWARD)))
		race.run_tick(tick)
		var c: int = race.sim.debug_contact_candidates()
		var h: int = race.sim.debug_contact_hits()
		rounds.append("tick %d placed=%d candidates=%d hits=%d" % [tick, pairs_here, c, h])
		assert_int(c).override_failure_message("tick %d: the contact stage tested %d pairs, all pairs are %d" % [tick, c, GRID * (GRID - 1) / 2]).is_equal(GRID * (GRID - 1) / 2)
		assert_int(h).override_failure_message("tick %d: %d placed miss-site pairs, contact hits %d" % [tick, pairs_here, h]).is_equal(pairs_here)
		placed += pairs_here
		tick += 1
	print("RACE050_CORNER_PLACED miss_sites=%d placed_pairs=%d no_pair_%.1fm_inside_reach=%d rounds=[%s]" % [sw.miss_runs.size(), placed, RUNTIME_INSET, unplaceable, "; ".join(rounds)])
	assert_int(placed).override_failure_message("only %d of %d miss sites placed" % [placed, sw.miss_runs.size()]).is_greater_equal(PLACED_MIN)
	assert_int(unplaceable).override_failure_message("%d miss sites have no pair inside reach (pinned %d)" % [unplaceable, UNPLACEABLE_MAX]).is_less_equal(UNPLACEABLE_MAX)


## QL G2: [param n] sweep points, each more than PARK_SPACING (xz) from every point in [param avoid] and from each other,
## taken every PARK_STRIDE points of [param pts]. Fewer than [param n] when the course has no room.
static func _park_points(pts: PackedVector3Array, avoid: PackedVector3Array, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var taken: PackedVector3Array = avoid.duplicate()
	var i: int = 0
	while out.size() < n and i < pts.size():
		var clear: bool = true
		for q in taken:
			if _xz(pts[i], q) <= PARK_SPACING:
				clear = false
				break
		if clear:
			out.append(pts[i])
			taken.append(pts[i])
		i += PARK_STRIDE
	return out


## Zero inputs after GO: the placed karts only meet.
static func _idle_inputs(_tick: int, _rows: PackedFloat32Array) -> void:
	pass


static func _facing(a: Vector3, b: Vector3) -> Transform3D:
	var fwd := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var z: Vector3 = -fwd
	var x: Vector3 = Vector3.UP.cross(z).normalized()
	return Transform3D(Basis(x, Vector3.UP, z), a)


func test_castle_corner_sites_shipped_contact_matches_all_pairs(timeout := 900000, do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_set_broadphase")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	# Arrange: three identical all-local races to GO: shipped, all pairs (debug_set_broadphase(false)) and the old course-
	# distance cull (debug_set_broadphase(true), an observation only: what the stage found before 2026-12-11).
	var fast: RaceMain = _race(false, GRID)
	var brute: RaceMain = _race(false, GRID)
	var culled: RaceMain = _race(false, GRID)
	brute.sim.debug_set_broadphase(false)
	culled.sim.debug_set_broadphase(true)
	fast.input_source = _idle_inputs
	brute.input_source = _idle_inputs
	culled.input_source = _idle_inputs
	var sw: Dictionary = _corner_sweep(fast)
	var pts: PackedVector3Array = sw.points
	var tick: int = 0
	while tick <= fast.go_tick:
		fast.run_tick(tick)
		brute.run_tick(tick)
		culled.run_tick(tick)
		tick += 1
	assert_int(sw.sites.size()).is_equal(SITES)
	# Act / Assert per site: place slots 0 and 1 on the site's runtime pair in both races, same hits and snapshots, hits > 0.
	for r in sw.sites.size():
		var row: Dictionary = sw.sites[r]
		assert_int(row.run_a).override_failure_message("site %d has no pair %.1f m inside reach" % [r, RUNTIME_INSET]).is_not_equal(-1)
		if row.run_a < 0:
			continue
		var a: Vector3 = pts[row.run_a]
		var b: Vector3 = pts[row.run_b]
		var site_hits: int = 0
		var brute_hits: int = 0
		var culled_hits: int = 0
		var per_tick := PackedStringArray()
		for race in [fast, brute, culled]:
			race.sim.place(0, RaceMain.pose_packed(_facing(a, b)))
			race.sim.place(1, RaceMain.pose_packed(_facing(b, b + (b - a))))
		for n in RUNTIME_TICKS:
			fast.run_tick(tick)
			brute.run_tick(tick)
			culled.run_tick(tick)
			var fh: int = fast.sim.debug_contact_hits()
			var bh: int = brute.sim.debug_contact_hits()
			assert_int(fh).override_failure_message("site %d tick %d: shipped contact hits %d, all-pairs hits %d" % [r, tick, fh, bh]).is_equal(bh)
			assert_bool(fast.sim.snapshots() == brute.sim.snapshots()).override_failure_message("site %d tick %d: shipped and all-pairs snapshots differ" % [r, tick]).is_true()
			site_hits += fh
			brute_hits += bh
			culled_hits += culled.sim.debug_contact_hits()
			per_tick.append("%d:%d/%d/%d" % [tick, fh, bh, culled.sim.debug_contact_hits()])
			tick += 1
		var ka: float = fast.sim.debug_contact_key(0)
		var kb: float = fast.sim.debug_contact_key(1)
		assert_bool(is_finite(ka) and is_finite(kb)).override_failure_message("site %d keys %f %f" % [r, ka, kb]).is_true()
		var d: float = absf(fposmod(ka, sw.lap) - fposmod(kb, sw.lap))
		d = minf(d, sw.lap - d)
		print("RACE050_CORNER_RUNTIME site=%d gate=%d a=%s b=%s dist=%.3f sweep_dkey=%.3f runtime_dkey=%.3f window=%.3f shipped_hits=%d all_pairs_hits=%d old_cull_hits=%d ticks(shipped/all_pairs/old_cull)=%s" % [
			r, sw.gates[row.run_a], _v(a), _v(b), _xz(a, b), row.run_dkey, d, sw.window, site_hits, brute_hits, culled_hits, ",".join(per_tick)])
		assert_int(site_hits).override_failure_message("site %d: shipped contact hits 0 (all-pairs hits %d), so the cross-check proves nothing" % [r, brute_hits]).is_greater(0)
