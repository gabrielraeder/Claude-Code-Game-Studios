class_name ClockSync
extends RefCounted
## Client session clock, NTP-style with a minimum-RTT filter and slew (ADR-0006 section 7; core-rebuild story 045).
## The host's session time is the clock authority (offset 0). A client keeps an applied offset and reads
## `synced_session = local_usec / 1e6 + offset_applied`; race time is `synced_session - race_epoch` (the caller's, story
## 050). This class is pure: every time is passed in, nothing here reads a clock.
##
## Samples. The client stamps a ping with `t0` (local, microseconds). The host's pong carries `t1` (host receive time)
## and `t2` (host send time), both host session seconds. When the pong arrives at local `t3` (microseconds):
## `rtt = (t3 - t0) - (t2 - t1)` and `offset_i = ((t1 - t0) + (t2 - t3)) / 2`, so the host's processing delay drops out.
## The estimate is the offset of the minimum-RTT sample among the last `sample_window` accepted samples (on an RTT tie,
## the newer sample). The first accepted sample sets the applied offset directly.
##
## Applying ([method step], once per frame with the real frame `dt`), with `err = estimate - offset_applied`:
## `|err| <= deadband` no change; `|err| > snap_threshold` snap (offset_applied = estimate, [method snap_count] goes
## up); otherwise slew by `clamp(err, -slew_rate * dt, +slew_rate * dt)`. With `slew_rate < 1` the synced time never
## runs backwards except on a snap. What a snap means for the tick (catch-up, resync, epoch bump) is RaceClock's
## (story 050).
##
## Parameters. They live in `NetConfig` (`clock_sample_window` 16, `clock_deadband` 0.002 s, `clock_slew_rate`
## 0.02 s/s, `clock_snap_threshold` 0.25 s; ADR-0006 section 7, added in story 047). [method from_config] builds a
## ClockSync from them; the constructor takes the values themselves, so tests can pass stand-ins. Nothing is a literal
## here.
##
## Allocation: [method add_sample], [method step] and [method synced_session_time] allocate nothing; the sample ring is
## sized once in [method _init]. Threads: single-thread only (the main thread, where networking runs).
## Logging: none per call. A refused sample is [method add_sample] returning false; logging it, rate-limited, is the
## caller's. The constructor alone may push_error, once per out-of-range parameter it corrects (see
## [method sanitise_parameters]), so a bad data file is visible in release builds too.
##
## Caller's contract:
## - [method step] takes the real elapsed time of the frame, not a `time_scale`-scaled delta (slowing the game must not
##   slow the clock's correction).
## - In a frame, call [method step] before any [method synced_session_time] read, so every read in that frame sees the
##   same offset.
## - The pong handler matches `t0` to a ping it actually sent (and has not matched before) and counts the refusals
##   itself. [method add_sample] checks only that the times are finite and ordered; it cannot tell a forged or replayed
##   pong from a real one.
##
## Usage (client):
## [codeblock]
## var clock := ClockSync.from_config(cfg)          # cfg: the core NetConfig (assets/data/core/net_config.tres)
## # on each pong:
## if not clock.add_sample(pong_t0_usec, pong_t1, pong_t2, Time.get_ticks_usec()):
##     anomalies.note_bad_pong()                  # rate-limited by the caller
## # each _process(dt):
## clock.step(dt)
## var race_time: float = clock.synced_session_time(Time.get_ticks_usec()) - race_epoch
## [/codeblock]

## Microseconds per second: unit conversion, not tuning.
const USEC_PER_SEC: float = 1000000.0
## Highest slew rate the constructor accepts, s/s. A safety cap, not tuning: at 1 s/s or more the synced time could
## stand still or run backwards under slew. The tuned value (0.02) lives in data.
const MAX_SLEW_RATE: float = 0.99

## Estimate minus applied offset, seconds, as of the last [method add_sample] or [method step]. 0 before any sample.
## NetMetrics reads it.
var last_error: float = 0.0

var _window: int = 1
var _deadband: float = 0.0
var _slew_rate: float = 0.0
var _snap_threshold: float = 0.0
## Ring of accepted samples: RTT and offset, seconds. `_next` is the slot written next; `_held` the samples in the ring.
var _rtt: PackedFloat64Array = PackedFloat64Array()
var _offset: PackedFloat64Array = PackedFloat64Array()
var _next: int = 0
var _held: int = 0
var _accepted: int = 0
var _estimate: float = 0.0
var _applied: float = 0.0
var _snaps: int = 0


## sample_window: samples the min-RTT filter spans (at least 1). deadband: seconds of error left alone. slew_rate:
## seconds of offset change per second of `dt`, must be in [0, 1) or race time could run backwards. snap_threshold:
## seconds of error above which the offset jumps.
## [codeblock]
## var clock := ClockSync.new(16, 0.002, 0.02, 0.25)   # ADR-0006 values; pass them from NetConfig, not literals
## [/codeblock]
func _init(sample_window: int, deadband: float, slew_rate: float, snap_threshold: float) -> void:
	assert(sample_window >= 1, "ClockSync: sample_window must be at least 1")
	assert(slew_rate >= 0.0 and slew_rate < 1.0, "ClockSync: slew_rate must be in [0, 1) s/s")
	assert(deadband >= 0.0 and snap_threshold >= deadband, "ClockSync: need 0 <= deadband <= snap_threshold")
	# Debug builds stop at a failed assert above; release builds strip them and correct the values here.
	var p: PackedFloat64Array = sanitise_parameters(sample_window, deadband, slew_rate, snap_threshold)
	_window = int(p[0])
	_deadband = p[1]
	_slew_rate = p[2]
	_snap_threshold = p[3]
	_rtt.resize(_window)
	_offset.resize(_window)


## Builds a ClockSync from cfg's `clock_sample_window`, `clock_deadband`, `clock_slew_rate` and
## `clock_snap_threshold` (the constructor checks and corrects them as usual). `clock_min_samples` is not a ClockSync
## parameter: the caller compares it with [method sample_count] before `race_ready`.
## [codeblock]
## var clock := ClockSync.from_config(load("res://assets/data/core/net_config.tres") as NetConfig)
## [/codeblock]
static func from_config(cfg: NetConfig) -> ClockSync:
	assert(cfg != null, "ClockSync.from_config: cfg is required")
	return ClockSync.new(cfg.clock_sample_window, cfg.clock_deadband, cfg.clock_slew_rate, cfg.clock_snap_threshold)


## Returns `[sample_window, deadband, slew_rate, snap_threshold]` corrected to usable values, with one push_error per
## value it changes: window at least 1; deadband at least 0 (non-finite becomes 0); slew_rate clamped to
## [0, MAX_SLEW_RATE] (non-finite becomes 0); snap_threshold at least the corrected deadband (non-finite becomes the
## deadband). The constructor applies it after its asserts, so release builds never run with an unsafe value.
## [codeblock]
## var p: PackedFloat64Array = ClockSync.sanitise_parameters(16, 0.002, 1.5, 0.25)   # push_error; p[2] == 0.99
## [/codeblock]
static func sanitise_parameters(sample_window: int, deadband: float, slew_rate: float,
		snap_threshold: float) -> PackedFloat64Array:
	var window: int = maxi(sample_window, 1)
	if window != sample_window:
		push_error("ClockSync: sample_window %d below 1, using %d" % [sample_window, window])
	var band: float = maxf(deadband, 0.0) if is_finite(deadband) else 0.0
	if band != deadband:
		push_error("ClockSync: deadband %s below 0 or not finite, using %s" % [deadband, band])
	var rate: float = clampf(slew_rate, 0.0, MAX_SLEW_RATE) if is_finite(slew_rate) else 0.0
	if rate != slew_rate:
		push_error("ClockSync: slew_rate %s outside [0, %s] or not finite, using %s" % [slew_rate, MAX_SLEW_RATE, rate])
	var snap: float = maxf(snap_threshold, band) if is_finite(snap_threshold) else band
	if snap != snap_threshold:
		push_error("ClockSync: snap_threshold %s below the deadband or not finite, using %s" % [snap_threshold, snap])
	return PackedFloat64Array([float(window), band, rate, snap])


## Adds one ping/pong sample. t0_usec and t3_usec are local microseconds (send and receive); t1_host and t2_host are
## host session seconds (receive and send). Returns false, and changes nothing, when the sample is impossible: a
## non-finite host time, t3 before t0, t2 before t1, or a negative RTT. That is all it checks: matching t0 to a ping
## this client sent, and counting refusals, are the pong handler's. The first accepted sample sets the applied offset
## exactly.
## [codeblock]
## clock.add_sample(1_000_000, 5.125, 5.25, 1_250_000)   # rtt 0.125 s, offset 4.0625 s
## [/codeblock]
func add_sample(t0_usec: int, t1_host: float, t2_host: float, t3_usec: int) -> bool:
	if not is_finite(t1_host) or not is_finite(t2_host) or t3_usec < t0_usec or t2_host < t1_host:
		return false
	var rtt: float = float(t3_usec - t0_usec) / USEC_PER_SEC - (t2_host - t1_host)
	if rtt < 0.0:
		return false
	var t0: float = float(t0_usec) / USEC_PER_SEC
	var t3: float = float(t3_usec) / USEC_PER_SEC
	# NTP midpoint of the two one-way differences (the 2 is the average, not tuning).
	var offset: float = ((t1_host - t0) + (t2_host - t3)) / 2.0
	_rtt[_next] = rtt
	_offset[_next] = offset
	_next = (_next + 1) % _window
	_held = mini(_held + 1, _window)
	_accepted += 1
	_estimate = _min_rtt_offset()
	if _accepted == 1:
		_applied = _estimate
	last_error = _estimate - _applied
	return true


## Moves the applied offset toward the estimate for a frame of dt seconds of real elapsed time (not scaled by
## `Engine.time_scale`); call it before the frame's [method synced_session_time] reads: no change inside the deadband,
## a snap above the snap threshold, a slew of at most slew_rate * dt otherwise. A negative or non-finite dt slews
## nothing. Does nothing before the first sample.
## [codeblock]
## func _process(dt: float) -> void:
##     clock.step(dt)
## [/codeblock]
func step(dt: float) -> void:
	if _accepted == 0:
		return
	var err: float = _estimate - _applied
	var size: float = absf(err)
	if size <= _deadband:
		pass
	elif size > _snap_threshold:
		_applied = _estimate
		_snaps += 1
	else:
		var frame_dt: float = dt if is_finite(dt) and dt > 0.0 else 0.0
		var limit: float = _slew_rate * frame_dt
		_applied += clampf(err, -limit, limit)
	last_error = _estimate - _applied


## Host session time, seconds, at local time local_usec: `local_usec / 1e6 + offset_applied`. Before any sample the
## offset is 0.
## [codeblock]
## var race_time: float = clock.synced_session_time(Time.get_ticks_usec()) - race_epoch
## [/codeblock]
func synced_session_time(local_usec: int) -> float:
	return float(local_usec) / USEC_PER_SEC + _applied


## Samples accepted since construction (not capped at the window). Compare with `clock_min_samples` before `race_ready`.
## [codeblock]
## var ready: bool = clock.sample_count() >= cfg.clock_min_samples
## [/codeblock]
func sample_count() -> int:
	return _accepted


## The largest round trip, seconds, among the samples the window holds (the last sample_window accepted); 0 before any
## sample. A client reports it in race_ready so the host can check race_epoch_lead (ADR-0006 sections 6 and 7;
## core-rebuild story 049).
## [codeblock]
## var rtt: float = clock.rtt_max()
## [/codeblock]
func rtt_max() -> float:
	var out: float = 0.0
	# The ring fills from index 0, so the first _held entries are the samples held.
	for i: int in _held:
		out = maxf(out, _rtt[i])
	return out


## Snaps since construction (the first sample is not a snap). RaceClock (story 050) watches it for a change to apply
## ADR-0001's catch-up or resync.
## [codeblock]
## if clock.snap_count() != seen_snaps:
##     seen_snaps = clock.snap_count()
##     race_clock.on_clock_snap()
## [/codeblock]
func snap_count() -> int:
	return _snaps


## The applied offset, seconds (host session minus local seconds). 0 before any sample.
## [codeblock]
## var off: float = clock.offset_applied()
## [/codeblock]
func offset_applied() -> float:
	return _applied


## The current estimate, seconds: the offset of the minimum-RTT sample in the window. 0 before any sample.
## [codeblock]
## var target: float = clock.estimate()
## [/codeblock]
func estimate() -> float:
	return _estimate


## Offset of the minimum-RTT sample held; walks oldest to newest and keeps the newer one on a tie.
func _min_rtt_offset() -> float:
	var i: int = (_next - _held + _window) % _window
	var best_rtt: float = _rtt[i]
	var best_offset: float = _offset[i]
	for _n: int in range(1, _held):
		i = (i + 1) % _window
		if _rtt[i] <= best_rtt:
			best_rtt = _rtt[i]
			best_offset = _offset[i]
	return best_offset
