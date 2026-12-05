extends GdUnitTestSuite
## Core-rebuild story 048: the pure parts NetLink stands on. HandshakeCodec (ADR-0006 section 1; Validation 8's constant
## v9 packet), the fake-network queue ported from the frozen session (Migration Plan step 2), the NetConfig fields of the
## owner decision of 2026-12-05 with their ranges (ADR-0006 section 7), and the NetMetrics additions of the story 047
## review (byte counting, STALE frames, the CSV row and [net-summary] line). Deterministic: seeded RNG, injected times.

## "DWKR" then 9 as s32 LE: the frozen game's handshake, written out byte by byte (Validation 8).
const V9_PACKET: PackedByteArray = [0x44, 0x57, 0x4B, 0x52, 9, 0, 0, 0]
const V10_PACKET: PackedByteArray = [0x44, 0x57, 0x4B, 0x52, 10, 0, 0, 0]
const LAG_MS: float = 100.0
const JITTER_MS: float = 30.0
const NOW_MS: int = 1000
const SEED: int = 4801
const MSGS: int = 40
const M: StringName = &"rpc_event"
## ADR-0006 section 7 values.
const ADR_RACE_READY_TIMEOUT: float = 10.0
const ADR_RACE_EPOCH_LEAD: float = 1.0
const ADR_MAX_TICK_SKEW: int = 120
const CORE_TRES: String = "res://assets/data/core/net_config.tres"
const FROZEN_TRES: String = "res://assets/data/net/net_config.tres"
## Dyadic rtt_max values around the race_epoch_lead bound (2 x rtt + 0.2 <= 1.0 holds up to rtt 0.4).
const RTT_OK: float = 0.375
const RTT_TOO_HIGH: float = 0.4375
const STEP: float = 0.0009765625
## Payload sizes: a client packet with one record (2 + 41) and a BUMP (15); V5 overhead 41.
const CLIENT_PACKET: int = 43
const BUMP_SIZE: int = 15
const OVERHEAD: int = 41
const TICK_DT: float = 0.015625


# --- HandshakeCodec -------------------------------------------------------------------------------------------------------

func test_handshake_encodes_the_frozen_8_byte_layout() -> void:
	assert_array(Array(HandshakeCodec.encode(10))).is_equal(Array(V10_PACKET))
	assert_array(Array(HandshakeCodec.encode(9))).is_equal(Array(V9_PACKET))


func test_handshake_decodes_the_constant_v9_packet_as_9_and_rejects_foreign_data() -> void:
	assert_int(HandshakeCodec.decode(V9_PACKET)).is_equal(9)
	assert_int(HandshakeCodec.decode(V10_PACKET)).is_equal(SnapshotCodec.VERSION)
	var wrong_magic: PackedByteArray = V10_PACKET.duplicate()
	wrong_magic[0] = 0x45
	assert_int(HandshakeCodec.decode(wrong_magic)).is_equal(-1)
	assert_int(HandshakeCodec.decode(V10_PACKET.slice(0, HandshakeCodec.SIZE - 1))).is_equal(-1)
	var longer: PackedByteArray = V10_PACKET.duplicate()
	longer.append(7)
	assert_int(HandshakeCodec.decode(longer)).is_equal(SnapshotCodec.VERSION)


# --- FakeNetQueue ---------------------------------------------------------------------------------------------------------

func test_fake_queue_holds_a_message_until_lag_has_passed() -> void:
	var q := FakeNetQueue.new()
	q.configure(LAG_MS, 0.0, 0.0, SEED)
	assert_bool(q.has_delay()).is_true()
	assert_int(q.push(NOW_MS, M, 1, PackedByteArray([1]), 1, NetLink.CH_EVENT, true)).is_equal(NOW_MS + int(LAG_MS))
	assert_bool(q.pop_due(NOW_MS + int(LAG_MS) - 1)).is_false()
	assert_bool(q.pop_due(NOW_MS + int(LAG_MS))).is_true()
	assert_that(q.popped_method).is_equal(M)
	assert_int(q.popped_to).is_equal(1)
	assert_int(q.pending()).is_equal(0)


func test_fake_queue_keeps_reliable_order_per_channel_under_jitter() -> void:
	var q := FakeNetQueue.new()
	q.configure(LAG_MS, JITTER_MS, 0.0, SEED)
	var last: int = 0
	var unordered_seen: bool = false
	var last_unreliable: int = 0
	for i: int in MSGS:
		var at: int = q.push(NOW_MS + i, M, 1, i, 1, NetLink.CH_EVENT, true)
		assert_int(at).is_greater_equal(last)
		last = at
		var u: int = q.push(NOW_MS + i, &"rpc_snapshot", 1, i, 1, NetLink.CH_SNAPSHOT, false)
		unordered_seen = unordered_seen or u < last_unreliable
		last_unreliable = u
	# The jitter does reorder unreliable messages, so the reliable order above is the queue's doing.
	assert_bool(unordered_seen).is_true()


func test_fake_queue_reliable_order_is_per_channel() -> void:
	var q := FakeNetQueue.new()
	q.configure(LAG_MS, 0.0, 0.0, SEED)
	var late: int = q.push(NOW_MS + 500, &"rpc_race_config", 1, 0, 1, NetLink.CH_CONTROL, true)
	var ev: int = q.push(NOW_MS, M, 1, 0, 1, NetLink.CH_EVENT, true)
	assert_int(ev).is_less(late)


func test_fake_loss_drops_only_droppable_messages() -> void:
	var q := FakeNetQueue.new()
	q.configure(0.0, 0.0, 100.0, SEED)
	assert_bool(q.has_delay()).is_false()
	assert_bool(q.admit(true)).is_false()
	assert_bool(q.admit(false)).is_true()
	q.configure(0.0, 0.0, 0.0, SEED)
	assert_bool(q.admit(true)).is_true()


func test_fake_queue_is_deterministic_for_a_seed() -> void:
	var a := FakeNetQueue.new()
	var b := FakeNetQueue.new()
	a.configure(LAG_MS, JITTER_MS, 50.0, SEED)
	b.configure(LAG_MS, JITTER_MS, 50.0, SEED)
	var kept: int = 0
	for i: int in MSGS:
		var ka: bool = a.admit(true)
		assert_bool(b.admit(true)).is_equal(ka)
		kept += 1 if ka else 0
		assert_int(a.push(NOW_MS, M, 1, i, 1, NetLink.CH_SNAPSHOT, false)) \
				.is_equal(b.push(NOW_MS, M, 1, i, 1, NetLink.CH_SNAPSHOT, false))
	assert_int(kept).is_between(1, MSGS - 1)


# --- NetConfig fields and ranges (owner decision 2026-12-05) -------------------------------------------------------------

func test_new_net_config_fields_default_to_the_adr_values_and_are_valid() -> void:
	var cfg := NetConfig.new()
	assert_float(cfg.race_ready_timeout).is_equal(ADR_RACE_READY_TIMEOUT)
	assert_float(cfg.race_epoch_lead).is_equal(ADR_RACE_EPOCH_LEAD)
	assert_int(cfg.max_tick_skew).is_equal(ADR_MAX_TICK_SKEW)
	assert_array(Array(cfg.validation_errors(0.0))).is_empty()


func test_core_tres_carries_the_new_fields_and_the_frozen_tres_does_not() -> void:
	var core: NetConfig = load(CORE_TRES) as NetConfig
	assert_float(core.race_ready_timeout).is_equal(ADR_RACE_READY_TIMEOUT)
	assert_float(core.race_epoch_lead).is_equal(ADR_RACE_EPOCH_LEAD)
	assert_int(core.max_tick_skew).is_equal(ADR_MAX_TICK_SKEW)
	var core_text: String = FileAccess.get_file_as_string(CORE_TRES)
	var frozen_text: String = FileAccess.get_file_as_string(FROZEN_TRES)
	for field: String in ["race_ready_timeout", "race_epoch_lead", "max_tick_skew"]:
		assert_bool(core_text.contains("\n%s = " % field)).override_failure_message("core lacks " + field).is_true()
		assert_bool(frozen_text.contains(field)).override_failure_message("frozen has " + field).is_false()


func test_race_ready_timeout_range_is_3_to_60_inclusive() -> void:
	var cfg := NetConfig.new()
	for v: float in [3.0, 60.0]:
		cfg.race_ready_timeout = v
		assert_array(Array(cfg.validation_errors(0.0))).override_failure_message("valid %s" % v).is_empty()
	for v: float in [3.0 - STEP, 60.0 + STEP, NAN, INF]:
		cfg.race_ready_timeout = v
		assert_int(cfg.validation_errors(0.0).size()).override_failure_message("invalid %s" % v).is_equal(1)


func test_max_tick_skew_range_is_30_to_600_inclusive() -> void:
	var cfg := NetConfig.new()
	for v: int in [30, 600]:
		cfg.max_tick_skew = v
		assert_array(Array(cfg.validation_errors(0.0))).is_empty()
	for v: int in [29, 601, 0, -1]:
		cfg.max_tick_skew = v
		assert_int(cfg.validation_errors(0.0).size()).override_failure_message("invalid %d" % v).is_equal(1)


func test_race_epoch_lead_must_cover_two_round_trips_plus_0_2_s() -> void:
	var cfg := NetConfig.new()
	assert_bool(cfg.race_epoch_lead_valid(RTT_OK)).is_true()
	assert_bool(cfg.race_epoch_lead_valid(RTT_TOO_HIGH)).is_false()
	cfg.race_epoch_lead = 2.0 * RTT_OK + 0.2
	assert_bool(cfg.race_epoch_lead_valid(RTT_OK)).is_true()
	cfg.race_epoch_lead = 2.0 * RTT_OK + 0.2 - STEP
	assert_bool(cfg.race_epoch_lead_valid(RTT_OK)).is_false()
	cfg.race_epoch_lead = 0.2 - STEP
	assert_int(cfg.validation_errors(0.0).size()).is_equal(1)
	cfg.race_epoch_lead = NAN
	assert_bool(cfg.race_epoch_lead_valid(0.0)).is_false()


# --- NetMetrics additions (story 047 review) -------------------------------------------------------------------------------

func test_bytes_are_counted_per_method_with_the_v5_datagram_overhead() -> void:
	var m := NetMetrics.new(NetConfig.new(), TICK_DT, _ignore)
	m.record_bytes_out(NetLink.M_SNAPSHOT, CLIENT_PACKET)
	m.record_bytes_out(NetLink.M_EVENT, BUMP_SIZE)
	m.record_bytes_in(NetLink.M_EVENT, BUMP_SIZE)
	assert_int(NetMetrics.DATAGRAM_OVERHEAD).is_equal(OVERHEAD)
	assert_int(m.bytes_out_of(NetLink.M_SNAPSHOT)).is_equal(CLIENT_PACKET + OVERHEAD)
	assert_int(m.bytes_out).is_equal(CLIENT_PACKET + BUMP_SIZE + 2 * OVERHEAD)
	assert_int(m.bytes_in_of(NetLink.M_EVENT)).is_equal(BUMP_SIZE + OVERHEAD)
	assert_int(m.bytes_in_of(NetLink.M_SNAPSHOT)).is_equal(0)


func test_stale_frames_are_counted_apart_from_posed_frames() -> void:
	var m := NetMetrics.new(NetConfig.new(), TICK_DT, _ignore)
	m.record_frame(RemoteKartView.SampleState.STALE)
	m.record_frame(RemoteKartView.SampleState.STALE)
	m.record_frame(RemoteKartView.SampleState.INTERPOLATED)
	m.record_frame(RemoteKartView.SampleState.EMPTY)
	assert_int(m.stale_frames).is_equal(2)
	assert_int(m.frames).is_equal(1)


func test_close_window_gives_one_csv_row_and_starts_a_new_window() -> void:
	var m := NetMetrics.new(NetConfig.new(), TICK_DT, _ignore)
	m.record_frame(RemoteKartView.SampleState.STALE)
	m.record_frame(RemoteKartView.SampleState.EXTRAPOLATED)
	m.record_frame(RemoteKartView.SampleState.INTERPOLATED)
	m.record_bytes_out(NetLink.M_SNAPSHOT, 983)
	m.note_anomaly(HostAggregator.RECORD_NOT_OWNED, 0.0)
	var row: PackedStringArray = m.close_window().split(",")
	var cols: PackedStringArray = NetMetrics.CSV_COLUMNS.split(",")
	assert_int(row.size()).is_equal(cols.size())
	assert_str(row[cols.find("extrap_pct")]).is_equal("50.0")
	assert_str(row[cols.find("kb_out")]).is_equal("1.0")
	assert_str(row[cols.find("stale_frames")]).is_equal("1")
	assert_str(row[cols.find("anomalies")]).is_equal("1")
	var next: PackedStringArray = m.close_window().split(",")
	assert_str(next[cols.find("stale_frames")]).is_equal("0")
	assert_str(next[cols.find("kb_out")]).is_equal("0.0")


func test_summary_line_carries_the_race_totals() -> void:
	var m := NetMetrics.new(NetConfig.new(), TICK_DT, _ignore)
	m.record_frame(RemoteKartView.SampleState.STALE)
	m.record_bytes_in(NetLink.M_SNAPSHOT, 1024 - OVERHEAD)
	m.note_anomaly(HostAggregator.EVENT_NOT_OWNED, 0.0)
	var line: String = m.summary_line("client", 7, 1.0)
	assert_str(line).starts_with("[net-summary] role=client peer=7")
	assert_str(line).contains("stale_frames=1")
	assert_str(line).contains("anomalies=1")
	assert_str(line).contains("kb_in/s=1.00")


func test_reset_starts_from_zero_totals() -> void:
	# Arrange
	var cfg := NetConfig.new()
	var m := NetMetrics.new(cfg, TICK_DT, _ignore)
	m.record_bytes_out(NetLink.M_SNAPSHOT, CLIENT_PACKET)
	m.record_bytes_in(NetLink.M_EVENT, BUMP_SIZE)
	m.record_arrival(7, 0.25)
	m.record_rtt(0.125)
	m.record_frame(RemoteKartView.SampleState.STALE)
	m.note_decode_failure()
	m.note_anomaly(HostAggregator.RECORD_NOT_OWNED, 0.0)
	# Act
	m.reset()
	# Assert
	assert_int(m.bytes_out + m.bytes_in + m.snapshots + m.stale_frames + m.decode_failures).is_equal(0)
	assert_int(m.bytes_out_of(NetLink.M_SNAPSHOT) + m.bytes_in_of(NetLink.M_EVENT)).is_equal(0)
	assert_int(m.anomaly_count(HostAggregator.RECORD_NOT_OWNED)).is_equal(0)
	assert_float(m.rtt_max).is_equal(0.0)
	assert_float(m.rtt).is_equal(0.0)
	assert_float(m.view_delay).is_equal(cfg.view_delay_min)
	var row: PackedStringArray = m.close_window().split(",")
	var cols: PackedStringArray = NetMetrics.CSV_COLUMNS.split(",")
	assert_str(row[cols.find("kb_out")]).is_equal("0.0")
	assert_str(row[cols.find("anomalies")]).is_equal("0")
	m.record_rtt(0.0625)
	assert_float(m.rtt).is_equal(0.0625)


func _ignore(_line: String) -> void:
	pass
