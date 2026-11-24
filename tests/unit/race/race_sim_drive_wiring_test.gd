extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 012: RaceSim owns one DriveState and one KartBody per non-remote slot (ADR-0007 section 3, ADR-0003
## section 4). Criterion "Drive wiring": a kart on grass settles at 14.158 m/s through RaceSim, the drive stage reading the
## body's speed, grounded flag, up and surface id. Plus the story 010 body contract (events cleared once per tick, before
## the step), the stage order with real bodies, determinism, the body setup validation and the refusals of the new methods.
##
## Tests that read a debug_* seam skip themselves on a DLL that does not bind it (the release DLL).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Settled cart speed on grass (m/s) and its tolerance (Driving and Drift, story 011 grass test).
const GRASS_SETTLED: float = 14.158
const SETTLED_TOLERANCE: float = 0.01
## Ticks of the settle run (10 s).
const SETTLE_TICKS: int = 600
## Ticks of the determinism run.
const DETERMINISM_TICKS: int = 300
## Cart accel (assets/data/core/vehicles/armored_cart.tres) over one tick: 14 m/s2 / 60.
const FIRST_TICK_SPEED: float = 14.0 / 60.0
const FIRST_TICK_TOLERANCE: float = 0.0001
## A height (m) at which no ground ray reaches the ground: the kart takes off on its first step.
const TAKEOFF_HEIGHT: float = 5.0
## Roles of the multi-slot tests: local, bot, remote, local.
const ROLES: PackedInt32Array = [0, 1, 2, 0]
## Maximum fraction of the drive rows a scripted route steers (the route is a fixed pattern, not tuning).
const STEER_PATTERN: PackedFloat32Array = [0.0, 0.5, -0.5, 1.0, -1.0]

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

func _has_seams() -> bool:
	return ClassDB.class_has_method(&"RaceSim", &"debug_body")


## Flat ground at y = 0 whose every face carries [param surface_id] (an id of the core SurfaceSet), checked against the core registries.
func _query(surface_id: int) -> CollisionQuery:
	var data: TrackCollisionData = Fixtures.flat_ground()
	var ids: PackedInt32Array = data.surface_of_face
	ids.fill(surface_id)
	data.surface_of_face = ids
	data.probe_surface_id = surface_id
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH), WallAttrSet.load_checked(WallAttrSet.CORE_PATH), Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## The body setup of [param roles]: the cart for every non-remote slot, the core config and surface set, [param query].
func _body_setup(roles: PackedInt32Array, query: CollisionQuery) -> Dictionary:
	var setup: Dictionary = setup_for(roles)
	var vehicles: Array = []
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	for role: int in roles:
		vehicles.append(null if role == RaceLayout.ROLE_REMOTE else packed["vehicle"])
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["query"] = query
	return setup


func _make(roles: PackedInt32Array, query: CollisionQuery) -> RaceSim:
	var sim: RaceSim = RaceSim.create(_body_setup(roles, query))
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


## Places every non-remote slot on the ground at the origin, heading -Z, spread along X.
func _place_all(sim: RaceSim) -> void:
	var roles: PackedInt32Array = sim.slot_roles()
	for slot in roles.size():
		if roles[slot] != RaceLayout.ROLE_REMOTE:
			sim.place(slot, PackedFloat32Array([float(slot) * 4.0, 0.0, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))


## One full tick with [param rows] as the driver input of the local slots.
func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array) -> void:
	sim.begin_tick(tick)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(rows)
	sim.step_bodies()
	sim.set_remote(remote_rows(sim.slot_count() - sim.local_slot_count() - _bots(sim)), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


func _bots(sim: RaceSim) -> int:
	var n: int = 0
	for role: int in sim.slot_roles():
		n += 1 if role == RaceLayout.ROLE_BOT else 0
	return n


## Full-throttle rows for [param local] local slots.
func _throttle_rows(local: int, steer: float = 0.0) -> PackedFloat32Array:
	var rows: PackedFloat32Array = driver_rows(local, steer)
	for i in local:
		rows[i * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 1.0
	return rows


# --- criterion: drive wiring (grass) ----------------------------------------------------------------------------------

func test_cart_on_grass_settles_at_14_158_through_race_sim() -> void:
	# Arrange: one local slot on ground whose every face is grass.
	var grass: int = DriveFixtures.surface_id(&"grass")
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(grass))
	_place_all(sim)
	# Act
	for tick in SETTLE_TICKS:
		_tick(sim, tick, _throttle_rows(1))
	# Assert: the drive stage got the grass id from the body, so the speed law capped the kart at the grass speed.
	assert_float(sim.snapshot_speed(0)).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_int(sim.slot_surface_id(0)).is_equal(grass)
	assert_bool(sim.slot_grounded(0)).is_true()


func test_cart_on_road_passes_the_grass_speed_through_race_sim() -> void:
	# Arrange: the same run on road. A drive stage that ignored the body's surface would give the same number as grass.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	# Act
	for tick in SETTLE_TICKS:
		_tick(sim, tick, _throttle_rows(1))
	# Assert
	assert_float(sim.snapshot_speed(0)).is_greater(GRASS_SETTLED + 5.0)
	assert_int(sim.slot_surface_id(0)).is_equal(DriveFixtures.ROAD_ID)


func test_drive_reads_the_body_speed_on_the_same_tick() -> void:
	# Arrange / Act: one tick from rest. The drive stage runs before the body step and the body uses the intent it wrote.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	_tick(sim, 0, _throttle_rows(1))
	# Assert: speed 0 + accel x dt, and the body moved along -Z by that step.
	assert_float(sim.snapshot_speed(0)).is_equal_approx(FIRST_TICK_SPEED, FIRST_TICK_TOLERANCE)
	assert_float(sim.snapshot_velocity(0).length()).is_greater(0.0)


func test_place_resets_the_drive_state_and_stops_the_kart() -> void:
	# Arrange: a kart that has gathered speed.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	for tick in 60:
		_tick(sim, tick, _throttle_rows(1))
	assert_float(sim.snapshot_speed(0)).is_greater(1.0)
	# Act
	_place_all(sim)
	# Assert: speed 0 at once, and the next tick restarts from rest (the drive snapshot was reset with the body).
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)
	_tick(sim, 60, _throttle_rows(1))
	assert_float(sim.snapshot_speed(0)).is_equal_approx(FIRST_TICK_SPEED, FIRST_TICK_TOLERANCE)


# --- stage order with real bodies -------------------------------------------------------------------------------------

func test_body_moves_in_step_bodies_not_in_step_drive() -> void:
	if not _has_seams():
		return
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	var body: KartBody = sim.debug_body(0)
	var drive: DriveState = sim.debug_drive(0)
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	# Act / Assert: step_drive writes the intent and leaves the body alone.
	sim.step_drive(_throttle_rows(1))
	assert_int(body.get_tick()).is_equal(-1)
	assert_float(drive.get_target_speed()).is_equal_approx(FIRST_TICK_SPEED, FIRST_TICK_TOLERANCE)
	assert_float(body.get_speed()).is_equal(0.0)
	# step_bodies steps the body with that intent.
	sim.step_bodies()
	assert_int(body.get_tick()).is_equal(0)
	assert_float(body.get_speed()).is_equal_approx(FIRST_TICK_SPEED, FIRST_TICK_TOLERANCE)
	# The published snapshot changes only at end_tick.
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	sim.set_remote(PackedFloat32Array(), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()
	assert_float(sim.snapshot_speed(0)).is_equal_approx(FIRST_TICK_SPEED, FIRST_TICK_TOLERANCE)


func test_step_bodies_before_step_drive_is_refused_and_no_body_moves() -> void:
	if not _has_seams():
		return
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	# Act / Assert
	refuses(func() -> void: sim.step_bodies(), "out of order")
	assert_int(sim.debug_body(0).get_tick()).is_equal(-1)


func test_remote_slot_has_no_body_and_bot_has_a_neutral_one() -> void:
	# Arrange / Act
	var sim: RaceSim = _make(ROLES, _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	for tick in 30:
		_tick(sim, tick, _throttle_rows(2))
	# Assert: local slots drive, the bot (no bot decisions until story 054) stays at rest, a remote slot has no body.
	assert_bool(sim.has_bodies()).is_true()
	assert_float(sim.snapshot_speed(0)).is_greater(1.0)
	assert_float(sim.snapshot_speed(1)).is_equal(0.0)
	assert_float(sim.snapshot_speed(3)).is_greater(1.0)
	refuses(func() -> void: sim.slot_grounded(2), "has no body")
	refuses(func() -> void: sim.slot_surface_id(2), "has no body")


func test_collision_stage_is_reported_inside_step_bodies() -> void:
	# Arrange / Act
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	_tick(sim, 0, _throttle_rows(2))
	# Assert: the collision time is positive and not more than the whole body stage.
	assert_float(sim.collision_usec()).is_greater(0.0)
	assert_float(sim.collision_usec()).is_less_equal(sim.stage_usec()[RaceLayout.STAGE_STEP_BODIES])


# --- determinism ------------------------------------------------------------------------------------------------------

func _run_scripted(query: CollisionQuery) -> PackedFloat32Array:
	var sim: RaceSim = _make(ROLES, query)
	_place_all(sim)
	var all: PackedFloat32Array = PackedFloat32Array()
	for tick in DETERMINISM_TICKS:
		var rows: PackedFloat32Array = _throttle_rows(2)
		rows[RaceLayout.DRIVER_STEER] = STEER_PATTERN[tick % STEER_PATTERN.size()]
		rows[RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = STEER_PATTERN[(tick + 2) % STEER_PATTERN.size()]
		_tick(sim, tick, rows)
		all.append_array(sim.snapshots())
	return all


func test_two_identical_runs_give_bit_equal_snapshots() -> void:
	# Arrange / Act: two sims, same setup, same scripted rows.
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var first: PackedFloat32Array = _run_scripted(query)
	var second: PackedFloat32Array = _run_scripted(query)
	# Assert: every float of every tick equal (the run really moved: not an all-zero comparison).
	assert_int(first.size()).is_equal(DETERMINISM_TICKS * ROLES.size() * RaceLayout.SNAP_STRIDE)
	assert_bool(first == second).is_true()
	assert_float(first[first.size() - ROLES.size() * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_SPEED]).is_greater(1.0)


# --- events cleared each tick ------------------------------------------------------------------------------------------

func test_body_events_are_cleared_before_each_step() -> void:
	if not _has_seams():
		return
	# Arrange: a kart 5 m up takes off on its first step (no ray reaches the ground).
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	sim.place(0, PackedFloat32Array([0.0, TAKEOFF_HEIGHT, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	var body: KartBody = sim.debug_body(0)
	assert_int(body.get_events() & KartBody.EV_TELEPORTED).is_equal(KartBody.EV_TELEPORTED)
	# Act / Assert: tick 0 clears the teleport bit and sets takeoff; tick 1 clears takeoff (no new takeoff while airborne).
	_tick(sim, 0, _throttle_rows(1))
	assert_int(body.get_events()).is_equal(KartBody.EV_TOOK_OFF)
	_tick(sim, 1, _throttle_rows(1))
	assert_int(body.get_events()).is_equal(0)


func test_held_slot_body_is_not_stepped_or_cleared() -> void:
	if not _has_seams():
		return
	# Arrange: slot 0 held; its body keeps the placement events and does not step.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	sim.hold(1)
	# Act
	_tick(sim, 0, _throttle_rows(1))
	# Assert
	assert_int(sim.debug_body(0).get_tick()).is_equal(-1)
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(RaceLayout.SNAP_FLAG_HELD)


# --- setup validation and refusals ------------------------------------------------------------------------------------

func test_setup_with_some_body_keys_but_not_all_is_refused() -> void:
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	for key: String in ["slot_vehicles", "config", "surfaces", "query"]:
		var setup: Dictionary = _body_setup(PackedInt32Array([0]), query)
		setup.erase(key)
		assert_str(RaceSim.validate_packed(setup)).contains("setup.%s" % key)


func test_setup_with_a_bad_slot_entry_names_the_slot() -> void:
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var setup: Dictionary = _body_setup(ROLES, query)
	var vehicles: Array = setup["slot_vehicles"]
	vehicles[2] = {}
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[2]")
	vehicles[2] = null
	vehicles[1] = null
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[1]")
	vehicles[1] = {}
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[1]")
	setup["slot_vehicles"] = [null]
	assert_str(RaceSim.validate_packed(setup)).contains("one entry per slot")


func test_setup_with_an_unbuilt_query_is_refused() -> void:
	var setup: Dictionary = _body_setup(PackedInt32Array([0]), CollisionQuery.new())
	assert_str(RaceSim.validate_packed(setup)).contains("setup.query")
	setup["query"] = null
	assert_str(RaceSim.validate_packed(setup)).contains("setup.query")


func test_setup_with_a_bad_surface_table_is_refused() -> void:
	var setup: Dictionary = _body_setup(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	setup["surfaces"] = {}
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[0]")
	refuses(func() -> void: RaceSim.create(setup), "setup.slot_vehicles[0]")


func test_setup_without_body_keys_has_no_bodies() -> void:
	var sim: RaceSim = RaceSim.create(setup_for(ROLES))
	_sims.append(sim)
	assert_bool(sim.has_bodies()).is_false()
	assert_float(sim.collision_usec()).is_equal(0.0)
	refuses(func() -> void: sim.slot_grounded(0), "has no body")


func test_place_with_a_basis_that_has_no_heading_is_refused_and_changes_nothing() -> void:
	# Arrange: the heading (-Z column) equal to the up column.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	var degenerate: PackedFloat32Array = PackedFloat32Array([1.0, 0.0, 0.0, 1, 0, 0, 0, 1, 0, 0, -1, 0])
	# Act / Assert
	refuses_unchanged(sim, func() -> void: sim.place(0, degenerate), "no heading")


func test_dispose_releases_the_bodies_and_leaves_the_query_to_the_caller() -> void:
	# Arrange
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var sim: RaceSim = _make(PackedInt32Array([0]), query)
	# Act
	sim.dispose()
	# Assert
	assert_bool(sim.is_built()).is_false()
	assert_bool(query.is_built()).is_true()
