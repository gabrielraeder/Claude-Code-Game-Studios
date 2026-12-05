extends SceneTree
## Frozen-kart adapter of the parity harness (core-rebuild story 025; ADR-0003 Validation Criteria;
## Driving & Drift AC-P1). REGRESSION TOOL (ADR-0001: tools/ may run src/legacy/, src/ never may):
## it runs the frozen main scene unchanged, exactly like tools/capture_traces.gd, but swaps the
## local kart's driver for one that asks tools/parity/trace_pilot.gd for each tick's input, and
## records a trace in the golden format (same header, same number text) plus a meta JSON. The
## adapter contract (what any adapter, this one or story 026's, must do) is in tools/parity/README.md.
##
## Run (headless, one physics tick per frame):
##   godot --headless --fixed-fps 60 --path . -s res://tools/parity/frozen_kart_adapter.gd -- \
##       --golden=G.csv --golden-log=G.log --trace-out=OUT.csv --meta-out=OUT.meta.json \
##       [--config=res://tools/parity/parity_config.json] <game args as in tools/capture_all_traces.sh>
## Exit 2 on bad arguments; no file is written when no row was recorded.

const Pilot := preload("res://tools/parity/trace_pilot.gd")
const Capture := preload("res://tools/capture_traces.gd")
const DEFAULT_CONFIG: String = "res://tools/parity/parity_config.json"
const PILOT_SCRIPT: String = "res://tools/parity/trace_pilot.gd"

var _main: Node
var _pilot: RefCounted
var _driver: PilotDriver
var _trace_out: String = ""
var _meta_out: String = ""
var _config_path: String = DEFAULT_CONFIG
var _rows: PackedStringArray = PackedStringArray()
var _ticks: int = 0
var _meta: Dictionary = {}
var _written: bool = false


## Kart driver of the frozen game whose input comes from the trace pilot.
class PilotDriver extends KartDriver:
	## The trace pilot (tools/parity/trace_pilot.gd) this driver asks each tick.
	var pilot: RefCounted

	## Fills [param input] from the pilot's command for the frozen kart's current state.
	func drive(input: KartInput, sim: KartSim, _track: TrackModel, _dt: float) -> void:
		var st: VehicleStats = sim.stats
		# The frozen grounded yaw rate per unit steer (src/legacy/vehicle/kart_sim.gd tick, not drifting).
		var low_speed: float = clampf(absf(sim.speed) / st.full_steer_speed, 0.0, 1.0)
		var damp: float = 1.0 - st.high_speed_steer_damp * clampf(sim.speed / st.max_speed, 0.0, 1.0)
		pilot.set_vehicle_model(Vector2(st.drift_yaw_base, st.drift_yaw_range), st.turn_rate * low_speed * damp,
				st.drift_start_steer)
		pilot.set_drift_charge_model(PackedFloat64Array(Array(st.drift_tier_times)), st.drift_charge_steer_bonus)
		var cmd: Dictionary = pilot.command({
			"x": sim.position.x, "z": sim.position.y, "height": sim.height, "yaw": sim.yaw,
			"speed": sim.speed, "drifting": sim.drifting, "drift_dir": sim.drift_dir,
			"grounded": sim.grounded, "drift_tier": sim.drift_tier, "drift_charge": sim.drift_time,
		}, time_to_go)
		input.throttle = float(cmd["throttle"])
		input.brake = float(cmd["brake"])
		input.steer = float(cmd["steer"])
		input.drift = bool(cmd["drift"])


## Calls [member on_tick] every physics tick at this node's place in the physics order.
class TickHook extends Node:
	## Called once per physics tick.
	var on_tick: Callable

	func _physics_process(_delta: float) -> void:
		on_tick.call()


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
	if golden == "" or golden_log == "" or _trace_out == "" or _meta_out == "":
		printerr("[parity] ERROR: give --golden, --golden-log, --trace-out and --meta-out after --")
		quit(2)
		return
	if not _start_pilot(golden, golden_log):
		quit(2)
		return
	var packed: PackedScene = load(str(ProjectSettings.get_setting("application/run/main_scene", ""))) as PackedScene
	if packed == null:
		printerr("[parity] ERROR: cannot load the main scene")
		quit(2)
		return
	_main = packed.instantiate()
	_hook(-Capture.RECORDER_PRIORITY, _swap_driver)
	_hook(Capture.RECORDER_PRIORITY, _record)
	root.add_child(_main)
	current_scene = _main
	_rows.append(Capture.TRACE_HEADER)


# Reads the config and the golden files into a new pilot; false (after printing why) on failure.
func _start_pilot(golden: String, golden_log: String) -> bool:
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(_config_path))
	if not config is Dictionary:
		printerr("[parity] ERROR: cannot read the config %s" % _config_path)
		return false
	_pilot = Pilot.new()
	var err: String = _pilot.setup(Pilot.parse_trace_csv(FileAccess.get_file_as_string(golden)),
			Pilot.parse_takeoff_times(FileAccess.get_file_as_string(golden_log)), config.get("pilot", {}))
	if err != "":
		printerr("[parity] ERROR: golden %s: %s" % [golden, err])
		return false
	print("[parity] pilot: %d drift cues, %d takeoffs, path %.1f m from %s" % [
			_pilot.drift_cues.size(), _pilot.takeoff_d.size(), _pilot.path_length(), golden])
	_driver = PilotDriver.new()
	_driver.pilot = _pilot
	return true


# Adds a node calling [param fn] every physics tick at [param priority] (before or after the game).
func _hook(priority: int, fn: Callable) -> void:
	var hook := TickHook.new()
	hook.process_physics_priority = priority
	hook.process_mode = Node.PROCESS_MODE_ALWAYS
	hook.on_tick = fn
	root.add_child(hook)


# Before the game's nodes each tick: the local kart is driven by the pilot.
func _swap_driver() -> void:
	if _main == null or not is_instance_valid(_main):
		return
	var local: Object = _main.get("_local")
	if local != null and local.get("driver") != _driver:
		local.set("driver", _driver)


# After the game's nodes each tick: one trace row per owned kart (tools/capture_traces.gd rules).
func _record() -> void:
	if _written or _main == null or not is_instance_valid(_main):
		return
	var mode: int = int(_main.get("_mode"))
	if not (mode == Capture.MODE_NET_RACE or (mode == Capture.MODE_SOLO and not paused)):
		return
	if _meta.is_empty():
		var track: Object = _main.get("_track")
		var cps: Array = []
		for s: float in track.get("checkpoint_s"):
			cps.append(s)
		_meta = {"track_length": float(track.get("length")), "checkpoint_s": cps}
	var race_time: float = float(_main.get("race_time"))
	for r: Object in _main.get("_racers"):
		if r.get("owned") and not r.get("dropped") and r.get("laps") != null:
			_rows.append(_row(r, race_time))
	_ticks += 1


# One CSV row of kart [param r]: a copy of tools/capture_traces.gd _row (same columns, same text).
func _row(r: Object, race_time: float) -> String:
	var sim: Object = r.get("sim")
	var laps: Object = r.get("laps")
	var pos: Vector2 = sim.get("position")
	var times: PackedStringArray = PackedStringArray()
	for t: float in laps.get("lap_times"):
		times.append(String.num_scientific(t))
	return ",".join(PackedStringArray([
		str(_ticks), str(r.get("kart_id")), String.num_scientific(race_time),
		String.num_scientific(pos.x), String.num_scientific(pos.y),
		String.num_scientific(float(sim.get("height"))), String.num_scientific(float(sim.get("speed"))),
		String.num_scientific(float(sim.get("yaw"))), String.num_scientific(float(sim.get("track_s"))),
		"1" if sim.get("drifting") else "0", str(sim.get("drift_dir")), str(sim.get("drift_tier")),
		String.num_scientific(float(sim.get("boost_time"))), str(laps.get("lap")), ";".join(times),
	]))


func _finalize() -> void:
	if _written:
		return
	_written = true
	if _rows.size() <= 1:
		printerr("[parity] ERROR: no row recorded; nothing written to %s" % _trace_out)
		return
	_meta["pilot"] = _pilot.compensation()
	_meta["config_warnings"] = Array(_pilot.config_warnings)
	_meta["sha1"] = {"trace_pilot.gd": file_sha1(PILOT_SCRIPT), "parity_config.json": file_sha1(_config_path)}
	_store(_trace_out, "\n".join(_rows) + "\n")
	_store(_meta_out, JSON.stringify(_meta, "  ", true) + "\n")
	print("[parity] wrote %d ticks -> %s" % [_ticks, _trace_out])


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
