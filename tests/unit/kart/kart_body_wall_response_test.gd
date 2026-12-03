extends GdUnitTestSuite
## Core-rebuild story 014: the native KartBody wall response (ADR-0003 section 5 step 3, GDD 3.1.5, 4.4 to 4.8, E-2 to E-4,
## E-29; Track Collision AC-8, AC-9). Fixtures are code-built vertical walls in the plane x = 0 facing +X on flat ground
## (kart_fixtures.gd); a kart on the +X side driving at angle A to the wall heads (-sin A, 0, -cos A). HIT_GRIP makes the
## first tick's blend 1, so the velocity that reaches the wall is exactly heading x speed.
##
## Story acceptance criteria -> GDD source -> tests:
##   Impact (Kart Physics AC-2; ADR-0003 `>=`)
##       test_cart_head_on_at_20_impacts_to_8_with_timers_and_hard_event, test_bike_head_on_at_20_impacts_to_6,
##       test_cart_at_exactly_the_threshold_angle_is_an_impact, test_bike_at_exactly_the_threshold_angle_is_an_impact
##   Scrape and cooldown (AC-3, AC-4, AC-5)
##       test_cart_at_24_9_degrees_scrapes_with_the_formula_factor, test_second_hit_0_4_s_after_an_impact_only_scrapes,
##       test_second_hit_29_ticks_after_an_impact_only_scrapes, test_second_hit_0_5_s_after_an_impact_is_an_impact,
##       test_grip_is_clamped_to_slide_grip_for_0_25_s_after_an_impact, test_grip_below_the_slide_grip_is_not_raised
##   Wall attributes (Track Collision AC-8)
##       test_rough_wall_graze_at_26_drags_to_25_307, test_standard_wall_graze_at_26_drags_to_25_653,
##       test_a_body_without_a_table_treats_every_wall_as_standard, wall attribute table tests
##   Rebound and turnback (Kart Physics AC-9; Track Collision AC-9; ADR-0003 P1, P2)
##       test_cart_rebounds_at_4_from_10_into_a_bounce_1_wall, test_bike_rebounds_at_9_from_10_into_a_bounce_1_wall,
##       test_bounce_0_removes_the_into_wall_speed_only, test_bounce_half_scales_the_rebound_term,
##       test_scraping_at_20_degrees_turns_at_most_rate_times_dt_toward_the_tangent, test_scraping_kart_is_not_wall_stuck_after_1_s,
##       test_bike_scraping_at_20_degrees_turns_toward_the_tangent, test_turnback_rate_resets_once_contact_and_slide_time_end
## Plus: touch is a scrape with no rebound, reversing gets no turnback (E-29), the fallback contact (WALL_ATTR_NONE), the
## snapshot event bits, accessor refusals.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

const T: float = 0.0
const DT: float = 1.0 / 60.0
## A grip of 60/s makes the grip blend clamp(grip x dt) exactly 1: the velocity becomes heading x speed in one tick.
const HIT_GRIP: float = 60.0
## Gap (m) between the sweep sphere and the wall at the start: inside one tick's into-wall motion of every case below.
const GAP: float = 0.1
## Gap (m) for the 5 degree graze (26 m/s x sin 5 / 60 = 0.038 m into the wall per tick).
const GRAZE_GAP: float = 0.03

## Acceptance values (the exact numbers are the point of these tests).
const HIT_SPEED: float = 20.0
const CART_HEAD_ON_SPEED: float = 8.0
const BIKE_HEAD_ON_SPEED: float = 6.0
const CART_THRESHOLD_SPEED: float = 18.29
const BIKE_THRESHOLD_SPEED: float = 18.0
const SPEED_TOL: float = 0.01
const HEAD_ON_DEG: float = 90.0
const THRESHOLD_DEG: float = 25.0
const BELOW_THRESHOLD_DEG: float = 24.9
const GRAZE_SPEED: float = 26.0
const GRAZE_DEG: float = 5.0
const ROUGH_GRAZE_SPEED: float = 25.307
const STANDARD_GRAZE_SPEED: float = 25.653
const GRAZE_TOL: float = 0.001
const REBOUND_HIT_SPEED: float = 10.0
const CART_REBOUND: float = 4.0
const BIKE_REBOUND: float = 9.0
const REBOUND_TOL: float = 0.01
const SCRAPE_DEG: float = 20.0
## Ticks after an impact: 0.4 s, one tick short of 0.5 s, 0.5 s; the slide clamp lasts 0.25 s = 15 ticks.
const TICKS_0_4_S: int = 24
const TICKS_JUST_BELOW_0_5_S: int = 29
const TICKS_0_5_S: int = 30
const SLIDE_TICKS: int = 15
## A second of ticks, and the speed below which a kart counts as wall-stuck (Kart Physics AC-P1: < 2 m/s for > 1 s).
const ONE_SECOND_TICKS: int = 60
const STUCK_SPEED: float = 2.0
const ANGLE_TOL: float = 1e-6
const BLEND_TOL: float = 1e-5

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

func _stats(path: String) -> VehicleStats:
	return KartDataLoader.load_vehicle(path)


## The fixture wall (plane x = 0 facing +X, id Fixtures.WALL_ATTR_ID of the fixture registry) on flat ground.
func _x_wall_query() -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.ground_with_x_wall())
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## The same wall carrying the id of [param attr_name] in the shipped core WallAttrSet.
func _core_wall_query(walls: WallAttrSet, attr_name: StringName) -> CollisionQuery:
	var data: TrackCollisionData = Fixtures.ground_with_x_wall()
	data.wall_attr_ids = PackedInt32Array([walls.attr_of(attr_name).id])
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, CollisionFixtures.non_contiguous_registry(), walls, Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## Heading of a kart on the +X side moving toward the wall at [param degrees] from the wall tangent (-Z).
func _heading_into(degrees: float) -> Vector3:
	var a: float = deg_to_rad(degrees)
	return Vector3(-sin(a), 0.0, -cos(a))


## A body of [param path] placed [param gap] m (sphere to wall) in front of the wall, heading [param degrees] into it.
func _body(path: String, degrees: float, gap: float = GAP) -> KartBody:
	var body: KartBody = KartBody.create(Fixtures.packed(path))
	assert_object(body).is_not_null()
	_bodies.append(body)
	body.place(Vector3(_stats(path).radius + gap, 0, 0), Fixtures.pose_basis(Vector3.UP, _heading_into(degrees)))
	return body


## One wall attribute row for the fixture wall: identity scrape drag, the given bounce.
func _fixture_wall_bounce(bounce: float) -> PackedFloat64Array:
	return PackedFloat64Array([Fixtures.WALL_ATTR_ID, 1.0, bounce])


## The scrape factor of GDD 4.6 for [param stats] at [param degrees] on a wall of scrape drag [param w] (one tick).
func _scrape_factor(stats: VehicleStats, degrees: float, w: float) -> float:
	var mult: float = 1.0
	if degrees >= stats.wall_scrape_min_angle and degrees <= stats.wall_scrape_max_angle:
		var fade: float = 0.0
		if degrees > stats.wall_impact_threshold_angle:
			fade = (degrees - stats.wall_impact_threshold_angle) / (stats.wall_scrape_max_angle - stats.wall_impact_threshold_angle)
		mult = lerpf(stats.wall_scrape_friction_mult, 1.0, clampf(fade, 0.0, 1.0))
	return 1.0 - stats.wall_friction_drag * mult * w * DT


## Signed angle (rad) about +Y from [param a] to [param b], both on the XZ plane.
func _yaw_between(a: Vector3, b: Vector3) -> float:
	return atan2(a.cross(b).y, a.dot(b))


## Impact at tick 0 on a bounce-0 fixture wall, then [param ticks_later] - 1 ticks at rest against the wall, then one more 90 degree
## hit at HIT_SPEED. Returns the body after that hit (its events are those of the second hit's tick only).
func _second_hit_after(ticks_later: int) -> KartBody:
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.set_wall_attrs(_fixture_wall_bounce(0.0))
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_not_equal(0)
	for i in ticks_later - 1:
		body.step(Fixtures.intent(0.0, HIT_GRIP), query, T)
	body.clear_events()
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	return body


# --- AC-2: impact ---------------------------------------------------------------------------------------------------

func test_cart_head_on_at_20_impacts_to_8_with_timers_and_hard_event() -> void:
	# Arrange
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert
	assert_float(body.get_speed()).is_equal_approx(CART_HEAD_ON_SPEED, SPEED_TOL)
	assert_float(body.get_wall_slide_time()).is_equal_approx(stats.wall_impact_slide_time, 1e-9)
	assert_float(body.get_wall_slide_time()).is_equal_approx(0.25, 1e-9)
	assert_float(body.get_wall_cooldown()).is_equal_approx(stats.wall_hit_cooldown, 1e-9)
	assert_float(body.get_wall_cooldown()).is_equal_approx(0.5, 1e-9)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(0)
	assert_float(body.get_wall_angle()).is_greater(stats.wall_impact_max_angle)
	# The hard-hit bit reaches the snapshot row (SNAP_EVENTS).
	var row_events: int = int(body.snapshot_row()[RaceLayout.SNAP_EVENTS])
	assert_int(row_events & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)


func test_bike_head_on_at_20_impacts_to_6() -> void:
	# Arrange
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.BIKE_PATH, HEAD_ON_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert
	assert_float(body.get_speed()).is_equal_approx(BIKE_HEAD_ON_SPEED, SPEED_TOL)
	assert_float(body.get_wall_slide_time()).is_equal_approx(_stats(KartDataLoader.BIKE_PATH).wall_impact_slide_time, 1e-9)
	assert_float(body.get_wall_cooldown()).is_equal_approx(_stats(KartDataLoader.BIKE_PATH).wall_hit_cooldown, 1e-9)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)


func test_cart_at_exactly_the_threshold_angle_is_an_impact() -> void:
	# Arrange: 25.0 degrees is the shipped threshold (Kart Physics AC-3 / ADR-0003 `>=`).
	assert_float(_stats(KartDataLoader.CART_PATH).wall_impact_threshold_angle).is_equal(THRESHOLD_DEG)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, THRESHOLD_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert
	assert_float(body.get_wall_angle()).is_equal(THRESHOLD_DEG)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_float(body.get_speed()).is_equal_approx(CART_THRESHOLD_SPEED, SPEED_TOL)


func test_bike_at_exactly_the_threshold_angle_is_an_impact() -> void:
	# Arrange
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.BIKE_PATH, THRESHOLD_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert: t = 10/70, loss 0.7 x t = 10%.
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_float(body.get_speed()).is_equal_approx(BIKE_THRESHOLD_SPEED, SPEED_TOL)


# --- AC-3, AC-4, AC-5: scrape, cooldown, grip clamp --------------------------------------------------------------------

func test_cart_at_24_9_degrees_scrapes_with_the_formula_factor() -> void:
	# Arrange: the fixture wall is standard (scrape drag W = 1, the identity).
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, BELOW_THRESHOLD_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert: x (1 - 0.8 x 0.45 x W / 60), no impact, no timers.
	var expected: float = HIT_SPEED * (1.0 - stats.wall_friction_drag * stats.wall_scrape_friction_mult * 1.0 / 60.0)
	assert_float(body.get_speed()).is_equal_approx(expected, 1e-4)
	assert_float(body.get_speed()).is_equal_approx(HIT_SPEED * _scrape_factor(stats, BELOW_THRESHOLD_DEG, 1.0), 1e-4)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(body.get_wall_cooldown()).is_equal(0.0)
	assert_float(body.get_wall_slide_time()).is_equal(0.0)
	assert_float(body.get_wall_angle()).is_equal_approx(BELOW_THRESHOLD_DEG, 1e-3)


func test_second_hit_0_4_s_after_an_impact_only_scrapes() -> void:
	# Act
	var body: KartBody = _second_hit_after(TICKS_0_4_S)
	# Assert: still on cooldown: a scrape at mult 1 (above 40 degrees, E-4), no impact loss.
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(body.get_speed()).is_equal_approx(HIT_SPEED * (1.0 - stats.wall_friction_drag * DT), 1e-4)


func test_second_hit_29_ticks_after_an_impact_only_scrapes() -> void:
	# Act: one tick before the cooldown is over.
	var body: KartBody = _second_hit_after(TICKS_JUST_BELOW_0_5_S)
	# Assert
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(0)
	assert_float(body.get_speed()).is_greater(HIT_SPEED * 0.9)


func test_second_hit_0_5_s_after_an_impact_is_an_impact() -> void:
	# Act
	var body: KartBody = _second_hit_after(TICKS_0_5_S)
	# Assert
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_float(body.get_speed()).is_equal_approx(CART_HEAD_ON_SPEED, SPEED_TOL)
	assert_float(body.get_wall_cooldown()).is_equal_approx(_stats(KartDataLoader.CART_PATH).wall_hit_cooldown, 1e-9)


func test_grip_is_clamped_to_slide_grip_for_0_25_s_after_an_impact() -> void:
	# Arrange: impact, then road grip 9 with no throttle; the rebound carries the kart away from the wall, so the velocity
	# only decays by the applied blend: |v'| = |v| x (1 - grip x dt).
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_float(stats.grip).is_greater(stats.wall_slide_grip)
	var row: PackedFloat64Array = Fixtures.intent(0.0, stats.grip)
	for tick in range(1, SLIDE_TICKS + 2):
		var before_v: float = body.get_velocity().length()
		# Act
		body.step(row, query, T)
		# Assert: ticks 1 to 15 (0.25 s) apply the slide grip, tick 16 the intent's grip again.
		var expected_grip: float = stats.wall_slide_grip if tick <= SLIDE_TICKS else stats.grip
		assert_float(body.get_applied_grip()).override_failure_message("tick %d" % tick).is_equal_approx(expected_grip, 1e-9)
		assert_float(body.get_velocity().length() / before_v).override_failure_message("tick %d blend" % tick) \
				.is_equal_approx(1.0 - expected_grip * DT, BLEND_TOL)


func test_grip_below_the_slide_grip_is_not_raised() -> void:
	# Arrange
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var low_grip: float = stats.wall_slide_grip / 2.0
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Act
	body.step(Fixtures.intent(0.0, low_grip), query, T)
	# Assert: the clamp is min(intent.grip, wall_slide_grip).
	assert_float(body.get_applied_grip()).is_equal_approx(low_grip, 1e-9)


# --- Track Collision AC-8: wall attributes -----------------------------------------------------------------------------

func _graze(walls: WallAttrSet, attr_name: StringName, with_table: bool) -> KartBody:
	var query: CollisionQuery = _core_wall_query(walls, attr_name)
	var body: KartBody = _body(KartDataLoader.CART_PATH, GRAZE_DEG, GRAZE_GAP)
	if with_table:
		body.set_wall_attrs(walls.pack_native())
	body.step(Fixtures.intent(GRAZE_SPEED, HIT_GRIP), query, T)
	return body


func test_rough_wall_graze_at_26_drags_to_25_307() -> void:
	# Arrange: the shipped core set: rough scrape drag 2.0.
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	assert_float(walls.attr_of(&"rough").scrape_drag_mult).is_equal(2.0)
	# Act
	var body: KartBody = _graze(walls, &"rough", true)
	# Assert
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_int(body.get_wall_contact_attr()).is_equal(walls.attr_of(&"rough").id)
	assert_float(body.get_speed()).is_equal_approx(ROUGH_GRAZE_SPEED, GRAZE_TOL)


func test_standard_wall_graze_at_26_drags_to_25_653() -> void:
	# Arrange
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	assert_float(walls.attr_of(&"standard").scrape_drag_mult).is_equal(1.0)
	# Act
	var body: KartBody = _graze(walls, &"standard", true)
	# Assert
	assert_float(body.get_speed()).is_equal_approx(STANDARD_GRAZE_SPEED, GRAZE_TOL)


func test_a_body_without_a_table_treats_every_wall_as_standard() -> void:
	# Act: a rough wall, but the body was never given the attribute table.
	var body: KartBody = _graze(WallAttrSet.load_checked(WallAttrSet.CORE_PATH), &"rough", false)
	# Assert: the identity (scrape drag 1).
	assert_float(body.get_speed()).is_equal_approx(STANDARD_GRAZE_SPEED, GRAZE_TOL)


func test_pack_native_rows_match_the_native_stride_and_the_set() -> void:
	# Arrange
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	# Act
	var table: PackedFloat64Array = walls.pack_native()
	# Assert
	assert_int(WallAttrSet.NATIVE_ROW_STRIDE).is_equal(KartBody.WALL_ATTR_ROW_STRIDE)
	assert_int(table.size()).is_equal(walls.attrs.size() * WallAttrSet.NATIVE_ROW_STRIDE)
	var stride: int = WallAttrSet.NATIVE_ROW_STRIDE
	for i in walls.attrs.size():
		var a: WallAttr = walls.attrs[i]
		assert_float(table[i * stride]).is_equal(float(a.id))
		assert_float(table[i * stride + 1]).is_equal(a.scrape_drag_mult)
		assert_float(table[i * stride + 2]).is_equal(a.bounce_mult)
	assert_str(KartBody.validate_wall_attrs(table)).is_empty()


func test_validate_wall_attrs_names_each_problem() -> void:
	# Assert: stride, id range, whole id, repeated id, negative or non-finite multipliers.
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([0.0, 1.0]))).contains("not a whole number of rows")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([256.0, 1.0, 1.0]))).contains("has id 256")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([-1.0, 1.0, 1.0]))).contains("has id -1")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([1.5, 1.0, 1.0]))).contains("not a whole number in 0..255")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([3.0, 1.0, 1.0, 3.0, 2.0, 1.0]))).contains("repeats id 3")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([3.0, -0.5, 1.0]))).contains("scrape_drag_mult")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array([3.0, 1.0, NAN]))).contains("bounce_mult")
	assert_str(KartBody.validate_wall_attrs(PackedFloat64Array())).is_empty()


func test_set_wall_attrs_refuses_a_bad_table_and_keeps_the_old_one() -> void:
	# Arrange: bounce 0 on the fixture wall.
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.set_wall_attrs(_fixture_wall_bounce(0.0))
	# Act: a repeated id is refused (logs an error).
	body.set_wall_attrs(PackedFloat64Array([Fixtures.WALL_ATTR_ID, 1.0, 1.0, Fixtures.WALL_ATTR_ID, 1.0, 1.0]))
	body.step(Fixtures.intent(REBOUND_HIT_SPEED, HIT_GRIP), query, T)
	# Assert: still bounce 0, so no outgoing normal speed.
	assert_float(body.get_velocity().x).is_equal_approx(0.0, REBOUND_TOL)


# --- AC-9 / Track Collision AC-9: rebound -------------------------------------------------------------------------------

func _rebound(path: String, table: PackedFloat64Array) -> KartBody:
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(path, HEAD_ON_DEG)
	if not table.is_empty():
		body.set_wall_attrs(table)
	body.step(Fixtures.intent(REBOUND_HIT_SPEED, HIT_GRIP), query, T)
	return body


func test_cart_rebounds_at_4_from_10_into_a_bounce_1_wall() -> void:
	# Act: the fixture wall is standard (bounce 1, the frozen rebound: bump_knockback 1.4).
	var body: KartBody = _rebound(KartDataLoader.CART_PATH, _fixture_wall_bounce(1.0))
	# Assert: the outgoing normal speed (+X is out of the wall).
	assert_float(body.get_velocity().x).is_equal_approx(CART_REBOUND, REBOUND_TOL)


func test_bike_rebounds_at_9_from_10_into_a_bounce_1_wall() -> void:
	# Act
	var body: KartBody = _rebound(KartDataLoader.BIKE_PATH, PackedFloat64Array())
	# Assert
	assert_float(body.get_velocity().x).is_equal_approx(BIKE_REBOUND, REBOUND_TOL)


func test_bounce_0_removes_the_into_wall_speed_only() -> void:
	# Act
	var cart: KartBody = _rebound(KartDataLoader.CART_PATH, _fixture_wall_bounce(0.0))
	var bike: KartBody = _rebound(KartDataLoader.BIKE_PATH, _fixture_wall_bounce(0.0))
	# Assert
	assert_float(cart.get_velocity().x).is_equal_approx(0.0, REBOUND_TOL)
	assert_float(bike.get_velocity().x).is_equal_approx(0.0, REBOUND_TOL)


func test_bounce_half_scales_the_rebound_term() -> void:
	# Act: factor 1 + (1.4 - 1) x 0.5 = 1.2, so 0.2 x 10 comes back.
	var body: KartBody = _rebound(KartDataLoader.CART_PATH, _fixture_wall_bounce(0.5))
	# Assert
	var k: float = _stats(KartDataLoader.CART_PATH).bump_knockback
	assert_float(body.get_velocity().x).is_equal_approx((k - 1.0) * 0.5 * REBOUND_HIT_SPEED, REBOUND_TOL)


# --- AC-9: turnback -------------------------------------------------------------------------------------------------------

## Drives [param path] into the wall at SCRAPE_DEG (first tick at HIT_GRIP), then [param ticks] ticks at road grip and HIT_SPEED.
## Returns {body, headings (after each tick, tick 0 first), rates, speeds, positions}.
func _scrape_run(path: String, ticks: int) -> Dictionary:
	var stats: VehicleStats = _stats(path)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(path, SCRAPE_DEG)
	var headings: Array[Vector3] = [body.get_heading()]
	var rates: PackedFloat64Array = PackedFloat64Array([0.0])
	var speeds: PackedFloat64Array = PackedFloat64Array([0.0])
	var positions: Array[Vector3] = [body.get_position()]
	for i in ticks:
		var grip: float = HIT_GRIP if i == 0 else stats.grip
		body.step(Fixtures.intent(HIT_SPEED, grip), query, T)
		headings.append(body.get_heading())
		rates.append(body.get_turnback_rate())
		speeds.append(Vector2(body.get_velocity().x, body.get_velocity().z).length())
		positions.append(body.get_position())
	return {"body": body, "headings": headings, "rates": rates, "speeds": speeds, "positions": positions}


func test_scraping_at_20_degrees_turns_at_most_rate_times_dt_toward_the_tangent() -> void:
	# Arrange
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	# Act
	var run: Dictionary = _scrape_run(KartDataLoader.CART_PATH, ONE_SECOND_TICKS)
	var headings: Array[Vector3] = run["headings"]
	var rates: PackedFloat64Array = run["rates"]
	# Assert: tick 1 is a 20 degree scrape (below the threshold), rate lerp(30, 90, 20/85) deg/s.
	var first_rate: float = deg_to_rad(lerpf(stats.wall_turnback_min_rate, stats.wall_turnback_max_rate, SCRAPE_DEG / stats.wall_impact_max_angle))
	assert_float(rates[1]).is_equal_approx(first_rate, 1e-4)
	var turned_ticks: int = 0
	for i in range(1, headings.size()):
		var turn: float = _yaw_between(headings[i - 1], headings[i])
		# Never more than turnback_rate x dt, and never away from the tangent (heading.x moves toward 0 from below).
		assert_float(absf(turn)).override_failure_message("tick %d" % i).is_less_equal(rates[i] * DT + ANGLE_TOL)
		assert_float(headings[i].x).override_failure_message("tick %d" % i).is_greater_equal(headings[i - 1].x - ANGLE_TOL)
		turned_ticks += 1 if absf(turn) > ANGLE_TOL else 0
	assert_int(turned_ticks).is_greater(0)
	# The tangent closest to the heading (-sin 20, 0, -cos 20) is -Z.
	var body: KartBody = run["body"]
	assert_vector(body.get_wall_tangent()).is_equal_approx(Vector3(0, 0, -1), Vector3(1e-4, 1e-4, 1e-4))


func test_scraping_kart_is_not_wall_stuck_after_1_s() -> void:
	# Act
	var run: Dictionary = _scrape_run(KartDataLoader.CART_PATH, ONE_SECOND_TICKS)
	var headings: Array[Vector3] = run["headings"]
	var speeds: PackedFloat64Array = run["speeds"]
	var positions: Array[Vector3] = run["positions"]
	# Assert: after 1 s the heading lies along the wall, the kart keeps moving along it, never below the stuck speed.
	assert_float(headings[ONE_SECOND_TICKS].x).is_equal_approx(0.0, 1e-3)
	for i in range(1, speeds.size()):
		assert_float(speeds[i]).override_failure_message("tick %d" % i).is_greater(STUCK_SPEED)
	assert_float(positions[0].z - positions[ONE_SECOND_TICKS].z).is_greater(STUCK_SPEED * 1.0)
	assert_float(positions[ONE_SECOND_TICKS].x).is_greater(0.0)


func test_bike_scraping_at_20_degrees_turns_toward_the_tangent() -> void:
	# Act
	var run: Dictionary = _scrape_run(KartDataLoader.BIKE_PATH, ONE_SECOND_TICKS)
	var headings: Array[Vector3] = run["headings"]
	var rates: PackedFloat64Array = run["rates"]
	# Assert
	for i in range(1, headings.size()):
		assert_float(absf(_yaw_between(headings[i - 1], headings[i]))).is_less_equal(rates[i] * DT + ANGLE_TOL)
	assert_float(headings[ONE_SECOND_TICKS].x).is_equal_approx(0.0, 1e-3)


func test_turnback_rate_resets_once_contact_and_slide_time_end() -> void:
	# Arrange: impact, then no throttle: the rebound carries the kart off the wall.
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	# Assert: the impact tick sets the head-on rate (90 deg/s).
	assert_float(body.get_turnback_rate()).is_equal_approx(deg_to_rad(stats.wall_turnback_max_rate), 1e-6)
	# Act
	for i in SLIDE_TICKS + 1:
		body.step(Fixtures.intent(0.0, stats.grip), query, T)
	# Assert: no contact and no slide time left: rate 0.
	assert_bool(body.has_wall_contact()).is_false()
	assert_float(body.get_wall_slide_time()).is_equal(0.0)
	assert_float(body.get_turnback_rate()).is_equal(0.0)


func test_reversing_into_a_wall_impacts_but_does_not_turn_back() -> void:
	# Arrange: heading +X (away from the wall), reversing at 10 m/s into it (E-29).
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = KartBody.create(Fixtures.packed(KartDataLoader.CART_PATH))
	_bodies.append(body)
	body.place(Vector3(_stats(KartDataLoader.CART_PATH).radius + GAP, 0, 0), Fixtures.pose_basis(Vector3.UP, Vector3.RIGHT))
	var heading_before: Vector3 = body.get_heading()
	# Act
	body.step(Fixtures.intent(-REBOUND_HIT_SPEED, HIT_GRIP), query, T)
	# Assert: impact on the signed speed (-10 -> -4), the heading untouched.
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(KartBody.EV_WALL_IMPACT)
	assert_float(body.get_speed()).is_equal_approx(-CART_REBOUND, SPEED_TOL)
	assert_vector(body.get_heading()).is_equal_approx(heading_before, Vector3(1e-6, 1e-6, 1e-6))


# --- touch, fallback contact, refusals --------------------------------------------------------------------------------

func test_touch_at_90_degrees_is_a_scrape_with_no_rebound() -> void:
	# Arrange: one free tick heading -X measures the motion, then the wall goes exactly where the sphere ends (a touch).
	var start: Vector3 = Vector3(20, 0, 0)
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var row: PackedFloat64Array = Fixtures.intent(HIT_SPEED, HIT_GRIP)
	var free: KartBody = KartBody.create(Fixtures.packed(KartDataLoader.CART_PATH))
	_bodies.append(free)
	free.place(start, Fixtures.pose_basis(Vector3.UP, Vector3.LEFT))
	var flat: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.flat_ground())
	_queries.append(flat.query)
	free.step(row, flat.query, T)
	var moved: float = start.x - free.get_position().x
	var wall_x: float = start.x - moved - stats.radius
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(wall_x, 0, -50), Vector3(wall_x, 0, 50), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.ground_with_wall_shapes([faces]))
	_queries.append(checked.query)
	var body: KartBody = KartBody.create(Fixtures.packed(KartDataLoader.CART_PATH))
	_bodies.append(body)
	body.place(start, Fixtures.pose_basis(Vector3.UP, Vector3.LEFT))
	# Act
	body.step(row, checked.query, T)
	# Assert: the full motion (a touch), a scrape at mult 1 although the angle is 90, and no rebound.
	assert_float(body.get_position().x).is_equal_approx(start.x - moved, 1e-4)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(body.get_wall_cooldown()).is_equal(0.0)
	assert_float(body.get_speed()).is_equal_approx(HIT_SPEED * (1.0 - stats.wall_friction_drag * DT), 1e-4)
	assert_float(body.get_velocity().x).is_equal_approx(0.0, 1e-4)


func test_fallback_contact_without_an_attribute_is_a_scrape_with_no_rebound_or_turnback() -> void:
	# Arrange: the query's fail-closed fallback reports WALL_ATTR_NONE and a synthetic normal (minus the motion).
	var stats: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var query: CollisionQuery = _x_wall_query()
	query.set_force_rest_miss_for_test(true)
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	# Act
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	query.set_force_rest_miss_for_test(false)
	# Assert
	assert_int(body.get_wall_contact_attr()).is_equal(CollisionQuery.WALL_ATTR_NONE)
	assert_int(body.get_events() & KartBody.EV_WALL_IMPACT).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(body.get_speed()).is_equal_approx(HIT_SPEED * (1.0 - stats.wall_friction_drag * DT), 1e-4)
	assert_float(body.get_velocity().x).is_equal_approx(0.0, 1e-4)
	assert_float(body.get_turnback_rate()).is_equal(0.0)


func test_place_clears_the_wall_response_state() -> void:
	# Arrange
	var query: CollisionQuery = _x_wall_query()
	var body: KartBody = _body(KartDataLoader.CART_PATH, HEAD_ON_DEG)
	body.step(Fixtures.intent(HIT_SPEED, HIT_GRIP), query, T)
	assert_float(body.get_wall_cooldown()).is_greater(0.0)
	# Act
	body.place(Vector3(10, 0, 0), Fixtures.pose_basis(Vector3.UP, Vector3.LEFT))
	# Assert
	assert_float(body.get_wall_cooldown()).is_equal(0.0)
	assert_float(body.get_wall_slide_time()).is_equal(0.0)
	assert_float(body.get_turnback_rate()).is_equal(0.0)
	assert_vector(body.get_wall_tangent()).is_equal(Vector3.ZERO)
	assert_float(body.get_wall_angle()).is_equal(0.0)


func test_wall_response_accessors_refuse_on_an_unbuilt_body() -> void:
	# Arrange
	var body: KartBody = KartBody.new()
	# Act / Assert: each accessor refuses (logging the error) and returns its neutral value; the setter is a no-op.
	assert_float(body.get_wall_cooldown()).is_equal(0.0)
	assert_float(body.get_wall_slide_time()).is_equal(0.0)
	assert_float(body.get_turnback_rate()).is_equal(0.0)
	assert_vector(body.get_wall_tangent()).is_equal(Vector3.ZERO)
	assert_float(body.get_wall_angle()).is_equal(0.0)
	assert_float(body.get_applied_grip()).is_equal(0.0)
	body.set_wall_attrs(PackedFloat64Array([0.0, 1.0, 1.0]))
	assert_bool(body.is_built()).is_false()
