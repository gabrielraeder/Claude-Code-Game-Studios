extends GdUnitTestSuite
## Core-rebuild story 050 on the committed test track package (decision D1 2026-12-10: Castle Circuit, story 042, does not
## import yet; the track is RaceMain's parameter, so Castle drops in with no code change).
##   AC1 tick order        test_one_tick_runs_the_adr_0003_v4_stage_order, test_progress_runs_before_contact_and_feeds_its_key
##   AC2 clock             test_half_second_hitch_catches_up_on_synced_time, test_hitch_beyond_resync_jumps_with_the_teleport_flag
##   AC3 determinism       test_two_headless_runs_with_same_inputs_and_seed_give_identical_traces
##   AC4 start             test_twelve_karts_spawn_on_the_course_grid_poses, test_accelerate_pressed_just_before_go_gives_level_3,
##                         test_accelerate_held_through_the_countdown_stalls
##   story 022 note        test_broadphase_wraps_at_the_course_lap_length, test_shipped_contact_tests_all_66_pairs,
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
## _ram_inputs: slots from this one drive (the rear half of the grid); the front half stands.
const RAM_FIRST_DRIVER: int = 6

## The slot placed off the road after GO (its grid pose is on course since the gate fix, f81e54ae / D6).
const OFF_COURSE_SLOT: int = 4
## Off-road poses sit this far (m) beyond road half width + lost_distance, sideways from grid pose OFF_COURSE_SLOT (test
## value: clear of the lost-distance edge, so the precondition does not hinge on float slack).
const OFF_ROAD_MARGIN: float = 5.0
## Grid slot 1 lies inside its sector (0 m outside).
const ON_COURSE_SLOT: int = 1
## The remote slot of the remote-key tests; it is drawn from grid pose ON_COURSE_SLOT.
const REMOTE_SLOT: int = 1
## Remote drawn speed along its grid heading (m/s) and ticks run (test values: 5 m of straight across the line).
const REMOTE_SPEED: float = 10.0
const REMOTE_TICKS: int = 30
## Tick of the remote teleport. Its destination is on the centre line at this fraction of the lap: the midpoint of the gate
## whose s is nearest it and that gate's next gate (_teleport_to).
const TELEPORT_TICK: int = 10
const TELEPORT_LAP_FRACTION: float = 0.5
## Key comparison tolerance (m): the oracle repeats RaceSim's float32 pose arithmetic.
const KEY_EPS: float = 1e-6
## The teleport moves the key forward by more than this (m): grid to mid-lap is well over 100 m of course.
const TELEPORT_MIN_JUMP: float = 100.0
## Tests that read debug-only RaceSim methods carry gdUnit's do_skip argument, so a release DLL reports them SKIPPED, not
## PASSED (story 050 review G6; the skip_reason must be a literal, gdUnit reads the argument text).
## RaceSim's tick rate: start windows in whole ticks use the native formula floor(window x SIM_HZ + START_WINDOW_SLACK).
const SIM_HZ: float = 60.0
const START_WINDOW_SLACK: float = 1e-9
## _start_outcome: the kart stalled (start_stall_time ignores the throttle; no boost).
const START_STALLED: int = -1
## test_last_press_counts: an early press (ticks before GO), its release, then the press that counts (inside the perfect window).
const EARLY_PRESS: int = 30
const EARLY_RELEASE: int = 20
## test_press_released_before_go_gives_level_0: pressed then released before GO; accelerate again from GO + 1.
const RELEASED_PRESS: int = 5
const RELEASED_AT: int = 2
## Steer held through the countdown in the hold test (a value away from 0 and from full lock).
const HELD_STEER: float = 0.5
## Basis compare slack: float32 snapshot columns of a unit basis.
const BASIS_EPS: float = 1e-4
## test_contact_key_is_this_ticks_progress_distance_while_moving: ticks after GO before the check (the kart is rolling), and
## the ticks checked.
const KEY_CHECK_FROM: int = 10
const KEY_CHECK_TICKS: int = 60
## Synced-time compare slack (s) of tick_time.
const TIME_EPS: float = 1e-9
## The KNOCK row of the resync drop-window test: impulse, strength and the bumping slot (any non-local slot).
const KNOCK_IMPULSE: Vector3 = Vector3(1.0, 0.0, 0.0)
const KNOCK_STRENGTH: float = 1.0
const KNOCK_FROM: int = 5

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


## The start outcome of a race whose accelerate is held on the ticks where `throttle_at(tick - go_tick)` is true, read at
## GO + 1: the level L whose boost time bracket (start_boost_times[L - 1], start_boost_times[L]] holds the running boost,
## START_STALLED when there is no boost and the throttle is held but read as 0, else 0.
func _start_outcome(throttle_at: Callable) -> int:
	var race: RaceMain = _race()
	var go: int = race.go_tick
	race.input_source = func(tick: int, rows: PackedFloat32Array) -> void:
		rows[RaceLayout.DRIVER_THROTTLE] = 1.0 if throttle_at.call(tick - go) else 0.0
	_run_to(race, race.go_tick + 1)
	var times: PackedFloat32Array = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).start_boost_times
	var snaps: PackedFloat32Array = race.sim.snapshots()
	var boost: float = snaps[RaceLayout.SNAP_BOOST]
	for level in range(times.size() - 1, 0, -1):
		if boost > times[level - 1] and boost <= times[level]:
			return level
	if boost == 0.0 and throttle_at.call(1) and snaps[RaceLayout.SNAP_THROTTLE] == 0.0:
		return START_STALLED
	return 0


## The start outcome of accelerate pressed `ticks_before_go` ticks before GO and held (0: pressed on the GO row itself).
func _start_level(ticks_before_go: int) -> int:
	return _start_outcome(func(rel: int) -> bool: return rel >= -ticks_before_go)


## A start window of `window` s in whole ticks, as RaceSim counts it.
static func _window_ticks(window: float) -> int:
	return int(floor(window * SIM_HZ + START_WINDOW_SLACK))


func test_press_at_the_perfect_window_edge_gives_level_3_and_one_tick_earlier_level_2() -> void:
	# Arrange: the perfect window in whole ticks, as RaceSim counts it (_window_ticks, vehicle data).
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var edge: int = _window_ticks(stats.start_perfect_window)
	# Act
	var at_edge: int = _start_level(edge)
	var past_edge: int = _start_level(edge + 1)
	# Assert
	assert_int(at_edge).is_equal(3)
	assert_int(past_edge).is_equal(2)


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
		assert_float(race.sim.tick_time()).is_equal_approx(RaceClock.tick_time(race.sim.tick()), TIME_EPS)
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
	assert_float(race.sim.tick_time()).is_equal_approx(RaceClock.tick_time(target + 1), TIME_EPS)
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


## Rear half of the grid drives, front half stands: each driving kart runs into the kart parked ahead of it, so contacts
## really occur (story 022 note: a cross-check that sees no contact proves nothing).
static func _ram_inputs(_tick: int, rows: PackedFloat32Array) -> void:
	for r in rows.size() / RaceLayout.DRIVER_STRIDE:
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = 0.0
		rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0 if r >= RAM_FIRST_DRIVER else 0.0


func test_shipped_contact_tests_all_66_pairs(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: three identical all-local 12-kart races; the rear karts ram the front ones so contacts really occur. Since
	# 2026-12-11 (story 050, owner) the shipped stage culls nothing and the explicit all-pairs seam (debug_set_broadphase(false))
	# runs the same code, so equality with it is a sanity check, not the claim. The claim is the count: all 66 pairs on every
	# tick from GO through GO + RUN_TICKS. The third race runs the old course-distance cull (debug_set_broadphase(true)) as
	# counter-evidence that the count can come out lower (review LP F4 / QL G4, 2026-12-13).
	var fast: RaceMain = _race(false, false, GRID)
	var brute: RaceMain = _race(false, false, GRID)
	var culled: RaceMain = _race(false, false, GRID)
	brute.sim.debug_set_broadphase(false)
	culled.sim.debug_set_broadphase(true)
	fast.input_source = _ram_inputs
	brute.input_source = _ram_inputs
	culled.input_source = _ram_inputs
	var all_pairs: int = GRID * (GRID - 1) / 2
	var hits: int = 0
	var candidates: int = 0
	var full: int = 0
	var cull_candidates: int = 0
	var cull_hits: int = 0
	# Act / Assert: tick for tick, the same hits and the same snapshots as the all-pairs seam, GO + RUN_TICKS included.
	for tick in fast.go_tick + RUN_TICKS + 1:
		fast.run_tick(tick)
		brute.run_tick(tick)
		culled.run_tick(tick)
		assert_int(fast.sim.debug_contact_candidates()).override_failure_message("tick %d: shipped contact tested %d pairs, all-pairs %d" % [tick, fast.sim.debug_contact_candidates(), brute.sim.debug_contact_candidates()]).is_equal(brute.sim.debug_contact_candidates())
		assert_int(fast.sim.debug_contact_hits()).override_failure_message("tick %d: shipped contact hits %d, all-pairs hits %d" % [tick, fast.sim.debug_contact_hits(), brute.sim.debug_contact_hits()]).is_equal(brute.sim.debug_contact_hits())
		assert_bool(fast.sim.snapshots() == brute.sim.snapshots()).override_failure_message("tick %d" % tick).is_true()
		hits += fast.sim.debug_contact_hits()
		candidates += fast.sim.debug_contact_candidates()
		full += 1 if fast.sim.debug_contact_candidates() == all_pairs else 0
		cull_candidates += culled.sim.debug_contact_candidates()
		cull_hits += culled.sim.debug_contact_hits()
	print("RACE050_CONTACT hits=%d candidates=%d ticks_with_all_66_pairs=%d of %d" % [hits, candidates, full, RUN_TICKS + 1])
	print("RACE050_CONTACT_DEBUG_CULL candidates=%d hits=%d (counter-evidence: the old course-distance cull on the same inputs; shipped %d)" % [cull_candidates, cull_hits, candidates])
	# The karts are held (not captured) before GO; from GO on every tick tests all 66 pairs.
	assert_int(full).override_failure_message("%d of %d ticks tested all %d pairs" % [full, RUN_TICKS + 1, all_pairs]).is_equal(RUN_TICKS + 1)
	assert_int(candidates).is_equal((RUN_TICKS + 1) * all_pairs)
	assert_int(hits).is_greater(0)
	assert_int(cull_candidates).is_less(candidates)


func test_self_crossing_course_tests_every_pair(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: both under the debug course-distance cull (story 050, owner 2026-12-11: the shipped stage tests every pair on
	# every course; the self-crossing flag now only turns that debug cull off).
	var crossing: RaceMain = _race(false, true)
	var plain: RaceMain = _race(false, false)
	crossing.sim.debug_set_broadphase(true)
	plain.sim.debug_set_broadphase(true)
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


func test_mirrored_race_drive_state_carries_the_flipped_wobble_sign(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	var mirrored: RaceMain = _race(true)
	var plain: RaceMain = _race(false)
	assert_float(mirrored.sim.debug_drive(0).get_wobble_sign()).is_equal(-1.0)
	assert_float(plain.sim.debug_drive(0).get_wobble_sign()).is_equal(1.0)


func _snap_position(race: RaceMain, slot: int) -> Vector3:
	var row: int = slot * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_POS
	var snaps: PackedFloat32Array = race.sim.snapshots()
	return Vector3(snaps[row], snaps[row + 1], snaps[row + 2])


func test_off_course_slot_is_unkeyed_and_on_course_slot_keeps_its_distance(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: after GO, slot OFF_COURSE_SLOT is placed off the road; the others stand on the grid.
	var race: RaceMain = _race()
	_run_to(race, race.go_tick + 1)
	race.sim.place(OFF_COURSE_SLOT, RaceMain.pose_packed(_off_road_pose(race)))
	# Act: one stepped tick, so progress and the contact stage see the placed kart.
	_run_to(race, race.go_tick + 2)
	# Assert (precondition): the placed kart is more than lost_distance outside every sector and an independent
	# CourseProgress at its pose is off course; slot ON_COURSE_SLOT's grid progress at its pose is on course.
	var off_at: Vector3 = _snap_position(race, OFF_COURSE_SLOT)
	assert_bool(_outside_every_sector(race, off_at)).override_failure_message("%s is within lost_distance of a sector" % off_at).is_true()
	assert_bool(_on_course(race, off_at)).is_false()
	var on := CourseProgress.new()
	assert_bool(race.course_runtime.init_grid_progress(on, ON_COURSE_SLOT)).is_true()
	race.course_runtime.progress(on, _snap_position(race, ON_COURSE_SLOT), 0.0, true, race.sim.tick(), ON_COURSE_SLOT)
	assert_bool(on.is_off_course()).is_false()
	# Assert: the off-course slot is unkeyed (tested against every kart, D5); the on-course slot keeps its distance key.
	assert_bool(is_nan(race.sim.debug_contact_key(OFF_COURSE_SLOT))).is_true()
	var key: float = race.sim.debug_contact_key(ON_COURSE_SLOT)
	assert_bool(is_finite(key)).is_true()
	assert_float(key).is_equal(race.sim.debug_progress_double(ON_COURSE_SLOT, RaceLayout.PROG_DISTANCE))


## Grid pose OFF_COURSE_SLOT moved sideways (its basis x) by the start gate's road half width + lost_distance +
## OFF_ROAD_MARGIN: off the road, derived from the track and the course tuning.
func _off_road_pose(race: RaceMain) -> Transform3D:
	var pose: Transform3D = race.loaded.course.grid_pose[OFF_COURSE_SLOT]
	var side: float = race.loaded.course.gate_half[0].x + _lost_distance() + OFF_ROAD_MARGIN
	return Transform3D(pose.basis, pose.origin + pose.basis.x.normalized() * side)


func _lost_distance() -> float:
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	assert_object(tuning).is_not_null()
	return tuning.lost_distance


## True when [param p] is more than lost_distance outside every gate-to-gate sector of the course.
func _outside_every_sector(race: RaceMain, p: Vector3) -> bool:
	var c: CourseData = race.loaded.course
	var lost: float = _lost_distance()
	for g in c.gate_s.size():
		for link in c.gate_next_start[g + 1] - c.gate_next_start[g]:
			if race.course_runtime.sector_outside(g, link, p) <= lost:
				return false
	return true


## True when an independent CourseProgress, relocated by search to [param p] and stepped once there, is on course.
func _on_course(race: RaceMain, p: Vector3) -> bool:
	var probe := CourseProgress.new()
	if not race.course_runtime.relocate_search(probe, p):
		return false
	race.course_runtime.progress(probe, p, 0.0, false, race.sim.tick(), 0)
	return not probe.is_off_course()


## The remote teleport destination: on the centre line near TELEPORT_LAP_FRACTION of the lap (midpoint of the gate whose s
## is nearest it and that gate's first next gate).
func _teleport_to(race: RaceMain) -> Vector3:
	var c: CourseData = race.loaded.course
	var want: float = c.lap_length * TELEPORT_LAP_FRACTION
	var best: int = 0
	for g in c.gate_s.size():
		if absf(c.gate_s[g] - want) < absf(c.gate_s[best] - want):
			best = g
	var nxt: int = c.gate_next[c.gate_next_start[best]]
	return (c.gate_xform[best].origin + c.gate_xform[nxt].origin) / 2.0


func _remote_race() -> RaceMain:
	var roles := PackedInt32Array()
	for i in GRID:
		roles.append(RaceLayout.ROLE_LOCAL if i == 0 else (RaceLayout.ROLE_REMOTE if i == REMOTE_SLOT else RaceLayout.ROLE_BOT))
	var race := RaceMain.new()
	_races.append(race)
	assert_str(race.setup_race(TRACK, false, roles, SEED)).is_empty()
	var net: NetConfig = _net()
	race.remotes = RemoteKartSet.new(race.registry.slots_with_role(RaceLayout.ROLE_REMOTE), net.snapshot_buffer_size,
			net.max_extrapolation, net.contact_extrapolation_max, RaceClock.SIM_DT)
	return race


func _remote_rec(tick: int, position: Vector3, basis: Basis, epoch: int) -> NetKartRecord:
	var rec := NetKartRecord.new()
	rec.slot = REMOTE_SLOT
	rec.tick = tick
	rec.grounded = true
	rec.teleport_epoch = epoch
	rec.position = position
	rec.basis = basis
	rec.rotation = basis.get_rotation_quaternion()
	return rec


## The remote's drawn pose at tick: grid pose REMOTE_SLOT, moved forward at REMOTE_SPEED; _teleport_to from teleport_tick.
func _remote_pose(race: RaceMain, tick: int, teleport_tick: int) -> Vector3:
	if teleport_tick >= 0 and tick >= teleport_tick:
		return _teleport_to(race)
	var grid: Transform3D = race.loaded.course.grid_pose[REMOTE_SLOT]
	return grid.origin - grid.basis.z * (REMOTE_SPEED * RaceClock.SIM_DT * tick)


## Runs ticks 0..last with one remote record per tick, and returns the remote's contact key per tick next to an oracle: a
## CourseProgress driven on the same drawn poses (relocated by search, with one step at the same pose, on the first tick and
## at the teleport; else one step by the distance moved).
func _remote_keys(race: RaceMain, last: int, teleport_tick: int) -> Array[PackedFloat64Array]:
	var basis: Basis = race.loaded.course.grid_pose[REMOTE_SLOT].basis
	for tick in last + 1:
		var epoch: int = 1 if teleport_tick >= 0 and tick >= teleport_tick else 0
		assert_bool(race.remotes.push(_remote_rec(tick, _remote_pose(race, tick, teleport_tick), basis, epoch))).is_true()
	var oracle := CourseProgress.new()
	race.course_runtime.init_grid_progress(oracle, 0)
	var keys := PackedFloat64Array()
	var expected := PackedFloat64Array()
	var prev := Vector3.ZERO
	for tick in last + 1:
		race.run_tick(tick)
		keys.append(race.sim.debug_contact_key(REMOTE_SLOT))
		var pos: Vector3 = _remote_pose(race, tick, teleport_tick)
		if tick == 0 or tick == teleport_tick:
			race.course_runtime.relocate_search(oracle, pos)
			race.course_runtime.progress(oracle, pos, 0.0, false, tick, REMOTE_SLOT)
		else:
			race.course_runtime.progress(oracle, pos, (pos - prev).length(), false, tick, REMOTE_SLOT)
		prev = pos
		expected.append(NAN if oracle.is_off_course() else oracle.get_distance())
	return [keys, expected]


func test_remote_broadphase_key_is_the_drawn_pose_course_distance(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange
	var race: RaceMain = _remote_race()
	# Act
	var out: Array[PackedFloat64Array] = _remote_keys(race, REMOTE_TICKS, -1)
	# Assert: every tick the key is the course distance of the drawn pose, and it advances with the remote.
	for tick in REMOTE_TICKS + 1:
		assert_bool(is_finite(out[0][tick])).override_failure_message("tick %d" % tick).is_true()
		assert_float(out[0][tick]).override_failure_message("tick %d" % tick).is_equal_approx(out[1][tick], KEY_EPS)
	var lap: float = race.course_runtime.lap_length()
	var advanced: float = fposmod(out[0][REMOTE_TICKS] - out[0][0], lap)
	assert_float(advanced).is_greater(0.0)
	# The first key is the full-search course position of the pose (relocate snaps distance).
	var snap := CourseProgress.new()
	race.course_runtime.init_grid_progress(snap, 0)
	race.course_runtime.relocate_search(snap, _remote_pose(race, 0, -1))
	assert_float(out[0][0]).is_equal_approx(snap.get_distance(), KEY_EPS)


func test_off_course_remote_is_unkeyed(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: the remote is drawn standing off the road. (The remote row has no distance field; the layout pin is
	# race_layout_test.gd test_remote_row_is_pose_velocity_and_speed_with_no_distance_field.)
	var race: RaceMain = _remote_race()
	var pose: Transform3D = _off_road_pose(race)
	assert_bool(_outside_every_sector(race, pose.origin)).override_failure_message("%s is within lost_distance of a sector" % pose.origin).is_true()
	assert_bool(_on_course(race, pose.origin)).is_false()
	race.remotes.push(_remote_rec(0, pose.origin, pose.basis, 0))
	# Act
	race.run_tick(0)
	# Assert
	assert_bool(is_nan(race.sim.debug_contact_key(REMOTE_SLOT))).is_true()


func test_remote_teleport_relocates_its_progress(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange (precondition: the destination is on the road)
	var race: RaceMain = _remote_race()
	assert_bool(_on_course(race, _teleport_to(race))).override_failure_message("teleport %s is off course" % _teleport_to(race)).is_true()
	# Act: the remote jumps to mid-lap with a new teleport epoch at TELEPORT_TICK.
	var out: Array[PackedFloat64Array] = _remote_keys(race, TELEPORT_TICK + 1, TELEPORT_TICK)
	# Assert: relocated, so keyed at the destination's course distance (not lost off course, not the old cursor).
	for tick in range(TELEPORT_TICK, TELEPORT_TICK + 2):
		assert_bool(is_finite(out[0][tick])).override_failure_message("tick %d" % tick).is_true()
		assert_float(out[0][tick]).override_failure_message("tick %d" % tick).is_equal_approx(out[1][tick], KEY_EPS)
	assert_float(fposmod(out[0][TELEPORT_TICK] - out[0][TELEPORT_TICK - 1], race.course_runtime.lap_length())).is_greater(TELEPORT_MIN_JUMP)


func test_start_level_at_each_window_edge() -> void:
	# Arrange: the windows in whole ticks, as RaceSim counts them (vehicle data).
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var good: int = _window_ticks(stats.start_good_window)
	var ok: int = _window_ticks(stats.start_ok_window)
	# Act / Assert: each edge and one tick past it, and a press on the GO row itself (elapsed 0).
	assert_int(_start_level(0)).override_failure_message("press at GO").is_equal(3)
	assert_int(_start_level(good)).override_failure_message("good edge %d" % good).is_equal(2)
	assert_int(_start_level(good + 1)).override_failure_message("good edge + 1").is_equal(1)
	assert_int(_start_level(ok)).override_failure_message("ok edge %d" % ok).is_equal(1)
	assert_int(_start_level(ok + 1)).override_failure_message("ok edge + 1").is_equal(START_STALLED)


func test_press_released_before_go_gives_level_0() -> void:
	# Arrange / Act: pressed RELEASED_PRESS ticks before GO, released RELEASED_AT ticks before GO, pressed again after GO.
	var level: int = _start_outcome(func(rel: int) -> bool: return (rel >= -RELEASED_PRESS and rel < -RELEASED_AT) or rel > 0)
	# Assert: not held at GO is level 0 (no boost and no stall: the throttle after GO is read).
	assert_int(level).is_equal(0)


func test_last_press_counts() -> void:
	# Arrange / Act: an early press (outside the perfect window), released, then pressed again inside the perfect window.
	var level: int = _start_outcome(func(rel: int) -> bool:
		return (rel >= -EARLY_PRESS and rel < -EARLY_RELEASE) or rel >= -PRESS_BEFORE_GO)
	# Assert
	assert_int(level).is_equal(3)


func test_no_kart_moves_before_go_with_throttle_and_steer_held() -> void:
	# Arrange: every slot local, accelerate and steer held through the countdown.
	var race: RaceMain = _race(false, false, GRID)
	race.input_source = func(_tick: int, rows: PackedFloat32Array) -> void:
		for r in rows.size() / RaceLayout.DRIVER_STRIDE:
			rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0
			rows[r * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = HELD_STEER
	# Act
	_run_to(race, race.go_tick - 1)
	# Assert: still on the grid pose, origin and heading.
	for slot in GRID:
		var grid: Transform3D = race.loaded.course.grid_pose[slot]
		assert_float(race.sim.snapshot_position(slot).distance_to(grid.origin)).override_failure_message("slot %d" % slot).is_less(POS_EPS)
		_assert_basis(race.sim.snapshot_basis(slot), grid.basis, slot)


func _assert_basis(got: Basis, want: Basis, slot: int) -> void:
	for c in 3:
		assert_float(got[c].distance_to(want[c])).override_failure_message("slot %d basis column %d: %s vs %s" % [slot, c, got[c], want[c]]).is_less(BASIS_EPS)


func test_twelve_karts_spawn_with_the_grid_heading() -> void:
	# Arrange / Act
	var race: RaceMain = _race()
	# Assert
	for slot in GRID:
		_assert_basis(race.sim.snapshot_basis(slot), race.loaded.course.grid_pose[slot].basis, slot)


func test_contact_key_is_this_ticks_progress_distance_while_moving(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: slot 0 presses accelerate on the GO row (no stall) and drives straight.
	var race: RaceMain = _race()
	var go: int = race.go_tick
	race.input_source = func(tick: int, rows: PackedFloat32Array) -> void:
		rows[RaceLayout.DRIVER_THROTTLE] = 1.0 if tick >= go else 0.0
	_run_to(race, go + KEY_CHECK_FROM)
	var prev: float = race.sim.debug_contact_key(0)
	# Act / Assert: every tick, the key contact used is this tick's stage-4 distance, and it moved since the last tick.
	for i in KEY_CHECK_TICKS:
		var tick: int = go + KEY_CHECK_FROM + 1 + i
		race.run_tick(tick)
		var key: float = race.sim.debug_contact_key(0)
		assert_bool(is_finite(key)).override_failure_message("tick %d" % tick).is_true()
		assert_float(key).override_failure_message("tick %d" % tick).is_equal(race.sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE))
		assert_float(key).override_failure_message("tick %d: key did not change" % tick).is_not_equal(prev)
		prev = key


## Queues one KNOCK row on slot 0 from KNOCK_FROM, detected at pose tick `pose_tick`, for the next tick's inbox.
static func _queue_knock(race: RaceMain, pose_tick: int) -> void:
	race.set_inbox(PackedInt32Array([0, RaceLayout.EVENT_KIND_KNOCK, 0]), PackedFloat32Array([KNOCK_IMPULSE.x,
			KNOCK_IMPULSE.y, KNOCK_IMPULSE.z, KNOCK_STRENGTH, float(KNOCK_FROM), float(pose_tick)]))


## Runs a race on synced time to a resync jump, queues a KNOCK on slot 0 stamped `offset` ticks after the first skipped tick
## and runs the first tick after the jump. Returns [jump target, slot 0 last_teleport_tick, slot 0 bumped flag (0 or 1),
## first skipped tick].
func _resync_then_knock(offset: int) -> Array[int]:
	var race: RaceMain = _race()
	race.input_source = _drive_inputs
	var net: NetConfig = _net()
	var settle: int = race.go_tick + SETTLE_AFTER_GO
	for tick in settle + 1:
		race.advance(RaceClock.tick_time(tick) + HALF_TICK)
	race.advance(RaceClock.tick_time(settle) + HALF_TICK + RaceClock.tick_time(net.catch_up_ticks_max + net.resync_ticks + 2))
	assert_bool(race.clock.resynced()).is_true()
	var target: int = race.clock.local_tick()
	var first_skipped: int = target - race.clock.skipped_ticks() + 1
	assert_int(first_skipped).is_less_equal(target)
	_queue_knock(race, first_skipped + offset)
	race.advance(RaceClock.tick_time(target + 1) + HALF_TICK)
	assert_int(race.sim.tick()).is_equal(target + 1)
	var bumped: int = 1 if (race.sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED) != 0 else 0
	return [target, race.sim.debug_body(0).get_last_teleport_tick(), bumped, first_skipped]


func test_resync_drop_window_starts_after_the_skipped_ticks(do_skip := not ClassDB.class_has_method("RaceSim", "debug_contact_key"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange / Act: a KNOCK detected at the first skipped tick (against the pose before the jump).
	var skipped: Array[int] = _resync_then_knock(0)
	# Assert: the drop window starts at the first tick after the jump (ADR-0003 section 8), so that bump is dropped.
	assert_int(skipped[1]).override_failure_message("last_teleport_tick %d, jump target %d" % [skipped[1], skipped[0]]).is_equal(skipped[0] + 1)
	assert_int(skipped[2]).override_failure_message("a bump stamped at a skipped tick was applied").is_equal(0)
	# Control: the same KNOCK stamped at the first tick after the jump is applied (the fixture can show a bump).
	var after: Array[int] = _resync_then_knock(skipped[0] + 1 - skipped[3])
	assert_int(after[2]).is_equal(1)



## Story 050 review LP3 / G9: a place() whose relocate by search fails leaves the slot unkeyed (NaN), not keyed by its stale
## cursor, and the slot is keyed again once a later search succeeds. The failure is forced by the debug seam: on a valid course
## a finite pose always finds a sector. The pose is the slot's own grid pose, where the stale cursor would give a finite key.
func test_failed_relocate_in_place_leaves_the_slot_unkeyed_until_a_search_succeeds(do_skip := not ClassDB.class_has_method("RaceSim", "debug_set_relocate_fails"), skip_reason := "needs the debug dogworks_core DLL (debug_* RaceSim methods)") -> void:
	# Arrange: after GO; precondition: the grid pose is on course.
	var race: RaceMain = _race()
	_run_to(race, race.go_tick + 1)
	var pose: Transform3D = race.loaded.course.grid_pose[ON_COURSE_SLOT]
	assert_bool(_on_course(race, pose.origin)).is_true()
	# Act: place while every search fails, then step.
	race.sim.debug_set_relocate_fails(true)
	race.sim.place(ON_COURSE_SLOT, RaceMain.pose_packed(pose))
	_run_to(race, race.go_tick + 2)
	# Assert: unkeyed while the search keeps failing.
	assert_bool(is_nan(race.sim.debug_contact_key(ON_COURSE_SLOT))).override_failure_message("stale key after a failed relocate").is_true()
	_run_to(race, race.go_tick + 3)
	assert_bool(is_nan(race.sim.debug_contact_key(ON_COURSE_SLOT))).is_true()
	# Act: the search works again.
	race.sim.debug_set_relocate_fails(false)
	_run_to(race, race.go_tick + 4)
	# Assert: keyed again, at the course distance of the pose.
	var key: float = race.sim.debug_contact_key(ON_COURSE_SLOT)
	assert_bool(is_finite(key)).is_true()
	assert_float(key).is_equal(race.sim.debug_progress_double(ON_COURSE_SLOT, RaceLayout.PROG_DISTANCE))
	var probe := CourseProgress.new()
	race.course_runtime.relocate_search(probe, _snap_position(race, ON_COURSE_SLOT))
	race.course_runtime.progress(probe, _snap_position(race, ON_COURSE_SLOT), 0.0, true, race.sim.tick(), ON_COURSE_SLOT)
	# The race distance is continuous (negative on the grid); a fresh probe's is lap-relative, so compare on the lap.
	var lap: float = race.course_runtime.lap_length()
	assert_float(fposmod(key, lap)).is_equal_approx(fposmod(probe.get_distance(), lap), KEY_EPS)
