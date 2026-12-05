extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 068, criteria "Double-buffered outputs", "Event pair and overflow", "Stage timers", "Caller contract"
## and "Heap flat" (ADR-0007 section 3 Outputs are double-buffered; Validation Criteria "Heap flat"). Tests that read a
## debug_* seam return early on a DLL that binds none (the release DLL), see has_seams().

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## local, bot, remote
const ROLES: PackedInt32Array = [0, 1, 2]
## Heap growth allowed over 600 ticks, bytes. Measured: 0 B on the debug DLL (story 067 saw +104 B in an idle loop).
const HEAP_TOLERANCE: int = 256
## Event pair capacity of the event heap runs: large enough that one detach copy of the pair (about 7 KB) stands out.
const EVENT_HEAP_CAPACITY: int = 256
## Transient static-memory growth allowed inside one tick of the event heap runs, bytes (GDScript temporaries only).
const TRANSIENT_TOLERANCE: int = 512
## Static-memory growth allowed while reading outputs inside a tick, bytes.
const READ_TOLERANCE: int = 128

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


func _make(capacity: int = 4) -> RaceSim:
	var sim: RaceSim = RaceSim.create(setup_for(ROLES, capacity))
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array = PackedFloat32Array(), remote: PackedFloat32Array = PackedFloat32Array()) -> void:
	sim.begin_tick(tick)
	_finish_tick(sim, rows, remote)


## Stages 2 to 8 of a tick that has begun.
func _finish_tick(sim: RaceSim, rows: PackedFloat32Array = PackedFloat32Array(), remote: PackedFloat32Array = PackedFloat32Array()) -> void:
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(rows if rows.size() > 0 else driver_rows(1))
	sim.step_bodies()
	sim.set_remote(remote if remote.size() > 0 else remote_rows(1), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


## A tick that writes [param value] into the progress state of slot 0 (distance), then ends. Needs the seams.
func _tick_with_progress(sim: RaceSim, tick: int, value: float) -> void:
	sim.begin_tick(tick)
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, value)
	_finish_tick(sim)


## A tick that emits [param kinds] (slot 0 each) between begin_tick and the other stages, then ends. Needs the seams.
func _tick_with_events(sim: RaceSim, tick: int, kinds: Array[int], fill: float = 0.5) -> void:
	sim.begin_tick(tick)
	for kind: int in kinds:
		_emit(sim, 0, kind, fill)
	_finish_tick(sim)


func _emit(sim: RaceSim, slot: int, kind: int, fill: float = -1.0) -> bool:
	var payload: PackedFloat32Array = PackedFloat32Array()
	payload.resize(RaceLayout.payload_floats(kind))
	payload.fill(float(slot) + 0.5 if fill < 0.0 else fill)
	return sim.debug_emit_event(slot, kind, payload)


func test_held_arrays_of_tick_n_are_intact_across_tick_n_plus_one() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	var held_snaps: PackedFloat32Array = sim.snapshots()
	var held_copy: PackedFloat32Array = held_snaps.duplicate()
	var held_usec: PackedFloat64Array = sim.stage_usec()
	var held_usec_copy: PackedFloat64Array = held_usec.duplicate()
	var held_progress: PackedFloat32Array = sim.progress()
	var held_progress_copy: PackedFloat32Array = held_progress.duplicate()
	_tick(sim, 1)
	_tick(sim, 2)
	assert_array(held_snaps).is_equal(held_copy)
	assert_array(held_usec).is_equal(held_usec_copy)
	assert_array(held_progress).is_equal(held_progress_copy)
	assert_int(int(held_snaps[RaceLayout.SNAP_TICK])).is_equal(0)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(2)


## The event pair too (QL 1): a held header and payload array keep tick N's rows while ticks N+1 to N+3 rewrite both buffers.
func test_held_event_arrays_of_tick_n_are_intact_across_the_next_ticks() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	_tick_with_events(sim, 0, [RaceLayout.EVENT_KIND_KNOCK, RaceLayout.EVENT_KIND_PICKUP], 1.5)
	var held_heads: PackedInt32Array = sim.event_headers()
	var held_payload: PackedFloat32Array = sim.event_payload()
	var heads_copy: PackedInt32Array = held_heads.duplicate()
	var payload_copy: PackedFloat32Array = held_payload.duplicate()
	for t in range(1, 4):
		_tick_with_events(sim, t, [RaceLayout.EVENT_KIND_ITEM_HIT], 9.0)
	assert_array(held_heads).is_equal(heads_copy)
	assert_array(held_payload).is_equal(payload_copy)
	assert_int(held_heads[RaceLayout.EVENT_KIND]).is_equal(RaceLayout.EVENT_KIND_KNOCK)
	assert_float(held_payload[0]).is_equal(1.5)
	assert_int(sim.event_headers()[RaceLayout.EVENT_KIND]).is_equal(RaceLayout.EVENT_KIND_ITEM_HIT)


## QL 1: copy-on-write makes a held array look intact even with a single buffer, so the alternation is read from the
## published-buffer index. It flips at each end_tick, whatever the tick numbers are (LP 3, engine A1).
func test_published_buffer_flips_at_each_end_tick_and_not_by_tick_number() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	var seen: Array[int] = [sim.debug_published_index()]
	for t: int in [0, 7, 8, 20, 21]:
		_tick(sim, t)
		seen.append(sim.debug_published_index())
	assert_array(seen).is_equal([1, 0, 1, 0, 1, 0])
	# Mid-tick the published index does not move: it flips only in end_tick.
	sim.begin_tick(30)
	assert_int(sim.debug_published_index()).is_equal(0)
	_finish_tick(sim)
	assert_int(sim.debug_published_index()).is_equal(1)


func test_progress_alternates_between_buffers_and_a_held_copy_is_intact() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	_tick_with_progress(sim, 0, 10.0)
	var held: PackedFloat32Array = sim.progress()
	assert_float(held[RaceLayout.PROG_DISTANCE]).is_equal(10.0)
	_tick_with_progress(sim, 1, 20.0)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(20.0)
	assert_float(held[RaceLayout.PROG_DISTANCE]).is_equal(10.0)
	# Tick 2 writes the buffer the held array still references: the holder keeps its data (one copy is paid).
	_tick_with_progress(sim, 2, 30.0)
	assert_float(held[RaceLayout.PROG_DISTANCE]).is_equal(10.0)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(30.0)
	assert_float(sim.progress_distance(0)).is_equal(30.0)


## LP 1: the progress state of record is a native double per field, projected into the float buffer at end_tick. It
## carries over ticks that write nothing, and it is not the float buffer that carries it.
func test_progress_state_of_record_is_a_native_double_projected_at_end_tick() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	# 2^24 + 1 is not a float32: the float row shows 2^24, the state of record keeps the exact value.
	_tick_with_progress(sim, 0, 16777217.0)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(16777216.0)
	assert_float(sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE)).is_equal(16777217.0)
	for t in range(1, 4):
		_tick(sim, t)
	assert_float(sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE)).is_equal(16777217.0)
	assert_float(sim.progress_distance(0)).is_equal(16777216.0)
	# The work buffer is not read for state: a new write on top of the carried value shows after the next end_tick.
	_tick_with_progress(sim, 4, 16777219.0)
	assert_float(sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE)).is_equal(16777219.0)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(16777220.0)


func test_progress_is_not_projected_before_end_tick() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	_tick_with_progress(sim, 0, 5.0)
	sim.begin_tick(1)
	sim.debug_write_progress(0, RaceLayout.PROG_DISTANCE, 6.0)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(5.0)
	_finish_tick(sim)
	assert_float(sim.progress()[RaceLayout.PROG_DISTANCE]).is_equal(6.0)


func test_consecutive_ticks_publish_different_buffers() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	var a: PackedFloat32Array = sim.snapshots()
	_tick(sim, 1)
	var b: PackedFloat32Array = sim.snapshots()
	assert_int(int(a[RaceLayout.SNAP_TICK])).is_equal(0)
	assert_int(int(b[RaceLayout.SNAP_TICK])).is_equal(1)


func test_per_slot_accessors_match_the_whole_array() -> void:
	var sim: RaceSim = _make()
	sim.place(0, PackedFloat32Array([4, 5, 6, 0, 1, 0, -1, 0, 0, 0, 0, 1]))
	_tick(sim, 0)
	var snaps: PackedFloat32Array = sim.snapshots()
	var pos: Vector3 = sim.snapshot_position(0)
	assert_vector(pos).is_equal(Vector3(snaps[RaceLayout.SNAP_POS], snaps[RaceLayout.SNAP_POS + 1], snaps[RaceLayout.SNAP_POS + 2]))
	assert_vector(pos).is_equal(Vector3(4, 5, 6))
	var basis: Basis = sim.snapshot_basis(0)
	assert_vector(basis.x).is_equal(Vector3(0, 1, 0))
	assert_vector(basis.y).is_equal(Vector3(-1, 0, 0))
	assert_vector(sim.snapshot_velocity(0)).is_equal(Vector3.ZERO)
	assert_float(sim.snapshot_speed(0)).is_equal(0.0)
	assert_int(sim.progress_lap(0)).is_equal(0)
	assert_int(sim.progress_rank(0)).is_equal(0)


func test_accessors_refuse_a_slot_out_of_range() -> void:
	var sim: RaceSim = _make()
	refuses_unchanged(sim, func() -> void: sim.snapshot_position(3), "slot out of range")
	refuses_unchanged(sim, func() -> void: sim.snapshot_flags(-1), "slot out of range")
	refuses_unchanged(sim, func() -> void: sim.progress_rank(3), "slot out of range")


func test_events_fill_a_pair_with_rows_and_payload_offsets() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	assert_bool(_emit(sim, 0, RaceLayout.EVENT_KIND_KNOCK)).is_true()
	assert_bool(_emit(sim, 1, RaceLayout.EVENT_KIND_PICKUP)).is_true()
	assert_bool(_emit(sim, 2, RaceLayout.EVENT_KIND_ITEM_HIT)).is_true()
	_finish_tick(sim)
	assert_int(sim.event_count()).is_equal(3)
	var heads: PackedInt32Array = sim.event_headers()
	var payload: PackedFloat32Array = sim.event_payload()
	var s: int = RaceLayout.EVENT_HEADER_STRIDE
	assert_array([heads[0], heads[1], heads[2]]).is_equal([0, RaceLayout.EVENT_KIND_KNOCK, 0])
	assert_array([heads[s], heads[s + 1], heads[s + 2]]).is_equal([1, RaceLayout.EVENT_KIND_PICKUP, RaceLayout.EVENT_PAYLOAD_KNOCK])
	assert_array([heads[2 * s], heads[2 * s + 1], heads[2 * s + 2]]).is_equal([2, RaceLayout.EVENT_KIND_ITEM_HIT, RaceLayout.EVENT_PAYLOAD_KNOCK + RaceLayout.EVENT_PAYLOAD_PICKUP])
	assert_float(payload[heads[s + 2]]).is_equal(1.5)
	assert_float(payload[heads[2 * s + 2]]).is_equal(2.5)


## QL 10: the meaning of each payload float per kind (knock x, y, z and speed loss; pickup item; item hit item and source)
## is pinned by writing distinct values and reading each back through its named field offset.
func test_event_payload_fields_have_the_documented_meaning_per_kind() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	sim.begin_tick(0)
	var knock: PackedFloat32Array = PackedFloat32Array()
	knock.resize(RaceLayout.EVENT_PAYLOAD_KNOCK)
	knock[RaceLayout.EVENT_KNOCK_X] = 1.25
	knock[RaceLayout.EVENT_KNOCK_Y] = -2.5
	knock[RaceLayout.EVENT_KNOCK_Z] = 3.75
	knock[RaceLayout.EVENT_KNOCK_STRENGTH] = 0.5
	assert_bool(sim.debug_emit_event(0, RaceLayout.EVENT_KIND_KNOCK, knock)).is_true()
	assert_bool(sim.debug_emit_event(1, RaceLayout.EVENT_KIND_PICKUP, PackedFloat32Array([7.0]))).is_true()
	var hit: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
	hit[RaceLayout.EVENT_ITEM_HIT_ITEM] = 5.0
	hit[RaceLayout.EVENT_ITEM_HIT_SOURCE] = 2.0
	assert_bool(sim.debug_emit_event(1, RaceLayout.EVENT_KIND_ITEM_HIT, hit)).is_true()
	_finish_tick(sim)
	var heads: PackedInt32Array = sim.event_headers()
	var payload: PackedFloat32Array = sim.event_payload()
	var s: int = RaceLayout.EVENT_HEADER_STRIDE
	var knock_at: int = heads[RaceLayout.EVENT_PAYLOAD_OFFSET]
	assert_float(payload[knock_at + RaceLayout.EVENT_KNOCK_X]).is_equal(1.25)
	assert_float(payload[knock_at + RaceLayout.EVENT_KNOCK_Y]).is_equal(-2.5)
	assert_float(payload[knock_at + RaceLayout.EVENT_KNOCK_Z]).is_equal(3.75)
	assert_float(payload[knock_at + RaceLayout.EVENT_KNOCK_STRENGTH]).is_equal(0.5)
	assert_float(payload[heads[s + RaceLayout.EVENT_PAYLOAD_OFFSET] + RaceLayout.EVENT_PICKUP_ITEM]).is_equal(7.0)
	var hit_at: int = heads[2 * s + RaceLayout.EVENT_PAYLOAD_OFFSET]
	assert_float(payload[hit_at + RaceLayout.EVENT_ITEM_HIT_ITEM]).is_equal(5.0)
	assert_float(payload[hit_at + RaceLayout.EVENT_ITEM_HIT_SOURCE]).is_equal(2.0)
	assert_int(heads[2 * s + RaceLayout.EVENT_SLOT]).is_equal(1)


func test_events_past_capacity_are_dropped_and_overflow_stays_set_until_a_clean_tick() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make(2)
	sim.begin_tick(0)
	assert_bool(_emit(sim, 0, RaceLayout.EVENT_KIND_PICKUP)).is_true()
	assert_bool(_emit(sim, 0, RaceLayout.EVENT_KIND_PICKUP)).is_true()
	assert_bool(sim.events_overflowed()).is_false()
	assert_bool(_emit(sim, 0, RaceLayout.EVENT_KIND_PICKUP)).is_false()
	assert_bool(sim.events_overflowed()).is_true()
	assert_bool(_emit(sim, 1, RaceLayout.EVENT_KIND_KNOCK)).is_false()
	_finish_tick(sim)
	assert_int(sim.event_count()).is_equal(2)
	assert_bool(sim.events_overflowed()).is_true()
	# Tick 1 drops nothing: the flag stays set until its end_tick, then clears.
	sim.begin_tick(1)
	assert_bool(sim.events_overflowed()).is_true()
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(driver_rows(1))
	sim.step_bodies()
	sim.set_remote(remote_rows(1), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	assert_bool(sim.events_overflowed()).is_true()
	sim.end_tick()
	assert_bool(sim.events_overflowed()).is_false()


## The event buffer is cleared before the tick that writes it (at begin_tick, the buffer of tick N-2), not in end_tick:
## the buffer tick N-1 published is still intact while tick N runs, and the buffer tick N writes starts empty.
func test_event_buffer_is_cleared_before_the_tick_that_writes_it() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	_tick_with_events(sim, 0, [RaceLayout.EVENT_KIND_KNOCK])
	assert_int(sim.event_count()).is_equal(1)
	var held_heads: PackedInt32Array = sim.event_headers()
	# begin_tick of tick 1 clears the other buffer: tick 0's rows are still published and readable.
	sim.begin_tick(1)
	assert_int(sim.event_count()).is_equal(1)
	assert_int(sim.event_headers()[RaceLayout.EVENT_KIND]).is_equal(RaceLayout.EVENT_KIND_KNOCK)
	_finish_tick(sim)
	assert_int(sim.event_count()).is_equal(0)
	assert_int(held_heads[RaceLayout.EVENT_KIND]).is_equal(RaceLayout.EVENT_KIND_KNOCK)
	# Tick 2 writes the buffer that held tick 0's event: it was cleared at begin_tick and carries no stale row.
	sim.begin_tick(2)
	_emit(sim, 2, RaceLayout.EVENT_KIND_PICKUP)
	_finish_tick(sim)
	assert_int(sim.event_count()).is_equal(1)
	var heads: PackedInt32Array = sim.event_headers()
	assert_int(heads[RaceLayout.EVENT_SLOT]).is_equal(2)
	assert_int(heads[RaceLayout.EVENT_KIND]).is_equal(RaceLayout.EVENT_KIND_PICKUP)
	for i in range(RaceLayout.EVENT_HEADER_STRIDE, heads.size()):
		assert_int(heads[i]).is_equal(0)
	_tick(sim, 3)
	assert_int(sim.event_count()).is_equal(0)
	_tick(sim, 4)
	for value: int in sim.event_headers():
		assert_int(value).is_equal(0)
	for value: float in sim.event_payload():
		assert_float(value).is_equal(0.0)


func test_debug_emit_event_refuses_outside_a_tick_and_a_bad_kind_or_payload() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make()
	refuses_unchanged(sim, func() -> void: sim.debug_emit_event(0, RaceLayout.EVENT_KIND_PICKUP, PackedFloat32Array([1.0])), "inside a tick")
	sim.begin_tick(0)
	refuses_unchanged(sim, func() -> void: sim.debug_emit_event(0, 77, PackedFloat32Array([1.0])), "unknown kind")
	refuses_unchanged(sim, func() -> void: sim.debug_emit_event(0, RaceLayout.EVENT_KIND_KNOCK, PackedFloat32Array([1.0])), "does not fit")
	refuses_unchanged(sim, func() -> void: sim.debug_emit_event(7, RaceLayout.EVENT_KIND_PICKUP, PackedFloat32Array([1.0])), "slot out of range")


func test_stage_timers_have_one_element_per_stage_and_close_in_end_tick() -> void:
	var sim: RaceSim = _make()
	assert_int(sim.stage_usec().size()).is_equal(RaceLayout.STAGE_COUNT)
	_tick(sim, 0)
	var usec: PackedFloat64Array = sim.stage_usec()
	assert_int(usec.size()).is_equal(8)
	for i in usec.size():
		assert_float(usec[i]).is_greater_equal(0.0)
		assert_float(usec[i]).is_less(1000000.0)
	var total: float = 0.0
	for value: float in usec:
		total += value
	# The timer check that also runs on the release DLL (QL 7): native timers record a positive time.
	assert_float(total).is_greater(0.0)


func test_stage_timers_mid_tick_serve_the_last_closed_tick() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	var closed: PackedFloat64Array = sim.stage_usec().duplicate()
	sim.begin_tick(1)
	# Mid-tick the accessor still serves the last closed tick.
	assert_array(sim.stage_usec()).is_equal(closed)


## QL 7: reading the outputs inside a tick allocates nothing (an alias of a packed array, or a value type). Peak growth
## while the results are still referenced stays under a few bytes of GDScript noise.
func test_reading_outputs_inside_a_tick_allocates_nothing() -> void:
	var sim: RaceSim = _make()
	_tick(sim, 0)
	sim.begin_tick(1)
	var snaps: PackedFloat32Array = sim.snapshots()
	var progress: PackedFloat32Array = sim.progress()
	var usec: PackedFloat64Array = sim.stage_usec()
	var heads: PackedInt32Array = sim.event_headers()
	var payload: PackedFloat32Array = sim.event_payload()
	var pos: Vector3 = sim.snapshot_position(0)
	var basis: Basis = sim.snapshot_basis(0)
	var base: int = OS.get_static_memory_usage()
	var peak: int = 0
	var count: int = 0
	for i in 200:
		snaps = sim.snapshots()
		progress = sim.progress()
		usec = sim.stage_usec()
		heads = sim.event_headers()
		payload = sim.event_payload()
		count += sim.event_count()
		pos = sim.snapshot_position(0)
		basis = sim.snapshot_basis(0)
		peak = maxi(peak, OS.get_static_memory_usage() - base)
	assert_int(peak).override_failure_message("reads allocated %d bytes" % peak).is_less_equal(READ_TOLERANCE)
	assert_int(count).is_equal(0)
	_finish_tick(sim)


func _heap_run(sim: RaceSim, first: int, ticks: int) -> void:
	var rows: PackedFloat32Array = driver_rows(1)
	var remote: PackedFloat32Array = remote_rows(1)
	var snaps: PackedFloat32Array
	var progress: PackedFloat32Array
	var usec: PackedFloat64Array
	var heads: PackedInt32Array
	for t in range(first, first + ticks):
		sim.begin_tick(t)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(remote, 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		# A consumer that refreshes every reference every tick.
		snaps = sim.snapshots()
		progress = sim.progress()
		usec = sim.stage_usec()
		heads = sim.event_headers()


func test_heap_is_flat_over_600_ticks_with_refreshing_consumer() -> void:
	var sim: RaceSim = _make()
	_heap_run(sim, 0, 20)
	var before: int = OS.get_static_memory_usage()
	_heap_run(sim, 20, 600)
	var growth: int = OS.get_static_memory_usage() - before
	print("HEAP refreshing consumer: static memory growth over 600 ticks = %d bytes" % growth)
	assert_int(growth).is_less_equal(HEAP_TOLERANCE)


func test_heap_costs_one_copy_when_a_consumer_holds_one_array_for_the_whole_run() -> void:
	var sim: RaceSim = _make()
	_heap_run(sim, 0, 20)
	var held: PackedFloat32Array = sim.snapshots()
	var held_tick: int = int(held[RaceLayout.SNAP_TICK])
	var before_first: int = OS.get_static_memory_usage()
	_heap_run(sim, 20, 4)
	var first_cost: int = OS.get_static_memory_usage() - before_first
	var before_second: int = OS.get_static_memory_usage()
	_heap_run(sim, 24, 600)
	var growth: int = OS.get_static_memory_usage() - before_second
	print("HEAP holding consumer: first 4 ticks cost %d bytes (one copy of %d), next 600 ticks grew %d bytes" % [first_cost, held.size() * 4, growth])
	assert_int(growth).is_less_equal(HEAP_TOLERANCE)
	assert_int(int(held[RaceLayout.SNAP_TICK])).is_equal(held_tick)
	# One copy is paid: at least the held array's size (lower bound) and not much more (upper bound).
	assert_int(first_cost).is_greater_equal(held.size() * 4)
	assert_int(first_cost).is_less_equal(held.size() * 4 + HEAP_TOLERANCE)


## Ticks [param ticks] ticks from [param first], emitting two events every tick, with a consumer that refreshes all its
## references after end_tick. Returns the peak static-memory growth from just before begin_tick to just after end_tick,
## before the consumer refreshes: a detach copy of the buffer the consumer still holds shows up here. Needs the seams.
func _event_heap_run(sim: RaceSim, first: int, ticks: int) -> int:
	var rows: PackedFloat32Array = driver_rows(1)
	var remote: PackedFloat32Array = remote_rows(1)
	var snaps: PackedFloat32Array
	var progress: PackedFloat32Array
	var usec: PackedFloat64Array
	var heads: PackedInt32Array
	var payload: PackedFloat32Array
	var peak: int = 0
	for t in range(first, first + ticks):
		var before: int = OS.get_static_memory_usage()
		sim.begin_tick(t)
		_emit(sim, 0, RaceLayout.EVENT_KIND_KNOCK)
		_emit(sim, 1, RaceLayout.EVENT_KIND_PICKUP)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(remote, 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		peak = maxi(peak, OS.get_static_memory_usage() - before)
		snaps = sim.snapshots()
		progress = sim.progress()
		usec = sim.stage_usec()
		heads = sim.event_headers()
		payload = sim.event_payload()
	return peak


## D1 (engine review): events every tick with a refreshing consumer must not detach any buffer the consumer holds.
func test_heap_is_flat_with_events_every_tick_and_a_refreshing_consumer() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make(EVENT_HEAP_CAPACITY)
	_event_heap_run(sim, 0, 20)
	var before: int = OS.get_static_memory_usage()
	var peak: int = _event_heap_run(sim, 20, 600)
	var growth: int = OS.get_static_memory_usage() - before
	print("HEAP events every tick: net growth over 600 ticks = %d bytes, peak growth inside one tick = %d bytes" % [growth, peak])
	assert_int(growth).is_less_equal(HEAP_TOLERANCE)
	assert_int(peak).override_failure_message("a tick allocated %d bytes: an event buffer a consumer still holds was detached" % peak).is_less_equal(TRANSIENT_TOLERANCE)


## LP 6: the heap run also overflows the event capacity every tick, toggles hold, and places a kart between ticks.
## place pays one copy of the held snapshot array by design (not a per-tick path), so only the net growth and the peak
## inside the tick are asserted.
func test_heap_is_flat_with_overflow_hold_and_place_in_the_run() -> void:
	if not has_seams():
		return
	var sim: RaceSim = _make(2)
	var rows: PackedFloat32Array = driver_rows(1)
	var remote: PackedFloat32Array = remote_rows(1)
	var pose: PackedFloat32Array = PackedFloat32Array([1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1])
	var snaps: PackedFloat32Array
	var heads: PackedInt32Array
	var peak: int = 0
	var before: int = 0
	# No assert inside the loop: a gdUnit4 assert object lives until the test ends and would show as heap growth.
	var overflowed_every_tick: bool = true
	for t in 640:
		if t == 40:
			before = OS.get_static_memory_usage()
		sim.hold(1 if t % 2 == 0 else 0)
		if t % 10 == 0:
			sim.place(0, pose)
		var mem: int = OS.get_static_memory_usage()
		sim.begin_tick(t)
		_emit(sim, 0, RaceLayout.EVENT_KIND_KNOCK)
		_emit(sim, 1, RaceLayout.EVENT_KIND_PICKUP)
		_emit(sim, 2, RaceLayout.EVENT_KIND_ITEM_HIT)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(remote, 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		if t >= 40:
			peak = maxi(peak, OS.get_static_memory_usage() - mem)
		snaps = sim.snapshots()
		heads = sim.event_headers()
		overflowed_every_tick = overflowed_every_tick and sim.events_overflowed()
	var growth: int = OS.get_static_memory_usage() - before
	print("HEAP overflow+hold+place: net growth over 600 ticks = %d bytes, peak inside one tick = %d bytes" % [growth, peak])
	assert_bool(overflowed_every_tick).is_true()
	assert_int(growth).is_less_equal(HEAP_TOLERANCE)
	assert_int(peak).is_less_equal(TRANSIENT_TOLERANCE)
