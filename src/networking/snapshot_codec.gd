class_name SnapshotCodec
extends RefCounted
## Snapshot wire codec, protocol VERSION 10 (ADR-0006 sections 1 to 3; core-rebuild story 043). The only code that
## serialises a kart snapshot (ADR-0006 Implementation Guidelines, "Serialisation boundary"). VERSION 9 (`KartWire`,
## src/legacy/net/) is a different game and is never read here.
##
## Packet: `[VERSION u8][count u8][count x RECORD_SIZE-byte records]`, little-endian. Record (byte offset, field):
## 0 slot u8, 1 tick u32, 5 flags u8 (bit 0 grounded, 1 sinking, 2 hop_airborne, 3 position_clamped, 4 frozen,
## 5-7 teleport epoch), 6 position 3 x u24, 15 rotation u32 smallest-three, 19 velocity 3 x f16, 25 speed f16,
## 27 drift_state u8, 28 boost u16 ms, 30 spin u16 ms, 32 steer s8, 33 throttle s8, 34 surface_id u8, 35 events u8,
## 36 lap u8, 37 distance f32.
##
## Allocation: no call allocates. The caller preallocates every buffer and every [NetKartRecord].
## Threads: single-thread only. The f16 pre-round goes through one static 4-byte scratch array, so call the codec from
## one thread (the main thread, where networking runs).
## Logging: the codec never logs. A refused write (-1), a refused header (-1) or a refused record (false) is the caller's
## to log, rate-limited per kind (ADR-0006 "Metrics and logging"). So is the out-of-range position anomaly:
## [method position_in_range] tells the sender before it writes.
##
## Sender:
## [codeblock]
## var buf: PackedByteArray = PackedByteArray()
## buf.resize(SnapshotCodec.packet_size(count))          # at setup, or when count changes
## var at: int = SnapshotCodec.write_header(buf, count)
## for rec: NetKartRecord in records:
##     at = SnapshotCodec.write_record(buf, at, rec)     # -1: the record could not be encoded, drop the packet
## [/codeblock]
## Receiver:
## [codeblock]
## var count: int = SnapshotCodec.read_header(packet)    # -1: wrong version or length, drop and log
## for i: int in count:
##     if SnapshotCodec.read_record(packet, SnapshotCodec.HEADER_SIZE + i * SnapshotCodec.RECORD_SIZE, rec):
##         buffer_record(rec)
## [/codeblock]

## Protocol version (ADR-0006 section 1). Every packet starts with `VERSION & 0xFF`. Bump on any layout or meaning change.
const VERSION: int = 10
## Bytes before the first record: version and count.
const HEADER_SIZE: int = 2
## Bytes per kart record (ADR-0006 section 2).
const RECORD_SIZE: int = 41
## Metres; the wire covers [-POS_RANGE, +POS_RANGE) per axis.
const POS_RANGE: float = 2048.0
## Position steps per metre (one step = 0.244 mm).
const POS_SCALE: float = 4096.0
## Largest finite f16; f16 fields are clamped to +/- this before the pre-round.
const HALF_MAX: float = 65504.0

## Byte offset of `slot` (u8) in a record. Wire format, not tuning; so are all OFF_* constants.
const OFF_SLOT: int = 0
## Byte offset of `tick` (u32).
const OFF_TICK: int = 1
## Byte offset of the flags byte (u8, FLAG_* bits and the epoch).
const OFF_FLAGS: int = 5
## Byte offset of the position (3 x u24: x, y, z).
const OFF_POS: int = 6
## Byte offset of the rotation (u32 smallest-three).
const OFF_ROT: int = 15
## Byte offset of the velocity (3 x f16: x, y, z).
const OFF_VEL: int = 19
## Byte offset of `speed` (f16).
const OFF_SPEED: int = 25
## Byte offset of `drift_state` (u8).
const OFF_DRIFT_STATE: int = 27
## Byte offset of `boost` (u16 milliseconds).
const OFF_BOOST: int = 28
## Byte offset of `spin` (u16 milliseconds).
const OFF_SPIN: int = 30
## Byte offset of `steer` (s8 snorm).
const OFF_STEER: int = 32
## Byte offset of `throttle` (s8 snorm).
const OFF_THROTTLE: int = 33
## Byte offset of `surface_id` (u8).
const OFF_SURFACE: int = 34
## Byte offset of `events` (u8).
const OFF_EVENTS: int = 35
## Byte offset of `lap` (u8).
const OFF_LAP: int = 36
## Byte offset of `distance` (f32).
const OFF_DISTANCE: int = 37

## Flags bit 0: grounded.
const FLAG_GROUNDED: int = 1
## Flags bit 1: sinking.
const FLAG_SINKING: int = 2
## Flags bit 2: hop_airborne.
const FLAG_HOP_AIRBORNE: int = 4
## Flags bit 3: position_clamped (set by the encoder).
const FLAG_POSITION_CLAMPED: int = 8
## Flags bit 4: frozen (the owner's BodyState.mode == FROZEN; ADR-0006 v2.2, core-rebuild story 048).
const FLAG_FROZEN: int = 16
## Teleport epoch position: flags bits 5-7 (ADR-0006 section 5).
const EPOCH_SHIFT: int = 5
## Teleport epoch mask after the shift: a counter mod 8.
const EPOCH_MASK: int = 7

## Largest u8 (slot, drift_state, surface_id, events, lap, header count).
const U8_MAX: int = 255
## Largest u16 (boost, spin in milliseconds).
const U16_MAX: int = 65535
## Largest u32 (tick).
const U32_MAX: int = 4294967295
## Largest u24 position code (2^24 - 1).
const POS_Q_MAX: int = 16777215
## snorm8 scale: [-1, 1] maps to [-127, 127].
const SNORM8_MAX: int = 127
## boost and spin go on the wire as milliseconds (unit conversion).
const MS_PER_SECOND: float = 1000.0

## Smallest-three rotation: bits 30-31 hold the dropped index.
const ROT_INDEX_SHIFT: int = 30
## Width of each of the three kept components: the first at bits 20-29, the second at 10-19, the third at 0-9.
const ROT_FIELD_BITS: int = 10
## Largest 10-bit field value; [-1/sqrt(2), +1/sqrt(2)] maps to [0, ROT_FIELD_MAX].
const ROT_FIELD_MAX: int = 1023
## 1/sqrt(2): the largest magnitude a non-dropped component of a unit quaternion can have (geometry, not tuning).
const ROT_COMPONENT_MAX: float = 0.7071067811865476

## |determinant| below which a basis counts as having no rotation (a zero or collapsed basis); `encode_rotation` refuses
## it instead of letting `Basis.get_quaternion` fail. A float guard, not tuning: a kart basis has determinant ~1.
const ROT_MIN_DETERMINANT: float = 0.000001

## f16 pre-round bias (ADR-0006 section 2): float32 bits + 0x0FFF + bit 13, so `encode_half`'s truncation of the 13
## dropped mantissa bits becomes round-to-nearest-even.
const HALF_ROUND_BIAS: int = 0x0FFF
## Mantissa bits float32 has and f16 drops (23 - 10).
const HALF_DROPPED_BITS: int = 13
## Keeps the pre-rounded bits inside 32 bits.
const U32_MASK: int = 0xFFFFFFFF

## Scratch for the float32 bit reinterpretation of the f16 pre-round. Allocated once at load; why the codec is
## single-thread only.
static var _scratch: PackedByteArray = PackedByteArray([0, 0, 0, 0])


## Bytes of a packet holding [param count] records.
## [codeblock]
## buf.resize(SnapshotCodec.packet_size(12))   # 494
## [/codeblock]
static func packet_size(count: int) -> int:
	return HEADER_SIZE + count * RECORD_SIZE


## Writes the packet header for [param count] records; returns the offset of the first record ([constant HEADER_SIZE]),
## or -1 when count is outside 0-255 or [param buf] is shorter than [method packet_size] of count.
## [codeblock]
## var at: int = SnapshotCodec.write_header(buf, 4)   # 2
## [/codeblock]
static func write_header(buf: PackedByteArray, count: int) -> int:
	if count < 0 or count > U8_MAX or buf.size() < packet_size(count):
		return -1
	buf.encode_u8(0, VERSION & U8_MAX)
	buf.encode_u8(1, count)
	return HEADER_SIZE


## Writes one record of [param rec] at [param offset]; returns the next offset ([param offset] + [constant RECORD_SIZE]).
## [param buf] is preallocated by the caller. Returns -1, writing nothing, when the record does not fit, when slot,
## drift_state or surface_id is outside 0-255, tick outside 0 to 2^32 - 1 or teleport_epoch outside 0-7, when a float
## field (position, velocity, speed, boost, spin, steer, throttle, distance) is not finite, or when the basis has no
## rotation. A position outside [-POS_RANGE, +POS_RANGE) is clamped and flagged (`position_clamped`), never wrapped;
## lap is clamped to 0-255 and events keeps its low 8 bits. [member NetKartRecord.position_clamped] and
## [member NetKartRecord.rotation] of [param rec] are not read.
## [codeblock]
## at = SnapshotCodec.write_record(buf, at, rec)
## [/codeblock]
static func write_record(buf: PackedByteArray, offset: int, rec: NetKartRecord) -> int:
	if offset < 0 or offset + RECORD_SIZE > buf.size():
		return -1
	if not (_fields_encodable(rec) and _floats_finite(rec)):
		return -1
	var rot_bits: int = encode_rotation(rec.basis)
	if rot_bits < 0:
		return -1
	buf.encode_u8(offset + OFF_SLOT, rec.slot)
	buf.encode_u32(offset + OFF_TICK, rec.tick)
	buf.encode_u8(offset + OFF_FLAGS, _flags_of(rec))
	_write_pose(buf, offset, rec, rot_bits)
	_write_scalars(buf, offset, rec)
	return offset + RECORD_SIZE


## Returns the record count of [param buf], or -1 when it is shorter than the header, its first byte is not
## `VERSION & 0xFF`, or its length is not exactly [method packet_size] of the count. A 2-byte packet with count 0 is
## valid and returns 0.
## [codeblock]
## var count: int = SnapshotCodec.read_header(packet)
## if count < 0:
##     metrics.anomaly(&"bad_snapshot_header")
## [/codeblock]
static func read_header(buf: PackedByteArray) -> int:
	if buf.size() < HEADER_SIZE:
		return -1
	if buf.decode_u8(0) != (VERSION & U8_MAX):
		return -1
	var count: int = buf.decode_u8(1)
	if buf.size() != packet_size(count):
		return -1
	return count


## Decodes the record at [param offset] into [param out] (preallocated). Returns false, leaving [param out] untouched,
## when the record does not fit in [param buf] or a velocity, speed or distance field is not finite (ADR-0006 section 5
## hard drop). The decoded rotation is canonical w >= 0, and [member NetKartRecord.basis] is built from it.
## [codeblock]
## if not SnapshotCodec.read_record(packet, SnapshotCodec.HEADER_SIZE, rec):
##     metrics.anomaly(&"non_finite_record")
## [/codeblock]
static func read_record(buf: PackedByteArray, offset: int, out: NetKartRecord) -> bool:
	if offset < 0 or offset + RECORD_SIZE > buf.size():
		return false
	var velocity: Vector3 = Vector3(buf.decode_half(offset + OFF_VEL), buf.decode_half(offset + OFF_VEL + 2),
			buf.decode_half(offset + OFF_VEL + 4))
	var speed: float = buf.decode_half(offset + OFF_SPEED)
	var distance: float = buf.decode_float(offset + OFF_DISTANCE)
	if not (velocity.is_finite() and is_finite(speed) and is_finite(distance)):
		return false

	var flags: int = buf.decode_u8(offset + OFF_FLAGS)
	out.slot = buf.decode_u8(offset + OFF_SLOT)
	out.tick = buf.decode_u32(offset + OFF_TICK)
	out.grounded = (flags & FLAG_GROUNDED) != 0
	out.sinking = (flags & FLAG_SINKING) != 0
	out.hop_airborne = (flags & FLAG_HOP_AIRBORNE) != 0
	out.position_clamped = (flags & FLAG_POSITION_CLAMPED) != 0
	out.frozen = (flags & FLAG_FROZEN) != 0
	out.teleport_epoch = (flags >> EPOCH_SHIFT) & EPOCH_MASK
	out.position = Vector3(_position_value(_decode_u24(buf, offset + OFF_POS)),
			_position_value(_decode_u24(buf, offset + OFF_POS + 3)),
			_position_value(_decode_u24(buf, offset + OFF_POS + 6)))
	out.rotation = decode_rotation(buf.decode_u32(offset + OFF_ROT))
	out.basis = Basis(out.rotation)
	out.velocity = velocity
	out.speed = speed
	out.drift_state = buf.decode_u8(offset + OFF_DRIFT_STATE)
	out.boost = buf.decode_u16(offset + OFF_BOOST) / MS_PER_SECOND
	out.spin = buf.decode_u16(offset + OFF_SPIN) / MS_PER_SECOND
	out.steer = _snorm8_value(buf.decode_s8(offset + OFF_STEER))
	out.throttle = _snorm8_value(buf.decode_s8(offset + OFF_THROTTLE))
	out.surface_id = buf.decode_u8(offset + OFF_SURFACE)
	out.events = buf.decode_u8(offset + OFF_EVENTS)
	out.lap = buf.decode_u8(offset + OFF_LAP)
	out.distance = distance
	return true


## Writes [param v] as an f16 at [param offset]: clamp to +/-[constant HALF_MAX], pre-round the float32 bits to
## nearest-even on the 13 dropped mantissa bits, then `encode_half` (which truncates). A bare `encode_half` is forbidden
## (ADR-0006 Implementation Guidelines). The caller passes a finite value ([method write_record] refuses non-finite
## fields before calling it); the result for NaN or infinity is not specified. Subnormals flush to 0.
## [codeblock]
## SnapshotCodec.encode_half_rounded(buf, 0, 70000.0)   # decodes as 65504.0
## [/codeblock]
static func encode_half_rounded(buf: PackedByteArray, offset: int, v: float) -> void:
	_scratch.encode_float(0, clampf(v, -HALF_MAX, HALF_MAX))
	var bits: int = _scratch.decode_u32(0)
	bits = (bits + HALF_ROUND_BIAS + ((bits >> HALF_DROPPED_BITS) & 1)) & U32_MASK
	_scratch.encode_u32(0, bits)
	buf.encode_half(offset, _scratch.decode_float(0))


## Smallest-three code of the rotation of [param b] (orthonormalised first, by `Basis.get_rotation_quaternion`), with
## the canonical sign w >= 0 applied, then the whole quaternion negated when the dropped component is negative.
## Returns -1 when the basis has no rotation: non-finite, or |determinant| < [constant ROT_MIN_DETERMINANT].
## [codeblock]
## var bits: int = SnapshotCodec.encode_rotation(kart_basis)
## [/codeblock]
static func encode_rotation(b: Basis) -> int:
	if not b.is_finite() or absf(b.determinant()) < ROT_MIN_DETERMINANT:
		return -1
	var q: Quaternion = b.get_rotation_quaternion()
	var len_sq: float = q.length_squared()
	if not is_finite(len_sq) or len_sq <= 0.0:
		return -1
	q = q / sqrt(len_sq)
	if q.w < 0.0:
		q = -q
	var dropped: int = 0
	var largest: float = absf(q.x)
	if absf(q.y) > largest:
		dropped = 1
		largest = absf(q.y)
	if absf(q.z) > largest:
		dropped = 2
		largest = absf(q.z)
	if absf(q.w) > largest:
		dropped = 3
	if _component(q, dropped) < 0.0:
		q = -q
	var bits: int = dropped << ROT_INDEX_SHIFT
	var shift: int = ROT_FIELD_BITS * 2
	for i: int in 4:
		if i == dropped:
			continue
		bits |= _rotation_field(_component(q, i)) << shift
		shift -= ROT_FIELD_BITS
	return bits


## Quaternion of a smallest-three code: the dropped component is `sqrt(max(0, 1 - a^2 - b^2 - c^2))`, then the result
## is normalised and re-canonicalised to w >= 0 (ADR-0001 section 8).
## [codeblock]
## var q: Quaternion = SnapshotCodec.decode_rotation(bits)   # q.w >= 0
## [/codeblock]
static func decode_rotation(bits: int) -> Quaternion:
	var dropped: int = (bits >> ROT_INDEX_SHIFT) & 3
	var a: float = _rotation_value((bits >> (ROT_FIELD_BITS * 2)) & ROT_FIELD_MAX)
	var b: float = _rotation_value((bits >> ROT_FIELD_BITS) & ROT_FIELD_MAX)
	var c: float = _rotation_value(bits & ROT_FIELD_MAX)
	var d: float = sqrt(maxf(0.0, 1.0 - a * a - b * b - c * c))
	var q: Quaternion
	match dropped:
		0:
			q = Quaternion(d, a, b, c)
		1:
			q = Quaternion(a, d, b, c)
		2:
			q = Quaternion(a, b, d, c)
		_:
			q = Quaternion(a, b, c, d)
	q = q.normalized()
	if q.w < 0.0:
		q = -q
	return q


## True when every integer field of [param rec] fits its wire width (slot, drift_state, surface_id 0-255; tick 0 to
## 2^32 - 1; teleport_epoch 0-7). lap and events are clamped and masked instead, so they are not checked.
static func _fields_encodable(rec: NetKartRecord) -> bool:
	return rec.slot >= 0 and rec.slot <= U8_MAX and rec.drift_state >= 0 and rec.drift_state <= U8_MAX \
			and rec.surface_id >= 0 and rec.surface_id <= U8_MAX and rec.tick >= 0 and rec.tick <= U32_MAX \
			and rec.teleport_epoch >= 0 and rec.teleport_epoch <= EPOCH_MASK


## True when every float field of [param rec] is finite (the basis is checked by [method encode_rotation]).
static func _floats_finite(rec: NetKartRecord) -> bool:
	return rec.position.is_finite() and rec.velocity.is_finite() and is_finite(rec.speed) and is_finite(rec.distance) \
			and is_finite(rec.boost) and is_finite(rec.spin) and is_finite(rec.steer) and is_finite(rec.throttle)


## The flags byte of [param rec]: FLAG_* bits, the clamp flag from the position range, the epoch in bits 5-7.
static func _flags_of(rec: NetKartRecord) -> int:
	var flags: int = rec.teleport_epoch << EPOCH_SHIFT
	if rec.grounded:
		flags |= FLAG_GROUNDED
	if rec.sinking:
		flags |= FLAG_SINKING
	if rec.hop_airborne:
		flags |= FLAG_HOP_AIRBORNE
	if not position_in_range(rec.position):
		flags |= FLAG_POSITION_CLAMPED
	if rec.frozen:
		flags |= FLAG_FROZEN
	return flags


## Writes position, rotation, velocity and speed of [param rec] into the record at [param offset].
static func _write_pose(buf: PackedByteArray, offset: int, rec: NetKartRecord, rot_bits: int) -> void:
	_encode_u24(buf, offset + OFF_POS, _position_code(rec.position.x))
	_encode_u24(buf, offset + OFF_POS + 3, _position_code(rec.position.y))
	_encode_u24(buf, offset + OFF_POS + 6, _position_code(rec.position.z))
	buf.encode_u32(offset + OFF_ROT, rot_bits)
	encode_half_rounded(buf, offset + OFF_VEL, rec.velocity.x)
	encode_half_rounded(buf, offset + OFF_VEL + 2, rec.velocity.y)
	encode_half_rounded(buf, offset + OFF_VEL + 4, rec.velocity.z)
	encode_half_rounded(buf, offset + OFF_SPEED, rec.speed)


## Writes drift_state through distance of [param rec] into the record at [param offset].
static func _write_scalars(buf: PackedByteArray, offset: int, rec: NetKartRecord) -> void:
	buf.encode_u8(offset + OFF_DRIFT_STATE, rec.drift_state)
	buf.encode_u16(offset + OFF_BOOST, _ms_code(rec.boost))
	buf.encode_u16(offset + OFF_SPIN, _ms_code(rec.spin))
	buf.encode_s8(offset + OFF_STEER, _snorm8_code(rec.steer))
	buf.encode_s8(offset + OFF_THROTTLE, _snorm8_code(rec.throttle))
	buf.encode_u8(offset + OFF_SURFACE, rec.surface_id)
	buf.encode_u8(offset + OFF_EVENTS, rec.events & U8_MAX)
	buf.encode_u8(offset + OFF_LAP, clampi(rec.lap, 0, U8_MAX))
	buf.encode_float(offset + OFF_DISTANCE, rec.distance)


## True when every axis of [param p] is inside the wire range [-POS_RANGE, +POS_RANGE). A sender logs a rate-limited
## anomaly when this is false; [method write_record] then clamps and flags the record.
## [codeblock]
## if not SnapshotCodec.position_in_range(rec.position):
##     metrics.anomaly(&"position_clamped")
## [/codeblock]
static func position_in_range(p: Vector3) -> bool:
	return p.x >= -POS_RANGE and p.x < POS_RANGE and p.y >= -POS_RANGE and p.y < POS_RANGE \
			and p.z >= -POS_RANGE and p.z < POS_RANGE


## u24 position code of one finite axis: round((p + 2048) x 4096), clamped to 0 to 2^24 - 1. The clamp is done on the
## float, before roundi, so a huge finite value (1e30) lands on a range edge instead of overflowing the int.
static func _position_code(p: float) -> int:
	return roundi(clampf((p + POS_RANGE) * POS_SCALE, 0.0, float(POS_Q_MAX)))


## Metres of a u24 position code: q / 4096 - 2048.
static func _position_value(q: int) -> float:
	return q / POS_SCALE - POS_RANGE


## u24 as encode_u16 of the low 16 bits and encode_u8 of the high 8 (ADR-0006 section 2).
static func _encode_u24(buf: PackedByteArray, offset: int, q: int) -> void:
	buf.encode_u16(offset, q & U16_MAX)
	buf.encode_u8(offset + 2, q >> 16)


static func _decode_u24(buf: PackedByteArray, offset: int) -> int:
	return buf.decode_u16(offset) | (buf.decode_u8(offset + 2) << 16)


## u16 milliseconds of a finite seconds value, rounded, clamped to 0-65535.
static func _ms_code(seconds: float) -> int:
	return roundi(clampf(seconds * MS_PER_SECOND, 0.0, float(U16_MAX)))


## snorm8 of a finite value: round(clamp(v, -1, 1) x 127).
static func _snorm8_code(v: float) -> int:
	return roundi(clampf(v, -1.0, 1.0) * SNORM8_MAX)


## Value of an snorm8 byte: code / 127, with -128 (never written by this encoder) read as -1.0.
static func _snorm8_value(code: int) -> float:
	return maxf(-1.0, code / float(SNORM8_MAX))


## 10-bit field of a component in [-1/sqrt(2), +1/sqrt(2)], mapped to [0, 1023], rounded and clamped.
static func _rotation_field(c: float) -> int:
	return clampi(roundi((c + ROT_COMPONENT_MAX) / (2.0 * ROT_COMPONENT_MAX) * ROT_FIELD_MAX), 0, ROT_FIELD_MAX)


## Component [param i] of [param q] in index order x, y, z, w (Quaternion has no int index in GDScript).
static func _component(q: Quaternion, i: int) -> float:
	match i:
		0:
			return q.x
		1:
			return q.y
		2:
			return q.z
		_:
			return q.w


## Component value of a 10-bit field: the inverse of [method _rotation_field].
static func _rotation_value(field: int) -> float:
	return float(field) / ROT_FIELD_MAX * (2.0 * ROT_COMPONENT_MAX) - ROT_COMPONENT_MAX
