extends GdUnitTestSuite
## Parity sector waivers (core-rebuild story 026; owner decision 2026-12-05): tools/parity/parity_report.py applies a
## parity_waivers.json "waivers" entry to its exact (track, vehicle, sector) only, in gate mode, to a rebuilt-kart run only;
## prints it as WAIVED with its error and cap; fails above the cap or for a sector the golden trace does not have. The report
## runs as a process on fixtures built from the Castle Circuit golden traces (as parity_harness_test.gd does).

const GOLDEN_DIR: String = "res://production/qa/evidence/core-rebuild-story-001/golden"
const REPORT_PY: String = "res://tools/parity/parity_report.py"
const CONFIG_PATH: String = "res://tools/parity/parity_config.json"
const WAIVERS_PATH: String = "res://tools/parity/parity_waivers.json"
## Run metas: a rebuilt-kart run (adapter new_kart, story 026) and a frozen-kart run (no adapter key, story 025).
const NEW_KART_META_DIR: String = "res://production/qa/evidence/core-rebuild-story-026/gate"
const FROZEN_META_DIR: String = "res://production/qa/evidence/core-rebuild-story-025/robust/run1"
const FIXTURE_ROOT: String = "user://parity_waiver_test"
const BIKE: String = "solo_castle_circuit_bike"
const CART: String = "solo_castle_circuit_cart"
const TRACES: PackedStringArray = [BIKE, CART]
## Golden Castle Circuit Bike sector 7 (index 6) is 4.000 s; sector 6 (index 5) 4.367 s.
const SECTOR_7: int = 7
const SECTOR_6: int = 6
## Ticks the edit lengthens a sector by: 12 = 0.2 s (5 % of sector 7: above the 0.03 tolerance, under the 0.095 cap);
## 24 = 0.4 s (10 %: above the cap). Boundary values: the numbers are the point.
const SHIFT_UNDER_CAP: int = 12
const SHIFT_OVER_CAP: int = 24
const CAP: float = 0.095
const DT: float = 1.0 / 60.0


func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(_abs(path).get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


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


## A waiver entry (parity_waivers.json "waivers" format).
func _waiver(track: String, vehicle: String, sector: int, cap: float) -> Dictionary:
	return {"track": track, "vehicle": vehicle, "sector": sector, "max": cap, "reason": "test", "owner": "test",
			"review": "test"}


## Builds FIXTURE_ROOT/<case>/{golden,run,config.json}: golden = the Castle Circuit golden traces, run = the same with the
## Bike's sector [param sector] (counted from 1; 0 = none) lengthened by [param ticks] ticks, metas from [param meta_dir], the
## real config, and waivers.json holding [param waivers] (null = no waivers file). Returns the case dir.
func _fixture(case_name: String, sector: int, ticks: int, waivers: Variant, meta_dir: String = NEW_KART_META_DIR) -> String:
	var dir: String = "%s/%s" % [FIXTURE_ROOT, case_name]
	for n in TRACES:
		var csv: String = FileAccess.get_file_as_string("%s/%s.csv" % [GOLDEN_DIR, n])
		var log_text: String = FileAccess.get_file_as_string("%s/%s.log" % [GOLDEN_DIR, n])
		var meta_text: String = FileAccess.get_file_as_string("%s/%s.meta.json" % [meta_dir, n])
		_write("%s/golden/%s.csv" % [dir, n], csv)
		_write("%s/golden/%s.log" % [dir, n], log_text)
		if n == BIKE and sector > 0:
			csv = _lengthen_sector(csv, JSON.parse_string(meta_text)["checkpoint_s"], sector, ticks)
		_write("%s/run/%s.csv" % [dir, n], csv)
		_write("%s/run/%s.log" % [dir, n], log_text)
		_write("%s/run/%s.meta.json" % [dir, n], meta_text)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	_write(dir + "/config.json", JSON.stringify(config))
	if waivers != null:
		_write(dir + "/waivers.json", JSON.stringify({"waivers": waivers}))
	return dir


## The trace with sector [param sector] (from 1) lengthened by [param ticks]: every race row from the crossing that ends the
## sector (checkpoint index sector - 1) on reads [param ticks] ticks later, so that sector alone grows (the others and the
## lap_times column keep their values).
func _lengthen_sector(csv: String, checkpoints: Array, sector: int, ticks: int) -> String:
	var lines: PackedStringArray = csv.split("\n")
	var cols: Array = Array(lines[0].split(","))
	var c_t: int = cols.find("race_time")
	var c_s: int = cols.find("track_s")
	var cp: float = float(checkpoints[sector - 1])
	var at: int = -1
	for i in range(2, lines.size()):
		if lines[i] == "":
			continue
		var a: float = lines[i - 1].split(",")[c_s].to_float()
		var b: float = lines[i].split(",")[c_s].to_float()
		if lines[i].split(",")[c_t].to_float() > 0.0 and a < cp and cp <= b and b - a < 100.0:
			at = i
			break
	assert_int(at).override_failure_message("no crossing of checkpoint %d" % (sector - 1)).is_greater(0)
	for i in range(at, lines.size()):
		if lines[i] == "":
			continue
		var f: PackedStringArray = lines[i].split(",")
		f[c_t] = String.num_scientific(f[c_t].to_float() + float(ticks) * DT)
		lines[i] = ",".join(f)
	return "\n".join(lines)


## Runs the report in [param mode] on a fixture; returns [exit code, stdout, report.json dict].
func _report(dir: String, mode: String = "gate") -> Array:
	var out: Array = []
	var args: PackedStringArray = ["-I", _abs(REPORT_PY), _abs(dir + "/golden"), _abs(dir + "/run"),
			"--config", _abs(dir + "/config.json"), "--waivers", _abs(dir + "/waivers.json"), "--mode", mode, "--json", _abs(dir + "/report.json")]
	var code: int = OS.execute("python", args, out, true)
	return [code, "".join(out), JSON.parse_string(FileAccess.get_file_as_string(dir + "/report.json"))]


func test_waiver_takes_its_sector_out_of_sector_splits_and_passes_under_its_cap() -> void:
	# Arrange: Bike sector 7 is 5 % long; a waiver for exactly that sector with a 0.095 cap.
	var dir: String = _fixture("under_cap", SECTOR_7, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	var rep: Dictionary = r[2]
	assert_int(r[0]).override_failure_message(r[1]).is_equal(0)
	assert_str(r[1]).contains("WAIVED solo_castle_circuit_bike sector 7 (index 6) error=0.05 cap=0.095")
	assert_float(float(rep["waivers"][0]["error"])).is_equal_approx(0.05, 1e-6)
	assert_bool(bool(rep["traces"][BIKE]["within"]["sector_splits"])).is_true()
	assert_float(float(rep["traces"][BIKE]["error"]["sector_splits"])).is_less(0.03)


func test_waived_sector_above_its_cap_fails_the_gate() -> void:
	# Arrange: Bike sector 7 is 10 % long, over the 0.095 cap.
	var dir: String = _fixture("over_cap", SECTOR_7, SHIFT_OVER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("ABOVE-CAP solo_castle_circuit_bike sector 7 (index 6) error=0.1 cap=0.095")
	assert_str(r[1]).contains("FAIL")
	assert_bool(bool(r[2]["waivers"][0]["within"])).is_false()


func test_sector_outside_tolerance_that_is_not_waived_still_fails() -> void:
	# Arrange: Bike sector 6 is 4.6 % long; only sector 7 is waived.
	var dir: String = _fixture("other_sector", SECTOR_6, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("OUTSIDE solo_castle_circuit_bike sector_splits")
	assert_bool(bool(r[2]["traces"][BIKE]["within"]["sector_splits"])).is_false()


func test_waiver_for_the_other_vehicle_does_not_waive_this_one() -> void:
	# Arrange: Bike sector 7 is 5 % long; the waiver names the Cart's sector 7 (same track, same sector).
	var dir: String = _fixture("other_vehicle", SECTOR_7, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "cart", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("OUTSIDE solo_castle_circuit_bike sector_splits")
	assert_str(r[1]).contains("WAIVED solo_castle_circuit_cart sector 7")


func test_waiver_naming_a_sector_the_trace_lacks_fails() -> void:
	# Arrange: Castle Circuit has 10 sectors; sector 11 does not exist.
	var dir: String = _fixture("no_sector", 0, 0, [_waiver("castle_circuit", "bike", 11, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("NO-SECTOR solo_castle_circuit_bike sector 11 (index 10)")


func test_waiver_naming_a_trace_the_run_lacks_fails() -> void:
	# Arrange
	var dir: String = _fixture("no_trace", 0, 0, [_waiver("castle_circuit", "tank", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_int(r[0]).is_equal(1)
	assert_str(r[1]).contains("NO-TRACE solo_castle_circuit_tank sector 7")


func test_report_markdown_prints_waived_sector_with_error_and_cap() -> void:
	# Arrange
	var dir: String = _fixture("markdown", SECTOR_7, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)])
	# Act
	var r: Array = _report(dir)
	# Assert
	assert_str(r[1]).contains("## Waived sectors (parity_waivers.json)")
	assert_str(r[1]).contains("| solo_castle_circuit_bike | 7 | 6 | 0.05 | 0.095 | WAIVED | test | test | test |")


func test_frozen_kart_run_and_noise_floor_mode_ignore_waivers_byte_for_byte() -> void:
	# Arrange: the same frozen-kart fixture with and without a waiver list; a rebuilt-kart run in noise-floor mode too.
	var with: String = _fixture("frozen_with", SECTOR_7, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)],
			FROZEN_META_DIR)
	var without: String = _fixture("frozen_without", SECTOR_7, SHIFT_UNDER_CAP, null, FROZEN_META_DIR)
	var nf_with: String = _fixture("nf_with", SECTOR_7, SHIFT_UNDER_CAP, [_waiver("castle_circuit", "bike", SECTOR_7, CAP)])
	var nf_without: String = _fixture("nf_without", SECTOR_7, SHIFT_UNDER_CAP, null)
	# Act
	var a: Array = _report(with)
	var b: Array = _report(without)
	var c: Array = _report(nf_with, "noise-floor")
	var d: Array = _report(nf_without, "noise-floor")
	# Assert
	assert_int(a[0]).is_equal(1)
	assert_str(a[1]).is_equal(b[1])
	assert_bool(a[2].has("waivers")).is_false()
	assert_str(c[1]).is_equal(d[1])
	assert_bool(c[2].has("waivers")).is_false()


func test_rebuilt_kart_gate_without_waivers_file_has_no_waiver_output_and_fails_the_long_sector() -> void:
	# Arrange: a rebuilt-kart run (adapter new_kart), Bike sector 7 5 % long, no waivers file.
	var dir: String = _fixture("new_kart_no_key", SECTOR_7, SHIFT_UNDER_CAP, null)
	# Act
	var r: Array = _report(dir)
	# Assert: the report is the pre-waiver gate (no waiver entries, no WAIVED line, the sector counts in sector_splits).
	assert_int(r[0]).is_equal(1)
	assert_bool(r[2].has("waivers")).is_false()
	assert_str(r[1]).not_contains("WAIVED")
	assert_str(r[1]).not_contains("Waived sectors")
	assert_str(r[1]).contains("OUTSIDE solo_castle_circuit_bike sector_splits")


func test_config_waivers_are_the_owner_decision_of_2026_12_05() -> void:
	# Arrange
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WAIVERS_PATH))
	# Act
	var got: Array = file.get("waivers", [])
	# Assert: the waivers live in parity_waivers.json only (owner decision 2026-12-05, option c).
	assert_bool(config.has("waivers")).is_false()
	# Assert: Castle Circuit sector 7 for each vehicle, nothing else (sector 4 is not waived).
	assert_int(got.size()).is_equal(2)
	var keys: Array = got.map(func(w: Dictionary) -> String: return "%s/%s/%d" % [w["track"], w["vehicle"], int(w["sector"])])
	assert_array(keys).contains_exactly_in_any_order(["castle_circuit/bike/7", "castle_circuit/cart/7"])
	for w: Dictionary in got:
		assert_str(str(w["reason"])).is_equal("rebuilt wall response at narrowing walls (wall-diagnosis.md)")
		assert_str(str(w["owner"])).is_equal("owner 2026-12-05")
		assert_str(str(w["review"])).starts_with("review at story 027; cap set from one deterministic run (")
	# Each cap's review text names the run value it was set from, so story 027 can tell a regression from drift.
	var reviews: Dictionary = {}
	for w: Dictionary in got:
		reviews[str(w["vehicle"])] = str(w["review"])
	assert_str(reviews["bike"]).contains("0.0917 before the mover-hit injection, 0.0875 after")
	assert_str(reviews["cart"]).contains("(0.0364)")
