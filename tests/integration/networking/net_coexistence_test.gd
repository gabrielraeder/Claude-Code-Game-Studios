extends GdUnitTestSuite
## Core-rebuild story 049, ADR-0006 Validation 8 items 2 and 3 (probe V4).
##
## Package mismatch: NetLinks on localhost in this process (a host and one or two clients, each with its own
## SceneMultiplayer). After start_race each client reports its track package; a bake_key mismatch, a forged OK carrying
## another bake_key, and silence past race_ready_timeout each exclude that client with a message on both sides, and the
## host's race_ready_complete lists only the ready clients. The ready replies carry the clients' round trips into the
## race_epoch_lead check.
##
## V4 coexistence: the frozen game (VERSION 9) runs unchanged as a separate headless Godot process started from its own
## scene, res://src/legacy/main.tscn, with its own command-line switches (--host --port=N, --join=IP:PORT,
## --quit-after-race). A v10 NetLink client against the frozen host, and the frozen client against a v10 NetLink host,
## both refuse with a message. The frozen process writes its log with Godot's --log-file into the directory named by
## the NET_COEXISTENCE_LOG_DIR environment variable (user://net_coexistence/ when unset); the NetLink side's lines go
## next to it. The test stops only the process it started (OS.kill on its own pid), and only when it has not exited;
## the frozen host also quits by itself after FROZEN_HOST_LIFE_S (its --quit-after). The frozen process uses the
## project's import cache: on a fresh clone run `godot --headless --path . --import` once first, or its start takes
## longer than FROZEN_WAIT_MS allows. The two V4 tests set gdUnit's per-test timeout above their worst case.
##
## Ports: UDP 25694-25699 (the debugger takes TCP 24690; 24680 is never used). The two V4 tests own 25694 and 25695;
## the in-process tests share 25696-25699, one test at a time, each closing its sockets in after_test. Every test first
## checks that its port is free and fails with a clear message when it is not. Waits poll frames up to a bound of real
## time for an event and never assert a duration; the timeout tests use an injected clock.

const PORT_FROZEN_HOST: int = 25694
const PORT_FROZEN_CLIENT: int = 25695
const PORT_MISMATCH: int = 25696
const PORT_FORGED: int = 25697
const PORT_TIMEOUT: int = 25698
const PORT_RTT: int = 25699
const LOCALHOST: String = "127.0.0.1"
const WAIT_MS: int = 5000
## Real time a frozen-game process may take to start (it loads a track headless) and to answer or exit.
const FROZEN_WAIT_MS: int = 120000
## Seconds after which the frozen host quits by itself (its --quit-after), past FROZEN_WAIT_MS and the log wait.
const FROZEN_HOST_LIFE_S: int = 150
## The frozen game's own scene; the process runs it unchanged.
const FROZEN_SCENE: String = "res://src/legacy/main.tscn"
## The frozen game's protocol version (KartWire.VERSION, ADR-0006 Validation 8).
const FROZEN_VERSION: int = 9
const LOG_DIR_ENV: String = "NET_COEXISTENCE_LOG_DIR"
const DEFAULT_LOG_DIR: String = "user://net_coexistence"
## Track identity of the race config: the host's bake_key, another one, and the source hash.
const TRACK_KEY: String = "test_track"
const KEY_HOST: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const KEY_OTHER: String = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const SOURCE: String = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
const SLOT_HOST: int = 0
const SLOT_BOT: int = 1
const SLOT_A: int = 2
const SLOT_B: int = 3
const TICK: int = 590
const QUIET_PING_INTERVAL: float = 1000.0
const FAST_PING_INTERVAL: float = 0.05
## A race_ready_timeout inside the valid 3-60 s range but not the 10 s default, so the test reads the config.
const READY_TIMEOUT: float = 4.0
## clock_min_samples no link reaches during a test: holds an OK reply.
const SAMPLES_NEVER: int = 1000000
## A race_ready_timeout the host's real clock does not reach during a test (valid range 3-60 s).
const READY_TIMEOUT_LONG: float = 30.0
## A code outside RaceConfig.ReadyCode.
const CODE_UNKNOWN: int = 9
## A round trip below zero, which a client could forge.
const RTT_NEGATIVE: float = -1.0
## A round trip past the default race_epoch_lead (2 x 0.5 + 0.2 > 1.0), and one inside it.
const RTT_LONG: float = 0.5
const RTT_SHORT: float = 0.125
const HOLD_FRAMES: int = 30
const FAKE_START_USEC: int = 1000000000

var _host: NetLink
var _a: NetLink
var _b: NetLink = null
var _lines: PackedStringArray = PackedStringArray()
var _fake_usec: int = FAKE_START_USEC
var _excluded: Array = []
var _completed: Array = []
var _left: Array = []
var _refused: Array = []
var _a_config: RaceConfig = null
var _b_config: RaceConfig = null
var _a_excluded: Array = []
var _b_excluded: Array = []
var _a_failed_version: int = 0
var _a_conn_failed: bool = false
var _b_host_lost: bool = false
var _b_order: PackedStringArray = PackedStringArray()
var _c: NetLink = null
var _c_excluded: Array = []
var _a_left: Array = []
var _frozen_pid: int = -1


func before_test() -> void:
	_lines = PackedStringArray()
	_fake_usec = FAKE_START_USEC
	_excluded.clear()
	_completed.clear()
	_left.clear()
	_refused.clear()
	_a_config = null
	_b_config = null
	_a_excluded.clear()
	_b_excluded.clear()
	_a_failed_version = 0
	_a_conn_failed = false
	_b_host_lost = false
	_b_order = PackedStringArray()
	_c_excluded.clear()
	_a_left.clear()
	# A frozen process an earlier test of this suite started and did not stop: stop it (only ever our own pid).
	if _frozen_pid > 0 and OS.is_process_running(_frozen_pid):
		OS.kill(_frozen_pid)
	_frozen_pid = -1
	_b = null
	_c = null
	_host = _link("HostLink", "host")
	_a = _link("ClientA", "A")
	_host.peer_excluded.connect(func(p: int, c: int, r: String) -> void: _excluded.append([p, c, r]))
	_host.race_ready_complete.connect(func(ready: PackedInt32Array) -> void: _completed.append(Array(ready)))
	_host.peer_left.connect(func(p: int, s: PackedByteArray) -> void: _left.append([p, Array(s)]))
	_host.peer_refused.connect(func(p: int, v: int) -> void: _refused.append([p, v]))
	_a.race_config_received.connect(func(c: RaceConfig) -> void: _a_config = c)
	_a.race_excluded.connect(func(c: int, r: String) -> void: _a_excluded.append([c, r]))
	_a.handshake_failed.connect(func(v: int) -> void: _a_failed_version = v)
	_a.connection_failed.connect(func() -> void: _a_conn_failed = true)
	_a.peer_left.connect(func(p: int, s: PackedByteArray) -> void: _a_left.append([p, Array(s)]))


func after_test() -> void:
	if _frozen_pid > 0 and OS.is_process_running(_frozen_pid):
		OS.kill(_frozen_pid)  # the process this test started, only
	for link: NetLink in [_c, _b, _a, _host]:
		if link != null and is_instance_valid(link):
			link.close()
			remove_child(link)
			link.free()


func _link(node_name: String, tag: String) -> NetLink:
	var link := NetLink.new()
	link.name = node_name
	link.log_line = func(line: String) -> void: _lines.append(tag + " " + line)
	add_child(link)
	return link


func _add_b() -> void:
	_b = _link("ClientB", "B")
	_b.race_config_received.connect(func(c: RaceConfig) -> void: _b_config = c)
	_b.race_excluded.connect(func(c: int, r: String) -> void:
			_b_excluded.append([c, r])
			_b_order.append("excluded"))
	_b.host_lost.connect(func() -> void: _b_host_lost = true)
	(_b.multiplayer as SceneMultiplayer).server_disconnected.connect(func() -> void: _b_order.append("disconnected"))


func _add_c() -> void:
	_c = _link("ClientC", "C")
	_c.race_excluded.connect(func(c: int, r: String) -> void: _c_excluded.append([c, r]))


func _no_refuse(_peer: int) -> void:
	pass


## Fails with a clear message when another program holds the UDP port this test needs.
func _assert_port_free(port: int) -> void:
	var probe := PacketPeerUDP.new()
	var err: Error = probe.bind(port)
	probe.close()
	assert_int(err).override_failure_message("UDP port %d is in use: close what holds it, then run again" % port) \
			.is_equal(OK)


func _bump(to_slot: int, from_slot: int) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(NetEventCodec.size_of(NetEventCodec.Kind.BUMP))
	NetEventCodec.encode_bump(buf, to_slot, from_slot, TICK, Vector3.RIGHT, 1.0)
	return buf


func _record_packet(slot: int) -> PackedByteArray:
	var r := NetKartRecord.new()
	r.slot = slot
	r.tick = TICK
	var buf := PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	SnapshotCodec.write_record(buf, SnapshotCodec.write_header(buf, 1), r)
	return buf


func _logged(text: String) -> bool:
	for line: String in _lines:
		if line.contains(text):
			return true
	return false


func _fake_clock() -> int:
	return _fake_usec


func _cfg(port: int, ping_interval: float) -> NetConfig:
	var cfg: NetConfig = (load("res://assets/data/core/net_config.tres") as NetConfig).duplicate()
	cfg.port = port
	cfg.ping_interval = ping_interval
	return cfg


## Polls frames until cond is true or limit_ms of real time passed; returns cond's last value.
func _wait(cond: Callable, limit_ms: int = WAIT_MS) -> bool:
	var start: int = Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - start > limit_ms:
			return false
		await get_tree().process_frame
	return true


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _race_config(owners: Array[int]) -> RaceConfig:
	var rc := RaceConfig.new()
	rc.track_key = TRACK_KEY
	rc.source_sha256 = SOURCE
	rc.bake_key = KEY_HOST
	rc.laps = 3
	for i: int in owners.size():
		var row := RaceSlot.new()
		row.slot = i
		row.owner_peer = owners[i]
		row.is_bot = i == SLOT_BOT
		rc.slots.append(row)
	return rc


## Hosts and joins A (and B, C when present) on cfg.port, after checking the port is free; true once every client
## passed the handshake.
func _connect(cfg: NetConfig) -> bool:
	_assert_port_free(cfg.port)
	assert_int(_host.host(cfg)).is_equal(OK)
	var want: int = 0
	for link: NetLink in [_a, _b, _c]:
		if link != null:
			assert_int(link.join(LOCALHOST, cfg)).is_equal(OK)
			want += 1
	return await _wait(func() -> bool: return (_host.peers().size() == want and _a.is_connected_to_host()
			and (_b == null or _b.is_connected_to_host()) and (_c == null or _c.is_connected_to_host())))


## Starts a race with every connected client waited for; true once each got the config.
func _start_all() -> bool:
	var got: Array[int] = [0]
	for link: NetLink in [_a, _b, _c]:
		if link != null:
			link.race_config_received.connect(func(_c2: RaceConfig) -> void: got[0] += 1, CONNECT_ONE_SHOT)
	var owners: Array[int] = [HostAggregator.HOST_PEER, HostAggregator.HOST_PEER, _a.my_id()]
	assert_bool(_host.start_race(_race_config(owners))).is_true()
	var want: int = _host.peers().size()
	return await _wait(func() -> bool: return got[0] == want)


## Starts a race whose slot 2 A owns; true once A got the config.
func _start_with_a() -> bool:
	_a_config = null
	var owners: Array[int] = [HostAggregator.HOST_PEER, HostAggregator.HOST_PEER, _a.my_id()]
	assert_bool(_host.start_race(_race_config(owners))).is_true()
	return await _wait(func() -> bool: return _a_config != null)


## A forged race_ready from link (A by default) straight onto the wire (what a modified client could send).
func _forge_ready(code: int, rtt: float, bake_key: String, link: NetLink = null) -> void:
	(link if link != null else _a).rpc_id(HostAggregator.HOST_PEER, NetLink.M_RACE_READY, code, rtt, bake_key)


func _log_dir() -> String:
	var dir: String = OS.get_environment(LOG_DIR_ENV)
	if dir.is_empty():
		dir = ProjectSettings.globalize_path(DEFAULT_LOG_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	return dir


## Starts the frozen game headless with user_args; its log goes to log_dir/log_name. Returns the log path.
func _start_frozen(user_args: PackedStringArray, log_name: String) -> String:
	var log_path: String = _log_dir().path_join(log_name)
	if FileAccess.file_exists(log_path):
		DirAccess.remove_absolute(log_path)
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--log-file", log_path, FROZEN_SCENE, "--"])
	args.append_array(user_args)
	_frozen_pid = OS.create_process(OS.get_executable_path(), args)
	assert_int(_frozen_pid).is_greater(0)
	return log_path


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


## Writes the NetLink side's lines next to the frozen log, for the evidence folder.
func _save_lines(log_name: String) -> void:
	var f: FileAccess = FileAccess.open(_log_dir().path_join(log_name), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines) + "\n")
		f.close()


# --- AC Package mismatch (Validation 8) -----------------------------------------------------------------------------

func test_a_bake_key_mismatch_at_race_start_excludes_that_client_with_a_message() -> void:
	# Arrange: host, A (slot 2, the host's package) and B (slot 3, the same track baked differently)
	_add_b()
	var cfg: NetConfig = _cfg(PORT_MISMATCH, FAST_PING_INTERVAL)
	_a.remote_set = RemoteKartSet.new(PackedInt32Array([SLOT_B]), cfg.snapshot_buffer_size, cfg.max_extrapolation,
			cfg.contact_extrapolation_max, NetLink.SIM_DT)
	assert_bool(await _connect(cfg)).is_true()
	var a_id: int = _a.my_id()
	var b_id: int = _b.my_id()
	var owners: Array[int] = [HostAggregator.HOST_PEER, HostAggregator.HOST_PEER, a_id, b_id]
	assert_bool(_host.start_race(_race_config(owners))).is_true()
	assert_bool(await _wait(func() -> bool: return _a_config != null and _b_config != null)).is_true()
	# Act
	var a_code: int = _a.report_package(true, SOURCE, KEY_HOST)
	var b_code: int = _b.report_package(true, SOURCE, KEY_OTHER)
	var done: bool = await _wait(func() -> bool: return (not _completed.is_empty() and _b_order.size() == 2
			and not _left.is_empty() and not _a_left.is_empty()))
	await _frames(HOLD_FRAMES)
	# Assert: B excluded with the reason on both sides, A ready, B's slot freed by the peer-left path
	assert_bool(done).is_true()
	assert_int(a_code).is_equal(RaceConfig.ReadyCode.OK)
	assert_int(b_code).is_equal(RaceConfig.ReadyCode.BAKE_MISMATCH)
	var reason: String = "track package test_track baked differently (bake_key bbbbbbbbbbbb..., the host's aaaaaaaaaaaa...)"
	assert_array(_excluded).is_equal([[b_id, RaceConfig.ReadyCode.BAKE_MISMATCH, reason]])
	assert_bool(_logged("host [net] excluded peer %d from the race: %s" % [b_id, reason])).is_true()
	assert_array(_b_excluded).is_equal([[RaceConfig.ReadyCode.BAKE_MISMATCH, reason]])
	assert_bool(_logged("B [net] excluded from the race by the host: " + reason)).is_true()
	assert_array(_completed).is_equal([[a_id]])
	assert_array(_a_excluded).is_empty()
	assert_array(_left).is_equal([[b_id, [SLOT_B]]])
	assert_array(Array(_host.peers())).is_equal([a_id])
	assert_bool(_b_host_lost).is_false()
	assert_bool(_host.is_waiting_for_ready()).is_false()
	# The notice reached B before its connection closed
	assert_array(Array(_b_order)).is_equal(["excluded", "disconnected"])
	# The other client learns B left and its slot goes stale
	assert_array(_a_left).is_equal([[b_id, [SLOT_B]]])
	assert_bool(_a.remote_set.view_for_slot(SLOT_B).is_stale()).is_true()


func test_a_client_reporting_ok_with_another_bake_key_is_excluded_by_the_host() -> void:
	# Arrange
	assert_bool(await _connect(_cfg(PORT_FORGED, QUIET_PING_INTERVAL))).is_true()
	assert_bool(await _start_with_a()).is_true()
	var a_id: int = _a.my_id()
	# Act: the code says OK, the key says otherwise
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_OTHER)
	var done: bool = await _wait(func() -> bool: return not _completed.is_empty() and not _a_excluded.is_empty())
	# Assert
	assert_bool(done).is_true()
	assert_int(int(_excluded[0][0])).is_equal(a_id)
	assert_int(int(_excluded[0][1])).is_equal(RaceConfig.ReadyCode.BAKE_MISMATCH)
	assert_int(int(_a_excluded[0][0])).is_equal(RaceConfig.ReadyCode.BAKE_MISMATCH)
	assert_array(_completed).is_equal([[]])
	assert_float(_host.race_rtt_max()).is_equal(0.0)


func test_race_ready_timeout_excludes_a_silent_client_and_not_before() -> void:
	# Arrange: the host's clock is injected; A never reports its package
	var cfg: NetConfig = _cfg(PORT_TIMEOUT, QUIET_PING_INTERVAL)
	cfg.race_ready_timeout = READY_TIMEOUT
	_host.now_usec = _fake_clock
	assert_bool(await _connect(cfg)).is_true()
	assert_bool(await _start_with_a()).is_true()
	var a_id: int = _a.my_id()
	var timeout_usec: int = int(READY_TIMEOUT * NetLink.USEC_PER_SEC)
	# Act: one microsecond before the deadline
	_fake_usec += timeout_usec - 1
	await _frames(HOLD_FRAMES)
	# Assert: still waiting
	assert_array(_excluded).is_empty()
	assert_bool(_host.is_waiting_for_ready()).is_true()
	# Act: the deadline
	_fake_usec += 1
	var done: bool = await _wait(func() -> bool: return not _completed.is_empty() and not _a_excluded.is_empty())
	# Assert
	assert_bool(done).is_true()
	var reason: String = "no race_ready reply within 4.0 s"
	assert_array(_excluded).is_equal([[a_id, NetLink.EXCLUDED_NO_REPLY, reason]])
	assert_array(_a_excluded).is_equal([[NetLink.EXCLUDED_NO_REPLY, reason]])
	assert_bool(_logged("host [net] excluded peer %d from the race: %s" % [a_id, reason])).is_true()
	assert_array(_completed).is_equal([[]])


func test_an_ok_reply_waits_for_the_clock_and_its_round_trip_feeds_the_epoch_lead_check() -> void:
	# Arrange: an OK reply is held while the clock has fewer than clock_min_samples samples
	var cfg: NetConfig = _cfg(PORT_RTT, FAST_PING_INTERVAL)
	var min_samples: int = cfg.clock_min_samples
	cfg.clock_min_samples = SAMPLES_NEVER
	assert_bool(await _connect(cfg)).is_true()
	assert_bool(await _start_with_a()).is_true()
	var a_id: int = _a.my_id()
	# Act
	assert_int(_a.report_package(true, SOURCE, KEY_HOST)).is_equal(RaceConfig.ReadyCode.OK)
	await _frames(HOLD_FRAMES)
	# Assert: held
	assert_bool(_logged("A [net] race_ready OK held")).is_true()
	assert_array(_completed).is_empty()
	# Act: the clock is now synced enough
	cfg.clock_min_samples = min_samples
	assert_bool(await _wait(func() -> bool: return not _completed.is_empty())).is_true()
	# Assert: ready with the round trip its clock measured
	assert_array(_completed).is_equal([[a_id]])
	assert_float(_host.race_rtt_max()).is_greater(0.0)
	# Act: a second reply from the same client is not expected
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST)
	assert_bool(await _wait(func() -> bool:
			return _host.metrics.anomaly_count(NetLink.UNEXPECTED_READY) == 1)).is_true()
	assert_array(_completed).is_equal([[a_id]])
	# Act: a race where the client reports a round trip race_epoch_lead does not cover
	assert_bool(await _start_with_a()).is_true()
	_lines.clear()
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_LONG, KEY_HOST)
	assert_bool(await _wait(func() -> bool: return _completed.size() == 2)).is_true()
	# Assert: warned (not refused)
	assert_float(_host.race_rtt_max()).is_equal(RTT_LONG)
	assert_bool(_logged("host [net] warning: race_epoch_lead")).is_true()
	assert_array(_completed[1]).is_equal([a_id])
	# Act: one it covers
	assert_bool(await _start_with_a()).is_true()
	_lines.clear()
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST)
	assert_bool(await _wait(func() -> bool: return _completed.size() == 3)).is_true()
	# Assert
	assert_float(_host.race_rtt_max()).is_equal(RTT_SHORT)
	assert_bool(_logged("race_epoch_lead")).is_false()


# --- Revise (2026-12-05): replies outside the wait, bad values, codes, exclusion seam, clock give-up, rejoin ----------

func test_a_race_ready_before_any_race_is_an_anomaly_and_excludes_no_one() -> void:
	# Arrange
	assert_bool(await _connect(_cfg(PORT_FORGED, QUIET_PING_INTERVAL))).is_true()
	# Act
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST)
	var noted: bool = await _wait(func() -> bool: return _host.metrics.anomaly_count(NetLink.UNEXPECTED_READY) == 1)
	await _frames(HOLD_FRAMES)
	# Assert
	assert_bool(noted).is_true()
	assert_array(_excluded).is_empty()
	assert_array(_completed).is_empty()
	assert_array(Array(_host.peers())).is_equal([_a.my_id()])


func test_a_non_finite_or_negative_round_trip_counts_as_none() -> void:
	# Arrange
	assert_bool(await _connect(_cfg(PORT_FORGED, QUIET_PING_INTERVAL))).is_true()
	var a_id: int = _a.my_id()
	for rtt: float in [NAN, INF, RTT_NEGATIVE]:
		assert_bool(await _start_with_a()).is_true()
		_lines.clear()
		var before: int = _completed.size()
		# Act
		_forge_ready(RaceConfig.ReadyCode.OK, rtt, KEY_HOST)
		var done: bool = await _wait(func() -> bool: return _completed.size() == before + 1)
		# Assert: ready, the round trip counted as 0, no epoch-lead warning
		assert_bool(done).is_true()
		assert_array(_completed[before]).is_equal([a_id])
		assert_float(_host.race_rtt_max()).is_equal(0.0)
		assert_bool(_logged("race_epoch_lead")).is_false()


func test_an_oversized_bake_key_is_dropped_and_a_non_hex_one_is_shown_as_invalid() -> void:
	# Arrange
	assert_bool(await _connect(_cfg(PORT_FORGED, QUIET_PING_INTERVAL))).is_true()
	assert_bool(await _start_with_a()).is_true()
	var a_id: int = _a.my_id()
	# Act: one character past the cap
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, "a".repeat(NetLink.BAKE_KEY_MAX + 1))
	var noted: bool = await _wait(func() -> bool: return _host.metrics.anomaly_count(NetLink.OVERSIZED_READY) == 1)
	# Assert: dropped before anything read it; A is still waited for
	assert_bool(noted).is_true()
	assert_array(_excluded).is_empty()
	assert_bool(_host.is_waiting_for_ready()).is_true()
	assert_int(_host.metrics.bytes_in_of(NetLink.M_RACE_READY)).is_equal(0)
	# Act: exactly at the cap, not hex
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, "z".repeat(NetLink.BAKE_KEY_MAX))
	var excluded: bool = await _wait(func() -> bool: return not _a_excluded.is_empty())
	# Assert: read (not dropped), a bake mismatch, the key shown as invalid
	assert_bool(excluded).is_true()
	assert_array(_excluded).is_equal([[a_id, RaceConfig.ReadyCode.BAKE_MISMATCH,
			"track package test_track baked differently (bake_key invalid, the host's aaaaaaaaaaaa...)"]])
	assert_int(_host.metrics.anomaly_count(NetLink.OVERSIZED_READY)).is_equal(1)


func test_the_largest_round_trip_of_two_clients_wins_in_either_order_and_a_duplicate_is_listed_once() -> void:
	# Arrange
	_add_b()
	assert_bool(await _connect(_cfg(PORT_MISMATCH, QUIET_PING_INTERVAL))).is_true()
	var a_id: int = _a.my_id()
	var b_id: int = _b.my_id()
	assert_bool(await _start_all()).is_true()
	_lines.clear()
	# Act: A long, twice while B is still waited for; then B short
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_LONG, KEY_HOST)
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_LONG, KEY_HOST)
	assert_bool(await _wait(func() -> bool:
			return _host.metrics.anomaly_count(NetLink.UNEXPECTED_READY) == 1)).is_true()
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST, _b)
	assert_bool(await _wait(func() -> bool: return _completed.size() == 1)).is_true()
	# Assert: A listed once, the long one counts, each peer's own round trip logged
	assert_array(_completed[0]).is_equal([a_id, b_id])
	assert_float(_host.race_rtt_max()).is_equal(RTT_LONG)
	assert_bool(_logged("host [net] warning: race_epoch_lead")).is_true()
	assert_bool(_logged("host [net] peer %d ready (round trip 500 ms)" % a_id)).is_true()
	assert_bool(_logged("host [net] peer %d ready (round trip 125 ms)" % b_id)).is_true()
	# Act: the other order
	assert_bool(await _start_all()).is_true()
	_lines.clear()
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST)
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_LONG, KEY_HOST, _b)
	assert_bool(await _wait(func() -> bool: return _completed.size() == 2)).is_true()
	# Assert
	assert_array(_completed[1]).contains_exactly_in_any_order([a_id, b_id])
	assert_float(_host.race_rtt_max()).is_equal(RTT_LONG)
	assert_bool(_logged("host [net] warning: race_epoch_lead")).is_true()


func test_each_refusal_code_is_excluded_with_its_own_reason() -> void:
	# Arrange: three clients
	_add_b()
	_add_c()
	assert_bool(await _connect(_cfg(PORT_RTT, QUIET_PING_INTERVAL))).is_true()
	assert_bool(await _start_all()).is_true()
	# Act: A has no package, B another track file, C sends a code outside ReadyCode
	var a_code: int = _a.report_package(false, "", "")
	var b_code: int = _b.report_package(true, KEY_OTHER, KEY_HOST)
	_forge_ready(CODE_UNKNOWN, RTT_SHORT, KEY_HOST, _c)
	var done: bool = await _wait(func() -> bool: return (_completed.size() == 1 and not _a_excluded.is_empty()
			and not _b_excluded.is_empty() and not _c_excluded.is_empty()))
	# Assert
	assert_bool(done).is_true()
	assert_int(a_code).is_equal(RaceConfig.ReadyCode.TRACK_MISSING)
	assert_int(b_code).is_equal(RaceConfig.ReadyCode.SOURCE_MISMATCH)
	assert_array(_a_excluded).is_equal([[RaceConfig.ReadyCode.TRACK_MISSING, "no track package test_track"]])
	assert_array(_b_excluded).is_equal([[RaceConfig.ReadyCode.SOURCE_MISMATCH,
			"a different track file for test_track (source_sha256 differs)"]])
	assert_array(_c_excluded).is_equal([[NetLink.EXCLUDED_BAD_CODE, "unknown race_ready code 9"]])
	assert_array(_completed).is_equal([[]])


func test_an_excluded_client_still_connected_gets_nothing_and_its_messages_are_dropped() -> void:
	# Arrange: the host keeps excluded clients connected (no-op refuse_peer) and runs on an injected clock
	var cfg: NetConfig = _cfg(PORT_TIMEOUT, QUIET_PING_INTERVAL)
	cfg.race_ready_timeout = READY_TIMEOUT
	_host.now_usec = _fake_clock
	_host.refuse_peer = _no_refuse
	var on_a: Array[PackedByteArray] = []
	_a.snapshot_packet.connect(func(b: PackedByteArray, _f: int) -> void: on_a.append(b))
	var events_on_host: Array[PackedByteArray] = []
	_host.event_received.connect(func(b: PackedByteArray, _f: int) -> void: events_on_host.append(b))
	assert_bool(await _connect(cfg)).is_true()
	assert_bool(await _start_with_a()).is_true()
	_fake_usec += int(READY_TIMEOUT * NetLink.USEC_PER_SEC)
	assert_bool(await _wait(func() -> bool: return not _a_excluded.is_empty() and not _completed.is_empty())).is_true()
	assert_bool(_a.is_connected_to_host()).is_true()
	var bytes_before: int = _host.metrics.bytes_in
	# Act: A sends a record of its slot, a BUMP it owns, a ping and a late OK
	_a.send_snapshots(_record_packet(SLOT_A), HostAggregator.HOST_PEER)
	_a.send_event(_bump(SLOT_BOT, SLOT_A), HostAggregator.HOST_PEER)
	_a.rpc_id(HostAggregator.HOST_PEER, NetLink.M_PING, 0)
	_forge_ready(RaceConfig.ReadyCode.OK, RTT_SHORT, KEY_HOST)
	var dropped: bool = await _wait(func() -> bool:
			return _host.metrics.anomaly_count(NetLink.EXCLUDED_PEER_MESSAGE) == 4)
	var sent: int = _host.send_host_snapshots([] as Array[NetKartRecord])
	await _frames(HOLD_FRAMES)
	# Assert: all four arrived and were dropped; A gets no snapshot and no pong; the race stays without A
	assert_bool(dropped).is_true()
	assert_int(_host.metrics.bytes_in).is_greater(bytes_before)
	assert_object(_host.aggregator.held_record(SLOT_A)).is_null()
	assert_array(events_on_host).is_empty()
	assert_int(_host.metrics.bytes_out_of(NetLink.M_PONG)).is_equal(0)
	assert_int(_host.metrics.anomaly_count(NetLink.UNEXPECTED_READY)).is_equal(0)
	assert_array(_completed).is_equal([[]])
	assert_float(_host.race_rtt_max()).is_equal(0.0)
	assert_int(sent).is_equal(0)
	assert_array(on_a).is_empty()
	assert_array(Array(_host.peers())).is_empty()


func test_a_client_whose_clock_never_syncs_sends_clock_not_synced_after_race_ready_timeout() -> void:
	# Arrange: the host's real clock never reaches its timeout; the client's clock is injected
	var cfg: NetConfig = _cfg(PORT_FORGED, QUIET_PING_INTERVAL)
	cfg.race_ready_timeout = READY_TIMEOUT_LONG
	cfg.clock_min_samples = SAMPLES_NEVER
	assert_bool(await _connect(cfg)).is_true()
	assert_bool(await _start_with_a()).is_true()
	var a_id: int = _a.my_id()
	_a.now_usec = _fake_clock
	assert_int(_a.report_package(true, SOURCE, KEY_HOST)).is_equal(RaceConfig.ReadyCode.OK)
	# Act: one microsecond before the client gives up
	_fake_usec += int(READY_TIMEOUT_LONG * NetLink.USEC_PER_SEC) - 1
	await _frames(HOLD_FRAMES)
	# Assert: still held
	assert_array(_excluded).is_empty()
	assert_bool(_host.is_waiting_for_ready()).is_true()
	# Act: the bound
	_fake_usec += 1
	var excluded: bool = await _wait(func() -> bool: return not _a_excluded.is_empty())
	# Assert
	assert_bool(excluded).is_true()
	assert_array(_excluded).is_equal([[a_id, RaceConfig.ReadyCode.CLOCK_NOT_SYNCED, "clock not synced with the host"]])
	assert_bool(_logged("A [net] race_ready %d sent" % RaceConfig.ReadyCode.CLOCK_NOT_SYNCED)).is_true()


func test_a_client_that_leaves_and_joins_again_has_no_race_config_or_held_reply() -> void:
	# Arrange: A holds an OK reply for the clock
	var cfg: NetConfig = _cfg(PORT_RTT, FAST_PING_INTERVAL)
	var min_samples: int = cfg.clock_min_samples
	cfg.clock_min_samples = SAMPLES_NEVER
	assert_bool(await _connect(cfg)).is_true()
	assert_bool(await _start_with_a()).is_true()
	assert_int(_a.report_package(true, SOURCE, KEY_HOST)).is_equal(RaceConfig.ReadyCode.OK)
	# Act: leave (the host's wait ends without A), join again, let the clock sync
	_a.close()
	assert_bool(await _wait(func() -> bool: return _completed.size() == 1)).is_true()
	assert_int(_a.join(LOCALHOST, cfg)).is_equal(OK)
	assert_bool(await _wait(func() -> bool: return _a.is_connected_to_host() and _host.peers().size() == 1)).is_true()
	cfg.clock_min_samples = min_samples
	assert_bool(await _wait(func() -> bool: return _a.clock.sample_count() >= min_samples)).is_true()
	await _frames(HOLD_FRAMES)
	# Assert: nothing from the old race survives
	assert_int(_a.report_package(true, SOURCE, KEY_HOST)).is_equal(-1)
	assert_int(_host.metrics.anomaly_count(NetLink.UNEXPECTED_READY)).is_equal(0)
	assert_int(_host.metrics.bytes_in_of(NetLink.M_RACE_READY)).is_equal(0)


# --- AC V4 coexistence (Validation 8, probe V4) ---------------------------------------------------------------------

func test_a_new_v10_client_is_refused_by_the_frozen_v9_host_with_a_message(timeout := 300000) -> void:
	# Arrange: the frozen game hosts on its own port, unchanged, and quits by itself after FROZEN_HOST_LIFE_S
	_assert_port_free(PORT_FROZEN_HOST)
	var frozen_log: String = _start_frozen(PackedStringArray(["--host", "--port=%d" % PORT_FROZEN_HOST, "--players=2",
			"--bots=0", "--quit-after=%d" % FROZEN_HOST_LIFE_S]), "v10_client_vs_frozen_v9_host.frozen_host.log")
	var cfg: NetConfig = _cfg(PORT_FROZEN_HOST, QUIET_PING_INTERVAL)
	assert_int(_a.join(LOCALHOST, cfg)).is_equal(OK)
	# Act: join until the frozen host answers (it may still be loading; ENet gives up after a while, so rejoin)
	var start: int = Time.get_ticks_msec()
	while _a_failed_version == 0 and Time.get_ticks_msec() - start < FROZEN_WAIT_MS:
		if _a_conn_failed:
			_a_conn_failed = false
			assert_int(_a.join(LOCALHOST, cfg)).is_equal(OK)
		await get_tree().process_frame
	var host_said: bool = await _wait(func() -> bool:
			return _read(frozen_log).contains("it runs version %d, this host %d" % [SnapshotCodec.VERSION, FROZEN_VERSION]))
	# The log file shows the line while the frozen host still runs (Godot's --log-file flushes on print here)
	var running_when_read: bool = OS.is_process_running(_frozen_pid)
	_lines.append("test: frozen host log read while it runs: %s" % running_when_read)
	_save_lines("v10_client_vs_frozen_v9_host.new_client.log")
	# Assert: both sides refuse with a message; the new client never connects
	assert_int(_a_failed_version).is_equal(FROZEN_VERSION)
	assert_bool(_logged("A [net] version check failed: host 9, this build 10")).is_true()
	assert_bool(host_said).is_true()
	assert_bool(running_when_read).is_true()
	assert_bool(_a.is_connected_to_host()).is_false()
	# Stop the frozen host this test started; it is gone within the wait
	assert_int(OS.kill(_frozen_pid)).is_equal(OK)
	assert_bool(await _wait(func() -> bool: return not OS.is_process_running(_frozen_pid))).is_true()


func test_a_frozen_v9_client_is_refused_by_the_new_v10_host_with_a_message(timeout := 300000) -> void:
	# Arrange
	_assert_port_free(PORT_FROZEN_CLIENT)
	assert_int(_host.host(_cfg(PORT_FROZEN_CLIENT, QUIET_PING_INTERVAL))).is_equal(OK)
	# Act: the frozen game joins, unchanged; on the refusal it leaves the network and quits by itself
	var frozen_log: String = _start_frozen(PackedStringArray(["--join=%s:%d" % [LOCALHOST, PORT_FROZEN_CLIENT],
			"--quit-after-race"]), "frozen_v9_client_vs_v10_host.frozen_client.log")
	var refused: bool = await _wait(func() -> bool: return not _refused.is_empty(), FROZEN_WAIT_MS)
	var exited: bool = await _wait(func() -> bool: return not OS.is_process_running(_frozen_pid), FROZEN_WAIT_MS)
	_save_lines("frozen_v9_client_vs_v10_host.new_host.log")
	var text: String = _read(frozen_log)
	# Assert: the host refused version 9 with a message; the frozen client said why and quit
	assert_bool(refused).is_true()
	assert_int(int(_refused[0][1])).is_equal(FROZEN_VERSION)
	assert_bool(_logged("host [net] refused peer %d: it runs version 9, this host 10" % int(_refused[0][0]))).is_true()
	assert_bool(exited).is_true()
	assert_str(text).contains("[net] version check failed: host 10, this build 9")
	assert_str(text).contains("The host runs a different version of the game (host v10, you v9)")
	assert_array(Array(_host.peers())).is_empty()
