extends GdUnitTestSuite
## Core-rebuild story 037: the exporter run in Blender 5.3 (ADR-0005 section 3 and Validation Criteria).
## Needs Blender: the path is the BLENDER environment variable, else DEFAULT_BLENDER. A missing Blender
## FAILS every test with a message naming the path (never a skip).
## before() runs tools/blender/make_fixtures.py twice under user://: once to regenerate the fixtures (and
## save each scene as a .blend for the command-line tests), once with --cases for the broken scenes. The
## expected check and object of each broken scene are listed here, not in the script.
##
## Story criteria -> tests:
##   Exporter runs headless and writes one .glb (kk_* per schema)
##     test_blender_is_the_pinned_5_3, test_exporter_cli_exports_the_saved_blend_identically,
##     test_exporter_cli_check_without_out_writes_nothing, test_exporter_cli_failing_scene_exits_1_and_writes_nothing,
##     test_exporter_cli_unknown_argument_exits_2, test_track_schema_reader_runs_under_blender_python,
##     test_base_scene_exports, test_case_* (one per Blender-only check)
##   Fixtures built by the fixture script: test_make_fixtures_reproduces_the_committed_fixtures_byte_for_byte

const Schema = preload("res://src/pipeline/track_schema.gd")
const BLENDER_ENV: String = "BLENDER"
## The pinned Blender (ADR-0005 platform layer).
const DEFAULT_BLENDER: String = "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
const FIXTURES: String = "res://tests/integration/pipeline/fixtures"
const NAMES: Array[String] = ["asymmetric_track", "far_vertex", "mover_track", "failing_unknown_surface"]
const SCRATCH: String = "user://blender_export_test"
## Broken scene -> [the check that must FAIL, the object its FAIL line names].
const CASE_EXPECT: Dictionary = {
	"no_collection": ["collections", "loose_empty"], "two_collections": ["collections", "g4_marker is in Course and Visual"],
	"scale_length": ["scale_length", "Scene"], "object_type": ["object_type", "ground_empty"],
	"name_suffix": ["name_suffix", "g4_marker-col"], "material_duplicate": ["materials", "surf_grass.001 has a Blender duplicate suffix"],
	"material_pattern": ["materials", "surf_Grass"], "material_mixup": ["materials", "wall_standard"],
	"transform_unapplied": ["transforms", "ground_road"], "transform_parent": ["transforms", "walls_outer"],
	"transform_animated": ["transforms", "ground_road"], "negative_determinant": ["negative_determinant", "turned_marker"],
	"empty_display": ["empties", "cp_1"], "empty_scale": ["empties", "respawn_0"], "unknown_key": ["kk_keys", "kk_colour"],
	"unknown_type": ["kk_keys", "item_crate"], "exporter_written_key": ["kk_keys", "kk_keys"],
	"mover_no_animation": ["movers", "mover_still"], "mover_open_loop": ["movers", "mover_gate"],
	"mover_scaled": ["movers", "mover_gate"], "mover_parent": ["movers", "mover_gate"],
	"mover_start_frames": ["movers", "mover_late"], "curve_no_route": ["curves", "route_main"],
	"curve_closed_mismatch": ["curves", "route_main"], "bad_schema": ["schema", "types"],
}

var _blender: String = ""
var _dir: String = ""
var _gen: Dictionary = {}
var _cases: Dictionary = {}


func before() -> void:
	_blender = OS.get_environment(BLENDER_ENV)
	if _blender.is_empty():
		_blender = DEFAULT_BLENDER
	if not FileAccess.file_exists(_blender):
		return
	_dir = ProjectSettings.globalize_path("%s/%d" % [SCRATCH, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_dir)
	_gen = _run_blender(["--python", _script("make_fixtures.py"), "--", "--out-dir", _dir + "/gen", "--save-blend", _dir + "/blend"])
	var run: Dictionary = _run_blender(["--python", _script("make_fixtures.py"), "--", "--cases", _dir + "/cases"])
	var current: String = ""
	for line: String in run["lines"]:
		if line.begins_with("CASE_BEGIN "):
			current = line.substr(11)
			_cases[current] = {"lines": PackedStringArray(), "end": ""}
		elif line.begins_with("CASE_END ") and not current.is_empty():
			_cases[current]["end"] = line
			current = ""
		elif not current.is_empty() and line.begins_with("EXPORT_TRACK "):
			_cases[current]["lines"].append(line)


## Removes this run's scratch folder under user:// (only files and folders this suite made).
func after() -> void:
	if not _dir.is_empty() and DirAccess.dir_exists_absolute(_dir):
		_remove_tree(_dir)


static func _remove_tree(path: String) -> void:
	for sub: String in DirAccess.get_directories_at(path):
		_remove_tree(path + "/" + sub)
	for f: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path + "/" + f)
	DirAccess.remove_absolute(path)


func _script(name: String) -> String:
	return ProjectSettings.globalize_path("res://tools/blender/" + name)


## Runs Blender headless with [param args] after the fixed flags; {code, lines}.
func _run_blender(args: PackedStringArray, blend: String = "") -> Dictionary:
	var full: PackedStringArray = ["--background", "--factory-startup", "--python-exit-code", "1"]
	if not blend.is_empty():
		full.append(blend)
	full.append_array(args)
	var out: Array = []
	var code: int = OS.execute(_blender, full, out, true)
	var lines: PackedStringArray = PackedStringArray()
	if out.size() > 0:
		lines = PackedStringArray(str(out[0]).replace("\r", "").split("\n", false))
	return {"code": code, "lines": lines}


func _require_blender() -> bool:
	assert_bool(FileAccess.file_exists(_blender)).override_failure_message(
			"Blender not found at '%s': install Blender 5.3 there or set the %s environment variable to blender.exe; these tests need it and do not skip" % [_blender, BLENDER_ENV]).is_true()
	return FileAccess.file_exists(_blender)


static func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


static func _last_export_line(lines: PackedStringArray) -> String:
	var last: String = ""
	for line: String in lines:
		if line.begins_with("EXPORT_TRACK ") or line.begins_with("EXPORTED "):
			last = line
	return last


func test_blender_is_the_pinned_5_3() -> void:
	if not _require_blender():
		return
	var run: Dictionary = _run_blender(["--version"])
	assert_int(run["code"]).is_equal(0)
	assert_str("\n".join(run["lines"])).contains("Blender 5.3")


func test_make_fixtures_reproduces_the_committed_fixtures_byte_for_byte() -> void:
	if not _require_blender():
		return
	assert_int(_gen["code"]).is_equal(0)
	var exported: int = 0
	for line: String in _gen["lines"]:
		if line.begins_with("EXPORTED "):
			exported += 1
	assert_int(exported).is_equal(NAMES.size())
	for name: String in NAMES:
		var mine: PackedByteArray = _bytes(_dir + "/gen/" + name + ".glb")
		assert_int(mine.size()).is_greater(0)
		assert_bool(mine == _bytes("%s/%s.glb" % [FIXTURES, name])).override_failure_message(
				"%s.glb differs from the committed fixture: rerun tools/blender/make_fixtures.py and commit" % name).is_true()
	var committed: String = FileAccess.get_file_as_string(FIXTURES + "/fixtures.json").replace("\r", "")
	assert_str(FileAccess.get_file_as_string(_dir + "/gen/fixtures.json").replace("\r", "")).is_equal(committed)


func test_exporter_cli_exports_the_saved_blend_identically() -> void:
	if not _require_blender():
		return
	for name: String in ["asymmetric_track", "mover_track"]:
		var out: String = _dir + "/cli/" + name + ".glb"
		var run: Dictionary = _run_blender(["--python", _script("export_track.py"), "--", "--out", out], _dir + "/blend/" + name + ".blend")
		assert_int(run["code"]).is_equal(0)
		assert_str(_last_export_line(run["lines"])).is_equal("EXPORTED " + out)
		assert_bool(_bytes(out) == _bytes("%s/%s.glb" % [FIXTURES, name])).override_failure_message(name).is_true()
		assert_bool(FileAccess.file_exists(_dir + "/cli/" + name + ".tmp.glb")).is_false()


func test_exporter_cli_check_without_out_writes_nothing() -> void:
	if not _require_blender():
		return
	var run: Dictionary = _run_blender(["--python", _script("export_track.py"), "--", "--check"], _dir + "/blend/asymmetric_track.blend")
	assert_int(run["code"]).is_equal(0)
	assert_str(_last_export_line(run["lines"])).is_equal("EXPORT_TRACK RESULT PASS 0 fail(s)")
	assert_bool(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/tracks/core/asymmetric_track"))).is_false()


func test_exporter_cli_failing_scene_exits_1_and_writes_nothing() -> void:
	if not _require_blender():
		return
	var out: String = _dir + "/cli/broken.glb"
	var run: Dictionary = _run_blender(["--python-expr", "import bpy; bpy.context.scene.unit_settings.scale_length = 0.5",
			"--python", _script("export_track.py"), "--", "--out", out], _dir + "/blend/asymmetric_track.blend")
	assert_int(run["code"]).is_equal(1)
	assert_str("\n".join(run["lines"])).contains("EXPORT_TRACK FAIL scale_length ")
	assert_str(_last_export_line(run["lines"])).is_equal("EXPORT_TRACK RESULT FAIL 1 fail(s)")
	assert_bool(FileAccess.file_exists(out)).is_false()
	assert_bool(FileAccess.file_exists(_dir + "/cli/broken.tmp.glb")).is_false()


func test_exporter_cli_unknown_argument_exits_2() -> void:
	if not _require_blender():
		return
	var run: Dictionary = _run_blender(["--python", _script("export_track.py"), "--", "--auto-gates", "5"], _dir + "/blend/asymmetric_track.blend")
	assert_int(run["code"]).is_equal(2)


func test_track_schema_reader_runs_under_blender_python() -> void:
	if not _require_blender():
		return
	var expr: String = "import sys; sys.path.insert(0, r'%s'); import track_schema; sys.exit(track_schema.main([]))" % _script("").trim_suffix("/")
	var run: Dictionary = _run_blender(["--python-expr", expr])
	assert_int(run["code"]).is_equal(0)
	var got: PackedStringArray = PackedStringArray()
	for line: String in run["lines"]:
		if line.contains("=") and not line.begins_with("TRACK_SCHEMA") and not line.contains(" "):
			got.append(line)
	var want: PackedStringArray = Schema.canonical_lines(Schema.load_file())
	assert_array(Array(got)).is_equal(Array(want))
	assert_bool(run["lines"].has("TRACK_SCHEMA OK %d" % want.size())).is_true()


# --- the broken scenes: each FAILs its own check, naming the object, and writes nothing -----------------

func _assert_cases(names: Array) -> void:
	if not _require_blender():
		return
	for case: String in names:
		assert_bool(_cases.has(case)).override_failure_message("case %s did not run" % case).is_true()
		if not _cases.has(case):
			continue
		var check: String = CASE_EXPECT[case][0]
		assert_str(_cases[case]["end"]).override_failure_message(case).is_equal("CASE_END %s code=1 wrote=0 tmp=0" % case)
		var named: bool = false
		for line: String in _cases[case]["lines"]:
			if line.begins_with("EXPORT_TRACK FAIL "):
				assert_str(line).override_failure_message("%s: a FAIL of another check" % case).starts_with("EXPORT_TRACK FAIL %s " % check)
				named = named or line.contains(CASE_EXPECT[case][1])
		assert_bool(named).override_failure_message("%s: no FAIL %s line names %s" % [case, check, CASE_EXPECT[case][1]]).is_true()


func test_every_case_is_expected_and_ran() -> void:
	if not _require_blender():
		return
	var want: Array = CASE_EXPECT.keys()
	want.append("base")
	assert_array(_cases.keys()).contains_exactly_in_any_order(want)


func test_base_scene_exports() -> void:
	if not _require_blender():
		return
	assert_str(_cases.get("base", {}).get("end", "")).is_equal("CASE_END base code=0 wrote=1 tmp=0")
	var text: String = "\n".join(_cases.get("base", {}).get("lines", PackedStringArray()))
	assert_str(text).contains("EXPORT_TRACK PASS scratch _scratch: 1 object(s) skipped")
	assert_str(text).contains("EXPORT_TRACK PASS blender_version 5.3")
	assert_str(text).contains("use_selection=True")
	assert_str(text).contains("export_extras=True")
	assert_str(text).contains("export_animations=False")
	assert_str(text).contains("export_current_frame=True")


func test_case_schema() -> void:
	_assert_cases(["bad_schema"])


func test_case_scale_length() -> void:
	_assert_cases(["scale_length"])


func test_case_collections() -> void:
	_assert_cases(["no_collection", "two_collections"])


func test_case_object_type() -> void:
	_assert_cases(["object_type"])


func test_case_name_suffix() -> void:
	_assert_cases(["name_suffix"])


func test_case_materials() -> void:
	_assert_cases(["material_duplicate", "material_pattern", "material_mixup"])


func test_case_transforms() -> void:
	_assert_cases(["transform_unapplied", "transform_parent", "transform_animated"])


func test_case_negative_determinant() -> void:
	_assert_cases(["negative_determinant"])


func test_case_empties() -> void:
	_assert_cases(["empty_display", "empty_scale"])


func test_case_kk_keys() -> void:
	_assert_cases(["unknown_key", "unknown_type", "exporter_written_key"])


func test_case_movers() -> void:
	_assert_cases(["mover_no_animation", "mover_open_loop", "mover_scaled", "mover_parent", "mover_start_frames"])


func test_case_curves() -> void:
	_assert_cases(["curve_no_route", "curve_closed_mismatch"])
