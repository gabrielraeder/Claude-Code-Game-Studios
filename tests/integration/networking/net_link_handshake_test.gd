extends GdUnitTestSuite
## Core-rebuild story 048, ADR-0006 Validation 8 (first item) and Migration Plan step 2: two NetLinks (two ENet peers) on
## localhost in this process, each with its own SceneMultiplayer. A v10 handshake with v10 passes; the constant v9 packet
## is refused. NetLink sends snapshots on channel 1 unreliable ordered and events on channel 2 reliable with
## server_relay = false; the host ORs held events, drops and logs a record or BUMP from a non-owning peer, routes an owned
## BUMP to its owner; the fake-network queue holds messages until due; peer left forgets the peer; race end flushes the
## anomaly log; bytes are counted at the send sites.
##
## Ports: UDP 24691-24699 and 25691-25693, one per test (the debugger takes TCP 24690; 24680 is never used). Waits poll frames up to
## WAIT_MS of real time for an event, never assert a duration. Every link is closed and freed after its test; the
## tests start no process.

const PORT_HANDSHAKE: int = 24691
const PORT_V9: int = 24692
const PORT_ROUTING: int = 24693
const PORT_FAKE_NET: int = 24694
const PORT_PEER_LEFT: int = 24695
const PORT_CLOCK: int = 24696
const PORT_RACE_END: int = 24697
const PORT_BAD_CONFIG: int = 24698
const PORT_RELAY: int = 24699
## Revise ports: three links (host + 2 clients), the metrics reset and the epoch-lead warning.
const PORT_THREE: int = 25691
const PORT_RESET: int = 25692
const PORT_EPOCH: int = 25693
const SLOT_CLIENT_B: int = 3
## An rtt_max past the race_epoch_lead bound (2 x 0.5 + 0.2 > 1.0), and a smaller round trip.
const RTT_LONG: float = 0.5
const RTT_SHORT: float = 0.125
const LOCALHOST: String = "127.0.0.1"
const WAIT_MS: int = 5000
## Frames the fake-lag test lets pass with the fake clock stopped.
const HOLD_FRAMES: int = 30
## "DWKR" then 9 as s32 LE: the frozen game's handshake packet (ADR-0006 Validation 8).
const V9_PACKET: PackedByteArray = [0x44, 0x57, 0x4B, 0x52, 9, 0, 0, 0]
const SLOT_HOST: int = 0
const SLOT_BOT: int = 1
const SLOT_CLIENT: int = 2
const TARGET: int = 600
const TICK_1: int = 590
const TICK_2: int = 592
const EV_BUMPED: int = 16
const EV_BIT0: int = 1
const OVERHEAD: int = 41
const FAKE_LAG_MS: float = 100.0
const FAKE_START_USEC: int = 1000000000
const FAKE_STEP_USEC: int = 200000
## A ping interval long enough that no ping fires during a test after the first (tests that do not test the clock).
const QUIET_PING_INTERVAL: float = 1000.0
const FAST_PING_INTERVAL: float = 0.05
## A peer the view-delay check gives a large lateness to, seconds.
const LATE_HIGH: float = 0.3

var _host: NetLink
var _client: NetLink
var _lines: PackedStringArray = PackedStringArray()
var _fake_usec: int = FAKE_START_USEC
var _events_on_host: Array[PackedByteArray] = []
var _packets_on_client: Array[PackedByteArray] = []
var _failed_version: int = 0
var _refused: Array = []
var _left: Array = []
var _config_received: RaceConfig = null
var _client_b: NetLink = null


func before_test() -> void:
	_lines = PackedStringArray()
	_fake_usec = FAKE_START_USEC
	_events_on_host.clear()
	_packets_on_client.clear()
	_failed_version = 0
	_refused.clear()
	_left.clear()
	_config_received = null
	_client_b = null
	_host = NetLink.new()
	_host.name = "HostLink"
	_host.log_line = _capture
	_client = NetLink.new()
	_client.name = "ClientLink"
	_client.log_line = _capture
	add_child(_host)
	add_child(_client)
	_host.event_received.connect(_on_host_event)
	_host.peer_refused.connect(_on_refused)
	_host.peer_left.connect(_on_left)
	_client.snapshot_packet.connect(_on_client_packet)
	_client.handshake_failed.connect(_on_handshake_failed)
	_client.race_config_received.connect(_on_race_config)


func after_test() -> void:
	for link: NetLink in [_client_b, _client, _host]:
		if link != null and is_instance_valid(link):
			link.close()
			remove_child(link)
			link.free()


func _capture(line: String) -> void:
	_lines.append(line)


func _logged(text: String) -> bool:
	for line: String in _lines:
		if line.contains(text):
			return true
	return false


func _on_host_event(bytes: PackedByteArray, _from: int) -> void:
	_events_on_host.append(bytes)


func _on_client_packet(bytes: PackedByteArray, _from: int) -> void:
	_packets_on_client.append(bytes)


func _on_handshake_failed(v: int) -> void:
	_failed_version = v


func _on_refused(peer: int, version: int) -> void:
	_refused.append([peer, version])


func _on_left(peer: int, slots: PackedByteArray) -> void:
	_left.append([peer, Array(slots)])


func _on_race_config(cfg: RaceConfig) -> void:
	_config_received = cfg


func _fake_clock() -> int:
	return _fake_usec


func _cfg(port: int) -> NetConfig:
	var cfg: NetConfig = (load("res://assets/data/core/net_config.tres") as NetConfig).duplicate()
	cfg.port = port
	cfg.ping_interval = QUIET_PING_INTERVAL
	return cfg


## Polls frames until cond is true or WAIT_MS of real time passed; returns cond's last value.
func _wait(cond: Callable) -> bool:
	var start: int = Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - start > WAIT_MS:
			return false
		await get_tree().process_frame
	return true


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _connect(port: int) -> bool:
	var cfg: NetConfig = _cfg(port)
	assert_int(_host.host(cfg)).is_equal(OK)
	assert_int(_client.join(LOCALHOST, cfg)).is_equal(OK)
	return await _wait(func() -> bool: return _client.is_connected_to_host() and _host.peers().size() == 1)


func _race_config(client_peer: int) -> RaceConfig:
	var rc := RaceConfig.new()
	rc.track_key = "test_track"
	rc.source_sha256 = "0".repeat(64)
	rc.bake_key = "0".repeat(64)
	rc.laps = 3
	var owners: Array[int] = [HostAggregator.HOST_PEER, HostAggregator.HOST_PEER, client_peer]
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
	return r


func _packet(r: NetKartRecord) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	assert_int(SnapshotCodec.write_record(buf, SnapshotCodec.write_header(buf, 1), r)).is_greater(0)
	return buf


func _bump(to_slot: int, from_slot: int, tick: int) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(NetEventCodec.size_of(NetEventCodec.Kind.BUMP))
	assert_bool(NetEventCodec.encode_bump(buf, to_slot, from_slot, tick, Vector3.RIGHT, 1.0)).is_true()
	return buf


## Connects and starts a race whose slot 2 the client owns; true when the client got the config.
func _connect_and_start(port: int) -> bool:
	if not await _connect(port):
		return false
	_host.target_tick = TARGET
	assert_bool(_host.start_race(_race_config(_client.my_id()))).is_true()
	return await _wait(func() -> bool: return _config_received != null)


# --- AC Handshake (Validation 8) -------------------------------------------------------------------------------------------

func test_v10_client_and_v10_host_pass_the_handshake() -> void:
	# Act
	var ok: bool = await _connect(PORT_HANDSHAKE)
	# Assert
	assert_bool(ok).is_true()
	assert_array(Array(_host.peers())).is_equal([_client.my_id()])
	assert_array(Array(_client.peers())).is_equal([HostAggregator.HOST_PEER])
	assert_int(_failed_version).is_equal(0)
	assert_array(_refused).is_empty()


func test_the_constant_v9_packet_is_refused_with_a_message_on_both_sides() -> void:
	# Arrange: the client advertises 9, so its handshake is exactly the frozen game's constant packet
	assert_array(Array(HandshakeCodec.encode(9))).is_equal(Array(V9_PACKET))
	_client.advertised_version = 9
	var cfg: NetConfig = _cfg(PORT_V9)
	assert_int(_host.host(cfg)).is_equal(OK)
	assert_int(_client.join(LOCALHOST, cfg)).is_equal(OK)
	# Act
	var failed: bool = await _wait(func() -> bool: return _failed_version != 0 and not _refused.is_empty())
	# Assert
	assert_bool(failed).is_true()
	assert_int(_failed_version).is_equal(SnapshotCodec.VERSION)
	assert_int(int(_refused[0][1])).is_equal(9)
	assert_bool(_logged("it runs version 9, this host 10")).is_true()
	assert_bool(_logged("version check failed: host 10, this build 9")).is_true()
	await _frames(HOLD_FRAMES)
	assert_array(Array(_host.peers())).is_empty()
	assert_bool(_client.is_connected_to_host()).is_false()


# --- AC NetLink: channels, server_relay ------------------------------------------------------------------------------------

func test_snapshots_use_channel_1_unreliable_ordered_and_events_channel_2_reliable() -> void:
	# Arrange
	var rpc: Dictionary = {}
	var raw: Dictionary = (NetLink as Script).get_rpc_config()
	for k: Variant in raw:
		rpc[StringName(str(k))] = raw[k]
	# Assert
	assert_int(int(rpc[NetLink.M_SNAPSHOT]["channel"])).is_equal(NetLink.CH_SNAPSHOT)
	assert_int(int(rpc[NetLink.M_SNAPSHOT]["transfer_mode"])).is_equal(MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED)
	assert_int(int(rpc[NetLink.M_EVENT]["channel"])).is_equal(NetLink.CH_EVENT)
	assert_int(int(rpc[NetLink.M_EVENT]["transfer_mode"])).is_equal(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	for m: StringName in [NetLink.M_RACE_CONFIG, NetLink.M_PEER_LEFT]:
		assert_int(int(rpc[m]["channel"])).is_equal(NetLink.CH_CONTROL)
		assert_int(int(rpc[m]["transfer_mode"])).is_equal(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	for m: StringName in [NetLink.M_PING, NetLink.M_PONG]:
		assert_int(int(rpc[m]["channel"])).is_equal(NetLink.CH_CONTROL)
		assert_int(int(rpc[m]["transfer_mode"])).is_equal(MultiplayerPeer.TRANSFER_MODE_UNRELIABLE)


func test_server_relay_is_false_on_host_and_client() -> void:
	# Act
	var ok: bool = await _connect(PORT_RELAY)
	# Assert
	assert_bool(ok).is_true()
	assert_bool((_host.multiplayer as SceneMultiplayer).server_relay).is_false()
	assert_bool((_client.multiplayer as SceneMultiplayer).server_relay).is_false()
	assert_object(_host.multiplayer).is_not_same(_client.multiplayer)


# --- AC Aggregation and ownership over ENet (Validation 5) ----------------------------------------------------------------

func test_records_and_bumps_over_enet_are_merged_routed_or_dropped_and_logged() -> void:
	# Arrange
	assert_bool(await _connect_and_start(PORT_ROUTING)).is_true()
	# Act: a record of the host's slot (not owned), then two owned records; a BUMP claiming the host's kart hit, then
	# an owned one onto the bot (ordered channels: the dropped ones arrive first)
	_client.send_snapshots(_packet(_rec(SLOT_HOST, TICK_1, 0)), HostAggregator.HOST_PEER)
	_client.send_snapshots(_packet(_rec(SLOT_CLIENT, TICK_1, EV_BUMPED)), HostAggregator.HOST_PEER)
	_client.send_snapshots(_packet(_rec(SLOT_CLIENT, TICK_2, EV_BIT0)), HostAggregator.HOST_PEER)
	_client.send_event(_bump(SLOT_CLIENT, SLOT_HOST, TICK_1), HostAggregator.HOST_PEER)
	_client.send_event(_bump(SLOT_BOT, SLOT_CLIENT, TICK_1), HostAggregator.HOST_PEER)
	var arrived: bool = await _wait(func() -> bool:
		var held: NetKartRecord = _host.aggregator.held_record(SLOT_CLIENT)
		return held != null and held.tick == TICK_2 and _events_on_host.size() == 1)
	# Assert: OR on replace, ownership drops logged, the owned BUMP reached the host (owner of the bot)
	assert_bool(arrived).is_true()
	assert_int(_host.aggregator.held_record(SLOT_CLIENT).events).is_equal(EV_BUMPED | EV_BIT0)
	assert_object(_host.aggregator.held_record(SLOT_HOST)).is_null()
	assert_int(_host.metrics.anomaly_count(HostAggregator.RECORD_NOT_OWNED)).is_equal(1)
	assert_int(_host.metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED)).is_equal(1)
	assert_bool(_logged(String(HostAggregator.RECORD_NOT_OWNED))).is_true()
	assert_bool(_logged(String(HostAggregator.EVENT_NOT_OWNED))).is_true()
	assert_int(NetEventCodec.owner_slot(_events_on_host[0])).is_equal(SLOT_CLIENT)
	# Bytes counted at the send sites and per received RPC (payload + 41)
	var bump_bytes: int = NetEventCodec.size_of(NetEventCodec.Kind.BUMP) + OVERHEAD
	assert_int(_client.metrics.bytes_out_of(NetLink.M_EVENT)).is_equal(2 * bump_bytes)
	assert_int(_host.metrics.bytes_in_of(NetLink.M_EVENT)).is_equal(2 * bump_bytes)
	assert_int(_client.metrics.bytes_out_of(NetLink.M_SNAPSHOT)).is_equal(3 * (SnapshotCodec.packet_size(1) + OVERHEAD))
	# The host's send tick: its own kart goes to the client, the client's own slot never does
	assert_int(_host.send_host_snapshots([_rec(SLOT_HOST, TARGET, 0)] as Array[NetKartRecord])).is_equal(1)
	assert_bool(await _wait(func() -> bool: return _packets_on_client.size() == 1)).is_true()
	assert_int(SnapshotCodec.read_header(_packets_on_client[0])).is_equal(1)
	var got := NetKartRecord.new()
	assert_bool(SnapshotCodec.read_record(_packets_on_client[0], SnapshotCodec.HEADER_SIZE, got)).is_true()
	assert_int(got.slot).is_equal(SLOT_HOST)
	assert_int(_host.aggregator.held_count()).is_equal(0)


# --- AC NetLink: fake-network queue ---------------------------------------------------------------------------------------

func test_fake_lag_holds_an_event_until_due_and_fake_loss_drops_only_snapshots() -> void:
	# Arrange
	assert_bool(await _connect_and_start(PORT_FAKE_NET)).is_true()
	_client.now_usec = _fake_clock
	_client.set_fake_network(FAKE_LAG_MS, 0.0, 0.0, 1)
	# Act: frames pass, the fake clock does not
	_client.send_event(_bump(SLOT_BOT, SLOT_CLIENT, TICK_1), HostAggregator.HOST_PEER)
	await _frames(HOLD_FRAMES)
	# Assert
	assert_int(_events_on_host.size()).is_equal(0)
	assert_int(_client.metrics.bytes_out_of(NetLink.M_EVENT)).is_equal(0)
	_fake_usec += FAKE_STEP_USEC
	assert_bool(await _wait(func() -> bool: return _events_on_host.size() == 1)).is_true()
	# Act: 100% loss, no lag: the snapshot is never sent, the reliable event is
	_client.set_fake_network(0.0, 0.0, 100.0, 1)
	_client.send_snapshots(_packet(_rec(SLOT_CLIENT, TICK_2, 0)), HostAggregator.HOST_PEER)
	_client.send_event(_bump(SLOT_BOT, SLOT_CLIENT, TICK_2), HostAggregator.HOST_PEER)
	assert_bool(await _wait(func() -> bool: return _events_on_host.size() == 2)).is_true()
	await _frames(HOLD_FRAMES)
	assert_int(_client.metrics.bytes_out_of(NetLink.M_SNAPSHOT)).is_equal(0)
	assert_object(_host.aggregator.held_record(SLOT_CLIENT)).is_null()


# --- Story 047 review: peer left, clock, race end -----------------------------------------------------------------------

func test_a_client_leaving_is_forgotten_by_metrics_and_its_slots_go_stale() -> void:
	# Arrange
	assert_bool(await _connect_and_start(PORT_PEER_LEFT)).is_true()
	var cfg: NetConfig = _cfg(PORT_PEER_LEFT)
	_host.remote_set = RemoteKartSet.new(PackedInt32Array([SLOT_CLIENT]), cfg.snapshot_buffer_size,
			cfg.max_extrapolation, cfg.contact_extrapolation_max, NetLink.SIM_DT)
	var client_id: int = _client.my_id()
	_client.send_snapshots(_packet(_rec(SLOT_CLIENT, TICK_1, EV_BUMPED)), HostAggregator.HOST_PEER)
	assert_bool(await _wait(func() -> bool: return _host.aggregator.held_count() == 1)).is_true()
	_host.metrics.record_arrival(client_id, LATE_HIGH)
	assert_float(_host.metrics.view_delay).is_greater(cfg.view_delay_min)
	# Act
	_client.close()
	var left: bool = await _wait(func() -> bool: return not _left.is_empty())
	# Assert
	assert_bool(left).is_true()
	assert_array(_left[0]).is_equal([client_id, [SLOT_CLIENT]])
	assert_float(_host.metrics.view_delay).is_equal(cfg.view_delay_min)
	assert_bool(_host.remote_set.view_for_slot(SLOT_CLIENT).is_stale()).is_true()
	# Its last record is not forwarded on the next send tick, and it is no longer a live peer
	assert_int(_host.aggregator.held_count()).is_equal(0)
	assert_array(Array(_host.peers())).is_empty()


func test_ping_and_pong_feed_the_clients_clock_and_rtt() -> void:
	# Arrange
	var cfg: NetConfig = _cfg(PORT_CLOCK)
	cfg.ping_interval = FAST_PING_INTERVAL
	assert_int(_host.host(cfg)).is_equal(OK)
	assert_int(_client.join(LOCALHOST, cfg)).is_equal(OK)
	# Act
	var synced: bool = await _wait(func() -> bool: return _client.clock != null and _client.clock.sample_count() >= 2)
	# Assert
	assert_bool(synced).is_true()
	assert_float(_client.metrics.rtt_max).is_greater(0.0)
	assert_int(_host.metrics.bytes_in_of(NetLink.M_PING)).is_greater_equal(2 * (NetLink.PING_PAYLOAD + OVERHEAD))
	assert_object(_host.clock).is_null()


func test_end_race_flushes_suppressed_anomalies_and_logs_the_summary() -> void:
	# Arrange: two anomalies inside one interval (the second suppressed), at fake times
	_host.now_usec = _fake_clock
	assert_int(_host.host(_cfg(PORT_RACE_END))).is_equal(OK)
	_host.metrics.note_anomaly(HostAggregator.RECORD_NOT_OWNED, float(_fake_usec) / NetLink.USEC_PER_SEC)
	_host.metrics.note_anomaly(HostAggregator.RECORD_NOT_OWNED, float(_fake_usec) / NetLink.USEC_PER_SEC)
	_lines.clear()
	_fake_usec += 2 * FAKE_STEP_USEC * 5
	# Act
	var line: String = _host.end_race(60.0)
	# Assert
	assert_bool(_logged("[net-anomaly] record_not_owned count=1")).is_true()
	assert_str(line).starts_with("[net-summary] role=host peer=1")
	assert_bool(_logged("[net-summary]")).is_true()


func test_an_invalid_config_is_refused_before_any_socket_opens() -> void:
	# Arrange
	var cfg: NetConfig = _cfg(PORT_BAD_CONFIG)
	cfg.max_tick_skew = NetConfig.MAX_TICK_SKEW_MIN - 1
	# Act / Assert
	assert_int(_host.host(cfg)).is_equal(ERR_INVALID_PARAMETER)
	assert_int(_client.join(LOCALHOST, cfg)).is_equal(ERR_INVALID_PARAMETER)
	assert_bool(_host.is_active()).is_false()


# --- Revise (2026-12-05) ----------------------------------------------------------------------------------------------

func test_with_two_clients_a_bump_reaches_only_its_victim_and_other_events_everyone_but_the_sender() -> void:
	# Arrange: host, client A (slot 2), client B (slot 3)
	_client_b = NetLink.new()
	_client_b.name = "ClientLinkB"
	_client_b.log_line = _capture
	add_child(_client_b)
	var on_a: Array[PackedByteArray] = []
	var on_b: Array[PackedByteArray] = []
	_client.event_received.connect(func(b: PackedByteArray, _f: int) -> void: on_a.append(b))
	_client_b.event_received.connect(func(b: PackedByteArray, _f: int) -> void: on_b.append(b))
	var cfg: NetConfig = _cfg(PORT_THREE)
	assert_int(_host.host(cfg)).is_equal(OK)
	assert_int(_client.join(LOCALHOST, cfg)).is_equal(OK)
	assert_int(_client_b.join(LOCALHOST, cfg)).is_equal(OK)
	assert_bool(await _wait(func() -> bool: return (_host.peers().size() == 2 and _client.is_connected_to_host()
			and _client_b.is_connected_to_host()))).is_true()
	var rc: RaceConfig = _race_config(_client.my_id())
	var row := RaceSlot.new()
	row.slot = SLOT_CLIENT_B
	row.owner_peer = _client_b.my_id()
	rc.slots.append(row)
	_host.target_tick = TARGET
	assert_bool(_host.start_race(rc)).is_true()
	var item := PackedByteArray()
	item.resize(NetEventCodec.size_of(NetEventCodec.Kind.ITEM_HIT))
	assert_bool(NetEventCodec.encode_item_hit(item, 5, SLOT_CLIENT, false, TICK_1, 2)).is_true()
	var hazard := PackedByteArray()
	hazard.resize(NetEventCodec.size_of(NetEventCodec.Kind.HAZARD_HIT))
	assert_bool(NetEventCodec.encode_hazard_hit(hazard, SLOT_CLIENT, 77, 1, TICK_1)).is_true()
	var finish := PackedByteArray()
	finish.resize(NetEventCodec.size_of(NetEventCodec.Kind.FINISH))
	assert_bool(NetEventCodec.encode_finish(finish, SLOT_CLIENT, 61.5)).is_true()
	# Act: A bumps B's kart, then reports an item hit, a hazard hit and its finish
	_client.send_event(_bump(SLOT_CLIENT_B, SLOT_CLIENT, TICK_1), HostAggregator.HOST_PEER)
	for ev: PackedByteArray in [item, hazard, finish]:
		_client.send_event(ev, HostAggregator.HOST_PEER)
	var arrived: bool = await _wait(func() -> bool: return on_b.size() == 4 and _events_on_host.size() == 3)
	await _frames(HOLD_FRAMES)
	# Assert: B got all four (the BUMP first), the host the three broadcast kinds only, A nothing back
	assert_bool(arrived).is_true()
	assert_int(on_b.size()).is_equal(4)
	assert_int(NetEventCodec.kind_of(on_b[0])).is_equal(NetEventCodec.Kind.BUMP)
	assert_int(_events_on_host.size()).is_equal(3)
	for ev: PackedByteArray in _events_on_host:
		assert_int(NetEventCodec.kind_of(ev)).is_not_equal(NetEventCodec.Kind.BUMP)
	assert_int(on_a.size()).is_equal(0)


func test_a_new_race_and_a_new_session_start_metrics_from_zero() -> void:
	# Arrange: traffic and an anomaly in the first race
	assert_bool(await _connect_and_start(PORT_RESET)).is_true()
	_client.send_event(_bump(SLOT_CLIENT, SLOT_HOST, TICK_1), HostAggregator.HOST_PEER)
	_client.send_snapshots(_packet(_rec(SLOT_CLIENT, TICK_1, 0)), HostAggregator.HOST_PEER)
	assert_bool(await _wait(func() -> bool: return (_host.metrics.bytes_in_of(NetLink.M_SNAPSHOT) > 0
			and _host.metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED) == 1))).is_true()
	_host.metrics.record_rtt(RTT_SHORT)
	# Act: a second race
	assert_bool(_host.start_race(_race_config(_client.my_id()))).is_true()
	# Assert: only the new race's own config send is counted
	assert_int(_host.metrics.bytes_in).is_equal(0)
	assert_int(_host.metrics.bytes_out).is_equal(_host.metrics.bytes_out_of(NetLink.M_RACE_CONFIG))
	assert_int(_host.metrics.bytes_in_of(NetLink.M_SNAPSHOT)).is_equal(0)
	assert_int(_host.metrics.anomaly_count(HostAggregator.EVENT_NOT_OWNED)).is_equal(0)
	assert_float(_host.metrics.rtt_max).is_equal(0.0)
	# Act: a new session on the same link and metrics
	_host.metrics.record_bytes_out(NetLink.M_EVENT, 1)
	_host.metrics.snapshots = 3
	assert_int(_host.host(_cfg(PORT_RESET))).is_equal(OK)
	# Assert
	assert_int(_host.metrics.bytes_out + _host.metrics.snapshots).is_equal(0)


func test_start_race_warns_when_race_epoch_lead_is_short_for_the_measured_rtt() -> void:
	# Arrange
	assert_int(_host.host(_cfg(PORT_EPOCH))).is_equal(OK)
	_host.metrics.record_rtt(RTT_LONG)
	# Act
	assert_bool(_host.start_race(_race_config(2))).is_true()
	# Assert: warned, not refused
	assert_bool(_logged("race_epoch_lead")).is_true()
	assert_object(_host.aggregator.race_config).is_not_null()
	# Act: a round trip the lead covers
	_lines.clear()
	_host.metrics.record_rtt(RTT_SHORT)
	assert_bool(_host.start_race(_race_config(2))).is_true()
	# Assert
	assert_bool(_logged("race_epoch_lead")).is_false()
