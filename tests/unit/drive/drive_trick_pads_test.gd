extends GdUnitTestSuite
## Core-rebuild story 019: the native DriveState since-hop timer, the trick arm and pay from the step 13 air event copy
## (`take_air_events`), and the boost pads (`take_pad`), against the core Cart fork and the core SurfaceSet.
##
## Story acceptance criteria -> GDD / ADR source -> tests:
##   Trick window (Driving and Drift AC-17, GDD 3.1.10)
##       test_press_0_30_s_before_takeoff_and_airtime_0_25_pays_0_7_on_landing,
##       test_press_0_30_s_pays_and_0_32_s_pays_nothing_at_a_0_02_s_step,
##       test_one_tick_past_the_window_pays_nothing, test_airtime_0_24_pays_nothing_and_disarms (E-32),
##       test_a_press_in_the_air_does_not_arm_a_trick (E-11), test_dt_0_steps_do_not_advance_the_since_hop_timer (E-1)
##   Paid once, through the step 13 copy (ADR-0003 Validation Criteria, section 4 step 13)
##       test_trick_pays_once_and_a_second_flight_without_a_press_pays_nothing,
##       test_a_second_landing_copy_without_a_takeoff_pays_nothing, test_a_hop_only_flight_pays_nothing,
##       test_a_landing_forgets_the_press, test_the_trick_event_is_reported_by_the_next_step_only,
##       test_the_trick_boost_merges_by_max (E-19), test_the_landing_payload_is_kept, test_reset_disarms_the_trick;
##       the RaceSim stage 7 copy: tests/unit/race/race_sim_drive_wiring_test.gd
##       (test_air_events_reach_the_drive_state_through_the_step_13_copy_and_pay_the_trick,
##       test_a_flight_without_a_press_pays_no_trick_through_race_sim)
##   Pads (Driving and Drift AC-18, GDD 3.1.6, E-20)
##       test_pad_on_3_consecutive_ticks_refreshes_the_boost_each_tick_and_emits_pad_boosted_once,
##       test_leaving_and_reentering_a_pad_emits_pad_boosted_again,
##       test_airborne_over_a_pad_neither_refreshes_nor_forgets_the_pad, test_the_pad_boost_merges_by_max,
##       test_reset_clears_the_on_pad_flag
## Plus the refusals of the new bound methods, and (review LP3) values a copy does not read are not checked.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## GDD 3.2 table (both forks): trick_boost_time, s.
const TRICK_BOOST: float = 0.7
## AC-17: 0.30 s at 60 Hz is 18 ticks (the sum of 18 x 1/60 is exactly 0.3 in double, the inclusive window bound); 19 ticks
## (0.3167 s) is the first 60 Hz tick past the window.
const PRESS_TICKS_IN: int = 18
const PRESS_TICKS_OUT: int = 19
## AC-17 at a 0.02 s step: 15 steps = 0.30 s, 16 steps = 0.32 s (both sums exact in double).
const COARSE_DT: float = 0.02
const COARSE_STEPS_IN: int = 15
const COARSE_STEPS_OUT: int = 16
## AC-17 airtimes, s: trick_min_airtime (inclusive) and just under it.
const AIRTIME_IN: float = 0.25
const AIRTIME_OUT: float = 0.24
## A long flight, s (any airtime well above 0.25 works) and a short one (well below).
const LONG_AIRTIME: float = 1.0
const SHORT_AIRTIME: float = 0.1
## A landing impact, m/s (payload only; no drive rule reads it).
const IMPACT: float = 3.5
## Airborne steps of a flight (any count works: the airtime comes from the copy).
const AIR_STEPS: int = 10
## Steps of dt = 0 in the E-1 test (any count works).
const ZERO_DT_STEPS: int = 5
## Steps that let a 0.7 s boost run out (> 42 ticks).
const RUN_OUT_STEPS: int = 60
## AC-18: the frozen Castle Circuit pad time (TrackData.boost_pad_time, GDD 3.1.6), s, and the ticks on the pad.
const PAD_SECONDS: float = 1.1
const PAD_TICKS: int = 3
## A boost longer than the pad and the trick (the tier-3 drift boost, GDD 3.2), s.
const LONG_BOOST: float = 1.6
## Float slack for values computed the same way here and in the native step.
const EXACT_SLACK: float = 1e-9
## The text the engine reports for a refused call on an unbuilt object, per return type.
const UNBUILT: String = "Condition \"!built\" is true."
const UNBUILT_FLOAT: String = "Condition \"!built\" is true. Returning: 0.0"
const UNBUILT_BOOL: String = "Condition \"!built\" is true. Returning: false"

var _states: Array[DriveState] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after() -> void:
	for state in _states:
		state.dispose()
	_states.clear()


# --- helpers --------------------------------------------------------------------------------------------------------

func _make() -> DriveState:
	var state: DriveState = DriveState.create(Fixtures.packed(KartDataLoader.CART_PATH))
	assert_object(state).is_not_null()
	_states.append(state)
	return state


## A driver row with the drift button held or released, no steer, no throttle (no drift can start at speed 0).
func _row(held: bool) -> PackedFloat32Array:
	var row: PackedFloat32Array = Fixtures.row(0.0, 0.0, 0.0)
	row[RaceLayout.DRIVER_DRIFT] = 1.0 if held else 0.0
	return row


## One drive step on road at speed 0.
func _step(state: DriveState, held: bool, grounded: bool = true, dt: float = DT) -> void:
	state.set_snapshot(0.0, grounded, Vector3.UP)
	state.drive(_row(held), Fixtures.ROAD_ID, dt)


## A grounded press (rising edge), then [param steps] grounded steps of [param dt] with the button held, then the takeoff copy.
func _press_then_take_off(state: DriveState, steps: int, dt: float = DT) -> void:
	_step(state, false)
	_step(state, true)
	for i in steps:
		_step(state, true, true, dt)
	state.take_air_events(true, false, 0.0, 0.0, false)


## AIR_STEPS airborne steps, then the landing copy with [param airtime] and [param hop_airborne].
func _fly_and_land(state: DriveState, airtime: float, hop_airborne: bool = false) -> void:
	for i in AIR_STEPS:
		_step(state, true, false)
	state.take_air_events(false, true, airtime, IMPACT, hop_airborne)


## The number of the next [param steps] grounded steps whose drive events hold [param bit].
func _count_events(state: DriveState, bit: int, steps: int) -> int:
	var n: int = 0
	for i in steps:
		_step(state, false)
		n += 1 if state.get_drive_events() & bit else 0
	return n


# --- AC-17: trick window --------------------------------------------------------------------------------------------

func test_press_0_30_s_before_takeoff_and_airtime_0_25_pays_0_7_on_landing() -> void:
	# Arrange: the press 18 ticks (0.30 s, the inclusive window bound) before the takeoff copy.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	assert_bool(state.is_trick_armed()).is_true()
	# Act: a 0.25 s flight (the inclusive airtime bound).
	_fly_and_land(state, AIRTIME_IN)
	# Assert
	assert_float(state.get_boost_time()).is_equal_approx(TRICK_BOOST, EXACT_SLACK)
	assert_bool(state.is_trick_armed()).is_false()


func test_press_0_30_s_pays_and_0_32_s_pays_nothing_at_a_0_02_s_step() -> void:
	# Arrange
	var on_time: DriveState = _make()
	var late: DriveState = _make()
	# Act
	_press_then_take_off(on_time, COARSE_STEPS_IN, COARSE_DT)
	_fly_and_land(on_time, AIRTIME_IN)
	_press_then_take_off(late, COARSE_STEPS_OUT, COARSE_DT)
	var late_armed: bool = late.is_trick_armed()
	_fly_and_land(late, AIRTIME_IN)
	# Assert
	assert_float(on_time.get_boost_time()).is_equal_approx(TRICK_BOOST, EXACT_SLACK)
	assert_bool(late_armed).is_false()
	assert_float(late.get_boost_time()).is_equal(0.0)


func test_one_tick_past_the_window_pays_nothing() -> void:
	# Arrange: 19 ticks (0.3167 s) at 60 Hz.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_OUT)
	# Act
	_fly_and_land(state, LONG_AIRTIME)
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_airtime_0_24_pays_nothing_and_disarms() -> void:
	# Arrange
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	# Act
	_fly_and_land(state, AIRTIME_OUT)
	# Assert (E-32): no boost, the arm cleared on landing.
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_bool(state.is_trick_armed()).is_false()


func test_a_press_in_the_air_does_not_arm_a_trick() -> void:
	# Arrange (E-11): a flight with no press; the button is pressed in the air and held through the landing.
	var state: DriveState = _make()
	_step(state, false)
	state.take_air_events(true, false, 0.0, 0.0, false)
	_step(state, false, false)
	_step(state, true, false)
	state.take_air_events(false, true, SHORT_AIRTIME, IMPACT, false)
	# Act: held on the ground (no rising edge there), then a takeoff well inside the window.
	_step(state, true)
	state.take_air_events(true, false, 0.0, 0.0, false)
	var armed: bool = state.is_trick_armed()
	_fly_and_land(state, LONG_AIRTIME)
	# Assert
	assert_bool(armed).is_false()
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_dt_0_steps_do_not_advance_the_since_hop_timer() -> void:
	# Arrange: the press 0.30 s before, then steps of dt = 0 (E-1: no timer moves).
	var state: DriveState = _make()
	_step(state, false)
	_step(state, true)
	for i in PRESS_TICKS_IN:
		_step(state, true)
	for i in ZERO_DT_STEPS:
		_step(state, true, true, 0.0)
	# Act
	state.take_air_events(true, false, 0.0, 0.0, false)
	# Assert: still inside the window.
	assert_bool(state.is_trick_armed()).is_true()


# --- paid once, through the step 13 copy ----------------------------------------------------------------------------

func test_trick_pays_once_and_a_second_flight_without_a_press_pays_nothing() -> void:
	# Arrange: one paid trick, then the boost runs out.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	_fly_and_land(state, LONG_AIRTIME)
	var first_paid: float = state.get_boost_time()
	var first_events: int = _count_events(state, DriveState.DRIVE_EV_TRICK_BOOSTED, RUN_OUT_STEPS)
	# Act: a second takeoff and long landing with no new press (the button stays released on the ground).
	_step(state, false)
	state.take_air_events(true, false, 0.0, 0.0, false)
	_fly_and_land(state, LONG_AIRTIME)
	# Assert
	assert_float(first_paid).is_equal_approx(TRICK_BOOST, EXACT_SLACK)
	assert_int(first_events).is_equal(1)
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_int(_count_events(state, DriveState.DRIVE_EV_TRICK_BOOSTED, PAD_TICKS)).is_equal(0)


func test_a_second_landing_copy_without_a_takeoff_pays_nothing() -> void:
	# Arrange: a paid trick, the boost run out.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	_fly_and_land(state, LONG_AIRTIME)
	_count_events(state, DriveState.DRIVE_EV_TRICK_BOOSTED, RUN_OUT_STEPS)
	# Act: another landing copy.
	state.take_air_events(false, true, LONG_AIRTIME, IMPACT, false)
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_a_hop_only_flight_pays_nothing() -> void:
	# Arrange: armed inside the window.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	# Act: a long flight that a hop alone started (ADR-0003 section 3).
	_fly_and_land(state, LONG_AIRTIME, true)
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_bool(state.is_trick_armed()).is_false()
	assert_int(_count_events(state, DriveState.DRIVE_EV_TRICK_BOOSTED, PAD_TICKS)).is_equal(0)


func test_a_landing_forgets_the_press() -> void:
	# Arrange: armed, then a short flight that pays nothing.
	var state: DriveState = _make()
	_press_then_take_off(state, 0)
	_fly_and_land(state, SHORT_AIRTIME)
	# Act: a takeoff on the very next grounded step, the button still held (frozen: `_since_hop = INF` on landing).
	_step(state, true)
	state.take_air_events(true, false, 0.0, 0.0, false)
	# Assert
	assert_bool(state.is_trick_armed()).is_false()


func test_the_trick_event_is_reported_by_the_next_step_only() -> void:
	# Arrange
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	# Act
	_fly_and_land(state, LONG_AIRTIME)
	var at_copy: int = state.get_drive_events()
	_step(state, false)
	var next_step: int = state.get_drive_events()
	_step(state, false)
	# Assert: the copy raises a pending bit; the next step reports it, the one after does not.
	assert_int(at_copy & DriveState.DRIVE_EV_TRICK_BOOSTED).is_equal(0)
	assert_int(next_step).is_equal(DriveState.DRIVE_EV_TRICK_BOOSTED)
	assert_int(state.get_drive_events()).is_equal(0)


func test_the_trick_boost_merges_by_max() -> void:
	# Arrange (E-19): a 1.6 s boost running at the landing.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	for i in AIR_STEPS:
		_step(state, true, false)
	state.grant_boost(LONG_BOOST)
	# Act
	state.take_air_events(false, true, LONG_AIRTIME, IMPACT, false)
	# Assert: the longer boost stays (not 2.3); the trick still counts as paid.
	assert_float(state.get_boost_time()).is_equal_approx(LONG_BOOST, EXACT_SLACK)
	assert_int(_count_events(state, DriveState.DRIVE_EV_TRICK_BOOSTED, 1)).is_equal(1)


func test_the_landing_payload_is_kept() -> void:
	# Arrange
	var state: DriveState = _make()
	# Act
	state.take_air_events(false, true, LONG_AIRTIME, IMPACT, true)
	# Assert
	assert_float(state.get_last_land_airtime()).is_equal(LONG_AIRTIME)
	assert_float(state.get_last_land_impact()).is_equal(IMPACT)
	assert_bool(state.get_last_land_hop_airborne()).is_true()


func test_reset_disarms_the_trick() -> void:
	# Arrange: armed (a respawn mid-air).
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	# Act
	state.reset()
	state.take_air_events(false, true, LONG_AIRTIME, IMPACT, false)
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_bool(state.is_trick_armed()).is_false()


# --- AC-18: pads ----------------------------------------------------------------------------------------------------

func test_pad_on_3_consecutive_ticks_refreshes_the_boost_each_tick_and_emits_pad_boosted_once() -> void:
	# Arrange
	var state: DriveState = _make()
	var refreshed: Array[float] = []
	var counted_down: Array[float] = []
	var events: int = 0
	# Act: per tick, the drive step then the step 13 pad copy, 3 ticks on the pad.
	for i in PAD_TICKS:
		_step(state, false)
		counted_down.append(state.get_boost_time())
		events += 1 if state.get_drive_events() & DriveState.DRIVE_EV_PAD_BOOSTED else 0
		state.take_pad(true, true, PAD_SECONDS)
		refreshed.append(state.get_boost_time())
	_step(state, false)
	events += 1 if state.get_drive_events() & DriveState.DRIVE_EV_PAD_BOOSTED else 0
	# Assert: every copy sets the boost back to the pad time after the step counted it down; one event.
	for i in PAD_TICKS:
		assert_float(refreshed[i]).is_equal_approx(PAD_SECONDS, EXACT_SLACK)
	for i in range(1, PAD_TICKS):
		assert_float(counted_down[i]).is_equal_approx(PAD_SECONDS - DT, EXACT_SLACK)
	assert_int(events).is_equal(1)


func test_leaving_and_reentering_a_pad_emits_pad_boosted_again() -> void:
	# Arrange: on the pad, then a grounded tick off it.
	var state: DriveState = _make()
	state.take_pad(true, true, PAD_SECONDS)
	var first: int = _count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)
	state.take_pad(true, false, PAD_SECONDS)
	var off: int = _count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)
	# Act
	state.take_pad(true, true, PAD_SECONDS)
	# Assert
	assert_int(first).is_equal(1)
	assert_int(off).is_equal(0)
	assert_int(_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)).is_equal(1)


func test_airborne_over_a_pad_neither_refreshes_nor_forgets_the_pad() -> void:
	# Arrange: on the pad, its event reported.
	var state: DriveState = _make()
	state.take_pad(true, true, PAD_SECONDS)
	_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)
	# Act (E-20): an airborne copy over the pad, then a grounded copy back on it.
	_step(state, false, false)
	state.take_pad(false, true, PAD_SECONDS)
	var airborne_boost: float = state.get_boost_time()
	state.take_pad(true, true, PAD_SECONDS)
	# Assert: no refresh in the air (two countdowns since the pad), and no second event on landing on the same pad.
	assert_float(airborne_boost).is_equal_approx(PAD_SECONDS - DT - DT, EXACT_SLACK)
	assert_float(state.get_boost_time()).is_equal_approx(PAD_SECONDS, EXACT_SLACK)
	assert_int(_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)).is_equal(0)


func test_the_pad_boost_merges_by_max() -> void:
	# Arrange (E-19): a 1.6 s boost running.
	var state: DriveState = _make()
	state.grant_boost(LONG_BOOST)
	# Act
	state.take_pad(true, true, PAD_SECONDS)
	# Assert: the longer boost stays; the pad entry is still reported.
	assert_float(state.get_boost_time()).is_equal_approx(LONG_BOOST, EXACT_SLACK)
	assert_int(_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)).is_equal(1)


func test_reset_clears_the_on_pad_flag() -> void:
	# Arrange: on a pad, event reported.
	var state: DriveState = _make()
	state.take_pad(true, true, PAD_SECONDS)
	_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)
	# Act: a respawn onto the pad.
	state.reset()
	state.take_pad(true, true, PAD_SECONDS)
	# Assert
	assert_int(_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)).is_equal(1)


# --- refusals -------------------------------------------------------------------------------------------------------

func test_unbuilt_state_refuses_every_trick_and_pad_method() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	var void_calls: Array[Callable] = [
		func() -> void: state.take_air_events(true, true, LONG_AIRTIME, IMPACT, false),
		func() -> void: state.take_pad(true, true, PAD_SECONDS),
	]
	var getters: Array[Array] = [
		[func() -> void: state.is_trick_armed(), UNBUILT_BOOL],
		[func() -> void: state.get_last_land_airtime(), UNBUILT_FLOAT],
		[func() -> void: state.get_last_land_impact(), UNBUILT_FLOAT],
		[func() -> void: state.get_last_land_hop_airborne(), UNBUILT_BOOL],
	]
	# Act / Assert
	for call in void_calls:
		await assert_error(call).is_push_error(UNBUILT)
	for getter in getters:
		await assert_error(getter[0]).is_push_error(getter[1])


func test_bad_copy_values_are_refused_and_change_nothing() -> void:
	# Arrange: armed inside the window.
	var state: DriveState = _make()
	_press_then_take_off(state, PRESS_TICKS_IN)
	# Act / Assert: a NaN or negative airtime, a negative impact and a NaN or negative pad time are refused.
	await assert_error(func() -> void: state.take_air_events(false, true, NAN, IMPACT, false)).is_push_error("Condition \"p_landed && (!std::isfinite(p_airtime) || p_airtime < 0.0)\" is true.")
	await assert_error(func() -> void: state.take_air_events(false, true, -LONG_AIRTIME, IMPACT, false)).is_push_error("Condition \"p_landed && (!std::isfinite(p_airtime) || p_airtime < 0.0)\" is true.")
	await assert_error(func() -> void: state.take_air_events(false, true, LONG_AIRTIME, -IMPACT, false)).is_push_error("Condition \"p_landed && (!std::isfinite(p_impact) || p_impact < 0.0)\" is true.")
	await assert_error(func() -> void: state.take_pad(true, true, NAN)).is_push_error("Condition \"p_on_pad && (!std::isfinite(p_seconds) || p_seconds < 0.0)\" is true.")
	await assert_error(func() -> void: state.take_pad(true, true, -PAD_SECONDS)).is_push_error("Condition \"p_on_pad && (!std::isfinite(p_seconds) || p_seconds < 0.0)\" is true.")
	assert_bool(state.is_trick_armed()).is_true()
	assert_float(state.get_boost_time()).is_equal(0.0)


func test_values_a_copy_does_not_read_are_not_checked() -> void:
	# Arrange (story 019 review LP3): a pad entry reported, and a grounded press.
	var state: DriveState = _make()
	state.take_pad(true, true, PAD_SECONDS)
	_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)
	_step(state, true)
	# Act / Assert: a takeoff-only copy with a NaN airtime and a negative impact, and an off-pad copy with a NaN pad time,
	# are accepted and applied.
	await assert_error(func() -> void: state.take_air_events(true, false, NAN, -IMPACT, false)).is_success()
	await assert_error(func() -> void: state.take_pad(true, false, NAN)).is_success()
	assert_bool(state.is_trick_armed()).is_true()
	assert_float(state.get_last_land_airtime()).is_equal(0.0)
	state.take_pad(true, true, PAD_SECONDS)
	assert_int(_count_events(state, DriveState.DRIVE_EV_PAD_BOOSTED, 1)).is_equal(1)
