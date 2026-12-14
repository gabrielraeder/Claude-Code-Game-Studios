extends GdUnitTestSuite
## Core-rebuild story 071: tools/track_build.sh loads the package it builds (tools/track_load_check.gd, through
## TrackLoader.load_track, unmirrored and mirrored; Course Data AC1, ADR-0005 sections 4 and 6).
##
## Story criteria -> tests:
##   AC1 Load after PASS   test_ac1_the_check_loads_a_good_package_unmirrored_then_mirrored (in process),
##                         test_ac1_a_build_whose_package_loads_passes_and_logs_both_loads (end to end)
##   AC2 Load failure      test_ac2_a_stale_bake_key_package_fails_with_the_loaders_reason,
##                         test_ac2_a_truncated_package_fails_with_the_loaders_reason (end to end, planted packages),
##                         test_ac2_a_mirrored_refusal_fails_the_build,
##                         test_ac2_no_load_result_line_or_a_load_crash_after_pass_fails_the_build (stand-in load),
##                         test_ac2_the_check_refuses_an_invalid_track_id_as_a_fail_line,
##                         test_ac2_only_an_anchored_load_result_line_decides (stand-in load),
##                         test_ac2_the_check_exits_2_on_bad_usage (a child Godot)
##   TD-049 time limit     test_td049_a_hung_import_hits_the_time_limit_and_names_the_step,
##                         test_td049_a_hung_load_hits_the_time_limit_and_names_the_step,
##                         test_td049_a_bad_time_limit_is_bad_usage (stand-in Godot that sleeps)
##   TD-058 time limit     test_td058_a_hung_export_hits_the_time_limit_and_names_the_step (stand-in Blender that sleeps),
##                         test_td058_a_hung_preset_hits_the_time_limit_and_names_the_step (stand-in Godot that sleeps)
##   TD-050 mirror sample  test_td050_the_check_refuses_a_mirrored_flag_over_unmirrored_geometry (in process; the
##                         good-package AC1 test checks the sampled vertex on the mirrored OK line)
##   AC3 Real tracks       test_ac3_retained_real_runs_match_the_current_script_and_the_real_packages_load_both_ways:
##                         the retained runs (production/qa/evidence/core-rebuild-story-071/real/) are the real
##                         export + --import + load; this test binds them to the current tools/track_build.sh (sha256)
##                         and to the current real packages (bake_key), and loads both packages both ways in process
##                         now. The fresh-clone script is run for real by fresh_clone_import_test.gd in this suite.
##
## End to end: track_build.sh runs on a scratch project (TRACK_PROJECT; never this repository, whose import caches
## step 3 deletes) with a stand-in Godot (a bash script): its preset run prints "TRACK_PRESET WRITTEN", its
## --import prints a canned attributed PASS, and its load run either prints canned output or execs THIS Godot on
## this project with tools/track_load_check.gd --root=<a scratch tracks root> holding a package baked by the real
## import code (as track_loader_test.gd bakes it). So the load is the real tool and the real TrackLoader; only the
## export and the --import are stood in (their own tests: track_loader_test.gd).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")
const Loader = preload("res://src/pipeline/track_loader.gd")
const Package = preload("res://src/pipeline/track_package.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Baker = preload("res://src/pipeline/track_baker.gd")
const LoadCheck = preload("res://tools/track_load_check.gd")

const TRACK_BUILD: String = "res://tools/track_build.sh"
## A build whose load runs a real child Godot (project start-up and two loads); no Blender, no --import.
const SCRIPT_TIMEOUT_MS: int = 180000
const VISUAL_FILE: String = "visual_stand_in.scn"
const VISUAL_ROOT: String = "visual_stand_in"
const PASS_LINE: String = "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn"
const LOADS_SUFFIX: String = "; loads unmirrored and mirrored"
## Environment the stand-in Godot reads (beside the script's own: GODOT, TRACK_PROJECT, TRACK_BUILD_LOGS).
const ENVS: PackedStringArray = ["GODOT", "TRACK_PROJECT", "TRACK_BLEND_DIR", "TRACK_BUILD_LOGS", "FAKE_IMPORT_OUT",
		"FAKE_LOAD_OUT", "FAKE_LOAD_RC", "FAKE_LOAD_ROOT", "REAL_GODOT", "REAL_PROJECT", "FAKE_HANG", "FAKE_HANG_S",
		"TRACK_BUILD_TIMEOUT", "BLENDER"]
## TD-049: the stand-in's hang (s) and the build's time limit (s) in the hang tests; the build must return well
## before the hang would have ended.
const HANG_S: int = 60
const LIMIT_S: int = 2
const REAL_DIR: String = "res://production/qa/evidence/core-rebuild-story-071/real"
## The stand-in Godot. --import: the canned import output. A run of tools/track_load_check.gd: the canned load
## output and code when FAKE_LOAD_OUT is set, else this Godot on this project with --root=FAKE_LOAD_ROOT. Any
## other run is the preset step. FAKE_HANG=import|load|preset: that run first sleeps FAKE_HANG_S seconds (TD-049,
## TD-058).
const FAKE_GODOT: String = """#!/usr/bin/env bash
t=""; load=0
for a in "$@"; do
	case "$a" in
		--import) if [ "${FAKE_HANG:-}" = import ]; then sleep "$FAKE_HANG_S"; fi; cat "$FAKE_IMPORT_OUT"; exit 0 ;;
		--track=*) t=${a#--track=} ;;
		res://tools/track_load_check.gd) load=1 ;;
	esac
done
if [ "$load" -eq 0 ]; then
	if [ "${FAKE_HANG:-}" = preset ]; then sleep "$FAKE_HANG_S"; fi
	echo "TRACK_PRESET WRITTEN stand-in"; exit 0
fi
if [ "${FAKE_HANG:-}" = load ]; then sleep "$FAKE_HANG_S"; fi
if [ -n "${FAKE_LOAD_OUT:-}" ]; then cat "$FAKE_LOAD_OUT"; exit "${FAKE_LOAD_RC:-0}"; fi
exec "$REAL_GODOT" --headless --path "$REAL_PROJECT" -s res://tools/track_load_check.gd -- --track="$t" --root="$FAKE_LOAD_ROOT"
"""
## TD-058: the stand-in Blender of the export hang test. FAKE_HANG=export: it first sleeps FAKE_HANG_S seconds; it
## never prints an EXPORTED line, so an export that is not stopped at the limit fails with another reason.
const FAKE_BLENDER: String = """#!/usr/bin/env bash
if [ "${FAKE_HANG:-}" = export ]; then sleep "$FAKE_HANG_S"; fi
echo "EXPORT_TRACK RESULT FAIL 1 fail(s)"; exit 1
"""
## TD-049, TD-058: FAKE_HANG value -> [the step name in the FAIL line, the log file suffix].
const HANG_STEPS: Dictionary = {"export": ["export", ".export.log"], "preset": ["preset", ".preset.log"],
		"import": ["--import", ".import.log"], "load": ["load", ".load.log"]}

var _scratch: String = "user://story071_%d" % OS.get_process_id()
var _case: int = 0
var _env_before: Dictionary = {}


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func before_test() -> void:
	_env_before.clear()
	for env: String in ENVS:
		_env_before[env] = OS.get_environment(env) if OS.has_environment(env) else null


func after_test() -> void:
	for env: String in ENVS:
		var before_value: Variant = _env_before.get(env)
		if before_value == null:
			OS.unset_environment(env)
		else:
			OS.set_environment(env, before_value)


func after() -> void:
	Tools.remove_tree(ProjectSettings.globalize_path(_scratch))


# --- helpers ---------------------------------------------------------------------------------------------------

## A new scratch tracks root holding a passing test_track: the unit fixtures' stand-in .glb, its package baked by
## the real import code, a saved visual scene and a .glb.import remapping to it (track_loader_test.gd's shape).
func _baked_root() -> String:
	_case += 1
	var root: String = _scratch.path_join("root_%d" % _case)
	var dir: String = root.path_join(TF.TRACK_ID)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var source: String = dir.path_join(TF.TRACK_ID + ".glb")
	var bytes: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	_write(source, bytes)
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = source
	ctx[Baker.CTX_SOURCE_BYTES] = bytes
	var out: Dictionary = PostImport.import_track(auto_free(TF.good_scene()), source, ctx)
	assert_object(out["scene"]).override_failure_message("\n".join(out["lines"])).is_not_null()
	var visual: Node3D = Node3D.new()
	visual.name = VISUAL_ROOT
	var packed: PackedScene = PackedScene.new()
	packed.pack(visual)
	visual.free()
	var scn: String = dir.path_join(VISUAL_FILE)
	assert_int(ResourceSaver.save(packed, scn)).is_equal(OK)
	_write(source + Loader.IMPORT_SUFFIX, ("[remap]\n\nimporter=\"scene\"\ntype=\"PackedScene\"\npath=\"%s\"\n" % scn).to_utf8_buffer())
	return root


func _write(path: String, bytes: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _package_of(root: String) -> String:
	return Loader.new(root).package_path(StringName(TF.TRACK_ID))


## A scratch project for track_build.sh: test_track's .glb and a placeholder package (the script checks the file
## exists after the canned PASS; the load reads [param root]'s), the stand-in Godot and the environment. The
## load is real (on [param root]) unless [param load_out] is given. Returns the project folder (absolute).
func _build_project(root: String, load_out: String = "", load_rc: int = 0) -> String:
	_case += 1
	var project: String = ProjectSettings.globalize_path(_scratch.path_join("build_%d" % _case))
	var track_dir: String = project.path_join("assets/tracks/core").path_join(TF.TRACK_ID)
	DirAccess.make_dir_recursive_absolute(track_dir)
	_write(track_dir.path_join(TF.TRACK_ID + ".glb"), TF.GLB_TEXT.to_utf8_buffer())
	_write(track_dir.path_join(TF.TRACK_ID + ".track.res"), "placeholder".to_utf8_buffer())
	var fake: String = project.path_join("fake_godot.sh")
	_write(fake, FAKE_GODOT.to_utf8_buffer())
	var canned: String = project.path_join("import_out.txt")
	_write(canned, ("\u001b[1m[  33% ] reimport | " + TF.TRACK_ID + ".glb\u001b[0m\n" + PASS_LINE + "\n").to_utf8_buffer())
	OS.set_environment("GODOT", fake)
	OS.set_environment("TRACK_PROJECT", project)
	OS.set_environment("TRACK_BUILD_LOGS", project.path_join("logs"))
	OS.set_environment("FAKE_IMPORT_OUT", canned)
	OS.set_environment("REAL_GODOT", Tools.console_godot())
	OS.set_environment("REAL_PROJECT", ProjectSettings.globalize_path("res://"))
	OS.set_environment("FAKE_LOAD_ROOT", root)
	if load_out.is_empty():
		OS.unset_environment("FAKE_LOAD_OUT")
	else:
		var out: String = project.path_join("load_out.txt")
		_write(out, load_out.to_utf8_buffer())
		OS.set_environment("FAKE_LOAD_OUT", out)
		OS.set_environment("FAKE_LOAD_RC", str(load_rc))
	return project


## Runs track_build.sh test_track on the scratch project, with --skip-export unless [param skip_export] is false;
## returns {code, lines, log (the load log)}.
func _run_build(project: String, skip_export: bool = true) -> Dictionary:
	if OS.get_environment("TRACK_PROJECT") != project:
		fail("TRACK_PROJECT is not the scratch project: the script would run on the repository")
		return {"code": -1, "lines": PackedStringArray(), "log": ""}
	assert_str(Tools.console_godot()).is_not_empty()
	if Tools.console_godot().is_empty():
		return {"code": -1, "lines": PackedStringArray(), "log": "", "log_path": ""}  # the assert above failed the test
	var args: PackedStringArray = [ProjectSettings.globalize_path(TRACK_BUILD), TF.TRACK_ID]
	if skip_export:
		args.append("--skip-export")
	var r: Dictionary = Tools.run(Tools.git_bash(), args, SCRIPT_TIMEOUT_MS)
	assert_bool(r["timed_out"]).override_failure_message(str(r["error"])).is_false()
	var log_path: String = project.path_join("logs").path_join(TF.TRACK_ID + ".load.log")
	# CR stripped: Godot's own output in the log is CRLF on Windows.
	r["log"] = FileAccess.get_file_as_string(log_path).replace("\r", "") if FileAccess.file_exists(log_path) else ""
	r["log_path"] = log_path
	return r


## The one stdout line of [param r] with exit [param code]; returns it.
func _one_line(r: Dictionary, code: int) -> String:
	var lines: PackedStringArray = r["lines"]
	var why: String = "\n".join(lines) + "\n--- load log ---\n" + str(r.get("log", ""))
	assert_int(r["code"]).override_failure_message(why).is_equal(code)
	assert_int(lines.size()).override_failure_message(why).is_equal(1)
	return lines[0] if lines.size() == 1 else ""


## A FAIL line naming the load and the load log, with the loader's [param reason] in it.
func _assert_load_fail(r: Dictionary, reason: String) -> void:
	var line: String = _one_line(r, 1)
	assert_str(line).starts_with("TRACK_BUILD RESULT FAIL %s: package does not load (" % TF.TRACK_ID)
	assert_str(line).contains(reason)
	assert_str(line).ends_with("(log %s)" % str(r["log_path"]))


# --- AC1 -------------------------------------------------------------------------------------------------------

func test_ac1_the_check_loads_a_good_package_unmirrored_then_mirrored() -> void:
	var lines: PackedStringArray = LoadCheck.check(StringName(TF.TRACK_ID), Loader.new(_baked_root()))
	assert_int(lines.size()).override_failure_message("\n".join(lines)).is_equal(3)
	assert_str(lines[0]).starts_with("TRACK_LOAD unmirrored OK ").ends_with(", mirrored=false")
	assert_str(lines[1]).starts_with("TRACK_LOAD mirrored OK ").ends_with(", mirrored=true")
	assert_str(lines[1]).contains(", ground vertex ")  # TD-050: the sampled vertex is mirrored geometry
	assert_str(lines[2]).is_equal("TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored" % TF.TRACK_ID)


func test_ac1_a_build_whose_package_loads_passes_and_logs_both_loads() -> void:
	var project: String = _build_project(_baked_root())
	var r: Dictionary = _run_build(project)
	assert_str(_one_line(r, 0)).is_equal("TRACK_BUILD RESULT PASS %s: %s%s" % [TF.TRACK_ID, PASS_LINE, LOADS_SUFFIX])
	var load_log: String = r["log"]
	assert_str(load_log).contains("TRACK_LOAD unmirrored OK ")
	assert_str(load_log).contains(", mirrored=false\n")
	assert_str(load_log).contains("TRACK_LOAD mirrored OK ")
	assert_str(load_log).contains(", mirrored=true\n")
	assert_str(load_log).contains("TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored" % TF.TRACK_ID)
	assert_str(load_log).contains("TRACK_BUILD load exit code 0")


# --- AC2 -------------------------------------------------------------------------------------------------------

## A package made stale after its import: a re-saved copy whose bake_key no longer matches its inputs.
func test_ac2_a_stale_bake_key_package_fails_with_the_loaders_reason() -> void:
	var root: String = _baked_root()
	var pkg: Package = ResourceLoader.load(_package_of(root), "", ResourceLoader.CACHE_MODE_IGNORE) as Package
	pkg.bake_key = "0".repeat(64)
	assert_int(ResourceSaver.save(pkg, _package_of(root))).is_equal(OK)
	var r: Dictionary = _run_build(_build_project(root))
	_assert_load_fail(r, "%s: unmirrored: track %s: stale package " % [TF.TRACK_ID, TF.TRACK_ID])
	assert_str(_one_line(r, 1)).contains("the bake inputs changed since the import")
	assert_str(str(r["log"])).contains("TRACK_LOAD unmirrored REFUSED ")
	assert_str(str(r["log"])).not_contains("TRACK_LOAD mirrored")


## A truncated package (its first half): the loader's ERR_CANT_OPEN reason.
func test_ac2_a_truncated_package_fails_with_the_loaders_reason() -> void:
	var root: String = _baked_root()
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(_package_of(root))
	assert_int(bytes.size()).is_greater(2)
	_write(_package_of(root), bytes.slice(0, floori(bytes.size() / 2.0)))
	var r: Dictionary = _run_build(_build_project(root))
	_assert_load_fail(r, "did not load as a TrackPackage")


## The mirrored load is a load of its own: its refusal fails the build (stand-in load output).
func test_ac2_a_mirrored_refusal_fails_the_build() -> void:
	var out: String = "TRACK_LOAD unmirrored OK x\nTRACK_LOAD mirrored REFUSED x\nTRACK_LOAD RESULT FAIL %s: mirrored: the mirrored query failed\n" % TF.TRACK_ID
	var r: Dictionary = _run_build(_build_project(_baked_root(), out, 1))
	_assert_load_fail(r, "package does not load (%s: mirrored: the mirrored query failed)" % TF.TRACK_ID)


## No anchored RESULT line (a crash, or an indented one), two RESULT lines, a PASS followed by a non-zero exit,
## or a PASS for another track: each is a FAIL (the conservative reading, as for --import).
func test_ac2_no_load_result_line_or_a_load_crash_after_pass_fails_the_build() -> void:
	var root: String = _baked_root()
	var pass_line: String = "TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored\n" % TF.TRACK_ID
	_assert_load_fail(_run_build(_build_project(root, "crashed before any result\n", 139)), "0 TRACK_LOAD RESULT lines")
	_assert_load_fail(_run_build(_build_project(root, "  " + pass_line, 0)), "0 TRACK_LOAD RESULT lines")
	_assert_load_fail(_run_build(_build_project(root, pass_line + pass_line, 0)), "2 TRACK_LOAD RESULT lines")
	_assert_load_fail(_run_build(_build_project(root, pass_line, 3)), "the load check exited 3 after TRACK_LOAD RESULT PASS")
	_assert_load_fail(_run_build(_build_project(root, "TRACK_LOAD RESULT PASS other_track: loads unmirrored and mirrored\n", 0)), "unrecognised load result")


func test_ac2_the_check_refuses_an_invalid_track_id_as_a_fail_line() -> void:
	var lines: PackedStringArray = LoadCheck.check(&"Bad-Id", Loader.new(_baked_root()))
	assert_int(lines.size()).is_equal(2)
	assert_str(lines[1]).starts_with("TRACK_LOAD RESULT FAIL Bad-Id: unmirrored: ")
	assert_str(lines[1]).contains("lowercase letters, digits and _")


## A RESULT text inside another line is no RESULT line: the anchored PASS after it decides (mutant M3).
func test_ac2_only_an_anchored_load_result_line_decides() -> void:
	var out: String = "ERROR: x  TRACK_LOAD RESULT FAIL %s: not a result line\nTRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored\n" % [TF.TRACK_ID, TF.TRACK_ID]
	var r: Dictionary = _run_build(_build_project(_baked_root(), out, 0))
	assert_str(_one_line(r, 0)).is_equal("TRACK_BUILD RESULT PASS %s: %s%s" % [TF.TRACK_ID, PASS_LINE, LOADS_SUFFIX])


## Bad usage of the tool itself (a child Godot on this project): exit 2 and one RESULT FAIL line.
func test_ac2_the_check_exits_2_on_bad_usage() -> void:
	assert_str(Tools.console_godot()).is_not_empty()
	if Tools.console_godot().is_empty():
		return  # no console Godot to run as a child: the assert above already failed the test
	var base: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tools/track_load_check.gd", "--"]
	for case_args: Array in [[["--bogus=1"], "TRACK_LOAD RESULT FAIL : unknown argument --bogus=1"], [[], "TRACK_LOAD RESULT FAIL : no track id"]]:
		var args: PackedStringArray = base.duplicate()
		args.append_array(PackedStringArray(case_args[0]))
		var r: Dictionary = Tools.run(Tools.console_godot(), args, SCRIPT_TIMEOUT_MS)
		var lines: PackedStringArray = r["lines"]
		assert_int(r["code"]).override_failure_message("\n".join(lines)).is_equal(2)
		var results: Array = Array(lines).filter(func(l: String) -> bool: return l.begins_with("TRACK_LOAD RESULT "))
		assert_array(results).override_failure_message("\n".join(lines)).has_size(1)
		assert_str(str(results[0]) if results.size() == 1 else "").starts_with(case_args[1])


# --- TD-049: the time limit ------------------------------------------------------------------------------------

## TD-049: a hung --import is stopped at TRACK_BUILD_TIMEOUT; the FAIL line names the step and the build returns
## long before the stand-in's hang ends.
func test_td049_a_hung_import_hits_the_time_limit_and_names_the_step() -> void:
	_assert_hang_stopped("import")


## TD-049: the load step shares the limit and is stopped the same way.
func test_td049_a_hung_load_hits_the_time_limit_and_names_the_step() -> void:
	_assert_hang_stopped("load")


## TD-058: a hung Blender export is stopped the same way (the limit starts with the export).
func test_td058_a_hung_export_hits_the_time_limit_and_names_the_step() -> void:
	_assert_hang_stopped("export")


## TD-058: a hung preset run is stopped the same way (with --skip-export the limit starts with the preset).
func test_td058_a_hung_preset_hits_the_time_limit_and_names_the_step() -> void:
	_assert_hang_stopped("preset")


## TD-049: a time limit that is not a whole number of seconds above 0 is bad usage (exit 2), before any step runs.
func test_td049_a_bad_time_limit_is_bad_usage() -> void:
	for bad: String in ["abc", "0", "-5"]:
		_build_project(_scratch, "TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored\n" % TF.TRACK_ID)
		OS.set_environment("TRACK_BUILD_TIMEOUT", bad)
		var line: String = _one_line(_run_build(OS.get_environment("TRACK_PROJECT")), 2)
		assert_str(line).is_equal("TRACK_BUILD RESULT FAIL %s: TRACK_BUILD_TIMEOUT is '%s', need a whole number of seconds above 0" % [TF.TRACK_ID, bad])


## A build whose [param hang] run (a HANG_STEPS key) sleeps HANG_S under a LIMIT_S limit fails naming its step.
## The export hang runs the export step (a stand-in Blender and an empty placeholder <id>.blend in the scratch
## project); the others use --skip-export.
func _assert_hang_stopped(hang: String) -> void:
	# Arrange: a canned load PASS (the hang, not the load, must decide), the stand-in hanging in one step
	var step: String = str(HANG_STEPS[hang][0])
	var project: String = _build_project(_scratch, "TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored\n" % TF.TRACK_ID)
	var with_export: bool = hang == "export"
	if with_export:
		var blends: String = project.path_join("blends")
		DirAccess.make_dir_recursive_absolute(blends)
		_write(blends.path_join(TF.TRACK_ID + ".blend"), PackedByteArray())
		var blender: String = project.path_join("fake_blender.sh")
		_write(blender, FAKE_BLENDER.to_utf8_buffer())
		OS.set_environment("BLENDER", blender)
		OS.set_environment("TRACK_BLEND_DIR", blends)
	OS.set_environment("FAKE_HANG", hang)
	OS.set_environment("FAKE_HANG_S", str(HANG_S))
	OS.set_environment("TRACK_BUILD_TIMEOUT", str(LIMIT_S))
	# Act
	var started_ms: int = Time.get_ticks_msec()
	var r: Dictionary = _run_build(project, not with_export)
	var elapsed_ms: int = Time.get_ticks_msec() - started_ms
	# Assert
	var log_path: String = project.path_join("logs").path_join(TF.TRACK_ID + str(HANG_STEPS[hang][1]))
	var line: String = _one_line(r, 1)
	assert_str(line).is_equal("TRACK_BUILD RESULT FAIL %s: the %s step hit the time limit of %d s (TRACK_BUILD_TIMEOUT; log %s)" % [TF.TRACK_ID, step, LIMIT_S, log_path])
	assert_int(elapsed_ms).override_failure_message("the build took %d ms: the hung step was not stopped at the limit" % elapsed_ms).is_less(HANG_S * 500)
	assert_str(FileAccess.get_file_as_string(log_path)).contains("TRACK_BUILD %s stopped at the time limit of %d s" % [step, LIMIT_S])


# --- TD-050: the mirror sample ---------------------------------------------------------------------------------

## TD-050's flag-only loader: the real load, always unmirrored, with the asked-for flag written over it (the shape
## of a mirrored load that only echoes the argument).
class FlagOnlyLoader extends "res://src/pipeline/track_loader.gd":
	func load_track(track_id: StringName, mirrored: bool, out: LoadedTrack) -> Error:
		var err: Error = super(track_id, false, out)
		out.mirrored = mirrored
		return err


## TD-050: the mirrored flag over unmirrored geometry is refused, naming the sampled ground vertex.
func test_td050_the_check_refuses_a_mirrored_flag_over_unmirrored_geometry() -> void:
	# Arrange
	var loader: FlagOnlyLoader = FlagOnlyLoader.new(_baked_root())
	# Act
	var lines: PackedStringArray = LoadCheck.check(StringName(TF.TRACK_ID), loader)
	# Assert
	assert_int(lines.size()).override_failure_message("\n".join(lines)).is_equal(3)
	assert_str(lines[0]).starts_with("TRACK_LOAD unmirrored OK ")
	assert_str(lines[1] if lines.size() > 1 else "").starts_with("TRACK_LOAD mirrored REFUSED ").contains(", not its mirror ")
	assert_str(lines[lines.size() - 1]).starts_with("TRACK_LOAD RESULT FAIL %s: mirrored: ground vertex " % TF.TRACK_ID)


# --- AC3 -------------------------------------------------------------------------------------------------------

## AC3, honestly labelled: the real runs (Blender export, real --import, the load) are retained evidence, not run
## here. This test fails when that evidence no longer describes the current code or packages:
## [br]- the retained runs printed PASS with the load suffix, exit 0, and both loads OK;
## [br]- they were made with the current tools/track_build.sh (sha256 of its LF text, recorded by gates.sh in
##   real/track_build_sh.sha256);
## [br]- each current real package (read with CACHE_MODE_IGNORE) has the bake_key the retained load logged;
## [br]- loading each real package now, through the same tool code in process, gives the retained OK lines.
## A missing real package (not imported) is a failure: run tools/track_build.sh <id>.
func test_ac3_retained_real_runs_match_the_current_script_and_the_real_packages_load_both_ways() -> void:
	var recorded: String = FileAccess.get_file_as_string(REAL_DIR.path_join("track_build_sh.sha256")).left(64)
	var current: String = FileAccess.get_file_as_string(TRACK_BUILD).replace("\r", "").sha256_text()
	assert_str(current).override_failure_message("tools/track_build.sh changed since the retained real runs (recorded %s): re-run gates.sh real" % recorded).is_equal(recorded)
	var key_re: RegEx = RegEx.create_from_string("bake_key ([0-9a-f]{16})")
	for id: String in ["test_track", "castle_circuit"]:
		var build: String = FileAccess.get_file_as_string(REAL_DIR.path_join("track_build_%s.txt" % id))
		assert_str(build).override_failure_message("no retained run for %s" % id).contains("TRACK_BUILD RESULT PASS %s: TRACK_IMPORT RESULT PASS " % id)
		assert_str(build).contains(LOADS_SUFFIX)
		assert_str(build).contains("exit 0")
		var load_log: String = FileAccess.get_file_as_string(REAL_DIR.path_join("%s.load.txt" % id))
		assert_str(load_log).contains("TRACK_LOAD unmirrored OK res://assets/tracks/core/%s/%s.track.res" % [id, id])
		assert_str(load_log).contains("TRACK_LOAD mirrored OK res://assets/tracks/core/%s/%s.track.res" % [id, id])
		assert_str(load_log).contains("TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored" % id)
		assert_str(load_log).contains("TRACK_BUILD load exit code 0")
		var pkg_path: String = Loader.new().package_path(StringName(id))
		assert_bool(ResourceLoader.exists(pkg_path)).override_failure_message("%s is not imported: run tools/track_build.sh %s" % [pkg_path, id]).is_true()
		if not ResourceLoader.exists(pkg_path):
			continue
		var pkg: Package = ResourceLoader.load(pkg_path, "", ResourceLoader.CACHE_MODE_IGNORE) as Package
		assert_object(pkg).is_not_null()
		var logged: RegExMatch = key_re.search(load_log)
		assert_object(logged).override_failure_message("no bake_key in the retained %s load log" % id).is_not_null()
		if pkg == null or logged == null:
			continue
		assert_str(pkg.bake_key.left(16)).override_failure_message("%s: the package's bake_key differs from the retained run's" % id).is_equal(logged.get_string(1))
		var now: PackedStringArray = LoadCheck.check(StringName(id), Loader.new())
		var retained: PackedStringArray = PackedStringArray(Array(load_log.replace("\r", "").split("\n")).filter(func(l: String) -> bool: return l.begins_with("TRACK_LOAD ")))
		assert_array(Array(now)).is_equal(Array(retained))
