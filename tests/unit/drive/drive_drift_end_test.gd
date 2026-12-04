extends GdUnitTestSuite
## Core-rebuild story 017: the native DriveState drift end conditions, the air yaw and air drift, and the boost max-merge,
## against the core Cart and Bike forks and the core SurfaceSet, dt = 1/60.
##
## Story acceptance criteria -> GDD source -> tests:
##   Speed end (Driving and Drift AC-10, GDD 3.1.5 end 2, 4.6, E-6)
##       test_tier_2_drift_at_8_39_ends_and_pays_1_1, test_drift_just_above_the_end_speed_continues,
##       test_drift_at_exactly_the_end_speed_continues, test_end_speed_in_the_air_ends_and_pays
##   Surface end (AC-11, GDD 3.1.5 end 1, E-9, E-10)
##       test_drift_onto_mud_ends_with_no_boost_and_surface_drift_ends_1, test_a_second_surface_end_counts_2_and_reset_keeps_it,
##       test_surface_end_leaves_a_running_boost_unchanged, test_drift_held_into_a_jump_ends_on_the_first_grounded_step_on_mud
##   Air drift (AC-12, GDD 3.1.5, 4.8)
##       test_air_drift_keeps_charging_and_outputs_the_air_yaw_not_the_drift_yaw, test_landing_resumes_the_drift_yaw,
##       test_air_yaw_from_rest_reaches_air_yaw_max_in_0_5_s_cart_and_0_472_s_bike
##   Max-merge (AC-13, GDD 3.1.6, 4.7, E-19)
##       test_running_1_2_then_tier_3_release_gives_1_6_not_2_8, test_running_2_0_then_tier_3_release_keeps_2_0,
##       test_speed_end_merges_by_max
## Plus: dt = 0 in the air leaves the air yaw (E-1), a reset clears the air yaw, and the unbuilt refusal of the new bound methods.
## Coverage gaps (owner-approved follow-up, 2026-12-03): test_release_onto_mud_on_one_step_ends_with_no_pay,
## test_speed_8_39_onto_mud_on_one_step_ends_with_no_pay (the surface end runs first), test_steering_takeoff_seeds_the_air_yaw_from_the_ground_yaw,
## test_every_no_drift_surface_ends_a_drift_with_no_pay (grass, sand, mud, rubble, E-9), test_speed_end_at_tier_0_pays_nothing,
## test_bike_air_drift_outputs_the_air_yaw_per_step (AC-12 for the Bike).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## "+/- 1 tick" of the GDD, plus float accumulation.
const TICK_TOLERANCE: float = DT + 1e-6
## Float slack for values read back from the native object (float32 data widened to double, then rounded in sums).
const VALUE_SLACK: float = 1e-5
## Float slack for a value this suite and the native step compute the same way (one subtraction).
const EXACT_SLACK: float = 1e-9
## A drifting speed, m/s: above drift_min_speed (12.0) and below both vehicles' max_speed, so the start gate passes.
const DRIFT_SPEED: float = 20.0
## AC-10: the speed the drift is set to, just under end_speed = 12.0 x 0.7 = 8.4 m/s (GDD 4.6), and one just above it.
const AC10_SPEED: float = 8.39
const ABOVE_END_SPEED: float = 8.41
## AC-8 / AC-10 / AC-13: boost seconds paid at tier 2 and tier 3 (both vehicles).
const TIER_2_BOOST: float = 1.1
const TIER_3_BOOST: float = 1.6
## AC-13: the running boost, and the sum the max-merge must not give.
const AC13_RUNNING_BOOST: float = 1.2
const AC13_SUM: float = 2.8
## A running boost longer than every tier's pay (the reverse of AC-13: the longer one is kept).
const LONG_RUNNING_BOOST: float = 2.0
## A short running boost (any value above 0 works): the surface end must leave it unchanged.
const SHORT_RUNNING_BOOST: float = 0.5
## GDD 4.8 / vehicle forks: air_yaw_max (rad/s) and air_yaw_accel (rad/s^2).
const CART_AIR_YAW_MAX: float = 1.5
const CART_AIR_YAW_ACCEL: float = 3.0
## GDD 4.8: seconds from 0 to full air yaw (Cart 1.5 / 3.0, Bike 1.7 / 3.6).
const CART_AIR_FULL_TIME: float = 0.5
const BIKE_AIR_FULL_TIME: float = 0.472
## GDD 4.4 / AC-9: the Cart drift yaw at neutral steer and fully in, rad/s.
const CART_NEUTRAL_DRIFT_YAW: float = 1.25
const CART_FULL_IN_DRIFT_YAW: float = 2.10
## Airborne steps of the air drift test. At steer 0 the Cart air yaw falls from 1.5 by 0.05 per step and equals the neutral
## drift yaw 1.25 at step 5, so the test stops at 4 steps, where every step's value differs from the drift yaw.
const AIR_STEPS: int = 4
## GDD 4.3 / story 016: the Cart steering yaw at full steer and 3 m/s, and the speed (the YAW_TOLERANCE of drive_steer_test.gd).
const CART_SLOW: float = 3.0
const CART_SLOW_YAW: float = 1.110
const YAW_TOLERANCE: float = 0.001
## The Cart air yaw one airborne step after a 1.110 ground yaw, at steer 0: 1.110 - air_yaw_accel 3.0 x dt (GDD 4.8).
const CART_SLOW_AIR_YAW: float = 1.060
## The core surfaces with drift_allowed = false (GDD 3.1.5 end 1, E-9).
const NO_DRIFT_KINDS: Array[StringName] = [&"grass", &"sand", &"mud", &"rubble"]
## Ticks a tier or air yaw run may take before the test gives up.
const MAX_TICKS: int = 400
## The text the engine reports for a refused call on an unbuilt object.
const UNBUILT: String = "Condition \"!built\" is true."
const UNBUILT_INT: String = "Condition \"!built\" is true. Returning: 0"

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
func _row(steer: float, held: bool) -> PackedFloat32Array:
	var row: PackedFloat32Array = Fixtures.row(steer, 0.0, 0.0)
	row[RaceLayout.DRIVER_DRIFT] = 1.0 if held else 0.0
	return row


## One drive step on [param surface] with the snapshot speed [param speed].
func _step(state: DriveState, speed: float, steer: float, held: bool, grounded: bool = true, surface: int = Fixtures.ROAD_ID, dt: float = DT) -> void:
	state.set_snapshot(speed, grounded, Vector3.UP)
	state.drive(_row(steer, held), surface, dt)


## Starts a drift in [param dir] (steer fully in) on road and holds it fully in until it reaches [param tier].
func _drift_to_tier(path: String, dir: int, tier: int) -> DriveState:
	var state: DriveState = _make(path)
	_step(state, DRIFT_SPEED, float(dir), true)
	for _i in MAX_TICKS:
		if state.get_drift_tier() >= tier:
			break
		_step(state, DRIFT_SPEED, float(dir), true)
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drift_tier()).is_equal(tier)
	return state


## The end speed of the vehicle at [param path], computed as GDD 4.6 states it from the loaded data.
func _end_speed(path: String) -> float:
	var stats: VehicleStats = KartDataLoader.load_vehicle(path)
	return stats.drift_min_speed * stats.drift_end_speed_frac


func _assert_ended(state: DriveState, tier: int, seconds: float) -> void:
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drift_dir()).is_equal(0)
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
	assert_int(state.get_drift_ended_tier()).is_equal(tier)
	assert_float(state.get_drift_ended_boost()).is_equal_approx(seconds, VALUE_SLACK)


# --- AC-10: speed end -----------------------------------------------------------------------------------------------

func test_tier_2_drift_at_8_39_ends_and_pays_1_1() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange
		var state: DriveState = _drift_to_tier(path, 1, 2)
		# Act: the button still held, the snapshot speed set to 8.39.
		_step(state, AC10_SPEED, 1.0, true)
		# Assert: ends and pays tier 2 (E-6: dropping below the end speed pays); pay first, then this step's countdown.
		_assert_ended(state, 2, TIER_2_BOOST)
		assert_float(state.get_boost_time()).is_equal_approx(state.get_drift_ended_boost() - DT, EXACT_SLACK)
		assert_int(state.get_surface_drift_ends()).is_equal(0)


func test_drift_just_above_the_end_speed_continues() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, -1, 2)
	# Act
	_step(state, ABOVE_END_SPEED, -1.0, true)
	# Assert
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drive_events()).is_equal(0)
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_drift_at_exactly_the_end_speed_continues() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange
		var state: DriveState = _drift_to_tier(path, 1, 1)
		# Act: exactly drift_min_speed x drift_end_speed_frac (GDD 3.1.5: the end test is a strict "<").
		_step(state, _end_speed(path), 1.0, true)
		# Assert
		assert_bool(state.is_drifting()).override_failure_message("%s: the drift ended at exactly the end speed" % path).is_true()
		assert_int(state.get_drive_events()).is_equal(0)


func test_end_speed_in_the_air_ends_and_pays() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 2)
	# Act: airborne at 8.39 (the frozen tick tests the end speed grounded or not).
	_step(state, AC10_SPEED, 1.0, true, false)
	# Assert
	_assert_ended(state, 2, TIER_2_BOOST)


# --- AC-11: surface end ---------------------------------------------------------------------------------------------

func test_drift_onto_mud_ends_with_no_boost_and_surface_drift_ends_1() -> void:
	# Arrange: a tier-2 drift, so a paying end would show as boost.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 2)
	assert_int(state.get_surface_drift_ends()).is_equal(0)
	# Act: the button held, onto mud.
	_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(&"mud"))
	# Assert: drift_ended(0, 0.0), no boost, the counter at 1; the drift does not restart on mud with the button held.
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(state.get_surface_drift_ends()).is_equal(1)
	_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(&"mud"))
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_surface_drift_ends()).is_equal(1)


func test_a_second_surface_end_counts_2_and_reset_keeps_it() -> void:
	# Arrange: one drift ended on mud.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 1)
	_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(&"mud"))
	# Act: a new drift on road, then onto grass.
	_step(state, DRIFT_SPEED, -1.0, true)
	assert_bool(state.is_drifting()).is_true()
	_step(state, DRIFT_SPEED, -1.0, true, true, Fixtures.surface_id(&"grass"))
	# Assert: two surface ends; a reset keeps the debug count (like the unknown surface counter), the clear zeroes it.
	_assert_ended(state, 0, 0.0)
	assert_int(state.get_surface_drift_ends()).is_equal(2)
	state.reset()
	assert_int(state.get_surface_drift_ends()).is_equal(2)
	state.clear_surface_drift_ends()
	assert_int(state.get_surface_drift_ends()).is_equal(0)


func test_surface_end_leaves_a_running_boost_unchanged() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.BIKE_PATH, 1, 3)
	state.grant_boost(SHORT_RUNNING_BOOST)
	# Act
	_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(&"sand"))
	# Assert: only this step's countdown; no tier-3 pay.
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal_approx(SHORT_RUNNING_BOOST - DT, EXACT_SLACK)


func test_drift_held_into_a_jump_ends_on_the_first_grounded_step_on_mud() -> void:
	# Arrange: a drift on road, then airborne steps (the body keeps the road surface in the air, GDD 3.1.7).
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 1)
	for _i in AIR_STEPS:
		var before_charge: float = state.get_drift_time()
		_step(state, DRIFT_SPEED, 1.0, true, false)
		# Assert: the drift continues and charges in the air (E-10).
		assert_bool(state.is_drifting()).is_true()
		assert_bool(state.get_drift_time() > before_charge).is_true()
	# Act: the first grounded step, on mud.
	_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(&"mud"))
	# Assert
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(state.get_surface_drift_ends()).is_equal(1)


# --- AC-12: air drift -----------------------------------------------------------------------------------------------

func test_air_drift_keeps_charging_and_outputs_the_air_yaw_not_the_drift_yaw() -> void:
	for dir in [1, -1]:
		# Arrange: a Cart drift fully in on the ground (drift yaw 2.10 x dir).
		var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, dir, 0)
		assert_float(state.get_yaw_rate()).is_equal_approx(dir * CART_FULL_IN_DRIFT_YAW, VALUE_SLACK)
		for k in range(1, AIR_STEPS + 1):
			var before_charge: float = state.get_drift_time()
			# Act: airborne, the button held, steer neutral.
			_step(state, DRIFT_SPEED, 0.0, true, false)
			# Assert: GDD 4.8: the takeoff seed is the ground yaw clamped to +/- 1.5, then it moves toward steer x 1.5 = 0
			# by 3.0 x dt per step. Not the drift yaw at neutral (1.25 x dir), not 0. The charge runs at the neutral rate 1.
			var expected: float = dir * (CART_AIR_YAW_MAX - k * CART_AIR_YAW_ACCEL * DT)
			assert_float(state.get_yaw_rate()).override_failure_message("dir %d air step %d: yaw %.6f, expected %.6f" % [dir, k, state.get_yaw_rate(), expected]).is_equal_approx(expected, VALUE_SLACK)
			assert_float(absf(state.get_yaw_rate() - dir * CART_NEUTRAL_DRIFT_YAW)).is_greater(VALUE_SLACK)
			assert_bool(state.is_drifting()).is_true()
			assert_float(state.get_drift_time() - before_charge).is_equal_approx(DT, VALUE_SLACK * DT)


func test_landing_resumes_the_drift_yaw() -> void:
	# Arrange: a Cart drift carried through the air.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 0)
	for _i in AIR_STEPS:
		_step(state, DRIFT_SPEED, 0.0, true, false)
	# Act: the first grounded step, steer neutral, on road.
	_step(state, DRIFT_SPEED, 0.0, true)
	# Assert: the drift yaw at neutral again, still drifting.
	assert_bool(state.is_drifting()).is_true()
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_NEUTRAL_DRIFT_YAW, VALUE_SLACK)


func test_air_yaw_from_rest_reaches_air_yaw_max_in_0_5_s_cart_and_0_472_s_bike() -> void:
	var cases: Array[Array] = [[KartDataLoader.CART_PATH, CART_AIR_FULL_TIME], [KartDataLoader.BIKE_PATH, BIKE_AIR_FULL_TIME]]
	for case in cases:
		# Arrange: a grounded step with no yaw (steer 0), no drift.
		var path: String = case[0]
		var state: DriveState = _make(path)
		var air_max: float = KartDataLoader.load_vehicle(path).air_yaw_max
		_step(state, DRIFT_SPEED, 0.0, false)
		assert_float(state.get_yaw_rate()).is_equal(0.0)
		# Act: airborne with full left steer until the yaw reaches air_yaw_max.
		var ticks: int = 0
		for i in MAX_TICKS:
			_step(state, DRIFT_SPEED, 1.0, false, false)
			assert_bool(state.get_yaw_rate() <= air_max + VALUE_SLACK).is_true()
			if absf(state.get_yaw_rate() - air_max) <= VALUE_SLACK:
				ticks = i + 1
				break
		# Assert: GDD 4.8 time from 0 to full, +/- 1 tick.
		assert_float(ticks * DT).override_failure_message("%s: full air yaw at tick %d" % [path, ticks]).is_equal_approx(case[1], TICK_TOLERANCE)


func test_zero_dt_in_the_air_leaves_the_air_yaw() -> void:
	# Arrange: one airborne step from rest.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	_step(state, DRIFT_SPEED, 1.0, false, false)
	var yaw: float = state.get_yaw_rate()
	# Act: dt = 0 (E-1).
	_step(state, DRIFT_SPEED, 1.0, false, false, Fixtures.ROAD_ID, 0.0)
	# Assert
	assert_float(state.get_yaw_rate()).is_equal(yaw)


func test_reset_clears_the_air_yaw() -> void:
	# Arrange: a drift fully in, then airborne (air yaw 1.5).
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 0)
	_step(state, DRIFT_SPEED, 1.0, true, false)
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_AIR_YAW_MAX, VALUE_SLACK)
	# Act: reset, then an airborne step with full steer.
	state.reset()
	_step(state, DRIFT_SPEED, 1.0, false, false)
	# Assert: the air yaw starts from 0 again (frozen reset_to clears both the air and the ground yaw).
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_AIR_YAW_ACCEL * DT, VALUE_SLACK)


# --- AC-13: max-merge -----------------------------------------------------------------------------------------------

func test_running_1_2_then_tier_3_release_gives_1_6_not_2_8() -> void:
	# Arrange: a tier-3 Cart drift with 1.2 s of boost running.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 3)
	state.grant_boost(AC13_RUNNING_BOOST)
	# Act: release.
	_step(state, DRIFT_SPEED, 1.0, false)
	# Assert: max(1.2, 1.6) = 1.6, then this step's countdown; not the sum.
	_assert_ended(state, 3, TIER_3_BOOST)
	assert_float(state.get_boost_time()).is_equal_approx(TIER_3_BOOST - DT, VALUE_SLACK)
	assert_float(state.get_boost_time()).is_equal_approx(state.get_drift_ended_boost() - DT, EXACT_SLACK)
	assert_float(absf(state.get_boost_time() - (AC13_SUM - DT))).is_greater(TICK_TOLERANCE)


func test_running_2_0_then_tier_3_release_keeps_2_0() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.BIKE_PATH, -1, 3)
	state.grant_boost(LONG_RUNNING_BOOST)
	# Act
	_step(state, DRIFT_SPEED, -1.0, false)
	# Assert: the event reports what tier 3 pays; the timer keeps the longer running boost.
	_assert_ended(state, 3, TIER_3_BOOST)
	assert_float(state.get_boost_time()).is_equal_approx(LONG_RUNNING_BOOST - DT, EXACT_SLACK)


func test_speed_end_merges_by_max() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 3)
	state.grant_boost(AC13_RUNNING_BOOST)
	# Act: the speed end pays through the same merge.
	_step(state, AC10_SPEED, 1.0, true)
	# Assert
	_assert_ended(state, 3, TIER_3_BOOST)
	assert_float(state.get_boost_time()).is_equal_approx(TIER_3_BOOST - DT, VALUE_SLACK)
	assert_float(state.get_boost_time()).is_equal_approx(state.get_drift_ended_boost() - DT, EXACT_SLACK)


# --- guards ---------------------------------------------------------------------------------------------------------

func test_unbuilt_state_refuses_the_surface_drift_end_methods() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	# Act / Assert
	await assert_error(func() -> void: state.get_surface_drift_ends()).is_push_error(UNBUILT_INT)
	await assert_error(func() -> void: state.clear_surface_drift_ends()).is_push_error(UNBUILT)


# --- coverage gaps (owner-approved follow-up, 2026-12-03) -----------------------------------------------------------

func test_release_onto_mud_on_one_step_ends_with_no_pay() -> void:
	# Arrange: a tier-2 drift on road.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 2)
	# Act: the button released on the very step the kart enters mud.
	_step(state, DRIFT_SPEED, 1.0, false, true, Fixtures.surface_id(&"mud"))
	# Assert: the surface end runs first (GDD 3.1.5 end order), so the release never pays.
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(state.get_surface_drift_ends()).is_equal(1)


func test_speed_8_39_onto_mud_on_one_step_ends_with_no_pay() -> void:
	# Arrange
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 2)
	# Act: below the end speed on the very step the kart enters mud, the button held.
	_step(state, AC10_SPEED, 1.0, true, true, Fixtures.surface_id(&"mud"))
	# Assert: the surface end wins over the paying speed end.
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(state.get_surface_drift_ends()).is_equal(1)


func test_steering_takeoff_seeds_the_air_yaw_from_the_ground_yaw() -> void:
	# Arrange: no drift; Cart full steer on the ground, one coast step down to 3 m/s (the drive_steer_test.gd setup).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	_step(state, CART_SLOW + stats.coast_drag * DT, 1.0, false)
	var ground_yaw: float = state.get_yaw_rate()
	assert_float(ground_yaw).is_equal_approx(CART_SLOW_YAW, YAW_TOLERANCE)
	# Act: one airborne step at steer 0.
	_step(state, CART_SLOW, 0.0, false, false)
	# Assert: GDD 4.8: clamp(ground yaw, +/- air_yaw_max), then toward 0 by air_yaw_accel x dt.
	var seed: float = clampf(ground_yaw, -stats.air_yaw_max, stats.air_yaw_max)
	assert_float(state.get_yaw_rate()).is_equal_approx(move_toward(seed, 0.0, stats.air_yaw_accel * DT), VALUE_SLACK)
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_SLOW_AIR_YAW, YAW_TOLERANCE)


func test_every_no_drift_surface_ends_a_drift_with_no_pay() -> void:
	for k in NO_DRIFT_KINDS.size():
		# Arrange: a tier-1 drift on road (a paying end would show as boost).
		var kind: StringName = NO_DRIFT_KINDS[k]
		var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, 1, 1)
		# Act
		_step(state, DRIFT_SPEED, 1.0, true, true, Fixtures.surface_id(kind))
		# Assert (E-9)
		assert_bool(state.is_drifting()).override_failure_message("%s did not end the drift" % kind).is_false()
		_assert_ended(state, 0, 0.0)
		assert_float(state.get_boost_time()).override_failure_message("%s paid a boost" % kind).is_equal(0.0)
		assert_int(state.get_surface_drift_ends()).is_equal(1)


func test_speed_end_at_tier_0_pays_nothing() -> void:
	# Arrange: a drift on its start step (tier 0) and a running boost.
	var state: DriveState = _drift_to_tier(KartDataLoader.CART_PATH, -1, 0)
	state.grant_boost(SHORT_RUNNING_BOOST)
	# Act: below the end speed, the button held.
	_step(state, AC10_SPEED, -1.0, true)
	# Assert: drift_ended(0, 0.0); only this step's countdown on the running boost; not a surface end.
	_assert_ended(state, 0, 0.0)
	assert_float(state.get_boost_time()).is_equal_approx(SHORT_RUNNING_BOOST - DT, EXACT_SLACK)
	assert_int(state.get_surface_drift_ends()).is_equal(0)


func test_bike_air_drift_outputs_the_air_yaw_per_step() -> void:
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)
	for dir in [1, -1]:
		# Arrange: a Bike drift fully in on the ground (drift yaw 2.55 x dir).
		var state: DriveState = _drift_to_tier(KartDataLoader.BIKE_PATH, dir, 0)
		var air: float = clampf(state.get_yaw_rate(), -stats.air_yaw_max, stats.air_yaw_max)
		var neutral_drift_yaw: float = dir * stats.drift_yaw_base
		for k in range(1, AIR_STEPS + 1):
			var before_charge: float = state.get_drift_time()
			# Act: airborne, the button held, steer neutral.
			_step(state, DRIFT_SPEED, 0.0, true, false)
			# Assert: GDD 4.8 per step (the takeoff seed is the ground drift yaw clamped to +/- air_yaw_max); not the neutral
			# drift yaw; the drift still charges at rate 1.
			air = move_toward(air, 0.0, stats.air_yaw_accel * DT)
			assert_float(state.get_yaw_rate()).override_failure_message("Bike dir %d air step %d: yaw %.6f, expected %.6f" % [dir, k, state.get_yaw_rate(), air]).is_equal_approx(air, VALUE_SLACK)
			assert_float(absf(state.get_yaw_rate() - neutral_drift_yaw)).is_greater(VALUE_SLACK)
			assert_bool(state.is_drifting()).is_true()
			assert_float(state.get_drift_time() - before_charge).is_equal_approx(DT, VALUE_SLACK * DT)
