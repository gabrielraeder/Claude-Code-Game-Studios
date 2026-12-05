extends GdUnitTestSuite
## Core-rebuild story 048, AC "Aggregation and ownership" (ADR-0006 Validation 5, sections 4 and 5): HostAggregator ORs
## a replaced held record's events into the new one, and drops and logs a record or event from a peer that does not own
## the checked field. Also the routing per kind, the tick-skew drop (NetConfig.max_tick_skew, owner decision 2026-12-05)
## and the packet a client gets (never its own slots).
##
## Fixture: the host (peer 1) owns slot 0 (its kart) and slot 1 (a bot); PEER_A owns slot 2, PEER_B slot 3. Anomaly
## lines go to _lines through NetMetrics' injected log_line. Times and ticks are injected.

const HOST: int = 1
const PEER_A: int = 7
const PEER_B: int = 9
const SLOT_HOST: int = 0
const SLOT_BOT: int = 1
const SLOT_A: int = 2
const SLOT_B: int = 3
const SLOT_UNLISTED: int = 20
## Host target tick; records near it.
const TARGET: int = 6000
const TICK_1: int = 5990
const TICK_2: int = 5992
## ADR-0006 section 7 value (the NetConfig default), and a non-default stand-in.
const ADR_MAX_TICK_SKEW: int = 120
const CFG_MAX_TICK_SKEW: int = 30
## Event bits: bit 4 EV_BUMPED (ADR-0003 v4 section 8) and bit 0.
const EV_BUMPED: int = 16
const EV_BIT0: int = 1
const NOW: float = 5.0
## An f16 NaN (exponent all ones, mantissa non-zero).
const F16_NAN: int = 0x7E00
const TICK_DT: float = 0.015625
const IMPULSE: Vector3 = Vector3(1.0, 0.0, -2.0)
const STRENGTH: float = 0.5
const POS: Vector3 = Vector3(10.0, 1.0, -4.0)
const FINISH_TIME: float = 93.25
## RemoteKartSet parameters (ADR-0006 values).
const BUFFER_SIZE: int = 40
const MAX_EXTRAPOLATION: float = 0.25
const CONTACT_EXTRAPOLATION_MAX: float = 0.1

var _cfg: NetConfig
var _metrics: NetMetrics
var _agg: HostAggregator
var _lines: PackedStringArray = PackedStringArray()


func before_test() -> void:
	_lines = PackedStringArray()
	_cfg = NetConfig.new()
	_metrics = NetMetrics.new(_cfg, TICK_DT, _capture)
	_agg = HostAggregator.new(_cfg, _metrics)
	_agg.start_race(_race_config())


func _capture(line: String) -> void:
	_lines.append(line)


func _logged(kind: StringName) -> bool:
	for line: String in _lines:
		if line.contains(String(kind)):
			return true
	return false


func _race_config() -> RaceConfig:
	var rc := RaceConfig.new()
	var owners: Array[int] = [HOST, HOST, PEER_A, PEER_B]
	for i: int in owners.size():
		var row := RaceSlot.new()
		row.slot = i
		row.owner_peer = owners[i]
		row.is_bot = i == SLOT_BOT
		rc.slots.append(row)
	return rc


func _rec(slot: int, tick: int, events: int) -> NetKartRecord:
	var r := NetKartRecord.new()
	r.slot = slot
	r.tick = tick
	r.events = events
	r.position = POS
	return r


func _packet(records: Array[NetKartRecord]) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(records.size()))
	var at: int = SnapshotCodec.write_header(buf, records.size())
	for r: NetKartRecord in records:
		at = SnapshotCodec.write_record(buf, at, r)
		assert_int(at).is_greater(0)
	return buf


func _bump(to_slot: int, from_slot: int, tick: int) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(NetEventCodec.size_of(NetEventCodec.Kind.BUMP))
	assert_bool(NetEventCodec.encode_bump(buf, to_slot, from_slot, tick, IMPULSE, STRENGTH)).is_true()
	return buf


func _decode_slots(buf: PackedByteArray) -> Dictionary:
	var out: Dictionary = {}
	var count: int = SnapshotCodec.read_header(buf)
	assert_int(count).is_greater_equal(0)
	var r := NetKartRecord.new()
	for i: int in count:
		assert_bool(SnapshotCodec.read_record(buf, SnapshotCodec.HEADER_SIZE + i * SnapshotCodec.RECORD_SIZE, r)).is_true()
		out[r.slot] = [r.tick, r.events]
	return out


# --- AC: replacing a held record ORs its events -------------------------------------------------------------------------

func test_replacing_a_held_record_ors_its_events_into_the_new_one() -> void:
	# Arrange
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, EV_BUMPED)]), PEER_A, TARGET, NOW)).is_equal(1)
	# Act
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_2, EV_BIT0)]), PEER_A, TARGET, NOW)).is_equal(1)
	# Assert: the newer record, with both records' events, forwarded with its original tick
	var held: NetKartRecord = _agg.held_record(SLOT_A)
	assert_int(held.tick).is_equal(TICK_2)
	assert_int(held.events).is_equal(EV_BUMPED | EV_BIT0)
	var sent: Dictionary = _decode_slots(_agg.build_packet_for(PEER_B, [] as Array[NetKartRecord], NOW))
	assert_array(sent[SLOT_A]).is_equal([TICK_2, EV_BUMPED | EV_BIT0])


func test_a_forwarded_record_is_not_merged_into_the_next_one() -> void:
	# Arrange
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, EV_BUMPED)]), PEER_A, TARGET, NOW)
	# Act
	_agg.mark_forwarded()
	# Assert
	assert_int(_agg.held_count()).is_equal(0)
	assert_object(_agg.held_record(SLOT_A)).is_null()
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_2, EV_BIT0)]), PEER_A, TARGET, NOW)
	assert_int(_agg.held_record(SLOT_A).events).is_equal(EV_BIT0)


func test_a_packet_for_a_client_holds_local_and_other_clients_records_never_its_own() -> void:
	# Arrange
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, 0)]), PEER_A, TARGET, NOW)
	_agg.ingest_client_packet(_packet([_rec(SLOT_B, TICK_2, 0)]), PEER_B, TARGET, NOW)
	var local: Array[NetKartRecord] = [_rec(SLOT_HOST, TARGET, 0), _rec(SLOT_BOT, TARGET, 0)]
	# Act
	var for_a: Dictionary = _decode_slots(_agg.build_packet_for(PEER_A, local, NOW))
	var for_b: Dictionary = _decode_slots(_agg.build_packet_for(PEER_B, local, NOW))
	# Assert
	assert_array(for_a.keys()).contains_exactly_in_any_order([SLOT_HOST, SLOT_BOT, SLOT_B])
	assert_array(for_b.keys()).contains_exactly_in_any_order([SLOT_HOST, SLOT_BOT, SLOT_A])
	assert_int(for_a[SLOT_B][0]).is_equal(TICK_2)


func test_an_older_or_duplicate_record_is_ignored_without_an_anomaly() -> void:
	# Arrange
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_2, EV_BIT0)]), PEER_A, TARGET, NOW)
	# Act
	var dup: int = _agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_2, EV_BUMPED)]), PEER_A, TARGET, NOW)
	var older: int = _agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, EV_BUMPED)]), PEER_A, TARGET, NOW)
	# Assert
	assert_int(dup + older).is_equal(0)
	assert_int(_agg.held_record(SLOT_A).events).is_equal(EV_BIT0)
	assert_array(_lines).is_empty()


# --- AC: a record or BUMP from a non-owning peer is dropped and logged ----------------------------------------------------

func test_a_record_from_a_peer_that_does_not_own_its_slot_is_dropped_and_logged() -> void:
	# Act: B sends A's slot, then the host's slot, then a slot in no row
	var n: int = _agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, 0)]), PEER_B, TARGET, NOW)
	n += _agg.ingest_client_packet(_packet([_rec(SLOT_HOST, TICK_1, 0)]), PEER_B, TARGET, NOW)
	n += _agg.ingest_client_packet(_packet([_rec(SLOT_UNLISTED, TICK_1, 0)]), PEER_B, TARGET, NOW)
	# Assert
	assert_int(n).is_equal(0)
	assert_int(_agg.held_count()).is_equal(0)
	assert_int(_metrics.anomaly_count(HostAggregator.RECORD_NOT_OWNED)).is_equal(3)
	assert_bool(_logged(HostAggregator.RECORD_NOT_OWNED)).is_true()


func test_a_mixed_packet_keeps_the_owned_record_and_drops_the_other() -> void:
	# Act
	var n: int = _agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, 0), _rec(SLOT_B, TICK_1, 0)]), PEER_A,
			TARGET, NOW)
	# Assert
	assert_int(n).is_equal(1)
	assert_object(_agg.held_record(SLOT_A)).is_not_null()
	assert_object(_agg.held_record(SLOT_B)).is_null()
	assert_int(_metrics.anomaly_count(HostAggregator.RECORD_NOT_OWNED)).is_equal(1)


func test_a_bump_from_a_peer_that_does_not_own_from_slot_is_dropped_and_logged() -> void:
	# Act: B claims A hit the host's kart
	var route: int = _agg.route_event(_bump(SLOT_HOST, SLOT_A, TICK_1), PEER_B, TARGET, NOW)
	# Assert
	assert_int(route).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED)).is_equal(1)
	assert_bool(_logged(HostAggregator.EVENT_NOT_OWNED)).is_true()


func test_an_owned_bump_goes_to_the_owner_of_to_slot() -> void:
	# Act / Assert
	assert_int(_agg.route_event(_bump(SLOT_B, SLOT_A, TICK_1), PEER_A, TARGET, NOW)).is_equal(PEER_B)
	assert_int(_agg.route_event(_bump(SLOT_BOT, SLOT_A, TICK_1), PEER_A, TARGET, NOW)).is_equal(HOST)
	assert_int(_agg.route_event(_bump(SLOT_UNLISTED, SLOT_A, TICK_1), PEER_A, TARGET, NOW)) \
			.is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.BUMP_NO_VICTIM)).is_equal(1)
	assert_int(_metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED)).is_equal(0)


func test_a_bump_with_from_slot_equal_to_slot_is_dropped_and_logged() -> void:
	# Act
	var route: int = _agg.route_event(_bump(SLOT_A, SLOT_A, TICK_1), PEER_A, TARGET, NOW)
	# Assert
	assert_int(route).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.BUMP_SELF)).is_equal(1)


func test_other_kinds_check_their_own_field_and_go_to_everyone() -> void:
	# Arrange
	var item := PackedByteArray()
	item.resize(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_HIT))
	assert_bool(NetEventCodec.encode_item_hit(item, 5, SLOT_A, false, TICK_1, 2)).is_true()
	var hazard := PackedByteArray()
	hazard.resize(NetEventCodec.size_of(NetEventCodec.Kind.HAZARD_HIT))
	assert_bool(NetEventCodec.encode_hazard_hit(hazard, SLOT_B, 77, 1, TICK_1)).is_true()
	var finish := PackedByteArray()
	finish.resize(NetEventCodec.size_of(NetEventCodec.Kind.FINISH))
	assert_bool(NetEventCodec.encode_finish(finish, SLOT_B, FINISH_TIME)).is_true()
	# Act / Assert
	assert_int(_agg.route_event(item, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_ALL)
	assert_int(_agg.route_event(item, PEER_B, TARGET, NOW)).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_agg.route_event(hazard, PEER_B, TARGET, NOW)).is_equal(HostAggregator.ROUTE_ALL)
	assert_int(_agg.route_event(hazard, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_agg.route_event(finish, PEER_B, TARGET, NOW)).is_equal(HostAggregator.ROUTE_ALL)
	assert_int(_agg.route_event(finish, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED)).is_equal(3)


func test_a_malformed_or_unknown_event_is_dropped_and_logged() -> void:
	# Act
	var unknown: int = _agg.route_event(PackedByteArray([99, 0, 0]), PEER_A, TARGET, NOW)
	var empty: int = _agg.route_event(PackedByteArray(), PEER_A, TARGET, NOW)
	# Assert
	assert_int(unknown).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(empty).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.BAD_EVENT)).is_equal(2)
	assert_int(_metrics.decode_failures).is_equal(2)


func test_a_v9_or_short_packet_is_a_decode_failure() -> void:
	# Arrange: a version-9 header with no record
	var v9 := PackedByteArray([9, 0])
	# Act
	var n: int = _agg.ingest_client_packet(v9, PEER_A, TARGET, NOW)
	# Assert
	assert_int(n).is_equal(0)
	assert_int(_metrics.anomaly_count(HostAggregator.BAD_PACKET)).is_equal(1)
	assert_int(_metrics.decode_failures).is_equal(1)


# --- Tick skew (ADR-0006 section 5; NetConfig.max_tick_skew) --------------------------------------------------------------

func test_a_record_or_bump_farther_than_max_tick_skew_from_the_target_is_dropped() -> void:
	# Arrange
	assert_int(_cfg.max_tick_skew).is_equal(ADR_MAX_TICK_SKEW)
	# Act / Assert: exactly max_tick_skew away is kept, one more is dropped, both directions
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TARGET - ADR_MAX_TICK_SKEW, 0)]), PEER_A, TARGET, NOW)) \
			.is_equal(1)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_B, TARGET - ADR_MAX_TICK_SKEW - 1, 0)]), PEER_B, TARGET,
			NOW)).is_equal(0)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TARGET + ADR_MAX_TICK_SKEW + 1, 0)]), PEER_A, TARGET,
			NOW)).is_equal(0)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TARGET + ADR_MAX_TICK_SKEW, 0)]), PEER_A, TARGET, NOW)) \
			.is_equal(1)
	assert_int(_metrics.anomaly_count(HostAggregator.RECORD_TICK_SKEW)).is_equal(2)
	assert_int(_agg.route_event(_bump(SLOT_B, SLOT_A, TARGET + ADR_MAX_TICK_SKEW + 1), PEER_A, TARGET, NOW)) \
			.is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_agg.route_event(_bump(SLOT_B, SLOT_A, TARGET - ADR_MAX_TICK_SKEW), PEER_A, TARGET, NOW)) \
			.is_equal(PEER_B)
	assert_int(_metrics.anomaly_count(HostAggregator.EVENT_TICK_SKEW)).is_equal(1)
	assert_bool(_logged(HostAggregator.RECORD_TICK_SKEW)).is_true()


func test_max_tick_skew_is_read_from_the_config() -> void:
	# Arrange
	_cfg.max_tick_skew = CFG_MAX_TICK_SKEW
	# Act / Assert
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TARGET + CFG_MAX_TICK_SKEW + 1, 0)]), PEER_A, TARGET,
			NOW)).is_equal(0)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_A, TARGET + CFG_MAX_TICK_SKEW, 0)]), PEER_A, TARGET, NOW)) \
			.is_equal(1)


# --- Sink and race state --------------------------------------------------------------------------------------------------

func test_accepted_records_go_to_the_sink_and_dropped_ones_do_not() -> void:
	# Arrange
	var sink := RemoteKartSet.new(PackedInt32Array([SLOT_A, SLOT_B]), BUFFER_SIZE, MAX_EXTRAPOLATION,
			CONTACT_EXTRAPOLATION_MAX, TICK_DT)
	# Act
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, 0), _rec(SLOT_B, TICK_1, 0)]), PEER_A, TARGET, NOW, sink)
	# Assert
	assert_int(sink.view_for_slot(SLOT_A).buffered_count()).is_equal(1)
	assert_int(sink.view_for_slot(SLOT_B).buffered_count()).is_equal(0)


func test_without_a_race_config_everything_is_dropped_and_logged() -> void:
	# Arrange
	_agg.start_race(null)
	# Act
	var n: int = _agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, 0)]), PEER_A, TARGET, NOW)
	var route: int = _agg.route_event(_bump(SLOT_B, SLOT_A, TICK_1), PEER_A, TARGET, NOW)
	# Assert
	assert_int(n).is_equal(0)
	assert_int(route).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.NO_RACE)).is_equal(2)


func test_a_local_record_outside_the_wire_range_is_logged_and_sent_clamped() -> void:
	# Arrange
	var far := _rec(SLOT_HOST, TARGET, 0)
	far.position = Vector3(SnapshotCodec.POS_RANGE * 2.0, 0.0, 0.0)
	# Act
	var buf: PackedByteArray = _agg.build_packet_for(PEER_A, [far] as Array[NetKartRecord], NOW)
	# Assert
	assert_int(SnapshotCodec.read_header(buf)).is_equal(1)
	assert_int(_metrics.anomaly_count(HostAggregator.POSITION_CLAMPED)).is_equal(1)


# --- Revise (2026-12-05): departed peer, item/hazard tick skew, a bad record mid-packet, the owner cache ----------------

func test_a_departed_peers_held_record_is_not_forwarded_on_the_next_send_tick() -> void:
	# Arrange
	_agg.ingest_client_packet(_packet([_rec(SLOT_A, TICK_1, EV_BUMPED)]), PEER_A, TARGET, NOW)
	_agg.ingest_client_packet(_packet([_rec(SLOT_B, TICK_1, 0)]), PEER_B, TARGET, NOW)
	# Act
	var dropped: int = _agg.drop_peer(PEER_A)
	# Assert
	assert_int(dropped).is_equal(1)
	assert_object(_agg.held_record(SLOT_A)).is_null()
	assert_object(_agg.held_record(SLOT_B)).is_not_null()
	var sent: Dictionary = _decode_slots(_agg.build_packet_for(PEER_B, [_rec(SLOT_HOST, TARGET, 0)] as Array[NetKartRecord],
			NOW))
	assert_array(sent.keys()).contains_exactly([SLOT_HOST])


func test_item_and_hazard_hits_farther_than_max_tick_skew_are_dropped() -> void:
	# Arrange
	var item_far := PackedByteArray()
	item_far.resize(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_HIT))
	assert_bool(NetEventCodec.encode_item_hit(item_far, 5, SLOT_A, false, TARGET + ADR_MAX_TICK_SKEW + 1, 2)).is_true()
	var hazard_far := PackedByteArray()
	hazard_far.resize(NetEventCodec.size_of(NetEventCodec.Kind.HAZARD_HIT))
	assert_bool(NetEventCodec.encode_hazard_hit(hazard_far, SLOT_A, 77, 1, TARGET + ADR_MAX_TICK_SKEW + 1)).is_true()
	var item_near := PackedByteArray()
	item_near.resize(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_HIT))
	assert_bool(NetEventCodec.encode_item_hit(item_near, 6, SLOT_A, false, TARGET - ADR_MAX_TICK_SKEW, 2)).is_true()
	var hazard_near := PackedByteArray()
	hazard_near.resize(NetEventCodec.size_of(NetEventCodec.Kind.HAZARD_HIT))
	assert_bool(NetEventCodec.encode_hazard_hit(hazard_near, SLOT_A, 77, 1, TARGET - ADR_MAX_TICK_SKEW)).is_true()
	# Act / Assert
	assert_int(_agg.route_event(item_far, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_agg.route_event(hazard_far, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_DROP)
	assert_int(_metrics.anomaly_count(HostAggregator.EVENT_TICK_SKEW)).is_equal(2)
	assert_int(_agg.route_event(item_near, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_ALL)
	assert_int(_agg.route_event(hazard_near, PEER_A, TARGET, NOW)).is_equal(HostAggregator.ROUTE_ALL)


func test_a_non_finite_record_is_skipped_and_the_next_owned_record_is_held() -> void:
	# Arrange: two records of A's slot, the first with a NaN velocity x written over its f16 bytes
	var buf: PackedByteArray = _packet([_rec(SLOT_A, TICK_1, EV_BUMPED), _rec(SLOT_A, TICK_2, EV_BIT0)])
	buf.encode_u16(SnapshotCodec.HEADER_SIZE + SnapshotCodec.OFF_VEL, F16_NAN)
	# Act
	var n: int = _agg.ingest_client_packet(buf, PEER_A, TARGET, NOW)
	# Assert
	assert_int(n).is_equal(1)
	assert_int(_metrics.anomaly_count(HostAggregator.BAD_RECORD)).is_equal(1)
	assert_int(_metrics.decode_failures).is_equal(1)
	assert_int(_agg.held_record(SLOT_A).tick).is_equal(TICK_2)
	assert_int(_agg.held_record(SLOT_A).events).is_equal(EV_BIT0)


func test_the_owner_cache_follows_the_slot_table_after_refresh_owners() -> void:
	# Arrange: slot B passes to A
	assert_int(_agg.owner_of(SLOT_B)).is_equal(PEER_B)
	assert_int(_agg.owner_of(SLOT_UNLISTED)).is_equal(HostAggregator.NO_OWNER)
	assert_int(_agg.owner_of(RaceLayout.MAX_SLOTS)).is_equal(HostAggregator.NO_OWNER)
	_agg.race_config.slots[SLOT_B].owner_peer = PEER_A
	# Act
	_agg.refresh_owners()
	# Assert
	assert_int(_agg.owner_of(SLOT_B)).is_equal(PEER_A)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_B, TICK_1, 0)]), PEER_A, TARGET, NOW)).is_equal(1)
	assert_int(_agg.ingest_client_packet(_packet([_rec(SLOT_B, TICK_2, 0)]), PEER_B, TARGET, NOW)).is_equal(0)
