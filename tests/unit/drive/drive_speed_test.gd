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
## Plus: surface rules (test_entering_grass_*, test_boost_on_grass_*, test_neutral_*, test_unknown_surface_*), edge cases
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
const GRASS_ENTRY_UPPER_BOUND: float = 0.84
## Largest speed drop (m/s) one tick of the grass ease-down may show (not a snap).
const MAX_EASE_DROP: float = 0.5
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


func _assert_reaches(path: String, top: float, expected_time: float) -> void:
	# Arrange
	var state: DriveState = _make(path)
	# Act
	var result: Dictionary = _run(state, 0.0, Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, RUN_TICKS, top)
	# Assert
	assert_bool(result["first_tick"] > 0).is_true()
	assert_float(result["first_tick"] * DT).is_equal_approx(expected_time, TICK_TOLERANCE)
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
	_assert_reaches(KartDataLoader.CART_PATH, CART_MAX, CART_FULL_TIME)


func test_bike_full_throttle_from_rest_reaches_24_96_at_1_371_s() -> void:
	_assert_reaches(KartDataLoader.BIKE_PATH, BIKE_MAX, BIKE_FULL_TIME)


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

func test_target_speed_on_a_10_degree_slope_snapshot_equals_flat_output() -> void:
	# Arrange: two states, one fed a flat up, one a 10 degree tilted up (a slope rising along -Z).
	var flat: DriveState = _make(KartDataLoader.CART_PATH)
	var slope: DriveState = _make(KartDataLoader.CART_PATH)
	var tilted: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(SLOPE_DEGREES))
	var flat_speed: float = 0.0
	var slope_speed: float = 0.0
	# Act / Assert: every tick is exactly equal, uphill or not (the body owns slope gravity).
	for i in RUN_TICKS:
		flat.set_snapshot(flat_speed, true, Vector3.UP)
		flat.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, DT)
		slope.set_snapshot(slope_speed, true, tilted)
		slope.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, DT)
		flat_speed = flat.get_target_speed()
		slope_speed = slope.get_target_speed()
		assert_float(slope_speed).is_equal(flat_speed)


# --- AC-22 --------------------------------------------------------------------------------------------------------

func test_two_runs_give_bit_identical_intent_streams() -> void:
	# Arrange
	var first: DriveState = _make(KartDataLoader.BIKE_PATH)
	var second: DriveState = _make(KartDataLoader.BIKE_PATH)
	var ids: Array[int] = [Fixtures.ROAD_ID, Fixtures.surface_id(&"grass"), Fixtures.surface_id(&"mud"), Fixtures.surface_id(&"slick")]
	var speed_a: float = 0.0
	var speed_b: float = 0.0
	# Act / Assert
	for i in RUN_TICKS:
		var input_row: PackedFloat32Array = Fixtures.row(sin(i * 0.1), 1.0 if i % 7 != 0 else 0.0, 0.5 if i % 11 == 0 else 0.0)
		var surface: int = ids[(i / 50) % ids.size()]
		if i == 200:
			first.grant_boost(1.0)
			second.grant_boost(1.0)
		speed_a = _tick(first, speed_a, input_row, surface)
		speed_b = _tick(second, speed_b, input_row, surface)
		assert_array(first.get_intent_row()).is_equal(second.get_intent_row())


# --- surfaces (GDD 3.1.2, 3.1.7, E-16, E-17, E-18) ---------------------------------------------------------------------

func test_entering_grass_at_26_eases_down_within_the_gdd_bound_never_snapping() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var speed: float = CART_MAX
	var previous: float = speed
	var largest_drop: float = 0.0
	var reached: int = -1
	# Act
	for i in RUN_TICKS:
		speed = _tick(state, speed, Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"))
		largest_drop = maxf(largest_drop, previous - speed)
		previous = speed
		if reached < 0 and speed <= 14.3 + 0.01:
			reached = i + 1
	# Assert: the ease is gradual (surface_decel 14 m/s2 plus grass drag: 0.49 m/s the first tick, a snap would be 11.7)
	# and ends inside 0.84 s.
	assert_bool(reached > 0).is_true()
	assert_float(reached * DT).is_less_equal(GRASS_ENTRY_UPPER_BOUND + DT)
	assert_float(largest_drop).is_less(MAX_EASE_DROP)


func test_boost_on_grass_lifts_the_surface_cap_and_drag() -> void:
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(LONG_BOOST)
	var result: Dictionary = _run(state, CART_MAX, Fixtures.row(0.0, 0.0, 0.0), Fixtures.surface_id(&"grass"), RUN_TICKS, CART_BOOST_CAP)
	assert_float(result["speed"]).is_equal_approx(CART_BOOST_CAP, CAP_SLACK)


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
	# Arrange / Act: airborne at 20 m/s with full throttle, on grass.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.set_snapshot(20.0, false, Vector3.UP)
	state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.surface_id(&"grass"), DT)
	# Assert
	assert_float(state.get_target_speed()).is_equal(20.0)
	assert_float(state.get_grip()).is_equal(0.0)


func test_zero_dt_changes_no_speed_and_no_boost_timer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	state.grant_boost(1.0)
	state.set_snapshot(20.0, true, Vector3.UP)
	# Act
	state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, 0.0)
	# Assert
	assert_float(state.get_target_speed()).is_equal(20.0)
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
	assert_float(state.get_yaw_rate()).is_equal(0.0)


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
