extends GdUnitTestSuite
## Core-rebuild story 013: the native KartBody wall slide loop and push-out (ADR-0003 sections 5 and 6, GDD 3.1.5, 3.1.6, 4.9).
## Fixtures are code-built walls on flat ground (kart_fixtures.gd). The cart sweep sphere has radius 1.0 and its centre 1.0 m
## above the position, so a wall in the plane x = 0 is touched by a kart at x = 1.0.
##
## Story acceptance criteria -> GDD source -> tests:
##   Loop cap and touch (Kart Physics AC-6)
##       test_slide_loop_never_exceeds_three_sweeps_in_an_acute_wedge, test_wedge_reaches_the_cap_and_counts_it,
##       test_clear_cast_with_rest_hit_at_to_moves_the_full_motion
##   Push-out (AC-7)
##       test_vertical_wall_0_3_inside_is_clear_within_two_ticks, test_sloped_wall_45_degrees_0_3_inside_is_clear_within_two_ticks,
##       test_edge_0_3_inside_is_clear_within_two_ticks, test_inner_corner_clears_in_two_push_out_sweeps,
##       test_deep_inner_corner_never_moves_more_than_the_cap_per_tick
##   Wall-top guard (AC-8)
##       test_wall_top_guard_sets_the_event_and_changes_nothing_else, test_wall_top_guard_at_rest_has_no_horizontal_push
## Plus: resting contact (no event, no push), sliding along a wall at 45 degrees, determinism, accessor refusals.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

const T: float = 0.0
## Sweep sphere radius of the cart (m), the push-out cap per tick and wall_skin (kart_physics.tres), and a position tolerance.
const RADIUS: float = 1.0
const MAX_PUSH: float = 0.25
const WALL_SKIN: float = 0.02
const POS_TOL: float = 1e-4
## Depth (m) the kart starts inside the wall in the AC-7 cases.
const DEPTH: float = 0.3
## Depths (m) of the shallow inner corner (pushes 0.12 and 0.08 fit the 0.25 budget).
const CORNER_DEPTH_A: float = 0.10
const CORNER_DEPTH_B: float = 0.06
## Half-angle (degrees) of the acute wedge, the speed (m/s) that drives into it (1 m per tick), start distance and wall length (m).
const WEDGE_HALF_ANGLE: float = 20.0
const WEDGE_SPEED: float = 60.0
const WEDGE_START_DISTANCE: float = 3.5
const WEDGE_LENGTH: float = 30.0
## Distance (m) in front of the wall plane at which the sphere centre is inside CONTACT_POINT_EPSILON (1e-4) of the face.
const CENTRE_ON_FACE_X: float = 5e-5
const DETERMINISM_TICKS: int = 240
const SLIDE_TICKS: int = 120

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

func _query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(data)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


func _body(at: Vector3, heading: Vector3 = Vector3(0, 0, -1)) -> KartBody:
	var body: KartBody = KartBody.create(Fixtures.packed(KartDataLoader.CART_PATH))
	assert_object(body).is_not_null()
	_bodies.append(body)
	body.place(at, Fixtures.pose_basis(Vector3.UP, heading))
	return body


func _grip() -> float:
	return KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).grip


func _rest_row() -> PackedFloat64Array:
	return Fixtures.intent(0.0, _grip())


func _flat_length(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


## Steps [param body] at rest [param ticks] times; returns the horizontal displacement of each tick.
func _rest_ticks(body: KartBody, query: CollisionQuery, ticks: int) -> PackedFloat64Array:
	var moves: PackedFloat64Array = PackedFloat64Array()
	for i in ticks:
		var before_pos: Vector3 = body.get_position()
		body.step(_rest_row(), query, T)
		moves.append(_flat_length(body.get_position() - before_pos))
	return moves


## Acute wedge, apex at the origin opening toward +Z, half-angle WEDGE_HALF_ANGLE.
func _wedge() -> TrackCollisionData:
	var a: float = deg_to_rad(WEDGE_HALF_ANGLE)
	var dir_a: Vector3 = Vector3(sin(a), 0, cos(a))
	var dir_b: Vector3 = Vector3(-sin(a), 0, cos(a))
	var wall_a: PackedVector3Array = PackedVector3Array()
	var wall_b: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(wall_a, Vector3.ZERO, dir_a * WEDGE_LENGTH, Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3(-cos(a), 0, sin(a)))
	Fixtures.append_wall(wall_b, Vector3.ZERO, dir_b * WEDGE_LENGTH, Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3(cos(a), 0, sin(a)))
	return Fixtures.ground_with_wall_shapes([wall_a, wall_b])


## Drives a kart down the wedge's bisector for [param ticks]; returns the body, the largest sweep count and the position trace.
func _drive_wedge(ticks: int) -> Dictionary:
	var query: CollisionQuery = _query(_wedge())
	var body: KartBody = _body(Vector3(0, 0, WEDGE_START_DISTANCE))
	var row: PackedFloat64Array = Fixtures.intent(WEDGE_SPEED, _grip())
	var most: int = 0
	var trace: PackedVector3Array = PackedVector3Array()
	for i in ticks:
		body.step(row, query, T)
		most = maxi(most, body.get_wall_sweeps())
		trace.append(body.get_position())
	return {"body": body, "most": most, "trace": trace}


# --- AC-6: loop cap and touch ---------------------------------------------------------------------------------------

func test_slide_loop_never_exceeds_three_sweeps_in_an_acute_wedge() -> void:
	# Act
	var run: Dictionary = _drive_wedge(60)
	# Assert
	assert_int(run["most"]).is_less_equal(3)
	assert_int(run["most"]).is_greater(0)


func test_wedge_reaches_the_cap_and_counts_it() -> void:
	# Act
	var run: Dictionary = _drive_wedge(60)
	var body: KartBody = run["body"]
	# Assert: some tick ran all 3 sweeps with motion left over, which is dropped and counted.
	assert_int(run["most"]).is_equal(3)
	assert_int(body.get_wall_cap_hits()).is_greater(0)


func test_clear_cast_with_rest_hit_at_to_moves_the_full_motion() -> void:
	# Arrange: measure one free tick heading -X, then put the wall exactly so the sphere ends flush against it.
	var start: Vector3 = Vector3(20, 0, 0)
	var row: PackedFloat64Array = Fixtures.intent(30.0, _grip())
	var free: KartBody = _body(start, Vector3.LEFT)
	free.step(row, _query(Fixtures.flat_ground()), T)
	var moved: float = start.x - free.get_position().x
	assert_float(moved).is_greater(0.05)
	var wall_x: float = start.x - moved - RADIUS
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(wall_x, 0, -50), Vector3(wall_x, 0, 50), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	var query: CollisionQuery = _query(Fixtures.ground_with_wall_shapes([faces]))
	var body: KartBody = _body(start, Vector3.LEFT)
	# Act
	body.step(row, query, T)
	# Assert: the full motion (a blocking hit would stop 0.02 m short), one sweep, no slide, no push-out.
	assert_float(body.get_position().x).is_equal_approx(start.x - moved, POS_TOL)
	assert_int(body.get_wall_sweeps()).is_equal(1)
	assert_bool(body.has_wall_contact()).is_true()
	assert_int(body.get_depenetrated_count()).is_equal(0)
	# The into-wall velocity is removed and recorded for story 014.
	assert_float(body.get_velocity().x).is_equal_approx(0.0, 1e-5)
	assert_float(body.get_wall_first_into()).is_greater(1.0)
	assert_int(body.get_wall_contact_attr()).is_equal(Fixtures.WALL_ATTR_ID)
	assert_vector(body.get_wall_contact_normal()).is_equal_approx(Vector3.RIGHT, Vector3(1e-4, 1e-4, 1e-4))


# --- AC-7: push-out ---------------------------------------------------------------------------------------------------

## The AC-7 shape: tick 1 pushes exactly the cap, no tick more, and the sphere is clear after tick 2.
func _assert_pushed_out(body: KartBody, query: CollisionQuery, gap_of: Callable, cleared: Vector2) -> void:
	assert_float(gap_of.call(body.get_position())).is_less(-0.2)
	var moves: PackedFloat64Array = _rest_ticks(body, query, 2)
	for i in moves.size():
		assert_float(moves[i]).override_failure_message("tick %d moved %f" % [i + 1, moves[i]]).is_less_equal(MAX_PUSH + POS_TOL)
	assert_float(moves[0]).is_equal_approx(MAX_PUSH, POS_TOL)
	assert_float(gap_of.call(body.get_position())).is_greater_equal(-POS_TOL)
	assert_int(body.get_depenetrated_count()).is_equal(2)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_not_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_equal(0)
	# The exact cleared position (dropping the skin term, or the d / (n . n_h) division, moves it by more than the tolerance).
	assert_float(body.get_position().x).is_equal_approx(cleared.x, POS_TOL)
	assert_float(body.get_position().z).is_equal_approx(cleared.y, POS_TOL)
	# A third tick is stable and silent: no move, no new push-out, no event bit.
	body.clear_events()
	var third: PackedFloat64Array = _rest_ticks(body, query, 1)
	assert_float(third[0]).is_less_equal(POS_TOL)
	assert_int(body.get_depenetrated_count()).is_equal(2)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_equal(0)


func test_vertical_wall_0_3_inside_is_clear_within_two_ticks() -> void:
	# Arrange: wall x = 0 facing +X; the centre at x = 0.7 is 0.3 inside.
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - DEPTH, 0, 0))
	# Act / Assert: tick 1 pushes the cap (0.25), tick 2 pushes 0.05 + skin.
	_assert_pushed_out(body, query, func(p: Vector3) -> float: return p.x - RADIUS, Vector2(RADIUS + WALL_SKIN, 0.0))
	assert_float(body.get_position().x).is_equal_approx(RADIUS + WALL_SKIN, POS_TOL)


func test_sloped_wall_45_degrees_0_3_inside_is_clear_within_two_ticks() -> void:
	# Arrange: the wall leans back 45 degrees: bottom edge on x = 0, top edge at x = -4, normal (1, 1, 0) / sqrt 2.
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(0, 0, -50), Vector3(0, 0, 50), Vector3(-4, 4, 0), Vector3(1, 1, 0).normalized())
	var query: CollisionQuery = _query(Fixtures.ground_with_wall_shapes([faces]))
	# The centre (cx, 1, 0) is at normal distance (cx + 1) / sqrt 2; 0.3 inside means 0.7.
	var cx: float = (RADIUS - DEPTH) * sqrt(2.0) - 1.0
	var body: KartBody = _body(Vector3(cx, 0, 0))
	# Act / Assert: the gap is measured along the wall normal; tick 1 pushes the cap, tick 2 the d / (n . n_h) + skin rest.
	# Tick 1 moves the cap along +X; tick 2 moves depth / 0.7071 + skin (n . n_h of a 45 degree wall).
	var after_one: float = cx + MAX_PUSH
	var depth_two: float = RADIUS - (after_one + 1.0) / sqrt(2.0)
	var expected_x: float = after_one + depth_two / (1.0 / sqrt(2.0)) + WALL_SKIN
	_assert_pushed_out(body, query, func(p: Vector3) -> float: return (p.x + 1.0) / sqrt(2.0) - RADIUS, Vector2(expected_x, 0.0))


func test_edge_0_3_inside_is_clear_within_two_ticks() -> void:
	# Arrange: a wall in x = 0 that ends at z = 0; the centre sits 0.7 from the vertical end edge, 45 degrees off the wall plane.
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(0, 0, -50), Vector3(0, 0, 0), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	var query: CollisionQuery = _query(Fixtures.ground_with_wall_shapes([faces]))
	var offset: float = (RADIUS - DEPTH) / sqrt(2.0)
	var body: KartBody = _body(Vector3(offset, 0, offset))
	# Act / Assert: the gap is the distance from the edge line minus the radius.
	# The radial distance from the edge goes 0.7 -> 0.95 (cap) -> 0.95 + 0.05 + skin = 1.02, along the 45 degree diagonal.
	var cleared_axis: float = (RADIUS + WALL_SKIN) / sqrt(2.0)
	_assert_pushed_out(body, query, func(p: Vector3) -> float: return Vector2(p.x, p.z).length() - RADIUS, Vector2(cleared_axis, cleared_axis))


## An inner corner at the origin: wall A in x = 0 facing +X (z >= 0), wall B in z = 0 facing +Z (x >= 0); drivable x > 0, z > 0.
## Returns [query, body] with the kart [param depth_a] inside A and [param depth_b] inside B.
func _corner(depth_a: float, depth_b: float) -> Array:
	var wall_a: PackedVector3Array = PackedVector3Array()
	var wall_b: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(wall_a, Vector3.ZERO, Vector3(0, 0, 50), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	Fixtures.append_wall(wall_b, Vector3.ZERO, Vector3(50, 0, 0), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.BACK)
	var query: CollisionQuery = _query(Fixtures.ground_with_wall_shapes([wall_a, wall_b]))
	return [query, _body(Vector3(RADIUS - depth_a, 0, RADIUS - depth_b))]


func test_inner_corner_clears_in_two_push_out_sweeps() -> void:
	# Arrange: 0.10 m into wall A and 0.06 m into wall B (rest reports only the deepest, so one sweep each).
	var pair: Array = _corner(CORNER_DEPTH_A, CORNER_DEPTH_B)
	var query: CollisionQuery = pair[0]
	var body: KartBody = pair[1]
	# Act
	body.step(_rest_row(), query, T)
	# Assert: exactly 2 push-outs, each depth + skin, and the sphere is clear of both walls.
	assert_int(body.get_depenetrated_count()).is_equal(2)
	assert_float(body.get_position().x).is_equal_approx(RADIUS + WALL_SKIN, POS_TOL)
	assert_float(body.get_position().z).is_equal_approx(RADIUS + WALL_SKIN, POS_TOL)
	assert_int(body.get_push_budget_stops()).is_equal(0)
	# A second tick finds nothing to push.
	body.clear_events()
	body.step(_rest_row(), query, T)
	assert_int(body.get_depenetrated_count()).is_equal(2)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_equal(0)


func test_two_push_outs_in_one_tick_share_one_budget() -> void:
	# Arrange: 0.2 m into both corner walls. Each push alone (0.2 + skin = 0.22) fits the 0.25 budget; both together do not.
	var pair: Array = _corner(0.2, 0.2)
	var query: CollisionQuery = pair[0]
	var body: KartBody = pair[1]
	var start: Vector3 = body.get_position()
	# Act
	body.step(_rest_row(), query, T)
	# Assert: the first push takes 0.22, the second only the 0.03 left, then the budget stop ends the tick.
	var moved: Vector3 = body.get_position() - start
	assert_float(absf(moved.x) + absf(moved.z)).is_equal_approx(MAX_PUSH, POS_TOL)
	assert_int(body.get_depenetrated_count()).is_equal(2)
	assert_int(body.get_push_budget_stops()).is_equal(1)


func test_deep_inner_corner_never_moves_more_than_the_cap_per_tick() -> void:
	# Arrange: 0.3 m into both walls: the per-tick budget spreads the push over several ticks.
	var pair: Array = _corner(DEPTH, DEPTH)
	var query: CollisionQuery = pair[0]
	var body: KartBody = pair[1]
	# Act
	var moves: PackedFloat64Array = _rest_ticks(body, query, 8)
	# Assert: each tick moves at most the cap (the two axes are pushed in sequence from one budget), then both walls are clear.
	for i in moves.size():
		assert_float(moves[i]).override_failure_message("tick %d" % (i + 1)).is_less_equal(MAX_PUSH + POS_TOL)
	assert_float(body.get_position().x).is_greater_equal(RADIUS - POS_TOL)
	assert_float(body.get_position().z).is_greater_equal(RADIUS - POS_TOL)
	assert_int(body.get_push_budget_stops()).is_greater(0)


## Depths just either side of wall_skin (0.02): at 0.019 the contact is resting (no push, no event), at 0.021 it is a push-out
## of depth + skin (0.041 m) that leaves the sphere skin clear.
func test_depth_just_below_the_skin_is_resting_and_just_above_is_pushed_out() -> void:
	# Arrange
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var resting: KartBody = _body(Vector3(RADIUS - 0.019, 0, 0))
	var pushed: KartBody = _body(Vector3(RADIUS - 0.021, 0, 0))
	# Act
	resting.step(_rest_row(), query, T)
	pushed.step(_rest_row(), query, T)
	# Assert
	assert_float(resting.get_position().x).is_equal_approx(RADIUS - 0.019, POS_TOL)
	assert_int(resting.get_depenetrated_count()).is_equal(0)
	assert_float(pushed.get_position().x).is_equal_approx(RADIUS + WALL_SKIN, POS_TOL)
	assert_int(pushed.get_depenetrated_count()).is_equal(1)


## A wall plane through (0, 0, z) whose unit normal is (h, sqrt(1 - h^2), 0): its horizontal part |n_h| is [param h].
func _leaning_wall_query(h: float) -> CollisionQuery:
	var v: float = sqrt(1.0 - h * h)
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(0, 0, -50), Vector3(0, 0, 50), Vector3(-v / h * 4.0, 4.0, 0), Vector3(h, v, 0))
	return _query(Fixtures.ground_with_wall_shapes([faces]))


## The kart x at which the sphere centre (height 1.0) is 0.3 m inside that plane.
func _leaning_start_x(h: float) -> float:
	return (RADIUS - DEPTH - sqrt(1.0 - h * h)) / h


func test_face_with_horizontal_normal_0_25_is_a_wall_top_guard() -> void:
	# Arrange: |n_h| = 0.25 is below WALL_NORMAL_MIN (0.3).
	var query: CollisionQuery = _leaning_wall_query(0.25)
	var body: KartBody = _body(Vector3(_leaning_start_x(0.25), 0, 0))
	var start_x: float = body.get_position().x
	# Act
	body.step(_rest_row(), query, T)
	# Assert: guard, no push.
	assert_int(body.get_depen_guard_count()).is_equal(1)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_not_equal(0)
	assert_float(body.get_position().x).is_equal_approx(start_x, POS_TOL)


func test_face_with_horizontal_normal_0_35_is_pushed_out() -> void:
	# Arrange: |n_h| = 0.35 is above WALL_NORMAL_MIN.
	var query: CollisionQuery = _leaning_wall_query(0.35)
	var body: KartBody = _body(Vector3(_leaning_start_x(0.35), 0, 0))
	var start_x: float = body.get_position().x
	# Act
	body.step(_rest_row(), query, T)
	# Assert: a push-out (not the guard), capped at the per-tick budget along +X.
	assert_int(body.get_depenetrated_count()).is_equal(1)
	assert_int(body.get_depen_guard_count()).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_equal(0)
	assert_float(body.get_position().x - start_x).is_equal_approx(MAX_PUSH, POS_TOL)


# --- AC-8: wall-top guard ---------------------------------------------------------------------------------------------

## Flat ground plus an up-facing wall-layer quad at y = 0.5 under the kart (centre height 1.0: depth 0.5, n_h = 0).
func _wall_top() -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var h: float = Fixtures.WALL_HALF_LENGTH
	var y: float = 0.5
	faces.append_array([Vector3(-h, y, -h), Vector3(h, y, -h), Vector3(-h, y, h)])
	faces.append_array([Vector3(h, y, -h), Vector3(h, y, h), Vector3(-h, y, h)])
	return Fixtures.ground_with_wall_shapes([faces])


func test_wall_top_guard_sets_the_event_and_changes_nothing_else() -> void:
	# Arrange: the same drive on plain ground is the control.
	var row: PackedFloat64Array = Fixtures.intent(10.0, _grip())
	var control: KartBody = _body(Vector3.ZERO)
	var control_query: CollisionQuery = _query(Fixtures.flat_ground())
	var body: KartBody = _body(Vector3.ZERO)
	var query: CollisionQuery = _query(_wall_top())
	for i in 10:
		# Act
		control.step(row, control_query, T)
		body.step(row, query, T)
		# Assert: no wall response and no push: the same position, velocity and speed as the control.
		assert_vector(body.get_position()).is_equal_approx(control.get_position(), Vector3(1e-6, 1e-6, 1e-6))
		assert_vector(body.get_velocity()).is_equal_approx(control.get_velocity(), Vector3(1e-6, 1e-6, 1e-6))
		assert_float(body.get_speed()).is_equal(control.get_speed())
		assert_bool(body.get_position().is_finite()).is_true()
		assert_bool(body.has_wall_contact()).is_false()
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_not_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_not_equal(0)
	assert_int(body.get_depen_guard_count()).is_equal(10)
	assert_int(body.get_depenetrated_count()).is_equal(10)
	assert_int(control.get_depenetrated_count()).is_equal(0)


func test_wall_top_guard_at_rest_has_no_horizontal_push() -> void:
	# Arrange / Act
	var query: CollisionQuery = _query(_wall_top())
	var body: KartBody = _body(Vector3(3, 0, -2))
	body.step(_rest_row(), query, T)
	# Assert: a push-out here would divide by n . n_h = 0, which gives +inf (capped at the push budget) along the zero vector n_h: no
	# NaN, but the guard must not reach it. The position is finite, did not move sideways, and no budget stop was counted.
	assert_bool(body.get_position().is_finite()).is_true()
	assert_int(body.get_push_budget_stops()).is_equal(0)
	assert_float(body.get_position().x).is_equal_approx(3.0, POS_TOL)
	assert_float(body.get_position().z).is_equal_approx(-2.0, POS_TOL)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_not_equal(0)


func test_sphere_centre_within_the_contact_epsilon_of_the_face_is_a_guard_event_with_no_push() -> void:
	# Arrange: the centre (height 1) is 5e-5 m in front of the plane of the wall x = 0, inside its extent: the contact point is within
	# CONTACT_POINT_EPSILON (1e-4) of the centre, so there is no usable push direction although the face normal is usable
	# (n_h = +X, depth about the radius). (Exactly on the plane the query reports an unusable normal, which would hide this branch.)
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(CENTRE_ON_FACE_X, 0, 0))
	# Act
	body.step(_rest_row(), query, T)
	# Assert: the guard bit and count are set, nothing moved horizontally, and the face counts as a depenetration without a budget stop.
	assert_int(body.get_depen_guard_count()).is_equal(1)
	assert_int(body.get_depenetrated_count()).is_equal(1)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_not_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_not_equal(0)
	assert_float(body.get_position().x).is_equal_approx(CENTRE_ON_FACE_X, 1e-6)
	assert_float(body.get_position().z).is_equal_approx(0.0, POS_TOL)
	assert_int(body.get_push_budget_stops()).is_equal(0)


# --- resting contact, sliding, determinism ----------------------------------------------------------------------------

func test_flush_resting_contact_has_no_push_out_and_no_event() -> void:
	# Arrange: 0.01 m deep (below wall_skin 0.02), driving into the wall.
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - 0.01, 0, 0), Vector3.LEFT)
	# Story 014: a bounce-0 wall, so the wall response's rebound (which pushes a kart off the wall) does not move the kart and the
	# position shows the resting rule alone (no push-out).
	body.set_wall_attrs(PackedFloat64Array([Fixtures.WALL_ATTR_ID, 1.0, 0.0]))
	var row: PackedFloat64Array = Fixtures.intent(12.0, _grip())
	for i in 30:
		# Act
		body.step(row, query, T)
		# Assert
		assert_float(body.get_position().x).is_equal_approx(RADIUS - 0.01, POS_TOL)
	assert_int(body.get_depenetrated_count()).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_equal(0)
	assert_bool(body.has_wall_contact()).is_true()
	assert_float(body.get_velocity().x).is_greater_equal(-1e-4)


## Story 014 revision companion of the test above: the same flush contact on the default bounce-1 wall (the frozen rebound).
const FLUSH_DEPTH: float = 0.01
const FLUSH_SPEED: float = 12.0
const FLUSH_TICKS: int = 30


func test_flush_resting_contact_on_a_bounce_1_wall_has_no_push_out_and_never_goes_deeper() -> void:
	# Arrange: no wall table, so the wall is the identity (bounce 1).
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - FLUSH_DEPTH, 0, 0), Vector3.LEFT)
	var row: PackedFloat64Array = Fixtures.intent(FLUSH_SPEED, _grip())
	for i in FLUSH_TICKS:
		# Act
		body.step(row, query, T)
		# Assert: never deeper than the start, no push-out event.
		assert_float(body.get_position().x).override_failure_message("tick %d" % i).is_greater_equal(RADIUS - FLUSH_DEPTH - POS_TOL)
		assert_int(body.get_events() & KartBody.EV_DEPENETRATED).override_failure_message("tick %d" % i).is_equal(0)
	assert_int(body.get_depenetrated_count()).is_equal(0)


func test_resting_contact_moving_away_takes_the_full_motion() -> void:
	# Arrange
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - 0.01, 0, 0), Vector3.RIGHT)
	# Act
	body.step(Fixtures.intent(12.0, _grip()), query, T)
	# Assert
	assert_float(body.get_position().x).is_greater(RADIUS)
	assert_int(body.get_depenetrated_count()).is_equal(0)


func test_driving_at_45_degrees_slides_along_the_wall_without_entering_it() -> void:
	# Arrange: heading 45 degrees off the wall, the start 4 m from it.
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(4, 0, 0), Vector3(-1, 0, -1))
	var row: PackedFloat64Array = Fixtures.intent(12.0, _grip())
	var most: int = 0
	for i in SLIDE_TICKS:
		# Act
		body.step(row, query, T)
		most = maxi(most, body.get_wall_sweeps())
		# Assert: never inside the wall beyond the skin.
		assert_float(body.get_position().x).override_failure_message("tick %d x %f" % [i + 1, body.get_position().x]).is_greater_equal(RADIUS - 0.005)
	# The kart slid along -Z for most of the run.
	assert_float(body.get_position().z).is_less(-10.0)
	assert_int(most).is_less_equal(3)
	assert_int(body.get_depenetrated_count()).is_equal(0)
	assert_bool(body.is_grounded()).is_true()


func test_motion_of_zero_length_with_a_wall_nearby_is_stable() -> void:
	# Arrange: a kart at rest 0.5 m clear of the wall (zero-length motion: no division by the motion length).
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS + 0.5, 0, 0))
	# Act
	_rest_ticks(body, query, 3)
	# Assert
	assert_bool(body.get_position().is_finite()).is_true()
	assert_float(body.get_position().x).is_equal_approx(RADIUS + 0.5, POS_TOL)
	assert_int(body.get_wall_sweeps()).is_equal(1)
	assert_bool(body.has_wall_contact()).is_false()


func test_collision_calls_equal_ground_rays_plus_wall_sweeps() -> void:
	# Arrange: the cart's probe count, a wedge drive (several sweeps per tick) and a free tick.
	var rays: int = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).ground_probe_points.size()
	var query: CollisionQuery = _query(_wedge())
	var body: KartBody = _body(Vector3(0, 0, WEDGE_START_DISTANCE))
	var row: PackedFloat64Array = Fixtures.intent(WEDGE_SPEED, _grip())
	var multi_sweep_ticks: int = 0
	for i in 40:
		# Act
		body.step(row, query, T)
		# Assert: every CollisionQuery call of the step is stamped: rays plus sweeps.
		assert_int(body.get_collision_calls()).override_failure_message("tick %d" % (i + 1)).is_equal(rays + body.get_wall_sweeps())
		multi_sweep_ticks += 1 if body.get_wall_sweeps() > 1 else 0
	assert_int(multi_sweep_ticks).is_greater(0)


# --- owner decisions of 2026-11-24 (GDD 3.1.6): resting before the guard, one shared push-out budget -------------------------

## A wall-layer up-facing quad at height [param y] (n_h = 0). The sphere centre is 1.0 above the ground, so the depth is y.
func _wall_top_at(y: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var h: float = Fixtures.WALL_HALF_LENGTH
	faces.append_array([Vector3(-h, y, -h), Vector3(h, y, -h), Vector3(-h, y, h)])
	faces.append_array([Vector3(h, y, -h), Vector3(h, y, h), Vector3(-h, y, h)])
	return Fixtures.ground_with_wall_shapes([faces])


func test_flush_wall_top_is_resting_not_a_guard_event() -> void:
	# Arrange: depth 0.01 (<= wall_skin) on a face with n_h = 0: the owner's order checks resting first. Drive 10 m/s; a control
	# on plain ground must match.
	var row: PackedFloat64Array = Fixtures.intent(10.0, _grip())
	var control: KartBody = _body(Vector3.ZERO)
	var control_query: CollisionQuery = _query(Fixtures.flat_ground())
	var body: KartBody = _body(Vector3.ZERO)
	var query: CollisionQuery = _query(_wall_top_at(0.01))
	for i in 10:
		# Act
		control.step(row, control_query, T)
		body.step(row, query, T)
		# Assert
		assert_vector(body.get_position()).is_equal_approx(control.get_position(), Vector3(1e-6, 1e-6, 1e-6))
	assert_int(body.get_depen_guard_count()).is_equal(0)
	assert_int(body.get_depenetrated_count()).is_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_equal(0)


func test_wall_top_just_deeper_than_the_skin_is_a_guard_event() -> void:
	# Arrange: depth 0.021 (> wall_skin 0.02) on the same kind of face.
	var query: CollisionQuery = _query(_wall_top_at(0.021))
	var body: KartBody = _body(Vector3.ZERO)
	# Act
	body.step(_rest_row(), query, T)
	# Assert
	assert_int(body.get_depen_guard_count()).is_equal(1)
	assert_int(body.get_events() & KartBody.EV_DEPEN_GUARD).is_not_equal(0)


func test_push_needing_just_under_the_budget_is_not_a_budget_stop() -> void:
	# Arrange: wanted = depth + skin; 0.229 + 0.02 = 0.249 < 0.25 (no stop), 0.231 + 0.02 = 0.251 > 0.25 (stop).
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var under: KartBody = _body(Vector3(RADIUS - 0.229, 0, 0))
	var over: KartBody = _body(Vector3(RADIUS - 0.231, 0, 0))
	# Act
	under.step(_rest_row(), query, T)
	over.step(_rest_row(), query, T)
	# Assert
	assert_int(under.get_push_budget_stops()).is_equal(0)
	assert_float(under.get_position().x).is_equal_approx(RADIUS + WALL_SKIN, POS_TOL)
	assert_int(over.get_push_budget_stops()).is_equal(1)
	assert_float(over.get_position().x).is_equal_approx(RADIUS - 0.231 + MAX_PUSH, POS_TOL)


func test_budget_stop_drops_the_rest_of_the_ticks_motion() -> void:
	# Arrange: 0.3 inside the wall, driving along it (+Z, tangent): the push needs more than the budget.
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - DEPTH, 0, 0), Vector3.BACK)
	var row: PackedFloat64Array = Fixtures.intent(12.0, _grip())
	# Act: tick 1 is a budget stop.
	body.step(row, query, T)
	# Assert: the kart was pushed out by the cap and its tangent motion of that tick was dropped.
	assert_int(body.get_push_budget_stops()).is_equal(1)
	assert_float(body.get_position().z).is_equal_approx(0.0, POS_TOL)
	assert_float(body.get_position().x).is_equal_approx(RADIUS - DEPTH + MAX_PUSH, POS_TOL)
	# Tick 2 finishes the push (0.05 + skin) and then moves along the wall.
	body.step(row, query, T)
	assert_int(body.get_push_budget_stops()).is_equal(1)
	assert_float(body.get_position().z).is_greater(0.0)


# --- item 5: resting on wall A, driving into wall B ---------------------------------------------------------------------------

func test_resting_on_wall_a_while_driving_into_wall_b_stops_at_wall_b() -> void:
	# Arrange: the inner corner (A in x = 0, B in z = 0); the kart is flush on A (0.01 deep, resting) and drives toward B at 26 m/s.
	# The cast is blind from an overlapped start (ADR-0002 probe F), so a resting contact moves the sweep start clear of its wall and
	# sweeps again: B is found as a blocking hit instead of being entered by a whole tick of motion (up to 0.43 m).
	var speed: float = 26.0
	var wall_a: PackedVector3Array = PackedVector3Array()
	var wall_b: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(wall_a, Vector3.ZERO, Vector3(0, 0, 50), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	Fixtures.append_wall(wall_b, Vector3.ZERO, Vector3(50, 0, 0), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.BACK)
	var query: CollisionQuery = _query(Fixtures.ground_with_wall_shapes([wall_a, wall_b]))
	var body: KartBody = _body(Vector3(RADIUS - 0.01, 0, 8), Vector3(0, 0, -1))
	var row: PackedFloat64Array = Fixtures.intent(speed, _grip())
	for i in 120:
		# Act
		body.step(row, query, T)
		# Assert: never deeper into B than the skin, and the loop stays within its cap.
		assert_float(RADIUS - body.get_position().z).override_failure_message("tick %d z %f" % [i + 1, body.get_position().z]).is_less_equal(WALL_SKIN + POS_TOL)
		assert_int(body.get_wall_sweeps()).is_less_equal(3)
	# The kart ended up against the corner, not inside either wall.
	assert_float(body.get_position().z).is_greater_equal(RADIUS - WALL_SKIN - POS_TOL)
	assert_float(body.get_position().x).is_greater_equal(RADIUS - 0.01 - POS_TOL)
	assert_int(body.get_depenetrated_count()).is_equal(0)


## Signed depth (m) of the sphere inside each wall of the acute wedge (positive is inside): x is wall A, y is wall B. Wall A runs along
## (sin a, cos a) and faces (-cos a, sin a); wall B is its mirror in x.
func _wedge_depths(pos: Vector3) -> Vector2:
	var a: float = deg_to_rad(WEDGE_HALF_ANGLE)
	return Vector2(RADIUS - (-pos.x * cos(a) + pos.z * sin(a)), RADIUS - (pos.x * cos(a) + pos.z * sin(a)))


## The position in the wedge that is [param depth_a] inside wall A and [param gap_b] clear of wall B.
func _wedge_pose(depth_a: float, gap_b: float) -> Vector3:
	var a: float = deg_to_rad(WEDGE_HALF_ANGLE)
	var dist_a: float = RADIUS - depth_a
	var dist_b: float = RADIUS + gap_b
	return Vector3((dist_b - dist_a) / (2.0 * cos(a)), 0.0, (dist_a + dist_b) / (2.0 * sin(a)))


func test_resting_on_wall_a_then_pushed_out_of_wall_b_never_ends_inside_a_wall_by_more_than_the_skin() -> void:
	# Arrange: in the acute wedge the kart rests 0.01 m inside wall A (depth below wall_skin) and is 0.005 m clear of wall B, driving
	# toward the apex. The resting contact moves the sweep start 2 skins clear of A, which puts that start inside B: B is pushed out of,
	# and the push-out must also drop the nudge, or the sweep after it starts (and stops) up to 5 cm from the real sphere.
	var query: CollisionQuery = _query(_wedge())
	var body: KartBody = _body(_wedge_pose(0.01, 0.005))
	var row: PackedFloat64Array = Fixtures.intent(12.0, _grip())
	# Act
	body.step(row, query, T)
	# Assert: a push-out happened, and the sphere ends no deeper than the skin in either wall (a kept nudge left it 5.5 cm inside A).
	var depths: Vector2 = _wedge_depths(body.get_position())
	assert_int(body.get_depenetrated_count()).is_greater(0)
	assert_float(depths.x).override_failure_message("depth in A %f" % depths.x).is_less_equal(WALL_SKIN + POS_TOL)
	assert_float(depths.y).override_failure_message("depth in B %f" % depths.y).is_less_equal(WALL_SKIN + POS_TOL)
	assert_int(body.get_wall_sweeps()).is_less_equal(3)
	# The next tick has nothing to push out of.
	body.clear_events()
	body.step(row, query, T)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_equal(0)


# --- item 7: faces with |n_h| < 0.3 that a sweep touches or blocks -----------------------------------------------------------

## A wall-layer plane h * (x - shift) + v * y = 0 with unit normal (h, v, 0), v = sqrt(1 - h^2): a floor-like face when h is small.
## It spans y from -5 to 4 so the contact is mid-face.
func _steep_face_query(h: float, shift: float) -> CollisionQuery:
	var v: float = sqrt(1.0 - h * h)
	var bottom_x: float = shift + v * 5.0 / h
	var top_x: float = shift - v * 4.0 / h
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(bottom_x, -5.0, -50), Vector3(bottom_x, -5.0, 50), Vector3(top_x - bottom_x, 9.0, 0), Vector3(h, v, 0))
	return _query(Fixtures.ground_with_wall_shapes([faces]))


func test_blocked_on_a_floor_like_face_is_counted_and_stops_the_kart() -> void:
	# Arrange: |n_h| = 0.2; the sphere centre (height 1) meets the plane at x = (1 - v) / h.
	var h: float = 0.2
	var contact_x: float = (1.0 - sqrt(1.0 - h * h)) / h
	var query: CollisionQuery = _steep_face_query(h, 0.0)
	var body: KartBody = _body(Vector3(6, 0, 0), Vector3.LEFT)
	var row: PackedFloat64Array = Fixtures.intent(30.0, _grip())
	var flagged: bool = false
	for i in 120:
		# Act
		body.step(row, query, T)
		flagged = flagged or (body.get_events() & KartBody.EV_WALL_FACE_UNUSABLE) != 0
		# Assert: never past the face.
		assert_bool(body.get_position().is_finite()).is_true()
		assert_float(body.get_position().x).override_failure_message("tick %d" % (i + 1)).is_greater_equal(contact_x - 0.05)
	assert_bool(flagged).is_true()
	assert_int(body.get_unusable_face_count()).is_greater(0)
	assert_int(body.get_depen_guard_count()).is_equal(0)


func test_touch_on_a_floor_like_face_is_counted_and_moves_the_full_motion() -> void:
	# Arrange: measure one free tick heading -X, then shift the plane so the sphere ends exactly flush on it.
	var h: float = 0.2
	var v: float = sqrt(1.0 - h * h)
	var start: Vector3 = Vector3(20, 0, 0)
	var row: PackedFloat64Array = Fixtures.intent(30.0, _grip())
	var free: KartBody = _body(start, Vector3.LEFT)
	free.step(row, _query(Fixtures.flat_ground()), T)
	var end_x: float = free.get_position().x
	var query: CollisionQuery = _steep_face_query(h, end_x - (1.0 - v) / h + TOUCH_MARGIN)
	var body: KartBody = _body(start, Vector3.LEFT)
	# Act
	body.step(row, query, T)
	# Assert
	assert_float(body.get_position().x).is_equal_approx(end_x, POS_TOL)
	assert_int(body.get_wall_sweeps()).is_equal(1)
	assert_int(body.get_unusable_face_count()).is_equal(1)
	assert_int(body.get_events() & KartBody.EV_WALL_FACE_UNUSABLE).is_not_equal(0)
	assert_bool(body.has_wall_contact()).is_false()


func test_usable_walls_never_set_the_unusable_face_event() -> void:
	# Arrange / Act: the 45 degree slide run of the AC tests.
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(4, 0, 0), Vector3(-1, 0, -1))
	for i in 60:
		body.step(Fixtures.intent(12.0, _grip()), query, T)
	# Assert
	assert_int(body.get_unusable_face_count()).is_equal(0)


# --- movers ----------------------------------------------------------------------------------------------------------------

const MOVER_WALL_ATTR: int = 17
## Shift (m) of the floor-like face toward the kart so the sphere ends in contact at `to` (measured: 1e-5 to 1e-4 gives a touch; 0 or
## less float-rounds to a clear cast).
const TOUCH_MARGIN: float = 3e-5


## Flat ground plus [param mover] (solid, wall attribute MOVER_WALL_ATTR).
func _ground_with_mover(mover: MoverDef) -> TrackCollisionData:
	mover.wall_attr_id = MOVER_WALL_ATTR
	var data: TrackCollisionData = Fixtures.flat_ground()
	data.movers = [mover]
	return data


func test_mover_overlap_is_pushed_out_with_the_mover_cause() -> void:
	# Arrange: a still box covering x in [-4, 0] (face +X at x = 0); the kart is 0.3 inside it.
	var box: MoverDef = CollisionFixtures.still_box(1, Vector3(-2, 2, 0), Vector3(2, 2, 50))
	var query: CollisionQuery = _query(_ground_with_mover(box))
	var body: KartBody = _body(Vector3(RADIUS - DEPTH, 0, 0))
	# Act
	body.step(_rest_row(), query, T)
	# Assert: pushed by the cap, with the mover cause bit (and bit 8), and the mover's attribute recorded.
	assert_float(body.get_position().x).is_equal_approx(RADIUS - DEPTH + MAX_PUSH, POS_TOL)
	assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).is_not_equal(0)
	assert_int(body.get_events() & KartBody.EV_DEPENETRATED).is_not_equal(0)
	assert_int(body.get_wall_contact_attr()).is_equal(MOVER_WALL_ATTR)


func test_static_wall_push_out_has_no_mover_cause() -> void:
	# Arrange / Act
	var query: CollisionQuery = _query(Fixtures.ground_with_x_wall())
	var body: KartBody = _body(Vector3(RADIUS - DEPTH, 0, 0))
	body.step(_rest_row(), query, T)
	# Assert
	assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).is_equal(0)


func test_mover_moving_into_a_kart_at_rest_does_not_become_kart_velocity() -> void:
	# Arrange: a box sliding +X at 5 m/s (at T = 0 its face is at x = 0) with the kart 0.3 inside it. The shove belongs to knock
	# (story 021 AC-17), never to the kart's own velocity (GDD 3.1.6 item 3).
	var box: MoverDef = CollisionFixtures.slide_box(1, Vector3(-2, 2, 0), Vector3(2, 2, 50))
	var query: CollisionQuery = _query(_ground_with_mover(box))
	var body: KartBody = _body(Vector3(RADIUS - DEPTH, 0, 0))
	# Act
	body.step(_rest_row(), query, T)
	# Assert
	assert_int(body.get_events() & KartBody.EV_DEPEN_MOVER).is_not_equal(0)
	assert_float(body.get_velocity().x).is_less_equal(1e-5)
	assert_float(body.get_wall_first_into()).is_greater(1.0)


func test_kart_driving_into_a_still_mover_loses_its_into_wall_velocity() -> void:
	# Arrange: the kart drives -X into a still box face at x = 4 (face facing -X is not needed: the box face at x = 0 faces +X).
	var box: MoverDef = CollisionFixtures.still_box(1, Vector3(-2, 2, 0), Vector3(2, 2, 50))
	var query: CollisionQuery = _query(_ground_with_mover(box))
	var body: KartBody = _body(Vector3(6, 0, 0), Vector3.LEFT)
	var row: PackedFloat64Array = Fixtures.intent(20.0, _grip())
	# Act
	for i in 120:
		body.step(row, query, T)
	# Assert: stopped against the mover's face, never inside it.
	assert_float(body.get_position().x).is_greater_equal(RADIUS - 0.05)
	assert_float(body.get_velocity().x).is_greater_equal(-1e-4)


# --- determinism across place() ---------------------------------------------------------------------------------------------

func test_a_body_reused_after_place_repeats_its_run_bit_for_bit() -> void:
	# Arrange
	var query: CollisionQuery = _query(_wedge())
	var body: KartBody = _body(Vector3(0, 0, WEDGE_START_DISTANCE))
	var row: PackedFloat64Array = Fixtures.intent(WEDGE_SPEED, _grip())
	var first: PackedVector3Array = PackedVector3Array()
	for i in 120:
		body.step(row, query, T)
		first.append(body.get_position())
	# Act: put the same body back and run again.
	body.place(Vector3(0, 0, WEDGE_START_DISTANCE), Fixtures.pose_basis(Vector3.UP, Vector3(0, 0, -1)))
	var second: PackedVector3Array = PackedVector3Array()
	for i in 120:
		body.step(row, query, T)
		second.append(body.get_position())
	# Assert
	for i in first.size():
		assert_bool(first[i] == second[i]).override_failure_message("tick %d" % i).is_true()


func test_run_is_deterministic() -> void:
	# Act: the wedge run twice.
	var first: Dictionary = _drive_wedge(DETERMINISM_TICKS)
	var second: Dictionary = _drive_wedge(DETERMINISM_TICKS)
	var a: PackedVector3Array = first["trace"]
	var b: PackedVector3Array = second["trace"]
	# Assert: bit for bit.
	for i in a.size():
		assert_bool(a[i] == b[i]).override_failure_message("tick %d" % i).is_true()
	var body_a: KartBody = first["body"]
	var body_b: KartBody = second["body"]
	assert_bool(body_a.get_velocity() == body_b.get_velocity()).is_true()
	assert_int(body_a.get_wall_cap_hits()).is_equal(body_b.get_wall_cap_hits())
	assert_int(body_a.get_depenetrated_count()).is_equal(body_b.get_depenetrated_count())


func test_wall_accessors_return_neutral_values_on_an_unbuilt_body() -> void:
	# Arrange
	var body: KartBody = KartBody.new()
	# Act / Assert: each accessor refuses (logging the error) and returns its neutral value.
	assert_int(body.get_wall_sweeps()).is_equal(0)
	assert_int(body.get_wall_cap_hits()).is_equal(0)
	assert_int(body.get_push_budget_stops()).is_equal(0)
	assert_int(body.get_depenetrated_count()).is_equal(0)
	assert_int(body.get_depen_guard_count()).is_equal(0)
	assert_bool(body.has_wall_contact()).is_false()
	assert_vector(body.get_wall_contact_normal()).is_equal(Vector3.ZERO)
	assert_float(body.get_wall_first_into()).is_equal(0.0)

