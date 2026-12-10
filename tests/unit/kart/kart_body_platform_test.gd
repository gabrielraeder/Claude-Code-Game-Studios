extends GdUnitTestSuite
## Core-rebuild story 021: the native KartBody on moving platforms (ADR-0003 sections 6 and 9; Kart Physics GDD 3.1.6, 3.1.7,
## 3.1.9 and 3.1.12). Fixtures are code-built TrackCollisionData (kart_fixtures.gd): flat ground at y = 0 (for the load probe,
## out of the rays' reach) plus one mover: a cylinder disc turning about +Y at 1 rad/s, a box translating at a constant
## velocity, or a box sliding into the kart from the side. A leave-and-land-back needs a takeoff from a platform the kart is
## carried on: the tests use the hop with hop_speed set in the packed vehicle Dictionary only (the shipped data keeps 0.0).
##
## Story acceptance criteria -> GDD source -> tests:
##   Leave and land back (Kart Physics AC-15, E-17, E-18)
##       test_hop_off_a_translating_platform_and_landing_back_keeps_the_relative_speed,
##       test_takeoff_from_a_platform_folds_its_velocity_in_once
##   Carried (AC-16)
##       test_parked_on_a_disc_turning_1_rad_s_keeps_radius_and_turns_with_it,
##       test_parked_on_a_translating_platform_has_zero_relative_drift,
##       test_kart_driving_on_a_turning_disc_keeps_its_velocity_relative_to_the_disc
##   Mover shove (AC-17, GDD 3.1.6 item 3, 4.13)
##       test_mover_moving_into_a_parked_kart_starts_inside_and_shoves_knock_not_velocity,
##       test_fast_mover_shove_is_capped_at_bump_knock_max_for_cart_and_bike,
##       test_knock_moves_the_kart_and_decays_after_the_shove
## Plus: no carry on static ground, place() clears knock and carry, one refusal per new bound method.
## Revise (LP, QL and engine reviews; fixes F1 to F5), tests from "# --- revise" on:
##   F1 walls while carried: test_kart_driving_on_a_moving_platform_stops_at_a_static_wall,
##       test_platform_carrying_a_parked_kart_into_a_wall_stops_it_there, test_parked_on_a_sinking_platform_has_no_face_events
##   F2 no self-shove: test_lift_never_depenetrates_or_shoves_the_kart_it_carries,
##       test_tilted_platform_never_shoves_the_kart_it_carries
##   F3 fold of the carried mover: test_driving_off_an_edge_with_ground_in_reach_keeps_the_platform_velocity,
##       test_driving_off_an_edge_with_nothing_in_reach_keeps_the_platform_velocity, test_takeoff_from_a_turning_disc_folds_its_point_velocity
##   F4 tick 0: test_a_carried_tick_at_t_0_does_not_jump
##   QL2 test_no_carry_while_airborne_after_a_hop; QL3 test_platform_that_stops_leaves_no_drift,
##       test_parked_on_a_tilted_spinning_disc_stays_put_on_it; QL4 test_shove_takes_only_the_into_kart_component,
##       test_mover_moving_away_pushes_out_without_a_shove; QL5 test_three_fast_shoves_keep_knock_at_the_cap;
##   QL6 test_knock_in_the_air_moves_and_decays; QL8 test_hop_off_a_vertically_moving_platform_folds_its_vertical_velocity,
##       test_landing_impact_is_relative_to_a_vertically_moving_platform; QL9 test_landing_on_another_platform_is_relative_to_it,
##       test_landing_on_static_ground_keeps_the_platform_velocity; QL10 test_place_after_carried_ticks_clears_the_support

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

## Seconds per tick (GDScript keeps its own copy; the native one is DogworksCore.SIM_DT).
const DT: float = 1.0 / 60.0
## Mover id of every platform here (ids are >= 1; 0 is static geometry).
const PLATFORM_ID: int = 1
## Wall attribute of the movers (an id of CollisionFixtures.wall_registry()).
const MOVER_WALL_ATTR: int = 17
## AC-16: the disc turns at 1 rad/s about +Y; the kart is parked 5 m from the axis; the run is 600 ticks and the radius may
## move 1 mm. The disc: centre height, radius and half height (top at DISC_Y + DISC_HALF_HEIGHT), keyed every quarter turn.
const SPIN_RATE: float = 1.0
const PARK_RADIUS: float = 5.0
const CARRY_TICKS: int = 600
const RADIUS_TOLERANCE: float = 1e-3
const DISC_Y: float = 10.0
const DISC_RADIUS: float = 10.0
const DISC_HALF_HEIGHT: float = 0.5
const DISC_KEYS: int = 4
## AC-16: the heading may differ from the platform's own turn by this much (rad) after 600 ticks (float32 basis rounding).
const HEADING_TOLERANCE: float = 1e-3
## The disc has turned more than this (rad) by the end of the run: the heading really turned (600 ticks at 1 rad/s = 10 rad).
const MIN_TURN: float = 1.0
## AC-16 translating platform: the box's velocity (m/s, with a rise, so the ride spring's feed-forward is exercised), its
## centre at t = 0, its half extents, and the drift allowed (m) over the run: "zero" up to float32 position rounding.
const TRANSLATE_VELOCITY: Vector3 = Vector3(1.0, 0.5, -0.75)
const BOX_START: Vector3 = Vector3(0.0, 10.0, 0.0)
const BOX_HALF: Vector3 = Vector3(30.0, 0.5, 30.0)
const DRIFT_TOLERANCE: float = 1e-4
## Key time (s) of the second key of a translating box, and its loop period (the run stays on the first segment).
const TRANSLATE_KEY_T: float = 20.0
const TRANSLATE_PERIOD: float = 40.0
## AC-15: the platform slides +X at this speed (m/s); the kart drives across it at RELATIVE_SPEED (m/s) heading -Z for
## DRIVE_TICKS, hops at HOP_SPEED (m/s, a test fixture: the shipped hop_speed is 0.0) and flies with no input. Relative speed
## after the landing: unchanged within SPEED_TOLERANCE.
const PLATFORM_SPEED: float = 6.0
const RELATIVE_SPEED: float = 4.0
const DRIVE_TICKS: int = 10
const HOP_SPEED: float = 5.0
const SPEED_TOLERANCE: float = 1e-3
## Grip (1/s) that makes the integration blend complete in one tick (grip x dt = 1): the velocity is heading x speed.
const INSTANT_GRIP: float = 60.0
## Most ticks a flight may take before the test gives up.
const MAX_FLIGHT_TICKS: int = 240
## AC-17: the shoving box (half extents, centre height), the depth (m) it overlaps the kart's sphere by at t = 0 (above the
## 0.02 m wall skin, so a push-out runs), and the two shove speeds: below the cart's cap, and above both caps.
const SHOVE_HALF: Vector3 = Vector3(0.5, 1.0, 3.0)
const SHOVE_DEPTH: float = 0.1
const SLOW_SHOVE: float = 5.0
const FAST_SHOVE: float = 30.0
## Shove box loop period (s): long, so its one segment is the whole test.
const SHOVE_PERIOD: float = 100.0
## GDD 3.2 knock caps (m/s): Armored Cart 16, War Bike 22 (checked against the data).
const CART_KNOCK_MAX: float = 16.0
const BIKE_KNOCK_MAX: float = 22.0
## Ticks of the knock decay check.
const DECAY_TICKS: int = 10
## A float tolerance for velocities and knock built from float32 vectors.
const TOLERANCE: float = 1e-4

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
	if checked.query != null:
		_queries.append(checked.query)
	return checked.query


## A body for the vehicle at [param path]; [param hop_speed] > 0 sets the packed vehicle's hop_speed (fixture only).
func _body(path: String = KartDataLoader.CART_PATH, hop_speed: float = 0.0) -> KartBody:
	var packed: Dictionary = Fixtures.packed(path)
	if hop_speed > 0.0:
		var vehicle: Dictionary = packed["vehicle"]
		vehicle["hop_speed"] = hop_speed
	var body: KartBody = KartBody.create(packed)
	assert_object(body).is_not_null()
	_bodies.append(body)
	return body


## Flat ground plus [param mover] (solid, wall attribute MOVER_WALL_ATTR).
func _with_mover(mover: MoverDef) -> CollisionQuery:
	mover.wall_attr_id = MOVER_WALL_ATTR
	var data: TrackCollisionData = Fixtures.flat_ground()
	data.movers = [mover]
	return _build_query(data)


## AC-16: a cylinder disc centred at (0, DISC_Y, 0) turning about +Y at SPIN_RATE, keyed every quarter turn (the loop segment
## closes the turn, so the curve is a constant-rate spin).
func _turning_disc() -> CollisionQuery:
	var step_angle: float = TAU / DISC_KEYS
	var key_t: Array[float] = []
	var key_pos: Array[Vector3] = []
	var key_rot: Array[Vector4] = []
	for k in DISC_KEYS:
		key_t.append(k * step_angle / SPIN_RATE)
		key_pos.append(Vector3(0.0, DISC_Y, 0.0))
		key_rot.append(CollisionFixtures.rot_key(Vector3.UP, k * step_angle))
	var disc: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.CYLINDER, TAU / SPIN_RATE, key_t, key_pos, key_rot)
	disc.radius = DISC_RADIUS
	disc.half_height = DISC_HALF_HEIGHT
	return _with_mover(disc)


## A BOX_HALF box centred at BOX_START at t = 0, moving at [param velocity] (no rotation) for TRANSLATE_KEY_T seconds.
func _translating_box(velocity: Vector3) -> CollisionQuery:
	var box: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.BOX, TRANSLATE_PERIOD, [0.0, TRANSLATE_KEY_T],
			[BOX_START, BOX_START + velocity * TRANSLATE_KEY_T], [CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = BOX_HALF
	return _with_mover(box)


## AC-17: a SHOVE_HALF box moving +X at [param speed] whose +X face overlaps the sphere of a kart parked at the origin by
## SHOVE_DEPTH at t = 0 ([param radius] is the vehicle's sweep radius).
func _shoving_box(speed: float, radius: float) -> CollisionQuery:
	var start: Vector3 = Vector3(-radius + SHOVE_DEPTH - SHOVE_HALF.x, SHOVE_HALF.y, 0.0)
	var box: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.BOX, SHOVE_PERIOD, [0.0, SHOVE_PERIOD / 2.0],
			[start, start + Vector3(speed * SHOVE_PERIOD / 2.0, 0.0, 0.0)], [CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = SHOVE_HALF
	return _with_mover(box)


## Top of a platform's pose at time [param t]: the kart's position in the mover's local frame.
func _local(query: CollisionQuery, t: float, world: Vector3) -> Vector3:
	return query.mover_pose(PLATFORM_ID, t).affine_inverse() * world


## The heading's angle (rad, about +Y) in the mover's local frame at time [param t].
func _local_yaw(query: CollisionQuery, t: float, heading: Vector3) -> float:
	var local: Vector3 = query.mover_pose(PLATFORM_ID, t).basis.inverse() * heading
	return atan2(-local.x, -local.z)


# --- AC-16: carried -----------------------------------------------------------------------------------------------------

func test_parked_on_a_disc_turning_1_rad_s_keeps_radius_and_turns_with_it() -> void:
	# Arrange: a cart parked 5 m from the axis on the disc top, heading -Z; the disc turns at 1 rad/s (point speed 5 m/s there).
	var query: CollisionQuery = _turning_disc()
	var top: float = DISC_Y + DISC_HALF_HEIGHT
	var at: Vector3 = Vector3(PARK_RADIUS, top, 0.0)
	assert_float(query.mover_point_velocity(PLATFORM_ID, 0.0, at).length()).is_equal_approx(SPIN_RATE * PARK_RADIUS, TOLERANCE)
	var body: KartBody = _body()
	body.place(at, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
	var local_start: Vector3 = _local(query, 0.0, at)
	var yaw_start: float = _local_yaw(query, 0.0, body.get_heading())
	var worst_radius: float = 0.0
	var worst_local: float = 0.0
	# Act
	for tick in CARRY_TICKS:
		var t: float = tick * DT
		body.step(row, query, t)
		var p: Vector3 = body.get_position()
		worst_radius = maxf(worst_radius, absf(Vector2(p.x, p.z).length() - PARK_RADIUS))
		worst_local = maxf(worst_local, (_local(query, t, p) - local_start).length())
	# Assert: grounded on the disc all along; the radius held within 1 mm, the kart did not move on the disc, and the heading
	# turned with the disc (its yaw in the disc frame unchanged while the world heading turned by more than MIN_TURN).
	var t_end: float = (CARRY_TICKS - 1) * DT
	assert_bool(body.is_grounded()).is_true()
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)
	assert_float(worst_radius).is_less_equal(RADIUS_TOLERANCE)
	assert_float(worst_local).is_less_equal(RADIUS_TOLERANCE)
	assert_float(absf(angle_difference(_local_yaw(query, t_end, body.get_heading()), yaw_start))).is_less_equal(HEADING_TOLERANCE)
	assert_float(Vector3.FORWARD.angle_to(body.get_heading())).is_greater(MIN_TURN)
	assert_float(body.get_heading().dot(body.get_up())).is_equal_approx(0.0, TOLERANCE)


func test_parked_on_a_translating_platform_has_zero_relative_drift() -> void:
	# Arrange: a cart parked on a box moving (1, 0.5, -0.75) m/s; the rise makes the contact climb every tick, which must not
	# feed the ride spring (the carry moves the kart with the plane).
	var query: CollisionQuery = _translating_box(TRANSLATE_VELOCITY)
	var at: Vector3 = BOX_START + Vector3(0.0, BOX_HALF.y, 0.0)
	var body: KartBody = _body()
	body.place(at, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
	var local_start: Vector3 = _local(query, 0.0, at)
	var worst: float = 0.0
	# Act
	for tick in CARRY_TICKS:
		var t: float = tick * DT
		body.step(row, query, t)
		worst = maxf(worst, (_local(query, t, body.get_position()) - local_start).length())
	# Assert: no drift relative to the platform; the world displacement is the platform's own; heading unchanged.
	var t_end: float = (CARRY_TICKS - 1) * DT
	assert_float(worst).is_less_equal(DRIFT_TOLERANCE)
	assert_vector(body.get_position()).is_equal_approx(at + TRANSLATE_VELOCITY * t_end, Vector3.ONE * DRIFT_TOLERANCE)
	assert_vector(body.get_heading()).is_equal_approx(Vector3.FORWARD, Vector3.ONE * TOLERANCE)
	assert_float(body.get_ride_offset()).is_equal_approx(0.0, DRIFT_TOLERANCE)
	assert_float(body.get_ride_velocity()).is_equal_approx(0.0, TOLERANCE)
	assert_vector(body.get_carry()).is_equal_approx(TRANSLATE_VELOCITY * DT, Vector3.ONE * TOLERANCE)


func test_kart_driving_on_a_turning_disc_keeps_its_velocity_relative_to_the_disc() -> void:
	# Arrange: a cart on the disc driving with grip 0 (no input changes its velocity), started with a velocity of 4 m/s -Z
	# relative to the disc by one instant-grip tick.
	var query: CollisionQuery = _turning_disc()
	var top: float = DISC_Y + DISC_HALF_HEIGHT
	var body: KartBody = _body()
	body.place(Vector3(PARK_RADIUS, top, 0.0), Basis())
	body.step(Fixtures.intent(RELATIVE_SPEED, INSTANT_GRIP), query, 0.0)
	var local_velocity: Vector3 = query.mover_pose(PLATFORM_ID, 0.0).basis.inverse() * body.get_velocity()
	# Act: a quarter second with no grip.
	var ticks: int = 15
	for tick in range(1, ticks + 1):
		body.step(Fixtures.intent(0.0, 0.0), query, tick * DT)
	# Assert: the velocity turned with the disc (fixed in the disc frame), not fixed in the world.
	var t_end: float = ticks * DT
	var local_after: Vector3 = query.mover_pose(PLATFORM_ID, t_end).basis.inverse() * body.get_velocity()
	assert_vector(local_after).is_equal_approx(local_velocity, Vector3.ONE * TOLERANCE)
	assert_float(body.get_velocity().angle_to(Vector3.FORWARD)).is_equal_approx(SPIN_RATE * t_end, TOLERANCE * 10.0)


func test_static_ground_has_no_carry() -> void:
	# Arrange / Act: a parked cart on static flat ground.
	var query: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	for tick in 3:
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
	# Assert
	assert_int(body.get_support_id()).is_equal(0)
	assert_vector(body.get_carry()).is_equal(Vector3.ZERO)
	assert_vector(body.get_position()).is_equal(Vector3.ZERO)


# --- AC-15: leave and land back --------------------------------------------------------------------------------------------

## Drives [param body] on the PLATFORM_SPEED box for DRIVE_TICKS, hops, then flies with no input until it lands. Returns the
## relative velocity before the hop, the velocity after the takeoff tick, the landing tick (-1 if none) and the support id then.
func _hop_and_land(body: KartBody, query: CollisionQuery) -> Dictionary:
	var out: Dictionary = {"before": Vector3.ZERO, "takeoff_velocity": Vector3.ZERO, "landing": -1, "support": -1}
	var drive: PackedFloat64Array = Fixtures.intent(RELATIVE_SPEED, INSTANT_GRIP)
	var tick: int = 0
	for i in DRIVE_TICKS:
		body.clear_events()
		body.step(drive, query, tick * DT)
		tick += 1
	out["before"] = body.get_velocity()
	var hop: PackedFloat64Array = Fixtures.intent(RELATIVE_SPEED, INSTANT_GRIP)
	hop[3] = 1.0
	body.clear_events()
	body.step(hop, query, tick * DT)
	tick += 1
	assert_int(body.get_events() & KartBody.EV_TOOK_OFF).is_equal(KartBody.EV_TOOK_OFF)
	out["takeoff_velocity"] = body.get_velocity()
	var none: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	for i in MAX_FLIGHT_TICKS:
		body.clear_events()
		body.step(none, query, tick * DT)
		tick += 1
		if body.get_events() & KartBody.EV_LANDED:
			out["landing"] = tick
			out["support"] = body.get_support_id()
			return out
	return out


func test_hop_off_a_translating_platform_and_landing_back_keeps_the_relative_speed() -> void:
	# Arrange: a box sliding +X at 6 m/s; a cart driving at 4 m/s -Z relative to it.
	var query: CollisionQuery = _translating_box(Vector3(PLATFORM_SPEED, 0.0, 0.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	# Act
	var flight: Dictionary = _hop_and_land(body, query)
	# Assert: landed back on the same platform; the velocity relative to it and the speed are those before the hop (the support
	# velocity was neither lost nor counted twice).
	assert_int(flight["landing"]).is_greater(0)
	assert_int(flight["support"]).is_equal(PLATFORM_ID)
	assert_float((flight["before"] as Vector3).length()).is_equal_approx(RELATIVE_SPEED, TOLERANCE)
	assert_vector(body.get_velocity()).is_equal_approx(flight["before"], Vector3.ONE * SPEED_TOLERANCE)
	assert_float(body.get_speed()).is_equal_approx(RELATIVE_SPEED, SPEED_TOLERANCE)
	assert_float(body.get_support_velocity().x).is_equal_approx(PLATFORM_SPEED, TOLERANCE)


func test_takeoff_from_a_platform_folds_its_velocity_in_once() -> void:
	# Arrange
	var query: CollisionQuery = _translating_box(Vector3(PLATFORM_SPEED, 0.0, 0.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	# Act
	var flight: Dictionary = _hop_and_land(body, query)
	# Assert: right after the takeoff the velocity is the relative one plus the platform's 6 m/s +X (once) plus the hop along up,
	# and from then on no carry is added (the flight moves with the velocity alone).
	var takeoff: Vector3 = flight["takeoff_velocity"]
	assert_float(takeoff.x).is_equal_approx(PLATFORM_SPEED, TOLERANCE)
	assert_float(takeoff.z).is_equal_approx(-RELATIVE_SPEED, TOLERANCE)
	assert_float(takeoff.y).is_equal_approx(HOP_SPEED, TOLERANCE)
	assert_int(flight["landing"]).is_greater(0)


# --- AC-17: mover shove ----------------------------------------------------------------------------------------------------

func test_mover_moving_into_a_parked_kart_starts_inside_and_shoves_knock_not_velocity() -> void:
	# Arrange: a cart parked at the origin; a box moving +X at 5 m/s overlaps its sphere by 0.1 m at t = 0.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _shoving_box(SLOW_SHOVE, stats.radius)
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	var from: Vector3 = Vector3(0.0, stats.sweep_center_height, 0.0)
	var hit: WallHit = WallHit.new()
	var started: bool = query.sweep_walls(QueryCursor.new(), from, from, stats.radius, 0.0, hit)
	# Act
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	# Assert: the sweep at the kart starts inside the mover; the body pushed out with the mover cause; the shove (5 m/s along the
	# face normal +X) is in knock, decayed once at step 8; the kart's own velocity and speed are untouched (still zero).
	assert_bool(started).is_true()
	assert_bool(hit.started_inside).is_true()
	assert_int(hit.collider_id).is_equal(PLATFORM_ID)
	assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).is_equal(KartBody.EV_DEPEN_MOVER)
	var decay: float = exp(-stats.bump_knock_decay * DT)
	assert_vector(body.get_knock()).is_equal_approx(Vector3(SLOW_SHOVE * decay, 0.0, 0.0), Vector3.ONE * TOLERANCE)
	assert_vector(body.get_velocity()).is_equal(Vector3.ZERO)
	assert_float(body.get_speed()).is_equal(0.0)


func test_fast_mover_shove_is_capped_at_bump_knock_max_for_cart_and_bike() -> void:
	for path: String in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		# Arrange: a 30 m/s box, above both caps (16 cart, 22 bike).
		var stats: VehicleStats = KartDataLoader.load_vehicle(path)
		var cap: float = CART_KNOCK_MAX if path == KartDataLoader.CART_PATH else BIKE_KNOCK_MAX
		assert_float(stats.bump_knock_max).is_equal(cap)
		var query: CollisionQuery = _shoving_box(FAST_SHOVE, stats.radius)
		var body: KartBody = _body(path)
		body.place(Vector3.ZERO, Basis())
		# Act
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
		# Assert: the knock is the cap (then one step-8 decay), along +X; the velocity stayed zero.
		var decay: float = exp(-stats.bump_knock_decay * DT)
		assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).override_failure_message(path).is_equal(KartBody.EV_DEPEN_MOVER)
		assert_vector(body.get_knock()).override_failure_message(path) \
				.is_equal_approx(Vector3(cap * decay, 0.0, 0.0), Vector3.ONE * TOLERANCE)
		assert_vector(body.get_velocity()).override_failure_message(path).is_equal(Vector3.ZERO)


func test_knock_moves_the_kart_and_decays_after_the_shove() -> void:
	# Arrange: the 30 m/s shove on tick 1; then the kart is stepped on plain flat ground (the body keeps no query), parked.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var shove_query: CollisionQuery = _shoving_box(FAST_SHOVE, stats.radius)
	var flat: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
	body.step(row, shove_query, 0.0)
	var decay: float = exp(-stats.bump_knock_decay * DT)
	# Act / Assert: each tick the kart moves by knock x dt (its velocity stays zero) and knock decays by exp(-decay x dt).
	for tick in DECAY_TICKS:
		var knock: Vector3 = body.get_knock()
		var x: float = body.get_position().x
		body.step(row, flat, (tick + 1) * DT)
		assert_float(body.get_position().x).is_equal_approx(x + knock.x * DT, TOLERANCE)
		assert_vector(body.get_knock()).is_equal_approx(knock * decay, Vector3.ONE * TOLERANCE)
		assert_vector(body.get_velocity()).is_equal(Vector3.ZERO)


## Owner decision 2026-12-04 (story 021 follow-up): knock reaches exactly zero. kart_body.h KNOCK_SNAP_SPEED (m/s), the
## numeric guard below which the decayed knock snaps to zero; a boundary value, so the exact number is the point.
const KNOCK_SNAP_SPEED: float = 1e-3
## Ticks the shoved kart is stepped on flat ground: 20 s, far past the snap (about 97 ticks from the cart's cap).
const SETTLE_TICKS: int = 1200


func test_knock_decays_to_exactly_zero_below_the_snap_speed() -> void:
	# Arrange: the 30 m/s shove on tick 0 (knock at the cart's cap, then one decay); then plain flat ground, parked.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var shove_query: CollisionQuery = _shoving_box(FAST_SHOVE, stats.radius)
	var flat: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
	body.step(row, shove_query, 0.0)
	var decay: float = exp(-stats.bump_knock_decay * DT)
	# The first tick whose decayed knock (cap x decay^(tick + 1)) falls below the snap speed.
	var expected_zero_tick: int = 1
	while stats.bump_knock_max * pow(decay, expected_zero_tick + 1) >= KNOCK_SNAP_SPEED:
		expected_zero_tick += 1
	# Act
	var zero_tick: int = -1
	var came_back_tick: int = -1
	var smallest_non_zero: float = INF
	var last_non_zero: float = 0.0
	for tick in range(1, SETTLE_TICKS + 1):
		body.step(row, flat, tick * DT)
		var knock: Vector3 = body.get_knock()
		if knock == Vector3.ZERO:
			if zero_tick < 0:
				zero_tick = tick
		else:
			if zero_tick >= 0 and came_back_tick < 0:
				came_back_tick = tick
			smallest_non_zero = minf(smallest_non_zero, knock.length())
			last_non_zero = knock.length()
	# Assert: knock reached exactly zero and stayed there, after being non-zero for a while, on the tick its decay first fell
	# below the snap speed; while non-zero it never sat below the snap speed, and the snap did not fire earlier (the last
	# non-zero knock, decayed once more, is below it).
	assert_vector(body.get_knock()).is_equal(Vector3.ZERO)
	assert_int(came_back_tick).is_equal(-1)
	assert_int(zero_tick).is_equal(expected_zero_tick)
	assert_float(smallest_non_zero).is_greater_equal(KNOCK_SNAP_SPEED)
	assert_float(last_non_zero * decay).is_less(KNOCK_SNAP_SPEED)
	assert_vector(body.get_velocity()).is_equal(Vector3.ZERO)


# --- place, refusals -------------------------------------------------------------------------------------------------------

func test_place_clears_knock_and_carry() -> void:
	# Arrange: a shoved kart.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _shoving_box(FAST_SHOVE, stats.radius)
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	assert_float(body.get_knock().length()).is_greater(0.0)
	# Act
	body.place(Vector3(0, 0, 50), Basis())
	# Assert
	assert_vector(body.get_knock()).is_equal(Vector3.ZERO)
	assert_vector(body.get_carry()).is_equal(Vector3.ZERO)
	assert_vector(body.get_support_velocity()).is_equal(Vector3.ZERO)


func test_unbuilt_body_refuses_the_platform_accessors() -> void:
	# Arrange: .new() is unbuilt.
	var body: KartBody = KartBody.new()
	# Act / Assert
	for method: String in ["get_support_velocity", "get_knock", "get_carry"]:
		await assert_error(func() -> void: body.call(method)) \
				.is_push_error("Condition \"!built\" is true. Returning: Vector3()")
	body.dispose()


# --- revise (F1 to F5, LP and QL reviews) ------------------------------------------------------------------------------------

## Second platform id (QL9).
const OTHER_PLATFORM_ID: int = 2
## F1: the static wall faces +Z at z = WALL_Z, from y = 0 up WALL_TOP m, x in [-WALL_HALF_X, WALL_HALF_X].
const WALL_Z: float = -5.0
const WALL_TOP: float = 50.0
const WALL_HALF_X: float = 50.0
## F1: the drive toward the wall (m/s), the platform's approach (m/s), the run (ticks) and how far inside the wall's skin the
## kart's sphere may end (m).
const WALL_DRIVE_SPEED: float = 10.0
const WALL_APPROACH_SPEED: float = 3.0
## F1: both wall platforms also rise at this speed (m/s): 0.067 m per tick, more than the 0.04 m start lift, so the platform top
## overlaps the sphere at the sweep start (the overlap that made the slide loop skip the walls before the fix).
const WALL_LIFT_SPEED: float = 4.0
const WALL_RUN_TICKS: int = 180
const WALL_TOLERANCE: float = 0.05
## F2: lift speeds (m/s): 2 (below the 0.04 m start lift) and 4 (above it: the support overlap path runs); the tilted platform
## (35 degrees: a level kart's up lags it for two ticks with |n_h| >= 0.3, a usable wall normal) slides along its normal's
## horizontal part at TILT_SLIDE_SPEED; the kart starts TILT_START_GAP above its top (a placed kart's first tick is never
## carried, so it must not overlap); ticks of each run.
const LIFT_SPEEDS: Array[float] = [2.0, 4.0]
const TILT_DEGREES: float = 35.0
const TILT_START_GAP: float = 0.25
const TILT_SLIDE_SPEED: float = 30.0
const LIFT_TICKS: int = 60
## F3: the platform drops to static ground this far below its top: within the rays' reach (0.75 m below a probe) and out of it.
const DROP_IN_REACH: float = 0.6
const DROP_OUT_OF_REACH: float = 2.0
## The low platforms (top within 1 m of the static ground) are centred this far out along X, clear of the load probe at the origin.
const CLEAR_OF_PROBE_X: float = 100.0
## F3: the relative speed (m/s) a kart drives off the edge at (fast, so all four probes cross within a few ticks), where it starts
## (m short of the +Z edge), and the box's half depth along Z (m).
const EDGE_SPEED: float = 30.0
const EDGE_START: float = 2.0
const EDGE_HALF_Z: float = 5.0
## Most ticks any run here waits for a takeoff or a landing.
const MAX_WAIT_TICKS: int = 240
## F4: a box that goes +X for RETURN_KEY_T s and comes back in the rest of RETURN_PERIOD (a fast return segment ending at t = 0).
const RETURN_KEY_T: float = 1.0
const RETURN_PERIOD: float = 1.1
## QL3a: the platform stops at STOP_T (s) and is still until STOP_PERIOD; QL3b: the disc's tilt (degrees) about +X.
const STOP_T: float = 1.0
const STOP_HOLD_T: float = 2.0
const STOP_PERIOD: float = 3.0
const STOP_TICKS: int = 120
const DISC_TILT_DEGREES: float = 20.0
const TILTED_DISC_TICKS: int = 300
## QL4: the shove box's velocity with a component along its face (only +X goes into the kart).
const OBLIQUE_SHOVE: Vector3 = Vector3(5.0, 0.0, 3.0)
## QL5: consecutive shove ticks, and the deeper first overlap (m) they need: above the 0.25 m push budget, so every push-out is
## budget-stopped and the kart cannot keep pace with the 30 m/s box (a full push-out moves it on with the wall's shift).
const DEEP_SHOVE_DEPTH: float = 0.3
## QL6: the height (m) the kart is shoved at (out of the rays' reach).
const SHOVE_TICKS: int = 3
const AIR_HEIGHT: float = 5.0
## QL8: vertical speeds (m/s) of the lifting and sinking platforms.
const VERTICAL_SPEEDS: Array[float] = [2.0, -2.0]
## QL9: platform B slides -X at this speed (m/s); the boxes' centres along Z and half depths (m); the kart's drive speed (m/s)
## and start (z, m).
const OTHER_SPEED: float = -3.0
const A_HALF_Z: float = 5.0
const B_CENTRE_Z: float = -12.0
const B_HALF_Z: float = 6.0
const JUMP_SPEED: float = 20.0
const JUMP_START_Z: float = 3.0
## QL9 static landing: the platform's top above the static ground (m) and its half height (m).
const LOW_TOP: float = 0.5
const LOW_HALF_Y: float = 0.25
## Ticks of the QL10 carried run.
const CARRIED_TICKS: int = 3


## A box mover [param id] at [param centre] (t = 0) with [param half] extents moving at [param velocity] for TRANSLATE_KEY_T s,
## rotated by [param rot] (constant).
func _box(id: int, centre: Vector3, half: Vector3, velocity: Vector3, rot: Quaternion = Quaternion.IDENTITY) -> MoverDef:
	var key: Vector4 = Vector4(rot.x, rot.y, rot.z, rot.w)
	var box: MoverDef = CollisionFixtures.mover(id, MoverDef.Shape.BOX, TRANSLATE_PERIOD, [0.0, TRANSLATE_KEY_T],
			[centre, centre + velocity * TRANSLATE_KEY_T], [key, key])
	box.half_extents = half
	box.wall_attr_id = MOVER_WALL_ATTR
	return box


## Flat ground plus [param movers], and the F1 wall when [param wall] is true.
func _query_of(movers: Array[MoverDef], wall: bool = false) -> CollisionQuery:
	var data: TrackCollisionData = Fixtures.flat_ground()
	if wall:
		var faces: PackedVector3Array = PackedVector3Array()
		Fixtures.append_wall(faces, Vector3(-WALL_HALF_X, 0.0, WALL_Z), Vector3(WALL_HALF_X, 0.0, WALL_Z), Vector3(0.0, WALL_TOP, 0.0),
				Vector3.BACK)
		data = Fixtures.ground_with_wall_shapes([faces])
	for m: MoverDef in movers:
		m.wall_attr_id = MOVER_WALL_ATTR
	data.movers = movers
	return _build_query(data)


## The shove box of [param velocity] at height [param base] (kart parked at (0, base, 0) with sweep radius [param radius]),
## overlapping the sphere by [param depth] at t = 0.
func _shove_box_at(velocity: Vector3, radius: float, base: float, depth: float = SHOVE_DEPTH) -> CollisionQuery:
	var centre: Vector3 = Vector3(-radius + depth - SHOVE_HALF.x, base + SHOVE_HALF.y, 0.0)
	var box: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.BOX, SHOVE_PERIOD, [0.0, SHOVE_PERIOD / 2.0],
			[centre, centre + velocity * SHOVE_PERIOD / 2.0], [CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = SHOVE_HALF
	return _query_of([box])


## Steps [param body] with [param row] from tick [param first] until [param bit] is set (events cleared first). Returns the tick
## it was set on (-1 if never) and the velocity before that tick.
func _until(body: KartBody, query: CollisionQuery, row: PackedFloat64Array, first: int, bit: int) -> Dictionary:
	for tick in range(first, first + MAX_WAIT_TICKS):
		var before: Vector3 = body.get_velocity()
		body.clear_events()
		body.step(row, query, tick * DT)
		if body.get_events() & bit:
			return {"tick": tick, "before": before}
	return {"tick": -1, "before": Vector3.ZERO}


# F1 ---------------------------------------------------------------------------------------------------------------------

func test_kart_driving_on_a_moving_platform_stops_at_a_static_wall() -> void:
	# Arrange: a box sliding +X at 6 m/s and rising 4 m/s; a static wall 5 m ahead (-Z) of a cart driving -Z at 10 m/s on it.
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(PLATFORM_SPEED, WALL_LIFT_SPEED, 0))], true)
	var body: KartBody = _body()
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	var touched: bool = false
	# Act
	for tick in WALL_RUN_TICKS:
		body.step(Fixtures.intent(WALL_DRIVE_SPEED, INSTANT_GRIP), query, tick * DT)
		touched = touched or body.has_wall_contact()
	# Assert: stopped at the wall (the sphere never through it), still on the platform.
	assert_bool(touched).is_true()
	assert_float(body.get_position().z).is_greater_equal(WALL_Z + 1.0 - WALL_TOLERANCE)
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)


func test_platform_carrying_a_parked_kart_into_a_wall_stops_it_there() -> void:
	# Arrange: the box approaches the wall (-Z) at 3 m/s, rising 4 m/s, with a parked cart on it.
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(0, WALL_LIFT_SPEED, -WALL_APPROACH_SPEED))], true)
	var body: KartBody = _body()
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	# Act: 3 s, so the platform carries the kart 9 m: past the wall 5 m away without it.
	for tick in WALL_RUN_TICKS:
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
	# Assert
	assert_float(body.get_position().z).is_greater_equal(WALL_Z + 1.0 - WALL_TOLERANCE)
	assert_bool(body.has_wall_contact()).is_true()


func test_parked_on_a_sinking_platform_has_no_face_events() -> void:
	# Arrange: a box sinking 2 m/s under a parked cart.
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(0, -2.0, 0))])
	var body: KartBody = _body()
	var at: Vector3 = BOX_START + Vector3(0.0, BOX_HALF.y, 0.0)
	body.place(at, Basis())
	var worst: float = 0.0
	# Act
	for tick in LIFT_TICKS:
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		worst = maxf(worst, (_local(query, tick * DT, body.get_position()) - _local(query, 0.0, at)).length())
	# Assert: carried down with no drift; the platform top never counted as a wall face.
	assert_float(worst).is_less_equal(DRIFT_TOLERANCE)
	assert_int(body.get_unusable_face_count()).is_equal(0)
	assert_int(body.get_depenetrated_count()).is_equal(0)


# F2 ---------------------------------------------------------------------------------------------------------------------

func test_lift_never_depenetrates_or_shoves_the_kart_it_carries() -> void:
	for lift: float in LIFT_SPEEDS:
		# Arrange: a box rising at `lift` under a parked cart.
		var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(0, lift, 0))])
		var body: KartBody = _body()
		var at: Vector3 = BOX_START + Vector3(0.0, BOX_HALF.y, 0.0)
		body.place(at, Basis())
		var events: int = 0
		var worst: float = 0.0
		# Act
		for tick in LIFT_TICKS:
			body.clear_events()
			body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
			events |= body.get_events()
			worst = maxf(worst, (_local(query, tick * DT, body.get_position()) - _local(query, 0.0, at)).length())
		# Assert
		var msg: String = "lift %f" % lift
		assert_int(events & (KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_GUARD | KartBody.EV_DEPEN_MOVER)).override_failure_message(msg).is_equal(0)
		assert_int(body.get_depen_guard_count()).override_failure_message(msg).is_equal(0)
		assert_int(body.get_depenetrated_count()).override_failure_message(msg).is_equal(0)
		assert_vector(body.get_knock()).override_failure_message(msg).is_equal(Vector3.ZERO)
		assert_float(worst).override_failure_message(msg).is_less_equal(DRIFT_TOLERANCE)


func test_tilted_platform_never_shoves_the_kart_it_carries() -> void:
	# Arrange: a box tilted 35 degrees about +X (top normal (0, cos, sin): |n_h| 0.57 for a level kart) sliding +Z at 30 m/s, so
	# its top rises into the kart, placed level just above it, by about 0.35 m on the first carried tick, while the kart's up
	# still lags it (|n_h| about 0.46 relative to it: a usable wall normal, which before the fix pushed out and shoved).
	var tilt: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(TILT_DEGREES))
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(0, 0, TILT_SLIDE_SPEED), tilt)])
	assert_float(TILT_SLIDE_SPEED * DT * tan(deg_to_rad(TILT_DEGREES))).is_greater(TILT_START_GAP)
	var body: KartBody = _body()
	body.place(BOX_START + tilt * Vector3(0.0, BOX_HALF.y, 0.0) + Vector3(0.0, TILT_START_GAP, 0.0), Basis())
	var events: int = 0
	# Act
	for tick in LIFT_TICKS:
		body.clear_events()
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		events |= body.get_events()
		# Assert: no shove into knock on any tick, no depenetration, and the kart's own velocity untouched by the platform.
		assert_vector(body.get_knock()).override_failure_message("tick %d" % tick).is_equal(Vector3.ZERO)
	assert_int(events & (KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_MOVER | KartBody.EV_WALL_TOUCH | KartBody.EV_WALL_IMPACT)).is_equal(0)
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)


# F3 ---------------------------------------------------------------------------------------------------------------------

## A box sliding +X at PLATFORM_SPEED whose top is [param drop] m above the static ground, and a cart heading +Z EDGE_START m
## short of its +Z edge given EDGE_SPEED relative to it (one instant-grip tick), then coasting (grip 0). Returns the takeoff.
func _drive_off_edge(drop: float) -> Dictionary:
	var half: Vector3 = Vector3(BOX_HALF.x, BOX_HALF.y, EDGE_HALF_Z)
	var centre: Vector3 = Vector3(CLEAR_OF_PROBE_X, drop - half.y, 0.0)
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, centre, half, Vector3(PLATFORM_SPEED, 0, 0))])
	var body: KartBody = _body()
	body.place(Vector3(CLEAR_OF_PROBE_X, drop, EDGE_HALF_Z - EDGE_START), Fixtures.pose_basis(Vector3.UP, Vector3.BACK))
	body.step(Fixtures.intent(EDGE_SPEED, INSTANT_GRIP), query, 0.0)
	body.step(Fixtures.intent(EDGE_SPEED, INSTANT_GRIP), query, DT)
	var out: Dictionary = _until(body, query, Fixtures.intent(0.0, 0.0), 2, KartBody.EV_TOOK_OFF)
	out["velocity"] = body.get_velocity()
	return out


func test_driving_off_an_edge_with_ground_in_reach_keeps_the_platform_velocity() -> void:
	# Arrange: the static ground 0.6 m below the top, within the rays' reach: the probes past the edge hit it, the support passes to
	# it (the hit nearest the centre of mass) and the ride spring takes the kart down the step (measured: no takeoff at 30 m/s).
	var half: Vector3 = Vector3(BOX_HALF.x, BOX_HALF.y, EDGE_HALF_Z)
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, Vector3(CLEAR_OF_PROBE_X, DROP_IN_REACH - half.y, 0.0), half,
			Vector3(PLATFORM_SPEED, 0, 0))])
	var body: KartBody = _body()
	body.place(Vector3(CLEAR_OF_PROBE_X, DROP_IN_REACH, EDGE_HALF_Z - EDGE_START), Fixtures.pose_basis(Vector3.UP, Vector3.BACK))
	body.step(Fixtures.intent(EDGE_SPEED, INSTANT_GRIP), query, 0.0)
	body.step(Fixtures.intent(EDGE_SPEED, INSTANT_GRIP), query, DT)
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)
	# Act: coast (grip 0) until the support is no longer the platform (a grounded switch or a takeoff).
	var left: int = -1
	for tick in range(2, MAX_WAIT_TICKS):
		body.clear_events()
		body.step(Fixtures.intent(0.0, 0.0), query, tick * DT)
		if body.get_support_id() != PLATFORM_ID or (body.get_events() & KartBody.EV_TOOK_OFF):
			left = tick
			break
	# Assert: on the tick it left the platform, the platform's +X velocity was folded in once (no carry follows).
	assert_int(left).is_greater(0)
	assert_float(body.get_velocity().x).is_equal_approx(PLATFORM_SPEED, TOLERANCE)
	# And it is kept from then on (no second fold, no carry).
	for tick in range(left + 1, left + DECAY_TICKS):
		body.step(Fixtures.intent(0.0, 0.0), query, tick * DT)
	assert_float(body.get_velocity().x).is_equal_approx(PLATFORM_SPEED, TOLERANCE)
	assert_vector(body.get_carry()).is_equal(Vector3.ZERO)


func test_driving_off_an_edge_with_nothing_in_reach_keeps_the_platform_velocity() -> void:
	# Arrange / Act: the static ground 2 m below the top (out of the rays' reach: a no-hit takeoff).
	var off: Dictionary = _drive_off_edge(DROP_OUT_OF_REACH)
	# Assert
	assert_int(off["tick"]).is_greater(0)
	assert_float((off["velocity"] as Vector3).x).is_equal_approx(PLATFORM_SPEED, TOLERANCE)


func test_takeoff_from_a_turning_disc_folds_its_point_velocity() -> void:
	# Arrange: a cart on the turning disc (radius 10 m) 8 m from the axis, driving outward (+X) at 30 m/s relative, then coasting.
	var query: CollisionQuery = _turning_disc()
	var body: KartBody = _body()
	body.place(Vector3(DISC_RADIUS - EDGE_START, DISC_Y + DISC_HALF_HEIGHT, 0.0), Fixtures.pose_basis(Vector3.UP, Vector3.RIGHT))
	body.step(Fixtures.intent(EDGE_SPEED, INSTANT_GRIP), query, 0.0)
	# Act
	var off: Dictionary = _until(body, query, Fixtures.intent(0.0, 0.0), 1, KartBody.EV_TOOK_OFF)
	# Assert: the takeoff velocity is the relative one turned by this tick's delta plus the disc's point velocity at the kart.
	assert_int(off["tick"]).is_greater(0)
	var t: float = off["tick"] * DT
	var turned: Vector3 = (off["before"] as Vector3).rotated(Vector3.UP, SPIN_RATE * DT)
	var expected: Vector3 = turned + query.mover_point_velocity(PLATFORM_ID, t, body.get_position())
	var got: Vector3 = body.get_velocity()
	assert_vector(Vector3(got.x, 0.0, got.z)).is_equal_approx(Vector3(expected.x, 0.0, expected.z), Vector3.ONE * SPEED_TOLERANCE)


# F4 ---------------------------------------------------------------------------------------------------------------------

func test_a_carried_tick_at_t_0_does_not_jump() -> void:
	# Arrange: a box whose return segment (60 m/s back to the start) ends at t = 0; a parked cart that already stands on it.
	var start: Vector3 = BOX_START
	var box: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.BOX, RETURN_PERIOD, [0.0, RETURN_KEY_T],
			[start, start + Vector3(PLATFORM_SPEED, 0, 0)], [CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = BOX_HALF
	var query: CollisionQuery = _query_of([box])
	var body: KartBody = _body()
	var at: Vector3 = start + Vector3(0.0, BOX_HALF.y, 0.0)
	body.place(at, Basis())
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)
	# Act: a second tick at t = 0, now carried.
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	# Assert
	assert_vector(body.get_carry()).is_equal(Vector3.ZERO)
	assert_vector(body.get_position()).is_equal_approx(at, Vector3.ONE * TOLERANCE)


# QL2, QL3 -----------------------------------------------------------------------------------------------------------------

func test_no_carry_while_airborne_after_a_hop() -> void:
	# Arrange: the AC-15 hop off the +X box.
	var query: CollisionQuery = _translating_box(Vector3(PLATFORM_SPEED, 0.0, 0.0))
	var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	var hop: PackedFloat64Array = Fixtures.intent(RELATIVE_SPEED, INSTANT_GRIP)
	hop[3] = 1.0
	body.step(Fixtures.intent(RELATIVE_SPEED, INSTANT_GRIP), query, 0.0)
	body.step(hop, query, DT)
	assert_bool(body.is_grounded()).is_false()
	# Act / Assert: every airborne tick moves by velocity x dt alone, with no carry.
	var airborne: int = 0
	for tick in range(2, MAX_WAIT_TICKS):
		var x: float = body.get_position().x
		body.clear_events()
		body.step(Fixtures.intent(0.0, 0.0), query, tick * DT)
		if body.get_events() & KartBody.EV_LANDED:
			break
		airborne += 1
		assert_vector(body.get_carry()).is_equal(Vector3.ZERO)
		assert_float(body.get_position().x - x).is_equal_approx(body.get_velocity().x * DT, TOLERANCE)
	assert_int(airborne).is_greater(0)


func test_platform_that_stops_leaves_no_drift() -> void:
	# Arrange: a box moving +X at 6 m/s that stops at t = 1 s; a parked cart on it.
	var key: Vector4 = CollisionFixtures.ROT_IDENTITY
	var box: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.BOX, STOP_PERIOD, [0.0, STOP_T, STOP_HOLD_T],
			[BOX_START, BOX_START + Vector3(PLATFORM_SPEED * STOP_T, 0, 0), BOX_START + Vector3(PLATFORM_SPEED * STOP_T, 0, 0)], [key, key, key])
	box.half_extents = BOX_HALF
	var query: CollisionQuery = _query_of([box])
	var body: KartBody = _body()
	var at: Vector3 = BOX_START + Vector3(0.0, BOX_HALF.y, 0.0)
	body.place(at, Basis())
	var worst: float = 0.0
	# Act
	for tick in STOP_TICKS:
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		worst = maxf(worst, (_local(query, tick * DT, body.get_position()) - _local(query, 0.0, at)).length())
	# Assert
	assert_float(worst).is_less_equal(DRIFT_TOLERANCE)


func test_parked_on_a_tilted_spinning_disc_stays_put_on_it() -> void:
	# Arrange: the disc tilted 20 degrees about +X and spinning at 1 rad/s about its own axis (pose R0 x Ry(w t)); a cart parked
	# on its top 5 m from the axis, coasting (grip 0, so the slope adds no velocity).
	var tilt: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(DISC_TILT_DEGREES))
	var step_angle: float = TAU / DISC_KEYS
	var key_t: Array[float] = []
	var key_pos: Array[Vector3] = []
	var key_rot: Array[Vector4] = []
	for k in DISC_KEYS:
		var q: Quaternion = tilt * Quaternion(Vector3.UP, k * step_angle)
		key_t.append(k * step_angle / SPIN_RATE)
		key_pos.append(Vector3(0.0, DISC_Y, 0.0))
		key_rot.append(Vector4(q.x, q.y, q.z, q.w))
	var disc: MoverDef = CollisionFixtures.mover(PLATFORM_ID, MoverDef.Shape.CYLINDER, TAU / SPIN_RATE, key_t, key_pos, key_rot)
	disc.radius = DISC_RADIUS
	disc.half_height = DISC_HALF_HEIGHT
	var query: CollisionQuery = _query_of([disc])
	var pose: Transform3D = query.mover_pose(PLATFORM_ID, 0.0)
	var at: Vector3 = pose * Vector3(PARK_RADIUS, DISC_HALF_HEIGHT, 0.0)
	var body: KartBody = _body()
	body.place(at, Fixtures.pose_basis(pose.basis.y.normalized(), pose.basis * Vector3.FORWARD))
	var local_start: Vector3 = _local(query, 0.0, at)
	var worst: float = 0.0
	# Act
	for tick in TILTED_DISC_TICKS:
		body.step(Fixtures.intent(0.0, 0.0), query, tick * DT)
		worst = maxf(worst, (_local(query, tick * DT, body.get_position()) - local_start).length())
	# Assert: it stays where it was on the disc (the delta turns about the disc's tilted axis, not the world's).
	assert_float(worst).is_less_equal(RADIUS_TOLERANCE)
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)


# QL4 to QL6 -----------------------------------------------------------------------------------------------------------------

func test_shove_takes_only_the_into_kart_component() -> void:
	# Arrange: the shove box moves (5, 0, 3): only its +X part moves into the kart.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _shove_box_at(OBLIQUE_SHOVE, stats.radius, 0.0)
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	# Act
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	# Assert
	var decay: float = exp(-stats.bump_knock_decay * DT)
	assert_vector(body.get_knock()).is_equal_approx(Vector3(OBLIQUE_SHOVE.x * decay, 0.0, 0.0), Vector3.ONE * TOLERANCE)


func test_mover_moving_away_pushes_out_without_a_shove() -> void:
	# Arrange: the overlapping box moves away (-X) at 5 m/s.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _shove_box_at(Vector3(-SLOW_SHOVE, 0, 0), stats.radius, 0.0)
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	# Act
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
	# Assert: pushed out with the mover cause, no shove.
	assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).is_equal(KartBody.EV_DEPEN_MOVER)
	assert_vector(body.get_knock()).is_equal(Vector3.ZERO)


func test_three_fast_shoves_keep_knock_at_the_cap() -> void:
	# Arrange: the 30 m/s box, 0.3 m into the cart, keeps shoving it tick after tick.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _shove_box_at(Vector3(FAST_SHOVE, 0, 0), stats.radius, 0.0, DEEP_SHOVE_DEPTH)
	var body: KartBody = _body()
	body.place(Vector3.ZERO, Basis())
	var decay: float = exp(-stats.bump_knock_decay * DT)
	# Act / Assert: the total knock is capped every tick (then decayed once), not each shove alone.
	for tick in SHOVE_TICKS:
		body.clear_events()
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).override_failure_message("tick %d" % tick).is_equal(KartBody.EV_DEPEN_MOVER)
		assert_float(body.get_knock().length()).override_failure_message("tick %d" % tick).is_equal_approx(stats.bump_knock_max * decay, TOLERANCE)


func test_knock_in_the_air_moves_and_decays() -> void:
	# Arrange: a cart placed 5 m up (no ground in reach) is shoved on its first tick, then flies over plain flat ground.
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var shove: CollisionQuery = _shove_box_at(Vector3(FAST_SHOVE, 0, 0), stats.radius, AIR_HEIGHT)
	var flat: CollisionQuery = _build_query(Fixtures.flat_ground())
	var body: KartBody = _body()
	body.place(Vector3(0.0, AIR_HEIGHT, 0.0), Basis())
	body.step(Fixtures.intent(0.0, INSTANT_GRIP), shove, 0.0)
	assert_bool(body.is_grounded()).is_false()
	var decay: float = exp(-stats.bump_knock_decay * DT)
	# Act / Assert
	for tick in DECAY_TICKS:
		var knock: Vector3 = body.get_knock()
		var x: float = body.get_position().x
		body.step(Fixtures.intent(0.0, 0.0), flat, (tick + 1) * DT)
		assert_bool(body.is_grounded()).is_false()
		assert_float(body.get_position().x).is_equal_approx(x + knock.x * DT, TOLERANCE)
		assert_vector(body.get_knock()).is_equal_approx(knock * decay, Vector3.ONE * TOLERANCE)


# QL8 to QL10 ----------------------------------------------------------------------------------------------------------------

func test_hop_off_a_vertically_moving_platform_folds_its_vertical_velocity() -> void:
	for vy: float in VERTICAL_SPEEDS:
		# Arrange: a box moving vertically at vy; a parked cart hops off it.
		var query: CollisionQuery = _translating_box(Vector3(0.0, vy, 0.0))
		var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
		body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
		var hop: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
		hop[3] = 1.0
		for tick in DRIVE_TICKS:
			body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		# Act
		body.clear_events()
		body.step(hop, query, DRIVE_TICKS * DT)
		# Assert: the hop leaves at hop_speed plus the platform's vertical speed.
		assert_int(body.get_events() & KartBody.EV_TOOK_OFF).override_failure_message("vy %f" % vy).is_equal(KartBody.EV_TOOK_OFF)
		assert_float(body.get_velocity().y).override_failure_message("vy %f" % vy).is_equal_approx(HOP_SPEED + vy, SPEED_TOLERANCE)


func test_landing_impact_is_relative_to_a_vertically_moving_platform() -> void:
	for vy: float in VERTICAL_SPEEDS:
		# Arrange: the hop off the vertically moving box, as above.
		var query: CollisionQuery = _translating_box(Vector3(0.0, vy, 0.0))
		var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
		body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
		var hop: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
		hop[3] = 1.0
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, 0.0)
		body.step(hop, query, DT)
		# Act
		var landing: Dictionary = _until(body, query, Fixtures.intent(0.0, 0.0), 2, KartBody.EV_LANDED)
		# Assert: back on the platform; the impact is the into-ground speed relative to it (this tick's velocity minus vy).
		var msg: String = "vy %f" % vy
		assert_int(landing["tick"]).override_failure_message(msg).is_greater(0)
		assert_int(body.get_support_id()).override_failure_message(msg).is_equal(PLATFORM_ID)
		var falling: float = (landing["before"] as Vector3).y + body.get_gravity().y * DT
		assert_float(body.get_land_impact()).override_failure_message(msg).is_equal_approx(-(falling - vy), SPEED_TOLERANCE)


func test_landing_on_another_platform_is_relative_to_it() -> void:
	# Arrange: box A slides +X at 6 m/s, box B (just past A's -Z edge) slides -X at 3 m/s; a cart drives -Z at 20 m/s on A and hops.
	var a: MoverDef = _box(PLATFORM_ID, BOX_START, Vector3(BOX_HALF.x, BOX_HALF.y, A_HALF_Z), Vector3(PLATFORM_SPEED, 0, 0))
	var b: MoverDef = _box(OTHER_PLATFORM_ID, BOX_START + Vector3(0, 0, B_CENTRE_Z), Vector3(BOX_HALF.x, BOX_HALF.y, B_HALF_Z),
			Vector3(OTHER_SPEED, 0, 0))
	var query: CollisionQuery = _query_of([a, b])
	var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, JUMP_START_Z), Basis())
	var hop: PackedFloat64Array = Fixtures.intent(JUMP_SPEED, INSTANT_GRIP)
	hop[3] = 1.0
	body.step(Fixtures.intent(JUMP_SPEED, INSTANT_GRIP), query, 0.0)
	body.step(hop, query, DT)
	# Act
	var landing: Dictionary = _until(body, query, Fixtures.intent(0.0, 0.0), 2, KartBody.EV_LANDED)
	# Assert: landed on B; the velocity is relative to B: +6 - (-3) = +9 along X, the 20 m/s drive along -Z.
	assert_int(landing["tick"]).is_greater(0)
	assert_int(body.get_support_id()).is_equal(OTHER_PLATFORM_ID)
	assert_float(body.get_velocity().x).is_equal_approx(PLATFORM_SPEED - OTHER_SPEED, SPEED_TOLERANCE)
	assert_float(body.get_velocity().z).is_equal_approx(-JUMP_SPEED, SPEED_TOLERANCE)


func test_landing_on_static_ground_keeps_the_platform_velocity() -> void:
	# Arrange: a low box (top 0.5 m above the static ground) sliding +X at 6 m/s; the cart hops off its -Z edge onto the ground.
	var a: MoverDef = _box(PLATFORM_ID, Vector3(CLEAR_OF_PROBE_X, LOW_TOP - LOW_HALF_Y, 0.0), Vector3(BOX_HALF.x, LOW_HALF_Y, A_HALF_Z),
			Vector3(PLATFORM_SPEED, 0, 0))
	var query: CollisionQuery = _query_of([a])
	var body: KartBody = _body(KartDataLoader.CART_PATH, HOP_SPEED)
	body.place(Vector3(CLEAR_OF_PROBE_X, LOW_TOP, JUMP_START_Z), Basis())
	var hop: PackedFloat64Array = Fixtures.intent(JUMP_SPEED, INSTANT_GRIP)
	hop[3] = 1.0
	body.step(Fixtures.intent(JUMP_SPEED, INSTANT_GRIP), query, 0.0)
	body.step(hop, query, DT)
	# Act
	var landing: Dictionary = _until(body, query, Fixtures.intent(0.0, 0.0), 2, KartBody.EV_LANDED)
	# Assert: on static ground (support 0) the world velocity is kept: +6 along X.
	assert_int(landing["tick"]).is_greater(0)
	assert_int(body.get_support_id()).is_equal(0)
	assert_float(body.get_velocity().x).is_equal_approx(PLATFORM_SPEED, SPEED_TOLERANCE)


func test_place_after_carried_ticks_clears_the_support() -> void:
	# Arrange: three carried ticks on the +X box.
	var query: CollisionQuery = _translating_box(Vector3(PLATFORM_SPEED, 0.0, 0.0))
	var body: KartBody = _body()
	body.place(BOX_START + Vector3(0.0, BOX_HALF.y, 0.0), Basis())
	for tick in CARRIED_TICKS:
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
	assert_vector(body.get_carry()).is_not_equal(Vector3.ZERO)
	# Act
	body.place(Vector3(0, 0, 50), Basis())
	# Assert
	assert_vector(body.get_carry()).is_equal(Vector3.ZERO)
	assert_vector(body.get_support_velocity()).is_equal(Vector3.ZERO)
	assert_int(body.get_support_id()).is_equal(0)


## F2 (usable normal): the cart overhangs the box's +X edge by EDGE_OVERHANG (its left probes still on the box) while the box
## rises EDGE_LIFT_SPEED: the rising edge overlaps the sphere with a diagonal normal (|n_h| about 0.56, n . up about 0.83),
## a usable wall normal, deeper than the wall skin.
const EDGE_OVERHANG: float = 0.5
const EDGE_LIFT_SPEED: float = 18.0
const EDGE_LIFT_TICKS: int = 30


func test_rising_edge_under_an_overhanging_kart_never_depenetrates_it() -> void:
	# Arrange
	var query: CollisionQuery = _query_of([_box(PLATFORM_ID, BOX_START, BOX_HALF, Vector3(0, EDGE_LIFT_SPEED, 0))])
	var body: KartBody = _body()
	body.place(BOX_START + Vector3(BOX_HALF.x + EDGE_OVERHANG, BOX_HALF.y, 0.0), Basis())
	var events: int = 0
	# Act
	for tick in EDGE_LIFT_TICKS:
		body.clear_events()
		body.step(Fixtures.intent(0.0, INSTANT_GRIP), query, tick * DT)
		events |= body.get_events()
	# Assert: carried up on its own platform's edge with no push-out, event, counter or shove.
	assert_int(body.get_support_id()).is_equal(PLATFORM_ID)
	assert_int(events & (KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_MOVER | KartBody.EV_DEPEN_GUARD)).is_equal(0)
	assert_int(body.get_depenetrated_count()).is_equal(0)
	assert_vector(body.get_knock()).is_equal(Vector3.ZERO)


# --- story 051 part 2: the story 021 note (a released body carries from its last evaluated pose time) -------------------

## Ticks parked before the freeze, and ticks FROZEN (the body evaluates no mover pose while FROZEN).
const PRE_FREEZE_TICKS: int = 10
const FROZEN_TICKS: int = 30


func test_frozen_kart_released_on_a_platform_carries_from_its_last_evaluated_pose_time() -> void:
	# Arrange: a cart parked on the translating box, stepped PRE_FREEZE_TICKS, then FROZEN for FROZEN_TICKS while the box moves.
	var query: CollisionQuery = _translating_box(TRANSLATE_VELOCITY)
	var at: Vector3 = BOX_START + Vector3(0.0, BOX_HALF.y, 0.0)
	var body: KartBody = _body()
	body.place(at, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, INSTANT_GRIP)
	for tick in PRE_FREEZE_TICKS:
		body.step(row, query, tick * DT)
	body.set_frozen(true)
	for tick in range(PRE_FREEZE_TICKS, PRE_FREEZE_TICKS + FROZEN_TICKS):
		body.step(row, query, tick * DT)
	var held_at: Vector3 = body.get_position()
	# Act: released without a place, one step.
	body.set_frozen(false)
	var t_release: float = (PRE_FREEZE_TICKS + FROZEN_TICKS) * DT
	body.step(row, query, t_release)
	# Assert: the FROZEN ticks did not move it, and the release step carried the whole platform motion since the last
	# evaluated pose time (it is back on the platform where it was parked), not one tick of it.
	assert_vector(held_at).is_equal_approx(at + TRANSLATE_VELOCITY * ((PRE_FREEZE_TICKS - 1) * DT), Vector3.ONE * DRIFT_TOLERANCE)
	assert_vector(body.get_position()).is_equal_approx(at + TRANSLATE_VELOCITY * t_release, Vector3.ONE * DRIFT_TOLERANCE)
	assert_vector(_local(query, t_release, body.get_position())).is_equal_approx(_local(query, 0.0, at), Vector3.ONE * DRIFT_TOLERANCE)
