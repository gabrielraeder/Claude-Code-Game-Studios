extends GdUnitTestSuite
## Core-rebuild story 044, NetEventCodec (ADR-0006 section 4, Validation Criteria 2). Blocks: sizes, round trip per
## kind with edge values, owner_slot per kind and for unknown kinds, malformed buffers refused. Every value is a named
## constant; f16 fixtures are exactly representable, so round trips compare exactly.

## ADR-0006 section 4 sizes, kind byte included.
const BUMP_BYTES: int = 15
const ITEM_HIT_BYTES: int = 12
const HAZARD_HIT_BYTES: int = 11
const FINISH_BYTES: int = 10

## Wire-width edges.
const U8_TOP: int = 255
## Slot edges: the last race slot (RaceLayout.MAX_SLOTS - 1), the first past it, and the top byte value.
const SLOT_TOP: int = 31
const SLOT_PAST: int = 32
const SLOT_BAD_BYTES: Array[int] = [32, 255]
## Golden bytes, hand-computed from the ADR-0006 section 4 table (little-endian; f16 12.5 = 0x4A40, -0.375 = 0xB600,
## 1024 = 0x6400, 3.25 = 0x4280; f64 1e9 = 0x41CDCD6500000000).
const GOLDEN_BUMP: Array[int] = [0x01, 0x04, 0x09, 0x40, 0xE2, 0x01, 0x00, 0x40, 0x4A, 0x00, 0xB6, 0x00, 0x64, 0x80,
		0x42]
const GOLDEN_ITEM_HIT: Array[int] = [0x02, 0xC9, 0x2C, 0x01, 0x00, 0x06, 0x01, 0x00, 0x5E, 0xD0, 0xB2, 0x0D]
const GOLDEN_HAZARD_HIT: Array[int] = [0x03, 0x0B, 0x00, 0x28, 0x6B, 0xEE, 0x02, 0x90, 0x5F, 0x01, 0x00]
const GOLDEN_FINISH: Array[int] = [0x04, 0x03, 0x00, 0x00, 0x00, 0x00, 0x65, 0xCD, 0xCD, 0x41]
const U32_TOP: int = 4294967295
## Exactly representable f16 values: the largest finite, a fraction, a negative.
const HALF_TOP: float = 65504.0
const HALF_OVERFLOW: float = 70000.0
const BUMP_IMPULSE: Vector3 = Vector3(12.5, -0.375, 1024.0)
const BUMP_STRENGTH: float = 3.25
const BUMP_TO: int = 4
const BUMP_FROM: int = 9
const BUMP_TICK: int = 123456
const ITEM_SEQ: int = 77001
const ITEM_VICTIM: int = 6
const ITEM_TICK: int = 3000000000
const ITEM_KIND: int = 13
const HAZARD_SLOT: int = 11
const HAZARD_COLLIDER: int = 4000000000
const HAZARD_OUTCOME: int = 2
const HAZARD_TICK: int = 90000
const FINISH_SLOT: int = 3
## An f64 value that f32 cannot hold exactly; f64 on the wire keeps it.
const FINISH_TIME: float = 123.456789012345
const FINISH_TIME_LARGE: float = 1.0e9
## Kinds that are not kinds: 0, the first past the item kinds (story 053), the last byte value.
const UNKNOWN_KINDS: Array[int] = [0, 8, 255]
## f16 +inf and NaN bit patterns.
const HALF_INF_BITS: int = 0x7C00
const HALF_NAN_BITS: int = 0x7E00
## Out-of-range ints for the encode refusals.
const U8_PAST: int = 256
const U32_PAST: int = 4294967296


func _buf(size: int) -> PackedByteArray:
	var b: PackedByteArray = PackedByteArray()
	b.resize(size)
	return b


func _bump(to_slot: int, from_slot: int, tick: int, impulse: Vector3, strength: float) -> PackedByteArray:
	var b: PackedByteArray = _buf(BUMP_BYTES)
	assert_bool(NetEventCodec.encode_bump(b, to_slot, from_slot, tick, impulse, strength)).is_true()
	return b


func _item(seq: int, victim: int, blocked: bool, tick: int, item_kind: int) -> PackedByteArray:
	var b: PackedByteArray = _buf(ITEM_HIT_BYTES)
	assert_bool(NetEventCodec.encode_item_hit(b, seq, victim, blocked, tick, item_kind)).is_true()
	return b


func _hazard(slot: int, collider_id: int, outcome: int, tick: int) -> PackedByteArray:
	var b: PackedByteArray = _buf(HAZARD_HIT_BYTES)
	assert_bool(NetEventCodec.encode_hazard_hit(b, slot, collider_id, outcome, tick)).is_true()
	return b


func _finish(slot: int, finish_time: float) -> PackedByteArray:
	var b: PackedByteArray = _buf(FINISH_BYTES)
	assert_bool(NetEventCodec.encode_finish(b, slot, finish_time)).is_true()
	return b


# --- sizes and kinds ----------------------------------------------------------------------------------------------

func test_sizes_match_the_adr_table_and_unknown_kinds_have_none() -> void:
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.BUMP)).is_equal(BUMP_BYTES)
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_HIT)).is_equal(ITEM_HIT_BYTES)
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.HAZARD_HIT)).is_equal(HAZARD_HIT_BYTES)
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.FINISH)).is_equal(FINISH_BYTES)
	for k: int in UNKNOWN_KINDS:
		assert_int(NetEventCodec.size_of(k)).override_failure_message("kind %d" % k).is_equal(-1)


func test_kind_of_reads_each_kind_byte_first() -> void:
	var bump: PackedByteArray = _bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH)
	assert_int(bump.decode_u8(0)).is_equal(NetEventCodec.Kind.BUMP)
	assert_int(NetEventCodec.kind_of(bump)).is_equal(NetEventCodec.Kind.BUMP)
	assert_int(NetEventCodec.kind_of(_item(ITEM_SEQ, ITEM_VICTIM, false, ITEM_TICK, ITEM_KIND))) \
			.is_equal(NetEventCodec.Kind.ITEM_HIT)
	assert_int(NetEventCodec.kind_of(_hazard(HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK))) \
			.is_equal(NetEventCodec.Kind.HAZARD_HIT)
	assert_int(NetEventCodec.kind_of(_finish(FINISH_SLOT, FINISH_TIME))).is_equal(NetEventCodec.Kind.FINISH)


# --- AC Events: every kind round-trips ----------------------------------------------------------------------------

func test_bump_round_trips_every_field() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH), ev)).is_true()
	assert_int(ev.kind).is_equal(NetEventCodec.Kind.BUMP)
	assert_int(ev.to_slot).is_equal(BUMP_TO)
	assert_int(ev.from_slot).is_equal(BUMP_FROM)
	assert_int(ev.tick).is_equal(BUMP_TICK)
	assert_vector(ev.impulse).is_equal(BUMP_IMPULSE)
	assert_float(ev.strength).is_equal(BUMP_STRENGTH)


func test_bump_round_trips_edge_values_and_clamps_f16_overflow() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_bump(0, SLOT_TOP, U32_TOP, Vector3(HALF_TOP, -HALF_TOP, 0.0), -HALF_TOP), ev)) \
			.is_true()
	assert_int(ev.to_slot).is_equal(0)
	assert_int(ev.from_slot).is_equal(SLOT_TOP)
	assert_int(ev.tick).is_equal(U32_TOP)
	assert_vector(ev.impulse).is_equal(Vector3(HALF_TOP, -HALF_TOP, 0.0))
	assert_float(ev.strength).is_equal(-HALF_TOP)
	assert_bool(NetEventCodec.decode(_bump(SLOT_TOP, 0, 0, Vector3(HALF_OVERFLOW, -HALF_OVERFLOW, 0.0), HALF_OVERFLOW),
			ev)).is_true()
	assert_int(ev.to_slot).is_equal(SLOT_TOP)
	assert_int(ev.from_slot).is_equal(0)
	assert_int(ev.tick).is_equal(0)
	assert_vector(ev.impulse).is_equal(Vector3(HALF_TOP, -HALF_TOP, 0.0))
	assert_float(ev.strength).is_equal(HALF_TOP)


func test_item_hit_round_trips_every_field_with_both_blocked_values_and_edges() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_item(ITEM_SEQ, ITEM_VICTIM, true, ITEM_TICK, ITEM_KIND), ev)).is_true()
	assert_int(ev.kind).is_equal(NetEventCodec.Kind.ITEM_HIT)
	assert_int(ev.seq).is_equal(ITEM_SEQ)
	assert_int(ev.victim).is_equal(ITEM_VICTIM)
	assert_bool(ev.blocked).is_true()
	assert_int(ev.tick).is_equal(ITEM_TICK)
	assert_int(ev.item_kind).is_equal(ITEM_KIND)
	assert_bool(NetEventCodec.decode(_item(U32_TOP, SLOT_TOP, false, 0, U8_TOP), ev)).is_true()
	assert_int(ev.seq).is_equal(U32_TOP)
	assert_int(ev.victim).is_equal(SLOT_TOP)
	assert_bool(ev.blocked).is_false()
	assert_int(ev.tick).is_equal(0)
	assert_int(ev.item_kind).is_equal(U8_TOP)
	assert_bool(NetEventCodec.decode(_item(0, 0, false, U32_TOP, 0), ev)).is_true()
	assert_int(ev.seq).is_equal(0)
	assert_int(ev.victim).is_equal(0)
	assert_int(ev.tick).is_equal(U32_TOP)
	assert_int(ev.item_kind).is_equal(0)


func test_hazard_hit_round_trips_every_field_with_edges() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_hazard(HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK), ev)).is_true()
	assert_int(ev.kind).is_equal(NetEventCodec.Kind.HAZARD_HIT)
	assert_int(ev.slot).is_equal(HAZARD_SLOT)
	assert_int(ev.collider_id).is_equal(HAZARD_COLLIDER)
	assert_int(ev.outcome).is_equal(HAZARD_OUTCOME)
	assert_int(ev.tick).is_equal(HAZARD_TICK)
	assert_bool(NetEventCodec.decode(_hazard(SLOT_TOP, U32_TOP, U8_TOP, U32_TOP), ev)).is_true()
	assert_int(ev.slot).is_equal(SLOT_TOP)
	assert_int(ev.collider_id).is_equal(U32_TOP)
	assert_int(ev.outcome).is_equal(U8_TOP)
	assert_int(ev.tick).is_equal(U32_TOP)
	assert_bool(NetEventCodec.decode(_hazard(0, 0, 0, 0), ev)).is_true()
	assert_int(ev.slot).is_equal(0)
	assert_int(ev.collider_id).is_equal(0)
	assert_int(ev.outcome).is_equal(0)
	assert_int(ev.tick).is_equal(0)


func test_finish_round_trips_f64_time_exactly_with_edges() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_finish(FINISH_SLOT, FINISH_TIME), ev)).is_true()
	assert_int(ev.kind).is_equal(NetEventCodec.Kind.FINISH)
	assert_int(ev.slot).is_equal(FINISH_SLOT)
	var what: String = "f64 not exact: %s" % String.num(ev.finish_time, 17)
	assert_bool(ev.finish_time == FINISH_TIME).override_failure_message(what).is_true()
	assert_bool(NetEventCodec.decode(_finish(SLOT_TOP, FINISH_TIME_LARGE), ev)).is_true()
	assert_int(ev.slot).is_equal(SLOT_TOP)
	assert_float(ev.finish_time).is_equal(FINISH_TIME_LARGE)
	assert_bool(NetEventCodec.decode(_finish(0, 0.0), ev)).is_true()
	assert_int(ev.slot).is_equal(0)
	assert_float(ev.finish_time).is_equal(0.0)


# --- AC Events: owner_slot ----------------------------------------------------------------------------------------

func test_owner_slot_is_from_slot_for_bump_not_to_slot() -> void:
	assert_int(NetEventCodec.owner_slot(_bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH))) \
			.is_equal(BUMP_FROM)


func test_owner_slot_is_victim_for_item_hit() -> void:
	assert_int(NetEventCodec.owner_slot(_item(ITEM_SEQ, ITEM_VICTIM, false, ITEM_TICK, ITEM_KIND))).is_equal(ITEM_VICTIM)


func test_owner_slot_is_slot_for_hazard_hit_and_finish() -> void:
	assert_int(NetEventCodec.owner_slot(_hazard(HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK))) \
			.is_equal(HAZARD_SLOT)
	assert_int(NetEventCodec.owner_slot(_finish(FINISH_SLOT, FINISH_TIME))).is_equal(FINISH_SLOT)


func test_owner_slot_and_kind_of_return_minus_one_for_unknown_kinds() -> void:
	# A well-sized buffer of each size, kind byte replaced: no size makes an unknown kind known.
	var ev: NetEvent = NetEvent.new()
	for size: int in [BUMP_BYTES, ITEM_HIT_BYTES, HAZARD_HIT_BYTES, FINISH_BYTES, 1]:
		for k: int in UNKNOWN_KINDS:
			var b: PackedByteArray = _buf(size)
			b.encode_u8(0, k)
			var what: String = "kind %d size %d" % [k, size]
			assert_int(NetEventCodec.kind_of(b)).override_failure_message(what).is_equal(-1)
			assert_int(NetEventCodec.owner_slot(b)).override_failure_message(what).is_equal(-1)
			assert_bool(NetEventCodec.decode(b, ev)).override_failure_message(what).is_false()


# --- malformed buffers --------------------------------------------------------------------------------------------

func test_empty_short_or_long_buffers_are_refused_for_every_kind() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_int(NetEventCodec.kind_of(PackedByteArray())).is_equal(-1)
	assert_int(NetEventCodec.owner_slot(PackedByteArray())).is_equal(-1)
	assert_bool(NetEventCodec.decode(PackedByteArray(), ev)).is_false()
	var goods: Array[PackedByteArray] = [_bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH),
			_item(ITEM_SEQ, ITEM_VICTIM, true, ITEM_TICK, ITEM_KIND),
			_hazard(HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK), _finish(FINISH_SLOT, FINISH_TIME)]
	for good: PackedByteArray in goods:
		var short: PackedByteArray = good.slice(0, good.size() - 1)
		var long: PackedByteArray = good.duplicate()
		long.append(0)
		for bad: PackedByteArray in [short, long]:
			var what: String = "kind %d size %d" % [good.decode_u8(0), bad.size()]
			assert_int(NetEventCodec.kind_of(bad)).override_failure_message(what).is_equal(-1)
			assert_int(NetEventCodec.owner_slot(bad)).override_failure_message(what).is_equal(-1)
			assert_bool(NetEventCodec.decode(bad, ev)).override_failure_message(what).is_false()


func test_decode_refuses_non_finite_floats_and_bad_blocked_and_leaves_out_untouched() -> void:
	var ev: NetEvent = NetEvent.new()
	var bumps: Array[PackedByteArray] = []
	for off: int in [NetEventCodec.OFF_BUMP_IMPULSE, NetEventCodec.OFF_BUMP_IMPULSE + 2,
			NetEventCodec.OFF_BUMP_IMPULSE + 4, NetEventCodec.OFF_BUMP_STRENGTH]:
		for bits: int in [HALF_INF_BITS, HALF_NAN_BITS]:
			var b: PackedByteArray = _bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH)
			b.encode_u16(off, bits)
			bumps.append(b)
	for b: PackedByteArray in bumps:
		assert_bool(NetEventCodec.decode(b, ev)).is_false()
	var item: PackedByteArray = _item(ITEM_SEQ, ITEM_VICTIM, true, ITEM_TICK, ITEM_KIND)
	item.encode_u8(NetEventCodec.OFF_ITEM_BLOCKED, 2)
	assert_bool(NetEventCodec.decode(item, ev)).is_false()
	for t: float in [INF, -INF, NAN]:
		var fin: PackedByteArray = _finish(FINISH_SLOT, FINISH_TIME)
		fin.encode_double(NetEventCodec.OFF_FINISH_TIME, t)
		assert_bool(NetEventCodec.decode(fin, ev)).is_false()
	assert_int(ev.kind).is_equal(0)
	assert_int(ev.to_slot).is_equal(0)
	assert_int(ev.seq).is_equal(0)
	assert_float(ev.finish_time).is_equal(0.0)


func test_encode_refuses_out_of_range_fields_and_wrong_buffer_sizes_and_writes_nothing() -> void:
	var b: PackedByteArray = _buf(BUMP_BYTES)
	assert_bool(NetEventCodec.encode_bump(b, U8_PAST, 0, 0, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, SLOT_PAST, 0, 0, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, SLOT_PAST, 0, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, -1, 0, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, 0, U32_PAST, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, 0, -1, Vector3.ZERO, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, 0, 0, Vector3(NAN, 0.0, 0.0), 0.0)).is_false()
	assert_bool(NetEventCodec.encode_bump(b, 0, 0, 0, Vector3.ZERO, INF)).is_false()
	assert_bool(NetEventCodec.encode_bump(_buf(ITEM_HIT_BYTES), 0, 0, 0, Vector3.ZERO, 0.0)).is_false()
	assert_array(Array(b)).is_equal(Array(_buf(BUMP_BYTES)))
	var i: PackedByteArray = _buf(ITEM_HIT_BYTES)
	assert_bool(NetEventCodec.encode_item_hit(i, U32_PAST, 0, false, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_item_hit(i, 0, U8_PAST, false, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_item_hit(i, 0, SLOT_PAST, false, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_item_hit(i, 0, 0, false, -1, 0)).is_false()
	assert_bool(NetEventCodec.encode_item_hit(i, 0, 0, false, 0, U8_PAST)).is_false()
	assert_bool(NetEventCodec.encode_item_hit(_buf(BUMP_BYTES), 0, 0, false, 0, 0)).is_false()
	assert_array(Array(i)).is_equal(Array(_buf(ITEM_HIT_BYTES)))
	var h: PackedByteArray = _buf(HAZARD_HIT_BYTES)
	assert_bool(NetEventCodec.encode_hazard_hit(h, U8_PAST, 0, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_hazard_hit(h, SLOT_PAST, 0, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_hazard_hit(h, 0, U32_PAST, 0, 0)).is_false()
	assert_bool(NetEventCodec.encode_hazard_hit(h, 0, 0, -1, 0)).is_false()
	assert_bool(NetEventCodec.encode_hazard_hit(h, 0, 0, 0, U32_PAST)).is_false()
	assert_bool(NetEventCodec.encode_hazard_hit(_buf(FINISH_BYTES), 0, 0, 0, 0)).is_false()
	assert_array(Array(h)).is_equal(Array(_buf(HAZARD_HIT_BYTES)))
	var f: PackedByteArray = _buf(FINISH_BYTES)
	assert_bool(NetEventCodec.encode_finish(f, U8_PAST, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_finish(f, SLOT_PAST, 0.0)).is_false()
	assert_bool(NetEventCodec.encode_finish(f, 0, NAN)).is_false()
	assert_bool(NetEventCodec.encode_finish(f, 0, -INF)).is_false()
	assert_bool(NetEventCodec.encode_finish(_buf(HAZARD_HIT_BYTES), 0, 0.0)).is_false()
	assert_array(Array(f)).is_equal(Array(_buf(FINISH_BYTES)))


func test_each_encoder_refuses_a_buffer_one_byte_short_or_long_and_leaves_it_zero() -> void:
	for d: int in [-1, 1]:
		var b: PackedByteArray = _buf(BUMP_BYTES + d)
		assert_bool(NetEventCodec.encode_bump(b, BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH)).is_false()
		assert_array(Array(b)).is_equal(Array(_buf(BUMP_BYTES + d)))
		var i: PackedByteArray = _buf(ITEM_HIT_BYTES + d)
		assert_bool(NetEventCodec.encode_item_hit(i, ITEM_SEQ, ITEM_VICTIM, true, ITEM_TICK, ITEM_KIND)).is_false()
		assert_array(Array(i)).is_equal(Array(_buf(ITEM_HIT_BYTES + d)))
		var h: PackedByteArray = _buf(HAZARD_HIT_BYTES + d)
		assert_bool(NetEventCodec.encode_hazard_hit(h, HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK)) \
				.is_false()
		assert_array(Array(h)).is_equal(Array(_buf(HAZARD_HIT_BYTES + d)))
		var f: PackedByteArray = _buf(FINISH_BYTES + d)
		assert_bool(NetEventCodec.encode_finish(f, FINISH_SLOT, FINISH_TIME)).is_false()
		assert_array(Array(f)).is_equal(Array(_buf(FINISH_BYTES + d)))


# --- golden bytes (ADR-0006 section 4 layout) ---------------------------------------------------------------------

func test_each_kind_encodes_to_its_golden_bytes() -> void:
	var bump: Array = Array(_bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH))
	var item: Array = Array(_item(ITEM_SEQ, ITEM_VICTIM, true, ITEM_TICK, ITEM_KIND))
	var hazard: Array = Array(_hazard(HAZARD_SLOT, HAZARD_COLLIDER, HAZARD_OUTCOME, HAZARD_TICK))
	var finish: Array = Array(_finish(FINISH_SLOT, FINISH_TIME_LARGE))
	assert_array(bump).is_equal(Array(PackedByteArray(GOLDEN_BUMP)))
	assert_array(item).is_equal(Array(PackedByteArray(GOLDEN_ITEM_HIT)))
	assert_array(hazard).is_equal(Array(PackedByteArray(GOLDEN_HAZARD_HIT)))
	assert_array(finish).is_equal(Array(PackedByteArray(GOLDEN_FINISH)))


# --- slot range -----------------------------------------------------------------------------------------------------

func test_decode_refuses_slot_fields_of_32_and_255_for_every_kind() -> void:
	var ev: NetEvent = NetEvent.new()
	var cases: Array = [[PackedByteArray(GOLDEN_BUMP), NetEventCodec.OFF_BUMP_TO_SLOT],
			[PackedByteArray(GOLDEN_BUMP), NetEventCodec.OFF_BUMP_FROM_SLOT],
			[PackedByteArray(GOLDEN_ITEM_HIT), NetEventCodec.OFF_ITEM_VICTIM],
			[PackedByteArray(GOLDEN_HAZARD_HIT), NetEventCodec.OFF_HAZARD_SLOT],
			[PackedByteArray(GOLDEN_FINISH), NetEventCodec.OFF_FINISH_SLOT]]
	for c: Array in cases:
		var good: PackedByteArray = c[0]
		assert_bool(NetEventCodec.decode(good, ev)).is_true()
		for v: int in SLOT_BAD_BYTES:
			var b: PackedByteArray = good.duplicate()
			b.encode_u8(c[1], v)
			assert_bool(NetEventCodec.decode(b, ev)).override_failure_message("kind %d offset %d value %d"
					% [good.decode_u8(0), c[1], v]).is_false()


# --- NetEvent reuse -------------------------------------------------------------------------------------------------

func test_a_second_decode_keeps_the_other_kinds_fields() -> void:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(_bump(BUMP_TO, BUMP_FROM, BUMP_TICK, BUMP_IMPULSE, BUMP_STRENGTH), ev)).is_true()
	assert_bool(NetEventCodec.decode(_finish(FINISH_SLOT, FINISH_TIME_LARGE), ev)).is_true()
	assert_int(ev.kind).is_equal(NetEventCodec.Kind.FINISH)
	assert_int(ev.slot).is_equal(FINISH_SLOT)
	assert_float(ev.finish_time).is_equal(FINISH_TIME_LARGE)
	assert_int(ev.to_slot).is_equal(BUMP_TO)
	assert_int(ev.from_slot).is_equal(BUMP_FROM)
	assert_int(ev.tick).is_equal(BUMP_TICK)
	assert_vector(ev.impulse).is_equal(BUMP_IMPULSE)
	assert_float(ev.strength).is_equal(BUMP_STRENGTH)
