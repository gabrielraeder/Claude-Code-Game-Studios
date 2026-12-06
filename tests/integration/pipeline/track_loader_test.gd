extends GdUnitTestSuite
## Core-rebuild story 040: TrackLoader (src/pipeline/track_loader.gd, loaded_track.gd) and tools/track_build.sh.
##
## Story criteria -> tests:
##   Loader          test_unmirrored_load_builds_a_checked_query_from_the_package_data,
##                   test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged,
##                   test_visual_root_is_mirrored_with_negative_x_scale, test_load_disposes_the_previous_track
##   Stale and failed test_changed_glb_is_refused_as_stale_with_a_named_reason,
##                   test_changed_bake_key_is_refused_as_stale, test_wrong_schema_is_refused,
##                   test_missing_package_is_not_imported_with_a_reimport_message,
##                   test_dangling_import_with_a_missing_scene_is_not_imported,
##                   test_failing_fixture_writes_no_package_and_prints_result_fail (the import code on the
##                   committed failing fixture; the headless --import run is retained evidence,
##                   production/qa/evidence/core-rebuild-story-040/track_build/)
##   One command     test_track_build_* (the script's usage, export and decision paths, with a stand-in Godot that
##                   prints canned --import output, so the anchored RESULT line rule is tested without an import;
##                   the real Blender export and --import runs are retained evidence, track_build/)
##
## Every track is baked into its own scratch folder under user:// (a new path per test, so the resource cache
## never mixes two tests); the .glb is the unit fixtures' stand-in bytes, and the visual scene is a small saved
## scene that a hand-written .glb.import remaps to (the importer is not run here).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")
const Loader = preload("res://src/pipeline/track_loader.gd")
const Loaded = preload("res://src/pipeline/loaded_track.gd")
const Package = preload("res://src/pipeline/track_package.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")

## The committed failing fixture and its manifest (story 037).
const FIXTURES_DIR: String = "res://tests/integration/pipeline/fixtures"
const FAILING_ID: String = "failing_unknown_surface"
## The visual scene the hand-written .glb.import remaps to, and its root's name.
const VISUAL_FILE: String = "visual_stand_in.scn"
const VISUAL_ROOT: String = "visual_stand_in"
## tools/track_build.sh and the time it may take without Blender or a real Godot.
const TRACK_BUILD: String = "res://tools/track_build.sh"
const SCRIPT_TIMEOUT_MS: int = 60000
## Environment variables the stand-in Godot reads (the canned --import output file).
const FAKE_OUT_ENV: String = "FAKE_GODOT_IMPORT_OUT"
const BUILD_ENVS: PackedStringArray = ["GODOT", "TRACK_PROJECT", "TRACK_BLEND_DIR", "TRACK_BUILD_LOGS", "BLENDER", "FAKE_GODOT_IMPORT_OUT"]

var _scratch: String = "user://story040_%d" % OS.get_process_id()
var _case: int = 0
var _tracks: Array[Loaded] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for t: Loaded in _tracks:
		t.dispose()
	_tracks.clear()
	for env: String in BUILD_ENVS:
		OS.unset_environment(env)


func after() -> void:
	Tools.remove_tree(ProjectSettings.globalize_path(_scratch))


# --- helpers ---------------------------------------------------------------------------------------------------

## A new tracks folder holding a passing test_track: the stand-in .glb, its package (the real import code),
## a saved visual scene and a .glb.import remapping to it. Returns the folder.
func _baked_root() -> String:
	_case += 1
	var root: String = _scratch.path_join("case_%d" % _case)
	var dir: String = root.path_join(TF.TRACK_ID)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var source: String = dir.path_join(TF.TRACK_ID + ".glb")
	_write(source, TF.GLB_TEXT.to_utf8_buffer())
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = source
	var out: Dictionary = PostImport.import_track(auto_free(TF.good_scene()), source, ctx)
	assert_object(out["scene"]).override_failure_message("\n".join(out["lines"])).is_not_null()
	var visual: Node3D = Node3D.new()
	visual.name = VISUAL_ROOT
	var packed: PackedScene = PackedScene.new()
	packed.pack(visual)
	visual.free()
	var scn: String = dir.path_join(VISUAL_FILE)
	assert_int(ResourceSaver.save(packed, scn)).is_equal(OK)
	_write_import(source, scn)
	return root


func _write(path: String, bytes: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _write_import(source: String, remap: String) -> void:
	_write(source + Loader.IMPORT_SUFFIX, ("[remap]\n\nimporter=\"scene\"\ntype=\"PackedScene\"\npath=\"%s\"\n" % remap).to_utf8_buffer())


## Re-saves the package of [param root] with [param field] set to [param value] (read with the cache ignored, so
## no cached copy is touched).
func _resave_package(root: String, field: StringName, value: Variant) -> void:
	var path: String = Loader.new(root).package_path(StringName(TF.TRACK_ID))
	var pkg: Package = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Package
	pkg.set(field, value)
	assert_int(ResourceSaver.save(pkg, path)).is_equal(OK)


func _load(root: String, mirrored: bool) -> Array:
	var out: Loaded = Loaded.new()
	_tracks.append(out)
	var err: Error = Loader.new(root).load_track(StringName(TF.TRACK_ID), mirrored, out)
	return [err, out]


# --- Loader ----------------------------------------------------------------------------------------------------

func test_unmirrored_load_builds_a_checked_query_from_the_package_data() -> void:
	var root: String = _baked_root()
	var r: Array = _load(root, false)
	var out: Loaded = r[1]
	assert_int(r[0]).override_failure_message(out.problem).is_equal(OK)
	assert_str(out.problem).is_empty()
	assert_object(out.query).is_not_null()
	assert_object(out.package).is_not_null()
	assert_bool(is_same(out.collision, out.package.collision)).is_true()
	assert_bool(is_same(out.course, out.package.course)).is_true()
	assert_bool(out.mirrored).is_false()
	assert_str(out.source_glb).is_equal(root.path_join(TF.TRACK_ID).path_join(TF.TRACK_ID + ".glb"))
	assert_object(out.visual).is_not_null()


func test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged() -> void:
	var root: String = _baked_root()
	var path: String = Loader.new(root).package_path(StringName(TF.TRACK_ID))
	var cached: Package = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE) as Package
	var before_collision: PackedByteArray = var_to_bytes(_collision_fields(cached.collision))
	var before_course: PackedByteArray = var_to_bytes(_course_fields(cached.course))
	var r: Array = _load(root, true)
	var out: Loaded = r[1]
	assert_int(r[0]).override_failure_message(out.problem).is_equal(OK)
	assert_bool(out.mirrored).is_true()
	assert_object(out.query).is_not_null()
	assert_bool(is_same(out.package, cached)).override_failure_message("the loader read the cached package").is_true()
	assert_bool(is_same(out.collision, cached.collision)).is_false()
	assert_bool(is_same(out.course, cached.course)).is_false()
	assert_float(out.collision.probe_point.x).is_equal(-cached.collision.probe_point.x)
	assert_bool(var_to_bytes(_collision_fields(out.collision)) == var_to_bytes(_collision_fields(cached.collision.mirrored()))).is_true()
	assert_bool(var_to_bytes(_course_fields(out.course)) == var_to_bytes(_course_fields(cached.course.mirrored()))).is_true()
	# The cached package is unchanged, and a later unmirrored race gets the original data.
	assert_bool(is_same(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE), cached)).is_true()
	assert_bool(var_to_bytes(_collision_fields(cached.collision)) == before_collision).override_failure_message("cached collision changed").is_true()
	assert_bool(var_to_bytes(_course_fields(cached.course)) == before_course).override_failure_message("cached course changed").is_true()
	var plain: Array = _load(root, false)
	assert_int(plain[0]).is_equal(OK)
	assert_bool(is_same((plain[1] as Loaded).collision, cached.collision)).is_true()


func test_visual_root_is_mirrored_with_negative_x_scale() -> void:
	var root: String = _baked_root()
	var plain: Loaded = _load(root, false)[1]
	var mirror: Loaded = _load(root, true)[1]
	var a: Node3D = auto_free(plain.instantiate_visual())
	var b: Node3D = auto_free(mirror.instantiate_visual())
	assert_str(String(a.name)).is_equal(String(Loaded.VISUAL_ROOT_NAME))
	assert_vector(a.scale).is_equal(Vector3.ONE)
	assert_vector(b.scale).is_equal(Vector3(-1.0, 1.0, 1.0))
	assert_str(String(b.get_child(0).name)).is_equal(VISUAL_ROOT)


func test_load_disposes_the_previous_track() -> void:
	var root: String = _baked_root()
	var out: Loaded = _load(root, false)[1]
	assert_object(out.query).is_not_null()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(out.package_path))
	var err: Error = Loader.new(root).load_track(StringName(TF.TRACK_ID), false, out)
	assert_int(err).is_equal(ERR_FILE_NOT_FOUND)
	assert_object(out.query).is_null()
	assert_object(out.package).is_null()


static func _collision_fields(c: Object) -> Array:
	var movers: Array = []
	for m: Resource in c.movers:
		movers.append(inst_to_dict_fields(m))
	return [c.ground_faces, c.surface_of_face, c.wall_faces, c.wall_attr_ids, c.probe_point, c.probe_surface_id, movers]


static func _course_fields(c: Object) -> Array:
	return [inst_to_dict_fields(c), c.routes.map(func(r: Resource) -> Dictionary: return inst_to_dict_fields(r))]


## Every stored (@export) property of [param o] that is not a Resource or an array of them, by name.
static func inst_to_dict_fields(o: Object) -> Dictionary:
	var out: Dictionary = {}
	for p: Dictionary in o.get_property_list():
		if not (int(p["usage"]) & PROPERTY_USAGE_STORAGE) or String(p["name"]) == "script":
			continue
		var v: Variant = o.get(p["name"])
		if v is Object or (v is Array and not (v as Array).is_empty() and (v as Array)[0] is Object):
			continue
		out[p["name"]] = v
	return out


# --- Stale and failed ------------------------------------------------------------------------------------------

func test_changed_glb_is_refused_as_stale_with_a_named_reason() -> void:
	var root: String = _baked_root()
	var glb: String = root.path_join(TF.TRACK_ID).path_join(TF.TRACK_ID + ".glb")
	_write(glb, (TF.GLB_TEXT + " changed").to_utf8_buffer())
	var r: Array = _load(root, false)
	var out: Loaded = r[1]
	assert_int(r[0]).is_equal(ERR_INVALID_DATA)
	assert_str(out.problem).contains("stale package").contains("the .glb changed since the import").ends_with("re-import %s" % glb)
	assert_object(out.query).is_null()
	assert_object(out.package).is_null()


func test_changed_bake_key_is_refused_as_stale() -> void:
	var root: String = _baked_root()
	_resave_package(root, &"bake_key", "0".repeat(64))
	var r: Array = _load(root, true)
	assert_int(r[0]).is_equal(ERR_INVALID_DATA)
	assert_str((r[1] as Loaded).problem).contains("stale package").contains("the bake inputs changed").contains("re-import ")


func test_wrong_schema_is_refused() -> void:
	var root: String = _baked_root()
	var expected: int = int(TF.ctx()[Checks.CTX_SCHEMA]["schema"])
	_resave_package(root, &"schema", expected + 1)
	var r: Array = _load(root, false)
	assert_int(r[0]).is_equal(ERR_INVALID_DATA)
	assert_str((r[1] as Loaded).problem).contains("package schema %d, current schema %d" % [expected + 1, expected]).contains("re-import ")


func test_missing_package_is_not_imported_with_a_reimport_message() -> void:
	var root: String = _baked_root()
	var loader: Loader = Loader.new(root)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(loader.package_path(StringName(TF.TRACK_ID))))
	var r: Array = _load(root, false)
	assert_int(r[0]).is_equal(ERR_FILE_NOT_FOUND)
	assert_str((r[1] as Loaded).problem).contains("is not imported").ends_with("re-import %s" % loader.glb_path(StringName(TF.TRACK_ID)))
	# A track that was never built at all is refused the same way.
	var never: Loaded = Loaded.new()
	assert_int(Loader.new(_scratch.path_join("empty")).load_track(&"no_such_track", false, never)).is_equal(ERR_FILE_NOT_FOUND)
	assert_str(never.problem).contains("is not imported").contains("re-import ")


## Story 038 F1: a refused first import leaves a .glb.import whose remap names a scene that does not exist.
func test_dangling_import_with_a_missing_scene_is_not_imported() -> void:
	var root: String = _baked_root()
	var glb: String = root.path_join(TF.TRACK_ID).path_join(TF.TRACK_ID + ".glb")
	var missing: String = root.path_join("imported").path_join("never_written.scn")
	_write_import(glb, missing)
	var r: Array = _load(root, false)
	assert_int(r[0]).is_equal(ERR_FILE_NOT_FOUND)
	assert_str((r[1] as Loaded).problem).contains("is not imported").contains(missing).ends_with("re-import %s" % glb)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(glb + Loader.IMPORT_SUFFIX))
	var r2: Array = _load(root, false)
	assert_int(r2[0]).is_equal(ERR_FILE_NOT_FOUND)
	assert_str((r2[1] as Loaded).problem).contains("no %s%s" % [glb, Loader.IMPORT_SUFFIX])


## The committed failing fixture through the post-import code (the scene GLTFDocument makes of it, the shipped
## inputs, its real bytes): one RESULT line, FAIL, the manifest's failing check named, and no package left,
## also when an old package was there.
func test_failing_fixture_writes_no_package_and_prints_result_fail() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURES_DIR.path_join("fixtures.json")))
	var failure: Dictionary = manifest["fixtures"][FAILING_ID]["failure"]
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(FIXTURES_DIR.path_join(FAILING_ID + ".glb"))
	_case += 1
	var dir: String = _scratch.path_join("case_%d" % _case).path_join(FAILING_ID)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var source: String = dir.path_join(FAILING_ID + ".glb")
	_write(source, bytes)
	_write(Package.path_for(source), "an old package".to_utf8_buffer())
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	assert_int(doc.append_from_buffer(bytes, dir, state)).is_equal(OK)
	var scene: Node = auto_free(doc.generate_scene(state))
	var out: Dictionary = PostImport.import_track(scene, source, PostImport.load_context(source))
	var lines: PackedStringArray = out["lines"]
	var results: PackedStringArray = PackedStringArray()
	var named: bool = false
	for line: String in lines:
		if line.begins_with("TRACK_IMPORT RESULT"):
			results.append(line)
		if line.begins_with("TRACK_IMPORT FAIL %s" % failure["check"]) and line.contains(failure["material"]):
			named = true
	assert_int(results.size()).is_equal(1)
	assert_str(results[0]).starts_with("TRACK_IMPORT RESULT FAIL")
	assert_str(lines[lines.size() - 1]).is_equal(results[0])
	assert_bool(named).override_failure_message("\n".join(lines)).is_true()
	assert_object(out["scene"]).is_null()
	assert_bool(FileAccess.file_exists(Package.path_for(source))).is_false()


# --- One command: tools/track_build.sh -------------------------------------------------------------------------

## A scratch project for the script: the stand-in .glb of [param id] (unless [param glb] is false) and a
## stand-in Godot (a bash script) whose -s runs print "TRACK_PRESET WRITTEN" and whose --import prints
## [param import_out]. Sets the script's environment. Returns the project folder (absolute).
func _build_project(id: String, import_out: String, glb: bool = true) -> String:
	_case += 1
	var project: String = ProjectSettings.globalize_path(_scratch.path_join("build_%d" % _case))
	DirAccess.make_dir_recursive_absolute(project.path_join("assets/tracks/core").path_join(id))
	if glb:
		_write(project.path_join("assets/tracks/core").path_join(id).path_join(id + ".glb"), TF.GLB_TEXT.to_utf8_buffer())
	var fake: String = project.path_join("fake_godot.sh")
	_write(fake, ("#!/usr/bin/env bash\nfor a in \"$@\"; do if [ \"$a\" = \"--import\" ]; then cat \"$%s\"; exit 0; fi; done\necho \"TRACK_PRESET WRITTEN stand-in\"\n" % FAKE_OUT_ENV).to_utf8_buffer())
	var canned: String = project.path_join("import_out.txt")
	_write(canned, import_out.to_utf8_buffer())
	OS.set_environment("GODOT", fake)
	OS.set_environment("TRACK_PROJECT", project)
	OS.set_environment("TRACK_BUILD_LOGS", project.path_join("logs"))
	OS.set_environment(FAKE_OUT_ENV, canned)
	return project


## The importer's progress line for [param id].glb as --import prints it (colour codes included; story 039
## evidence gates_revise/fixture_import/import_2_plain.txt): it attributes the TRACK_IMPORT lines after it.
static func _progress(id: String) -> String:
	return "\u001b[1m[  33% ] reimport | " + id + ".glb\u001b[0m\n"


func _run_build(args: PackedStringArray) -> Dictionary:
	var all: PackedStringArray = [ProjectSettings.globalize_path(TRACK_BUILD)]
	all.append_array(args)
	var r: Dictionary = Tools.run(Tools.git_bash(), all, SCRIPT_TIMEOUT_MS)
	assert_bool(r["timed_out"]).is_false()
	return r


func _assert_one_line(r: Dictionary, code: int, prefix: String) -> void:
	var lines: PackedStringArray = r["lines"]
	assert_int(r["code"]).override_failure_message("\n".join(lines)).is_equal(code)
	assert_int(lines.size()).override_failure_message("\n".join(lines)).is_equal(1)
	assert_str(lines[0]).starts_with(prefix)


func test_track_build_without_a_track_id_is_bad_usage() -> void:
	_build_project("unused", "")
	_assert_one_line(_run_build([]), 2, "TRACK_BUILD RESULT FAIL")
	_assert_one_line(_run_build(["two", "ids"]), 2, "TRACK_BUILD RESULT FAIL")


func test_track_build_without_a_blend_fails_at_the_export_step() -> void:
	var project: String = _build_project("lost_track", "")
	OS.set_environment("TRACK_BLEND_DIR", project.path_join("art_src/tracks"))
	var r: Dictionary = _run_build(["lost_track"])
	_assert_one_line(r, 1, "TRACK_BUILD RESULT FAIL lost_track: no ")
	assert_str((r["lines"] as PackedStringArray)[0]).contains("lost_track.blend (export step)")


func test_track_build_passes_on_one_result_pass_line_with_a_package() -> void:
	var project: String = _build_project("good_track", _progress("other_track") + "TRACK_IMPORT RESULT FAIL 1 fail, 0 not assessed, 0 warn\n" + _progress("good_track") + "ERROR: 1 RID of type \"x\" was leaked.\nTRACK_IMPORT PASS I1 Layers: ok\nTRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\n[ DONE ] import\n" + _progress("third_track") + "TRACK_IMPORT RESULT FAIL 2 fail, 0 not assessed, 0 warn\n")
	_write(project.path_join("assets/tracks/core/good_track/good_track.track.res"), "package".to_utf8_buffer())
	var r: Dictionary = _run_build(["good_track", "--skip-export"])
	_assert_one_line(r, 0, "TRACK_BUILD RESULT PASS good_track: TRACK_IMPORT RESULT PASS 0 fail")


func test_track_build_fails_on_result_fail() -> void:
	_build_project("bad_track", _progress("bad_track") + "TRACK_IMPORT FAIL I5 Ids known: surf_x\nTRACK_IMPORT RESULT FAIL 1 fail, 0 not assessed, 0 warn\n")
	_assert_one_line(_run_build(["bad_track", "--skip-export"]), 1, "TRACK_BUILD RESULT FAIL bad_track: TRACK_IMPORT RESULT FAIL 1 fail")


## Only this track's anchored line counts: an ERROR line or an indented RESULT text is no RESULT line (a FAIL);
## two RESULT lines for the track are a FAIL; a PASS without the package is a FAIL; another track's line, or one
## after the reimport step ended, is ignored.
func test_track_build_decides_only_from_one_anchored_result_line() -> void:
	_build_project("odd_track", _progress("odd_track") + "ERROR: import failed\n  TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\n")
	var none: Dictionary = _run_build(["odd_track", "--skip-export"])
	_assert_one_line(none, 1, "TRACK_BUILD RESULT FAIL odd_track: 0 TRACK_IMPORT RESULT lines for odd_track.glb")
	_build_project("odd_track", _progress("odd_track") + "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\nTRACK_IMPORT RESULT FAIL 1 fail, 0 not assessed, 0 warn\n")
	_assert_one_line(_run_build(["odd_track", "--skip-export"]), 1, "TRACK_BUILD RESULT FAIL odd_track: 2 TRACK_IMPORT RESULT lines for odd_track.glb")
	_build_project("odd_track", _progress("odd_track") + "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\n")
	var no_pkg: Dictionary = _run_build(["odd_track", "--skip-export"])
	_assert_one_line(no_pkg, 1, "TRACK_BUILD RESULT FAIL odd_track: TRACK_IMPORT RESULT PASS")
	assert_str((no_pkg["lines"] as PackedStringArray)[0]).contains("but no package")
	# Another track's RESULT line, or one after the reimport step ended, is never taken for this track's.
	_build_project("odd_track", _progress("other_track") + "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\n" + _progress("odd_track") + "[ DONE ] reimport\nTRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\n")
	_assert_one_line(_run_build(["odd_track", "--skip-export"]), 1, "TRACK_BUILD RESULT FAIL odd_track: 0 TRACK_IMPORT RESULT lines for odd_track.glb")


func test_track_build_skip_export_without_a_glb_fails() -> void:
	_build_project("no_glb", "", false)
	var r: Dictionary = _run_build(["no_glb", "--skip-export"])
	_assert_one_line(r, 1, "TRACK_BUILD RESULT FAIL no_glb: no ")
	assert_str((r["lines"] as PackedStringArray)[0]).contains("no_glb.glb to import")
