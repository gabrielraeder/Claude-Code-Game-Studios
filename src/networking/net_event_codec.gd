class_name NetEventCodec
extends RefCounted
## Reliable gameplay event codec, protocol VERSION 10 (ADR-0006 section 4; core-rebuild story 044). Events travel on
## channel 2 `reliable` as `rpc_event(bytes)`; this codec writes and reads `bytes`: `[kind u8][payload]`, little-endian.
## There is no version byte: the handshake refuses any peer whose [constant SnapshotCodec.VERSION] differs, and adding
## a kind bumps that VERSION. Kinds 5 and up are reserved for the Items story (story 053) and are unknown here.
##
## Layouts (byte offset, field); every event has exactly its kind's size:
## [codeblock]
## 1 BUMP        15 B  0 kind, 1 to_slot u8, 2 from_slot u8, 3 tick u32, 7 impulse 3 x f16, 13 strength f16
## 2 ITEM_HIT    12 B  0 kind, 1 seq u32, 5 victim u8, 6 blocked u8 (0/1), 7 tick u32, 11 item_kind u8
## 3 HAZARD_HIT  11 B  0 kind, 1 slot u8, 2 collider_id u32, 6 outcome u8, 7 tick u32
## 4 FINISH      10 B  0 kind, 1 slot u8, 2 finish_time f64 (race seconds)
## [/codeblock]
## Ownership: the host checks [method owner_slot] against [method RaceConfig.owner_of] for the sending peer; it is
## from_slot for BUMP, victim for ITEM_HIT and slot for HAZARD_HIT and FINISH. The BUMP `from_slot == to_slot` drop and
## the tick-skew drop are the host's (story 048), not the codec's.
##
## Slots: every slot field (to_slot, from_slot, victim, slot) must be 0 to RaceLayout.MAX_SLOTS - 1 on encode and on
## decode; the wire byte could hold 255, but no race has that slot.
##
## Allocation: no call allocates. The caller preallocates one buffer per kind, sized with [method size_of].
## Aliasing: an encoder writes into the caller's buffer, and packed arrays are passed by reference. Sending it at once
## through `rpc` is safe (the call serialises it); a caller that queues or stores the bytes must `duplicate()` them
## first, or the next encode overwrites the queued event.
## A false return must not be ignored: the event was not written. Log it and decide; for a FINISH, dropping it loses
## the kart's result for every other PC.
## Threads: single-thread only (the f16 pre-round shares [SnapshotCodec]'s static scratch).
## Logging: the codec never logs. A refused encode (false), an unknown or malformed event (-1) or a refused decode
## (false) is the caller's to log, rate-limited per kind (ADR-0006 "Metrics and logging").
##
## Sender:
## [codeblock]
## var bump_buf: PackedByteArray = PackedByteArray()
## bump_buf.resize(NetEventCodec.size_of(NetEventCodec.Kind.BUMP))     # once, at setup
## if NetEventCodec.encode_bump(bump_buf, to_slot, from_slot, pose_tick, impulse, strength):
##     link.send_event(bump_buf, 1)
## [/codeblock]
## Host receiver:
## [codeblock]
## var owner: int = NetEventCodec.owner_slot(bytes)         # -1: unknown kind or malformed, drop and log
## if owner < 0 or cfg.owner_of(owner) != sender_peer:
##     metrics.anomaly(&"event_ownership")
## [/codeblock]

## Event kinds (ADR-0006 section 4). 0 and 5-255 are not kinds; 5 and up are reserved for story 053.
enum Kind { BUMP = 1, ITEM_HIT = 2, HAZARD_HIT = 3, FINISH = 4 }

## Event sizes in bytes, kind byte included (ADR-0006 section 4 table).
const BUMP_SIZE: int = 15
const ITEM_HIT_SIZE: int = 12
const HAZARD_HIT_SIZE: int = 11
const FINISH_SIZE: int = 10

## Field byte offsets (wire format, not tuning).
const OFF_KIND: int = 0
const OFF_BUMP_TO_SLOT: int = 1
const OFF_BUMP_FROM_SLOT: int = 2
const OFF_BUMP_TICK: int = 3
const OFF_BUMP_IMPULSE: int = 7
const OFF_BUMP_STRENGTH: int = 13
const OFF_ITEM_SEQ: int = 1
const OFF_ITEM_VICTIM: int = 5
const OFF_ITEM_BLOCKED: int = 6
const OFF_ITEM_TICK: int = 7
const OFF_ITEM_KIND: int = 11
const OFF_HAZARD_SLOT: int = 1
const OFF_HAZARD_COLLIDER: int = 2
const OFF_HAZARD_OUTCOME: int = 6
const OFF_HAZARD_TICK: int = 7
const OFF_FINISH_SLOT: int = 1
const OFF_FINISH_TIME: int = 2



## Bytes of an event of [param kind], or -1 when [param kind] is not a known [enum Kind].
## [codeblock]
## buf.resize(NetEventCodec.size_of(NetEventCodec.Kind.FINISH))   # 10
## [/codeblock]
static func size_of(kind: int) -> int:
	match kind:
		Kind.BUMP:
			return BUMP_SIZE
		Kind.ITEM_HIT:
			return ITEM_HIT_SIZE
		Kind.HAZARD_HIT:
			return HAZARD_HIT_SIZE
		Kind.FINISH:
			return FINISH_SIZE
		_:
			return -1


## Writes a BUMP into [param buf], which must be exactly [constant BUMP_SIZE] bytes. [param tick] is the pose tick on
## the victim's timeline (ADR-0006 section 4). Impulse and strength are clamped to +/-65504 and pre-rounded to f16.
## Returns false, writing nothing, on a wrong buffer size, a slot outside 0 to MAX_SLOTS - 1, a tick outside 0 to
## 2^32 - 1, or a non-finite impulse or strength.
## [codeblock]
## NetEventCodec.encode_bump(bump_buf, victim_slot, my_slot, sampled.tick, impulse, strength)
## [/codeblock]
static func encode_bump(buf: PackedByteArray, to_slot: int, from_slot: int, tick: int, impulse: Vector3,
		strength: float) -> bool:
	if buf.size() != BUMP_SIZE or not _is_slot(to_slot) or not _is_slot(from_slot) or not _is_u32(tick):
		return false
	if not impulse.is_finite() or not is_finite(strength):
		return false
	buf.encode_u8(OFF_KIND, Kind.BUMP)
	buf.encode_u8(OFF_BUMP_TO_SLOT, to_slot)
	buf.encode_u8(OFF_BUMP_FROM_SLOT, from_slot)
	buf.encode_u32(OFF_BUMP_TICK, tick)
	SnapshotCodec.encode_half_rounded(buf, OFF_BUMP_IMPULSE, impulse.x)
	SnapshotCodec.encode_half_rounded(buf, OFF_BUMP_IMPULSE + 2, impulse.y)
	SnapshotCodec.encode_half_rounded(buf, OFF_BUMP_IMPULSE + 4, impulse.z)
	SnapshotCodec.encode_half_rounded(buf, OFF_BUMP_STRENGTH, strength)
	return true


## Writes an ITEM_HIT into [param buf], which must be exactly [constant ITEM_HIT_SIZE] bytes. Returns false, writing
## nothing, on a wrong buffer size, seq or tick outside 0 to 2^32 - 1, victim outside 0 to MAX_SLOTS - 1, or item_kind
## outside 0-255.
## [codeblock]
## NetEventCodec.encode_item_hit(item_buf, hit_seq, my_slot, false, tick, item_kind)
## [/codeblock]
static func encode_item_hit(buf: PackedByteArray, seq: int, victim: int, blocked: bool, tick: int,
		item_kind: int) -> bool:
	if buf.size() != ITEM_HIT_SIZE or not _is_u32(seq) or not _is_slot(victim) or not _is_u32(tick):
		return false
	if not _is_u8(item_kind):
		return false
	buf.encode_u8(OFF_KIND, Kind.ITEM_HIT)
	buf.encode_u32(OFF_ITEM_SEQ, seq)
	buf.encode_u8(OFF_ITEM_VICTIM, victim)
	buf.encode_u8(OFF_ITEM_BLOCKED, 1 if blocked else 0)
	buf.encode_u32(OFF_ITEM_TICK, tick)
	buf.encode_u8(OFF_ITEM_KIND, item_kind)
	return true


## Writes a HAZARD_HIT into [param buf], which must be exactly [constant HAZARD_HIT_SIZE] bytes. Returns false,
## writing nothing, on a wrong buffer size, slot outside 0 to MAX_SLOTS - 1, outcome outside 0-255, or collider_id or
## tick outside 0 to 2^32 - 1.
## [codeblock]
## NetEventCodec.encode_hazard_hit(hazard_buf, my_slot, collider_id, outcome, tick)
## [/codeblock]
static func encode_hazard_hit(buf: PackedByteArray, slot: int, collider_id: int, outcome: int, tick: int) -> bool:
	if buf.size() != HAZARD_HIT_SIZE or not _is_slot(slot) or not _is_u32(collider_id) or not _is_u8(outcome):
		return false
	if not _is_u32(tick):
		return false
	buf.encode_u8(OFF_KIND, Kind.HAZARD_HIT)
	buf.encode_u8(OFF_HAZARD_SLOT, slot)
	buf.encode_u32(OFF_HAZARD_COLLIDER, collider_id)
	buf.encode_u8(OFF_HAZARD_OUTCOME, outcome)
	buf.encode_u32(OFF_HAZARD_TICK, tick)
	return true


## Writes a FINISH into [param buf], which must be exactly [constant FINISH_SIZE] bytes; finish_time is f64, exact.
## Returns false, writing nothing, on a wrong buffer size, a slot outside 0 to MAX_SLOTS - 1 or a non-finite
## finish_time.
## [codeblock]
## NetEventCodec.encode_finish(finish_buf, my_slot, race_seconds)
## [/codeblock]
static func encode_finish(buf: PackedByteArray, slot: int, finish_time: float) -> bool:
	if buf.size() != FINISH_SIZE or not _is_slot(slot) or not is_finite(finish_time):
		return false
	buf.encode_u8(OFF_KIND, Kind.FINISH)
	buf.encode_u8(OFF_FINISH_SLOT, slot)
	buf.encode_double(OFF_FINISH_TIME, finish_time)
	return true


## The [enum Kind] of [param bytes], or -1 when it is empty, its kind byte is not a known kind (0, or 5-255), or its
## length is not exactly [method size_of] that kind. A non-negative result means the layout is well formed; the
## finite-value check is [method decode]'s.
## [codeblock]
## match NetEventCodec.kind_of(bytes):
##     NetEventCodec.Kind.BUMP: ...
##     -1: metrics.anomaly(&"unknown_event")
## [/codeblock]
static func kind_of(bytes: PackedByteArray) -> int:
	if bytes.is_empty():
		return -1
	var kind: int = bytes.decode_u8(OFF_KIND)
	var size: int = size_of(kind)
	if size < 0 or bytes.size() != size:
		return -1
	return kind


## The slot whose owner the host checks (ADR-0006 section 4): from_slot for BUMP, victim for ITEM_HIT, slot for
## HAZARD_HIT and FINISH. -1 when [method kind_of] is -1 (empty, unknown kind or wrong length).
## [codeblock]
## if cfg.owner_of(NetEventCodec.owner_slot(bytes)) != sender_peer:
##     metrics.anomaly(&"event_ownership")    # owner_of(-1) is -1, never a peer id
## [/codeblock]
static func owner_slot(bytes: PackedByteArray) -> int:
	match kind_of(bytes):
		Kind.BUMP:
			return bytes.decode_u8(OFF_BUMP_FROM_SLOT)
		Kind.ITEM_HIT:
			return bytes.decode_u8(OFF_ITEM_VICTIM)
		Kind.HAZARD_HIT:
			return bytes.decode_u8(OFF_HAZARD_SLOT)
		Kind.FINISH:
			return bytes.decode_u8(OFF_FINISH_SLOT)
		_:
			return -1


## Decodes [param bytes] into [param out] (preallocated): [member NetEvent.kind] and that kind's fields; the other
## kinds' fields keep their values. Returns false, leaving [param out] untouched, when [method kind_of] is -1, a slot
## field is RaceLayout.MAX_SLOTS or more, an ITEM_HIT `blocked` byte is not 0 or 1, or a BUMP f16 or FINISH f64 is not
## finite (ADR-0006 section 5 hard drop).
## [codeblock]
## if not NetEventCodec.decode(bytes, ev):
##     metrics.anomaly(&"bad_event")
## [/codeblock]
static func decode(bytes: PackedByteArray, out: NetEvent) -> bool:
	match kind_of(bytes):
		Kind.BUMP:
			return _decode_bump(bytes, out)
		Kind.ITEM_HIT:
			return _decode_item_hit(bytes, out)
		Kind.HAZARD_HIT:
			return _decode_hazard_hit(bytes, out)
		Kind.FINISH:
			return _decode_finish(bytes, out)
		_:
			return false


static func _decode_bump(bytes: PackedByteArray, out: NetEvent) -> bool:
	var to_slot: int = bytes.decode_u8(OFF_BUMP_TO_SLOT)
	var from_slot: int = bytes.decode_u8(OFF_BUMP_FROM_SLOT)
	var impulse: Vector3 = Vector3(bytes.decode_half(OFF_BUMP_IMPULSE), bytes.decode_half(OFF_BUMP_IMPULSE + 2),
			bytes.decode_half(OFF_BUMP_IMPULSE + 4))
	var strength: float = bytes.decode_half(OFF_BUMP_STRENGTH)
	if not _is_slot(to_slot) or not _is_slot(from_slot) or not impulse.is_finite() or not is_finite(strength):
		return false
	out.kind = Kind.BUMP
	out.to_slot = to_slot
	out.from_slot = from_slot
	out.tick = bytes.decode_u32(OFF_BUMP_TICK)
	out.impulse = impulse
	out.strength = strength
	return true


static func _decode_item_hit(bytes: PackedByteArray, out: NetEvent) -> bool:
	var victim: int = bytes.decode_u8(OFF_ITEM_VICTIM)
	var blocked: int = bytes.decode_u8(OFF_ITEM_BLOCKED)
	if not _is_slot(victim) or blocked > 1:
		return false
	out.kind = Kind.ITEM_HIT
	out.seq = bytes.decode_u32(OFF_ITEM_SEQ)
	out.victim = victim
	out.blocked = blocked == 1
	out.tick = bytes.decode_u32(OFF_ITEM_TICK)
	out.item_kind = bytes.decode_u8(OFF_ITEM_KIND)
	return true


static func _decode_hazard_hit(bytes: PackedByteArray, out: NetEvent) -> bool:
	var slot: int = bytes.decode_u8(OFF_HAZARD_SLOT)
	if not _is_slot(slot):
		return false
	out.kind = Kind.HAZARD_HIT
	out.slot = slot
	out.collider_id = bytes.decode_u32(OFF_HAZARD_COLLIDER)
	out.outcome = bytes.decode_u8(OFF_HAZARD_OUTCOME)
	out.tick = bytes.decode_u32(OFF_HAZARD_TICK)
	return true


static func _decode_finish(bytes: PackedByteArray, out: NetEvent) -> bool:
	var slot: int = bytes.decode_u8(OFF_FINISH_SLOT)
	var finish_time: float = bytes.decode_double(OFF_FINISH_TIME)
	if not _is_slot(slot) or not is_finite(finish_time):
		return false
	out.kind = Kind.FINISH
	out.slot = slot
	out.finish_time = finish_time
	return true


## A race slot index: 0 to RaceLayout.MAX_SLOTS - 1.
static func _is_slot(v: int) -> bool:
	return v >= 0 and v < RaceLayout.MAX_SLOTS


static func _is_u8(v: int) -> bool:
	return v >= 0 and v <= SnapshotCodec.U8_MAX


static func _is_u32(v: int) -> bool:
	return v >= 0 and v <= SnapshotCodec.U32_MAX
