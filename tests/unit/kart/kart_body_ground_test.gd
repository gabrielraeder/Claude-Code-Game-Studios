extends GdUnitTestSuite
## Core-rebuild story 010: the native KartBody ground half (integration and slope, ride spring, up guard, bank).
## Fixtures are code-built TrackCollisionData (kart_fixtures.gd): flat, a 10 degree slope, a 30 degree bank, a 0.2 m step,
## surface quadrants.
##
## Story acceptance criteria -> GDD source -> tests:
##   Integration and slope (Kart Physics AC-1)
##       test_flat_ground_speed_equals_target_speed_exactly, test_uphill_10_degrees_loses_slope_gravity_per_tick
##   Ride spring (AC-10)
##       test_ride_spring_settles_after_a_02_m_drop_at_rest (also far from the origin), test_ride_spring_gap_between_clamp_and_takeoff,
##       test_ride_spring_lifts_a_kart_sunk_below_the_plane, test_ride_spring_settles_after_driving_over_a_step_down,
##       test_steady_climb_keeps_the_ride_offset_near_zero, test_takeoff_by_gap_*
##   Up guard (AC-12)
##       test_smooth_up_with_opposite_target_*, test_body_with_opposite_up_target_keeps_an_orthonormal_basis
##   Bank (AC-13)
##       test_bank_30_degrees_first_tick_moves_up_6_25_degrees, test_bank_settled_up_equals_the_ground_normal (Cart and Bike),
##       test_basis_stays_orthonormal_after_36000_ticks
## Plus: airborne up and surface (test_airborne_*), heading carried with up, surface majority and ties, partial rays,
## SURFACE_NONE as a miss, no stale hit, determinism, the factory and one refusal per bound method.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

## Tick time passed to the query (the mover tests of the feed-forward pass their own).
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
## AC-10 pinned first ticks of a 0.2 m drop (spring 900, damping 42, dt 1/60) and their tolerance.
const DROP_TICK_1: float = 0.15
const DROP_TICK_2: float = 0.0975
const DROP_PIN_TOLERANCE: float = 1e-4
## A float tolerance for positions on the flat fixture.
const POSITION_TOLERANCE: float = 1e-4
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
## Angle tolerance (rad) of the per-tick heading advance (float32 vectors).
const HEADING_STEP_TOLERANCE: float = 2e-6
## Upper bound (m) of the ride offset while climbing a slope from a flat start (measured peak 0.0068 at tick 6, while up swings).
const CLIMB_MAX_OFFSET: float = 0.01
## Distance from the origin of the far-from-origin ride test (float32 resolution is about 1.2e-4 m there).
const FAR: float = 1500.0
## Heading yaw (degrees) of the carried-heading test: not perpendicular to the tilt axis.
const CARRY_YAW_DEGREES: float = 45.0
## Surface ids of the quadrant tests (non-zero, in the fixture registry: 7, 42, 3).
const ID_A: int = 7
const ID_B: int = 42
const ID_C: int = 3
## Ride spring ceiling of the GDD (AC-10: never above 0.3 m), independent of the data value.
const RIDE_CEILING: float = 0.3
## The feed-forward clamp of the cart (m/s); the test checks the data value against it.
const TARGET_CLAMP: float = 30.0
## Rising platform of the feed-forward tests: centre height of the box, its half extents, and the rise speeds (m/s).
const PLATFORM_Y: float = 18.0
const PLATFORM_HALF: Vector3 = Vector3(20.0, 2.0, 20.0)
## Story 021 (platform carry, ADR-0003 section 9): a kart grounded on a mover is carried by its pose delta over (t - DT, t), so
## a mover can no longer move relative to a kart riding it. The moving-plane fixtures here therefore do one tick's motion during
## (0, MOVE_END_T) and then hold still, and their second tick runs at MOVED_TICK_T: the carry window (DT, 2 DT) sees a still
## platform while the plane has moved by one tick's worth since the tick-1 contact (the same relative motion as before).
const MOVE_END_T: float = DT / 2.0
const MOVED_TICK_T: float = 2.0 * DT
## Key time (s) after which the moving-plane fixtures stay still until their loop period.
const HOLD_KEY_T: float = 1.0
const CLAMP_RISE_SPEED: float = 36.0
const SAME_SET_RISE_SPEED: float = 20.0
## Ride velocity (m/s) after tick 2 of the clamp test with the target clamped to 30 m/s (29.475 unclamped).
const CLAMPED_RIDE_VELOCITY: float = 25.275
## The platform slides in +X while it rises, so the right-hand probes (x = 0.75) join the hits between tick 1 and tick 2.
const SLIDE_SPEED: float = 5.0
const PLATFORM_EDGE_START: float = 0.71
## Kart gap (m) above the platform at the start of the clamp test, and the tolerance of the ride velocity checks (m/s).
const CLAMP_START_GAP: float = 0.3
const RIDE_VELOCITY_TOLERANCE: float = 0.05
## Heading flat length (m) of the near-degenerate pose: above HEADING_EPSILON (1e-4), so place() accepts it.
const NEAR_PARALLEL_FLAT: float = 2e-4
## Ticks of the determinism run.
const DETERMINISM_TICKS: int = 600

var _queries: Array[CollisionQuery] = []
var _bodies: Array[KartBody] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for body: KartBody in _bodies:
		body.dispose()
	_bodies.clear()
	for query: CollisionQuery in _queries:
		query.dispose()
	_queries.clear()


# --- helpers --------------------------------------------------------------------------------------------------------

func _build_query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(data)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


func _body(vehicle_path: String) -> KartBody:
	var body: KartBody = KartBody.create(Fixtures.packed(vehicle_path))
	assert_object(body).is_not_null()
	_bodies.append(body)
	return body


func _grip(vehicle_path: String) -> float:
	return KartDataLoader.load_vehicle(vehicle_path).grip


func _both() -> Array[String]:
	return [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]


func _max_basis_error(basis: Basis) -> float:
	var worst: float = 0.0
	var axes: Array[Vector3] = [basis.x, basis.y, basis.z]
	for i in 3:
		worst = maxf(worst, absf(axes[i].length() - 1.0))
		worst = maxf(worst, absf(axes[i].dot(axes[(i + 1) % 3])))
	return worst


func _is_finite_basis(basis: Basis) -> bool:
	return basis.x.is_finite() and basis.y.is_finite() and basis.z.is_finite()


## A kart standing on flat ground at [param at], at rest, on a fresh flat query.
func _flat_rest(vehicle_path: String, at: Vector3) -> Array:
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(vehicle_path)
	body.place(at, Basis())
	return [body, query]


# --- AC-1: integration and slope --------------------------------------------------------------------------------------

func test_flat_ground_speed_equals_target_speed_exactly() -> void:
	for path: String in _both():
		# Arrange
		var pair: Array = _flat_rest(path, Vector3.ZERO)
		var body: KartBody = pair[0]
		var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, _grip(path))
		for tick in 5:
			# Act
			body.step(row, pair[1], T)
			# Assert
			assert_float(body.get_speed()).override_failure_message("%s tick %d" % [path, tick]).is_equal(DRIVE_SPEED)
			assert_bool(body.is_grounded()).is_true()


func test_uphill_10_degrees_loses_slope_gravity_per_tick() -> void:
	for path: String in _both():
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


# --- AC-10: ride spring ------------------------------------------------------------------------------------------------

func test_ride_spring_settles_after_a_02_m_drop_at_rest() -> void:
	# Arrange: the ground is 0.2 m below the kart (as after a step down), the kart at rest. The gap is the physical height
	# above the plane (position.y), checked every tick, not only the clamped ride_offset.
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 0.2, 0))
	var body: KartBody = pair[0]
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH))
	var max_gap: float = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap
	assert_float(max_gap).is_equal(RIDE_CEILING)
	var reached_floor: bool = false
	# Act
	for tick in 60:
		body.step(row, pair[1], T)
		var gap: float = body.get_position().y
		# Assert: never below the floor, never above the ceiling, and the offset is the gap.
		assert_float(gap).override_failure_message("tick %d" % (tick + 1)).is_between(-POSITION_TOLERANCE, RIDE_CEILING + POSITION_TOLERANCE)
		assert_float(body.get_ride_offset()).is_equal_approx(gap, POSITION_TOLERANCE)
		# AC-10: the offset itself is never below 0 and never above the GDD ceiling of 0.3 (not only the data value), every tick.
		assert_float(body.get_ride_offset()).override_failure_message("tick %d" % (tick + 1)).is_between(0.0, RIDE_CEILING)
		if tick == 0:
			assert_float(body.get_ride_offset()).is_equal_approx(DROP_TICK_1, DROP_PIN_TOLERANCE)
		if tick == 1:
			assert_float(body.get_ride_offset()).is_equal_approx(DROP_TICK_2, DROP_PIN_TOLERANCE)
		if tick + 1 >= SETTLE_TICKS:
			assert_float(gap).override_failure_message("tick %d" % (tick + 1)).is_between(-POSITION_TOLERANCE, SETTLE_TOLERANCE)
		# A single overshoot: once the offset reaches the floor it never leaves it by more than the tolerance.
		if body.get_ride_offset() <= 0.0:
			reached_floor = true
		if reached_floor:
			assert_float(body.get_ride_offset()).is_between(0.0, SETTLE_TOLERANCE)
	assert_bool(reached_floor).is_true()
	assert_bool(body.is_grounded()).is_true()
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(0)


func test_ride_spring_settles_far_from_the_origin() -> void:
	# Arrange: the same drop 1500 m from the origin, where float32 positions resolve about 1.2e-4 m.
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(FAR, 0.2, FAR))
	var body: KartBody = pair[0]
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH))
	# Act / Assert
	for tick in 60:
		body.step(row, pair[1], T)
		if tick + 1 >= SETTLE_TICKS:
			assert_float(body.get_ride_offset()).override_failure_message("tick %d" % (tick + 1)).is_between(0.0, SETTLE_TOLERANCE)
	assert_float(body.get_position().y).is_equal_approx(0.0, SETTLE_TOLERANCE)
	assert_bool(body.is_grounded()).is_true()


func test_ride_spring_gap_between_clamp_and_takeoff_clamps_without_takeoff() -> void:
	# Arrange: 0.44 m above the plane: over the 0.3 m ceiling, under the 0.45 m takeoff gap.
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 0.44, 0))
	var body: KartBody = pair[0]
	var max_gap: float = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap
	# Act
	body.step(Fixtures.intent(0.0, 0.0), pair[1], T)
	# Assert: clamped to the ceiling, still grounded, no takeoff event.
	assert_float(body.get_position().y).is_equal_approx(max_gap, POSITION_TOLERANCE)
	assert_float(body.get_ride_offset()).is_equal_approx(max_gap, POSITION_TOLERANCE)
	assert_bool(body.is_grounded()).is_true()
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(0)


func test_ride_spring_lifts_a_kart_sunk_below_the_plane() -> void:
	# Arrange: 0.1 m under the plane (the rays start 0.5 m above the probe points, so they still hit).
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, -0.1, 0))
	var body: KartBody = pair[0]
	# Act
	body.step(Fixtures.intent(0.0, 0.0), pair[1], T)
	# Assert: the surface is a hard floor: back on the plane, offset 0.
	assert_float(body.get_position().y).is_equal_approx(0.0, POSITION_TOLERANCE)
	assert_float(body.get_ride_offset()).is_equal(0.0)
	assert_bool(body.is_grounded()).is_true()


func test_takeoff_by_gap_happens_above_the_takeoff_gap_only() -> void:
	# Arrange / Act / Assert: 0.46 m above flat ground takes off; 0.44 m does not (the AC-11 numbers).
	var above: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 0.46, 0))
	above[0].step(Fixtures.intent(0.0, 0.0), above[1], T)
	assert_bool(above[0].is_grounded()).is_false()
	assert_int(above[0].get_events() & KartBody.EV_TOOK_OFF).is_equal(KartBody.EV_TOOK_OFF)
	var below: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 0.44, 0))
	below[0].step(Fixtures.intent(0.0, 0.0), below[1], T)
	assert_bool(below[0].is_grounded()).is_true()
	assert_int(below[0].get_events() & KartBody.EV_TOOK_OFF).is_equal(0)


func test_takeoff_with_no_ray_hit_sets_the_event_and_falls_under_gravity() -> void:
	# Arrange: 5 m above the ground: no ray reaches it.
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 5, 0))
	var body: KartBody = pair[0]
	# Act
	for tick in 10:
		body.step(Fixtures.intent(0.0, 0.0), pair[1], T)
	# Assert: ballistic along the per-body gravity vector (no hit, no ground).
	assert_bool(body.is_grounded()).is_false()
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(KartBody.EV_TOOK_OFF)
	assert_float(body.get_velocity().y).is_less(0.0)
	assert_float(body.get_velocity().dot(body.get_gravity().normalized())).is_greater(0.0)
	assert_int(body.get_ray_hit_count()).is_equal(0)


func test_ride_spring_settles_after_driving_over_a_step_down() -> void:
	# Arrange: a 0.2 m step at z = 0; the kart drives +Z across it.
	var query: CollisionQuery = _build_query(Fixtures.step_down_ground(0.2))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, 0.2, -3.0), Fixtures.pose_basis(Vector3.UP, Vector3(0, 0, 1)))
	var row: PackedFloat64Array = Fixtures.intent(6.0, _grip(KartDataLoader.CART_PATH))
	var max_gap: float = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap
	# The rear probe is 0.75 m behind the origin: once z > 0.75 every probe is past the edge.
	var clear_z: float = 0.75
	var cross_tick: int = -1
	# Act
	for tick in 150:
		body.step(row, query, T)
		var gap: float = body.get_position().y
		assert_float(gap).override_failure_message("tick %d" % tick).is_between(-POSITION_TOLERANCE, max_gap + POSITION_TOLERANCE)
		if cross_tick < 0 and body.get_position().z > clear_z:
			cross_tick = tick
		# Assert: 0.25 s after all four probes cleared the edge, the offset is within tolerance and stays there.
		if cross_tick >= 0 and tick >= cross_tick + SETTLE_TICKS:
			assert_float(body.get_ride_offset()).override_failure_message("tick %d" % tick).is_between(0.0, SETTLE_TOLERANCE)
	assert_int(cross_tick).is_greater_equal(0)
	assert_bool(body.is_grounded()).is_true()


func test_steady_climb_keeps_the_ride_offset_near_zero() -> void:
	# Arrange: a 10 degree climb started with the kart's up still flat: up swings to the slope normal while the plane
	# rises along up at speed x sin(10 degrees). The feed-forward keeps the spring from lagging behind the rising plane.
	var query: CollisionQuery = _build_query(Fixtures.slope_ground(10.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, _grip(KartDataLoader.CART_PATH))
	var worst: float = 0.0
	# Act
	for tick in 180:
		body.step(row, query, T)
		worst = maxf(worst, body.get_ride_offset())
		# Assert: after the up smoothing settled, the kart sits on the plane with no lag.
		if tick >= SETTLE_LONG_TICKS - 120:
			assert_float(body.get_ride_offset()).override_failure_message("tick %d" % tick).is_between(0.0, SETTLE_TOLERANCE)
	assert_float(worst).is_less(CLIMB_MAX_OFFSET)
	assert_bool(body.is_grounded()).is_true()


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


func test_zero_gravity_keeps_up_and_stays_finite() -> void:
	# Arrange: no gravity vector (anti-gravity, ADR-0009, may zero it): there is no air up target, so up stays.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.set_gravity(Vector3.ZERO)
	body.place(Vector3(0, 5, 0), Basis())
	# Act
	for tick in 20:
		body.step(Fixtures.intent(0.0, 0.0), query, T)
	# Assert
	assert_bool(_is_finite_basis(body.get_basis())).is_true()
	assert_vector(body.get_up()).is_equal_approx(Vector3.UP, Vector3.ONE * ORTHONORMAL_TOLERANCE)
	assert_vector(body.get_position()).is_equal_approx(Vector3(0, 5, 0), Vector3.ONE * POSITION_TOLERANCE)


# --- Airborne: up and surface state (LP review 1) -------------------------------------------------------------------------

func test_airborne_kart_with_hitting_rays_keeps_air_up_and_surface_state() -> void:
	# Arrange: 0.7 m above a 10 degree slope, flat up: the gap is over the takeoff gap but rays still hit the slope.
	var query: CollisionQuery = _build_query(Fixtures.slope_ground(10.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, 0.7, 0), Basis())
	body.step(Fixtures.intent(0.0, 0.0), query, T)
	assert_bool(body.is_grounded()).is_false()
	var normal_at_takeoff: Vector3 = body.get_ground_normal()
	var surface_at_takeoff: int = body.get_surface_id()
	# Act: a few more ticks while the rays still hit.
	for tick in 3:
		body.step(Fixtures.intent(0.0, 0.0), query, T)
		# Assert: the up target is -gravity (here +Y), never the slope normal; the ground state is not rewritten.
		assert_int(body.get_ray_hit_count()).override_failure_message("tick %d" % tick).is_greater(0)
		assert_float(body.get_up().angle_to(Vector3.UP)).is_less(ORTHONORMAL_TOLERANCE)
		assert_vector(body.get_ground_normal()).is_equal(normal_at_takeoff)
		assert_int(body.get_surface_id()).is_equal(surface_at_takeoff)


# --- AC-13: bank ----------------------------------------------------------------------------------------------------------

func test_bank_30_degrees_first_tick_moves_up_6_25_degrees() -> void:
	for path: String in _both():
		# Arrange: a kart on flat up (+Y) over a 30 degree bank, at rest.
		var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
		var body: KartBody = _body(path)
		body.place(Vector3.ZERO, Basis())
		# Act
		body.step(Fixtures.intent(0.0, _grip(path)), query, T)
		# Assert: the angle moved, and its direction (toward the normal).
		var normal: Vector3 = Fixtures.plane_normal(tan(deg_to_rad(30.0)), 0.0)
		var moved: float = rad_to_deg(Vector3.UP.angle_to(body.get_basis().y))
		assert_float(moved).override_failure_message(path).is_equal_approx(BANK_FIRST_TICK_DEGREES, BANK_FIRST_TICK_TOLERANCE)
		assert_float(rad_to_deg(body.get_basis().y.angle_to(normal))).is_equal_approx(30.0 - moved, BANK_FIRST_TICK_TOLERANCE)
		assert_int(body.get_ray_hit_count()).is_equal(4 if path == KartDataLoader.CART_PATH else 2)


func test_bank_settled_up_equals_the_ground_normal() -> void:
	for path: String in _both():
		# Arrange
		var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
		var body: KartBody = _body(path)
		body.place(Vector3.ZERO, Basis())
		var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(path))
		# Act
		for tick in SETTLE_LONG_TICKS:
			body.step(row, query, T)
		# Assert: basis.y equals the (smoothed) ground normal, which is the mesh normal.
		var tolerance: Vector3 = Vector3.ONE * SETTLED_UP_TOLERANCE
		assert_vector(body.get_basis().y).is_equal_approx(body.get_ground_normal(), tolerance)
		assert_vector(body.get_ground_normal()).is_equal_approx(Fixtures.plane_normal(tan(deg_to_rad(30.0)), 0.0), tolerance)
		assert_float(_max_basis_error(body.get_basis())).is_less(ORTHONORMAL_TOLERANCE)
		assert_float(body.get_ride_offset()).is_between(0.0, SETTLE_TOLERANCE)


func test_heading_is_carried_with_up_on_a_bank() -> void:
	# Arrange: heading 45 degrees off the bank's tilt axis, so a projection and a rotation of the heading differ.
	var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	var heading: Vector3 = Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(CARRY_YAW_DEGREES))
	body.place(Vector3.ZERO, Fixtures.pose_basis(Vector3.UP, heading))
	var normal: Vector3 = Fixtures.plane_normal(tan(deg_to_rad(30.0)), 0.0)
	var expected: Vector3 = Quaternion(Vector3.UP, normal) * heading
	# Act
	for tick in SETTLE_LONG_TICKS:
		body.step(Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH)), query, T)
	# Assert: the heading went through the same rotation as up (the shortest arc from +Y to the normal).
	assert_vector(body.get_heading()).is_equal_approx(expected, Vector3.ONE * SETTLED_UP_TOLERANCE)


func test_basis_stays_orthonormal_after_36000_ticks() -> void:
	# Arrange: the kart turns in place on the bank (yaw every tick) for 10 minutes of simulated time.
	var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, _grip(KartDataLoader.CART_PATH), LONG_RUN_YAW)
	var worst: float = 0.0
	var worst_step: float = 0.0
	var previous_heading: Vector3 = body.get_heading()
	# Act
	for tick in LONG_RUN_TICKS:
		body.step(row, query, T)
		worst = maxf(worst, _max_basis_error(body.get_basis()))
		var heading: Vector3 = body.get_heading()
		# The heading advances by yaw_rate x dt each tick once up has settled.
		if tick >= SETTLE_LONG_TICKS:
			worst_step = maxf(worst_step, absf(previous_heading.angle_to(heading) - LONG_RUN_YAW * DT))
		previous_heading = heading
	# Assert
	assert_bool(_is_finite_basis(body.get_basis())).is_true()
	assert_int(body.get_tick()).is_equal(LONG_RUN_TICKS - 1)
	assert_float(worst).is_less(ORTHONORMAL_TOLERANCE)
	assert_float(worst_step).is_less(HEADING_STEP_TOLERANCE)
	assert_vector(body.get_basis().y).is_equal_approx(body.get_ground_normal(), Vector3.ONE * SETTLED_UP_TOLERANCE)
	assert_bool(body.is_grounded()).is_true()


func test_two_identical_runs_end_in_bit_equal_state() -> void:
	# Arrange: two bodies on two queries of the same bank, the same yawing, driving intents.
	var rows: Array[PackedFloat32Array] = []
	for run in 2:
		var query: CollisionQuery = _build_query(Fixtures.bank_ground(30.0))
		var body: KartBody = _body(KartDataLoader.CART_PATH)
		body.place(Vector3.ZERO, Basis())
		var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, _grip(KartDataLoader.CART_PATH), LONG_RUN_YAW)
		# Act
		for tick in DETERMINISM_TICKS:
			body.step(row, query, T)
		rows.append(body.snapshot_row())
		assert_vector(body.get_up()).is_not_equal(Vector3.UP)
	# Assert
	assert_array(rows[0]).is_equal(rows[1])


# --- Surface id, support, rays --------------------------------------------------------------------------------------------

func _quadrant_step(path: String, ids: Array[int], at: Vector3 = Vector3.ZERO) -> KartBody:
	var query: CollisionQuery = _build_query(Fixtures.quadrant_ground(ids))
	var body: KartBody = _body(path)
	body.place(at, Basis())
	body.step(Fixtures.intent(0.0, 0.0), query, T)
	return body


func test_surface_id_is_the_three_to_one_majority() -> void:
	# Arrange / Act: three probes on ID_A, one on ID_B.
	var body: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_A, ID_B, ID_A, ID_A])
	# Assert
	assert_int(body.get_surface_id()).is_equal(ID_A)
	assert_int(body.get_support_id()).is_equal(0)
	assert_int(body.get_ray_hit_count()).is_equal(4)


func test_surface_id_tie_goes_to_the_lowest_probe_index() -> void:
	# Arrange / Act: a 2-2 tie with the kart centred (probe order: front-left, front-right, rear-left, rear-right).
	var front_a: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_A, ID_A, ID_B, ID_B])
	var front_b: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_B, ID_B, ID_A, ID_A])
	# Assert
	assert_int(front_a.get_surface_id()).is_equal(ID_A)
	assert_int(front_b.get_surface_id()).is_equal(ID_B)


func test_surface_id_tie_ignores_which_probe_is_nearest_the_centre_of_mass() -> void:
	# Arrange / Act: the kart sits 0.3 m right of centre, so the front-right probe (index 1) is the hit nearest the centre of mass while
	# the front-left probe (index 0) is the lowest index. The 2-2 tie belongs to the lowest index (GDD 3.1.8, E-15), not the nearest hit.
	var at: Vector3 = Vector3(0.3, 0.0, 0.0)
	var low_a: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_A, ID_B, ID_A, ID_B], at)
	var low_b: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_B, ID_A, ID_B, ID_A], at)
	# Assert
	assert_int(low_a.get_ray_hit_count()).is_equal(4)
	assert_int(low_a.get_surface_id()).is_equal(ID_A)
	assert_int(low_b.get_surface_id()).is_equal(ID_B)


func test_bike_two_ray_tie_goes_to_the_front_probe() -> void:
	# Arrange / Act: the Bike has 2 centre-line rays: front on ID_A ground, rear on ID_B.
	var body: KartBody = _quadrant_step(KartDataLoader.BIKE_PATH, [ID_A, ID_A, ID_B, ID_B])
	# Assert
	assert_int(body.get_ray_hit_count()).is_equal(2)
	assert_int(body.get_surface_id()).is_equal(ID_A)


func test_partial_ray_hits_use_only_the_rays_that_hit() -> void:
	# Arrange: ground under 1, 2 and 3 of the 4 Cart probes.
	var masks: Array = [[ID_C, Fixtures.NO_QUAD, Fixtures.NO_QUAD, Fixtures.NO_QUAD],
			[ID_C, ID_C, Fixtures.NO_QUAD, Fixtures.NO_QUAD], [ID_C, ID_C, ID_C, Fixtures.NO_QUAD]]
	for k in masks.size():
		var ids: Array[int] = []
		ids.assign(masks[k])
		# Act
		var body: KartBody = _quadrant_step(KartDataLoader.CART_PATH, ids)
		# Assert: hits counted, the body stays grounded, the surface is the one under the hit probes.
		assert_int(body.get_ray_hit_count()).override_failure_message("mask %d" % k).is_equal(k + 1)
		assert_bool(body.is_grounded()).is_true()
		assert_int(body.get_surface_id()).is_equal(ID_C)
		assert_float(body.get_position().y).is_equal_approx(0.0, POSITION_TOLERANCE)


func test_a_surface_none_hit_counts_as_a_miss() -> void:
	# Arrange: one quadrant's faces carry SURFACE_NONE (-1). The id check would refuse such data, so the native query is built
	# directly from the packed data; the body must not use that hit.
	var data: TrackCollisionData = Fixtures.quadrant_ground([ID_A, ID_A, ID_A, CollisionQuery.SURFACE_NONE])
	var query: CollisionQuery = CollisionQuery.create(data.pack_native())
	assert_object(query).is_not_null()
	_queries.append(query)
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	# Act
	body.step(Fixtures.intent(0.0, 0.0), query, T)
	# Assert: 3 of 4 rays count; the surface is never -1.
	assert_int(body.get_ray_hit_count()).is_equal(3)
	assert_int(body.get_surface_id()).is_equal(ID_A)
	assert_bool(body.is_grounded()).is_true()


func test_no_stale_hit_is_reused_after_a_miss() -> void:
	# Arrange: a first tick over full ID_A ground fills all four hits; the second tick runs over ground with one ID_B quadrant only.
	var full: CollisionQuery = _build_query(Fixtures.quadrant_ground([ID_A, ID_A, ID_A, ID_A]))
	var partial: CollisionQuery = _build_query(Fixtures.quadrant_ground([Fixtures.NO_QUAD, Fixtures.NO_QUAD, Fixtures.NO_QUAD, ID_B]))
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis())
	body.step(Fixtures.intent(0.0, 0.0), full, T)
	assert_int(body.get_surface_id()).is_equal(ID_A)
	# Act
	body.step(Fixtures.intent(0.0, 0.0), partial, T)
	# Assert: one ray hit, and the surface is what that ray read, not the three stale ID_A hits.
	assert_int(body.get_ray_hit_count()).is_equal(1)
	assert_int(body.get_surface_id()).is_equal(ID_B)


# --- Feed-forward of the ride spring (GDD 3.1.8 step 6) -------------------------------------------------------------------

## Ground that is flat at y = 0 plus a BOX mover (id 1, surface 0) whose top is PLATFORM_Y + 2 at t = 0 and moves one tick's worth of
## [param rise] m/s up and [param slide] m/s in +X during (0, MOVE_END_T), then holds still (see MOVED_TICK_T); its right edge is at
## x = [param edge] at t = 0. The flat ground is far out of the rays' reach.
func _rising_platform(rise: float, slide: float, edge: float) -> CollisionQuery:
	var start: Vector3 = Vector3(edge - PLATFORM_HALF.x, PLATFORM_Y, 0.0)
	var moved: Vector3 = start + Vector3(slide, rise, 0.0) * DT
	var box: MoverDef = CollisionFixtures.mover(1, MoverDef.Shape.BOX, 2.0, [0.0, MOVE_END_T, HOLD_KEY_T], [start, moved, moved],
			[CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = PLATFORM_HALF
	box.wall_attr_id = 17
	var data: TrackCollisionData = Fixtures.flat_ground()
	data.movers = [box]
	return _build_query(data)


func test_feed_forward_is_clamped_to_ride_max_target_speed() -> void:
	# Arrange: the platform rises 36 m/s (0.6 m per tick), faster than the 30 m/s clamp. The kart starts 0.3 m above it, so after
	# tick 1 it still hovers near 0.2 m and its rays (0.5 m above the probe points) still reach the platform top at tick 2.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	assert_float(stats.ride_max_target_speed).is_equal(TARGET_CLAMP)
	var query: CollisionQuery = _rising_platform(CLAMP_RISE_SPEED, 0.0, PLATFORM_HALF.x)
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	var top: float = PLATFORM_Y + PLATFORM_HALF.y
	body.place(Vector3(0, top + CLAMP_START_GAP, 0), Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	# Act
	body.step(row, query, 0.0)
	body.step(row, query, MOVED_TICK_T)
	# Assert: the plane rose 0.6 m along up (36 m/s unclamped) and is still hit. Tick 1 left the velocity at -4.5 and the gap at 0.225, so
	# tick 2 gives -4.5 + (900 x 0.375 + 42 x (target + 4.5)) / 60: 25.275 with the target clamped to 30, 29.475 with the raw 36.
	assert_int(body.get_ray_hit_count()).is_equal(4)
	assert_bool(body.is_grounded()).is_true()
	assert_float(body.get_ride_velocity()).is_equal_approx(CLAMPED_RIDE_VELOCITY, RIDE_VELOCITY_TOLERANCE)


func test_feed_forward_follows_a_rising_plane_when_the_ray_set_is_unchanged() -> void:
	# Arrange: the same platform at 20 m/s (below the clamp) under a kart that stays over it with all four rays.
	var query: CollisionQuery = _rising_platform(SAME_SET_RISE_SPEED, 0.0, PLATFORM_HALF.x)
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, PLATFORM_Y + PLATFORM_HALF.y, 0), Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	# Act
	body.step(row, query, 0.0)
	body.step(row, query, MOVED_TICK_T)
	# Assert: the rate is the plane's own rise speed (the kart is sunk, so the velocity is the target).
	assert_int(body.get_ray_hit_count()).is_equal(4)
	assert_float(body.get_ride_velocity()).is_equal_approx(SAME_SET_RISE_SPEED, RIDE_VELOCITY_TOLERANCE)


func test_feed_forward_is_zero_on_a_tick_where_the_set_of_hit_rays_changes() -> void:
	# Arrange: the platform rises 20 m/s and slides +X at 5 m/s; its right edge starts 0.04 m left of the right probes (x = 0.75), so
	# tick 1 hits with the two left probes only and tick 2 with all four. The contact mean would read as a jump of 20 m/s.
	var query: CollisionQuery = _rising_platform(SAME_SET_RISE_SPEED, SLIDE_SPEED, PLATFORM_EDGE_START)
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(0, PLATFORM_Y + PLATFORM_HALF.y, 0), Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	# Act
	body.step(row, query, 0.0)
	var first_hits: int = body.get_ray_hit_count()
	body.step(row, query, MOVED_TICK_T)
	# Assert: the set changed (2 then 4) and the target rate stayed 0: the velocity is the spring's 900 x 0.333 / 60 = 5 m/s, not 20.
	assert_int(first_hits).is_equal(2)
	assert_int(body.get_ray_hit_count()).is_equal(4)
	assert_float(body.get_ride_velocity()).is_equal_approx(5.0, RIDE_VELOCITY_TOLERANCE)


# --- E-20: a heading nearly parallel to up -----------------------------------------------------------------------------------

func test_pose_with_a_heading_just_above_the_epsilon_keeps_its_heading() -> void:
	# Arrange: the heading is up plus 2e-4 m of +Z: its projection on the up plane is above HEADING_EPSILON, so place() accepts it. (A heading
	# that projects to nothing is refused by place(); the step's last_heading fallback guards drift and cannot be reached from the API.)
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3.ZERO, Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, -NEAR_PARALLEL_FLAT)))
	# Act
	for tick in 5:
		body.step(Fixtures.intent(0.0, 0.0), query, T)
		# Assert
		assert_bool(_is_finite_basis(body.get_basis())).override_failure_message("tick %d" % tick).is_true()
		assert_float(_max_basis_error(body.get_basis())).override_failure_message("tick %d" % tick).is_less(ORTHONORMAL_TOLERANCE)
		assert_vector(body.get_heading()).is_equal_approx(Vector3(0, 0, 1), Vector3.ONE * ORTHONORMAL_TOLERANCE)


func test_snapshot_row_carries_pose_speed_and_tick() -> void:
	# Arrange
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(1, 0, 2))
	var body: KartBody = pair[0]
	body.step(Fixtures.intent(DRIVE_SPEED, _grip(KartDataLoader.CART_PATH)), pair[1], T)
	# Act
	var row: PackedFloat32Array = body.snapshot_row()
	# Assert
	assert_int(row.size()).is_equal(RaceLayout.SNAP_STRIDE)
	assert_float(row[RaceLayout.SNAP_POS]).is_equal_approx(1.0, 1e-4)
	assert_float(row[RaceLayout.SNAP_SPEED]).is_equal_approx(DRIVE_SPEED, 1e-4)
	assert_float(row[RaceLayout.SNAP_TICK]).is_equal(0.0)
	assert_int(int(row[RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)


func test_snapshot_row_carries_the_surface_id_of_each_surface() -> void:
	# Arrange / Act: one step on ground whose probes read ID_A (three) and on ground whose probes read ID_B (three).
	var on_a: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_A, ID_B, ID_A, ID_A])
	var on_b: KartBody = _quadrant_step(KartDataLoader.CART_PATH, [ID_B, ID_A, ID_B, ID_B])
	# Assert: the row's SNAP_SURFACE is the body's surface id as a float, and the two surfaces differ.
	assert_float(on_a.snapshot_row()[RaceLayout.SNAP_SURFACE]).is_equal(float(ID_A))
	assert_float(on_b.snapshot_row()[RaceLayout.SNAP_SURFACE]).is_equal(float(ID_B))


func test_snapshot_row_carries_the_takeoff_event_bit_and_clears_with_the_accessors() -> void:
	# Arrange: 5 m above the ground: the first step takes off.
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3(0, 5, 0))
	var body: KartBody = pair[0]
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_TELEPORTED))
	# Act: clear once before the step, as RaceSim does (events accumulate and are never auto-cleared).
	body.clear_events()
	body.step(Fixtures.intent(0.0, 0.0), pair[1], T)
	# Assert: the row and the accessor show the same bits.
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_TOOK_OFF))
	assert_int(body.get_events()).is_equal(KartBody.EV_TOOK_OFF)
	# Act: the caller clears once per tick (RaceSim does); the next row has no bits.
	body.clear_events()
	body.step(Fixtures.intent(0.0, 0.0), pair[1], T)
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(float(body.get_events()))
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(0.0)


# --- Factory, place and guards -----------------------------------------------------------------------------------------------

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


func test_place_with_a_degenerate_basis_is_refused_and_changes_nothing() -> void:
	# Arrange: +Z (so the heading) parallel to up: no heading on the up plane.
	var body: KartBody = _body(KartDataLoader.CART_PATH)
	body.place(Vector3(1, 2, 3), Basis())
	# Act / Assert
	await assert_error(func() -> void: body.place(Vector3.ZERO, Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 1, 0)))) \
			.is_push_error("Condition \"!problem.is_empty()\" is true.")
	assert_vector(body.get_position()).is_equal(Vector3(1, 2, 3))


func test_dispose_is_idempotent_and_refuses_later_calls() -> void:
	# Arrange
	var pair: Array = _flat_rest(KartDataLoader.CART_PATH, Vector3.ZERO)
	var body: KartBody = pair[0]
	# Act
	body.dispose()
	body.dispose()
	# Assert: no error from the second dispose; a step is refused.
	assert_bool(body.is_built()).is_false()
	await assert_error(func() -> void: body.step(Fixtures.intent(1.0, 1.0), pair[1], T)).is_push_error("Condition \"!built\" is true.")


func test_unbuilt_body_refuses_every_bound_method() -> void:
	# Arrange: .new() is unbuilt. Void methods print the condition; value methods also print what they return.
	var body: KartBody = KartBody.new()
	assert_bool(body.is_built()).is_false()
	var void_calls: Array[Callable] = [
		func() -> void: body.place(Vector3.ZERO, Basis()),
		func() -> void: body.set_gravity(Vector3.ZERO),
		func() -> void: body.clear_events(),
		func() -> void: body.step(Fixtures.intent(0.0, 0.0), null, T),
	]
	# Act / Assert
	for call: Callable in void_calls:
		await assert_error(call).is_push_error("Condition \"!built\" is true.")
	var value_calls: Dictionary = {
		"get_position": "Vector3()", "get_basis": "Basis()", "get_up": "Vector3()", "get_heading": "Vector3()",
		"get_velocity": "Vector3()", "get_gravity": "Vector3()", "get_speed": "0.0", "get_ride_offset": "0.0",
		"get_ride_velocity": "0.0", "is_grounded": "false", "get_surface_id": "0", "get_support_id": "0",
		"get_ground_normal": "Vector3()", "get_events": "0", "get_ray_hit_count": "0", "get_tick": "-1",
		"snapshot_row": "row",
	}
	for method: String in value_calls:
		await assert_error(func() -> void: body.call(method)) \
				.is_push_error("Condition \"!built\" is true. Returning: %s" % value_calls[method])
	body.dispose()
