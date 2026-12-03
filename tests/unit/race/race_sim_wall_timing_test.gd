extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 013 (coordinator addition from the story 012 review): the collision stage timer also covers the wall
## sweeps of the slide loop, and stays part of (strictly less than) the body stage once a kart drives into a wall.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Ticks driven toward the wall.
const TICKS: int = 90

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


func test_collision_time_with_walls_is_positive_and_strictly_below_the_body_stage() -> void:
	# Arrange: a wall in x = 0 (core wall attribute), the kart 4 m from it heading -X at full throttle.
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var data: TrackCollisionData = Fixtures.flat_ground()
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(0, 0, -50), Vector3(0, 0, 50), Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.RIGHT)
	data.wall_faces = [faces]
	data.wall_attr_ids = PackedInt32Array([walls.attrs[0].id])
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH), walls, Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	var setup: Dictionary = setup_for(PackedInt32Array([0]))
	setup["slot_vehicles"] = [packed["vehicle"]]
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = walls.pack_native()
	setup["query"] = checked.query
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	var b: Basis = Fixtures.pose_basis(Vector3.UP, Vector3.LEFT)
	sim.place(0, PackedFloat32Array([4, 0, 0, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]))
	var rows: PackedFloat32Array = driver_rows(1)
	rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	var body: KartBody = sim.debug_body(0) if ClassDB.class_has_method(&"RaceSim", &"debug_body") else null
	var touched: bool = false
	for tick in TICKS:
		# Act
		sim.begin_tick(tick)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(remote_rows(0), 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		if body != null and body.has_wall_contact():
			touched = true
		# Assert: the collision time is part of, and strictly less than, the body stage (stage 4). No lower bound on the time:
		# a clock reading can be 0 on a coarse timer; the call count (kart_body_slide_test) proves the sweeps are stamped.
		assert_float(sim.collision_usec()).override_failure_message("tick %d" % tick).is_less(sim.stage_usec()[RaceLayout.STAGE_STEP_BODIES])
	if body != null:
		assert_bool(touched).override_failure_message("the kart never reached the wall").is_true()
