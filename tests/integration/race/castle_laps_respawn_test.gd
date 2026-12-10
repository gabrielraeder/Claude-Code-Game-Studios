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


## A 12-kart race on TRACK with [param locals] autopiloted local slots (the rest are bots, idle until story 054).
func _race(mirror: bool, locals: int) -> RaceMain:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, mirror, _roles(locals), SEED)).is_empty()
	return race


## Fails by name when TRACK has no autopilot profile (LP7: a new track must be tuned, not driven on test_track's gains).
func _has_profile() -> bool:
	assert_bool(_profile.is_empty()).override_failure_message(
			"no autopilot profile for TRACK %s: add its entry to race_autopilot.gd PROFILES" % TRACK).is_false()
	return not _profile.is_empty()


func _pilot(race: RaceMain) -> RefCounted:
	var pilot = _Autopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL), _profile)
	race.input_source = pilot.fill.bind(race)
	_pilots.append(pilot)
	return pilot


## Drives slot 0 for the profile's race_laps laps from the grid. Returns the laps seen in order (each change of PROG_LAP), the largest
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
	while tick < MAX_TICKS and laps[laps.size() - 1] <= int(_profile["race_laps"]):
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
	# G2: on the test track (key_groups = []) every forward crossing is valid, so the two counters below cannot fail there;
	# on Castle they are real only if the course has key groups, which this precondition holds.
	var race: RaceMain = run["race"]
	assert_bool(TRACK != CASTLE or not race.loaded.course.key_groups.is_empty()).override_failure_message(
			"Castle without key groups: rejected_crossings / invalid_wraps would be vacuous").is_true()
	var race_laps: int = _profile["race_laps"]
	assert_array(run["laps"]).is_equal([0, 1, 2, 3, race_laps + 1])
	assert_float(run["drop"]).is_equal(0.0)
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


func test_each_shortcut_driven_by_a_scripted_line_counts_the_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC11): the test track has no branch route; needs Castle (story 042)") -> void:
	# The scripted shortcut lines are authored from Castle's branch routes when its package imports; until then this part
	# is OPEN and must not pass by default.
	fail("not written: needs Castle Circuit's branch routes (story 042)")


func test_scripted_infield_cut_earns_no_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC12): the test track has no key group (key_groups = []) and a void infield; needs Castle (story 042)") -> void:
	fail("not written: needs Castle Circuit's key groups and infield (story 042)")


# --- AC2 Respawn (Course Data AC14, AC15; ADR-0001 section 8) -- OPEN ------------------------------------------------

func test_failed_speed_gated_jump_respawns_on_main(do_skip := true, skip_reason := "OPEN (Course Data AC15): the test track has no speed-gated area and Track Hazards (gate_sink) is not built") -> void:
	fail("not built: Fall & Respawn and a speed-gated area (story 051 AC2 open)")


func test_refused_crossing_after_the_gate_0_wrapped_respawn_is_not_a_cheat_event(do_skip := true, skip_reason := "OPEN (story 032 note): needs key groups; on the test track (key_groups = []) the crossing after the gate-0 wrapped respawn is valid. Native labels it REFUSED_WRAP (story 051 part 2)") -> void:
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


func test_mirrored_shortcut_counts_the_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC16 with AC11): the test track has no branch route; needs Castle (story 042)") -> void:
	fail("not written: needs Castle Circuit's branch routes, mirrored (story 042)")


func test_mirrored_infield_cut_earns_no_lap(do_skip := TRACK != CASTLE, skip_reason := "OPEN (Course Data AC16 with AC12): the test track has no key group and a void infield; needs Castle (story 042)") -> void:
	fail("not written: needs Castle Circuit's key groups and infield, mirrored (story 042)")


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
