class_name NetLink
extends Node
## The new core's network link (ADR-0006 sections 1, 4, 5, 9, 10, Migration Plan step 2; core-rebuild story 048): the
## only networking Node. It owns its own SceneMultiplayer (server_relay = false), the version handshake, the RPCs and
## the host's routing; the codecs, [HostAggregator], [ClockSync] and [NetMetrics] do the work. Host, join, the version
## handshake and the fake-network queue are ported from the frozen session (reference only, never referenced here).
##
## Channels (ADR-0006 section 4): snapshots `unreliable_ordered` on channel 1, gameplay events `reliable` on channel 2,
## control (race config, peer left) `reliable` and the clock ping/pong `unreliable` on channel 0. With server_relay
## false, a client only ever talks to the host (peer 1); the host routes: client records go through [HostAggregator]
## (ownership, tick skew, event OR on replace) and are forwarded on the next send tick ([method send_host_snapshots]);
## client events are checked per kind and sent to the owner of a BUMP's victim, or to everyone.
##
## Handshake (ADR-0006 section 1): before any RPC the client sends [method HandshakeCodec.encode] of
## [member advertised_version] through SceneMultiplayer authentication. The host answers with its own version and
## completes the handshake only on an exact match; on a mismatch it answers, logs the refusal, emits [signal peer_refused]
## and drops the peer once the answer is delivered. A client whose host answers another version emits
## [signal handshake_failed]. A peer that never sends a handshake is dropped by the engine after NetConfig.auth_timeout.
##
## Each NetLink installs its own SceneMultiplayer for its node path ([method SceneTree.set_multiplayer]), so two links
## (a host and a client) can run in one process, as the integration tests do; RPCs address the link as ".".
##
## Clock (ADR-0006 section 7): the host's session time is its monotonic clock since [method host]. A client pings every
## NetConfig.ping_interval with t0; the host's pong carries t0, t1 (receive) and t2 (send); the client feeds
## [member clock] and records the round trip in [member metrics]. The client steps the clock each frame.
##
## Metrics (ADR-0006 section 9): outgoing bytes are counted where an RPC is actually sent (after the fake loss and
## queue), incoming bytes in each RPC handler from the payload size, both + NetMetrics.DATAGRAM_OVERHEAD. On peer left
## the peer is forgotten by [member metrics] (it no longer sets the view delay) and its slots in [member remote_set] are
## marked STALE. [method end_race] flushes the suppressed anomaly counts and logs the [net-summary] line.
##
## Sessions and races: [member metrics] is reset on [method host] / [method join] and at each race start (the host's
## [method start_race], a client's received race config). [method start_race] also checks NetConfig.race_epoch_lead
## against the measured rtt_max and logs a warning when it is too short (it does not refuse the race). A client that
## leaves has its held records dropped ([method HostAggregator.drop_peer]), so they are not forwarded.
##
## Race ready (ADR-0006 sections 6 and 7, Validation 8; core-rebuild story 049): after [method start_race] each client
## checks its track package against the received config ([method report_package]) and replies race_ready with the
## [enum RaceConfig.ReadyCode], the largest round trip its clock holds ([method ClockSync.rtt_max]) and its package's
## bake_key. An OK reply waits until the clock holds NetConfig.clock_min_samples samples. The host compares the
## bake_key itself (it does not take the code on trust) and excludes a client whose package differs, which sends
## another code, or which has not replied within NetConfig.race_ready_timeout: it logs the reason, sends it to the
## client ([signal race_excluded]) and drops the connection ([member refuse_peer]), so the usual peer-left path frees
## its slots; the client must join again to race (story 056). An excluded client's messages are dropped and counted as
## [constant EXCLUDED_PEER_MESSAGE] until its connection is gone. When every client replied or the timeout passed, the
## host checks race_epoch_lead against the largest round trip a ready client reported and emits
## [signal race_ready_complete]. A client whose held OK has waited NetConfig.race_ready_timeout for the clock sends
## CLOCK_NOT_SYNCED instead. Codes with no sender yet: LOAD_FAILED (the composition root loads the package, story 056).
##
## Not here: race_go and the results (story 056), the send ticks, the record fill from the sim and the receive-side
## decode on clients (the composition root, ADR-0006 Migration Plan step 4).
##
## Usage:
## [codeblock]
## var link := NetLink.new()
## add_child(link)
## link.remote_set = remote_set
## link.host(cfg)                              # or link.join("192.168.1.20", cfg)
## link.start_race(race_config)                # host: the slot table, also sent to every client
## link.target_tick = target_tick              # every tick
## link.send_host_snapshots(local_records)     # host, on a send tick; a client: link.send_snapshots(bytes, 1)
## link.send_event(bump_bytes, 1)              # client; the host routes it
## [/codeblock]

## A client passed the version check (host side).
signal peer_joined(peer: int)
## A client was refused: it runs another version (host side).
signal peer_refused(peer: int, version: int)
## The host accepted this client's version (client side).
signal connected_to_host
## The connection to the host could not be made (client side).
signal connection_failed
## The host went away after the handshake (client side).
signal host_lost
## The host runs another version, or never answered (-1) (client side).
signal handshake_failed(host_version: int)
## The host sent the race's slot table (client side).
signal race_config_received(cfg: RaceConfig)
## A snapshot packet from the host (client side; the receiver decodes it).
signal snapshot_packet(bytes: PackedByteArray, from_peer: int)
## A gameplay event for this PC: on the host, a client event routed to it; on a client, one the host sent.
signal event_received(bytes: PackedByteArray, from_peer: int)
## A client left; slots are the race slots it owned (empty before a race).
signal peer_left(peer: int, slots: PackedByteArray)
## Host: a client was excluded from the race (code: its [enum RaceConfig.ReadyCode], or [constant EXCLUDED_NO_REPLY]);
## reason is the logged message, also sent to the client. Its connection closes next.
signal peer_excluded(peer: int, code: int, reason: String)
## Host: every client replied race_ready or NetConfig.race_ready_timeout passed; ready_peers replied OK with the host's
## bake_key, in reply order.
signal race_ready_complete(ready_peers: PackedInt32Array)
## Client: the host excluded this PC from the race, for reason; the connection closes next ([signal host_lost] is not
## emitted for it).
signal race_excluded(code: int, reason: String)

## Channel 0: control (race config, peer left; reliable) and the clock ping/pong (unreliable). ADR-0006 section 4.
const CH_CONTROL: int = 0
## Channel 1: snapshot packets, unreliable ordered.
const CH_SNAPSHOT: int = 1
## Channel 2: gameplay events, reliable.
const CH_EVENT: int = 2
## RPC method name of snapshot packets; also its NetMetrics byte-counter key.
const M_SNAPSHOT: StringName = &"rpc_snapshot"
## RPC method name of gameplay events; also its byte-counter key.
const M_EVENT: StringName = &"rpc_event"
## RPC method name of the clock ping; also its byte-counter key.
const M_PING: StringName = &"rpc_ping"
## RPC method name of the clock pong; also its byte-counter key.
const M_PONG: StringName = &"rpc_pong"
## RPC method name of the race config; also its byte-counter key.
const M_RACE_CONFIG: StringName = &"rpc_race_config"
## RPC method name of peer left; also its byte-counter key.
const M_PEER_LEFT: StringName = &"rpc_peer_left"
## RPC method name of a client's race_ready reply; also its byte-counter key.
const M_RACE_READY: StringName = &"rpc_race_ready"
## RPC method name of the host's exclusion notice to a client; also its byte-counter key.
const M_RACE_EXCLUDED: StringName = &"rpc_race_excluded"
## Payload bytes counted for a race_ready before its bake_key text: the code (u8) and the round trip (f32).
const RACE_READY_PAYLOAD: int = 5
## Payload bytes counted for an exclusion notice before its reason text: the code (s32).
const RACE_EXCLUDED_PAYLOAD: int = 4
## Exclusion code of a client that sent no race_ready within NetConfig.race_ready_timeout (outside
## [enum RaceConfig.ReadyCode], whose codes only clients send).
const EXCLUDED_NO_REPLY: int = -1
## Exclusion code of a client whose race_ready carried a code outside [enum RaceConfig.ReadyCode].
const EXCLUDED_BAD_CODE: int = -2
## Longest bake_key text a race_ready may carry (twice the 64 hex characters); longer replies are dropped as
## [constant OVERSIZED_READY] before anything else reads them. A validation bound, not tuning.
const BAKE_KEY_MAX: int = 128
## Anomaly kind: a race_ready whose bake_key is longer than [constant BAKE_KEY_MAX].
const OVERSIZED_READY: StringName = &"oversized_race_ready"
## Anomaly kind: a record, event, ping or race_ready from an excluded client whose connection is still closing.
const EXCLUDED_PEER_MESSAGE: StringName = &"excluded_peer_message"
## Lowercase hex digits: the only characters an exclusion message shows of a bake_key.
const HEX_DIGITS: String = "0123456789abcdef"
## Hex characters of a bake_key shown in an exclusion message (display only).
const BAKE_KEY_SHOWN: int = 12
## Anomaly kind: a race_ready from a peer the host is not waiting for (none open, already answered, or not asked).
const UNEXPECTED_READY: StringName = &"unexpected_race_ready"
## Milliseconds per second (log display).
const MSEC_PER_SEC: float = 1000.0
## Payload bytes counted for a ping: one 64-bit int (t0). Byte counting, not tuning.
const PING_PAYLOAD: int = 8
## Payload bytes counted for a pong: one int and two f64 (t0, t1, t2).
const PONG_PAYLOAD: int = 24
## Payload bytes counted for a peer-left before its slot bytes: one int (the peer).
const PEER_LEFT_PAYLOAD: int = 8
## Microseconds per second (unit conversion).
const USEC_PER_SEC: float = 1000000.0
## Microseconds per millisecond (unit conversion).
const USEC_PER_MSEC: int = 1000
## SIM_DT's GDScript home (ADR-0001 section 5); the script has no class_name and names no native type.
const _BOOT_CHECK := preload("res://src/core/native_boot_check.gd")
## Seconds per sim tick (ADR-0001 section 5), typed here from the boot check's constant.
const SIM_DT: float = _BOOT_CHECK.SIM_DT

## The version this PC sends in the handshake and accepts. Only a test sets another one.
var advertised_version: int = SnapshotCodec.VERSION
## Network counters; created by [method host] / [method join] when not injected before.
var metrics: NetMetrics = null
## The client's clock sync (null on the host); created by [method join].
var clock: ClockSync = null
## The host's aggregation and routing (null on a client); created by [method host].
var aggregator: HostAggregator = null
## The views client records go into on the host, and whose slots are marked STALE when their owner leaves. Optional.
var remote_set: RemoteKartSet = null
## The host's target tick (ADR-0001 section 5), set by the caller every tick; the tick-skew drop compares against it.
var target_tick: int = 0
## Monotonic clock, microseconds; a test injects its own.
var now_usec: Callable = Time.get_ticks_usec
## Receives every [net] line and NetMetrics' anomaly lines; print when not valid. It must not hold this link strongly
## through a RefCounted cycle (godot-refcount rule).
var log_line: Callable = Callable()
## The fake lag, jitter and loss applied to every send ([method set_fake_network]).
var fake_net: FakeNetQueue = FakeNetQueue.new()
## Host: drops an excluded client, called with its peer id after the exclusion notice was sent. When not valid (the
## default) the connection is closed once the notice is delivered. A test injects a no-op to keep the client connected.
## It must not hold this link strongly through a RefCounted cycle (godot-refcount rule).
var refuse_peer: Callable = Callable()

var _mp: SceneMultiplayer = null
var _config: NetConfig = null
var _active: bool = false
var _is_host: bool = false
var _handshake_failed: bool = false
## Host: peers that sent a handshake; true when accepted.
var _answered: Dictionary[int, bool] = {}
var _ping_timer: float = 0.0
var _session_start_usec: int = 0
## Peers that passed the handshake (on a client: the host), kept from the connect / disconnect signals so the send
## paths need no get_peers() array.
var _live_peers: PackedInt32Array = PackedInt32Array()
## Host: when each connecting peer's version check began, microseconds (for the drop message).
var _auth_started: Dictionary[int, int] = {}
## Host: the race_ready wait is open (from [method start_race] until every client replied or the timeout passed).
var _ready_open: bool = false
## Host: clients whose race_ready the host still waits for.
var _ready_pending: Dictionary[int, bool] = {}
## Host: clients that replied OK with the host's bake_key, in reply order.
var _ready_ok: PackedInt32Array = PackedInt32Array()
## Host: when the race_ready wait ends, microseconds of [member now_usec].
var _ready_deadline_usec: int = 0
## Host: the largest round trip a ready client reported this race, seconds.
var _ready_rtt_max: float = 0.0
## Host: excluded clients whose connection is still closing; their records and events are dropped.
var _excluded: Dictionary[int, bool] = {}
## Client: the race config last received; [method report_package] checks against it.
var _race_config: RaceConfig = null
## Client: an OK race_ready waiting for NetConfig.clock_min_samples clock samples.
var _ready_held: bool = false
## Client: the bake_key the race_ready reply carries.
var _ready_bake_key: String = ""
## Client: when the OK reply started waiting for the clock, microseconds of [member now_usec].
var _ready_held_since_usec: int = 0
## Client: the host excluded this PC from the race, so its disconnect is not a host loss.
var _race_excluded: bool = false


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _mp == null:
		_mp = SceneMultiplayer.new()
		_mp.server_relay = false
		_mp.auth_callback = _on_auth_data
		_mp.peer_authenticating.connect(_on_peer_authenticating)
		_mp.peer_authentication_failed.connect(_on_peer_authentication_failed)
		_mp.peer_connected.connect(_on_peer_connected)
		_mp.peer_disconnected.connect(_on_peer_disconnected)
		_mp.connected_to_server.connect(_on_connected_to_server)
		_mp.connection_failed.connect(_on_connection_failed)
		_mp.server_disconnected.connect(_on_server_disconnected)
	get_tree().set_multiplayer(_mp, get_path())


func _exit_tree() -> void:
	close()
	get_tree().set_multiplayer(null, get_path())


## Starts hosting on config.port for config.max_racers - 1 clients. Returns OK, ERR_UNCONFIGURED outside the tree,
## ERR_INVALID_PARAMETER for a config whose validation fails ([method NetConfig.validation_errors]), or the ENet error.
## [codeblock]
## if link.host(cfg) != OK: show_error()
## [/codeblock]
func host(config: NetConfig) -> Error:
	var err: Error = _check_config(config)
	if err != OK:
		return err
	close()
	var peer := ENetMultiplayerPeer.new()
	err = peer.create_server(config.port, config.max_racers - 1)
	if err != OK:
		return err
	_open(peer, config, true)
	return OK


## Joins address ("ip" or "ip:port"; config.port when no port is given). Returns OK or an Error as [method host].
## [codeblock]
## link.join("127.0.0.1:24690", cfg)
## [/codeblock]
func join(address: String, config: NetConfig) -> Error:
	var err: Error = _check_config(config)
	if err != OK:
		return err
	close()
	var port: int = config.port
	var ip: String = address
	if address.count(":") == 1:
		var parts: PackedStringArray = address.split(":")
		ip = parts[0]
		port = parts[1].to_int()
	var peer := ENetMultiplayerPeer.new()
	err = peer.create_client(ip, port)
	if err != OK:
		return err
	_open(peer, config, false)
	return OK


## Closes the connection and drops queued messages. Safe to call twice.
func close() -> void:
	_active = false
	fake_net.clear()
	_answered.clear()
	_live_peers.clear()
	_auth_started.clear()
	_ready_open = false
	_ready_pending.clear()
	_excluded.clear()
	_race_config = null
	_ready_held = false
	_race_excluded = false
	_handshake_failed = false
	if _mp != null and _mp.multiplayer_peer != null:
		_mp.multiplayer_peer.close()
		_mp.multiplayer_peer = null


## Sets the fake lag (ms), jitter (ms) and loss (percent, snapshots only) of every send, and the RNG seed.
## [codeblock]
## link.set_fake_network(75.0, 30.0, 5.0, 1)
## [/codeblock]
func set_fake_network(lag_ms: float, jitter_ms: float, loss_pct: float, rng_seed: int) -> void:
	fake_net.configure(lag_ms, jitter_ms, loss_pct, rng_seed)


## True while hosting or joined (a client also before the handshake completes).
func is_active() -> bool:
	return _active


## True on the host.
func is_host() -> bool:
	return _active and _is_host


## This PC's peer id (1 on the host).
func my_id() -> int:
	return _mp.get_unique_id() if _active and _mp != null else 0


## Connected peers that passed the handshake (on a client: [1] once accepted).
func peers() -> PackedInt32Array:
	return _live_peers if _active else PackedInt32Array()


## True on a client once the host accepted its version.
func is_connected_to_host() -> bool:
	return _active and not _is_host and _connected()


## The host's session time, seconds since [method host] (the clock authority, ADR-0006 section 7).
func session_time() -> float:
	return float(int(now_usec.call()) - _session_start_usec) / USEC_PER_SEC


## Host: sets the race's slot table (ownership source) and sends it to every client; clients emit
## [signal race_config_received]. First checks NetConfig.race_epoch_lead against [member metrics] rtt_max and logs a
## warning line when it is too short (ADR-0006 section 7; the race is not refused), then resets [member metrics] for the
## race. Then opens the race_ready wait: every client it was sent to must reply within NetConfig.race_ready_timeout
## (see the class doc); [signal race_ready_complete] follows. Returns false on a client or when the config does not
## encode.
## [codeblock]
## link.start_race(race_config)
## [/codeblock]
func start_race(config: RaceConfig) -> bool:
	if not is_host() or config == null:
		return false
	var bytes: PackedByteArray = config.encode()
	if bytes.is_empty():
		return false
	_warn_epoch_lead(metrics.rtt_max)
	metrics.reset()
	aggregator.start_race(config)
	_ready_pending.clear()
	_ready_ok = PackedInt32Array()
	_ready_rtt_max = 0.0
	# Only the clients connected now are waited for; one that joins during the wait gets no config (story 056).
	for p: int in peers():
		_ready_pending[p] = true
		_send(M_RACE_CONFIG, p, bytes, bytes.size(), CH_CONTROL, true, false)
	_ready_deadline_usec = int(now_usec.call()) + int(_config.race_ready_timeout * USEC_PER_SEC)
	_ready_open = true
	return true


## Client: answers the host's race config with this PC's track package (ADR-0006 section 6): whether it was found, and
## its source_sha256 and bake_key. Sends race_ready with [method RaceConfig.check_package]'s code, the largest round
## trip the clock holds and bake_key; an OK reply is held until the clock has NetConfig.clock_min_samples samples (after
## NetConfig.race_ready_timeout of holding it sends CLOCK_NOT_SYNCED instead), any other code goes at once. Returns
## the code, or -1 on the host or before a race config was received.
## [codeblock]
## link.report_package(pkg != null, pkg.source_sha256 if pkg else "", pkg.bake_key if pkg else "")
## [/codeblock]
func report_package(found: bool, source_sha256: String, bake_key: String) -> int:
	if not _active or _is_host or _race_config == null:
		return -1
	var code: int = _race_config.check_package(found, source_sha256, bake_key)
	_ready_bake_key = bake_key
	if code == RaceConfig.ReadyCode.OK and clock.sample_count() < _config.clock_min_samples:
		_ready_held = true
		_ready_held_since_usec = int(now_usec.call())
		_log("[net] race_ready OK held until the clock has %d samples (%d now)" % [_config.clock_min_samples,
				clock.sample_count()])
		return code
	_send_race_ready(code)
	return code


## Host: the largest round trip, seconds, a ready client reported in race_ready this race (0 before any).
## [codeblock]
## var rtt: float = link.race_rtt_max()
## [/codeblock]
func race_rtt_max() -> float:
	return _ready_rtt_max


## Host: true while it waits for race_ready replies ([method start_race] until [signal race_ready_complete]).
func is_waiting_for_ready() -> bool:
	return _ready_open


## Sends one snapshot packet to to_peer: channel 1, unreliable ordered; the fake loss applies.
## [codeblock]
## link.send_snapshots(packet, 1)
## [/codeblock]
func send_snapshots(bytes: PackedByteArray, to_peer: int) -> void:
	_send(M_SNAPSHOT, to_peer, bytes, bytes.size(), CH_SNAPSHOT, false, true)


## Sends one gameplay event to to_peer: channel 2, reliable (ADR-0006 section 4). A client sends to 1; the host
## routes it.
## [codeblock]
## link.send_event(bump_bytes, 1)
## [/codeblock]
func send_event(bytes: PackedByteArray, to_peer: int) -> void:
	_send(M_EVENT, to_peer, bytes, bytes.size(), CH_EVENT, true, false)


## Host, on a send tick: one packet per client with local_records (own kart and bots) and every held client record but
## that client's own, then marks the held records forwarded. Returns the packets sent.
## [codeblock]
## link.send_host_snapshots(local_records)
## [/codeblock]
func send_host_snapshots(local_records: Array[NetKartRecord]) -> int:
	if not is_host():
		return 0
	var now: float = _now_s()
	var sent: int = 0
	for p: int in peers():
		send_snapshots(aggregator.build_packet_for(p, local_records, now), p)
		sent += 1
	aggregator.mark_forwarded()
	return sent


## At race end: writes the anomaly counts still suppressed, then logs and returns the [net-summary] line.
## race_seconds: race length so far (rates are per second of it).
## [codeblock]
## link.end_race(race_time)
## [/codeblock]
func end_race(race_seconds: float) -> String:
	if metrics == null:
		return ""
	metrics.flush_anomaly_log(_now_s())
	var line: String = metrics.summary_line("host" if _is_host else "client", my_id(), race_seconds)
	_log(line)
	return line


func _process(delta: float) -> void:
	var now_ms: int = _now_ms()
	while fake_net.pop_due(now_ms):
		_rpc_now(fake_net.popped_method, fake_net.popped_to, fake_net.popped_payload, fake_net.popped_size)
	if not _active:
		return
	if _is_host:
		if _ready_open:
			_poll_ready()
		return
	if not _connected():
		return
	clock.step(delta)
	metrics.record_clock(clock)
	_ping_timer -= delta
	if _ping_timer <= 0.0:
		_ping_timer = _config.ping_interval
		_send(M_PING, HostAggregator.HOST_PEER, int(now_usec.call()), PING_PAYLOAD, CH_CONTROL, false, false)
	if _ready_held and clock.sample_count() >= _config.clock_min_samples:
		_ready_held = false
		_send_race_ready(RaceConfig.ReadyCode.OK)
	elif _ready_held and int(now_usec.call()) - _ready_held_since_usec >= int(_config.race_ready_timeout * USEC_PER_SEC):
		_ready_held = false
		_send_race_ready(RaceConfig.ReadyCode.CLOCK_NOT_SYNCED)


func _check_config(config: NetConfig) -> Error:
	if not is_inside_tree() or config == null:
		return ERR_UNCONFIGURED
	# No round trip is measured yet (rtt_max 0); start_race re-checks race_epoch_lead against NetMetrics.rtt_max and logs
	# a warning there.
	var errors: PackedStringArray = config.validation_errors(0.0)
	if not errors.is_empty():
		for e: String in errors:
			push_error("NetLink: " + e)
		return ERR_INVALID_PARAMETER
	return OK


func _open(peer: MultiplayerPeer, config: NetConfig, as_host: bool) -> void:
	_config = config
	_is_host = as_host
	_handshake_failed = false
	_race_excluded = false
	_answered.clear()
	_ping_timer = 0.0
	_session_start_usec = int(now_usec.call())
	if metrics == null:
		metrics = NetMetrics.new(config, SIM_DT, log_line)
	metrics.reset()
	if as_host:
		aggregator = HostAggregator.new(config, metrics)
		clock = null
	else:
		clock = ClockSync.from_config(config)
		aggregator = null
	_mp.server_relay = false
	_mp.auth_timeout = config.auth_timeout
	_mp.multiplayer_peer = peer
	_active = true


func _now_ms() -> int:
	@warning_ignore("integer_division")
	return int(now_usec.call()) / USEC_PER_MSEC


func _now_s() -> float:
	return float(int(now_usec.call())) / USEC_PER_SEC


func _log(text: String) -> void:
	if log_line.is_valid():
		log_line.call(text)
	else:
		print(text)


func _connected() -> bool:
	var mp: MultiplayerPeer = _mp.multiplayer_peer if _mp != null else null
	if mp == null or mp.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	# ENet reports CONNECTED while the handshake still runs; a client is connected once the host accepted it.
	return _is_host or _live_peers.has(HostAggregator.HOST_PEER)


# Every send goes through here, so the fake lag, jitter and loss apply to all of it.
func _send(method: StringName, to_peer: int, payload: Variant, size: int, channel: int, reliable: bool,
		droppable: bool) -> void:
	if not _active:
		return
	if not fake_net.admit(droppable):
		return
	if fake_net.has_delay():
		fake_net.push(_now_ms(), method, to_peer, payload, size, channel, reliable)
		return
	_rpc_now(method, to_peer, payload, size)


# Sends now, counting the bytes; never towards a peer that is gone, excluded (removed from _live_peers by _exclude, so a
# message the fake-network queue still holds for it is dropped here) or before the handshake.
func _rpc_now(method: StringName, to_peer: int, payload: Variant, size: int) -> void:
	if not _active or not _connected() or not _live_peers.has(to_peer):
		return
	match method:
		M_PONG:
			var t: PackedFloat64Array = payload
			rpc_id(to_peer, method, int(t[0]), t[1], session_time())
		M_PEER_LEFT:
			var a: Array = payload
			rpc_id(to_peer, method, int(a[0]), a[1] as PackedByteArray)
		M_RACE_READY:
			var r: Array = payload
			rpc_id(to_peer, method, int(r[0]), float(r[1]), String(r[2]))
		M_RACE_EXCLUDED:
			var x: Array = payload
			rpc_id(to_peer, method, int(x[0]), String(x[1]))
		_:
			rpc_id(to_peer, method, payload)
	metrics.record_bytes_out(method, size)


func _slots_of(peer: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var rc: RaceConfig = aggregator.race_config if aggregator != null else null
	if rc == null:
		return out
	for row: RaceSlot in rc.slots:
		if row.owner_peer == peer:
			out.append(row.slot)
	return out


func _warn_epoch_lead(rtt: float) -> void:
	if not _config.race_epoch_lead_valid(rtt):
		_log(("[net] warning: race_epoch_lead %.3f s is below 2 x rtt_max (%.3f s) + %.1f s; "
				+ "race_go may arrive after race time 0") % [_config.race_epoch_lead, rtt, NetConfig.RACE_EPOCH_LEAD_MARGIN])


# --- Race ready (ADR-0006 section 6; story 049) ----------------------------------------------------------------------

# Client: sends race_ready with code, the largest round trip measured and the package's bake_key.
func _send_race_ready(code: int) -> void:
	var rtt: float = maxf(clock.rtt_max(), metrics.rtt_max)
	_log("[net] race_ready %d sent (round trip %d ms, bake_key %s)" % [code, roundi(rtt * MSEC_PER_SEC),
			_short_key(_ready_bake_key)])
	_send(M_RACE_READY, HostAggregator.HOST_PEER, [code, rtt, _ready_bake_key],
			RACE_READY_PAYLOAD + _ready_bake_key.length(), CH_CONTROL, true, false)


# Host: ends the wait once every client replied or the deadline passed; the silent ones are excluded.
func _poll_ready() -> void:
	if not _ready_pending.is_empty() and int(now_usec.call()) < _ready_deadline_usec:
		return
	for p: int in _ready_pending.keys():
		_exclude(p, EXCLUDED_NO_REPLY, "no race_ready reply within %.1f s" % _config.race_ready_timeout)
	_ready_pending.clear()
	_ready_open = false
	_warn_epoch_lead(maxf(metrics.rtt_max, _ready_rtt_max))
	_log("[net] race ready: %d client(s) ready, largest round trip %d ms" % [_ready_ok.size(),
			roundi(_ready_rtt_max * MSEC_PER_SEC)])
	race_ready_complete.emit(_ready_ok.duplicate())


# Host: logs reason, sends it to peer straight away (not through the fake queue, so it leaves before the disconnect),
# stops routing to and from peer and drops the connection once the notice is delivered.
func _exclude(peer: int, code: int, reason: String) -> void:
	_ready_pending.erase(peer)
	_log("[net] excluded peer %d from the race: %s" % [peer, reason])
	_rpc_now(M_RACE_EXCLUDED, peer, [code, reason], RACE_EXCLUDED_PAYLOAD + reason.to_utf8_buffer().size())
	var at: int = _live_peers.find(peer)
	if at >= 0:
		_live_peers.remove_at(at)
	_excluded[peer] = true
	aggregator.drop_peer(peer)
	peer_excluded.emit(peer, code, reason)
	if refuse_peer.is_valid():
		refuse_peer.call(peer)
	else:
		_refuse(peer)


# Host: the message for a race_ready code (the host's own wording; the client's text is never shown).
func _exclusion_reason(code: int, bake_key: String, rc: RaceConfig) -> String:
	if code == RaceConfig.ReadyCode.TRACK_MISSING:
		return "no track package %s" % rc.track_key
	if code == RaceConfig.ReadyCode.SOURCE_MISMATCH:
		return "a different track file for %s (source_sha256 differs)" % rc.track_key
	if code == RaceConfig.ReadyCode.BAKE_MISMATCH:
		return "track package %s baked differently (bake_key %s, the host's %s)" % [rc.track_key,
				_short_key(bake_key), _short_key(rc.bake_key)]
	if code == RaceConfig.ReadyCode.CLOCK_NOT_SYNCED:
		return "clock not synced with the host"
	if code == RaceConfig.ReadyCode.LOAD_FAILED:
		return "track package %s failed to load" % rc.track_key
	return "unknown race_ready code"


# A bake_key as shown in a message: "none", "invalid" when it holds anything but lowercase hex (it came from a
# client), else its first BAKE_KEY_SHOWN characters.
static func _short_key(key: String) -> String:
	if key.is_empty():
		return "none"
	for i: int in key.length():
		if not HEX_DIGITS.contains(key[i]):
			return "invalid"
	return key.left(BAKE_KEY_SHOWN) + "..." if key.length() > BAKE_KEY_SHOWN else key


# Host: true (and an anomaly noted) when from is an excluded client whose connection is still closing.
func _from_excluded(from: int) -> bool:
	if not _excluded.has(from):
		return false
	metrics.note_anomaly(EXCLUDED_PEER_MESSAGE, _now_s())
	return true


func _forget(peer: int, slots: PackedByteArray) -> void:
	metrics.forget_peer(peer)
	if remote_set != null:
		for s: int in slots:
			remote_set.mark_stale(s)
	peer_left.emit(peer, slots)


# --- Handshake (SceneMultiplayer authentication) ---------------------------------------------------------------------

func _on_peer_authenticating(id: int) -> void:
	if not _active:
		return
	if _is_host:
		_auth_started[id] = int(now_usec.call())
		_log("[net] peer %d connecting: checking its version" % id)
	elif id == HostAggregator.HOST_PEER:
		_mp.send_auth(HostAggregator.HOST_PEER, HandshakeCodec.encode(advertised_version))


func _on_auth_data(id: int, data: PackedByteArray) -> void:
	if not _active:
		return
	var theirs: int = HandshakeCodec.decode(data)
	if _is_host:
		if _answered.has(id):
			return  # one answer per peer
		_mp.send_auth(id, HandshakeCodec.encode(advertised_version))
		if theirs == advertised_version:
			_answered[id] = true
			_mp.complete_auth(id)
			return
		_answered[id] = false
		_log("[net] refused peer %d: it runs version %d, this host %d" % [id, theirs, advertised_version])
		peer_refused.emit(id, theirs)
		_refuse(id)
	elif id == HostAggregator.HOST_PEER and not _handshake_failed:
		if theirs == advertised_version:
			_mp.complete_auth(HostAggregator.HOST_PEER)
		else:
			_fail_handshake(theirs)


# Host: drops id once the answer sent just before has been delivered.
func _refuse(id: int) -> void:
	var ep: ENetMultiplayerPeer = _mp.multiplayer_peer as ENetMultiplayerPeer
	var pp: ENetPacketPeer = ep.get_peer(id) if ep != null else null
	if pp != null:
		pp.peer_disconnect_later()
	elif _mp.multiplayer_peer != null:
		_mp.multiplayer_peer.disconnect_peer(id)


func _on_peer_authentication_failed(id: int) -> void:
	if not _active:
		return
	if _is_host:
		if not _answered.has(id):
			var waited: float = float(int(now_usec.call()) - int(_auth_started.get(id, int(now_usec.call())))) / USEC_PER_SEC
			if waited >= _config.auth_timeout:
				_log("[net] dropped peer %d: no version check within %.1f s" % [id, _config.auth_timeout])
			else:
				_log("[net] peer %d left during the version check, %.1f s in, before sending one" % [id, waited])
		_answered.erase(id)
		_auth_started.erase(id)
	elif id == HostAggregator.HOST_PEER:
		_fail_handshake(-1)


func _fail_handshake(host_version: int) -> void:
	if _handshake_failed:
		return
	_handshake_failed = true
	_log("[net] version check failed: host %d, this build %d" % [host_version, advertised_version])
	# Deferred: never tear the connection down from inside the engine's network poll.
	_emit_handshake_failed.call_deferred(host_version)


func _emit_handshake_failed(host_version: int) -> void:
	if _active:
		handshake_failed.emit(host_version)


# --- Connection events -----------------------------------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if not _active:
		return
	if not _live_peers.has(id):
		_live_peers.append(id)
	if _is_host:
		_auth_started.erase(id)
		peer_joined.emit(id)


func _on_peer_disconnected(id: int) -> void:
	var was_accepted: bool = _answered.get(id, false)
	_answered.erase(id)
	_auth_started.erase(id)
	_ready_pending.erase(id)
	_excluded.erase(id)
	var at: int = _live_peers.find(id)
	if at >= 0:
		_live_peers.remove_at(at)
	if not _active or not _is_host or not was_accepted:
		return
	var slots: PackedByteArray = _slots_of(id)
	_log("[net] peer %d left (slots %s)" % [id, str(Array(slots))])
	aggregator.drop_peer(id)
	_forget(id, slots)
	for p: int in peers():
		if p != id:
			_send(M_PEER_LEFT, p, [id, slots], PEER_LEFT_PAYLOAD + slots.size(), CH_CONTROL, true, false)


func _on_connected_to_server() -> void:
	if _active:
		connected_to_host.emit()


func _on_connection_failed() -> void:
	if _active:
		connection_failed.emit()


func _on_server_disconnected() -> void:
	if _active and not _handshake_failed and not _race_excluded:
		host_lost.emit()


# --- RPCs ------------------------------------------------------------------------------------------------------------

## Snapshot packet: a client's own records to the host, or the host's packet to a client. Channel 1.
@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func rpc_snapshot(bytes: PackedByteArray) -> void:
	if not _active:
		return
	var from: int = _mp.get_remote_sender_id()
	metrics.record_bytes_in(M_SNAPSHOT, bytes.size())
	if _is_host and _from_excluded(from):
		return
	if _is_host:
		aggregator.ingest_client_packet(bytes, from, target_tick, _now_s(), remote_set)
	elif from == HostAggregator.HOST_PEER:
		snapshot_packet.emit(bytes, from)


## Gameplay event ([NetEventCodec] envelope). Channel 2, reliable.
@rpc("any_peer", "call_remote", "reliable", 2)
func rpc_event(bytes: PackedByteArray) -> void:
	if not _active:
		return
	var from: int = _mp.get_remote_sender_id()
	metrics.record_bytes_in(M_EVENT, bytes.size())
	if not _is_host:
		if from == HostAggregator.HOST_PEER:
			event_received.emit(bytes, from)
		return
	if _from_excluded(from):
		return
	var route: int = aggregator.route_event(bytes, from, target_tick, _now_s())
	if route == HostAggregator.ROUTE_DROP:
		return
	if route == HostAggregator.ROUTE_ALL:
		event_received.emit(bytes, from)
		for p: int in peers():
			if p != from:
				send_event(bytes, p)
	elif route == HostAggregator.HOST_PEER:
		event_received.emit(bytes, from)
	else:
		send_event(bytes, route)


## Clock ping, client to host: t0 is the client's send time, microseconds. Channel 0, unreliable.
@rpc("any_peer", "call_remote", "unreliable", 0)
func rpc_ping(t0_usec: int) -> void:
	if not _active or not _is_host:
		return
	var from: int = _mp.get_remote_sender_id()
	metrics.record_bytes_in(M_PING, PING_PAYLOAD)
	if _from_excluded(from):
		return
	var t1: float = session_time()
	# t2 is taken when the pong actually leaves (_rpc_now), so a fake delay counts as path delay.
	_send(M_PONG, from, PackedFloat64Array([float(t0_usec), t1, t1]), PONG_PAYLOAD, CH_CONTROL, false, false)


## Clock pong, host to client: t0 echoed, t1 host receive time, t2 host send time (session seconds). Channel 0.
@rpc("authority", "call_remote", "unreliable", 0)
func rpc_pong(t0_usec: int, t1: float, t2: float) -> void:
	if not _active or _is_host:
		return
	metrics.record_bytes_in(M_PONG, PONG_PAYLOAD)
	var t3: int = int(now_usec.call())
	if clock.add_sample(t0_usec, t1, t2, t3):
		metrics.record_rtt(float(t3 - t0_usec) / USEC_PER_SEC - (t2 - t1))


## The race's slot table, host to client. Channel 0, reliable.
@rpc("authority", "call_remote", "reliable", 0)
func rpc_race_config(bytes: PackedByteArray) -> void:
	if not _active or _is_host:
		return
	metrics.record_bytes_in(M_RACE_CONFIG, bytes.size())
	var cfg: RaceConfig = RaceConfig.decode(bytes)
	if cfg == null:
		metrics.note_decode_failure()
		metrics.note_anomaly(&"bad_race_config", _now_s())
		return
	metrics.reset()
	_race_config = cfg
	_ready_held = false
	race_config_received.emit(cfg)


## A client's answer to the race config, client to host (ADR-0006 section 6): its [enum RaceConfig.ReadyCode], the
## largest round trip it measured (seconds) and its package's bake_key. Channel 0, reliable. The host accepts it only
## while it waits for that peer, and treats the client as ready only when the code is OK and the bake_key equals its
## own; anything else excludes the client ([method _exclude]).
@rpc("any_peer", "call_remote", "reliable", 0)
func rpc_race_ready(code: int, rtt_max: float, bake_key: String) -> void:
	if not _active or not _is_host:
		return
	var from: int = _mp.get_remote_sender_id()
	if bake_key.length() > BAKE_KEY_MAX:
		metrics.note_anomaly(OVERSIZED_READY, _now_s())
		return
	metrics.record_bytes_in(M_RACE_READY, RACE_READY_PAYLOAD + bake_key.length())
	if _from_excluded(from):
		return
	if not _ready_open or not _ready_pending.has(from):
		metrics.note_anomaly(UNEXPECTED_READY, _now_s())
		return
	var rc: RaceConfig = aggregator.race_config
	if code == RaceConfig.ReadyCode.OK and bake_key == rc.bake_key:
		_ready_pending.erase(from)
		_ready_ok.append(from)
		# A non-finite or negative round trip counts as none.
		var rtt: float = rtt_max if is_finite(rtt_max) and rtt_max >= 0.0 else 0.0
		_ready_rtt_max = maxf(_ready_rtt_max, rtt)
		_log("[net] peer %d ready (round trip %d ms)" % [from, roundi(rtt * MSEC_PER_SEC)])
		return
	# The host checks the key itself: a client that says OK with another bake_key is a bake mismatch.
	var why: int = code
	if code == RaceConfig.ReadyCode.OK:
		why = RaceConfig.ReadyCode.BAKE_MISMATCH
	elif code < RaceConfig.ReadyCode.OK or code > RaceConfig.ReadyCode.LOAD_FAILED:
		why = EXCLUDED_BAD_CODE
	var reason: String = _exclusion_reason(why, bake_key, rc)
	if why == EXCLUDED_BAD_CODE:
		reason += " %d" % code
	_exclude(from, why, reason)


## The host excluded this PC from the race (code, the host's reason). Host to client, channel 0, reliable; the host
## drops the connection after it.
@rpc("authority", "call_remote", "reliable", 0)
func rpc_race_excluded(code: int, reason: String) -> void:
	if not _active or _is_host:
		return
	metrics.record_bytes_in(M_RACE_EXCLUDED, RACE_EXCLUDED_PAYLOAD + reason.to_utf8_buffer().size())
	_race_excluded = true
	_ready_held = false
	_log("[net] excluded from the race by the host: %s" % reason)
	race_excluded.emit(code, reason)


## A client left (ADR-0006 section 10), host to the other clients. Channel 0, reliable.
@rpc("authority", "call_remote", "reliable", 0)
func rpc_peer_left(peer: int, slots: PackedByteArray) -> void:
	if not _active or _is_host:
		return
	metrics.record_bytes_in(M_PEER_LEFT, PEER_LEFT_PAYLOAD + slots.size())
	_forget(peer, slots)
