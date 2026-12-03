extends "res://tests/unit/race/race_suite_base.gd"
## TD-020 (core-rebuild story 014 follow-up): RaceSim gives the course wall table (`walls`, WallAttrSet.pack_native()) to every
## KartBody it builds, so in a race a rough wall drags harder than a standard one (Kart Physics AC-8 through RaceSim: a Cart at
## 26.0 m/s grazing a wall at 5 degrees for one tick ends at 25.307 m/s on the rough wall, 25.653 m/s on the standard one).
## The table is a required body key: missing, malformed, or too rough for a slot's vehicle (Track Collision E-24 per vehicle),
## it refuses validate_packed and create() before anything is built.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Acceptance values of Kart Physics AC-8 (story 014): the exact numbers are the point of these tests.
const GRAZE_SPEED: float = 26.0
const ROUGH_GRAZE_SPEED: float = 25.307
const STANDARD_GRAZE_SPEED: float = 25.653
const GRAZE_TOL: float = 0.001
## Incidence of the graze (degrees between the kart's heading and the wall): below the Cart's 10 degree scrape band, so the
## angle multiplier is 1 and the one-tick factor is 1 - wall_friction_drag x scrape_drag_mult / 60.
const GRAZE_DEG: float = 5.0
## Metres the kart drives (heading -Z from the origin) before its sweep sphere meets the slanted wall: past the 24.1 m a Cart
## needs to reach its 26 m/s top speed at 14 m/s2, so it grazes at top speed.
const CONTACT_RUN: float = 60.0
## Z range of the slanted wall: from behind the start to well past the contact point.
const WALL_Z_START: float = 10.0
const WALL_Z_END: float = -150.0
## Most ticks driven while waiting for the first wall contact (5 s; contact comes after about 3.3 s).
const MAX_TICKS: int = 300
## A vehicle wall_friction_drag whose own E-24 limit is exact in binary: 1.5 x 1 x W >= 60 from W = 40 (below the table limit 75).
const STEEP_DRAG: float = 1.5
const STEEP_DRAG_LIMIT: float = 40.0
## Step below a limit that is still accepted (a boundary value).
const SCRAPE_LIMIT_STEP: float = 0.01
## Roles of the multi-slot refusal tests: local, bot, remote.
const ROLES: PackedInt32Array = [0, 1, 2]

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


# --- helpers ----------------------------------------------------------------------------------------------------------

## Flat core ground plus one wall of the core attribute [param attr_name] on the -X side of a kart that drives -Z from the
## origin. The wall is slanted GRAZE_DEG toward the kart's path, so the kart's radius-1 sweep sphere meets it after CONTACT_RUN m.
func _slanted_wall_query(walls: WallAttrSet, attr_name: StringName) -> CollisionQuery:
	var slant: float = deg_to_rad(GRAZE_DEG)
	var radius: float = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).radius
	# x of the wall at z = 0: the sphere centre (x = 0) is `radius` from the wall plane after CONTACT_RUN metres.
	var x0: float = -(radius / cos(slant) + CONTACT_RUN * tan(slant))
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(x0 - WALL_Z_START * tan(slant), 0, WALL_Z_START), Vector3(x0 - WALL_Z_END * tan(slant), 0, WALL_Z_END),
		Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3(cos(slant), 0, sin(slant)))
	var data: TrackCollisionData = Fixtures.flat_ground()
	data.wall_faces = [faces]
	data.wall_attr_ids = PackedInt32Array([walls.attr_of(attr_name).id])
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH), walls, Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## The body setup of [param roles]: the cart for every non-remote slot, the core config, surface set and wall table, [param query].
func _body_setup(roles: PackedInt32Array, query: CollisionQuery) -> Dictionary:
	var setup: Dictionary = setup_for(roles)
	var vehicles: Array = []
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	for role: int in roles:
		vehicles.append(null if role == RaceLayout.ROLE_REMOTE else packed["vehicle"].duplicate())
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = query
	return setup


## Flat core ground with no wall (for the refusal tests, which build nothing).
func _plain_query() -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(Fixtures.flat_ground(), SurfaceSet.load_checked(SurfaceSet.CORE_PATH), WallAttrSet.load_checked(WallAttrSet.CORE_PATH), Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## Drives one local Cart at full throttle, heading -Z from the origin, until its first wall event. Returns the tick, the
## event bits and the snapshot speed of that tick, and the speed of the tick before it.
func _graze_run(walls: WallAttrSet, attr_name: StringName) -> Dictionary:
	var sim: RaceSim = RaceSim.create(_body_setup(PackedInt32Array([0]), _slanted_wall_query(walls, attr_name)))
	assert_object(sim).is_not_null()
	_sims.append(sim)
	sim.place(0, PackedFloat32Array([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	var rows: PackedFloat32Array = driver_rows(1)
	rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	var wall_bits: int = KartBody.EV_WALL_TOUCH | KartBody.EV_WALL_IMPACT
	var before_speed: float = 0.0
	for tick in MAX_TICKS:
		before_speed = sim.snapshot_speed(0)
		sim.begin_tick(tick)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(remote_rows(0), 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		var events: int = int(sim.snapshots()[RaceLayout.SNAP_EVENTS])
		if events & wall_bits != 0:
			return {"tick": tick, "events": events, "before": before_speed, "after": sim.snapshot_speed(0)}
	return {"tick": -1, "events": 0, "before": before_speed, "after": sim.snapshot_speed(0)}


# --- the table reaches the bodies (AC-8 through RaceSim) ---------------------------------------------------------------

func test_rough_wall_graze_at_26_in_a_race_drags_to_25_307() -> void:
	# Arrange: the shipped core set: rough scrape drag 2.0.
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	assert_float(walls.attr_of(&"rough").scrape_drag_mult).is_equal(2.0)
	# Act
	var run: Dictionary = _graze_run(walls, &"rough")
	# Assert: a scrape (touch) at top speed, one tick of rough drag.
	assert_int(run["tick"]).override_failure_message("the kart never reached the wall").is_greater(0)
	assert_int(run["events"] & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(run["before"]).is_equal_approx(GRAZE_SPEED, GRAZE_TOL)
	assert_float(run["after"]).is_equal_approx(ROUGH_GRAZE_SPEED, GRAZE_TOL)


func test_standard_wall_graze_at_26_in_a_race_drags_to_25_653() -> void:
	# Arrange
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	assert_float(walls.attr_of(&"standard").scrape_drag_mult).is_equal(1.0)
	# Act
	var run: Dictionary = _graze_run(walls, &"standard")
	# Assert
	assert_int(run["tick"]).override_failure_message("the kart never reached the wall").is_greater(0)
	assert_int(run["events"] & KartBody.EV_WALL_TOUCH).is_equal(KartBody.EV_WALL_TOUCH)
	assert_float(run["before"]).is_equal_approx(GRAZE_SPEED, GRAZE_TOL)
	assert_float(run["after"]).is_equal_approx(STANDARD_GRAZE_SPEED, GRAZE_TOL)


# --- the table is a required, checked body key -------------------------------------------------------------------------

func test_setup_without_walls_is_refused_and_builds_nothing() -> void:
	# Arrange
	var setup: Dictionary = _body_setup(ROLES, _plain_query())
	setup.erase("walls")
	var live: int = RaceSim.live_count()
	# Act / Assert
	assert_str(RaceSim.validate_packed(setup)).contains("setup.walls: missing key")
	var out: Array = []
	refuses(func() -> void: out.append(RaceSim.create(setup)), "setup.walls")
	assert_object(out[0]).is_null()
	assert_int(RaceSim.live_count()).is_equal(live)


func test_setup_with_walls_of_the_wrong_type_is_refused() -> void:
	var setup: Dictionary = _body_setup(ROLES, _plain_query())
	setup["walls"] = PackedFloat32Array(Array(setup["walls"]))
	assert_str(RaceSim.validate_packed(setup)).contains("setup.walls: wrong type")


func test_setup_with_a_bad_wall_table_is_refused_and_builds_nothing() -> void:
	# Arrange: a partial row, and a rough row at the table's E-24 limit (WallAttrSet.SCRAPE_DRAG_MULT_LIMIT).
	var setup: Dictionary = _body_setup(ROLES, _plain_query())
	var live: int = RaceSim.live_count()
	setup["walls"] = PackedFloat64Array([1.0, 2.0])
	# Act / Assert
	assert_str(RaceSim.validate_packed(setup)).contains("setup.walls: KartBody wall attrs:")
	setup["walls"] = PackedFloat64Array([1.0, WallAttrSet.SCRAPE_DRAG_MULT_LIMIT, 1.0])
	assert_str(RaceSim.validate_packed(setup)).contains("setup.walls: KartBody wall attrs: row 0")
	var out: Array = []
	refuses(func() -> void: out.append(RaceSim.create(setup)), "setup.walls")
	assert_object(out[0]).is_null()
	assert_int(RaceSim.live_count()).is_equal(live)


func test_setup_with_walls_too_rough_for_one_vehicle_names_the_slot_and_builds_nothing() -> void:
	# Arrange: the bot slot's Cart has wall_friction_drag 1.5, so its own limit is 60 / 1.5 = 40 (the table limit is 75).
	var setup: Dictionary = _body_setup(ROLES, _plain_query())
	setup["slot_vehicles"][1]["wall_friction_drag"] = STEEP_DRAG
	var live: int = RaceSim.live_count()
	# Act / Assert: just below the vehicle's limit is accepted; at it, the setup names slot 1 and create() builds nothing.
	setup["walls"] = PackedFloat64Array([1.0, STEEP_DRAG_LIMIT - SCRAPE_LIMIT_STEP, 1.0])
	assert_str(RaceSim.validate_packed(setup)).is_empty()
	setup["walls"] = PackedFloat64Array([1.0, STEEP_DRAG_LIMIT, 1.0])
	assert_str(KartBody.validate_wall_attrs(setup["walls"])).is_empty()
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[1]: setup.walls: KartBody wall attrs: row 0")
	var out: Array = []
	refuses(func() -> void: out.append(RaceSim.create(setup)), "setup.slot_vehicles[1]: setup.walls")
	assert_object(out[0]).is_null()
	assert_int(RaceSim.live_count()).is_equal(live)
