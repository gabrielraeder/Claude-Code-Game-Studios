extends GdUnitTestSuite
## Core-rebuild story 050 on the committed test track package (decision D1 2026-12-10: Castle Circuit, story 042, does not
## import yet; the track is RaceMain's parameter, so Castle drops in with no code change).
##   AC1 tick order        test_one_tick_runs_the_adr_0003_v4_stage_order, test_progress_runs_before_contact_and_feeds_its_key
##   AC2 clock             test_half_second_hitch_catches_up_on_synced_time, test_hitch_beyond_resync_jumps_with_the_teleport_flag
##   AC3 determinism       test_two_headless_runs_with_same_inputs_and_seed_give_identical_traces
##   AC4 start             test_twelve_karts_spawn_on_the_course_grid_poses, test_accelerate_pressed_just_before_go_gives_level_3,
##                         test_accelerate_held_through_the_countdown_stalls
##   story 022 note        test_broadphase_wraps_at_the_course_lap_length, test_broadphase_misses_no_contact_against_all_pairs,
##                         test_self_crossing_course_tests_every_pair
##   story 020 note        test_mirrored_race_flips_the_wobble_sign

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

const TRACK: StringName = &"test_track"
const SEED: int = 50
## A full grid (ADR-0004 section 10).
const GRID: int = 12
## Ticks driven after GO in the determinism and contact runs (4 s).
const RUN_TICKS: int = 240
## Ticks before GO at which the start test presses accelerate (inside the 0.15 s perfect window: 9 ticks).
const PRESS_BEFORE_GO: int = 2
## The ADR-0001 hitch (s).
const HITCH: float = 0.5
## Ticks after GO before a hitch or a progress check: _drive_inputs holds accelerate through the countdown, which stalls
## the kart for start_stall_time (1 s, 60 ticks), so the kart is moving by then.
const SETTLE_AFTER_GO: int = 120
## Loop guard: frames a catch-up may take before the test gives up.
const MAX_FRAMES: int = 200
const NET_CONFIG_PATH: String = "res://assets/data/core/net_config.tres"
## Half a tick: a synced time inside a tick, not on its boundary.
const HALF_TICK: float = 0.5 / 60.0
## Steering pattern of the scripted local kart, held STEER_HOLD ticks each.
const STEER_PATTERN: PackedFloat32Array = [0.0, 0.35, -0.35, 0.0]
const STEER_HOLD: int = 30
## Position compare slack (m): float32 snapshot of a double pose.
const POS_EPS: float = 1e-4

var _races: Array[RaceMain] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for race in _races:
		race.dispose_race()
		race.free()
	_races.clear()


func _roles(locals: int = 1) -> PackedInt32Array:
	var r := PackedInt32Array()
	for i in GRID:
		r.append(RaceLayout.ROLE_LOCAL if i < locals else RaceLayout.ROLE_BOT)
	return r


func _race(mirror: bool = false, self_crossing: bool = false, locals: int = 1) -> RaceMain:
	var race := RaceMain.new()
	_races.append(race)
	race.self_crossing = self_crossing
	var problem: String = race.setup_race(TRACK, mirror, _roles(locals), SEED)
	assert_str(problem).is_empty()
	return race


## Throttle held from GO, steering by STEER_PATTERN; every local row the same.
static func _drive_inputs(tick: int, rows: PackedFloat32Array) -> void:
	var steer: float = STEER_PATTERN[(tick / STEER_HOLD) % STEER_PATTERN.size()]
	for r in rows.size() / RaceLayout.DRIVER_STRIDE:
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = steer
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0


func _run_to(race: RaceMain, last_tick: int) -> void:
	for tick in range(race.sim.tick() + 1, last_tick + 1):
		race.run_tick(tick)


func test_one_tick_runs_the_adr_0003_v4_stage_order() -> void:
	# Arrange
	var race: RaceMain = _race()
	race.record_stages = true
	var sent: Array[int] = []
	race.send_sink = func(tick: int, _sim: RaceSim) -> void: sent.append(tick)
	# Act
	race.run_tick(0)
	# Assert: the eight stages in order, then the send.
	assert_array(Array(race.stage_log)).is_equal(Array(RaceMain.STAGE_LABELS))
	assert_array(sent).is_equal([0])
	assert_int(race.sim.tick()).is_equal(0)


func test_twelve_karts_spawn_on_the_course_grid_poses() -> void:
	# Arrange / Act
	var race: RaceMain = _race()
	# Assert
	assert_int(race.loaded.course.grid_pose.size()).is_equal(GRID)
	for slot in GRID:
		var want: Vector3 = race.loaded.course.grid_pose[slot].origin
		assert_bool(race.sim.snapshot_position(slot).is_equal_approx(want)).override_failure_message("slot %d at %s, grid %s" % [slot, race.sim.snapshot_position(slot), want]).is_true()
		assert_int(race.sim.snapshot_flags(slot) & RaceLayout.SNAP_FLAG_TELEPORTED).is_not_equal(0)
	# Held through the countdown: nobody moves before GO.
	_run_to(race, race.go_tick - 1)
	for slot in GRID:
		assert_float(race.sim.snapshot_position(slot).distance_to(race.loaded.course.grid_pose[slot].origin)).is_less(POS_EPS)


func test_accelerate_pressed_just_before_go_gives_level_3() -> void:
	# Arrange: accelerate pressed PRESS_BEFORE_GO ticks before GO and held.
	var race: RaceMain = _race()
	var press: int = race.go_tick - PRESS_BEFORE_GO
	race.input_source = func(tick: int, rows: PackedFloat32Array) -> void:
		rows[RaceLayout.DRIVER_THROTTLE] = 1.0 if tick >= press else 0.0
	# Act
	_run_to(race, race.go_tick)
	# Assert: the level 3 boost (start_boost_times[3]) is running, counted down at most one tick.
	var times: PackedFloat32Array = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).start_boost_times
	var boost: float = race.sim.snapshots()[RaceLayout.SNAP_BOOST]
	assert_float(boost).is_greater(times[2])
	assert_float(boost).is_less_equal(times[3])


func test_accelerate_held_through_the_countdown_stalls() -> void:
	# Arrange: accelerate held from the first countdown tick (earlier than the ok window).
	var race: RaceMain = _race()
	race.input_source = func(_tick: int, rows: PackedFloat32Array) -> void:
		rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	# Act
	_run_to(race, race.go_tick + 1)
	# Assert: stalled (throttle read as 0), no boost.
	var snap: PackedFloat32Array = race.sim.snapshots()
	assert_float(snap[RaceLayout.SNAP_THROTTLE]).is_equal(0.0)
	assert_float(snap[RaceLayout.SNAP_BOOST]).is_equal(0.0)


func _trace_run() -> Array[PackedByteArray]:
	var race: RaceMain = _race(false, false, 3)
	race.record_trace = true
	race.input_source = _drive_inputs
	_run_to(race, race.go_tick + RUN_TICKS)
	var max_speed: float = 0.0
	for slot in GRID:
		max_speed = maxf(max_speed, absf(race.sim.snapshot_speed(slot)))
	assert_float(max_speed).is_greater(0.0)
	return race.trace


func test_two_headless_runs_with_same_inputs_and_seed_give_identical_traces() -> void:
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
	print("RACE050_TRACE_SHA256 ", ctx.finish().hex_encode())


func _net() -> NetConfig:
	return load(NET_CONFIG_PATH) as NetConfig


## Runs `race` on synced time (one frame per tick) to `settle`, then one frame `hitch` s later, then frames one tick apart
## until the sim is level with synced time. Returns [teleport flags seen on slot 0 after the hitch, frames taken].
func _hitch(race: RaceMain, settle: int, hitch: float) -> Array[int]:
	for tick in settle + 1:
		race.advance(RaceClock.tick_time(tick) + HALF_TICK)
	var t: float = RaceClock.tick_time(settle) + HALF_TICK + hitch
	var teleports: int = 0
	var frames: int = 0
	while frames < MAX_FRAMES:
		var before: int = race.sim.tick()
		race.advance(t)
		frames += 1
		# Every tick run in a catch-up sees its own time (tick x SIM_DT), never the continuous synced time.
		assert_float(race.sim.tick_time()).is_equal_approx(RaceClock.tick_time(race.sim.tick()), 1e-9)
		assert_bool(race.sim.tick() >= before).is_true()
		teleports += 1 if (race.sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED) != 0 else 0
		if race.clock.local_tick() >= RaceClock.target_of(t) and race.sim.tick() >= RaceClock.target_of(t) - 1:
			break
		t += RaceClock.SIM_DT
	assert_int(frames).is_less(MAX_FRAMES)
	return [teleports, frames]


func test_half_second_hitch_catches_up_on_synced_time() -> void:
	# Arrange
	var race: RaceMain = _race()
	race.input_source = _drive_inputs
	# Act: the ADR-0001 0.5 s hitch with the shipped NetConfig (catch_up_ticks_max 3, resync_ticks 30).
	var seen: Array[int] = _hitch(race, race.go_tick + SETTLE_AFTER_GO, HITCH)
	# Assert: the race clock follows synced time; with the shipped tuning 0.5 s is inside catch-up + resync, so no jump.
	var net: NetConfig = _net()
	assert_bool(int(HITCH / RaceClock.SIM_DT) + 1 <= net.catch_up_ticks_max + net.resync_ticks).is_true()
	assert_int(race.clock.resync_count()).is_equal(0)
	assert_int(seen[0]).is_equal(0)
	print("RACE050_HITCH_0_5S frames_to_level=%d" % seen[1])


func test_hitch_beyond_resync_jumps_with_the_teleport_flag() -> void:
	# Arrange
	var race: RaceMain = _race()
	race.input_source = _drive_inputs
	var net: NetConfig = _net()
	var hitch: float = RaceClock.tick_time(net.catch_up_ticks_max + net.resync_ticks + 2)
	var settle: int = race.go_tick + SETTLE_AFTER_GO
	for tick in settle + 1:
		race.advance(RaceClock.tick_time(tick) + HALF_TICK)
	assert_float(race.sim.snapshot_speed(0)).is_greater(0.0)
	# Act
	var t: float = RaceClock.tick_time(settle) + HALF_TICK + hitch
	race.advance(t)
	assert_bool(race.clock.resynced()).is_true()
	var target: int = RaceClock.target_of(t)
	race.advance(RaceClock.tick_time(target + 1) + HALF_TICK)
	# Assert: back on synced time; every kart simulated here carries the teleport flag and kept its speed.
	assert_int(race.sim.tick()).is_equal(target + 1)
	assert_float(race.sim.tick_time()).is_equal_approx(RaceClock.tick_time(target + 1), 1e-9)
	for slot in GRID:
		assert_int(race.sim.snapshot_flags(slot) & RaceLayout.SNAP_FLAG_TELEPORTED).override_failure_message("slot %d" % slot).is_not_equal(0)
	assert_float(race.sim.snapshot_speed(0)).is_greater(0.0)
	race.advance(RaceClock.tick_time(target + 2) + HALF_TICK)
	assert_int(race.sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(0)


func test_progress_runs_before_contact_and_feeds_its_key() -> void:
	# Arrange
	var race: RaceMain = _race()
	race.input_source = _drive_inputs
	var grid0: float = race.sim.progress_distance(0)
	# Act
	_run_to(race, race.go_tick + SETTLE_AFTER_GO)
	# Assert: stage 4 moved slot 0's course distance this race (the key contact reads in stage 6).
	assert_float(race.sim.progress_distance(0)).is_greater(grid0)


func test_broadphase_wraps_at_the_course_lap_length() -> void:
	var race: RaceMain = _race()
	var lap: float = race.course_runtime.lap_length()
	assert_float(lap).is_greater(0.0)
	assert_float(race.sim.course_lap_length()).is_equal(lap)
	# The grid sits before the line: distance = s - lap_length (continuous race distance, wrapped by the broadphase). The
	# progress buffer is projected at end_tick, so read it after one (held) tick.
	race.run_tick(0)
	for slot in GRID:
		var d: float = race.sim.progress_distance(slot)
		assert_float(d).override_failure_message("slot %d" % slot).is_less(0.0)
		assert_float(d).is_greater(-lap)


func _has_debug() -> bool:
	return ClassDB.class_has_method(&"RaceSim", &"debug_set_broadphase")


func test_broadphase_misses_no_contact_against_all_pairs() -> void:
	if not _has_debug():
		print("SKIPPED: release DLL has no debug_set_broadphase")
		return
	# Arrange: two identical races, one testing every pair (AC-25 brute force).
	var fast: RaceMain = _race(false, false, 3)
	var brute: RaceMain = _race(false, false, 3)
	brute.sim.debug_set_broadphase(false)
	fast.input_source = _drive_inputs
	brute.input_source = _drive_inputs
	var hits: int = 0
	var fewer: int = 0
	# Act / Assert: tick for tick, the same hits and the same snapshots.
	for tick in fast.go_tick + RUN_TICKS:
		fast.run_tick(tick)
		brute.run_tick(tick)
		assert_int(fast.sim.debug_contact_hits()).override_failure_message("tick %d" % tick).is_equal(brute.sim.debug_contact_hits())
		assert_bool(fast.sim.snapshots() == brute.sim.snapshots()).override_failure_message("tick %d" % tick).is_true()
		hits += fast.sim.debug_contact_hits()
		fewer += 1 if fast.sim.debug_contact_candidates() < brute.sim.debug_contact_candidates() else 0
	print("RACE050_CONTACT hits=%d ticks_with_fewer_candidates=%d" % [hits, fewer])
	assert_int(fewer).is_greater(0)


func test_self_crossing_course_tests_every_pair() -> void:
	if not _has_debug():
		print("SKIPPED: release DLL has no debug_contact_candidates")
		return
	# Arrange
	var crossing: RaceMain = _race(false, true)
	var plain: RaceMain = _race(false, false)
	var all_pairs: int = GRID * (GRID - 1) / 2
	# Act
	_run_to(crossing, crossing.go_tick + 1)
	_run_to(plain, plain.go_tick + 1)
	# Assert
	assert_int(crossing.sim.debug_contact_candidates()).is_equal(all_pairs)
	assert_int(plain.sim.debug_contact_candidates()).is_less(all_pairs)


func test_mirrored_race_flips_the_wobble_sign() -> void:
	var mirrored: RaceMain = _race(true)
	var plain: RaceMain = _race(false)
	assert_bool(mirrored.sim.is_mirrored()).is_true()
	assert_bool(plain.sim.is_mirrored()).is_false()
	if _has_debug():
		assert_float(mirrored.sim.debug_drive(0).get_wobble_sign()).is_equal(-1.0)
		assert_float(plain.sim.debug_drive(0).get_wobble_sign()).is_equal(1.0)
