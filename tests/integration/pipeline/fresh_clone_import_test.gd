extends GdUnitTestSuite
## Core-rebuild story 041: the fresh-clone first import (ADR-0005 NV-15) and story 039's import guards, run for
## real: tools/ci/fresh_clone_import.sh --guards on a clean copy of this project (no .godot, no *.track.res),
## with this Godot as the importer. Plus the committed test track and the CI workflow.
##
## Story criteria -> tests:
##   NV-15        test_one_import_on_a_clean_copy_bakes_the_test_track_and_the_loader_loads_it,
##                test_a_project_imported_before_is_refused_as_not_clean,
##                test_a_stray_package_under_assets_is_refused_as_not_clean,
##                test_a_package_under_prototypes_does_not_make_the_project_unclean (these two run no import),
##                test_ci_workflow_runs_the_fresh_clone_script_on_a_fresh_checkout
##                (the real clone run and the CI-side deviation are retained evidence:
##                production/qa/evidence/core-rebuild-story-041/nv15/)
##   Test track   test_test_track_is_committed_with_its_blend_and_preset, test_baked_packages_stay_out_of_git
##                (its track_build run, the drive and the screenshot: evidence authoring/ and drive/)
##   039 guards   test_a_plain_second_import_does_not_reimport_the_baked_track (no import cycle),
##                test_a_changed_glb_leaves_a_stale_package_the_loader_refuses (stale package),
##                test_a_failing_track_writes_no_package_and_prints_result_fail (failing fixture, no package),
##                test_a_refused_reimport_removes_the_old_package (NV-5)
##   Loop time    retained evidence only (authoring/timing.txt): a time on the owner's PC is not a test.
##
## One copy and one script run serve the whole suite (before()): three --import passes take minutes. The copy
## takes only what an import needs (COPY_PATHS) from the working tree, so the suite tests the files on disk.
## The whole-run verdict is the last test: gdUnit stops a suite at its first failing test, so each specific test
## comes first and a mutant is reported by the test that names what it breaks.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")

const SCRIPT: String = "res://tools/ci/fresh_clone_import.sh"
const WORKFLOW: String = "res://.github/workflows/fresh-clone-import.yml"
const TRACK_ID: String = "test_track"
## The one line tools/build_native.sh ensure_extension_list() seeds into .godot/extension_list.cfg.
const EXTENSION_LIST_SEED: String = "res://addons/dogworks_core/dogworks_core.gdextension"
const GLB: String = "res://assets/tracks/core/test_track/test_track.glb"
const BLEND: String = "res://art_src/tracks/test_track.blend"
const ART_GDIGNORE: String = "res://art_src/.gdignore"
const POST_IMPORT: String = "res://src/pipeline/track_post_import.gd"
const GITIGNORE: String = "res://.gitignore"
## What an import of the test track needs, plus the failing fixture the guards use (only test_track: another
## story's track in progress under assets/tracks/core must not decide this suite).
const COPY_PATHS: PackedStringArray = ["project.godot", "src", "assets/data", "assets/tracks/core/test_track", "tools",
	"addons/dogworks_core", "tests/integration/pipeline/fixtures/failing_unknown_surface.glb"]
## The copy step (a helper script: a shell one-liner passed through OS.execute_with_pipe loses its quotes on Windows).
const COPY_SCRIPT: String = "res://tests/integration/pipeline/fresh_clone_copy.sh"
## Three --import passes of a small project plus helpers; generous, the script has its own timeouts.
const RUN_TIMEOUT_MS: int = 2400000
const COPY_TIMEOUT_MS: int = 300000
const ENVS: PackedStringArray = ["GODOT", "FRESH_CLONE_LOGS"]

## A package a clean clone must not have (case 1) and one in a nested prototype project Godot does not scan (case 2).
const STRAY_PACKAGE: String = "assets/tracks/core/test_track/test_track.track.res"
const PROTOTYPE_PACKAGE: String = "prototypes/spike/assets/tracks/core/spike/spike.track.res"
## The clean check runs no Godot; the script's own refusal comes in well under this.
const CLEAN_CHECK_TIMEOUT_MS: int = 60000
## Story 039's four guards (no_import_cycle counts once per baked track; the suite copies one track).
const GUARD_CHECKS: int = 4

var _scratch: String = ""
var _godot: String = ""
var _run: Dictionary = {}
var _rerun: Dictionary = {}


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	_godot = Tools.console_godot()
	assert_str(_godot).override_failure_message("run the tests with the console Godot (%s has no _console.exe sibling)" % OS.get_executable_path()).is_not_empty()
	_scratch = ProjectSettings.globalize_path("user://fresh_clone_test_%d" % OS.get_process_id())
	Tools.remove_tree(_scratch)
	var project: String = _scratch.path_join("project")
	var args: PackedStringArray = [ProjectSettings.globalize_path(COPY_SCRIPT), project, ProjectSettings.globalize_path("res://")]
	args.append_array(COPY_PATHS)
	var copy: Dictionary = Tools.run(Tools.git_bash(), args, COPY_TIMEOUT_MS)
	assert_int(copy["code"]).override_failure_message("copy failed: %s %s" % [copy["error"], "\n".join(copy["lines"])]).is_equal(0)
	_run = _script(PackedStringArray(["--guards", project]), _scratch.path_join("logs"))
	_rerun = _script(PackedStringArray([project]), _scratch.path_join("logs_rerun"))


func after() -> void:
	if not _scratch.is_empty():
		Tools.remove_tree(_scratch)


## Runs the script with this Godot as GODOT and logs in [param logs]; restores the environment.
func _script(args: PackedStringArray, logs: String) -> Dictionary:
	var saved: Dictionary = {}
	for env: String in ENVS:
		saved[env] = OS.get_environment(env) if OS.has_environment(env) else null
	OS.set_environment("GODOT", _godot)
	OS.set_environment("FRESH_CLONE_LOGS", logs)
	var full: PackedStringArray = [ProjectSettings.globalize_path(SCRIPT)]
	full.append_array(args)
	var r: Dictionary = Tools.run(Tools.git_bash(), full, RUN_TIMEOUT_MS)
	for env: String in ENVS:
		if saved[env] == null:
			OS.unset_environment(env)
		else:
			OS.set_environment(env, saved[env])
	return r


## The first stdout line of [param r] that starts with [param prefix], or "".
static func _line(r: Dictionary, prefix: String) -> String:
	for l: String in r.get("lines", PackedStringArray()):
		if l.begins_with(prefix):
			return l
	return ""


## How many stdout lines of [param r] start with [param prefix].
static func _count(r: Dictionary, prefix: String) -> int:
	var n: int = 0
	for l: String in r.get("lines", PackedStringArray()):
		if l.begins_with(prefix):
			n += 1
	return n


func _why(r: Dictionary) -> String:
	return "script output:\n%s\n%s" % ["\n".join(r.get("lines", PackedStringArray())), r.get("error", "")]


# --- NV-15 ---------------------------------------------------------------------------------------------------

func test_one_import_on_a_clean_copy_bakes_the_test_track_and_the_loader_loads_it() -> void:
	assert_bool(_run.get("timed_out", true)).override_failure_message(_why(_run)).is_false()
	assert_str(_line(_run, "FRESH_CLONE STATE ")).override_failure_message(_why(_run)).is_equal("FRESH_CLONE STATE no .godot")
	# The track verdict comes from the first and only --import before it.
	assert_int(_count(_run, "FRESH_CLONE IMPORT import_1_first ")).override_failure_message(_why(_run)).is_equal(1)
	assert_str(_line(_run, "FRESH_CLONE IMPORT ")).override_failure_message(_why(_run)).is_equal("FRESH_CLONE IMPORT import_1_first exit 0")
	assert_str(_line(_run, "FRESH_CLONE TRACK %s " % TRACK_ID)).override_failure_message(_why(_run)) \
		.starts_with("FRESH_CLONE TRACK %s PASS TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed" % TRACK_ID)
	assert_str(_line(_run, "FRESH_CLONE LOAD %s " % TRACK_ID)).override_failure_message(_why(_run)) \
		.is_equal("FRESH_CLONE LOAD %s OK visual=yes" % TRACK_ID)


func test_a_project_imported_before_is_refused_as_not_clean() -> void:
	assert_str(_line(_rerun, "FRESH_CLONE RESULT ")).override_failure_message(_why(_rerun)) \
		.starts_with("FRESH_CLONE RESULT FAIL not a clean clone")
	assert_int(_rerun.get("code", -1)).override_failure_message(_why(_rerun)).is_equal(1)
	assert_int(_count(_rerun, "FRESH_CLONE IMPORT ")).override_failure_message(_why(_rerun)).is_equal(0)


## A minimal project (project.godot and [param extra], an empty file) for the clean check alone: it has no committed
## track, so the script stops before any --import whatever the clean check decides.
func _clean_check_project(name: String, extra: String) -> String:
	var dir: String = _scratch.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir.path_join(extra.get_base_dir()))
	var godot_file: FileAccess = FileAccess.open(dir.path_join("project.godot"), FileAccess.WRITE)
	godot_file.store_string("config_version=5
")
	godot_file.close()
	FileAccess.open(dir.path_join(extra), FileAccess.WRITE).close()
	return dir


func test_a_stray_package_under_assets_is_refused_as_not_clean() -> void:
	var dir: String = _clean_check_project("stray_package", STRAY_PACKAGE)
	var r: Dictionary = _script(PackedStringArray([dir]), _scratch.path_join("logs_stray"))
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).starts_with("FRESH_CLONE RESULT FAIL not a clean clone: ")
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).contains(STRAY_PACKAGE)
	assert_int(r.get("code", -1)).override_failure_message(_why(r)).is_equal(1)
	assert_int(_count(r, "FRESH_CLONE IMPORT ")).override_failure_message(_why(r)).is_equal(0)


func test_a_package_under_prototypes_does_not_make_the_project_unclean() -> void:
	var dir: String = _clean_check_project("prototype_package", PROTOTYPE_PACKAGE)
	var r: Dictionary = _script(PackedStringArray([dir]), _scratch.path_join("logs_prototype"))
	assert_str(_line(r, "FRESH_CLONE STATE ")).override_failure_message(_why(r)).is_equal("FRESH_CLONE STATE no .godot")
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).starts_with("FRESH_CLONE RESULT FAIL no committed track")
	assert_int(_count(r, "FRESH_CLONE IMPORT ")).override_failure_message(_why(r)).is_equal(0)


## A project as GitHub's runner leaves it: tools/build_native.sh ran in the checkout and seeded
## .godot/extension_list.cfg (its 4.8-beta3 first-import workaround). Holding exactly that seed line is still clean
## (the first GitHub run, 2026-12-11, was refused here); [param content] is what the file holds.
func _extension_list_project(name: String, content: String) -> String:
	var dir: String = _clean_check_project(name, PROTOTYPE_PACKAGE)
	DirAccess.make_dir_recursive_absolute(dir.path_join(".godot"))
	var f: FileAccess = FileAccess.open(dir.path_join(".godot/extension_list.cfg"), FileAccess.WRITE)
	f.store_string(content)
	f.close()
	return dir


func test_extension_list_seeded_by_the_native_build_does_not_make_the_project_unclean() -> void:
	var dir: String = _extension_list_project("ext_list_seed", EXTENSION_LIST_SEED + "\n")
	var r: Dictionary = _script(PackedStringArray([dir]), _scratch.path_join("logs_ext_seed"))
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).starts_with("FRESH_CLONE RESULT FAIL no committed track")
	assert_int(_count(r, "FRESH_CLONE IMPORT ")).override_failure_message(_why(r)).is_equal(0)


func test_extension_list_with_other_content_is_refused_as_not_clean() -> void:
	var dir: String = _extension_list_project("ext_list_other", EXTENSION_LIST_SEED + "\nres://addons/other/other.gdextension\n")
	var r: Dictionary = _script(PackedStringArray([dir]), _scratch.path_join("logs_ext_other"))
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).starts_with("FRESH_CLONE RESULT FAIL not a clean clone: ")
	assert_str(_line(r, "FRESH_CLONE RESULT ")).override_failure_message(_why(r)).contains("extension_list.cfg")
	assert_int(_count(r, "FRESH_CLONE IMPORT ")).override_failure_message(_why(r)).is_equal(0)


## A text check against drift only: it proves the workflow names the checkout, the native build and this script in
## that order, not that the workflow runs (it has not run on GitHub; story 041 evidence README).
func test_ci_workflow_runs_the_fresh_clone_script_on_a_fresh_checkout() -> void:
	var text: String = FileAccess.get_file_as_string(WORKFLOW)
	assert_str(text).contains("actions/checkout@")
	assert_str(text).contains("bash tools/build_native.sh")
	assert_str(text).contains("bash tools/ci/fresh_clone_import.sh --guards")
	# The native core is built before the import, the import before the logs are kept.
	assert_int(text.find("tools/build_native.sh")).is_less(text.find("tools/ci/fresh_clone_import.sh --guards"))


# --- the test track --------------------------------------------------------------------------------------------

func test_test_track_is_committed_with_its_blend_and_preset() -> void:
	assert_bool(FileAccess.file_exists(BLEND)).override_failure_message("no %s" % BLEND).is_true()
	assert_bool(FileAccess.file_exists(ART_GDIGNORE)).override_failure_message("NV-1: no %s" % ART_GDIGNORE).is_true()
	assert_bool(FileAccess.file_exists(GLB)).override_failure_message("no %s" % GLB).is_true()
	var preset: String = FileAccess.get_file_as_string(GLB + ".import")
	assert_str(preset).contains("import_script/path=\"%s\"" % POST_IMPORT)


func test_baked_packages_stay_out_of_git() -> void:
	var lines: PackedStringArray = FileAccess.get_file_as_string(GITIGNORE).replace("\r", "").split("\n")
	assert_bool(lines.has("*.track.res")).is_true()


# --- story 039's import guards -----------------------------------------------------------------------------------

func test_a_plain_second_import_does_not_reimport_the_baked_track() -> void:
	assert_str(_line(_run, "FRESH_CLONE GUARD no_import_cycle ")).override_failure_message(_why(_run)) \
		.starts_with("FRESH_CLONE GUARD no_import_cycle PASS %s: not reimported" % TRACK_ID)


func test_a_changed_glb_leaves_a_stale_package_the_loader_refuses() -> void:
	assert_str(_line(_run, "FRESH_CLONE GUARD stale_package_refused ")).override_failure_message(_why(_run)) \
		.starts_with("FRESH_CLONE GUARD stale_package_refused PASS FRESH_CLONE LOAD %s REFUSED" % TRACK_ID)


func test_a_failing_track_writes_no_package_and_prints_result_fail() -> void:
	assert_str(_line(_run, "FRESH_CLONE GUARD failing_fixture_writes_no_package ")).override_failure_message(_why(_run)) \
		.starts_with("FRESH_CLONE GUARD failing_fixture_writes_no_package PASS TRACK_IMPORT RESULT FAIL")


func test_a_refused_reimport_removes_the_old_package() -> void:
	assert_str(_line(_run, "FRESH_CLONE GUARD refused_reimport_removes_package ")).override_failure_message(_why(_run)) \
		.starts_with("FRESH_CLONE GUARD refused_reimport_removes_package PASS %s: TRACK_IMPORT RESULT FAIL" % TRACK_ID)


## LP1: the guards undo their changes: the replaced test track .glb is back byte for byte and the failing track
## folder they added is gone.
func test_the_guards_put_the_track_back_and_remove_the_failing_track() -> void:
	var project: String = _scratch.path_join("project")
	var copied: PackedByteArray = FileAccess.get_file_as_bytes(project.path_join(GLB.trim_prefix("res://")))
	assert_bool(copied == FileAccess.get_file_as_bytes(GLB)).override_failure_message("the test track .glb was not put back
" + _why(_run)).is_true()
	assert_bool(DirAccess.dir_exists_absolute(project.path_join("assets/tracks/core/failing_unknown_surface"))) 		.override_failure_message("the failing track folder is still there
" + _why(_run)).is_false()


# --- the whole run (last: see the header) ------------------------------------------------------------------------

func test_the_whole_run_passes_with_every_guard() -> void:
	var passes: int = 0
	for l: String in _run.get("lines", PackedStringArray()):
		var words: PackedStringArray = l.split(" ")
		if l.begins_with("FRESH_CLONE GUARD ") and words.size() > 3 and words[3] == "PASS":
			passes += 1
	assert_int(passes).override_failure_message(_why(_run)).is_equal(GUARD_CHECKS)
	assert_str(_line(_run, "FRESH_CLONE RESULT ")).override_failure_message(_why(_run)) 		.starts_with("FRESH_CLONE RESULT PASS 1 track(s) baked by one --import and loaded; %d guard checks pass" % passes)
	assert_int(_count(_run, "FRESH_CLONE RESTORE ")).override_failure_message(_why(_run)).is_equal(0)
	assert_int(_run.get("code", -1)).override_failure_message(_why(_run)).is_equal(0)
