extends GdUnitTestSuite
## Core-rebuild story 043, SnapshotCodec VERSION 10 (ADR-0006 Validation Criteria 1). One block per acceptance criterion:
## sizes and refusal, position, rotation, scalars. Every random sweep uses a fixed RandomNumberGenerator seed, so each run
## sees the same numbers.

## ADR-0006 sizes.
const RECORD_BYTES: int = 41
const HEADER_BYTES: int = 2
## 12 records: the ADR's packet size under one 1200 B MTU.
const TWELVE_RECORD_PACKET_BYTES: int = 494

## Position bound: the story's 0.123 mm (ADR measured 2^-13 m = 0.1220703 mm).
const POSITION_TOLERANCE: float = 0.000123
## One position wire step, 2^-12 m.
const POSITION_STEP: float = 1.0 / 4096.0
## Largest wire position: 2048 - 2^-12 (the top edge of the code range).
const POSITION_TOP_CODE: float = 2047.999755859375
## Largest float32 below 2048 (2048 - 2^-13): inside [-2048, 2048) but rounds to a code past the top.
const POSITION_TOP_OF_RANGE: float = 2047.9998779296875
## The float32 just below -2048 (ulp 2^-12 there): outside the range by one step.
const POSITION_BELOW_RANGE: float = -2048.000244140625
## Grid axis values: both range edges, +/-2000 m, zero, sub-step and odd fractions.
const POSITION_GRID: Array[float] = [-2048.0, -2000.0, -1234.5678, -0.0001, 0.0, 0.00006103515625, 0.5, 777.7777,
		1999.9999, 2000.0, POSITION_TOP_CODE, POSITION_TOP_OF_RANGE]
const POSITION_SEED: int = 43001
const POSITION_SAMPLES: int = 10000
const POSITION_RANDOM_SPAN: float = 2000.0
## Out-of-range positions and where each axis must land.
const POSITION_CLAMP_CASES: Array[Vector2] = [Vector2(2048.0, POSITION_TOP_CODE), Vector2(2100.0, POSITION_TOP_CODE),
		Vector2(1000000.0, POSITION_TOP_CODE), Vector2(POSITION_BELOW_RANGE, -2048.0), Vector2(-2100.0, -2048.0)]

## Rotation bound: ADR-0006 asserts < 0.28 degrees (analytic worst case ~0.275).
const ROTATION_MAX_DEG: float = 0.28
const ROTATION_SEED: int = 43002
const ROTATION_SAMPLES: int = 10000
## Adversarial set near the (+/-0.5, +/-0.5, +/-0.5, +/-0.5) corners, where the dropped component is ~0.5 and the
## error peaks (ADR-0006 section 3, probe_adr6_codec.txt "adversarial").
const ROTATION_CORNER_SEED: int = 43003
const ROTATION_CORNER_SAMPLES: int = 10000
const ROTATION_CORNER_JITTER: float = 0.02

## f16 bounds: the exact half-ulps behind the ADR's rounded "0.0156" (2^-6) and "0.031" (2^-5). A tie hits them exactly.
const HALF_BOUND_BELOW_64: float = 0.015625
const HALF_BOUND_BELOW_128: float = 0.03125
const HALF_BAND_SPLIT: float = 64.0
const HALF_SWEEP_SPAN: float = 128.0
const HALF_SEED: int = 43004
const HALF_SAMPLES: int = 100000
## Mean of (|decoded| - |input|) over the sweep. Truncation gives about -0.02 here (probe: -0.0208); round-to-nearest
## gives noise of order 1e-5 at 100k samples. 1e-3 sits 20x under the bias and far over the noise.
const HALF_MEAN_TOLERANCE: float = 0.001
const HALF_MAX: float = 65504.0
const HALF_OVERFLOW: float = 70000.0
## 65519 and 1e6: the largest value that still rounds to HALF_MAX, and one far past it.
const HALF_LARGE_CASES: Array[float] = [65519.0, 1000000.0]
## The probe's tie and just-past-tie values around 1.0 (half ulp there is 2^-11): input, then expected decode.
const HALF_TIE_IN: float = 1.00048828125
const HALF_TIE_OUT: float = 1.0
const HALF_PAST_TIE_IN: float = 1.0004892349243164
const HALF_PAST_TIE_OUT: float = 1.0009765625
## A tie whose kept mantissa is odd (1 + 3 x 2^-11): nearest-even rounds it up to 1 + 2^-9 (truncation gives 1 + 2^-10).
const HALF_ODD_TIE_IN: float = 1.00146484375
const HALF_ODD_TIE_OUT: float = 1.001953125

## u16 milliseconds: 0.5 ms bound, saturation at 65.535 s.
const MS_BOUND: float = 0.0005
const MS_SATURATION: float = 65.535
const MS_SEED: int = 43005
const MS_SAMPLES: int = 10000
## snorm8: 0.5 / 127 bound (ADR "0.0039").
const SNORM8_BOUND: float = 0.5 / 127.0
const SNORM8_SEED: int = 43006
const SNORM8_SAMPLES: int = 10000
## Float compare slack for exactly representable decodes.
const EPSILON: float = 0.000001

## A full record fixture: every field away from its default.
const FIX_SLOT: int = 7
const FIX_TICK: int = 3000000000
const FIX_EPOCH: int = 5
const FIX_POSITION: Vector3 = Vector3(12.5, -3.25, 1500.0)
const FIX_VELOCITY: Vector3 = Vector3(20.0, -1.5, 33.0)
const FIX_SPEED: float = -12.0
const FIX_DRIFT_STATE: int = 0xB6
const FIX_BOOST: float = 2.0
const FIX_SPIN: float = 1.25
const FIX_STEER: float = -1.0
const FIX_THROTTLE: float = 1.0
const FIX_SURFACE: int = 200
const FIX_EVENTS: int = 0x5A
const FIX_LAP: int = 3
const FIX_DISTANCE: float = 1234.5
const FIX_AXIS: Vector3 = Vector3(0.0, 1.0, 0.0)
const FIX_ANGLE: float = 0.75

## f16 bit patterns that decode as non-finite, and a non-finite f32 for the distance.
const HALF_POS_INF: int = 0x7C00
const HALF_NEG_INF: int = 0xFC00
const HALF_NAN: int = 0x7E00
## A finite position far outside the range (overflows an int64 if scaled before clamping).
const POSITION_HUGE: float = 1e30
## Raw s8 -128: never written by the encoder, decoded as -1.
const SNORM8_MOST_NEGATIVE: int = -128
## Unit-length tolerance for decoded quaternions.
const UNIT_TOLERANCE: float = 0.000001
## Smallest-three codes of no valid encoding path: all bits set, all bits clear.
const ROT_ALL_ONES: int = 0xFFFFFFFF
const ROT_ALL_ZEROS: int = 0
## The ADR-0006 section 2 bytes of the _record() fixture with an identity basis, hand-derived per field:
## slot 7; tick 3000000000 = 0xB2D05E00; flags grounded|hop|(5 << 5) = 0xA5; x (12.5 + 2048) x 4096 = 0x80C800,
## y (-3.25 + 2048) x 4096 = 0x7FCC00, z (1500 + 2048) x 4096 = 0xDDC000 (u16 low, then u8 high); identity rotation:
## dropped w (3 << 30), x, y, z each roundi(511.5) = 512, giving 0xE0080200; f16 20 = 0x4D00, -1.5 = 0xBE00, 33 = 0x5020,
## -12 = 0xCA00; drift 0xB6; boost 2000 ms = 0x07D0; spin 1250 ms = 0x04E2; steer -127 = 0x81; throttle 127 = 0x7F;
## surface 200 = 0xC8; events 0x5A; lap 3; distance 1234.5 f32 = 0x449A5000. All little-endian.
const GOLDEN_RECORD: Array[int] = [0x07, 0x00, 0x5E, 0xD0, 0xB2, 0xA5, 0x00, 0xC8, 0x80, 0x00, 0xCC, 0x7F, 0x00, 0xC0, 0xDD,
		0x00, 0x02, 0x08, 0xE0, 0x00, 0x4D, 0x00, 0xBE, 0x20, 0x50, 0x00, 0xCA, 0xB6, 0xD0, 0x07, 0xE2, 0x04, 0x81, 0x7F,
		0xC8, 0x5A, 0x03, 0x00, 0x50, 0x9A, 0x44]
## Multi-record packet: per-record slot and position offset, so the three records differ in every field touched.
const MULTI_SLOTS: Array[int] = [1, 2, 3]
const MULTI_SHIFT: Vector3 = Vector3(100.0, -50.0, 25.0)
## Out-of-range ints for the write refusal cases.
const BAD_BYTE: int = 256
const BAD_EPOCH: int = 8
const BAD_TICK: int = 4294967296


func _record() -> NetKartRecord:
	var r: NetKartRecord = NetKartRecord.new()
	r.slot = FIX_SLOT
	r.tick = FIX_TICK
	r.grounded = true
	r.sinking = false
	r.hop_airborne = true
	r.teleport_epoch = FIX_EPOCH
	r.position = FIX_POSITION
	r.basis = Basis(FIX_AXIS, FIX_ANGLE)
	r.velocity = FIX_VELOCITY
	r.speed = FIX_SPEED
	r.drift_state = FIX_DRIFT_STATE
	r.boost = FIX_BOOST
	r.spin = FIX_SPIN
	r.steer = FIX_STEER
	r.throttle = FIX_THROTTLE
	r.surface_id = FIX_SURFACE
	r.events = FIX_EVENTS
	r.lap = FIX_LAP
	r.distance = FIX_DISTANCE
	return r


## A one-record packet of [param rec]. Asserts the writes succeed.
func _packet(rec: NetKartRecord) -> PackedByteArray:
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	assert_int(SnapshotCodec.write_header(buf, 1)).is_equal(HEADER_BYTES)
	assert_int(SnapshotCodec.write_record(buf, HEADER_BYTES, rec)).is_equal(HEADER_BYTES + RECORD_BYTES)
	return buf


## Rotation angle between two unit quaternions, degrees, sign-insensitive: 4 asin(|a - s b| / 2), well conditioned
## at small angles (acos of the dot is not).
static func _angle_deg(a: Quaternion, b: Quaternion) -> float:
	var s: float = 1.0 if (a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w) >= 0.0 else -1.0
	var dx: float = a.x - s * b.x
	var dy: float = a.y - s * b.y
	var dz: float = a.z - s * b.z
	var dw: float = a.w - s * b.w
	return rad_to_deg(4.0 * asin(minf(1.0, sqrt(dx * dx + dy * dy + dz * dz + dw * dw) / 2.0)))


## Uniform random unit quaternion (Shoemake).
static func _random_quaternion(rng: RandomNumberGenerator) -> Quaternion:
	var u1: float = rng.randf()
	var u2: float = rng.randf() * TAU
	var u3: float = rng.randf() * TAU
	var r1: float = sqrt(1.0 - u1)
	var r2: float = sqrt(u1)
	return Quaternion(r1 * sin(u2), r1 * cos(u2), r2 * sin(u3), r2 * cos(u3))


## Worst angle over round trips of [param quats]; also counts decodes with w < 0 into the return's y.
static func _rotation_sweep(quats: Array[Quaternion]) -> Vector2:
	var worst: float = 0.0
	var negative_w: int = 0
	for q: Quaternion in quats:
		var decoded: Quaternion = SnapshotCodec.decode_rotation(SnapshotCodec.encode_rotation(Basis(q)))
		worst = maxf(worst, _angle_deg(q, decoded))
		if decoded.w < 0.0:
			negative_w += 1
	return Vector2(worst, negative_w)


## Round trip of one value through the f16 path.
static func _half_round_trip(scratch: PackedByteArray, v: float) -> float:
	SnapshotCodec.encode_half_rounded(scratch, 0, v)
	return scratch.decode_half(0)


# --- AC 1: sizes and refusal -------------------------------------------------------------------------------------

func test_sizes_record_41_header_2_and_twelve_records_494() -> void:
	assert_int(SnapshotCodec.RECORD_SIZE).is_equal(RECORD_BYTES)
	assert_int(SnapshotCodec.HEADER_SIZE).is_equal(HEADER_BYTES)
	assert_int(SnapshotCodec.VERSION).is_equal(10)
	assert_int(SnapshotCodec.packet_size(12)).is_equal(TWELVE_RECORD_PACKET_BYTES)
	assert_int(SnapshotCodec.OFF_DISTANCE + 4).is_equal(RECORD_BYTES)
	var buf: PackedByteArray = _packet(_record())
	assert_int(buf.size()).is_equal(HEADER_BYTES + RECORD_BYTES)
	assert_int(buf[0]).is_equal(10)
	assert_int(buf[1]).is_equal(1)


func test_read_header_valid_packets_return_their_count() -> void:
	var empty: PackedByteArray = PackedByteArray()
	empty.resize(SnapshotCodec.packet_size(0))
	assert_int(SnapshotCodec.write_header(empty, 0)).is_equal(HEADER_BYTES)
	assert_int(SnapshotCodec.read_header(empty)).is_equal(0)
	var three: PackedByteArray = PackedByteArray()
	three.resize(SnapshotCodec.packet_size(3))
	var at: int = SnapshotCodec.write_header(three, 3)
	for i: int in 3:
		at = SnapshotCodec.write_record(three, at, _record())
	assert_int(at).is_equal(three.size())
	assert_int(SnapshotCodec.read_header(three)).is_equal(3)


func test_read_header_wrong_version_byte_returns_minus_one() -> void:
	var buf: PackedByteArray = _packet(_record())
	for wrong: int in [9, 11, 0, 255]:
		buf[0] = wrong
		assert_int(SnapshotCodec.read_header(buf)).override_failure_message("version byte %d" % wrong).is_equal(-1)


func test_read_header_short_or_inconsistent_buffer_returns_minus_one() -> void:
	assert_int(SnapshotCodec.read_header(PackedByteArray())).is_equal(-1)
	assert_int(SnapshotCodec.read_header(PackedByteArray([10]))).is_equal(-1)
	var buf: PackedByteArray = _packet(_record())
	var short: PackedByteArray = buf.slice(0, buf.size() - 1)
	assert_int(SnapshotCodec.read_header(short)).is_equal(-1)
	var long: PackedByteArray = buf.duplicate()
	long.append(0)
	assert_int(SnapshotCodec.read_header(long)).is_equal(-1)
	var claims_two: PackedByteArray = buf.duplicate()
	claims_two[1] = 2
	assert_int(SnapshotCodec.read_header(claims_two)).is_equal(-1)


func test_read_record_short_buffer_or_bad_offset_returns_false() -> void:
	var buf: PackedByteArray = _packet(_record())
	var out: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES + 1, out)).is_false()
	assert_bool(SnapshotCodec.read_record(buf, -1, out)).is_false()
	assert_bool(SnapshotCodec.read_record(buf.slice(0, buf.size() - 1), HEADER_BYTES, out)).is_false()


func test_read_record_non_finite_f16_or_f32_returns_false_and_leaves_out_untouched() -> void:
	var clean: PackedByteArray = _packet(_record())
	var half_offsets: Array[int] = [SnapshotCodec.OFF_VEL, SnapshotCodec.OFF_VEL + 2, SnapshotCodec.OFF_VEL + 4,
			SnapshotCodec.OFF_SPEED]
	for off: int in half_offsets:
		for pattern: int in [HALF_POS_INF, HALF_NEG_INF, HALF_NAN]:
			var buf: PackedByteArray = clean.duplicate()
			buf.encode_u16(HEADER_BYTES + off, pattern)
			var out: NetKartRecord = NetKartRecord.new()
			assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)) \
					.override_failure_message("f16 at %d = 0x%04X" % [off, pattern]).is_false()
			assert_int(out.tick).is_equal(0)
	for bad: float in [INF, -INF, NAN]:
		var buf: PackedByteArray = clean.duplicate()
		buf.encode_float(HEADER_BYTES + SnapshotCodec.OFF_DISTANCE, bad)
		var out: NetKartRecord = NetKartRecord.new()
		assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)).override_failure_message("distance %f" % bad).is_false()
		assert_int(out.slot).is_equal(0)
	var ok: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(clean, HEADER_BYTES, ok)).is_true()


func test_record_round_trip_keeps_every_field() -> void:
	var rec: NetKartRecord = _record()
	var out: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out)).is_true()
	assert_int(out.slot).is_equal(FIX_SLOT)
	assert_int(out.tick).is_equal(FIX_TICK)
	assert_bool(out.grounded).is_true()
	assert_bool(out.sinking).is_false()
	assert_bool(out.hop_airborne).is_true()
	assert_bool(out.position_clamped).is_false()
	assert_int(out.teleport_epoch).is_equal(FIX_EPOCH)
	assert_vector(out.position).is_equal_approx(FIX_POSITION, Vector3.ONE * POSITION_TOLERANCE)
	assert_float(_angle_deg(out.rotation, rec.basis.get_rotation_quaternion())).is_less(ROTATION_MAX_DEG)
	assert_float(_angle_deg(out.basis.get_rotation_quaternion(), out.rotation)).is_less(EPSILON)
	assert_vector(out.velocity).is_equal_approx(FIX_VELOCITY, Vector3.ONE * HALF_BOUND_BELOW_64)
	assert_float(out.speed).is_equal_approx(FIX_SPEED, HALF_BOUND_BELOW_64)
	assert_int(out.drift_state).is_equal(FIX_DRIFT_STATE)
	assert_float(out.boost).is_equal_approx(FIX_BOOST, EPSILON)
	assert_float(out.spin).is_equal_approx(FIX_SPIN, EPSILON)
	assert_float(out.steer).is_equal_approx(FIX_STEER, EPSILON)
	assert_float(out.throttle).is_equal_approx(FIX_THROTTLE, EPSILON)
	assert_int(out.surface_id).is_equal(FIX_SURFACE)
	assert_int(out.events).is_equal(FIX_EVENTS)
	assert_int(out.lap).is_equal(FIX_LAP)
	assert_float(out.distance).is_equal(FIX_DISTANCE)


func test_record_flags_hold_every_bit_and_the_full_epoch_range() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	for epoch: int in 8:
		var rec: NetKartRecord = _record()
		rec.teleport_epoch = epoch
		rec.grounded = epoch % 2 == 0
		rec.sinking = epoch % 3 == 0
		rec.hop_airborne = epoch % 4 == 0
		var buf: PackedByteArray = _packet(rec)
		assert_int(buf[HEADER_BYTES + SnapshotCodec.OFF_FLAGS] & 0x10).override_failure_message("reserved bit 4").is_equal(0)
		assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)).is_true()
		assert_int(out.teleport_epoch).is_equal(epoch)
		assert_bool(out.grounded).is_equal(rec.grounded)
		assert_bool(out.sinking).is_equal(rec.sinking)
		assert_bool(out.hop_airborne).is_equal(rec.hop_airborne)


func test_record_lap_clamps_and_events_keep_low_byte() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	var rec: NetKartRecord = _record()
	rec.lap = 300
	rec.events = 0x1FF
	assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out)).is_true()
	assert_int(out.lap).is_equal(255)
	assert_int(out.events).is_equal(0xFF)
	rec.lap = -3
	assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out)).is_true()
	assert_int(out.lap).is_equal(0)


func test_write_record_refuses_unencodable_fields_and_writes_nothing() -> void:
	var cases: Array[Callable] = [
		func(r: NetKartRecord) -> void: r.slot = BAD_BYTE,
		func(r: NetKartRecord) -> void: r.slot = -1,
		func(r: NetKartRecord) -> void: r.drift_state = BAD_BYTE,
		func(r: NetKartRecord) -> void: r.surface_id = BAD_BYTE,
		func(r: NetKartRecord) -> void: r.tick = -1,
		func(r: NetKartRecord) -> void: r.tick = BAD_TICK,
		func(r: NetKartRecord) -> void: r.teleport_epoch = BAD_EPOCH,
		func(r: NetKartRecord) -> void: r.position = Vector3(NAN, 0.0, 0.0),
		func(r: NetKartRecord) -> void: r.velocity = Vector3(0.0, INF, 0.0),
		func(r: NetKartRecord) -> void: r.speed = NAN,
		func(r: NetKartRecord) -> void: r.distance = INF,
		func(r: NetKartRecord) -> void: r.boost = NAN,
		func(r: NetKartRecord) -> void: r.steer = NAN,
		func(r: NetKartRecord) -> void: r.basis = Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO),
		func(r: NetKartRecord) -> void: r.surface_id = -1,
		func(r: NetKartRecord) -> void: r.drift_state = -1,
		func(r: NetKartRecord) -> void: r.teleport_epoch = -1,
		func(r: NetKartRecord) -> void: r.spin = NAN,
		func(r: NetKartRecord) -> void: r.throttle = NAN,
		func(r: NetKartRecord) -> void: r.position = Vector3(0.0, 0.0, INF),
		func(r: NetKartRecord) -> void: r.velocity = Vector3(NAN, 0.0, 0.0),
		func(r: NetKartRecord) -> void: r.velocity = Vector3(0.0, 0.0, NAN),
		func(r: NetKartRecord) -> void: r.basis = Basis(Vector3(NAN, 0.0, 0.0), Vector3.UP, Vector3.BACK),
	]
	for i: int in cases.size():
		var rec: NetKartRecord = _record()
		cases[i].call(rec)
		var buf: PackedByteArray = PackedByteArray()
		buf.resize(SnapshotCodec.packet_size(1))
		assert_int(SnapshotCodec.write_record(buf, HEADER_BYTES, rec)).override_failure_message("case %d" % i).is_equal(-1)
		assert_int(buf.count(0)).override_failure_message("case %d wrote bytes" % i).is_equal(buf.size())
	var small: PackedByteArray = PackedByteArray()
	small.resize(RECORD_BYTES - 1)
	assert_int(SnapshotCodec.write_record(small, 0, _record())).is_equal(-1)
	assert_int(SnapshotCodec.write_header(small, 1)).is_equal(-1)
	assert_int(SnapshotCodec.write_header(small, 256)).is_equal(-1)


func test_write_header_count_outside_u8_returns_minus_one_and_writes_nothing() -> void:
	# A buffer big enough for 256 records: only the count range can refuse.
	var big: PackedByteArray = PackedByteArray()
	big.resize(SnapshotCodec.packet_size(256))
	assert_int(SnapshotCodec.write_header(big, 256)).is_equal(-1)
	assert_int(big[0]).is_equal(0)
	assert_int(big[1]).is_equal(0)
	var two: PackedByteArray = PackedByteArray()
	two.resize(HEADER_BYTES)
	assert_int(SnapshotCodec.write_header(two, -1)).is_equal(-1)
	assert_int(two[0]).is_equal(0)
	assert_int(two[1]).is_equal(0)


func test_record_bytes_match_the_adr_layout() -> void:
	var rec: NetKartRecord = _record()
	rec.basis = Basis.IDENTITY
	var buf: PackedByteArray = _packet(rec)
	assert_int(buf.size()).is_equal(HEADER_BYTES + GOLDEN_RECORD.size())
	for i: int in GOLDEN_RECORD.size():
		assert_int(buf[HEADER_BYTES + i]).override_failure_message("byte %d: 0x%02X, ADR layout 0x%02X" % [i, buf[HEADER_BYTES + i],
				GOLDEN_RECORD[i]]).is_equal(GOLDEN_RECORD[i])


func test_multi_record_packet_decodes_each_record_at_its_offset() -> void:
	var recs: Array[NetKartRecord] = []
	for i: int in MULTI_SLOTS.size():
		var r: NetKartRecord = _record()
		r.slot = MULTI_SLOTS[i]
		r.position = FIX_POSITION + MULTI_SHIFT * i
		r.lap = FIX_LAP + i
		r.teleport_epoch = i
		recs.append(r)
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(recs.size()))
	var at: int = SnapshotCodec.write_header(buf, recs.size())
	at = SnapshotCodec.write_record(buf, at, recs[0])
	var first: PackedByteArray = buf.slice(HEADER_BYTES, HEADER_BYTES + RECORD_BYTES)
	at = SnapshotCodec.write_record(buf, at, recs[1])
	assert_bool(buf.slice(HEADER_BYTES, HEADER_BYTES + RECORD_BYTES) == first).override_failure_message("record 0 changed").is_true()
	at = SnapshotCodec.write_record(buf, at, recs[2])
	assert_int(at).is_equal(buf.size())
	assert_int(SnapshotCodec.read_header(buf)).is_equal(recs.size())
	var out: NetKartRecord = NetKartRecord.new()
	for i: int in recs.size():
		assert_bool(SnapshotCodec.read_record(buf, SnapshotCodec.HEADER_SIZE + i * SnapshotCodec.RECORD_SIZE, out)).is_true()
		assert_int(out.slot).is_equal(MULTI_SLOTS[i])
		assert_int(out.lap).is_equal(FIX_LAP + i)
		assert_int(out.teleport_epoch).is_equal(i)
		assert_vector(out.position).is_equal_approx(recs[i].position, Vector3.ONE * POSITION_TOLERANCE)
		assert_int(out.tick).is_equal(FIX_TICK)


func test_position_clamped_input_on_an_in_range_position_writes_flag_zero() -> void:
	var rec: NetKartRecord = _record()
	rec.position_clamped = true
	var buf: PackedByteArray = _packet(rec)
	assert_int(buf[HEADER_BYTES + SnapshotCodec.OFF_FLAGS] & SnapshotCodec.FLAG_POSITION_CLAMPED).is_equal(0)
	var out: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)).is_true()
	assert_bool(out.position_clamped).is_false()


func test_snorm8_raw_minus_128_decodes_as_minus_one() -> void:
	var buf: PackedByteArray = _packet(_record())
	buf.encode_s8(HEADER_BYTES + SnapshotCodec.OFF_STEER, SNORM8_MOST_NEGATIVE)
	buf.encode_s8(HEADER_BYTES + SnapshotCodec.OFF_THROTTLE, SNORM8_MOST_NEGATIVE)
	var out: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)).is_true()
	assert_float(out.steer).is_equal(-1.0)
	assert_float(out.throttle).is_equal(-1.0)


# --- AC 2: position -----------------------------------------------------------------------------------------------

func test_position_grid_with_both_edges_and_2000_round_trips_within_0_123_mm() -> void:
	var rec: NetKartRecord = _record()
	var out: NetKartRecord = NetKartRecord.new()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	var worst: float = 0.0
	for x: float in POSITION_GRID:
		for y: float in POSITION_GRID:
			for z: float in POSITION_GRID:
				rec.position = Vector3(x, y, z)
				assert_int(SnapshotCodec.write_record(buf, HEADER_BYTES, rec)).is_equal(buf.size())
				assert_bool(SnapshotCodec.read_record(buf, HEADER_BYTES, out)).is_true()
				var d: Vector3 = (out.position - rec.position).abs()
				worst = maxf(worst, maxf(d.x, maxf(d.y, d.z)))
				assert_bool(out.position_clamped).override_failure_message("flagged %s" % rec.position).is_false()
	assert_float(worst).is_less_equal(POSITION_TOLERANCE)


func test_position_seeded_random_round_trips_within_0_123_mm() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = POSITION_SEED
	var rec: NetKartRecord = _record()
	var out: NetKartRecord = NetKartRecord.new()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	var worst: float = 0.0
	for i: int in POSITION_SAMPLES:
		rec.position = Vector3(rng.randf_range(-POSITION_RANDOM_SPAN, POSITION_RANDOM_SPAN),
				rng.randf_range(-POSITION_RANDOM_SPAN, POSITION_RANDOM_SPAN), rng.randf_range(-POSITION_RANDOM_SPAN, POSITION_RANDOM_SPAN))
		SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
		SnapshotCodec.read_record(buf, HEADER_BYTES, out)
		var d: Vector3 = (out.position - rec.position).abs()
		worst = maxf(worst, maxf(d.x, maxf(d.y, d.z)))
	assert_float(worst).is_less_equal(POSITION_TOLERANCE)


func test_position_range_edges_decode_exactly() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	var rec: NetKartRecord = _record()
	rec.position = Vector3(-2048.0, POSITION_TOP_CODE, 0.0)
	assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out)).is_true()
	assert_float(out.position.x).is_equal(-2048.0)
	assert_float(out.position.y).is_equal(POSITION_TOP_CODE)
	assert_float(POSITION_TOP_CODE).is_equal(SnapshotCodec.POS_RANGE - POSITION_STEP)
	assert_bool(out.position_clamped).is_false()


func test_position_out_of_range_clamps_and_sets_position_clamped() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	for c: Vector2 in POSITION_CLAMP_CASES:
		for axis: int in 3:
			var rec: NetKartRecord = _record()
			var p: Vector3 = Vector3.ZERO
			p[axis] = c.x
			rec.position = p
			assert_bool(SnapshotCodec.position_in_range(p)).is_false()
			assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out)).is_true()
			assert_bool(out.position_clamped).override_failure_message("%s not flagged" % p).is_true()
			assert_float(out.position[axis]).override_failure_message("%s axis %d" % [p, axis]).is_equal(c.y)
	# A huge finite value on each axis lands on the range edge, never wraps.
	for sgn: float in [1.0, -1.0]:
		for axis: int in 3:
			var huge: NetKartRecord = _record()
			var hp: Vector3 = Vector3.ZERO
			hp[axis] = sgn * POSITION_HUGE
			huge.position = hp
			assert_bool(SnapshotCodec.read_record(_packet(huge), HEADER_BYTES, out)).is_true()
			assert_bool(out.position_clamped).is_true()
			assert_float(out.position[axis]).override_failure_message("%s axis %d" % [hp, axis]) \
					.is_equal(POSITION_TOP_CODE if sgn > 0.0 else -2048.0)
	# The float32 just below +2048 is inside the range: its code is clamped to the top, unflagged, within the bound.
	var top: NetKartRecord = _record()
	top.position = Vector3(POSITION_TOP_OF_RANGE, 0.0, 0.0)
	assert_bool(SnapshotCodec.read_record(_packet(top), HEADER_BYTES, out)).is_true()
	assert_bool(out.position_clamped).is_false()
	assert_float(absf(out.position.x - POSITION_TOP_OF_RANGE)).is_less_equal(POSITION_TOLERANCE)


# --- AC 3: rotation -----------------------------------------------------------------------------------------------

func test_rotation_ten_thousand_seeded_quaternions_within_0_28_deg_with_w_non_negative() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = ROTATION_SEED
	var quats: Array[Quaternion] = []
	for i: int in ROTATION_SAMPLES:
		quats.append(_random_quaternion(rng))
	var result: Vector2 = _rotation_sweep(quats)
	print("snapshot_codec measured worst rotation error, 10000 seeded uniform: %.4f deg" % result.x)
	assert_float(result.x).is_less(ROTATION_MAX_DEG)
	assert_float(result.y).is_equal(0.0)


func test_rotation_adversarial_corners_within_0_28_deg_with_w_non_negative() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = ROTATION_CORNER_SEED
	var quats: Array[Quaternion] = []
	for i: int in ROTATION_CORNER_SAMPLES:
		var q: Quaternion = Quaternion(
				(0.5 if rng.randf() < 0.5 else -0.5) + rng.randf_range(-ROTATION_CORNER_JITTER, ROTATION_CORNER_JITTER),
				(0.5 if rng.randf() < 0.5 else -0.5) + rng.randf_range(-ROTATION_CORNER_JITTER, ROTATION_CORNER_JITTER),
				(0.5 if rng.randf() < 0.5 else -0.5) + rng.randf_range(-ROTATION_CORNER_JITTER, ROTATION_CORNER_JITTER),
				(0.5 if rng.randf() < 0.5 else -0.5) + rng.randf_range(-ROTATION_CORNER_JITTER, ROTATION_CORNER_JITTER))
		quats.append(q.normalized())
	var result: Vector2 = _rotation_sweep(quats)
	print("snapshot_codec measured worst rotation error, 10000 seeded corners: %.4f deg" % result.x)
	assert_float(result.x).is_less(ROTATION_MAX_DEG)
	assert_float(result.y).is_equal(0.0)


func test_rotation_named_cases_including_w_zero_and_negative_w_input() -> void:
	var half_turns: Array[Quaternion] = [Quaternion.IDENTITY, Quaternion(1.0, 0.0, 0.0, 0.0), Quaternion(0.0, 1.0, 0.0, 0.0),
			Quaternion(0.0, 0.0, 1.0, 0.0), Quaternion(0.0, 0.0, 0.0, -1.0), Quaternion(0.5, -0.5, 0.5, -0.5),
			Quaternion(Vector3.UP, PI * 0.5), Quaternion(Vector3.RIGHT, -PI * 0.75)]
	var result: Vector2 = _rotation_sweep(half_turns)
	assert_float(result.x).is_less(ROTATION_MAX_DEG)
	assert_float(result.y).is_equal(0.0)


func test_rotation_hostile_codes_decode_to_finite_unit_quaternions_with_w_non_negative() -> void:
	for bits: int in [ROT_ALL_ONES, ROT_ALL_ZEROS]:
		var q: Quaternion = SnapshotCodec.decode_rotation(bits)
		assert_bool(q.is_finite()).override_failure_message("0x%08X" % bits).is_true()
		assert_float(q.length()).override_failure_message("0x%08X" % bits).is_equal_approx(1.0, UNIT_TOLERANCE)
		assert_float(q.w).override_failure_message("0x%08X" % bits).is_greater_equal(0.0)


func test_rotation_scaled_basis_encodes_its_rotation() -> void:
	var q: Quaternion = Quaternion(Vector3(1.0, 2.0, 3.0).normalized(), 1.1)
	var scaled: Basis = Basis(q).scaled_local(Vector3(2.0, 0.5, 3.0))   # axes keep their directions, lengths change
	var decoded: Quaternion = SnapshotCodec.decode_rotation(SnapshotCodec.encode_rotation(scaled))
	assert_float(_angle_deg(q, decoded)).is_less(ROTATION_MAX_DEG)
	assert_float(decoded.w).is_greater_equal(0.0)


# --- AC 4: scalars ------------------------------------------------------------------------------------------------

func test_half_seeded_sweep_within_bounds_and_mean_signed_error_near_zero() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = HALF_SEED
	# Inputs go through a float32 store first, so the bound is the f16 rounding alone (no double to float32 step).
	var inputs: PackedFloat32Array = PackedFloat32Array()
	inputs.resize(HALF_SAMPLES)
	for i: int in HALF_SAMPLES:
		inputs[i] = rng.randf_range(-HALF_SWEEP_SPAN, HALF_SWEEP_SPAN)
	var scratch: PackedByteArray = PackedByteArray()
	scratch.resize(2)
	var worst_low: float = 0.0
	var worst_high: float = 0.0
	var bias_sum: float = 0.0
	for v: float in inputs:
		var out: float = _half_round_trip(scratch, v)
		var err: float = absf(out - v)
		if absf(v) < HALF_BAND_SPLIT:
			worst_low = maxf(worst_low, err)
		else:
			worst_high = maxf(worst_high, err)
		bias_sum += absf(out) - absf(v)
	assert_float(worst_low).is_less_equal(HALF_BOUND_BELOW_64)
	assert_float(worst_high).is_less_equal(HALF_BOUND_BELOW_128)
	assert_float(absf(bias_sum / HALF_SAMPLES)).is_less_equal(HALF_MEAN_TOLERANCE)


func test_half_rounds_to_nearest_even_not_toward_zero() -> void:
	var scratch: PackedByteArray = PackedByteArray()
	scratch.resize(2)
	assert_float(_half_round_trip(scratch, HALF_TIE_IN)).is_equal(HALF_TIE_OUT)
	assert_float(_half_round_trip(scratch, HALF_PAST_TIE_IN)).is_equal(HALF_PAST_TIE_OUT)
	assert_float(_half_round_trip(scratch, -HALF_PAST_TIE_IN)).is_equal(-HALF_PAST_TIE_OUT)
	assert_float(_half_round_trip(scratch, HALF_ODD_TIE_IN)).is_equal(HALF_ODD_TIE_OUT)
	assert_float(_half_round_trip(scratch, -HALF_ODD_TIE_IN)).is_equal(-HALF_ODD_TIE_OUT)


func test_half_70000_encodes_as_65504_not_inf() -> void:
	var scratch: PackedByteArray = PackedByteArray()
	scratch.resize(2)
	for sgn: float in [1.0, -1.0]:
		var out: float = _half_round_trip(scratch, sgn * HALF_OVERFLOW)
		assert_bool(is_finite(out)).is_true()
		assert_float(out).is_equal(sgn * HALF_MAX)
		for v: float in HALF_LARGE_CASES:
			assert_float(_half_round_trip(scratch, sgn * v)).is_equal(sgn * HALF_MAX)
	# Through a whole record: the receiver keeps it (finite), so the kart is not dropped.
	var rec: NetKartRecord = _record()
	rec.velocity = Vector3(HALF_OVERFLOW, -HALF_OVERFLOW, 0.0)
	rec.speed = -HALF_OVERFLOW
	var out_rec: NetKartRecord = NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(_packet(rec), HEADER_BYTES, out_rec)).is_true()
	assert_float(out_rec.velocity.x).is_equal(HALF_MAX)
	assert_float(out_rec.velocity.y).is_equal(-HALF_MAX)
	assert_float(out_rec.speed).is_equal(-HALF_MAX)


func test_u16_milliseconds_bounds_hold() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	var rec: NetKartRecord = _record()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = MS_SEED
	var worst: float = 0.0
	for i: int in MS_SAMPLES:
		rec.boost = rng.randf_range(0.0, MS_SATURATION)
		rec.spin = rng.randf_range(0.0, FIX_BOOST)
		SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
		SnapshotCodec.read_record(buf, HEADER_BYTES, out)
		worst = maxf(worst, maxf(absf(out.boost - rec.boost), absf(out.spin - rec.spin)))
	assert_float(worst).is_less_equal(MS_BOUND + EPSILON * EPSILON)
	# Inputs and expected decodes as double-precision floats (a Vector2 would round them to float32).
	var edge_in: Array[float] = [0.0, -1.0, MS_SATURATION, 100.0, FIX_BOOST, FIX_SPIN]
	var edge_out: Array[float] = [0.0, 0.0, MS_SATURATION, MS_SATURATION, FIX_BOOST, FIX_SPIN]
	for i: int in edge_in.size():
		rec.boost = edge_in[i]
		rec.spin = edge_in[i]
		SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
		SnapshotCodec.read_record(buf, HEADER_BYTES, out)
		assert_float(out.boost).override_failure_message("boost %f" % edge_in[i]).is_equal_approx(edge_out[i], EPSILON)
		assert_float(out.spin).override_failure_message("spin %f" % edge_in[i]).is_equal_approx(edge_out[i], EPSILON)
	rec.boost = MS_SATURATION
	SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
	assert_int(buf.decode_u16(HEADER_BYTES + SnapshotCodec.OFF_BOOST)).is_equal(65535)


func test_snorm8_bounds_hold() -> void:
	var out: NetKartRecord = NetKartRecord.new()
	var rec: NetKartRecord = _record()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SNORM8_SEED
	var worst: float = 0.0
	for i: int in SNORM8_SAMPLES:
		rec.steer = rng.randf_range(-1.0, 1.0)
		rec.throttle = rng.randf_range(-1.0, 1.0)
		SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
		SnapshotCodec.read_record(buf, HEADER_BYTES, out)
		worst = maxf(worst, maxf(absf(out.steer - rec.steer), absf(out.throttle - rec.throttle)))
	assert_float(worst).is_less_equal(SNORM8_BOUND + EPSILON * EPSILON)
	var edges: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(-1.0, -1.0), Vector2(0.0, 0.0), Vector2(2.0, 1.0), Vector2(-2.0, -1.0)]
	for e: Vector2 in edges:
		rec.steer = e.x
		rec.throttle = e.x
		SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
		SnapshotCodec.read_record(buf, HEADER_BYTES, out)
		assert_float(out.steer).override_failure_message("steer %f" % e.x).is_equal(e.y)
		assert_float(out.throttle).override_failure_message("throttle %f" % e.x).is_equal(e.y)
	rec.steer = -1.0
	SnapshotCodec.write_record(buf, HEADER_BYTES, rec)
	assert_int(buf.decode_s8(HEADER_BYTES + SnapshotCodec.OFF_STEER)).is_equal(-127)
