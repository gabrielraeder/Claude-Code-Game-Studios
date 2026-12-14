extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 070 AC3: ADR-0003 v7 section 5 "Retry on a miss". When a ground probe's single ray gives no usable
## hit, KartBody::cast_rays casts four more from origins offset by KartPhysicsConfig.ground_ray_retry_offset_m along the
## body's +right, -right, +forward, -forward axes (that order, same direction, length and pose time), keeps the highest hit
## along up, and a tie goes to the first in that order.
##
## The welded-edge fixture is 13 ground triangles of the test_track package (its triangles 700 and 1431 share the edge
## x = 0, z 22.5 to 28.33; the other 11 are the smallest set found, by removing triangles while the miss stayed, under
## which Jolt's single ray still misses there: 700 and 1431 alone do not reproduce it). The vertices are the package's
## float32 values, written out in code: no file I/O. The gap fixtures are a 0.4 mm gap between two quads, the plain
## geometry the rule's order and pick can be read on; the surface fixtures put SURFACE_NONE (-1) faces in or beside such a
## gap (their query is built from the packed data directly, as the id check refuses -1). The ray record is the debug-DLL seam
## RaceSim.debug_probe_rays: every case skips itself on a DLL without it.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## The known single-ray miss of the story 070 drive (test_track, war_bike alone, tick 1776, slot 0, probe 0).
const KNOWN_MISS_ORIGIN: Vector3 = Vector3(-0.0000089, 0.5000001, 22.6078949)
## The kart's ray length on the shipped vehicles: probe_lift 0.5 + air_takeoff_gap 0.45 + ride_snap_margin 0.3 (m).
const RAY_LENGTH: float = 1.25
## war_bike's placed position on the welded edge: x 10 um left of the edge, inside the miss band the story 070 diagnosis
## measured (about -21 to -1 um), and z where both probes (local z -0.7 and +0.75) lie over triangles 700 and 1431.
const EDGE_POSITION: Vector3 = Vector3(-0.00001, 0.0, 25.4)
## Ticks war_bike stands on the welded edge (half a second).
const EDGE_TICKS: int = 30
## The shipped retry offset (m), ADR-0003 section 10 (assets/data/core/kart_physics.tres).
const RETRY_OFFSET: float = 0.001
## Half the gap (m) between the two quads of a gap fixture: 0.2 mm, so the 1 mm retries land on either side.
const HALF_GAP: float = 0.0002
## Half-size (m) of a gap fixture quad.
const GAP_HALF_SIZE: float = 50.0
## The height (m) of the raised side of a gap fixture.
const RAISED: float = 0.02
## war_bike's position for the cross-heading gap: its probe 0 (local z -0.7) lands on the gap at z = 0.
const CROSS_GAP_POSITION: Vector3 = Vector3(0.0, 0.0, 0.7)
## war_bike turned to head +X (body +right = +Z, +forward = +X): its probe 0 (local z -0.7) lands on the gap of
## gap_ground(true, ...) at x = 0 and probe 1 (local z +0.75) on the x < 0 side.
const TURNED_GAP_POSITION: Vector3 = Vector3(-0.7, 0.0, 0.0)
## Tolerance (m) on a retried hit point's offset coordinate (float32 at 1 mm and at the fixture heights).
const POINT_TOL: float = 0.00001
const SKIP_REASON: String = "this DLL binds no RaceSim.debug_probe_rays (the release DLL)"

var _sims: Array[RaceSim] = []
var _queries: Array[CollisionQuery] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()
	for query: CollisionQuery in _queries:
		query.dispose()
	_queries.clear()


static func _absent() -> bool:
	return not ClassDB.class_has_method(&"RaceSim", &"debug_probe_rays")


## Triangles 448, 700, 706, 707, 711, 713, 714, 716, 717, 718, 719, 720 and 1431 of the test_track package's ground
## faces, in that order, with their float32 vertices (every y is 0).
static func welded_edge_faces() -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(102.9581146240, 0.0, -124.9239196777), Vector3(103.7500000000, 0.0, -128.3333282471), Vector3(107.5000000000, 0.0, -127.5000000000),
		Vector3(3.5000004768, 0.0, 25.9023895264), Vector3(0.0, 0.0, 28.3333358765), Vector3(0.0, 0.0, 22.4999961853),
		Vector3(7.0000014305, 0.0, 39.7679977417), Vector3(3.5000004768, 0.0, 42.8006668091), Vector3(3.5000004768, 0.0, 37.1679077148),
		Vector3(7.0000014305, 0.0, 45.2001876831), Vector3(3.5000004768, 0.0, 42.8006668091), Vector3(7.0000014305, 0.0, 39.7679977417),
		Vector3(7.0000014305, 0.0, 50.6323699951), Vector3(3.5000004768, 0.0, 48.4334259033), Vector3(7.0000014305, 0.0, 45.2001876831),
		Vector3(3.5000004768, 0.0, 48.4334259033), Vector3(0.0, 0.0, 45.8333320618), Vector3(3.5000004768, 0.0, 42.8006668091),
		Vector3(3.5000004768, 0.0, 42.8006668091), Vector3(0.0, 0.0, 45.8333320618), Vector3(0.0, 0.0, 40.0000038147),
		Vector3(3.5000004768, 0.0, 48.4334259033), Vector3(0.0, 0.0, 51.6666679382), Vector3(0.0, 0.0, 45.8333320618),
		Vector3(3.5000004768, 0.0, 54.0661849976), Vector3(0.0, 0.0, 57.5000000000), Vector3(0.0, 0.0, 51.6666679382),
		Vector3(3.5000004768, 0.0, 59.6989479065), Vector3(0.0, 0.0, 57.5000000000), Vector3(3.5000004768, 0.0, 54.0661849976),
		Vector3(0.0, 0.0, 51.6666679382), Vector3(-3.5000004768, 0.0, 48.8659973145), Vector3(0.0, 0.0, 45.8333320618),
		Vector3(3.5000004768, 0.0, 59.6989479065), Vector3(0.0, 0.0, 63.3333358765), Vector3(0.0, 0.0, 57.5000000000),
		Vector3(0.0, 0.0, 28.3333358765), Vector3(-3.5000007153, 0.0, 24.7303695679), Vector3(0.0, 0.0, 22.4999961853),
	])


## The welded-edge ground as TrackCollisionData; its load probe stands over triangle 700.
static func welded_edge_ground() -> TrackCollisionData:
	var faces: PackedVector3Array = welded_edge_faces()
	var ids: PackedInt32Array = PackedInt32Array()
	for i in faces.size() / 3:
		ids.append(Fixtures.ROAD_ID)
	var data: TrackCollisionData = Fixtures._data(faces, ids)
	data.probe_point = Vector3(1.0, Fixtures.PROBE_HEIGHT, 25.0)
	return data


## Two quads with a 0.4 mm gap between them. [param across_x] true: the gap runs along z at x = 0, the x < 0 side is
## [param low_side_height] high and the x > 0 side 0. False: the gap runs along x at z = 0, the z > 0 side is
## [param low_side_height] high and the z < 0 side 0. Its load probe stands 1 m away from the gap.
static func gap_ground(across_x: bool, low_side_height: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	if across_x:
		Fixtures._append_quad(faces, ids, -GAP_HALF_SIZE, -HALF_GAP, -GAP_HALF_SIZE, GAP_HALF_SIZE, 0.0, 0.0, low_side_height)
		Fixtures._append_quad(faces, ids, HALF_GAP, GAP_HALF_SIZE, -GAP_HALF_SIZE, GAP_HALF_SIZE, 0.0, 0.0, 0.0)
	else:
		Fixtures._append_quad(faces, ids, -GAP_HALF_SIZE, GAP_HALF_SIZE, -GAP_HALF_SIZE, -HALF_GAP, 0.0, 0.0, 0.0)
		Fixtures._append_quad(faces, ids, -GAP_HALF_SIZE, GAP_HALF_SIZE, HALF_GAP, GAP_HALF_SIZE, 0.0, 0.0, low_side_height)
	var data: TrackCollisionData = Fixtures._data(faces, ids)
	data.probe_point = Vector3(1.0, Fixtures.PROBE_HEIGHT, 1.0)
	return data


## A 0.4 mm strip of [param strip_id] faces along z at x = 0 between two flat quads of [param side_id], all at y = 0. Its
## load probe stands 1 m away from the strip.
static func strip_ground(strip_id: int, side_id: int) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	for quad: Array in [[-GAP_HALF_SIZE, -HALF_GAP, side_id], [-HALF_GAP, HALF_GAP, strip_id], [HALF_GAP, GAP_HALF_SIZE, side_id]]:
		Fixtures._append_quad(faces, ids, quad[0], quad[1], -GAP_HALF_SIZE, GAP_HALF_SIZE, 0.0, 0.0, 0.0)
		ids[ids.size() - 1] = quad[2]
		ids[ids.size() - 2] = quad[2]
	var data: TrackCollisionData = Fixtures._data(faces, ids)
	data.probe_point = Vector3(1.0, Fixtures.PROBE_HEIGHT, 1.0)
	data.probe_surface_id = side_id
	return data


## gap_ground(true, ...) with a height and a surface id per side: the x < 0 side is [param minus_height] high and carries
## [param minus_id], the x > 0 side [param plus_height] and [param plus_id]. Its load probe stands over the x < 0 side.
static func gap_ground_ids(minus_height: float, minus_id: int, plus_height: float, plus_id: int) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	Fixtures._append_quad(faces, ids, -GAP_HALF_SIZE, -HALF_GAP, -GAP_HALF_SIZE, GAP_HALF_SIZE, 0.0, 0.0, minus_height)
	ids[0] = minus_id
	ids[1] = minus_id
	Fixtures._append_quad(faces, ids, HALF_GAP, GAP_HALF_SIZE, -GAP_HALF_SIZE, GAP_HALF_SIZE, 0.0, 0.0, plus_height)
	ids[2] = plus_id
	ids[3] = plus_id
	var data: TrackCollisionData = Fixtures._data(faces, ids)
	data.probe_point = Vector3(-1.0, Fixtures.PROBE_HEIGHT, 1.0)
	data.probe_surface_id = minus_id
	return data


## The native query of [param data] built from its packed data without the id check (which refuses SURFACE_NONE faces).
func _raw_query(data: TrackCollisionData) -> CollisionQuery:
	var query: CollisionQuery = CollisionQuery.create(data.pack_native())
	assert_object(query).is_not_null()
	_queries.append(query)
	return query


func _query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH),
			WallAttrSet.load_checked(WallAttrSet.CORE_PATH), Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## One local war_bike slot on [param query], placed at [param position] heading [param heading] (default -Z: body
## +right = +X, +forward = -Z).
func _bike(query: CollisionQuery, position: Vector3, heading: Vector3 = Vector3.FORWARD) -> RaceSim:
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.BIKE_PATH)
	var setup: Dictionary = setup_for(PackedInt32Array([0]))
	setup["slot_vehicles"] = [packed["vehicle"]]
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = query
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	var b: Basis = Fixtures.pose_basis(Vector3.UP, heading)
	sim.place(0, PackedFloat32Array([position.x, position.y, position.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]))
	return sim


static func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array, remote: PackedFloat32Array) -> void:
	sim.begin_tick(tick)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(rows)
	sim.step_bodies()
	sim.set_remote(remote, 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


## The ray record of war_bike's first step at [param position] on [param data], no input.
func _first_step_rays(data: TrackCollisionData, position: Vector3) -> Dictionary:
	var sim: RaceSim = _bike(_query(data), position)
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	return sim.debug_probe_rays(0)


## The hit point the kart used for [param probe], or null on a DLL whose record has no "used" key.
static func _used(rays: Dictionary, probe: int) -> Variant:
	if not rays.has("used"):
		return null
	return (rays["used"] as PackedVector3Array)[probe]


func test_welded_edge_fixture_single_ray_misses_and_one_millimetre_right_hits() -> void:
	# Arrange
	var query: CollisionQuery = _query(welded_edge_ground())
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	# Act / Assert: the precondition of the kart cases below. CollisionQuery.cast_ground is unchanged by the fix, so this
	# holds before and after it; if it ever fails, the fixture no longer reproduces Jolt's miss.
	assert_bool(query.cast_ground(cursor, KNOWN_MISS_ORIGIN, Vector3.DOWN, RAY_LENGTH, 0.0, hit)).override_failure_message("the known origin no longer misses on the fixture").is_false()
	for z: float in [EDGE_POSITION.z - 0.7, EDGE_POSITION.z + 0.75]:
		var origin := Vector3(EDGE_POSITION.x, 0.5, z)
		assert_bool(query.cast_ground(cursor, origin, Vector3.DOWN, RAY_LENGTH, 0.0, hit)).override_failure_message("%s no longer misses" % origin).is_false()
		for side: float in [1.0, -1.0]:
			assert_bool(query.cast_ground(cursor, origin + Vector3(side * RETRY_OFFSET, 0, 0), Vector3.DOWN, RAY_LENGTH, 0.0, hit)).override_failure_message("%s +x %s mm" % [origin, side]).is_true()
			assert_float(hit.point.y).is_equal_approx(0.0, POINT_TOL)


func test_war_bike_on_the_welded_edge_keeps_both_probes_on_the_deck(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: war_bike's two x = 0 probes on the welded edge, no input. Without the retry both rays miss on the first step,
	# the kart takes off with no ground and falls through the deck (story 070 AC2, test_track tick 2038).
	var sim: RaceSim = _bike(_query(welded_edge_ground()), EDGE_POSITION)
	for tick in EDGE_TICKS:
		# Act
		_tick(sim, tick, driver_rows(1), remote_rows(0))
		# Assert
		var rays: Dictionary = sim.debug_probe_rays(0)
		var body: KartBody = sim.debug_body(0)
		if tick == 0:
			for p in 2:
				assert_int(rays["hit"][p]).override_failure_message("probe %d's first ray hit: the fixture no longer reproduces the miss at %s" % [p, rays["origins"][p]]).is_equal(0)
		assert_int(body.get_ray_hit_count()).override_failure_message("tick %d: %d of 2 probes have ground" % [tick, body.get_ray_hit_count()]).is_equal(2)
		assert_bool(body.is_grounded()).override_failure_message("tick %d: airborne" % tick).is_true()
		for p in 2:
			assert_int(rays["valid"][p]).is_equal(1)
			var used: Variant = _used(rays, p)
			assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
			if used != null:
				assert_float((used as Vector3).y).is_equal_approx(0.0, POINT_TOL)
	assert_float(sim.debug_body(0).get_position().y).override_failure_message("fell to %s" % sim.debug_body(0).get_position().y).is_greater(-0.05)


func test_a_ray_that_hits_is_not_retried(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange / Act: flat ground, every first ray hits.
	var rays: Dictionary = _first_step_rays(Fixtures.flat_ground(), Vector3.ZERO)
	# Assert
	assert_bool(rays.has("retried")).override_failure_message("the ray record has no 'retried' flags").is_true()
	if rays.has("retried"):
		for p in 2:
			assert_int(rays["hit"][p]).is_equal(1)
			assert_int(rays["retried"][p]).is_equal(0)
			assert_vector(_used(rays, p)).is_equal(rays["points"][p])


func test_retry_tie_across_the_heading_goes_to_plus_right(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: both probes over a gap along the heading, both sides level: +right and -right hit at the same height, the
	# forward retries stay in the gap.
	var rays: Dictionary = _first_step_rays(gap_ground(true, 0.0), Vector3.ZERO)
	# Assert: the tie goes to the first in order, +right (+X).
	for p in 2:
		assert_int(rays["hit"][p]).is_equal(0)
		assert_int(rays["valid"][p]).is_equal(1)
		var used: Variant = _used(rays, p)
		assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
		if used != null:
			assert_float((used as Vector3).x - (rays["origins"][p] as Vector3).x).is_equal_approx(RETRY_OFFSET, POINT_TOL)
			assert_float((used as Vector3).y).is_equal_approx(0.0, POINT_TOL)


func test_retry_keeps_the_highest_hit_minus_right_above_plus_right(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: the same gap, the -right (x < 0) side 2 cm higher than the +right side, which is cast first.
	var rays: Dictionary = _first_step_rays(gap_ground(true, RAISED), Vector3.ZERO)
	# Assert: the highest along up wins over the earlier, lower +right hit.
	for p in 2:
		assert_int(rays["valid"][p]).is_equal(1)
		var used: Variant = _used(rays, p)
		assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
		if used != null:
			assert_float((used as Vector3).x - (rays["origins"][p] as Vector3).x).is_equal_approx(-RETRY_OFFSET, POINT_TOL)
			assert_float((used as Vector3).y).is_equal_approx(RAISED, POINT_TOL)


func test_retry_along_the_heading_on_a_level_gap_across_it_uses_the_minus_z_hit(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: probe 0 over a gap across the heading, both sides level: the right retries stay in the gap, +forward (-Z)
	# and -forward (+Z) hit the two sides. Their float32 hit heights are NOT bit-equal here (story 070 round 2: this case
	# survives both the tie mutant and the forward-sign mutant), so it is not a tie: it pins that a forward retry is used
	# and that the pick is the -Z hit. The genuine tie is test_retry_tie_along_the_heading_goes_to_plus_forward.
	var rays: Dictionary = _first_step_rays(gap_ground(false, 0.0), CROSS_GAP_POSITION)
	# Assert
	assert_int(rays["hit"][0]).is_equal(0)
	assert_int(rays["valid"][0]).is_equal(1)
	var used: Variant = _used(rays, 0)
	assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
	if used != null:
		assert_float((used as Vector3).z - (rays["origins"][0] as Vector3).z).is_equal_approx(-RETRY_OFFSET, POINT_TOL)


func test_retry_keeps_the_highest_hit_minus_forward_above_plus_forward(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: the same gap across the heading, the -forward (z > 0) side 2 cm higher.
	var rays: Dictionary = _first_step_rays(gap_ground(false, RAISED), CROSS_GAP_POSITION)
	# Assert
	assert_int(rays["valid"][0]).is_equal(1)
	var used: Variant = _used(rays, 0)
	assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
	if used != null:
		assert_float((used as Vector3).z - (rays["origins"][0] as Vector3).z).is_equal_approx(RETRY_OFFSET, POINT_TOL)
		assert_float((used as Vector3).y).is_equal_approx(RAISED, POINT_TOL)


func test_retry_tie_along_the_heading_goes_to_plus_forward(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: war_bike turned to head +X on the level gap along z: probe 0 sits in the gap, its right retries (+-Z) stay
	# in it, +forward (+X) and -forward (-X) hit the two sides.
	var query: CollisionQuery = _query(gap_ground(true, 0.0))
	var sim: RaceSim = _bike(query, TURNED_GAP_POSITION, Vector3.RIGHT)
	# Act
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	var rays: Dictionary = sim.debug_probe_rays(0)
	# Assert, precondition: the two forward retries' cast_ground heights are bit-equal, so this is a genuine tie.
	var origin: Vector3 = rays["origins"][0]
	var cursor := QueryCursor.new()
	var plus := GroundHit.new()
	var minus := GroundHit.new()
	assert_bool(query.cast_ground(cursor, origin + Vector3(RETRY_OFFSET, 0, 0), Vector3.DOWN, RAY_LENGTH, 0.0, plus)).is_true()
	assert_bool(query.cast_ground(cursor, origin - Vector3(RETRY_OFFSET, 0, 0), Vector3.DOWN, RAY_LENGTH, 0.0, minus)).is_true()
	assert_bool(plus.point.y == minus.point.y).override_failure_message("not a tie: +X hit y %.9f, -X hit y %.9f" % [plus.point.y, minus.point.y]).is_true()
	# Assert: the tie goes to +forward (+X), the earlier of the two.
	assert_int(rays["hit"][0]).is_equal(0)
	assert_int(rays["valid"][0]).is_equal(1)
	var used: Variant = _used(rays, 0)
	assert_object(used).override_failure_message("the ray record has no 'used' hit points").is_not_null()
	if used != null:
		assert_float((used as Vector3).x - origin.x).is_equal_approx(RETRY_OFFSET, POINT_TOL)
		assert_float((used as Vector3).z - origin.z).is_equal_approx(0.0, POINT_TOL)


func test_a_first_ray_on_a_surface_none_face_is_retried_onto_the_road(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: both probes over a 0.4 mm SURFACE_NONE strip between two road quads, all level: the first rays hit the strip,
	# the right retries (+-X) hit the road, the forward ones the strip again.
	var sim: RaceSim = _bike(_raw_query(strip_ground(CollisionQuery.SURFACE_NONE, Fixtures.ROAD_ID)), Vector3.ZERO)
	# Act
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	var rays: Dictionary = sim.debug_probe_rays(0)
	# Assert: the first ray hit but is not usable, so it is retried, and the kart uses a road hit 1 mm to a side.
	for p in 2:
		assert_int(rays["hit"][p]).override_failure_message("probe %d's first ray missed the strip" % p).is_equal(1)
		assert_int(rays["retried"][p]).override_failure_message("probe %d's SURFACE_NONE hit was not retried" % p).is_equal(1)
		assert_int(rays["valid"][p]).is_equal(1)
		var used: Vector3 = rays["used"][p]
		assert_float(absf(used.x - (rays["origins"][p] as Vector3).x)).is_equal_approx(RETRY_OFFSET, POINT_TOL)
		assert_float(used.y).is_equal_approx(0.0, POINT_TOL)
	var body: KartBody = sim.debug_body(0)
	assert_int(body.get_ray_hit_count()).is_equal(2)
	assert_int(body.get_surface_id()).is_equal(Fixtures.ROAD_ID)


func test_a_retry_hit_on_a_surface_none_face_is_not_used(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: both probes over the 0.4 mm gap; the +right (x > 0) side is SURFACE_NONE and 2 cm higher, the -right side road
	# at y = 0. Usable, the +right hit would win by height and by order.
	var sim: RaceSim = _bike(_raw_query(gap_ground_ids(0.0, Fixtures.ROAD_ID, RAISED, CollisionQuery.SURFACE_NONE)), Vector3.ZERO)
	# Act
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	var rays: Dictionary = sim.debug_probe_rays(0)
	# Assert: the kart uses the lower -right road hit.
	for p in 2:
		assert_int(rays["hit"][p]).is_equal(0)
		assert_int(rays["valid"][p]).is_equal(1)
		var used: Vector3 = rays["used"][p]
		assert_float(used.x - (rays["origins"][p] as Vector3).x).is_equal_approx(-RETRY_OFFSET, POINT_TOL)
		assert_float(used.y).is_equal_approx(0.0, POINT_TOL)
	assert_int(sim.debug_body(0).get_surface_id()).is_equal(Fixtures.ROAD_ID)
