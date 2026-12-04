extends GdUnitTestSuite
## Core-rebuild story 015: the native KartBody air half (takeoff, air, landing, hop; ADR-0003 sections 3, 5 and 8).
## Fixtures are code-built TrackCollisionData (kart_fixtures.gd): flat ground, a box platform that drops in one tick, a ramp
## with a lip, a 10 degree slope and a ledge from a deck onto mud. A physical hop needs hop_speed > 0: the tests set it in the
## packed vehicle Dictionary only (the shipped data keeps 0.0 through parity).
##
## Story acceptance criteria -> GDD source -> tests:
##   Takeoff threshold and landing (Kart Physics AC-11)
##       test_drop_of_0_46_m_in_one_tick_takes_off_and_0_44_m_does_not,
##       test_launched_5_m_s_along_up_lands_after_0_5_s_with_impact_5,
##       test_speed_after_a_landing_on_a_slope_is_velocity_dot_heading, test_speed_after_a_driving_hop_is_velocity_dot_heading
##   Ramp lip (AC-14)
##       test_ramp_lip_at_26_m_s_takes_off_and_the_landing_reports_airtime_and_impact
##   Hop (ADR-0003 Validation Criteria, GDD P9)
##       test_hop_takes_off_on_the_same_tick_past_the_ride_clamp_with_both_event_bits,
##       test_hop_flight_reports_hop_airborne_at_landing, test_hop_with_the_shipped_zero_hop_speed_stays_on_the_ground,
##       test_hop_pressed_in_the_air_does_nothing, test_takeoff_by_gap_wins_over_a_hop_on_the_same_tick
##   Surface in the air (Track Collision AC-5)
##       test_airborne_kart_keeps_its_surface_and_lands_on_mud_on_that_tick
## Plus: the landing payload clears with the event bits and on place(), determinism of a hop flight, one refusal per new
## bound method.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

## Tick time passed to the query where nothing moves.
const T: float = 0.0
## Seconds per tick (GDScript keeps its own copy; the native one is DogworksCore.SIM_DT).
const DT: float = 1.0 / 60.0
## Gravity magnitude of the shipped vehicles (GDD 4.11), checked against the data.
const GRAVITY: float = 20.0
## AC-11: the two drops and the takeoff gap they straddle.
const DROP_TAKES_OFF: float = 0.46
const DROP_STAYS: float = 0.44
const TAKEOFF_GAP: float = 0.45
## AC-11: the launch speed along up, the flight time, its tolerance (one tick), the impact and its tolerance.
const LAUNCH_SPEED: float = 5.0
const FLIGHT_TIME: float = 0.5
const IMPACT: float = 5.0
const IMPACT_TOLERANCE: float = 0.2
## A float tolerance for positions, velocities and speeds built from float32 vectors.
const TOLERANCE: float = 1e-4
## Largest number of ticks any flight here may take before the test gives up.
const MAX_TICKS: int = 600
## Grip (1/s) that makes the integration blend complete in one tick (grip x dt = 1): the velocity is heading x speed.
const INSTANT_GRIP: float = 60.0
## Dropping platform: centre height of the box and its half extents (the flat ground at y = 0 is out of the rays' reach).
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
## AC-14: the ramp (degrees and length, m), the speed at the lip, and the start of the run-up (m in +Z).
const RAMP_DEGREES: float = 10.0
const RAMP_LENGTH: float = 15.0
const LIP_SPEED: float = 26.0
const RUN_UP_START: float = 10.0
## AC-14: the airtime may differ from the continuous ballistic time (GDD 4.11) by this much (semi-implicit Euler, the tick
## grid and the kart's tilt at the lip).
const BALLISTIC_TOLERANCE: float = 3.0 / 60.0
## Slope landing: the slope (degrees) and the drop height (m), well above the rays' reach.
const SLOPE_DEGREES: float = 10.0
const SLOPE_DROP_HEIGHT: float = 3.0
## Forward speed (m/s) of the driving hop.
const DRIVE_SPEED: float = 12.5
## AC-5: the deck height (m) of the ledge, the run-off speed (m/s) and where the kart starts (m from the edge, -Z).
const LEDGE_HEIGHT: float = 2.0
const LEDGE_SPEED: float = 8.0
const LEDGE_START: float = -3.0
## AC-5: surface ids of the ledge (CollisionFixtures.non_contiguous_registry(): 7 is grass, 42 is mud).
const DECK_ID: int = 7
const MUD_ID: int = 42
## Hop: a kart 0.29 m above the plane, just under the 0.3 m ride ceiling, so a 5 m/s hop ends the tick above it.
const HOP_START_GAP: float = 0.29
const RIDE_CEILING: float = 0.3
## Height (m) of a kart that is airborne well above flat ground.
const HIGH: float = 5.0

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


## A cart body; [param hop_speed] > 0 sets the packed vehicle's hop_speed (a test fixture: the data file is not touched).
func _body(hop_speed: float = 0.0) -> KartBody:
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	if hop_speed > 0.0:
		var vehicle: Dictionary = packed["vehicle"]
		vehicle["hop_speed"] = hop_speed
	var body: KartBody = KartBody.create(packed)
	assert_object(body).is_not_null()
	_bodies.append(body)
	return body


## One intent row with the hop flag set.
func _hop_intent(target_speed: float, grip: float) -> PackedFloat64Array:
	var row: PackedFloat64Array = Fixtures.intent(target_speed, grip)
	row[3] = 1.0
	return row


## A flat ground plus a BOX platform (id 1) whose top is at PLATFORM_Y + 2 at t = 0 and sinks [param drop_per_tick] m during
## (0, MOVE_END_T), then holds still (see MOVED_TICK_T).
func _dropping_platform(drop_per_tick: float) -> CollisionQuery:
	var start: Vector3 = Vector3(0.0, PLATFORM_Y, 0.0)
	var dropped: Vector3 = start - Vector3(0.0, drop_per_tick, 0.0)
	var box: MoverDef = CollisionFixtures.mover(1, MoverDef.Shape.BOX, 2.0, [0.0, MOVE_END_T, HOLD_KEY_T], [start, dropped, dropped],
			[CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = PLATFORM_HALF
	box.wall_attr_id = 17
	var data: TrackCollisionData = Fixtures.flat_ground()
	data.movers = [box]
	return _build_query(data)


## Steps [param body] with [param first] once and then [param rest] until it lands (events cleared before every step, as
## RaceSim does). Returns the 1-based tick of the takeoff and of the landing (-1 if none), the velocity before the landing tick
## and the takeoff count.
func _fly(body: KartBody, query: CollisionQuery, first: PackedFloat64Array, rest: PackedFloat64Array) -> Dictionary:
	var out: Dictionary = {"takeoff": -1, "landing": -1, "takeoffs": 0, "before_landing": Vector3.ZERO, "takeoff_velocity": Vector3.ZERO}
	for tick in MAX_TICKS:
		var before: Vector3 = body.get_velocity()
		body.clear_events()
		body.step(first if tick == 0 else rest, query, T)
		if body.get_events() & KartBody.EV_TOOK_OFF:
			out["takeoffs"] += 1
			if out["takeoff"] < 0:
				out["takeoff"] = tick + 1
				out["takeoff_velocity"] = body.get_velocity()
		if body.get_events() & KartBody.EV_LANDED:
			out["landing"] = tick + 1
			out["before_landing"] = before
			return out
	return out


# --- AC-11: takeoff threshold and landing ------------------------------------------------------------------------------

func test_drop_of_0_46_m_in_one_tick_takes_off_and_0_44_m_does_not() -> void:
	assert_float(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).air_takeoff_gap).is_equal(TAKEOFF_GAP)
	for drop: float in [DROP_TAKES_OFF, DROP_STAYS]:
		# Arrange: a kart at rest on the platform top (tick 1 at t = 0: grounded, no event).
		var query: CollisionQuery = _dropping_platform(drop)
		var body: KartBody = _body()
		body.place(Vector3(0, PLATFORM_Y + PLATFORM_HALF.y, 0), Basis())
		var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
		body.clear_events()
		body.step(row, query, 0.0)
		assert_bool(body.is_grounded()).is_true()
		assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(0)
		# Act: the platform has dropped by `drop` since the last tick's contact (the carry window sees it still: MOVED_TICK_T).
		body.clear_events()
		body.step(row, query, MOVED_TICK_T)
		# Assert: above the 0.45 m takeoff gap the kart takes off; below it the spring holds it (clamped to 0.3 m).
		assert_int(body.get_ray_hit_count()).is_equal(4)
		var took_off: bool = drop > TAKEOFF_GAP
		assert_bool(body.is_grounded()).override_failure_message("drop %f" % drop).is_equal(not took_off)
		assert_int(body.get_events() & KartBody.EV_TOOK_OFF).override_failure_message("drop %f" % drop) \
				.is_equal(KartBody.EV_TOOK_OFF if took_off else 0)
		assert_int(body.get_events() & KartBody.EV_HOP_AIRBORNE).is_equal(0)


func test_launched_5_m_s_along_up_lands_after_0_5_s_with_impact_5() -> void:
	# Arrange: a kart at rest on level ground, launched along up at 5 m/s (the hop with hop_speed 5: the one launch the body
	# has before the launch event of the cannons).
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3.ZERO, Basis())
	assert_vector(body.get_gravity()).is_equal(Vector3(0, -GRAVITY, 0))
	# Act
	var flight: Dictionary = _fly(body, query, _hop_intent(0.0, 0.0), Fixtures.intent(0.0, 0.0))
	# Assert: lands 0.50 s +/- 1 tick after the takeoff, with impact 5.0 +/- 0.2 m/s and the airtime reported.
	assert_int(flight["takeoff"]).is_equal(1)
	assert_int(flight["landing"]).is_greater(0)
	var flight_time: float = (flight["landing"] - flight["takeoff"]) * DT
	assert_float(flight_time).is_between(FLIGHT_TIME - DT - TOLERANCE, FLIGHT_TIME + DT + TOLERANCE)
	assert_float(body.get_land_impact()).is_between(IMPACT - IMPACT_TOLERANCE, IMPACT + IMPACT_TOLERANCE)
	assert_float(body.get_land_airtime()).is_equal_approx(flight_time, TOLERANCE)
	# The landing: grounded, snapped to the plane, no velocity along up left, speed = velocity . heading.
	assert_bool(body.is_grounded()).is_true()
	assert_float(body.get_position().y).is_equal_approx(0.0, TOLERANCE)
	assert_float(body.get_ride_offset()).is_equal(0.0)
	assert_float(body.get_velocity().dot(body.get_up())).is_equal_approx(0.0, TOLERANCE)
	assert_float(body.get_speed()).is_equal_approx(body.get_velocity().dot(body.get_heading()), TOLERANCE)
	assert_float(body.get_air_time()).is_equal(0.0)
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_LANDED))


func test_speed_after_a_landing_on_a_slope_is_velocity_dot_heading() -> void:
	# Arrange: a kart at rest 3 m above a 10 degree slope (no ray reaches it): it falls straight down onto the slope.
	var query: CollisionQuery = _build_query(Fixtures.slope_ground(SLOPE_DEGREES))
	var body: KartBody = _body()
	body.place(Vector3(0, SLOPE_DROP_HEIGHT, 0), Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	# Act
	var flight: Dictionary = _fly(body, query, row, row)
	# Assert: the component along the slope normal is gone, and what is left along the slope gives the speed (downhill, so
	# negative for a kart heading uphill): speed is taken from the velocity only after the removal.
	assert_int(flight["landing"]).is_greater(0)
	var normal: Vector3 = Fixtures.plane_normal(0.0, -tan(deg_to_rad(SLOPE_DEGREES)))
	assert_vector(body.get_ground_normal()).is_equal_approx(normal, Vector3.ONE * TOLERANCE)
	assert_float(body.get_velocity().dot(normal)).is_equal_approx(0.0, TOLERANCE)
	assert_float(body.get_speed()).is_equal_approx(body.get_velocity().dot(body.get_heading()), TOLERANCE)
	assert_float(body.get_speed()).is_less(0.0)
	# The impact is the into-ground speed along the landing normal: the last air velocity plus one tick of gravity, dotted with it.
	var into: Vector3 = flight["before_landing"] + Vector3(0, -GRAVITY * DT, 0)
	assert_float(body.get_land_impact()).is_equal_approx(-into.dot(normal), TOLERANCE)


func test_speed_after_a_driving_hop_is_velocity_dot_heading() -> void:
	# Arrange: a kart driving at 12.5 m/s on flat ground hops (hop_speed 5) and keeps the throttle.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(DRIVE_SPEED, INSTANT_GRIP)
	body.step(row, query, T)
	# Act
	var flight: Dictionary = _fly(body, query, _hop_intent(DRIVE_SPEED, INSTANT_GRIP), row)
	# Assert: the forward velocity was kept through the flight (no grip in the air) and becomes the speed at landing.
	assert_int(flight["landing"]).is_greater(0)
	assert_float(body.get_speed()).is_equal_approx(body.get_velocity().dot(body.get_heading()), TOLERANCE)
	assert_float(body.get_speed()).is_equal_approx(DRIVE_SPEED, TOLERANCE)
	assert_float(body.get_velocity().y).is_equal_approx(0.0, TOLERANCE)


# --- AC-14: ramp lip ------------------------------------------------------------------------------------------------------

func test_ramp_lip_at_26_m_s_takes_off_and_the_landing_reports_airtime_and_impact() -> void:
	# Arrange: a kart at 26 m/s (instant grip) on the run-up, heading -Z toward a 10 degree, 15 m ramp.
	var query: CollisionQuery = _build_query(Fixtures.ramp_lip_ground(RAMP_DEGREES, RAMP_LENGTH))
	var body: KartBody = _body()
	body.place(Vector3(0, 0, RUN_UP_START), Basis())
	var row: PackedFloat64Array = Fixtures.intent(LIP_SPEED, INSTANT_GRIP)
	var lip_height: float = RAMP_LENGTH * tan(deg_to_rad(RAMP_DEGREES))
	var takeoff_z: float = INF
	var takeoff_y: float = 0.0
	var takeoff_vy: float = 0.0
	var takeoffs: int = 0
	var landing: int = -1
	var takeoff_tick: int = -1
	var before: Vector3 = Vector3.ZERO
	# Act
	for tick in MAX_TICKS:
		var velocity_before: Vector3 = body.get_velocity()
		body.clear_events()
		body.step(row, query, T)
		if body.get_events() & KartBody.EV_TOOK_OFF:
			takeoffs += 1
			takeoff_tick = tick + 1
			takeoff_z = body.get_position().z
			takeoff_y = body.get_position().y
			takeoff_vy = body.get_velocity().y
		if body.get_events() & KartBody.EV_LANDED:
			landing = tick + 1
			before = velocity_before
			break
	# Assert: one takeoff, at the lip (not at the concave foot of the ramp), climbing.
	assert_int(takeoffs).is_equal(1)
	assert_float(takeoff_z).is_less_equal(-RAMP_LENGTH)
	assert_float(takeoff_vy).is_greater(0.0)
	assert_int(landing).is_greater(takeoff_tick)
	# The landing reports the airtime of the flight and the impact: the into-ground speed of the landing tick (the last air
	# velocity plus one tick of gravity, on level ground).
	var airtime: float = (landing - takeoff_tick) * DT
	assert_float(body.get_land_airtime()).is_equal_approx(airtime, TOLERANCE)
	assert_float(body.get_land_impact()).is_equal_approx(-(before.y - GRAVITY * DT), TOLERANCE)
	assert_bool(body.get_land_hop_airborne()).is_false()
	# GDD 4.11: the airtime is the ballistic time from the lip height down to the ground, within the tick grid.
	var ballistic: float = (takeoff_vy + sqrt(takeoff_vy * takeoff_vy + 2.0 * GRAVITY * takeoff_y)) / GRAVITY
	assert_float(airtime).is_equal_approx(ballistic, BALLISTIC_TOLERANCE)
	assert_float(takeoff_y).is_equal_approx(lip_height, RIDE_CEILING)
	assert_bool(body.is_grounded()).is_true()
	assert_float(body.get_speed()).is_equal_approx(body.get_velocity().dot(body.get_heading()), TOLERANCE)


# --- Hop (ADR-0003 section 3, GDD P9) --------------------------------------------------------------------------------------

func test_hop_takes_off_on_the_same_tick_past_the_ride_clamp_with_both_event_bits() -> void:
	# Arrange: 0.29 m above flat ground, just under the 0.3 m ride ceiling; hop_speed 5 (fixture only).
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3(0, HOP_START_GAP, 0), Basis())
	assert_float(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ride_max_gap).is_equal(RIDE_CEILING)
	body.clear_events()
	# Act
	body.step(_hop_intent(0.0, 0.0), query, T)
	# Assert: airborne on the hop tick, both bits, the rate set to hop_speed, and the ceiling skipped for this tick: the offset
	# is the gap plus hop_speed x dt (0.373 m), above 0.3.
	var expected: float = HOP_START_GAP + LAUNCH_SPEED * DT
	assert_bool(body.is_grounded()).is_false()
	assert_int(body.get_events()).is_equal(KartBody.EV_TOOK_OFF | KartBody.EV_HOP_AIRBORNE)
	assert_bool(body.is_hop_airborne()).is_true()
	assert_float(body.get_ride_velocity()).is_equal(LAUNCH_SPEED)
	assert_float(body.get_ride_offset()).is_equal_approx(expected, TOLERANCE)
	assert_float(body.get_ride_offset()).is_greater(RIDE_CEILING)
	assert_float(body.get_position().y).is_equal_approx(expected, TOLERANCE)
	assert_float(body.get_velocity().dot(body.get_up())).is_equal_approx(LAUNCH_SPEED, TOLERANCE)
	assert_float(body.snapshot_row()[RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_TOOK_OFF | KartBody.EV_HOP_AIRBORNE))


func test_hop_flight_reports_hop_airborne_at_landing() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3.ZERO, Basis())
	# Act
	var flight: Dictionary = _fly(body, query, _hop_intent(0.0, 0.0), Fixtures.intent(0.0, 0.0))
	# Assert: the landed event carries hop_airborne; the state is cleared on the ground.
	assert_int(flight["landing"]).is_greater(0)
	assert_int(flight["takeoffs"]).is_equal(1)
	assert_int(body.get_events()).is_equal(KartBody.EV_LANDED)
	assert_bool(body.get_land_hop_airborne()).is_true()
	assert_bool(body.is_hop_airborne()).is_false()


func test_hop_with_the_shipped_zero_hop_speed_stays_on_the_ground() -> void:
	# Arrange: the shipped data (hop_speed 0.0 through parity: a visual hop only, GDD E-30).
	assert_float(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).hop_speed).is_equal(0.0)
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	body.clear_events()
	# Act
	for tick in 10:
		body.step(_hop_intent(0.0, 0.0), query, T)
	# Assert
	assert_bool(body.is_grounded()).is_true()
	assert_int(body.get_events()).is_equal(0)
	assert_float(body.get_position().y).is_equal_approx(0.0, TOLERANCE)


func test_hop_pressed_in_the_air_does_nothing() -> void:
	# Arrange: airborne well above the ground (the first step takes off with no ray hit).
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3(0, HIGH, 0), Basis())
	body.step(Fixtures.intent(0.0, 0.0), query, T)
	assert_bool(body.is_grounded()).is_false()
	var velocity: Vector3 = body.get_velocity()
	body.clear_events()
	# Act
	body.step(_hop_intent(0.0, 0.0), query, T)
	# Assert: only gravity acted; no hop bit.
	assert_int(body.get_events()).is_equal(0)
	assert_bool(body.is_hop_airborne()).is_false()
	assert_vector(body.get_velocity()).is_equal_approx(velocity + Vector3(0, -GRAVITY * DT, 0), Vector3.ONE * TOLERANCE)


func test_takeoff_by_gap_wins_over_a_hop_on_the_same_tick() -> void:
	# Arrange: 0.46 m above the ground (over the takeoff gap) with a hop pressed.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3(0, DROP_TAKES_OFF, 0), Basis())
	body.clear_events()
	# Act
	body.step(_hop_intent(0.0, 0.0), query, T)
	# Assert: a plain takeoff: no hop bit, no hop velocity.
	assert_int(body.get_events()).is_equal(KartBody.EV_TOOK_OFF)
	assert_bool(body.is_hop_airborne()).is_false()
	assert_float(body.get_velocity().y).is_equal_approx(0.0, TOLERANCE)


# --- Track Collision AC-5: surface in the air -------------------------------------------------------------------------------

func test_airborne_kart_keeps_its_surface_and_lands_on_mud_on_that_tick() -> void:
	# Arrange: a grass deck 2 m above mud; the kart drives +Z off its edge at 8 m/s.
	var query: CollisionQuery = _build_query(Fixtures.ledge_ground(LEDGE_HEIGHT, DECK_ID, MUD_ID))
	var body: KartBody = _body()
	body.place(Vector3(0, LEDGE_HEIGHT, LEDGE_START), Fixtures.pose_basis(Vector3.UP, Vector3(0, 0, 1)))
	var row: PackedFloat64Array = Fixtures.intent(LEDGE_SPEED, INSTANT_GRIP)
	body.step(row, query, T)
	assert_int(body.get_surface_id()).is_equal(DECK_ID)
	var airborne_ticks_with_hits: int = 0
	var landed: bool = false
	# Act / Assert
	for tick in MAX_TICKS:
		body.clear_events()
		body.step(row, query, T)
		if body.get_events() & KartBody.EV_LANDED:
			# The landing tick reads mud at once, in the accessor and in the snapshot row.
			assert_int(body.get_surface_id()).is_equal(MUD_ID)
			assert_float(body.snapshot_row()[RaceLayout.SNAP_SURFACE]).is_equal(float(MUD_ID))
			assert_bool(body.is_grounded()).is_true()
			landed = true
			break
		if not body.is_grounded():
			# In the air the last ground surface is kept, also while the rays already reach the mud.
			assert_int(body.get_surface_id()).override_failure_message("tick %d" % tick).is_equal(DECK_ID)
			assert_float(body.snapshot_row()[RaceLayout.SNAP_SURFACE]).is_equal(float(DECK_ID))
			if body.get_ray_hit_count() > 0:
				airborne_ticks_with_hits += 1
	assert_bool(landed).is_true()
	assert_int(airborne_ticks_with_hits).is_greater(0)


# --- Payload, determinism and guards ---------------------------------------------------------------------------------------

func test_landing_payload_clears_with_the_event_bits_and_on_place() -> void:
	# Arrange: a hop flight that landed.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body(LAUNCH_SPEED)
	body.place(Vector3.ZERO, Basis())
	_fly(body, query, _hop_intent(0.0, 0.0), Fixtures.intent(0.0, 0.0))
	assert_float(body.get_land_airtime()).is_greater(0.0)
	# Act / Assert: clear_events() clears the payload with the bit.
	body.clear_events()
	assert_float(body.get_land_airtime()).is_equal(0.0)
	assert_float(body.get_land_impact()).is_equal(0.0)
	assert_bool(body.get_land_hop_airborne()).is_false()
	# A second flight, then place(): the air state and the payload are reset.
	_fly(body, query, _hop_intent(0.0, 0.0), Fixtures.intent(0.0, 0.0))
	body.step(_hop_intent(0.0, 0.0), query, T)
	assert_bool(body.is_hop_airborne()).is_true()
	body.place(Vector3.ZERO, Basis())
	assert_bool(body.is_hop_airborne()).is_false()
	assert_float(body.get_air_time()).is_equal(0.0)
	assert_float(body.get_land_impact()).is_equal(0.0)
	assert_bool(body.is_grounded()).is_true()


func test_two_identical_hop_flights_end_in_bit_equal_state() -> void:
	# Arrange
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var rows: Array[PackedFloat32Array] = []
	for run in 2:
		var body: KartBody = _body(LAUNCH_SPEED)
		body.place(Vector3.ZERO, Basis())
		# Act
		_fly(body, query, _hop_intent(DRIVE_SPEED, INSTANT_GRIP), Fixtures.intent(DRIVE_SPEED, INSTANT_GRIP))
		var row: PackedFloat32Array = body.snapshot_row()
		row.append(body.get_land_airtime())
		row.append(body.get_land_impact())
		rows.append(row)
	# Assert
	assert_array(rows[0]).is_equal(rows[1])


func test_unbuilt_body_refuses_the_air_accessors() -> void:
	# Arrange: .new() is unbuilt.
	var body: KartBody = KartBody.new()
	var value_calls: Dictionary = {
		"get_air_time": "0.0", "is_hop_airborne": "false", "get_land_airtime": "0.0", "get_land_impact": "0.0",
		"get_land_hop_airborne": "false",
	}
	# Act / Assert
	for method: String in value_calls:
		await assert_error(func() -> void: body.call(method)) \
				.is_push_error("Condition \"!built\" is true. Returning: %s" % value_calls[method])
	body.dispose()
