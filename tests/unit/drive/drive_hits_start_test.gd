extends GdUnitTestSuite
## Core-rebuild story 018: the native DriveState control gating (spin and stall), the spin hit, the hit slowdown profiles,
## the hit immunity timer and the race start level, against the core Cart and Bike forks and the core SurfaceSet, dt = 1/60.
##
## Story acceptance criteria -> GDD source -> tests:
##   Hit (Driving and Drift AC-14, GDD 3.1.1, 3.1.8, 4.9, E-7, E-8)
##       test_hit_during_a_tier_3_drift_pays_nothing_and_zeroes_the_boost,
##       test_no_control_for_1_1_s_cart_and_1_25_s_bike_then_control_returns,
##       test_a_second_hit_during_the_spin_returns_false_and_keeps_the_timer, test_brake_reads_0_while_spinning,
##       test_spin_drag_applies_on_top_of_coast, test_hit_while_not_drifting_sends_no_drift_event,
##       test_a_hit_after_the_spin_ends_spins_again
##   Slowdown profile (AC-15, GDD 3.1.8, 4.10, E-25, E-26)
##       test_cart_profile_2_from_26_never_below_7_235_and_ends_after_0_6_s, test_the_heavy_slowdown_stops_at_its_floor,
##       test_an_out_of_range_profile_is_ignored,
##       test_a_slowdown_below_its_floor_changes_nothing, test_the_slowdown_timer_does_not_run_in_the_air
##   Start (AC-16, GDD 3.1.1, 3.1.9, E-24, E-30)
##       test_start_level_3_gives_boost_2_0, test_start_boost_merges_by_max,
##       test_stall_ignores_the_throttle_for_1_0_s_and_steer_still_works, test_brake_works_during_a_stall,
##       test_start_level_4_0_and_negative_grant_nothing
## Plus: the hit immunity timer (GDD 3.1.8), reset clears the new state, dt = 0 leaves the timers (E-1), and the unbuilt
## refusal of each new bound method.
## Story 018 review revisions (2026-12-04): the hit's drift end published by the next step (LP1), a zero-duration profile
## (LP2), and the QL gaps: hit while boosting and not drifting, profiles 0 and 1, the floor held, start levels 1 and 2, hit
## during immunity, a slowdown replacing a running one, a slowdown taking a drift below the end speed (E-6), a stall
## applied while spinning.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## "+/- 1 tick" of the GDD, plus float accumulation.
const TICK_TOLERANCE: float = DT + 1e-6
## Float slack for values read back from the native object (float32 data widened to double, then rounded in sums).
const VALUE_SLACK: float = 1e-5
## Float slack for a value this suite and the native step compute the same way.
const EXACT_SLACK: float = 1e-9
## A drifting speed, m/s: above drift_min_speed (12.0) and below both vehicles' max_speed.
const DRIFT_SPEED: float = 20.0
## A running boost (any value above 0 works): the hit must zero it.
const RUNNING_BOOST: float = 0.5
## AC-14: the spin times of the forks (GDD 3.2 table), s.
const CART_SPIN_TIME: float = 1.1
const BIKE_SPIN_TIME: float = 1.25
## AC-15: Cart max_speed, the heavy profile's floor (GDD 4.10: 0.2782608695652174 x 26.0) and its duration.
const CART_MAX_SPEED: float = 26.0
const AC15_FLOOR: float = 7.235
const AC15_FLOOR_TOLERANCE: float = 0.001
const AC15_DURATION: float = 0.6
const HEAVY_PROFILE: int = 2
## AC-16: the level-3 start boost and the stall time (GDD 3.2 table), s.
const LEVEL_3: int = 3
const LEVEL_3_BOOST: float = 2.0
const LEVEL_1: int = 1
const LEVEL_2: int = 2
const STALL_TIME: float = 1.0
## AC-16: start levels outside start_boost_times (4 entries), and level 0 (no boost).
const OUT_OF_RANGE_LEVELS: Array[int] = [4, -1]
## E-25: profile indices outside the three profiles.
const OUT_OF_RANGE_PROFILES: Array[int] = [3, -1]
## A steer value inside (-1, 1), away from 0 and from the drift start test: the stall must pass it through unchanged.
const STALL_STEER: float = 0.5
## Above the heavy floor by this much, m/s: less than one heavy slowdown step minus one push (0.565 - 0.233).
const FLOOR_MARGIN: float = 0.1
## A speed below the heavy floor (7.235), for E-26.
const BELOW_FLOOR_SPEED: float = 5.0
## A mid speed where steering yaw is not 0 (above full_steer_speed 6.0).
const STEER_SPEED: float = 10.0
## GDD 3.1.8: hit immunity of both forks, s.
const IMMUNITY_TIME: float = 0.6
## Review revisions: profile indices, start level boosts (GDD 3.2 table), the light / medium Cart profile duration and the
## Bike medium duration, s.
const LIGHT_PROFILE: int = 0
const MEDIUM_PROFILE: int = 1
const LEVEL_1_BOOST: float = 1.4
const LEVEL_2_BOOST: float = 1.7
const CART_LIGHT_MEDIUM_DURATION: float = 0.3
const BIKE_MEDIUM_DURATION: float = 0.45
## QL gap b: one Cart step from 26 m/s, throttle held, under the light / medium profile (26 - frac x 26 / 60), and the
## profile time left (0.3 - 1/60). Reviewer numbers, rounded to 5 decimals.
const CART_LIGHT_ONE_STEP: float = 25.71739
const CART_MEDIUM_ONE_STEP: float = 25.58551
const ONE_STEP_LEFT: float = 0.28333
const ROUNDED_SLACK: float = 1e-5
## QL gap a: one Cart spin step from 26 m/s: (26 - 5/60) x exp(-2.5/60) = 25.91667 x 0.95919 = 24.85898 (GDD 4.2 order:
## coast, then spin drag). Rounded to 3 decimals.
const CART_SPIN_ONE_STEP: float = 24.859
const SPIN_STEP_SLACK: float = 0.001
## QL gap f: steps of the heavy profile before the light one replaces it.
const REPLACE_AFTER_STEPS: int = 10
## QL gap g: steps into a spin before the stall is applied (0.5 s, inside the 1.1 s Cart spin).
const STALL_AFTER_SPIN_STEPS: int = 30
## Steps a timed run may take before the test gives up.
const MAX_TICKS: int = 400
## A few steps into a spin (any count well inside 1.1 s works).
const FEW_STEPS: int = 5
## The text the engine reports for a refused call on an unbuilt object, per return type.
const UNBUILT: String = "Condition \"!built\" is true."
const UNBUILT_FLOAT: String = "Condition \"!built\" is true. Returning: 0.0"
const UNBUILT_BOOL: String = "Condition \"!built\" is true. Returning: false"
const UNBUILT_INT: String = "Condition \"!built\" is true. Returning: 0"
const UNBUILT_MINUS_ONE: String = "Condition \"!built\" is true. Returning: -1"

var _states: Array[DriveState] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after() -> void:
	for state in _states:
		state.dispose()
	_states.clear()


# --- helpers --------------------------------------------------------------------------------------------------------

func _make(path: String) -> DriveState:
	var state: DriveState = DriveState.create(Fixtures.packed(path))
	assert_object(state).is_not_null()
	_states.append(state)
	return state


## One driver row with the drift button held or released.
func _row(steer: float, throttle: float, brake: float, held: bool = false) -> PackedFloat32Array:
	var row: PackedFloat32Array = Fixtures.row(steer, throttle, brake)
	row[RaceLayout.DRIVER_DRIFT] = 1.0 if held else 0.0
	return row


## One drive step on road from the snapshot speed [param speed].
func _step(state: DriveState, speed: float, row: PackedFloat32Array, grounded: bool = true, dt: float = DT) -> void:
	state.set_snapshot(speed, grounded, Vector3.UP)
	state.drive(row, Fixtures.ROAD_ID, dt)


## Starts a drift (steer fully in, left) on road and holds it until it reaches [param tier].
func _drift_to_tier(path: String, tier: int) -> DriveState:
	var state: DriveState = _make(path)
	_step(state, DRIFT_SPEED, _row(1.0, 0.0, 0.0, true))
	for _i in MAX_TICKS:
		if state.get_drift_tier() >= tier:
			break
		_step(state, DRIFT_SPEED, _row(1.0, 0.0, 0.0, true))
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drift_tier()).is_equal(tier)
	return state


## Steps [param state] with [param row], feeding the target speed back as the next snapshot speed, while [param held]
## returns true for the state; returns the number of steps it held (MAX_TICKS + 1 when it never stopped).
func _count_steps(state: DriveState, speed: float, row: PackedFloat32Array, held: Callable) -> int:
	var v: float = speed
	for i in MAX_TICKS:
		_step(state, v, row)
		v = state.get_target_speed()
		if not held.call(state):
			return i
	return MAX_TICKS + 1


## The profile floor as the native stage computes it: VehicleStats.pack_native() packs the profile and max_speed as float32,
## so the native floor is the product of the two float32 values widened to double, not the double .tres values.
func _native_floor(stats: VehicleStats, profile: HitSlowdownProfile) -> float:
	var packed: PackedFloat32Array = PackedFloat32Array([profile.min_speed_frac, stats.max_speed])
	return packed[0] * packed[1]


# --- AC-14: hit -----------------------------------------------------------------------------------------------------

func test_hit_during_a_tier_3_drift_pays_nothing_and_zeroes_the_boost() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange: a tier-3 drift and a running boost.
		var state: DriveState = _drift_to_tier(path, 3)
		state.grant_boost(RUNNING_BOOST)
		# Act
		var spun: bool = state.hit()
		# Assert: drift_ended(0, 0.0), no pay, boost 0, the spin timer at the vehicle's spin_time (E-7).
		assert_bool(spun).is_true()
		assert_bool(state.is_drifting()).is_false()
		assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
		assert_int(state.get_drift_ended_tier()).is_equal(0)
		assert_float(state.get_drift_ended_boost()).is_equal(0.0)
		assert_float(state.get_boost_time()).is_equal(0.0)
		var expected: float = CART_SPIN_TIME if path == KartDataLoader.CART_PATH else BIKE_SPIN_TIME
		assert_float(state.get_spin_time()).is_equal_approx(expected, VALUE_SLACK)
		# The next step, the drift button still held: no boost, no drift.
		_step(state, DRIFT_SPEED, _row(1.0, 1.0, 0.0, true))
		assert_float(state.get_boost_time()).is_equal(0.0)
		assert_bool(state.is_drifting()).is_false()


func test_no_control_for_1_1_s_cart_and_1_25_s_bike_then_control_returns() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange: a tier-3 drift, then the hit.
		var state: DriveState = _drift_to_tier(path, 3)
		assert_bool(state.hit()).is_true()
		var row: PackedFloat32Array = _row(1.0, 1.0, 0.0, true)
		# Act: full steer and throttle held; count the steps whose intent reads steer 0 and throttle 0.
		var steps: int = _count_steps(state, DRIFT_SPEED, row, func(s: DriveState) -> bool: return s.get_steer() == 0.0 and s.get_throttle() == 0.0)
		# Assert: AC-14, +/- 1 tick; then the next step reads the input again.
		var expected: float = CART_SPIN_TIME if path == KartDataLoader.CART_PATH else BIKE_SPIN_TIME
		assert_float(steps * DT).override_failure_message("%s: no control for %d steps" % [path, steps]).is_equal_approx(expected, TICK_TOLERANCE)
		assert_float(state.get_steer()).is_equal(1.0)
		assert_float(state.get_throttle()).is_equal(1.0)
		assert_float(state.get_spin_time()).is_equal(0.0)


func test_a_second_hit_during_the_spin_returns_false_and_keeps_the_timer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	for _i in FEW_STEPS:
		_step(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0))
	var left: float = state.get_spin_time()
	assert_float(left).is_less(CART_SPIN_TIME)
	state.grant_boost(RUNNING_BOOST)
	# Act
	var spun: bool = state.hit()
	# Assert: E-8, ignored: the timer is not restarted and nothing else changes.
	assert_bool(spun).is_false()
	assert_float(state.get_spin_time()).is_equal(left)
	assert_float(state.get_boost_time()).is_equal(RUNNING_BOOST)


func test_a_hit_after_the_spin_ends_spins_again() -> void:
	# Arrange: a spin run to its end.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	_count_steps(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0), func(s: DriveState) -> bool: return s.get_spin_time() > 0.0)
	assert_float(state.get_spin_time()).is_equal(0.0)
	# Act / Assert
	assert_bool(state.hit()).is_true()
	assert_float(state.get_spin_time()).is_equal_approx(CART_SPIN_TIME, VALUE_SLACK)


func test_brake_reads_0_while_spinning() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	# Act: brake held.
	_step(state, DRIFT_SPEED, _row(-1.0, 0.0, 1.0))
	# Assert: GDD 3.1.1, no control: the intent's signed throttle (throttle - brake) and steer read 0.
	assert_float(state.get_throttle()).is_equal(0.0)
	assert_float(state.get_steer()).is_equal(0.0)
	assert_float(state.get_yaw_rate()).is_equal(0.0)


func test_spin_drag_applies_on_top_of_coast() -> void:
	# Arrange: Cart at max_speed, spinning.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	# Act: throttle held (read as 0).
	_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
	# Assert: GDD 4.2 / 4.9: coast (no throttle, no brake, no boost), then spin drag.
	var expected: float = (CART_MAX_SPEED - stats.coast_drag * DT) * exp(-stats.spin_drag * DT)
	assert_float(state.get_target_speed()).is_equal_approx(expected, VALUE_SLACK)


func test_hit_while_not_drifting_sends_no_drift_event() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	_step(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0))
	# Act
	assert_bool(state.hit()).is_true()
	# Assert
	assert_int(state.get_drive_events()).is_equal(0)
	assert_float(state.get_spin_time()).is_equal_approx(BIKE_SPIN_TIME, VALUE_SLACK)


# --- AC-15: slowdown profile ----------------------------------------------------------------------------------------

func test_cart_profile_2_from_26_never_below_7_235_and_ends_after_0_6_s() -> void:
	# Arrange: Cart at 26 m/s, full throttle held, the heavy profile.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var profile: HitSlowdownProfile = stats.hit_slowdown_profiles[HEAVY_PROFILE]
	var floor_speed: float = _native_floor(stats, profile)
	assert_float(floor_speed).is_equal_approx(AC15_FLOOR, AC15_FLOOR_TOLERANCE)
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	assert_int(state.get_slowdown_profile()).is_equal(HEAVY_PROFILE)
	var row: PackedFloat32Array = _row(STALL_STEER, 1.0, 0.0)
	# Act: run while the profile runs; each step must match GDD 4.2 (push to the cap, then the slowdown to its floor).
	var v: float = CART_MAX_SPEED
	var lowest: float = v
	var steps: int = 0
	for i in MAX_TICKS:
		var expected: float = maxf(minf(v + stats.accel * DT, stats.max_speed) - profile.decel_frac * stats.max_speed * DT, floor_speed)
		_step(state, v, row)
		v = state.get_target_speed()
		assert_float(v).override_failure_message("step %d: %.6f, expected %.6f" % [i, v, expected]).is_equal_approx(expected, VALUE_SLACK)
		lowest = minf(lowest, v)
		assert_float(state.get_steer()).is_equal(STALL_STEER)
		steps = i + 1
		if state.get_slowdown_time() <= 0.0:
			break
	# Assert: never below the floor; slowed well below max_speed; the profile ends after 0.6 s +/- 1 tick (AC-15).
	assert_float(lowest).is_greater_equal(floor_speed - EXACT_SLACK)
	assert_float(lowest).is_greater_equal(AC15_FLOOR - AC15_FLOOR_TOLERANCE)
	assert_float(steps * DT).is_equal_approx(AC15_DURATION, TICK_TOLERANCE)
	assert_int(state.get_slowdown_profile()).is_equal(-1)
	# The step after the end: only the throttle push acts.
	_step(state, v, row)
	assert_float(state.get_target_speed()).is_equal_approx(v + stats.accel * DT, VALUE_SLACK)


func test_the_heavy_slowdown_stops_at_its_floor() -> void:
	# Arrange: just above the Cart heavy floor, full throttle: push + accel x dt, then the slowdown drops more than that.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var profile: HitSlowdownProfile = stats.hit_slowdown_profiles[HEAVY_PROFILE]
	var floor_speed: float = _native_floor(stats, profile)
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	# Act: FLOOR_MARGIN above the floor; the slowdown step (33.9 x dt = 0.565) exceeds margin + push (0.1 + 0.233).
	_step(state, floor_speed + FLOOR_MARGIN, _row(0.0, 1.0, 0.0))
	# Assert: GDD 4.10, clamped at the floor exactly, not below it.
	assert_float(state.get_target_speed()).is_equal_approx(floor_speed, VALUE_SLACK)
	assert_float(state.get_target_speed()).is_greater_equal(floor_speed - EXACT_SLACK)


func test_an_out_of_range_profile_is_ignored() -> void:
	for index in OUT_OF_RANGE_PROFILES:
		# Arrange: a slowed state and a twin.
		var state: DriveState = _make(KartDataLoader.CART_PATH)
		var twin: DriveState = _make(KartDataLoader.CART_PATH)
		# Act
		state.apply_hit_slowdown(index)
		_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
		_step(twin, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
		# Assert: E-25, no profile, no timer, the same speed as the twin.
		assert_int(state.get_slowdown_profile()).is_equal(-1)
		assert_float(state.get_slowdown_time()).is_equal(0.0)
		assert_float(state.get_target_speed()).is_equal(twin.get_target_speed())


func test_a_slowdown_below_its_floor_changes_nothing() -> void:
	# Arrange: below the heavy floor, coasting, and a twin with no slowdown.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var twin: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	# Act
	_step(state, BELOW_FLOOR_SPEED, _row(0.0, 0.0, 0.0))
	_step(twin, BELOW_FLOOR_SPEED, _row(0.0, 0.0, 0.0))
	# Assert: E-26, the same speed; the profile timer still runs.
	assert_float(state.get_target_speed()).is_equal(twin.get_target_speed())
	assert_float(state.get_slowdown_time()).is_less(AC15_DURATION)


func test_the_slowdown_timer_does_not_run_in_the_air() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	var duration: float = state.get_slowdown_time()
	# Act: airborne.
	_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0), false)
	# Assert: frozen `_update_speed` runs grounded only: speed kept, timer kept.
	assert_float(state.get_target_speed()).is_equal(CART_MAX_SPEED)
	assert_float(state.get_slowdown_time()).is_equal(duration)


# --- AC-16: start ---------------------------------------------------------------------------------------------------

func test_start_level_3_gives_boost_2_0() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange
		var state: DriveState = _make(path)
		# Act
		state.apply_start(LEVEL_3, false)
		# Assert
		assert_float(state.get_boost_time()).is_equal(LEVEL_3_BOOST)
		assert_int(state.get_start_boost_level()).is_equal(LEVEL_3)
		assert_float(state.get_stall_time()).is_equal(0.0)


func test_start_boost_merges_by_max() -> void:
	# Arrange: a running boost longer than the level-1 start boost (1.4).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LEVEL_3_BOOST)
	# Act
	state.apply_start(LEVEL_1, false)
	# Assert: GDD 3.1.6, max not sum.
	assert_float(state.get_boost_time()).is_equal(LEVEL_3_BOOST)
	assert_int(state.get_start_boost_level()).is_equal(LEVEL_1)


func test_stall_ignores_the_throttle_for_1_0_s_and_steer_still_works() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange
		var state: DriveState = _make(path)
		state.apply_start(0, true)
		assert_float(state.get_stall_time()).is_equal(STALL_TIME)
		assert_float(state.get_boost_time()).is_equal(0.0)
		var row: PackedFloat32Array = _row(STALL_STEER, 1.0, 0.0)
		# Act: count the steps whose throttle reads 0 while the steer and its yaw still pass.
		var held: Callable = func(s: DriveState) -> bool:
			return s.get_throttle() == 0.0 and s.get_steer() == STALL_STEER and s.get_yaw_rate() != 0.0
		var steps: int = _count_steps(state, STEER_SPEED, row, held)
		# Assert: AC-16, 1.0 s +/- 1 tick; the step after reads the throttle, steer still passes.
		assert_float(steps * DT).override_failure_message("%s: stalled for %d steps" % [path, steps]).is_equal_approx(STALL_TIME, TICK_TOLERANCE)
		assert_float(state.get_throttle()).is_equal(1.0)
		assert_float(state.get_steer()).is_equal(STALL_STEER)


func test_brake_works_during_a_stall() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_start(0, true)
	# Act: throttle and brake both held.
	_step(state, STEER_SPEED, _row(0.0, 1.0, 1.0))
	# Assert: E-30: the intent's signed throttle is -brake (the throttle reads 0).
	assert_float(state.get_throttle()).is_equal(-1.0)


func test_start_level_4_0_and_negative_grant_nothing() -> void:
	# Arrange: a level-2 start recorded first.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_start(LEVEL_2, false)
	var boost: float = state.get_boost_time()
	# Act / Assert: E-24, out of range: no boost, the recorded level unchanged.
	for level in OUT_OF_RANGE_LEVELS:
		state.apply_start(level, false)
		assert_float(state.get_boost_time()).is_equal(boost)
		assert_int(state.get_start_boost_level()).is_equal(LEVEL_2)
	# Level 0 is in range: recorded, no boost.
	var fresh: DriveState = _make(KartDataLoader.CART_PATH)
	fresh.apply_start(0, false)
	assert_float(fresh.get_boost_time()).is_equal(0.0)
	assert_int(fresh.get_start_boost_level()).is_equal(0)
	assert_float(fresh.get_stall_time()).is_equal(0.0)


func test_an_out_of_range_level_still_applies_a_stall() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act: the stall is independent of the level (frozen `apply_start`).
	state.apply_start(OUT_OF_RANGE_LEVELS[0], true)
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_float(state.get_stall_time()).is_equal(STALL_TIME)


# --- immunity, reset, dt = 0 ----------------------------------------------------------------------------------------

func test_hit_immunity_runs_its_time_and_hit_does_not_start_it() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	assert_bool(state.is_hit_immune()).is_false()
	# Act
	state.start_hit_immunity()
	assert_float(state.get_hit_immunity_time()).is_equal_approx(IMMUNITY_TIME, VALUE_SLACK)
	var steps: int = _count_steps(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0), func(s: DriveState) -> bool: return s.is_hit_immune())
	# Assert: GDD 3.1.8, Driving counts it down; it reads 0 after 0.6 s +/- 1 tick (the step that ends it counts).
	assert_float((steps + 1) * DT).is_equal_approx(IMMUNITY_TIME, TICK_TOLERANCE)
	assert_float(state.get_hit_immunity_time()).is_equal(0.0)


func test_reset_clears_spin_stall_slowdown_immunity_and_start_level() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	assert_bool(state.hit()).is_true()
	state.apply_start(LEVEL_3, true)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	state.start_hit_immunity()
	# Act
	state.reset()
	# Assert
	assert_float(state.get_spin_time()).is_equal(0.0)
	assert_float(state.get_stall_time()).is_equal(0.0)
	assert_float(state.get_slowdown_time()).is_equal(0.0)
	assert_int(state.get_slowdown_profile()).is_equal(-1)
	assert_float(state.get_hit_immunity_time()).is_equal(0.0)
	assert_int(state.get_start_boost_level()).is_equal(0)
	assert_float(state.get_boost_time()).is_equal(0.0)
	_step(state, STEER_SPEED, _row(STALL_STEER, 1.0, 0.0))
	assert_float(state.get_throttle()).is_equal(1.0)
	assert_float(state.get_steer()).is_equal(STALL_STEER)


func test_dt_0_leaves_every_hit_and_start_timer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	state.apply_start(0, true)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	state.start_hit_immunity()
	var spin: float = state.get_spin_time()
	var stall: float = state.get_stall_time()
	var slow: float = state.get_slowdown_time()
	var immunity: float = state.get_hit_immunity_time()
	# Act: E-1.
	_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0), true, 0.0)
	# Assert
	assert_float(state.get_spin_time()).is_equal(spin)
	assert_float(state.get_stall_time()).is_equal(stall)
	assert_float(state.get_slowdown_time()).is_equal(slow)
	assert_float(state.get_hit_immunity_time()).is_equal(immunity)
	assert_float(state.get_target_speed()).is_equal(CART_MAX_SPEED)


func test_unbuilt_state_refuses_every_hit_and_start_method() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	var void_calls: Array[Callable] = [
		func() -> void: state.apply_hit_slowdown(0),
		func() -> void: state.apply_start(LEVEL_3, true),
		func() -> void: state.start_hit_immunity(),
	]
	var getters: Array[Array] = [
		[func() -> void: state.hit(), UNBUILT_BOOL],
		[func() -> void: state.get_spin_time(), UNBUILT_FLOAT],
		[func() -> void: state.get_stall_time(), UNBUILT_FLOAT],
		[func() -> void: state.get_slowdown_time(), UNBUILT_FLOAT],
		[func() -> void: state.get_slowdown_profile(), UNBUILT_MINUS_ONE],
		[func() -> void: state.get_hit_immunity_time(), UNBUILT_FLOAT],
		[func() -> void: state.is_hit_immune(), UNBUILT_BOOL],
		[func() -> void: state.get_start_boost_level(), UNBUILT_INT],
	]
	# Act / Assert
	for call in void_calls:
		await assert_error(call).is_push_error(UNBUILT)
	for getter in getters:
		await assert_error(getter[0]).is_push_error(getter[1])


# --- story 018 review revisions --------------------------------------------------------------------------------------

func test_a_hits_drift_end_is_reported_by_the_next_step_then_cleared() -> void:
	# Arrange: a tier-3 drift, then the hit outside a step.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 3)
	assert_bool(state.hit()).is_true()
	# Act: one step.
	_step(state, DRIFT_SPEED, _row(1.0, 1.0, 0.0, true))
	# Assert (LP1): that step still reports drift_ended(0, 0.0).
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
	assert_int(state.get_drift_ended_tier()).is_equal(0)
	assert_float(state.get_drift_ended_boost()).is_equal(0.0)
	# The step after: cleared.
	_step(state, DRIFT_SPEED, _row(1.0, 1.0, 0.0, true))
	assert_int(state.get_drive_events()).is_equal(0)


func test_a_reset_drops_a_pending_hit_event() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1)
	assert_bool(state.hit()).is_true()
	# Act
	state.reset()
	_step(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0))
	# Assert
	assert_int(state.get_drive_events()).is_equal(0)


func test_a_zero_duration_profile_leaves_no_running_profile() -> void:
	# Arrange: an in-code fixture vehicle whose light profile lasts 0 s (row 0, column 0 of the packed profiles).
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	var rows: PackedFloat32Array = packed["vehicle"]["hit_slowdown_profiles"]
	rows[0] = 0.0
	packed["vehicle"]["hit_slowdown_profiles"] = rows
	var state: DriveState = DriveState.create(packed)
	assert_object(state).is_not_null()
	_states.append(state)
	var twin: DriveState = _make(KartDataLoader.CART_PATH)
	# Act / Assert (LP2): no running profile.
	state.apply_hit_slowdown(LIGHT_PROFILE)
	assert_int(state.get_slowdown_profile()).is_equal(-1)
	assert_float(state.get_slowdown_time()).is_equal(0.0)
	# It stops a running profile (frozen: the timer is set to 0), and the step is the twin's.
	state.apply_hit_slowdown(HEAVY_PROFILE)
	state.apply_hit_slowdown(LIGHT_PROFILE)
	assert_int(state.get_slowdown_profile()).is_equal(-1)
	_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
	_step(twin, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
	assert_float(state.get_target_speed()).is_equal(twin.get_target_speed())


func test_hit_while_boosting_and_not_drifting_zeroes_the_boost() -> void:
	# Arrange: a level-3 start boost, not drifting.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_start(LEVEL_3, false)
	assert_float(state.get_boost_time()).is_equal(LEVEL_3_BOOST)
	# Act
	assert_bool(state.hit()).is_true()
	# Assert: boost 0, no drive event, spinning.
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(state.get_drive_events()).is_equal(0)
	assert_float(state.get_spin_time()).is_equal_approx(CART_SPIN_TIME, VALUE_SLACK)
	# One step at 26, throttle held (read as 0): coast, then spin drag (GDD 4.2 order), no boost push.
	_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
	var expected: float = (CART_MAX_SPEED - stats.coast_drag * DT) * exp(-stats.spin_drag * DT)
	assert_float(state.get_target_speed()).is_equal_approx(expected, VALUE_SLACK)
	assert_float(state.get_target_speed()).is_equal_approx(CART_SPIN_ONE_STEP, SPIN_STEP_SLACK)
	assert_int(state.get_drive_events()).is_equal(0)


func test_cart_profiles_0_and_1_one_step_from_26_and_run_0_3_s() -> void:
	var one_step: Array[float] = [CART_LIGHT_ONE_STEP, CART_MEDIUM_ONE_STEP]
	for index in [LIGHT_PROFILE, MEDIUM_PROFILE]:
		# Arrange
		var state: DriveState = _make(KartDataLoader.CART_PATH)
		state.apply_hit_slowdown(index)
		# Act: one step at 26, throttle held (at the cap the push adds nothing).
		_step(state, CART_MAX_SPEED, _row(0.0, 1.0, 0.0))
		# Assert
		assert_float(state.get_target_speed()).is_equal_approx(one_step[index], ROUNDED_SLACK)
		assert_float(state.get_slowdown_time()).is_equal_approx(ONE_STEP_LEFT, ROUNDED_SLACK)
		assert_int(state.get_slowdown_profile()).is_equal(index)
		# Runs to its end at 0.3 s +/- 1 tick (the first step counts).
		var steps: int = _count_steps(state, state.get_target_speed(), _row(0.0, 1.0, 0.0), func(s: DriveState) -> bool: return s.get_slowdown_time() > 0.0)
		assert_float((steps + 2) * DT).override_failure_message("profile %d: %d steps" % [index, steps + 2]).is_equal_approx(CART_LIGHT_MEDIUM_DURATION, TICK_TOLERANCE)
		assert_int(state.get_slowdown_profile()).is_equal(-1)


func test_bike_profile_1_ends_after_0_45_s() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	state.apply_hit_slowdown(MEDIUM_PROFILE)
	# Act
	var steps: int = _count_steps(state, DRIFT_SPEED, _row(0.0, 1.0, 0.0), func(s: DriveState) -> bool: return s.get_slowdown_time() > 0.0)
	# Assert: the step that ends it counts.
	assert_float((steps + 1) * DT).is_equal_approx(BIKE_MEDIUM_DURATION, TICK_TOLERANCE)
	assert_int(state.get_slowdown_profile()).is_equal(-1)


func test_the_heavy_floor_is_held_every_tick_until_the_profile_ends() -> void:
	# Arrange: Cart, heavy, from the floor + 0.1, throttle held.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var floor_speed: float = _native_floor(stats, stats.hit_slowdown_profiles[HEAVY_PROFILE])
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	var row: PackedFloat32Array = _row(0.0, 1.0, 0.0)
	var v: float = floor_speed + FLOOR_MARGIN
	var steps: int = 0
	# Act / Assert: every tick at the floor while the profile runs.
	for i in MAX_TICKS:
		_step(state, v, row)
		v = state.get_target_speed()
		assert_float(v).override_failure_message("step %d: %.6f" % [i, v]).is_equal_approx(floor_speed, VALUE_SLACK)
		steps = i + 1
		if state.get_slowdown_time() <= 0.0:
			break
	assert_float(steps * DT).is_equal_approx(AC15_DURATION, TICK_TOLERANCE)
	assert_int(state.get_slowdown_profile()).is_equal(-1)
	# The next tick: the push alone (floor + accel x dt).
	_step(state, v, row)
	assert_float(state.get_target_speed()).is_equal_approx(floor_speed + stats.accel * DT, VALUE_SLACK)


func test_start_levels_1_and_2_give_1_4_and_1_7() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		var boosts: Array[float] = [0.0, LEVEL_1_BOOST, LEVEL_2_BOOST]
		for level in [LEVEL_1, LEVEL_2]:
			# Arrange
			var state: DriveState = _make(path)
			# Act
			state.apply_start(level, false)
			# Assert
			assert_float(state.get_boost_time()).override_failure_message("%s level %d" % [path, level]).is_equal_approx(boosts[level], VALUE_SLACK)
			assert_int(state.get_start_boost_level()).is_equal(level)


func test_hit_during_hit_immunity_still_spins() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.start_hit_immunity()
	# Act
	var spun: bool = state.hit()
	# Assert: Driving keeps the timer but does not check it (GDD 3.1.8).
	assert_bool(spun).is_true()
	assert_float(state.get_spin_time()).is_equal_approx(CART_SPIN_TIME, VALUE_SLACK)
	assert_float(state.get_hit_immunity_time()).is_equal_approx(IMMUNITY_TIME, VALUE_SLACK)


func test_a_new_slowdown_replaces_a_running_one() -> void:
	# Arrange: heavy, run 10 steps.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	var v: float = CART_MAX_SPEED
	for _i in REPLACE_AFTER_STEPS:
		_step(state, v, _row(0.0, 1.0, 0.0))
		v = state.get_target_speed()
	assert_float(state.get_slowdown_time()).is_less(AC15_DURATION)
	# Act
	state.apply_hit_slowdown(LIGHT_PROFILE)
	# Assert: frozen behaviour, the light profile from its start.
	assert_int(state.get_slowdown_profile()).is_equal(LIGHT_PROFILE)
	assert_float(state.get_slowdown_time()).is_equal_approx(CART_LIGHT_MEDIUM_DURATION, VALUE_SLACK)


func test_a_slowdown_below_the_end_speed_ends_the_drift_with_pay() -> void:
	# Arrange: a Cart tier-1 drift, then the heavy profile (floor 7.235, below the 8.4 end speed).
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1)
	state.apply_hit_slowdown(HEAVY_PROFILE)
	var row: PackedFloat32Array = _row(1.0, 0.0, 0.0, true)
	var v: float = DRIFT_SPEED
	var tier: int = 0
	var snapshot_speed: float = v
	# Act: the button held, the speed fed back, until the drift ends.
	for _i in MAX_TICKS:
		tier = state.get_drift_tier()
		snapshot_speed = v
		_step(state, v, row)
		if not state.is_drifting():
			break
		v = state.get_target_speed()
	# Assert: E-6, the end speed test (snapshot below 8.4) pays the tier reached; the profile was still running.
	assert_bool(state.is_drifting()).is_false()
	assert_float(snapshot_speed).is_less(stats.drift_min_speed * stats.drift_end_speed_frac)
	assert_int(tier).is_greater(0)
	assert_int(state.get_drive_events() & DriveState.DRIVE_EV_DRIFT_ENDED).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
	assert_int(state.get_drift_ended_tier()).is_equal(tier)
	assert_float(state.get_drift_ended_boost()).is_equal_approx(stats.drift_boost_times[tier], VALUE_SLACK)
	assert_float(state.get_slowdown_time()).is_greater(0.0)


func test_a_stall_applied_while_spinning_outlasts_the_spin() -> void:
	# Arrange: a Cart spin, 0.5 s in, then a stall (1.0 s, so it ends 0.4 s after the spin).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	assert_bool(state.hit()).is_true()
	var row: PackedFloat32Array = _row(STALL_STEER, 1.0, 0.0)
	for _i in STALL_AFTER_SPIN_STEPS:
		_step(state, STEER_SPEED, row)
		assert_float(state.get_steer()).is_equal(0.0)
	state.apply_start(0, true)
	# Act: count the steps with no control, then the steps with steer but no throttle.
	var no_control: int = 0
	var stalled: int = 0
	for _i in MAX_TICKS:
		_step(state, STEER_SPEED, row)
		if state.get_steer() == 0.0 and state.get_throttle() == 0.0:
			assert_int(stalled).is_equal(0)
			no_control += 1
		elif state.get_steer() == STALL_STEER and state.get_throttle() == 0.0:
			stalled += 1
		else:
			break
	# Assert: both timers ran: control back after the 1.1 s spin, the throttle after the 1.0 s stall, each +/- 1 tick.
	assert_float((STALL_AFTER_SPIN_STEPS + no_control) * DT).is_equal_approx(CART_SPIN_TIME, TICK_TOLERANCE)
	assert_float((no_control + stalled) * DT).is_equal_approx(STALL_TIME, TICK_TOLERANCE)
	assert_int(stalled).is_greater(0)
	assert_float(state.get_throttle()).is_equal(1.0)
	assert_float(state.get_steer()).is_equal(STALL_STEER)
