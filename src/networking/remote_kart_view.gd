class_name RemoteKartView
extends RefCounted
## One remote kart's receive buffer: buffer, interpolate, extrapolate, snap, report (ADR-0006 section 8; core-rebuild
## story 046). One view per remote slot; [RemoteKartSet] holds them and feeds the simulation.
##
## Buffer. A preallocated ring of `buffer_size` [NetKartRecord] copies, oldest to newest by tick. [method push] refuses a
## record whose tick is not newer than the newest buffered (a duplicate or a reorder, ADR-0006 section 5). When the ring is
## full the oldest record is overwritten.
##
## Teleport epoch. A pushed record is teleported when it is the first one buffered since construction or [method clear],
## or when its 3-bit epoch differs from the previous buffered record's. A dropped flagged record therefore still shows as an
## epoch change on the next record. Nothing else (no flag bit, no distance heuristic) marks a teleport. The epoch is 3 bits
## (ADR-0006 section 5), so it aliases: a run of exactly 8 teleports between two buffered records (or any multiple of 8)
## looks like no change and is not reported. [member last_push_teleported] tells the caller (NetMetrics, story 047) what
## the last accepted push decided, so it never repeats this logic.
##
## Orientation. [member NetKartRecord.rotation] is the source of truth: [method push] reads it, never
## [member NetKartRecord.basis], and refuses a record whose rotation is not finite or not unit length
## ([method Quaternion.is_normalized]). The decoder ([method SnapshotCodec.read_record]) fills rotation, normalised.
## Samples rebuild out.basis from the sampled rotation.
##
## Sampling at time t (already minus view_delay; record time = tick x tick_dt):
## - no record: EMPTY, `out` untouched except `slot` and `events` (0); the kart is not drawn. A STALE view with no
##   records also returns EMPTY (EMPTY wins over STALE);
## - before the oldest record: the oldest is held (HELD);
## - between a and b (a.t <= t < b.t): position, velocity, speed, steer, throttle and distance are lerped, the orientation
##   slerped, every other field taken from a (INTERPOLATED). If b is teleported, a is held until b.t (HELD), never lerped
##   across the jump; at b.t the sample is b;
## - at the newest record's time: the newest (INTERPOLATED);
## - past the newest: position moves along the newest velocity for `min(t - newest.t, max_extrapolation)`, then stops;
##   everything else is held, including `distance` and `lap`, which are not extrapolated (EXTRAPOLATED).
##   [member extrapolated_for] is `t - newest.t`, uncapped;
## - after [method mark_stale]: the same pose (so it stops at the extrapolation cap), state STALE.
##
## Once-only reporting. Each [enum Consumer] has its own cursor: the newest tick already reported to it. A sample reports
## every buffered record newer than the cursor whose time is at or before t: the OR of their `events` in `out.events`, and
## [member teleported] true if any was teleported; then the cursor moves to the newest of them. A sample passing no new
## record reports 0 and false. A sample time that goes backwards reports nothing twice. A record overwritten in the ring
## before a consumer reached it is kept as a pending OR for that consumer and reported at its first sample at or after the
## newest such record's time, so a full ring loses no event (its report can come later than the older ones' times).
##
## Contact eligibility ([method contact_eligible]): the sampled record not `frozen` (the owner's kart is sinking or
## falling, ADR-0006 v2.2; story 048), not EMPTY, not STALE, [member extrapolated_for] not past
## `contact_extrapolation_max` (ADR-0003 v4, ADR-0006 section 8), and [member held_for] not past the same cap (owner
## decision 2026-12-04). It reads both members, so it answers for the last [method sample] call only: call it right after
## that sample, with the state it returned. Remote karts never run collision queries.
##
## Hold age. [member held_for] is the time between the sample time t and the time of the record a HELD sample shows:
## `oldest.t - t` before the oldest record, `t - a.t` while holding a until a teleported b; 0 for every other state.
## It is the span over which the drawn pose is not where the kart was at t, the HELD counterpart of
## [member extrapolated_for]. It depends on t and the buffer only, not on when the hold began, so the same call always
## gives the same answer.
##
## Parameters. ADR-0006 "Sync parameters" puts them in `NetConfig` (`snapshot_buffer_size` 40, `max_extrapolation`
## 0.25 s, `contact_extrapolation_max` 0.1 s; the last added in story 047). All three are constructor arguments the
## caller passes from that data, so tests can pass stand-ins; nothing is a literal here. `tick_dt` is SIM_DT
## (ADR-0001), passed in so tests can use a dyadic stand-in.
##
## Allocation: [method push], [method sample], [method lap_at] and [method contact_eligible] allocate nothing; the ring and
## its records are built once in [method _init]. Threads: single-thread only (the main thread, where networking runs).
## Logging: never. A refused record is [method push] returning false; logging it, rate-limited, is the caller's.
##
## Usage:
## [codeblock]
## var view := RemoteKartView.new(slot, cfg.snapshot_buffer_size, cfg.max_extrapolation,
##         cfg.contact_extrapolation_max, NativeBootCheck.SIM_DT)
## view.push(rec)                                            # per decoded record; false = duplicate, older or stale
## var state: int = view.sample(race_now - view_delay, RemoteKartView.Consumer.PRESENTATION, pose)
## if state != RemoteKartView.SampleState.EMPTY:
##     draw(pose.position, pose.basis)
##     if view.teleported: snap_visuals()
##     play_event_sounds(pose.events)
## [/codeblock]

## What a sample found. EMPTY: no record. INTERPOLATED: between two records, or exactly at one. EXTRAPOLATED: past the
## newest. HELD: before the oldest, or holding a until a teleported b. STALE: [method mark_stale] was called.
enum SampleState { EMPTY, INTERPOLATED, EXTRAPOLATED, HELD, STALE }
## Who samples. Each consumer sees every record's events and teleport exactly once.
enum Consumer { SIM, PRESENTATION }

## Number of [enum Consumer] values: one cursor each.
const CONSUMER_COUNT: int = 2
## Cursor and newest-tick value before any record (wire ticks are 0 or more).
const NO_TICK: int = -1
## [method sample] return value for a refused call (unknown consumer or non-finite t). Not a [enum SampleState].
const REFUSED: int = -1
## Smallest ring: interpolation needs two records. A structural floor, not tuning.
const MIN_BUFFER_SIZE: int = 2

## Seconds past the newest record at the last [method sample] (uncapped); 0 when interpolating, holding or EMPTY.
var extrapolated_for: float = 0.0
## Hold age at the last [method sample], seconds: the time between t and the held record's time when the state was HELD
## (see the class doc, "Hold age"); 0 otherwise. [method contact_eligible] caps it at contact_extrapolation_max.
var held_for: float = 0.0
## True when the last [method sample] passed a teleported record not yet reported to that consumer.
var teleported: bool = false
## True when the last accepted [method push] was a teleport (first record since construction or [method clear], or an
## epoch change). Unchanged by a refused push; false after [method clear]. NetMetrics (story 047) reads it right after a
## push to leave teleports out of the prediction error.
var last_push_teleported: bool = false
## The record the last [method sample] took its discrete fields from was `frozen` (false when EMPTY or REFUSED).
var sampled_frozen: bool = false

var _slot: int = 0
var _capacity: int = 1
var _max_extrapolation: float = 0.0
var _contact_extrapolation_max: float = 0.0
var _tick_dt: float = 0.0
## Ring of record copies; `_head` is the oldest, `_count` the records held.
var _ring: Array[NetKartRecord] = []
var _ring_teleported: PackedByteArray = PackedByteArray()
var _head: int = 0
var _count: int = 0
var _newest_tick: int = NO_TICK
## Epoch of the previous buffered record; none after construction or clear().
var _has_epoch_baseline: bool = false
var _epoch_baseline: int = 0
var _stale: bool = false
## Per consumer: newest tick reported, and the OR of records overwritten before the consumer reached them.
var _cursor: PackedInt64Array = PackedInt64Array()
var _pending_tick: PackedInt64Array = PackedInt64Array()
var _pending_events: PackedInt32Array = PackedInt32Array()
var _pending_teleported: PackedByteArray = PackedByteArray()


## slot: the RacerRegistry slot this view buffers. buffer_size: ring length (at least MIN_BUFFER_SIZE). max_extrapolation: seconds the
## position may run past the newest record. contact_extrapolation_max: seconds of extrapolation after which the kart is
## contact-ineligible. tick_dt: seconds per sim tick (SIM_DT).
## [codeblock]
## var view := RemoteKartView.new(3, cfg.snapshot_buffer_size, cfg.max_extrapolation, cfg.contact_extrapolation_max,
##         NativeBootCheck.SIM_DT)
## [/codeblock]
func _init(slot: int, buffer_size: int, max_extrapolation: float, contact_extrapolation_max: float,
		tick_dt: float) -> void:
	assert(buffer_size >= MIN_BUFFER_SIZE, "RemoteKartView: buffer_size must be at least MIN_BUFFER_SIZE")
	assert(max_extrapolation >= 0.0 and contact_extrapolation_max >= 0.0, "RemoteKartView: limits must be >= 0")
	assert(tick_dt > 0.0, "RemoteKartView: tick_dt must be positive")
	_slot = slot
	_capacity = maxi(buffer_size, MIN_BUFFER_SIZE)
	_max_extrapolation = max_extrapolation
	_contact_extrapolation_max = contact_extrapolation_max
	_tick_dt = tick_dt
	_ring.resize(_capacity)
	for i: int in _capacity:
		_ring[i] = NetKartRecord.new()
	_ring_teleported.resize(_capacity)
	_cursor.resize(CONSUMER_COUNT)
	_pending_tick.resize(CONSUMER_COUNT)
	_pending_events.resize(CONSUMER_COUNT)
	_pending_teleported.resize(CONSUMER_COUNT)
	clear()


## Copies rec into the ring. Returns false, and changes nothing, when rec is for another slot, its tick is not newer than
## the newest buffered (duplicate or older), the view is STALE, or rec.rotation is not finite or not normalised. The
## first record since construction or [method clear], or one whose epoch differs from the previous buffered record's,
## is marked teleported, and [member last_push_teleported] says which.
## [codeblock]
## if not view.push(rec):
##     pass   # duplicate or reorder: normal on an unreliable channel, not an anomaly
## [/codeblock]
func push(rec: NetKartRecord) -> bool:
	if _stale or rec.slot != _slot or rec.tick <= _newest_tick:
		return false
	if not rec.rotation.is_finite() or not rec.rotation.is_normalized():
		return false
	var is_teleport: bool = not _has_epoch_baseline or rec.teleport_epoch != _epoch_baseline
	var idx: int
	if _count == _capacity:
		idx = _head
		_keep_unreported(idx)
		_head = (_head + 1) % _capacity
	else:
		idx = (_head + _count) % _capacity
		_count += 1
	_copy(rec, _ring[idx])
	_ring_teleported[idx] = 1 if is_teleport else 0
	_newest_tick = rec.tick
	_epoch_baseline = rec.teleport_epoch
	_has_epoch_baseline = true
	last_push_teleported = is_teleport
	return true


## Samples the kart at time t (seconds, already minus view_delay) for consumer into out (preallocated), as the class doc
## describes, and returns the [enum SampleState], or [constant REFUSED] for an unknown consumer or a non-finite t. Sets
## [member extrapolated_for], [member held_for] and [member teleported]; out.events is the once-only OR for this consumer.
## out.basis is rebuilt from out.rotation.
## [codeblock]
## var state: int = view.sample(tick * SIM_DT - view_delay, RemoteKartView.Consumer.SIM, scratch)
## [/codeblock]
func sample(t: float, consumer: int, out: NetKartRecord) -> int:
	extrapolated_for = 0.0
	held_for = 0.0
	teleported = false
	sampled_frozen = false
	if consumer < 0 or consumer >= CONSUMER_COUNT or not is_finite(t):
		return REFUSED
	out.slot = _slot
	out.events = 0
	if _count == 0:
		return SampleState.EMPTY
	var ia: int = _index_at(t)
	var a: NetKartRecord = _ring[ia]
	var ta: float = float(a.tick) * _tick_dt
	var state: int = SampleState.INTERPOLATED
	_copy(a, out)
	if t < ta:
		state = SampleState.HELD
		held_for = ta - t
	elif ia == _newest_index():
		if t > ta:
			extrapolated_for = t - ta
			out.position = a.position + a.velocity * minf(extrapolated_for, _max_extrapolation)
			state = SampleState.EXTRAPOLATED
	else:
		var ib: int = (ia + 1) % _capacity
		if _ring_teleported[ib] == 1:
			state = SampleState.HELD
			held_for = t - ta
		else:
			var b: NetKartRecord = _ring[ib]
			_interpolate(a, b, (t - ta) / (float(b.tick) * _tick_dt - ta), out)
	out.basis = Basis(out.rotation)
	sampled_frozen = out.frozen
	if _stale:
		state = SampleState.STALE
	out.events = _report(t, consumer)
	return state


## Whether the kart may take part in contact, for the state the last [method sample] returned: not EMPTY, not STALE, not
## [constant REFUSED], [member extrapolated_for] not past contact_extrapolation_max, and [member held_for] not past it
## either (a HELD kart is eligible while its hold age is at most the cap, owner decision 2026-12-04). It pairs with the
## last sample only (it reads both members).
## [codeblock]
## var state: int = view.sample(t, RemoteKartView.Consumer.SIM, scratch)
## if view.contact_eligible(state):
##     mask |= 1 << slot
## [/codeblock]
func contact_eligible(state: int) -> bool:
	if state == SampleState.EMPTY or state == SampleState.STALE or state == REFUSED:
		return false
	if sampled_frozen:
		return false
	return extrapolated_for <= _contact_extrapolation_max and held_for <= _contact_extrapolation_max


## Completed laps at time t: the lap of the record the sample at t takes its discrete fields from (the oldest before the
## buffer, the newest past it). -1 when EMPTY. Touches no cursor.
## [codeblock]
## var lap: int = view.lap_at(t)
## [/codeblock]
func lap_at(t: float) -> int:
	if _count == 0:
		return -1
	return _ring[_index_at(t)].lap


## Marks the view STALE (the owner left, ADR-0006 section 10): samples keep their pose, which stops at the extrapolation
## cap, report STALE and are contact-ineligible; [method push] refuses records until [method clear].
## [codeblock]
## for s: int in left_slots:
##     remote_set.mark_stale(s)
## [/codeblock]
func mark_stale() -> void:
	_stale = true


## True after [method mark_stale] until [method clear].
## [codeblock]
## if view.is_stale(): draw_disconnected()
## [/codeblock]
func is_stale() -> bool:
	return _stale


## Records buffered (0 to buffer_size).
## [codeblock]
## if view.buffered_count() == 0: hide_kart()
## [/codeblock]
func buffered_count() -> int:
	return _count


## Empties the ring and resets the epoch baseline, the newest tick, both cursors, the pending ORs and STALE. The next
## record pushed is a teleport. Every PC calls it on `race_go` (ADR-0006 "Race start").
## [codeblock]
## view.clear()
## [/codeblock]
func clear() -> void:
	_head = 0
	_count = 0
	_newest_tick = NO_TICK
	_has_epoch_baseline = false
	_epoch_baseline = 0
	_stale = false
	extrapolated_for = 0.0
	held_for = 0.0
	teleported = false
	last_push_teleported = false
	sampled_frozen = false
	for c: int in CONSUMER_COUNT:
		_cursor[c] = NO_TICK
		_pending_tick[c] = NO_TICK
		_pending_events[c] = 0
		_pending_teleported[c] = 0


## Ring index of the newest record. Only valid when `_count > 0`.
func _newest_index() -> int:
	return (_head + _count - 1) % _capacity


## Ring index of the newest record whose time is at or before t, or of the oldest when t is before it. `_count > 0`.
func _index_at(t: float) -> int:
	for k: int in range(_count - 1, -1, -1):
		var idx: int = (_head + k) % _capacity
		if float(_ring[idx].tick) * _tick_dt <= t:
			return idx
	return _head


## Once-only report for consumer at time t: OR of the events of every record newer than the cursor and at or before t
## (pending overwritten ones first); sets [member teleported] and moves the cursor.
func _report(t: float, consumer: int) -> int:
	var events: int = 0
	var any_teleport: bool = false
	if _pending_tick[consumer] != NO_TICK and float(_pending_tick[consumer]) * _tick_dt <= t:
		events |= _pending_events[consumer]
		any_teleport = _pending_teleported[consumer] == 1
		_pending_tick[consumer] = NO_TICK
		_pending_events[consumer] = 0
		_pending_teleported[consumer] = 0
	# Newest to oldest: stop at the first record already reported; skip records still in the future of t. The OR is
	# order-free, and the cursor takes the newest tick reported.
	var reported: int = _cursor[consumer]
	for k: int in range(_count - 1, -1, -1):
		var idx: int = (_head + k) % _capacity
		var rec: NetKartRecord = _ring[idx]
		if rec.tick <= _cursor[consumer]:
			break
		if float(rec.tick) * _tick_dt > t:
			continue
		events |= rec.events
		any_teleport = any_teleport or _ring_teleported[idx] == 1
		reported = maxi(reported, rec.tick)
	_cursor[consumer] = reported
	teleported = any_teleport
	return events


## Before ring slot idx is overwritten: for each consumer that has not reached it, fold it into the pending OR.
func _keep_unreported(idx: int) -> void:
	var rec: NetKartRecord = _ring[idx]
	for c: int in CONSUMER_COUNT:
		if rec.tick > _cursor[c]:
			_pending_tick[c] = rec.tick
			_pending_events[c] |= rec.events
			if _ring_teleported[idx] == 1:
				_pending_teleported[c] = 1


## Writes the continuous fields lerped (slerped for the rotation) from a to b at weight w into out; the discrete fields
## stay as copied from a.
static func _interpolate(a: NetKartRecord, b: NetKartRecord, w: float, out: NetKartRecord) -> void:
	out.position = a.position.lerp(b.position, w)
	out.velocity = a.velocity.lerp(b.velocity, w)
	out.rotation = a.rotation.slerp(b.rotation, w)
	out.speed = lerpf(a.speed, b.speed, w)
	out.steer = lerpf(a.steer, b.steer, w)
	out.throttle = lerpf(a.throttle, b.throttle, w)
	out.distance = lerpf(a.distance, b.distance, w)


## Field-by-field copy; no allocation (every field is a value type).
static func _copy(src: NetKartRecord, dst: NetKartRecord) -> void:
	dst.slot = src.slot
	dst.tick = src.tick
	dst.grounded = src.grounded
	dst.sinking = src.sinking
	dst.hop_airborne = src.hop_airborne
	dst.position_clamped = src.position_clamped
	dst.frozen = src.frozen
	dst.teleport_epoch = src.teleport_epoch
	dst.position = src.position
	dst.basis = src.basis
	dst.rotation = src.rotation
	dst.velocity = src.velocity
	dst.speed = src.speed
	dst.drift_state = src.drift_state
	dst.boost = src.boost
	dst.spin = src.spin
	dst.steer = src.steer
	dst.throttle = src.throttle
	dst.surface_id = src.surface_id
	dst.events = src.events
	dst.lap = src.lap
	dst.distance = src.distance
