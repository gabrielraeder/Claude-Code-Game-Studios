extends GdUnitTestSuite
## Core-rebuild story 050, AC "Clock" (ADR-0001 section 5 and Validation Criteria) and decision D2 (story 045 note): RaceClock
## follows the synced race time with the catch-up policy, resyncs after a 0.5 s hitch, waits when ahead, and holds its target
## through a backwards ClockSync snap so race time stays monotonic. Pure logic: times are fed in, no engine clock.

## NetConfig values of these tests (the shipped net_config.tres values 3 and 30; set here so the tests do not read a file).
const CATCH_UP: int = 3
const RESYNC: int = 30
## The artificial hitch of the ADR-0001 Validation Criteria (s).
const HITCH: float = 0.5
## Half a tick: a time inside a tick, never on its boundary.
const HALF_TICK: float = 0.5 / 60.0
## Loop guard: frames a catch-up may take before the test gives up.
const MAX_FRAMES: int = 200


func _clock() -> RaceClock:
	var c := RaceClock.new(CATCH_UP, RESYNC)
	c.start(0)
	return c


func _time_of(tick: int) -> float:
	return RaceClock.tick_time(tick) + HALF_TICK


func test_target_tick_is_floor_of_synced_time_over_sim_dt() -> void:
	assert_int(RaceClock.target_of(_time_of(0))).is_equal(0)
	assert_int(RaceClock.target_of(_time_of(59))).is_equal(59)
	assert_int(RaceClock.target_of(-0.25)).is_equal(RaceClock.NO_TICK)
	assert_int(RaceClock.target_of(NAN)).is_equal(RaceClock.NO_TICK)


func test_one_tick_per_call_in_step() -> void:
	var c := _clock()
	for tick in 10:
		assert_int(c.advance(_time_of(tick))).is_equal(1)
		assert_int(c.first_tick()).is_equal(tick)
	assert_int(c.local_tick()).is_equal(9)


func test_behind_runs_at_most_catch_up_ticks_per_call() -> void:
	var c := _clock()
	c.advance(_time_of(0))
	# 10 ticks behind (under the resync limit): CATCH_UP per call until level.
	assert_int(c.advance(_time_of(10))).is_equal(CATCH_UP)
	assert_bool(c.resynced()).is_false()
	assert_int(c.advance(_time_of(10))).is_equal(CATCH_UP)
	assert_int(c.advance(_time_of(10))).is_equal(CATCH_UP)
	assert_int(c.advance(_time_of(10))).is_equal(1)
	assert_int(c.local_tick()).is_equal(10)


func test_ahead_of_target_waits_zero_ticks() -> void:
	var c := _clock()
	c.advance(_time_of(5))
	c.advance(_time_of(5))
	var before: int = c.local_tick()
	assert_int(c.advance(_time_of(before))).is_equal(0)
	assert_int(c.local_tick()).is_equal(before)


func test_half_second_hitch_with_shipped_tuning_catches_up_without_a_jump() -> void:
	# Arrange: level with synced time at tick 59.
	var c := _clock()
	for tick in 60:
		c.advance(_time_of(tick))
	# Act: a 0.5 s hitch (30 ticks), then one frame per tick of synced time.
	var target: int = 60 + int(HITCH * 60.0)
	var frames: int = 0
	var next: int = 60
	var synced: int = target
	while frames < MAX_FRAMES:
		synced = target + frames
		var n: int = c.advance(_time_of(synced))
		# Assert: ticks run in order, never more than CATCH_UP per call, never a jump (behind <= CATCH_UP + RESYNC).
		assert_int(c.first_tick()).is_equal(next)
		assert_int(n).is_less_equal(CATCH_UP)
		assert_bool(c.resynced()).is_false()
		next += n
		frames += 1
		if c.local_tick() >= synced:
			break
	assert_int(frames).is_less(MAX_FRAMES)
	assert_int(c.local_tick()).is_equal(synced)
	assert_int(c.resync_count()).is_equal(0)


func test_hitch_beyond_catch_up_plus_resync_jumps_to_the_synced_target() -> void:
	# Arrange
	var c := _clock()
	for tick in 60:
		c.advance(_time_of(tick))
	# Act: a hitch two ticks longer than CATCH_UP + RESYNC.
	var target: int = 59 + CATCH_UP + RESYNC + 2
	var n: int = c.advance(_time_of(target))
	# Assert: catch-up first, then the jump; the tick clock is back on synced time.
	assert_int(n).is_equal(CATCH_UP)
	assert_bool(c.resynced()).is_true()
	assert_int(c.local_tick()).is_equal(target)
	assert_int(c.skipped_ticks()).is_equal(target - (59 + CATCH_UP))
	assert_int(c.resync_count()).is_equal(1)
	# The next tick is the synced one (hazards and timers at tick x SIM_DT follow synced time).
	assert_int(c.advance(_time_of(target + 1))).is_equal(1)
	assert_int(c.first_tick()).is_equal(target + 1)


func test_hitch_at_the_resync_limit_catches_up_without_jumping() -> void:
	var c := _clock()
	c.advance(_time_of(0))
	# Behind by exactly CATCH_UP + RESYNC: after catch-up RESYNC behind, which is not "more than" RESYNC.
	c.advance(_time_of(CATCH_UP + RESYNC))
	assert_bool(c.resynced()).is_false()
	assert_int(c.local_tick()).is_equal(CATCH_UP)


func test_backward_snap_holds_the_target_and_never_repeats_a_tick() -> void:
	var c := _clock()
	for tick in 120:
		c.advance(_time_of(tick))
	var high: int = c.local_tick()
	# Act: ClockSync snaps synced time back by 0.5 s.
	var back: float = _time_of(high) - HITCH
	var ran: int = 0
	for i in 30:
		ran += c.advance(back + RaceClock.tick_time(i))
	# Assert: no tick ran while synced time was below the held target, the target never fell.
	assert_int(ran).is_equal(0)
	assert_int(c.target_tick()).is_equal(high)
	assert_int(c.held_calls()).is_greater(0)
	# Once synced time passes the target again, ticks resume at high + 1.
	assert_int(c.advance(_time_of(high + 1))).is_equal(1)
	assert_int(c.first_tick()).is_equal(high + 1)


func test_from_config_reads_net_config() -> void:
	var cfg := NetConfig.new()
	cfg.catch_up_ticks_max = 2
	cfg.resync_ticks = 5
	var c := RaceClock.from_config(cfg)
	c.start(0)
	c.advance(_time_of(0))
	assert_int(c.advance(_time_of(4))).is_equal(2)
	c.advance(_time_of(20))
	assert_bool(c.resynced()).is_true()
