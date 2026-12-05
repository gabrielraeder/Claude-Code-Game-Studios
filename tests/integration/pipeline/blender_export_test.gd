extends GdUnitTestSuite
## Core-rebuild story 037: the exporter run in Blender 5.3 (ADR-0005 section 3 and Validation Criteria).
## Needs Blender: the path is the BLENDER environment variable, else pipeline_test_tools.gd's default. A
## missing Blender (owner decision 2026-12-05, decided in pipeline_test_tools.gd blender_decision()) FAILS
## every test with a message naming the path when the CI environment variable is set and non-empty, and
## SKIPS the suite with a printed warning naming the path when it is not. Every process runs with a
## deadline and is killed past it.
## before() runs tools/blender/make_fixtures.py twice under user://: once to regenerate the fixtures (and
## save each scene as a .blend for the command-line tests), once with --cases for the test scenes of
## tools/blender/make_fixture_cases.py. What each case must give is listed here (CASE_EXPECT, PASS_CASES),
## never in the scripts.
##
## Story criteria -> tests:
##   Exporter runs headless and writes one .glb (kk_* per schema)
##     test_blender_is_the_pinned_5_3, test_exporter_cli_exports_the_saved_blend_identically,
##     test_exporter_cli_check_writes_nothing, test_exporter_cli_failing_scene_exits_1_and_writes_nothing,
##     test_exporter_cli_failed_replace_leaves_no_tmp_and_no_file, test_exporter_cli_internal_error_exits_1,
##     test_exporter_cli_unknown_argument_exits_2, test_track_schema_reader_runs_under_blender_python,
##     test_passing_cases_export, test_run_twice_on_one_scene_gives_identical_files,
##     test_every_case_is_expected_and_ran, test_case_* (one per Blender-only check, boundary pairs included)
##   Fixtures built by the fixture script: test_make_fixtures_reproduces_the_committed_fixtures

const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")
const Schema = preload("res://src/pipeline/track_schema.gd")
const FIXTURES: String = "res://tests/integration/pipeline/fixtures"
const NAMES: Array[String] = ["asymmetric_track", "far_vertex", "mover_track", "failing_unknown_surface"]
const SCRATCH: String = "user://blender_export_test"
## Deadlines: a fixture or case batch, and one exporter run.
const BATCH_TIMEOUT_MS: int = 600000
const RUN_TIMEOUT_MS: int = 120000
## Cases that must export (code 0, a file, no tmp).
const PASS_CASES: Array[String] = ["base", "run_twice", "curve_bezier_route", "transform_inside", "transform_at_limit",
	"empty_scale_inside", "mover_loop_pos_inside", "mover_loop_pos_at_limit", "mover_loop_rot_inside"]
## Failing case -> [the only check that may FAIL, text its FAIL line must contain].
const CASE_EXPECT: Dictionary[String, Array] = {
	"no_collection": ["collections", "loose_empty is in no known collection"],
	"two_collections": ["collections", "g4_marker is in Course and Visual"],
	"hidden_object": ["collections", "g4_marker cannot be selected"],
	"excluded_collection": ["collections", "turned_marker cannot be selected"],
	"scale_length": ["scale_length", "scale_length is 0.01"], "unit_system": ["scale_length", "unit system is IMPERIAL"],
	"object_type": ["object_type", "ground_empty in ground is a EMPTY"],
	"mesh_in_course": ["object_type", "course_mesh in Course is a MESH"],
	"name_suffix": ["name_suffix", "g4_marker-col ends in the Godot import hint 'col'"],
	"name_suffix_dotted": ["name_suffix", "cp_1-col.001 ends in the Godot import hint 'col'"],
	"mesh_name_hint": ["name_suffix", "mesh data turned-convcol ends in the Godot import hint 'convcol'"],
	"material_duplicate": ["materials", "surf_grass.001 has a Blender duplicate suffix"],
	"material_pattern": ["materials", "surf_Grass does not match"],
	"material_mixup": ["materials", "ground_grass in ground uses wall_standard"],
	"material_hint": ["materials", "surf_grass_alpha ends in the Godot material import hint 'alpha'"],
	"ground_no_material": ["materials", "ground_bare has no material"],
	"ground_empty_slot": ["materials", "ground_grass material slot 0 is empty"],
	"transform_unapplied": ["transforms", "ground_road transform is not applied"],
	"transform_outside": ["transforms", "ground_road transform is not applied"],
	"transform_parent": ["transforms", "walls_outer has a parent"],
	"transform_animated": ["transforms", "ground_road is animated"],
	"negative_determinant": ["negative_determinant", "turned_marker has a negative determinant"],
	"empty_display": ["empties", "cp_1 displays as PLAIN_AXES"], "empty_scale": ["empties", "respawn_0 has scale"],
	"empty_scale_outside": ["empties", "respawn_0 has scale"],
	"unknown_key": ["kk_keys", "cp_1 has unknown key kk_colour"],
	"unknown_type": ["kk_keys", "item_box_0 has unknown kk_type 'item_crate'"],
	"exporter_written_key": ["kk_keys", "mover_gate sets kk_keys"],
	"curve_kk_type": ["kk_keys", "route_main is a route curve with kk_type 'checkpoint'"],
	"curve_no_route": ["curves", "route_main is a Course curve without string kk_route_kind"],
	"curve_closed_mismatch": ["curves", "route_main kk_closed is False but its spline is cyclic"],
	"curve_header_type": ["curves", "kk_closed is 'false' (must be a bool)"],
	"curve_two_splines": ["curves", "route_main has 2 splines"],
	"curve_bevel": ["curves", "route_main has bevel, extrude or a bevel object"],
	"curve_filled": ["curves", "route_main evaluates to"],
	"curve_zero_length": ["curves", "route_dot has no length"],
	"curve_vertical": ["curves", "route_up runs vertically at point 0"],
	"curve_name_taken": ["curves", "the generated name route_main_p0003 is taken"],
	"mover_no_animation": ["movers", "mover_still has no animation"],
	"mover_empty_range": ["movers", "mover_gate action frame range 5..5 is empty"],
	"mover_open_loop": ["movers", "mover_gate does not loop"],
	"mover_loop_pos_outside": ["movers", "mover_gate does not loop"],
	"mover_loop_rot_outside": ["movers", "mover_gate does not loop: frames 1 and 49 differ by 0 m"],
	"mover_scaled": ["movers", "mover_gate has scale"],
	"mover_mirrored": ["movers", "mover_gate is mirrored (negative determinant) at frame 25"],
	"mover_parent": ["movers", "mover_gate has a parent (track)"],
	"mover_start_frames": ["movers", "mover actions start on different frames"],
	"no_out_no_track": ["out", "no --out and no single track empty"], "no_out_bad_id": ["out", "no --out and no single track empty"],
	"bad_schema": ["schema", "types must be an object"], "bad_schema_layers": ["schema", "layers lacks visual"],
	"bad_schema_material": ["schema", "patterns.material is missing"],
	"limits_missing": ["limits", "no_such_limits.tres cannot be read"],
	"limit_nonpositive": ["limits", "pose_scale_tol in"],
}

var _blender: String = ""
## Why Blender cannot run (Tools.blender_decision message); "" when it can.
var _missing: String = ""
var _dir: String = ""
var _gen: Dictionary = {}
var _cases: Dictionary[String, Dictionary] = {}


func before(_do_skip := Tools.skip_without_blender(), _skip_reason := "Blender not found and CI is unset (dev machine): see the WARNING line naming the missing blender.exe") -> void:
	var status: Dictionary = Tools.blender_status()
	_blender = status["path"]
	_missing = status["message"]
	if status["policy"] != Tools.BlenderPolicy.RUN:
		return
	_dir = ProjectSettings.globalize_path("%s/%d" % [SCRATCH, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_dir)
	_gen = _blender_run(["--python", _script("make_fixtures.py"), "--", "--out-dir", _dir + "/gen", "--save-blend", _dir + "/blend"], "", BATCH_TIMEOUT_MS)
	var run: Dictionary = _blender_run(["--python", _script("make_fixtures.py"), "--", "--cases", _dir + "/cases"], "", BATCH_TIMEOUT_MS)
	var current: String = ""
	var case_lines: PackedStringArray = PackedStringArray()
	for line: String in run["lines"]:
		if line.begins_with("CASE_BEGIN "):
			current = line.substr(11)
			case_lines = PackedStringArray()
		elif line.begins_with("CASE_END ") and not current.is_empty():
			_cases[current] = {"lines": case_lines, "end": line}
			current = ""
		elif not current.is_empty() and line.begins_with("EXPORT_TRACK "):
			case_lines.append(line)


## Removes this run's scratch folder under user:// (only what this suite made).
func after() -> void:
	if not _dir.is_empty():
		Tools.remove_tree(_dir)


func _script(file: String) -> String:
	return ProjectSettings.globalize_path("res://tools/blender/" + file)


## Runs Blender headless with [param args] after the fixed flags (and [param blend] when given).
func _blender_run(args: PackedStringArray, blend: String = "", timeout_ms: int = RUN_TIMEOUT_MS) -> Dictionary:
	var full: PackedStringArray = ["--background", "--factory-startup", "--python-exit-code", "1"]
	if not blend.is_empty():
		full.append(blend)
	full.append_array(args)
	var run: Dictionary = Tools.run(_blender, full, timeout_ms)
	assert_int(run["code"]).override_failure_message("%s did not run to the end: %s" % [_blender, run["error"]]).is_not_equal(-1)
	return run


func _require_blender() -> bool:
	assert_str(_missing).override_failure_message(_missing).is_empty()
	return _missing.is_empty()


static func _last_export_line(lines: PackedStringArray) -> String:
	var last: String = ""
	for line: String in lines:
		if line.begins_with("EXPORT_TRACK ") or line.begins_with("EXPORTED "):
			last = line
	return last


func _export_cli(blend: String, extra: PackedStringArray, pre: PackedStringArray = PackedStringArray()) -> Dictionary:
	var args: PackedStringArray = pre.duplicate()
	args.append_array(["--python", _script("export_track.py"), "--"])
	args.append_array(extra)
	return _blender_run(args, _dir + "/blend/" + blend + ".blend")


func test_blender_is_the_pinned_5_3() -> void:
	if not _require_blender():
		return
	var run: Dictionary = _blender_run(["--version"])
	assert_int(run["code"]).is_equal(0)
	assert_str("\n".join(run["lines"])).contains("Blender 5.3")


func test_make_fixtures_reproduces_the_committed_fixtures() -> void:
	# Byte for byte except the glTF "generator" line and the manifest's Blender version, so a Blender patch
	# release alone does not fail this test (the BIN chunk and every other JSON byte must match).
	if not _require_blender():
		return
	assert_int(_gen["code"]).is_equal(0)
	var exported: int = 0
	for line: String in _gen["lines"]:
		if line.begins_with("EXPORTED "):
			exported += 1
	assert_int(exported).is_equal(NAMES.size())
	for fixture: String in NAMES:
		var mine: Array = Tools.normalised_glb(FileAccess.get_file_as_bytes(_dir + "/gen/" + fixture + ".glb"))
		var committed: Array = Tools.normalised_glb(FileAccess.get_file_as_bytes("%s/%s.glb" % [FIXTURES, fixture]))
		assert_int(mine.size()).is_equal(2)
		assert_bool(mine == committed).override_failure_message(
				"%s.glb differs from the committed fixture: rerun tools/blender/make_fixtures.py and commit" % fixture).is_true()
	var committed_manifest: String = Tools.normalised_manifest(FileAccess.get_file_as_string(FIXTURES + "/fixtures.json"))
	assert_str(Tools.normalised_manifest(FileAccess.get_file_as_string(_dir + "/gen/fixtures.json"))).is_equal(committed_manifest)


func test_exporter_cli_exports_the_saved_blend_identically() -> void:
	if not _require_blender():
		return
	for fixture: String in ["asymmetric_track", "mover_track"]:
		var out: String = _dir + "/cli/" + fixture + ".glb"
		var stale: String = _dir + "/cli/" + fixture + ".tmp.glb"
		DirAccess.make_dir_recursive_absolute(_dir + "/cli")
		var f: FileAccess = FileAccess.open(stale, FileAccess.WRITE)
		assert_object(f).is_not_null()
		if f != null:
			f.store_string("stale tmp from an earlier crash")
			f.close()
		var run: Dictionary = _export_cli(fixture, ["--out", out])
		assert_int(run["code"]).is_equal(0)
		assert_str(_last_export_line(run["lines"])).is_equal("EXPORTED " + out)
		assert_bool(FileAccess.get_file_as_bytes(out) == FileAccess.get_file_as_bytes("%s/%s.glb" % [FIXTURES, fixture])).override_failure_message(fixture).is_true()
		assert_bool(FileAccess.file_exists(stale)).is_false()


func test_exporter_cli_check_writes_nothing() -> void:
	if not _require_blender():
		return
	var out: String = _dir + "/cli/check.glb"
	var run: Dictionary = _export_cli("asymmetric_track", ["--check", "--out", out])
	assert_int(run["code"]).is_equal(0)
	assert_str(_last_export_line(run["lines"])).is_equal("EXPORT_TRACK RESULT PASS 0 fail(s)")
	assert_bool(FileAccess.file_exists(out)).is_false()
	assert_bool(FileAccess.file_exists(_dir + "/cli/check.tmp.glb")).is_false()


func test_exporter_cli_failing_scene_exits_1_and_writes_nothing() -> void:
	if not _require_blender():
		return
	var out: String = _dir + "/cli/broken.glb"
	var run: Dictionary = _export_cli("asymmetric_track", ["--out", out],
			["--python-expr", "import bpy; bpy.context.scene.unit_settings.scale_length = 0.5"])
	assert_int(run["code"]).is_equal(1)
	assert_str("\n".join(run["lines"])).contains("EXPORT_TRACK FAIL scale_length ")
	assert_str(_last_export_line(run["lines"])).is_equal("EXPORT_TRACK RESULT FAIL 1 fail(s)")
	assert_bool(FileAccess.file_exists(out)).is_false()
	assert_bool(FileAccess.file_exists(_dir + "/cli/broken.tmp.glb")).is_false()


func test_exporter_cli_failed_replace_leaves_no_tmp_and_no_file() -> void:
	if not _require_blender():
		return
	var out: String = _dir + "/cli/replace.glb"
	var inject: String = "import os; os.replace = lambda a, b: (_ for _ in ()).throw(OSError('injected replace failure'))"
	var run: Dictionary = _export_cli("asymmetric_track", ["--out", out], ["--python-expr", inject])
	assert_int(run["code"]).is_equal(1)
	assert_str("\n".join(run["lines"])).contains("EXPORT_TRACK FAIL export cannot replace")
	assert_bool(FileAccess.file_exists(out)).is_false()
	assert_bool(FileAccess.file_exists(_dir + "/cli/replace.tmp.glb")).is_false()


func test_exporter_cli_internal_error_exits_1() -> void:
	if not _require_blender():
		return
	var out: String = _dir + "/cli/internal.glb"
	var inject: String = "import os, sys; sys.path.insert(0, os.environ['%s']); import track_schema; track_schema.full_match = lambda *a: 1 / 0" % Tools.TOOLS_DIR_ENV
	var run: Dictionary = _export_cli("asymmetric_track", ["--out", out], ["--python-expr", inject])
	assert_int(run["code"]).is_equal(1)
	assert_str("\n".join(run["lines"])).contains("EXPORT_TRACK FAIL internal ZeroDivisionError")
	assert_bool(FileAccess.file_exists(out)).is_false()
	assert_bool(FileAccess.file_exists(_dir + "/cli/internal.tmp.glb")).is_false()


func test_exporter_cli_unknown_argument_exits_2() -> void:
	if not _require_blender():
		return
	var run: Dictionary = _export_cli("asymmetric_track", ["--auto-gates", "5"])
	assert_int(run["code"]).is_equal(2)


func test_track_schema_reader_runs_under_blender_python() -> void:
	if not _require_blender():
		return
	var expr: String = "import os, sys; sys.path.insert(0, os.environ['%s']); import track_schema; sys.exit(track_schema.main([]))" % Tools.TOOLS_DIR_ENV
	var run: Dictionary = _blender_run(["--python-expr", expr])
	assert_int(run["code"]).is_equal(0)
	var got: PackedStringArray = PackedStringArray()
	for line: String in run["lines"]:
		if line.contains("=") and not line.begins_with("TRACK_SCHEMA") and not line.contains(" "):
			got.append(line)
	var want: PackedStringArray = Schema.canonical_lines(Schema.load_file())
	assert_array(Array(got)).is_equal(Array(want))
	assert_bool(run["lines"].has("TRACK_SCHEMA OK %d" % want.size())).is_true()


# --- the test scenes ---------------------------------------------------------------------------------

## Each failing case: code 1, nothing written, no tmp, every FAIL line of its one check, one naming the text.
func _assert_cases(cases: Array[String]) -> void:
	if not _require_blender():
		return
	for case: String in cases:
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
		assert_bool(named).override_failure_message("%s: no FAIL %s line contains '%s'" % [case, check, CASE_EXPECT[case][1]]).is_true()


func test_every_case_is_expected_and_ran() -> void:
	if not _require_blender():
		return
	var want: Array[String] = PASS_CASES.duplicate()
	want.append_array(CASE_EXPECT.keys())
	assert_array(_cases.keys()).contains_exactly_in_any_order(want)


func test_passing_cases_export() -> void:
	if not _require_blender():
		return
	for case: String in PASS_CASES:
		assert_str(_cases.get(case, {}).get("end", "")).override_failure_message(case).is_equal("CASE_END %s code=0 wrote=1 tmp=0" % case)
	var text: String = "\n".join(_cases.get("base", {}).get("lines", PackedStringArray()))
	assert_str(text).contains("EXPORT_TRACK PASS scratch _scratch: 1 object(s) skipped")
	assert_str(text).contains("EXPORT_TRACK PASS blender_version 5.3")
	for flag: String in ["use_selection=True", "export_extras=True", "export_animations=False", "export_current_frame=True", "export_yup=True"]:
		assert_str(text).contains(flag)


func test_run_twice_on_one_scene_gives_identical_files() -> void:
	if not _require_blender():
		return
	var first: PackedByteArray = FileAccess.get_file_as_bytes(_dir + "/cases/run_twice_first.glb")
	assert_int(first.size()).is_greater(0)
	assert_bool(first == FileAccess.get_file_as_bytes(_dir + "/cases/run_twice.glb")).is_true()


func test_case_schema() -> void:
	_assert_cases(["bad_schema", "bad_schema_layers", "bad_schema_material"])


func test_case_limits() -> void:
	_assert_cases(["limits_missing", "limit_nonpositive"])


func test_case_out() -> void:
	_assert_cases(["no_out_no_track", "no_out_bad_id"])


func test_case_scale_length() -> void:
	_assert_cases(["scale_length", "unit_system"])


func test_case_collections() -> void:
	_assert_cases(["no_collection", "two_collections", "hidden_object", "excluded_collection"])


func test_case_object_type() -> void:
	_assert_cases(["object_type", "mesh_in_course"])


func test_case_name_suffix() -> void:
	_assert_cases(["name_suffix", "name_suffix_dotted", "mesh_name_hint"])


func test_case_materials() -> void:
	_assert_cases(["material_duplicate", "material_pattern", "material_mixup", "material_hint", "ground_no_material", "ground_empty_slot"])


func test_case_transforms() -> void:
	_assert_cases(["transform_unapplied", "transform_outside", "transform_parent", "transform_animated"])


func test_case_negative_determinant() -> void:
	_assert_cases(["negative_determinant"])


func test_case_empties() -> void:
	_assert_cases(["empty_display", "empty_scale", "empty_scale_outside"])


func test_case_kk_keys() -> void:
	_assert_cases(["unknown_key", "unknown_type", "exporter_written_key", "curve_kk_type"])


func test_case_movers() -> void:
	_assert_cases(["mover_no_animation", "mover_empty_range", "mover_open_loop", "mover_loop_pos_outside",
		"mover_loop_rot_outside", "mover_scaled", "mover_mirrored", "mover_parent", "mover_start_frames"])


func test_case_curves() -> void:
	_assert_cases(["curve_no_route", "curve_closed_mismatch", "curve_header_type", "curve_two_splines", "curve_bevel",
		"curve_filled", "curve_zero_length", "curve_vertical", "curve_name_taken"])


func test_boundary_pairs_pass_inside_and_fail_outside() -> void:
	# identity_tol 1e-5, pose_scale_tol 1e-4, loop_pos_m 0.001, loop_rot_deg 0.1: just inside exports, just
	# outside fails; exactly on the limit (exact float overrides) exports, as the rule is "more than".
	if not _require_blender():
		return
	for pair: Array in [["transform_inside", "transform_outside"], ["empty_scale_inside", "empty_scale_outside"],
			["mover_loop_pos_inside", "mover_loop_pos_outside"], ["mover_loop_rot_inside", "mover_loop_rot_outside"]]:
		assert_str(_cases.get(pair[0], {}).get("end", "")).is_equal("CASE_END %s code=0 wrote=1 tmp=0" % pair[0])
		assert_str(_cases.get(pair[1], {}).get("end", "")).is_equal("CASE_END %s code=1 wrote=0 tmp=0" % pair[1])
	for case: String in ["transform_at_limit", "mover_loop_pos_at_limit"]:
		assert_str(_cases.get(case, {}).get("end", "")).is_equal("CASE_END %s code=0 wrote=1 tmp=0" % case)
