extends GdUnitTestSuite
## Core-rebuild story 047, NetMetrics (ADR-0006 section 9, Validation Criteria 6; closes TD-010) and the NetConfig fork
## (ADR-0006 Migration Plan step 3, section 7 values). One block per acceptance criterion: teleports excluded, anomaly,
## view delay, NetConfig, clock fields and factory; then the supporting counters.
##
## Fixture choice: TICK_DT is 1/64 s, a dyadic stand-in for SIM_DT (1/60); send_hz 32 and view_delay_smoothing 0.25 are
## dyadic stand-ins for 30 and 0.05, so every view-delay value below is exact. Records two ticks apart are 1/32 s apart,
## and at TELEPORT_JUMP_SPEED (120 m/s, ADR-0006) the jump threshold over them is exactly 3.75 m.
## Times are injected; nothing reads a clock or the network. The NetConfig block loads the two shipped .tres files: the
## criterion is about those files.

## ADR-0006 section 9 values, passed to the constructor (story 047's NetConfig field list does not include them).
const TELEPORT_JUMP_SPEED: float = 120.0
const ANOMALY_LOG_INTERVAL: float = 1.0
## Dyadic stand-ins (see the header).
const TICK_DT: float = 0.015625
const SEND_HZ: float = 32.0
const SEND_INTERVAL: float = 0.03125
const SMOOTHING: float = 0.25
## RemoteKartView parameters for the end-to-end respawn test (ADR-0006 values).
const BUFFER_SIZE: int = 40
const MAX_EXTRAPOLATION: float = 0.25
const CONTACT_EXTRAPOLATION_MAX: float = 0.1
const SLOT: int = 3

## Steady motion: 8 m/s along x, so each 2-tick step moves exactly STEP_X and the prediction error is exactly 0.
const VEL: Vector3 = Vector3(8.0, 0.0, 0.0)
const STEP_X: float = 0.25
const POS_FAR: Vector3 = Vector3(100.0, 4.0, 60.0)
## The unflagged jump of the criterion, and the jump threshold over two ticks (120 m/s x 1/32 s).
const JUMP_30M: Vector3 = Vector3(30.0, 0.0, 0.0)
const JUMP_THRESHOLD: float = 3.75
## 2^-10: a step past a boundary, exact in binary.
const MARGIN: float = 0.0009765625
const T64: int = 64
## Anomaly-log times: a first line, inside the interval, exactly one interval later.
const NOW_0: float = 10.0
const NOW_HALF: float = 10.5
const NOW_FLUSH_EARLY: float = 10.75
const NOW_1: float = 11.0
const NOW_1_HALF: float = 11.5
const NOW_2: float = 12.0

## View-delay lateness values (seconds) and their expected results with SMOOTHING and SEND_INTERVAL.
const LATE_LOW: float = 0.0625
const LATE_HIGH: float = 0.125
const LATE_MID: float = 0.09375
## Peer with arrivals LATE_LOW then LATE_HIGH: avg 0.078125, dev 0.01171875, avg + 2 dev = 0.1015625.
const DELAY_MAX_OF_THREE: float = 0.15625
const DELAY_WITHOUT_HIGH: float = 0.125
const DELAY_WITH_DEVIATION: float = 0.1328125
const LATE_HUGE: float = 1.0
const PEER_A: int = 11
const PEER_B: int = 22
const PEER_C: int = 33

## NetConfig files (the criterion is about these exact files).
const CORE_TRES: String = "res://assets/data/core/net_config.tres"
const FROZEN_TRES: String = "res://assets/data/net/net_config.tres"
## ADR-0006 values of the new fields (section 7, section 8, Sync parameters).
const ADR_CONTACT_EXTRAPOLATION_MAX: float = 0.1
const ADR_CLOCK_SAMPLE_WINDOW: int = 16
const ADR_CLOCK_MIN_SAMPLES: int = 4
const ADR_CLOCK_DEADBAND: float = 0.002
const ADR_CLOCK_SLEW_RATE: float = 0.02
const ADR_CLOCK_SNAP_THRESHOLD: float = 0.25
const ADR_CATCH_UP_TICKS_MAX: int = 3
const ADR_RESYNC_TICKS: int = 30
## Existing fields the new core relies on (story 047 brief: confirm they are in the core config).
const ADR_SNAPSHOT_BUFFER_SIZE: int = 40
const ADR_MAX_EXTRAPOLATION: float = 0.25
const NEW_FIELDS: Array[String] = ["contact_extrapolation_max", "clock_sample_window", "clock_min_samples",
		"clock_deadband", "clock_slew_rate", "clock_snap_threshold", "catch_up_ticks_max", "resync_ticks"]

## ClockSync.from_config fixtures: dyadic, distinct values so a swapped field shows.
const CLOCK_BASE: float = 2.0
const CLOCK_DELTA: float = 0.125
const RTT_CLEAN_USEC: int = 125000
const RTT_QUEUED_USEC: int = 250000
const CFG_DEADBAND: float = 0.0625
const CFG_SLEW_RATE: float = 0.5
const CFG_SNAP_THRESHOLD: float = 0.25
const CFG_SNAP_ERR: float = 0.375
const CLOCK_DT: float = 0.015625

## RTT samples (seconds) for the smoothing check: first sets, second is lerped by rtt_smoothing 0.25.
const RTT_1: float = 0.125
const RTT_2: float = 0.25
const RTT_SMOOTHED: float = 0.15625


func _cfg() -> NetConfig:
	var cfg := NetConfig.new()
	cfg.send_hz = SEND_HZ
	cfg.view_delay_smoothing = SMOOTHING
	cfg.rtt_smoothing = SMOOTHING
	return cfg


func _metrics(lines: Array[String] = []) -> NetMetrics:
	return NetMetrics.new(_cfg(), TICK_DT, TELEPORT_JUMP_SPEED, ANOMALY_LOG_INTERVAL,
			func(line: String) -> void: lines.append(line))


func _rec(tick: int, epoch: int, pos: Vector3, vel: Vector3) -> NetKartRecord:
	var r := NetKartRecord.new()
	r.slot = SLOT
	r.tick = tick
	r.teleport_epoch = epoch
	r.position = pos
	r.velocity = vel
	return r


## Pushes each record into view and, for each accepted one, calls record_prediction with the previous accepted record
## and view.last_push_teleported, as the receive path does. Returns the records accepted.
func _feed(view: RemoteKartView, metrics: NetMetrics, records: Array[NetKartRecord], now: float) -> int:
	var prev: NetKartRecord = null
	var accepted: int = 0
	for rec: NetKartRecord in records:
		if view.push(rec):
			metrics.record_prediction(prev, rec, view.last_push_teleported, now)
			prev = rec
			accepted += 1
	return accepted


func _view() -> RemoteKartView:
	return RemoteKartView.new(SLOT, BUFFER_SIZE, MAX_EXTRAPOLATION, CONTACT_EXTRAPOLATION_MAX, TICK_DT)


# --- AC 1: teleports excluded (TD-010) --------------------------------------------------------------------------------

func test_respawn_sequence_gives_no_prediction_error_sample_and_one_teleport_count() -> void:
	# Arrange: three steady records, then a respawn (epoch 0 -> 1, 116 m away) and one steady record after it.
	var lines: Array[String] = []
	var m := _metrics(lines)
	var v := _view()
	var before: Array[NetKartRecord] = [_rec(T64, 0, Vector3.ZERO, VEL), _rec(T64 + 2, 0, Vector3(STEP_X, 0.0, 0.0), VEL),
			_rec(T64 + 4, 0, Vector3(2.0 * STEP_X, 0.0, 0.0), VEL)]
	var respawn: Array[NetKartRecord] = [_rec(T64 + 6, 1, POS_FAR, VEL)]
	var after: Array[NetKartRecord] = [_rec(T64 + 8, 1, POS_FAR + Vector3(STEP_X, 0.0, 0.0), VEL)]
	_feed(v, m, before, NOW_0)
	var teleports_before: int = m.teleports
	var samples_before: int = m.prediction_samples
	# Act: the respawn record goes through the same view, so last_push_teleported carries the epoch decision
	var prev: NetKartRecord = before[before.size() - 1]
	assert_bool(v.push(respawn[0])).is_true()
	m.record_prediction(prev, respawn[0], v.last_push_teleported, NOW_0)
	# Assert: one teleport, no sample, no anomaly
	assert_int(m.teleports - teleports_before).is_equal(1)
	assert_int(m.prediction_samples - samples_before).is_equal(0)
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(0)
	# The steady record after it is measured against the respawned pose, so the jump never enters the error
	assert_bool(v.push(after[0])).is_true()
	m.record_prediction(respawn[0], after[0], v.last_push_teleported, NOW_0)
	assert_int(m.prediction_samples).is_equal(3)
	assert_float(m.prediction_error_max).is_equal(0.0)
	assert_float(m.prediction_error_average()).is_equal(0.0)
	assert_int(m.teleports).is_equal(2)
	assert_array(lines).is_empty()


func test_respawn_with_the_flagged_record_lost_is_still_one_teleport_and_no_sample() -> void:
	# Arrange: tick 68 (the flagged record) was lost; tick 70 already carries epoch 1
	var m := _metrics()
	var v := _view()
	var records: Array[NetKartRecord] = [_rec(T64, 0, Vector3.ZERO, VEL), _rec(T64 + 2, 0, Vector3(STEP_X, 0.0, 0.0), VEL),
			_rec(T64 + 6, 1, POS_FAR, VEL)]
	# Act
	_feed(v, m, records, NOW_0)
	# Assert: the first record and the respawn are teleports; only the 64 -> 66 step is a sample
	assert_int(m.teleports).is_equal(2)
	assert_int(m.prediction_samples).is_equal(1)
	assert_float(m.prediction_error_max).is_equal(0.0)
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(0)


func test_first_record_is_a_teleport_with_no_previous_record() -> void:
	# Arrange
	var m := _metrics()
	var v := _view()
	var first := _rec(T64, 0, POS_FAR, VEL)
	assert_bool(v.push(first)).is_true()
	# Act
	m.record_prediction(null, first, v.last_push_teleported, NOW_0)
	# Assert
	assert_bool(v.last_push_teleported).is_true()
	assert_int(m.teleports).is_equal(1)
	assert_int(m.prediction_samples).is_equal(0)


# --- AC 2: unflagged jump anomaly -------------------------------------------------------------------------------------

func test_unflagged_30m_jump_gives_one_rate_limited_unflagged_jump_anomaly_and_an_error_sample() -> void:
	# Arrange: same epoch, 30 m in 1/32 s (960 m/s, far over 120 m/s)
	var lines: Array[String] = []
	var m := _metrics(lines)
	var v := _view()
	var records: Array[NetKartRecord] = [_rec(T64, 0, Vector3.ZERO, Vector3.ZERO), _rec(T64 + 2, 0, JUMP_30M, Vector3.ZERO)]
	# Act
	_feed(v, m, records, NOW_0)
	# Assert: one anomaly, one line with the count since the last line, and the jump still counted as error
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(1)
	assert_array(lines).is_equal(["[net-anomaly] unflagged_jump count=1"])
	assert_int(m.prediction_samples).is_equal(1)
	assert_float(m.prediction_error_max).is_equal(JUMP_30M.x)
	assert_int(m.teleports).is_equal(1)


func test_unflagged_jump_lines_are_one_per_interval_with_the_count_since_the_last_line() -> void:
	# Arrange
	var lines: Array[String] = []
	var m := _metrics(lines)
	var a := _rec(T64, 0, Vector3.ZERO, Vector3.ZERO)
	var b := _rec(T64 + 2, 0, JUMP_30M, Vector3.ZERO)
	# Act / Assert: a line at 10 s; none at 10.5 s or in a flush at 10.75 s
	m.record_prediction(a, b, false, NOW_0)
	m.record_prediction(a, b, false, NOW_HALF)
	assert_int(m.flush_anomaly_log(NOW_FLUSH_EARLY)).is_equal(0)
	assert_int(lines.size()).is_equal(1)
	# exactly one interval later: a line carrying both jumps since the last line
	m.record_prediction(a, b, false, NOW_1)
	assert_array(lines).is_equal(["[net-anomaly] unflagged_jump count=1", "[net-anomaly] unflagged_jump count=2"])
	# a suppressed jump is written by the flush once the interval has passed
	m.record_prediction(a, b, false, NOW_1_HALF)
	assert_int(m.flush_anomaly_log(NOW_2)).is_equal(1)
	assert_str(lines[2]).is_equal("[net-anomaly] unflagged_jump count=1")
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(4)
	assert_int(m.flush_anomaly_log(NOW_2 + ANOMALY_LOG_INTERVAL)).is_equal(0)


func test_jump_exactly_at_teleport_jump_speed_is_not_an_anomaly_and_2_pow_minus_10_past_it_is() -> void:
	# Arrange: a still kart moving exactly 120 m/s x 1/32 s, then 2^-10 m more
	var m := _metrics()
	var a := _rec(T64, 0, Vector3.ZERO, Vector3.ZERO)
	var at := _rec(T64 + 2, 0, Vector3(JUMP_THRESHOLD, 0.0, 0.0), Vector3.ZERO)
	var past := _rec(T64 + 2, 0, Vector3(JUMP_THRESHOLD + MARGIN, 0.0, 0.0), Vector3.ZERO)
	# Act / Assert
	m.record_prediction(a, at, false, NOW_0)
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(0)
	m.record_prediction(a, past, false, NOW_0)
	assert_int(m.anomaly_count(NetMetrics.UNFLAGGED_JUMP)).is_equal(1)
	assert_int(m.prediction_samples).is_equal(2)


# --- AC 3: view delay is the maximum over peers -----------------------------------------------------------------------

func test_view_delay_is_the_maximum_over_peers_plus_one_send_interval() -> void:
	# Arrange
	var m := _metrics()
	# Act: the largest lateness is not the last arrival
	m.record_arrival(PEER_A, LATE_LOW)
	m.record_arrival(PEER_B, LATE_HIGH)
	m.record_arrival(PEER_C, LATE_MID)
	# Assert
	assert_float(m.view_delay).is_equal(DELAY_MAX_OF_THREE)
	assert_float(m.view_delay).is_equal(LATE_HIGH + SEND_INTERVAL)
	assert_int(m.snapshots).is_equal(3)
	# Act: the slowest peer leaves
	m.forget_peer(PEER_B)
	# Assert
	assert_float(m.view_delay).is_equal(DELAY_WITHOUT_HIGH)


func test_view_delay_takes_each_peers_average_plus_two_deviations() -> void:
	# Arrange: peer A averages 0.078125 with deviation 0.01171875 (0.1015625 with the margin); peer B sits at 0.09375,
	# above A's average but below A's average plus two deviations.
	var m := _metrics()
	# Act
	m.record_arrival(PEER_A, LATE_LOW)
	m.record_arrival(PEER_A, LATE_HIGH)
	m.record_arrival(PEER_B, LATE_MID)
	# Assert
	assert_float(m.view_delay).is_equal(DELAY_WITH_DEVIATION)


func test_view_delay_is_clamped_to_its_bounds() -> void:
	# Arrange
	var m := _metrics()
	var cfg := NetConfig.new()
	# Assert: no peer yet, so only the send interval, under the minimum
	assert_float(m.view_delay).is_equal(cfg.view_delay_min)
	# Act / Assert
	m.record_arrival(PEER_A, LATE_HUGE)
	assert_float(m.view_delay).is_equal(cfg.view_delay_max)
	m.forget_peer(PEER_A)
	m.record_arrival(PEER_B, -LATE_HUGE)
	assert_float(m.view_delay).is_equal(cfg.view_delay_min)
	# a non-finite lateness changes nothing
	m.record_arrival(PEER_B, NAN)
	assert_int(m.snapshots).is_equal(2)


# --- AC 4: NetConfig fork -----------------------------------------------------------------------------------------------

func test_net_config_new_fields_default_to_the_adr_values() -> void:
	# Arrange / Act
	var cfg := NetConfig.new()
	# Assert
	assert_float(cfg.contact_extrapolation_max).is_equal(ADR_CONTACT_EXTRAPOLATION_MAX)
	assert_int(cfg.clock_sample_window).is_equal(ADR_CLOCK_SAMPLE_WINDOW)
	assert_int(cfg.clock_min_samples).is_equal(ADR_CLOCK_MIN_SAMPLES)
	assert_float(cfg.clock_deadband).is_equal(ADR_CLOCK_DEADBAND)
	assert_float(cfg.clock_slew_rate).is_equal(ADR_CLOCK_SLEW_RATE)
	assert_float(cfg.clock_snap_threshold).is_equal(ADR_CLOCK_SNAP_THRESHOLD)
	assert_int(cfg.catch_up_ticks_max).is_equal(ADR_CATCH_UP_TICKS_MAX)
	assert_int(cfg.resync_ticks).is_equal(ADR_RESYNC_TICKS)


func test_core_net_config_is_the_frozen_config_field_for_field_plus_the_new_values() -> void:
	# Arrange
	var core: NetConfig = load(CORE_TRES) as NetConfig
	var frozen: NetConfig = load(FROZEN_TRES) as NetConfig
	assert_object(core).is_not_null()
	assert_object(frozen).is_not_null()
	# Act / Assert: every script field equal (the frozen file has no new field, so it loads their defaults)
	var compared: int = 0
	for p: Dictionary in core.get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var field: String = p["name"]
		assert_that(core.get(field)).override_failure_message("field %s differs" % field).is_equal(frozen.get(field))
		compared += 1
	assert_int(compared).is_greater(NEW_FIELDS.size())
	# The existing fields the new core relies on are there with the ADR values
	assert_int(core.snapshot_buffer_size).is_equal(ADR_SNAPSHOT_BUFFER_SIZE)
	assert_float(core.max_extrapolation).is_equal(ADR_MAX_EXTRAPOLATION)


func test_core_tres_writes_every_new_field_and_the_frozen_tres_none() -> void:
	# Arrange
	var core_text: String = FileAccess.get_file_as_string(CORE_TRES)
	var frozen_text: String = FileAccess.get_file_as_string(FROZEN_TRES)
	assert_str(core_text).is_not_empty()
	assert_str(frozen_text).is_not_empty()
	# Act / Assert
	for field: String in NEW_FIELDS:
		assert_bool(core_text.contains("\n%s = " % field)).override_failure_message("core lacks " + field).is_true()
		assert_bool(frozen_text.contains(field)).override_failure_message("frozen has " + field).is_false()


# --- AC 5: clock fields and ClockSync.from_config -----------------------------------------------------------------------

func test_shipped_core_tres_clock_fields_equal_the_adr_values() -> void:
	# Arrange / Act
	var core: NetConfig = load(CORE_TRES) as NetConfig
	# Assert
	assert_float(core.contact_extrapolation_max).is_equal(ADR_CONTACT_EXTRAPOLATION_MAX)
	assert_int(core.clock_sample_window).is_equal(ADR_CLOCK_SAMPLE_WINDOW)
	assert_int(core.clock_min_samples).is_equal(ADR_CLOCK_MIN_SAMPLES)
	assert_float(core.clock_deadband).is_equal(ADR_CLOCK_DEADBAND)
	assert_float(core.clock_slew_rate).is_equal(ADR_CLOCK_SLEW_RATE)
	assert_float(core.clock_snap_threshold).is_equal(ADR_CLOCK_SNAP_THRESHOLD)
	assert_int(core.catch_up_ticks_max).is_equal(ADR_CATCH_UP_TICKS_MAX)
	assert_int(core.resync_ticks).is_equal(ADR_RESYNC_TICKS)


## Adds a sample with RTT rtt_usec and offset exactly `offset` (t0 = 0, t1 = t2, symmetric path).
func _clock_sample(sync: ClockSync, offset: float, rtt_usec: int) -> void:
	var half_rtt: float = float(rtt_usec) / ClockSync.USEC_PER_SEC / 2.0
	assert_bool(sync.add_sample(0, offset + half_rtt, offset + half_rtt, rtt_usec)).is_true()


func test_from_config_takes_the_window_from_clock_sample_window() -> void:
	# Arrange: a clean sample, then a queued one with another offset
	var one := NetConfig.new()
	one.clock_sample_window = 1
	var sixteen := NetConfig.new()
	var narrow: ClockSync = ClockSync.from_config(one)
	var wide: ClockSync = ClockSync.from_config(sixteen)
	# Act
	for sync: ClockSync in [narrow, wide]:
		_clock_sample(sync, CLOCK_BASE, RTT_CLEAN_USEC)
		_clock_sample(sync, CLOCK_BASE + CLOCK_DELTA, RTT_QUEUED_USEC)
	# Assert: a window of one follows the newest sample; the shipped window keeps the clean one
	assert_float(narrow.estimate()).is_equal(CLOCK_BASE + CLOCK_DELTA)
	assert_float(wide.estimate()).is_equal(CLOCK_BASE)


func test_from_config_takes_deadband_slew_rate_and_snap_threshold_from_the_config() -> void:
	# Arrange: distinct dyadic values, so a swapped field changes a result
	var cfg := NetConfig.new()
	cfg.clock_deadband = CFG_DEADBAND
	cfg.clock_slew_rate = CFG_SLEW_RATE
	cfg.clock_snap_threshold = CFG_SNAP_THRESHOLD
	# Act / Assert: an error equal to the deadband is left alone
	var dead: ClockSync = ClockSync.from_config(cfg)
	_clock_sample(dead, CLOCK_BASE, RTT_CLEAN_USEC)
	_clock_sample(dead, CLOCK_BASE + CFG_DEADBAND, RTT_CLEAN_USEC)
	dead.step(CLOCK_DT)
	assert_float(dead.offset_applied()).is_equal(CLOCK_BASE)
	# an error between deadband and snap threshold slews by slew_rate * dt
	var slew: ClockSync = ClockSync.from_config(cfg)
	_clock_sample(slew, CLOCK_BASE, RTT_CLEAN_USEC)
	_clock_sample(slew, CLOCK_BASE + CLOCK_DELTA, RTT_CLEAN_USEC)
	slew.step(CLOCK_DT)
	assert_float(slew.offset_applied()).is_equal(CLOCK_BASE + CFG_SLEW_RATE * CLOCK_DT)
	assert_int(slew.snap_count()).is_equal(0)
	# an error past the snap threshold snaps
	var snap: ClockSync = ClockSync.from_config(cfg)
	_clock_sample(snap, CLOCK_BASE, RTT_CLEAN_USEC)
	_clock_sample(snap, CLOCK_BASE + CFG_SNAP_ERR, RTT_CLEAN_USEC)
	snap.step(CLOCK_DT)
	assert_float(snap.offset_applied()).is_equal(CLOCK_BASE + CFG_SNAP_ERR)
	assert_int(snap.snap_count()).is_equal(1)


# --- Supporting counters (ADR-0006 section 9) ---------------------------------------------------------------------------

func test_record_frame_counts_posed_frames_and_extrapolated_ones() -> void:
	# Arrange
	var m := _metrics()
	# Act
	for state: int in [RemoteKartView.SampleState.INTERPOLATED, RemoteKartView.SampleState.HELD,
			RemoteKartView.SampleState.EXTRAPOLATED, RemoteKartView.SampleState.EXTRAPOLATED,
			RemoteKartView.SampleState.EMPTY, RemoteKartView.SampleState.STALE, RemoteKartView.REFUSED]:
		m.record_frame(state)
	# Assert
	assert_int(m.frames).is_equal(4)
	assert_int(m.extrapolated_frames).is_equal(2)
	assert_float(m.extrapolated_percent()).is_equal(50.0)


func test_record_rtt_first_sample_sets_then_smooths_and_keeps_the_max() -> void:
	# Arrange
	var m := _metrics()
	# Act
	m.record_rtt(RTT_1)
	m.record_rtt(RTT_2)
	m.record_rtt(NAN)
	m.record_rtt(-RTT_1)
	# Assert
	assert_float(m.rtt).is_equal(RTT_SMOOTHED)
	assert_float(m.rtt_max).is_equal(RTT_2)


func test_record_clock_copies_error_and_offset_and_decode_failures_count() -> void:
	# Arrange
	var m := _metrics()
	var sync: ClockSync = ClockSync.from_config(NetConfig.new())
	_clock_sample(sync, CLOCK_BASE, RTT_CLEAN_USEC)
	_clock_sample(sync, CLOCK_BASE + CLOCK_DELTA, RTT_CLEAN_USEC)
	# Act
	m.record_clock(sync)
	m.note_decode_failure()
	# Assert
	assert_float(m.clock_err).is_equal(CLOCK_DELTA)
	assert_float(m.clock_offset).is_equal(CLOCK_BASE)
	assert_int(m.decode_failures).is_equal(1)
	assert_float(m.prediction_error_average()).is_equal(0.0)
	assert_float(m.extrapolated_percent()).is_equal(0.0)
