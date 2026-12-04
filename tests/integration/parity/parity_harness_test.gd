extends GdUnitTestSuite
## Parity harness: trace pilot, noise floor, tolerances, repeatability (core-rebuild story 025;
## Driving & Drift AC-P1/AC-P2; ADR-0003 Validation Criteria). The pilot is tested in process on
## synthetic golden paths; the report is run as tools/parity/parity_report.py on fixtures built
## from the golden traces; the noise-floor and repeat ACs read the retained evidence runs.

const Pilot := preload("res://tools/parity/trace_pilot.gd")
const GOLDEN_DIR: String = "res://production/qa/evidence/core-rebuild-story-001/golden"
## The retained frozen-kart runs this suite checks (the first attempt, one level up, did not meet AC-P2).
const EVIDENCE_DIR: String = "res://production/qa/evidence/core-rebuild-story-025/final"
const REPORT_PY: String = "res://tools/parity/parity_report.py"
const CONFIG_PATH: String = "res://tools/parity/parity_config.json"
## The four solo traces of AC-P2 (Cart and Bike, Castle Circuit and Dungeon Depths).
const SOLO: PackedStringArray = ["solo_castle_circuit_bike", "solo_castle_circuit_cart",
		"solo_dungeon_depths_bike", "solo_dungeon_depths_cart"]
## Gated metrics of AC-P1 (parity_report.py METRICS).
const METRICS: PackedStringArray = ["lap_time", "sector_splits", "top_speed", "drift_boosts",
		"takeoffs", "landings", "laps", "stuck_intervals"]
## Synthetic path: rows one metre apart along -Z; the golden drift is on rows DRIFT_ON..DRIFT_OFF-1.
const PATH_ROWS: int = 60
const DRIFT_ON: int = 20
const DRIFT_OFF: int = 30
## Fixture traces the report tests vary (two, so a per-trace aggregation error shows).
const FIXTURE_TRACES: PackedStringArray = ["solo_castle_circuit_cart", "solo_dungeon_depths_cart"]
const FIXTURE_ROOT: String = "user://parity_harness_test"


# Synthetic golden rows: straight along -Z (yaw 0), a drift_dir -1 drift on [DRIFT_ON, DRIFT_OFF).
# [param time_scale] and [param s_offset] change race_time and track_s only.
func _rows(time_scale: float, s_offset: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in PATH_ROWS:
		var on: bool = i >= DRIFT_ON and i < DRIFT_OFF
		out.append({"kart": 0.0, "x": 0.0, "z": -float(i), "height": 0.0, "yaw": 0.0,
				"drifting": 1.0 if on else 0.0, "drift_dir": -1.0 if on else 0.0,
				"race_time": float(i) * time_scale, "track_s": s_offset - float(i) * 7.0})
	return out


func _pilot(rows: Array[Dictionary], takeoffs: PackedFloat64Array) -> RefCounted:
	var p: RefCounted = Pilot.new()
	assert_str(p.setup(rows, takeoffs, {})).is_empty()
	p.set("drift_map", Vector2(1.25, 0.85))
	return p


func _state(z: float, x: float = 0.0, drifting: bool = false) -> Dictionary:
	return {"x": x, "z": z, "height": 0.0, "yaw": 0.0, "speed": 20.0,
			"drifting": drifting, "drift_dir": -1 if drifting else 0}


# ---------------------------------------------------------------- AC Pilot

func test_pilot_drift_cue_follows_golden_path_distance_not_call_order() -> void:
	# Arrange: the cue is keyed to the state before golden row DRIFT_ON (row DRIFT_ON-1, 19 m).
	var p: RefCounted = _pilot(_rows(0.1, 500.0), PackedFloat64Array())
	# Act: the first call is already inside the cue (a tick- or time-keyed replay is still off).
	var inside: Dictionary = p.command(_state(-25.0), 0.0)
	var before: Dictionary = p.command(_state(-18.5), 0.0)
	var at_on: Dictionary = p.command(_state(-19.5), 0.0)
	var after: Dictionary = p.command(_state(-29.5), 0.0)
	# Assert
	assert_bool(inside["drift"]).is_true()
	assert_float(inside["steer"]).is_equal(-1.0)
	assert_bool(before["drift"]).is_false()
	assert_bool(at_on["drift"]).is_true()
	assert_bool(after["drift"]).is_false()


func test_pilot_cues_ignore_race_time_and_track_s() -> void:
	# Arrange: same path, different race_time scale and track_s.
	var a: RefCounted = _pilot(_rows(0.1, 500.0), PackedFloat64Array())
	var b: RefCounted = _pilot(_rows(3.7, -40.0), PackedFloat64Array())
	# Act / Assert
	assert_array(a.get("drift_cues")).is_equal(b.get("drift_cues"))
	assert_array(a.get("drift_cues")).is_equal([Vector3(19.0, 29.0, -1.0)])


func test_pilot_steers_back_toward_golden_path() -> void:
	# Arrange
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	# Act: kart 2 m to the right (+X), then 2 m to the left, heading along the path (-Z).
	var right: Dictionary = p.command(_state(-5.0, 2.0), 0.0)
	var left: Dictionary = p.command(_state(-5.0, -2.0), 0.0)
	var on_line: Dictionary = p.command(_state(-5.0, 0.0), 0.0)
	# Assert: + steer = left.
	assert_float(right["steer"]).is_greater(0.0)
	assert_float(left["steer"]).is_less(0.0)
	assert_float(on_line["steer"]).is_equal_approx(0.0, 0.000001)


func test_pilot_hop_pressed_by_distance_before_golden_takeoff() -> void:
	# Arrange: golden takeoff on row 46 (race_time 4.6): the state before it is 45 m along.
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array([4.6]))
	var lead: float = float(p.get("hop_lead_m"))
	var release: float = float(p.get("hop_release_m"))
	# Act
	var in_hop: Dictionary = p.command(_state(-(45.0 - lead * 0.5)), 0.0)
	var in_release: Dictionary = p.command(_state(-(45.0 - lead - release * 0.5)), 0.0)
	# Assert
	assert_array(p.get("takeoff_d")).is_equal(PackedFloat64Array([45.0]))
	assert_bool(in_hop["drift"]).is_true()
	assert_bool(in_release["drift"]).is_false()


func test_pilot_countdown_press_waits_for_start_window() -> void:
	# Arrange
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	var window: float = float(p.get("start_press_time_to_go"))
	# Act / Assert
	assert_float(p.command(_state(0.0), window * 2.0)["throttle"]).is_equal(0.0)
	assert_float(p.command(_state(0.0), window)["throttle"]).is_equal(1.0)
	assert_float(p.command(_state(-3.0), 0.0)["throttle"]).is_equal(1.0)


func test_pilot_reads_golden_takeoffs_from_log() -> void:
	# Arrange
	var text: String = FileAccess.get_file_as_string(GOLDEN_DIR + "/solo_castle_circuit_cart.log")
	# Act / Assert
	assert_array(Pilot.parse_takeoff_times(text)).is_equal(PackedFloat64Array([35.38]))


# ---------------------------------------------------------------- report fixtures

func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(_abs(path).get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


# Builds FIXTURE_ROOT/<case>/{golden,run}: golden = the story-001 files, run = the same with
# [param edit] applied to the first fixture trace's (csv lines, log text). Returns the case dir.
func _fixture(case_name: String, edit: Callable) -> String:
	var dir: String = "%s/%s" % [FIXTURE_ROOT, case_name]
	var meta: String = FileAccess.get_file_as_string(EVIDENCE_DIR + "/run1/solo_castle_circuit_cart.meta.json")
	for i in FIXTURE_TRACES.size():
		var n: String = FIXTURE_TRACES[i]
		var csv: String = FileAccess.get_file_as_string("%s/%s.csv" % [GOLDEN_DIR, n])
		var log_text: String = FileAccess.get_file_as_string("%s/%s.log" % [GOLDEN_DIR, n])
		_write("%s/golden/%s.csv" % [dir, n], csv)
		_write("%s/golden/%s.log" % [dir, n], log_text)
		var lines: PackedStringArray = csv.split("\n")
		if i == 0:
			var out: Array = edit.call(lines, log_text)
			lines = out[0]
			log_text = out[1]
		_write("%s/run/%s.csv" % [dir, n], "\n".join(lines))
		_write("%s/run/%s.log" % [dir, n], log_text)
		_write("%s/run/%s.meta.json" % [dir, n], meta)
	return dir


# Runs the report on a fixture; returns [exit code, stdout].
func _report(dir: String) -> Array:
	var out: Array = []
	var code: int = OS.execute("python", ["-I", _abs(REPORT_PY), _abs(dir + "/golden"), _abs(dir + "/run"),
			"--config", _abs(CONFIG_PATH)], out, true)
	return [code, "".join(out)]


func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		_remove_tree(path + "/" + sub)
	for f in d.get_files():
		DirAccess.remove_absolute(_abs(path + "/" + f))
	DirAccess.remove_absolute(_abs(path))


func after_test() -> void:
	_remove_tree(FIXTURE_ROOT)


# Column index of [param name] in a trace header line.
func _col(lines: PackedStringArray, name: String) -> int:
	return Array(lines[0].split(",")).find(name)


func _set_field(lines: PackedStringArray, row: int, col: int, value: String) -> void:
	var f: PackedStringArray = lines[row].split(",")
	f[col] = value
	lines[row] = ",".join(f)


# ---------------------------------------------------------------- AC Noise floor / Tolerances

func test_report_identical_run_has_zero_floor_and_passes() -> void:
	# Arrange
	var dir: String = _fixture("identical", func(l: PackedStringArray, t: String) -> Array: return [l, t])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(0)
	assert_str(r[1]).contains("PASS").not_contains("BELOW-FLOOR")


func test_report_flags_lap_time_over_two_percent() -> void:
	# Arrange: every lap time of the run is 5% longer.
	var dir: String = _fixture("lap", func(l: PackedStringArray, t: String) -> Array:
		var c: int = _col(l, "lap_times")
		for i in range(1, l.size()):
			var f: PackedStringArray = l[i].split(",")
			if f.size() > c and f[c] != "":
				_set_field(l, i, c, String.num_scientific(f[c].to_float() * 1.05))
		return [l, t])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR lap_time")


func test_report_flags_top_speed_over_one_percent() -> void:
	# Arrange: one racing tick 5% faster than the golden top speed (a finite, row-level change).
	var dir: String = _fixture("speed", func(l: PackedStringArray, t: String) -> Array:
		_set_field(l, 600, _col(l, "speed"), "40")
		return [l, t])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR top_speed").not_contains("BELOW-FLOOR lap_time")


func test_report_flags_drift_boost_tier_change() -> void:
	# Arrange: the first paid tier-1 release is paid as tier 3 (tier 1 -1, tier 3 +1).
	var dir: String = _fixture("drift", func(l: PackedStringArray, t: String) -> Array:
		var dc: int = _col(l, "drifting")
		var tc: int = _col(l, "drift_tier")
		for i in range(2, l.size()):
			var prev: PackedStringArray = l[i - 1].split(",")
			var cur: PackedStringArray = l[i].split(",")
			if cur.size() > tc and prev[dc] == "1" and cur[dc] == "0" and prev[tc] == "1":
				_set_field(l, i - 1, tc, "3")
				break
		return [l, t])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR drift_boosts")


func test_report_flags_extra_takeoff_and_stuck_interval() -> void:
	# Arrange: one more takeoff in the log; 90 ticks at 1 m/s mid-race.
	var dir: String = _fixture("counts", func(l: PackedStringArray, t: String) -> Array:
		for i in range(1000, 1090):
			_set_field(l, i, _col(l, "speed"), "1")
		return [l, t + "[air] TAKEOFF t=99.00 s=1.0\n"])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR takeoffs").contains("BELOW-FLOOR stuck_intervals") \
			.not_contains("BELOW-FLOOR landings")


func _evidence_report(run: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("%s/%s/report.json" % [EVIDENCE_DIR, run]))
	assert_bool(parsed is Dictionary).is_true()
	return parsed if parsed is Dictionary else {}


func test_noise_floor_report_covers_every_metric_of_four_solo_traces() -> void:
	# Arrange / Act
	var rep: Dictionary = _evidence_report("run1")
	# Assert
	assert_array(rep["traces"].keys()).contains_exactly_in_any_order(Array(SOLO))
	for n in SOLO:
		for m in METRICS:
			assert_bool(rep["traces"][n]["error"].has(m)).override_failure_message("%s %s" % [n, m]).is_true()
	assert_array(rep["floor"].keys()).contains_exactly_in_any_order(Array(METRICS))


func test_noise_floor_golden_metrics_match_frozen_debug_counters() -> void:
	# Arrange: the frozen game's own "[debug] finished: laps [..] boosts [t1, t2, t3] .. max_speed X" line.
	var rep: Dictionary = _evidence_report("run1")
	for n in SOLO:
		var line: String = ""
		for l in FileAccess.get_file_as_string("%s/%s.log" % [GOLDEN_DIR, n]).split("\n"):
			if l.begins_with("[debug] finished:"):
				line = l
		var boosts: PackedStringArray = line.get_slice("boosts [", 1).get_slice("]", 0).split(", ")
		var g: Dictionary = rep["traces"][n]["golden"]
		# Act: per-tier totals over laps.
		var totals: Array = [0, 0, 0]
		for lap in g["drift_boosts"]:
			for t in 3:
				totals[t] += int(g["drift_boosts"][lap][t])
		# Assert
		assert_array(totals).override_failure_message(n).is_equal([int(boosts[0]), int(boosts[1]), int(boosts[2])])
		assert_float(float(g["lap_time"][0])).is_equal_approx(line.get_slice("laps [", 1).get_slice("]", 0).to_float(), 0.000001)
		assert_float(float(g["top_speed"])).is_equal_approx(line.get_slice("max_speed ", 1).to_float(), 0.005)


func test_every_ac_p2_tolerance_sits_above_measured_floor() -> void:
	# Arrange
	var rep: Dictionary = _evidence_report("run1")
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	# Act / Assert: the report used the AC-P2 tolerances of the config, and each is above its floor.
	for m in METRICS:
		var f: Dictionary = rep["floor"][m]
		assert_float(float(f["tolerance"])).is_equal(float(config["tolerances"][m]["max"]))
		assert_bool(f["above_floor"]).override_failure_message("%s floor %s" % [m, f["self_error"]]).is_true()
	assert_bool(rep["all_above_floor"]).is_true()


# ---------------------------------------------------------------- AC Repeatable

func test_two_frozen_runs_give_identical_reports_and_traces() -> void:
	# Arrange / Act
	var a: String = FileAccess.get_file_as_string(EVIDENCE_DIR + "/run1/report.json")
	var b: String = FileAccess.get_file_as_string(EVIDENCE_DIR + "/run2/report.json")
	# Assert
	assert_str(a).is_not_empty()
	assert_str(a).is_equal(b)
	for n in SOLO:
		assert_str(FileAccess.get_file_as_string("%s/run1/%s.csv" % [EVIDENCE_DIR, n])) \
				.is_equal(FileAccess.get_file_as_string("%s/run2/%s.csv" % [EVIDENCE_DIR, n]))


func test_pilot_same_states_give_identical_commands() -> void:
	# Arrange
	var a: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array([4.6]))
	var b: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array([4.6]))
	var ca: Array = []
	var cb: Array = []
	# Act
	for i in 55:
		var s: Dictionary = _state(-float(i) - 0.3, sin(float(i)) * 0.5, i > 21 and i < 29)
		ca.append(a.command(s, 0.0))
		cb.append(b.command(s, 0.0))
	# Assert
	assert_array(ca).is_equal(cb)
