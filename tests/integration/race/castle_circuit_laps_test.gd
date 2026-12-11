extends GdUnitTestSuite
## Core-rebuild story 069 (decision D10 B1): autopiloted karts complete Castle Circuit laps on its imported package
## (RaceMain + RaceSim stage 7, Course Data AC10), through the main-line stretch where story 069 moved Castle's steep
## ground faces to the wall layer (D9: I16 face at main sample 759; D10: the mesh.slope face at main sample 767).
## test_track's lap tests stay in castle_laps_respawn_test.gd (TRACK = test_track) unchanged; this suite is the Castle
## run, on the race_autopilot.gd PROFILES entry castle_circuit. Needs the Castle package built (tools/track_build.sh
## castle_circuit, or a fresh --import): a missing package fails setup_race by name.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")

const TRACK: StringName = &"castle_circuit"
const SEED: int = 69
const GRID: int = 12
## Autopiloted local slots (the rest are bots, idle until story 054), and the launch stagger (ticks) between them, so
## they do not start side by side into the first corner.
const LOCALS: int = 2
const LAUNCH_STAGGER: int = 120
## Tick bound of the run (about 5.6 min of race time): a slot that has not reached lap race_laps + 1 by then fails.
const MAX_TICKS: int = 20000
## The main-route stretch around the moved slope faces (D9 main sample 759, D10 main sample 767): every lap of every
## slot must pass through it (its nearest main sample inside [STRETCH_FROM, STRETCH_TO]).
const STRETCH_FROM: int = 750
const STRETCH_TO: int = 775
## Ticks between the position lines the run prints (where karts are, if they stop).
const TRACE_EVERY: int = 600
## Largest one-tick PROG_DISTANCE drop accepted (m): the progress buffer is float32 (castle_laps_respawn_test.gd
## BUFFER_EPS, the same tolerance). The first Castle run (2026-12-11) measured 0.0000052 m on both slots, float32
## rounding; test_track measures 0.
const DROP_EPS: float = 0.001
const RELEASE_SKIP: String = "this DLL binds no debug_ seams (the release DLL)"

var _races: Array[RaceMain] = []
var _pilots: Array[RefCounted] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for race in _races:
		race.input_source = Callable()
		race.dispose_race()
		race.free()
	_races.clear()
	_pilots.clear()


static func _roles() -> PackedInt32Array:
	var r := PackedInt32Array()
	for i in GRID:
		r.append(RaceLayout.ROLE_LOCAL if i < LOCALS else RaceLayout.ROLE_BOT)
	return r


## Drives LOCALS autopiloted slots on TRACK ([param mirror]) until each reaches lap race_laps + 1 or MAX_TICKS.
## Returns per slot: "laps" (each change of PROG_LAP, from the grid's), "drop" (largest one-tick PROG_DISTANCE drop),
## "stretch_laps" (laps during which the slot's nearest main sample was inside the stretch), and "ticks", "race".
func _run(mirror: bool, profile: Dictionary) -> Dictionary:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, mirror, _roles(), SEED)).is_empty()
	var pilot = _Autopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL), profile)
	for k in LOCALS:
		pilot.launch_tick[k] = k * LAUNCH_STAGGER
	race.input_source = pilot.fill.bind(race)
	_pilots.append(pilot)
	race.run_tick(0)
	var target: int = int(profile["race_laps"]) + 1
	var laps: Array = []
	var prev: PackedFloat64Array = PackedFloat64Array()
	var drop: PackedFloat64Array = PackedFloat64Array()
	var stretch: Array = []
	for s in LOCALS:
		laps.append([race.sim.progress_lap(s)])
		prev.append(race.sim.progress_distance(s))
		drop.append(0.0)
		stretch.append({})
	var tick: int = 1
	while tick < MAX_TICKS:
		var done: bool = true
		for s in LOCALS:
			done = done and int(laps[s][laps[s].size() - 1]) >= target
		if done:
			break
		race.run_tick(tick)
		tick += 1
		for s in LOCALS:
			var lap: int = race.sim.progress_lap(s)
			if lap != int(laps[s][laps[s].size() - 1]):
				laps[s].append(lap)
			var d: float = race.sim.progress_distance(s)
			drop[s] = maxf(drop[s], prev[s] - d)
			prev[s] = d
			var near: int = pilot._nearest[s]
			if near >= STRETCH_FROM and near <= STRETCH_TO:
				stretch[s][lap] = true
		if tick % TRACE_EVERY == 0:
			print("CASTLE069_TRACE tick=%d %s" % [tick, _where(race, pilot)])
	print("CASTLE069_END mirrored=%s ticks=%d laps=%s stretch_laps=%s drop=%s %s" % [mirror, tick, laps, stretch, drop, _where(race, pilot)])
	return {"laps": laps, "drop": drop, "stretch": stretch, "ticks": tick, "race": race}


## Each local slot's position, nearest main sample, speed and lap (the stop report).
func _where(race: RaceMain, pilot: RefCounted) -> String:
	var snaps: PackedFloat32Array = race.sim.snapshots()
	var out: PackedStringArray = PackedStringArray()
	for s in LOCALS:
		var base: int = s * RaceLayout.SNAP_STRIDE
		out.append("slot %d at (%.2f, %.2f, %.2f) main sample %d speed %.2f lap %d" % [s, snaps[base + RaceLayout.SNAP_POS],
				snaps[base + RaceLayout.SNAP_POS + 1], snaps[base + RaceLayout.SNAP_POS + 2], pilot._nearest[s],
				snaps[base + RaceLayout.SNAP_SPEED], race.sim.progress_lap(s)])
	return "; ".join(out)


func _assert_laps(run: Dictionary, profile: Dictionary) -> void:
	var race: RaceMain = run["race"]
	var race_laps: int = profile["race_laps"]
	var expected: Array = []
	for l in race_laps + 2:
		expected.append(l)
	for s in LOCALS:
		assert_array(run["laps"][s]).override_failure_message("slot %d laps %s" % [s, run["laps"][s]]).is_equal(expected)
		assert_float(run["drop"][s]).override_failure_message("slot %d distance drop %f" % [s, run["drop"][s]]).is_less_equal(DROP_EPS)
		# The stretch on every racing lap (1 .. race_laps): the karts drive over the moved faces' line each lap.
		for l in range(1, race_laps + 1):
			assert_bool(run["stretch"][s].has(l)).override_failure_message("slot %d lap %d never near main samples %d..%d" % [s, l, STRETCH_FROM, STRETCH_TO]).is_true()
		var p: CourseProgress = race.sim.debug_course_progress(s)
		assert_int(p.get_rejected_crossings()).is_equal(0)
		assert_int(p.get_invalid_wraps()).is_equal(0)
		assert_bool(p.is_off_course()).is_false()
	assert_bool(race.loaded.course.key_groups.is_empty()).override_failure_message("Castle without key groups").is_false()


func test_castle_profile_and_the_main_stretch_exist() -> void:
	assert_bool(_Autopilot.profile(TRACK).is_empty()).override_failure_message("no castle_circuit entry in race_autopilot.gd PROFILES").is_false()
	assert_int(race_main_course_main_samples()).is_greater(STRETCH_TO)


## Main samples of the Castle package's course (the stretch must exist on it).
func race_main_course_main_samples() -> int:
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, false, _roles(), SEED)).is_empty()
	return race.loaded.course.main_route().pos.size()


func test_autopiloted_karts_complete_castle_laps_through_the_moved_slope_stretch(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	var profile: Dictionary = _Autopilot.profile(TRACK)
	if profile.is_empty():
		fail("no castle_circuit entry in race_autopilot.gd PROFILES")
		return
	_assert_laps(_run(false, profile), profile)


func test_mirrored_autopiloted_karts_complete_castle_laps(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_course_progress"), skip_reason := RELEASE_SKIP) -> void:
	var profile: Dictionary = _Autopilot.profile(TRACK)
	if profile.is_empty():
		fail("no castle_circuit entry in race_autopilot.gd PROFILES")
		return
	_assert_laps(_run(true, profile), profile)
