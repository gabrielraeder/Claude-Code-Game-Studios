extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 022: kart-vs-kart contact between karts simulated here, behind the course-distance broadphase
## (ADR-0003 section 7; ADR-0007 section 3 stage 6; GDD kart-physics 3.1.11, 4.14, 4.15, 4.17; AC-18 to AC-21, AC-25), plus
## the three story 021 carry-overs (owner decisions 2026-12-04). Contact depends on tick order, so it is driven through RaceSim;
## `debug_set_contact_state` sets exact pre-contact geometry and velocities between set_remote and step_contact.
##
## Criteria -> tests:
##   Head-on (AC-18): test_head_on_carts_at_20_m_s_take_knock_16_and_speed_x_0_90,
##       test_snapshot_after_contact_carries_knock_speed_and_bumped
##   Mixed pair (AC-19): test_cart_vs_bike_side_contact_speed_shares_and_own_restitution,
##       test_vertical_gate_uses_the_smaller_max_height_diff
##   Weights and vertical gate (AC-20, AC-21): test_human_cart_vs_bot_cart_human_takes_0_259,
##       test_bot_cart_in_the_lower_slot_still_gives_the_human_0_259,
##       test_bot_vs_bot_take_half_each, test_karts_1_19_m_apart_along_up_touch, test_karts_1_21_m_apart_along_up_never_touch
##   Broadphase (AC-25): test_window_is_4_7_with_a_cart_and_4_5_bikes_only,
##       test_broadphase_finds_the_same_pairs_as_brute_force_over_12_karts, test_broadphase_wraps_at_the_lap_end,
##       test_kart_with_invalid_progress_tests_against_all
##   Pending push is swept next tick, not written: test_pending_push_moves_the_kart_on_the_next_tick_only
##   Bump cooldown gates the speed loss: test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss
##   021 carry-overs: test_closing_speed_adds_support_velocity, test_knock_into_a_wall_is_removed,
##       test_wall_response_uses_world_velocity_while_carried, test_snapshot_after_contact_carries_knock_speed_and_bumped
##   Refusals: test_contact_seams_refuse_outside_their_phase, test_unbuilt_body_refuses_the_contact_accessors

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")
const CollisionFixtures = preload("res://tests/unit/collision/collision_fixtures.gd")

const DT: float = 1.0 / 60.0
const NO_SEAMS: String = "this DLL binds no debug_ seams (the release DLL)"
## AC numbers (GDD 4.14 table): the point of the test, so stated as literals with the AC's own rounding.
const HEAD_ON_SPEED: float = 20.0
const KNOCK_CAP_CART: float = 16.0
const HEAD_ON_SPEED_FACTOR: float = 0.90
const SIDE_CLOSING: float = 8.0
const CART_SPEED_FACTOR: float = 0.92
const BIKE_SPEED_FACTOR: float = 0.68
const CART_SHARE: float = 0.318
const BIKE_SHARE: float = 0.682
const HUMAN_SHARE: float = 0.259
const BOT_BOT_SHARE: float = 0.5
const GATE_TOUCH: float = 1.19
const GATE_MISS: float = 1.21
const WINDOW_WITH_CART: float = 4.7
const WINDOW_BIKES_ONLY: float = 4.5
## Tolerance of the AC's three-digit numbers, and of float32 vector maths.
const AC_TOLERANCE: float = 0.001
const TOLERANCE: float = 1e-4
## Head-on centre distance (m): segments 1.0 m apart end to end, overlap 0.2 m of the 1.7 m reach.
const HEAD_ON_GAP: float = 2.5
## Side-by-side lateral distance (m) for the side contacts (cart and bike reaches 1.45 / 1.7 m).
const SIDE_GAP: float = 1.2
## Lateral offset (m) of the vertical gate tests (inside the 1.7 m reach on the plane).
const GATE_LATERAL: float = 1.0
## Fixture-only bump_max_height_diff (m) for the P8 test: larger than the shipped 1.2 m.
const TALL_GATE: float = 2.0
const TALL_SEPARATION: float = 1.5
## The 12-kart pack (AC-25): course distance along -Z, lateral offsets and speeds (deterministic pattern, some pairs touch).
const PACK_DISTANCE: Array[float] = [0.0, 1.2, 2.0, 4.0, 4.9, 6.0, 9.0, 9.5, 12.0, 13.6, 15.0, 20.0]
const PACK_LATERAL: Array[float] = [0.0, 0.6, -0.5, 0.0, 0.3, -0.4, 0.0, 0.9, 0.0, -0.3, 0.2, 0.0]
const PACK_BASE_SPEED: float = 10.0
## Pairs of 12 karts (brute force).
const ALL_PAIRS_12: int = 66
## Wrap fixture: lap length and two course distances either side of the line (2 m apart across it).
const LAP_LENGTH: float = 100.0
const BEFORE_LINE: float = 99.0
const AFTER_LINE: float = 1.0
const FAR_DISTANCE: float = 50.0
## Support velocity (m/s) of the carried kart in the closing-speed test.
const SUPPORT_SPEED: float = 3.0
## Knock-into-wall fixture: the x = 0 wall faces +X; the cart (sweep radius 1.0) parks 0.2 m off it; the shover comes in at 8 m/s.
const WALL_PARK_X: float = 1.2
const SHOVER_X: float = 2.6
## Ferry fixture: a box platform moving -Z toward a static quay wall (wall z, platform speed, platform half extents).
const QUAY_Z: float = -4.0
const FERRY_SPEED: float = 6.0
const FERRY_HALF: Vector3 = Vector3(6.0, 0.25, 6.0)
const FERRY_ID: int = 1
## Ferry and kart sit this far along +X, clear of the load probe point at the origin (no mover may stand over it at t = 0).
const FERRY_X: float = 20.0
const FERRY_PERIOD: float = 100.0
const FERRY_KEY_T: float = 50.0
const FERRY_WALL_ATTR: int = 17
const MAX_FERRY_TICKS: int = 120
## Into-wall speed the ferry kart must report (the platform's own speed, the kart at rest on it), within this tolerance.
const FERRY_INTO_TOLERANCE: float = 0.5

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


# --- helpers --------------------------------------------------------------------------------------------------------

func _query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(data)
	assert_str(checked.problem).override_failure_message("fixture query refused: %s" % checked.problem).is_empty()
	if checked.query != null:
		_queries.append(checked.query)
	return checked.query


## A body sim for [param roles] with [param paths][i] as slot i's vehicle (null for remote); [param tweak] overrides packed
## vehicle fields per slot ({slot: {field: value}}, fixture only).
func _make(roles: PackedInt32Array, paths: Array, query: CollisionQuery = null, tweak: Dictionary = {}) -> RaceSim:
	var setup: Dictionary = setup_for(roles)
	var vehicles: Array = []
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	for slot in roles.size():
		if roles[slot] == RaceLayout.ROLE_REMOTE:
			vehicles.append(null)
			continue
		var vehicle: Dictionary = KartDataLoader.load_vehicle(paths[slot]).pack_native()
		var changes: Dictionary = tweak.get(slot, {})
		for key: String in changes:
			vehicle[key] = changes[key]
		vehicles.append(vehicle)
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = query if query != null else _query(Fixtures.flat_ground())
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


func _pose(position: Vector3, heading: Vector3) -> PackedFloat32Array:
	var b: Basis = Fixtures.pose_basis(Vector3.UP, heading)
	return PackedFloat32Array([position.x, position.y, position.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z])


func _bots(sim: RaceSim) -> int:
	var n: int = 0
	for role: int in sim.slot_roles():
		n += 1 if role == RaceLayout.ROLE_BOT else 0
	return n


## Opens tick [param tick] and runs it up to (not including) step_contact.
func _to_contact(sim: RaceSim, tick: int) -> void:
	sim.begin_tick(tick)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(driver_rows(sim.local_slot_count()))
	sim.step_bodies()
	sim.set_remote(remote_rows(sim.slot_count() - sim.local_slot_count() - _bots(sim)), 0)


func _finish(sim: RaceSim) -> void:
	sim.step_progress_items_hazards()
	sim.end_tick()


## Places every slot at [param positions] heading [param headings], runs tick 0 to the contact stage and sets the pre-contact
## state (positions, [param velocities], speed = |velocity|).
func _arrange(sim: RaceSim, positions: Array[Vector3], headings: Array[Vector3], velocities: Array[Vector3]) -> void:
	for slot in positions.size():
		sim.place(slot, _pose(positions[slot], headings[slot]))
	_to_contact(sim, 0)
	for slot in positions.size():
		sim.debug_set_contact_state(slot, positions[slot], velocities[slot], velocities[slot].length(), Vector3.ZERO)


func _body(sim: RaceSim, slot: int) -> KartBody:
	return sim.debug_body(slot)


func _stats(path: String) -> VehicleStats:
	return KartDataLoader.load_vehicle(path)


## Separation share slot [param slot] took: |pending_push| / overlap.
func _push_share(sim: RaceSim, slot: int, overlap: float) -> float:
	return _body(sim, slot).get_pending_push().length() / overlap


# --- Head-on (AC-18) --------------------------------------------------------------------------------------------------

func test_head_on_carts_at_20_m_s_take_knock_16_and_speed_x_0_90(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: two local carts on one line, facing, 20 m/s each (closing 40 m/s).
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(0, 0, -HEAD_ON_GAP)], [Vector3.FORWARD, Vector3.BACK],
			[Vector3.FORWARD * HEAD_ON_SPEED, Vector3.BACK * HEAD_ON_SPEED])
	# Act
	sim.step_contact()
	# Assert: 40 x 0.5 x 1.4 = 28, capped at 16 each, pointing apart; speed x 0.90 each (strength 1).
	assert_float(_body(sim, 0).get_knock().length()).is_equal_approx(KNOCK_CAP_CART, TOLERANCE)
	assert_float(_body(sim, 1).get_knock().length()).is_equal_approx(KNOCK_CAP_CART, TOLERANCE)
	assert_float(_body(sim, 0).get_knock().z).is_greater(0.0)
	assert_float(_body(sim, 1).get_knock().z).is_less(0.0)
	assert_float(_body(sim, 0).get_speed()).is_equal_approx(HEAD_ON_SPEED * HEAD_ON_SPEED_FACTOR, TOLERANCE)
	assert_float(_body(sim, 1).get_speed()).is_equal_approx(HEAD_ON_SPEED * HEAD_ON_SPEED_FACTOR, TOLERANCE)
	_finish(sim)


func test_snapshot_after_contact_carries_knock_speed_and_bumped(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: the head-on pair.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(0, 0, -HEAD_ON_GAP)], [Vector3.FORWARD, Vector3.BACK],
			[Vector3.FORWARD * HEAD_ON_SPEED, Vector3.BACK * HEAD_ON_SPEED])
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: the end-of-tick snapshot is written after contact: SNAP_KNOCK = |knock| (the full cap: added after the decay),
	# the reduced speed and the bumped bit.
	var snaps: PackedFloat32Array = sim.snapshots()
	for slot in 2:
		assert_float(snaps[slot * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_KNOCK]).is_equal_approx(KNOCK_CAP_CART, TOLERANCE)
		assert_float(sim.snapshot_speed(slot)).is_equal_approx(HEAD_ON_SPEED * HEAD_ON_SPEED_FACTOR, TOLERANCE)
		assert_int(sim.snapshot_flags(slot) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)
	# The next tick without contact (the karts moved apart): the bumped bit clears and SNAP_KNOCK shows the decayed knock.
	_to_contact(sim, 1)
	sim.debug_set_contact_state(1, Vector3(0, 0, -FAR_DISTANCE), Vector3.ZERO, 0.0, Vector3.ZERO)
	sim.step_contact()
	assert_int(sim.debug_contact_hits()).is_equal(0)
	_finish(sim)
	snaps = sim.snapshots()
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)
	assert_float(snaps[RaceLayout.SNAP_KNOCK]).is_equal_approx(_body(sim, 0).get_knock().length(), TOLERANCE)
	assert_float(snaps[RaceLayout.SNAP_KNOCK]).is_less(KNOCK_CAP_CART)


# --- Mixed pair (AC-19) -----------------------------------------------------------------------------------------------

func test_cart_vs_bike_side_contact_speed_shares_and_own_restitution(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: cart (slot 0) and bike (slot 1) side by side heading -Z at 20 m/s; the bike closes sideways at 8 m/s.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH])
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var bike: VehicleStats = _stats(KartDataLoader.BIKE_PATH)
	var forward: Vector3 = Vector3.FORWARD * HEAD_ON_SPEED
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD],
			[forward, forward + Vector3.LEFT * SIDE_CLOSING])
	var before_a: Vector3 = _body(sim, 0).get_position()
	var before_b: Vector3 = _body(sim, 1).get_position()
	var speed_a: float = _body(sim, 0).get_speed()
	var speed_b: float = _body(sim, 1).get_speed()
	# Act
	sim.step_contact()
	# Assert: speed factors 0.92 / 0.68; separation shares 0.318 / 0.682 in pending_push; no position write; one pair, once.
	var overlap: float = cart.bump_radius + bike.bump_radius - SIDE_GAP
	assert_float(_body(sim, 0).get_speed() / speed_a).is_equal_approx(CART_SPEED_FACTOR, AC_TOLERANCE)
	assert_float(_body(sim, 1).get_speed() / speed_b).is_equal_approx(BIKE_SPEED_FACTOR, AC_TOLERANCE)
	assert_float(_push_share(sim, 0, overlap)).is_equal_approx(CART_SHARE, AC_TOLERANCE)
	assert_float(_push_share(sim, 1, overlap)).is_equal_approx(BIKE_SHARE, AC_TOLERANCE)
	assert_float(_body(sim, 0).get_pending_push().x).is_less(0.0)
	assert_float(_body(sim, 1).get_pending_push().x).is_greater(0.0)
	assert_vector(_body(sim, 0).get_position()).is_equal(before_a)
	assert_vector(_body(sim, 1).get_position()).is_equal(before_b)
	assert_int(sim.debug_contact_candidates()).is_equal(1)
	assert_int(sim.debug_contact_hits()).is_equal(1)
	# Each kart's knock uses its own bump_restitution: closing x share x (1 + e).
	var share_cart: float = bike.bump_push_mult / (cart.bump_push_mult + bike.bump_push_mult)
	assert_float(_body(sim, 0).get_knock().length()).is_equal_approx(SIDE_CLOSING * share_cart * (1.0 + cart.bump_restitution), TOLERANCE)
	assert_float(_body(sim, 1).get_knock().length()).is_equal_approx(SIDE_CLOSING * (1.0 - share_cart) * (1.0 + bike.bump_restitution), TOLERANCE)
	_finish(sim)


func test_vertical_gate_uses_the_smaller_max_height_diff(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0's gate is raised to 2.0 m (fixture); slot 1 keeps 1.2 m; 1.5 m apart along up, touching on the plane.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH], null,
			{0: {"bump_max_height_diff": TALL_GATE}})
	_arrange(sim, [Vector3.ZERO, Vector3(GATE_LATERAL, TALL_SEPARATION, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	# Act
	sim.step_contact()
	# Assert: the smaller value (1.2 m) gates the pair: no contact.
	assert_int(sim.debug_contact_candidates()).is_equal(1)
	assert_int(sim.debug_contact_hits()).is_equal(0)
	assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)
	_finish(sim)


# --- Weights and vertical gate (AC-20, AC-21) -------------------------------------------------------------------------

func test_human_cart_vs_bot_cart_human_takes_0_259(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_LOCAL, RaceLayout.ROLE_BOT]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING])
	sim.step_contact()
	var overlap: float = 2.0 * _stats(KartDataLoader.CART_PATH).bump_radius - SIDE_GAP
	assert_float(_push_share(sim, 0, overlap)).is_equal_approx(HUMAN_SHARE, AC_TOLERANCE)
	assert_float(_push_share(sim, 1, overlap)).is_equal_approx(1.0 - HUMAN_SHARE, AC_TOLERANCE)
	_finish(sim)


## The bot in the lower slot: the weight rule is symmetric in slot order (a bot's weight is scaled whichever side of the pair it is).
func test_bot_cart_in_the_lower_slot_still_gives_the_human_0_259(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 is the bot, slot 1 the human.
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_BOT, RaceLayout.ROLE_LOCAL]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING])
	# Act
	sim.step_contact()
	# Assert
	var overlap: float = 2.0 * _stats(KartDataLoader.CART_PATH).bump_radius - SIDE_GAP
	assert_float(_push_share(sim, 1, overlap)).is_equal_approx(HUMAN_SHARE, AC_TOLERANCE)
	assert_float(_push_share(sim, 0, overlap)).is_equal_approx(1.0 - HUMAN_SHARE, AC_TOLERANCE)
	_finish(sim)


func test_bot_vs_bot_take_half_each(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([RaceLayout.ROLE_BOT, RaceLayout.ROLE_BOT]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING])
	sim.step_contact()
	var overlap: float = 2.0 * _stats(KartDataLoader.CART_PATH).bump_radius - SIDE_GAP
	assert_float(_push_share(sim, 0, overlap)).is_equal_approx(BOT_BOT_SHARE, AC_TOLERANCE)
	assert_float(_push_share(sim, 1, overlap)).is_equal_approx(BOT_BOT_SHARE, AC_TOLERANCE)
	_finish(sim)


func _gate_hits(separation: float) -> int:
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(GATE_LATERAL, separation, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	sim.step_contact()
	var hits: int = sim.debug_contact_hits()
	_finish(sim)
	return hits


func test_karts_1_19_m_apart_along_up_touch(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	assert_int(_gate_hits(GATE_TOUCH)).is_equal(1)
	assert_int(_gate_hits(-GATE_TOUCH)).is_equal(1)


func test_karts_1_21_m_apart_along_up_never_touch(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	assert_int(_gate_hits(GATE_MISS)).is_equal(0)
	assert_int(_gate_hits(-GATE_MISS)).is_equal(0)


# --- Broadphase (AC-25) -----------------------------------------------------------------------------------------------

func test_window_is_4_7_with_a_cart_and_4_5_bikes_only(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_contact_window"), skip_reason := NO_SEAMS) -> void:
	var mixed: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.BIKE_PATH, KartDataLoader.CART_PATH])
	var bikes: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.BIKE_PATH, KartDataLoader.BIKE_PATH])
	assert_float(mixed.debug_contact_window()).is_equal_approx(WINDOW_WITH_CART, TOLERANCE)
	assert_float(bikes.debug_contact_window()).is_equal_approx(WINDOW_BIKES_ONLY, TOLERANCE)


## Runs the 12-kart pack for one tick with the broadphase on or off; returns per-slot [pending_push, knock, speed] and the counts.
func _pack_run(broadphase: bool) -> Dictionary:
	var roles: PackedInt32Array = PackedInt32Array()
	var paths: Array = []
	for slot in PACK_DISTANCE.size():
		roles.append(RaceLayout.ROLE_LOCAL if slot % 3 != 2 else RaceLayout.ROLE_BOT)
		paths.append(KartDataLoader.CART_PATH if slot % 2 == 0 else KartDataLoader.BIKE_PATH)
	var sim: RaceSim = _make(roles, paths)
	sim.debug_set_broadphase(broadphase)
	var positions: Array[Vector3] = []
	var headings: Array[Vector3] = []
	var velocities: Array[Vector3] = []
	for slot in PACK_DISTANCE.size():
		positions.append(Vector3(PACK_LATERAL[slot], 0, -PACK_DISTANCE[slot]))
		headings.append(Vector3.FORWARD)
		velocities.append(Vector3.FORWARD * (PACK_BASE_SPEED + slot))
	_arrange(sim, positions, headings, velocities)
	for slot in PACK_DISTANCE.size():
		sim.debug_write_progress(slot, RaceLayout.PROG_DISTANCE, PACK_DISTANCE[slot])
	sim.step_contact()
	var out: Dictionary = {"candidates": sim.debug_contact_candidates(), "hits": sim.debug_contact_hits(), "rows": []}
	for slot in PACK_DISTANCE.size():
		out["rows"].append([_body(sim, slot).get_pending_push(), _body(sim, slot).get_knock(), _body(sim, slot).get_speed()])
	_finish(sim)
	return out


func test_broadphase_finds_the_same_pairs_as_brute_force_over_12_karts(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_broadphase"), skip_reason := NO_SEAMS) -> void:
	# Act
	var windowed: Dictionary = _pack_run(true)
	var brute: Dictionary = _pack_run(false)
	# Assert: brute force tests all 66 pairs; the window tests fewer and finds every touching pair (zero misses): the same hits
	# and bit-equal effects on every kart.
	assert_int(brute["candidates"]).is_equal(ALL_PAIRS_12)
	assert_int(windowed["candidates"]).is_less(ALL_PAIRS_12)
	assert_int(brute["hits"]).is_greater(0)
	assert_int(windowed["hits"]).is_equal(brute["hits"])
	for slot in PACK_DISTANCE.size():
		assert_vector(windowed["rows"][slot][0]).is_equal(brute["rows"][slot][0])
		assert_vector(windowed["rows"][slot][1]).is_equal(brute["rows"][slot][1])
		assert_float(windowed["rows"][slot][2]).is_equal(brute["rows"][slot][2])


func test_broadphase_wraps_at_the_lap_end(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_lap_length"), skip_reason := NO_SEAMS) -> void:
	# Arrange: two touching karts either side of the line (course distances 99 and 1 of a 100 m lap).
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	sim.debug_set_lap_length(LAP_LENGTH)
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, BEFORE_LINE)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, LAP_LENGTH + AFTER_LINE)
	# Act
	sim.step_contact()
	# Assert
	assert_int(sim.debug_contact_candidates()).is_equal(1)
	assert_int(sim.debug_contact_hits()).is_equal(1)
	_finish(sim)


func test_kart_with_invalid_progress_tests_against_all(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_write_progress"), skip_reason := NO_SEAMS) -> void:
	# Arrange: touching in the world, far apart on the course, one with a non-finite distance; a third kart far on the course.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), Vector3(0, 0, -FAR_DISTANCE)], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD],
			[Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, NAN)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, FAR_DISTANCE)
	sim.debug_write_progress(2, RaceLayout.PROG_DISTANCE, 0.0)
	# Act
	sim.step_contact()
	# Assert: slot 0 is tested against both; the 1-2 pair (50 m apart on the course) is not; 0-1 touch.
	assert_int(sim.debug_contact_candidates()).is_equal(2)
	assert_int(sim.debug_contact_hits()).is_equal(1)
	_finish(sim)


# --- Pending push and cooldown ----------------------------------------------------------------------------------------

func test_pending_push_moves_the_kart_on_the_next_tick_only(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: two parked carts overlapping, no closing speed (separation only, no knock).
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	sim.step_contact()
	var push: Vector3 = _body(sim, 0).get_pending_push()
	assert_vector(_body(sim, 0).get_knock()).is_equal(Vector3.ZERO)
	assert_float(push.length()).is_greater(0.0)
	_finish(sim)
	var before: Vector3 = _body(sim, 0).get_position()
	# Act: the next tick's body step sweeps the push.
	_to_contact(sim, 1)
	# Assert: moved by the push (on flat ground, parked), and the push is spent.
	assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)
	assert_float((_body(sim, 0).get_position() - before).x).is_equal_approx(push.x, TOLERANCE)
	sim.step_contact()
	_finish(sim)


func test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: three carts in a row, the middle one hit from both sides in the same tick.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	_arrange(sim, [Vector3(-SIDE_GAP, 0, 0), Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD],
			[Vector3.RIGHT * SIDE_CLOSING + Vector3.FORWARD * HEAD_ON_SPEED, Vector3.FORWARD * HEAD_ON_SPEED, Vector3.LEFT * SIDE_CLOSING + Vector3.FORWARD * HEAD_ON_SPEED])
	# Act
	sim.step_contact()
	# Assert: slot 1 lost speed once (pair 0-1), the cooldown runs, and pair 1-2 added only knock.
	var strength: float = SIDE_CLOSING / cart.bump_full_impact_speed
	assert_float(_body(sim, 1).get_speed()).is_equal_approx(HEAD_ON_SPEED * (1.0 - cart.bump_speed_loss * strength), TOLERANCE)
	assert_float(_body(sim, 1).get_bump_cooldown()).is_equal_approx(cart.bump_cooldown, TOLERANCE)
	assert_int(sim.debug_contact_hits()).is_equal(2)
	_finish(sim)


# --- Story 021 carry-overs --------------------------------------------------------------------------------------------

func test_closing_speed_adds_support_velocity(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: both at rest relative to their supports; slot 0's support moves toward slot 1 at 3 m/s (velocity is
	# platform-relative while carried, so only support_velocity makes them close).
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	sim.place(0, _pose(Vector3.ZERO, Vector3.FORWARD))
	sim.place(1, _pose(Vector3(SIDE_GAP, 0, 0), Vector3.FORWARD))
	_to_contact(sim, 0)
	assert_bool(_body(sim, 0).is_grounded()).is_true()
	sim.debug_set_contact_state(0, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.RIGHT * SUPPORT_SPEED)
	sim.debug_set_contact_state(1, Vector3(SIDE_GAP, 0, 0), Vector3.ZERO, 0.0, Vector3.ZERO)
	# Act
	sim.step_contact()
	# Assert: closing 3 m/s -> knock 3 x 0.5 x (1 + e) on each.
	assert_float(_body(sim, 1).get_knock().length()).is_equal_approx(SUPPORT_SPEED * 0.5 * (1.0 + cart.bump_restitution), TOLERANCE)
	assert_float(_body(sim, 0).get_knock().length()).is_equal_approx(SUPPORT_SPEED * 0.5 * (1.0 + cart.bump_restitution), TOLERANCE)
	_finish(sim)


func test_knock_into_a_wall_is_removed(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 parked 0.2 m off the x = 0 wall; slot 1 shoves it toward the wall at 8 m/s.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH], _query(Fixtures.ground_with_x_wall()))
	_arrange(sim, [Vector3(WALL_PARK_X, 0, 0), Vector3(SHOVER_X, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING])
	sim.step_contact()
	assert_float(_body(sim, 0).get_knock().x).is_less(0.0)
	_finish(sim)
	# Act: the next body step moves slot 0 into the wall.
	_to_contact(sim, 1)
	# Assert: it touched the wall and the knock's into-wall (-X) part is gone.
	assert_bool(_body(sim, 0).has_wall_contact()).is_true()
	assert_float(_body(sim, 0).get_knock().x).is_equal_approx(0.0, TOLERANCE)
	sim.step_contact()
	_finish(sim)


## Flat ground, a static quay wall at z = QUAY_Z facing +Z, and a box ferry moving -Z at FERRY_SPEED.
func _ferry_query() -> CollisionQuery:
	var faces: PackedVector3Array = PackedVector3Array()
	Fixtures.append_wall(faces, Vector3(-Fixtures.WALL_HALF_LENGTH, 0, QUAY_Z), Vector3(Fixtures.WALL_HALF_LENGTH, 0, QUAY_Z),
			Vector3(0, Fixtures.WALL_HEIGHT, 0), Vector3.BACK)
	var data: TrackCollisionData = Fixtures.ground_with_wall_shapes([faces])
	var centre: Vector3 = Vector3(FERRY_X, FERRY_HALF.y, FERRY_HALF.z + QUAY_Z + 1.0)
	var box: MoverDef = CollisionFixtures.mover(FERRY_ID, MoverDef.Shape.BOX, FERRY_PERIOD, [0.0, FERRY_KEY_T],
			[centre, centre + Vector3.FORWARD * FERRY_SPEED * FERRY_KEY_T], [CollisionFixtures.ROT_IDENTITY, CollisionFixtures.ROT_IDENTITY])
	box.half_extents = FERRY_HALF
	box.wall_attr_id = FERRY_WALL_ATTR
	data.movers = [box]
	return _query(data)


func test_wall_response_uses_world_velocity_while_carried() -> void:
	# Arrange: a cart parked (zero relative velocity) on the ferry's top, carried toward the quay.
	var query: CollisionQuery = _ferry_query()
	if query == null:
		return
	var body: KartBody = KartBody.create(Fixtures.packed(KartDataLoader.CART_PATH))
	_bodies.append(body)
	var top: Vector3 = Vector3(FERRY_X, 2.0 * FERRY_HALF.y, QUAY_Z + 1.0 + FERRY_HALF.z)
	body.place(top, Basis())
	var row: PackedFloat64Array = Fixtures.intent(0.0, 1.0 / DT)
	# Act: step until the first wall contact.
	var touched: bool = false
	for tick in MAX_FERRY_TICKS:
		body.step(row, query, tick * DT)
		if body.has_wall_contact() and body.get_wall_first_into() > 0.0:
			touched = true
			break
	# Assert: the response saw the world-frame into-wall speed (the ferry's), not the platform-relative ~0.
	assert_bool(touched).is_true()
	assert_float(body.get_wall_first_into()).is_equal_approx(FERRY_SPEED, FERRY_INTO_TOLERANCE)


# --- Refusals ---------------------------------------------------------------------------------------------------------

func test_contact_seams_refuse_outside_their_phase(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 2]), [KartDataLoader.CART_PATH, null])
	refuses(func() -> void: sim.debug_set_contact_state(0, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO), "between set_remote and step_contact")
	_to_contact(sim, 0)
	refuses(func() -> void: sim.debug_set_contact_state(1, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO), "has no body")
	sim.step_contact()
	_finish(sim)
	var unbuilt: RaceSim = RaceSim.new()
	refuses(func() -> void: unbuilt.debug_set_broadphase(false), "not built")
	refuses(func() -> void: unbuilt.debug_set_lap_length(LAP_LENGTH), "not built")
	refuses(func() -> void: unbuilt.debug_contact_window(), "not built")
	refuses(func() -> void: unbuilt.debug_contact_candidates(), "not built")
	refuses(func() -> void: unbuilt.debug_contact_hits(), "not built")


func test_unbuilt_body_refuses_the_contact_accessors() -> void:
	var body: KartBody = KartBody.new()
	refuses(func() -> void: body.get_pending_push(), "not built")
	refuses(func() -> void: body.get_bump_cooldown(), "not built")
