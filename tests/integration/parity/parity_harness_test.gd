extends GdUnitTestSuite
## Parity harness: trace pilot, noise floor, tolerances, repeatability (core-rebuild story 025;
## Driving & Drift AC-P1/AC-P2; ADR-0003 Validation Criteria). The pilot is tested in process on
## synthetic golden paths; the report is run as tools/parity/parity_report.py on fixtures built
## from the golden traces; the noise-floor and repeat ACs read the retained evidence runs.
## Stuck intervals (AC-P2 "after the start", E-30) are counted from GO: race_time > 0.

const Pilot := preload("res://tools/parity/trace_pilot.gd")
const Adapter := preload("res://tools/parity/frozen_kart_adapter.gd")
const GOLDEN_DIR: String = "res://production/qa/evidence/core-rebuild-story-001/golden"
## The retained frozen-kart runs this suite checks (earlier attempts stay one level up as history).
const EVIDENCE_DIR: String = "res://production/qa/evidence/core-rebuild-story-025/robust"
const REPORT_PY: String = "res://tools/parity/parity_report.py"
const CONFIG_PATH: String = "res://tools/parity/parity_config.json"
const PILOT_PATH: String = "res://tools/parity/trace_pilot.gd"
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
## Synthetic kart speed (m/s) and vehicle model (Cart drift yaw base/range, a test turn rate).
const SPEED: float = 20.0
const DRIFT_YAW: Vector2 = Vector2(1.25, 0.85)
const TURN_RATE: float = 0.5
## Synthetic drift start threshold and charge model (Bike: tier times, inward-steer bonus).
const START_STEER: float = 0.3
const TIER_TIMES: PackedFloat64Array = [0.7, 1.5, 2.4]
const CHARGE_BONUS: float = 0.9
## Owner decision 2026-12-04: a tolerance must sit at least twice above its floor.
const HEADROOM: float = 2.0
## Fixture traces the report tests vary (two, so a per-trace aggregation error shows).
const FIXTURE_TRACES: PackedStringArray = ["solo_castle_circuit_cart", "solo_dungeon_depths_cart"]
const FIXTURE_ROOT: String = "user://parity_harness_test"
## The stuck rule's limit in ticks (parity_config.json stuck.longer_than_ticks) and speed bound.
const STUCK_TICKS: int = 60
const STUCK_SPEED: String = "2"
## A mid-race row of the fixture trace used for speed edits.
const MID_ROW: int = 1000


# Synthetic golden rows: straight along -Z, a drift_dir -1 drift on [DRIFT_ON, DRIFT_OFF) released at
# tier [param tier] with boost [param boost]; [param yaw_per_m] turns the golden yaw (not the path).
func _rows(time_scale: float, s_offset: float, yaw_per_m: float = 0.0, tier: int = 1,
		boost: float = 0.7) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in PATH_ROWS:
		var on: bool = i >= DRIFT_ON and i < DRIFT_OFF
		out.append({"kart": 0.0, "x": 0.0, "z": -float(i), "height": 0.0, "yaw": float(i) * yaw_per_m,
				"drifting": 1.0 if on else 0.0, "drift_dir": -1.0 if on else 0.0,
				"drift_tier": float(tier) if on else 0.0, "boost": boost if i == DRIFT_OFF else 0.0,
				"race_time": float(i) * time_scale, "track_s": s_offset - float(i) * 7.0})
	return out


func _pilot(rows: Array[Dictionary], takeoffs: PackedFloat64Array, config: Dictionary = {}) -> RefCounted:
	var p: RefCounted = Pilot.new()
	assert_str(p.setup(rows, takeoffs, config)).is_empty()
	p.set_vehicle_model(DRIFT_YAW, 0.0)
	return p


func _state(z: float, x: float = 0.0, drifting: bool = false) -> Dictionary:
	return {"x": x, "z": z, "height": 0.0, "yaw": 0.0, "speed": SPEED,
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


func test_pilot_throttle_cue_applies_on_its_distance_range() -> void:
	# Arrange: throttle off and brake on from 10 m to 20 m of golden path.
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array(), {"throttle_cues": [[10.0, 20.0, 0.0, 1.0]]})
	# Act
	var inside: Dictionary = p.command(_state(-15.0), 0.0)
	var outside: Dictionary = p.command(_state(-25.0), 0.0)
	# Assert
	assert_float(inside["throttle"]).is_equal(0.0)
	assert_float(inside["brake"]).is_equal(1.0)
	assert_float(outside["throttle"]).is_equal(1.0)
	assert_float(outside["brake"]).is_equal(0.0)


func test_pilot_reads_golden_takeoffs_from_log() -> void:
	# Arrange
	var text: String = FileAccess.get_file_as_string(GOLDEN_DIR + "/solo_castle_circuit_cart.log")
	# Act / Assert
	assert_array(Pilot.parse_takeoff_times(text)).is_equal(PackedFloat64Array([35.38]))


func test_pilot_required_columns_pinned_and_missing_yaw_rejected() -> void:
	# Arrange
	var csv: String = FileAccess.get_file_as_string(GOLDEN_DIR + "/solo_castle_circuit_cart.csv")
	var no_yaw: String = csv.replace(",yaw,", ",heading,")
	# Act / Assert
	assert_array(Array(Pilot.NEEDED_COLUMNS)).is_equal(["kart", "x", "z", "height", "yaw", "drifting",
			"drift_dir", "drift_tier", "boost", "race_time"])
	assert_int(Pilot.parse_trace_csv(csv).size()).is_greater(0)
	assert_int(Pilot.parse_trace_csv(no_yaw).size()).is_equal(0)


func test_pilot_optional_state_keys_may_be_absent() -> void:
	# Arrange: a state without grounded and drift_tier (both optional in the adapter contract).
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	# Act
	var cmd: Dictionary = p.command(_state(-24.0, 0.0, true), 0.0)
	# Assert
	assert_bool(cmd["drift"]).is_true()
	assert_float(absf(float(cmd["steer"]))).is_less_equal(1.0)


func test_pilot_unknown_config_key_is_reported() -> void:
	# Arrange / Act
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array(), {"cross_gain": 2.0, "bogus_gain": 1.0})
	# Assert
	assert_array(Array(p.get("config_warnings"))).is_equal(["bogus_gain"])
	assert_float(float(p.get("cross_gain"))).is_equal(2.0)


func test_pilot_feed_forward_turns_left_for_increasing_golden_yaw() -> void:
	# Arrange: the golden yaw rises 0.01 rad per metre (a left turn) on a straight path.
	var p: RefCounted = _pilot(_rows(0.1, 0.0, 0.01), PackedFloat64Array())
	p.set_vehicle_model(DRIFT_YAW, TURN_RATE)
	var s: Dictionary = _state(-10.0)
	s["yaw"] = 0.1
	# Act: on the line, heading equal to the golden yaw: only the feed-forward steers.
	var cmd: Dictionary = p.command(s, 0.0)
	# Assert: 0.01 rad/m x 20 m/s = 0.2 rad/s, over 0.5 rad/s per unit steer.
	assert_float(float(cmd["steer"])).is_equal_approx(0.4, 0.0001)


func test_pilot_drift_maps_yaw_rate_onto_drift_range() -> void:
	# Arrange: golden yaw rises 0.07 rad/m: 1.4 rad/s at 20 m/s, drifting left (dir +1).
	var p: RefCounted = _pilot(_rows(0.1, 0.0, 0.07), PackedFloat64Array())
	var s: Dictionary = _state(-10.0)
	s["yaw"] = 0.7
	s["drifting"] = true
	s["drift_dir"] = 1
	# Act
	var cmd: Dictionary = p.command(s, 0.0)
	# Assert: (1.4 - 1.25) / 0.85.
	assert_float(float(cmd["steer"])).is_equal_approx(0.15 / 0.85, 0.0001)


func test_pilot_drift_land_mode_lands_on_golden_yaw_one_tick_ahead() -> void:
	# Arrange: golden yaw rises 0.07 rad/m; the kart drifts left 0.01 rad behind it, on the line.
	var p: RefCounted = _pilot(_rows(0.1, 0.0, 0.07), PackedFloat64Array(), {"drift_land_ticks": 1.0})
	var s: Dictionary = _state(-10.0)
	s["yaw"] = 0.69
	s["drifting"] = true
	s["drift_dir"] = 1
	# Act
	var cmd: Dictionary = p.command(s, 0.0)
	# Assert: lands on the golden yaw one tick ahead (0.7 + 0.07 x 20/60) from 0.69 in one tick: 2.0 rad/s,
	# mapped onto the drift range: (2.0 - 1.25) / 0.85.
	assert_float(float(cmd["steer"])).is_equal_approx(0.75 / 0.85, 0.0001)

func test_pilot_airborne_steers_on_heading_error_alone() -> void:
	# Arrange: turn map given, but the kart is in the air, 0.05 rad right of the golden yaw.
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	p.set_vehicle_model(DRIFT_YAW, TURN_RATE)
	var s: Dictionary = _state(-10.0)
	s["yaw"] = -0.05
	s["grounded"] = false
	# Act
	var cmd: Dictionary = p.command(s, 0.0)
	# Assert: steer_gain x 0.05.
	assert_float(float(cmd["steer"])).is_equal_approx(0.05 * float(p.get("steer_gain")), 0.0001)


func test_pilot_tier_guard_holds_until_golden_tier_reached() -> void:
	# Arrange: the golden drift paid tier 1; the kart is just past the release point.
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	var low: Dictionary = _state(-29.1, 0.0, true)
	low["drift_tier"] = 0
	var reached: Dictionary = low.duplicate()
	reached["drift_tier"] = 1
	# Act
	var held: Dictionary = p.command(low, 0.0)
	var released: Dictionary = p.command(reached, 0.0)
	# Assert
	assert_array(Array(p.get("drift_cue_tier"))).is_equal([1])
	assert_bool(held["drift"]).is_true()
	assert_bool(released["drift"]).is_false()
	assert_int(int(p.compensation()["guard_hold_ticks"])).is_equal(1)


func test_pilot_cue_tier_zero_when_golden_release_paid_nothing() -> void:
	# Arrange / Act: tier 1 at release but no boost on the release tick (a hit ended it).
	var p: RefCounted = _pilot(_rows(0.1, 0.0, 0.0, 1, 0.0), PackedFloat64Array())
	# Assert
	assert_array(Array(p.get("drift_cue_tier"))).is_equal([0])


func test_pilot_drift_start_steer_lands_on_golden_yaw() -> void:
	# Arrange: the kart at the drift cue (dir -1), heading on the golden yaw; once with a start
	# threshold, once with a golden right turn (0.2 rad/m, 4 rad/s) beyond the drift range, once without.
	var flat: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	flat.set_vehicle_model(DRIFT_YAW, 0.0, START_STEER)
	var turn: RefCounted = _pilot(_rows(0.1, 0.0, -0.2), PackedFloat64Array())
	turn.set_vehicle_model(DRIFT_YAW, 0.0, START_STEER)
	var unknown: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	var s: Dictionary = _state(-19.0)
	var st: Dictionary = s.duplicate()
	st["yaw"] = -19.0 * 0.2
	# Act
	var c_flat: Dictionary = flat.command(s, 0.0)
	var c_turn: Dictionary = turn.command(st, 0.0)
	var c_unknown: Dictionary = unknown.command(s, 0.0)
	# Assert: a straight golden yaw asks the least drift yaw (just above the threshold); a sharp one,
	# full steer; no threshold known, full steer.
	assert_bool(c_flat["drift"]).is_true()
	assert_float(float(c_flat["steer"])).is_equal_approx(-(START_STEER + float(Pilot.START_STEER_MARGIN)), 0.000001)
	assert_float(float(c_turn["steer"])).is_equal(-1.0)
	assert_float(float(c_unknown["steer"])).is_equal(-1.0)


func test_pilot_late_drift_start_aims_at_pre_drift_golden_yaw() -> void:
	# Arrange: the golden yaw jumps 0.5 rad right on the drift's first row; the cue fires 1.5 ticks
	# late, so the kart is 0.2 m past the cue start (19 m) and not yet drifting, on the pre-drift yaw.
	var rows: Array[Dictionary] = _rows(0.1, 0.0)
	for i in range(DRIFT_ON, PATH_ROWS):
		rows[i]["yaw"] = -0.5
	var p: RefCounted = _pilot(rows, PackedFloat64Array(), {"cue_offset_ticks": -1.5})
	p.set_vehicle_model(DRIFT_YAW, TURN_RATE)
	# Act
	var cmd: Dictionary = p.command(_state(-19.2), 0.0)
	# Assert: no drift yet, and no steer toward the golden drift's yaw jump.
	assert_bool(cmd["drift"]).is_false()
	assert_float(float(cmd["steer"])).is_equal_approx(0.0, 0.000001)


func test_pilot_tier_cap_releases_before_charging_past_paid_tier() -> void:
	# Arrange: the golden drift paid tier 1; the kart drifts at tier 1 inside the cue.
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	p.set_drift_charge_model(TIER_TIMES, CHARGE_BONUS)
	var early: Dictionary = _state(-25.0, 0.0, true)
	early["drift_tier"] = 1
	early["drift_charge"] = TIER_TIMES[1] - 0.1
	var edge: Dictionary = early.duplicate()
	edge["drift_charge"] = TIER_TIMES[1] - 0.01
	# Act
	var held: Dictionary = p.command(early, 0.0)
	var released: Dictionary = p.command(edge, 0.0)
	# Assert: one more tick from the edge would reach tier 2, which the golden drift never paid.
	assert_bool(held["drift"]).is_true()
	assert_bool(released["drift"]).is_false()
	assert_int(int(p.compensation()["tier_cap_ticks"])).is_equal(1)


func test_pilot_compensation_counts_racing_ticks_and_cross_track() -> void:
	# Arrange
	var p: RefCounted = _pilot(_rows(0.1, 0.0), PackedFloat64Array())
	# Act: two racing ticks 1 m off the line, one countdown tick (not counted).
	p.command(_state(0.0), 1.0)
	p.command(_state(-5.0, 1.0), 0.0)
	p.command(_state(-6.0, 1.0), 0.0)
	var c: Dictionary = p.compensation()
	# Assert
	assert_int(int(c["racing_ticks"])).is_equal(2)
	assert_float(float(c["cross_track_rms_m"])).is_equal_approx(1.0, 0.0001)


# ---------------------------------------------------------------- report fixtures

func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(_abs(path).get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _meta_text() -> String:
	return FileAccess.get_file_as_string(EVIDENCE_DIR + "/run1/solo_castle_circuit_cart.meta.json")


# Builds FIXTURE_ROOT/<case>/{golden,run}: golden = the story-001 files, run = the same with
# [param edit] applied to the first fixture trace's (csv lines, log text). Returns the case dir.
func _fixture(case_name: String, edit: Callable) -> String:
	var dir: String = "%s/%s" % [FIXTURE_ROOT, case_name]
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
		_write("%s/run/%s.meta.json" % [dir, n], _meta_text())
	return dir


# Runs the report on a fixture; returns [exit code, stdout].
func _report(dir: String, extra: PackedStringArray = PackedStringArray()) -> Array:
	var out: Array = []
	var args: PackedStringArray = ["-I", _abs(REPORT_PY), _abs(dir + "/golden"), _abs(dir + "/run"),
			"--config", _abs(CONFIG_PATH)]
	args.append_array(extra)
	var code: int = OS.execute("python", args, out, true)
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


func _field(lines: PackedStringArray, row: int, name: String) -> String:
	return lines[row].split(",")[_col(lines, name)]


func _set_field(lines: PackedStringArray, row: int, col: int, value: String) -> void:
	var f: PackedStringArray = lines[row].split(",")
	f[col] = value
	lines[row] = ",".join(f)


# Data rows (not the trailing empty line) of a trace.
func _rows_count(lines: PackedStringArray) -> int:
	return lines.size() - (1 if lines[lines.size() - 1] == "" else 0)


# Row index of the k-th (0-based) paid tier-1 drift release (drifting 1 -> 0, boost > 0).
func _paid_release(lines: PackedStringArray, k: int) -> int:
	var seen: int = 0
	for i in range(2, _rows_count(lines)):
		if _field(lines, i - 1, "drifting") == "1" and _field(lines, i, "drifting") == "0" \
				and _field(lines, i - 1, "drift_tier") == "1" and _field(lines, i, "boost").to_float() > 0.0:
			if seen == k:
				return i
			seen += 1
	return -1


# First race row at which track_s crosses the first checkpoint.
func _first_crossing(lines: PackedStringArray) -> int:
	var c0: float = float(JSON.parse_string(_meta_text())["checkpoint_s"][0])
	for i in range(2, _rows_count(lines)):
		var a: float = _field(lines, i - 1, "track_s").to_float()
		var b: float = _field(lines, i, "track_s").to_float()
		if _field(lines, i, "race_time").to_float() > 0.0 and a < c0 and c0 <= b and b - a < 100.0:
			return i
	return -1


# Edit: the first checkpoint crossing happens [param ticks] ticks later.
func _delay_checkpoint(ticks: int) -> Callable:
	return func(l: PackedStringArray, t: String) -> Array:
		var at: int = _first_crossing(l)
		var c0: float = float(JSON.parse_string(_meta_text())["checkpoint_s"][0])
		for i in range(at, at + ticks):
			_set_field(l, i, _col(l, "track_s"), String.num_scientific(c0 - 0.01))
		return [l, t]


# Edit: every lap time scaled by [param factor].
func _scale_laps(factor: float) -> Callable:
	return func(l: PackedStringArray, t: String) -> Array:
		var c: int = _col(l, "lap_times")
		for i in range(1, _rows_count(l)):
			var v: String = l[i].split(",")[c]
			if v != "":
				_set_field(l, i, c, String.num_scientific(v.to_float() * factor))
		return [l, t]


# Edit: the first [param count] paid tier-1 releases are paid as tier 2.
func _retier(count: int) -> Callable:
	return func(l: PackedStringArray, t: String) -> Array:
		for k in count:
			_set_field(l, _paid_release(l, 0) - 1, _col(l, "drift_tier"), "2")
		return [l, t]


# Edit: [param n] rows from [param from] get speed [param value] (negative from = rows before the finish).
func _set_speed(from: int, n: int, value: String) -> Callable:
	return func(l: PackedStringArray, t: String) -> Array:
		var start: int = from
		if from < 0:
			for i in range(1, _rows_count(l)):
				if _field(l, i, "lap_times") != "":
					start = i - n + 1
					break
		for i in range(start, start + n):
			_set_field(l, i, _col(l, "speed"), value)
		return [l, t]


func _same() -> Callable:
	return func(l: PackedStringArray, t: String) -> Array: return [l, t]


# ---------------------------------------------------------------- AC Noise floor / Tolerances

func test_report_identical_run_has_zero_floor_and_passes() -> void:
	# Arrange
	var dir: String = _fixture("identical", _same())
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(0)
	assert_str(r[1]).contains("PASS").not_contains("BELOW-FLOOR")


func test_report_flags_lap_time_over_two_percent() -> void:
	# Arrange / Act
	var r: Array = _report(_fixture("lap", _scale_laps(1.05)))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR lap_time")


func test_report_flags_top_speed_over_one_percent() -> void:
	# Arrange / Act: one racing tick at 40 m/s.
	var r: Array = _report(_fixture("speed", _set_speed(MID_ROW, 1, "40")))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR top_speed").not_contains("BELOW-FLOOR lap_time")


func test_report_passes_top_speed_just_under_one_percent() -> void:
	# Arrange: the golden top speed of the edited trace, read from the report of an unedited run.
	var probe: String = _fixture("speed_probe", _same())
	_report(probe, PackedStringArray(["--mode", "gate", "--json", _abs(probe + "/report.json")]))
	var rep: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(probe + "/report.json"))
	var top: float = float(rep["traces"][FIXTURE_TRACES[0]]["golden"]["top_speed"])
	# Act: one racing tick 0.99 % above it (boundary value: the number is the point), judged by the gate.
	var r: Array = _report(_fixture("speed_under", _set_speed(MID_ROW, 1, String.num(top * 1.0099, 6))),
			PackedStringArray(["--mode", "gate"]))
	# Assert
	assert_int(r[0]).override_failure_message(r[1]).is_equal(0)
	assert_str(r[1]).contains("PASS").not_contains("OUTSIDE")


func test_report_flags_drift_boost_tier_change() -> void:
	# Arrange / Act: one tier-1 release paid as tier 2 (tier 1 -1, tier 2 +1).
	var r: Array = _report(_fixture("drift", _retier(1)))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR drift_boosts")


func test_report_floor_equal_to_tolerance_is_below_floor_at_headroom_one() -> void:
	# Arrange / Act: a drift_boosts floor of exactly 1 against its tolerance 1, with a plain comparison.
	var r: Array = _report(_fixture("drift_h1", _retier(1)), PackedStringArray(["--headroom", "1"]))
	# Assert: a tolerance equal to its floor is not above it.
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR drift_boosts")

func test_report_drift_release_with_zero_boost_is_not_counted() -> void:
	# Arrange / Act: the first paid release's boost set to 0 (as a hit would): one boost fewer.
	var r: Array = _report(_fixture("boost0", func(l: PackedStringArray, t: String) -> Array:
		_set_field(l, _paid_release(l, 0), _col(l, "boost"), "0")
		return [l, t]))
	# Assert
	assert_str(r[1]).contains("BELOW-FLOOR drift_boosts")


func test_report_flags_extra_takeoff_and_stuck_interval() -> void:
	# Arrange / Act: one more takeoff in the log; 90 ticks at 1 m/s mid-race.
	var r: Array = _report(_fixture("counts", func(l: PackedStringArray, t: String) -> Array:
		_set_speed(MID_ROW, 90, "1").call(l, t)
		return [l, t + "[air] TAKEOFF t=99.00 s=1.0\n"]))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR takeoffs").contains("BELOW-FLOOR stuck_intervals") \
			.not_contains("BELOW-FLOOR landings")


func test_report_flags_missing_landing_alone() -> void:
	# Arrange / Act: the run log loses its landing line.
	var r: Array = _report(_fixture("landing", func(l: PackedStringArray, t: String) -> Array:
		var kept: PackedStringArray = PackedStringArray()
		for line in t.split("\n"):
			if not line.contains("[air] LAND "):
				kept.append(line)
		return [l, "\n".join(kept)]))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR landings").not_contains("BELOW-FLOOR takeoffs") \
			.not_contains("BELOW-FLOOR laps")


func test_report_unfinished_run_fails_both_modes() -> void:
	# Arrange: the run never completes its lap (no lap_times anywhere).
	var dir: String = _fixture("unfinished", func(l: PackedStringArray, t: String) -> Array:
		var c: int = _col(l, "lap_times")
		for i in range(1, _rows_count(l)):
			_set_field(l, i, c, "")
		return [l, t])
	# Act
	var floor_run: Array = _report(dir)
	var gate_run: Array = _report(dir, PackedStringArray(["--mode", "gate"]))
	# Assert
	assert_int(floor_run[0]).is_equal(1)
	assert_str(floor_run[1]).contains("BELOW-FLOOR lap_time self_error=inf").contains("BELOW-FLOOR laps")
	assert_int(gate_run[0]).is_equal(1)
	assert_str(gate_run[1]).contains("OUTSIDE solo_castle_circuit_cart lap_time error=inf")


func test_report_sector_delay_over_three_percent_is_flagged() -> void:
	# Arrange / Act: the first checkpoint is crossed 30 ticks (0.5 s) later.
	var r: Array = _report(_fixture("sector_a", _delay_checkpoint(30)))
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("BELOW-FLOOR sector_splits")


func test_report_sector_delay_of_one_tick_is_within() -> void:
	# Arrange / Act: one tick (about 0.4% of the first sector).
	var r: Array = _report(_fixture("sector_b", _delay_checkpoint(1)), PackedStringArray(["--mode", "gate"]))
	# Assert
	assert_int(r[0]).is_equal(0)
	assert_str(r[1]).not_contains("sector_splits error")


func test_gate_drift_boosts_off_by_one_passes_and_by_two_fails() -> void:
	# Arrange
	var one: String = _fixture("gate_b1", _retier(1))
	var two: String = _fixture("gate_b2", _retier(2))
	# Act
	var r1: Array = _report(one, PackedStringArray(["--mode", "gate"]))
	var r2: Array = _report(two, PackedStringArray(["--mode", "gate"]))
	# Assert
	assert_int(r1[0]).is_equal(0)
	assert_int(r2[0]).is_equal(1)
	assert_str(r2[1]).contains("OUTSIDE solo_castle_circuit_cart drift_boosts error=2")


func test_gate_lap_time_one_and_a_half_percent_passes_two_and_a_half_fails() -> void:
	# Arrange / Act
	var r1: Array = _report(_fixture("gate_l1", _scale_laps(1.015)), PackedStringArray(["--mode", "gate"]))
	var r2: Array = _report(_fixture("gate_l2", _scale_laps(1.025)), PackedStringArray(["--mode", "gate"]))
	# Assert
	assert_int(r1[0]).is_equal(0)
	assert_int(r2[0]).is_equal(1)


func test_stuck_rule_counts_61_ticks_not_60() -> void:
	# Arrange / Act
	var r60: Array = _report(_fixture("stuck60", _set_speed(MID_ROW, STUCK_TICKS, "1")))
	var r61: Array = _report(_fixture("stuck61", _set_speed(MID_ROW, STUCK_TICKS + 1, "1")))
	# Assert
	assert_str(r60[1]).not_contains("BELOW-FLOOR stuck_intervals")
	assert_str(r61[1]).contains("BELOW-FLOOR stuck_intervals")


func test_stuck_rule_speed_exactly_two_is_not_stuck() -> void:
	# Arrange / Act: 90 ticks at exactly 2.0 m/s (the rule is speed < 2).
	var r: Array = _report(_fixture("stuck_eq", _set_speed(MID_ROW, 90, STUCK_SPEED)))
	# Assert
	assert_str(r[1]).not_contains("BELOW-FLOOR stuck_intervals")


func test_stuck_rule_counts_interval_running_to_the_finish() -> void:
	# Arrange / Act: the last 61 race rows, finish row included, at 1 m/s.
	var r: Array = _report(_fixture("stuck_end", _set_speed(-1, STUCK_TICKS + 1, "1")))
	# Assert
	assert_str(r[1]).contains("BELOW-FLOOR stuck_intervals")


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
		assert_bool(rep["traces"][n]["compensation"]["racing_ticks"] != null).is_true()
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
		assert_float(float(g["lap_time"][0])).is_equal_approx(
				line.get_slice("laps [", 1).get_slice("]", 0).to_float(), 0.000001)
		assert_float(float(g["top_speed"])).is_equal_approx(line.get_slice("max_speed ", 1).to_float(), 0.005)


func test_noise_floor_meta_records_sha1_of_pilot_and_config() -> void:
	# Arrange
	var meta: Dictionary = JSON.parse_string(_meta_text())
	# Act / Assert
	assert_str(str(meta["sha1"]["trace_pilot.gd"])).is_equal(Adapter.file_sha1(PILOT_PATH))
	assert_str(str(meta["sha1"]["parity_config.json"])).is_equal(Adapter.file_sha1(CONFIG_PATH))
	assert_array(meta["config_warnings"]).is_empty()


func test_noise_floor_report_rerun_equals_stored_report() -> void:
	# Arrange
	var out_json: String = FIXTURE_ROOT + "/rerun.json"
	DirAccess.make_dir_recursive_absolute(_abs(FIXTURE_ROOT))
	# Act
	var out: Array = []
	OS.execute("python", ["-I", _abs(REPORT_PY), _abs(GOLDEN_DIR), _abs(EVIDENCE_DIR + "/run1"),
			"--config", _abs(CONFIG_PATH), "--json", _abs(out_json)], out, true)
	# Assert
	assert_str(FileAccess.get_file_as_string(out_json)) \
			.is_equal(FileAccess.get_file_as_string(EVIDENCE_DIR + "/run1/report.json"))


func test_every_ac_p2_tolerance_sits_above_measured_floor() -> void:
	# Arrange
	var rep: Dictionary = _evidence_report("run1")
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	# Act / Assert: the report used the AC-P2 tolerances and the owner's headroom ratio of the config,
	# and each tolerance is above its floor times that ratio.
	assert_float(float(config["headroom_ratio"])).is_equal(HEADROOM)
	assert_float(float(rep["headroom_ratio"])).is_equal(HEADROOM)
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
	# Each trace must be on disk and non-empty in both runs: an absent file reads as "" and would compare equal.
	for n in SOLO:
		var csv: Array = []
		for run: String in ["run1", "run2"]:
			var path: String = "%s/%s/%s.csv" % [EVIDENCE_DIR, run, n]
			assert_bool(FileAccess.file_exists(path)).override_failure_message("missing " + path).is_true()
			csv.append(FileAccess.get_file_as_string(path))
			assert_str(str(csv[-1])).override_failure_message("empty " + path).is_not_empty()
		assert_str(str(csv[0])).is_equal(str(csv[1]))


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
