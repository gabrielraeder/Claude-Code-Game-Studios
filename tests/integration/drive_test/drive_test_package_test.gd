extends GdUnitTestSuite
## Core-rebuild story 041: the story-027 drive scene's package mode on the Blender test track, run for real. A clean
## copy of this project (tests/integration/pipeline/fresh_clone_copy.sh: no .godot, no *.track.res) bakes the test
## track with one headless --import, then package_drive_check.gd drives the scene there (legacy -> package -> legacy,
## a refused package) and writes one PKG_CHECK line per step. The copy keeps this project's own .godot untouched (the
## owner's editor may have it open; tools/track_build.sh says not to import under an open editor).
##   test_package_mode_drives_the_test_track_at_full_throttle
##   test_legacy_package_legacy_switch_keeps_each_mode
##   test_a_missing_package_is_refused_and_the_vehicle_switch_names_it
##   test_the_package_run_exits_clean
## The package run's verdict is per step, so each test reads its own line; before() does the copy, import and run once.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")

const COPY_SCRIPT: String = "res://tests/integration/pipeline/fresh_clone_copy.sh"
const CHECK_SCRIPT: String = "res://tests/integration/drive_test/package_drive_check.gd"
## What the import and the drive scene need: the core, the test track, the tools (the drive scene, the legacy bake),
## the parity adapter the scene preloads, the legacy extractor JSON (generated, tools/legacy_track_export.gd) and the
## native core.
const COPY_PATHS: PackedStringArray = ["project.godot", "src", "assets/data", "assets/tracks/core/test_track", "tools",
	"addons/dogworks_core", "build/legacy_tracks/castle_circuit.json", "tests/integration/parity",
	"tests/integration/drive_test"]
const LEGACY_JSON: String = "res://build/legacy_tracks/castle_circuit.json"
const COPY_TIMEOUT_MS: int = 300000
## One --import of a small project, then one drive run; generous.
const IMPORT_TIMEOUT_MS: int = 600000
const CHECK_TIMEOUT_MS: int = 300000
## After package_drive_check.TICKS ticks at full throttle from rest the kart must be moving and have gone along the
## road (boundary values of "it drove": a kart stuck at the spawn has 0 of both).
const MIN_SPEED: float = 1.0
const MIN_PROGRESS_M: float = 10.0
## The test track's road lies at height 0; a kart below this fell off it.
const MIN_Y: float = -1.0
## Engine exit lines that mean a leak (RIDs, objects or resources still alive at exit).
const LEAK_MARKERS: PackedStringArray = ["leaked at exit", "still in use at exit", "Leaked instance"]

var _scratch: String = ""
var _import: Dictionary = {}
var _check: Dictionary = {}
var _lines: PackedStringArray = PackedStringArray()


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	var godot: String = Tools.console_godot()
	assert_str(godot).override_failure_message("run the tests with the console Godot (%s has no _console.exe sibling)" % OS.get_executable_path()).is_not_empty()
	assert_bool(FileAccess.file_exists(LEGACY_JSON)).override_failure_message("no %s: run tools/legacy_track_export.gd" % LEGACY_JSON).is_true()
	_scratch = ProjectSettings.globalize_path("user://drive_package_test_%d" % OS.get_process_id())
	Tools.remove_tree(_scratch)
	var project: String = _scratch.path_join("project")
	var args: PackedStringArray = [ProjectSettings.globalize_path(COPY_SCRIPT), project, ProjectSettings.globalize_path("res://")]
	args.append_array(COPY_PATHS)
	var copy: Dictionary = Tools.run(Tools.git_bash(), args, COPY_TIMEOUT_MS)
	assert_int(copy["code"]).override_failure_message("copy failed: %s %s" % [copy["error"], "\n".join(copy["lines"])]).is_equal(0)
	_import = Tools.run(godot, PackedStringArray(["--headless", "--path", project, "--import"]), IMPORT_TIMEOUT_MS)
	var out_file: String = _scratch.path_join("pkg_check.txt")
	_check = Tools.run(godot, PackedStringArray(["--headless", "--path", project, "-s", CHECK_SCRIPT, "--", out_file]), CHECK_TIMEOUT_MS)
	_lines = FileAccess.get_file_as_string(out_file).replace("\r", "").split("\n", false)
	print("\n".join(_lines))  # the step lines, kept in the run log as evidence


func after() -> void:
	if not _scratch.is_empty():
		Tools.remove_tree(_scratch)


## The PKG_CHECK line of [param step], or "".
func _step(step: String) -> String:
	for l: String in _lines:
		if l.begins_with("PKG_CHECK %s " % step):
			return l
	return ""


func _why() -> String:
	var baked: String = ""
	for l: String in _import.get("lines", PackedStringArray()):
		if l.begins_with("TRACK_IMPORT RESULT"):
			baked = l
	return "import: %s (exit %s)\ncheck lines:\n%s\ncheck output:\n%s" % [baked, _import.get("code", -1), "\n".join(_lines),
			"\n".join(_check.get("lines", PackedStringArray()))]


## The value after [param key] in a "key value" line, as a float.
static func _value(line: String, key: String) -> float:
	var words: PackedStringArray = line.split(" ")
	var i: int = words.find(key)
	return float(words[i + 1]) if i >= 0 and i + 1 < words.size() else NAN


func test_package_mode_drives_the_test_track_at_full_throttle() -> void:
	var line: String = _step("package")
	assert_str(line).override_failure_message(_why()).starts_with("PKG_CHECK package OK ")
	var length: float = _value(line, "length")
	var progress: float = fposmod(_value(line, "s_end") - _value(line, "s_start"), length)
	assert_float(_value(line, "speed")).override_failure_message(_why()).is_greater(MIN_SPEED)
	assert_float(progress).override_failure_message(_why()).is_greater(MIN_PROGRESS_M)
	assert_float(_value(line, "y")).override_failure_message(_why()).is_greater(MIN_Y)
	assert_str(line).override_failure_message(_why()).contains("surfaces grass,road")


func test_legacy_package_legacy_switch_keeps_each_mode() -> void:
	assert_str(_step("legacy")).override_failure_message(_why()).starts_with("PKG_CHECK legacy OK track castle_circuit ticks ")
	assert_str(_step("legacy")).override_failure_message(_why()).ends_with("package_loaded false")
	assert_str(_step("vehicle")).override_failure_message(_why()).is_equal("PKG_CHECK vehicle OK track test_track vehicle bike package_loaded true")
	assert_str(_step("legacy_again")).override_failure_message(_why()).starts_with("PKG_CHECK legacy_again OK track castle_circuit ticks ")
	assert_str(_step("legacy_again")).override_failure_message(_why()).ends_with("package_loaded false")


func test_a_missing_package_is_refused_and_the_vehicle_switch_names_it() -> void:
	assert_str(_step("refused")).override_failure_message(_why()).starts_with("PKG_CHECK refused OK package: ")
	assert_str(_step("refused")).override_failure_message(_why()).ends_with("package_loaded false")
	assert_str(_step("refused_vehicle")).override_failure_message(_why()).starts_with("PKG_CHECK refused_vehicle OK package: ")


func test_the_package_run_exits_clean() -> void:
	assert_bool(_lines.size() > 0 and _lines[_lines.size() - 1] == "PKG_CHECK done").override_failure_message(_why()).is_true()
	assert_bool(_check.get("timed_out", true)).override_failure_message(_why()).is_false()
	assert_int(_check.get("code", -1)).override_failure_message(_why()).is_equal(0)
	for l: String in _check.get("lines", PackedStringArray()):
		for marker: String in LEAK_MARKERS:
			assert_bool(l.contains(marker)).override_failure_message("exit leak: %s\n%s" % [l, _why()]).is_false()
