extends GdUnitTestSuite
## Core-rebuild story 045, ClockSync (ADR-0006 section 7 and Validation Criteria 3). One block per acceptance criterion:
## converges, first sample, monotonic and snap; plus the min-RTT filter itself. Times are injected: a simulated link with
## a fixed-seed RandomNumberGenerator draws delays and loss in integer microseconds, so every run sees the same numbers.
## No test reads a real clock.

## ADR-0006 "Sync parameters" values (NetConfig has no clock_* fields yet; story 047), passed to the constructor.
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
## Seed sweep: how often the ADR's bound holds over many links (printed; the median is asserted).
const SWEEP_FIRST_SEED: int = 45100
const SWEEP_SEEDS: int = 60
const SWEEP_DURATION_S: float = 30.0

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


## Seconds at which |err| first drops under the tolerance (-1 if never), and the worst |err| from then to until_s.
func _first_hold_and_worst(run: Dictionary, until_s: float) -> Vector2:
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
	return Vector2(t[first] if first >= 0 else -1.0, worst)


## Seconds after which |err| stays under the tolerance to the end of the run (the run length when it never settles).
func _settle_time(run: Dictionary) -> float:
	var err: PackedFloat64Array = run["err"]
	var t: PackedFloat64Array = run["t"]
	for f: int in range(err.size() - 1, -1, -1):
		if absf(err[f]) >= CONVERGE_TOLERANCE:
			return t[f + 1] if f + 1 < t.size() else t[f]
	return 0.0


# --- AC 1: converges ------------------------------------------------------------------------------------------------

func test_converges_seeded_150ms_rtt_link_under_5ms_within_8s_and_holds_to_16s() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	# Act
	var run: Dictionary = _simulate(sync, CONVERGE_SEED, ONE_WAY_JITTER_USEC, HOLD_UNTIL_S, HOLD_UNTIL_S, 0.0)
	var hold: Vector2 = _first_hold_and_worst(run, HOLD_UNTIL_S)
	prints("clock_sync measured seed", CONVERGE_SEED, "first |err| < 5 ms at", snappedf(hold.x, 0.001), "s, worst after",
			snappedf(hold.y * 1000.0, 0.001), "ms, samples", sync.sample_count())
	# Assert
	assert_float(hold.x).is_greater_equal(0.0)
	assert_float(hold.x).is_less_equal(CONVERGE_DEADLINE_S)
	assert_float(hold.y).is_less(CONVERGE_TOLERANCE)
	assert_int(sync.snap_count()).is_equal(0)


func test_converges_seed_sweep_median_link_settles_within_8s() -> void:
	# Arrange: SWEEP_SEEDS links at the design point, and the harsher jitter reading for the record.
	var settle: Array[float] = []
	var held_at_deadline: int = 0
	var settle_harsh: Array[float] = []
	# Act
	for s: int in SWEEP_SEEDS:
		var run: Dictionary = _simulate(_sync(), SWEEP_FIRST_SEED + s, ONE_WAY_JITTER_USEC, SWEEP_DURATION_S,
				SWEEP_DURATION_S, 0.0)
		var hold: Vector2 = _first_hold_and_worst(run, CONVERGE_DEADLINE_S)
		if hold.x >= 0.0:
			held_at_deadline += 1
		settle.append(_settle_time(run))
		var harsh: Dictionary = _simulate(_sync(), SWEEP_FIRST_SEED + s, ONE_WAY_JITTER_HARSH_USEC, SWEEP_DURATION_S,
				SWEEP_DURATION_S, 0.0)
		settle_harsh.append(_settle_time(harsh))
	settle.sort()
	settle_harsh.sort()
	var within: int = settle.filter(func(x: float) -> bool: return x <= CONVERGE_DEADLINE_S).size()
	var within_harsh: int = settle_harsh.filter(func(x: float) -> bool: return x <= CONVERGE_DEADLINE_S).size()
	prints("clock_sync measured sweep +/-15 ms each way:", held_at_deadline, "/", SWEEP_SEEDS, "under 5 ms by 8 s;",
			within, "/", SWEEP_SEEDS, "stay under from <= 8 s to 30 s; median settle", settle[int(SWEEP_SEEDS / 2.0)], "s")
	prints("clock_sync measured sweep +/-30 ms each way:", within_harsh, "/", SWEEP_SEEDS,
			"stay under from <= 8 s to 30 s; median settle", settle_harsh[int(SWEEP_SEEDS / 2.0)], "s")
	# Assert
	assert_float(settle[int(SWEEP_SEEDS / 2.0)]).is_less_equal(CONVERGE_DEADLINE_S)


func test_min_rtt_filter_takes_the_least_queued_sample_not_the_average() -> void:
	# Arrange: 15 samples with 125 ms of downlink queuing (RTT 0.25 s, offset biased by -62.5 ms) around one clean
	# sample (RTT 0.125 s, the true offset). An average would land near BASE_OFFSET - 0.0586.
	var sync: ClockSync = _sync()
	for i: int in 7:
		_sample(sync, BASE_OFFSET - 0.0625, 250000)
	_sample(sync, BASE_OFFSET, 125000)
	for i: int in 8:
		_sample(sync, BASE_OFFSET - 0.0625, 250000)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)
	assert_int(sync.sample_count()).is_equal(WINDOW)


func test_min_rtt_sample_leaves_the_estimate_after_window_newer_samples() -> void:
	# Arrange: the best sample first, then WINDOW - 1 worse ones keep it in the window.
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, 125000)
	for i: int in WINDOW - 1:
		_sample(sync, BASE_OFFSET + 0.125, 250000)
	assert_float(sync.estimate()).is_equal(BASE_OFFSET)
	# Act: one more pushes it out.
	_sample(sync, BASE_OFFSET + 0.125, 250000)
	# Assert
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + 0.125)
	assert_int(sync.sample_count()).is_equal(WINDOW + 1)


func test_equal_rtt_prefers_the_newer_sample() -> void:
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, 125000)
	_sample(sync, BASE_OFFSET + 0.125, 125000)
	assert_float(sync.estimate()).is_equal(BASE_OFFSET + 0.125)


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
	_sample(sync, far, 125000)
	sync.step(DT)
	# Assert
	assert_float(sync.offset_applied()).is_equal(far)
	assert_int(sync.snap_count()).is_equal(0)


func test_first_sample_on_the_seeded_link_equals_its_own_ntp_offset() -> void:
	# Arrange: one pong with up 75 + 12 ms, host 3 ms, down 75 - 9 ms (asymmetry 10.5 ms).
	var sync: ClockSync = _sync()
	var t0: int = LOCAL_START_USEC
	var t1: float = float(t0 + 87000) / ClockSync.USEC_PER_SEC + TRUE_OFFSET
	var t2: float = t1 + 0.003
	var t3: int = t0 + 87000 + 3000 + 66000
	var expected: float = ((t1 - float(t0) / ClockSync.USEC_PER_SEC) + (t2 - float(t3) / ClockSync.USEC_PER_SEC)) / 2.0
	# Act
	sync.add_sample(t0, t1, t2, t3)
	# Assert: exactly the sample's offset, which is off the true offset by half the path asymmetry.
	assert_float(sync.offset_applied()).is_equal(expected)
	assert_float(expected - TRUE_OFFSET).is_equal_approx(0.0105, 0.000001)


func test_before_any_sample_time_is_local_and_step_does_nothing() -> void:
	var sync: ClockSync = _sync()
	sync.step(DT)
	assert_float(sync.offset_applied()).is_equal(0.0)
	assert_float(sync.synced_session_time(1500000)).is_equal(1.5)
	assert_int(sync.sample_count()).is_equal(0)


func test_impossible_samples_are_refused_and_change_nothing() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, 125000)
	# Act and Assert: non-finite host times, t3 before t0, t2 before t1, negative RTT (host held it longer than the trip).
	assert_bool(sync.add_sample(0, NAN, 1.0, 1000)).is_false()
	assert_bool(sync.add_sample(0, 1.0, INF, 1000)).is_false()
	assert_bool(sync.add_sample(1000, 1.0, 1.0, 999)).is_false()
	assert_bool(sync.add_sample(0, 1.0, 0.5, 1000)).is_false()
	assert_bool(sync.add_sample(0, 1.0, 1.5, 250000)).is_false()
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
	_sample(sync, BASE_OFFSET, 125000)
	var before: float = sync.synced_session_time(1000000)
	# Act: +0.5 s.
	_sample(sync, BASE_OFFSET + SNAP_STEP, 125000)
	sync.step(DT)
	# Assert
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET + SNAP_STEP)
	assert_float(sync.synced_session_time(1000000) - before).is_equal(SNAP_STEP)
	assert_float(sync.last_error).is_equal(0.0)
	assert_int(sync.snap_count()).is_equal(1)
	# Act: -0.5 s; the only case where race time may run backwards.
	_sample(sync, BASE_OFFSET, 125000)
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
	_sample(sync, BASE_OFFSET, 125000)
	_sample(sync, BASE_OFFSET + SNAP_THRESHOLD, 125000)
	# Act
	sync.step(DT)
	# Assert: one slew step
	assert_float(sync.offset_applied()).is_equal_approx(BASE_OFFSET + SLEW_RATE * DT, EXACT)
	assert_int(sync.snap_count()).is_equal(0)
	# Arrange and Act: err just past the threshold
	var fresh: ClockSync = _sync()
	_sample(fresh, BASE_OFFSET, 125000)
	_sample(fresh, BASE_OFFSET + SNAP_THRESHOLD + PAST, 125000)
	fresh.step(DT)
	assert_float(fresh.offset_applied()).is_equal(BASE_OFFSET + SNAP_THRESHOLD + PAST)
	assert_int(fresh.snap_count()).is_equal(1)


func test_step_under_the_snap_threshold_slews_at_the_rate_and_50ms_closes_in_2_5s() -> void:
	# Arrange
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, 125000)
	sync.add_sample(0, BASE_OFFSET + FIFTY_MS + 0.0625, BASE_OFFSET + FIFTY_MS + 0.0625, 125000)
	var target: float = sync.estimate()
	# Act: one frame
	sync.step(DT)
	# Assert: exactly slew_rate * dt
	assert_float(sync.offset_applied() - BASE_OFFSET).is_equal_approx(SLEW_RATE * DT, EXACT)
	# Act: the rest of 2.5 s; 2.0 s is not enough
	var steps_2s: int = int(2.0 / DT)
	for i: int in steps_2s - 1:
		sync.step(DT)
	assert_float(absf(target - sync.offset_applied())).is_greater(DEADBAND)
	for i: int in int(FIFTY_MS_CLOSE_S / DT) - steps_2s:
		sync.step(DT)
	assert_float(absf(target - sync.offset_applied())).is_less_equal(DEADBAND)
	assert_int(sync.snap_count()).is_equal(0)


func test_error_at_the_deadband_is_left_alone_and_just_past_it_slews() -> void:
	# Arrange: a dyadic deadband so |err| == deadband is exact.
	var sync: ClockSync = ClockSync.new(WINDOW, DEADBAND_DYADIC, SLEW_RATE, SNAP_THRESHOLD)
	_sample(sync, BASE_OFFSET, 125000)
	_sample(sync, BASE_OFFSET + DEADBAND_DYADIC, 125000)
	# Act and Assert
	sync.step(DT)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_float(sync.last_error).is_equal(DEADBAND_DYADIC)
	_sample(sync, BASE_OFFSET + DEADBAND_DYADIC + PAST, 125000)
	sync.step(DT)
	assert_float(sync.offset_applied()).is_greater(BASE_OFFSET)
	assert_float(sync.offset_applied()).is_less_equal(BASE_OFFSET + SLEW_RATE * DT)


func test_negative_or_non_finite_dt_slews_nothing() -> void:
	var sync: ClockSync = _sync()
	_sample(sync, BASE_OFFSET, 125000)
	_sample(sync, BASE_OFFSET + 0.125, 125000)
	sync.step(-DT)
	sync.step(NAN)
	sync.step(INF)
	assert_float(sync.offset_applied()).is_equal(BASE_OFFSET)
	assert_float(sync.last_error).is_equal(0.125)
