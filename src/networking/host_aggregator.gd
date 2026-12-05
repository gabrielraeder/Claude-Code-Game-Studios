class_name HostAggregator
extends RefCounted
## The host's snapshot aggregation and event routing (ADR-0006 sections 4 and 5, Validation 5; core-rebuild story 048).
## Pure: [NetLink] feeds it what clients send and sends what it builds; every time and tick is passed in.
##
## Ownership comes only from the [RaceConfig] slot table, cached per slot by [method start_race] / [method refresh_owners]
## ([method owner_of]); the sender is `multiplayer.get_remote_sender_id()`. Hard drops, each counted as a [NetMetrics] anomaly (rate-limited per kind there):
## - a record whose `slot` the sender does not own ([constant RECORD_NOT_OWNED]);
## - an event whose ownership field ([method NetEventCodec.owner_slot]: BUMP `from_slot`, ITEM_HIT `victim`, HAZARD_HIT
##   and FINISH `slot`) the sender does not own ([constant EVENT_NOT_OWNED]), or a BUMP with `from_slot == to_slot`;
## - a record or event `tick` farther than NetConfig `max_tick_skew` from the host's target tick (FINISH has no tick);
## - a packet or event the codecs refuse (wrong version, length, non-finite field): also a decode failure.
##
## Held records. Each client record accepted is held, per slot, until the next send tick forwards it
## ([method build_packet_for] for every client, then [method mark_forwarded]). When a newer record of the same slot
## replaces a held one, the held record's `events` are ORed into the new one; the teleport epoch needs no merge (it is a
## counter). Forwarded records keep their original tick. A record not newer than the last accepted for its slot is
## ignored without an anomaly (a duplicate or a reorder on the unreliable channel).
##
## Packets for a client hold the host's local records (its own kart and every bot) and every held record, never a slot
## that client owns.
##
## A client that leaves: [method drop_peer] forgets its held records, so they are not forwarded on the next send tick.
##
## Allocation: [method ingest_client_packet] and [method route_event] allocate nothing per record (the records are swapped,
## not copied; ownership is a lookup in a preallocated array); [method build_packet_for] allocates the packet it returns. A first anomaly of a kind adds a Dictionary
## key in NetMetrics.
##
## Usage (inside NetLink, host only):
## [codeblock]
## var agg := HostAggregator.new(cfg, metrics)
## agg.start_race(race_config)
## agg.ingest_client_packet(bytes, sender, target_tick, now, remote_set)   # per received client packet
## var route: int = agg.route_event(bytes, sender, target_tick, now)        # per received client event
## for peer: int in clients:                                                # per send tick
##     link.send_snapshots(agg.build_packet_for(peer, local_records, now), peer)
## agg.mark_forwarded()
## [/codeblock]

## Anomaly kinds ([method NetMetrics.note_anomaly]).
const BAD_PACKET: StringName = &"bad_snapshot_packet"
const BAD_RECORD: StringName = &"bad_record"
const RECORD_NOT_OWNED: StringName = &"record_not_owned"
const RECORD_TICK_SKEW: StringName = &"record_tick_skew"
const BAD_EVENT: StringName = &"bad_event"
const EVENT_NOT_OWNED: StringName = &"event_not_owned"
const BUMP_SELF: StringName = &"bump_self"
const BUMP_NO_VICTIM: StringName = &"bump_unknown_victim"
const EVENT_TICK_SKEW: StringName = &"event_tick_skew"
const POSITION_CLAMPED: StringName = &"position_clamped"
const RECORD_NOT_ENCODABLE: StringName = &"record_not_encodable"
const NO_RACE: StringName = &"no_race_config"

## [method route_event] results that are not a peer id (peer ids are 1 or more).
const ROUTE_DROP: int = -1
const ROUTE_ALL: int = 0
## The host's peer id (SceneMultiplayer convention). The one definition: [NetLink] uses it too.
const HOST_PEER: int = 1
## [method owner_of] for a slot no row of the slot table names.
const NO_OWNER: int = -1
## Last accepted tick of a slot before any record.
const NO_TICK: int = -1

## The slot table of the current race; null before [method start_race].
var race_config: RaceConfig = null

var _cfg: NetConfig
var _metrics: NetMetrics
## Per slot (0 to RaceLayout.MAX_SLOTS - 1): the held record, whether one is held, the last accepted tick.
var _held: Array[NetKartRecord] = []
var _has_held: PackedByteArray = PackedByteArray()
var _newest_tick: PackedInt64Array = PackedInt64Array()
## Owner peer per slot, from the slot table (NO_OWNER where no row names the slot).
var _owner_by_slot: PackedInt32Array = PackedInt32Array()
var _scratch: NetKartRecord = NetKartRecord.new()
var _event: NetEvent = NetEvent.new()


## cfg: the core NetConfig (max_tick_skew is read at use). metrics: where drops are counted and logged.
## [codeblock]
## var agg := HostAggregator.new(cfg, metrics)
## [/codeblock]
func _init(cfg: NetConfig, metrics: NetMetrics) -> void:
	assert(cfg != null and metrics != null, "HostAggregator: cfg and metrics are required")
	_cfg = cfg
	_metrics = metrics
	_held.resize(RaceLayout.MAX_SLOTS)
	for i: int in RaceLayout.MAX_SLOTS:
		_held[i] = NetKartRecord.new()
	_has_held.resize(RaceLayout.MAX_SLOTS)
	_newest_tick.resize(RaceLayout.MAX_SLOTS)
	_owner_by_slot.resize(RaceLayout.MAX_SLOTS)
	start_race(null)


## Sets the slot table for a race, caches its owners ([method refresh_owners]) and forgets every held record and last
## tick.
## [codeblock]
## agg.start_race(race_config)
## [/codeblock]
func start_race(config: RaceConfig) -> void:
	race_config = config
	refresh_owners()
	for i: int in RaceLayout.MAX_SLOTS:
		_has_held[i] = 0
		_newest_tick[i] = NO_TICK


## Checks and holds every record of a client snapshot packet from sender; returns how many it accepted. Each accepted
## record is also pushed into sink when one is given (the host's own [RemoteKartSet]). now: seconds, for the anomaly
## rate limit.
## [codeblock]
## agg.ingest_client_packet(bytes, multiplayer.get_remote_sender_id(), target_tick, now, remote_set)
## [/codeblock]
func ingest_client_packet(bytes: PackedByteArray, sender: int, target_tick: int, now: float,
		sink: RemoteKartSet = null) -> int:
	if race_config == null:
		_metrics.note_anomaly(NO_RACE, now)
		return 0
	var count: int = SnapshotCodec.read_header(bytes)
	if count < 0:
		_metrics.note_decode_failure()
		_metrics.note_anomaly(BAD_PACKET, now)
		return 0
	var accepted: int = 0
	var at: int = SnapshotCodec.HEADER_SIZE
	for i: int in count:
		var offset: int = at
		at += SnapshotCodec.RECORD_SIZE
		if not SnapshotCodec.read_record(bytes, offset, _scratch):
			_metrics.note_decode_failure()
			_metrics.note_anomaly(BAD_RECORD, now)
			continue
		var slot: int = _scratch.slot
		if owner_of(slot) != sender:
			_metrics.note_anomaly(RECORD_NOT_OWNED, now)
			continue
		if _tick_skewed(_scratch.tick, target_tick):
			_metrics.note_anomaly(RECORD_TICK_SKEW, now)
			continue
		if _scratch.tick <= _newest_tick[slot]:
			continue
		if sink != null:
			sink.push(_scratch)
		_hold(slot)
		accepted += 1
	return accepted


## The held (not yet forwarded) record of slot, or null.
## [codeblock]
## var rec: NetKartRecord = agg.held_record(2)
## [/codeblock]
func held_record(slot: int) -> NetKartRecord:
	if slot < 0 or slot >= RaceLayout.MAX_SLOTS or _has_held[slot] == 0:
		return null
	return _held[slot]


## Number of held records.
func held_count() -> int:
	return _has_held.count(1)


## One snapshot packet for client to_peer: local_records (the host's own kart and bots, end-of-tick) then every held
## record, skipping any slot to_peer owns. A local record outside the wire's position range is logged
## ([constant POSITION_CLAMPED]) and sent clamped; one the codec refuses is logged and left out.
## [codeblock]
## link.send_snapshots(agg.build_packet_for(peer, local_records, now), peer)
## [/codeblock]
func build_packet_for(to_peer: int, local_records: Array[NetKartRecord], now: float) -> PackedByteArray:
	var count: int = 0
	for rec: NetKartRecord in local_records:
		if owner_of(rec.slot) != to_peer:
			count += 1
	for s: int in RaceLayout.MAX_SLOTS:
		if _has_held[s] == 1 and _owner_by_slot[s] != to_peer:
			count += 1
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(count))
	var at: int = SnapshotCodec.HEADER_SIZE
	var written: int = 0
	for rec: NetKartRecord in local_records:
		if owner_of(rec.slot) == to_peer:
			continue
		if not SnapshotCodec.position_in_range(rec.position):
			_metrics.note_anomaly(POSITION_CLAMPED, now)
		var next: int = SnapshotCodec.write_record(buf, at, rec)
		if next < 0:
			_metrics.note_anomaly(RECORD_NOT_ENCODABLE, now)
			continue
		at = next
		written += 1
	for s: int in RaceLayout.MAX_SLOTS:
		if _has_held[s] == 0 or _owner_by_slot[s] == to_peer:
			continue
		var next_held: int = SnapshotCodec.write_record(buf, at, _held[s])
		if next_held < 0:
			_metrics.note_anomaly(RECORD_NOT_ENCODABLE, now)
			continue
		at = next_held
		written += 1
	buf.resize(SnapshotCodec.packet_size(written))
	SnapshotCodec.write_header(buf, written)
	return buf


## Ends a send tick: every held record was forwarded, so none is held (the last accepted ticks stay).
## [codeblock]
## agg.mark_forwarded()
## [/codeblock]
func mark_forwarded() -> void:
	for i: int in RaceLayout.MAX_SLOTS:
		_has_held[i] = 0


## Checks one event a client sent and says where it goes: the owner peer of a BUMP's `to_slot` (HOST_PEER: the host
## applies it itself, for a bot or its own kart), [constant ROUTE_ALL] for ITEM_HIT, HAZARD_HIT and FINISH (the host and
## every other client), or [constant ROUTE_DROP] after logging a hard drop (see the class doc).
## [codeblock]
## var route: int = agg.route_event(bytes, sender, target_tick, now)
## [/codeblock]
func route_event(bytes: PackedByteArray, sender: int, target_tick: int, now: float) -> int:
	if race_config == null:
		_metrics.note_anomaly(NO_RACE, now)
		return ROUTE_DROP
	if not NetEventCodec.decode(bytes, _event):
		_metrics.note_decode_failure()
		_metrics.note_anomaly(BAD_EVENT, now)
		return ROUTE_DROP
	if owner_of(NetEventCodec.owner_slot(bytes)) != sender:
		_metrics.note_anomaly(EVENT_NOT_OWNED, now)
		return ROUTE_DROP
	match _event.kind:
		NetEventCodec.Kind.BUMP:
			if _event.from_slot == _event.to_slot:
				_metrics.note_anomaly(BUMP_SELF, now)
				return ROUTE_DROP
			if _tick_skewed(_event.tick, target_tick):
				_metrics.note_anomaly(EVENT_TICK_SKEW, now)
				return ROUTE_DROP
			var owner: int = owner_of(_event.to_slot)
			if owner == NO_OWNER:
				_metrics.note_anomaly(BUMP_NO_VICTIM, now)
				return ROUTE_DROP
			return owner
		NetEventCodec.Kind.ITEM_HIT, NetEventCodec.Kind.HAZARD_HIT:
			if _tick_skewed(_event.tick, target_tick):
				_metrics.note_anomaly(EVENT_TICK_SKEW, now)
				return ROUTE_DROP
			return ROUTE_ALL
		_:
			return ROUTE_ALL


## Holds the record in _scratch for slot: a swap, not a copy; ORs a replaced held record's events into it.
func _hold(slot: int) -> void:
	var previous: NetKartRecord = _held[slot]
	_held[slot] = _scratch
	_scratch = previous
	if _has_held[slot] == 1:
		_held[slot].events |= previous.events
	_has_held[slot] = 1
	_newest_tick[slot] = _held[slot].tick


func _tick_skewed(tick: int, target_tick: int) -> bool:
	return absi(tick - target_tick) > _cfg.max_tick_skew


## The owner peer of slot in the cached slot table, or [constant NO_OWNER] (no row, slot outside 0 to
## RaceLayout.MAX_SLOTS - 1, or no race).
## [codeblock]
## if agg.owner_of(slot) == HostAggregator.HOST_PEER: pass   # the host's kart or a bot
## [/codeblock]
func owner_of(slot: int) -> int:
	if slot < 0 or slot >= RaceLayout.MAX_SLOTS:
		return NO_OWNER
	return _owner_by_slot[slot]


## Rebuilds the owner cache from [member race_config]; call it after changing the slot table's rows.
## [codeblock]
## race_config.slots.append(row)
## agg.refresh_owners()
## [/codeblock]
func refresh_owners() -> void:
	_owner_by_slot.fill(NO_OWNER)
	if race_config == null:
		return
	for row: RaceSlot in race_config.slots:
		if row.slot >= 0 and row.slot < RaceLayout.MAX_SLOTS:
			_owner_by_slot[row.slot] = row.owner_peer


## Forgets the held (not yet forwarded) records of every slot peer owns: a client that left (ADR-0006 section 10).
## Returns the records dropped.
## [codeblock]
## agg.drop_peer(peer_id)
## [/codeblock]
func drop_peer(peer: int) -> int:
	var dropped: int = 0
	for s: int in RaceLayout.MAX_SLOTS:
		if _has_held[s] == 1 and _owner_by_slot[s] == peer:
			_has_held[s] = 0
			dropped += 1
	return dropped
