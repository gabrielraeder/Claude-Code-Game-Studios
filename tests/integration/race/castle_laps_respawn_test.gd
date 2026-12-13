extends GdUnitTestSuite
## Core-rebuild story 051: laps, ranking (and, later, respawn) on the race track through RaceMain and RaceSim stage 7
## (Course Data AC10-AC12, AC14-AC16 of design/gdd/course-data.md section 8; ADR-0004 section 5; architecture.md
## Performance Budgets row "Race logic"). TRACK is the committed test track (story 050 decision D1); the Castle parts
## (shortcuts, key groups, the infield cut, the gate-0 wrapped respawn, Castle's open edge and mirror) run on CASTLE
## explicitly (story 051 Castle parts, 2026-12-13). Castle has no speed-gated jump: that case asserts the absence.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")

## The track of the test-track cases (story 050 D1).
const TRACK: StringName = &"test_track"
## Castle Circuit's package id: the Castle cases race on it.
const CASTLE: StringName = &"castle_circuit"
## Package resource of a core track (TrackLoader's layout), for the cached-CourseData check.
const PACKAGE_PATH: String = "res://assets/tracks/core/%s/%s.track.res"
const SEED: int = 51
const GRID: int = 12
## Tick bound of a lap run (about 4.2 min of race time): a run that has not reached lap race_laps + 1 (the profile) by then fails.
const MAX_TICKS: int = 15000
## Ranking run: ticks after GO, and the launch delay of every kart except LAUNCH_FIRST (so the lead changes hands: the
## early launcher at the back of the grid takes it from pole; the run does not test an overtake on the road).
const RANK_TICKS: int = 900
const LAUNCH_FIRST: int = 11
const LAUNCH_DELAY: int = 180
## Remote-slot run (story 051 revise, LP1): the remote slot, its walk along the main route (m per tick, about 36 m/s, faster
## than the autopiloted local), its offset from the centre line as a fraction of the left half-width (clear of the local,
## which follows the centre line), and the lap it is walked to (one lap length past its first line crossing).
const REMOTE_SLOT: int = 1
const REMOTE_STEP: float = 0.6
const REMOTE_LATERAL_FRACTION: float = 0.5
const REMOTE_LAP: int = 2
## Ticks the remote is walked on after its lap reaches REMOTE_LAP, so it is clearly past one lap length (36 m at REMOTE_STEP).
const REMOTE_EXTRA_TICKS: int = 60
const NET_CONFIG_PATH: String = "res://assets/data/core/net_config.tres"
## Lap-over-distance case (LP4): two untracked remote slots whose lap and distance disagree. A has the higher lap and the
## smaller distance, so it ranks first only if the lap key orders before distance. Boundary values: only their order matters.
const LOD_A: int = 1
const LOD_B: int = 2
const LOD_A_LAP: int = 2
const LOD_A_DISTANCE: float = 10.0
const LOD_B_LAP: int = 1
const LOD_B_DISTANCE: float = 500.0
const LOD_TICKS: int = 2
## Float32 progress buffer compare tolerance (m), not tuning.
const BUFFER_EPS: float = 0.001
## Timed ticks of the stage-7 benchmark, after GO.
const BENCH_TICKS: int = 600
## Gross-regression ceiling (us, p95 of stage 7 per tick): 3 x the architecture.md race-logic row (150 us), as story 033's
## in-tree bench. The budget figure is the retained tools/bench_race_stage7.gd report.
const CEILING_US: float = 450.0
const P95: float = 0.95
const RELEASE_SKIP: String = "this DLL binds no debug_ seams (the release DLL)"

var _races: Array[RaceMain] = []
## The autopilot profile of TRACK (race_autopilot.gd PROFILES: gains, turn_ticks, race_laps); empty when TRACK has none.
var _profile: Dictionary = {}
## The autopilots of the test. RaceMain.input_source holds a bound Callable, which does not keep its RefCounted object
## alive, so the suite holds each pilot until after_test.
var _pilots: Array[RefCounted] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	_profile = _Autopilot.profile(TRACK)


func after_test() -> void:
	for race in _races:
		# The bound Callable names a pilot the suite releases below: cleared first, so no stray call can reach it.
		race.input_source = Callable()
		race.dispose_race()
		race.free()
	_races.clear()
	_pilots.clear()


static func _roles(locals: int) -> PackedInt32Array:
	var r := PackedInt32Array()
	for i in GRID:
		r.append(RaceLayout.ROLE_LOCAL if i < locals else RaceLayout.ROLE_BOT)
	return r


## A 12-kart race on [param track] with [param locals] autopiloted local slots (the rest are bots, idle until story 054).
func _race(mirror: bool, locals: int, track: StringName = TRACK) -> RaceMain:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(track, mirror, _roles(locals), SEED)).is_empty()
	return race


## Fails by name when TRACK has no autopilot profile (LP7: a new track must be tuned, not driven on test_track's gains).
func _has_profile() -> bool:
	assert_bool(_profile.is_empty()).override_failure_message(
			"no autopilot profile for TRACK %s: add its entry to race_autopilot.gd PROFILES" % TRACK).is_false()
	return not _profile.is_empty()


## Autopilots the local slots of [param race] on [param profile] (empty = TRACK's) along [param line] (empty = the main route).
func _pilot(race: RaceMain, profile: Dictionary = {}, line: PackedVector3Array = PackedVector3Array(), closed: bool = true) -> RefCounted:
	var pilot = _Autopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL),
			_profile if profile.is_empty() else profile, line, closed)
	race.input_source = pilot.fill.bind(race)
	_pilots.append(pilot)
	return pilot


## Drives slot 0 on [param track] for [param race_laps] laps (0 = TRACK's profile race_laps) from the grid. Returns the laps
## seen in order (each change of PROG_LAP), the largest one-tick drop of PROG_DISTANCE from the first line crossing on (0 when
## it never decreased), the same before that crossing (grid_drop: Castle's grid slopes up about 0.6 degrees, and the kart rolls
## back a few micrometres a tick after GO before the drive builds; probe 2026-12-13), the ticks run and slot 0's
## CourseProgress at the end.
func _lap_run(mirror: bool, track: StringName = TRACK, race_laps: int = 0) -> Dictionary:
	var race: RaceMain = _race(mirror, 1, track)
	_pilot(race, _Autopilot.profile(track))
	var target: int = race_laps if race_laps > 0 else int(_profile["race_laps"])
	# Tick 0 publishes the grid state (the buffers are zero-filled before it), so the series starts there.
	race.run_tick(0)
	var laps: Array[int] = [race.sim.progress_lap(0)]
	var prev: float = race.sim.progress_distance(0)
	var drop: float = 0.0
	var grid_drop: float = 0.0
	var tick: int = 1
	while tick < MAX_TICKS and laps[laps.size() - 1] <= target:
		race.run_tick(tick)
		tick += 1
		var lap: int = race.sim.progress_lap(0)
		if lap != laps[laps.size() - 1]:
			laps.append(lap)
		var d: float = race.sim.progress_distance(0)
		if race.sim.debug_course_progress(0).get_max_lap() >= 1:
			drop = maxf(drop, prev - d)
		else:
			grid_drop = maxf(grid_drop, prev - d)
		prev = d
	return {"laps": laps, "drop": drop, "grid_drop": grid_drop, "ticks": tick, "progress": race.sim.debug_course_progress(0), "race": race, "track": track,
			"race_laps": target}


func _assert_three_laps(run: Dictionary) -> void:
	# AC10: lap 1, 2, 3, 4 at the four line crossings (0 on the grid), no refused crossing, distance never decreasing.
	# G2: on the test track (key_groups = []) every forward crossing is valid, so the two counters below cannot fail there;
	# on Castle they are real only if the course has key groups, which this precondition holds.
	var race: RaceMain = run["race"]
	assert_bool(run["track"] != CASTLE or not race.loaded.course.key_groups.is_empty()).override_failure_message(
			"Castle without key groups: rejected_crossings / invalid_wraps would be vacuous").is_true()
	var race_laps: int = run["race_laps"]
	assert_array(run["laps"]).is_equal([0, 1, 2, 3, race_laps + 1])
	assert_float(run["drop"]).is_equal(0.0)
	if run["track"] != CASTLE:
		# A flat grid (the test track): no roll-back before the line either.
		assert_float(run["grid_drop"]).is_equal(0.0)
	var p: CourseProgress = run["progress"]
	assert_int(p.get_rejected_crossings()).is_equal(0)
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_max_lap()).is_equal(race_laps + 1)
	assert_bool(p.is_off_course()).is_false()


# --- AC1 Laps (Course Data AC10) --------------------------------------------------------------------------------------

func test_autopilot_three_laps_gives_laps_1_to_4_no_rejection_and_non_decreasing_distance(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	if not _has_profile():
		return
	# Arrange / Act
	var run: Dictionary = _lap_run(false)
	print("RACE051_LAPS track=%s mirrored=false laps=%s ticks=%d drop=%f" % [TRACK, run["laps"], run["ticks"], run["drop"]])
	# Assert
	_assert_three_laps(run)


func test_each_shortcut_driven_by_a_scripted_line_counts_the_lap(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC11 on Castle: each of the three branches, one lap each, on its scripted line.
	for id: StringName in BRANCH_LINES:
		_assert_branch_lap(_branch_run(false, id))


func test_scripted_infield_cut_earns_no_lap(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC12 on Castle.
	_assert_cut_refused(_cut_run(false))


func test_castle_autopilot_three_laps_gives_laps_1_to_4_no_rejection_and_non_decreasing_distance(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC10 on Castle (key groups present, so rejected_crossings = 0 is not vacuous).
	var run: Dictionary = _lap_run(false, CASTLE, CASTLE_LAPS)
	print("RACE051_LAPS track=%s mirrored=false laps=%s ticks=%d drop=%f grid_drop=%f" % [CASTLE, run["laps"], run["ticks"], run["drop"], run["grid_drop"]])
	_assert_three_laps(run)


# --- AC2 Respawn (Course Data AC14, AC15; ADR-0001 section 8) -- OPEN ------------------------------------------------

func test_castle_has_no_speed_gated_jump_so_the_failed_jump_case_has_nothing_to_drive() -> void:
	# Course Data AC15 "where the track has one": Castle has none. A speed-gated jump is a route with min_speed or min_boost
	# (ADR-0004 routes) or a gate_sink area (Track Hazards); Castle's routes gate on nothing and it has no areas.
	var course: CourseData = (load(PACKAGE_PATH % [CASTLE, CASTLE]) as Resource).get("course")
	assert_int(course.route_count()).is_greater(1)
	for i in course.route_count():
		var rt: CourseRoute = course.route_at(i)
		assert_float(rt.min_speed).override_failure_message("route %s has min_speed %f: write its failed-jump case" % [rt.id, rt.min_speed]).is_equal(0.0)
		assert_float(rt.min_boost).override_failure_message("route %s has min_boost %f: write its failed-jump case" % [rt.id, rt.min_boost]).is_equal(0.0)
	assert_int(course.area_kind.size()).override_failure_message("Castle has areas now: check for a gate_sink jump").is_equal(0)
	print("RACE051_SPEEDGATE track=%s routes=%d areas=%d speed_gated=none" % [CASTLE, course.route_count(), course.area_kind.size()])


func test_refused_crossing_after_the_gate_0_wrapped_respawn_is_not_a_cheat_event(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Story 032 note, fall-and-respawn.md 3.6 step 9 (O13), Lap & Position O3. Arrange: Castle (key groups); slot 0 is placed
	# WRAP_BELOW m under its pose just after lap 1's crossing, in sector 0, so the safe gate is gate 0, whose respawn lies
	# behind the line (the wrapped respawn).
	var race: RaceMain = _race(false, 1, CASTLE)
	var sim: RaceSim = race.sim
	assert_bool(race.loaded.course.key_groups.is_empty()).is_false()
	_pilot(race, _Autopilot.profile(CASTLE))
	var recs: Array[Dictionary] = []
	var placed_at: int = -1
	var respawn_at: int = -1
	var refused_at: int = -1
	var next_lap_at: int = -1
	var tick: int = 0
	# Act: until the lap after the refused crossing counts.
	while tick < LINE_MAX_TICKS and next_lap_at < 0:
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		r["wrapped"] = sim.debug_respawn_state(0)[FR_WRAPPED_PENDING]
		r["safe"] = sim.debug_course_progress(0).get_safe_gate()
		recs.append(r)
		if placed_at < 0 and r["max_lap"] == 1 and r["dist"] >= WRAP_AT:
			sim.place(0, RaceMain.pose_packed(Transform3D(sim.snapshot_basis(0), sim.snapshot_position(0) - Vector3(0.0, WRAP_BELOW, 0.0))))
			placed_at = tick
		elif placed_at >= 0 and respawn_at < 0 and (r["pflags"] & RaceLayout.PROG_FLAG_RESPAWNED) != 0:
			respawn_at = tick
		elif respawn_at >= 0 and refused_at < 0 and (r["pflags"] & (RaceLayout.PROG_FLAG_CROSSING_REFUSED | RaceLayout.PROG_FLAG_REFUSED_WRAP)) != 0:
			refused_at = tick
		elif refused_at >= 0 and (r["pflags"] & RaceLayout.PROG_FLAG_NEW_LAP) != 0:
			next_lap_at = tick
		tick += 1
	var p: CourseProgress = sim.debug_course_progress(0)
	print("RACE051_WRAP placed_at=%d safe=%d respawn_at=%d refused_at=%d flags=%d next_lap_at=%d rejected=%d wraps=%d" % [placed_at,
			recs[placed_at]["safe"] if placed_at >= 0 else -1, respawn_at, refused_at, recs[refused_at]["pflags"] if refused_at >= 0 else -1,
			next_lap_at, p.get_rejected_crossings(), p.get_invalid_wraps()])
	assert_int(placed_at).is_greater(0)
	assert_int(respawn_at).override_failure_message("never respawned").is_greater(placed_at)
	assert_int(refused_at).override_failure_message("no refused crossing after the respawn").is_greater(respawn_at)
	assert_int(next_lap_at).override_failure_message("the next lap never counted").is_greater(refused_at)
	if placed_at <= 0 or respawn_at <= placed_at or refused_at <= respawn_at or next_lap_at <= refused_at:
		return
	# Assert: gate 0's wrapped respawn, with the teleport flag; the refusal is labelled 32 (by design), never 16 (a cheat
	# event), earns no lap and clears the label; the following crossing counts lap 2.
	assert_int(recs[placed_at]["safe"]).is_equal(0)
	assert_int(recs[respawn_at]["wrapped"]).is_equal(1)
	assert_bool(recs[respawn_at]["teleported"]).is_true()
	assert_int(recs[refused_at]["pflags"] & RaceLayout.PROG_FLAG_REFUSED_WRAP).is_equal(RaceLayout.PROG_FLAG_REFUSED_WRAP)
	assert_int(recs[refused_at]["pflags"] & RaceLayout.PROG_FLAG_NEW_LAP).is_equal(0)
	assert_int(recs[refused_at]["wrapped"]).is_equal(0)
	for i in recs.size():
		assert_int(recs[i]["pflags"] & RaceLayout.PROG_FLAG_CROSSING_REFUSED).override_failure_message("cheat label at %d" % i).is_equal(0)
		if i >= placed_at and i < next_lap_at:
			assert_int(recs[i]["max_lap"]).override_failure_message("max_lap moved at %d" % i).is_equal(1)
	assert_int(recs[next_lap_at]["max_lap"]).is_equal(2)
	assert_int(p.get_rejected_crossings()).is_equal(1)
	assert_int(p.get_invalid_wraps()).is_equal(1)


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
	if not _has_profile():
		return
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
	if not _has_profile():
		return
	# Arrange: both races, turn_ticks past GO (not vacuous: the mirrored kart is at the reflected place, x negated).
	var plain: RaceMain = _race(false, 1)
	var mirror: RaceMain = _race(true, 1)
	_pilot(plain)
	_pilot(mirror)
	var last: int = plain.go_tick + int(_profile["turn_ticks"])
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


func test_mirrored_shortcut_counts_the_lap(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC16 with AC11: each branch on the mirrored Castle; the cached CourseData is unchanged afterwards.
	var package: Resource = load(PACKAGE_PATH % [CASTLE, CASTLE])
	var cached: CourseData = package.get("course")
	var before_bytes: PackedByteArray = _stored_bytes(cached)
	for id: StringName in BRANCH_LINES:
		var run: Dictionary = _branch_run(true, id)
		if run.is_empty():
			continue
		assert_bool((run["race"] as RaceMain).sim.is_mirrored()).is_true()
		_assert_branch_lap(run)
	assert_bool(_stored_bytes(cached) == before_bytes).is_true()


func test_mirrored_infield_cut_earns_no_lap(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC16 with AC12: the reflection of the plain cut line, on the mirrored Castle.
	var run: Dictionary = _cut_run(true)
	assert_bool((run["race"] as RaceMain).sim.is_mirrored()).is_true()
	_assert_cut_refused(run)


func test_castle_mirrored_three_laps_pass_ac10_and_leave_the_cached_course_byte_for_byte_unchanged(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: hold the cached package, so the loader's load() returns this same instance, and take its course bytes.
	var package: Resource = load(PACKAGE_PATH % [CASTLE, CASTLE])
	var cached: CourseData = package.get("course")
	var before_bytes: PackedByteArray = _stored_bytes(cached)
	# Act
	var run: Dictionary = _lap_run(true, CASTLE, CASTLE_LAPS)
	print("RACE051_LAPS track=%s mirrored=true laps=%s ticks=%d drop=%f grid_drop=%f" % [CASTLE, run["laps"], run["ticks"], run["drop"], run["grid_drop"]])
	# Assert: AC10 on the mirrored line; a new mirrored object raced, and the cache holds the same, unchanged one.
	_assert_three_laps(run)
	var race: RaceMain = run["race"]
	assert_bool(race.loaded.course != cached).is_true()
	assert_bool(race.sim.is_mirrored()).is_true()
	assert_object(load(PACKAGE_PATH % [CASTLE, CASTLE])).is_same(package)
	assert_object(package.get("course")).is_same(cached)
	assert_bool(_stored_bytes(cached) == before_bytes).is_true()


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
	if not _has_profile():
		return
	_assert_ranking_every_tick(TRACK, true)


## AC4 on [param track]: 12 autopiloted karts; the published ranks equal KartRanking's every tick and the lead changes. On the
## grid: [param pole_first] = grid order exactly (slot 0 ranks 0); false = row order only (each side-by-side row of two keeps
## its two ranks: Castle's rows differ by about 1 micrometre of distance, slot 1 ahead; probe 2026-12-13, a finding).
func _assert_ranking_every_tick(track: StringName, pole_first: bool) -> void:
	# Arrange: 12 autopiloted karts; slot 11 (the back of the grid) launches at GO, the rest LAUNCH_DELAY ticks later.
	var race: RaceMain = _race(false, GRID, track)
	var pilot = _pilot(race, _Autopilot.profile(track))
	print("RACE051_RANKING track=%s" % track)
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
	if pole_first:
		assert_array(first_ranks).is_equal(_identity(GRID))
	else:
		for slot in GRID:
			assert_int(first_ranks[slot] / 2).override_failure_message("grid ranks %s" % first_ranks).is_equal(slot / 2)
	print("RACE051_GRID_RANKS track=%s ranks=%s" % [track, first_ranks])
	assert_bool(leaders.has(LAUNCH_FIRST)).is_true()
	assert_int(leaders.size()).is_greater(1)


## The remote's drawn pose [param along] metres down the main route from sample [param start]: on the centre line,
## REMOTE_LATERAL_FRACTION of the left half-width to the left, facing along the route.
static func _remote_walk(course: CourseData, start: int, along: float) -> Transform3D:
	var route: CourseRoute = course.main_route()
	var n: int = route.pos.size()
	var x: float = along / route.spacing
	var i: int = int(floor(x))
	var f: float = x - float(i)
	var a: int = posmod(start + i, n)
	var b: int = posmod(start + i + 1, n)
	var centre: Vector3 = route.pos[a].lerp(route.pos[b], f)
	var tangent: Vector3 = route.tangent[a].normalized()
	var up: Vector3 = route.up[a].normalized()
	var left: Vector3 = up.cross(tangent).normalized()
	var at: Vector3 = centre + left * (route.half_left[a] * REMOTE_LATERAL_FRACTION)
	return Transform3D(Basis.looking_at(tangent, up), at)


## The main-route sample nearest [param at].
static func _nearest_sample(course: CourseData, at: Vector3) -> int:
	var pos: PackedVector3Array = course.main_route().pos
	var best: int = 0
	for i in pos.size():
		if pos[i].distance_squared_to(at) < pos[best].distance_squared_to(at):
			best = i
	return best


func test_remote_slot_lap_comes_from_its_drawn_pose_progress_and_ranks_by_it(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	if not _has_profile():
		return
	# Arrange: slot 0 local (autopiloted), slot REMOTE_SLOT remote, fed one RemoteKartSet record per tick (story 050 D4:
	# RaceSim runs the remote's CourseProgress on the drawn pose). The remote starts on the route sample nearest its grid
	# pose, behind the line, and is walked REMOTE_STEP m per tick, so it laps faster than the local.
	var roles := PackedInt32Array([RaceLayout.ROLE_LOCAL, RaceLayout.ROLE_REMOTE])
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, false, roles, SEED)).is_empty()
	_pilot(race)
	var net: NetConfig = load(NET_CONFIG_PATH) as NetConfig
	race.remotes = RemoteKartSet.new(race.registry.slots_with_role(RaceLayout.ROLE_REMOTE), net.snapshot_buffer_size,
			net.max_extrapolation, net.contact_extrapolation_max, RaceClock.SIM_DT)
	var course: CourseData = race.loaded.course
	var start: int = _nearest_sample(course, course.grid_pose[REMOTE_SLOT].origin)
	var remote_laps: Array[int] = []
	var tick: int = 0
	# Act: until the remote's published lap has been REMOTE_LAP for REMOTE_EXTRA_TICKS ticks (bounded).
	var at_lap: int = -1
	while tick < MAX_TICKS and (at_lap < 0 or tick < at_lap + REMOTE_EXTRA_TICKS):
		var pose: Transform3D = _remote_walk(course, start, REMOTE_STEP * tick)
		var rec := NetKartRecord.new()
		rec.slot = REMOTE_SLOT
		rec.tick = tick
		rec.grounded = true
		rec.teleport_epoch = 0
		rec.position = pose.origin
		rec.basis = pose.basis
		rec.rotation = pose.basis.get_rotation_quaternion()
		assert_bool(race.remotes.push(rec)).is_true()
		race.run_tick(tick)
		tick += 1
		var lap: int = race.sim.progress_lap(REMOTE_SLOT)
		if remote_laps.is_empty() or lap != remote_laps[remote_laps.size() - 1]:
			remote_laps.append(lap)
		if at_lap < 0 and lap >= REMOTE_LAP:
			at_lap = tick
	var lap_length: float = race.course_runtime.lap_length()
	print("RACE051_REMOTE track=%s remote_laps=%s ticks=%d remote_distance=%f local_lap=%d local_distance=%f" % [TRACK,
			remote_laps, tick, race.sim.progress_distance(REMOTE_SLOT), race.sim.progress_lap(0), race.sim.progress_distance(0)])
	# Assert: the remote's lap is its CourseProgress lap on the drawn pose (0 behind the line, +1 per crossing), its distance
	# is the continuous race distance past one lap length, and it ranks by them ahead of the local kart on a lower lap.
	assert_array(remote_laps).is_equal([0, 1, REMOTE_LAP])
	assert_int(race.sim.debug_course_progress(REMOTE_SLOT).get_lap()).is_equal(REMOTE_LAP)
	assert_float(race.sim.progress_distance(REMOTE_SLOT)).is_greater(lap_length)
	# Not vacuous: the local has a lap (so a remote lap key of 0 would rank the remote behind it) and is behind on distance.
	assert_int(race.sim.progress_lap(0)).is_equal(1)
	assert_float(race.sim.progress_distance(0)).is_less(race.sim.progress_distance(REMOTE_SLOT))
	assert_int(race.sim.progress_rank(REMOTE_SLOT)).is_equal(0)
	assert_int(race.sim.progress_rank(0)).is_equal(1)


func test_higher_lap_ranks_first_when_its_distance_is_smaller(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_write_progress"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: slot 0 local on the grid (lap 0, negative distance), LOD_A and LOD_B remote with no RemoteKartSet, so they are
	# untracked and keep the lap and distance of record that the seam writes inside each tick (input_source runs after
	# begin_tick): A has the higher lap and the smaller distance.
	var roles := PackedInt32Array([RaceLayout.ROLE_LOCAL, RaceLayout.ROLE_REMOTE, RaceLayout.ROLE_REMOTE])
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, false, roles, SEED)).is_empty()
	var sim: RaceSim = race.sim
	race.input_source = func(_tick: int, _rows: PackedFloat32Array) -> void:
		sim.debug_write_progress(LOD_A, RaceLayout.PROG_LAP, LOD_A_LAP)
		sim.debug_write_progress(LOD_A, RaceLayout.PROG_DISTANCE, LOD_A_DISTANCE)
		sim.debug_write_progress(LOD_B, RaceLayout.PROG_LAP, LOD_B_LAP)
		sim.debug_write_progress(LOD_B, RaceLayout.PROG_DISTANCE, LOD_B_DISTANCE)
	# Act
	for tick in LOD_TICKS:
		race.run_tick(tick)
	# Assert: the values held (untracked remotes keep their record), and the lap key orders before distance.
	assert_int(sim.progress_lap(LOD_A)).is_equal(LOD_A_LAP)
	assert_float(sim.progress_distance(LOD_A)).is_equal_approx(LOD_A_DISTANCE, BUFFER_EPS)
	assert_int(sim.progress_lap(LOD_B)).is_equal(LOD_B_LAP)
	assert_int(sim.progress_rank(LOD_A)).is_equal(0)
	assert_int(sim.progress_rank(LOD_B)).is_equal(1)
	assert_int(sim.progress_rank(0)).is_equal(2)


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
	# Act / Assert: refused by name, with the limit (MAX_RANKED = the grid); the same setup without the course is valid.
	assert_str(RaceSim.validate_packed(setup)).contains("at most %d slots" % GRID)
	setup.erase("course")
	assert_str(RaceSim.validate_packed(setup)).is_empty()


## p95 of [param s] (nearest rank).
static func _p95(s: PackedFloat64Array) -> float:
	var sorted: PackedFloat64Array = s.duplicate()
	sorted.sort()
	return sorted[clampi(int(ceil(P95 * sorted.size())) - 1, 0, sorted.size() - 1)]


## Time-based (G5): a wall-clock assertion, kept only as a gross-regression guard with a wide margin (story 033 precedent);
## the budget figure is the retained bench report (tools/bench_race_stage7.gd), not this test.
func test_race_logic_stage_p95_stays_under_the_gross_ceiling() -> void:
	if not _has_profile():
		return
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


# --- Part 2: Fall & Respawn (AC2, Course Data AC14) and finish (AC5), story 051 part 2 ----------------------------------
# Values come from RespawnTuning / RaceRules (assets/data/core); the test-only constants below are drive scripts and bounds.

## ADR-0001 section 5: SIM_DT = 1/60 s.
const SIM_HZ: float = 60.0
## Fall & Respawn states (debug_respawn_state()[0]; fall-and-respawn.md 3.1).
const FR_ACTIVE: int = 0
const FR_FALLING: int = 1
## debug_respawn_state() index of wrapped_pending (1 after a gate-0 wrapped respawn until the next line crossing).
const FR_WRAPPED_PENDING: int = 4
## The fall script: full throttle, full left steer from the grid, which leaves the opening straight's left edge.
const FALL_STEER: float = 1.0
const FALL_MAX_TICKS: int = 2400
## Ticks recorded after the respawn (immunity is 180 at default, so this covers its end).
const AFTER_RESPAWN_TICKS: int = 200
## Disables one trigger so the other is tested alone (configure_respawn override; m and s).
const NO_DEPTH: float = 1000.0
const NO_AIRTIME: float = 1000.0
## The depth-gating script: a depth small enough that a kart leaving the road edge is below it while still on course.
const SHALLOW_DEPTH: float = 0.25
## The depth-gating script: ticks after GO before slot 0 is placed BELOW_ROAD (m) under its pose, and the ticks watched.
const SETTLE_TICKS: int = 30
const BELOW_ROAD: float = 1.5
const DROP_TICKS: int = 300
## A fall floor no kart reaches, so the F3 drop runs its full N_delay ticks.
const DEEP_FLOOR: float = -1000.0
## VehicleStats.air_gravity of both vehicles (assets/data/core/vehicles/*.tres:156; GDD F3) and the tolerance of the
## per-tick second difference of a float32 Y.
const AIR_GRAVITY: float = 20.0
const DROP_EPS: float = 0.0005
## The two VehicleStats max_speed values (assets/data/core/vehicles/*.tres:93; GDD F4).
const MAX_SPEEDS: Array[float] = [26.0, 24.96]
const SPEED_EPS: float = 0.01
const POSE_EPS: float = 0.01
## Finish: the tick cap of a 4-lap autopilot race, the coast window after the finish and the speed that counts as stopped.
const FINISH_MAX_TICKS: int = 24000
const COAST_TICKS: int = 3000
const STOP_SPEED: float = 0.01
## The finish-tick ranking script: one lap to finish, then a lap count no kart reaches.
const SHORT_LAPS: int = 1
const LONG_LAPS: int = 254


static func _ticks(seconds: float) -> int:
	return maxi(1, roundi(seconds * SIM_HZ))


static func _tuning() -> RespawnTuning:
	return load(RespawnTuning.CORE_PATH) as RespawnTuning


## One published tick of [param slot]: Fall & Respawn state, snapshot, progress and lap_state fields.
static func _record(race: RaceMain, slot: int, tick: int) -> Dictionary:
	var sim: RaceSim = race.sim
	var snaps: PackedFloat32Array = sim.snapshots()
	var b: int = slot * RaceLayout.SNAP_STRIDE
	var prog: PackedFloat32Array = sim.progress()
	var pb: int = slot * RaceLayout.PROG_STRIDE
	var fr: PackedInt32Array = sim.debug_respawn_state(slot)
	var ls: PackedInt32Array = sim.lap_state()
	var lb: int = slot * RaceLayout.LAP_STRIDE
	var p: CourseProgress = sim.debug_course_progress(slot)
	return {"tick": tick, "fr": fr[0], "imm": fr[2], "air": fr[3], "count": fr[5],
			"teleported": (int(snaps[b + RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_TELEPORTED) != 0,
			"sinking": snaps[b + RaceLayout.SNAP_SINKING], "speed": snaps[b + RaceLayout.SNAP_SPEED],
			"knock": snaps[b + RaceLayout.SNAP_KNOCK], "velocity": sim.snapshot_velocity(slot),
			"pos": Vector3(snaps[b + RaceLayout.SNAP_POS], snaps[b + RaceLayout.SNAP_POS + 1], snaps[b + RaceLayout.SNAP_POS + 2]),
			"lap": int(prog[pb + RaceLayout.PROG_LAP]), "dist": prog[pb + RaceLayout.PROG_DISTANCE],
			"pflags": int(prog[pb + RaceLayout.PROG_FLAGS]), "rank": int(prog[pb + RaceLayout.PROG_RANK]),
			"max_lap": ls[lb + RaceLayout.LAP_MAX_LAP], "finish": ls[lb + RaceLayout.LAP_FINISH_TICK],
			"lap_start": ls[lb + RaceLayout.LAP_START_TICK], "off": p.is_off_course(),
			"resp": race.course_runtime.respawn_pose(p, false)}


## Drives slot 0 off the left edge (FALL_STEER) until its first respawn, then neutral input for AFTER_RESPAWN_TICKS.
## [param override]: configure_respawn keys replacing RespawnTuning's. Returns the records (index = tick), the fall-start
## and respawn indices (-1 when absent) and the respawn pose chosen at the fall start.
func _fall_run(mirror: bool, override: Dictionary) -> Dictionary:
	var race: RaceMain = _race(mirror, 1)
	var sim: RaceSim = race.sim
	if not override.is_empty():
		var packed: Dictionary = _tuning().pack_native()
		packed.merge(override, true)
		assert_str(sim.configure_respawn(packed)).is_empty()
	var ctl: Dictionary = {"steer": FALL_STEER, "throttle": 1.0}
	race.input_source = func(_tick: int, rows: PackedFloat32Array) -> void:
		rows[RaceLayout.DRIVER_STEER] = ctl["steer"]
		rows[RaceLayout.DRIVER_THROTTLE] = ctl["throttle"]
	var recs: Array[Dictionary] = []
	var fall_at: int = -1
	var respawn_at: int = -1
	var tick: int = 0
	while tick < FALL_MAX_TICKS and (respawn_at < 0 or tick <= respawn_at + AFTER_RESPAWN_TICKS):
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		if fall_at < 0 and r["fr"] != FR_ACTIVE:
			fall_at = tick
		if respawn_at < 0 and (r["pflags"] & RaceLayout.PROG_FLAG_RESPAWNED) != 0:
			respawn_at = tick
			ctl["steer"] = 0.0
			ctl["throttle"] = 0.0
		recs.append(r)
		tick += 1
	var out: Dictionary = {"race": race, "recs": recs, "fall_at": fall_at, "respawn_at": respawn_at}
	print("RACE051_FALL mirror=%s override=%s fall_at=%d respawn_at=%d" % [mirror, override, fall_at, respawn_at])
	assert_int(fall_at).override_failure_message("the kart never fell").is_greater(0)
	assert_int(respawn_at).override_failure_message("the kart never respawned").is_greater(fall_at)
	return out


## The respawn checks shared by the plain and mirrored off-edge tests.
func _assert_respawn_at_safe_gate(run: Dictionary) -> void:
	var recs: Array[Dictionary] = run["recs"]
	var f: int = run["fall_at"]
	var r: int = run["respawn_at"]
	if f <= 0 or r <= f:
		return
	# Respawn after N_delay out-of-play ticks (GDD 3.4 step 6, F2), at the respawn the safe gate chose at the fall (3.6 step 1).
	assert_int(r - f).is_equal(_ticks(_tuning().fall_respawn_delay))
	var pose: Transform3D = recs[f]["resp"]
	assert_bool((recs[r]["pos"] as Vector3).is_equal_approx(pose.origin) or (recs[r]["pos"] as Vector3).distance_to(pose.origin) < POSE_EPS) \
			.override_failure_message("respawned at %s, expected %s" % [recs[r]["pos"], pose.origin]).is_true()
	# Lap unchanged, distance not greater (ADR-0004 section 4 Relocation: no crossing credited).
	assert_int(recs[r]["lap"]).is_equal(recs[f]["lap"])
	assert_int(recs[r]["max_lap"]).is_equal(recs[f]["max_lap"])
	assert_float(recs[r]["dist"]).is_less_equal(recs[f]["dist"] + BUFFER_EPS)
	# teleported on the respawn tick only (ADR-0003 v5 section 8: the drop is no teleport).
	for i in range(f, mini(recs.size(), r + AFTER_RESPAWN_TICKS)):
		assert_bool(recs[i]["teleported"]).override_failure_message("teleported at tick %d (respawn %d)" % [i, r]).is_equal(i == r)
	# F4: respawn speed = respawn_speed_frac x max_speed.
	var want: float = recs[r]["speed"]
	var matches: bool = false
	for m in MAX_SPEEDS:
		matches = matches or absf(want - _tuning().respawn_speed_frac * m) < SPEED_EPS
	assert_bool(matches).override_failure_message("respawn speed %f" % want).is_true()
	assert_float(recs[r]["sinking"]).is_equal(0.0)
	assert_int(recs[r]["fr"]).is_equal(FR_ACTIVE)


func test_off_each_open_edge_respawns_at_the_last_safe_gate_with_the_teleport_flag(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Test track: one open edge (the opening straight's left); Castle's edges wait for its package (story 042).
	_assert_respawn_at_safe_gate(_fall_run(false, {}))


func test_mirrored_off_edge_respawns_at_the_mirrored_safe_gate_respawn(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	var run: Dictionary = _fall_run(true, {})
	assert_bool((run["race"] as RaceMain).sim.is_mirrored()).is_true()
	_assert_respawn_at_safe_gate(run)


func test_airtime_off_course_over_fall_respawn_time_starts_the_fall(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	var run: Dictionary = _fall_run(false, {"fall_respawn_depth": NO_DEPTH})
	var recs: Array[Dictionary] = run["recs"]
	var f: int = run["fall_at"]
	var n_air: int = _ticks(_tuning().fall_respawn_time)
	if f <= 0:
		return
	# F1: the fall starts on the tick the counter would pass N_air (the tick before shows exactly N_air), never earlier.
	assert_int(recs[f - 1]["air"]).is_equal(n_air)
	for i in f:
		assert_int(recs[i]["air"]).is_less_equal(n_air)


func test_depth_trigger_runs_only_off_course(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: depth SHALLOW_DEPTH, airtime off; after GO slot 0 is placed BELOW_ROAD under its pose, inside the corridor, and
	# drops through the void (no input).
	var race: RaceMain = _race(false, 1)
	var sim: RaceSim = race.sim
	var packed: Dictionary = _tuning().pack_native()
	packed.merge({"fall_respawn_depth": SHALLOW_DEPTH, "fall_respawn_time": NO_AIRTIME}, true)
	assert_str(sim.configure_respawn(packed)).is_empty()
	var recs: Array[Dictionary] = []
	var fall_at: int = -1
	var placed_at: int = race.go_tick + SETTLE_TICKS
	var tick: int = 0
	while tick < placed_at + DROP_TICKS and fall_at < 0:
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		r["keyed"] = not is_nan(sim.debug_contact_key(0))
		recs.append(r)
		if tick > placed_at and r["fr"] != FR_ACTIVE:
			fall_at = tick
		if tick == placed_at:
			sim.place(0, RaceMain.pose_packed(Transform3D(sim.snapshot_basis(0), sim.snapshot_position(0) - Vector3(0.0, BELOW_ROAD, 0.0))))
		tick += 1
	# Precondition (non-vacuous): some ACTIVE tick had the kart deeper than the depth below its respawn while on course.
	var deep_on_course: int = 0
	for i in range(placed_at + 1, recs.size()):
		var depth: float = (recs[i]["resp"] as Transform3D).origin.y - (recs[i]["pos"] as Vector3).y
		if recs[i]["keyed"] and not recs[i]["off"] and depth > SHALLOW_DEPTH and recs[i]["fr"] == FR_ACTIVE:
			deep_on_course += 1
	print("RACE051_DEPTH placed_at=%d fall_at=%d deep_on_course_ticks=%d" % [placed_at, fall_at, deep_on_course])
	assert_int(fall_at).override_failure_message("the placed kart never fell").is_greater(placed_at)
	assert_int(deep_on_course).override_failure_message("no on-course tick below the depth: the gating is not exercised").is_greater(0)
	if fall_at <= placed_at:
		return
	# F1 (O1): the fall tick is the first off-course one, and it is below the depth.
	assert_bool(recs[fall_at]["off"]).is_true()
	assert_bool(recs[fall_at - 1]["off"]).is_false()
	assert_float((recs[fall_at]["resp"] as Transform3D).origin.y - (recs[fall_at]["pos"] as Vector3).y).is_greater(SHALLOW_DEPTH)

func test_falling_kart_is_frozen_with_zero_motion_and_drops_without_teleport(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	var run: Dictionary = _fall_run(false, {"fall_floor_y": DEEP_FLOOR})
	var recs: Array[Dictionary] = run["recs"]
	var f: int = run["fall_at"]
	var r: int = run["respawn_at"]
	if f <= 0 or r <= f:
		return
	var floor_y: float = DEEP_FLOOR
	for i in range(f, r):
		var at: Vector3 = recs[i]["pos"]
		# ADR-0003 v5 section 8 FROZEN: speed, velocity and knock zero every tick; SNAP_SINKING carries the state.
		assert_float(recs[i]["speed"]).is_equal(0.0)
		assert_float(recs[i]["knock"]).is_equal(0.0)
		assert_vector(recs[i]["velocity"]).is_equal(Vector3.ZERO)
		assert_float(recs[i]["sinking"]).is_equal(1.0)
		assert_int(recs[i]["fr"]).is_equal(FR_FALLING)
		# F3: X and Z held, Y non-increasing and not below fall_floor_y.
		assert_float(at.x).is_equal_approx((recs[f]["pos"] as Vector3).x, POSE_EPS)
		assert_float(at.z).is_equal_approx((recs[f]["pos"] as Vector3).z, POSE_EPS)
		assert_bool(at.y >= floor_y - POSE_EPS).is_true()
		if i > f:
			assert_bool(at.y < (recs[i - 1]["pos"] as Vector3).y).override_failure_message("no drop at %d" % i).is_true()
		if i > f + 1:
			# F3: each tick's drop grows by air_gravity x SIM_DT^2 (the body's own FROZEN step).
			var d1: float = (recs[i - 2]["pos"] as Vector3).y - (recs[i - 1]["pos"] as Vector3).y
			var d2: float = (recs[i - 1]["pos"] as Vector3).y - at.y
			assert_float(d2 - d1).is_equal_approx(AIR_GRAVITY / (SIM_HZ * SIM_HZ), DROP_EPS)


func test_kart_already_below_fall_floor_y_holds_its_height_while_falling(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# F3 / ADR-0003 v5 section 8: y = max(fall_floor_y, ...) never raises a kart that fell below the floor before the trigger.
	var run: Dictionary = _fall_run(false, {})
	var recs: Array[Dictionary] = run["recs"]
	var f: int = run["fall_at"]
	var r: int = run["respawn_at"]
	if f <= 0 or r <= f:
		return
	assert_float((recs[f]["pos"] as Vector3).y).is_less(_tuning().fall_floor_y)
	for i in range(f, r):
		assert_float((recs[i]["pos"] as Vector3).y).is_equal((recs[f]["pos"] as Vector3).y)
		assert_float(recs[i]["speed"]).is_equal(0.0)


func test_immunity_counts_down_from_respawn_immunity_time_after_a_respawn(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	var run: Dictionary = _fall_run(false, {})
	var recs: Array[Dictionary] = run["recs"]
	var r: int = run["respawn_at"]
	var n_imm: int = _ticks(_tuning().respawn_immunity_time)
	if r <= 0:
		return
	assert_int(recs[r - 1]["imm"]).is_equal(0)
	for k in range(0, mini(n_imm + 1, recs.size() - r)):
		assert_int(recs[r + k]["imm"]).override_failure_message("immunity at respawn + %d" % k).is_equal(n_imm - k)
	assert_int(recs.size() - r).is_greater(n_imm)


func test_prog_flag_bits_are_one_tick_edges(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Layout (Lap & Position O3; ADR-0003 v5 Key Interfaces).
	assert_array([RaceLayout.PROG_FLAG_FINISHED, RaceLayout.PROG_FLAG_NEW_LAP, RaceLayout.PROG_FLAG_CROSSING_REFUSED,
			RaceLayout.PROG_FLAG_REFUSED_WRAP, RaceLayout.PROG_FLAG_RESPAWNED]).is_equal([4, 8, 16, 32, 64])
	# RESPAWNED: set on the respawn tick only.
	var fall: Dictionary = _fall_run(false, {})
	var recs: Array[Dictionary] = fall["recs"]
	for i in recs.size():
		assert_bool((recs[i]["pflags"] & RaceLayout.PROG_FLAG_RESPAWNED) != 0).is_equal(i == fall["respawn_at"])
	# NEW_LAP: set exactly on the ticks max_lap rises, and lap_start_tick names that tick. No refused crossing on the test
	# track (key_groups = []), so 16 and 32 never appear here; the refused-after-wrap case is the story-032 skip above.
	var run: Dictionary = _finish_run(SHORT_LAPS)
	var lrecs: Array[Dictionary] = run["recs"]
	var rises: int = 0
	for i in range(1, lrecs.size()):
		var rose: bool = lrecs[i]["max_lap"] > lrecs[i - 1]["max_lap"]
		rises += 1 if rose else 0
		assert_bool((lrecs[i]["pflags"] & RaceLayout.PROG_FLAG_NEW_LAP) != 0).override_failure_message("NEW_LAP at %d" % i).is_equal(rose)
		if rose:
			assert_int(lrecs[i]["lap_start"]).is_equal(i)
		assert_int(lrecs[i]["pflags"] & (RaceLayout.PROG_FLAG_CROSSING_REFUSED | RaceLayout.PROG_FLAG_REFUSED_WRAP)).is_equal(0)
	assert_int(rises).is_equal(SHORT_LAPS + 1)


## Autopilots slot 0 until it finishes [param laps] laps (0 = RaceMain's RaceRules default), then COAST_TICKS more.
func _finish_run(laps: int) -> Dictionary:
	var race: RaceMain = _race(false, 1)
	if laps > 0:
		assert_str(race.sim.configure_laps(laps)).is_empty()
	_pilot(race)
	var recs: Array[Dictionary] = []
	var finish_at: int = -1
	var tick: int = 0
	while tick < FINISH_MAX_TICKS and (finish_at < 0 or tick <= finish_at + COAST_TICKS):
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		if finish_at < 0 and r["finish"] >= 0:
			finish_at = tick
		recs.append(r)
		tick += 1
	print("RACE051_FINISH laps=%d finish_at=%d ticks=%d end_speed=%f" % [laps, finish_at, tick, recs[recs.size() - 1]["speed"]])
	assert_int(finish_at).override_failure_message("slot 0 never finished").is_greater(0)
	return {"race": race, "recs": recs, "finish_at": finish_at}


func test_four_lap_finish_sets_finish_tick_clears_input_and_coasts_to_a_stop(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	var laps: int = (load(RaceRules.CORE_PATH) as RaceRules).default_lap_count
	var run: Dictionary = _finish_run(0)
	var recs: Array[Dictionary] = run["recs"]
	var f: int = run["finish_at"]
	if f <= 0:
		return
	# F1: finished on the tick max_lap reaches lap_count + 1; finish_tick never changes; FINISHED from then on.
	assert_int(recs[f]["max_lap"]).is_equal(laps + 1)
	assert_int(recs[f - 1]["max_lap"]).is_equal(laps)
	assert_int(recs[f]["finish"]).is_equal(f)
	for i in range(f, recs.size()):
		assert_int(recs[i]["finish"]).is_equal(f)
		assert_bool((recs[i]["pflags"] & RaceLayout.PROG_FLAG_FINISHED) != 0).is_true()
	for i in f:
		assert_bool((recs[i]["pflags"] & RaceLayout.PROG_FLAG_FINISHED) != 0).is_false()
	# 3.4: driver input cleared from the next tick (the autopilot still asks for throttle): speed never rises while it coasts,
	# and reaches a stop under the coast drag.
	var stopped_at: int = -1
	for i in range(f + 2, recs.size()):
		if recs[i]["count"] == recs[f]["count"]:
			assert_float(recs[i]["speed"]).override_failure_message("speed rose at %d after the finish" % i).is_less_equal(recs[i - 1]["speed"] + SPEED_EPS)
		if stopped_at < 0 and recs[i]["speed"] <= STOP_SPEED:
			stopped_at = i
	print("RACE051_COAST finish_at=%d stopped_at=%d" % [f, stopped_at])
	assert_int(stopped_at).override_failure_message("never stopped after the finish").is_greater(f)


func test_finished_kart_ranks_by_finish_tick_ahead_of_an_unfinished_kart_on_a_higher_lap(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Arrange: slots 0 and 1 local, 1 launches LAUNCH_DELAY later; slot 0 finishes SHORT_LAPS, then no one else can finish.
	var race: RaceMain = _race(false, 2)
	var sim: RaceSim = race.sim
	assert_str(sim.configure_laps(SHORT_LAPS)).is_empty()
	var pilot = _pilot(race)
	# The countdown holds every kart until go_tick, so the stagger counts from GO.
	pilot.launch_tick[1] = race.go_tick + LAUNCH_DELAY
	var tick: int = 0
	var reconfigured: bool = false
	var done: bool = false
	while tick < FINISH_MAX_TICKS and not done:
		race.run_tick(tick)
		tick += 1
		var ls: PackedInt32Array = sim.lap_state()
		if not reconfigured and ls[RaceLayout.LAP_FINISH_TICK] >= 0:
			assert_str(sim.configure_laps(LONG_LAPS)).is_empty()
			reconfigured = true
		done = reconfigured and sim.progress_lap(1) > sim.progress_lap(0)
	# Assert: slot 1 is on a higher ranking lap but unfinished, slot 0 finished: ADR-0004 section 5 v3.5 puts slot 0 first.
	var ls_end: PackedInt32Array = sim.lap_state()
	print("RACE051_RANK ticks=%d laps=%d/%d finish=%d/%d ranks=%d/%d" % [tick, sim.progress_lap(0), sim.progress_lap(1),
			ls_end[RaceLayout.LAP_FINISH_TICK], ls_end[RaceLayout.LAP_STRIDE + RaceLayout.LAP_FINISH_TICK], sim.progress_rank(0), sim.progress_rank(1)])
	assert_bool(done).is_true()
	assert_int(ls_end[RaceLayout.LAP_FINISH_TICK]).is_greater(0)
	assert_int(ls_end[RaceLayout.LAP_STRIDE + RaceLayout.LAP_FINISH_TICK]).is_equal(-1)
	assert_int(sim.progress_rank(0)).is_equal(0)
	assert_int(sim.progress_rank(1)).is_equal(1)


func test_bad_configure_respawn_and_configure_laps_are_refused_naming_the_key() -> void:
	var race: RaceMain = _race(false, 1)
	var sim: RaceSim = race.sim
	var base: Dictionary = _tuning().pack_native()
	# [key named in the refusal, key to set (or erase with null), value]
	var cases: Array = [
		["fall_respawn_time", "fall_respawn_time", null], ["fall_depth", "fall_depth", 1.0],
		["schema_version", "schema_version", "1"], ["schema_version", "schema_version", RespawnTuning.NATIVE_SCHEMA_VERSION + 1],
		["fall_respawn_delay", "fall_respawn_delay", 1], ["fall_respawn_depth", "fall_respawn_depth", 0.0],
		["respawn_speed_frac", "respawn_speed_frac", -0.1], ["fall_floor_y", "fall_floor_y", NAN],
	]
	for c: Array in cases:
		var packed: Dictionary = base.duplicate()
		if c[2] == null:
			packed.erase(c[1])
		else:
			packed[c[1]] = c[2]
		assert_str(sim.configure_respawn(packed)).contains(c[0])
	assert_str(sim.configure_respawn(base)).is_empty()
	assert_str(sim.configure_laps(0)).contains("lap_count")
	assert_str(sim.configure_laps(LONG_LAPS + 1)).contains("lap_count")
	assert_str(sim.configure_laps(SHORT_LAPS)).is_empty()


# --- Castle Circuit (story 051 Castle parts, 2026-12-13; probe notes in the story evidence README) ----------------------

## Laps of the Castle AC10 runs (the story's "3 laps"; castle_circuit's PROFILES race_laps 2 belongs to story 069's suite).
const CASTLE_LAPS: int = 3
## Castle's branch routes by id, and how the scripted line through each is driven: look_ahead (route samples) and a speed
## cap (m/s, 0 = none) from CAP_LEAD line samples before the fork to the merge. Probe 2026-12-13: the secret passage's
## 4 m wide mouth jams the kart at look-ahead 10 and full speed; look-ahead 5 under 12 m/s drives it.
const BRANCH_LINES: Dictionary = {
	&"drawbridge": {"look_ahead": 10, "cap": 0.0},
	&"secret_passage": {"look_ahead": 5, "cap": 12.0},
	&"village_lane": {"look_ahead": 10, "cap": 0.0},
}
const CAP_LEAD: int = 30
## Largest one-tick change of PROG_DISTANCE (m) that still counts as continuous: 26 m/s is 0.43 m a tick and a branch maps
## at most about 1.85 m of main s to a metre driven (secret passage: 95.3 m of main over 51.7 m); a progress snap to a wrong
## sector is tens of metres. (The drawbridge run moves backwards once when it meets the timed deck raised, so "continuous"
## is a bound on |delta|, not non-decreasing.)
const DIST_JUMP: float = 2.0
## Closest pass (m) to a branch's middle sample that shows the kart drove the branch, and the least distance (m) from that
## sample to the main route that makes the check mean it (precondition).
const BRANCH_NEAR: float = 3.0
const BRANCH_APART: float = 8.0
## Tick cap of the one-lap Castle line runs (grid to lap 2) and of the wrapped-respawn run.
const LINE_MAX_TICKS: int = 9000
## Infield cut line (probe 2026-12-13): main samples 0..CUT_FROM, then straight in CUT_STEPS steps to CUT_SIDE m right of
## drawbridge sample CUT_TO, the drawbridge to its merge and main to the line. It skips main CUT_FROM..merge and drawbridge
## 0..CUT_TO, so one key group is never crossed.
const CUT_FROM: int = 180
const CUT_TO: int = 64
const CUT_SIDE: float = 14.0
const CUT_STEPS: int = 30
## Wrapped-respawn script: after lap 1's crossing slot 0 is placed WRAP_BELOW m under its pose once its distance reaches
## WRAP_AT m (before gate 1 at 5 m, so the safe gate is gate 0, whose respawn 0 lies behind the line).
const WRAP_AT: float = 2.0
const WRAP_BELOW: float = 5.0
## Castle's one OPEN_EDGE span is main left 735..758 (edge flags WALL|DROP). The kart is placed EDGE_LAT m left of main
## sample EDGE_SAMPLE (clear_left is 11 m; the ground beyond is about 8 m lower), EDGE_RISE m above the road height.
const EDGE_SAMPLE: int = 745
const EDGE_LAT: float = 13.0
const EDGE_RISE: float = 0.5
## The 9.62 m face at main FACE_AT (edge flags WALL, no DROP): the line leaves main at FACE_FROM (FACE_LEAD samples before
## it), FACE_STEP m on and 1 m left per point for FACE_STEPS points (an open line: the kart drives at its end); watched
## FACE_WATCH ticks after FACE_FROM.
const FACE_AT: int = 767
const FACE_LEAD: int = 3
const FACE_FROM: int = FACE_AT - FACE_LEAD
const FACE_STEP: float = 0.7
const FACE_STEPS: int = 40
const FACE_WATCH: int = 900
## Lowest the kart may get below the road at FACE_FROM while held at the face (m; the left edge is banked up, not down).
const FACE_DROP_EPS: float = 0.5
## "Held": over the last FACE_HOLD watched ticks the kart moves less than FACE_HOLD_EPS m (it drives on at the face).
const FACE_HOLD: int = 60
const FACE_HOLD_EPS: float = 0.5


## The Castle autopilot profile with [param overrides] merged.
static func _castle_profile(overrides: Dictionary = {}) -> Dictionary:
	var p: Dictionary = _Autopilot.profile(CASTLE).duplicate()
	p.merge(overrides, true)
	return p


## Index of the route [param id] of [param course], or -1.
static func _route_index(course: CourseData, id: StringName) -> int:
	for i in course.route_count():
		if course.route_at(i).id == id:
			return i
	return -1


## Unit left of [param rt] at sample [param i] (up x tangent; Y-up, -Z forward).
static func _left(rt: CourseRoute, i: int) -> Vector3:
	return rt.up[i].normalized().cross(rt.tangent[i].normalized()).normalized()


## Drives slot 0 of a Castle race (mirrored when [param mirror]) from the grid to lap 2 on the scripted line through branch
## [param id] (race_autopilot.gd line_through). Returns the laps seen, the largest one-tick |delta PROG_DISTANCE|, the closest
## pass to the branch's middle sample, that sample's distance to main, and slot 0's CourseProgress.
func _branch_run(mirror: bool, id: StringName) -> Dictionary:
	var race: RaceMain = _race(mirror, 1, CASTLE)
	var course: CourseData = race.loaded.course
	var b: int = _route_index(course, id)
	assert_int(b).override_failure_message("Castle has no route %s" % id).is_greater_equal(0)
	if b < 0:
		return {}
	var cfg: Dictionary = BRANCH_LINES[id]
	var line: PackedVector3Array = _Autopilot.line_through(course, PackedInt32Array([b]))
	var pilot = _pilot(race, _castle_profile({"look_ahead": cfg["look_ahead"]}), line)
	var main: CourseRoute = course.main_route()
	var rt: CourseRoute = course.route_at(b)
	var fork: int = roundi(rt.fork_along / main.spacing)
	if cfg["cap"] > 0.0:
		pilot.speed_cap.resize(line.size())
		pilot.speed_cap.fill(0.0)
		for i in range(maxi(0, fork - CAP_LEAD), fork + 1 + rt.pos.size()):
			pilot.speed_cap[i] = cfg["cap"]
		# LP3: one cap per line sample (race_autopilot.gd indexes it by the nearest line sample).
		assert_int(pilot.speed_cap.size()).is_equal(line.size())
	var mid: Vector3 = rt.pos[rt.pos.size() / 2]
	var apart: float = INF
	for q in main.pos:
		apart = minf(apart, q.distance_to(mid))
	race.run_tick(0)
	var laps: Array[int] = [race.sim.progress_lap(0)]
	var prev: float = race.sim.progress_distance(0)
	var jump: float = 0.0
	var closest: float = INF
	var tick: int = 1
	while tick < LINE_MAX_TICKS and laps[laps.size() - 1] < 2:
		race.run_tick(tick)
		tick += 1
		var lap: int = race.sim.progress_lap(0)
		if lap != laps[laps.size() - 1]:
			laps.append(lap)
		var d: float = race.sim.progress_distance(0)
		jump = maxf(jump, absf(d - prev))
		prev = d
		closest = minf(closest, race.sim.snapshot_position(0).distance_to(mid))
	print("RACE051_BRANCH route=%s mirrored=%s laps=%s ticks=%d max_jump=%f closest_mid=%f mid_to_main=%f" % [id, mirror, laps, tick, jump, closest, apart])
	return {"race": race, "id": id, "laps": laps, "jump": jump, "closest": closest, "apart": apart,
			"progress": race.sim.debug_course_progress(0)}


## AC11: the branch lap counts (laps 0, 1, 2; no refusal), the distance is continuous, and the kart really drove the branch.
func _assert_branch_lap(run: Dictionary) -> void:
	if run.is_empty():
		return
	assert_array(run["laps"]).override_failure_message("%s laps %s" % [run["id"], run["laps"]]).is_equal([0, 1, 2])
	assert_float(run["jump"]).override_failure_message("%s distance jumped %f m" % [run["id"], run["jump"]]).is_less_equal(DIST_JUMP)
	assert_float(run["apart"]).is_greater(BRANCH_APART)
	assert_float(run["closest"]).override_failure_message("%s: the kart never drove the branch" % run["id"]).is_less(BRANCH_NEAR)
	var p: CourseProgress = run["progress"]
	assert_int(p.get_rejected_crossings()).is_equal(0)
	assert_int(p.get_invalid_wraps()).is_equal(0)
	assert_int(p.get_max_lap()).is_equal(2)


## The infield cut line on [param course] (see CUT_*), closed.
static func _cut_line(course: CourseData) -> PackedVector3Array:
	var m: CourseRoute = course.main_route()
	var db: CourseRoute = course.route_at(_route_index(course, &"drawbridge"))
	var out := PackedVector3Array()
	for i in CUT_FROM + 1:
		out.append(m.pos[i])
	var right: Vector3 = (db.pos[CUT_TO] - db.pos[CUT_TO - 1]).normalized().cross(db.up[CUT_TO]).normalized()
	var to: Vector3 = db.pos[CUT_TO] + right * CUT_SIDE
	for k in range(1, CUT_STEPS):
		out.append(m.pos[CUT_FROM].lerp(to, float(k) / CUT_STEPS))
	for i in range(CUT_TO, db.pos.size()):
		out.append(db.pos[i])
	for i in range(roundi(db.merge_along / m.spacing) + 1, m.pos.size()):
		out.append(m.pos[i])
	return out


## Drives slot 0 of a Castle race on the infield cut line until its first line crossing after lap 1 (mirrored: the
## CourseData.mirror_pose reflection of the plain line, on the mirrored race). Returns the record of the crossing tick, the
## distance just before it, the off-course ticks and slot 0's CourseProgress.
func _cut_run(mirror: bool) -> Dictionary:
	var race: RaceMain = _race(mirror, 1, CASTLE)
	var sim: RaceSim = race.sim
	var plain: CourseData = (load(PACKAGE_PATH % [CASTLE, CASTLE]) as Resource).get("course")
	var line: PackedVector3Array = _cut_line(plain)
	if mirror:
		for i in line.size():
			line[i] = CourseData.mirror_pose(Transform3D(Basis.IDENTITY, line[i])).origin
	_pilot(race, _castle_profile(), line)
	var lap_length: float = race.loaded.course.lap_length
	race.run_tick(0)
	var prev: Dictionary = _record(race, 0, 0)
	var crossing: Dictionary = {}
	var off_ticks: int = 0
	var tick: int = 1
	while tick < LINE_MAX_TICKS and crossing.is_empty():
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		r["rejected_now"] = sim.debug_course_progress(0).is_crossing_rejected()
		off_ticks += 1 if r["off"] else 0
		var edge: int = RaceLayout.PROG_FLAG_NEW_LAP | RaceLayout.PROG_FLAG_CROSSING_REFUSED | RaceLayout.PROG_FLAG_REFUSED_WRAP
		if prev["max_lap"] >= 1 and ((r["pflags"] & edge) != 0 or prev["dist"] - r["dist"] > 0.5 * lap_length):
			crossing = r
			crossing["before"] = prev["dist"]
		prev = r
		tick += 1
	print("RACE051_CUT mirrored=%s ticks=%d off_ticks=%d crossing=%s" % [mirror, tick, off_ticks,
			{} if crossing.is_empty() else {"tick": crossing["tick"], "pflags": crossing["pflags"], "lap": crossing["lap"],
			"max_lap": crossing["max_lap"], "rejected_now": crossing["rejected_now"], "before": crossing["before"]}])
	return {"race": race, "crossing": crossing, "off_ticks": off_ticks, "lap_length": lap_length,
			"progress": sim.debug_course_progress(0)}


## AC12: the kart left the corridor, came round to the line, and the crossing was refused (16, not 32; no lap).
func _assert_cut_refused(run: Dictionary) -> void:
	var c: Dictionary = run["crossing"]
	assert_bool(c.is_empty()).override_failure_message("the cut line never reached the line again").is_false()
	if c.is_empty():
		return
	assert_int(run["off_ticks"]).is_greater(0)
	assert_float(c["before"]).is_greater(0.5 * float(run["lap_length"]))
	assert_bool(c["rejected_now"]).is_true()
	assert_int(c["pflags"] & RaceLayout.PROG_FLAG_CROSSING_REFUSED).is_equal(RaceLayout.PROG_FLAG_CROSSING_REFUSED)
	assert_int(c["pflags"] & (RaceLayout.PROG_FLAG_REFUSED_WRAP | RaceLayout.PROG_FLAG_NEW_LAP)).is_equal(0)
	assert_int(c["max_lap"]).is_equal(1)
	assert_int(c["lap"]).is_equal(1)
	assert_int((run["progress"] as CourseProgress).get_rejected_crossings()).is_equal(1)


func test_castle_driving_off_the_open_edge_respawns_at_the_last_safe_gate(do_skip := true, skip_reason := "OPEN (Course Data AC14 on Castle): Castle's only OPEN_EDGE span, main left 735..758, also has a wall (edge flags WALL|DROP: the builder finds no ground at 11 m just before the wall at about 11.07 m); a kart driven at it is held on the lip at y=10.62 (probe 2026-12-13), so it cannot be driven off. Finding for stories 042/069. The respawn from past that edge is the placed case below") -> void:
	fail("not drivable on Castle: see skip_reason")


func test_castle_kart_past_the_open_edge_lip_respawns_at_the_last_safe_gate_with_the_teleport_flag(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Course Data AC14 on Castle's open edge, with the kart placed past the lip (it cannot be driven over it; see the skip
	# above). Arrange: autopilot to main EDGE_SAMPLE, then place slot 0 EDGE_LAT m left of the line, over the drop, and
	# give no input (zero rows: RaceMain keeps _driver_rows between ticks, so the last throttle and steer would stay).
	var race: RaceMain = _race(false, 1, CASTLE)
	var sim: RaceSim = race.sim
	var main: CourseRoute = race.loaded.course.main_route()
	var flags: int = main.edge_flags[EDGE_SAMPLE] & CourseRoute.EDGE_SIDE_MASK
	assert_int(flags & CourseRoute.EDGE_DROP).override_failure_message("main %d left edge flags %d: no DROP" % [EDGE_SAMPLE, flags]).is_equal(CourseRoute.EDGE_DROP)
	assert_float(main.clear_left[EDGE_SAMPLE]).is_less(EDGE_LAT)
	var pilot = _pilot(race, _Autopilot.profile(CASTLE))
	var placed: Dictionary = {"at": -1}
	var along: float = EDGE_SAMPLE * main.spacing
	race.input_source = func(t: int, rows: PackedFloat32Array) -> void:
		if placed["at"] < 0:
			pilot.fill(t, rows, race)
		else:
			rows.fill(0.0)
	var recs: Array[Dictionary] = []
	var fall_at: int = -1
	var respawn_at: int = -1
	var tick: int = 0
	# Act
	while tick < LINE_MAX_TICKS and (respawn_at < 0 or tick <= respawn_at + AFTER_RESPAWN_TICKS):
		race.run_tick(tick)
		var r: Dictionary = _record(race, 0, tick)
		r["safe"] = sim.debug_course_progress(0).get_safe_gate()
		recs.append(r)
		if placed["at"] < 0 and r["max_lap"] == 1 and r["dist"] >= along:
			var at: Vector3 = main.pos[EDGE_SAMPLE] + _left(main, EDGE_SAMPLE) * EDGE_LAT + Vector3(0.0, EDGE_RISE, 0.0)
			sim.place(0, RaceMain.pose_packed(Transform3D(sim.snapshot_basis(0), at)))
			placed["at"] = tick
		if fall_at < 0 and r["fr"] != FR_ACTIVE:
			fall_at = tick
		if respawn_at < 0 and (r["pflags"] & RaceLayout.PROG_FLAG_RESPAWNED) != 0:
			respawn_at = tick
		tick += 1
	var safe: int = recs[fall_at]["safe"] if fall_at >= 0 else -1
	print("RACE051_EDGE placed_at=%d fall_at=%d respawn_at=%d safe_gate=%d safe_s=%f edge_s=%f" % [placed["at"], fall_at, respawn_at,
			safe, race.loaded.course.gate_s[safe] if safe >= 0 else -1.0, along])
	# Assert: the fall started after the placing, and the respawn is the safe gate's, at or before the edge.
	assert_int(fall_at).override_failure_message("the placed kart never fell").is_greater(placed["at"])
	assert_int(respawn_at).override_failure_message("never respawned").is_greater(fall_at)
	if fall_at <= placed["at"] or respawn_at <= fall_at:
		return
	assert_bool(recs[fall_at]["off"]).is_true()
	assert_float(race.loaded.course.gate_s[safe]).is_less_equal(along)
	_assert_respawn_at_safe_gate({"recs": recs, "fall_at": fall_at, "respawn_at": respawn_at})


func test_castle_kart_driven_at_the_walled_face_at_main_767_is_held_without_a_fall(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_respawn_state"), skip_reason := RELEASE_SKIP) -> void:
	# Coordinator probe, reported in the story: the 9.62 m face at main FACE_AT (767) is flagged WALL (no DROP) in the data; a kart
	# driven at it is held by the wall: no fall, no respawn, no lap change, no drop below the road.
	var race: RaceMain = _race(false, 1, CASTLE)
	var sim: RaceSim = race.sim
	var main: CourseRoute = race.loaded.course.main_route()
	var flags: int = main.edge_flags[FACE_AT] & CourseRoute.EDGE_SIDE_MASK
	assert_int(flags & (CourseRoute.EDGE_WALL | CourseRoute.EDGE_DROP)).is_equal(CourseRoute.EDGE_WALL)
	var line := PackedVector3Array()
	for i in FACE_FROM + 1:
		line.append(main.pos[i])
	var fwd: Vector3 = main.tangent[FACE_FROM].normalized()
	for k in range(1, FACE_STEPS):
		line.append(main.pos[FACE_FROM] + fwd * FACE_STEP * k + _left(main, FACE_FROM) * k)
	_pilot(race, _castle_profile(), line, false)
	var along: float = FACE_FROM * main.spacing
	var road_y: float = main.pos[FACE_FROM].y
	var reached: int = -1
	var low: float = INF
	var tick: int = 0
	var r: Dictionary = {}
	var hold_from := Vector3.INF
	# Act
	while tick < LINE_MAX_TICKS and (reached < 0 or tick <= reached + FACE_WATCH):
		race.run_tick(tick)
		r = _record(race, 0, tick)
		if reached >= 0 and tick == reached + FACE_WATCH - FACE_HOLD:
			hold_from = r["pos"]
		if reached < 0 and r["max_lap"] == 1 and r["dist"] >= along:
			reached = tick
		if reached >= 0:
			low = minf(low, (r["pos"] as Vector3).y)
			assert_int(r["fr"]).override_failure_message("fall at %d" % tick).is_equal(FR_ACTIVE)
			assert_int(r["pflags"] & RaceLayout.PROG_FLAG_RESPAWNED).is_equal(0)
			assert_int(r["max_lap"]).is_equal(1)
		tick += 1
	var n: int = 0
	for i in main.pos.size():
		if main.pos[i].distance_squared_to(r["pos"]) < main.pos[n].distance_squared_to(r["pos"]):
			n = i
	var lateral: float = ((r["pos"] as Vector3) - main.pos[n]).dot(_left(main, n))
	var moved: float = (r["pos"] as Vector3).distance_to(hold_from)
	print("RACE051_FACE reached=%d end_pos=%s end_speed=%f moved_last_%d=%f nearest_main=%d lateral=%f half_left=%f lowest_y=%f road_y=%f off=%s" % [
			reached, r["pos"], r["speed"], FACE_HOLD, moved, n, lateral, main.half_left[n], low, road_y, r["off"]])
	# Assert: it got there, and is at the left edge (pressed to the face), not below the road.
	assert_int(reached).is_greater(0)
	assert_float(lateral).is_greater(0.5 * main.half_left[n])
	assert_float(low).is_greater(road_y - FACE_DROP_EPS)
	assert_float(moved).is_less(FACE_HOLD_EPS)


# --- AC5 bots stop driving after their finish (open: story 054) ------------------------------------------------------

func test_bots_stop_driving_after_their_finish(do_skip := true, skip_reason := "OPEN (AC5): no bot drives yet (RaceSim's bot hook produces no driving); the case lands with story 054 (Castle bots on routes)") -> void:
	fail("waits on story 054: see skip_reason")


func test_castle_ranking_orders_the_twelve_karts_every_tick(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_progress_double"), skip_reason := RELEASE_SKIP) -> void:
	# AC4 on Castle.
	_assert_ranking_every_tick(CASTLE, false)
