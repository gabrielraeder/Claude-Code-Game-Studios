extends GdUnitTestSuite
## Core-rebuild story 044, RaceConfig (ADR-0006 section 6, Validation Criteria 7). Blocks: round trip with track
## identity, mirror and seed edges and the slot table; check_package codes 0-3 with SOURCE_MISMATCH first; owner_of;
## malformed bytes refused. Fixtures are constants and factory functions; no file I/O.

const TRACK_KEY: String = "res://assets/tracks/core/castle_circuit.track.res"
const TRACK_KEY_ONE_CHAR: String = "a"
const SOURCE_SHA: String = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const OTHER_SOURCE_SHA: String = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
const BAKE_KEY: String = "aaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbccccccccccccccccdddddddddddddddd"
const OTHER_BAKE_KEY: String = "1111111111111111222222222222222233333333333333334444444444444444"
const SEED: int = 8675309
const SEED_EDGES: Array[int] = [0, 9223372036854775807, -9223372036854775807 - 1, -1]
const LAPS: int = 3
const GO_TICK: int = 240
const U8_TOP: int = 255
const U32_TOP: int = 4294967295
const PEER_TOP: int = 2147483647
const HOST_PEER: int = 1
const CLIENT_PEER: int = 1394827
## Slot rows: slot, owner_peer, racer_id, vehicle_id, is_bot (1/0).
const SLOT_ROWS: Array[Array] = [[0, HOST_PEER, 2, 1, 0], [5, CLIENT_PEER, 7, 0, 0], [31, HOST_PEER, 255, 255, 1]]
const MAX_SLOTS: int = 32
## Wire size of the fixture: 2 + track_key + 143 + 8 per row.
const FIXTURE_BYTES: int = 2 + 49 + 143 + 3 * 8
## The largest config: track_key 255, 32 rows; under the ADR's 1 KB.
const LARGEST_BYTES: int = 656
const CONTROL_MESSAGE_LIMIT: int = 1024
const OLD_VERSION: int = 9
const TWO_EDGE_CHARS: String = " ~"
## Bytes just outside the accepted ranges: below space; "/" ":" "`" around the hex digits and letters.
const KEY_BYTE_BELOW: int = 0x1F
const HEX_NEIGHBOURS: Array[int] = [0x2F, 0x3A, 0x60]
const HEX_NEIGHBOUR_CHARS: Array[String] = ["/", ":", "`"]
const SLOT_COUNT_PAST: int = 33
const SHORT_TAIL_BYTES: int = 100


func _row(v: Array) -> RaceSlot:
	var r: RaceSlot = RaceSlot.new()
	r.slot = v[0]
	r.owner_peer = v[1]
	r.racer_id = v[2]
	r.vehicle_id = v[3]
	r.is_bot = v[4] == 1
	return r


func _config(mirror: bool, seed_value: int) -> RaceConfig:
	var c: RaceConfig = RaceConfig.new()
	c.track_key = TRACK_KEY
	c.source_sha256 = SOURCE_SHA
	c.bake_key = BAKE_KEY
	c.mirror = mirror
	c.race_seed = seed_value
	c.laps = LAPS
	c.go_tick = GO_TICK
	for v: Array in SLOT_ROWS:
		c.slots.append(_row(v))
	return c


func _assert_same(a: RaceConfig, b: RaceConfig) -> void:
	assert_object(b).is_not_null()
	assert_int(b.version).is_equal(a.version)
	assert_str(b.track_key).is_equal(a.track_key)
	assert_str(b.source_sha256).is_equal(a.source_sha256)
	assert_str(b.bake_key).is_equal(a.bake_key)
	assert_bool(b.mirror).is_equal(a.mirror)
	assert_int(b.race_seed).is_equal(a.race_seed)
	assert_int(b.laps).is_equal(a.laps)
	assert_int(b.go_tick).is_equal(a.go_tick)
	assert_int(b.slots.size()).is_equal(a.slots.size())
	for i: int in a.slots.size():
		assert_int(b.slots[i].slot).is_equal(a.slots[i].slot)
		assert_int(b.slots[i].owner_peer).is_equal(a.slots[i].owner_peer)
		assert_int(b.slots[i].racer_id).is_equal(a.slots[i].racer_id)
		assert_int(b.slots[i].vehicle_id).is_equal(a.slots[i].vehicle_id)
		assert_bool(b.slots[i].is_bot).is_equal(a.slots[i].is_bot)


# --- AC RaceConfig round trip -------------------------------------------------------------------------------------

func test_round_trip_is_exact_for_track_identity_mirror_seed_and_slots() -> void:
	var c: RaceConfig = _config(true, SEED)
	var bytes: PackedByteArray = c.encode()
	assert_int(bytes.size()).is_equal(FIXTURE_BYTES)
	assert_int(bytes.size()).is_equal(RaceConfig.encoded_size(TRACK_KEY.length(), SLOT_ROWS.size()))
	assert_int(bytes.decode_u8(0)).is_equal(SnapshotCodec.VERSION)
	var d: RaceConfig = RaceConfig.decode(bytes)
	_assert_same(c, d)
	assert_str(d.track_key).is_equal(TRACK_KEY)
	assert_str(d.source_sha256).is_equal(SOURCE_SHA)
	assert_str(d.bake_key).is_equal(BAKE_KEY)
	assert_bool(d.mirror).is_true()
	assert_int(d.race_seed).is_equal(SEED)
	assert_int(d.version).is_equal(SnapshotCodec.VERSION)


func test_round_trip_mirror_false_and_true_both_survive() -> void:
	for m: bool in [false, true]:
		var d: RaceConfig = RaceConfig.decode(_config(m, SEED).encode())
		assert_object(d).is_not_null()
		assert_bool(d.mirror).override_failure_message("mirror %s" % m).is_equal(m)


func test_round_trip_seed_edges_zero_max_min_and_minus_one() -> void:
	for s: int in SEED_EDGES:
		var d: RaceConfig = RaceConfig.decode(_config(false, s).encode())
		assert_object(d).is_not_null()
		assert_int(d.race_seed).override_failure_message("seed %d" % s).is_equal(s)


func test_round_trip_field_edges_and_the_largest_config_stays_under_1_kb() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.track_key = TRACK_KEY_ONE_CHAR
	c.laps = U8_TOP
	c.go_tick = U32_TOP
	c.slots.clear()
	_assert_same(c, RaceConfig.decode(c.encode()))
	c.go_tick = 0
	c.laps = 1
	c.track_key = "k".repeat(U8_TOP)
	for s: int in MAX_SLOTS:
		c.slots.append(_row([s, PEER_TOP if s % 2 == 0 else HOST_PEER, s, U8_TOP - s, s % 2]))
	var bytes: PackedByteArray = c.encode()
	assert_int(bytes.size()).is_equal(LARGEST_BYTES)
	assert_int(bytes.size()).is_less(CONTROL_MESSAGE_LIMIT)
	_assert_same(c, RaceConfig.decode(bytes))


# --- AC Package check ---------------------------------------------------------------------------------------------

func test_check_package_ok_when_source_and_bake_match() -> void:
	assert_int(_config(false, SEED).check_package(true, SOURCE_SHA, BAKE_KEY)).is_equal(RaceConfig.ReadyCode.OK)
	assert_int(RaceConfig.ReadyCode.OK).is_equal(0)


func test_check_package_track_missing_is_1_whatever_the_hashes() -> void:
	var c: RaceConfig = _config(false, SEED)
	assert_int(c.check_package(false, SOURCE_SHA, BAKE_KEY)).is_equal(1)
	assert_int(c.check_package(false, OTHER_SOURCE_SHA, OTHER_BAKE_KEY)).is_equal(RaceConfig.ReadyCode.TRACK_MISSING)


func test_check_package_source_mismatch_is_2_even_when_bake_key_also_differs() -> void:
	var c: RaceConfig = _config(false, SEED)
	assert_int(c.check_package(true, OTHER_SOURCE_SHA, BAKE_KEY)).is_equal(2)
	assert_int(c.check_package(true, OTHER_SOURCE_SHA, OTHER_BAKE_KEY)).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)
	assert_int(c.check_package(true, "", "")).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)


func test_check_package_empty_source_is_a_source_mismatch_even_against_an_empty_config() -> void:
	var c: RaceConfig = RaceConfig.new()
	assert_int(c.check_package(true, "", "")).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)
	assert_int(c.check_package(true, "", BAKE_KEY)).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)
	assert_int(_config(false, SEED).check_package(true, "", BAKE_KEY)).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)


func test_check_package_bake_mismatch_is_3_when_only_bake_key_differs() -> void:
	assert_int(_config(false, SEED).check_package(true, SOURCE_SHA, OTHER_BAKE_KEY)).is_equal(3)
	assert_int(RaceConfig.ReadyCode.BAKE_MISMATCH).is_equal(3)


func test_check_package_works_on_a_decoded_config() -> void:
	var d: RaceConfig = RaceConfig.decode(_config(true, SEED).encode())
	assert_int(d.check_package(true, SOURCE_SHA, BAKE_KEY)).is_equal(RaceConfig.ReadyCode.OK)
	assert_int(d.check_package(true, OTHER_SOURCE_SHA, OTHER_BAKE_KEY)).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)
	assert_int(d.check_package(true, SOURCE_SHA, OTHER_BAKE_KEY)).is_equal(RaceConfig.ReadyCode.BAKE_MISMATCH)


# --- owner_of -----------------------------------------------------------------------------------------------------

func test_owner_of_returns_the_slot_owner_or_minus_one() -> void:
	var d: RaceConfig = RaceConfig.decode(_config(false, SEED).encode())
	assert_int(d.owner_of(0)).is_equal(HOST_PEER)
	assert_int(d.owner_of(5)).is_equal(CLIENT_PEER)
	assert_int(d.owner_of(31)).is_equal(HOST_PEER)
	assert_int(d.owner_of(1)).is_equal(-1)
	assert_int(d.owner_of(-1)).is_equal(-1)


# --- refusals -----------------------------------------------------------------------------------------------------

func test_encode_refuses_invalid_fields_with_empty_bytes() -> void:
	var cases: Array[Callable] = [
		func(c: RaceConfig) -> void: c.track_key = "",
		func(c: RaceConfig) -> void: c.track_key = "k".repeat(U8_TOP + 1),
		func(c: RaceConfig) -> void: c.track_key = "res://tr\u00e4ck",
		func(c: RaceConfig) -> void: c.source_sha256 = SOURCE_SHA.to_upper(),
		func(c: RaceConfig) -> void: c.source_sha256 = SOURCE_SHA.substr(1),
		func(c: RaceConfig) -> void: c.bake_key = BAKE_KEY + "0",
		func(c: RaceConfig) -> void: c.bake_key = "g".repeat(64),
		func(c: RaceConfig) -> void: c.laps = 0,
		func(c: RaceConfig) -> void: c.laps = U8_TOP + 1,
		func(c: RaceConfig) -> void: c.go_tick = -1,
		func(c: RaceConfig) -> void: c.go_tick = U32_TOP + 1,
		func(c: RaceConfig) -> void: c.version = U8_TOP + 1,
		func(c: RaceConfig) -> void: c.version = -1,
		func(c: RaceConfig) -> void: c.slots[2].owner_peer = CLIENT_PEER,
		func(c: RaceConfig) -> void: c.slots[1].slot = 0,
		func(c: RaceConfig) -> void: c.slots[1].slot = MAX_SLOTS,
		func(c: RaceConfig) -> void: c.slots[1].owner_peer = 0,
		func(c: RaceConfig) -> void: c.slots[1].owner_peer = PEER_TOP + 1,
		func(c: RaceConfig) -> void: c.slots[1].racer_id = U8_TOP + 1,
		func(c: RaceConfig) -> void: c.slots[1].vehicle_id = -1,
		func(c: RaceConfig) -> void: c.slots[1] = null,
	]
	for i: int in cases.size():
		var c: RaceConfig = _config(false, SEED)
		cases[i].call(c)
		assert_int(c.encode().size()).override_failure_message("case %d" % i).is_equal(0)
	var too_many: RaceConfig = _config(false, SEED)
	too_many.slots.clear()
	for s: int in MAX_SLOTS + 1:
		too_many.slots.append(_row([s % MAX_SLOTS, HOST_PEER, 0, 0, 1]))
	assert_int(too_many.encode().size()).is_equal(0)


func test_decode_refuses_wrong_version_and_wrong_lengths() -> void:
	var good: PackedByteArray = _config(false, SEED).encode()
	var old: RaceConfig = _config(false, SEED)
	old.version = OLD_VERSION
	assert_object(RaceConfig.decode(old.encode())).is_null()
	assert_object(RaceConfig.decode(PackedByteArray())).is_null()
	assert_object(RaceConfig.decode(good.slice(0, 1))).is_null()
	for cut: int in [1, RaceConfig.SLOT_ROW_SIZE, good.size() - 2]:
		assert_object(RaceConfig.decode(good.slice(0, good.size() - cut))).override_failure_message("cut %d" % cut) \
				.is_null()
	var long: PackedByteArray = good.duplicate()
	long.append(0)
	assert_object(RaceConfig.decode(long)).is_null()


func test_decode_refuses_out_of_range_bytes() -> void:
	var good: PackedByteArray = _config(false, SEED).encode()
	var at: int = RaceConfig.HEAD_SIZE + TRACK_KEY.length()
	var rows: int = at + RaceConfig.BODY_SIZE
	var row1: int = rows + RaceConfig.SLOT_ROW_SIZE
	# offset, bad byte value
	var cases: Array[Vector2i] = [
		Vector2i(1, 0),                                               # empty track_key
		Vector2i(RaceConfig.HEAD_SIZE, 0x7F),                         # non-printable track_key byte
		Vector2i(RaceConfig.HEAD_SIZE + 3, 0xC3),                     # non-ASCII track_key byte
		Vector2i(at + RaceConfig.OFF_SOURCE, 0x41),                   # uppercase hex
		Vector2i(at + RaceConfig.OFF_BAKE + 63, 0x67),                # 'g'
		Vector2i(at + RaceConfig.OFF_MIRROR, 2),
		Vector2i(at + RaceConfig.OFF_LAPS, 0),
		Vector2i(at + RaceConfig.OFF_SLOT_COUNT, 4),                  # count disagrees with length
		Vector2i(row1 + RaceConfig.OFF_ROW_SLOT, 0),                  # duplicate slot 0
		Vector2i(row1 + RaceConfig.OFF_ROW_SLOT, MAX_SLOTS),
		Vector2i(row1 + RaceConfig.OFF_ROW_BOT, 2),
	]
	for c: Vector2i in cases:
		var b: PackedByteArray = good.duplicate()
		b.encode_u8(c.x, c.y)
		assert_object(RaceConfig.decode(b)).override_failure_message("offset %d value %d" % [c.x, c.y]).is_null()
	var zero_owner: PackedByteArray = good.duplicate()
	zero_owner.encode_u32(row1 + RaceConfig.OFF_ROW_OWNER, 0)
	assert_object(RaceConfig.decode(zero_owner)).is_null()
	var big_owner: PackedByteArray = good.duplicate()
	big_owner.encode_u32(row1 + RaceConfig.OFF_ROW_OWNER, PEER_TOP + 1)
	assert_object(RaceConfig.decode(big_owner)).is_null()


func test_a_newer_version_encodes_but_decode_refuses_it() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.version = SnapshotCodec.VERSION + 1
	var bytes: PackedByteArray = c.encode()
	assert_int(bytes.size()).is_equal(FIXTURE_BYTES)
	assert_object(RaceConfig.decode(bytes)).is_null()


func test_decode_refuses_a_zero_key_length_with_an_otherwise_consistent_length() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.track_key = TRACK_KEY_ONE_CHAR
	var bytes: PackedByteArray = c.encode()
	assert_object(RaceConfig.decode(bytes)).is_not_null()
	var b: PackedByteArray = PackedByteArray([SnapshotCodec.VERSION, 0]) + bytes.slice(3)
	assert_int(b.size()).is_equal(RaceConfig.encoded_size(0, SLOT_ROWS.size()))
	assert_object(RaceConfig.decode(b)).is_null()


func test_character_range_edges_on_track_key_and_hashes() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.track_key = TWO_EDGE_CHARS
	var d: RaceConfig = RaceConfig.decode(c.encode())
	assert_object(d).is_not_null()
	assert_str(d.track_key).is_equal(TWO_EDGE_CHARS)
	var good: PackedByteArray = _config(false, SEED).encode()
	var low: PackedByteArray = good.duplicate()
	low.encode_u8(RaceConfig.HEAD_SIZE, KEY_BYTE_BELOW)
	assert_object(RaceConfig.decode(low)).is_null()
	var at: int = RaceConfig.HEAD_SIZE + TRACK_KEY.length()
	for v: int in HEX_NEIGHBOURS:
		for off: int in [at + RaceConfig.OFF_SOURCE, at + RaceConfig.OFF_BAKE]:
			var b: PackedByteArray = good.duplicate()
			b.encode_u8(off, v)
			assert_object(RaceConfig.decode(b)).override_failure_message("offset %d value %d" % [off, v]).is_null()
	for ch: String in HEX_NEIGHBOUR_CHARS:
		var e: RaceConfig = _config(false, SEED)
		e.source_sha256 = ch + SOURCE_SHA.substr(1)
		assert_int(e.encode().size()).override_failure_message("source %s" % ch).is_equal(0)
		e = _config(false, SEED)
		e.bake_key = ch + BAKE_KEY.substr(1)
		assert_int(e.encode().size()).override_failure_message("bake %s" % ch).is_equal(0)


func test_bot_rows_must_be_owned_by_the_host_on_encode_and_decode() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.slots[1].is_bot = true
	assert_int(c.encode().size()).is_equal(0)
	var good: PackedByteArray = _config(false, SEED).encode()
	var row1: int = RaceConfig.HEAD_SIZE + TRACK_KEY.length() + RaceConfig.BODY_SIZE + RaceConfig.SLOT_ROW_SIZE
	var b: PackedByteArray = good.duplicate()
	b.encode_u8(row1 + RaceConfig.OFF_ROW_BOT, 1)
	assert_object(RaceConfig.decode(b)).is_null()


func test_decode_refuses_slot_count_33_and_key_length_255_on_a_short_buffer() -> void:
	var c: RaceConfig = _config(false, SEED)
	c.slots.clear()
	var b: PackedByteArray = c.encode()
	var at: int = RaceConfig.HEAD_SIZE + TRACK_KEY.length()
	b.encode_u8(at + RaceConfig.OFF_SLOT_COUNT, SLOT_COUNT_PAST)
	b.resize(RaceConfig.encoded_size(TRACK_KEY.length(), SLOT_COUNT_PAST))
	assert_object(RaceConfig.decode(b)).is_null()
	var short: PackedByteArray = PackedByteArray([SnapshotCodec.VERSION, U8_TOP])
	short.resize(RaceConfig.HEAD_SIZE + SHORT_TAIL_BYTES)
	assert_object(RaceConfig.decode(short)).is_null()
