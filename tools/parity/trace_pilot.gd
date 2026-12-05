extends RefCounted
## Trace-following pilot of the parity harness (core-rebuild story 025; ADR-0003 Validation
## Criteria; design/gdd/driving-and-drift.md section 8 AC-P1). REGRESSION TOOL, never game code.
##
## The pilot steers along a golden trace's own x, z, height path and replays the golden drift
## (`drifting`, `drift_dir`), hop (from the golden log's takeoffs) and throttle cues keyed by the
## distance travelled along that golden path. It never reads the trace's time (`race_time`) or
## track distance (`track_s`) to time a cue: the only clock is where the kart is on the golden
## path. Two reads of the golden trace go beyond x, z, height (owner decision 2026-12-04, "keep,
## prove and log"): the golden `yaw` (heading target and yaw-rate feed-forward) and the golden
## `drift_tier` paid at each release (the tier guard). The countdown press, before the kart can
## move, is keyed to the countdown's time_to_go. Every compensation is counted ([method
## compensation]) and the adapter writes the counts into its meta.json.
##
## Robustness to cue timing (owner decision 2026-12-04): a drift's first tick steers to land on the
## golden yaw rather than at full steer, a drift that starts late is aimed at the golden yaw before
## the drift, and with the adapter's drift-charge model the tier cap releases a drift before it
## charges past the tier the golden drift paid (the tier guard is the other side of the same rule).
##
## The adapter contract is documented once, in tools/parity/README.md.
## No class_name: tools load it with preload, so the global class cache is not touched.

## Columns of the golden trace the pilot needs (tools/capture_traces.gd TRACE_HEADER names).
const NEEDED_COLUMNS: PackedStringArray = ["kart", "x", "z", "height", "yaw", "drifting", "drift_dir",
		"drift_tier", "boost", "race_time"]
## Pilot settings read from the config's "pilot" object as floats / ints; any other key is reported.
const FLOAT_KEYS: PackedStringArray = ["yaw_lead_s", "cross_gain", "min_speed", "steer_gain", "yaw_rate_gain",
		"drift_rate_gain", "drift_land_ticks", "tick_s", "release_lead_s", "tier_hold_ticks", "cue_offset_ticks", "hop_lead_m",
		"hop_release_m", "start_press_time_to_go", "default_throttle", "default_brake"]
const INT_KEYS: PackedStringArray = ["search_back", "search_ahead"]
const LIST_KEYS: PackedStringArray = ["throttle_cues"]
## Consecutive golden points closer than this (metres) are one point (the held countdown ticks).
const SAME_POINT_EPS: float = 0.000001
## The golden log prints takeoff times with two decimals: a row matches within half of 0.01 s.
const TAKEOFF_T_MATCH: float = 0.005
## Half-span (metres) of the golden path used for its tangent at the kart.
const TANGENT_HALF_M: float = 1.0
## Cue clock: a cue fires when the kart is within this share of one tick of travel of it (nearest tick).
const CUE_ROUND: float = 0.5
## Drift feed-forward window, in ticks of travel ahead of the kart: [from, to]. It starts half a tick
## ahead so it never reaches back over the drift-start yaw jump.
const DRIFT_FF_FROM: float = 0.5
const DRIFT_FF_TO: float = 1.5
## Lowest speed (m/s) used to size the feed-forward step, so a stopped kart still looks ahead.
const MIN_FF_SPEED: float = 1.0
## A drift still held when the golden trace ends is released this far past the path's end (metres).
const OPEN_CUE_TAIL_M: float = 1.0
## |steer| at or above this counts as saturated (a float compare, not tuning).
const SATURATED: float = 0.999999
## A modulated drift start keeps |steer| this far above the vehicle's drift_start_steer (the frozen
## kart starts a drift only when |steer| is strictly above it).
const START_STEER_MARGIN: float = 0.01
## A drift cue the kart has passed without drifting stays "not started" for this many ticks of
## travel: heading target and feed-forward stay on the golden yaw before the drift.
const LATE_START_TICKS: float = 2.0

## Heading target: the golden yaw this many seconds of travel ahead (speed * yaw_lead_s metres).
var yaw_lead_s: float = 0.0
## Cross-track correction: the heading target turns by atan(cross_gain * offset / speed) toward
## the golden path (Stanley-style; offset in metres, speed at least min_speed m/s).
var cross_gain: float = 3.0
var min_speed: float = 5.0
## Steering gain on the heading error (rad) when the adapter gives no turn map or the kart is airborne.
var steer_gain: float = 6.0
## Grounded, not drifting, with a turn map: yaw rate asked = golden yaw rate over the next tick
## (feed-forward) + yaw_rate_gain * heading error.
var yaw_rate_gain: float = 15.0
## While drifting: yaw rate asked = golden yaw rate (feed-forward) + drift_rate_gain * heading error.
var drift_rate_gain: float = 15.0
## While drifting, when above 0: yaw rate asked = the rate that lands the kart on the golden yaw
## (with the cross-track correction) this many ticks of travel ahead, instead of the line above.
var drift_land_ticks: float = 0.0
## One simulation tick in seconds (ADR-0001 pins 60 Hz).
var tick_s: float = 1.0 / 60.0
## A drift cue ends early by this much travel time (seconds x speed), so a drift is never held past
## the golden release point (a tick too long can reach a tier the golden drift never paid).
var release_lead_s: float = 1.0 / 60.0
## Tier guard: a drifting kart whose tier is still below the tier the golden drift paid keeps
## holding up to this many ticks of travel past the release point. 0 = off.
var tier_hold_ticks: float = 2.0
## Sensitivity pass only: every cue fires this many ticks of travel earlier (+) or later (-).
var cue_offset_ticks: float = 0.0
## The hop (drift press for the trick) starts this far (metres of golden path) before a golden
## takeoff, and the drift button is released for hop_release_m before that.
var hop_lead_m: float = 4.0
var hop_release_m: float = 6.0
## During the countdown the throttle is pressed once time_to_go is at or below this (seconds).
var start_press_time_to_go: float = 0.075
## Throttle and brake outside every throttle cue.
var default_throttle: float = 1.0
var default_brake: float = 0.0
## Projection search window around the last segment, in golden points (back, ahead). The back
## window reaches a respawn point behind the kart (story 025 try runs: a 30-point window re-fell).
var search_back: int = 600
var search_ahead: int = 240

## Drift yaw of the driven vehicle: x = drift_yaw_base, y = drift_yaw_range (rad/s).
var drift_map: Vector2 = Vector2.ZERO
## Grounded yaw rate (rad/s) of a full steer at the kart's current speed; 0 = unknown.
var turn_rate_per_steer: float = 0.0
## |steer| the driven vehicle needs to start a drift; below 0 = unknown (a drift starts at full steer).
var drift_start_steer: float = -1.0
## Drift charge model of the driven vehicle: charge seconds of each tier, and the charge bonus of
## an inward steer (charge rate 1 + bonus * max(steer * dir, 0)). Empty = no tier cap.
var charge_tier_times: PackedFloat64Array = PackedFloat64Array()
var charge_steer_bonus: float = 0.0
## Drift cues: [d_on, d_off, dir] in golden-path metres, the button held on [d_on, d_off).
var drift_cues: Array[Vector3] = []
## Golden drift tier paid at each drift cue's release (0 when the release paid no boost).
var drift_cue_tier: PackedInt32Array = PackedInt32Array()
## Golden-path distance of the kart state just before each golden takeoff.
var takeoff_d: PackedFloat64Array = PackedFloat64Array()
## Throttle cues: [d_from, d_to, throttle, brake] (from the config; empty = default everywhere).
var throttle_cues: Array[Vector4] = []
## Kart's distance along the golden path, from the last [method command] or [method project].
var progress: float = 0.0
## Config keys [method setup] did not know (also pushed as warnings).
var config_warnings: PackedStringArray = PackedStringArray()

var _pts: PackedVector3Array = PackedVector3Array()
var _cum: PackedFloat64Array = PackedFloat64Array()
var _yaw: PackedFloat64Array = PackedFloat64Array()
var _seg: int = 0
var _ticks: int = 0
var _guard_ticks: int = 0
var _cap_ticks: int = 0
var _saturated_ticks: int = 0
var _cross_sq: float = 0.0


## Parses golden trace CSV text (tools/capture_traces.gd format) into rows of floats keyed by
## column name, kart 0 only. Returns an empty array when a needed column is missing.
static func parse_trace_csv(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lines: PackedStringArray = text.strip_edges().split("\n")
	if lines.is_empty():
		return out
	var head: PackedStringArray = lines[0].strip_edges().split(",")
	for c in NEEDED_COLUMNS:
		if not head.has(c):
			return out
	for i in range(1, lines.size()):
		var f: PackedStringArray = lines[i].strip_edges().split(",")
		if f.size() != head.size():
			continue
		var row: Dictionary = {}
		for c in NEEDED_COLUMNS:
			row[c] = f[head.find(c)].to_float()
		if int(row["kart"]) == 0:
			out.append(row)
	return out


## Reads the race time of every "[air] TAKEOFF t=..." line of a golden log
## (src/legacy/debug/debug_harness.gd prints it with two decimals).
static func parse_takeoff_times(log_text: String) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	for line in log_text.split("\n"):
		var at: int = line.find("[air] TAKEOFF t=")
		if at < 0:
			continue
		var rest: String = line.substr(at + "[air] TAKEOFF t=".length())
		out.append(rest.get_slice(" ", 0).to_float())
	return out


## Builds the golden path and the cues. [param rows] from [method parse_trace_csv],
## [param takeoff_times] from [method parse_takeoff_times], [param config] the "pilot" object of
## tools/parity/parity_config.json (missing keys keep the defaults above). Returns "" or an error.
func setup(rows: Array[Dictionary], takeoff_times: PackedFloat64Array, config: Dictionary) -> String:
	if rows.size() < 2:
		return "golden trace has fewer than 2 rows"
	_load_config(config)
	var row_d: PackedFloat64Array = _build_path(rows)
	if _pts.size() < 2:
		return "golden trace never moves"
	_build_drift_cues(rows, row_d)
	_build_takeoffs(rows, row_d, takeoff_times)
	reset()
	return ""


## The adapter's vehicle model: drift yaw (x = drift_yaw_base, y = drift_yaw_range, rad/s) and the
## grounded yaw rate of a full steer at the kart's current speed (0 = unknown), and the |steer| a
## drift start needs (below 0 = unknown). Call before [method command].
func set_vehicle_model(drift_yaw: Vector2, turn_rate: float, start_steer: float = -1.0) -> void:
	drift_map = drift_yaw
	turn_rate_per_steer = turn_rate
	drift_start_steer = start_steer


## The adapter's drift charge model (enables the tier cap; the state then carries drift_charge):
## [param tier_times] charge seconds of tiers 1, 2, ..; [param steer_bonus] inward-steer charge bonus.
func set_drift_charge_model(tier_times: PackedFloat64Array, steer_bonus: float) -> void:
	charge_tier_times = tier_times
	charge_steer_bonus = steer_bonus


## Puts the projection back at the start of the golden path and clears the compensation counters.
func reset() -> void:
	_seg = 0
	progress = 0.0
	_ticks = 0
	_guard_ticks = 0
	_cap_ticks = 0
	_saturated_ticks = 0
	_cross_sq = 0.0


## Compensation counters since [method reset], over racing ticks: ticks the tier guard held a drift
## past the golden release, ticks the tier cap released one early, ticks the steer was saturated,
## and the cross-track RMS in metres.
func compensation() -> Dictionary:
	return {"racing_ticks": _ticks, "guard_hold_ticks": _guard_ticks, "tier_cap_ticks": _cap_ticks,
			"steer_saturated_ticks": _saturated_ticks,
			"cross_track_rms_m": sqrt(_cross_sq / float(_ticks)) if _ticks > 0 else 0.0}


## Total length of the golden path in metres.
func path_length() -> float:
	return _cum[_cum.size() - 1] if not _cum.is_empty() else 0.0


## Point of the golden path [param d] metres from its start (clamped to its ends).
func point_at(d: float) -> Vector3:
	var at: Vector2 = _locate(d)
	return _pts[int(at.x)].lerp(_pts[mini(int(at.x) + 1, _pts.size() - 1)], at.y)


## Golden yaw (unwrapped, rad) [param d] metres along the golden path.
func yaw_at(d: float) -> float:
	var at: Vector2 = _locate(d)
	return lerpf(_yaw[int(at.x)], _yaw[mini(int(at.x) + 1, _yaw.size() - 1)], at.y)


## Distance along the golden path of the point nearest [param pos] (x, height, z), searched in a
## window around the last match so stacked roads never swap. Updates [member progress].
func project(pos: Vector3) -> float:
	var best: float = INF
	var best_d: float = progress
	var best_seg: int = _seg
	for i in range(maxi(_seg - search_back, 0), mini(_seg + search_ahead, _pts.size() - 2) + 1):
		var a: Vector3 = _pts[i]
		var ab: Vector3 = _pts[i + 1] - a
		var l2: float = ab.length_squared()
		var t: float = clampf((pos - a).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
		var dist: float = pos.distance_squared_to(a + ab * t)
		if dist < best:
			best = dist
			best_seg = i
			best_d = _cum[i] + (_cum[i + 1] - _cum[i]) * t
	_seg = best_seg
	progress = best_d
	return best_d


## The command for the next tick from the kart's [param state] before it (tools/parity/README.md)
## and [param time_to_go] (countdown seconds, 0 once racing).
func command(state: Dictionary, time_to_go: float) -> Dictionary:
	var cmd: Dictionary = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "drift": false}
	if time_to_go > 0.0:
		cmd["throttle"] = 1.0 if time_to_go <= start_press_time_to_go else 0.0
		return cmd
	var k: Dictionary = _kinematics(state)
	cmd["steer"] = _steer(state, k)
	_apply_throttle(cmd, k)
	_apply_drift(cmd, state, k)
	_apply_hops(cmd, k)
	_ticks += 1
	_cross_sq += float(k["offset"]) * float(k["offset"])
	if absf(float(cmd["steer"])) >= SATURATED:
		_saturated_ticks += 1
	if bool(k["guard"]):
		_guard_ticks += 1
	if bool(k["cap"]):
		_cap_ticks += 1
	return cmd


# Reads the "pilot" config object; keys it does not know go to config_warnings.
func _load_config(config: Dictionary) -> void:
	config_warnings.clear()
	for key: String in config.keys():
		if FLOAT_KEYS.has(key):
			set(key, float(config[key]))
		elif INT_KEYS.has(key):
			set(key, int(config[key]))
		elif not LIST_KEYS.has(key):
			config_warnings.append(key)
			push_warning("[parity] unknown pilot config key '%s' ignored" % key)
	throttle_cues.clear()
	for c in config.get("throttle_cues", []):
		throttle_cues.append(Vector4(float(c[0]), float(c[1]), float(c[2]), float(c[3])))


# Golden path points (repeats removed), their distances and unwrapped yaws; returns each row's distance.
func _build_path(rows: Array[Dictionary]) -> PackedFloat64Array:
	_pts.clear()
	_cum.clear()
	_yaw.clear()
	var row_d: PackedFloat64Array = PackedFloat64Array()
	var total: float = 0.0
	for r in rows:
		var p := Vector3(float(r["x"]), float(r["height"]), float(r["z"]))
		if _pts.is_empty() or p.distance_to(_pts[_pts.size() - 1]) > SAME_POINT_EPS:
			if not _pts.is_empty():
				total += p.distance_to(_pts[_pts.size() - 1])
			_pts.append(p)
			_cum.append(total)
			var y: float = float(r["yaw"])
			if not _yaw.is_empty():
				y = _yaw[_yaw.size() - 1] + wrapf(y - _yaw[_yaw.size() - 1], -PI, PI)  # unwrapped
			_yaw.append(y)
		row_d.append(total)
	return row_d


# A cue is keyed to the state BEFORE the golden tick that changed: row i-1's distance.
func _build_drift_cues(rows: Array[Dictionary], row_d: PackedFloat64Array) -> void:
	drift_cues.clear()
	drift_cue_tier.clear()
	var on_at: float = -1.0
	var dir: int = 0
	for i in range(1, rows.size()):
		var was: bool = float(rows[i - 1]["drifting"]) > 0.5
		var now: bool = float(rows[i]["drifting"]) > 0.5
		if now and not was:
			on_at = row_d[i - 1]
			dir = int(rows[i]["drift_dir"])
		elif was and not now and on_at >= 0.0:
			drift_cues.append(Vector3(on_at, row_d[i - 1], dir))
			var paid: bool = float(rows[i].get("boost", 1.0)) > 0.0
			drift_cue_tier.append(int(rows[i - 1].get("drift_tier", 0)) if paid else 0)
			on_at = -1.0
	if on_at >= 0.0:
		drift_cues.append(Vector3(on_at, path_length() + OPEN_CUE_TAIL_M, dir))
		drift_cue_tier.append(0)


# Golden-path distance of the state before each golden takeoff (matched to rows by race time).
func _build_takeoffs(rows: Array[Dictionary], row_d: PackedFloat64Array, times: PackedFloat64Array) -> void:
	takeoff_d.clear()
	for t in times:
		for i in range(1, rows.size()):
			if float(rows[i]["race_time"]) >= t - TAKEOFF_T_MATCH:
				takeoff_d.append(row_d[i - 1])
				break


# Progress, speeds, signed offset (+ = left of the golden path) and the cue clocks of [param state].
func _kinematics(state: Dictionary) -> Dictionary:
	var pos := Vector3(float(state["x"]), float(state["height"]), float(state["z"]))
	var d: float = project(pos)
	var speed: float = maxf(float(state["speed"]), 0.0)
	var near: Vector3 = point_at(d)
	var ahead: Vector3 = point_at(d + TANGENT_HALF_M) - point_at(d - TANGENT_HALF_M)
	var fwd := Vector2(ahead.x, ahead.z).normalized()
	var shift: float = speed * tick_s * cue_offset_ticks
	return {"d": d, "speed": speed, "v": maxf(speed, min_speed), "drifting": bool(state["drifting"]),
			"offset": Vector2(pos.x - near.x, pos.z - near.z).dot(Vector2(fwd.y, -fwd.x)),
			"step": maxf(speed, MIN_FF_SPEED) * tick_s, "guard": false, "cap": false,
			"dc": d + speed * tick_s * CUE_ROUND + shift, "de": d + speed * release_lead_s + shift}


# Steer from the heading error to the golden yaw (with cross-track correction) and the feed-forward.
func _steer(state: Dictionary, k: Dictionary) -> float:
	var d: float = k["d"]
	var lead_d: float = d + float(k["v"]) * yaw_lead_s
	lead_d = minf(lead_d, _pending_drift_start(k, lead_d - d))  # never aim past a drift not started
	var want: float = yaw_at(lead_d) - atan(cross_gain * float(k["offset"]) / float(k["v"]))
	var diff: float = wrapf(want - float(state["yaw"]), -PI, PI)
	var step: float = k["step"]
	if bool(k["drifting"]) and drift_map.y > 0.0:
		var ddir: float = float(int(state["drift_dir"]))
		var rate: float = (yaw_at(d + step * DRIFT_FF_TO) - yaw_at(d + step * DRIFT_FF_FROM)) / tick_s \
				+ drift_rate_gain * diff
		if drift_land_ticks > 0.0:
			rate = _land_rate(state, k, drift_land_ticks)
		return clampf((rate * ddir - drift_map.x) / drift_map.y, -1.0, 1.0) * ddir
	if turn_rate_per_steer > 0.0 and bool(state.get("grounded", true)):
		return clampf((_grounded_ff(k) + yaw_rate_gain * diff) / turn_rate_per_steer,
				-1.0, 1.0)
	return clampf(diff * steer_gain, -1.0, 1.0)


# Golden yaw change over this tick of travel (rad/s); the window stops short of a drift start.
func _grounded_ff(k: Dictionary) -> float:
	var d: float = k["d"]
	var step: float = k["step"]
	var from: float = d
	var start: float = _pending_drift_start(k, step)
	if start < INF:
		from = minf(d, start) - step
	return (yaw_at(from + step) - yaw_at(from)) / tick_s


# Start of a drift cue the kart has not started drifting on: one that starts within [param ahead]
# metres, or that it passed less than LATE_START_TICKS ticks of travel ago. INF when none.
func _pending_drift_start(k: Dictionary, ahead: float) -> float:
	if bool(k["drifting"]):
		return INF
	var d: float = k["d"]
	for c in drift_cues:
		if c.x < d + ahead and d < c.x + float(k["step"]) * LATE_START_TICKS:
			return c.x
	return INF


# Drift yaw rate (rad/s) that lands the kart on the golden yaw, cross-track corrected, [param ticks]
# ticks of travel ahead.
func _land_rate(state: Dictionary, k: Dictionary, ticks: float) -> float:
	var n: float = maxf(ticks, 1.0)
	var want: float = yaw_at(float(k["d"]) + float(k["step"]) * n) - atan(cross_gain * float(k["offset"]) / float(k["v"]))
	return wrapf(want - float(state["yaw"]), -PI, PI) / (tick_s * n)


func _apply_throttle(cmd: Dictionary, k: Dictionary) -> void:
	cmd["throttle"] = default_throttle
	cmd["brake"] = default_brake
	for c in throttle_cues:
		if float(k["dc"]) >= c.x and float(k["dc"]) < c.y:
			cmd["throttle"] = c.z
			cmd["brake"] = c.w


# Holds the drift button on a drift cue (and through the tier guard); a starting drift steers to its side.
func _apply_drift(cmd: Dictionary, state: Dictionary, k: Dictionary) -> void:
	var tier: int = int(state.get("drift_tier", -1))
	for ci in drift_cues.size():
		var c: Vector3 = drift_cues[ci]
		var held: bool = float(k["dc"]) >= c.x and float(k["de"]) < c.y
		if not held and _guard_holds(ci, k, tier):
			held = true
			k["guard"] = true
		if held and _cap_releases(ci, cmd, state):
			k["cap"] = true
			return
		if held:
			cmd["drift"] = true
			if not bool(k["drifting"]):
				cmd["steer"] = _start_steer(state, k, int(c.z))  # the steer's side locks the drift in
			return


# Steer of a drift's first tick: the drift yaw rate that lands on the golden yaw one tick ahead, on
# the cue's side and above the start threshold; full steer when the threshold or drift map is unknown.
func _start_steer(state: Dictionary, k: Dictionary, dir: int) -> float:
	if drift_start_steer < 0.0 or drift_map.y <= 0.0:
		return float(dir)
	var low: float = minf(drift_start_steer + START_STEER_MARGIN, 1.0)
	return clampf((_land_rate(state, k, 1.0) * float(dir) - drift_map.x) / drift_map.y, low, 1.0) * float(dir)


# Tier cap: release now when one more drifting tick at this steer would charge the kart past the tier
# the golden drift paid (needs the charge model and the state's drift_charge).
func _cap_releases(ci: int, cmd: Dictionary, state: Dictionary) -> bool:
	var paid: int = drift_cue_tier[ci]
	if not bool(state["drifting"]) or paid >= charge_tier_times.size() or not state.has("drift_charge"):
		return false
	var inward: float = maxf(float(cmd["steer"]) * float(int(state["drift_dir"])), 0.0)
	return float(state["drift_charge"]) + tick_s * (1.0 + charge_steer_bonus * inward) >= charge_tier_times[paid]


# Tier guard: drifting past the release point while below the tier the golden drift paid.
func _guard_holds(ci: int, k: Dictionary, tier: int) -> bool:
	var c: Vector3 = drift_cues[ci]
	var dc: float = k["dc"]
	return bool(k["drifting"]) and tier >= 0 and tier < drift_cue_tier[ci] and dc >= c.x \
			and dc < c.y + float(k["speed"]) * tick_s * tier_hold_ticks


func _apply_hops(cmd: Dictionary, k: Dictionary) -> void:
	var dc: float = k["dc"]
	for t in takeoff_d:
		if dc >= t - hop_lead_m and dc < t:
			cmd["drift"] = true
		elif dc >= t - hop_lead_m - hop_release_m and dc < t - hop_lead_m:
			cmd["drift"] = false


# Segment index (x) and fraction along it (y) of distance [param d], clamped to the path.
func _locate(d: float) -> Vector2:
	if d <= 0.0:
		return Vector2(0.0, 0.0)
	if d >= path_length():
		return Vector2(float(_pts.size() - 1), 0.0)
	var lo: int = 0
	var hi: int = _cum.size() - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) >> 1
		if _cum[mid] <= d:
			lo = mid
		else:
			hi = mid
	var seg_len: float = _cum[hi] - _cum[lo]
	return Vector2(float(lo), (d - _cum[lo]) / seg_len if seg_len > 0.0 else 0.0)
