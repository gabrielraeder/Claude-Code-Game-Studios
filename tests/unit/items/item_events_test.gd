extends GdUnitTestSuite
## Core-rebuild story 053, the item event kinds 5 to 7 in NetEventCodec (ADR-0006 section 4 follow-up: the frozen
## item spawn, box take and box taken messages move into the reliable event envelope). Blocks: sizes, golden bytes,
## round trip per kind with edge values, the owner_slot rule per kind, malformed buffers and out-of-range fields
## refused with nothing written and `out` untouched. f16 fixtures are exactly representable, so round trips are exact.

## Sizes, kind byte included (codec doc table).
const ITEM_USE_BYTES: int = 30
const BOX_TAKE_BYTES: int = 9
const BOX_TAKEN_BYTES: int = 9
const KIND_PAST_ITEMS: int = 8

## Golden bytes, hand-computed from the codec doc table (little-endian; f32 1.5 = 0x3FC00000, -2 = 0xC0000000,
## 1024 = 0x44800000; f16 0.5 = 0x3800, -1 = 0xBC00).
const GOLDEN_ITEM_USE: Array[int] = [0x05, 0xC9, 0x2C, 0x01, 0x00, 0x06, 0x03, 0x00, 0x5E, 0xD0, 0xB2, 0xFF,
		0x00, 0x00, 0xC0, 0x3F, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x80, 0x44, 0x00, 0x38, 0x00, 0x00, 0x00, 0xBC]
const GOLDEN_BOX_TAKE: Array[int] = [0x06, 0x0B, 0x2C, 0x01, 0x01, 0x90, 0x5F, 0x01, 0x00]
const GOLDEN_BOX_TAKEN: Array[int] = [0x07, 0xFF, 0xFF, 0x04, 0xFF, 0x40, 0xE2, 0x01, 0x00]

const USE_SEQ: int = 77001
const USE_OWNER: int = 6
const USE_KIND: int = 3
const USE_TICK: int = 3000000000
const USE_TARGET: int = 9
const USE_POSITION: Vector3 = Vector3(1.5, -2.0, 1024.0)
const USE_DIRECTION: Vector3 = Vector3(0.5, 0.0, -1.0)
const TAKE_SLOT: int = 11
const TAKE_BOX: int = 300
const TAKE_TICK: int = 90000
const TAKEN_SLOT: int = 4
const TAKEN_KIND: int = 2
const TAKEN_TICK: int = 123456

## Edges.
const SLOT_TOP: int = 31
const SLOT_PAST: int = 32
const U32_TOP: int = 4294967295
const U32_PAST: int = 4294967296
const ITEM_TOP: int = 254
const U8_PAST: int = 256
const HALF_TOP: float = 65504.0
const HALF_OVERFLOW: float = 70000.0
const HALF_INF_BITS: int = 0x7C00
## A non-finite f32 bit pattern (quiet NaN).
const F32_NAN_BITS: int = 0x7FC00000
## A target byte that is neither a slot nor NO_TARGET.
const TARGET_BAD: int = 40


func _buf(size: int) -> PackedByteArray:
	var b: PackedByteArray = PackedByteArray()
	b.resize(size)
	return b


func _use(seq: int, owner: int, item_kind: int, tick: int, target: int, pos: Vector3, dir: Vector3) -> PackedByteArray:
	var b: PackedByteArray = _buf(ITEM_USE_BYTES)
	assert_bool(NetEventCodec.encode_item_use(b, seq, owner, item_kind, tick, target, pos, dir)).is_true()
	return b


func _take(slot: int, box: int, wants: bool, tick: int) -> PackedByteArray:
	var b: PackedByteArray = _buf(BOX_TAKE_BYTES)
	assert_bool(NetEventCodec.encode_box_take(b, slot, box, wants, tick)).is_true()
	return b


func _taken(box: int, slot: int, item_kind: int, tick: int) -> PackedByteArray:
	var b: PackedByteArray = _buf(BOX_TAKEN_BYTES)
	assert_bool(NetEventCodec.encode_box_taken(b, box, slot, item_kind, tick)).is_true()
	return b


func _decoded(bytes: PackedByteArray) -> NetEvent:
	var ev: NetEvent = NetEvent.new()
	assert_bool(NetEventCodec.decode(bytes, ev)).is_true()
	return ev


func test_item_kinds_have_their_sizes_and_the_next_byte_is_not_a_kind() -> void:
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_USE)).is_equal(ITEM_USE_BYTES)
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.BOX_TAKE)).is_equal(BOX_TAKE_BYTES)
	assert_int(NetEventCodec.size_of(NetEventCodec.Kind.BOX_TAKEN)).is_equal(BOX_TAKEN_BYTES)
	assert_int(NetEventCodec.size_of(KIND_PAST_ITEMS)).is_equal(-1)
	var unknown: PackedByteArray = _buf(BOX_TAKE_BYTES)
	unknown.encode_u8(0, KIND_PAST_ITEMS)
	assert_int(NetEventCodec.kind_of(unknown)).is_equal(-1)
	assert_int(NetEventCodec.owner_slot(unknown)).is_equal(-1)


func test_item_kinds_encode_to_the_golden_bytes() -> void:
	assert_array(Array(_use(USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, NetEventCodec.NO_TARGET, USE_POSITION,
			USE_DIRECTION))).is_equal(GOLDEN_ITEM_USE)
	assert_array(Array(_take(TAKE_SLOT, TAKE_BOX, true, TAKE_TICK))).is_equal(GOLDEN_BOX_TAKE)
	assert_array(Array(_taken(NetEventCodec.BOX_MAX, TAKEN_SLOT, NetEventCodec.ITEM_NONE, TAKEN_TICK))) \
			.is_equal(GOLDEN_BOX_TAKEN)


func test_item_use_round_trips_every_field_with_edges() -> void:
	var cases: Array = [[USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET],
			[U32_TOP, SLOT_TOP, ITEM_TOP, 0, NetEventCodec.NO_TARGET], [0, 0, 0, U32_TOP, SLOT_TOP]]
	for c: Array in cases:
		var ev: NetEvent = _decoded(_use(c[0], c[1], c[2], c[3], c[4], USE_POSITION, USE_DIRECTION))
		assert_int(ev.kind).is_equal(NetEventCodec.Kind.ITEM_USE)
		assert_int(ev.seq).is_equal(c[0])
		assert_int(ev.owner).is_equal(c[1])
		assert_int(ev.item_kind).is_equal(c[2])
		assert_int(ev.tick).is_equal(c[3])
		assert_int(ev.target).is_equal(c[4])
		assert_vector(ev.position).is_equal(USE_POSITION)
		assert_vector(ev.direction).is_equal(USE_DIRECTION)


func test_item_use_direction_clamps_f16_overflow() -> void:
	var ev: NetEvent = _decoded(_use(USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION,
			Vector3(HALF_OVERFLOW, -HALF_OVERFLOW, 0.0)))
	assert_vector(ev.direction).is_equal(Vector3(HALF_TOP, -HALF_TOP, 0.0))


func test_box_take_and_box_taken_round_trip_every_field_with_edges() -> void:
	for wants: bool in [true, false]:
		for box: int in [0, TAKE_BOX, NetEventCodec.BOX_MAX]:
			var ev: NetEvent = _decoded(_take(SLOT_TOP, box, wants, U32_TOP))
			assert_int(ev.kind).is_equal(NetEventCodec.Kind.BOX_TAKE)
			assert_int(ev.slot).is_equal(SLOT_TOP)
			assert_int(ev.box).is_equal(box)
			assert_bool(ev.wants_item).is_equal(wants)
			assert_int(ev.tick).is_equal(U32_TOP)
	for item: int in [0, TAKEN_KIND, NetEventCodec.ITEM_NONE]:
		var ev: NetEvent = _decoded(_taken(TAKE_BOX, TAKEN_SLOT, item, TAKEN_TICK))
		assert_int(ev.kind).is_equal(NetEventCodec.Kind.BOX_TAKEN)
		assert_int(ev.box).is_equal(TAKE_BOX)
		assert_int(ev.slot).is_equal(TAKEN_SLOT)
		assert_int(ev.item_kind).is_equal(item)
		assert_int(ev.tick).is_equal(TAKEN_TICK)


func test_owner_slot_is_owner_for_item_use_slot_for_box_take_and_host_only_for_box_taken() -> void:
	assert_int(NetEventCodec.owner_slot(_use(USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION,
			USE_DIRECTION))).is_equal(USE_OWNER)
	assert_int(NetEventCodec.owner_slot(_take(TAKE_SLOT, TAKE_BOX, true, TAKE_TICK))).is_equal(TAKE_SLOT)
	assert_int(NetEventCodec.owner_slot(_taken(TAKE_BOX, TAKEN_SLOT, TAKEN_KIND, TAKEN_TICK))) \
			.is_equal(NetEventCodec.OWNER_HOST)
	assert_int(NetEventCodec.OWNER_HOST).is_less(0)


func test_short_or_long_item_events_are_refused() -> void:
	var ev: NetEvent = NetEvent.new()
	var goods: Array[PackedByteArray] = [
			_use(USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION, USE_DIRECTION),
			_take(TAKE_SLOT, TAKE_BOX, true, TAKE_TICK), _taken(TAKE_BOX, TAKEN_SLOT, TAKEN_KIND, TAKEN_TICK)]
	for good: PackedByteArray in goods:
		var short: PackedByteArray = good.slice(0, good.size() - 1)
		var long: PackedByteArray = good.duplicate()
		long.append(0)
		for bad: PackedByteArray in [short, long]:
			var what: String = "kind %d size %d" % [good.decode_u8(0), bad.size()]
			assert_int(NetEventCodec.kind_of(bad)).override_failure_message(what).is_equal(-1)
			assert_int(NetEventCodec.owner_slot(bad)).override_failure_message(what).is_equal(-1)
			assert_bool(NetEventCodec.decode(bad, ev)).override_failure_message(what).is_false()


func test_encode_refuses_out_of_range_fields_and_writes_nothing() -> void:
	var zero_use: PackedByteArray = _buf(ITEM_USE_BYTES)
	var use_cases: Array = [
			[USE_SEQ, SLOT_PAST, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION, USE_DIRECTION],
			[USE_SEQ, USE_OWNER, NetEventCodec.ITEM_NONE, USE_TICK, USE_TARGET, USE_POSITION, USE_DIRECTION],
			[USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, SLOT_PAST, USE_POSITION, USE_DIRECTION],
			[U32_PAST, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION, USE_DIRECTION],
			[USE_SEQ, USE_OWNER, USE_KIND, -1, USE_TARGET, USE_POSITION, USE_DIRECTION],
			[USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, Vector3(NAN, 0.0, 0.0), USE_DIRECTION],
			[USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION, Vector3(0.0, INF, 0.0)]]
	for c: Array in use_cases:
		var b: PackedByteArray = _buf(ITEM_USE_BYTES)
		assert_bool(NetEventCodec.encode_item_use(b, c[0], c[1], c[2], c[3], c[4], c[5], c[6])) \
				.override_failure_message(str(c)).is_false()
		assert_array(Array(b)).override_failure_message(str(c)).is_equal(Array(zero_use))
	var wrong: PackedByteArray = _buf(ITEM_USE_BYTES - 1)
	assert_bool(NetEventCodec.encode_item_use(wrong, USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET,
			USE_POSITION, USE_DIRECTION)).is_false()
	var zero_take: PackedByteArray = _buf(BOX_TAKE_BYTES)
	for c: Array in [[SLOT_PAST, TAKE_BOX, TAKE_TICK], [TAKE_SLOT, -1, TAKE_TICK],
			[TAKE_SLOT, NetEventCodec.BOX_MAX + 1, TAKE_TICK], [TAKE_SLOT, TAKE_BOX, U32_PAST]]:
		var b: PackedByteArray = _buf(BOX_TAKE_BYTES)
		assert_bool(NetEventCodec.encode_box_take(b, c[0], c[1], true, c[2])).override_failure_message(str(c)).is_false()
		assert_array(Array(b)).override_failure_message(str(c)).is_equal(Array(zero_take))
	for c: Array in [[TAKE_BOX, SLOT_PAST, TAKEN_KIND, TAKEN_TICK], [TAKE_BOX, TAKEN_SLOT, U8_PAST, TAKEN_TICK],
			[NetEventCodec.BOX_MAX + 1, TAKEN_SLOT, TAKEN_KIND, TAKEN_TICK], [TAKE_BOX, TAKEN_SLOT, TAKEN_KIND, -1]]:
		var b: PackedByteArray = _buf(BOX_TAKEN_BYTES)
		assert_bool(NetEventCodec.encode_box_taken(b, c[0], c[1], c[2], c[3])).override_failure_message(str(c)) \
				.is_false()
		assert_array(Array(b)).override_failure_message(str(c)).is_equal(Array(zero_take))


func test_decode_refuses_bad_bytes_and_leaves_out_untouched() -> void:
	var good_use: PackedByteArray = _use(USE_SEQ, USE_OWNER, USE_KIND, USE_TICK, USE_TARGET, USE_POSITION,
			USE_DIRECTION)
	var bads: Array[PackedByteArray] = []
	var b: PackedByteArray = good_use.duplicate()
	b.encode_u8(NetEventCodec.OFF_USE_OWNER, SLOT_PAST)
	bads.append(b)
	b = good_use.duplicate()
	b.encode_u8(NetEventCodec.OFF_USE_TARGET, TARGET_BAD)
	bads.append(b)
	b = good_use.duplicate()
	b.encode_u8(NetEventCodec.OFF_USE_KIND, NetEventCodec.ITEM_NONE)
	bads.append(b)
	b = good_use.duplicate()
	b.encode_u32(NetEventCodec.OFF_USE_POSITION + 4, F32_NAN_BITS)
	bads.append(b)
	b = good_use.duplicate()
	b.encode_u16(NetEventCodec.OFF_USE_DIRECTION + 2, HALF_INF_BITS)
	bads.append(b)
	var good_take: PackedByteArray = _take(TAKE_SLOT, TAKE_BOX, true, TAKE_TICK)
	b = good_take.duplicate()
	b.encode_u8(NetEventCodec.OFF_TAKE_WANTS, 2)
	bads.append(b)
	b = good_take.duplicate()
	b.encode_u8(NetEventCodec.OFF_TAKE_SLOT, SLOT_PAST)
	bads.append(b)
	b = _taken(TAKE_BOX, TAKEN_SLOT, TAKEN_KIND, TAKEN_TICK)
	b.encode_u8(NetEventCodec.OFF_TAKEN_SLOT, SLOT_PAST)
	bads.append(b)
	for bad: PackedByteArray in bads:
		var ev: NetEvent = NetEvent.new()
		assert_bool(NetEventCodec.decode(bad, ev)).override_failure_message(str(Array(bad))).is_false()
		assert_int(ev.kind).override_failure_message(str(Array(bad))).is_equal(0)
		assert_int(ev.box).is_equal(0)
		assert_int(ev.owner).is_equal(0)
