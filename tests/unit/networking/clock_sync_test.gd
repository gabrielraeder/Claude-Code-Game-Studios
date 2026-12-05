extends GdUnitTestSuite
## Core-rebuild story 045, ClockSync (ADR-0006 section 7 and Validation Criteria 3). One block per acceptance criterion:
## converges, first sample, monotonic and snap; plus the min-RTT filter itself. Times are injected: a simulated link with
## a fixed-seed RandomNumberGenerator draws delays and loss in integer microseconds, so every run sees the same numbers.
## No test reads a real clock.
##
## AC 1 reading (asserted): "150 ms RTT +/- 30 ms jitter, 5% loss" is taken as 75 ms each way with each one-way delay
## uniform in +/-15 ms (RTT 120-180 ms) and 5% loss drawn separately on the ping and on the pong. The harsher reading,
## +/-30 ms on each direction (RTT 90-210 ms), is simulated and printed only, never asserted.
##
## "Clock err" in AC 1 is the TRUE error: synced_session_time(now) minus the true host session time at that local time,
## sampled at every simulated frame. It is what these tests measure. It is not ClockSync.last_error (estimate minus
## applied offset), which cannot see the path asymmetry of the sample the estimate came from.
##
## AC 1 is statistical (owner decision 2026-12-04): over the 60-seed sweep at +/-15 ms each way, at least 57/60 seeds
## reach |err| < 5 ms at some frame at or before 8 s, and at least 45/60 keep |err| < 5 ms at every frame from 8 s to
## the end of the 30 s run. The median settle time is printed, not asserted. Measured counts:
## production/qa/evidence/core-rebuild-story-045/ac1_sweep_counts.txt (59/60 and 49/60 when the owner chose the bars).

## ADR-0006 "Sync parameters" values (the same as NetConfig's clock_* fields since story 047), passed to the constructor.
const WINDOW: int = 16
const DEADBAND: float = 0.002
const SLEW_RATE: float = 0.02
const SNAP_THRESHOLD: float = 0.25
## NetConfig.ping_interval (0.5 s) in microseconds.
const PING_INTERVAL_USEC: int = 500000

## Design point (ADR-0006 OQ-7, Validation 3): 150 ms RTT +/- 30 ms jitter, 5% loss. Read as 75 ms each way with each
## one-way delay uniform in +/-15 ms, so the RTT spans 120-180 ms (150 +/- 30). Loss is drawn per direction.
const ONE_WAY_USEC: int = 75000
const ONE_WAY_JITTER_USEC: int = 15000
## The harsher reading (+/-30 ms on each direction, RTT 90-210 ms), measured and printed only.
const ONE_WAY_JITTER_HARSH_USEC: int = 30000
const LOSS: float = 0.05
## Host time between receiving a ping and sending the pong; random so the test shows t2 - t1 drops out.
const HOST_PROCESS_MAX_USEC: int = 10000
## Client frame period (60 Hz, rounded to a whole microsecond) and the client's local clock at session start.
const FRAME_USEC: int = 16667
const LOCAL_START_USEC: int = 3000000
## Host session minus client local time, seconds. Arbitrary, negative and non-dyadic on purpose.
const TRUE_OFFSET: float = -3.217531

## AC 1: |err| < 5 ms reached within 8 s.
const CONVERGE_TOLERANCE: float = 0.005
const CONVERGE_DEADLINE_S: float = 8.0
## Horizon for "stays under once reached": two window spans (2 x 16 samples x 0.5 s).
const HOLD_UNTIL_S: float = 16.0
const CONVERGE_SEED: int = 45001
## Seed sweep: how often the ADR's bound holds over many links.
const SWEEP_FIRST_SEED: int = 45100
const SWEEP_SEEDS: int = 60
const SWEEP_DURATION_S: float = 30.0
## Owner's AC 1 bars (2026-12-04): seeds of SWEEP_SEEDS that must reach |err| < 5 ms by 8 s, and that must stay under it
## from 8 s to SWEEP_DURATION_S.
const SWEEP_REACHED_MIN: int = 57
const SWEEP_STAYED_MIN: int = 45

## AC 3: long slew run with a true offset step under the snap threshold (backwards, the hard case for monotonicity).
const MONOTONIC_SEED: int = 45002
const MONOTONIC_DURATION_S: float = 120.0
const SLEW_STEP_AT_S: float = 20.0
const SLEW_STEP: float = -0.2
## Slack on "the slew finished": the min-RTT sample's asymmetry at the design point stays well under this.
const SLEW_SETTLED_TOLERANCE: float = 0.02
## AC 3: a 0.5 s step on the noisy link.
const SNAP_SEED: int = 45003
const SNAP_STEP: float = 0.5
const SNAP_STEP_AT_S: float = 10.0
const SNAP_DURATION_S: float = 30.0

## Direct-sample tests use dyadic numbers so every result is exact in binary floating point.
## A clean sample's RTT (0.125 s) and a queued one's (0.25 s), microseconds.
const RTT_CLEAN_USEC: int = 125000
const RTT_QUEUED_USEC: int = 250000
## Offset bias of a queued sample: half its extra 0.125 s of downlink delay.
const QUEUE_BIAS: float = 0.0625
## Offset differences between direct samples.
const DELTA_SMALL: float = 0.125
const DELTA_LARGE: float = 0.25
## One pong on the design-point link: up 75 + 12 ms, host 3 ms, down 75 - 9 ms; offset error = (87 - 66) / 2 ms.
const PONG_UP_USEC: int = 87000
const PONG_HOST_USEC: int = 3000
const PONG_DOWN_USEC: int = 66000
const PONG_ASYMMETRY_ERROR: float = 0.0105
const PONG_ERROR_TOLERANCE: float = 0.000001
## A first pong 20 ms off (QL gap 1): t0 2.5 s, host 2.615 s (t1 = t2) + TRUE_OFFSET, t3 2.69 s.
## rtt = 0.19 s; offset = ((2.615 - 2.5) + (2.615 - 2.69)) / 2 + TRUE_OFFSET = TRUE_OFFSET + 0.02.
const OFF_PONG_T0_USEC: int = 2500000
const OFF_PONG_HOST_S: float = 2.615
const OFF_PONG_T3_USEC: int = 2690000
const OFF_PONG_ERROR: float = 0.02
const OFF_PONG_ERROR_TOLERANCE: float = 0.000000001
## From 20 ms at 0.02 s/s the error cannot be under 5 ms before 0.75 s; 0.5 s leaves room for the first link sample.
const OFF_PONG_FIRST_HOLD_MIN_S: float = 0.5
const DT: float = 0.015625
const BASE_OFFSET: float = 2.0
## 2^-16 s: the smallest step past a boundary used here.
const PAST: float = 0.0000152587890625
## Dyadic stand-in for the 2 ms deadband (2^-9 s) for the exact boundary test.
const DEADBAND_DYADIC: float = 0.001953125
## ADR-0006 section 7: "A 50 ms error closes in 2.5 s".
const FIFTY_MS: float = 0.05
const FIFTY_MS_CLOSE_S: float = 2.5
const EXACT: float = 0.000000000001


func _sync() -> ClockSync:
	return ClockSync.new(WINDOW, DEADBAND, SLEW_RATE, SNAP_THRESHOLD)


## Adds a sample with RTT rtt_usec and offset exactly `offset` (t0 = 0, t1 = t2, symmetric path).
func _sample(sync: ClockSync, offset: float, rtt_usec: int) -> bool:
	var half_rtt: float = float(rtt_usec) / ClockSync.USEC_PER_SEC / 2.0
	return sync.add_sample(0, offset + half_rtt, offset + half_rtt, rtt_usec)


func _true_offset(local_usec: int, step_usec: int, step: float) -> float:
	return TRUE_OFFSET + (step if local_usec >= step_usec else 0.0)


## Runs the simulated link: a ping every PING_INTERVAL_USEC, pongs delivered at their arrival time in arrival order, one
## step() per frame with dt from the frame's microseconds. Every ping draws the same five numbers, lost or not, so the
## random stream does not depend on loss. Returns per-frame "err" (synced - true host time), "synced", "t" (seconds
## since start), "first_snap_frame" and "first_sample_frame" (-1 when none).
func _simulate(sync: ClockSync, seed_value: int, jitter_usec: int, duration_s: float, step_at_s: float,
		step: float) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var frames: int = floori(duration_s * ClockSync.USEC_PER_SEC / float(FRAME_USEC))
	var err: PackedFloat64Array = PackedFloat64Array()
	var synced: PackedFloat64Array = PackedFloat64Array()
	var t: PackedFloat64Array = PackedFloat64Array()
	err.resize(frames)
	synced.resize(frames)
	t.resize(frames)
	var step_usec: int = LOCAL_START_USEC + int(step_at_s * ClockSync.USEC_PER_SEC)
	var arrival: PackedInt64Array = PackedInt64Array()
	var sent: PackedInt64Array = PackedInt64Array()
	var host_rx: PackedFloat64Array = PackedFloat64Array()
	var host_tx: PackedFloat64Array = PackedFloat64Array()
	var next_ping: int = LOCAL_START_USEC
	var prev: int = LOCAL_START_USEC
	var first_snap: int = -1
	var first_sample: int = -1
	for f: int in frames:
		var now: int = LOCAL_START_USEC + f * FRAME_USEC
		if now >= next_ping:
			next_ping += PING_INTERVAL_USEC
			var lost_up: bool = rng.randf() < LOSS
			var up: int = rng.randi_range(ONE_WAY_USEC - jitter_usec, ONE_WAY_USEC + jitter_usec)
			var process: int = rng.randi_range(0, HOST_PROCESS_MAX_USEC)
			var lost_down: bool = rng.randf() < LOSS
			var down: int = rng.randi_range(ONE_WAY_USEC - jitter_usec, ONE_WAY_USEC + jitter_usec)
			if not lost_up and not lost_down:
				var rx: int = now + up
				var tx: int = rx + process
				sent.append(now)
				host_rx.append(float(rx) / ClockSync.USEC_PER_SEC + _true_offset(rx, step_usec, step))
				host_tx.append(float(tx) / ClockSync.USEC_PER_SEC + _true_offset(tx, step_usec, step))
				arrival.append(tx + down)
		while true:
			var pick: int = -1
			for i: int in arrival.size():
				if arrival[i] <= now and (pick < 0 or arrival[i] < arrival[pick]):
					pick = i
			if pick < 0:
				break
			assert_bool(sync.add_sample(sent[pick], host_rx[pick], host_tx[pick], arrival[pick])).is_true()
			arrival.remove_at(pick)
			sent.remove_at(pick)
			host_rx.remove_at(pick)
			host_tx.remove_at(pick)
		if first_sample < 0 and sync.sample_count() > 0:
			first_sample = f
		var snaps: int = sync.snap_count()
		sync.step(float(now - prev) / ClockSync.USEC_PER_SEC)
		if sync.snap_count() != snaps and first_snap < 0:
			first_snap = f
		prev = now
		synced[f] = sync.synced_session_time(now)
		err[f] = synced[f] - (float(now) / ClockSync.USEC_PER_SEC + _true_offset(now, step_usec, step))
		t[f] = float(now - LOCAL_START_USEC) / ClockSync.USEC_PER_SEC
	return {"err": err, "synced": synced, "t": t, "first_snap_frame": first_snap, "first_sample_frame": first_sample}


## [seconds at which |err| first drops under the tolerance (-1 if never), worst |err| from then to until_s], in float64.
func _first_hold_and_worst(run: Dictionary, until_s: float) -> PackedFloat64Array:
	var err: PackedFloat64Array = run["err"]
	var t: PackedFloat64Array = run["t"]
	var first: int = -1
	var worst: float = 0.0
	for f: int in err.size():
		if t[f] > until_s:
			break
		if first < 0 and absf(err[f]) < CONVERGE_TOLERANCE:
			first = f
		if first >= 0:
			worst = maxf(worst, absf(err[f]))
	return PackedFloat64Array([t[first] if first >= 0 else -1.0, worst])


## Seconds after which |err| stays under the tolerance to the end of the run (the run length when it never settles).
func _settle_time(run: Dictionary) -> float:
	var err: PackedFloat64Array = run["err"]
	var t: PackedFloat64Array = run["t"]
	for f: int in range(err.size() - 1, -1, -1):
		if absf(err[f]) >= CONVERGE_TOLERANCE:
			return t[f + 1] if f + 1 < t.size() else t[f]
	return 0.0


## True when |err| is under the tolerance at every frame whose time is at or after from_s.
func _stays_under_from(run: Dictionary, from_s: float) -> bool:
	var err: PackedFloat64Array = run["err"]
	var t: PackedFloat64Array = run["t"]
	for f: int in err.size():
		if t[f] >= from_s and absf(err[f]) >= CONVERGE_TOLERANCE:
			return false
	return true


# --- AC 1: converges ------------------------------------------------------------------------------------------------

func test_converges_seeded_150ms_rtt_link_under_5ms_within_8s_and_holds_to_16s() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	# Act
	var run: Dictionary = _simulate(sync, CONVERGE_SEED, ONE_WAY_JITTER_USEC, HOLD_UNTIL_S, HOLD_UNTIL_S, 0.0)
	var hold: PackedFloat64Array = _first_hold_and_worst(run, HOLD_UNTIL_S)
	prints("clock_sync measured seed", CONVERGE_SEED, "first |err| < 5 ms at", snappedf(hold[0], 0.001), "s, worst after",
			snappedf(hold[1] * 1000.0, 0.001), "ms, samples", sync.sample_count())
	# Assert
	assert_float(hold[0]).is_greater_equal(0.0)
	assert_float(hold[0]).is_less_equal(CONVERGE_DEADLINE_S)
	assert_float(hold[1]).is_less(CONVERGE_TOLERANCE)
	assert_int(sync.snap_count()).is_equal(0)


func test_converges_seed_sweep_at_least_57_of_60_reach_5ms_by_8s_and_45_of_60_stay_under_to_30s() -> void:
	# Arrange: SWEEP_SEEDS links at the design point, and the harsher jitter reading for the record (printed only).
	var reached: int = 0
	var stayed: int = 0
	var settle: Array[float] = []
	var reached_harsh: int = 0
	var stayed_harsh: int = 0
	var settle_harsh: Array[float] = []
	# Act: err is the true error (synced minus true host time) at every frame; see the header.
	for s: int in SWEEP_SEEDS:
		var run: Dictionary = _simulate(_sync(), SWEEP_FIRST_SEED + s, ONE_WAY_JITTER_USEC, SWEEP_DURATION_S,
				SWEEP_DURATION_S, 0.0)
		if _first_hold_and_worst(run, CONVERGE_DEADLINE_S)[0] >= 0.0:
			reached += 1
		if _stays_under_from(run, CONVERGE_DEADLINE_S):
			stayed += 1
		settle.append(_settle_time(run))
		var harsh: Dictionary = _simulate(_sync(), SWEEP_FIRST_SEED + s, ONE_WAY_JITTER_HARSH_USEC, SWEEP_DURATION_S,
				SWEEP_DURATION_S, 0.0)
		if _first_hold_and_worst(harsh, CONVERGE_DEADLINE_S)[0] >= 0.0:
			reached_harsh += 1
		if _stays_under_from(harsh, CONVERGE_DEADLINE_S):
			stayed_harsh += 1
		settle_harsh.append(_settle_time(harsh))
	settle.sort()
	settle_harsh.sort()
	prints("clock_sync measured sweep +/-15 ms each way:", reached, "/", SWEEP_SEEDS, "under 5 ms by 8 s;",
			stayed, "/", SWEEP_SEEDS, "stay under from 8 s to 30 s; median settle", settle[int(SWEEP_SEEDS / 2.0)], "s")
	prints("clock_sync measured sweep +/-30 ms each way (not asserted):", reached_harsh, "/", SWEEP_SEEDS,
			"under 5 ms by 8 s;", stayed_harsh, "/", SWEEP_SEEDS,
			"stay under from 8 s to 30 s; median settle", settle_harsh[int(SWEEP_SEEDS / 2.0)], "s")
	# Assert: the owner's quantile bars on the +/-15 ms reading.
	assert_int(reached).is_greater_equal(SWEEP_REACHED_MIN)
	assert_int(stayed).is_greater_equal(SWEEP_STAYED_MIN)


func test_min_rtt_filter_takes_the_least_queued_sample_not_the_average() -> void:
	# Arrange: 15 samples with 125 ms of downlink queuing (RTT 0.25 s, offset biased by -62.5 ms) around one clean
	# sample (RTT 0.125 s, the true offset). An average would land near BASE_OFFSET - 0.0586.
	var sync: ClockSync = _sync()
	for _i: int in 7:
		_sample(sync, BASE_OFFSET - QUEUE_BIAS, RTT_QUEUED_USEC)
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	for _i: int in 8:
		_sample(sync, BASE_OFFSET - QUEUE_BIAS, RTT_QUEUED_USEC)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)
	assert_int(sync.sample_count()).is_equal(WINDOW)


func test_min_rtt_sample_leaves_the_estimate_after_window_newer_samples() -> void:
	# Arrange: the best sample first, then WINDOW - 1 worse ones keep it in the window.
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	for _i: int in WINDOW - 1:
		_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_QUEUED_USEC)
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)
	# Act: one more pushes it out.
	_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_QUEUED_USEC)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + DELTA_SMALL)
	assert_int(sync.sample_count()).is_equal(WINDOW + 1)


func test_equal_rtt_prefers_the_newer_sample() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	# Act: a second sample with the same RTT
	_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_CLEAN_USEC)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + DELTA_SMALL)


# --- AC 2: first sample ---------------------------------------------------------------------------------------------

func test_first_sample_sets_the_offset_exactly() -> void:
	# Arrange: t0 1.0 s, host receive 5.125 s, host send 5.25 s, t3 1.25 s. rtt = 0.25 - 0.125 = 0.125;
	# offset = ((5.125 - 1.0) + (5.25 - 1.25)) / 2 = 4.0625 (the host's 0.125 s processing drops out).
	var sync: ClockSync = _sync()
	# Act
	var ok: bool = sync.add_sample(1000000, 5.125, 5.25, 1250000)
	# Assert
	assert_bool(ok).is_true()
	assert_float(sync.offset_applied()).is_equal(4.0625)
	assert_float(sync.estimate()).is_equal(4.0625)
	assert_float(sync.last_error).is_equal(0.0)
	assert_float(sync.synced_session_time(1250000)).is_equal(5.3125)
	assert_int(sync.sample_count()).is_equal(1)
	assert_int(sync.snap_count()).is_equal(0)


func test_first_sample_far_from_zero_sets_directly_without_a_snap_or_slew() -> void:
	# Arrange: an offset far past the snap threshold; it must be applied as-is, not snapped to or slewed toward.
	var sync: ClockSync = _sync()
	var far: float = 1234.5
	# Act
	_sample(sync, far, RTT_CLEAN_USEC)
	sync.step(DT)
	# Assert
	assert_float(sync.offset_applied()).is_equal(far)
	assert_int(sync.snap_count()).is_equal(0)


func test_first_sample_on_the_seeded_link_equals_its_own_ntp_offset() -> void:
	# Arrange: one pong with up 75 + 12 ms, host 3 ms, down 75 - 9 ms (asymmetry 10.5 ms).
	var sync: ClockSync = _sync()
	var t0: int = LOCAL_START_USEC
	var t1: float = float(t0 + PONG_UP_USEC) / ClockSync.USEC_PER_SEC + TRUE_OFFSET
	var t2: float = float(t0 + PONG_UP_USEC + PONG_HOST_USEC) / ClockSync.USEC_PER_SEC + TRUE_OFFSET
	var t3: int = t0 + PONG_UP_USEC + PONG_HOST_USEC + PONG_DOWN_USEC
	var expected: float = ((t1 - float(t0) / ClockSync.USEC_PER_SEC) + (t2 - float(t3) / ClockSync.USEC_PER_SEC)) / 2.0
	# Act
	sync.add_sample(t0, t1, t2, t3)
	# Assert: exactly the sample's offset, which is off the true offset by half the path asymmetry.
	assert_float(sync.offset_applied()).is_equal(expected)
	assert_float(expected - TRUE_OFFSET).is_equal_approx(PONG_ASYMMETRY_ERROR, PONG_ERROR_TOLERANCE)


func test_before_any_sample_time_is_local_and_step_does_nothing() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	# Act
	sync.step(DT)
	# Assert
	assert_float(sync.offset_applied()).is_equal(0.0)
	assert_float(sync.synced_session_time(1500000)).is_equal(1.5)
	assert_int(sync.sample_count()).is_equal(0)


func test_impossible_samples_are_refused_and_change_nothing() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	# Act and Assert: non-finite host times, t3 before t0, t2 before t1, negative RTT (host held it longer than the trip).
	assert_bool(sync.add_sample(0, NAN, 1.0, 1000)).is_false()
	assert_bool(sync.add_sample(0, 1.0, NAN, 1000)).is_false()
	assert_bool(sync.add_sample(0, INF, INF, 1000)).is_false()
	assert_bool(sync.add_sample(0, 1.0, INF, 1000)).is_false()
	assert_bool(sync.add_sample(1000, 1.0, 1.0, 999)).is_false()
	assert_bool(sync.add_sample(0, 1.0, 0.5, 1000)).is_false()
	assert_bool(sync.add_sample(0, 1.0, 1.5, RTT_QUEUED_USEC)).is_false()
	assert_int(sync.sample_count()).is_equal(1)
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)


# --- AC 3: monotonic under slew, snap on a 0.5 s step ---------------------------------------------------------------

func test_race_time_never_decreases_under_slew_over_a_long_seeded_run() -> void:
	# Arrange: 120 s on the design-point link; at 20 s the true offset steps back 0.2 s (under the snap threshold), so the
	# applied offset must slew backwards for about 10 s.
	var sync: ClockSync = _sync()
	# Act
	var run: Dictionary = _simulate(sync, MONOTONIC_SEED, ONE_WAY_JITTER_USEC, MONOTONIC_DURATION_S, SLEW_STEP_AT_S,
			SLEW_STEP)
	# Assert, from the first sample on (before it the time is local and the first sample sets the offset outright): every
	# frame later than the one before; the backwards slew really ran (some frame advanced less than its dt); no snap; the
	# slew finished.
	var synced: PackedFloat64Array = run["synced"]
	var first_sample: int = run["first_sample_frame"]
	assert_int(first_sample).is_greater_equal(0)
	var frame_dt: float = float(FRAME_USEC) / ClockSync.USEC_PER_SEC
	var decreases: int = 0
	var least_advance: float = frame_dt
	for f: int in range(first_sample + 1, synced.size()):
		var advance: float = synced[f] - synced[f - 1]
		if advance <= 0.0:
			decreases += 1
		least_advance = minf(least_advance, advance)
	var err: PackedFloat64Array = run["err"]
	prints("clock_sync measured monotonic run: least per-frame advance", least_advance, "s of", frame_dt, "; final err",
			err[err.size() - 1])
	assert_int(decreases).is_equal(0)
	assert_float(least_advance).is_less(frame_dt * (1.0 - SLEW_RATE / 2.0))
	assert_int(sync.snap_count()).is_equal(0)
	assert_float(absf(err[err.size() - 1])).is_less(SLEW_SETTLED_TOLERANCE)


func test_half_second_step_snaps_in_one_step_forward_and_back() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	var before: float = sync.synced_session_time(1000000)
	# Act: +0.5 s.
	_sample(sync, BASE_OFFSET + SNAP_STEP, RTT_CLEAN_USEC)
	sync.step(DT)
	# Assert
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET + SNAP_STEP)
	assert_float(sync.synced_session_time(1000000) - before).is_equal(SNAP_STEP)
	assert_float(sync.last_error).is_equal(0.0)
	assert_int(sync.snap_count()).is_equal(1)
	# Act: -0.5 s; the only case where race time may run backwards.
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	sync.step(DT)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_int(sync.snap_count()).is_equal(2)


func test_seeded_link_half_second_step_snaps_once_within_a_window_span() -> void:
	# Arrange: converge, then the true offset jumps +0.5 s at 10 s. The min-RTT filter only takes a post-step sample once
	# it has the lowest RTT in the window, so the snap may wait up to one window span plus a ping interval.
	var sync: ClockSync = _sync()
	# Act
	var run: Dictionary = _simulate(sync, SNAP_SEED, ONE_WAY_JITTER_USEC, SNAP_DURATION_S, SNAP_STEP_AT_S, SNAP_STEP)
	# Assert
	var first_snap: int = run["first_snap_frame"]
	var t: PackedFloat64Array = run["t"]
	var err: PackedFloat64Array = run["err"]
	var latest: float = SNAP_STEP_AT_S + float(WINDOW + 1) * float(PING_INTERVAL_USEC) / ClockSync.USEC_PER_SEC
	assert_int(sync.snap_count()).is_equal(1)
	assert_int(first_snap).is_greater(0)
	prints("clock_sync measured snap at", t[first_snap], "s for a step at", SNAP_STEP_AT_S, "s; final err",
			err[err.size() - 1])
	assert_float(t[first_snap]).is_greater_equal(SNAP_STEP_AT_S)
	assert_float(t[first_snap]).is_less_equal(latest)
	assert_float(absf(err[first_snap])).is_less(SLEW_SETTLED_TOLERANCE)


func test_error_exactly_at_the_snap_threshold_slews_and_just_past_it_snaps() -> void:
	# Arrange: err = 0.25 exactly (ADR: snap only when |err| > threshold).
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(sync, BASE_OFFSET + SNAP_THRESHOLD, RTT_CLEAN_USEC)
	# Act
	sync.step(DT)
	# Assert: one slew step
	assert_float(sync.offset_applied()).is_equal_approx(BASE_OFFSET + SLEW_RATE * DT, EXACT)
	assert_int(sync.snap_count()).is_equal(0)
	# Arrange and Act: err just past the threshold
	var fresh: ClockSync = _sync()
	_sample(fresh, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(fresh, BASE_OFFSET + SNAP_THRESHOLD + PAST, RTT_CLEAN_USEC)
	fresh.step(DT)
	assert_float(fresh.offset_applied()).is_equal(BASE_OFFSET + SNAP_THRESHOLD + PAST)
	assert_int(fresh.snap_count()).is_equal(1)


func test_step_under_the_snap_threshold_slews_at_the_rate_and_50ms_closes_in_2_5s() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(sync, BASE_OFFSET + FIFTY_MS, RTT_CLEAN_USEC)
	var target: float = sync.estimate()
	# Act: one frame
	sync.step(DT)
	# Assert: exactly slew_rate * dt
	assert_float(sync.offset_applied() - BASE_OFFSET).is_equal_approx(SLEW_RATE * DT, EXACT)
	# Act: the rest of 2.5 s; 2.0 s is not enough
	var steps_2s: int = int(2.0 / DT)
	for _i: int in steps_2s - 1:
		sync.step(DT)
	assert_float(absf(target - sync.offset_applied())).is_greater(DEADBAND)
	for _i: int in int(FIFTY_MS_CLOSE_S / DT) - steps_2s:
		sync.step(DT)
	assert_float(absf(target - sync.offset_applied())).is_less_equal(DEADBAND)
	assert_int(sync.snap_count()).is_equal(0)


func test_error_at_the_deadband_is_left_alone_and_just_past_it_slews() -> void:
	# Arrange: a dyadic deadband so |err| == deadband is exact.
	var sync: ClockSync = ClockSync.new(WINDOW, DEADBAND_DYADIC, SLEW_RATE, SNAP_THRESHOLD)
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(sync, BASE_OFFSET + DEADBAND_DYADIC, RTT_CLEAN_USEC)
	# Act and Assert
	sync.step(DT)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_float(sync.last_error).is_equal(DEADBAND_DYADIC)
	_sample(sync, BASE_OFFSET + DEADBAND_DYADIC + PAST, RTT_CLEAN_USEC)
	sync.step(DT)
	assert_float(sync.offset_applied()).is_greater(BASE_OFFSET)
	assert_float(sync.offset_applied()).is_less_equal(BASE_OFFSET + SLEW_RATE * DT)


func test_negative_or_non_finite_dt_slews_nothing() -> void:
	# Arrange: an error inside the slew band
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_CLEAN_USEC)
	# Act
	sync.step(-DT)
	sync.step(NAN)
	sync.step(INF)
	# Assert
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_float(sync.last_error).is_equal(DELTA_SMALL)


# --- Review revisions (LP-CODE-REVIEW, QL-TEST-COVERAGE) --------------------------------------------------------------

func test_converges_from_a_first_pong_20ms_off_on_the_seeded_link() -> void:
	# Arrange: a first pong whose path asymmetry puts it 20 ms off (QL gap 1); it sets the offset outright, then the
	# link's better samples must pull the clock in by slewing, not snapping.
	var sync: ClockSync = _sync()
	assert_bool(sync.add_sample(OFF_PONG_T0_USEC, OFF_PONG_HOST_S + TRUE_OFFSET, OFF_PONG_HOST_S + TRUE_OFFSET,
			OFF_PONG_T3_USEC)).is_true()
	# Act
	var run: Dictionary = _simulate(sync, CONVERGE_SEED, ONE_WAY_JITTER_USEC, HOLD_UNTIL_S, HOLD_UNTIL_S, 0.0)
	var hold: PackedFloat64Array = _first_hold_and_worst(run, HOLD_UNTIL_S)
	var err: PackedFloat64Array = run["err"]
	prints("clock_sync measured 20 ms first pong: err[0]", err[0], "first |err| < 5 ms at", hold[0], "s, worst after",
			hold[1])
	# Assert
	assert_float(err[0]).is_equal_approx(OFF_PONG_ERROR, OFF_PONG_ERROR_TOLERANCE)
	assert_float(hold[0]).is_greater_equal(OFF_PONG_FIRST_HOLD_MIN_S)
	assert_float(hold[0]).is_less_equal(CONVERGE_DEADLINE_S)
	assert_float(hold[1]).is_less(CONVERGE_TOLERANCE)
	assert_int(sync.snap_count()).is_equal(0)


func test_min_rtt_choice_ignores_host_processing_time() -> void:
	# Arrange: A has round trip 0.25 s of which the host held 0.125 s (rtt 0.125, offset (2.0625 + 1.9375) / 2 = 2.0);
	# B has round trip 0.1875 s and no hold (rtt 0.1875, offset (2.21875 + 2.03125) / 2 = 2.125). Counting the hold as
	# path time would make B look better.
	var sync: ClockSync = _sync()
	sync.add_sample(0, 2.0625, 2.1875, 250000)
	# Act
	sync.add_sample(0, 2.21875, 2.21875, 187500)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)


func test_equal_rtt_after_wrap_prefers_the_newer_sample() -> void:
	# Arrange: sample 2 (clean, BASE) becomes the oldest held once sample 17 (clean, BASE + DELTA_SMALL) overwrites
	# ring slot 0; a walk that started at slot 0 instead of the oldest would keep sample 2.
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET + DELTA_LARGE, RTT_QUEUED_USEC)
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	for _i: int in WINDOW - 2:
		_sample(sync, BASE_OFFSET + DELTA_LARGE, RTT_QUEUED_USEC)
	# Act
	_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_CLEAN_USEC)
	# Assert
	assert_int(sync.sample_count()).is_equal(WINDOW + 1)
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + DELTA_SMALL)


func test_window_of_one_follows_the_newest_sample_whatever_its_rtt() -> void:
	# Arrange
	var sync: ClockSync = ClockSync.new(1, DEADBAND, SLEW_RATE, SNAP_THRESHOLD)
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	# Act: a worse sample replaces the only one held
	_sample(sync, BASE_OFFSET + DELTA_SMALL, RTT_QUEUED_USEC)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + DELTA_SMALL)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_int(sync.sample_count()).is_equal(2)


func test_sanitise_valid_parameters_unchanged_and_no_error() -> void:
	# Arrange
	var out: Array[PackedFloat64Array] = []
	# Act and Assert
	await assert_error(func() -> void: out.append(ClockSync.sanitise_parameters(WINDOW, DEADBAND, SLEW_RATE,
			SNAP_THRESHOLD))).is_success()
	assert_array(Array(out[0])).is_equal([float(WINDOW), DEADBAND, SLEW_RATE, SNAP_THRESHOLD])


func test_sanitise_slew_rate_clamps_to_0_99_and_non_finite_becomes_0_with_one_error_each() -> void:
	# Arrange: given values and their corrections, float64 (a Vector2 would round 0.99 to float32).
	var given_values: PackedFloat64Array = PackedFloat64Array([1.5, -SLEW_RATE, NAN])
	var corrected_values: PackedFloat64Array = PackedFloat64Array([ClockSync.MAX_SLEW_RATE, 0.0, 0.0])
	for k: int in given_values.size():
		var out: Array[PackedFloat64Array] = []
		var given: float = given_values[k]
		var corrected: float = corrected_values[k]
		# Act and Assert
		await assert_error(func() -> void: out.append(ClockSync.sanitise_parameters(WINDOW, DEADBAND, given,
				SNAP_THRESHOLD))).is_push_error("ClockSync: slew_rate %s outside [0, %s] or not finite, using %s"
				% [given, ClockSync.MAX_SLEW_RATE, corrected])
		assert_float(out[0][2]).is_equal(corrected)
		assert_float(out[0][1]).is_equal(DEADBAND)
		assert_float(out[0][3]).is_equal(SNAP_THRESHOLD)


func test_sanitise_negative_or_non_finite_deadband_becomes_0_with_one_error() -> void:
	for given: float in [-DEADBAND, NAN, INF]:
		# Arrange
		var out: Array[PackedFloat64Array] = []
		# Act and Assert
		await assert_error(func() -> void: out.append(ClockSync.sanitise_parameters(WINDOW, given, SLEW_RATE,
				SNAP_THRESHOLD))).is_push_error("ClockSync: deadband %s below 0 or not finite, using %s" % [given, 0.0])
		assert_float(out[0][1]).is_equal(0.0)
		assert_float(out[0][3]).is_equal(SNAP_THRESHOLD)


func test_sanitise_snap_threshold_below_deadband_or_non_finite_becomes_the_deadband_with_one_error() -> void:
	for given: float in [DEADBAND / 2.0, -SNAP_THRESHOLD, NAN, INF]:
		# Arrange
		var out: Array[PackedFloat64Array] = []
		# Act and Assert
		await assert_error(func() -> void: out.append(ClockSync.sanitise_parameters(WINDOW, DEADBAND, SLEW_RATE,
				given))).is_push_error("ClockSync: snap_threshold %s below the deadband or not finite, using %s"
				% [given, DEADBAND])
		assert_float(out[0][3]).is_equal(DEADBAND)


func test_sanitise_window_below_1_becomes_1_with_one_error() -> void:
	# Arrange
	var out: Array[PackedFloat64Array] = []
	# Act and Assert
	await assert_error(func() -> void: out.append(ClockSync.sanitise_parameters(0, DEADBAND, SLEW_RATE,
			SNAP_THRESHOLD))).is_push_error("ClockSync: sample_window 0 below 1, using 1")
	assert_float(out[0][0]).is_equal(1.0)


func test_constructor_bad_slew_rate_stops_at_the_assert_in_debug_and_is_corrected_in_release() -> void:
	# Arrange
	var out: Array[ClockSync] = []
	# Act and Assert: debug builds stop at the assert; release builds strip it, push_error and run with 0.99 s/s.
	if OS.is_debug_build():
		await assert_error(func() -> void: out.append(ClockSync.new(WINDOW, DEADBAND, 1.5, SNAP_THRESHOLD))
				).is_runtime_error("Assertion failed: ClockSync: slew_rate must be in [0, 1) s/s")
	else:
		await assert_error(func() -> void: out.append(ClockSync.new(WINDOW, DEADBAND, 1.5, SNAP_THRESHOLD))
				).is_push_error("ClockSync: slew_rate 1.5 outside [0, 0.99] or not finite, using 0.99")
		_sample(out[0], BASE_OFFSET, RTT_CLEAN_USEC)
		_sample(out[0], BASE_OFFSET + DELTA_SMALL, RTT_CLEAN_USEC)
		out[0].step(DT)
		assert_float(out[0].offset_applied() - BASE_OFFSET).is_equal_approx(ClockSync.MAX_SLEW_RATE * DT, EXACT)


# --- Story 049: rtt_max for race_ready ---------------------------------------------------------------------------------

## Round trips compare to this tolerance (seconds; float division of whole microseconds).
const RTT_TOLERANCE: float = 0.000000001


func test_rtt_max_is_the_largest_round_trip_the_window_holds() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	assert_float(sync.rtt_max()).is_equal(0.0)
	# Act: a queued sample between two clean ones
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	_sample(sync, BASE_OFFSET, RTT_QUEUED_USEC)
	_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	# Assert
	assert_float(sync.rtt_max()).is_equal_approx(float(RTT_QUEUED_USEC) / ClockSync.USEC_PER_SEC, RTT_TOLERANCE)
	# Act: WINDOW clean samples push the queued one out of the window
	for _i: int in WINDOW:
		_sample(sync, BASE_OFFSET, RTT_CLEAN_USEC)
	# Assert
	assert_float(sync.rtt_max()).is_equal_approx(float(RTT_CLEAN_USEC) / ClockSync.USEC_PER_SEC, RTT_TOLERANCE)
