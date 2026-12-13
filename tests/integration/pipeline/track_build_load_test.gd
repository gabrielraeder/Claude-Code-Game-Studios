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
##                         test_ac2_the_check_refuses_an_invalid_track_id_as_a_fail_line
##   AC3 Real tracks       test_ac3_real_test_track_and_castle_builds_loaded_both_ways (retained runs of record,
##                         production/qa/evidence/core-rebuild-story-071/real/); the fresh-clone script is run for
##                         real by fresh_clone_import_test.gd in this suite.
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
		"FAKE_LOAD_OUT", "FAKE_LOAD_RC", "FAKE_LOAD_ROOT", "REAL_GODOT", "REAL_PROJECT"]
const REAL_DIR: String = "res://production/qa/evidence/core-rebuild-story-071/real"
## The stand-in Godot. --import: the canned import output. A run of tools/track_load_check.gd: the canned load
## output and code when FAKE_LOAD_OUT is set, else this Godot on this project with --root=FAKE_LOAD_ROOT. Any
## other run is the preset step.
const FAKE_GODOT: String = """#!/usr/bin/env bash
t=""; load=0
for a in "$@"; do
	case "$a" in
		--import) cat "$FAKE_IMPORT_OUT"; exit 0 ;;
		--track=*) t=${a#--track=} ;;
		res://tools/track_load_check.gd) load=1 ;;
	esac
done
if [ "$load" -eq 0 ]; then echo "TRACK_PRESET WRITTEN stand-in"; exit 0; fi
if [ -n "${FAKE_LOAD_OUT:-}" ]; then cat "$FAKE_LOAD_OUT"; exit "${FAKE_LOAD_RC:-0}"; fi
exec "$REAL_GODOT" --headless --path "$REAL_PROJECT" -s res://tools/track_load_check.gd -- --track="$t" --root="$FAKE_LOAD_ROOT"
"""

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


## Runs track_build.sh test_track --skip-export on the scratch project; returns {code, lines, log (the load log)}.
func _run_build(project: String) -> Dictionary:
	if OS.get_environment("TRACK_PROJECT") != project:
		fail("TRACK_PROJECT is not the scratch project: the script would run on the repository")
		return {"code": -1, "lines": PackedStringArray(), "log": ""}
	assert_str(Tools.console_godot()).is_not_empty()
	var r: Dictionary = Tools.run(Tools.git_bash(), [ProjectSettings.globalize_path(TRACK_BUILD), TF.TRACK_ID, "--skip-export"], SCRIPT_TIMEOUT_MS)
	assert_bool(r["timed_out"]).override_failure_message(str(r["error"])).is_false()
	var log_path: String = project.path_join("logs").path_join(TF.TRACK_ID + ".load.log")
	r["log"] = FileAccess.get_file_as_string(log_path) if FileAccess.file_exists(log_path) else ""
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
	assert_str(lines[0]).starts_with("TRACK_LOAD unmirrored OK ")
	assert_str(lines[1]).starts_with("TRACK_LOAD mirrored OK ")
	assert_str(lines[2]).is_equal("TRACK_LOAD RESULT PASS %s: loads unmirrored and mirrored" % TF.TRACK_ID)


func test_ac1_a_build_whose_package_loads_passes_and_logs_both_loads() -> void:
	var project: String = _build_project(_baked_root())
	var r: Dictionary = _run_build(project)
	assert_str(_one_line(r, 0)).is_equal("TRACK_BUILD RESULT PASS %s: %s%s" % [TF.TRACK_ID, PASS_LINE, LOADS_SUFFIX])
	var load_log: String = r["log"]
	assert_str(load_log).contains("TRACK_LOAD unmirrored OK ")
	assert_str(load_log).contains("TRACK_LOAD mirrored OK ")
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


# --- AC3 -------------------------------------------------------------------------------------------------------

## The retained real runs (README of the story's evidence): tools/track_build.sh test_track and castle_circuit,
## each with the export and a real --import, printed the PASS line with the load suffix, and its load log shows
## both loads OK.
func test_ac3_real_test_track_and_castle_builds_loaded_both_ways() -> void:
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
