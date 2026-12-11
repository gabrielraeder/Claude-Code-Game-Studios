extends GdUnitTestSuite
## Core-rebuild story 050, AC1's Castle half (Held at Blocked "To finish", 2026-12-10): the RaceMain composition root runs a
## 12-kart race on story 042's Castle Circuit package, unmirrored and mirrored, in the ADR-0003 v4 tick order, and the
## criteria race_tick_order_test.gd proves on the test track (decision D1) are re-checked here where they are cheap:
##   AC1 tick order        test_castle_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order,
##                         test_castle_mirrored_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order
##   AC3 determinism       test_castle_two_headless_runs_with_same_inputs_and_seed_give_identical_traces
##   AC4 start (spawn)     the grid pose and heading asserts of the two AC1 tests
##   story 022 note        test_castle_broadphase_misses_no_contact_against_all_pairs,
##                         test_castle_mirrored_broadphase_misses_no_contact_against_all_pairs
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
## driving after the 1 s start stall, so a kart that never left the grid (or whose progress never ran) fails.
const MIN_PROGRESS: float = 5.0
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
	for slot in LOCALS:
		grid_distance.append(race.sim.progress_distance(slot))
	var last: int = race.go_tick + RUN_TICKS
	# Act
	for tick in last + 1:
		race.run_tick(tick)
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
	print("RACE050_CASTLE_ORDER mirrored=%s ticks=%d go_tick=%d lap_length=%.3f gained=%s" % [mirror, last + 1, race.go_tick, race.sim.course_lap_length(), gained])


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


## Two identical all-local 12-kart Castle races, one testing every pair (AC-25 brute force), compared tick for tick.
func _contact_cross_check(mirror: bool) -> void:
	# Arrange
	var fast: RaceMain = _race(mirror, GRID)
	var brute: RaceMain = _race(mirror, GRID)
	brute.sim.debug_set_broadphase(false)
	fast.input_source = _ram_inputs
	brute.input_source = _ram_inputs
	var hits: int = 0
	var candidates: int = 0
	var fewer: int = 0
	# Act / Assert: the same hits and the same snapshots every tick (zero misses).
	for tick in fast.go_tick + RUN_TICKS:
		fast.run_tick(tick)
		brute.run_tick(tick)
		assert_int(fast.sim.debug_contact_hits()).override_failure_message("tick %d" % tick).is_equal(brute.sim.debug_contact_hits())
		assert_bool(fast.sim.snapshots() == brute.sim.snapshots()).override_failure_message("tick %d" % tick).is_true()
		hits += fast.sim.debug_contact_hits()
		candidates += fast.sim.debug_contact_candidates()
		fewer += 1 if fast.sim.debug_contact_candidates() < brute.sim.debug_contact_candidates() else 0
	print("RACE050_CASTLE_CONTACT mirrored=%s hits=%d candidates=%d ticks_with_fewer_candidates=%d" % [mirror, hits, candidates, fewer])
	# A cross-check that sees no contact, or a broadphase that never prunes, proves nothing.
	assert_int(hits).is_greater(0)
	assert_int(fewer).is_greater(0)


func test_castle_broadphase_misses_no_contact_against_all_pairs(do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_contact_key")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	_contact_cross_check(false)


func test_castle_mirrored_broadphase_misses_no_contact_against_all_pairs(do_skip := not (FileAccess.file_exists(PACKAGE) and ClassDB.class_has_method("RaceSim", "debug_contact_key")), skip_reason := CASTLE_DEBUG_SKIP) -> void:
	_contact_cross_check(true)
