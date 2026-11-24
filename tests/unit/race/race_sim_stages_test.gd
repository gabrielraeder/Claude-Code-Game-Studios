extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 068, criteria "The eight stages", "Order asserted", "Slot roles" and "Race flow calls"
## (ADR-0007 section 3). One negative test per stage for the order; the same suite is run once on the release-optimised
## DLL (tools/build_native.sh --bench) as the release-build evidence. Tests that read a debug_* seam skip themselves on
## a DLL that binds none (the release DLL), see has_seams().

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## local, bot, remote, local, remote
const ROLES: PackedInt32Array = [0, 1, 2, 0, 2]
## An identity pose at (1, 2, 3): position, then basis columns.
const POSE: PackedFloat32Array = [1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1]

var _sims: Array[RaceSim] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()


## True when the loaded RaceSim exposes its debug_* seams (the debug DLL; the release DLL binds none).
func has_seams() -> bool:
	return ClassDB.class_has_method(&"RaceSim", &"debug_emit_event")


func _make(roles: PackedInt32Array = ROLES) -> RaceSim:
	var sim: RaceSim = RaceSim.create(setup_for(roles))
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


func _local(sim: RaceSim) -> int:
	return sim.local_slot_count()


func _remote(sim: RaceSim) -> int:
	return sim.slot_count() - sim.local_slot_count() - _bots(sim)


func _bots(sim: RaceSim) -> int:
	var n: int = 0
	for role: int in sim.slot_roles():
		n += 1 if role == RaceLayout.ROLE_BOT else 0
	return n


## Calls stage [param stage] (0..7) with valid arguments.
func _call_stage(sim: RaceSim, stage: int, tick: int = 0) -> void:
	match stage:
		RaceLayout.STAGE_BEGIN_TICK: sim.begin_tick(tick)
		RaceLayout.STAGE_APPLY_EVENTS: sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		RaceLayout.STAGE_STEP_DRIVE: sim.step_drive(driver_rows(_local(sim)))
		RaceLayout.STAGE_STEP_BODIES: sim.step_bodies()
		RaceLayout.STAGE_SET_REMOTE: sim.set_remote(remote_rows(_remote(sim)), 0)
		RaceLayout.STAGE_STEP_CONTACT: sim.step_contact()
		RaceLayout.STAGE_PROGRESS_ITEMS_HAZARDS: sim.step_progress_items_hazards()
		RaceLayout.STAGE_END_TICK: sim.end_tick()


func _run_stages(sim: RaceSim, from: int, to: int, tick: int = 0) -> void:
	for stage in range(from, to + 1):
		_call_stage(sim, stage, tick)


func _tick(sim: RaceSim, tick: int) -> void:
	_run_stages(sim, 0, 7, tick)


func test_full_tick_runs_all_eight_stages_and_records_time() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 3)
	assert_int(sim.tick()).is_equal(3)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(3)
	assert_int(sim.stage_usec().size()).is_equal(8)


func test_begin_tick_computes_time_from_the_tick_in_native_code() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(90)
	assert_float(sim.tick_time()).is_equal(90.0 / 60.0)
	assert_float(sim.tick_time()).is_equal(1.5)


func test_negative_tick_is_refused() -> void:
	var sim: RaceSim = _make()
	refuses_unchanged(sim, func() -> void: sim.begin_tick(-1), "must not be negative")
	assert_int(sim.tick()).is_equal(-1)


func test_repeated_or_lower_tick_is_refused_before_any_state_changes() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 5)
	refuses_unchanged(sim, func() -> void: sim.begin_tick(5), "greater than the last tick")
	refuses_unchanged(sim, func() -> void: sim.begin_tick(3), "greater than the last tick")
	assert_int(sim.tick()).is_equal(5)
	# The refused calls left the sim between ticks: a higher tick starts normally, and a gap in the numbers is fine.
	_tick(sim, 9)
	assert_int(sim.tick()).is_equal(9)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(9)


## Each stage called before its turn (from the between-ticks state; begin_tick twice) is refused with the whole readable
## state unchanged (snapshots, progress, events, timers), and the tick then completes normally.
func test_stage_out_of_order_is_refused_and_state_is_unchanged(stage: int, test_parameters := [[0], [1], [2], [3], [4], [5], [6], [7]]) -> void:
	var sim: RaceSim = _make()
	if stage == RaceLayout.STAGE_BEGIN_TICK:
		sim.begin_tick(0)
	refuses_unchanged(sim, func() -> void: _call_stage(sim, stage, 1), "out of order")
	# The sequence still completes from where it was.
	_run_stages(sim, 1 if stage == RaceLayout.STAGE_BEGIN_TICK else 0, 7)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(0)


## Skipping a stage is refused too: the call after the next one, with the tick part way through.
func test_stage_skipped_is_refused(stage: int, test_parameters := [[1], [2], [3], [4], [5], [6], [7]]) -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, stage - 2)
	refuses_unchanged(sim, func() -> void: _call_stage(sim, stage), "out of order")
	_run_stages(sim, stage - 1, 7)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(0)


func test_stage_cannot_repeat_within_a_tick() -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, 3)
	refuses_unchanged(sim, func() -> void: sim.step_bodies(), "out of order")


## A refused stage leaves the tick open at that stage (finish-or-retry): the same stage can be retried with valid input.
func test_refused_stage_with_bad_input_can_be_retried_to_finish_the_tick() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	refuses_unchanged(sim, func() -> void: sim.step_drive(driver_rows(1)), "wrong row count")
	sim.step_drive(driver_rows(_local(sim)))
	_run_stages(sim, 3, 7)
	assert_int(sim.tick()).is_equal(0)


func test_apply_events_refuses_a_malformed_row_and_changes_nothing() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	var ok_headers: PackedInt32Array = [0, RaceLayout.EVENT_KIND_PICKUP, 0]
	refuses_unchanged(sim, func() -> void: sim.apply_events(PackedInt32Array([0, 1]), PackedFloat32Array([1.0])), "whole rows")
	refuses_unchanged(sim, func() -> void: sim.apply_events(PackedInt32Array([9, RaceLayout.EVENT_KIND_PICKUP, 0]), PackedFloat32Array([1.0])), "slot out of range")
	refuses_unchanged(sim, func() -> void: sim.apply_events(PackedInt32Array([0, 99, 0]), PackedFloat32Array([1.0])), "unknown kind")
	refuses_unchanged(sim, func() -> void: sim.apply_events(PackedInt32Array([0, RaceLayout.EVENT_KIND_KNOCK, 0]), PackedFloat32Array([1.0])), "past the payload")
	sim.apply_events(ok_headers, PackedFloat32Array([3.0]))
	sim.step_drive(driver_rows(_local(sim)))


func test_apply_events_refuses_a_full_capacity_pass_back_of_an_output_pair() -> void:
	# Engine A7: an output pair passed back whole has zero rows, and kind 0 is unknown, so it is refused loudly.
	var sim: RaceSim = _make()
	_tick(sim, 0)
	sim.begin_tick(1)
	refuses_unchanged(sim, func() -> void: sim.apply_events(sim.event_headers(), sim.event_payload()), "unknown kind")


func test_step_drive_refuses_a_wrong_row_count_or_width() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	refuses_unchanged(sim, func() -> void: sim.step_drive(driver_rows(1)), "wrong row count")
	refuses_unchanged(sim, func() -> void: sim.step_drive(driver_rows(3)), "wrong row count")
	refuses_unchanged(sim, func() -> void: sim.step_drive(PackedFloat32Array()), "wrong row count")
	refuses_unchanged(sim, func() -> void: sim.step_drive(PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])), "wrong row width")
	refuses_unchanged(sim, func() -> void: sim.step_drive(PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), "wrong row width")
	sim.step_drive(driver_rows(2))
	if has_seams():
		assert_int(sim.debug_drive_rows(0)).is_equal(1)
		assert_int(sim.debug_drive_rows(3)).is_equal(1)


func test_step_drive_refuses_a_non_finite_driver_value_and_changes_nothing(column: int, bad: float, test_parameters := [
	[RaceLayout.DRIVER_STEER, NAN], [RaceLayout.DRIVER_THROTTLE, INF], [RaceLayout.DRIVER_ITEM_USE, -INF]]) -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	var rows: PackedFloat32Array = driver_rows(2)
	rows[RaceLayout.DRIVER_STRIDE + column] = bad
	refuses_unchanged(sim, func() -> void: sim.step_drive(rows), "non-finite")
	if has_seams():
		assert_int(sim.debug_drive_rows(0)).is_equal(0)
		assert_int(sim.debug_drive_rows(3)).is_equal(0)
	# The stage is still open: valid rows finish the tick.
	sim.step_drive(driver_rows(2))
	_run_stages(sim, 3, 7)
	assert_int(sim.tick()).is_equal(0)


func test_bot_slots_take_native_decisions_and_remote_slots_have_no_body() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	if has_seams():
		assert_int(sim.debug_bot_decisions(1)).is_equal(1)
		assert_int(sim.debug_integrated(1)).is_equal(1)
		assert_int(sim.debug_drive_rows(1)).is_equal(0)
		for remote_slot: int in [2, 4]:
			assert_int(sim.debug_integrated(remote_slot)).is_equal(0)
			assert_int(sim.debug_drive_rows(remote_slot)).is_equal(0)
	refuses_unchanged(sim, func() -> void: sim.place(2, POSE), "no body")


func test_set_remote_copies_the_poses_and_keeps_no_reference() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(driver_rows(2))
	sim.step_bodies()
	var rows: PackedFloat32Array = remote_rows(2)
	rows[RaceLayout.SNAP_POS] = 5.0
	rows[RaceLayout.REMOTE_STRIDE + RaceLayout.SNAP_POS + 2] = -7.0
	var rows_copy: PackedFloat32Array = rows.duplicate()
	sim.set_remote(rows, 0)
	# The call did not write through its argument (hold a copy and compare).
	assert_array(rows).is_equal(rows_copy)
	# Overwrite the caller's array after the call: native must hold its own copy.
	rows.fill(99.0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()
	assert_vector(sim.snapshot_position(2)).is_equal(Vector3(5, 0, 0))
	assert_vector(sim.snapshot_position(4)).is_equal(Vector3(0, 0, -7))
	assert_bool(sim.snapshot_basis(2).is_equal_approx(Basis.IDENTITY)).is_true()


## Hold a copy of every input array, call, compare: no stage writes through its packed argument, and a write by the
## caller after the call changes nothing native has (apply_events, step_drive, set_remote and place).
func test_inputs_are_not_written_through_and_not_kept_by_apply_events_step_drive_set_remote_and_place() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	var headers: PackedInt32Array = [0, RaceLayout.EVENT_KIND_PICKUP, 0, 3, RaceLayout.EVENT_KIND_ITEM_HIT, 1]
	var payload: PackedFloat32Array = [4.0, 6.0, 2.0]
	var headers_copy: PackedInt32Array = headers.duplicate()
	var payload_copy: PackedFloat32Array = payload.duplicate()
	sim.apply_events(headers, payload)
	assert_array(headers).is_equal(headers_copy)
	assert_array(payload).is_equal(payload_copy)
	var drive: PackedFloat32Array = driver_rows(2, 0.5)
	var drive_copy: PackedFloat32Array = drive.duplicate()
	sim.step_drive(drive)
	assert_array(drive).is_equal(drive_copy)
	sim.step_bodies()
	var remote: PackedFloat32Array = remote_rows(2)
	remote[0] = 2.0
	var remote_copy: PackedFloat32Array = remote.duplicate()
	sim.set_remote(remote, 0)
	assert_array(remote).is_equal(remote_copy)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()
	assert_vector(sim.snapshot_position(2)).is_equal(Vector3(2, 0, 0))
	var pose: PackedFloat32Array = POSE.duplicate()
	var pose_copy: PackedFloat32Array = pose.duplicate()
	sim.place(0, pose)
	assert_array(pose).is_equal(pose_copy)
	# Caller writes after the calls change nothing native holds.
	var snaps_before: PackedFloat32Array = sim.snapshots().duplicate()
	headers.fill(77)
	payload.fill(77.0)
	drive.fill(77.0)
	remote.fill(77.0)
	pose.fill(77.0)
	assert_array(sim.snapshots()).is_equal(snaps_before)
	_tick(sim, 1)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3(1, 2, 3))


## A kept reference would keep the caller's data alive after the caller drops it. The array is large enough that its size
## stands out from the allocator's noise.
func test_apply_events_keeps_no_reference_to_a_large_input() -> void:
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	var rows: int = 400
	var headers: PackedInt32Array = PackedInt32Array()
	headers.resize(rows * RaceLayout.EVENT_HEADER_STRIDE)
	var payload: PackedFloat32Array = PackedFloat32Array()
	payload.resize(rows)
	for r in rows:
		headers[r * RaceLayout.EVENT_HEADER_STRIDE + RaceLayout.EVENT_SLOT] = 0
		headers[r * RaceLayout.EVENT_HEADER_STRIDE + RaceLayout.EVENT_KIND] = RaceLayout.EVENT_KIND_PICKUP
		headers[r * RaceLayout.EVENT_HEADER_STRIDE + RaceLayout.EVENT_PAYLOAD_OFFSET] = r
	var bytes: int = headers.size() * 4 + payload.size() * 4
	sim.apply_events(headers, payload)
	var held: int = OS.get_static_memory_usage()
	headers = PackedInt32Array()
	payload = PackedFloat32Array()
	var freed: int = held - OS.get_static_memory_usage()
	assert_int(freed).override_failure_message("freed %d of %d bytes: native kept a reference to the caller's arrays" % [freed, bytes]).is_greater_equal(bytes)


func test_set_remote_refuses_a_wrong_row_count_width_and_non_finite_pose() -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, 3)
	refuses_unchanged(sim, func() -> void: sim.set_remote(remote_rows(1), 0), "wrong row count")
	refuses_unchanged(sim, func() -> void: sim.set_remote(PackedFloat32Array([0, 0, 0]), 0), "wrong row width")
	var bad: PackedFloat32Array = remote_rows(2)
	bad[3] = NAN
	refuses_unchanged(sim, func() -> void: sim.set_remote(bad, 0), "non-finite")


func test_contact_eligible_mask_is_read_back_through_the_end_of_tick_snapshot() -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, 3)
	sim.set_remote(remote_rows(2), 1 << 4)
	_run_stages(sim, 5, 7)
	assert_int(sim.snapshot_flags(4) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE)
	assert_int(sim.snapshot_flags(2) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(0)
	# The mask is per tick: the next tick starts with no remote slot eligible.
	_run_stages(sim, 0, 3, 1)
	sim.set_remote(remote_rows(2), 0)
	_run_stages(sim, 5, 7, 1)
	assert_int(sim.snapshot_flags(4) & RaceLayout.SNAP_FLAG_CONTACT_ELIGIBLE).is_equal(0)


func test_contact_mask_naming_a_non_remote_or_unknown_slot_is_refused() -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, 3)
	refuses_unchanged(sim, func() -> void: sim.set_remote(remote_rows(2), 1 << 0), "not remote")
	refuses_unchanged(sim, func() -> void: sim.set_remote(remote_rows(2), 1 << 9), "out of range")
	refuses_unchanged(sim, func() -> void: sim.set_remote(remote_rows(2), -1), "out of range")


## place and hold are refused at every in-tick position: after begin_tick and after each of stages 2 to 7 (the tick is
## finished normally each time, so the next position starts from a fresh sim).
func test_place_and_hold_are_refused_at_every_position_inside_a_tick(last_stage: int, test_parameters := [[0], [1], [2], [3], [4], [5], [6]]) -> void:
	var sim: RaceSim = _make()
	_run_stages(sim, 0, last_stage)
	refuses_unchanged(sim, func() -> void: sim.place(0, POSE), "between end_tick")
	refuses_unchanged(sim, func() -> void: sim.hold(1), "between end_tick")
	_run_stages(sim, last_stage + 1, 7)
	# Between ticks they are accepted again.
	sim.place(0, POSE)
	sim.hold(1)


func test_place_marks_the_snapshot_teleported_for_one_tick() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(0)
	sim.place(0, POSE)
	_tick(sim, 1)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3(1, 2, 3))
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)
	assert_int(sim.snapshot_flags(1) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(0)
	_tick(sim, 2)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(0)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3(1, 2, 3))


## LP 2: place writes the slot's row into the published snapshot, so a reader sees the pose and teleported at once.
func test_place_writes_the_published_snapshot_row_between_ticks() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	var held: PackedFloat32Array = sim.snapshots()
	var held_copy: PackedFloat32Array = held.duplicate()
	sim.place(3, POSE)
	assert_vector(sim.snapshot_position(3)).is_equal(Vector3(1, 2, 3))
	assert_int(sim.snapshot_flags(3) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)
	var row: int = 3 * RaceLayout.SNAP_STRIDE
	assert_float(sim.snapshots()[row + RaceLayout.SNAP_POS + 2]).is_equal(3.0)
	# The row keeps the published tick, and the other rows are untouched.
	assert_int(int(sim.snapshots()[row + RaceLayout.SNAP_TICK])).is_equal(0)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(0)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3.ZERO)
	# A held copy of the earlier snapshot is intact (copy-on-write: place paid one copy).
	assert_array(held).is_equal(held_copy)


func test_place_before_the_first_tick_shows_in_the_snapshot_and_survives_the_first_tick() -> void:
	var sim: RaceSim = _make()
	sim.place(0, POSE)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3(1, 2, 3))
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(-1)
	_tick(sim, 0)
	assert_vector(sim.snapshot_position(0)).is_equal(Vector3(1, 2, 3))
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_TELEPORTED).is_equal(RaceLayout.SNAP_FLAG_TELEPORTED)


func test_place_refuses_a_bad_slot_pose_size_or_non_finite_pose() -> void:
	var sim: RaceSim = _make()
	refuses_unchanged(sim, func() -> void: sim.place(9, POSE), "slot out of range")
	refuses_unchanged(sim, func() -> void: sim.place(0, PackedFloat32Array([1.0])), "PLACE_STRIDE")
	var bad: PackedFloat32Array = POSE.duplicate()
	bad[0] = INF
	refuses_unchanged(sim, func() -> void: sim.place(0, bad), "non-finite")


func test_hold_is_applied_at_the_next_begin_tick_and_skips_integration() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	sim.hold(1 << 0)
	# Applied at the next begin_tick, not at the call: the published snapshot is still tick 0's.
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(0)
	_tick(sim, 1)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(RaceLayout.SNAP_FLAG_HELD)
	if has_seams():
		assert_int(sim.debug_integrated(0)).is_equal(1)
		assert_int(sim.debug_integrated(3)).is_equal(3 - 1)
	sim.hold(0)
	_tick(sim, 2)
	if has_seams():
		assert_int(sim.debug_integrated(0)).is_equal(2)
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(0)


## hold is not the FROZEN state: the held slot's drive state id stays what an unheld slot has (zero until story 011
## writes states), and only the HELD flag differs.
func test_a_held_slot_is_not_frozen() -> void:
	var sim: RaceSim = _make()
	sim.hold(1 << 0)
	_tick(sim, 0)
	var snaps: PackedFloat32Array = sim.snapshots()
	assert_int(sim.snapshot_flags(0) & RaceLayout.SNAP_FLAG_HELD).is_equal(RaceLayout.SNAP_FLAG_HELD)
	assert_int(sim.snapshot_flags(3) & RaceLayout.SNAP_FLAG_HELD).is_equal(0)
	assert_float(snaps[0 * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_STATE]).is_equal(snaps[3 * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_STATE])
	assert_float(snaps[0 * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_STATE]).is_equal(0.0)
	assert_float(snaps[0 * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_KNOCK]).is_equal(0.0)


func test_held_slot_driver_rows_still_reach_the_start_logic_hook() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	sim.hold(1 << 0)
	_tick(sim, 0)
	_tick(sim, 1)
	assert_int(sim.debug_start_rows(0)).is_equal(2)
	assert_int(sim.debug_drive_rows(0)).is_equal(0)
	assert_int(sim.debug_start_rows(3)).is_equal(0)
	assert_int(sim.debug_drive_rows(3)).is_equal(2)


func test_hold_refuses_a_remote_or_unknown_slot() -> void:
	var sim: RaceSim = _make()
	refuses_unchanged(sim, func() -> void: sim.hold(1 << 2), "no body to hold")
	refuses_unchanged(sim, func() -> void: sim.hold(1 << 7), "out of range")
	refuses_unchanged(sim, func() -> void: sim.hold(-1), "out of range")
