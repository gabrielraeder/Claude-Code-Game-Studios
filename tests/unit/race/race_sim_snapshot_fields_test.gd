extends "res://tests/unit/race/race_suite_base.gd"
## TD-024 (owner decision 2026-12-04): the eight VERSION 10 record fields appended to the RaceSim snapshot row, stride 22 -> 30
## (ADR-0006 section 2; ADR-0003 Key Interfaces amendment 2026-12-04). Each written field tracks its sim value: grounded and
## hop_airborne from the KartBody, boost, spin, steer and throttle from the DriveState, read after contact (end_tick). Sinking and
## drift_state stay 0 (no sink state, no drift int packing yet). The 22-float prefix of every row is unchanged.
##
## Tests that read a debug_* seam are reported as skipped (gdUnit4 do_skip) on a DLL that does not bind it (the release DLL).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const SKIP_REASON: String = "this DLL binds no debug_ seams (the release DLL)"
## Stride of the row before TD-024; its fields keep their offsets.
const OLD_STRIDE: int = 22
## SHA-256 of the 22-float prefix of every row of the scripted run (race_sim_drive_wiring_test.gd `_run_scripted`): the
## GOLDEN_RUN_SHA256 recorded before TD-024 (story 016, owner approved). Same machine only, like that golden.
const PREFIX_SHA256: String = "1714af9cda79222b64eff3edd6a6bb7181f44af823f45ae4c13bfe3e785899fc"
## Scripted run of the prefix test (a copy of race_sim_drive_wiring_test.gd's: roles, ticks and steer pattern).
const SCRIPTED_ROLES: PackedInt32Array = [0, 1, 2, 0]
const SCRIPTED_TICKS: int = 300
const STEER_PATTERN: PackedFloat32Array = [0.0, 0.5, -0.5, 1.0, -1.0]
## A height (m) at which no ground ray reaches the ground: the kart takes off on its first step and lands within DROP_TICKS.
const TAKEOFF_HEIGHT: float = 5.0
const DROP_TICKS: int = 120
## Fixed driver inputs (test values, not tuning): steer, throttle and brake; throttle minus brake is THROTTLE - BRAKE.
const STEER: float = 0.5
const THROTTLE: float = 1.0
const BRAKE: float = 0.25
## Drift run: ticks of full throttle before the drift (above drift_min_speed 12 m/s), ticks the drift is held with full steer
## (past tier 1 at 0.9 s, charged faster by the steer bonus), and ticks watched after the release.
const RUN_UP_TICKS: int = 120
const DRIFT_TICKS: int = 90
const AFTER_TICKS: int = 30
## Ticks watched after a spin hit (the cart's spin_time is 1.1 s).
const SPIN_TICKS: int = 30
## Hop at body level (no RaceSim path sets intent.hop yet): a kart HOP_GAP m above the plane, hop_speed HOP_SPEED (a fixture
## value: the shipped hop_speed is 0), as in kart_body_air_test.gd.
const HOP_GAP: float = 0.29
const HOP_SPEED: float = 5.0
const HOP_T: float = 0.0
## One tick at 60 Hz: the boost and spin countdown per tick.
const DT: float = 1.0 / 60.0
const COUNTDOWN_TOLERANCE: float = 1e-5

var _sims: Array[RaceSim] = []
var _queries: Array[CollisionQuery] = []
var _bodies: Array[KartBody] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()
	for body: KartBody in _bodies:
		body.dispose()
	_bodies.clear()
	for query: CollisionQuery in _queries:
		query.dispose()
	_queries.clear()


func has_seams() -> bool:
	return ClassDB.class_has_method(&"RaceSim", &"debug_drive")


# --- helpers (as in race_sim_drive_wiring_test.gd) --------------------------------------------------------------------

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


func _make(roles: PackedInt32Array) -> RaceSim:
	var setup: Dictionary = setup_for(roles)
	var vehicles: Array = []
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	for role: int in roles:
		vehicles.append(null if role == RaceLayout.ROLE_REMOTE else packed["vehicle"])
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = _query(DriveFixtures.ROAD_ID)
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


## Places every non-remote slot at height [param y], heading -Z, spread along X.
func _place_all(sim: RaceSim, y: float = 0.0) -> void:
	var roles: PackedInt32Array = sim.slot_roles()
	for slot in roles.size():
		if roles[slot] != RaceLayout.ROLE_REMOTE:
			sim.place(slot, PackedFloat32Array([float(slot) * 4.0, y, 0.0, 1, 0, 0, 0, 1, 0, 0, 0, 1]))


func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array) -> void:
	sim.begin_tick(tick)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(rows)
	sim.step_bodies()
	var bots: int = 0
	for role: int in sim.slot_roles():
		bots += 1 if role == RaceLayout.ROLE_BOT else 0
	sim.set_remote(remote_rows(sim.slot_count() - sim.local_slot_count() - bots), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


## Driver rows for [param local] local slots, every one with the same steer, throttle, brake and drift button.
func _rows(local: int, steer: float, throttle: float, brake: float = 0.0, drift: bool = false) -> PackedFloat32Array:
	var rows: PackedFloat32Array = driver_rows(local, steer)
	for i in local:
		rows[i * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_THROTTLE] = throttle
		rows[i * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_BRAKE] = brake
		rows[i * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_DRIFT] = 1.0 if drift else 0.0
	return rows


## Field [param field] of slot [param slot] in the published snapshot.
func _field(sim: RaceSim, slot: int, field: int) -> float:
	return sim.snapshots()[slot * RaceLayout.SNAP_STRIDE + field]


## [param value] rounded to float32, as the row stores it (the DriveState values are doubles).
func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]


func _hash_of(values: PackedFloat32Array) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(values.to_byte_array())
	return ctx.finish().hex_encode()


# --- layout -----------------------------------------------------------------------------------------------------------

func test_layout_appends_eight_fields_after_events_and_keeps_the_old_offsets() -> void:
	# Assert: the stride-22 offsets are unchanged; the eight record fields follow SNAP_EVENTS in wire order and end the row.
	assert_int(RaceLayout.SNAP_STRIDE).is_equal(30)
	assert_array([RaceLayout.SNAP_POS, RaceLayout.SNAP_BASIS, RaceLayout.SNAP_VEL, RaceLayout.SNAP_SPEED, RaceLayout.SNAP_FLAGS,
			RaceLayout.SNAP_KNOCK, RaceLayout.SNAP_STATE, RaceLayout.SNAP_TICK, RaceLayout.SNAP_SURFACE, RaceLayout.SNAP_EVENTS]) \
			.is_equal([0, 3, 12, 15, 16, 17, 18, 19, 20, 21])
	assert_array([RaceLayout.SNAP_GROUNDED, RaceLayout.SNAP_SINKING, RaceLayout.SNAP_HOP_AIRBORNE, RaceLayout.SNAP_DRIFT_STATE,
			RaceLayout.SNAP_BOOST, RaceLayout.SNAP_SPIN, RaceLayout.SNAP_STEER, RaceLayout.SNAP_THROTTLE]) \
			.is_equal([22, 23, 24, 25, 26, 27, 28, 29])
	assert_int(RaceLayout.SNAP_EVENTS).is_equal(OLD_STRIDE - 1)
	assert_int(RaceLayout.REMOTE_STRIDE).is_equal(16)


func test_scripted_run_row_prefix_hashes_to_the_pre_td024_golden() -> void:
	# Arrange / Act: race_sim_drive_wiring_test.gd's scripted run, keeping the first 22 floats of every row.
	var sim: RaceSim = _make(SCRIPTED_ROLES)
	_place_all(sim)
	var prefix: PackedFloat32Array = PackedFloat32Array()
	for tick in SCRIPTED_TICKS:
		var rows: PackedFloat32Array = _rows(2, 0.0, 1.0)
		rows[RaceLayout.DRIVER_STEER] = STEER_PATTERN[tick % STEER_PATTERN.size()]
		rows[RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = STEER_PATTERN[(tick + 2) % STEER_PATTERN.size()]
		_tick(sim, tick, rows)
		var snaps: PackedFloat32Array = sim.snapshots()
		for slot in SCRIPTED_ROLES.size():
			prefix.append_array(snaps.slice(slot * RaceLayout.SNAP_STRIDE, slot * RaceLayout.SNAP_STRIDE + OLD_STRIDE))
	# Assert: bit-identical to the stride-22 run recorded before TD-024 (the appended fields changed nothing before them).
	assert_str(_hash_of(prefix)).override_failure_message("prefix hash changed: %s" % _hash_of(prefix)).is_equal(PREFIX_SHA256)


# --- grounded and hop_airborne ----------------------------------------------------------------------------------------

func test_grounded_follows_the_body_through_takeoff_and_landing() -> void:
	# Arrange: one local slot placed above the ground, so it is airborne from the first step and lands within DROP_TICKS.
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim, TAKEOFF_HEIGHT)
	var seen_air: bool = false
	var seen_ground: bool = false
	# Act / Assert: every tick the row's grounded is the body's flag as 1.0 / 0.0.
	for tick in DROP_TICKS:
		_tick(sim, tick, _rows(1, 0.0, 0.0))
		var expected: float = 1.0 if sim.slot_grounded(0) else 0.0
		assert_float(_field(sim, 0, RaceLayout.SNAP_GROUNDED)).override_failure_message("tick %d" % tick).is_equal(expected)
		seen_air = seen_air or expected == 0.0
		seen_ground = seen_ground or expected == 1.0
	assert_bool(seen_air).is_true()
	assert_bool(seen_ground).is_true()
	assert_float(_field(sim, 0, RaceLayout.SNAP_GROUNDED)).is_equal(1.0)


func test_hop_airborne_stays_zero_through_a_fall_that_is_not_a_hop() -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim, TAKEOFF_HEIGHT)
	# Act / Assert: airborne on the first tick, but a fall is not a hop.
	_tick(sim, 0, _rows(1, 0.0, 0.0))
	assert_float(_field(sim, 0, RaceLayout.SNAP_GROUNDED)).is_equal(0.0)
	assert_float(_field(sim, 0, RaceLayout.SNAP_HOP_AIRBORNE)).is_equal(0.0)


func test_body_row_carries_grounded_and_hop_airborne_of_a_hop() -> void:
	# Arrange: a body on a hop fixture (hop_speed 5, a fixture value) just under the ride ceiling.
	var query: CollisionQuery = _query(DriveFixtures.ROAD_ID)
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	var vehicle: Dictionary = packed["vehicle"]
	vehicle["hop_speed"] = HOP_SPEED
	var body: KartBody = KartBody.create(packed)
	assert_object(body).is_not_null()
	_bodies.append(body)
	body.place(Vector3(0, HOP_GAP, 0), Basis())
	var hop: PackedFloat64Array = Fixtures.intent(0.0, 0.0)
	hop[3] = 1.0
	# Act
	body.step(hop, query, HOP_T)
	var hop_row: PackedFloat32Array = body.snapshot_row()
	# Assert: on the hop tick airborne with hop_airborne set; the drive fields are not the body's (0).
	assert_bool(body.is_hop_airborne()).is_true()
	assert_float(hop_row[RaceLayout.SNAP_GROUNDED]).is_equal(0.0)
	assert_float(hop_row[RaceLayout.SNAP_HOP_AIRBORNE]).is_equal(1.0)
	for field: int in [RaceLayout.SNAP_SINKING, RaceLayout.SNAP_DRIFT_STATE, RaceLayout.SNAP_BOOST, RaceLayout.SNAP_SPIN,
			RaceLayout.SNAP_STEER, RaceLayout.SNAP_THROTTLE]:
		assert_float(hop_row[field]).override_failure_message("field %d" % field).is_equal(0.0)


# --- steer and throttle -----------------------------------------------------------------------------------------------

func test_steer_and_throttle_mirror_the_intent_of_the_tick() -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim)
	# Act
	_tick(sim, 0, _rows(1, STEER, THROTTLE, BRAKE))
	var first_steer: float = _field(sim, 0, RaceLayout.SNAP_STEER)
	var first_throttle: float = _field(sim, 0, RaceLayout.SNAP_THROTTLE)
	_tick(sim, 1, _rows(1, -STEER, 0.0, BRAKE))
	# Assert: steer as driven; throttle is throttle minus brake; each tick shows its own row.
	assert_float(first_steer).is_equal(STEER)
	assert_float(first_throttle).is_equal(THROTTLE - BRAKE)
	assert_float(_field(sim, 0, RaceLayout.SNAP_STEER)).is_equal(-STEER)
	assert_float(_field(sim, 0, RaceLayout.SNAP_THROTTLE)).is_equal(-BRAKE)


# --- boost and drift_state --------------------------------------------------------------------------------------------

func test_boost_after_a_drift_tracks_the_drive_boost_time_and_counts_down(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := SKIP_REASON) -> void:
	# Arrange: run up past drift_min_speed, then hold the drift with full steer.
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim)
	var drive: DriveState = sim.debug_drive(0)
	var tick: int = 0
	for i in RUN_UP_TICKS:
		_tick(sim, tick, _rows(1, 0.0, THROTTLE))
		tick += 1
	var drifted: bool = false
	for i in DRIFT_TICKS:
		_tick(sim, tick, _rows(1, 1.0, THROTTLE, 0.0, true))
		tick += 1
		drifted = drifted or drive.is_drifting()
		assert_float(_field(sim, 0, RaceLayout.SNAP_BOOST)).is_equal(0.0)
	assert_bool(drifted).is_true()
	# Act: release the drift button; the drift pays its boost.
	var boosts: Array[float] = []
	for i in AFTER_TICKS:
		_tick(sim, tick, _rows(1, 0.0, THROTTLE))
		tick += 1
		assert_float(_field(sim, 0, RaceLayout.SNAP_BOOST)).override_failure_message("tick %d" % tick).is_equal(_f32(drive.get_boost_time()))
		boosts.append(_field(sim, 0, RaceLayout.SNAP_BOOST))
	# Assert: a boost was paid, and it counts down one tick per tick.
	assert_float(boosts[0]).is_greater(0.0)
	assert_float(boosts[0] - boosts[1]).is_equal_approx(DT, COUNTDOWN_TOLERANCE)


func test_drift_state_and_sinking_stay_zero_during_a_drift(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := SKIP_REASON) -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim)
	var drive: DriveState = sim.debug_drive(0)
	var tick: int = 0
	for i in RUN_UP_TICKS:
		_tick(sim, tick, _rows(1, 0.0, THROTTLE))
		tick += 1
	# Act / Assert: while drifting both fields are 0 (TD-024: no drift int packing, no sink state yet).
	var drifted: bool = false
	for i in DRIFT_TICKS:
		_tick(sim, tick, _rows(1, 1.0, THROTTLE, 0.0, true))
		tick += 1
		drifted = drifted or drive.is_drifting()
		assert_float(_field(sim, 0, RaceLayout.SNAP_DRIFT_STATE)).is_equal(0.0)
		assert_float(_field(sim, 0, RaceLayout.SNAP_SINKING)).is_equal(0.0)
	assert_bool(drifted).is_true()


# --- spin -------------------------------------------------------------------------------------------------------------

func test_spin_after_a_hit_tracks_the_drive_spin_time_and_gates_steer_and_throttle(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := SKIP_REASON) -> void:
	# Arrange: a driving kart, then a spin hit between ticks (no RaceSim event applies a hit yet: the seam calls DriveState.hit).
	var sim: RaceSim = _make(PackedInt32Array([0]))
	_place_all(sim)
	var drive: DriveState = sim.debug_drive(0)
	_tick(sim, 0, _rows(1, STEER, THROTTLE))
	assert_float(_field(sim, 0, RaceLayout.SNAP_SPIN)).is_equal(0.0)
	assert_bool(drive.hit()).is_true()
	# Act / Assert: the row's spin is the drive's spin time every tick, and the gated steer and throttle read 0.
	var spins: Array[float] = []
	for tick in range(1, SPIN_TICKS + 1):
		_tick(sim, tick, _rows(1, STEER, THROTTLE))
		assert_float(_field(sim, 0, RaceLayout.SNAP_SPIN)).override_failure_message("tick %d" % tick).is_equal(_f32(drive.get_spin_time()))
		assert_float(_field(sim, 0, RaceLayout.SNAP_STEER)).is_equal(0.0)
		assert_float(_field(sim, 0, RaceLayout.SNAP_THROTTLE)).is_equal(0.0)
		spins.append(_field(sim, 0, RaceLayout.SNAP_SPIN))
	assert_float(spins[0]).is_greater(0.0)
	assert_float(spins[0] - spins[1]).is_equal_approx(DT, COUNTDOWN_TOLERANCE)
	assert_float(_field(sim, 0, RaceLayout.SNAP_BOOST)).is_equal(0.0)


# --- slots without a drive --------------------------------------------------------------------------------------------

func test_remote_slot_and_bodyless_sim_rows_carry_zero_record_fields() -> void:
	# Arrange: a local slot driving next to a remote slot; and a sim built without bodies.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_place_all(sim)
	var bare: RaceSim = RaceSim.create(setup_for(PackedInt32Array([0])))
	assert_object(bare).is_not_null()
	_sims.append(bare)
	# Act
	_tick(sim, 0, _rows(1, STEER, THROTTLE))
	_tick(bare, 0, _rows(1, STEER, THROTTLE))
	# Assert: the local slot shows its intent; the remote slot and the bodyless slot show 0 in every appended field.
	assert_float(_field(sim, 0, RaceLayout.SNAP_STEER)).is_equal(STEER)
	for field in range(OLD_STRIDE, RaceLayout.SNAP_STRIDE):
		assert_float(_field(sim, 1, field)).override_failure_message("remote field %d" % field).is_equal(0.0)
		assert_float(_field(bare, 0, field)).override_failure_message("bodyless field %d" % field).is_equal(0.0)
