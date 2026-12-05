extends SceneTree
## New-kart adapter of the parity harness (core-rebuild story 026; ADR-0003 Validation Criteria; Driving & Drift AC-P2;
## Kart Physics AC-P1). REGRESSION HARNESS (test-only), never game code: it follows the adapter contract of tools/parity/README.md ("Adapter
## contract for story 026") so the same tools/parity/trace_pilot.gd that drove the frozen kart drives the rebuilt one.
##
## The rebuilt kart is the native RaceSim (one LOCAL slot: KartBody + DriveState, ADR-0003 / ADR-0007) over the story 008
## generator-baked mesh of the track (tools/legacy_test_bake.gd from the extractor JSON in build/legacy_tracks/). The kart is
## placed at the golden trace's first pose, held for the countdown (VehicleStats.start_countdown_time), then released; every
## tick the pilot is asked for the intent from the kart's state before the tick, and the eight RaceSim stages run in order.
## Only what RaceSim itself runs is measured: its start logic, progress, item and hazard hooks are still stubs (stories
## 016-020 start logic, 031-032 and 051-053), so no start boost, pad boost, item or hazard reaches this kart. The report says so.
##
## The run's track_s is the frozen course frame: the kart's position projected on the extractor's sampled centre lines
## ([FrozenFrame]). Laps are counted on that frame by [FrozenLapCounter] (all interior checkpoints in order, then the line).
## Neither reads src/legacy/: the extractor JSON is neutral data (story 008).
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
				"closed": bool(p["closed"]), "main": int(p["index"]) < 0, "length": float(p["length"]),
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
	var err: String = _pilot.setup(Pilot.parse_trace_csv(golden_text),
			Pilot.parse_takeoff_times(FileAccess.get_file_as_string(golden_log)), config.get("pilot", {}))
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
	print("[parity] new kart: track %s vehicle %s countdown %d ticks dll %s" % [_track, _vehicle, _countdown_ticks,
			DogworksCore.build_target()])
	return ""


# One race tick: pilot command from the state before the tick, the eight RaceSim stages, then the trace row.
func _on_tick() -> void:
	if _written:
		return
	if _tick == _countdown_ticks:
		_sim.hold(0)
	var time_to_go: float = maxf(float(_countdown_ticks - _tick) * _dt, 0.0)
	var speed: float = float(_state["speed"])
	_pilot.set_vehicle_model(Vector2(_stats.drift_yaw_base, _stats.drift_yaw_range), full_steer_yaw_rate(_stats, speed),
			_stats.drift_start_steer)
	_pilot.set_drift_charge_model(PackedFloat64Array(Array(_stats.drift_tier_times)), _stats.drift_charge_steer_bonus)
	var cmd: Dictionary = _pilot.command(_state, time_to_go)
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
	if racing:
		_laps.step(_prev_s, s, race_time)
		count_guard_events(_diag, _body.get_events())
		if (events & KartBody.EV_TOOK_OFF) != 0:
			print("[air] TAKEOFF t=%.2f s=%.1f h=%.2f speed=%.1f" % [race_time, s, pos.y, speed])
		if (events & KartBody.EV_LANDED) != 0:
			print("[air] LAND t=%.2f s=%.1f airtime=%.2f impact=%.2f h=%.2f speed=%.1f" % [race_time, s,
					_body.get_land_airtime(), _body.get_land_impact(), pos.y, speed])
	_prev_s = s
	_state = {"x": pos.x, "z": pos.z, "height": pos.y, "yaw": yaw, "speed": speed, "drifting": _drive.is_drifting(),
			"drift_dir": _drive.get_drift_dir(), "grounded": snap[b + RaceLayout.SNAP_GROUNDED] > 0.5,
			"drift_tier": _drive.get_drift_tier(), "drift_charge": _drive.get_drift_time()}
	_rows.append(row_text({"tick": _tick, "race_time": race_time, "pos": pos, "speed": speed, "yaw": yaw, "track_s": s,
			"drifting": _drive.is_drifting(), "drift_dir": _drive.get_drift_dir(), "drift_tier": _drive.get_drift_tier(),
			"boost": _drive.get_boost_time(), "lap": _laps.lap, "lap_times": _laps.lap_times}))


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
	}
	_store(_trace_out, "\n".join(_rows) + "\n")
	_store(_meta_out, JSON.stringify(_meta, "  ", true) + "\n")
	print("[parity] wrote %d ticks -> %s; depenetrated ticks %d (guard %d, mover %d), unusable faces %d" % [_tick,
			_trace_out, _diag["depenetrated_ticks"], _diag["depen_guard_ticks"], _diag["depen_mover_ticks"],
			_diag["unusable_face_count"]])
	_dispose()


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
