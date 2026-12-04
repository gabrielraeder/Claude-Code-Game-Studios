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
