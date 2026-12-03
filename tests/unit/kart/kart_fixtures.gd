extends RefCounted
## Fixtures for the kart body ground tests (core-rebuild story 010). Everything is built in code: no file I/O besides the
## core vehicle data, no randomness. Preload from a test:
## [codeblock]
## const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
## var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.slope_ground(10.0))
## [/codeblock]

const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

## Half-size (m) of every fixture ground plane (long enough for the 36,000-tick test to stay on it).
const HALF_SIZE: float = 2000.0
## Surface id of every fixture face (the fixture registry's road id).
const ROAD_ID: int = 0
## Height (m) the load probe starts above the ground.
const PROBE_HEIGHT: float = 1.0
## Largest drop (m) the load probe may travel.
const PROBE_MAX_DROP: float = 5.0


## Appends a quad over x in [x0, x1], z in [z0, z1] whose height is `rise_x * x + rise_z * z + base`, as two up-facing
## Godot-front triangles.
static func _append_quad(faces: PackedVector3Array, ids: PackedInt32Array, x0: float, x1: float, z0: float, z1: float,
		rise_x: float, rise_z: float, base: float) -> void:
	var a: Vector3 = Vector3(x0, rise_x * x0 + rise_z * z0 + base, z0)
	var b: Vector3 = Vector3(x1, rise_x * x1 + rise_z * z0 + base, z0)
	var c: Vector3 = Vector3(x0, rise_x * x0 + rise_z * z1 + base, z1)
	var d: Vector3 = Vector3(x1, rise_x * x1 + rise_z * z1 + base, z1)
	faces.append_array([a, b, c, b, d, c])
	ids.append(ROAD_ID)
	ids.append(ROAD_ID)


static func _data(faces: PackedVector3Array, ids: PackedInt32Array) -> TrackCollisionData:
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = faces
	data.surface_of_face = ids
	data.probe_point = Vector3(0.0, PROBE_HEIGHT, 0.0)
	data.probe_surface_id = ROAD_ID
	return data


## Flat ground at y = 0.
static func flat_ground() -> TrackCollisionData:
	return slope_ground(0.0)


## A plane through the origin that rises along -Z by [param degrees] (uphill for a kart heading -Z).
static func slope_ground(degrees: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -HALF_SIZE, HALF_SIZE, 0.0, -tan(deg_to_rad(degrees)), 0.0)
	return _data(faces, ids)


## A plane through the origin that rises along +X by [param degrees]: a bank for a kart heading -Z.
static func bank_ground(degrees: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -HALF_SIZE, HALF_SIZE, tan(deg_to_rad(degrees)), 0.0, 0.0)
	return _data(faces, ids)


## Ground that is [param height] m high for z < 0 and 0 for z > 0: a step down for a kart heading +Z.
static func step_down_ground(height: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -HALF_SIZE, 0.0, 0.0, 0.0, height)
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, 0.0, HALF_SIZE, 0.0, 0.0, 0.0)
	var data: TrackCollisionData = _data(faces, ids)
	data.probe_point = Vector3(0.0, height + PROBE_HEIGHT, -1.0)
	return data


## Quadrant marker: no ground quad in this quadrant.
const NO_QUAD: int = -99
## Half-size (m) of each quadrant of quadrant_ground (probes sit at +-0.75 m).
const QUADRANT_SIZE: float = 4.0


## Flat ground at y = 0 in four quadrants around the origin: [param ids][q] is the surface id of quadrant q, with q = 0 front-left
## (x < 0, z < 0), 1 front-right (x > 0, z < 0), 2 rear-left (x < 0, z > 0), 3 rear-right. NO_QUAD leaves the quadrant empty;
## any other value (even -1, SURFACE_NONE) is written as the face id. The load probe uses the first present quadrant.
static func quadrant_ground(ids: Array[int]) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var face_ids: PackedInt32Array = PackedInt32Array()
	var probe: Vector3 = Vector3.ZERO
	var probe_id: int = ROAD_ID
	var have_probe: bool = false
	for q in 4:
		if ids[q] == NO_QUAD:
			continue
		var x_sign: float = 1.0 if q % 2 == 1 else -1.0
		var z_sign: float = 1.0 if q >= 2 else -1.0
		var x0: float = 0.0 if x_sign > 0.0 else -QUADRANT_SIZE
		var z0: float = 0.0 if z_sign > 0.0 else -QUADRANT_SIZE
		_append_quad(faces, face_ids, x0, x0 + QUADRANT_SIZE, z0, z0 + QUADRANT_SIZE, 0.0, 0.0, 0.0)
		face_ids[face_ids.size() - 1] = ids[q]
		face_ids[face_ids.size() - 2] = ids[q]
		if not have_probe:
			probe = Vector3(x_sign, PROBE_HEIGHT, z_sign)
			probe_id = ids[q]
			have_probe = true
	var data: TrackCollisionData = _data(faces, face_ids)
	data.probe_point = probe
	data.probe_surface_id = probe_id
	return data


## Builds and load-checks the collision query of [param data]; the caller asserts problem is empty and disposes the query.
static func checked(data: TrackCollisionData) -> CollisionBootCheck.CheckedQuery:
	return CollisionBootCheck.checked_query(data, CollisionFixtures.non_contiguous_registry(), CollisionFixtures.wall_registry(), PROBE_MAX_DROP)


## The unit normal of the up-facing plane that rises by [param rise_x] per metre along X and [param rise_z] along Z.
static func plane_normal(rise_x: float, rise_z: float) -> Vector3:
	return Vector3(-rise_x, 1.0, -rise_z).normalized()


## A basis with +Y = [param up] and -Z = [param heading] projected onto the up plane (the body's own construction).
static func pose_basis(up: Vector3, heading: Vector3) -> Basis:
	var flat: Vector3 = (heading - up * heading.dot(up)).normalized()
	return Basis(up.cross(-flat), up, -flat)


## The packed dictionary the kart body factory takes, for the vehicle file at [param vehicle_path].
static func packed(vehicle_path: String) -> Dictionary:
	var stats: VehicleStats = KartDataLoader.load_vehicle(vehicle_path)
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	return {"vehicle": stats.pack_native(), "config": config.pack_native()}


## One KartIntent row (INTENT_ROW_STRIDE doubles: yaw_rate, target_speed, grip, hop, steer, throttle).
static func intent(target_speed: float, grip: float, yaw_rate: float = 0.0) -> PackedFloat64Array:
	return PackedFloat64Array([yaw_rate, target_speed, grip, 0.0, 0.0, 0.0])


## Wall-attribute id of the fixture walls (an id of CollisionFixtures.wall_registry(): the "standard" wall).
const WALL_ATTR_ID: int = 4
## Ids of shapes 0, 1, 2 of ground_with_wall_shapes (one wall shape per attribute id: the registry's three ids).
const WALL_ATTR_IDS: Array[int] = [4, 17, 9]
## Height (m) of the fixture walls, and half-length (m) of the long ones.
const WALL_HEIGHT: float = 4.0
const WALL_HALF_LENGTH: float = 50.0


## Appends a wall quad whose bottom edge runs from [param bottom0] to [param bottom1] and whose top edge is shifted by
## [param lean] (a vertical wall has lean = (0, height, 0)); its Godot front faces [param facing].
static func append_wall(faces: PackedVector3Array, bottom0: Vector3, bottom1: Vector3, lean: Vector3, facing: Vector3) -> void:
	_append_facing(faces, bottom0, bottom1, bottom0 + lean, facing)
	_append_facing(faces, bottom1, bottom1 + lean, bottom0 + lean, facing)


static func _append_facing(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, facing: Vector3) -> void:
	if (c - a).cross(b - a).dot(facing) > 0.0:
		faces.append_array([a, b, c])
	else:
		faces.append_array([a, c, b])


## Flat ground plus one wall shape per entry of [param shapes] (each a list of triangle points), shape i carries WALL_ATTR_IDS[i] (at most 3).
static func ground_with_wall_shapes(shapes: Array[PackedVector3Array]) -> TrackCollisionData:
	var data: TrackCollisionData = flat_ground()
	var ids: PackedInt32Array = PackedInt32Array()
	for i in shapes.size():
		ids.append(WALL_ATTR_IDS[i])
	data.wall_faces = shapes
	data.wall_attr_ids = ids
	return data


## Flat ground plus a vertical wall in the plane x = 0 facing +X, z in [-WALL_HALF_LENGTH, WALL_HALF_LENGTH].
static func ground_with_x_wall() -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	append_wall(faces, Vector3(0, 0, -WALL_HALF_LENGTH), Vector3(0, 0, WALL_HALF_LENGTH), Vector3(0, WALL_HEIGHT, 0), Vector3.RIGHT)
	return ground_with_wall_shapes([faces])


## Story 015: a flat run-up at y = 0 for z in [0, HALF_SIZE], a ramp over z in [-[param length], 0] rising along -Z by
## [param degrees], then flat ground at y = 0 again past the lip (z < -length): a kart heading -Z climbs the ramp and leaves
## it at the lip, [param length] x tan(degrees) m above the landing ground.
static func ramp_lip_ground(degrees: float, length: float) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	var rise: float = tan(deg_to_rad(degrees))
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, 0.0, HALF_SIZE, 0.0, 0.0, 0.0)
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -length, 0.0, 0.0, -rise, 0.0)
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -HALF_SIZE, -length, 0.0, 0.0, 0.0)
	var data: TrackCollisionData = _data(faces, ids)
	data.probe_point = Vector3(0.0, PROBE_HEIGHT, 1.0)
	return data


## Story 015: a deck [param height] m high for z < 0 carrying surface [param deck_id], and ground at y = 0 for z > 0 carrying
## [param low_id]: a ledge a kart heading +Z drives off (both ids must be in CollisionFixtures.non_contiguous_registry()).
static func ledge_ground(height: float, deck_id: int, low_id: int) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, -HALF_SIZE, 0.0, 0.0, 0.0, height)
	_append_quad(faces, ids, -HALF_SIZE, HALF_SIZE, 0.0, HALF_SIZE, 0.0, 0.0, 0.0)
	ids[0] = deck_id
	ids[1] = deck_id
	ids[2] = low_id
	ids[3] = low_id
	var data: TrackCollisionData = _data(faces, ids)
	data.probe_point = Vector3(0.0, height + PROBE_HEIGHT, -1.0)
	data.probe_surface_id = deck_id
	return data
