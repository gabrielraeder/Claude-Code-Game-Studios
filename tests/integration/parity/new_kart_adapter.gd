extends SceneTree
## New-kart adapter of the parity harness (core-rebuild story 026; ADR-0003 Validation Criteria; Driving & Drift AC-P2;
## Kart Physics AC-P1). REGRESSION HARNESS (test-only), never game code: it follows the adapter contract of tools/parity/README.md ("Adapter
## contract for story 026") so the same tools/parity/trace_pilot.gd that drove the frozen kart drives the rebuilt one.
##
## The rebuilt kart is the native RaceSim (one LOCAL slot: KartBody + DriveState, ADR-0003 / ADR-0007) over the story 008
## generator-baked mesh of the track (tools/legacy_test_bake.gd from the extractor JSON in build/legacy_tracks/). The kart is
## placed at the golden trace's first pose, held for the countdown (VehicleStats.start_countdown_time), then released; every
## tick the pilot is asked for the intent from the kart's state before the tick, and the eight RaceSim stages run in order.
## RaceSim's start logic, pad test and hazard hooks are still stubs (stories 016-020 start logic, 031-032 and 051-053). Owner
## decision 2026-12-05 (story 026 revise): the adapter injects the three golden events those stubs would produce, through
## DriveState's own entry points, never by setting speed ([EventInjector]): the start result (apply_start with the golden
## start level, at GO, when the pilot pressed during the countdown), the hazard spins (where the golden kart was hit, by
## distance along the golden path: the frozen mover hit sequence, hit() unless hit-immune, then apply_hit_slowdown with the
## mover's hit profile and start_hit_immunity; story 026 sector 4 finding) and the boost pads (take_pad every tick, on the golden on-pad stretches, with the golden pad
## seconds). Every injection is counted in meta.json ("injected") and printed by the report. Items are not injected (none of
## the solo golden traces pays an item effect; the golden spins are hazard hits).
##
## The run's track_s is the frozen course frame: the kart's position projected on the extractor's sampled centre lines
## ([FrozenFrame]). Laps are counted on that frame by [FrozenLapCounter] (all interior checkpoints in order, then the line).
## Neither reads src/legacy/: the extractor JSON is neutral data (story 008). The one value the extractor does not carry, a
## spin mover's hit_profile, is read as text from the frozen track resource (no script of it is loaded).
##
## LOCATION (story 026 own call, option (a), provisional): this adapter lives under tests/, not tools/, because it reads the
## DriveState drift state (drifting, drift_dir, drift_tier, drift charge) and the KartBody guard counters through the RaceSim
## debug_ seams (debug_drive, debug_body), which tools/core_greps.sh (story 068) allows only under tests/ and native/. It can move
## to tools/ once Driving & Drift defines the SNAP_DRIFT_STATE packing and a production guard counter exists.
##
## Run (headless, one physics tick per frame):
##   godot --headless --fixed-fps 60 --path . -s res://tests/integration/parity/new_kart_adapter.gd -- \
##       --golden=G.csv --golden-log=G.log --trace-out=OUT.csv --meta-out=OUT.meta.json \
##       [--config=res://tools/parity/parity_config.json] --track=castle_circuit --vehicle=cart [--laps=1]
## Other game arguments (--autopilot, --quit-after-race) are accepted and ignored. Exit 2 on bad arguments or a failed
## setup; no file is written when no row was recorded. An unfinished run (MAX_TICKS_FACTOR) is written: the report fails it.

const Pilot := preload("res://tools/parity/trace_pilot.gd")
const Capture := preload("res://tools/capture_traces.gd")
const Bake := preload("res://tools/legacy_test_bake.gd")
const DEFAULT_CONFIG: String = "res://tools/parity/parity_config.json"
const PILOT_SCRIPT: String = "res://tools/parity/trace_pilot.gd"
const ADAPTER_SCRIPT: String = "res://tests/integration/parity/new_kart_adapter.gd"
## Extractor output folder (story 008, tools/legacy_track_export.gd): <track>.json.
const TRACK_DIR: String = "res://build/legacy_tracks"
## Laps when the arguments give none (tools/parity/run_parity.sh passes --laps=1).
const DEFAULT_LAPS: int = 1
## Event rows of the race: one LOCAL slot and no remote slot emit no KNOCK row; the smallest useful capacity.
const EVENT_CAPACITY: int = 16
## Race seed (no consumer of a seed runs in this slice; a fixed value keeps runs repeatable).
const SEED: int = 26
## A run still racing after this many times the golden trace's row count stops and is written unfinished.
const MAX_TICKS_FACTOR: int = 2
## A track_s step longer than this share of the loop is a wrap of the line (tools/parity/parity_report.py WRAP_SHARE).
const WRAP_SHARE: float = 0.5
## The kart slot of this single-kart race.
const SLOT: int = 0
## Golden log tags the injection reads (story 001 golden logs: the frozen debug harness and item log formats).
const START_LEVEL_TAG: String = "start_boost "
const SPIN_TAG: String = " SPIN kart=0"
const TRICK_TAG: String = "[air] TRICK t="
const LOG_TIME_TAG: String = " t="
## Logged times have two decimals: a golden row matches a logged time within half of 0.01 s (trace_pilot.gd TAKEOFF_T_MATCH).
const LOG_T_MATCH: float = 0.005
## A golden trick boost shows on a row at most this many seconds after its TRICK line (one or two ticks).
const TRICK_MATCH_S: float = 0.03
## Boost seconds compare tolerance (float text), not tuning.
const BOOST_EPS: float = 0.000001
## Frozen track resource (read as text) holding each mover's hit_profile, which the extractor JSON does not carry.
const TRACK_RES: String = "res://assets/tracks/%s/%s.tres"
## Spin movers whose spans lie within this of the nearest one count as tied (a float compare tolerance, not tuning).
const SPAN_TIE_M: float = 0.001

var _pilot: RefCounted
var _sim: RaceSim
var _query: CollisionQuery
var _stats: VehicleStats
var _body: KartBody
var _drive: DriveState
var _frame: FrozenFrame
var _laps: FrozenLapCounter
var _trace_out: String = ""
var _meta_out: String = ""
var _config_path: String = DEFAULT_CONFIG
var _track: String = ""
var _vehicle: String = ""
var _target_laps: int = DEFAULT_LAPS
var _countdown_ticks: int = 0
var _max_ticks: int = 0
var _dt: float = 0.0
var _tick: int = 0
var _rows: PackedStringArray = PackedStringArray()
var _state: Dictionary = {}
var _prev_s: float = 0.0
var _diag: Dictionary = {}
var _meta: Dictionary = {}
var _written: bool = false
var _injector: EventInjector
var _golden_log_text: String = ""
## time_to_go of the pilot's first countdown press (-1: no press).
var _press_ttg: float = -1.0
var _last_surface: int = -1


## The extractor's sampled centre lines as the frozen course frame: track_s of a world position (Godot Y-up, metres).
class FrozenFrame extends RefCounted:
	## Main loop length (m) and the interior checkpoints (ascending, frozen frame).
	var main_length: float = 0.0
	var checkpoint_s: PackedFloat64Array = PackedFloat64Array()
	## One entry per path: pts (PackedVector2Array x, z), y, cum (PackedFloat64Array), closed, main, length, s_in, s_out.
	var paths: Array[Dictionary] = []

	## track_s of [param pos]: the nearest point (3D, centre-line height) over every path's segments; a branch maps its own
	## distance linearly onto [s_in, s_out] of the main loop. Result in [0, main_length).
	func track_s(pos: Vector3) -> float:
		var p := Vector2(pos.x, pos.z)
		var best_d2: float = INF
		var best_s: float = 0.0
		for path: Dictionary in paths:
			var pts: PackedVector2Array = path["pts"]
			var ys: PackedFloat64Array = path["y"]
			var cum: PackedFloat64Array = path["cum"]
			var n: int = pts.size()
			var segs: int = n if bool(path["closed"]) else n - 1
			for i in segs:
				var j: int = (i + 1) % n
				var a: Vector2 = pts[i]
				var ab: Vector2 = pts[j] - a
				var l2: float = ab.length_squared()
				var t: float = 0.0 if l2 <= 0.0 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
				var dy: float = pos.y - lerpf(ys[i], ys[j], t)
				var d2: float = p.distance_squared_to(a + ab * t) + dy * dy
				if d2 < best_d2:
					best_d2 = d2
					var s1: float = cum[j] if j != 0 else float(path["length"])
					best_s = to_main(path, lerpf(cum[i], s1, t))
		return fposmod(best_s, main_length)

	## Main-loop distance of distance [param local] along [param path].
	func to_main(path: Dictionary, local: float) -> float:
		if bool(path["main"]):
			return local
		var length: float = float(path["length"])
		var f: float = 0.0 if length <= 0.0 else local / length
		return lerpf(float(path["s_in"]), float(path["s_out"]), f)


## Lap counting on the frozen frame, frozen trace convention: the `lap` column is 0 until the kart's first forward crossing of
## the line (the grid is behind it), 1 from then; a lap completes on a forward crossing after every interior checkpoint was passed
## in order, and its time is measured from the previous crossing (the frozen lap times start at the line, not at GO).
class FrozenLapCounter extends RefCounted:
	## Interior checkpoints (ascending), loop length (m) and the wrap share (a longer step is a wrap, not a move).
	var checkpoint_s: PackedFloat64Array = PackedFloat64Array()
	var track_length: float = 0.0
	var wrap_share: float = 0.5
	## Index of the next checkpoint to pass; completed lap times (s).
	var next_checkpoint: int = 0
	var lap_times: PackedFloat64Array = PackedFloat64Array()
	## The lap the kart is on (the trace's `lap` column).
	var lap: int = 0
	var _lap_start: float = 0.0

	## One racing tick's move from [param prev_s] to [param s] at [param race_time]; true when it completed a lap.
	func step(prev_s: float, s: float, race_time: float) -> bool:
		var d: float = s - prev_s
		if d >= 0.0 and d < track_length * wrap_share:
			while next_checkpoint < checkpoint_s.size() and prev_s < checkpoint_s[next_checkpoint] \
					and checkpoint_s[next_checkpoint] <= s:
				next_checkpoint += 1
			return false
		if -d <= track_length * wrap_share:
			return false
		if lap == 0:
			lap = 1
			_lap_start = race_time
			next_checkpoint = 0
			return false
		if next_checkpoint < checkpoint_s.size():
			return false
		lap_times.append(race_time - _lap_start)
		_lap_start = race_time
		lap += 1
		next_checkpoint = 0
		return true


## The golden events RaceSim's stub hooks do not produce yet, injected through DriveState's entry points (owner decision
## 2026-12-05). [param drive] arguments are the slot's DriveState (any object with apply_start, hit and take_pad).
class EventInjector extends RefCounted:
	## Golden start level (0 to 3; 0 = no start boost), golden spin distances (ascending, along the golden path) and golden
	## pad stretches (x = from, y = to along the golden path, z = pad seconds).
	var start_level: int = 0
	var spin_d: PackedFloat64Array = PackedFloat64Array()
	## Hit slowdown profile of each golden spin (the mover's hit_profile; -1 = none applied).
	var spin_profile: PackedInt32Array = PackedInt32Array()
	var pads: Array[Vector3] = []
	## Counters written to meta.json "injected".
	var start_level_applied: int = 0
	var spins_fired: int = 0
	var spin_slowdowns: int = 0
	var spin_immunities: int = 0
	var pad_ticks: int = 0
	var pad_onsets: int = 0
	var _next_spin: int = 0
	var _was_on_pad: bool = false

	## At GO, before the first racing tick: the golden start result, when the pilot pressed during the countdown.
	func start(drive: Object, pressed: bool) -> void:
		if pressed and start_level > 0:
			drive.apply_start(start_level, false)
			start_level_applied = start_level

	## After a racing tick (the step 13 place), with the kart at [param d] along the golden path: the spins it has reached,
	## then the pad test (take_pad every tick, on a pad inside a golden on-pad stretch). A spin is the frozen mover hit
	## (src/legacy kart_sim.gd _mover_hit): nothing while hit-immune; else hit(), and when it took, the mover's hit slowdown
	## profile and the hit immunity.
	func after_tick(drive: Object, d: float, grounded: bool) -> void:
		while _next_spin < spin_d.size() and d >= spin_d[_next_spin]:
			if not drive.is_hit_immune() and drive.hit():
				spins_fired += 1
				var profile: int = spin_profile[_next_spin] if _next_spin < spin_profile.size() else -1
				if profile >= 0:
					drive.apply_hit_slowdown(profile)
					spin_slowdowns += 1
				drive.start_hit_immunity()
				spin_immunities += 1
			_next_spin += 1
		var seconds: float = pad_seconds_at(d)
		var on: bool = seconds >= 0.0
		drive.take_pad(grounded, on, maxf(seconds, 0.0))
		if on and grounded:
			pad_ticks += 1
			if not _was_on_pad:
				pad_onsets += 1
		if grounded:
			_was_on_pad = on

	## Pad seconds of the golden on-pad stretch holding [param d], or -1 when none does.
	func pad_seconds_at(d: float) -> float:
		for p: Vector3 in pads:
			if p.x <= d and d <= p.y:
				return p.z
		return -1.0

	## The counters and the plan sizes.
	func counters() -> Dictionary:
		return {"start_level": start_level_applied, "spins_fired": spins_fired, "spins_planned": spin_d.size(),
				"spin_slowdowns": spin_slowdowns, "spin_immunities": spin_immunities, "spin_profiles": Array(spin_profile),
				"pad_ticks": pad_ticks, "pad_onsets": pad_onsets, "pads_planned": pads.size()}


## Calls [member on_tick] every physics tick.
class TickHook extends Node:
	## Called once per physics tick.
	var on_tick: Callable

	func _physics_process(_delta: float) -> void:
		on_tick.call()


## The frozen frame of an extractor document (tools/legacy_track_export.gd format).
static func frozen_frame(doc: Dictionary) -> FrozenFrame:
	var f := FrozenFrame.new()
	f.main_length = float(doc["main_length"])
	f.checkpoint_s = PackedFloat64Array(doc["checkpoint_s"])
	for p: Dictionary in doc["paths"]:
		var flat: Array = p["points"]
		var pts := PackedVector2Array()
		for i in range(0, flat.size() - 1, 2):
			pts.append(Vector2(float(flat[i]), float(flat[i + 1])))
		f.paths.append({"pts": pts, "y": PackedFloat64Array(p["y"]), "cum": PackedFloat64Array(p["cumulative"]),
				"closed": bool(p["closed"]), "main": int(p["index"]) < 0, "index": int(p["index"]), "length": float(p["length"]),
				"s_in": float(p["s_in"]), "s_out": float(p["s_out"])})
	return f


## A lap counter on [param frame]'s checkpoints and loop length.
static func lap_counter(frame: FrozenFrame) -> FrozenLapCounter:
	var c := FrozenLapCounter.new()
	c.checkpoint_s = frame.checkpoint_s
	c.track_length = frame.main_length
	c.wrap_share = WRAP_SHARE
	return c


## Yaw (rad; 0 faces -Z, + turns left) of a kart basis whose -Z column is the heading.
static func yaw_of(basis: Basis) -> float:
	var h: Vector3 = -basis.z
	return atan2(-h.x, -h.z)


## An upright basis facing [param yaw] (inverse of [method yaw_of] on level ground).
static func basis_of_yaw(yaw: float) -> Basis:
	var back := Vector3(sin(yaw), 0.0, cos(yaw))
	return Basis(Vector3.UP.cross(back), Vector3.UP, back)


## Grounded yaw rate (rad/s) of a full steer at [param speed]: DriveState's steering law (GDD 4.3, native drive_state.cpp).
static func full_steer_yaw_rate(stats: VehicleStats, speed: float) -> float:
	var low_speed: float = clampf(absf(speed) / stats.full_steer_speed, 0.0, 1.0)
	var damp: float = 1.0 - stats.high_speed_steer_damp * clampf(speed / stats.max_speed, 0.0, 1.0)
	return stats.turn_rate * low_speed * damp


## Vehicle resource of a --vehicle name, or "" when unknown.
static func vehicle_path(vehicle: String) -> String:
	match vehicle:
		"cart":
			return KartDataLoader.CART_PATH
		"bike":
			return KartDataLoader.BIKE_PATH
	return ""


## Race time of tick [param tick]: 0 through the countdown, then one tick per tick from the first racing tick (the frozen
## clock: the first racing row reads one tick).
static func race_time_of(tick: int, countdown_ticks: int, dt: float) -> float:
	return 0.0 if tick < countdown_ticks else float(tick - countdown_ticks + 1) * dt


## One trace row (tools/capture_traces.gd TRACE_HEADER columns, same number text) from a row dictionary.
static func row_text(r: Dictionary) -> String:
	var times := PackedStringArray()
	for t: float in r["lap_times"]:
		times.append(String.num_scientific(t))
	var pos: Vector3 = r["pos"]
	return ",".join(PackedStringArray([
		str(r["tick"]), "0", String.num_scientific(r["race_time"]),
		String.num_scientific(pos.x), String.num_scientific(pos.z), String.num_scientific(pos.y),
		String.num_scientific(r["speed"]), String.num_scientific(r["yaw"]), String.num_scientific(r["track_s"]),
		"1" if r["drifting"] else "0", str(r["drift_dir"]), str(r["drift_tier"]),
		String.num_scientific(r["boost"]), str(r["lap"]), ";".join(times),
	]))


## Counters of the guard events of one tick's body event bits (ADR-0003 Risks: depenetrated, its guard and mover causes).
static func count_guard_events(diag: Dictionary, events: int) -> void:
	if (events & KartBody.EV_DEPENETRATED) != 0:
		diag["depenetrated_ticks"] = int(diag.get("depenetrated_ticks", 0)) + 1
	if (events & KartBody.EV_DEPEN_GUARD) != 0:
		diag["depen_guard_ticks"] = int(diag.get("depen_guard_ticks", 0)) + 1
	if (events & KartBody.EV_DEPEN_MOVER) != 0:
		diag["depen_mover_ticks"] = int(diag.get("depen_mover_ticks", 0)) + 1


## Golden start level from the golden log's "[debug] finished" line ("start_boost N"), 0 when absent.
static func parse_start_level(log_text: String) -> int:
	for line in log_text.split("\n"):
		var at: int = line.find(START_LEVEL_TAG)
		if line.begins_with("[debug] finished") and at >= 0:
			return int(line.substr(at + START_LEVEL_TAG.length()).get_slice(" ", 0))
	return 0


## Times (s) of the golden log lines containing [param tag] (their " t=" field), in log order.
static func parse_log_times(log_text: String, tag: String) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for line in log_text.split("\n"):
		var at: int = line.find(LOG_TIME_TAG)
		if line.find(tag) >= 0 and at >= 0:
			out.append(float(line.substr(at + LOG_TIME_TAG.length()).get_slice(" ", 0)))
	return out


## Distance along the golden path of every golden row (tools/parity/trace_pilot.gd _build_path: x, height, z points, the
## held countdown points merged).
static func golden_row_distances(rows: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var total: float = 0.0
	var last := Vector3.INF
	for r: Dictionary in rows:
		var p := Vector3(float(r["x"]), float(r["height"]), float(r["z"]))
		if last == Vector3.INF or p.distance_to(last) > Pilot.SAME_POINT_EPS:
			if last != Vector3.INF:
				total += p.distance_to(last)
			last = p
		out.append(total)
	return out


## Golden path distance of each golden spin: the row of the tick the hit landed in (the first row at the logged time).
static func golden_spin_distances(rows: Array, row_d: PackedFloat64Array, times: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for t in times:
		for i in rows.size():
			if float(rows[i]["race_time"]) >= t - LOG_T_MATCH:
				out.append(row_d[i])
				break
	return out


## Golden on-pad stretches: a boost onset that is not the start (first racing row), a drift release or a trick, and the rows
## after it whose boost stays refreshed at the onset value. x = from, y = to (golden path distance), z = pad seconds.
static func golden_pads(rows: Array, row_d: PackedFloat64Array, tricks: PackedFloat64Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var first_racing: int = -1
	var i: int = 1
	while i < rows.size():
		var r: Dictionary = rows[i]
		var prev: Dictionary = rows[i - 1]
		var t: float = float(r["race_time"])
		if t > 0.0 and first_racing < 0:
			first_racing = i
		var b: float = float(r["boost"])
		var release: bool = float(prev["drifting"]) > 0.5 and float(r["drifting"]) < 0.5
		var trick: bool = false
		for tt in tricks:
			trick = trick or absf(t - tt) <= TRICK_MATCH_S
		if t > 0.0 and i != first_racing and b > float(prev["boost"]) + BOOST_EPS and not release and not trick:
			var j: int = i
			while j + 1 < rows.size() and absf(float(rows[j + 1]["boost"]) - b) < BOOST_EPS:
				j += 1
			out.append(Vector3(row_d[i], row_d[j], b))
			i = j
		i += 1
	return out


## hit_profile of every "spin" mover of a frozen track resource's text, by mover id (-1 when its block has no hit_profile
## line). Read as text: no script of the resource is loaded.
static func spin_mover_profiles(tres_text: String) -> Dictionary:
	var out: Dictionary = {}
	for block in tres_text.split("\n["):
		var id: String = ""
		var spin: bool = false
		var profile: int = -1
		for line in block.split("\n"):
			var l: String = line.strip_edges()
			if l.begins_with("id = &\""):
				id = l.trim_prefix("id = &\"").trim_suffix("\"")
			elif l == "hit_effect = &\"spin\"":
				spin = true
			elif l.begins_with("hit_profile = "):
				profile = int(l.trim_prefix("hit_profile = "))
		if spin and not id.is_empty():
			out[id] = profile
	return out


## Main-loop distance (frozen frame) of each golden spin: the golden row of the tick the hit landed in, projected.
static func golden_spin_track_s(frame: FrozenFrame, rows: Array, times: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for t in times:
		for r: Dictionary in rows:
			if float(r["race_time"]) >= t - LOG_T_MATCH:
				out.append(frame.track_s(Vector3(float(r["x"]), float(r["height"]), float(r["z"]))))
				break
	return out


## Hit profile of the golden spin at main-loop distance [param s]: the profile of the spin mover (extractor JSON movers,
## their path_from..path_to span mapped onto the main loop) whose span is nearest to [param s] (0 inside it). -1 when no
## spin mover has a profile, or the nearest movers (within SPAN_TIE_M) disagree.
static func spin_profile_at(frame: FrozenFrame, s: float, movers: Array, profiles: Dictionary) -> int:
	var best: float = INF
	var found: Dictionary = {}
	for m: Dictionary in movers:
		if str(m.get("hit_effect", "")) != "spin" or int(profiles.get(str(m["id"]), -1)) < 0:
			continue
		var a: float = float(m["path_from"])
		var b: float = float(m["path_to"])
		for path: Dictionary in frame.paths:
			if int(path["index"]) == int(m["path"]):
				a = frame.to_main(path, a)
				b = frame.to_main(path, b)
		var d: float = 0.0 if s >= minf(a, b) and s <= maxf(a, b) else minf(absf(s - a), absf(s - b))
		if d < best - SPAN_TIE_M:
			best = d
			found = {}
		if d <= best + SPAN_TIE_M:
			found[int(profiles[str(m["id"])])] = true
	return int(found.keys()[0]) if found.size() == 1 else -1


## The injector of one golden trace (rows from Pilot.parse_trace_csv, the golden log text).
static func event_injector(rows: Array, log_text: String) -> EventInjector:
	var inj := EventInjector.new()
	var row_d: PackedFloat64Array = golden_row_distances(rows)
	inj.start_level = parse_start_level(log_text)
	inj.spin_d = golden_spin_distances(rows, row_d, parse_log_times(log_text, SPIN_TAG))
	inj.pads = golden_pads(rows, row_d, parse_log_times(log_text, TRICK_TAG))
	return inj


## SHA-1 (hex) of a file's bytes, or "" when it cannot be read.
static func file_sha1(path: String) -> String:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _initialize() -> void:
	var golden: String = ""
	var golden_log: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--golden="):
			golden = a.substr("--golden=".length())
		elif a.begins_with("--golden-log="):
			golden_log = a.substr("--golden-log=".length())
		elif a.begins_with("--trace-out="):
			_trace_out = a.substr("--trace-out=".length())
		elif a.begins_with("--meta-out="):
			_meta_out = a.substr("--meta-out=".length())
		elif a.begins_with("--config="):
			_config_path = a.substr("--config=".length())
		elif a.begins_with("--track="):
			_track = a.substr("--track=".length())
		elif a.begins_with("--vehicle="):
			_vehicle = a.substr("--vehicle=".length())
		elif a.begins_with("--laps="):
			_target_laps = int(a.substr("--laps=".length()))
	if golden == "" or golden_log == "" or _trace_out == "" or _meta_out == "" or _track == "" \
			or vehicle_path(_vehicle) == "" or _target_laps < 1:
		printerr("[parity] ERROR: give --golden, --golden-log, --trace-out, --meta-out, --track, --vehicle=cart|bike after --")
		quit(2)
		return
	var golden_text: String = FileAccess.get_file_as_string(golden)
	var problem: String = _start_pilot(golden_text, golden_log)
	if problem.is_empty():
		problem = _start_sim(golden_text)
	if not problem.is_empty():
		printerr("[parity] ERROR: %s" % problem)
		_dispose()
		quit(2)
		return
	_rows.append(Capture.TRACE_HEADER)
	var hook := TickHook.new()
	hook.on_tick = _on_tick
	root.add_child(hook)


# Reads the config and the golden files into a new pilot; "" or the problem.
func _start_pilot(golden_text: String, golden_log: String) -> String:
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(_config_path))
	if not config is Dictionary:
		return "cannot read the config %s" % _config_path
	_pilot = Pilot.new()
	_golden_log_text = FileAccess.get_file_as_string(golden_log)
	var err: String = _pilot.setup(Pilot.parse_trace_csv(golden_text),
			Pilot.parse_takeoff_times(_golden_log_text), config.get("pilot", {}))
	if err != "":
		return "golden: %s" % err
	print("[parity] pilot: %d drift cues, %d takeoffs, path %.1f m" % [
			_pilot.drift_cues.size(), _pilot.takeoff_d.size(), _pilot.path_length()])
	return ""


# Bakes the track, builds the RaceSim with one LOCAL slot, places the kart at the golden start pose and holds it.
func _start_sim(golden_text: String) -> String:
	if Engine.physics_ticks_per_second != DogworksCore.sim_hz():
		return "physics_ticks_per_second %d is not the native SIM_HZ %d" % [Engine.physics_ticks_per_second, DogworksCore.sim_hz()]
	var settings: String = CollisionBootCheck.assert_boot_settings()
	if not settings.is_empty():
		return "boot settings: %s" % settings
	_dt = 1.0 / float(DogworksCore.sim_hz())
	var doc: Dictionary = Bake.load_doc(TRACK_DIR.path_join(_track + ".json"))
	if doc.is_empty():
		return "no extractor JSON for %s in %s (run tools/legacy_track_export.gd)" % [_track, TRACK_DIR]
	_frame = frozen_frame(doc)
	_laps = lap_counter(_frame)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var baked: Variant = Bake.bake_doc(doc, surfaces, walls)
	if not baked.problem.is_empty():
		return "bake: %s" % baked.problem
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		return "load check: %s" % checked.problem
	_query = checked.query
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	_stats = KartDataLoader.load_vehicle(vehicle_path(_vehicle), config)
	if _stats == null or config == null:
		return "cannot load the vehicle %s or the kart physics config" % _vehicle
	_sim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": 1,
		"slot_roles": PackedInt32Array([RaceLayout.ROLE_LOCAL]), "seeds": PackedInt64Array([SEED]),
		"event_capacity": EVENT_CAPACITY, "slot_vehicles": [_stats.pack_native()], "config": config.pack_native(),
		"surfaces": surfaces.pack_native(), "walls": walls.pack_native(), "query": _query,
	})
	if _sim == null:
		return "RaceSim.create failed"
	_body = _sim.debug_body(SLOT)
	_drive = _sim.debug_drive(SLOT)
	var golden_rows: Array = Pilot.parse_trace_csv(golden_text)
	var first: Dictionary = golden_rows[0]
	var pos := Vector3(float(first["x"]), float(first["height"]), float(first["z"]))
	var basis: Basis = basis_of_yaw(float(first["yaw"]))
	_sim.place(SLOT, PackedFloat32Array([pos.x, pos.y, pos.z, basis.x.x, basis.x.y, basis.x.z,
			basis.y.x, basis.y.y, basis.y.z, basis.z.x, basis.z.y, basis.z.z]))
	_sim.hold(1 << SLOT)
	_countdown_ticks = roundi(_stats.start_countdown_time / _dt)
	_max_ticks = golden_rows.size() * MAX_TICKS_FACTOR
	_prev_s = _frame.track_s(pos)
	_state = {"x": pos.x, "z": pos.z, "height": pos.y, "yaw": float(first["yaw"]), "speed": 0.0, "drifting": false,
			"drift_dir": 0, "grounded": true, "drift_tier": 0, "drift_charge": 0.0}
	_diag = {"depenetrated_ticks": 0, "depen_guard_ticks": 0, "depen_mover_ticks": 0}
	_injector = event_injector(golden_rows, _golden_log_text)
	var track_res: String = TRACK_RES % [_track, _track]
	var profiles: Dictionary = spin_mover_profiles(FileAccess.get_file_as_string(track_res))
	for s in golden_spin_track_s(_frame, golden_rows, parse_log_times(_golden_log_text, SPIN_TAG)):
		var profile: int = spin_profile_at(_frame, s, doc.get("movers", []), profiles)
		if profile < 0:
			return "golden spin at s %.1f: no single spin mover hit profile in %s" % [s, track_res]
		_injector.spin_profile.append(profile)
	print("[parity] injection plan: start level %d, %d spins (hit profiles %s), %d pads" % [_injector.start_level,
			_injector.spin_d.size(), str(Array(_injector.spin_profile)), _injector.pads.size()])
	print("[parity] new kart: track %s vehicle %s countdown %d ticks dll %s" % [_track, _vehicle, _countdown_ticks,
			DogworksCore.build_target()])
	return ""


# One race tick: pilot command from the state before the tick, the eight RaceSim stages, then the trace row.
func _on_tick() -> void:
	if _written:
		return
	if _tick == _countdown_ticks:
		_sim.hold(0)
		_injector.start(_drive, _press_ttg >= 0.0)
	var time_to_go: float = maxf(float(_countdown_ticks - _tick) * _dt, 0.0)
	var speed: float = float(_state["speed"])
	_pilot.set_vehicle_model(Vector2(_stats.drift_yaw_base, _stats.drift_yaw_range), full_steer_yaw_rate(_stats, speed),
			_stats.drift_start_steer)
	_pilot.set_drift_charge_model(PackedFloat64Array(Array(_stats.drift_tier_times)), _stats.drift_charge_steer_bonus)
	var cmd: Dictionary = _pilot.command(_state, time_to_go)
	if time_to_go > 0.0 and float(cmd["throttle"]) > 0.0 and _press_ttg < 0.0:
		_press_ttg = time_to_go
	var row := PackedFloat32Array()
	row.resize(RaceLayout.DRIVER_STRIDE)
	row[RaceLayout.DRIVER_STEER] = float(cmd["steer"])
	row[RaceLayout.DRIVER_THROTTLE] = float(cmd["throttle"])
	row[RaceLayout.DRIVER_BRAKE] = float(cmd["brake"])
	row[RaceLayout.DRIVER_DRIFT] = 1.0 if bool(cmd["drift"]) else 0.0
	_sim.begin_tick(_tick)
	_sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	_sim.step_drive(row)
	_sim.step_bodies()
	_sim.set_remote(PackedFloat32Array(), 0)
	_sim.step_contact()
	_sim.step_progress_items_hazards()
	_sim.end_tick()
	_record()
	_tick += 1
	if _laps.lap_times.size() >= _target_laps or _tick >= _max_ticks:
		if _laps.lap_times.size() < _target_laps:
			print("[parity] WARNING: unfinished after %d ticks (%d of %d laps)" % [_tick, _laps.lap_times.size(), _target_laps])
		_finish()
		quit(0)


# Reads the published snapshot and the drive state into the pilot state and one trace row; prints the air lines.
func _record() -> void:
	var snap: PackedFloat32Array = _sim.snapshots()
	var b: int = SLOT * RaceLayout.SNAP_STRIDE
	var pos := Vector3(snap[b + RaceLayout.SNAP_POS], snap[b + RaceLayout.SNAP_POS + 1], snap[b + RaceLayout.SNAP_POS + 2])
	var c: int = b + RaceLayout.SNAP_BASIS
	var basis := Basis(Vector3(snap[c], snap[c + 1], snap[c + 2]), Vector3(snap[c + 3], snap[c + 4], snap[c + 5]),
			Vector3(snap[c + 6], snap[c + 7], snap[c + 8]))
	var yaw: float = yaw_of(basis)
	var speed: float = snap[b + RaceLayout.SNAP_SPEED]
	var events: int = int(snap[b + RaceLayout.SNAP_EVENTS])
	var race_time: float = race_time_of(_tick, _countdown_ticks, _dt)
	var s: float = _frame.track_s(pos)
	var racing: bool = _tick >= _countdown_ticks
	var grounded: bool = snap[b + RaceLayout.SNAP_GROUNDED] > 0.5
	if racing:
		_injector.after_tick(_drive, _pilot.project(pos), grounded)
		_laps.step(_prev_s, s, race_time)
		count_guard_events(_diag, _body.get_events())
		_log_contacts(events, int(snap[b + RaceLayout.SNAP_SURFACE]), race_time, s, pos, speed)
		if (events & KartBody.EV_TOOK_OFF) != 0:
			print("[air] TAKEOFF t=%.2f s=%.1f h=%.2f speed=%.1f" % [race_time, s, pos.y, speed])
		if (events & KartBody.EV_LANDED) != 0:
			print("[air] LAND t=%.2f s=%.1f airtime=%.2f impact=%.2f h=%.2f speed=%.1f" % [race_time, s,
					_body.get_land_airtime(), _body.get_land_impact(), pos.y, speed])
	_prev_s = s
	_state = {"x": pos.x, "z": pos.z, "height": pos.y, "yaw": yaw, "speed": speed, "drifting": _drive.is_drifting(),
			"drift_dir": _drive.get_drift_dir(), "grounded": grounded,
			"drift_tier": _drive.get_drift_tier(), "drift_charge": _drive.get_drift_time()}
	_rows.append(row_text({"tick": _tick, "race_time": race_time, "pos": pos, "speed": speed, "yaw": yaw, "track_s": s,
			"drifting": _drive.is_drifting(), "drift_dir": _drive.get_drift_dir(), "drift_tier": _drive.get_drift_tier(),
			"boost": _drive.get_boost_time(), "lap": _laps.lap, "lap_times": _laps.lap_times}))


# Diagnostic lines (story 026 revise, sector 7 diagnosis): every wall touch or impact tick and every surface change.
func _log_contacts(events: int, surface: int, race_time: float, s: float, pos: Vector3, speed: float) -> void:
	if (events & KartBody.EV_WALL_IMPACT) != 0:
		_diag["wall_impact_ticks"] = int(_diag.get("wall_impact_ticks", 0)) + 1
		print("[wall] IMPACT t=%.2f s=%.1f x=%.2f z=%.2f speed=%.2f" % [race_time, s, pos.x, pos.z, speed])
	elif (events & KartBody.EV_WALL_TOUCH) != 0:
		_diag["wall_touch_ticks"] = int(_diag.get("wall_touch_ticks", 0)) + 1
		print("[wall] TOUCH t=%.2f s=%.1f x=%.2f z=%.2f speed=%.2f" % [race_time, s, pos.x, pos.z, speed])
	if surface != _last_surface:
		print("[surface] t=%.2f s=%.1f id=%d" % [race_time, s, surface])
		_last_surface = surface


# Writes the trace and the meta JSON (contract item 6, plus the guard diagnostics).
func _finish() -> void:
	if _written:
		return
	_written = true
	if _rows.size() <= 1:
		printerr("[parity] ERROR: no row recorded; nothing written to %s" % _trace_out)
		_dispose()
		return
	_diag["depenetrated_count"] = _body.get_depenetrated_count()
	_diag["depen_guard_count"] = _body.get_depen_guard_count()
	_diag["unusable_face_count"] = _body.get_unusable_face_count()
	_diag["unfinished"] = _laps.lap_times.size() < _target_laps
	_meta = {
		"track_length": _frame.main_length, "checkpoint_s": Array(_frame.checkpoint_s),
		"pilot": _pilot.compensation(), "config_warnings": Array(_pilot.config_warnings),
		"sha1": {"trace_pilot.gd": file_sha1(PILOT_SCRIPT), "parity_config.json": file_sha1(_config_path),
				"new_kart_adapter.gd": file_sha1(ADAPTER_SCRIPT)},
		"adapter": "new_kart", "track": _track, "vehicle": _vehicle, "dll": DogworksCore.build_target(),
		"diagnostics": _diag,
		"injected": _injected_meta(),
	}
	_store(_trace_out, "\n".join(_rows) + "\n")
	_store(_meta_out, JSON.stringify(_meta, "  ", true) + "\n")
	print("[parity] wrote %d ticks -> %s; depenetrated ticks %d (guard %d, mover %d), unusable faces %d" % [_tick,
			_trace_out, _diag["depenetrated_ticks"], _diag["depen_guard_ticks"], _diag["depen_mover_ticks"],
			_diag["unusable_face_count"]])
	_dispose()


# The injection counters and the countdown press (meta.json "injected").
func _injected_meta() -> Dictionary:
	var out: Dictionary = _injector.counters()
	out["start_press_time_to_go"] = _press_ttg
	return out


# Frees the native objects this run made.
func _dispose() -> void:
	_body = null
	_drive = null
	if _sim != null:
		_sim.dispose()
		_sim = null
	if _query != null:
		_query.dispose()
		_query = null


func _finalize() -> void:
	_dispose()


# Writes [param text] to [param path] (directories made as needed).
func _store(path: String, text: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		printerr("[parity] ERROR: cannot write %s" % abs_path)
		return
	f.store_string(text)
	f.close()
