extends GdUnitTestSuite
## Core-rebuild story 016: the native DriveState drift start, charge, tiers, release and drift yaw, against the core Cart and
## Bike forks and the core SurfaceSet, dt = 1/60.
##
## Story acceptance criteria -> GDD source -> tests:
##   Start gate (Driving and Drift AC-6, E-2)
##       test_speed_exactly_12_with_the_button_held_starts_no_drift, test_steer_exactly_0_30_with_the_button_held_starts_no_drift,
##       test_speed_12_01_and_steer_0_31_start_a_drift_with_drift_started_plus_1, test_steer_minus_0_31_starts_a_right_drift_with_drift_started_minus_1
##   Tier timing (AC-7)
##       test_cart_neutral_steer_reaches_tiers_at_0_9_1_9_3_0_s, test_cart_fully_in_reaches_tiers_at_0_5625_1_1875_1_875_s,
##       test_bike_fully_in_reaches_tiers_at_0_368_0_789_1_263_s
##   Release (AC-8, E-5)
##       test_release_at_tier_1_2_3_pays_0_7_1_1_1_6_and_drift_ended, test_release_at_tier_0_ends_with_0_and_leaves_boost_unchanged,
##       test_release_at_tier_0_does_not_raise_a_running_boost
##   Drift yaw (AC-9, E-4)
##       test_cart_drift_yaw_at_out_neutral_in_is_0_40_1_25_2_10, test_bike_drift_yaw_at_out_neutral_in_is_0_65_1_60_2_55
##       (each in both directions), test_drift_yaw_never_takes_the_opposite_sign_over_the_whole_steer_range
## Plus: start rule extras (button not held, airborne E-11, a no-drift surface, reverse E-27 at -13 m/s, the level-triggered
## start E-3), the release boost lifting the cap on the same step, the max-merge with a larger running boost, the drift grip
## on road and on slick (GDD 3.1.4), the half-in charge and yaw (GDD 4.4), the Bike neutral tier times, a drift in the air
## (charges, no ground yaw or grip, a release pays), a NaN drift button refused, event bits cleared on the next step, reset,
## and the unbuilt refusal of each new bound method. Story 016 review (2026-12-03) added the review and QA gap tests.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## "+/- 1 tick" of the GDD, plus float accumulation.
const TICK_TOLERANCE: float = DT + 1e-6
## Float slack for values read back from the native object (float32 data widened to double, then rounded in sums).
const VALUE_SLACK: float = 1e-5
## Float slack for a value this suite and the native step compute the same way (one subtraction).
const EXACT_SLACK: float = 1e-9
## AC-6 numbers: drift_min_speed 12.0 and drift_start_steer 0.3 of both vehicles, and the values just past them.
const GATE_SPEED: float = 12.0
const GATE_STEER: float = 0.30
const PAST_GATE_SPEED: float = 12.01
const PAST_GATE_STEER: float = 0.31
## A drifting speed, m/s: well above drift_min_speed (12.0) and below both vehicles' max_speed, so the start gate passes.
const DRIFT_SPEED: float = 20.0
## AC-7 numbers, seconds to tier 1, 2, 3.
const CART_NEUTRAL_TIMES: Array[float] = [0.9, 1.9, 3.0]
const CART_IN_TIMES: Array[float] = [0.5625, 1.1875, 1.875]
const BIKE_IN_TIMES: Array[float] = [0.368, 0.789, 1.263]
## GDD 4.4 table, Bike neutral (not a story criterion; the same rule).
const BIKE_NEUTRAL_TIMES: Array[float] = [0.7, 1.5, 2.4]
## AC-8 numbers: boost seconds paid at tier 1, 2, 3 (both vehicles).
const TIER_BOOSTS: Array[float] = [0.7, 1.1, 1.6]
## A boost already running when a tier-0 drift is released (any value above 0 works).
const RUNNING_BOOST: float = 0.5
## AC-9 numbers: drift yaw at steer -dir, 0, +dir, rad/s.
const CART_YAWS: Array[float] = [0.40, 1.25, 2.10]
const BIKE_YAWS: Array[float] = [0.65, 1.60, 2.55]
## Steer samples of the sign sweep: -1 to 1 in this many equal steps.
const SWEEP_STEPS: int = 40
## Ticks a tier run may take before the test gives up (longer than any tier 3 time at neutral steer).
const MAX_TICKS: int = 400
## Cart top speed (GDD 4.1): the release-step boost must lift the target above it.
const CART_MAX: float = 26.0
## Cart grips, 1/s (GDD 3.2 data): drift_grip and grip on road (grip_mult 1).
const CART_DRIFT_GRIP: float = 2.2
const CART_GRIP: float = 9.0
## A reversing speed, m/s, whose magnitude is above drift_min_speed (E-27: a drift cannot start while reversing).
const REVERSE_SPEED: float = -13.0
## Half steer into the drift, and the GDD 4.4 values at it for the Cart: charge rate 1 + 0.6 x 0.5 and yaw 1.25 + 0.85 x 0.5.
const HALF_IN: float = 0.5
const CART_HALF_IN_RATE: float = 1.3
const CART_HALF_IN_YAW: float = 1.675
## The Cart charge rate fully in: 1 + drift_charge_steer_bonus 0.6 (GDD 4.4 table).
const CART_FULL_IN_RATE: float = 1.6
## Steps the button is held at steer 0 before the steer passes the gate (E-3).
const HOLD_STEPS: int = 5
## A running boost longer than every tier's pay (AC-13 shape: the longer one wins).
const LONG_RUNNING_BOOST: float = 2.0
## Cart air_yaw_max, rad/s (GDD 4.8; story 017 added the air yaw).
const CART_AIR_YAW_MAX: float = 1.5
## Cart drift grip on slick: drift_grip 2.2 x slick grip_mult 0.35.
const CART_SLICK_DRIFT_GRIP: float = 0.77
## The text the engine reports for a refused call on an unbuilt object, per return type.
const UNBUILT_FLOAT: String = "Condition \"!built\" is true. Returning: 0.0"
const UNBUILT_BOOL: String = "Condition \"!built\" is true. Returning: false"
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


## One driver row with the drift button held or released (race_layout DRIVER_*: steer, throttle, brake, drift, hop, item).
func _row(steer: float, held: bool, throttle: float = 0.0) -> PackedFloat32Array:
	var row: PackedFloat32Array = Fixtures.row(steer, throttle, 0.0)
	row[RaceLayout.DRIVER_DRIFT] = 1.0 if held else 0.0
	return row


## One drive step on [param surface] with the snapshot speed [param speed].
func _step(state: DriveState, speed: float, steer: float, held: bool, grounded: bool = true, surface: int = Fixtures.ROAD_ID) -> void:
	state.set_snapshot(speed, grounded, Vector3.UP)
	state.drive(_row(steer, held), surface, DT)


## Starts a drift with [param start_steer] on the first step, then holds the button with [param steer] until every tier is
## reached. Returns the 1-based step (the start step counts) on which tier 1, 2 and 3 were first reached.
func _tier_ticks(path: String, start_steer: float, steer: float) -> Array[int]:
	var state: DriveState = _make(path)
	var ticks: Array[int] = []
	var last_tier: int = 0
	for i in MAX_TICKS:
		_step(state, DRIFT_SPEED, start_steer if i == 0 else steer, true)
		assert_bool(state.is_drifting()).is_true()
		var tier: int = state.get_drift_tier()
		# The tier only climbs, one step at a time.
		assert_int(tier - last_tier).is_between(0, 1)
		if tier > last_tier:
			ticks.append(i + 1)
			last_tier = tier
		if last_tier == TIER_BOOSTS.size():
			break
	return ticks


func _assert_tier_times(path: String, start_steer: float, steer: float, expected: Array[float]) -> void:
	# Act
	var ticks: Array[int] = _tier_ticks(path, start_steer, steer)
	# Assert
	assert_int(ticks.size()).is_equal(expected.size())
	for k in mini(ticks.size(), expected.size()):
		assert_float(ticks[k] * DT).override_failure_message("tier %d at tick %d (%.4f s), expected %.4f s +/- 1 tick" % [k + 1, ticks[k], ticks[k] * DT, expected[k]]).is_equal_approx(expected[k], TICK_TOLERANCE)


## Starts a drift in [param dir] (steer fully in) and returns the state, drifting.
func _drifting(path: String, dir: int) -> DriveState:
	var state: DriveState = _make(path)
	_step(state, DRIFT_SPEED, float(dir), true)
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drift_dir()).is_equal(dir)
	return state


## Holds the running drift fully in (grounded, at [param speed]) until it reaches [param tier]; at most MAX_TICKS steps.
func _hold_to_tier(state: DriveState, tier: int, speed: float = DRIFT_SPEED) -> void:
	for _i in MAX_TICKS:
		if state.get_drift_tier() >= tier:
			break
		_step(state, speed, float(state.get_drift_dir()), true)
	assert_int(state.get_drift_tier()).is_equal(tier)


func _assert_drift_yaws(path: String, yaws: Array[float]) -> void:
	for dir in [1, -1]:
		# Arrange
		var state: DriveState = _drifting(path, dir)
		var steers: Array[float] = [-float(dir), 0.0, float(dir)]
		for k in steers.size():
			# Act
			_step(state, DRIFT_SPEED, steers[k], true)
			# Assert: the GDD value times drift_dir.
			assert_float(state.get_yaw_rate()).override_failure_message("dir %d steer %.1f: yaw %.6f, expected %.2f" % [dir, steers[k], state.get_yaw_rate(), dir * yaws[k]]).is_equal_approx(dir * yaws[k], VALUE_SLACK)
			assert_int(state.get_drift_dir()).is_equal(dir)


# --- AC-6: start gate -----------------------------------------------------------------------------------------------

func test_speed_exactly_12_with_the_button_held_starts_no_drift() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act: full steer, the button held, speed exactly drift_min_speed.
	_step(state, GATE_SPEED, 1.0, true)
	# Assert
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drive_events()).is_equal(0)


func test_steer_exactly_0_30_with_the_button_held_starts_no_drift() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act: steer exactly drift_start_steer (a float32 row value), both directions, at a drifting speed.
	_step(state, DRIFT_SPEED, GATE_STEER, true)
	var left_events: int = state.get_drive_events()
	_step(state, DRIFT_SPEED, -GATE_STEER, true)
	# Assert
	assert_int(left_events).is_equal(0)
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drive_events()).is_equal(0)


func test_speed_12_01_and_steer_0_31_start_a_drift_with_drift_started_plus_1() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act
	_step(state, PAST_GATE_SPEED, PAST_GATE_STEER, true)
	# Assert
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_STARTED)
	assert_int(state.get_drift_started_dir()).is_equal(1)
	assert_int(state.get_drift_dir()).is_equal(1)


func test_steer_minus_0_31_starts_a_right_drift_with_drift_started_minus_1() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	# Act
	_step(state, PAST_GATE_SPEED, -PAST_GATE_STEER, true)
	# Assert
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_STARTED)
	assert_int(state.get_drift_started_dir()).is_equal(-1)
	assert_int(state.get_drift_dir()).is_equal(-1)


func test_no_drift_starts_without_the_button_in_the_air_on_grass_or_reversing() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var grass: int = Fixtures.surface_id(&"grass")
	# Act / Assert: button released.
	_step(state, DRIFT_SPEED, 1.0, false)
	assert_bool(state.is_drifting()).is_false()
	# Airborne (E-11).
	_step(state, DRIFT_SPEED, 1.0, true, false)
	assert_bool(state.is_drifting()).is_false()
	# A surface with drift_allowed false (grass).
	_step(state, DRIFT_SPEED, 1.0, true, true, grass)
	assert_bool(state.is_drifting()).is_false()
	# Reversing (E-27).
	_step(state, REVERSE_SPEED, 1.0, true)
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drive_events()).is_equal(0)


func test_drift_started_is_set_only_on_the_start_step() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	# Act
	_step(state, DRIFT_SPEED, 1.0, true)
	# Assert: still drifting, no new event; the payload is kept.
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drive_events()).is_equal(0)
	assert_int(state.get_drift_started_dir()).is_equal(1)


# --- AC-7: tier timing ----------------------------------------------------------------------------------------------

func test_cart_neutral_steer_reaches_tiers_at_0_9_1_9_3_0_s() -> void:
	# Started past the gate, then neutral (steer x dir = 0).
	_assert_tier_times(KartDataLoader.CART_PATH, PAST_GATE_STEER, 0.0, CART_NEUTRAL_TIMES)


func test_cart_fully_in_reaches_tiers_at_0_5625_1_1875_1_875_s() -> void:
	_assert_tier_times(KartDataLoader.CART_PATH, 1.0, 1.0, CART_IN_TIMES)


func test_bike_fully_in_reaches_tiers_at_0_368_0_789_1_263_s() -> void:
	_assert_tier_times(KartDataLoader.BIKE_PATH, 1.0, 1.0, BIKE_IN_TIMES)


func test_bike_neutral_steer_reaches_tiers_at_0_7_1_5_2_4_s() -> void:
	_assert_tier_times(KartDataLoader.BIKE_PATH, PAST_GATE_STEER, 0.0, BIKE_NEUTRAL_TIMES)


func test_right_drift_fully_in_charges_like_the_left() -> void:
	# Fully in for a right drift is steer -1: the Cart fully-in times again.
	_assert_tier_times(KartDataLoader.CART_PATH, -1.0, -1.0, CART_IN_TIMES)


func test_steering_out_charges_at_the_neutral_rate_and_keeps_the_direction() -> void:
	# Arrange: a left drift, then steering fully out (E-4).
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	var after_start: float = state.get_drift_time()
	# Act
	_step(state, DRIFT_SPEED, -1.0, true)
	# Assert: charge rate 1.0, direction locked.
	assert_float(state.get_drift_time() - after_start).is_equal_approx(DT, EXACT_SLACK)
	assert_int(state.get_drift_dir()).is_equal(1)


# --- AC-8: release --------------------------------------------------------------------------------------------------

func test_release_at_tier_1_2_3_pays_0_7_1_1_1_6_and_drift_ended() -> void:
	for tier in range(1, TIER_BOOSTS.size() + 1):
		# Arrange: a Cart drift held fully in until it reaches the tier.
		var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
		_hold_to_tier(state, tier)
		# Act: release.
		_step(state, DRIFT_SPEED, 1.0, false)
		# Assert: drift_ended(t, s) with the GDD seconds; boost_time is s after this step's own countdown (pay first, then the
		# timer counts down once, GDD 3.1.6), so it reads s within one tick and exactly s - DT.
		assert_bool(state.is_drifting()).is_false()
		assert_int(state.get_drift_dir()).is_equal(0)
		assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
		assert_int(state.get_drift_ended_tier()).is_equal(tier)
		assert_float(state.get_drift_ended_boost()).is_equal_approx(TIER_BOOSTS[tier - 1], VALUE_SLACK)
		assert_float(state.get_boost_time()).is_equal_approx(TIER_BOOSTS[tier - 1], TICK_TOLERANCE)
		assert_float(state.get_boost_time()).is_equal_approx(state.get_drift_ended_boost() - DT, EXACT_SLACK)


func test_release_at_tier_0_ends_with_0_and_leaves_boost_unchanged() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, -1)
	assert_int(state.get_drift_tier()).is_equal(0)
	# Act
	_step(state, DRIFT_SPEED, -1.0, false)
	# Assert: drift_ended(0, 0.0), no boost.
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
	assert_int(state.get_drift_ended_tier()).is_equal(0)
	assert_float(state.get_drift_ended_boost()).is_equal(0.0)
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_release_at_tier_0_does_not_raise_a_running_boost() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.BIKE_PATH, 1)
	state.grant_boost(RUNNING_BOOST)
	# Act
	_step(state, DRIFT_SPEED, 1.0, false)
	# Assert: only this step's countdown.
	assert_int(state.get_drift_ended_tier()).is_equal(0)
	assert_float(state.get_boost_time()).is_equal_approx(RUNNING_BOOST - DT, EXACT_SLACK)


func test_release_boost_lifts_the_cap_on_the_release_step() -> void:
	# Arrange: a Cart drift at top speed held to tier 1.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	_step(state, CART_MAX, 1.0, true)
	_hold_to_tier(state, 1, CART_MAX)
	# Act: release with no throttle.
	_step(state, CART_MAX, 1.0, false)
	# Assert: the paid boost already pushes this step (the drift block runs before the speed law, frozen order).
	assert_bool(state.get_target_speed() > CART_MAX).is_true()


# --- AC-9: drift yaw ------------------------------------------------------------------------------------------------

func test_cart_drift_yaw_at_out_neutral_in_is_0_40_1_25_2_10() -> void:
	_assert_drift_yaws(KartDataLoader.CART_PATH, CART_YAWS)


func test_bike_drift_yaw_at_out_neutral_in_is_0_65_1_60_2_55() -> void:
	_assert_drift_yaws(KartDataLoader.BIKE_PATH, BIKE_YAWS)


func test_drift_yaw_never_takes_the_opposite_sign_over_the_whole_steer_range() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		for dir in [1, -1]:
			# Arrange
			var state: DriveState = _drifting(path, dir)
			for k in SWEEP_STEPS + 1:
				var steer: float = -1.0 + 2.0 * k / SWEEP_STEPS
				# Act
				_step(state, DRIFT_SPEED, steer, true)
				# Assert
				assert_bool(state.get_yaw_rate() * dir > 0.0).override_failure_message("%s dir %d steer %.2f: yaw %.4f" % [path, dir, steer, state.get_yaw_rate()]).is_true()


# --- drift grip and lifecycle ---------------------------------------------------------------------------------------

func test_grip_is_the_drift_grip_while_drifting_and_the_grip_after_release() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	# Assert: drift grip on road (grip_mult 1).
	assert_float(state.get_grip()).is_equal_approx(CART_DRIFT_GRIP, VALUE_SLACK)
	# Act
	_step(state, DRIFT_SPEED, 1.0, false)
	# Assert
	assert_float(state.get_grip()).is_equal_approx(CART_GRIP, VALUE_SLACK)


func test_reset_clears_the_drift_and_the_events() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	_step(state, DRIFT_SPEED, 1.0, true)
	# Act
	state.reset()
	# Assert
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drift_dir()).is_equal(0)
	assert_float(state.get_drift_time()).is_equal(0.0)
	assert_int(state.get_drift_tier()).is_equal(0)
	assert_int(state.get_drive_events()).is_equal(0)
	assert_int(state.get_drift_started_dir()).is_equal(0)
	assert_int(state.get_drift_ended_tier()).is_equal(0)
	assert_float(state.get_drift_ended_boost()).is_equal(0.0)


func test_unbuilt_state_refuses_every_drift_accessor() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	var getters: Array[Array] = [
		[func() -> void: state.is_drifting(), UNBUILT_BOOL],
		[func() -> void: state.get_drift_dir(), UNBUILT_INT],
		[func() -> void: state.get_drift_time(), UNBUILT_FLOAT],
		[func() -> void: state.get_drift_tier(), UNBUILT_INT],
		[func() -> void: state.get_drive_events(), UNBUILT_INT],
		[func() -> void: state.get_drift_started_dir(), UNBUILT_INT],
		[func() -> void: state.get_drift_ended_tier(), UNBUILT_INT],
		[func() -> void: state.get_drift_ended_boost(), UNBUILT_FLOAT],
	]
	# Act / Assert
	for getter in getters:
		await assert_error(getter[0]).is_push_error(getter[1])


# --- story 016 review and QA gaps -----------------------------------------------------------------------------------

func test_held_button_starts_a_drift_on_the_step_the_steer_passes_the_gate() -> void:
	# Arrange: the button held at steer 0 for several steps (E-3: the start is level-triggered, not a press edge).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	for _i in HOLD_STEPS:
		_step(state, DRIFT_SPEED, 0.0, true)
		assert_bool(state.is_drifting()).is_false()
	# Act
	_step(state, DRIFT_SPEED, 1.0, true)
	# Assert
	assert_bool(state.is_drifting()).is_true()
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_STARTED)


func test_half_in_charges_at_1_3_and_yaws_at_1_675_for_the_cart() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	var before_step: float = state.get_drift_time()
	# Act
	_step(state, DRIFT_SPEED, HALF_IN, true)
	# Assert
	assert_float(state.get_drift_time() - before_step).is_equal_approx(DT * CART_HALF_IN_RATE, VALUE_SLACK * DT)
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_HALF_IN_YAW, VALUE_SLACK)


func test_drift_ended_clears_on_the_next_step() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	_step(state, DRIFT_SPEED, 1.0, false)
	assert_int(state.get_drive_events()).is_equal(DriveState.DRIVE_EV_DRIFT_ENDED)
	# Act
	_step(state, DRIFT_SPEED, 0.0, false)
	# Assert: no event; the payload is kept.
	assert_int(state.get_drive_events()).is_equal(0)
	assert_int(state.get_drift_ended_tier()).is_equal(0)


func test_a_drift_keeps_charging_in_the_air_with_no_ground_yaw_or_grip() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	var before_step: float = state.get_drift_time()
	# Act: an airborne step, still holding fully in.
	_step(state, DRIFT_SPEED, 1.0, true, false)
	# Assert: charge at the fully-in rate (1 + 0.6); grip 0 in the air. Story 017: the intent yaw is the air yaw (GDD 4.8:
	# the ground drift yaw 2.10 clamped to air_yaw_max 1.5, already at steer x 1.5), not the drift yaw; drive_drift_end_test.gd
	# pins the air drift.
	assert_bool(state.is_drifting()).is_true()
	assert_float(state.get_drift_time() - before_step).is_equal_approx(DT * CART_FULL_IN_RATE, VALUE_SLACK * DT)
	assert_float(state.get_yaw_rate()).is_equal_approx(CART_AIR_YAW_MAX, VALUE_SLACK)
	assert_float(state.get_grip()).is_equal(0.0)


func test_a_release_in_the_air_pays_its_tier() -> void:
	# Arrange
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	_hold_to_tier(state, 1)
	# Act: released while airborne.
	_step(state, DRIFT_SPEED, 1.0, false, false)
	# Assert
	assert_bool(state.is_drifting()).is_false()
	assert_int(state.get_drift_ended_tier()).is_equal(1)
	assert_float(state.get_boost_time()).is_equal_approx(TIER_BOOSTS[0], TICK_TOLERANCE)


func test_a_release_keeps_a_larger_running_boost() -> void:
	# Arrange: a tier-1 drift and a running boost longer than tier 3 pays.
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	_hold_to_tier(state, 1)
	state.grant_boost(LONG_RUNNING_BOOST)
	# Act
	_step(state, DRIFT_SPEED, 1.0, false)
	# Assert: the event reports what the tier pays; the timer keeps the larger value (max-merge, GDD 3.1.6).
	assert_float(state.get_drift_ended_boost()).is_equal_approx(TIER_BOOSTS[0], VALUE_SLACK)
	assert_float(state.get_boost_time()).is_equal_approx(LONG_RUNNING_BOOST - DT, EXACT_SLACK)


func test_a_nan_drift_button_is_refused_and_the_drift_runs_on() -> void:
	# Arrange: the bound drive() refuses a non-finite row (the native entry reads a NaN button as released; RaceSim refuses
	# non-finite rows before it, so a NaN never reaches the drive stage from GDScript).
	var state: DriveState = _drifting(KartDataLoader.CART_PATH, 1)
	var row: PackedFloat32Array = _row(1.0, true)
	row[RaceLayout.DRIVER_DRIFT] = NAN
	# Act / Assert
	await assert_error(func() -> void: state.drive(row, Fixtures.ROAD_ID, DT)).is_push_error("Condition \"!std::isfinite(row[i])\" is true.")
	assert_bool(state.is_drifting()).is_true()


func test_drift_grip_takes_the_surface_grip_mult() -> void:
	# Arrange: a drift started on slick (drift_allowed, grip_mult 0.35).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var slick: int = Fixtures.surface_id(&"slick")
	# Act
	_step(state, DRIFT_SPEED, 1.0, true, true, slick)
	# Assert
	assert_bool(state.is_drifting()).is_true()
	assert_float(state.get_grip()).is_equal_approx(CART_SLICK_DRIFT_GRIP, VALUE_SLACK)
