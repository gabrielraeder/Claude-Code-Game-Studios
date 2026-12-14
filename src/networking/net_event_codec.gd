class_name NetEventCodec
extends RefCounted
## Reliable gameplay event codec, protocol VERSION 10 (ADR-0006 section 4; core-rebuild story 044). Events travel on
## channel 2 `reliable` as `rpc_event(bytes)`; this codec writes and reads `bytes`: `[kind u8][payload]`, little-endian.
## There is no version byte: the handshake refuses any peer whose [constant SnapshotCodec.VERSION] differs, and adding
## a kind bumps that VERSION. Kinds 5 to 7 are the Items kinds (story 053, ADR-0006 section 4 follow-up: the frozen
## `rpc_item_spawn`, `rpc_box_take` and `rpc_box_taken` move into this envelope). Story 053 adds them without the VERSION
## bump the ADR asks for: no code sends them yet, and the bump is the coordinator's call (see the story's Files notes).
##
## Layouts (byte offset, field); every event has exactly its kind's size:
## [codeblock]
## 1 BUMP        15 B  0 kind, 1 to_slot u8, 2 from_slot u8, 3 tick u32, 7 impulse 3 x f16, 13 strength f16
## 2 ITEM_HIT    12 B  0 kind, 1 seq u32, 5 victim u8, 6 blocked u8 (0/1), 7 tick u32, 11 item_kind u8
## 3 HAZARD_HIT  11 B  0 kind, 1 slot u8, 2 collider_id u32, 6 outcome u8, 7 tick u32
## 4 FINISH      10 B  0 kind, 1 slot u8, 2 finish_time f64 (race seconds)
## 5 ITEM_USE    30 B  0 kind, 1 seq u32, 5 owner u8, 6 item_kind u8, 7 tick u32, 11 target u8 (NO_TARGET 255),
##                     12 position 3 x f32, 24 direction 3 x f16
## 6 BOX_TAKE     9 B  0 kind, 1 slot u8, 2 box u16, 4 wants_item u8 (0/1), 5 tick u32
## 7 BOX_TAKEN    9 B  0 kind, 1 box u16, 3 slot u8, 4 item_kind u8 (ITEM_NONE 255), 5 tick u32
## [/codeblock]
## ITEM_USE: the firer's PC to the host to all (frozen `rpc_item_spawn`); seq is unique in the race and is the seq a later
## ITEM_HIT names; item_kind is the index in `ItemSet.items`; position and direction are in the world frame of the
## loaded (possibly mirrored) track. BOX_TAKE: a client asks the host for box `box` (frozen `rpc_box_take`). BOX_TAKEN:
## the host's grant to all (frozen `rpc_box_taken`), item_kind ITEM_NONE when the taker held an item and got nothing.
## Ownership: the host checks [method owner_slot] against [method RaceConfig.owner_of] for the sending peer; it is
## from_slot for BUMP, victim for ITEM_HIT, slot for HAZARD_HIT, FINISH and BOX_TAKE, and owner for ITEM_USE. BOX_TAKEN
## is the host's own grant: its owner_slot is [constant OWNER_HOST] (negative), so the receiver check below drops one
## that a client sends. The BUMP `from_slot == to_slot` drop and
## the tick-skew drop are the host's (story 048), not the codec's.
##
## Slots: every slot field (to_slot, from_slot, victim, slot, owner) must be 0 to RaceLayout.MAX_SLOTS - 1 on encode and on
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

## Event kinds (ADR-0006 section 4; 5 to 7 story 053). 0 and 8-255 are not kinds.
enum Kind { BUMP = 1, ITEM_HIT = 2, HAZARD_HIT = 3, FINISH = 4, ITEM_USE = 5, BOX_TAKE = 6, BOX_TAKEN = 7 }

## Event sizes in bytes, kind byte included (ADR-0006 section 4 table).
const BUMP_SIZE: int = 15
const ITEM_HIT_SIZE: int = 12
const HAZARD_HIT_SIZE: int = 11
const FINISH_SIZE: int = 10
const ITEM_USE_SIZE: int = 30
const BOX_TAKE_SIZE: int = 9
const BOX_TAKEN_SIZE: int = 9

## [method owner_slot] of a BOX_TAKEN: only the host sends one, so no client slot owns it. Negative, so
## [method RaceConfig.owner_of] gives -1 for it and the host's ownership check drops it.
const OWNER_HOST: int = -2
## ITEM_USE target byte for an item with no target (every item but a homing one).
const NO_TARGET: int = 255
## BOX_TAKEN item_kind byte for "no item" (the taker held one; the box breaks and gives nothing).
const ITEM_NONE: int = 255
## Largest box index the u16 box field holds.
const BOX_MAX: int = 65535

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
const OFF_USE_SEQ: int = 1
const OFF_USE_OWNER: int = 5
const OFF_USE_KIND: int = 6
const OFF_USE_TICK: int = 7
const OFF_USE_TARGET: int = 11
const OFF_USE_POSITION: int = 12
const OFF_USE_DIRECTION: int = 24
const OFF_TAKE_SLOT: int = 1
const OFF_TAKE_BOX: int = 2
const OFF_TAKE_WANTS: int = 4
const OFF_TAKE_TICK: int = 5
const OFF_TAKEN_BOX: int = 1
const OFF_TAKEN_SLOT: int = 3
const OFF_TAKEN_KIND: int = 4
const OFF_TAKEN_TICK: int = 5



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
		Kind.ITEM_USE:
			return ITEM_USE_SIZE
		Kind.BOX_TAKE:
			return BOX_TAKE_SIZE
		Kind.BOX_TAKEN:
			return BOX_TAKEN_SIZE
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


## Writes an ITEM_USE into [param buf], which must be exactly [constant ITEM_USE_SIZE] bytes. [param target] is a slot
## or [constant NO_TARGET]. Position is f32 per axis (rounded to f32); direction is clamped to +/-65504 and pre-rounded
## to f16 per axis. Returns false, writing nothing, on a wrong buffer size, seq or tick outside 0 to 2^32 - 1, owner
## outside 0 to MAX_SLOTS - 1, target neither a slot nor NO_TARGET, item_kind outside 0-254 (255 is ITEM_NONE), or a
## non-finite position or direction.
## [codeblock]
## NetEventCodec.encode_item_use(use_buf, seq, my_slot, item_index, tick, NetEventCodec.NO_TARGET, pos, dir)
## [/codeblock]
static func encode_item_use(buf: PackedByteArray, seq: int, owner: int, item_kind: int, tick: int, target: int,
		position: Vector3, direction: Vector3) -> bool:
	if buf.size() != ITEM_USE_SIZE or not _is_u32(seq) or not _is_slot(owner) or not _is_u32(tick):
		return false
	if not _is_item(item_kind) or not (_is_slot(target) or target == NO_TARGET):
		return false
	if not position.is_finite() or not direction.is_finite():
		return false
	buf.encode_u8(OFF_KIND, Kind.ITEM_USE)
	buf.encode_u32(OFF_USE_SEQ, seq)
	buf.encode_u8(OFF_USE_OWNER, owner)
	buf.encode_u8(OFF_USE_KIND, item_kind)
	buf.encode_u32(OFF_USE_TICK, tick)
	buf.encode_u8(OFF_USE_TARGET, target)
	buf.encode_float(OFF_USE_POSITION, position.x)
	buf.encode_float(OFF_USE_POSITION + 4, position.y)
	buf.encode_float(OFF_USE_POSITION + 8, position.z)
	SnapshotCodec.encode_half_rounded(buf, OFF_USE_DIRECTION, direction.x)
	SnapshotCodec.encode_half_rounded(buf, OFF_USE_DIRECTION + 2, direction.y)
	SnapshotCodec.encode_half_rounded(buf, OFF_USE_DIRECTION + 4, direction.z)
	return true


## Writes a BOX_TAKE into [param buf], which must be exactly [constant BOX_TAKE_SIZE] bytes. Returns false, writing
## nothing, on a wrong buffer size, slot outside 0 to MAX_SLOTS - 1, box outside 0 to [constant BOX_MAX] or tick
## outside 0 to 2^32 - 1.
## [codeblock]
## NetEventCodec.encode_box_take(take_buf, my_slot, box, held_item < 0, tick)
## [/codeblock]
static func encode_box_take(buf: PackedByteArray, slot: int, box: int, wants_item: bool, tick: int) -> bool:
	if buf.size() != BOX_TAKE_SIZE or not _is_slot(slot) or not _is_box(box) or not _is_u32(tick):
		return false
	buf.encode_u8(OFF_KIND, Kind.BOX_TAKE)
	buf.encode_u8(OFF_TAKE_SLOT, slot)
	buf.encode_u16(OFF_TAKE_BOX, box)
	buf.encode_u8(OFF_TAKE_WANTS, 1 if wants_item else 0)
	buf.encode_u32(OFF_TAKE_TICK, tick)
	return true


## Writes a BOX_TAKEN into [param buf], which must be exactly [constant BOX_TAKEN_SIZE] bytes. [param item_kind] is an
## `ItemSet.items` index or [constant ITEM_NONE]. Returns false, writing nothing, on a wrong buffer size, box outside 0
## to [constant BOX_MAX], slot outside 0 to MAX_SLOTS - 1, item_kind outside 0-255 or tick outside 0 to 2^32 - 1.
## [codeblock]
## NetEventCodec.encode_box_taken(taken_buf, box, taker_slot, rolled_item, tick)
## [/codeblock]
static func encode_box_taken(buf: PackedByteArray, box: int, slot: int, item_kind: int, tick: int) -> bool:
	if buf.size() != BOX_TAKEN_SIZE or not _is_box(box) or not _is_slot(slot) or not _is_u8(item_kind):
		return false
	if not _is_u32(tick):
		return false
	buf.encode_u8(OFF_KIND, Kind.BOX_TAKEN)
	buf.encode_u16(OFF_TAKEN_BOX, box)
	buf.encode_u8(OFF_TAKEN_SLOT, slot)
	buf.encode_u8(OFF_TAKEN_KIND, item_kind)
	buf.encode_u32(OFF_TAKEN_TICK, tick)
	return true


## The [enum Kind] of [param bytes], or -1 when it is empty, its kind byte is not a known kind (0, or 8-255), or its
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
## HAZARD_HIT, FINISH and BOX_TAKE, owner for ITEM_USE (story 053); [constant OWNER_HOST] for BOX_TAKEN, which only the
## host sends. -1 when [method kind_of] is -1 (empty, unknown kind or wrong length).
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
		Kind.ITEM_USE:
			return bytes.decode_u8(OFF_USE_OWNER)
		Kind.BOX_TAKE:
			return bytes.decode_u8(OFF_TAKE_SLOT)
		Kind.BOX_TAKEN:
			return OWNER_HOST
		_:
			return -1


## Decodes [param bytes] into [param out] (preallocated): [member NetEvent.kind] and that kind's fields; the other
## kinds' fields keep their values. Returns false, leaving [param out] untouched, when [method kind_of] is -1, a slot
## field is RaceLayout.MAX_SLOTS or more, an ITEM_HIT `blocked` or BOX_TAKE `wants_item` byte is not 0 or 1, an
## ITEM_USE target is neither a slot nor NO_TARGET or its item_kind is ITEM_NONE, or a BUMP or ITEM_USE f16, ITEM_USE
## f32 or FINISH f64 is not finite (ADR-0006 section 5 hard drop).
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
		Kind.ITEM_USE:
			return _decode_item_use(bytes, out)
		Kind.BOX_TAKE:
			return _decode_box_take(bytes, out)
		Kind.BOX_TAKEN:
			return _decode_box_taken(bytes, out)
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


static func _decode_item_use(bytes: PackedByteArray, out: NetEvent) -> bool:
	var owner: int = bytes.decode_u8(OFF_USE_OWNER)
	var item_kind: int = bytes.decode_u8(OFF_USE_KIND)
	var target: int = bytes.decode_u8(OFF_USE_TARGET)
	var position: Vector3 = Vector3(bytes.decode_float(OFF_USE_POSITION), bytes.decode_float(OFF_USE_POSITION + 4),
			bytes.decode_float(OFF_USE_POSITION + 8))
	var direction: Vector3 = Vector3(bytes.decode_half(OFF_USE_DIRECTION), bytes.decode_half(OFF_USE_DIRECTION + 2),
			bytes.decode_half(OFF_USE_DIRECTION + 4))
	if not _is_slot(owner) or not _is_item(item_kind) or not (_is_slot(target) or target == NO_TARGET):
		return false
	if not position.is_finite() or not direction.is_finite():
		return false
	out.kind = Kind.ITEM_USE
	out.seq = bytes.decode_u32(OFF_USE_SEQ)
	out.owner = owner
	out.item_kind = item_kind
	out.tick = bytes.decode_u32(OFF_USE_TICK)
	out.target = target
	out.position = position
	out.direction = direction
	return true


static func _decode_box_take(bytes: PackedByteArray, out: NetEvent) -> bool:
	var slot: int = bytes.decode_u8(OFF_TAKE_SLOT)
	var wants: int = bytes.decode_u8(OFF_TAKE_WANTS)
	if not _is_slot(slot) or wants > 1:
		return false
	out.kind = Kind.BOX_TAKE
	out.slot = slot
	out.box = bytes.decode_u16(OFF_TAKE_BOX)
	out.wants_item = wants == 1
	out.tick = bytes.decode_u32(OFF_TAKE_TICK)
	return true


static func _decode_box_taken(bytes: PackedByteArray, out: NetEvent) -> bool:
	var slot: int = bytes.decode_u8(OFF_TAKEN_SLOT)
	if not _is_slot(slot):
		return false
	out.kind = Kind.BOX_TAKEN
	out.box = bytes.decode_u16(OFF_TAKEN_BOX)
	out.slot = slot
	out.item_kind = bytes.decode_u8(OFF_TAKEN_KIND)
	out.tick = bytes.decode_u32(OFF_TAKEN_TICK)
	return true


## An item index an ITEM_USE may carry: 0 to 254 (255 is ITEM_NONE).
static func _is_item(v: int) -> bool:
	return v >= 0 and v < ITEM_NONE


## A box index the u16 field holds.
static func _is_box(v: int) -> bool:
	return v >= 0 and v <= BOX_MAX


## A race slot index: 0 to RaceLayout.MAX_SLOTS - 1.
static func _is_slot(v: int) -> bool:
	return v >= 0 and v < RaceLayout.MAX_SLOTS


static func _is_u8(v: int) -> bool:
	return v >= 0 and v <= SnapshotCodec.U8_MAX


static func _is_u32(v: int) -> bool:
	return v >= 0 and v <= SnapshotCodec.U32_MAX
