extends GdUnitTestSuite
## Core-rebuild story 051: laps, ranking (and, later, respawn) on the race track through RaceMain and RaceSim stage 7
## (Course Data AC10-AC12, AC14-AC16 of design/gdd/course-data.md section 8; ADR-0004 section 5; architecture.md
## Performance Budgets row "Race logic"). The track is a parameter: TRACK is the committed test track until story 042's
## Castle package imports (story 050 decision D1); the parts that need Castle features (shortcuts, key groups, a speed-gated
## jump) or the unbuilt Fall & Respawn module skip themselves visibly and stay OPEN in the story.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")

## The track under test (story 050 D1). Set to CASTLE when story 042's package imports.
const TRACK: StringName = &"test_track"
## Castle Circuit's package id: the Castle-only parts run when TRACK is this.
const CASTLE: StringName = &"castle_circuit"
## Package resource of a core track (TrackLoader's layout), for the cached-CourseData check.
const PACKAGE_PATH: String = "res://assets/tracks/core/%s/%s.track.res"
const SEED: int = 51
const GRID: int = 12
## Test setting, not game data: the race length the autopilot drives (the frozen lap_count; no lap count on the new core yet).
const RACE_LAPS: int = 3
## Tick bound of a lap run (about 4.2 min of race time): a run that has not reached lap RACE_LAPS + 1 by then fails.
const MAX_TICKS: int = 15000
## Ranking run: ticks after GO, and the launch delay of every kart except LAUNCH_FIRST (so the back of the grid overtakes).
const RANK_TICKS: int = 900
const LAUNCH_FIRST: int = 11
const LAUNCH_DELAY: int = 180
## Ticks after GO by which the autopilot is past the test track's first turn (the opening straight runs along x = 0 for
## about 100 m; the probe of 2026-12-10 had the kart at x = 20 m 420 ticks after GO).
const TURN_TICKS: int = 420
## Timed ticks of the stage-7 benchmark, after GO.
const BENCH_TICKS: int = 600
## Gross-regression ceiling (us, p95 of stage 7 per tick): 3 x the architecture.md race-logic row (150 us), as story 033's
## in-tree bench. The budget figure is the retained tools/bench_race_stage7.gd report.
const CEILING_US: float = 450.0
const P95: float = 0.95
const RELEASE_SKIP: String = "this DLL binds no debug_ seams (the release DLL)"

var _races: Array[RaceMain] = []
## The autopilots of the test. RaceMain.input_source holds a bound Callable, which does not keep its RefCounted object
## alive, so the suite holds each pilot until after_test.
var _pilots: Array[RefCounted] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for race in _races:
		race.dispose_race()
		race.free()
	_races.clear()
	_pilots.clear()


static func _roles(locals: int) -> PackedInt32Array:
	var r := PackedInt32Array()
	for i in GRID:
		r.append(RaceLayout.ROLE_LOCAL if i < locals else RaceLayout.ROLE_BOT)
	return r


## A 12-kart race on TRACK with [param locals] autopiloted local slots (the rest are bots, idle until story 054).
func _race(mirror: bool, locals: int) -> RaceMain:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, mirror, _roles(locals), SEED)).is_empty()
	return race


func _pilot(race: RaceMain) -> RefCounted:
	var pilot = _Autopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL))
	race.input_source = pilot.fill.bind(race)
	_pilots.append(pilot)
	return pilot


## Drives slot 0 for RACE_LAPS laps from the grid. Returns the laps seen in order (each change of PROG_LAP), the largest
## one-tick drop of PROG_DISTANCE (0 when it never decreased), the ticks run and slot 0's CourseProgress at the end.
func _lap_run(mirror: bool) -> Dictionary:
	var race: RaceMain = _race(mirror, 1)
	_pilot(race)
	# Tick 0 publishes the grid state (the buffers are zero-filled before it), so the series starts there.
	race.run_tick(0)
	var laps: Array[int] = [race.sim.progress_lap(0)]
	var prev: float = race.sim.progress_distance(0)
	var drop: float = 0.0
	var tick: int = 1
	while tick < MAX_TICKS and laps[laps.size() - 1] <= RACE_LAPS:
		race.run_tick(tick)
		tick += 1
		var lap: int = race.sim.progress_lap(0)
		if lap != laps[laps.size() - 1]:
			laps.append(lap)
		var d: float = race.sim.progress_distance(0)
		drop = maxf(drop, prev - d)
		prev = d
	return {"laps": laps, "drop": drop, "ticks": tick, "progress": race.sim.debug_course_progress(0), "race": race}


func _assert_three_laps(run: Dictionary) -> void:
	# AC10: lap 1, 2, 3, 4 at the four line crossings (0 on the grid), no refused crossing, distance never decreasing.
	assert_array(run["laps"]).is_equal([0, 1, 2, 3, RACE_LAPS + 1])
	assert_float(run["drop"]).is_equal(0.0)
	var p: CourseProgress = run["progress"]
	assert_int(p.get_rejected_crossings()).is_equal(0)
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_max_lap()).is_equal(RACE_LAPS + 1)
	assert_bool(p.is_off_course()).is_false()


# --- AC1 Laps (Course Data AC10) --------------------------------------------------------------------------------------

func test_autopilot_three_laps_gives_laps_1_to_4_no_rejection_and_non_decreasing_distance(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange / Act
	var run: Dictionary = _lap_run(false)
	print("RACE051_LAPS track=%s mirrored=false laps=%s ticks=%d drop=%f" % [TRACK, run["laps"], run["ticks"], run["drop"]])
	# Assert
	_assert_three_laps(run)


func test_each_shortcut_driven_by_a_scripted_line_counts_the_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC11): the test track has no branch route; needs Castle (story 042)") -> void:
	# The scripted shortcut lines are authored from Castle's branch routes when its package imports; until then this part
	# is OPEN and must not pass by default.
	fail("not written: needs Castle Circuit's branch routes (story 042)")


func test_scripted_infield_cut_earns_no_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC12): the test track has no key group (key_groups = []) and a void infield; needs Castle (story 042)") -> void:
	fail("not written: needs Castle Circuit's key groups and infield (story 042)")


# --- AC2 Respawn (Course Data AC14, AC15; ADR-0001 section 8) -- OPEN ------------------------------------------------

func test_off_each_open_edge_respawns_at_the_last_safe_gate_with_the_teleport_flag(do_skip := true, skip_reason := "OPEN (Course Data AC14): Fall & Respawn is not built; its GDD, fall trigger and hold (kart-physics P6) are owner decisions") -> void:
	fail("not built: Fall & Respawn (story 051 AC2 open)")


func test_failed_speed_gated_jump_respawns_on_main(do_skip := true, skip_reason := "OPEN (Course Data AC15): no Fall & Respawn, and the test track has no speed-gated area") -> void:
	fail("not built: Fall & Respawn and a speed-gated area (story 051 AC2 open)")


func test_refused_crossing_after_the_gate_0_wrapped_respawn_is_not_a_cheat_event(do_skip := true, skip_reason := "OPEN (story 032 note): needs Fall & Respawn and key groups (on the test track the crossing is valid)") -> void:
	fail("not built: Fall & Respawn and Lap & Position events (story 051 AC2 open)")


# --- AC3 Mirror (Course Data AC16) -------------------------------------------------------------------------------------

## The bytes of every stored property of [param obj], Resources in it walked depth-first (CourseData and its CourseRoutes).
static func _stored_bytes(obj: Object) -> PackedByteArray:
	var out := PackedByteArray()
	for prop in obj.get_property_list():
		if (prop["usage"] & PROPERTY_USAGE_STORAGE) == 0 or prop["name"] == "script":
			continue
		var value: Variant = obj.get(prop["name"])
		out.append_array(var_to_bytes(prop["name"]))
		if value is Resource:
			out.append_array(_stored_bytes(value))
		elif value is Array:
			for item in value:
				if item is Resource:
					out.append_array(_stored_bytes(item))
				else:
					out.append_array(var_to_bytes(item))
		else:
			out.append_array(var_to_bytes(value))
	return out


func test_mirrored_autopilot_passes_ac10_and_leaves_the_cached_course_byte_for_byte_unchanged(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: hold the cached package, so the loader's load() returns this same instance, and take its course bytes.
	var package: Resource = load(PACKAGE_PATH % [TRACK, TRACK])
	var cached: CourseData = package.get("course")
	var before_bytes: PackedByteArray = _stored_bytes(cached)
	# Act
	var run: Dictionary = _lap_run(true)
	print("RACE051_LAPS track=%s mirrored=true laps=%s ticks=%d drop=%f" % [TRACK, run["laps"], run["ticks"], run["drop"]])
	# Assert: AC10 on the mirrored line; the race drove a new mirrored object, and the cache holds the same, unchanged one.
	_assert_three_laps(run)
	var race: RaceMain = run["race"]
	assert_bool(race.loaded.course != cached).is_true()
	assert_bool(race.sim.is_mirrored()).is_true()
	assert_object(load(PACKAGE_PATH % [TRACK, TRACK])).is_same(package)
	assert_object(package.get("course")).is_same(cached)
	assert_bool(_stored_bytes(cached) == before_bytes).is_true()


func test_mirrored_run_really_drives_the_reflected_line(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: both races, TURN_TICKS past GO (not vacuous: the mirrored kart is at the reflected place, x negated).
	var plain: RaceMain = _race(false, 1)
	var mirror: RaceMain = _race(true, 1)
	_pilot(plain)
	_pilot(mirror)
	var last: int = plain.go_tick + TURN_TICKS
	# Act
	for tick in last + 1:
		plain.run_tick(tick)
		mirror.run_tick(tick)
	# Assert: the plain kart has turned off the x = 0 straight, and the mirrored one is on the other side of it.
	var a: Vector3 = plain.sim.snapshot_position(0)
	var b: Vector3 = mirror.sim.snapshot_position(0)
	assert_float(absf(a.x)).is_greater(1.0)
	assert_float(signf(a.x)).is_equal(-signf(b.x))
	assert_float(mirror.sim.progress_distance(0)).is_greater(0.0)


# --- AC4 Ranking in race (story 033 KartRanking, architecture.md race-logic budget) -------------------------------------

## The order KartRanking gives for the state of record of every slot (lap and distance doubles; nobody finished).
static func _expected_ranks(sim: RaceSim) -> PackedInt32Array:
	var finish := PackedInt64Array()
	var lap := PackedInt64Array()
	var dist := PackedFloat64Array()
	for s in sim.slot_count():
		finish.append(-1)
		lap.append(int(sim.debug_progress_double(s, RaceLayout.PROG_LAP)))
		dist.append(sim.debug_progress_double(s, RaceLayout.PROG_DISTANCE))
	var order: PackedInt32Array = KartRanking.rank_values(finish, lap, dist)
	var ranks := PackedInt32Array()
	ranks.resize(order.size())
	for r in order.size():
		ranks[order[r]] = r
	return ranks


## 0, 1, ..., n - 1.
static func _identity(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in n:
		out.append(i)
	return out


static func _published_ranks(sim: RaceSim) -> PackedInt32Array:
	var ranks := PackedInt32Array()
	for s in sim.slot_count():
		ranks.append(sim.progress_rank(s))
	return ranks


func test_ranking_orders_the_twelve_karts_every_tick(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_progress_double"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: 12 autopiloted karts; slot 11 (the back of the grid) launches at GO, the rest LAUNCH_DELAY ticks later.
	var race: RaceMain = _race(false, GRID)
	var pilot = _pilot(race)
	for r in GRID:
		pilot.launch_tick[r] = race.go_tick + (0 if r == LAUNCH_FIRST else LAUNCH_DELAY)
	var mismatches: int = 0
	var not_permutation: int = 0
	var leaders: Dictionary = {}
	var first_ranks := PackedInt32Array()
	# Act: every tick, the published ranks against KartRanking over the same lap and distance values.
	for tick in race.go_tick + RANK_TICKS:
		race.run_tick(tick)
		var got: PackedInt32Array = _published_ranks(race.sim)
		if tick == 0:
			first_ranks = got
		var sorted: PackedInt32Array = got.duplicate()
		sorted.sort()
		if sorted != _identity(GRID):
			not_permutation += 1
		if got != _expected_ranks(race.sim):
			mismatches += 1
		leaders[got.find(0)] = true
	# Assert: equal on every tick; grid order on the grid (pole = slot 0 ranks 0); the lead changed (not vacuous).
	assert_int(not_permutation).is_equal(0)
	assert_int(mismatches).is_equal(0)
	assert_array(first_ranks).is_equal(_identity(GRID))
	assert_bool(leaders.has(LAUNCH_FIRST)).is_true()
	assert_int(leaders.size()).is_greater(1)


func test_course_race_of_thirteen_slots_is_refused() -> void:
	# Arrange: a valid 12-kart race's parts, given to a 13-slot setup.
	var race: RaceMain = _race(false, 1)
	var vehicle: Dictionary = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()
	var roles := PackedInt32Array()
	var vehicles: Array = []
	for s in GRID + 1:
		roles.append(RaceLayout.ROLE_BOT)
		vehicles.append(vehicle)
	var setup: Dictionary = {
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": GRID + 1, "slot_roles": roles,
		"seeds": PackedInt64Array([SEED]), "event_capacity": RaceMain.EVENT_CAPACITY, "slot_vehicles": vehicles,
		"config": KartDataLoader.load_config().pack_native(), "surfaces": SurfaceSet.load_checked(SurfaceSet.CORE_PATH).pack_native(),
		"walls": WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native(), "query": race.loaded.query,
		"course": race.course_runtime,
	}
	# Act / Assert: refused by name; the same setup without the course is valid (the limit is the ranking's).
	assert_str(RaceSim.validate_packed(setup)).contains("at most 12 slots")
	setup.erase("course")
	assert_str(RaceSim.validate_packed(setup)).is_empty()


## p95 of [param s] (nearest rank).
static func _p95(s: PackedFloat64Array) -> float:
	var sorted: PackedFloat64Array = s.duplicate()
	sorted.sort()
	return sorted[clampi(int(ceil(P95 * sorted.size())) - 1, 0, sorted.size() - 1)]


func test_race_logic_stage_p95_stays_under_the_gross_ceiling() -> void:
	# Arrange: 12 autopiloted karts, past GO.
	var race: RaceMain = _race(false, GRID)
	_pilot(race)
	for tick in race.go_tick:
		race.run_tick(tick)
	var usec := PackedFloat64Array()
	# Act
	for tick in range(race.go_tick, race.go_tick + BENCH_TICKS):
		race.run_tick(tick)
		usec.append(race.sim.stage_usec()[RaceLayout.STAGE_PROGRESS_ITEMS_HAZARDS])
	# Assert: an order-of-magnitude guard only (a gdUnit run shares the machine); the budget figure is the bench report.
	print("RACE051_STAGE7 ticks=%d p95_us=%.2f" % [BENCH_TICKS, _p95(usec)])
	assert_float(_p95(usec)).is_less_equal(CEILING_US)
