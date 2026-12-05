extends GdUnitTestSuite
## Core-rebuild story 039: the TrackPackage bake (src/pipeline/track_baker.gd, track_package.gd) and the
## post-import save, strip and stale-package delete (src/pipeline/track_post_import.gd import_track).
##
## Story criteria -> tests:
##   Deterministic bake  test_bake_twice_gives_identical_arrays, test_shuffled_node_order_gives_identical_arrays
##   Package             test_package_holds_collision_course_and_hashes, test_saved_package_reloads_identical,
##                       test_bake_key_* (LF-normalised text inputs: a CRLF checkout gives the same key)
##   Story 038 notes     test_refusal_after_a_good_import_leaves_no_package (stale package delete)
##   Strip               test_strip_*

const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const Baker = preload("res://src/pipeline/track_baker.gd")
const Package = preload("res://src/pipeline/track_package.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")

## Scratch folder of the save tests (per process, removed in after_test).
var _scratch: String = "user://story039_%d" % OS.get_process_id()


func after_test() -> void:
	var dir: String = _scratch.path_join(TF.TRACK_ID)
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_scratch))


func _package(root: Node3D) -> Package:
	var report: Dictionary = TF.baker().bake(root, TF.ctx())
	assert_bool(report["refused"]).override_failure_message("\n".join(report["lines"])).is_false()
	return report["package"]


## Every stored property of [param res], sub-resources expanded, as text (the arrays the bake writes).
static func _dump(v: Variant) -> String:
	if v is Resource:
		var out: PackedStringArray = PackedStringArray()
		for p: Dictionary in (v as Resource).get_property_list():
			if p["usage"] & PROPERTY_USAGE_STORAGE and p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
				out.append("%s=%s" % [p["name"], _dump((v as Resource).get(p["name"]))])
		return "{%s}" % ", ".join(out)
	if v is Array:
		var items: PackedStringArray = PackedStringArray()
		for x: Variant in v:
			items.append(_dump(x))
		return "[%s]" % ", ".join(items)
	return var_to_str(v)


# --- Deterministic bake ---------------------------------------------------------------------------------------

func test_bake_twice_gives_identical_arrays() -> void:
	var a: Package = _package(auto_free(TF.good_scene()))
	var b: Package = _package(auto_free(TF.good_scene()))
	assert_str(_dump(a)).is_equal(_dump(b))
	assert_int(a.collision.ground_faces.size()).is_greater(0)


func test_shuffled_node_order_gives_identical_arrays() -> void:
	var root: Node3D = auto_free(TF.good_scene())
	TF.add_mover(root, "mover_2", TF.MOVER_ID + 1)
	var shuffled: Node3D = auto_free(TF.good_scene())
	TF.add_mover(shuffled, "mover_2", TF.MOVER_ID + 1)
	var count: int = shuffled.get_child_count()
	for i: int in count:  # reverse the tree order
		shuffled.move_child(shuffled.get_child(count - 1), i)
	assert_str(shuffled.get_child(0).name).is_not_equal(root.get_child(0).name)
	assert_str(_dump(_package(shuffled))).is_equal(_dump(_package(root)))


func test_sub_resource_ids_are_derived_and_unique() -> void:
	var pkg: Package = _package(auto_free(TF.good_scene()))
	assert_str(pkg.collision.resource_scene_unique_id).is_equal("collision")
	assert_str(pkg.course.resource_scene_unique_id).is_equal("course")
	assert_str(pkg.collision.movers[0].resource_scene_unique_id).is_equal("mover_0")
	assert_str(pkg.course.routes[0].resource_scene_unique_id).is_equal("course_route_0")


# --- Package --------------------------------------------------------------------------------------------------

func test_package_holds_collision_course_and_hashes() -> void:
	var pkg: Package = _package(auto_free(TF.good_scene()))
	assert_object(pkg.collision).is_not_null()
	assert_object(pkg.course).is_not_null()
	assert_int(pkg.collision.ground_triangle_count()).is_equal(2)
	assert_int(pkg.collision.wall_attr_ids.size()).is_equal(1)
	assert_int(pkg.collision.movers.size()).is_equal(1)
	assert_int(pkg.course.grid_pose.size()).is_equal(CourseData.GRID_SLOTS)
	assert_str(String(pkg.track_id)).is_equal(TF.TRACK_ID)
	assert_str(pkg.source_glb).is_equal(TF.SOURCE)
	assert_str(pkg.source_sha256).is_equal(Baker.sha256_hex(TF.GLB_TEXT.to_utf8_buffer()))
	for h: String in [pkg.source_sha256, pkg.bake_key]:
		assert_int(h.length()).is_equal(64)
		assert_str(h).is_equal(h.to_lower())
	assert_str(pkg.bake_key).is_equal(Baker.bake_key(TF.GLB_TEXT.to_utf8_buffer(), TF.ctx()[Baker.CTX_KEY_TEXTS]))
	assert_int(int(pkg.stats[Package.STAT_WALL_TRIS])).is_equal(2)


func test_saved_package_reloads_identical() -> void:
	var pkg: Package = _package(auto_free(TF.good_scene()))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_scratch.path_join(TF.TRACK_ID)))
	var path: String = _scratch.path_join(TF.TRACK_ID).path_join("saved" + Package.EXTENSION)
	assert_int(ResourceSaver.save(pkg, path)).is_equal(OK)
	var loaded: Package = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Package
	assert_object(loaded).is_not_null()
	assert_str(_dump(loaded)).is_equal(_dump(pkg))


func test_bake_key_ignores_crlf_line_endings() -> void:
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var lf: Dictionary = {}
	var crlf: Dictionary = {}
	for name: String in Baker.KEY_TEXTS:
		lf[name] = "[resource]\nvalue = 1\n%s\n" % name
		crlf[name] = (lf[name] as String).replace("\n", "\r\n")
	assert_str(Baker.bake_key(glb, crlf)).is_equal(Baker.bake_key(glb, lf))


func test_bake_key_changes_with_every_input() -> void:
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var texts: Dictionary = TF.ctx()[Baker.CTX_KEY_TEXTS]
	var base: String = Baker.bake_key(glb, texts)
	assert_str(Baker.bake_key("other glb".to_utf8_buffer(), texts)).is_not_equal(base)
	for name: String in Baker.KEY_TEXTS:
		var changed: Dictionary = texts.duplicate()
		changed[name] = (texts[name] as String) + " "
		assert_str(Baker.bake_key(glb, changed)).override_failure_message(name).is_not_equal(base)


func test_missing_bake_key_input_refuses() -> void:
	var ctx: Dictionary = TF.ctx()
	var texts: Dictionary = (ctx[Baker.CTX_KEY_TEXTS] as Dictionary).duplicate()
	texts.erase(Baker.KEY_TEXTS[0])
	ctx[Baker.CTX_KEY_TEXTS] = texts
	var report: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), ctx)
	assert_bool(report["refused"]).is_true()
	assert_str(report["verdicts"]["I2"]).is_equal(Checks.NOT_ASSESSED)
	ctx[Baker.CTX_SOURCE_BYTES] = PackedByteArray()
	ctx[Baker.CTX_KEY_TEXTS] = TF.ctx()[Baker.CTX_KEY_TEXTS]
	assert_bool(TF.baker().bake(auto_free(TF.good_scene()), ctx)["refused"]).is_true()


# --- post-import: save, stale delete, strip -------------------------------------------------------------------

func test_refusal_after_a_good_import_leaves_no_package() -> void:
	var source: String = _scratch.path_join(TF.TRACK_ID).path_join(TF.TRACK_ID + ".glb")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(source.get_base_dir()))
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = source
	var good: Dictionary = PostImport.import_track(auto_free(TF.good_scene()), source, ctx)
	assert_object(good["scene"]).is_not_null()
	assert_str(good["package_path"]).is_equal(Package.path_for(source))
	assert_bool(FileAccess.file_exists(good["package_path"])).is_true()
	var broken: Node3D = auto_free(TF.good_scene())
	TF.node(broken, "grid_5").free()
	var bad: Dictionary = PostImport.import_track(broken, source, ctx)
	assert_object(bad["scene"]).is_null()
	assert_str((bad["lines"] as PackedStringArray)[-1]).starts_with("TRACK_IMPORT RESULT FAIL")
	assert_bool(FileAccess.file_exists(good["package_path"])).is_false()


func test_strip_removes_collision_and_course_and_keeps_movers() -> void:
	var root: Node3D = auto_free(TF.good_scene())
	var visual: MeshInstance3D = TF.mesh_node(root, "visual_tower", "visual", TF.mesh(TF.ground_quad(Vector3.ZERO, 1.0), "tower"))
	var child: Node3D = Node3D.new()
	child.name = "lamp"
	TF.node(root, "cp_0").add_child(child)
	PostImport.strip(root, false)
	for gone: String in ["ground", "wall_outer", "cp_0", "track", "probe", "main_00", "grid_0"]:
		assert_bool(root.has_node(gone)).override_failure_message(gone).is_false()
	assert_bool(root.has_node("lamp")).is_true()
	var mover: Node = TF.node(root, "mover_1")
	assert_int(mover.get_meta("kk_mover_id")).is_equal(TF.MOVER_ID)
	assert_bool(mover.has_meta("extras")).is_false()
	assert_bool(visual.has_meta("extras")).is_false()


func test_strip_keeps_collision_meshes_with_render_collision() -> void:
	var root: Node3D = auto_free(TF.good_scene())
	PostImport.strip(root, true)
	assert_bool(root.has_node("ground")).is_true()
	assert_bool(root.has_node("wall_outer")).is_true()
	assert_bool(root.has_node("cp_0")).is_false()


func test_new_pipeline_scripts_are_tool_without_class_name() -> void:
	for path: String in ["res://src/pipeline/track_baker.gd", "res://src/pipeline/track_checks_bake.gd", "res://src/pipeline/track_package.gd"]:
		var text: String = FileAccess.get_file_as_string(path)
		assert_str(text).override_failure_message(path).starts_with("@tool")
		assert_bool(text.contains("\nclass_name ")).override_failure_message(path).is_false()
