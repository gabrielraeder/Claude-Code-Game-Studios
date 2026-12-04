extends RefCounted
## Trace-following pilot of the parity harness (core-rebuild story 025; ADR-0003 Validation
## Criteria; design/gdd/driving-and-drift.md section 8 AC-P1). REGRESSION TOOL, never game code.
##
## The pilot steers along a golden trace's own x, z, height path and replays the golden drift
## (`drifting`, `drift_dir`), hop (from the golden log's takeoffs) and throttle cues keyed by the
## distance travelled along that golden path. It never reads the trace's time (`race_time`) or
## track distance (`track_s`) to time a cue: the only clock is where the kart is on the golden
## path (the countdown press, before the kart can move, is keyed to the countdown itself).
##
## Adapter contract (the same pilot drives the frozen KartSim here and the rebuilt kart in story
## 026). Each tick an adapter calls [method command] with the kart's state BEFORE the tick:
##   state: { x: float, z: float, height: float, yaw: float (rad, 0 = -Z forward, + = left),
##            speed: float (m/s), drifting: bool, drift_dir: int (-1, 0, +1), grounded: bool (optional),
##            drift_tier: int (optional, enables the tier guard) }
##   time_to_go: seconds until GO during the start countdown, 0 once racing
## and applies the returned command { throttle: float, brake: float, steer: float (-1..1, + = left),
## drift: bool } to its kart. It sets [member drift_map] to its vehicle's drift yaw (base, range) and
## [member turn_rate_per_steer] to its grounded yaw rate per unit steer at the current speed.
## No class_name: tools load it with preload, so the global class cache is not touched.

## Columns of the golden trace the pilot needs (tools/capture_traces.gd TRACE_HEADER names).
const NEEDED_COLUMNS: PackedStringArray = ["kart", "x", "z", "height", "yaw", "drifting", "drift_dir", "drift_tier", "race_time"]
## Consecutive golden points closer than this (metres) are one point (the held countdown ticks).
const SAME_POINT_EPS: float = 0.000001

## Heading target: the golden yaw this many seconds of travel ahead (speed * yaw_lead_s metres).
var yaw_lead_s: float = 0.0
## Cross-track correction: the heading target turns by atan(cross_gain * offset / speed) toward
## the golden path (Stanley-style; offset in metres, speed at least min_speed m/s).
var cross_gain: float = 3.0
var min_speed: float = 5.0
## Steering gain on the heading error (rad) when not drifting and the adapter gives no turn map
## (or the kart is in the air).
var steer_gain: float = 6.0
## Grounded, not drifting, with a turn map: yaw rate asked = golden yaw rate over the next tick
## (feed-forward) + yaw_rate_gain * heading error.
var yaw_rate_gain: float = 15.0
## While drifting: yaw rate asked = golden yaw rate (feed-forward) + drift_rate_gain * heading error.
var drift_rate_gain: float = 15.0
## One simulation tick in seconds (ADR-0001 pins 60 Hz). Cues fire on the tick whose pre-tick
## position is nearest the cue: a cue at distance c fires once progress + speed * tick_s / 2 >= c.
## While drifting, the feed-forward yaw rate is the golden yaw change over the next tick of travel.
var tick_s: float = 0.016667
## A drift cue ends early by this much travel time (seconds × speed): the release fires on the tick
## whose post-tick position reaches the golden release point, so a drift is never held past it (a
## tick held too long can reach the next tier the golden drift never paid).
var release_lead_s: float = 0.016667
## Tier guard: a drifting kart whose drift tier (state drift_tier) is still below the tier the golden
## drift was released at keeps holding up to this many ticks of travel past the release point.
var tier_hold_ticks: float = 2.0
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
## Drift yaw of the driven vehicle: x = drift_yaw_base, y = drift_yaw_range (rad/s). Set by the adapter.
var drift_map: Vector2 = Vector2.ZERO
## Grounded yaw rate (rad/s) of a full steer at the kart's current speed, when not drifting. Set by
## the adapter each tick; 0 = unknown (the pilot then steers on the heading error alone).
var turn_rate_per_steer: float = 0.0

## Drift cues: [d_on, d_off, dir] in golden-path metres, the button held on [d_on, d_off).
var drift_cues: Array[Vector3] = []
## Golden drift tier at each drift cue's release (the tier it paid), same order as drift_cues.
var drift_cue_tier: PackedInt32Array = PackedInt32Array()
## Golden-path distance of the kart state just before each golden takeoff.
var takeoff_d: PackedFloat64Array = PackedFloat64Array()
## Throttle cues: [d_from, d_to, throttle, brake] (from the config; empty = default everywhere).
var throttle_cues: Array[Vector4] = []
## Kart's distance along the golden path, from the last [method command] or [method project].
var progress: float = 0.0

var _pts: PackedVector3Array = PackedVector3Array()
var _cum: PackedFloat64Array = PackedFloat64Array()
var _yaw: PackedFloat64Array = PackedFloat64Array()
var _seg: int = 0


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
	for key in ["yaw_lead_s", "cross_gain", "min_speed", "steer_gain", "yaw_rate_gain", "drift_rate_gain", "tick_s", "release_lead_s", "tier_hold_ticks", "hop_lead_m", "hop_release_m",
			"start_press_time_to_go", "default_throttle", "default_brake"]:
		if config.has(key):
			set(key, float(config[key]))
	for key in ["search_back", "search_ahead"]:
		if config.has(key):
			set(key, int(config[key]))
	throttle_cues.clear()
	for c in config.get("throttle_cues", []):
		throttle_cues.append(Vector4(float(c[0]), float(c[1]), float(c[2]), float(c[3])))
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
	if _pts.size() < 2:
		return "golden trace never moves"
	# A cue is keyed to the state BEFORE the golden tick that changed: row i-1's distance.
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
			drift_cue_tier.append(int(rows[i - 1].get("drift_tier", 0)))
			on_at = -1.0
	if on_at >= 0.0:
		drift_cues.append(Vector3(on_at, total + 1.0, dir))
		drift_cue_tier.append(0)
	takeoff_d.clear()
	for t in takeoff_times:
		for i in range(1, rows.size()):
			if float(rows[i]["race_time"]) >= t - 0.005:
				takeoff_d.append(row_d[i - 1])
				break
	reset()
	return ""


## Puts the projection back at the start of the golden path.
func reset() -> void:
	_seg = 0
	progress = 0.0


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


## Distance along the golden path of the point nearest [param pos] (x, height, z), searched in a
## window around the last match so stacked roads never swap. Updates [member progress].
func project(pos: Vector3) -> float:
	var best: float = INF
	var best_d: float = progress
	var best_seg: int = _seg
	var from: int = maxi(_seg - search_back, 0)
	var to: int = mini(_seg + search_ahead, _pts.size() - 2)
	for i in range(from, to + 1):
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


## The command for the next tick from the kart's [param state] before it (adapter contract in
## the script doc) and [param time_to_go] (countdown seconds, 0 once racing).
func command(state: Dictionary, time_to_go: float) -> Dictionary:
	var cmd: Dictionary = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "drift": false}
	if time_to_go > 0.0:
		cmd["throttle"] = 1.0 if time_to_go <= start_press_time_to_go else 0.0
		return cmd
	var pos := Vector3(float(state["x"]), float(state["height"]), float(state["z"]))
	var d: float = project(pos)
	var speed: float = float(state["speed"])
	var v: float = maxf(speed, min_speed)
	# Signed offset of the kart left of the golden path (+ = left; forward -Z, left -X at yaw 0).
	var near: Vector3 = point_at(d)
	var ahead: Vector3 = point_at(d + 1.0) - point_at(d - 1.0)
	var fwd := Vector2(ahead.x, ahead.z).normalized()
	var offset: float = Vector2(pos.x - near.x, pos.z - near.z).dot(Vector2(fwd.y, -fwd.x))
	var drifting: bool = bool(state["drifting"])
	var dc: float = d + maxf(speed, 0.0) * tick_s * 0.5  # the cue clock: distance, rounded to the nearest tick
	# Heading target ahead, but never past the start of the next drift cue when not drifting: the golden
	# yaw jumps on a drift's first tick, and steering toward it early turns the kart before its drift.
	var lead_d: float = d + v * yaw_lead_s
	if not drifting:
		for c in drift_cues:
			if c.x > dc and c.x < lead_d:
				lead_d = c.x
				break
	var want: float = yaw_at(lead_d) - atan(cross_gain * offset / v)
	var diff: float = wrapf(want - float(state["yaw"]), -PI, PI)
	cmd["throttle"] = default_throttle
	cmd["brake"] = default_brake
	for c in throttle_cues:
		if dc >= c.x and dc < c.y:
			cmd["throttle"] = c.z
			cmd["brake"] = c.w
	# Golden yaw change over this tick of travel (feed-forward). Not drifting, the window stops short
	# of the next drift cue, whose first tick jumps the golden yaw.
	var step: float = maxf(speed, 1.0) * tick_s
	var ff_from: float = d
	if not drifting:
		for c in drift_cues:
			if c.x > d and c.x < d + step:
				ff_from = d - step
				break
	var ff: float = (yaw_at(ff_from + step) - yaw_at(ff_from)) / tick_s
	if turn_rate_per_steer > 0.0 and bool(state.get("grounded", true)):
		cmd["steer"] = clampf((ff + yaw_rate_gain * diff) / turn_rate_per_steer, -1.0, 1.0)
	else:
		cmd["steer"] = clampf(diff * steer_gain, -1.0, 1.0)
	var cue_dir: int = 0
	var de: float = d + maxf(speed, 0.0) * release_lead_s
	var tier: int = int(state.get("drift_tier", -1))
	for ci in drift_cues.size():
		var c: Vector3 = drift_cues[ci]
		var held: bool = dc >= c.x and de < c.y
		if not held and drifting and tier >= 0 and tier < drift_cue_tier[ci] and dc >= c.x 				and dc < c.y + maxf(speed, 0.0) * tick_s * tier_hold_ticks:
			held = true  # tier guard: the golden drift paid a higher tier than the kart has yet
		if held:
			cue_dir = int(c.z)
			break
	if cue_dir != 0:
		cmd["drift"] = true
		if not drifting:
			cmd["steer"] = float(cue_dir)  # a drift locks in the steer's side when it starts
	if drifting and drift_map.y > 0.0:
		# Golden yaw rate over the next tick of travel (feed-forward) plus heading correction, mapped
		# onto the drift's range. A forward difference: it never reaches back over the drift-start jump.
		var ddir: float = float(int(state["drift_dir"]))
		var rate: float = (yaw_at(d + step * 1.5) - yaw_at(d + step * 0.5)) / tick_s + drift_rate_gain * diff
		cmd["steer"] = clampf((rate * ddir - drift_map.x) / drift_map.y, -1.0, 1.0) * ddir
	for t in takeoff_d:
		if dc >= t - hop_lead_m and dc < t:
			cmd["drift"] = true
		elif dc >= t - hop_lead_m - hop_release_m and dc < t - hop_lead_m:
			cmd["drift"] = false
	return cmd
