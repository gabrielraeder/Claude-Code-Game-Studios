class_name NetMetrics
extends RefCounted
## Network quality counters for the new core (ADR-0006 section 9; core-rebuild story 047; closes TD-010): view delay,
## prediction error with teleports left out, round-trip time, the clock's error and offset, remote frames, decode
## failures and anomalies by kind, logged at a rate limit. Pure data: every time is passed in, nothing here reads a
## clock, a file or the network.
##
## Prediction error ([method record_prediction]). On each buffered record b after a:
## `|b.pos - (a.pos + a.vel * (b.t - a.t))|`, with record time `tick * tick_dt`. When b is teleported it adds no error
## sample and one [member teleports] count instead. Whether b is teleported is [member RemoteKartView.last_push_teleported]
## read right after the accepted push (the first record since construction or clear, or an epoch change); NetMetrics never
## decides it again, so a lost flagged record cannot leak a respawn into the average.
##
## Unflagged jump. If b is not teleported but `|b.pos - a.pos| > teleport_jump_speed * (b.t - a.t)`, the jump is still an
## error sample and also anomaly [constant UNFLAGGED_JUMP].
##
## View delay ([method record_arrival]). Per source owner peer p, lateness `synced_race_now - tick * SIM_DT` at arrival
## updates `late_avg_p` and `late_dev_p`, both smoothed by `view_delay_smoothing` (the first arrival sets the average
## and a deviation of 0, as the frozen NetStats did). Then
## `view_delay = clamp(max_p(late_avg_p + 2 * late_dev_p) + 1 / send_hz, view_delay_min, view_delay_max)`: one value
## for every remote kart, the maximum over peers (ADR-0006 section 8). With no peer the maximum term is 0.
##
## Anomaly log. [method note_anomaly] counts every anomaly by kind and writes at most one line per kind per
## `anomaly_log_interval`, carrying the count since that kind's last line. Suppressed counts are written by the next line
## of that kind, or by [method flush_anomaly_log] once the interval has passed. Lines go to the injected `log_line`
## Callable (print when none is given).
##
## Parameters. `send_hz`, `view_delay_min`, `view_delay_max`, `view_delay_smoothing` and `rtt_smoothing` come from the
## injected [NetConfig]. `teleport_jump_speed` (ADR-0006: 120 m/s) and `anomaly_log_interval` (1 s) are constructor
## arguments the caller passes from data: story 047's NetConfig field list does not include them, so where they live is
## an open owner item. `tick_dt` is SIM_DT, passed in so tests can use a dyadic stand-in.
##
## Not here (later stories): byte counting at the send sites and per RPC (story 048, NetLink), and the CSV net log and
## `[net-summary]` port (composition root).
##
## Allocation: [method record_frame] allocates nothing, and [method record_prediction] nothing unless it notes an
## anomaly. [method record_arrival] and [method note_anomaly] add a Dictionary key the first time a peer or a kind is
## seen; a written anomaly line formats a String (at most one per kind per interval). Threads: main thread only.
##
## Usage:
## [codeblock]
## var metrics := NetMetrics.new(cfg, NativeBootCheck.SIM_DT, teleport_jump_speed, anomaly_log_interval)
## # per decoded record, after the view accepted it:
## if view.push(rec):
##     metrics.record_prediction(prev[rec.slot], rec, view.last_push_teleported, now)
##     metrics.record_arrival(owner_peer, clock.synced_session_time(Time.get_ticks_usec()) - race_epoch
##             - rec.tick * NativeBootCheck.SIM_DT)
## [/codeblock]

## Anomaly kind: a record with the same epoch as the one before moved faster than `teleport_jump_speed`.
const UNFLAGGED_JUMP: StringName = &"unflagged_jump"
## The "2 * late_dev" of ADR-0006 section 8's view-delay formula: a margin of two deviations. A formula constant of the
## ADR, not a NetConfig field (story 047's field list is closed).
const LATE_DEV_MARGIN: float = 2.0

## Seconds remote karts are drawn behind synced race time: the maximum over peers (see the class doc).
var view_delay: float = 0.0
## Smoothed round-trip time, seconds (0 before any sample), and the largest sample seen.
var rtt: float = 0.0
var rtt_max: float = 0.0
## The clock's last error (ClockSync.last_error: estimate minus applied offset) and its applied offset, seconds.
var clock_err: float = 0.0
var clock_offset: float = 0.0
## Records that arrived ([method record_arrival] calls).
var snapshots: int = 0
## Prediction-error samples, their sum and largest value, meters.
var prediction_samples: int = 0
var prediction_error_sum: float = 0.0
var prediction_error_max: float = 0.0
## Teleported records seen by [method record_prediction] (no error sample for them).
var teleports: int = 0
## Remote frames sampled with a pose (INTERPOLATED, HELD or EXTRAPOLATED), and the EXTRAPOLATED ones.
var frames: int = 0
var extrapolated_frames: int = 0
## Packets or records the decoder refused.
var decode_failures: int = 0

var _cfg: NetConfig
var _tick_dt: float = 0.0
var _teleport_jump_speed: float = 0.0
var _anomaly_log_interval: float = 0.0
var _log_line: Callable
## Per source peer: smoothed lateness and its deviation, seconds.
var _late_avg: Dictionary[int, float] = {}
var _late_dev: Dictionary[int, float] = {}
## Per anomaly kind: total, count since the last line, time of the last line.
var _anomaly_total: Dictionary[StringName, int] = {}
var _anomaly_unlogged: Dictionary[StringName, int] = {}
var _anomaly_last_line: Dictionary[StringName, float] = {}
var _has_rtt: bool = false


## cfg: the core NetConfig. tick_dt: seconds per sim tick (SIM_DT). teleport_jump_speed: m/s above which a same-epoch
## move is an unflagged jump. anomaly_log_interval: seconds between two lines of one anomaly kind. log_line: receives
## each anomaly line (print when not valid); it must not hold this object strongly (RefCounted cycle).
## [codeblock]
## var metrics := NetMetrics.new(cfg, NativeBootCheck.SIM_DT, jump_speed, log_interval)
## [/codeblock]
func _init(cfg: NetConfig, tick_dt: float, teleport_jump_speed: float, anomaly_log_interval: float,
		log_line: Callable = Callable()) -> void:
	assert(cfg != null, "NetMetrics: cfg is required")
	assert(tick_dt > 0.0, "NetMetrics: tick_dt must be positive")
	assert(teleport_jump_speed > 0.0 and anomaly_log_interval >= 0.0,
			"NetMetrics: need teleport_jump_speed > 0 and anomaly_log_interval >= 0")
	_cfg = cfg
	_tick_dt = tick_dt
	_teleport_jump_speed = teleport_jump_speed
	_anomaly_log_interval = anomaly_log_interval
	_log_line = log_line
	_update_view_delay()


## Records one arrival from source owner peer owner_peer, lateness seconds late (synced race time minus the record's
## time), and recomputes [member view_delay]. A non-finite lateness is ignored.
## [codeblock]
## metrics.record_arrival(peer_id, race_now - rec.tick * SIM_DT)
## [/codeblock]
func record_arrival(owner_peer: int, lateness: float) -> void:
	if not is_finite(lateness):
		return
	snapshots += 1
	var s: float = _cfg.view_delay_smoothing
	if _late_avg.has(owner_peer):
		var avg: float = lerpf(_late_avg[owner_peer], lateness, s)
		_late_avg[owner_peer] = avg
		_late_dev[owner_peer] = lerpf(_late_dev[owner_peer], absf(lateness - avg), s)
	else:
		_late_avg[owner_peer] = lateness
		_late_dev[owner_peer] = 0.0
	_update_view_delay()


## Drops a source peer (it left), so its lateness no longer sets [member view_delay].
## [codeblock]
## metrics.forget_peer(peer_id)
## [/codeblock]
func forget_peer(owner_peer: int) -> void:
	_late_avg.erase(owner_peer)
	_late_dev.erase(owner_peer)
	_update_view_delay()


## Records the prediction error of record b after the previous buffered record a of the same kart, unless
## b_teleported ([member RemoteKartView.last_push_teleported] right after b's accepted push), which counts one
## [member teleports] instead. now: seconds, monotonic, for the anomaly rate limit. a may be null only when b is
## teleported (the first record); a null a otherwise, or b not after a, records nothing.
## [codeblock]
## if view.push(rec):
##     metrics.record_prediction(prev, rec, view.last_push_teleported, now)
## [/codeblock]
func record_prediction(a: NetKartRecord, b: NetKartRecord, b_teleported: bool, now: float) -> void:
	if b_teleported:
		teleports += 1
		return
	if a == null or b.tick <= a.tick:
		return
	var dt: float = float(b.tick - a.tick) * _tick_dt
	var err: float = (b.position - (a.position + a.velocity * dt)).length()
	prediction_samples += 1
	prediction_error_sum += err
	prediction_error_max = maxf(prediction_error_max, err)
	if (b.position - a.position).length() > _teleport_jump_speed * dt:
		note_anomaly(UNFLAGGED_JUMP, now)


## Mean prediction error, meters (0 with no sample).
## [codeblock]
## var avg: float = metrics.prediction_error_average()
## [/codeblock]
func prediction_error_average() -> float:
	return prediction_error_sum / float(prediction_samples) if prediction_samples > 0 else 0.0


## Records one remote kart's sample state ([enum RemoteKartView.SampleState]): INTERPOLATED, HELD and EXTRAPOLATED are
## frames, EXTRAPOLATED also an extrapolated frame; EMPTY, STALE and REFUSED are not counted.
## [codeblock]
## metrics.record_frame(view.sample(t, RemoteKartView.Consumer.PRESENTATION, pose))
## [/codeblock]
func record_frame(state: int) -> void:
	if state == RemoteKartView.SampleState.INTERPOLATED or state == RemoteKartView.SampleState.HELD:
		frames += 1
	elif state == RemoteKartView.SampleState.EXTRAPOLATED:
		frames += 1
		extrapolated_frames += 1


## Percentage of counted frames that were EXTRAPOLATED (0 with no frame).
## [codeblock]
## var pct: float = metrics.extrapolated_percent()
## [/codeblock]
func extrapolated_percent() -> float:
	return 100.0 * float(extrapolated_frames) / float(frames) if frames > 0 else 0.0


## Records one round-trip sample, seconds: the first sets [member rtt], later ones are smoothed by `rtt_smoothing`.
## A negative or non-finite sample is ignored.
## [codeblock]
## metrics.record_rtt(rtt_seconds)
## [/codeblock]
func record_rtt(sample: float) -> void:
	if not is_finite(sample) or sample < 0.0:
		return
	rtt = lerpf(rtt, sample, _cfg.rtt_smoothing) if _has_rtt else sample
	rtt_max = maxf(rtt_max, sample)
	_has_rtt = true


## Copies the clock's last error and applied offset into [member clock_err] and [member clock_offset].
## [codeblock]
## clock.step(dt)
## metrics.record_clock(clock)
## [/codeblock]
func record_clock(clock: ClockSync) -> void:
	clock_err = clock.last_error
	clock_offset = clock.offset_applied()


## Counts one refused packet or record.
## [codeblock]
## if SnapshotCodec.read_header(buf) < 0: metrics.note_decode_failure()
## [/codeblock]
func note_decode_failure() -> void:
	decode_failures += 1


## Counts one anomaly of kind at time now (seconds) and writes a line when that kind has had none for
## `anomaly_log_interval`. Returns true when it wrote one.
## [codeblock]
## metrics.note_anomaly(&"ownership_drop", now)
## [/codeblock]
func note_anomaly(kind: StringName, now: float) -> bool:
	_anomaly_total[kind] = _anomaly_total.get(kind, 0) + 1
	_anomaly_unlogged[kind] = _anomaly_unlogged.get(kind, 0) + 1
	return _maybe_log(kind, now)


## Writes the suppressed count of every kind whose interval has passed at now. Returns the lines written.
## [codeblock]
## metrics.flush_anomaly_log(now)   # e.g. once per net log row
## [/codeblock]
func flush_anomaly_log(now: float) -> int:
	var written: int = 0
	for kind: StringName in _anomaly_unlogged:
		if _anomaly_unlogged[kind] > 0 and _maybe_log(kind, now):
			written += 1
	return written


## Anomalies of kind since construction.
## [codeblock]
## var jumps: int = metrics.anomaly_count(NetMetrics.UNFLAGGED_JUMP)
## [/codeblock]
func anomaly_count(kind: StringName) -> int:
	return _anomaly_total.get(kind, 0)


func _maybe_log(kind: StringName, now: float) -> bool:
	if _anomaly_last_line.has(kind) and now - _anomaly_last_line[kind] < _anomaly_log_interval:
		return false
	var line: String = "[net-anomaly] %s count=%d" % [kind, _anomaly_unlogged[kind]]
	_anomaly_last_line[kind] = now
	_anomaly_unlogged[kind] = 0
	if _log_line.is_valid():
		_log_line.call(line)
	else:
		print(line)
	return true


func _update_view_delay() -> void:
	var worst: float = 0.0
	var any: bool = false
	for peer: int in _late_avg:
		var v: float = _late_avg[peer] + LATE_DEV_MARGIN * _late_dev[peer]
		worst = v if not any else maxf(worst, v)
		any = true
	var send_interval: float = 1.0 / _cfg.send_hz if _cfg.send_hz > 0.0 else 0.0
	view_delay = clampf(worst + send_interval, _cfg.view_delay_min, _cfg.view_delay_max)
