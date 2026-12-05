extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 012: RaceSim owns one DriveState and one KartBody per non-remote slot (ADR-0007 section 3, ADR-0003
## section 4). Criterion "Drive wiring": a kart on grass settles at 14.158 m/s through RaceSim, the drive stage reading the
## body's speed, grounded flag, up and surface id. Plus the story 010 body contract (events cleared once per tick, before
## the step), the stage order with real bodies, determinism, the body setup validation and the refusals of the new methods.
##
## Tests that read a debug_* seam are reported as skipped (gdUnit4 do_skip) on a DLL that does not bind it (the release DLL).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Settled cart speed on grass (m/s) and its tolerance (Driving and Drift, story 011 grass test).
const GRASS_SETTLED: float = 14.158
const SETTLED_TOLERANCE: float = 0.01
## Ticks of the settle run (10 s).
const SETTLE_TICKS: int = 600
## SHA-256 of the 300-tick scripted run's snapshots on the owner's PC (a golden for same-machine regressions; see the test).
## Re-recorded 2026-12-03, core-rebuild story 016 (owner approved): grounded steering added, and the scripted driver steers
## (was e657fbd792faedb0c509a4bb2fb176802cadc609f7bf4f66c6ace4d89055ee28).
## Re-recorded 2026-12-04, TD-024 (owner approved): snapshot stride 22 -> 30; the first 22 floats of every row are unchanged
## (race_sim_snapshot_fields_test pins their hash, the previous 1714af9cda79222b64eff3edd6a6bb7181f44af823f45ae4c13bfe3e785899fc).
const GOLDEN_RUN_SHA256: String = "49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226"
## Ticks of the determinism run.
const DETERMINISM_TICKS: int = 300
## Cart accel (assets/data/core/vehicles/armored_cart.tres) over one tick: 14 m/s2 / 60.
const FIRST_TICK_SPEED: float = 14.0 / 60.0
const FIRST_TICK_TOLERANCE: float = 0.0001
## A height (m) at which no ground ray reaches the ground: the kart takes off on its first step.
const TAKEOFF_HEIGHT: float = 5.0
## Roles of the multi-slot tests: local, bot, remote, local.
const ROLES: PackedInt32Array = [0, 1, 2, 0]
## Roles of the row-mapping tests: local, bot, remote, local, remote (the locals are slots 0 and 3).
const MAPPING_ROLES: PackedInt32Array = [0, 1, 2, 0, 2]
## Ticks of the row-mapping run and the steer it reads back (a fixed test input, not tuning).
const MAPPING_TICKS: int = 60
const MAPPING_STEER: float = 0.5
## Ticks a slot stays held in the countdown test.
const HELD_TICKS: int = 5
## Seam of the grass-to-road test: the kart starts on grass and reaches the road after SEAM_Z metres; ticks settled on grass and ticks that follow.
const SEAM_Z: float = 100.0
const SEAM_SETTLE_TICKS: int = 300
const SEAM_CROSS_TICKS: int = 600
## X of the two-surface split of the two-slot test (slot 0 at x = 0, slot 1 at x = 4).
const SPLIT_X: float = 2.0
## A surface id in the kart fixtures' collision registry that the core drive table does not hold.
const UNKNOWN_DRIVE_ID: int = 42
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


## The body setup of [param roles]: the cart for every non-remote slot, the core config, surface set and wall table (TD-020), [param query].
func _body_setup(roles: PackedInt32Array, query: CollisionQuery) -> Dictionary:
	var setup: Dictionary = setup_for(roles)
	var vehicles: Array = []
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	for role: int in roles:
		vehicles.append(null if role == RaceLayout.ROLE_REMOTE else packed["vehicle"])
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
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

func test_body_moves_in_step_bodies_not_in_step_drive(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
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


func test_step_bodies_before_step_drive_is_refused_and_no_body_moves(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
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


func test_collision_stage_is_part_of_step_bodies_and_not_all_of_it() -> void:
	# Arrange: four karts, so the body work besides the ground casts is well above the clock resolution.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0, 0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	# Act: sum 60 ticks (one tick's timers are too small to compare strictly).
	var collision: float = 0.0
	var bodies: float = 0.0
	for tick in 60:
		_tick(sim, tick, _throttle_rows(4))
		collision += sim.collision_usec()
		bodies += sim.stage_usec()[RaceLayout.STAGE_STEP_BODIES]
	# Assert: not negative, and strictly inside the body stage (it holds the ground casts and the rest of the step).
	assert_float(collision).is_greater_equal(0.0)
	assert_float(collision).is_less(bodies)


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


func _hash_of(values: PackedFloat32Array) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(values.to_byte_array())
	return ctx.finish().hex_encode()


func test_scripted_run_matches_the_golden_hash_of_this_machine() -> void:
	# Arrange / Act: the same scripted run as the determinism test, in this process.
	var run: PackedFloat32Array = _run_scripted(_query(DriveFixtures.ROAD_ID))
	# Assert: equal to the hash recorded on the owner's PC. Same machine only (native-code.md: transcendentals are not bit-identical
	# across CPUs): regenerate GOLDEN_RUN_SHA256 from this test's failure message after an intended change to the sim.
	assert_str(_hash_of(run)).override_failure_message("golden hash changed: %s" % _hash_of(run)).is_equal(GOLDEN_RUN_SHA256)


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

func test_body_events_are_cleared_before_each_step(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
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


func test_held_slot_body_is_not_stepped_or_cleared(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: slot 0 held; its body keeps the placement events and does not step.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	sim.hold(1)
	# Act
	_tick(sim, 0, _throttle_rows(1))
	# Assert
	assert_int(sim.debug_body(0).get_tick()).is_equal(-1)
	assert_int(sim.debug_body(0).get_events() & KartBody.EV_TELEPORTED).is_equal(KartBody.EV_TELEPORTED)
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(RaceLayout.SNAP_FLAG_HELD)


func test_held_slot_publishes_the_teleported_event_on_its_first_tick_only() -> void:
	# Arrange: slot 0 placed and held, as in a countdown (story 012 N2).
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	sim.hold(1)
	# Act / Assert: the first published tick carries TELEPORTED in the events and the flags.
	_tick(sim, 0, _throttle_rows(1))
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_EVENTS]) & KartBody.EV_TELEPORTED).is_equal(KartBody.EV_TELEPORTED)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)
	# Later held ticks publish 0 events; the flags still say held and no longer teleported.
	for tick in range(1, HELD_TICKS):
		_tick(sim, tick, _throttle_rows(1))
		assert_float(sim.snapshots()[RaceLayout.SNAP_EVENTS]).override_failure_message("tick %d repeats the body events of place" % tick).is_equal(0.0)
		assert_int(sim.snapshot_flags(0)).is_equal(RaceLayout.SNAP_FLAG_HELD)


func test_first_drive_tick_after_place_reads_surface_zero_whatever_is_underneath() -> void:
	# Arrange: ground that is all grass, a kart placed on it (story 012 N1: the body has not probed the ground yet).
	var grass: int = DriveFixtures.surface_id(&"grass")
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(grass))
	_place_all(sim)
	# Act: the drive stage of tick 0 runs before the body step.
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(_throttle_rows(1))
	# Assert: the surface id the drive stage was handed is the road id; the body reads grass only after its step.
	assert_int(sim.slot_surface_id(0)).is_equal(DriveFixtures.ROAD_ID)
	sim.step_bodies()
	assert_int(sim.slot_surface_id(0)).is_equal(grass)


# --- the row-to-slot mapping of step_drive (story 068 G1) ---------------------------------------------------------------

## Drives [param ticks] ticks of the five-slot setup (local, bot, remote, local, remote) with [param rows] and returns the sim.
func _mapped_run(rows: PackedFloat32Array, ticks: int) -> RaceSim:
	var sim: RaceSim = _make(MAPPING_ROLES, _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	for tick in ticks:
		_tick(sim, tick, rows)
	return sim


func test_distinct_driver_rows_reach_their_own_local_slots() -> void:
	# Arrange: the first local row (slot 0) idles, the second (slot 3) accelerates.
	var rows: PackedFloat32Array = _throttle_rows(2)
	rows[RaceLayout.DRIVER_THROTTLE] = 0.0
	# Act
	var sim: RaceSim = _mapped_run(rows, MAPPING_TICKS)
	# Assert: only slot 3 moves; the bot (slot 1) does not.
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_float(sim.snapshot_speed(1)).is_equal(0.0)
	assert_float(sim.snapshot_speed(3)).is_greater(1.0)


func test_swapped_driver_rows_move_the_other_local_slot() -> void:
	# Arrange: the mirror of the test above: the second local row idles, the first accelerates.
	var rows: PackedFloat32Array = _throttle_rows(2)
	rows[RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = 0.0
	# Act
	var sim: RaceSim = _mapped_run(rows, MAPPING_TICKS)
	# Assert
	assert_float(sim.snapshot_speed(0)).is_greater(1.0)
	assert_float(sim.snapshot_speed(1)).is_equal(0.0)
	assert_float(sim.snapshot_speed(3)).is_equal(0.0)


func test_each_local_slot_reads_back_its_own_row_through_debug_drive(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: distinct throttle and steer per local row.
	var rows: PackedFloat32Array = _throttle_rows(2)
	rows[RaceLayout.DRIVER_THROTTLE] = 0.0
	rows[RaceLayout.DRIVER_STEER] = -MAPPING_STEER
	rows[RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = MAPPING_STEER
	# Act
	var sim: RaceSim = _mapped_run(rows, 1)
	# Assert: each drive state holds the row of its own local index.
	assert_float(sim.debug_drive(0).get_throttle()).is_equal(0.0)
	assert_float(sim.debug_drive(3).get_throttle()).is_equal(1.0)
	assert_float(sim.debug_drive(0).get_steer()).is_less(0.0)
	assert_float(sim.debug_drive(3).get_steer()).is_greater(0.0)


# --- the drive stage follows the body's surface tick by tick (story 011 review) ---------------------------------------------

## Flat ground made of two quads over x and z in [-HALF, HALF]: `low_id` where (axis coordinate) < [param at], `high_id` above.
## [param on_x] splits along X instead of Z.
func _split_data(on_x: bool, at: float, low_id: int, high_id: int) -> TrackCollisionData:
	var faces: PackedVector3Array = PackedVector3Array()
	var ids: PackedInt32Array = PackedInt32Array()
	var half: float = Fixtures.HALF_SIZE
	if on_x:
		Fixtures._append_quad(faces, ids, -half, at, -half, half, 0.0, 0.0, 0.0)
		Fixtures._append_quad(faces, ids, at, half, -half, half, 0.0, 0.0, 0.0)
	else:
		Fixtures._append_quad(faces, ids, -half, half, -half, at, 0.0, 0.0, 0.0)
		Fixtures._append_quad(faces, ids, -half, half, at, half, 0.0, 0.0, 0.0)
	ids[0] = low_id
	ids[1] = low_id
	ids[2] = high_id
	ids[3] = high_id
	var data: TrackCollisionData = Fixtures._data(faces, ids)
	data.probe_surface_id = high_id if at <= 0.0 else low_id
	return data


func _core_query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH), WallAttrSet.load_checked(WallAttrSet.CORE_PATH), Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


func test_kart_crossing_from_grass_to_road_speeds_up_the_drive_follows_the_surface_each_tick() -> void:
	# Arrange: grass for z > -SEAM_Z (where the kart starts), road beyond. A surface id read once (at place) would stay grass.
	var grass: int = DriveFixtures.surface_id(&"grass")
	var sim: RaceSim = _make(PackedInt32Array([0]), _core_query(_split_data(false, -SEAM_Z, DriveFixtures.ROAD_ID, grass)))
	_place_all(sim)
	# Act: settle on grass, then cross the seam.
	var grass_speed: float = 0.0
	for tick in SEAM_SETTLE_TICKS:
		_tick(sim, tick, _throttle_rows(1))
	grass_speed = sim.snapshot_speed(0)
	assert_int(sim.slot_surface_id(0)).is_equal(grass)
	for tick in range(SEAM_SETTLE_TICKS, SEAM_SETTLE_TICKS + SEAM_CROSS_TICKS):
		_tick(sim, tick, _throttle_rows(1))
	# Assert
	assert_float(grass_speed).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_int(sim.slot_surface_id(0)).is_equal(DriveFixtures.ROAD_ID)
	assert_float(sim.snapshot_speed(0)).is_greater(GRASS_SETTLED + 5.0)


func test_two_slots_on_different_surfaces_settle_at_their_own_speeds() -> void:
	# Arrange: slot 0 at x = 0 on grass (x < SPLIT_X), slot 1 at x = 4 on road. Each drive state must read its own body.
	var grass: int = DriveFixtures.surface_id(&"grass")
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), _core_query(_split_data(true, SPLIT_X, grass, DriveFixtures.ROAD_ID)))
	_place_all(sim)
	# Act
	for tick in SETTLE_TICKS:
		_tick(sim, tick, _throttle_rows(2))
	# Assert
	assert_int(sim.slot_surface_id(0)).is_equal(grass)
	assert_int(sim.slot_surface_id(1)).is_equal(DriveFixtures.ROAD_ID)
	assert_float(sim.snapshot_speed(0)).is_equal_approx(GRASS_SETTLED, SETTLED_TOLERANCE)
	assert_float(sim.snapshot_speed(1)).is_greater(GRASS_SETTLED + 5.0)


func test_published_row_carries_surface_id_and_event_bits_and_clears_them_next_tick() -> void:
	# Arrange: two slots, slot 0 on grass (x < SPLIT_X), slot 1 on road; slot 1 is lifted 5 m so it takes off on tick 0.
	var grass: int = DriveFixtures.surface_id(&"grass")
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), _core_query(_split_data(true, SPLIT_X, grass, DriveFixtures.ROAD_ID)))
	sim.place(0, PackedFloat32Array([0.0, 0.0, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	sim.place(1, PackedFloat32Array([4.0, TAKEOFF_HEIGHT, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	# Act / Assert: after place the row carries the teleported event bit.
	var stride: int = RaceLayout.SNAP_STRIDE
	assert_float(sim.snapshots()[RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_TELEPORTED))
	_tick(sim, 0, _throttle_rows(2))
	var row: PackedFloat32Array = sim.snapshots()
	assert_float(row[RaceLayout.SNAP_SURFACE]).is_equal(float(grass))
	assert_float(row[RaceLayout.SNAP_EVENTS]).is_equal(0.0)
	assert_float(row[stride + RaceLayout.SNAP_EVENTS]).is_equal(float(KartBody.EV_TOOK_OFF))
	# The next tick clears the bits (the airborne kart does not take off again).
	_tick(sim, 1, _throttle_rows(2))
	row = sim.snapshots()
	assert_float(row[RaceLayout.SNAP_SURFACE]).is_equal(float(grass))
	assert_float(row[stride + RaceLayout.SNAP_EVENTS]).is_equal(0.0)


func test_airborne_kart_gets_no_grip_from_the_drive_stage(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: a kart 5 m up leaves the ground on its first body step.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	sim.place(0, PackedFloat32Array([0.0, TAKEOFF_HEIGHT, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	var drive: DriveState = sim.debug_drive(0)
	# Act / Assert: tick 0 sees the grounded placement and has grip; tick 1 sees the airborne body and has none.
	_tick(sim, 0, _throttle_rows(1))
	assert_float(drive.get_grip()).is_greater(0.0)
	assert_bool(sim.slot_grounded(0)).is_false()
	_tick(sim, 1, _throttle_rows(1))
	assert_float(drive.get_grip()).is_equal(0.0)


func test_unknown_surface_counter_counts_through_race_sim_and_survives_place(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: ground whose faces carry id 42: in the collision registry of the kart fixtures, not in the core drive table.
	var data: TrackCollisionData = Fixtures.flat_ground()
	var ids: PackedInt32Array = data.surface_of_face
	ids.fill(UNKNOWN_DRIVE_ID)
	data.surface_of_face = ids
	data.probe_surface_id = UNKNOWN_DRIVE_ID
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(data)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	var sim: RaceSim = _make(PackedInt32Array([0]), checked.query)
	_place_all(sim)
	# Act
	for tick in 3:
		_tick(sim, tick, _throttle_rows(1))
	var counted: int = sim.debug_drive(0).get_unknown_surface_count()
	_place_all(sim)
	# Assert: ticks 1 and 2 saw the id on the body (tick 0 saw the placement's road id 0); place() reset the drive but kept the counter.
	assert_int(counted).is_greater(0)
	assert_int(sim.debug_drive(0).get_unknown_surface_count()).is_equal(counted)
	_tick(sim, 3, _throttle_rows(1))
	_tick(sim, 4, _throttle_rows(1))
	assert_int(sim.debug_drive(0).get_unknown_surface_count()).is_greater(counted)


# --- setup validation and refusals ------------------------------------------------------------------------------------

func test_setup_with_some_body_keys_but_not_all_is_refused() -> void:
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	for key: String in ["slot_vehicles", "config", "surfaces", "walls", "query"]:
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


func test_setup_with_a_bad_config_is_refused() -> void:
	var setup: Dictionary = _body_setup(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	setup["config"] = {}
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles[0]")


func test_setup_with_slot_vehicles_that_is_not_an_array_is_refused() -> void:
	var setup: Dictionary = _body_setup(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	setup["slot_vehicles"] = PackedInt32Array([0])
	assert_str(RaceSim.validate_packed(setup)).contains("setup.slot_vehicles: wrong type")


## Reworded 2026-12-04 (owner decision, story 023): a remote slot's vehicle used to be refused ("a remote slot has no body");
## it now gives the remote kart its contact shape and still builds no body. A non-Dictionary entry is refused.
func test_setup_with_a_remote_slot_given_a_vehicle_gives_a_shape_not_a_body() -> void:
	# Arrange: slot 2 (remote) given the cart's packed vehicle.
	var setup: Dictionary = _body_setup(ROLES, _query(DriveFixtures.ROAD_ID))
	var vehicles: Array = setup["slot_vehicles"]
	vehicles[2] = vehicles[0]
	# Act
	var problem: String = RaceSim.validate_packed(setup)
	var sim: RaceSim = RaceSim.create(setup)
	_sims.append(sim)
	# Assert: accepted, and the remote slot still has no body.
	assert_str(problem).is_empty()
	assert_object(sim).is_not_null()
	if ClassDB.class_has_method(&"RaceSim", &"debug_body"):
		assert_object(sim.debug_body(2)).is_null()
	vehicles[2] = 7
	assert_str(RaceSim.validate_packed(setup)).contains("a remote slot takes null or a VehicleStats.pack_native() Dictionary")


func test_setup_with_the_largest_slot_count_builds_every_body() -> void:
	# Arrange: 32 slots (MAX_SLOTS), every third one remote.
	var roles: PackedInt32Array = PackedInt32Array()
	for i in RaceLayout.MAX_SLOTS:
		roles.append(RaceLayout.ROLE_REMOTE if i % 3 == 2 else RaceLayout.ROLE_LOCAL)
	# Act
	var sim: RaceSim = _make(roles, _query(DriveFixtures.ROAD_ID))
	_place_all(sim)
	_tick(sim, 0, _throttle_rows(sim.local_slot_count()))
	# Assert
	assert_int(sim.slot_count()).is_equal(RaceLayout.MAX_SLOTS)
	assert_bool(sim.has_bodies()).is_true()
	assert_float(sim.snapshot_speed(0)).is_greater(0.0)


func test_query_disposed_before_the_sim_refuses_begin_tick_and_changes_nothing() -> void:
	# Arrange: a running sim whose query is then disposed first (the wrong order; the doc says dispose the sim first).
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), query)
	_place_all(sim)
	_tick(sim, 0, _throttle_rows(2))
	query.dispose()
	# Act / Assert: the next tick is refused once, before any state changes, instead of 24 errors from the body steps.
	refuses_unchanged(sim, func() -> void: sim.begin_tick(1), "CollisionQuery of the setup was disposed")
	assert_int(sim.tick()).is_equal(0)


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


# --- story 019: the step 13 air event copy ----------------------------------------------------------------------------

## Ticks a 5 m drop may take to land (it lands in about 1 s; the bound only stops a broken run).
const DROP_MAX_TICKS: int = 180
## The Cart's trick_boost_time and trick_min_airtime (GDD 3.2 table), s.
const TRICK_BOOST: float = 0.7
const TRICK_MIN_AIRTIME: float = 0.25
## Float slack for a value the native copy passes through unchanged.
const COPY_SLACK: float = 1e-9


## Drops slot 0 from TAKEOFF_HEIGHT with the drift button [param held] on every tick from tick 0 (pressed on the grounded
## placement tick, so a takeoff on that tick is inside the trick window). Returns the landing tick, or -1.
func _drop(sim: RaceSim, held: bool) -> int:
	sim.place(0, PackedFloat32Array([0.0, TAKEOFF_HEIGHT, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	var rows: PackedFloat32Array = _throttle_rows(1)
	rows[RaceLayout.DRIVER_DRIFT] = 1.0 if held else 0.0
	for tick in DROP_MAX_TICKS:
		_tick(sim, tick, rows)
		if tick > 0 and sim.slot_grounded(0):
			return tick
	return -1


func test_air_events_reach_the_drive_state_through_the_step_13_copy_and_pay_the_trick(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: the drift pressed on the placement tick; the body takes off on that tick's step.
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	var drive: DriveState = sim.debug_drive(0)
	# Act
	var landed_at: int = _drop(sim, true)
	# Assert: the landing tick's stage 7 copy carried the body's payload and paid the trick once.
	assert_int(landed_at).is_greater(0)
	var body: KartBody = sim.debug_body(0)
	assert_float(drive.get_last_land_airtime()).is_equal_approx(body.get_land_airtime(), COPY_SLACK)
	assert_float(drive.get_last_land_airtime()).is_greater_equal(TRICK_MIN_AIRTIME)
	assert_float(drive.get_last_land_impact()).is_equal_approx(body.get_land_impact(), COPY_SLACK)
	assert_bool(drive.get_last_land_hop_airborne()).is_false()
	assert_float(drive.get_boost_time()).is_equal_approx(TRICK_BOOST, COPY_SLACK)
	_tick(sim, landed_at + 1, _throttle_rows(1))
	assert_int(drive.get_drive_events() & DriveState.DRIVE_EV_TRICK_BOOSTED).is_equal(DriveState.DRIVE_EV_TRICK_BOOSTED)


func test_a_flight_without_a_press_pays_no_trick_through_race_sim(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]), _query(DriveFixtures.ROAD_ID))
	var drive: DriveState = sim.debug_drive(0)
	# Act: the same drop, the button released.
	var landed_at: int = _drop(sim, false)
	# Assert: the landing was copied (airtime above the minimum) and paid nothing.
	assert_int(landed_at).is_greater(0)
	assert_float(drive.get_last_land_airtime()).is_greater_equal(TRICK_MIN_AIRTIME)
	assert_float(drive.get_boost_time()).is_equal(0.0)


# --- story 019 review revisions: which slots get the copy --------------------------------------------------------------

## Ticks over which the trick event is counted on the landing slot (any count well past one tick works).
const EVENT_COUNT_TICKS: int = 60


## The pose of a drop from TAKEOFF_HEIGHT at x = [param x], heading -Z.
func _drop_pose(x: float) -> PackedFloat32Array:
	return PackedFloat32Array([x, TAKEOFF_HEIGHT, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1])


## Ticks [param sim] with [param rows] from tick 0 until [param slot] is grounded on a tick after tick 0. Returns that tick, or -1.
func _tick_until_landed(sim: RaceSim, slot: int, rows: PackedFloat32Array) -> int:
	for tick in DROP_MAX_TICKS:
		_tick(sim, tick, rows)
		if tick > 0 and sim.slot_grounded(slot):
			return tick
	return -1


func test_each_slot_gets_its_own_bodys_air_events(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange (review QL1): slot 0 on the ground at x = 0, drift released; slot 1 dropped at x = 4, drift pressed on the
	# placement tick (its takeoff on tick 0 arms the trick).
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_LOCAL, RaceLayout.ROLE_LOCAL]), _query(DriveFixtures.ROAD_ID))
	sim.place(0, PackedFloat32Array([0.0, 0.0, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	sim.place(1, _drop_pose(4.0))
	var rows: PackedFloat32Array = _throttle_rows(2)
	rows[RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_DRIFT] = 1.0
	var grounded_drive: DriveState = sim.debug_drive(0)
	var dropped_drive: DriveState = sim.debug_drive(1)
	# Act
	var landed_at: int = _tick_until_landed(sim, 1, rows)
	# Assert: at the landing tick, slot 1 has its own body's landing and the trick; slot 0 has nothing.
	assert_int(landed_at).is_greater(0)
	assert_float(dropped_drive.get_boost_time()).is_equal_approx(TRICK_BOOST, COPY_SLACK)
	assert_float(dropped_drive.get_last_land_airtime()).is_equal(sim.debug_body(1).get_land_airtime())
	assert_float(dropped_drive.get_last_land_airtime()).is_greater_equal(TRICK_MIN_AIRTIME)
	assert_float(grounded_drive.get_boost_time()).is_equal(0.0)
	assert_float(grounded_drive.get_last_land_airtime()).is_equal(0.0)
	# One tick later the boost has counted down once (0.7 - 1/60), and the trick event shows once over the next ticks.
	_tick(sim, landed_at + 1, rows)
	assert_float(dropped_drive.get_boost_time()).is_equal_approx(TRICK_BOOST - DriveFixtures.DT, COPY_SLACK)
	var tricks: int = 1 if dropped_drive.get_drive_events() & DriveState.DRIVE_EV_TRICK_BOOSTED else 0
	for tick in range(landed_at + 2, landed_at + 1 + EVENT_COUNT_TICKS):
		_tick(sim, tick, rows)
		tricks += 1 if dropped_drive.get_drive_events() & DriveState.DRIVE_EV_TRICK_BOOSTED else 0
	assert_int(tricks).is_equal(1)


func test_a_held_slot_gets_no_air_event_copy(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange (review LP1): dropped with the drift pressed on the placement tick, so tick 0 takes off and arms the trick.
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_LOCAL]), query)
	sim.place(0, _drop_pose(0.0))
	var rows: PackedFloat32Array = _throttle_rows(1)
	rows[RaceLayout.DRIVER_DRIFT] = 1.0
	_tick(sim, 0, rows)
	var drive: DriveState = sim.debug_drive(0)
	assert_bool(drive.is_trick_armed()).is_true()
	# The slot is held, and its body is stepped to the ground directly (a stand-in for a body that lands while its slot is
	# held): RaceSim never clears a held body's events, so the landing bits and payload stay in the body.
	sim.hold(1)
	var body: KartBody = sim.debug_body(0)
	for i in DROP_MAX_TICKS:
		body.step(Fixtures.intent(0.0, 0.0), query, 0.0)
		if body.is_grounded():
			break
	assert_int(body.get_events() & KartBody.EV_LANDED).is_equal(KartBody.EV_LANDED)
	assert_float(body.get_land_airtime()).is_greater_equal(TRICK_MIN_AIRTIME)
	# Act: a held tick.
	_tick(sim, 1, rows)
	# Assert: no copy reached the drive state: no payload, no trick, still armed.
	assert_float(drive.get_last_land_airtime()).is_equal(0.0)
	assert_float(drive.get_boost_time()).is_equal(0.0)
	assert_bool(drive.is_trick_armed()).is_true()


func test_a_bot_slot_gets_the_landing_payload_and_no_trick(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange (review LP1): a bot slot dropped from 5 m (bots get no driver row, so no press reaches its drive state).
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_BOT]), _query(DriveFixtures.ROAD_ID))
	sim.place(0, _drop_pose(0.0))
	var drive: DriveState = sim.debug_drive(0)
	# Act
	var landed_at: int = _tick_until_landed(sim, 0, PackedFloat32Array())
	# Assert: the landing was copied (the body's payload) and paid nothing.
	assert_int(landed_at).is_greater(0)
	assert_float(drive.get_last_land_airtime()).is_equal(sim.debug_body(0).get_land_airtime())
	assert_float(drive.get_last_land_airtime()).is_greater_equal(TRICK_MIN_AIRTIME)
	assert_float(drive.get_boost_time()).is_equal(0.0)
