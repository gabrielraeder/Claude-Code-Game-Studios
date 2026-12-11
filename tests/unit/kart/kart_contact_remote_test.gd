extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 023: kart-vs-kart contact against remote karts, bump events, max-merge, FROZEN mode and the teleport drop
## (ADR-0003 sections 7 and 8; ADR-0007 section 3 stages 2 and 6; GDD kart-physics 3.1.11, 3.1.13, 4.14 to 4.16, E-21, E-25,
## E-26; Kart Physics AC-22, AC-23, AC-24 and the ADR-0003 Validation Criteria on frozen mode, the teleport drop,
## contact_eligible and the remote broadphase key). Everything goes through RaceSim: contact and events depend on tick order.
## Remote poses come in through `set_remote`; `debug_set_remote_sample` stands in for story 046's RemoteKartView sample (the
## distance at the drawn pose and the sampled record's tick), and `debug_set_contact_state` sets exact local pre-contact state.
##
## Criteria -> tests:
##   Local vs remote (AC-22): test_local_vs_remote_local_takes_full_separation_and_only_its_knock_share,
##       test_local_vs_remote_produces_exactly_one_knock_event_for_the_remote_owner, test_pair_of_two_remote_karts_is_skipped,
##       test_separating_local_vs_remote_pair_is_pushed_but_sends_no_event, test_emitted_knock_row_replays_into_apply_events_of_the_owner
##   Max-merge (AC-23): test_max_merge_3_locally_then_5_by_event_adds_5_not_8_not_3, test_pair_memory_is_clear_after_bump_cooldown,
##       test_event_below_the_pair_memory_adds_no_knock (and, local pairs, kart_contact_local_test
##       test_second_bump_inside_cooldown_adds_knock_but_no_speed_loss)
##   Bump ordering (AC-24): test_local_contact_reduced_speed_is_read_by_the_next_drive_and_bumped_is_in_the_snapshot,
##       test_received_bump_reduced_speed_is_read_by_the_drive_and_bumped_is_in_the_snapshot
##   Freeze and eligibility (ADR-0003 Validation Criteria): test_frozen_body_runs_no_queries_and_holds_zero_speed,
##       test_frozen_kart_is_excluded_from_contact, test_frozen_body_drops_received_bumps,
##       test_received_bump_older_than_last_teleport_tick_is_dropped, test_contact_eligible_zero_removes_the_kart_from_every_pair,
##       test_remote_without_a_contact_shape_takes_no_part, test_remote_broadphase_key_is_the_distance_at_the_drawn_pose,
##       test_remote_without_a_sample_is_tested_against_every_kart
##   Refusals: test_apply_events_refuses_malformed_knock_rows, test_story_023_seams_refuse_outside_their_phase_and_slot,
##       test_unbuilt_body_refuses_the_story_023_accessors
##   Revise (2026-12-04 reviews): lower-slot remote test_remote_on_the_lower_slot_gives_the_local_full_separation_and_one_event;
##       per-kart values test_local_cart_vs_remote_bike_event_uses_the_bikes_own_values; max-merge edges
##       test_equal_magnitude_event_adds_nothing_and_does_not_extend_the_memory, test_zero_impulse_event_leaves_knock_zero_and_finite,
##       test_place_clears_the_pair_memory, test_event_path_memory_and_speed_loss_cooldown_boundaries,
##       test_local_contact_memory_blocks_an_event_until_its_window_ends, test_bump_cooldown_zero_keeps_no_pair_memory;
##       drops and refusals test_held_slot_drops_a_received_bump, test_valid_row_followed_by_a_bad_row_leaves_row_0_unapplied,
##       test_emitted_pose_tick_is_clamped_into_the_event_tick_range (and the LP1 / LP2 rows of the malformed-rows test)

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

const NO_SEAMS: String = "this DLL binds no debug_ seams (the release DLL)"
const SEAMS: StringName = &"debug_set_remote_sample"
## AC-23's magnitudes (the point of the test, so literals): 3 locally, then 5 by event from the same slot.
const MERGE_LOCAL: float = 3.0
const MERGE_EVENT: float = 5.0
## Side-by-side lateral distance (m): two carts (bump_radius 0.85 each, reach 1.7) overlap by 0.5 m.
const SIDE_GAP: float = 1.2
const CART_REACH: float = 1.7
## Closing speed (m/s) of the side contacts and the forward speed (m/s) of the bump-ordering tests.
const SIDE_CLOSING: float = 8.0
const FORWARD_SPEED: float = 20.0
## A course distance or a position far outside any contact (m).
const FAR: float = 50.0
## The remote record tick the stand-in sample reports in the event test: two ticks behind the detector's tick.
const DETECT_TICK: int = 3
const POSE_TICK: int = 1
## Drawn-pose distance and latest-snapshot distance of the broadphase key test (the window is 4.7 m with a cart).
const DRAWN_DISTANCE: float = 1.0
const LATEST_DISTANCE: float = 7.0
## Ticks of the pair memory test: the contact tick, then the last tick inside the 0.3 s (18-tick) window and the first after it.
const MEMORY_BLOCKED_TICK: int = 17
const MEMORY_CLEAR_TICK: int = 18
## Ticks of the teleport test: the kart is placed after this tick, so the teleport tick is the next one.
const TELEPORT_AFTER_TICK: int = 4
## KNOCK pose ticks are refused outside [0, 2^24) (race_layout.h EVENT_TICK_LIMIT, native only): the exact number is the point.
const EVENT_TICK_LIMIT: int = 1 << 24
## An impulse component far beyond any bump, still a finite float (its squared length overflows a float).
const HOSTILE_IMPULSE: float = 3e38
## The event tick of the event-path memory test (N): blocked at N + 17, clear at N + 18 (the 0.3 s, 18-tick window).
const EVENT_TICK: int = 1
const WINDOW_TICKS: int = 18
const TOLERANCE: float = 1e-4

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


# --- helpers --------------------------------------------------------------------------------------------------------

func _query() -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.flat_ground())
	assert_str(checked.problem).override_failure_message("fixture query refused: %s" % checked.problem).is_empty()
	if checked.query != null:
		_queries.append(checked.query)
	return checked.query


## A body sim of carts for [param roles]. A remote slot gets the cart's packed vehicle (its contact shape) unless
## [param shapeless] lists it (null entry). [param packed_by_slot] replaces a slot's packed vehicle (slot -> Dictionary).
func _make(roles: PackedInt32Array, shapeless: Array = [], packed_by_slot: Dictionary = {}) -> RaceSim:
	var setup: Dictionary = setup_for(roles, 8)
	var vehicle: Dictionary = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()
	var vehicles: Array = []
	for slot in roles.size():
		if packed_by_slot.has(slot):
			vehicles.append(packed_by_slot[slot])
			continue
		vehicles.append(null if roles[slot] == RaceLayout.ROLE_REMOTE and shapeless.has(slot) else vehicle)
	setup["slot_vehicles"] = vehicles
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = DriveFixtures.packed(KartDataLoader.CART_PATH)["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = _query()
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	for slot in roles.size():
		if roles[slot] != RaceLayout.ROLE_REMOTE:
			sim.place(slot, _pose(Vector3(float(slot) * FAR, 0.0, 0.0)))
	return sim


func _pose(position: Vector3) -> PackedFloat32Array:
	var b: Basis = Fixtures.pose_basis(Vector3.UP, Vector3.FORWARD)
	return PackedFloat32Array([position.x, position.y, position.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z])


## Remote rows (REMOTE_STRIDE each, slot order of the remote slots): heading -Z, at [param positions] with [param velocities].
func _remote_rows(positions: Array[Vector3], velocities: Array[Vector3]) -> PackedFloat32Array:
	var rows: PackedFloat32Array = PackedFloat32Array()
	var b: Basis = Fixtures.pose_basis(Vector3.UP, Vector3.FORWARD)
	for i in positions.size():
		var p: Vector3 = positions[i]
		var v: Vector3 = velocities[i]
		rows.append_array(PackedFloat32Array([p.x, p.y, p.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, v.x, v.y, v.z, v.length()]))
	return rows


## One KNOCK event (header and payload) for slot [param to] from slot [param from].
func _knock(to: int, impulse: Vector3, strength: float, from: int, pose_tick: int) -> Array:
	var payload: PackedFloat32Array = PackedFloat32Array()
	payload.resize(RaceLayout.EVENT_PAYLOAD_KNOCK)
	payload[RaceLayout.EVENT_KNOCK_X] = impulse.x
	payload[RaceLayout.EVENT_KNOCK_Y] = impulse.y
	payload[RaceLayout.EVENT_KNOCK_Z] = impulse.z
	payload[RaceLayout.EVENT_KNOCK_STRENGTH] = strength
	payload[RaceLayout.EVENT_KNOCK_FROM] = float(from)
	payload[RaceLayout.EVENT_KNOCK_TICK] = float(pose_tick)
	return [PackedInt32Array([to, RaceLayout.EVENT_KIND_KNOCK, 0]), payload]


## Opens tick [param tick], applies [param event] ([] for none), drives with [param rows] (zero rows when empty) and steps.
func _open(sim: RaceSim, tick: int, event: Array = [], rows: PackedFloat32Array = PackedFloat32Array()) -> void:
	_begin(sim, tick, event)
	_step(sim, rows)


## Stages 1 and 2 only: a received event is applied, and the body still holds it undecayed (no step yet).
func _begin(sim: RaceSim, tick: int, event: Array = []) -> void:
	sim.begin_tick(tick)
	if event.is_empty():
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	else:
		sim.apply_events(event[0], event[1])


## Stages 3 and 4.
func _step(sim: RaceSim, rows: PackedFloat32Array = PackedFloat32Array()) -> void:
	sim.step_drive(rows if rows.size() > 0 else driver_rows(sim.local_slot_count()))
	sim.step_bodies()


func _finish(sim: RaceSim) -> void:
	sim.step_progress_items_hazards()
	sim.end_tick()


## A whole tick with no contact: the remote rows far away and not contact-eligible.
func _quiet_tick(sim: RaceSim, tick: int, event: Array = []) -> void:
	_open(sim, tick, event)
	var remote: int = sim.slot_count() - sim.local_slot_count()
	var far: Array[Vector3] = []
	var still: Array[Vector3] = []
	for i in remote:
		far.append(Vector3(0, 0, FAR * float(i + 2)))
		still.append(Vector3.ZERO)
	sim.set_remote(_remote_rows(far, still), 0)
	sim.step_contact()
	_finish(sim)


func _body(sim: RaceSim, slot: int) -> KartBody:
	return sim.debug_body(slot)


func _cart() -> VehicleStats:
	return KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)


## The knock share factor of a cart-cart pair: share (equal push weights) x (1 + bump_restitution).
func _knock_factor() -> float:
	var cart: VehicleStats = _cart()
	var share: float = cart.bump_push_mult / (cart.bump_push_mult + cart.bump_push_mult)
	return share * (1.0 + cart.bump_restitution)


## The local slot 0 at the origin with [param velocity] (speed = |velocity| along -Z), set between set_remote and step_contact.
func _set_local(sim: RaceSim, velocity: Vector3, speed: float) -> void:
	sim.debug_set_contact_state(0, Vector3.ZERO, velocity, speed, Vector3.ZERO)


## Event row [param index] of the last completed tick: [slot, kind, payload floats].
func _event(sim: RaceSim, index: int) -> Array:
	var heads: PackedInt32Array = sim.event_headers()
	var payload: PackedFloat32Array = sim.event_payload()
	var base: int = index * RaceLayout.EVENT_HEADER_STRIDE
	var at: int = heads[base + RaceLayout.EVENT_PAYLOAD_OFFSET]
	return [heads[base + RaceLayout.EVENT_SLOT], heads[base + RaceLayout.EVENT_KIND], payload.slice(at, at + RaceLayout.EVENT_PAYLOAD_KNOCK)]


# --- Local vs remote (AC-22) ------------------------------------------------------------------------------------------

func test_local_vs_remote_local_takes_full_separation_and_only_its_knock_share(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: local cart (slot 0) at rest at the origin; remote cart (slot 1) 1.2 m to +X closing at 8 m/s.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(sim, DETECT_TICK)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, POSE_TICK)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	# Assert: the whole 0.5 m overlap in the local pending_push (pointing away from the remote kart), and only the local share
	# of the knock: 8 x 0.5 x (1 + e) toward -X.
	assert_int(sim.debug_contact_hits()).is_equal(1)
	var push: Vector3 = _body(sim, 0).get_pending_push()
	assert_float(push.length()).is_equal_approx(CART_REACH - SIDE_GAP, TOLERANCE)
	assert_float(push.x).is_less(0.0)
	assert_vector(_body(sim, 0).get_knock()).is_equal_approx(Vector3.LEFT * SIDE_CLOSING * _knock_factor(), Vector3.ONE * TOLERANCE)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(SIDE_CLOSING * _knock_factor(), TOLERANCE)
	_finish(sim)


func test_local_vs_remote_produces_exactly_one_knock_event_for_the_remote_owner(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: the same contact; the remote pose was sampled from its record of tick POSE_TICK.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	var cart: VehicleStats = _cart()
	_open(sim, DETECT_TICK)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, POSE_TICK)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: one KNOCK row for slot 1: its knock share (+X, its own restitution), strength 8 / bump_full_impact_speed, from
	# slot 0, and the sampled record's tick (not the detector's tick).
	assert_int(sim.event_count()).is_equal(1)
	var row: Array = _event(sim, 0)
	assert_int(row[0]).is_equal(1)
	assert_int(row[1]).is_equal(RaceLayout.EVENT_KIND_KNOCK)
	var p: PackedFloat32Array = row[2]
	var impulse: Vector3 = Vector3(p[RaceLayout.EVENT_KNOCK_X], p[RaceLayout.EVENT_KNOCK_Y], p[RaceLayout.EVENT_KNOCK_Z])
	assert_vector(impulse).is_equal_approx(Vector3.RIGHT * SIDE_CLOSING * _knock_factor(), Vector3.ONE * TOLERANCE)
	assert_float(p[RaceLayout.EVENT_KNOCK_STRENGTH]).is_equal_approx(SIDE_CLOSING / cart.bump_full_impact_speed, TOLERANCE)
	assert_float(p[RaceLayout.EVENT_KNOCK_FROM]).is_equal(0.0)
	assert_float(p[RaceLayout.EVENT_KNOCK_TICK]).is_equal(float(POSE_TICK))


func test_pair_of_two_remote_karts_is_skipped(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: two contact-eligible remote carts overlapping and closing; the local kart is far away.
	var sim: RaceSim = _make(PackedInt32Array([0, 2, 2]))
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(0, 0, -FAR), Vector3(SIDE_GAP, 0, -FAR)], [Vector3.RIGHT * SIDE_CLOSING, Vector3.LEFT * SIDE_CLOSING]), (1 << 1) | (1 << 2))
	sim.debug_set_remote_sample(1, FAR, 0)
	sim.debug_set_remote_sample(2, FAR, 0)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: the remote pair is never a candidate (GDD E-25), so nothing is resolved and no event goes out. Every other pair
	# is (story 050, owner 2026-12-11: no course-distance cull): the two local-remote pairs, far apart; the remote pair would
	# make it three.
	assert_int(sim.debug_contact_candidates()).is_equal(2)
	assert_int(sim.debug_contact_hits()).is_equal(0)
	assert_int(sim.event_count()).is_equal(0)


func test_separating_local_vs_remote_pair_is_pushed_but_sends_no_event(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: overlapping but moving apart (the remote kart leaves toward +X).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.RIGHT * SIDE_CLOSING]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, 0)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: the separation still goes to the local kart; no knock and no event (knock only when closing, GDD 4.14).
	assert_float(_body(sim, 0).get_pending_push().length()).is_equal_approx(CART_REACH - SIDE_GAP, TOLERANCE)
	assert_vector(_body(sim, 0).get_knock()).is_equal(Vector3.ZERO)
	assert_int(sim.event_count()).is_equal(0)


func test_emitted_knock_row_replays_into_apply_events_of_the_owner(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: PC A (slot 0 local, slot 1 remote) detects the contact and emits the row; PC B owns slot 1 (slot 0 remote there).
	var detector: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(detector, 0)
	detector.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	detector.debug_set_remote_sample(1, 0.0, 0)
	_set_local(detector, Vector3.ZERO, 0.0)
	detector.step_contact()
	_finish(detector)
	var heads: PackedInt32Array = detector.event_headers().slice(0, detector.event_count() * RaceLayout.EVENT_HEADER_STRIDE)
	var payload: PackedFloat32Array = detector.event_payload().slice(0, detector.event_count() * RaceLayout.EVENT_PAYLOAD_KNOCK)
	var owner: RaceSim = _make(PackedInt32Array([2, 0]))
	# Act: the same row, unchanged, into the owner's next tick.
	_begin(owner, 1, [heads, payload])
	# Assert: slot 1 took the impulse the detector computed for it.
	assert_vector(_body(owner, 1).get_knock()).is_equal_approx(Vector3.RIGHT * SIDE_CLOSING * _knock_factor(), Vector3.ONE * TOLERANCE)
	assert_float(_body(owner, 1).get_pair_bump_mag(0)).is_equal_approx(SIDE_CLOSING * _knock_factor(), TOLERANCE)
	_step(owner)
	sim_finish_with_no_remote_contact(owner)


func sim_finish_with_no_remote_contact(sim: RaceSim) -> void:
	sim.set_remote(_remote_rows([Vector3(0, 0, FAR)], [Vector3.ZERO]), 0)
	sim.step_contact()
	_finish(sim)


# --- Max-merge (AC-23) ------------------------------------------------------------------------------------------------

## The closing speed (m/s) that gives a cart-cart local knock of magnitude [param magnitude].
func _closing_for(magnitude: float) -> float:
	return magnitude / _knock_factor()


## Tick [param tick] with the local cart at rest at the origin and the remote cart (slot 1) touching it from +X, closing at
## [param closing]. Returns slot 0's knock just before and just after step_contact.
func _contact_tick(sim: RaceSim, tick: int, closing: float) -> Array[Vector3]:
	_open(sim, tick)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * closing]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, tick)
	_set_local(sim, Vector3.ZERO, 0.0)
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	sim.step_contact()
	var after_knock: Vector3 = _body(sim, 0).get_knock()
	_finish(sim)
	return [before_knock, after_knock]


func test_max_merge_3_locally_then_5_by_event_adds_5_not_8_not_3(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0, the local contact with slot 1 gives knock magnitude 3 (toward -X).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	var local: Array[Vector3] = _contact_tick(sim, 0, _closing_for(MERGE_LOCAL))
	assert_float(local[1].length()).is_equal_approx(MERGE_LOCAL, TOLERANCE)
	# Act: tick 1, slot 1's owner reports the same contact with magnitude 5 along the same direction.
	_begin(sim, 1, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, 1))
	# Assert: right after the event (before any decay) the total added knock is 5: not 8 (both added), not 3 (first wins).
	var knock: Vector3 = _body(sim, 0).get_knock()
	assert_float(knock.length()).is_equal_approx(MERGE_EVENT, TOLERANCE)
	assert_vector(knock).is_equal_approx(Vector3.LEFT * MERGE_EVENT, Vector3.ONE * TOLERANCE)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(MERGE_EVENT, TOLERANCE)
	_step(sim)
	sim_finish_with_no_remote_contact(sim)


func test_event_below_the_pair_memory_adds_no_knock(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0, local knock magnitude 5 from slot 1.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_contact_tick(sim, 0, _closing_for(MERGE_EVENT))
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	# Act: the event from the same slot is smaller (3).
	_begin(sim, 1, _knock(0, Vector3.LEFT * MERGE_LOCAL, 0.5, 1, 1))
	# Assert: nothing added, the memory keeps 5.
	assert_vector(_body(sim, 0).get_knock()).is_equal(before_knock)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(MERGE_EVENT, TOLERANCE)
	_step(sim)
	sim_finish_with_no_remote_contact(sim)


func test_pair_memory_is_clear_after_bump_cooldown(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0, the contact with slot 1 (magnitude 3); then no contact until tick 17.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	var closing: float = _closing_for(MERGE_LOCAL)
	_contact_tick(sim, 0, closing)
	for tick in range(1, MEMORY_BLOCKED_TICK):
		_quiet_tick(sim, tick)
	# Act / Assert: tick 17, still inside the 0.3 s window: the same contact (now a little weaker, the kart's own leftover knock
	# parts it) adds nothing and the memory still holds 3.
	var blocked: Array[Vector3] = _contact_tick(sim, MEMORY_BLOCKED_TICK, closing)
	assert_vector(blocked[1]).is_equal(blocked[0])
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(MERGE_LOCAL, TOLERANCE)
	# Tick 18: the window has run out in this tick's step, so the memory is clear and the contact adds its whole magnitude.
	_open(sim, MEMORY_CLEAR_TICK)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * closing]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, MEMORY_CLEAR_TICK)
	_set_local(sim, Vector3.ZERO, 0.0)
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	sim.step_contact()
	var after_knock: Vector3 = _body(sim, 0).get_knock()
	_finish(sim)
	var m: float = -(before_knock - Vector3.LEFT * closing).dot(Vector3.LEFT) * _knock_factor()
	assert_float(m).is_greater(0.0)
	assert_vector(after_knock - before_knock).is_equal_approx(Vector3.LEFT * m, Vector3.ONE * TOLERANCE)


# --- Bump ordering (AC-24) --------------------------------------------------------------------------------------------

## The DriveState target speed slot 0 computes on tick 1, after tick 0 left its body at [param speed] (heading -Z, moving -Z),
## with no contact and no event: the reference a bumped kart's drive must match.
func _drive_target_from(speed: float) -> float:
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(0, 0, FAR)], [Vector3.ZERO]), 0)
	_set_local(sim, Vector3.FORWARD * speed, speed)
	sim.step_contact()
	_finish(sim)
	_open(sim, 1)
	var target: float = sim.debug_drive(0).get_target_speed()
	sim_finish_with_no_remote_contact(sim)
	return target


func test_local_contact_reduced_speed_is_read_by_the_next_drive_and_bumped_is_in_the_snapshot(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: the local cart at 20 m/s along -Z; the remote cart alongside, closing at 8 m/s from +X.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	var cart: VehicleStats = _cart()
	var reduced: float = FORWARD_SPEED * (1.0 - cart.bump_speed_loss * SIDE_CLOSING / cart.bump_full_impact_speed)
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.FORWARD * FORWARD_SPEED + Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, 0)
	_set_local(sim, Vector3.FORWARD * FORWARD_SPEED, FORWARD_SPEED)
	# Act: tick 0 (contact), then tick 1's drive.
	sim.step_contact()
	_finish(sim)
	# Assert: the end-of-tick snapshot carries the reduced speed, the bumped flag and EV_BUMPED.
	assert_float(sim.snapshot_speed(0)).is_equal_approx(reduced, TOLERANCE)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_EVENTS]) & KartBody.EV_BUMPED).is_equal(KartBody.EV_BUMPED)
	_open(sim, 1)
	var target: float = sim.debug_drive(0).get_target_speed()
	sim_finish_with_no_remote_contact(sim)
	# The next drive() read the reduced speed: it matches a kart that simply had that speed, not one at 20 m/s.
	assert_float(target).is_equal_approx(_drive_target_from(reduced), TOLERANCE)
	assert_float(absf(target - _drive_target_from(FORWARD_SPEED))).is_greater(1.0)
	# And the bit is gone on the tick after (no contact).
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)


func test_received_bump_reduced_speed_is_read_by_the_drive_and_bumped_is_in_the_snapshot(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0 leaves the local cart at 20 m/s with no contact.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	var cart: VehicleStats = _cart()
	var strength: float = SIDE_CLOSING / cart.bump_full_impact_speed
	var reduced: float = FORWARD_SPEED * (1.0 - cart.bump_speed_loss * strength)
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(0, 0, FAR)], [Vector3.ZERO]), 0)
	_set_local(sim, Vector3.FORWARD * FORWARD_SPEED, FORWARD_SPEED)
	sim.step_contact()
	_finish(sim)
	# Act: tick 1 starts with a bump event from slot 1 (applied at stage 2, before this tick's drive).
	_open(sim, 1, _knock(0, Vector3.LEFT * MERGE_LOCAL, strength, 1, 1))
	var target: float = sim.debug_drive(0).get_target_speed()
	sim_finish_with_no_remote_contact(sim)
	# Assert: the drive of the same tick read the reduced speed; the end-of-tick snapshot carries bumped and EV_BUMPED.
	assert_float(target).is_equal_approx(_drive_target_from(reduced), TOLERANCE)
	assert_float(absf(target - _drive_target_from(FORWARD_SPEED))).is_greater(1.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_EVENTS]) & KartBody.EV_BUMPED).is_equal(KartBody.EV_BUMPED)


# --- Freeze, teleport and eligibility (ADR-0003 Validation Criteria) --------------------------------------------------

func test_frozen_body_runs_no_queries_and_holds_zero_speed(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: tick 0 leaves the cart moving with knock and a pending push (a contact), then Fall and Respawn freezes it.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	sim.debug_set_remote_sample(1, 0.0, 0)
	_set_local(sim, Vector3.FORWARD * FORWARD_SPEED, FORWARD_SPEED)
	sim.step_contact()
	_finish(sim)
	assert_float(_body(sim, 0).get_knock().length()).is_greater(0.0)
	sim.debug_set_frozen(0, true)
	var body: KartBody = _body(sim, 0)
	assert_bool(body.is_frozen()).is_true()
	assert_float(body.get_speed()).is_equal(0.0)
	assert_vector(body.get_pending_push()).is_equal(Vector3.ZERO)
	# Act: a full-throttle tick.
	var rows: PackedFloat32Array = driver_rows(1)
	rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	_open(sim, 1, [], rows)
	var calls: int = body.get_collision_calls()
	sim_finish_with_no_remote_contact(sim)
	# Assert: no query ran, speed, velocity, knock and pending push stay zero, and the snapshot of tick 1 is still written.
	assert_int(calls).is_equal(0)
	assert_float(body.get_speed()).is_equal(0.0)
	assert_vector(body.get_velocity()).is_equal(Vector3.ZERO)
	assert_vector(body.get_knock()).is_equal(Vector3.ZERO)
	assert_vector(body.get_pending_push()).is_equal(Vector3.ZERO)
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_float(sim.snapshots()[RaceLayout.SNAP_TICK]).is_equal(1.0)


func test_frozen_kart_is_excluded_from_contact(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: two local carts overlapping and closing; slot 1 is frozen (sinking).
	var sim: RaceSim = _make(PackedInt32Array([0, 0]))
	sim.debug_set_frozen(1, true)
	_open(sim, 0)
	sim.set_remote(PackedFloat32Array(), 0)
	sim.debug_set_contact_state(0, Vector3.ZERO, Vector3.RIGHT * SIDE_CLOSING, SIDE_CLOSING, Vector3.ZERO)
	sim.debug_set_contact_state(1, Vector3(SIDE_GAP, 0, 0), Vector3.ZERO, 0.0, Vector3.ZERO)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: no pair at all; neither kart is pushed or knocked.
	assert_int(sim.debug_contact_candidates()).is_equal(0)
	assert_int(sim.debug_contact_hits()).is_equal(0)
	assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)
	assert_vector(_body(sim, 1).get_knock()).is_equal(Vector3.ZERO)


func test_frozen_body_drops_received_bumps(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: a frozen local cart.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_quiet_tick(sim, 0)
	sim.debug_set_frozen(0, true)
	# Act: a bump arrives (a pose after the last teleport).
	_begin(sim, 1, _knock(0, Vector3.LEFT * MERGE_EVENT, 1.0, 1, 1))
	var knock: Vector3 = _body(sim, 0).get_knock()
	_step(sim)
	sim_finish_with_no_remote_contact(sim)
	# Assert: dropped: no knock, no pair memory, no speed change and no bumped bit.
	assert_vector(knock).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	assert_float(_body(sim, 0).get_speed()).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)


func test_received_bump_older_than_last_teleport_tick_is_dropped(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: ticks 0 to 4, then a respawn (place) between ticks 4 and 5: the teleport tick is 5.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	for tick in TELEPORT_AFTER_TICK + 1:
		_quiet_tick(sim, tick)
	sim.place(0, _pose(Vector3.ZERO))
	assert_int(_body(sim, 0).get_last_teleport_tick()).is_equal(TELEPORT_AFTER_TICK + 1)
	# Act: tick 5 receives a bump detected against the pose of tick 4 (before the respawn).
	_begin(sim, TELEPORT_AFTER_TICK + 1, _knock(0, Vector3.LEFT * MERGE_EVENT, 1.0, 1, TELEPORT_AFTER_TICK))
	var dropped: Vector3 = _body(sim, 0).get_knock()
	_step(sim)
	sim_finish_with_no_remote_contact(sim)
	# Assert: dropped.
	assert_vector(dropped).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)
	# Act: tick 6 receives one detected against the pose of tick 5 (the teleport tick itself: after the respawn).
	_begin(sim, TELEPORT_AFTER_TICK + 2, _knock(0, Vector3.LEFT * MERGE_EVENT, 1.0, 1, TELEPORT_AFTER_TICK + 1))
	var applied: Vector3 = _body(sim, 0).get_knock()
	_step(sim)
	sim_finish_with_no_remote_contact(sim)
	# Assert: applied in full.
	assert_vector(applied).is_equal_approx(Vector3.LEFT * MERGE_EVENT, Vector3.ONE * TOLERANCE)


func test_contact_eligible_zero_removes_the_kart_from_every_pair(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: local A (slot 0) at x 0 and local B (slot 2) at x 2.4 close on the remote R (slot 1) at x 1.2 between them; A and
	# B do not touch each other. STALE, EMPTY and over-extrapolated all reach native as the same mask bit 0.
	for eligible: bool in [false, true]:
		var sim: RaceSim = _make(PackedInt32Array([0, 2, 0]))
		_open(sim, 0)
		sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.ZERO]), (1 << 1) if eligible else 0)
		sim.debug_set_remote_sample(1, 0.0, 0)
		sim.debug_set_contact_state(0, Vector3.ZERO, Vector3.RIGHT * SIDE_CLOSING, SIDE_CLOSING, Vector3.ZERO)
		sim.debug_set_contact_state(2, Vector3(2.0 * SIDE_GAP, 0, 0), Vector3.LEFT * SIDE_CLOSING, SIDE_CLOSING, Vector3.ZERO)
		# Act
		sim.step_contact()
		_finish(sim)
		# Assert: mask 0: R is in no pair (A-B is the only candidate and does not touch); mask 1: both pairs and two events.
		if eligible:
			assert_int(sim.debug_contact_hits()).is_equal(2)
			assert_int(sim.event_count()).is_equal(2)
			assert_int(sim.snapshot_flags(1) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE)
		else:
			assert_int(sim.debug_contact_candidates()).is_equal(1)
			assert_int(sim.debug_contact_hits()).is_equal(0)
			assert_int(sim.event_count()).is_equal(0)
			assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)
			assert_vector(_body(sim, 2).get_pending_push()).is_equal(Vector3.ZERO)
			assert_int(sim.snapshot_flags(1) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(0)


func test_remote_without_a_contact_shape_takes_no_part(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: the remote slot's setup entry was null (owner decision 2026-12-04: no shape, no contact), and it is eligible.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]), [1])
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert
	assert_int(sim.debug_contact_candidates()).is_equal(0)
	assert_int(sim.event_count()).is_equal(0)
	assert_vector(_body(sim, 0).get_pending_push()).is_equal(Vector3.ZERO)


func test_remote_broadphase_key_is_the_distance_at_the_drawn_pose(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange / Act / Assert, twice: the progress of record (the latest snapshot's distance) and the sample at the drawn pose
	# disagree; the local kart's key is 0 and the window is 4.7 m.
	for drawn_close: bool in [true, false]:
		var sim: RaceSim = _make(PackedInt32Array([0, 2]))
		sim.debug_set_broadphase(true)  # the debug course-distance cull (story 050: shipped contact tests every pair)
		_open(sim, 0)
		sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
		sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, LATEST_DISTANCE if drawn_close else DRAWN_DISTANCE)
		sim.debug_set_remote_sample(1, DRAWN_DISTANCE if drawn_close else LATEST_DISTANCE, 0)
		_set_local(sim, Vector3.ZERO, 0.0)
		sim.step_contact()
		_finish(sim)
		# The pair is a candidate exactly when the drawn-pose distance is inside the window.
		assert_int(sim.debug_contact_candidates()).is_equal(1 if drawn_close else 0)
		assert_int(sim.debug_contact_hits()).is_equal(1 if drawn_close else 0)


func test_remote_without_a_sample_is_tested_against_every_kart(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: no sample this tick (until story 046 supplies one): the key is unknown, so the remote kart is tested against all,
	# even with a progress of record far outside the window.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_open(sim, 0)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
	sim.debug_write_progress(1, RaceLayout.PROG_DISTANCE, FAR)
	_set_local(sim, Vector3.ZERO, 0.0)
	# Act
	sim.step_contact()
	_finish(sim)
	# Assert: found, and its event carries this tick as the pose tick.
	assert_int(sim.debug_contact_hits()).is_equal(1)
	assert_int(sim.event_count()).is_equal(1)
	assert_float(_event(sim, 0)[2][RaceLayout.EVENT_KNOCK_TICK]).is_equal(0.0)


# --- Refusals ---------------------------------------------------------------------------------------------------------

func test_apply_events_refuses_malformed_knock_rows(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	sim.begin_tick(0)
	var cases: Array = [
		[_knock(0, Vector3.LEFT, 0.5, 0, 0), "not another slot"],
		[_knock(0, Vector3.LEFT, 0.5, 2, 0), "not another slot"],
		[_knock(0, Vector3.LEFT, 1.5, 1, 0), "strength"],
		[_knock(1, Vector3.LEFT, 0.5, 0, 0), "no body"],
		[_knock(0, Vector3(NAN, 0, 0), 0.5, 1, 0), "non-finite"],
	]
	var base: Array = _knock(0, Vector3.LEFT, 0.5, 1, 0)
	var half_tick: PackedFloat32Array = (base[1] as PackedFloat32Array).duplicate()
	half_tick[RaceLayout.EVENT_KNOCK_TICK] = 0.5
	cases.append([[base[0], half_tick], "tick is not a whole number"])
	var half_from: PackedFloat32Array = (base[1] as PackedFloat32Array).duplicate()
	half_from[RaceLayout.EVENT_KNOCK_FROM] = 0.5
	cases.append([[base[0], half_from], "not another slot"])
	# Revise: negative strength, from -1, the tick range (LP2, checked before the int64 cast) and a hostile impulse (LP1).
	cases.append([_knock(0, Vector3.LEFT, -0.5, 1, 0), "strength"])
	cases.append([_knock(0, Vector3.LEFT, 0.5, -1, 0), "not another slot"])
	cases.append([_knock(0, Vector3.LEFT, 0.5, 1, -1), "outside [0, 2^24)"])
	cases.append([_knock(0, Vector3.LEFT, 0.5, 1, EVENT_TICK_LIMIT), "outside [0, 2^24)"])
	cases.append([_knock(0, Vector3(HOSTILE_IMPULSE, 0, 0), 0.5, 1, 0), "impulse is longer"])
	for c: Array in cases:
		var event: Array = c[0]
		refuses_unchanged(sim, func() -> void: sim.apply_events(event[0], event[1]), c[1])
	assert_vector(_body(sim, 0).get_knock()).is_equal(Vector3.ZERO)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(driver_rows(1))
	sim.step_bodies()
	sim_finish_with_no_remote_contact(sim)


func test_story_023_seams_refuse_outside_their_phase_and_slot(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	refuses(func() -> void: sim.debug_set_remote_sample(1, 0.0, 0), "between set_remote and step_contact")
	refuses(func() -> void: sim.debug_set_frozen(1, true), "no body")
	_open(sim, 0)
	refuses(func() -> void: sim.debug_set_frozen(0, true), "between end_tick")
	sim.set_remote(_remote_rows([Vector3(0, 0, FAR)], [Vector3.ZERO]), 0)
	refuses(func() -> void: sim.debug_set_remote_sample(0, 0.0, 0), "not remote")
	sim.step_contact()
	_finish(sim)
	assert_bool(_body(sim, 0).is_frozen()).is_false()


func test_unbuilt_body_refuses_the_story_023_accessors() -> void:
	var body: KartBody = KartBody.new()
	refuses(func() -> void: body.get_pair_bump_mag(0), "not built")
	refuses(func() -> void: body.get_last_teleport_tick(), "not built")
	refuses(func() -> void: body.set_frozen(true), "not built")
	refuses(func() -> void: body.is_frozen(), "not built")


# --- Revise 2026-12-04 (LP, QL and engine reviews) ----------------------------------------------------------------------

## The packed cart with its bump_cooldown set to [param cooldown].
func _cart_packed_with_cooldown(cooldown: float) -> Dictionary:
	var packed: Dictionary = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()
	packed["bump_cooldown"] = cooldown
	return packed


## Whole tick [param tick] with [param event] and no remote contact; returns slot 0's knock right after apply_events.
func _event_tick(sim: RaceSim, tick: int, event: Array) -> Vector3:
	_begin(sim, tick, event)
	var knock: Vector3 = _body(sim, 0).get_knock()
	_step(sim)
	sim_finish_with_no_remote_contact(sim)
	return knock


func _impulse_of(row: Array) -> Vector3:
	var p: PackedFloat32Array = row[2]
	return Vector3(p[RaceLayout.EVENT_KNOCK_X], p[RaceLayout.EVENT_KNOCK_Y], p[RaceLayout.EVENT_KNOCK_Z])


func test_remote_on_the_lower_slot_gives_the_local_full_separation_and_one_event(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G1): roles [remote, local]: the pair is (a = remote slot 0, b = local slot 1), the mirror of the other tests. The
	# remote cart is 1.2 m to +X closing at 8 m/s; the local cart is at rest at the origin. n points from b to a (+X).
	var sim: RaceSim = _make(PackedInt32Array([2, 0]))
	var cart: VehicleStats = _cart()
	_open(sim, DETECT_TICK)
	sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 0)
	sim.debug_set_remote_sample(0, 0.0, POSE_TICK)
	sim.debug_set_contact_state(1, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO)
	# Act
	sim.step_contact()
	# Assert: GDD 4.14 with b local: the whole 0.5 m overlap pushes the local kart toward -X, and its knock is its own share,
	# 8 x 0.5 x (1 + 0.4) = 5.6 toward -X, remembered against slot 0.
	assert_int(sim.debug_contact_hits()).is_equal(1)
	assert_vector(_body(sim, 1).get_pending_push()).is_equal_approx(Vector3.LEFT * (CART_REACH - SIDE_GAP), Vector3.ONE * TOLERANCE)
	assert_vector(_body(sim, 1).get_knock()).is_equal_approx(Vector3.LEFT * SIDE_CLOSING * _knock_factor(), Vector3.ONE * TOLERANCE)
	assert_float(_body(sim, 1).get_pair_bump_mag(0)).is_equal_approx(SIDE_CLOSING * _knock_factor(), TOLERANCE)
	_finish(sim)
	# One KNOCK row to slot 0 from slot 1: the remote's share +X 5.6, strength 8 / 10, and the sampled record's tick (1), not
	# the detector's tick (3).
	assert_int(sim.event_count()).is_equal(1)
	var row: Array = _event(sim, 0)
	assert_int(row[0]).is_equal(0)
	assert_int(row[1]).is_equal(RaceLayout.EVENT_KIND_KNOCK)
	var p: PackedFloat32Array = row[2]
	assert_vector(_impulse_of(row)).is_equal_approx(Vector3.RIGHT * SIDE_CLOSING * _knock_factor(), Vector3.ONE * TOLERANCE)
	assert_float(p[RaceLayout.EVENT_KNOCK_STRENGTH]).is_equal_approx(SIDE_CLOSING / cart.bump_full_impact_speed, TOLERANCE)
	assert_float(p[RaceLayout.EVENT_KNOCK_FROM]).is_equal(1.0)
	assert_float(p[RaceLayout.EVENT_KNOCK_TICK]).is_equal(float(POSE_TICK))


func test_local_cart_vs_remote_bike_event_uses_the_bikes_own_values(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G2, GDD 4.14 per-kart table): a local cart and a remote war bike, in both slot orders. The bike's contact shape
	# comes from its own setup entry; the shares come from the push weights; each kart's knock uses its own restitution and
	# strength its own bump_full_impact_speed.
	var cart: VehicleStats = _cart()
	var bike: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)
	var bike_packed: Dictionary = bike.pack_native()
	var local_share: float = bike.bump_push_mult / (cart.bump_push_mult + bike.bump_push_mult)
	var local_knock: float = SIDE_CLOSING * local_share * (1.0 + cart.bump_restitution)
	var bike_knock: float = SIDE_CLOSING * (1.0 - local_share) * (1.0 + bike.bump_restitution)
	var overlap: float = cart.bump_radius + bike.bump_radius - SIDE_GAP
	for remote_slot: int in [1, 0]:
		var local_slot: int = 1 - remote_slot
		var roles: PackedInt32Array = PackedInt32Array([0, 0])
		roles[remote_slot] = RaceLayout.ROLE_REMOTE
		var sim: RaceSim = _make(roles, [], {remote_slot: bike_packed})
		_open(sim, DETECT_TICK)
		sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << remote_slot)
		sim.debug_set_remote_sample(remote_slot, 0.0, POSE_TICK)
		sim.debug_set_contact_state(local_slot, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO)
		# Act
		sim.step_contact()
		# Assert: the local cart, full separation over the cart + bike reach, and its own share with its own restitution.
		var body: KartBody = _body(sim, local_slot)
		assert_vector(body.get_pending_push()).override_failure_message("push, remote slot %d" % remote_slot).is_equal_approx(Vector3.LEFT * overlap, Vector3.ONE * TOLERANCE)
		assert_vector(body.get_knock()).override_failure_message("local knock, remote slot %d" % remote_slot).is_equal_approx(Vector3.LEFT * local_knock, Vector3.ONE * TOLERANCE)
		_finish(sim)
		# The event: the bike's share with the bike's restitution, strength over the bike's full-impact speed.
		assert_int(sim.event_count()).is_equal(1)
		var row: Array = _event(sim, 0)
		assert_int(row[0]).is_equal(remote_slot)
		assert_vector(_impulse_of(row)).override_failure_message("event impulse, remote slot %d" % remote_slot).is_equal_approx(Vector3.RIGHT * bike_knock, Vector3.ONE * TOLERANCE)
		var p: PackedFloat32Array = row[2]
		assert_float(p[RaceLayout.EVENT_KNOCK_STRENGTH]).is_equal_approx(SIDE_CLOSING / bike.bump_full_impact_speed, TOLERANCE)
		assert_float(p[RaceLayout.EVENT_KNOCK_FROM]).is_equal(float(local_slot))


func test_equal_magnitude_event_adds_nothing_and_does_not_extend_the_memory(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G3): tick 1, a bump of magnitude 5 from slot 1.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_quiet_tick(sim, 0)
	var first: Vector3 = _event_tick(sim, EVENT_TICK, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, EVENT_TICK))
	assert_vector(first).is_equal_approx(Vector3.LEFT * MERGE_EVENT, Vector3.ONE * TOLERANCE)
	for tick in range(EVENT_TICK + 1, 10):
		_quiet_tick(sim, tick)
	# Act: tick 10, the same magnitude again (m == already).
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	var again: Vector3 = _event_tick(sim, 10, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, 10))
	# Assert: nothing added; the memory still holds 5.
	assert_vector(again).is_equal(before_knock)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(MERGE_EVENT, TOLERANCE)
	# And the window was not restarted by it: it still ends 18 ticks after tick 1, so tick 19 adds the whole 5.
	for tick in range(11, EVENT_TICK + WINDOW_TICKS):
		_quiet_tick(sim, tick)
	before_knock = _body(sim, 0).get_knock()
	var late: Vector3 = _event_tick(sim, EVENT_TICK + WINDOW_TICKS, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, EVENT_TICK + WINDOW_TICKS))
	assert_vector(late - before_knock).is_equal_approx(Vector3.LEFT * MERGE_EVENT, Vector3.ONE * TOLERANCE)


func test_zero_impulse_event_leaves_knock_zero_and_finite(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G3): a kart with no knock and an empty pair memory.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_quiet_tick(sim, 0)
	# Act: a bump with a zero impulse (m = 0 = already: no division by m).
	var knock: Vector3 = _event_tick(sim, 1, _knock(0, Vector3.ZERO, 0.5, 1, 1))
	# Assert
	assert_bool(knock.is_finite()).is_true()
	assert_vector(knock).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	assert_bool(_body(sim, 0).get_position().is_finite()).is_true()


func test_place_clears_the_pair_memory(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G4): tick 0, a local contact of magnitude 3 with slot 1; then a respawn (place).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_contact_tick(sim, 0, _closing_for(MERGE_LOCAL))
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal_approx(MERGE_LOCAL, TOLERANCE)
	sim.place(0, _pose(Vector3.ZERO))
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	# Act: tick 1, the same magnitude 3 from slot 1 by event (a pose after the teleport).
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	var after_knock: Vector3 = _event_tick(sim, 1, _knock(0, Vector3.LEFT * MERGE_LOCAL, 0.5, 1, 1))
	# Assert: added in full (the memory of the pre-respawn contact is gone).
	assert_vector(after_knock - before_knock).is_equal_approx(Vector3.LEFT * MERGE_LOCAL, Vector3.ONE * TOLERANCE)


func test_event_path_memory_and_speed_loss_cooldown_boundaries(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G5): a bump of magnitude 5 from slot 1 at tick N.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_quiet_tick(sim, 0)
	_event_tick(sim, EVENT_TICK, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, EVENT_TICK))
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)
	for tick in range(EVENT_TICK + 1, EVENT_TICK + WINDOW_TICKS - 1):
		_quiet_tick(sim, tick)
	# Act / Assert: tick N + 17, the same bump: still inside the window, so no knock and no speed loss (no bumped bit).
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	var blocked: Vector3 = _event_tick(sim, EVENT_TICK + WINDOW_TICKS - 1, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, EVENT_TICK + WINDOW_TICKS - 1))
	assert_vector(blocked).is_equal(before_knock)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)
	# Tick N + 18: both windows have run out: the whole 5 and the speed loss (bumped).
	before_knock = _body(sim, 0).get_knock()
	var clear: Vector3 = _event_tick(sim, EVENT_TICK + WINDOW_TICKS, _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, EVENT_TICK + WINDOW_TICKS))
	assert_vector(clear - before_knock).is_equal_approx(Vector3.LEFT * MERGE_EVENT, Vector3.ONE * TOLERANCE)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)


func test_local_contact_memory_blocks_an_event_until_its_window_ends(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G5): tick 0, a local contact with slot 1 (magnitude 5, stage 6: its windows start aging on tick 1).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_contact_tick(sim, 0, _closing_for(MERGE_EVENT))
	for tick in range(1, WINDOW_TICKS):
		_quiet_tick(sim, tick)
	# Act / Assert: tick 18, an event of magnitude 3 from slot 1: blocked (memory 5) and no speed loss.
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	var blocked: Vector3 = _event_tick(sim, WINDOW_TICKS, _knock(0, Vector3.LEFT * MERGE_LOCAL, 0.5, 1, WINDOW_TICKS))
	assert_vector(blocked).is_equal(before_knock)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)
	# Tick 19: clear: the whole 3 and the speed loss.
	before_knock = _body(sim, 0).get_knock()
	var clear: Vector3 = _event_tick(sim, WINDOW_TICKS + 1, _knock(0, Vector3.LEFT * MERGE_LOCAL, 0.5, 1, WINDOW_TICKS + 1))
	assert_vector(clear - before_knock).is_equal_approx(Vector3.LEFT * MERGE_LOCAL, Vector3.ONE * TOLERANCE)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(RaceLayout.SNAP_FLAG_BUMPED)


func test_bump_cooldown_zero_keeps_no_pair_memory(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange: the local cart's bump_cooldown is 0 (a valid value: a zero-length window).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]), [], {0: _cart_packed_with_cooldown(0.0)})
	# Act: tick 0, a local contact of magnitude 3 with slot 1.
	var local: Array[Vector3] = _contact_tick(sim, 0, _closing_for(MERGE_LOCAL))
	# Assert: the knock is added but nothing is remembered (a timer of 0 would never age an entry out).
	assert_float(local[1].length()).is_equal_approx(MERGE_LOCAL, TOLERANCE)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	# And tick 1's event of the same magnitude from the same slot is added in full.
	var before_knock: Vector3 = _body(sim, 0).get_knock()
	var after_knock: Vector3 = _event_tick(sim, 1, _knock(0, Vector3.LEFT * MERGE_LOCAL, 0.5, 1, 1))
	assert_vector(after_knock - before_knock).is_equal_approx(Vector3.LEFT * MERGE_LOCAL, Vector3.ONE * TOLERANCE)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)


func test_held_slot_drops_a_received_bump(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G6): slot 0 is held from tick 1 (held karts sit out of contact).
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	_quiet_tick(sim, 0)
	sim.hold(1 << 0)
	# Act: a bump for slot 0 arrives.
	var knock: Vector3 = _event_tick(sim, 1, _knock(0, Vector3.LEFT * MERGE_EVENT, 1.0, 1, 1))
	# Assert: dropped: no knock, no memory, no bumped bit.
	assert_vector(knock).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)


func test_valid_row_followed_by_a_bad_row_leaves_row_0_unapplied(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange (G6): row 0 a valid bump for slot 0, row 1 the same with strength 1.5.
	var sim: RaceSim = _make(PackedInt32Array([0, 2]))
	sim.begin_tick(0)
	var good: Array = _knock(0, Vector3.LEFT * MERGE_EVENT, 0.5, 1, 0)
	var bad: Array = _knock(0, Vector3.LEFT * MERGE_EVENT, 1.5, 1, 0)
	var heads: PackedInt32Array = PackedInt32Array([0, RaceLayout.EVENT_KIND_KNOCK, 0, 0, RaceLayout.EVENT_KIND_KNOCK, RaceLayout.EVENT_PAYLOAD_KNOCK])
	var payload: PackedFloat32Array = (good[1] as PackedFloat32Array).duplicate()
	payload.append_array(bad[1])
	# Act / Assert: the whole call is refused, and row 0 was not applied either.
	refuses_unchanged(sim, func() -> void: sim.apply_events(heads, payload), "strength")
	assert_vector(_body(sim, 0).get_knock()).is_equal(Vector3.ZERO)
	assert_float(_body(sim, 0).get_pair_bump_mag(1)).is_equal(0.0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	_step(sim)
	sim_finish_with_no_remote_contact(sim)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_BUMPED).is_equal(0)


func test_emitted_pose_tick_is_clamped_into_the_event_tick_range(do_skip := not ClassDB.class_has_method(&"RaceSim", SEAMS), skip_reason := NO_SEAMS) -> void:
	# Arrange / Act / Assert (LP2, producer side): a sampled pose tick below 0 or at/after 2^24 is emitted clamped into
	# [0, 2^24 - 1], so the receiver never refuses a row this side emits.
	for c: Array in [[-5, 0.0], [EVENT_TICK_LIMIT + 5, float(EVENT_TICK_LIMIT - 1)]]:
		var sim: RaceSim = _make(PackedInt32Array([0, 2]))
		_open(sim, 0)
		sim.set_remote(_remote_rows([Vector3(SIDE_GAP, 0, 0)], [Vector3.LEFT * SIDE_CLOSING]), 1 << 1)
		sim.debug_set_remote_sample(1, 0.0, c[0])
		_set_local(sim, Vector3.ZERO, 0.0)
		sim.step_contact()
		_finish(sim)
		assert_int(sim.event_count()).is_equal(1)
		assert_float(_event(sim, 0)[2][RaceLayout.EVENT_KNOCK_TICK]).is_equal(c[1])
