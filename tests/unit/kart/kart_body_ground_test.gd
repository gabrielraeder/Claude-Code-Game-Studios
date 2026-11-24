extends GdUnitTestSuite
## Core-rebuild story 010: the native KartBody ground half (integration and slope, ride spring, up guard, bank).
## Fixtures are code-built TrackCollisionData (kart_fixtures.gd): flat, a 10 degree slope, a 30 degree bank, a 0.2 m step.
##
## Story acceptance criteria -> GDD source -> tests:
##   Integration and slope (Kart Physics AC-1)
##       test_flat_ground_speed_equals_target_speed_exactly, test_uphill_10_degrees_loses_slope_gravity_per_tick
##   Ride spring (AC-10)
##       test_ride_spring_settles_after_a_02_m_drop_at_rest, test_ride_spring_settles_after_driving_over_a_step_down
##   Up guard (AC-12)
##       test_smooth_up_with_opposite_target_is_finite_and_perpendicular_to_heading,
##       test_body_with_opposite_up_target_keeps_an_orthonormal_basis
##   Bank (AC-13)
##       test_bank_30_degrees_first_tick_moves_up_6_25_degrees, test_bank_settled_up_equals_the_ground_normal,
##       test_basis_stays_orthonormal_after_36000_ticks
## Plus: factory and guards (test_create_*, test_unbuilt_*, test_dispose_*), surface id and support (test_surface_*).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")

## Tick time passed to the query: no movers in these fixtures.
const T: float = 0.0
## Seconds per tick (GDScript keeps its own copy; the native one is DogworksCore.SIM_DT).
const DT: float = 1.0 / 60.0
## Target speed (m/s) used where the value is only a driving speed.
const DRIVE_SPEED: float = 12.5
## AC-1: the slope loss per tick the GDD states (1.5 x sin 10 degrees / 60), and its tolerance.
const SLOPE_LOSS: float = 0.00434
const SLOPE_TOLERANCE: float = 0.00001
## AC-10: the ride offset must be this close to 0 after SETTLE_TICKS.
const SETTLE_TOLERANCE: float = 0.004
const SETTLE_TICKS: int = 15
## AC-13 tolerances.
const BANK_FIRST_TICK_DEGREES: float = 6.25
const BANK_FIRST_TICK_TOLERANCE: float = 0.05
const SETTLED_UP_TOLERANCE: float = 1e-4
const ORTHONORMAL_TOLERANCE: float = 1e-5
const LONG_RUN_TICKS: int = 36000
## Ticks that let the up smoothing settle (95% in 0.21 s; this is 3.3 s).
const SETTLE_LONG_TICKS: int = 200
## Yaw rate (rad/s) of the long run, so the heading changes every tick.
const LONG_RUN_YAW: float = 1.0

var _query: CollisionQuery = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after() -> void:
	if _query != null:
		_query.dispose()
		_query = null


# --- helpers --------------------------------------------------------------------------------------------------------

func _build_query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(data)
	assert_str(checked.problem).is_empty()
	_query = checked.query
	return _query


func _body(vehicle_path: String) -> KartBody:
	var body: KartBody = KartBody.create(Fixtures.packed(vehicle_path))
	assert_object(body).is_not_null()
	return body


func _grip(vehicle_path: String) -> float:
	return KartDataLoader.load_vehicle(vehicle_path).grip


func _max_basis_error(basis: Basis) -> float:
	var worst: float = 0.0
	var axes: Array[Vector3] = [basis.x, basis.y, basis.z]
	for i in 3:
		worst = maxf(worst, absf(axes[i].length() - 1.0))
		worst = maxf(worst, absf(axes[i].dot(axes[(i + 1) % 3])))
	return worst


func _is_finite_basis(basis: Basis) -> bool:
	return basis.x.is_finite() and basis.y.is_finite() and basis.z.is_finite()


# --- AC-1: integration and slope --------------------------------------------------------------------------------------

func test_flat_ground_speed_equals_target_speed_exactly() -> void:
	for path: String in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange
		var query: CollisionQuery = _build_query(Fixtures.flat_ground())
		var body: KartBody = _body(path)
		body.place(Vector3.ZERO, Basis())
		var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, _grip(path))
		for tick in 5:
			# Act
			body.step(row, query, T)
			# Assert
			assert_float(body.get_speed()).override_failure_message("%s tick %d" % [path, tick]).is_equal(DRIVE_SPEED)
			assert_bool(body.is_grounded()).is_true()
		body.dispose()
		_query.dispose()


func test_uphill_10_degrees_loses_slope_gravity_per_tick() -> void:
	for path: String in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange: the kart stands on the slope with up equal to the slope normal, heading uphill (-Z).
		var query: CollisionQuery = _build_query(Fixtures.slope_ground(10.0))
		var body: KartBody = _body(path)
		var normal: Vector3 = Fixtures.plane_normal(0.0, -tan(deg_to_rad(10.0)))
		body.place(Vector3.ZERO, Fixtures.pose_basis(normal, Vector3(0, 0, -1)))
		var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, _grip(path))
		for tick in 5:
			# Act
			body.step(row, query, T)
			# Assert
			assert_float(body.get_speed()).override_failure_message("%s tick %d" % [path, tick]) \
					.is_equal_approx(DRIVE_SPEED - SLOPE_LOSS, SLOPE_TOLERANCE)
		body.dispose()
		_query.dispose()


# --- AC-10: ride spring ------------------------------------------------------------------------------------------------

func test_ride_spring_settles_after_a_02_m_drop_at_rest() -> void:
	# Arrange: the ground is 0.2 m below the kart (as after a step down), the kart at rest.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, 0.2, 0), Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH))
	var lowest: float = 0.0
	var highest: float = 0.0
	# Act
	for tick in 60:
		body.step(row, query, T)
		lowest = minf(lowest, body.get_ride_offset())
		highest = maxf(highest, body.get_ride_offset())
		if tick + 1 >= SETTLE_TICKS:
			# Assert: within tolerance from 0.25 s on, and it stays there.
			assert_float(body.get_ride_offset()).override_failure_message("tick %d" % (tick + 1)).is_between(0.0, SETTLE_TOLERANCE)
	# Assert
	assert_float(lowest).is_greater_equal(0.0)
	assert_float(highest).is_less_equal(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap)
	assert_bool(body.is_grounded()).is_true()
	assert_float(body.get_position().y).is_equal_approx(0.0, SETTLE_TOLERANCE)
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(0)


func test_ride_spring_settles_after_driving_over_a_step_down() -> void:
	# Arrange: a 0.2 m step at z = 0; the kart drives +Z across it.
	var query: CollisionQuery = _build_query(Fixtures.step_down_ground(0.2))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, 0.2, -3.0), Fixtures.pose_basis(Vector3.UP, Vector3(0, 0, 1)))
	var row: PackedFloat64Array = Fixtures.intent(6.0, _grip(KartDataLoader.CART_PATH))
	var max_gap: float = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap
	var cross_tick: int = -1
	var lowest: float = 0.0
	var highest: float = 0.0
	# Act
	for tick in 120:
		body.step(row, query, T)
		lowest = minf(lowest, body.get_ride_offset())
		highest = maxf(highest, body.get_ride_offset())
		if cross_tick < 0 and body.get_position().z > 1.0:
			cross_tick = tick
	# Assert: it left the step edge behind, never went below the floor or above the ceiling, never took off,
	# and 0.25 s after all four probes cleared the edge the offset is within tolerance.
	assert_int(cross_tick).is_greater_equal(0)
	assert_float(lowest).is_greater_equal(0.0)
	assert_float(highest).is_less_equal(max_gap)
	assert_bool(body.is_grounded()).is_true()
	assert_float(body.get_ride_offset()).is_between(0.0, SETTLE_TOLERANCE)


# --- AC-12: up guard ----------------------------------------------------------------------------------------------------

func test_smooth_up_with_opposite_target_is_finite_and_perpendicular_to_heading() -> void:
	# Arrange
	var heading: Vector3 = Vector3(0, 0, -1)
	for alpha: float in [0.0, 0.2082, 0.5, 1.0]:
		# Act: target exactly opposite to up.
		var result: Vector3 = KartBody.smooth_up(Vector3.UP, Vector3.DOWN, heading, alpha)
		# Assert
		assert_bool(result.is_finite()).override_failure_message("alpha %f" % alpha).is_true()
		assert_float(result.length()).is_equal_approx(1.0, ORTHONORMAL_TOLERANCE)
		assert_float(result.dot(heading)).is_equal_approx(0.0, ORTHONORMAL_TOLERANCE)
	# A quarter of the way to opposite is 45 degrees about the heading axis.
	var quarter: Vector3 = KartBody.smooth_up(Vector3.UP, Vector3.DOWN, heading, 0.25)
	assert_float(rad_to_deg(Vector3.UP.angle_to(quarter))).is_equal_approx(45.0, 0.01)


func test_body_with_opposite_up_target_keeps_an_orthonormal_basis() -> void:
	# Arrange: an upside-down kart over nothing: no ray hits, so it takes off and the up target is -gravity (exactly opposite).
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, 50, 0), Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)))
	var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	# Act
	for tick in 120:
		body.step(row, query, T)
		# Assert
		assert_bool(_is_finite_basis(body.get_basis())).override_failure_message("tick %d" % tick).is_true()
		assert_float(_max_basis_error(body.get_basis())).override_failure_message("tick %d" % tick).is_less(ORTHONORMAL_TOLERANCE)
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_not_equal(0)
	assert_bool(body.is_grounded()).is_false()
	assert_float(body.get_up().y).is_greater(0.99)


# --- AC-13: bank ----------------------------------------------------------------------------------------------------------

func test_bank_30_degrees_first_tick_moves_up_6_25_degrees() -> void:
	# Arrange: a kart on flat up (+Y) over a 30 degree bank, at rest.
	var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	# Act
	body.step(Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH)), query, T)
	# Assert: the angle moved, and its direction (toward the normal).
	var normal: Vector3 = Fixtures.plane_normal(tan(deg_to_rad(30.0)), 0.0)
	var moved: float = rad_to_deg(Vector3.UP.angle_to(body.get_basis().y))
	assert_float(moved).is_equal_approx(BANK_FIRST_TICK_DEGREES, BANK_FIRST_TICK_TOLERANCE)
	assert_float(rad_to_deg(body.get_basis().y.angle_to(normal))).is_equal_approx(30.0 - moved, BANK_FIRST_TICK_TOLERANCE)
	assert_int(body.get_ray_hit_count()).is_equal(4)


func test_bank_settled_up_equals_the_ground_normal() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH))
	# Act
	for tick in SETTLE_LONG_TICKS:
		body.step(row, query, T)
	# Assert: basis.y equals the (smoothed) ground normal, which is the mesh normal.
	var tolerance: Vector3 = Vector3.ONE * SETTLED_UP_TOLERANCE
	assert_vector(body.get_basis().y).is_equal_approx(body.get_ground_normal(), tolerance)
	assert_vector(body.get_ground_normal()).is_equal_approx(Fixtures.plane_normal(tan(deg_to_rad(30.0)), 0.0), tolerance)
	assert_float(_max_basis_error(body.get_basis())).is_less(ORTHONORMAL_TOLERANCE)
	assert_float(body.get_ride_offset()).is_between(0.0, SETTLE_TOLERANCE)


func test_basis_stays_orthonormal_after_36000_ticks() -> void:
	# Arrange: the kart turns in place on the bank (yaw every tick) for 10 minutes of simulated time.
	var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH), LONG_RUN_YAW)
	var worst: float = 0.0
	# Act
	for tick in LONG_RUN_TICKS:
		body.step(row, query, T)
		if tick % 100 == 0:
			worst = maxf(worst, _max_basis_error(body.get_basis()))
	# Assert
	assert_bool(_is_finite_basis(body.get_basis())).is_true()
	assert_int(body.get_tick()).is_equal(LONG_RUN_TICKS - 1)
	assert_float(_max_basis_error(body.get_basis())).is_less(ORTHONORMAL_TOLERANCE)
	assert_float(worst).is_less(ORTHONORMAL_TOLERANCE)
	assert_vector(body.get_basis().y).is_equal_approx(body.get_ground_normal(), Vector3.ONE * SETTLED_UP_TOLERANCE)
	assert_bool(body.is_grounded()).is_true()


# --- Surface id, support, snapshot row ------------------------------------------------------------------------------------

func test_surface_and_support_come_from_the_ground_hits() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	assert_int(body.get_surface_id()).is_equal(0)
	# Act
	body.step(Fixtures.intent(0.0, 0.0), query, T)
	# Assert
	assert_int(body.get_surface_id()).is_equal(Fixtures.ROAD_ID)
	assert_int(body.get_support_id()).is_equal(0)
	assert_int(body.get_ray_hit_count()).is_equal(4)


func test_snapshot_row_carries_pose_speed_and_tick() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(1, 0, 2), Basis())
	body.step(Fixtures.intent(DRIVE_SPEED, _grip(KartDataLoader.CART_PATH)), query, T)
	# Act
	var row: PackedFloat32Array = body.snapshot_row()
	# Assert
	assert_int(row.size()).is_equal(RaceLayout.SNAP_STRIDE)
	assert_float(row[RaceLayout.SNAP_POS]).is_equal_approx(1.0, 1e-4)
	assert_float(row[RaceLayout.SNAP_SPEED]).is_equal_approx(DRIVE_SPEED, 1e-4)
	assert_float(row[RaceLayout.SNAP_TICK]).is_equal(0.0)
	assert_int(int(row[RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)


# --- Factory and guards -----------------------------------------------------------------------------------------------------

func test_create_with_an_unknown_key_returns_null_and_validate_names_it() -> void:
	# Arrange
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	packed["extra"] = 1
	# Act / Assert
	assert_str(KartBody.validate_packed(packed)).contains("extra")
	assert_str(KartBody.validate_packed(Fixtures.packed(KartDataLoader.CART_PATH))).is_empty()
	var made: Array = []
	await assert_error(func() -> void: made.append(KartBody.create(packed))).is_push_error("Method/function failed. Returning: Ref<KartBody>()")
	assert_object(made[0]).is_null()


func test_dispose_is_idempotent_and_refuses_later_calls() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	# Act
	body.dispose()
	body.dispose()
	# Assert: no error from the second dispose; a step is refused and changes nothing.
	assert_bool(body.is_built()).is_false()
	await assert_error(func() -> void: body.step(Fixtures.intent(1.0, 1.0), query, T)).is_push_error("Condition \"!built\" is true.")
	assert_int(KartBody.new().get_tick()).is_equal(-1)


func test_unbuilt_body_refuses_every_accessor() -> void:
	# Arrange
	var body: KartBody = KartBody.new()
	# Act / Assert: .new() is unbuilt; place refuses.
	assert_bool(body.is_built()).is_false()
	await assert_error(func() -> void: body.place(Vector3.ZERO, Basis())).is_push_error("Condition \"!built\" is true.")
