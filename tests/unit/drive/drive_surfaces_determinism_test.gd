extends GdUnitTestSuite
## Core-rebuild story 020: the native DriveState surface in force with the slick tail (GDD 3.1.7, TD-004), the rubble
## wobble (GDD 4.11) and the determinism of the intent stream, against the core Cart fork and the core SurfaceSet.
##
## Story acceptance criteria -> GDD source -> tests:
##   Slick tail (Driving and Drift AC-19, E-12 to E-15)
##       test_slick_to_road_keeps_slick_grip_for_the_tail_time_then_road (E-12),
##       test_slick_to_grass_puts_grass_in_force_on_the_next_tick_and_ends_the_tail (E-13),
##       test_slick_then_respawn_leaves_no_tail (E-14),
##       test_slick_to_a_neutral_surface_keeps_the_tail_counting (E-15: boost_pad, trick_ramp; E-16: an unknown id),
##       test_slick_to_a_pad_then_road_counts_one_tail, test_dt_0_steps_do_not_count_the_tail_down (E-1)
##       (review revise) test_slick_to_road_tail_is_exactly_35_road_ticks (frozen parity pin),
##       test_back_on_slick_restarts_the_tail_at_tail_time, test_slick_to_a_tailed_surface_takes_that_surface_and_its_tail,
##       test_airborne_on_the_road_id_counts_the_tail_down, test_airborne_on_the_slick_id_keeps_the_tail_full,
##       test_a_refused_step_leaves_the_tail_and_the_phase_untouched
##   Rubble (Driving and Drift AC-20, GDD 4.11, E-28)
##       test_rubble_at_15_6_adds_a_sine_of_amplitude_bump_yaw_whose_phase_follows_distance,
##       test_two_rubble_runs_give_bit_identical_yaw_sequences,
##       test_a_standing_kart_on_rubble_gets_no_wobble_and_its_phase_holds (E-28),
##       test_the_wobble_adds_to_the_steering_yaw, test_the_air_yaw_seed_never_holds_the_wobble (story 017 note),
##       test_in_the_air_and_at_dt_0_the_phase_holds, test_reset_clears_the_rubble_phase
##       (review revise) test_the_wobble_phase_follows_the_target_speed_not_the_snapshot,
##       test_reversing_on_rubble_wobbles_with_the_speed_magnitude, test_the_phase_holds_across_road_and_resumes_on_rubble,
##       test_the_wobble_adds_to_the_drift_yaw
##   Boundary grep (Driving and Drift AC-21): tools/core_greps.sh rules "no numeric tuning literal in the native drive
##       per-tick region" and "native/src/drive names no CollisionQuery, KartBody or src/legacy"; their negative cases
##       are in tools/native_negative_checks.sh (greps_drive_*). Not a gdUnit test: unit tests do no file I/O.
##   Determinism (Driving and Drift AC-22)
##       test_two_runs_of_one_input_sequence_give_bit_identical_intent_streams (two objects and a reset replay; rows
##       compared as bytes, so -0.0 vs 0.0 or a NaN would show)
## Plus the refusals of the two new bound getters.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## Ticks on the slick before leaving it (any count of 1 or more: the tail restarts every slick tick).
const SLICK_TICKS: int = 10
## Upper bound on the ticks a tail can last in a test (a 0.6 s tail is 35 road ticks; any bound well above works).
const MAX_TAIL_TICKS: int = 120
## Boundary value (frozen parity pin, review revise): road ticks that keep slick grip after a slick. The tail counts
## 0.6 - 1/60 per tick in double; the 36th subtraction reaches 0 or below, so 35 road ticks keep the slick in force.
const FROZEN_SLICK_TAIL_TICKS: int = 35
## A tail_time for a mud fixture (not GDD data: a tailed surface other than slick), s, and the road ticks it keeps mud in
## force (0.3 - 18/60 in repeated double subtraction is still just above 0; the 19th reaches 0).
const TAILED_MUD_TAIL: float = 0.3
const TAILED_MUD_TICKS: int = 18
## Airborne ticks of the tail-in-the-air tests (any count under 35 works).
const AIR_TAIL_TICKS: int = 20
## Road ticks between two slick visits in the restart test (any count under 35 works).
const BETWEEN_SLICKS_TICKS: int = 10
## Snapshot speeds, m/s, of the target-speed and reversing wobble tests (review revise; not GDD numbers): one under the
## rubble cap with the throttle held, so the law raises it, and one reversing and coasting.
const UNDER_CAP_SPEED: float = 9.0
const REVERSE_SPEED: float = -3.0
## Steps of dt = 0 in the E-1 tests (any count works).
const ZERO_DT_STEPS: int = 5
## Grounded rubble steps of the amplitude test: enough samples for the sine to reach close to its peak.
const RUBBLE_TICKS: int = 240
## The amplitude test's lower bound: the peak |yaw| seen over RUBBLE_TICKS samples is within this share of bump_yaw.
const AMPLITUDE_SLACK: float = 0.01
## Float slack for values computed the same way here and in the native step.
const EXACT_SLACK: float = 1e-9
## A steer for the wobble-plus-steering test (any value under drift_start_steer's effect works: no drift on rubble).
const HALF_STEER: float = 0.5
## Ticks of the determinism stream, and its script periods (ticks). Not GDD numbers: any values that mix the rules work.
const STREAM_TICKS: int = 900
const SURFACE_SPAN: int = 45
const AIR_EVERY: int = 37
const AIR_SPAN: int = 6
const DRIFT_SPAN: int = 70
const HIT_AT: int = 400
const SLOWDOWN_AT: int = 520
const PAD_AT: int = 640
## The start level (GDD 3.1.9: 1 to 3) and the hit slowdown profile (GDD 4.10: 0 to 2) the stream applies.
const START_LEVEL: int = 3
const SLOWDOWN_PROFILE: int = 2
## The pad seconds of the stream (the frozen Castle Circuit TrackData.boost_pad_time, GDD 3.1.6).
const PAD_SECONDS: float = 1.1
## Steer phase per tick of the stream (radians; any value works).
const STEER_PHASE_PER_TICK: float = 0.05
## Speeds (m/s) of the bit-identity rubble run, cycled: inside the Cart's range (GDD 3.2), not GDD numbers.
const RUBBLE_RUN_SPEEDS: Array[float] = [15.6, 9.0, 21.0, 0.0, 4.5, 15.6]
## The text the engine reports for a refused getter on an unbuilt object.
const UNBUILT_FLOAT: String = "Condition \"!built\" is true. Returning: 0.0"

var _states: Array[DriveState] = []
## Ticks the last `_stream` call spent drifting (shows the stream ran the drift rules).
var _drift_ticks: int = 0


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after() -> void:
	for state in _states:
		state.dispose()
	_states.clear()


# --- helpers --------------------------------------------------------------------------------------------------------

func _make(packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)) -> DriveState:
	var state: DriveState = DriveState.create(packed)
	assert_object(state).is_not_null()
	_states.append(state)
	return state


func _cart() -> VehicleStats:
	return KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)


func _type(kind: StringName) -> SurfaceType:
	return Fixtures.surface_set().type_of(kind)


## The Cart's grip on [param kind], not drifting (GDD 3.1.4: vehicle grip x the surface's grip_mult).
func _grip_on(kind: StringName) -> float:
	return _cart().grip * _type(kind).grip_mult


## One grounded step at [param speed] with the throttle held and no steer.
func _step(state: DriveState, surface: int, speed: float = Fixtures.SPEED_BETWEEN_CAPS, dt: float = DT, steer: float = 0.0, grounded: bool = true) -> void:
	state.set_snapshot(speed, grounded, Vector3.UP)
	state.drive(Fixtures.row(steer, 1.0, 0.0), surface, dt)


func _on_slick(state: DriveState) -> void:
	for i in SLICK_TICKS:
		_step(state, Fixtures.surface_id(&"slick"))


## Steps on [param surface] until the grip is no longer slick grip; returns the count of steps that still had slick grip.
func _tail_ticks(state: DriveState, surface: int) -> int:
	var slick_grip: float = _grip_on(&"slick")
	for i in MAX_TAIL_TICKS:
		_step(state, surface)
		if not is_equal_approx(state.get_grip(), slick_grip):
			return i
	return MAX_TAIL_TICKS


## The core Cart packed set with several columns of [param kind] changed ([param columns]: NATIVE_ROW_KEYS key -> value).
func _packed_with(kind: StringName, columns: Dictionary) -> Dictionary:
	var result: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	var ids: PackedInt32Array = result["surfaces"]["ids"]
	var rows: PackedFloat64Array = result["surfaces"]["rows"]
	var at: int = ids.find(_type(kind).id)
	for key in columns:
		rows[at * SurfaceType.NATIVE_ROW_KEYS.size() + SurfaceType.NATIVE_ROW_KEYS.find(key)] = columns[key]
	result["surfaces"]["rows"] = rows
	return result


## The phase step of one tick at [param speed] on [param kind] (GDD 4.11: TAU x bump_cycles_per_m x |v| x dt).
func _phase_step(kind: StringName, speed: float) -> float:
	return TAU * _type(kind).bump_cycles_per_m * absf(speed) * DT


## The Cart's rubble cap, m/s (GDD 4.1: max_speed x rubble max_speed_frac = 15.6).
func _rubble_cap() -> float:
	return _cart().max_speed * _type(&"rubble").max_speed_frac


# --- AC-19: the slick tail -------------------------------------------------------------------------------------------

func test_slick_to_road_keeps_slick_grip_for_the_tail_time_then_road() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"slick"), EXACT_SLACK)
	assert_float(state.get_surface_tail_time()).is_equal(_type(&"slick").tail_time)
	# Act
	var ticks: int = _tail_ticks(state, Fixtures.ROAD_ID)
	# Assert: slick grip for tail_time (0.6 s) +/- 1 tick, then road grip, and the tail is over.
	assert_float(ticks * DT).is_equal_approx(_type(&"slick").tail_time, DT)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)
	assert_float(state.get_surface_tail_time()).is_equal(0.0)
	_step(state, Fixtures.ROAD_ID)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)


func test_slick_to_grass_puts_grass_in_force_on_the_next_tick_and_ends_the_tail() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	# Act: one grass tick.
	_step(state, Fixtures.surface_id(&"grass"))
	# Assert: grass grip at once and no tail (TD-004)...
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"grass"), EXACT_SLACK)
	assert_float(state.get_surface_tail_time()).is_equal(0.0)
	# ...so the road after it is road at once (a tail kept under the grass would bring slick grip back).
	_step(state, Fixtures.ROAD_ID)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)


func test_slick_then_respawn_leaves_no_tail() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	# Act: the respawn event resets the drive state (GDD 3.2, 6: Fall and Respawn), then the kart is on road.
	state.reset()
	_step(state, Fixtures.ROAD_ID)
	# Assert
	assert_float(state.get_surface_tail_time()).is_equal(0.0)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)


func test_slick_to_a_neutral_surface_keeps_the_tail_counting() -> void:
	# Arrange: the tail length on road is the reference.
	var reference: DriveState = _make()
	_on_slick(reference)
	var road_ticks: int = _tail_ticks(reference, Fixtures.ROAD_ID)
	for surface in [Fixtures.surface_id(&"boost_pad"), Fixtures.surface_id(&"trick_ramp"), Fixtures.UNKNOWN_ID, -1, DriveState.MAX_SURFACE_ID + 1]:
		var state: DriveState = _make()
		_on_slick(state)
		# Act
		var ticks: int = _tail_ticks(state, surface)
		# Assert: the same tail as on road (E-15 parity; E-16: an unknown id reads as road).
		assert_int(ticks).override_failure_message("surface %d: %d tail ticks, road %d" % [surface, ticks, road_ticks]).is_equal(road_ticks)
		assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)


func test_slick_to_a_pad_then_road_counts_one_tail() -> void:
	# Arrange: the tail length on road is the reference.
	var reference: DriveState = _make()
	_on_slick(reference)
	var road_ticks: int = _tail_ticks(reference, Fixtures.ROAD_ID)
	var state: DriveState = _make()
	_on_slick(state)
	# Act: half the tail on a pad, the rest on road: the pad neither restarts nor ends it.
	var half: int = floori(road_ticks / 2.0)
	for i in half:
		_step(state, Fixtures.surface_id(&"boost_pad"))
		assert_float(state.get_grip()).is_equal_approx(_grip_on(&"slick"), EXACT_SLACK)
	var rest: int = _tail_ticks(state, Fixtures.ROAD_ID)
	# Assert
	assert_int(half + rest).is_equal(road_ticks)


func test_dt_0_steps_do_not_count_the_tail_down() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	# Act: road steps with no time passing (GDD E-1).
	for i in ZERO_DT_STEPS:
		_step(state, Fixtures.ROAD_ID, Fixtures.SPEED_BETWEEN_CAPS, 0.0)
	# Assert
	assert_float(state.get_surface_tail_time()).is_equal(_type(&"slick").tail_time)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"slick"), EXACT_SLACK)


func test_slick_to_road_tail_is_exactly_35_road_ticks() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	# Act / Assert: the frozen parity count (the owner question on "0.6 s +/- 1 tick" is recorded by the coordinator).
	assert_int(_tail_ticks(state, Fixtures.ROAD_ID)).is_equal(FROZEN_SLICK_TAIL_TICKS)


func test_back_on_slick_restarts_the_tail_at_tail_time() -> void:
	# Arrange: a slick, part of its tail on road.
	var state: DriveState = _make()
	_on_slick(state)
	for i in BETWEEN_SLICKS_TICKS:
		_step(state, Fixtures.ROAD_ID)
	assert_float(state.get_surface_tail_time()).is_less(_type(&"slick").tail_time)
	# Act: one tick back on the slick.
	_step(state, Fixtures.surface_id(&"slick"))
	# Assert: the tail is full again (restarted every slick tick, not only on entry), then a whole tail on road.
	assert_float(state.get_surface_tail_time()).is_equal(_type(&"slick").tail_time)
	assert_int(_tail_ticks(state, Fixtures.ROAD_ID)).is_equal(FROZEN_SLICK_TAIL_TICKS)


func test_slick_to_a_tailed_surface_takes_that_surface_and_its_tail() -> void:
	# Arrange: mud given a tail (a fixture: the core set has only the slick tailed).
	var state: DriveState = _make(Fixtures.packed_with_column(KartDataLoader.CART_PATH, &"mud", "tail_time", TAILED_MUD_TAIL))
	var mud: int = Fixtures.surface_id(&"mud")
	_on_slick(state)
	# Act: one mud tick.
	_step(state, mud)
	# Assert: mud is in force with its own tail...
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"mud"), EXACT_SLACK)
	assert_float(state.get_surface_tail_time()).is_equal(TAILED_MUD_TAIL)
	# ...and on road the mud, not the slick, stays in force for its tail.
	for i in TAILED_MUD_TICKS:
		_step(state, Fixtures.ROAD_ID)
		assert_float(state.get_grip()).override_failure_message("road tick %d" % i).is_equal_approx(_grip_on(&"mud"), EXACT_SLACK)
	_step(state, Fixtures.ROAD_ID)
	assert_float(state.get_grip()).is_equal_approx(_grip_on(&"road"), EXACT_SLACK)


func test_airborne_on_the_road_id_counts_the_tail_down() -> void:
	# Arrange: the tail counts on whatever id is passed, grounded or not (pins the current pass-through; the caller passes
	# the last ground id in the air, GDD 3.1.7).
	var state: DriveState = _make()
	_on_slick(state)
	var expected: float = _type(&"slick").tail_time
	# Act
	for i in AIR_TAIL_TICKS:
		_step(state, Fixtures.ROAD_ID, Fixtures.SPEED_BETWEEN_CAPS, DT, 0.0, false)
		expected = maxf(expected - DT, 0.0)
	# Assert: counted down in the air, and the rest of the tail on the ground.
	assert_float(state.get_surface_tail_time()).is_equal(expected)
	assert_int(_tail_ticks(state, Fixtures.ROAD_ID)).is_equal(FROZEN_SLICK_TAIL_TICKS - AIR_TAIL_TICKS)


func test_airborne_on_the_slick_id_keeps_the_tail_full() -> void:
	# Arrange
	var state: DriveState = _make()
	_on_slick(state)
	# Act: airborne with the last ground id, the slick.
	for i in AIR_TAIL_TICKS:
		_step(state, Fixtures.surface_id(&"slick"), Fixtures.SPEED_BETWEEN_CAPS, DT, 0.0, false)
	# Assert: still full, then a whole tail on road.
	assert_float(state.get_surface_tail_time()).is_equal(_type(&"slick").tail_time)
	assert_int(_tail_ticks(state, Fixtures.ROAD_ID)).is_equal(FROZEN_SLICK_TAIL_TICKS)


func test_a_refused_step_leaves_the_tail_and_the_phase_untouched() -> void:
	# Arrange: a phase from rubble, then a full tail from slick.
	var state: DriveState = _make()
	_step(state, Fixtures.surface_id(&"rubble"), _rubble_cap())
	_step(state, Fixtures.surface_id(&"slick"))
	var phase: float = state.get_surface_phase()
	assert_float(phase).is_greater(0.0)
	# Act / Assert: a negative and a NaN dt are refused (story 011 pins the messages; drive_native's own dt clamp is not
	# reachable from GDScript: RaceSim passes SIM_DT).
	await assert_error(func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, -DT)).is_push_error("Condition \"!std::isfinite(p_dt) || p_dt < 0.0\" is true.")
	await assert_error(func() -> void: state.drive(Fixtures.row(0.0, 1.0, 0.0), Fixtures.ROAD_ID, NAN)).is_push_error("Condition \"!std::isfinite(p_dt) || p_dt < 0.0\" is true.")
	assert_float(state.get_surface_tail_time()).is_equal(_type(&"slick").tail_time)
	assert_float(state.get_surface_phase()).is_equal(phase)


# --- AC-20: the rubble wobble ----------------------------------------------------------------------------------------

func test_rubble_at_15_6_adds_a_sine_of_amplitude_bump_yaw_whose_phase_follows_distance() -> void:
	# Arrange: no steer, so the yaw is the wobble alone; the snapshot speed is the Cart's rubble cap every tick.
	var state: DriveState = _make()
	var rubble: SurfaceType = _type(&"rubble")
	var expected_phase: float = 0.0
	var peak: float = 0.0
	for i in RUBBLE_TICKS:
		# Act
		_step(state, rubble.id, _rubble_cap())
		# Assert: the phase grows by TAU x cycles_per_m x the distance of this step (|v| x dt, v = the speed this step
		# drives at), and the yaw is bump_yaw x sin(phase).
		expected_phase += TAU * rubble.bump_cycles_per_m * absf(state.get_target_speed()) * DT
		assert_float(state.get_surface_phase()).is_equal_approx(expected_phase, EXACT_SLACK)
		assert_float(state.get_yaw_rate()).is_equal_approx(rubble.bump_yaw * sin(expected_phase), EXACT_SLACK)
		peak = maxf(peak, absf(state.get_yaw_rate()))
	# Assert (review LP5): the phase is exactly TAU x cycles_per_m x the distance driven, bit for bit, so one wobble period
	# is exactly 1 / bump_cycles_per_m metres of driving.
	assert_float(state.get_surface_phase()).is_equal(expected_phase)
	# Assert: the amplitude is bump_yaw (1.1 rad/s): never above it, and reached within the slack.
	assert_float(peak).is_less_equal(rubble.bump_yaw)
	assert_float(peak).is_greater_equal(rubble.bump_yaw * (1.0 - AMPLITUDE_SLACK))


## The yaw sequence of one scripted rubble run (speeds cycled from RUBBLE_RUN_SPEEDS, no steer).
func _rubble_run(state: DriveState) -> PackedFloat64Array:
	var yaws: PackedFloat64Array = PackedFloat64Array()
	for i in RUBBLE_TICKS:
		_step(state, Fixtures.surface_id(&"rubble"), RUBBLE_RUN_SPEEDS[i % RUBBLE_RUN_SPEEDS.size()])
		yaws.append(state.get_yaw_rate())
	return yaws


func test_two_rubble_runs_give_bit_identical_yaw_sequences() -> void:
	# Arrange / Act
	var first: PackedFloat64Array = _rubble_run(_make())
	var second: PackedFloat64Array = _rubble_run(_make())
	# Assert: equal bit for bit, and the run really wobbled.
	assert_int(first.size()).is_equal(RUBBLE_TICKS)
	assert_bool(first.to_byte_array() == second.to_byte_array()).override_failure_message("yaw sequences differ: %s vs %s" % [first, second]).is_true()
	var moved: bool = false
	for yaw in first:
		moved = moved or yaw != 0.0
	assert_bool(moved).is_true()


func test_a_standing_kart_on_rubble_gets_no_wobble_and_its_phase_holds() -> void:
	# Arrange: drive on rubble first, so the phase is not 0 (a wobble at a held phase would show).
	var state: DriveState = _make()
	var rubble: int = Fixtures.surface_id(&"rubble")
	for i in SLICK_TICKS:
		_step(state, rubble, _rubble_cap())
	var phase: float = state.get_surface_phase()
	assert_float(sin(phase)).is_not_equal(0.0)
	# Act: standing still with no throttle (time passes, no distance).
	for i in SLICK_TICKS:
		state.set_snapshot(0.0, true, Vector3.UP)
		state.drive(Fixtures.row(0.0, 0.0, 0.0), rubble, DT)
		# Assert (E-28)
		assert_float(state.get_yaw_rate()).is_equal(0.0)
	assert_float(state.get_surface_phase()).is_equal(phase)


func test_the_wobble_adds_to_the_steering_yaw() -> void:
	# Arrange: the same steps on rubble, and on a rubble whose bump_yaw is 0.
	var state: DriveState = _make()
	var flat: DriveState = _make(Fixtures.packed_with_column(KartDataLoader.CART_PATH, &"rubble", "bump_yaw", 0.0))
	var rubble: SurfaceType = _type(&"rubble")
	var expected_phase: float = 0.0
	for i in SLICK_TICKS:
		# Act
		_step(state, rubble.id, _rubble_cap(), DT, HALF_STEER)
		_step(flat, rubble.id, _rubble_cap(), DT, HALF_STEER)
		# Assert: the phase moved by this tick's distance (so the wobble is not a vacuous 0), the steering yaw is kept and
		# the wobble is added on top.
		expected_phase += _phase_step(&"rubble", state.get_target_speed())
		assert_float(state.get_surface_phase()).is_equal_approx(expected_phase, EXACT_SLACK)
		assert_float(flat.get_yaw_rate()).is_not_equal(0.0)
		assert_float(state.get_yaw_rate() - flat.get_yaw_rate()).is_equal_approx(rubble.bump_yaw * sin(expected_phase), EXACT_SLACK)
	assert_float(expected_phase).is_greater(0.0)


func test_the_air_yaw_seed_never_holds_the_wobble() -> void:
	# Arrange: no steer on rubble, until the last ground step's wobble is larger than one air step's move.
	var state: DriveState = _make()
	var rubble: int = Fixtures.surface_id(&"rubble")
	var move: float = _cart().air_yaw_accel * DT
	var ticks: int = 0
	_step(state, rubble, _rubble_cap())
	while absf(state.get_yaw_rate()) <= move and ticks < RUBBLE_TICKS:
		_step(state, rubble, _rubble_cap())
		ticks += 1
	assert_float(absf(state.get_yaw_rate())).is_greater(move)
	var phase: float = state.get_surface_phase()
	# Act: take off with no steer.
	_step(state, rubble, _rubble_cap(), DT, 0.0, false)
	# Assert: the seed is the ground yaw without the wobble (0), and the air step adds no wobble.
	assert_float(state.get_yaw_rate()).is_equal(0.0)
	assert_float(state.get_surface_phase()).is_equal(phase)


func test_in_the_air_and_at_dt_0_the_phase_holds() -> void:
	# Arrange
	var state: DriveState = _make()
	var rubble: int = Fixtures.surface_id(&"rubble")
	_step(state, rubble, _rubble_cap())
	var phase: float = state.get_surface_phase()
	assert_float(phase).is_greater(0.0)
	# Act / Assert: airborne steps and dt = 0 steps advance nothing.
	for i in ZERO_DT_STEPS:
		_step(state, rubble, _rubble_cap(), DT, 0.0, false)
	assert_float(state.get_surface_phase()).is_equal(phase)
	for i in ZERO_DT_STEPS:
		_step(state, rubble, _rubble_cap(), 0.0)
	assert_float(state.get_surface_phase()).is_equal(phase)


func test_reset_clears_the_rubble_phase() -> void:
	# Arrange
	var state: DriveState = _make()
	_step(state, Fixtures.surface_id(&"rubble"), _rubble_cap())
	assert_float(state.get_surface_phase()).is_greater(0.0)
	# Act
	state.reset()
	# Assert (GDD 3.2: surface_phase is drive state the start and respawn events reset)
	assert_float(state.get_surface_phase()).is_equal(0.0)


func test_the_wobble_phase_follows_the_target_speed_not_the_snapshot() -> void:
	# Arrange: under the rubble cap with the throttle held, the law raises the speed above the snapshot.
	var state: DriveState = _make()
	# Act
	_step(state, Fixtures.surface_id(&"rubble"), UNDER_CAP_SPEED)
	# Assert: the phase steps by this tick's target speed, not the snapshot speed.
	assert_float(absf(state.get_target_speed() - UNDER_CAP_SPEED)).is_greater(EXACT_SLACK)
	assert_float(state.get_surface_phase()).is_equal_approx(_phase_step(&"rubble", state.get_target_speed()), EXACT_SLACK)
	assert_float(absf(state.get_surface_phase() - _phase_step(&"rubble", UNDER_CAP_SPEED))).is_greater(EXACT_SLACK)


func test_reversing_on_rubble_wobbles_with_the_speed_magnitude() -> void:
	# Arrange
	var state: DriveState = _make()
	var rubble: SurfaceType = _type(&"rubble")
	# Act: reversing, coasting, no steer.
	state.set_snapshot(REVERSE_SPEED, true, Vector3.UP)
	state.drive(Fixtures.row(0.0, 0.0, 0.0), rubble.id, DT)
	# Assert: the phase advances by |v| (distance), and the yaw is the wobble.
	assert_float(state.get_target_speed()).is_less(0.0)
	var phase: float = _phase_step(&"rubble", state.get_target_speed())
	assert_float(state.get_surface_phase()).is_equal_approx(phase, EXACT_SLACK)
	assert_float(state.get_yaw_rate()).is_equal_approx(rubble.bump_yaw * sin(phase), EXACT_SLACK)


func test_the_phase_holds_across_road_and_resumes_on_rubble() -> void:
	# Arrange
	var state: DriveState = _make()
	var rubble: int = Fixtures.surface_id(&"rubble")
	for i in SLICK_TICKS:
		_step(state, rubble, _rubble_cap())
	var phase: float = state.get_surface_phase()
	# Act: road ticks, then rubble again.
	for i in SLICK_TICKS:
		_step(state, Fixtures.ROAD_ID, _rubble_cap())
		# Assert: no wobble on road, and the phase is kept.
		assert_float(state.get_yaw_rate()).is_equal(0.0)
		assert_float(state.get_surface_phase()).is_equal(phase)
	_step(state, rubble, _rubble_cap())
	assert_float(state.get_surface_phase()).is_equal_approx(phase + _phase_step(&"rubble", state.get_target_speed()), EXACT_SLACK)


func test_the_wobble_adds_to_the_drift_yaw() -> void:
	# Arrange: rubble that allows drifting (a fixture), and the same with bump_yaw 0.
	var state: DriveState = _make(_packed_with(&"rubble", {"drift_allowed": 1.0}))
	var flat: DriveState = _make(_packed_with(&"rubble", {"drift_allowed": 1.0, "bump_yaw": 0.0}))
	var rubble: SurfaceType = _type(&"rubble")
	var row: PackedFloat32Array = Fixtures.row(1.0, 1.0, 0.0)
	row[RaceLayout.DRIVER_DRIFT] = 1.0
	var expected_phase: float = 0.0
	for i in SLICK_TICKS:
		# Act: drifting at the rubble cap, steer full in.
		for drive_state in [state, flat]:
			drive_state.set_snapshot(_rubble_cap(), true, Vector3.UP)
			drive_state.drive(row, rubble.id, DT)
		# Assert: both drift, the phase moved by this tick's distance (review revise: a wobble skipped while drifting would
		# leave it at 0 and the difference a vacuous 0), and the wobble is added on top of the drift yaw.
		assert_bool(state.is_drifting()).is_true()
		assert_bool(flat.is_drifting()).is_true()
		expected_phase += _phase_step(&"rubble", state.get_target_speed())
		assert_float(state.get_surface_phase()).is_equal_approx(expected_phase, EXACT_SLACK)
		assert_float(state.get_yaw_rate() - flat.get_yaw_rate()).is_equal_approx(rubble.bump_yaw * sin(expected_phase), EXACT_SLACK)
	assert_float(expected_phase).is_greater(0.0)


# --- AC-22: determinism ----------------------------------------------------------------------------------------------

## The intent rows of one scripted stream that runs every drive rule: steering, the drift button, every surface kind in
## turn (so the slick tail and the rubble wobble), flights with the step 13 air copy, a start boost, a hit, a slowdown
## and a pad.
func _stream(state: DriveState) -> Array:
	var kinds: Array[StringName] = [&"road", &"slick", &"road", &"rubble", &"grass", &"boost_pad", &"mud", &"slick", &"trick_ramp", &"shallows", &"sand", &"rubble"]
	var rows: Array = []
	var speed: float = 0.0
	var was_grounded: bool = true
	var airtime: float = 0.0
	_drift_ticks = 0
	state.apply_start(START_LEVEL, false)
	for i in STREAM_TICKS:
		var grounded: bool = i % AIR_EVERY >= AIR_SPAN
		if grounded != was_grounded:
			state.take_air_events(not grounded, grounded, airtime, absf(speed), false)
			airtime = 0.0
		if not grounded:
			airtime += DT
		if i == HIT_AT:
			state.hit()
		if i == SLOWDOWN_AT:
			state.apply_hit_slowdown(SLOWDOWN_PROFILE)
		if i >= PAD_AT and i < PAD_AT + AIR_SPAN:
			state.take_pad(grounded, true, PAD_SECONDS)
		var input_row: PackedFloat32Array = Fixtures.row(sin(i * STEER_PHASE_PER_TICK), 1.0, 0.0)
		input_row[RaceLayout.DRIVER_DRIFT] = 1.0 if floori(float(i) / DRIFT_SPAN) % 2 == 1 else 0.0
		state.set_snapshot(speed, grounded, Vector3.UP)
		state.drive(input_row, _type(kinds[floori(float(i) / SURFACE_SPAN) % kinds.size()]).id, DT)
		speed = state.get_target_speed()
		_drift_ticks += 1 if state.is_drifting() else 0
		was_grounded = grounded
		rows.append(state.get_intent_row())
	return rows


func test_two_runs_of_one_input_sequence_give_bit_identical_intent_streams() -> void:
	# Arrange
	var first: DriveState = _make()
	var second: DriveState = _make()
	# Act: two objects, then the first one again after a reset.
	var stream_a: Array = _stream(first)
	var drift_ticks: int = _drift_ticks
	var stream_b: Array = _stream(second)
	var phase_a: float = first.get_surface_phase()
	first.reset()
	var stream_c: Array = _stream(first)
	# Assert: every KartIntent field of every tick equal, bit for bit.
	assert_int(stream_a.size()).is_equal(STREAM_TICKS)
	for i in STREAM_TICKS:
		var row_a: PackedFloat64Array = stream_a[i]
		var row_b: PackedFloat64Array = stream_b[i]
		var row_c: PackedFloat64Array = stream_c[i]
		assert_bool(row_b.to_byte_array() == row_a.to_byte_array()).override_failure_message("tick %d: %s vs %s" % [i, row_b, row_a]).is_true()
		assert_bool(row_c.to_byte_array() == row_a.to_byte_array()).override_failure_message("replay tick %d: %s vs %s" % [i, row_c, row_a]).is_true()
	# The stream really ran the story's rules: rubble moved the phase, and the drift sections drifted.
	assert_float(phase_a).is_greater(0.0)
	assert_int(drift_ticks).is_greater(0)


# --- refusals --------------------------------------------------------------------------------------------------------

func test_unbuilt_state_refuses_the_surface_getters() -> void:
	# Arrange
	var state: DriveState = DriveState.new()
	# Act / Assert
	await assert_error(func() -> void: state.get_surface_tail_time()).is_push_error(UNBUILT_FLOAT)
	await assert_error(func() -> void: state.get_surface_phase()).is_push_error(UNBUILT_FLOAT)
