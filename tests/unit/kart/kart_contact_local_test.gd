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
##       test_debug_cull_finds_the_same_pairs_as_brute_force_over_12_karts, test_debug_cull_wraps_at_the_lap_end,
##       test_debug_cull_kart_with_invalid_progress_tests_against_all
##   Shipped all pairs (story 050 review 2026-12-13, no broadphase call): test_shipped_contact_tests_all_6_pairs_across_the_lap_end,
##       test_shipped_contact_hits_a_touching_pair_with_invalid_progress
##   Pending push is swept next tick, not written: test_pending_push_moves_the_kart_on_the_next_tick_only
##   Bump cooldown gates the speed loss, max-merge on local contacts (story 023): test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss
##   021 carry-overs: test_closing_speed_adds_support_velocity, test_knock_into_a_wall_is_removed,
##       test_wall_response_uses_world_velocity_while_carried, test_snapshot_after_contact_carries_knock_speed_and_bumped
##   Refusals: test_contact_seams_refuse_outside_their_phase, test_unbuilt_body_refuses_the_contact_accessors
##   Review batch (owner 2026-12-04): E-22 test_crossing_segments_fall_back_to_the_centres_offset,
##       test_coincident_centres_fall_back_to_the_right_axis; QL1 test_three_kart_chain_knocks_follow_the_pre_contact_formula,
##       test_permuted_slots_give_the_same_physical_outcome; QL2 test_cooldown_blocks_at_tick_17_and_clears_at_tick_18;
##       QL3 test_pending_push_cannot_pass_a_wall; QL4 test_oblique_knock_into_a_wall_keeps_its_along_wall_part,
##       test_outward_knock_at_a_wall_is_untouched; QL5 test_vertical_gate_mirror_tall_gate_on_the_higher_slot;
##       QL6 test_bike_head_on_knock_caps_at_22, test_two_bumps_exceed_the_cap_only_together; QL7
##       test_debug_cull_windowed_candidate_count_is_exact, test_debug_cull_permuted_pack_finds_the_same_contacts; QL8
##       test_knock_counts_in_the_closing_speed, test_airborne_kart_ignores_its_stale_support_velocity; QL10
##       test_held_kart_is_skipped, test_separating_pair_is_pushed_but_not_bumped, test_each_kart_uses_its_own_full_impact_speed;
##       engine 1 test_bump_ranges_are_refused_with_the_key_name; budget test_contact_stage_p95_for_12_karts_is_within_budget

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
## Pairs of 4 karts (story 050: the shipped stage tests them all).
const ALL_PAIRS_4: int = 6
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


## Runs the 12-kart pack for one tick with the broadphase on or off. Physical kart k (distance PACK_DISTANCE[k]) sits in slot
## [param perm][k] (identity when empty). Returns per physical kart [pending_push, knock, speed] and the counts.
func _pack_run(broadphase: bool, perm: Array = []) -> Dictionary:
	var count: int = PACK_DISTANCE.size()
	var slot_of: Array = perm if not perm.is_empty() else range(count)
	var roles: PackedInt32Array = PackedInt32Array()
	roles.resize(count)
	var paths: Array = []
	paths.resize(count)
	for k in count:
		roles[slot_of[k]] = RaceLayout.ROLE_LOCAL if k % 3 != 2 else RaceLayout.ROLE_BOT
		paths[slot_of[k]] = KartDataLoader.CART_PATH if k % 2 == 0 else KartDataLoader.BIKE_PATH
	var sim: RaceSim = _make(roles, paths)
	sim.debug_set_broadphase(broadphase)
	var positions: Array[Vector3] = []
	var headings: Array[Vector3] = []
	var velocities: Array[Vector3] = []
	positions.resize(count)
	headings.resize(count)
	velocities.resize(count)
	for k in count:
		positions[slot_of[k]] = Vector3(PACK_LATERAL[k], 0, -PACK_DISTANCE[k])
		headings[slot_of[k]] = Vector3.FORWARD
		velocities[slot_of[k]] = Vector3.FORWARD * (PACK_BASE_SPEED + k)
	_arrange(sim, positions, headings, velocities)
	for k in count:
		sim.debug_write_progress(slot_of[k], RaceLayout.PROG_DISTANCE, PACK_DISTANCE[k])
	sim.step_contact()
	var out: Dictionary = {"candidates": sim.debug_contact_candidates(), "hits": sim.debug_contact_hits(), "rows": []}
	for k in count:
		var body: KartBody = _body(sim, slot_of[k])
		out["rows"].append([body.get_pending_push(), body.get_knock(), body.get_speed()])
	_finish(sim)
	return out


func test_debug_cull_finds_the_same_pairs_as_brute_force_over_12_karts(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_broadphase"), skip_reason := NO_SEAMS) -> void:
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


func test_debug_cull_wraps_at_the_lap_end(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_lap_length"), skip_reason := NO_SEAMS) -> void:
	# Arrange: two touching karts either side of the line (course distances 99 and 1 of a 100 m lap).
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	sim.debug_set_lap_length(LAP_LENGTH)
	sim.debug_set_broadphase(true)  # the debug course-distance cull (story 050: shipped contact tests every pair)
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), Vector3(0, 0, -FAR_DISTANCE)], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD],
			[Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, BEFORE_LINE)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, LAP_LENGTH + AFTER_LINE)
	sim.debug_write_progress(2, RaceLayout.PROG_DISTANCE, FAR_DISTANCE)
	# Act
	sim.step_contact()
	# Assert
	assert_int(sim.debug_contact_candidates()).is_equal(1)
	assert_int(sim.debug_contact_hits()).is_equal(1)
	_finish(sim)


func test_debug_cull_kart_with_invalid_progress_tests_against_all(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_write_progress"), skip_reason := NO_SEAMS) -> void:
	# Arrange: touching in the world, far apart on the course, one with a non-finite distance; a third kart far on the course.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	sim.debug_set_broadphase(true)  # the debug course-distance cull (story 050: shipped contact tests every pair)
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


## Story 050 review (LP F2 / QL G1, 2026-12-13): the shipped default, no broadphase call. Course distances 99, 1 (across the
## line of a 100 m lap), NaN and 50; slots 0 and 1 touch, the others are far in the world.
func test_shipped_contact_tests_all_6_pairs_across_the_lap_end(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_lap_length"), skip_reason := NO_SEAMS) -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	sim.debug_set_lap_length(LAP_LENGTH)
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), Vector3(0, 0, -FAR_DISTANCE), Vector3(0, 0, -FAR_DISTANCE / 2.0)],
			[Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, BEFORE_LINE)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, AFTER_LINE)
	sim.debug_write_progress(2, RaceLayout.PROG_DISTANCE, NAN)
	sim.debug_write_progress(3, RaceLayout.PROG_DISTANCE, FAR_DISTANCE)
	# Act
	sim.step_contact()
	# Assert: every pair is a candidate and the pair across the wrap touches (the only one in reach).
	assert_int(sim.debug_contact_candidates()).is_equal(ALL_PAIRS_4)
	assert_int(sim.debug_contact_hits()).is_equal(1)
	assert_float(_body(sim, 1).get_pending_push().length()).is_greater(0.0)
	_finish(sim)


## Story 050 review (LP F2 / QL G1): shipped default; a touching pair, one kart with a non-finite course distance, and a
## third kart far on the course and in the world.
func test_shipped_contact_hits_a_touching_pair_with_invalid_progress(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_write_progress"), skip_reason := NO_SEAMS) -> void:
	# Arrange
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), Vector3(0, 0, -FAR_DISTANCE)], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD],
			[Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, NAN)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, 0.0)
	sim.debug_write_progress(2, RaceLayout.PROG_DISTANCE, FAR_DISTANCE)
	# Act
	sim.step_contact()
	# Assert: all 3 pairs tested, the touching one hits.
	assert_int(sim.debug_contact_candidates()).is_equal(3)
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


## Revised 2026-12-04 (story 023, owner decision from story 022): local contacts go through the GDD 4.16 max-merge per other slot.
## Tick 0: the middle kart is hit from both sides; each partner is another slot, so both knocks land and the cooldown stops the
## second speed loss. Tick 1: the same three still touch at the same velocities: every new magnitude is below the one already
## felt from that partner, so no knock is added (before story 023 each tick added knock again, up to the cap).
func test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_contact_state"), skip_reason := NO_SEAMS) -> void:
	# Arrange: three carts in a row, the middle one hit from both sides in the same tick.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var positions: Array[Vector3] = [Vector3(-SIDE_GAP, 0, 0), Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)]
	var velocities: Array[Vector3] = [Vector3.RIGHT * SIDE_CLOSING + Vector3.FORWARD * HEAD_ON_SPEED, Vector3.FORWARD * HEAD_ON_SPEED, Vector3.LEFT * SIDE_CLOSING + Vector3.FORWARD * HEAD_ON_SPEED]
	var speeds: Array[float] = [HEAD_ON_SPEED, HEAD_ON_SPEED, HEAD_ON_SPEED]
	_arrange(sim, positions, [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD], velocities)
	# Act: tick 0
	sim.step_contact()
	# Assert: slot 1 lost speed once (pair 0-1), the cooldown runs, and pair 1-2 added only knock; each outer kart took
	# closing x 0.5 x (1 + e) and the pair memory holds it.
	var strength: float = SIDE_CLOSING / cart.bump_full_impact_speed
	var share_knock: float = SIDE_CLOSING * 0.5 * (1.0 + cart.bump_restitution)
	assert_float(_body(sim, 1).get_speed()).is_equal_approx(HEAD_ON_SPEED * (1.0 - cart.bump_speed_loss * strength), TOLERANCE)
	assert_float(_body(sim, 1).get_bump_cooldown()).is_equal_approx(cart.bump_cooldown, TOLERANCE)
	assert_int(sim.debug_contact_hits()).is_equal(2)
	assert_float(_body(sim, 0).get_knock().length()).is_equal_approx(share_knock, TOLERANCE)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(share_knock, TOLERANCE)
	assert_float(_body(sim, 1).get_pair_bump_mag(0)).is_equal_approx(share_knock, TOLERANCE)
	assert_float(_body(sim, 1).get_pair_bump_mag(2)).is_equal_approx(share_knock, TOLERANCE)
	_finish(sim)
	# Act: tick 1, the same contact again (the knocks decayed once in the step and now part the karts a little).
	_to_contact(sim, 1)
	_set_all(sim, positions, velocities, speeds)
	var before: Array[Vector3] = [_body(sim, 0).get_knock(), _body(sim, 1).get_knock(), _body(sim, 2).get_knock()]
	sim.step_contact()
	# Assert: still touching, but no knock added to any kart (max-merge), and no speed loss (cooldown).
	assert_int(sim.debug_contact_hits()).is_equal(2)
	for slot in 3:
		assert_vector(_body(sim, slot).get_knock()).is_equal(before[slot])
	assert_float(_body(sim, 0).get_speed()).is_equal(HEAD_ON_SPEED)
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


# --- Review batch (owner decisions 2026-12-04) ------------------------------------------------------------------------

const SEAMS: StringName = &"debug_set_contact_state"
## QL1 chain: closing speeds of the left and right karts on the middle one (m/s).
const CHAIN_FAST: float = 8.0
const CHAIN_SLOW: float = 5.0
## Physical karts 0 (left), 1 (middle), 2 (right) in slots 2, 0, 1 for the permuted run.
const CHAIN_PERM: Array = [2, 0, 1]
## QL2: the contact ticks either side of the 0.3 s cooldown (18 ticks).
const COOLDOWN_BLOCKED_TICK: int = 17
const COOLDOWN_CLEAR_TICK: int = 18
## QL3: centre distance (m) of the shove into the wall (overlap 1.2 m, 0.6 m each).
const DEEP_GAP: float = 0.5
## Slack (m) below the sweep radius a wall-blocked kart may sit (float rounding of the slide loop).
const WALL_SLACK: float = 1e-3
## QL4 oblique shover offset from the parked kart (m; past the segment ends along Z, so the normal is oblique) and the outward fixture (kart 1 cm off the wall, pressing in at 12 m/s,
## shover behind and along the wall closing at 1 m/s).
const OBLIQUE_DX: float = 1.0
const OBLIQUE_DZ: float = 1.3
const TOUCH_GAP: float = 0.01
const PRESS_SPEED: float = 18.0
const OUTWARD_DX: float = 0.6
const OUTWARD_DZ: float = 2.2
const OUTWARD_CLOSING: float = 1.0
## QL6: twin shovers either side of the target's line (m) and their speed (m/s).
const TWIN_DZ: float = 0.5
## QL6: head-on centre distance (m) for two Bikes (reach 1.2 m, segments 1.3 m long end to end).
const BIKE_HEAD_ON_GAP: float = 2.4
const TWIN_SPEED: float = 15.0
## QL8: height (m) the airborne kart starts at (beyond the ground rays' reach).
const AIR_HEIGHT: float = 10.0
## E-22: the crossing pose (kart 1's centre offset; it heads -X across kart 0's -Z segment).
const CROSS_DX: float = 0.3
const CROSS_DZ: float = 0.2
## Ticks of the budget run and the contact stage budget (architecture.md: 0.2 ms for 12 karts).
const BUDGET_TICKS: int = 300
const BUDGET_USEC: float = 200.0
const P95: float = 0.95
## Engine 1: an out-of-range value per bump key (Kart Physics GDD section 7 ranges).
const BAD_BUMP_VALUES: Dictionary = {
	"bump_half_length": 0.0, "bump_radius": 0.0, "bump_push_mult": 0.0, "bump_full_impact_speed": 0.0,
	"bump_max_height_diff": 0.0, "bump_knock_max": 0.0, "bump_knock_decay": 0.0, "bump_speed_loss": 1.5,
	"bump_restitution": -0.1, "bump_cooldown": -0.1,
}


## Sets the pre-contact state of every slot, with explicit speeds.
func _set_all(sim: RaceSim, positions: Array[Vector3], velocities: Array[Vector3], speeds: Array[float]) -> void:
	for slot in positions.size():
		sim.debug_set_contact_state(slot, positions[slot], velocities[slot], speeds[slot], Vector3.ZERO)


func _place_all(sim: RaceSim, positions: Array[Vector3], headings: Array[Vector3]) -> void:
	for slot in positions.size():
		sim.place(slot, _pose(positions[slot], headings[slot]))


func _e(path: String) -> float:
	return _stats(path).bump_restitution


## The three-kart chain with physical kart k in slot perm[k]; returns per physical kart [knock, pending_push].
func _chain(perm: Array, paths: Array) -> Array:
	var slot_paths: Array = [null, null, null]
	var pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var physical_pos: Array[Vector3] = [Vector3(-SIDE_GAP, 0, 0), Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)]
	var physical_vel: Array[Vector3] = [Vector3.RIGHT * CHAIN_FAST, Vector3.ZERO, Vector3.LEFT * CHAIN_SLOW]
	for k in 3:
		slot_paths[perm[k]] = paths[k]
		pos[perm[k]] = physical_pos[k]
		vel[perm[k]] = physical_vel[k]
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), slot_paths)
	_place_all(sim, pos, [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
	_to_contact(sim, 0)
	_set_all(sim, pos, vel, [0.0, 0.0, 0.0])
	sim.step_contact()
	var out: Array = []
	for k in 3:
		out.append([_body(sim, perm[k]).get_knock(), _body(sim, perm[k]).get_pending_push()])
	_finish(sim)
	return out


func test_three_kart_chain_knocks_follow_the_pre_contact_formula(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange / Act: left closes at 8 m/s, right at 5 m/s on a parked middle kart (all carts, slots in physical order).
	var cart: String = KartDataLoader.CART_PATH
	var out: Array = _chain([0, 1, 2], [cart, cart, cart])
	# Assert: every knock is closing x 0.5 x (1 + e) from the pre-contact velocities (the middle kart's knock from pair 0-1
	# must not change pair 1-2's closing speed).
	var k: float = 0.5 * (1.0 + _e(cart))
	assert_vector(out[0][0]).is_equal_approx(Vector3.LEFT * CHAIN_FAST * k, Vector3.ONE * TOLERANCE)
	assert_vector(out[1][0]).is_equal_approx(Vector3.RIGHT * (CHAIN_FAST - CHAIN_SLOW) * k, Vector3.ONE * TOLERANCE)
	assert_vector(out[2][0]).is_equal_approx(Vector3.RIGHT * CHAIN_SLOW * k, Vector3.ONE * TOLERANCE)


func test_permuted_slots_give_the_same_physical_outcome(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: cart, bike, cart; once in physical slot order, once permuted.
	var paths: Array = [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH, KartDataLoader.CART_PATH]
	# Act
	var ordered: Array = _chain([0, 1, 2], paths)
	var permuted: Array = _chain(CHAIN_PERM, paths)
	# Assert: each physical kart takes the same knock and the same push whatever its slot.
	for k in 3:
		assert_vector(permuted[k][0]).is_equal_approx(ordered[k][0], Vector3.ONE * TOLERANCE)
		assert_vector(permuted[k][1]).is_equal_approx(ordered[k][1], Vector3.ONE * TOLERANCE)


func test_cooldown_blocks_at_tick_17_and_clears_at_tick_18(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 is bumped at tick 0 by slot 1 (its 0.3 s cooldown starts), at tick 17 by slot 2 and at tick 18 by slot 3
	# (fresh partners from the -X side, so no partner carries knock); every other tick the partners are far away.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var forward: Vector3 = Vector3.FORWARD * HEAD_ON_SPEED
	var vel: Array[Vector3] = [forward, forward + Vector3.LEFT * SIDE_CLOSING, forward + Vector3.RIGHT * SIDE_CLOSING, forward + Vector3.RIGHT * SIDE_CLOSING]
	var speeds: Array[float] = [HEAD_ON_SPEED, HEAD_ON_SPEED, HEAD_ON_SPEED, HEAD_ON_SPEED]
	var parked: Array[Vector3] = [Vector3.ZERO, Vector3(0, 0, -FAR_DISTANCE), Vector3(0, 0, FAR_DISTANCE), Vector3(FAR_DISTANCE, 0, 0)]
	_place_all(sim, parked, [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
	for tick in COOLDOWN_CLEAR_TICK + 1:
		_to_contact(sim, tick)
		var pos: Array[Vector3] = parked.duplicate()
		if tick == 0:
			pos[1] = Vector3(SIDE_GAP, 0, 0)
		elif tick == COOLDOWN_BLOCKED_TICK:
			pos[2] = Vector3(-SIDE_GAP, 0, 0)
		elif tick == COOLDOWN_CLEAR_TICK:
			pos[3] = Vector3(-SIDE_GAP, 0, 0)
		_set_all(sim, pos, vel, speeds)
		# Slot 0's own pre-contact knock (left from earlier bumps) is part of the closing speed: n = +X here.
		var closing: float = _body(sim, 0).get_knock().x - SIDE_CLOSING
		sim.step_contact()
		var speed_after: float = _body(sim, 0).get_speed()
		_finish(sim)
		# Assert
		if tick == COOLDOWN_BLOCKED_TICK:
			assert_int(sim.debug_contact_hits()).is_equal(1)
			assert_float(speed_after).is_equal(HEAD_ON_SPEED)
			assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)
		elif tick == COOLDOWN_CLEAR_TICK:
			var strength: float = clampf(-closing / cart.bump_full_impact_speed, 0.0, 1.0)
			assert_float(strength).is_greater(0.0)
			assert_float(speed_after).is_equal_approx(HEAD_ON_SPEED * (1.0 - cart.bump_speed_loss * strength), TOLERANCE)
			assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)


func test_pending_push_cannot_pass_a_wall(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 parked 0.2 m off the x = 0 wall, slot 1 overlapping it deeply: a 0.6 m push toward the wall.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH], _query(Fixtures.ground_with_x_wall()))
	_arrange(sim, [Vector3(WALL_PARK_X, 0, 0), Vector3(WALL_PARK_X + DEEP_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	sim.step_contact()
	assert_float(-_body(sim, 0).get_pending_push().x).is_greater(WALL_PARK_X - _stats(KartDataLoader.CART_PATH).radius)
	_finish(sim)
	# Act: the push is swept with the next motion.
	_to_contact(sim, 1)
	# Assert: the wall stops it: the sphere stays outside the wall.
	assert_float(_body(sim, 0).get_position().x).is_greater_equal(_stats(KartDataLoader.CART_PATH).radius - WALL_SLACK)
	sim.step_contact()
	_finish(sim)


func test_oblique_knock_into_a_wall_keeps_its_along_wall_part(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: an oblique shove (toward -X and -Z) on a kart parked 0.2 m off the x = 0 wall.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH], _query(Fixtures.ground_with_x_wall()))
	var a: Vector3 = Vector3(WALL_PARK_X, 0, 0)
	var b: Vector3 = a + Vector3(OBLIQUE_DX, 0, OBLIQUE_DZ)
	_arrange(sim, [a, b], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, (a - b).normalized() * SIDE_CLOSING])
	sim.step_contact()
	var k0: Vector3 = _body(sim, 0).get_knock()
	assert_float(k0.x).is_less(0.0)
	assert_float(k0.z).is_less(0.0)
	_finish(sim)
	# Act
	_to_contact(sim, 1)
	# Assert: only the into-wall part went; the along-wall part decayed as usual.
	var decay: float = exp(-_stats(KartDataLoader.CART_PATH).bump_knock_decay * DT)
	assert_bool(_body(sim, 0).has_wall_contact()).is_true()
	assert_float(_body(sim, 0).get_knock().x).is_equal_approx(0.0, TOLERANCE)
	assert_float(_body(sim, 0).get_knock().z).is_equal_approx(k0.z * decay, TOLERANCE)
	sim.step_contact()
	_finish(sim)


func test_outward_knock_at_a_wall_is_untouched(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 1 cm off the wall pressing into it; slot 1 behind it along the wall gives it a knock away from the wall.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH], _query(Fixtures.ground_with_x_wall()))
	var a: Vector3 = Vector3(_stats(KartDataLoader.CART_PATH).radius + TOUCH_GAP, 0, 0)
	var b: Vector3 = a + Vector3(-OUTWARD_DX, 0, -OUTWARD_DZ)
	_place_all(sim, [a, b + Vector3.RIGHT * FAR_DISTANCE], [Vector3.FORWARD, Vector3.FORWARD])
	_to_contact(sim, 0)
	_set_all(sim, [a, b], [Vector3.LEFT * PRESS_SPEED, (a - b).normalized() * OUTWARD_CLOSING], [0.0, 0.0])
	sim.step_contact()
	var k0: Vector3 = _body(sim, 0).get_knock()
	assert_float(k0.x).is_greater(0.0)
	_finish(sim)
	# Act
	_to_contact(sim, 1)
	# Assert: the kart touched the wall and its outward knock only decayed.
	var decay: float = exp(-_stats(KartDataLoader.CART_PATH).bump_knock_decay * DT)
	assert_bool(_body(sim, 0).has_wall_contact()).is_true()
	assert_float(_body(sim, 0).get_knock().x).is_equal_approx(k0.x * decay, TOLERANCE)
	sim.step_contact()
	_finish(sim)


func test_vertical_gate_mirror_tall_gate_on_the_higher_slot(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.BIKE_PATH, KartDataLoader.CART_PATH], null,
			{1: {"bump_max_height_diff": TALL_GATE}})
	_arrange(sim, [Vector3.ZERO, Vector3(GATE_LATERAL, TALL_SEPARATION, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.ZERO])
	sim.step_contact()
	assert_int(sim.debug_contact_hits()).is_equal(0)
	_finish(sim)


func test_bike_head_on_knock_caps_at_22(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.BIKE_PATH, KartDataLoader.BIKE_PATH])
	var bike: VehicleStats = _stats(KartDataLoader.BIKE_PATH)
	_arrange(sim, [Vector3.ZERO, Vector3(0, 0, -BIKE_HEAD_ON_GAP)], [Vector3.FORWARD, Vector3.BACK],
			[Vector3.FORWARD * HEAD_ON_SPEED, Vector3.BACK * HEAD_ON_SPEED])
	sim.step_contact()
	# 40 x 0.5 x 1.7 = 34 > 22: capped at the Bike's own bump_knock_max.
	assert_float(_body(sim, 0).get_knock().length()).is_equal_approx(bike.bump_knock_max, TOLERANCE)
	assert_float(_body(sim, 1).get_knock().length()).is_equal_approx(bike.bump_knock_max, TOLERANCE)
	_finish(sim)


## Target cart at the origin hit by the shovers at +-TWIN_DZ behind it on -X; returns the target's knock.
func _twin_knock(shovers: int) -> Vector3:
	var roles: PackedInt32Array = PackedInt32Array()
	var paths: Array = []
	var pos: Array[Vector3] = [Vector3.ZERO]
	var vel: Array[Vector3] = [Vector3.ZERO]
	var speeds: Array[float] = [0.0]
	for i in shovers + 1:
		roles.append(RaceLayout.ROLE_LOCAL)
		paths.append(KartDataLoader.CART_PATH)
	for i in shovers:
		pos.append(Vector3(-SIDE_GAP, 0, TWIN_DZ if i == 0 else -TWIN_DZ))
		vel.append(Vector3.RIGHT * TWIN_SPEED)
		speeds.append(0.0)
	var sim: RaceSim = _make(roles, paths)
	var headings: Array[Vector3] = []
	for i in pos.size():
		headings.append(Vector3.FORWARD)
	_place_all(sim, pos, headings)
	_to_contact(sim, 0)
	_set_all(sim, pos, vel, speeds)
	sim.step_contact()
	var knock: Vector3 = _body(sim, 0).get_knock()
	_finish(sim)
	return knock


func test_two_bumps_exceed_the_cap_only_together(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var cap: float = _stats(KartDataLoader.CART_PATH).bump_knock_max
	var single: Vector3 = _twin_knock(1)
	var twin: Vector3 = _twin_knock(2)
	assert_float(single.length()).is_less(cap)
	assert_float(2.0 * single.x).is_greater(cap)
	assert_float(twin.length()).is_equal_approx(cap, TOLERANCE)


func test_debug_cull_windowed_candidate_count_is_exact(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_broadphase"), skip_reason := NO_SEAMS) -> void:
	# Arrange: the expected candidates are the pairs within the window on course distance.
	var expected: int = 0
	for i in PACK_DISTANCE.size():
		for j in range(i + 1, PACK_DISTANCE.size()):
			expected += 1 if absf(PACK_DISTANCE[j] - PACK_DISTANCE[i]) <= WINDOW_WITH_CART else 0
	# Act
	var windowed: Dictionary = _pack_run(true)
	# Assert
	assert_int(windowed["candidates"]).is_equal(expected)


func test_debug_cull_permuted_pack_finds_the_same_contacts(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_set_broadphase"), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot order reversed against course order.
	var perm: Array = []
	for k in PACK_DISTANCE.size():
		perm.append(PACK_DISTANCE.size() - 1 - k)
	# Act
	var ordered: Dictionary = _pack_run(true)
	var permuted: Dictionary = _pack_run(true, perm)
	var brute: Dictionary = _pack_run(false, perm)
	# Assert: the same candidates and hits, and the same pushes and knocks per physical kart (pair order differs, so speeds,
	# gated by the cooldown order, are not compared).
	assert_int(permuted["candidates"]).is_equal(ordered["candidates"])
	assert_int(permuted["hits"]).is_equal(brute["hits"])
	assert_int(permuted["hits"]).is_equal(ordered["hits"])
	for k in PACK_DISTANCE.size():
		assert_vector(permuted["rows"][k][0]).is_equal_approx(ordered["rows"][k][0], Vector3.ONE * TOLERANCE)
		assert_vector(permuted["rows"][k][1]).is_equal_approx(ordered["rows"][k][1], Vector3.ONE * TOLERANCE)


func test_knock_counts_in_the_closing_speed(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0 knocks slot 0 toward -X; tick 1 parks slot 2 on its -X side with slot 0's velocity zero.
	var sim: RaceSim = _make(PackedInt32Array([0, 0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var far: Vector3 = Vector3(0, 0, -FAR_DISTANCE)
	_place_all(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), far], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
	_to_contact(sim, 0)
	_set_all(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0), far], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING, Vector3.ZERO], [0.0, 0.0, 0.0])
	sim.step_contact()
	_finish(sim)
	_to_contact(sim, 1)
	_set_all(sim, [Vector3.ZERO, far * 2.0, Vector3(-SIDE_GAP, 0, 0)], [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO], [0.0, 0.0, 0.0])
	var k1: Vector3 = _body(sim, 0).get_knock()
	assert_float(k1.x).is_less(0.0)
	# Act
	sim.step_contact()
	# Assert: slot 2 felt the knock-only closing speed |k1.x| x 0.5 x (1 + e).
	assert_float(_body(sim, 2).get_knock().length()).is_equal_approx(-k1.x * 0.5 * (1.0 + _e(KartDataLoader.CART_PATH)), TOLERANCE)
	_finish(sim)


func test_airborne_kart_ignores_its_stale_support_velocity(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 0 starts high and is airborne after its step; its support velocity is set but must not count.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_place_all(sim, [Vector3(0, AIR_HEIGHT, 0), Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD])
	_to_contact(sim, 0)
	assert_bool(_body(sim, 0).is_grounded()).is_false()
	sim.debug_set_contact_state(0, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.RIGHT * SUPPORT_SPEED)
	sim.debug_set_contact_state(1, Vector3(SIDE_GAP, 0, 0), Vector3.ZERO, 0.0, Vector3.ZERO)
	# Act
	sim.step_contact()
	# Assert: in contact (pushed) but not closing: no knock.
	assert_int(sim.debug_contact_hits()).is_equal(1)
	assert_vector(_body(sim, 1).get_knock()).is_equal(Vector3.ZERO)
	_finish(sim)


func test_held_kart_is_skipped(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	sim.hold(1 << 1)
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [Vector3.ZERO, Vector3.LEFT * SIDE_CLOSING])
	sim.step_contact()
	assert_int(sim.debug_contact_candidates()).is_equal(0)
	assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)
	_finish(sim)


func test_separating_pair_is_pushed_but_not_bumped(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var forward: Vector3 = Vector3.FORWARD * HEAD_ON_SPEED
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [forward, forward + Vector3.RIGHT * SIDE_CLOSING])
	var speed_b: float = _body(sim, 1).get_speed()
	sim.step_contact()
	assert_float(_body(sim, 0).get_pending_push().length()).is_greater(0.0)
	assert_vector(_body(sim, 0).get_knock()).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_speed()).is_equal(HEAD_ON_SPEED)
	assert_float(_body(sim, 1).get_speed()).is_equal(speed_b)
	_finish(sim)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)


func test_each_kart_uses_its_own_full_impact_speed(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 1's bump_full_impact_speed is doubled (fixture), so its strength halves.
	var cart: VehicleStats = _stats(KartDataLoader.CART_PATH)
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH], null,
			{1: {"bump_full_impact_speed": 2.0 * cart.bump_full_impact_speed}})
	var forward: Vector3 = Vector3.FORWARD * HEAD_ON_SPEED
	_arrange(sim, [Vector3.ZERO, Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD, Vector3.FORWARD], [forward, forward + Vector3.LEFT * SIDE_CLOSING])
	var speed_a: float = _body(sim, 0).get_speed()
	var speed_b: float = _body(sim, 1).get_speed()
	sim.step_contact()
	var strength_a: float = SIDE_CLOSING / cart.bump_full_impact_speed
	assert_float(_body(sim, 0).get_speed()).is_equal_approx(speed_a * (1.0 - cart.bump_speed_loss * strength_a), TOLERANCE)
	assert_float(_body(sim, 1).get_speed()).is_equal_approx(speed_b * (1.0 - cart.bump_speed_loss * strength_a * 0.5), TOLERANCE)
	_finish(sim)


func test_crossing_segments_fall_back_to_the_centres_offset(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: slot 1 heads -X across slot 0's -Z segment, centres distinct: the closest-point distance is 0.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	var b: Vector3 = Vector3(CROSS_DX, 0, CROSS_DZ)
	_arrange(sim, [Vector3.ZERO, b], [Vector3.FORWARD, Vector3.LEFT], [Vector3.ZERO, Vector3.ZERO])
	# Act
	sim.step_contact()
	# Assert: a finite push along the centres' offset (a - b), normalised.
	var push: Vector3 = _body(sim, 0).get_pending_push()
	assert_bool(push.is_finite()).is_true()
	assert_vector(push.normalized()).is_equal_approx((Vector3.ZERO - b).normalized(), Vector3.ONE * TOLERANCE)
	_finish(sim)


func test_coincident_centres_fall_back_to_the_right_axis(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: both centres at the origin, crossing headings.
	var sim: RaceSim = _make(PackedInt32Array([0, 0]), [KartDataLoader.CART_PATH, KartDataLoader.CART_PATH])
	_arrange(sim, [Vector3.ZERO, Vector3.ZERO], [Vector3.FORWARD, Vector3.LEFT], [Vector3.ZERO, Vector3.ZERO])
	# Act
	sim.step_contact()
	# Assert: kart 0's right axis (heading -Z: +X), finite and unit.
	var push: Vector3 = _body(sim, 0).get_pending_push()
	assert_bool(push.is_finite()).is_true()
	assert_vector(push.normalized()).is_equal_approx(Vector3.RIGHT, Vector3.ONE * TOLERANCE)
	_finish(sim)


func test_bump_ranges_are_refused_with_the_key_name() -> void:
	for key: String in BAD_BUMP_VALUES:
		# Arrange
		var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
		var vehicle: Dictionary = packed["vehicle"]
		vehicle[key] = BAD_BUMP_VALUES[key]
		# Act
		var problem: String = KartBody.validate_packed(packed)
		# Assert
		assert_str(problem).override_failure_message("%s = %s was not refused" % [key, BAD_BUMP_VALUES[key]]).contains("'%s'" % key)


func test_contact_stage_p95_for_12_karts_is_within_budget(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: the 12-kart pack, re-posed every tick so the contacts happen every tick.
	var count: int = PACK_DISTANCE.size()
	var roles: PackedInt32Array = PackedInt32Array()
	var paths: Array = []
	var pos: Array[Vector3] = []
	var vel: Array[Vector3] = []
	var speeds: Array[float] = []
	var headings: Array[Vector3] = []
	for k in count:
		roles.append(RaceLayout.ROLE_LOCAL)
		paths.append(KartDataLoader.CART_PATH if k % 2 == 0 else KartDataLoader.BIKE_PATH)
		pos.append(Vector3(PACK_LATERAL[k], 0, -PACK_DISTANCE[k]))
		vel.append(Vector3.FORWARD * (PACK_BASE_SPEED + k))
		speeds.append(PACK_BASE_SPEED + k)
		headings.append(Vector3.FORWARD)
	var sim: RaceSim = _make(roles, paths)
	_place_all(sim, pos, headings)
	var samples: Array[float] = []
	# Act
	for tick in BUDGET_TICKS:
		_to_contact(sim, tick)
		_set_all(sim, pos, vel, speeds)
		for k in count:
			sim.debug_write_progress(k, RaceLayout.PROG_DISTANCE, PACK_DISTANCE[k])
		sim.step_contact()
		_finish(sim)
		samples.append(sim.stage_usec()[RaceLayout.STAGE_STEP_CONTACT])
	samples.sort()
	var p95: float = samples[int(P95 * (samples.size() - 1))]
	print("CONTACT_STAGE_USEC p50=%.2f p95=%.2f max=%.2f ticks=%d karts=%d" % [samples[samples.size() / 2], p95, samples[-1], BUDGET_TICKS, count])
	# Assert
	assert_float(p95).is_less(BUDGET_USEC)
