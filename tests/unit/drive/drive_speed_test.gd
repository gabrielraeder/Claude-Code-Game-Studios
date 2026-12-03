extends GdUnitTestSuite
## Core-rebuild story 011: the native DriveState speed law, boost cap and floor surfaces, against the core Cart and Bike
## forks and the core SurfaceSet, dt = 1/60.
##
## Story acceptance criteria -> GDD source -> tests:
##   Acceleration (Driving and Drift AC-1)
##       test_cart_full_throttle_from_rest_reaches_26_at_1_857_s, test_bike_full_throttle_from_rest_reaches_24_96_at_1_371_s
##   Boost cap and decay (AC-2, AC-3)
##       test_cart_boost_from_26_reaches_35_1_in_0_217_s_without_throttle, test_boost_never_exceeds_the_boosted_cap_cart_and_bike,
##       test_cart_boost_end_returns_to_26_in_0_506_s_monotonically
##   Floor surfaces (AC-4)
##       test_cart_on_grass_settles_at_14_158, test_cart_on_mud_settles_at_10_211
##   No slope gravity (AC-5)
##       test_target_speed_on_a_10_degree_slope_snapshot_equals_flat_output
##   Determinism (AC-22): test_two_runs_give_bit_identical_intent_streams
## Plus: surface rules (test_entering_grass_*, test_boost_on_grass_* for E-18, test_boost_ending_on_grass_* for E-17,
## test_equal_base_and_surface_caps_* for the cap tie, test_neutral_*, test_unknown_surface_* for E-16), edge cases
## (test_air_*, test_zero_dt_*), data (test_packed_surface_*, test_validate_*), and the factory and guards (test_create_*,
## test_unbuilt_*, test_dispose_*).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## "+/- 1 tick" of the GDD, plus float accumulation.
const TICK_TOLERANCE: float = DT + 1e-6
## Rounding slack for "never exceeds".
const CAP_SLACK: float = 1e-9
## AC-1 numbers.
const CART_MAX: float = 26.0
const CART_FULL_TIME: float = 1.857
const BIKE_MAX: float = 24.96
const BIKE_FULL_TIME: float = 1.371
## AC-2 and AC-3 numbers.
const CART_BOOST_CAP: float = 35.1
const BIKE_BOOST_CAP: float = 33.696
const CART_BOOST_RISE_TIME: float = 0.217
const CART_BOOST_FALL_TIME: float = 0.506
## AC-4 numbers.
const GRASS_SETTLED: float = 14.158
const MUD_SETTLED: float = 10.211
const SETTLED_TOLERANCE: float = 0.01
## Entering grass at 26 m/s: the GDD upper bound of the ease-down.
## Exact tick goldens measured with the native build (the +/- 1 tick criteria above bracket them).
const CART_FULL_TICK: int = 112
const BIKE_FULL_TICK: int = 83
const CART_BOOST_RISE_TICK: int = 13
const CART_BOOST_FALL_TICK: int = 31
## Bike boost rise from 24.96 to 33.696 (GDD 4.2 worked example).
const BIKE_BOOST_RISE_TIME: float = 0.160
## First-tick drop entering grass at 26 m/s: surface_decel 14 m/s2 and grass drag (26 -> 25.5103). With the vehicle's
## overspeed_decel (18) the drop would be 0.5557, so this pins which decel is read.
const GRASS_FIRST_DROP: float = 0.4897
const FIRST_DROP_TOLERANCE: float = 0.001
## Float slack (m/s) between a step this suite computes in GDScript and the same step computed natively (std::exp may
## differ from GDScript's exp in the last bits). Far below one tick of any decel in the GDD.
const DECEL_STEP_SLACK: float = 1e-6
## First-tick drop of a road overspeed from 35.1 with throttle held: overspeed_decel 18 m/s2 / 60.
const ROAD_FIRST_DROP: float = 0.3
## Coast from top speed to 0 with no input (GDD 4.2, Cart).
const CART_COAST_TIME: float = 5.2
## Boost seconds that end well inside a run.
const SHORT_BOOST: float = 0.5
const NO_COAST_TICKS: int = 50
const AFTER_BOOST_TICKS: int = 150
## Inputs beyond the legal range (the drive stage clamps them).
const OVER_RANGE: float = 3.0
## The stream of the determinism tests: steer phase per tick, throttle dropped every Nth tick, braking every Nth tick,
## the surface changing every SURFACE_SPAN ticks, air every Nth tick, and one boost grant at BOOST_AT.
const STEER_PHASE_PER_TICK: float = 0.1
const THROTTLE_DROP_EVERY: int = 7
const BRAKE_EVERY: int = 11
const BRAKE_AMOUNT: float = 0.5
const SURFACE_SPAN: int = 50
const AIR_EVERY: int = 13
const BOOST_AT: int = 200
const STREAM_BOOST: float = 1.0
const GRASS_ENTRY_UPPER_BOUND: float = 0.84
## Largest speed drop (m/s) one tick of the grass ease-down may show (not a snap).
const MAX_EASE_DROP: float = 0.5
## The text the engine reports for a refused call on an unbuilt object: void methods, then each return type.
const UNBUILT: String = "Condition \"!built\" is true."
const UNBUILT_FLOAT: String = "Condition \"!built\" is true. Returning: 0.0"
const UNBUILT_BOOL: String = "Condition \"!built\" is true. Returning: false"
const UNBUILT_INT: String = "Condition \"!built\" is true. Returning: 0"
const UNBUILT_ARRAY: String = "Condition \"!built\" is true. Returning: PackedFloat64Array()"
## A boost long enough that it never ends inside a test.
const LONG_BOOST: float = 100.0
const RUN_TICKS: int = 600
## Brake from top speed to 0 (GDD 4.2 worked example, Cart).
const CART_BRAKE_TIME: float = 0.8125
## Reverse limit of both vehicles.
const REVERSE_LIMIT: float = -8.0
## Tilt of the stub snapshot of AC-5, degrees.
const SLOPE_DEGREES: float = 10.0
## Cart grip on grass: 9.0 x 0.8.
const CART_GRASS_GRIP: float = 7.2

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


## One grounded drive tick: feeds [param speed] as the snapshot speed, steps, and returns the target speed. On a flat road the
## body gives the intent's target speed back as the next snapshot speed, so a caller feeds the result in again.
func _tick(state: DriveState, speed: float, input_row: PackedFloat32Array, surface: int) -> float:
	state.set_snapshot(speed, true, Vector3.UP)
	state.drive(input_row, surface, DT)
	return state.get_target_speed()


## Runs [param ticks] grounded ticks from [param start]; returns {"speed": last, "max": largest, "first_tick": first tick
## (1-based) whose speed reached [param goal] within CAP_SLACK, or -1}.
func _run(state: DriveState, start: float, input_row: PackedFloat32Array, surface: int, ticks: int, goal: float) -> Dictionary:
	var speed: float = start
	var largest: float = start
	var first_tick: int = -1
	for i in ticks:
		speed = _tick(state, speed, input_row, surface)
		largest = maxf(largest, speed)
		if first_tick < 0 and speed >= goal - CAP_SLACK:
			first_tick = i + 1
	return {"speed": speed, "max": largest, "first_tick": first_tick}


func _assert_reaches(path: String, top: float, expected_time: float, golden_tick: int) -> void:
	# Arrange
	var state: DriveState = _make(path)
	# Act
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, top)
	# Assert
	assert_bool(result["first_tick"] > 0).is_true()
	assert_float(result["first_tick"] * DT).is_equal_approx(expected_time, TICK_TOLERANCE)
	assert_int(result["first_tick"]).is_equal(golden_tick)
	assert_bool(result["max"] <= top + CAP_SLACK).is_true()
	assert_float(result["speed"]).is_equal_approx(top, CAP_SLACK)


func _assert_boost_never_exceeds(path: String, boosted_cap: float) -> void:
	# Arrange
	var state: DriveState = _make(path)
	state.grant_boost(LONG_BOOST)
	# Act
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, boosted_cap)
	# Assert
	assert_bool(result["max"] <= boosted_cap + CAP_SLACK).is_true()
	assert_float(result["speed"]).is_equal_approx(boosted_cap, CAP_SLACK)


# --- AC-1 ---------------------------------------------------------------------------------------------------------

func test_cart_full_throttle_from_rest_reaches_26_at_1_857_s() -> void:
	_assert_reaches(KartDataLoader.CART_PATH, CART_MAX, CART_FULL_TIME, CART_FULL_TICK)


func test_bike_full_throttle_from_rest_reaches_24_96_at_1_371_s() -> void:
	_assert_reaches(KartDataLoader.BIKE_PATH, BIKE_MAX, BIKE_FULL_TIME, BIKE_FULL_TICK)


# --- AC-2 and AC-3 --------------------------------------------------------------------------------------------------

func test_cart_boost_from_26_reaches_35_1_in_0_217_s_without_throttle() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LONG_BOOST)
	# Act: throttle 0, so the push is the boost's alone.
	var result: Dictionary = _run(state, CART_MAX, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, CART_BOOST_CAP)
	# Assert
	assert_bool(result["first_tick"] > 0).is_true()
	assert_float(result["first_tick"] * DT).is_equal_approx(CART_BOOST_RISE_TIME, TICK_TOLERANCE)
	assert_int(result["first_tick"]).is_equal(CART_BOOST_RISE_TICK)
	assert_bool(result["max"] <= CART_BOOST_CAP + CAP_SLACK).is_true()


func test_boost_never_exceeds_the_boosted_cap_cart_and_bike() -> void:
	_assert_boost_never_exceeds(KartDataLoader.CART_PATH, CART_BOOST_CAP)
	_assert_boost_never_exceeds(KartDataLoader.BIKE_PATH, BIKE_BOOST_CAP)


func test_cart_boost_end_returns_to_26_in_0_506_s_monotonically() -> void:
	# Arrange: 35.1 m/s, no boost, throttle held (the GDD example: coast drag only acts with no throttle).
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var speed: float = CART_BOOST_CAP
	var first_tick: int = -1
	var previous: float = speed
	var monotonic: bool = true
	# Act
	for i in RUN_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID)
		monotonic = monotonic and speed <= previous
		previous = speed
		if first_tick < 0 and speed <= CART_MAX + CAP_SLACK:
			first_tick = i + 1
	# Assert
	assert_bool(monotonic).is_true()
	assert_bool(first_tick > 0).is_true()
	assert_float(first_tick * DT).is_equal_approx(CART_BOOST_FALL_TIME, TICK_TOLERANCE)
	assert_int(first_tick).is_equal(CART_BOOST_FALL_TICK)
	assert_float(speed).is_equal_approx(CART_MAX, CAP_SLACK)


# --- AC-4 ---------------------------------------------------------------------------------------------------------

func test_cart_on_grass_settles_at_14_158() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"), RUN_TICKS, 0.0)
	assert_float(result["speed"]).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)


func test_cart_on_mud_settles_at_10_211() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"mud"), RUN_TICKS, 0.0)
	assert_float(result["speed"]).is_equal_approx(MUD_SETTLED, SETTLED_TOLERANCE)


func test_grass_grip_is_the_vehicle_grip_times_the_surface_multiplier() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	_tick(state, CART_MAX, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"))
	assert_float(state.get_grip()).is_equal_approx(CART_GRASS_GRIP, CAP_SLACK)


# --- AC-5 ---------------------------------------------------------------------------------------------------------

func _assert_slope_equals_flat(start: float, throttle: float, boost: float) -> void:
	# Arrange: two states, one fed a flat up, one a 10 degree tilted up (a slope rising along -Z).
	var flat: DriveState = _make(KartDataLoader.CART_PATH)
	var slope: DriveState = _make(KartDataLoader.CART_PATH)
	if boost > 0.0:
		flat.grant_boost(boost)
		slope.grant_boost(boost)
	var tilted: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(SLOPE_DEGREES))
	var flat_speed: float = start
	var slope_speed: float = start
	# Act / Assert: every tick is exactly equal, uphill or not (the body owns slope gravity).
	for i in RUN_TICKS:
		flat.set_snapshot(flat_speed, true, Vector3.UP)
		flat.drive(Fixtures.row(0.0, throttle, 0.0), Fixtures.ROAD_ID, DT)
		slope.set_snapshot(slope_speed, true, tilted)
		slope.drive(Fixtures.row(0.0, throttle, 0.0), Fixtures.ROAD_ID, DT)
		flat_speed = flat.get_target_speed()
		slope_speed = slope.get_target_speed()
		assert_float(slope_speed).is_equal(flat_speed)


func test_target_speed_on_a_10_degree_slope_snapshot_equals_flat_output() -> void:
	_assert_slope_equals_flat(0.0, 1.0, 0.0)


func test_target_speed_on_a_slope_equals_flat_at_throttle_0_at_the_cap_and_boosting() -> void:
	_assert_slope_equals_flat(CART_MAX / 2.0, 0.0, 0.0)
	_assert_slope_equals_flat(CART_MAX, 1.0, 0.0)
	_assert_slope_equals_flat(CART_MAX, 0.0, LONG_BOOST)


# --- AC-22 --------------------------------------------------------------------------------------------------------

## The intent rows of one scripted stream (steering, dropped throttle, braking, changing surface, air ticks, one boost).
func _stream(state: DriveState, ids: Array[int]) -> Array:
	var rows: Array = []
	var speed: float = 0.0
	for i in RUN_TICKS:
		var throttle: float = 0.0 if i % THROTTLE_DROP_EVERY == 0 else 1.0
		var brake: float = BRAKE_AMOUNT if i % BRAKE_EVERY == 0 else 0.0
		var input_row: PackedFloat32Array = Fixtures.row(sin(i * STEER_PHASE_PER_TICK), throttle, brake)
		var surface: int = ids[floori(float(i) / SURFACE_SPAN) % ids.size()]
		if i == BOOST_AT:
			state.grant_boost(STREAM_BOOST)
		state.set_snapshot(speed, i % AIR_EVERY != 0, Vector3.UP)
		state.drive(input_row, surface, DT)
		speed = state.get_target_speed()
		rows.append(state.get_intent_row())
	return rows


func test_two_runs_and_a_reset_replay_give_bit_identical_intent_streams() -> void:
	# Arrange
	var ids: Array[int] = [Fixtures.ROAD_ID, Fixtures.surface_id(&"grass"), Fixtures.surface_id(&"mud"), Fixtures.surface_id(&"slick")]
	var first: DriveState = _make(KartDataLoader.BIKE_PATH)
	var second: DriveState = _make(KartDataLoader.BIKE_PATH)
	# Act
	var stream_a: Array = _stream(first, ids)
	var stream_b: Array = _stream(second, ids)
	first.reset()
	var stream_c: Array = _stream(first, ids)
	# Assert: two objects, and one object after reset(), agree on every tick.
	assert_int(stream_a.size()).is_equal(RUN_TICKS)
	for i in RUN_TICKS:
		assert_array(stream_b[i]).is_equal(stream_a[i])
		assert_array(stream_c[i]).is_equal(stream_a[i])


# --- surfaces (GDD 3.1.2, 3.1.7, E-16, E-17, E-18) ---------------------------------------------------------------------

func test_entering_grass_at_26_eases_down_within_the_gdd_bound_never_snapping() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var speed: float = CART_MAX
	var previous: float = speed
	var largest_drop: float = 0.0
	var first_drop: float = -1.0
	var reached: int = -1
	# Act
	for i in RUN_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"))
		if i == 0:
			first_drop = previous - speed
		largest_drop = maxf(largest_drop, previous - speed)
		previous = speed
		if reached < 0 and speed <= Fixtures.CART_GRASS_CAP + Fixtures.CAP_REACHED_TOLERANCE:
			reached = i + 1
	# Assert: the ease is gradual (surface_decel 14 m/s2 plus grass drag: 0.49 m/s the first tick, a snap would be 11.7)
	# and ends inside 0.84 s.
	assert_bool(reached > 0).is_true()
	assert_float(reached * DT).is_less_equal(GRASS_ENTRY_UPPER_BOUND + DT)
	assert_float(largest_drop).is_less(MAX_EASE_DROP)
	assert_float(first_drop).is_equal_approx(GRASS_FIRST_DROP, FIRST_DROP_TOLERANCE)


func test_boost_on_grass_lifts_the_surface_cap_and_drag() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LONG_BOOST)
	var result: Dictionary = _run(state, CART_MAX, Fixtures.row(0.0, 0.0, 0.0), Fixtures.surface_id(&"grass"), RUN_TICKS, CART_BOOST_CAP)
	assert_float(result["speed"]).is_equal_approx(CART_BOOST_CAP, CAP_SLACK)


func test_boost_ending_on_grass_eases_down_at_surface_decel_and_settles_at_14_158() -> void:
	# Arrange: GDD E-17. The Cart at the boosted cap on grass, throttle held, a short boost that ends inside the run.
	var grass: SurfaceType = Fixtures.surface_set().type_of(&"grass")
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(SHORT_BOOST)
	var speed: float = CART_BOOST_CAP
	var previous: float = speed
	var within_one_step: bool = true
	# Act
	for i in RUN_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"))
		# The fastest legal fall: one surface_decel step toward the cap, then the grass drag that resumes with the cap.
		var slowest: float = (previous - grass.surface_decel * DT) * exp(-grass.drag * DT)
		within_one_step = within_one_step and speed >= slowest - DECEL_STEP_SLACK
		previous = speed
	# Assert: never faster than surface_decel (no snap, not overspeed_decel), settled on the grass speed, boost over.
	assert_bool(within_one_step).is_true()
	assert_float(speed).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_bool(state.is_boosting()).is_false()


func test_equal_base_and_surface_caps_ease_down_at_the_surface_decel() -> void:
	# Arrange: boosting on grass with boost_ignores 0 and boost_speed_mult equal to grass max_speed_frac, so the base cap
	# equals the surface cap (14.3) exactly. The tie goes to the surface (frozen kart_sim.gd `cap >= surface_cap`).
	var state: DriveState = DriveState.create(Fixtures.packed_equal_cap(KartDataLoader.CART_PATH, &"grass"))
	assert_object(state).is_not_null()
	_states.append(state)
	state.grant_boost(LONG_BOOST)
	# Act: one tick from 26 m/s, above the tied cap, throttle held.
	var after_one: float = _tick(state, CART_MAX, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"))
	# Assert: still boosting, and the drop is surface_decel's (0.4897 with drag); overspeed_decel would give 0.5557.
	assert_bool(state.is_boosting()).is_true()
	assert_float(CART_MAX - after_one).is_equal_approx(GRASS_FIRST_DROP, FIRST_DROP_TOLERANCE)


func test_neutral_surfaces_behave_as_road() -> void:
	# Arrange / Act / Assert: boost_pad and trick_ramp are neutral rows, so a run on them equals the run on the road.
	var road: Dictionary = _run(_make(KartDataLoader.CART_PATH), 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, CART_MAX)
	for kind in [&"boost_pad", &"trick_ramp"]:
		var other: Dictionary = _run(_make(KartDataLoader.CART_PATH), 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(kind), RUN_TICKS, CART_MAX)
		assert_int(other["first_tick"]).is_equal(road["first_tick"])
		assert_float(other["speed"]).is_equal(road["speed"])


func test_unknown_surface_id_reads_as_road_and_is_counted() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var known: DriveState = _make(KartDataLoader.CART_PATH)
	# Act: id 200 is in range but not in the set; id -3 and 999 are out of range.
	var unknown_speed: float = 0.0
	var road_speed: float = 0.0
	for id in [200, -3, 999]:
		unknown_speed = _tick(state, unknown_speed, Fixtures.row(0.0, 1.0, 0.0), id)
		road_speed = _tick(known, road_speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID)
	# Assert
	assert_float(unknown_speed).is_equal(road_speed)
	assert_int(state.get_unknown_surface_count()).is_equal(3)
	assert_int(known.get_unknown_surface_count()).is_equal(0)


# --- the rest of the speed law (GDD 4.2 worked examples) ---------------------------------------------------------------

func test_cart_brake_from_top_speed_reaches_0_in_0_8125_s() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var speed: float = CART_MAX
	var ticks: int = 0
	while speed > 0.0 and ticks < RUN_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 0.0, 1.0), Fixtures.ROAD_ID)
		ticks += 1
	assert_float(ticks * DT).is_equal_approx(CART_BRAKE_TIME, TICK_TOLERANCE)


func test_holding_brake_reverses_and_stops_at_the_reverse_limit() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 0.0, 1.0), Fixtures.ROAD_ID, RUN_TICKS, 0.0)
	assert_float(result["speed"]).is_equal(REVERSE_LIMIT)


func test_air_keeps_the_snapshot_speed_and_gives_no_grip() -> void:
	# Arrange / Act: airborne above the grass cap with full throttle, on grass.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.set_snapshot(Fixtures.SPEED_BETWEEN_CAPS, false, Vector3.UP)
	state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"), DT)
	# Assert
	assert_float(state.get_target_speed()).is_equal(Fixtures.SPEED_BETWEEN_CAPS)
	assert_float(state.get_grip()).is_equal(0.0)


func test_zero_dt_changes_no_speed_and_no_boost_timer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(1.0)
	state.set_snapshot(Fixtures.SPEED_BETWEEN_CAPS, true, Vector3.UP)
	# Act
	state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, 0.0)
	# Assert
	assert_float(state.get_target_speed()).is_equal(Fixtures.SPEED_BETWEEN_CAPS)
	assert_float(state.get_boost_time()).is_equal(1.0)


func test_boost_counts_down_by_dt_and_merges_by_max() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(1.2)
	state.grant_boost(0.5)
	assert_float(state.get_boost_time()).is_equal(1.2)
	_tick(state, 0.0, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID)
	assert_float(state.get_boost_time()).is_equal_approx(1.2 - DT, CAP_SLACK)
	assert_bool(state.is_boosting()).is_true()


func test_intent_passes_steer_and_throttle_minus_brake_through() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	_tick(state, CART_MAX, Fixtures.row(-0.5, 0.75, 0.25), Fixtures.ROAD_ID)
	assert_float(state.get_steer()).is_equal(-0.5)
	assert_float(state.get_throttle()).is_equal(0.5)
	# Story 016 (2026-12-03) added the grounded steering yaw: a right steer now turns right (drive_steer_test.gd pins the values).
	assert_bool(state.get_yaw_rate() < 0.0).is_true()


# --- data: the packed surfaces (validated natively) --------------------------------------------------------------------

func test_packed_surface_layout_matches_the_native_table() -> void:
	# Arrange
	var set: SurfaceSet = Fixtures.surface_set()
	var packed: Dictionary = set.pack_native()
	# Assert: names, stride, schema and id limit are the same on both sides.
	assert_array(Array(DriveState.surface_row_keys())).is_equal(SurfaceType.NATIVE_ROW_KEYS)
	assert_int(DriveState.SURFACE_ROW_STRIDE).is_equal(SurfaceType.NATIVE_ROW_KEYS.size())
	assert_int(DriveState.SURFACE_SCHEMA_VERSION).is_equal(SurfaceSet.NATIVE_SCHEMA_VERSION)
	assert_int(DriveState.MAX_SURFACE_ID).is_equal(SurfaceSet.MAX_ID)
	assert_int(DriveState.ROAD_SURFACE_ID).is_equal(set.type_of(&"road").id)
	assert_int((packed["rows"] as PackedFloat64Array).size()).is_equal((packed["ids"] as PackedInt32Array).size() * DriveState.SURFACE_ROW_STRIDE)
	assert_int(DriveState.INTENT_ROW_STRIDE).is_equal(KartDataCheck.intent_field_names().size())


func test_packed_grass_row_holds_the_core_values() -> void:
	# Arrange
	var grass: SurfaceType = Fixtures.surface_set().type_of(&"grass")
	# Act
	var row: PackedFloat64Array = grass.pack_native()
	# Assert: 0.55 cap share, 0.6 drag, 0.8 grip (GDD 3.2 surface table); drift not allowed, boost ignores it.
	assert_float(row[SurfaceType.NATIVE_ROW_KEYS.find("max_speed_frac")]).is_equal(grass.max_speed_frac)
	assert_float(row[SurfaceType.NATIVE_ROW_KEYS.find("drag")]).is_equal(grass.drag)
	assert_float(row[SurfaceType.NATIVE_ROW_KEYS.find("drift_allowed")]).is_equal(0.0)
	assert_float(row[SurfaceType.NATIVE_ROW_KEYS.find("boost_ignores")]).is_equal(1.0)


## A deep copy of [param good] whose packed surface array [param key] has [param value] at [param index].
func _mutated(good: Dictionary, key: String, index: int, value: Variant) -> Dictionary:
	var copy: Dictionary = good.duplicate(true)
	var packed_array: Variant = copy["surfaces"][key]
	packed_array[index] = value
	copy["surfaces"][key] = packed_array
	return copy


func test_validate_accepts_the_core_data_and_names_each_problem() -> void:
	# Arrange
	var good: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	var cases: Array[Array] = []
	var extra: Dictionary = good.duplicate(true)
	extra["extra"] = 1
	cases.append([extra, "extra"])
	var missing: Dictionary = good.duplicate(true)
	missing.erase("surfaces")
	cases.append([missing, "surfaces"])
	var schema: Dictionary = good.duplicate(true)
	schema["surfaces"]["schema_version"] = 99
	cases.append([schema, "schema_version"])
	var duplicate_id: Dictionary = _mutated(good, "ids", 1, 0)
	cases.append([duplicate_id, "repeats id 0"])
	var no_road: Dictionary = _mutated(good, "ids", 0, 99)
	cases.append([no_road, "no id 0"])
	var bad_id: Dictionary = _mutated(good, "ids", 1, -1)
	cases.append([bad_id, "'ids'[1]"])
	var short_rows: Dictionary = good.duplicate(true)
	short_rows["surfaces"]["rows"] = PackedFloat64Array([1.0])
	cases.append([short_rows, "'rows'"])
	var nan_value: Dictionary = _mutated(good, "rows", SurfaceType.NATIVE_ROW_KEYS.find("drag"), NAN)
	cases.append([nan_value, "'drag' is not finite"])
	var bad_flag: Dictionary = _mutated(good, "rows", SurfaceType.NATIVE_ROW_KEYS.find("drift_allowed"), 0.5)
	cases.append([bad_flag, "'drift_allowed'"])
	var zero_cap: Dictionary = _mutated(good, "rows", SurfaceType.NATIVE_ROW_KEYS.find("max_speed_frac"), 0.0)
	cases.append([zero_cap, "'max_speed_frac'"])
	# Act / Assert
	assert_str(DriveState.validate_packed(good)).is_empty()
	for c in cases:
		assert_str(DriveState.validate_packed(c[0])).contains(c[1])


# --- factory and guards ---------------------------------------------------------------------------------------------

func test_create_with_an_unknown_key_returns_null() -> void:
	# Arrange
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	packed["extra"] = 1
	# Act / Assert
	var made: Array = []
	await assert_error(func() -> void: made.append(DriveState.create(packed))).is_push_error("Method/function failed. Returning: Ref<DriveState>()")
	assert_object(made[0]).is_null()


func test_dispose_is_idempotent_and_refuses_later_calls() -> void:
	# Arrange
	var state: DriveState = DriveState.create(Fixtures.packed(KartDataLoader.CART_PATH))
	# Act
	state.dispose()
	state.dispose()
	# Assert: no error from the second dispose; a drive step is refused.
	assert_bool(state.is_built()).is_false()
	await assert_error(func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, DT)).is_push_error("Condition \"!built\" is true.")


func test_unbuilt_state_refuses_reset_and_dispose_stays_silent() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	# Act / Assert
	assert_bool(state.is_built()).is_false()
	state.dispose()
	await assert_error(func() -> void: state.reset()).is_push_error("Condition \"!built\" is true.")


func test_drive_refuses_a_wrong_row_size_and_a_negative_dt() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.set_snapshot(10.0, true, Vector3.UP)
	# Act / Assert: refused, state untouched.
	await assert_error(func() -> void: state.drive(PackedFloat32Array([0.0, 1.0]), Fixtures.ROAD_ID, DT)).is_push_error("Condition \"p_input_row.size() != rl::DRIVER_STRIDE\" is true.")
	await assert_error(func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, -DT)).is_push_error("Condition \"!std::isfinite(p_dt) || p_dt < 0.0\" is true.")
	assert_float(state.get_target_speed()).is_equal(0.0)


# --- more of the speed law (LP review gaps) -------------------------------------------------------------------------

func test_road_overspeed_first_tick_drops_by_overspeed_decel() -> void:
	# Arrange: 35.1 on road with throttle held, no boost: the vehicle's overspeed_decel (18 m/s2) is the rate in force.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act
	var after_one: float = _tick(state, CART_BOOST_CAP, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID)
	# Assert
	assert_float(CART_BOOST_CAP - after_one).is_equal_approx(ROAD_FIRST_DROP, CAP_SLACK * 1e3)


func test_cart_coasts_from_26_to_0_in_5_2_s_with_no_input() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var speed: float = CART_MAX
	var ticks: int = 0
	while speed > 0.0 and ticks < RUN_TICKS * 2:
		speed = _tick(state, speed, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID)
		ticks += 1
	assert_float(ticks * DT).is_equal_approx(CART_COAST_TIME, TICK_TOLERANCE)
	assert_float(speed).is_equal(0.0)


func test_a_boost_with_throttle_0_never_coasts() -> void:
	# Arrange: below top speed, throttle and brake 0, boosting: coast drag must not act, the boost push raises the speed
	# every tick.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LONG_BOOST)
	var speed: float = Fixtures.SPEED_BETWEEN_CAPS
	for i in NO_COAST_TICKS:
		var next: float = _tick(state, speed, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID)
		assert_bool(next > speed or next == CART_BOOST_CAP).is_true()
		speed = next


func test_out_of_range_inputs_are_clamped() -> void:
	# Arrange / Act / Assert: throttle 3 acts as 1, throttle -3 as 0 (coast), steer +-3 reads +-1.
	var over: DriveState = _make(KartDataLoader.CART_PATH)
	var full: DriveState = _make(KartDataLoader.CART_PATH)
	assert_float(_tick(over, 0.0, Fixtures.row(0.0, OVER_RANGE, 0.0), Fixtures.ROAD_ID)).is_equal(_tick(full, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID))
	var under: DriveState = _make(KartDataLoader.CART_PATH)
	var none: DriveState = _make(KartDataLoader.CART_PATH)
	assert_float(_tick(under, CART_MAX, Fixtures.row(0.0, -OVER_RANGE, 0.0), Fixtures.ROAD_ID)).is_equal(_tick(none, CART_MAX, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID))
	_tick(over, 0.0, Fixtures.row(OVER_RANGE, 1.0, 0.0), Fixtures.ROAD_ID)
	assert_float(over.get_steer()).is_equal(1.0)
	_tick(over, 0.0, Fixtures.row(-OVER_RANGE, 1.0, 0.0), Fixtures.ROAD_ID)
	assert_float(over.get_steer()).is_equal(-1.0)


func test_a_short_boost_ends_mid_run_and_speed_eases_back_to_26_without_snapping() -> void:
	# Arrange: 26 m/s, throttle held, a 0.5 s boost.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(SHORT_BOOST)
	var speed: float = CART_MAX
	var peak: float = speed
	var previous: float = speed
	var largest_drop: float = 0.0
	# Act
	for i in AFTER_BOOST_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID)
		peak = maxf(peak, speed)
		largest_drop = maxf(largest_drop, previous - speed)
		previous = speed
	# Assert: it peaked at the boosted cap, the boost is over, and the ease-down was never faster than overspeed_decel.
	assert_float(peak).is_equal_approx(CART_BOOST_CAP, CAP_SLACK)
	assert_bool(state.is_boosting()).is_false()
	assert_float(speed).is_equal_approx(CART_MAX, CAP_SLACK)
	assert_float(largest_drop).is_less_equal(ROAD_FIRST_DROP + CAP_SLACK * 1e3)


func test_boost_on_a_surface_that_does_not_ignore_boosts_keeps_the_surface_cap_and_drag() -> void:
	# Arrange: grass with boost_ignores = 0.
	var state: DriveState = DriveState.create(Fixtures.packed_with_column(KartDataLoader.CART_PATH, &"grass", "boost_ignores", 0.0))
	_states.append(state)
	state.grant_boost(LONG_BOOST)
	# Act
	var result: Dictionary = _run(state, CART_MAX, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"), RUN_TICKS, 0.0)
	# Assert: the cap stays 14.3 and the drag stays, as for an unboosted kart.
	assert_float(result["speed"]).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_bool(result["max"] <= CART_MAX + CAP_SLACK).is_true()


func test_bike_boost_from_top_speed_reaches_the_boosted_cap_in_0_160_s() -> void:
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	state.grant_boost(LONG_BOOST)
	var result: Dictionary = _run(state, BIKE_MAX, Fixtures.row(0.0, 0.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, BIKE_BOOST_CAP)
	assert_bool(result["first_tick"] > 0).is_true()
	assert_float(result["first_tick"] * DT).is_equal_approx(BIKE_BOOST_RISE_TIME, TICK_TOLERANCE)


# --- the id-to-row mapping, reset, and the guards ---------------------------------------------------------------------

func _settled(state: DriveState, surface: int) -> float:
	return _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), surface, RUN_TICKS, 0.0)["speed"]


func test_reordered_surface_entries_map_ids_to_the_right_rows() -> void:
	var state: DriveState = DriveState.create(Fixtures.packed_reversed(KartDataLoader.CART_PATH))
	_states.append(state)
	assert_float(_settled(state, Fixtures.surface_id(&"grass"))).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	state.reset()
	assert_float(_settled(state, Fixtures.surface_id(&"mud"))).is_equal_approx(MUD_SETTLED, SETTLED_TOLERANCE)
	assert_int(state.get_unknown_surface_count()).is_equal(0)


func test_non_contiguous_surface_ids_map_to_the_right_rows() -> void:
	# Arrange: grass moved to id 40 and mud to 200; ids 1 and 3 now hold nothing.
	var grass_id: int = Fixtures.surface_id(&"grass")
	var mud_id: int = Fixtures.surface_id(&"mud")
	var moved_grass: int = 40
	var moved_mud: int = 200
	var state: DriveState = DriveState.create(Fixtures.packed_remapped(KartDataLoader.CART_PATH, {grass_id: moved_grass, mud_id: moved_mud}))
	_states.append(state)
	# Act / Assert
	assert_float(_settled(state, moved_grass)).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_float(_settled(state, moved_mud)).is_equal_approx(MUD_SETTLED, SETTLED_TOLERANCE)
	assert_int(state.get_unknown_surface_count()).is_equal(0)
	# The old grass id is unknown now: it reads as road (reaches 26) and is counted.
	assert_float(_settled(state, grass_id)).is_equal_approx(CART_MAX, CAP_SLACK)
	assert_bool(state.get_unknown_surface_count() > 0).is_true()


func test_reset_clears_boost_snapshot_and_intent_but_keeps_the_unknown_surface_count() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LONG_BOOST)
	_tick(state, CART_MAX, Fixtures.row(0.5, 1.0, 0.0), Fixtures.UNKNOWN_ID)
	assert_int(state.get_unknown_surface_count()).is_equal(1)
	# Act
	state.reset()
	# Assert
	assert_float(state.get_boost_time()).is_equal(0.0)
	assert_bool(state.is_boosting()).is_false()
	assert_array(state.get_intent_row()).is_equal(PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
	assert_int(state.get_unknown_surface_count()).is_equal(1)
	state.clear_unknown_surface_count()
	assert_int(state.get_unknown_surface_count()).is_equal(0)


func test_driver_row_stride_matches_the_fixture_row() -> void:
	assert_int(DriveState.DRIVER_STRIDE).is_equal(Fixtures.row(0.0, 0.0, 0.0).size())


func test_validate_names_a_string_name_key() -> void:
	# Arrange: a StringName key is not a String key.
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	var named: Dictionary = {&"vehicle": packed["vehicle"], "surfaces": packed["surfaces"]}
	# Act / Assert
	assert_str(DriveState.validate_packed(named)).contains("keys must be String")


func test_unbuilt_state_refuses_every_bound_method() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	var void_calls: Array[Callable] = [
		func() -> void: state.set_snapshot(0.0, true, Vector3.UP),
		func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, DT),
		func() -> void: state.grant_boost(1.0),
		func() -> void: state.reset(),
		func() -> void: state.clear_unknown_surface_count(),
	]
	var getters: Array[Array] = [
		[func() -> void: state.get_target_speed(), UNBUILT_FLOAT],
		[func() -> void: state.get_grip(), UNBUILT_FLOAT],
		[func() -> void: state.get_yaw_rate(), UNBUILT_FLOAT],
		[func() -> void: state.get_steer(), UNBUILT_FLOAT],
		[func() -> void: state.get_throttle(), UNBUILT_FLOAT],
		[func() -> void: state.get_boost_time(), UNBUILT_FLOAT],
		[func() -> void: state.is_boosting(), UNBUILT_BOOL],
		[func() -> void: state.get_unknown_surface_count(), UNBUILT_INT],
		[func() -> void: state.get_intent_row(), UNBUILT_ARRAY],
	]
	# Act / Assert
	for call in void_calls:
		await assert_error(call).is_push_error(UNBUILT)
	for getter in getters:
		await assert_error(getter[0]).is_push_error(getter[1])


func test_built_state_refuses_non_finite_input_and_stays_untouched() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.set_snapshot(10.0, true, Vector3.UP)
	state.grant_boost(1.0)
	# Act / Assert
	await assert_error(func() -> void: state.set_snapshot(NAN, true, Vector3.UP)).is_push_error("Condition \"!std::isfinite(p_speed) || !p_up.is_finite()\" is true.")
	await assert_error(func() -> void: state.grant_boost(NAN)).is_push_error("Condition \"!std::isfinite(p_seconds)\" is true.")
	await assert_error(func() -> void: state.drive(Fixtures.row(NAN, 1.0, 0.0), Fixtures.ROAD_ID, DT)).is_push_error("Condition \"!std::isfinite(row[i])\" is true.")
	await assert_error(func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, NAN)).is_push_error("Condition \"!std::isfinite(p_dt) || p_dt < 0.0\" is true.")
	assert_float(state.get_boost_time()).is_equal(1.0)
	assert_float(state.get_target_speed()).is_equal(0.0)
