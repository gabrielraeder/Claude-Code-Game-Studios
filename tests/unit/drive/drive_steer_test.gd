extends GdUnitTestSuite
## Core-rebuild story 016 (criterion added 2026-12-03 by the owner): the native DriveState grounded steering yaw outside a
## drift (Driving and Drift GDD 4.3), against the core Cart and Bike forks and the core SurfaceSet, dt = 1/60.
##
## Story acceptance criterion -> GDD source -> tests:
##   Grounded steering (GDD 4.3; no GDD AC names it)
##       test_cart_full_steer_at_26_yaws_1_61, test_cart_full_steer_at_3_yaws_1_110, test_bike_full_steer_at_24_96_yaws_2_2,
##       test_cart_full_steer_on_mud_at_26_yaws_1_2075, test_yaw_sign_follows_the_steer, test_reversing_inverts_the_steer
## Plus: the speed v of the formula is this step's speed after the speed law (the frozen tick order), no yaw at rest, and
## no steering yaw in the air (the air yaw since story 017).
##
## Each case puts the kart so that the speed law leaves the GDD's v as this step's speed: at the cap with the throttle held
## on road, or one step of coast or mud ease-down above v. The suite checks that speed first.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const DT: float = Fixtures.DT
## The criterion's tolerance, rad/s.
const YAW_TOLERANCE: float = 0.001
## Slack for "this step's speed is v" (one exp and one subtraction away from it).
const SPEED_SLACK: float = 1e-6
## GDD 4.3 worked examples: speeds (m/s) and yaw rates (rad/s) at full steer.
const CART_TOP: float = 26.0
## Cart air_yaw_accel, rad/s^2 (GDD 4.8; story 017 added the air yaw).
const CART_AIR_YAW_ACCEL: float = 3.0
const CART_TOP_YAW: float = 1.61
const CART_SLOW: float = 3.0
const CART_SLOW_YAW: float = 1.110
const BIKE_TOP: float = 24.96
const BIKE_TOP_YAW: float = 2.2
## Cart on mud at 26 m/s: 1.61 x mud steer_mult 0.75 = 1.2075. The GDD prints it rounded to two places (1.21), which is
## outside the criterion's +/- 0.001, so the suite checks the unrounded product.
const CART_MUD_YAW: float = 1.2075
## A reversing speed, m/s, under full_steer_speed so the low-speed ramp shows.
const REVERSE_SPEED: float = -5.0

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


## One step, drift button released, from snapshot speed [param speed]; returns the yaw rate.
func _yaw(state: DriveState, speed: float, steer: float, throttle: float, surface: int = Fixtures.ROAD_ID, grounded: bool = true) -> float:
	state.set_snapshot(speed, grounded, Vector3.UP)
	state.drive(Fixtures.row(steer, throttle, 0.0), surface, DT)
	return state.get_yaw_rate()


## GDD 4.3 at speed [param v] with the vehicle data, for the formula checks.
func _formula(stats: VehicleStats, steer: float, v: float, steer_mult: float) -> float:
	var low_speed: float = clampf(absf(v) / stats.full_steer_speed, 0.0, 1.0)
	var damp: float = 1.0 - stats.high_speed_steer_damp * clampf(v / stats.max_speed, 0.0, 1.0)
	return steer * stats.turn_rate * low_speed * damp * (1.0 if v >= 0.0 else -1.0) * steer_mult


# --- criterion: grounded steering -----------------------------------------------------------------------------------

func test_cart_full_steer_at_26_yaws_1_61() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act: at the cap with the throttle held, the speed stays 26.
	var yaw: float = _yaw(state, CART_TOP, 1.0, 1.0)
	# Assert
	assert_float(state.get_target_speed()).is_equal_approx(CART_TOP, SPEED_SLACK)
	assert_float(yaw).is_equal_approx(CART_TOP_YAW, YAW_TOLERANCE)


func test_cart_full_steer_at_3_yaws_1_110() -> void:
	# Arrange: one coast step above 3 m/s lands on 3 m/s.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	# Act
	var yaw: float = _yaw(state, CART_SLOW + stats.coast_drag * DT, 1.0, 0.0)
	# Assert
	assert_float(state.get_target_speed()).is_equal_approx(CART_SLOW, SPEED_SLACK)
	assert_float(yaw).is_equal_approx(CART_SLOW_YAW, YAW_TOLERANCE)


func test_bike_full_steer_at_24_96_yaws_2_2() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.BIKE_PATH)
	# Act
	var yaw: float = _yaw(state, BIKE_TOP, 1.0, 1.0)
	# Assert
	assert_float(state.get_target_speed()).is_equal_approx(BIKE_TOP, SPEED_SLACK)
	assert_float(yaw).is_equal_approx(BIKE_TOP_YAW, YAW_TOLERANCE)


func test_cart_full_steer_on_mud_at_26_yaws_1_2075() -> void:
	# Arrange: one mud ease-down step (surface_decel, then drag) above 26 m/s lands on 26 m/s.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var mud: SurfaceType = Fixtures.surface_set().type_of(&"mud")
	var above: float = CART_TOP * exp(mud.drag * DT) + mud.surface_decel * DT
	# Act
	var yaw: float = _yaw(state, above, 1.0, 1.0, mud.id)
	# Assert
	assert_float(state.get_target_speed()).is_equal_approx(CART_TOP, SPEED_SLACK)
	assert_float(yaw).is_equal_approx(CART_MUD_YAW, YAW_TOLERANCE)


func test_yaw_sign_follows_the_steer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act
	var left: float = _yaw(state, CART_TOP, 1.0, 1.0)
	var right: float = _yaw(state, CART_TOP, -1.0, 1.0)
	# Assert
	assert_float(left).is_equal_approx(CART_TOP_YAW, YAW_TOLERANCE)
	assert_float(right).is_equal_approx(-CART_TOP_YAW, YAW_TOLERANCE)


func test_reversing_inverts_the_steer() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	# Act: steer left while rolling backwards (coasting toward 0).
	var yaw: float = _yaw(state, REVERSE_SPEED, 1.0, 0.0)
	var v: float = state.get_target_speed()
	# Assert: sign(v) = -1 turns the left steer into a right turn; no high-speed damp while reversing (E-27).
	assert_bool(v < 0.0).is_true()
	assert_bool(yaw < 0.0).is_true()
	assert_float(yaw).is_equal_approx(-stats.turn_rate * absf(v) / stats.full_steer_speed, YAW_TOLERANCE)


# --- which speed, rest, air -----------------------------------------------------------------------------------------

func test_steering_reads_this_steps_speed_after_the_speed_law() -> void:
	# Arrange: coasting from 3 m/s, so this step's speed is below the snapshot speed.
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	# Act
	var yaw: float = _yaw(state, CART_SLOW, 1.0, 0.0)
	# Assert: the formula at the new speed (frozen tick order), not at the snapshot speed.
	var v: float = state.get_target_speed()
	assert_bool(v < CART_SLOW).is_true()
	assert_float(yaw).is_equal_approx(_formula(stats, 1.0, v, 1.0), SPEED_SLACK)
	assert_bool(absf(yaw - _formula(stats, 1.0, CART_SLOW, 1.0)) > YAW_TOLERANCE).is_true()


func test_no_yaw_at_rest() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act / Assert
	assert_float(_yaw(state, 0.0, 1.0, 0.0)).is_equal(0.0)


func test_no_steering_yaw_in_the_air() -> void:
	# Arrange
	var state: DriveState = _make(KartDataLoader.CART_PATH)
	# Act / Assert: story 017: in the air the intent yaw is the air yaw (GDD 4.8), not the steering yaw: from a ground yaw of
	# 0 it moves toward steer x air_yaw_max by air_yaw_accel x dt (drive_drift_end_test.gd pins the air yaw).
	assert_float(_yaw(state, CART_TOP, 1.0, 1.0, Fixtures.ROAD_ID, false)).is_equal_approx(CART_AIR_YAW_ACCEL * DT, YAW_TOLERANCE)
