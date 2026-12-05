extends GdUnitTestSuite
## Core-rebuild story 039: the TrackPackage bake (src/pipeline/track_baker.gd, track_package.gd) and the
## post-import save, strip and stale-package delete (src/pipeline/track_post_import.gd import_track).
##
## Story criteria -> tests:
##   Deterministic bake  test_bake_twice_gives_identical_arrays, test_shuffled_node_order_gives_identical_arrays,
##                       test_two_bakes_saved_as_text_match_with_derived_sub_resource_ids
##   Package             test_package_holds_collision_course_and_hashes, test_saved_package_reloads_identical,
##                       test_bake_key_* (LF-normalised text inputs: a CRLF checkout gives the same key; the
##                       core VehicleStats files by name, decision D3)
##   Visual scene (NV-10) test_package_references_the_visual_scene_as_an_ext_resource,
##                       test_visual_reference_sets_the_path_outside_the_cache,
##                       test_visual_reference_leaves_a_cached_scene_cached; the selective export and the
##                       no-import-cycle proof run on the real fixtures (evidence gates/fixture_import/)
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
				var value: Variant = (v as Resource).get(p["name"])
				if value is Resource and _is_external(value):
					out.append("%s=ext(%s)" % [p["name"], (value as Resource).resource_path])
				else:
					out.append("%s=%s" % [p["name"], _dump(value)])
		return "{%s}" % ", ".join(out)
	if v is Array:
		var items: PackedStringArray = PackedStringArray()
		for x: Variant in v:
			items.append(_dump(x))
		return "[%s]" % ", ".join(items)
	return var_to_str(v)


## True when [param res] would be saved as an ext_resource (a file path, not a "file::id" sub-resource).
static func _is_external(res: Resource) -> bool:
	return not res.resource_path.is_empty() and not res.resource_path.contains("::")


## Saves a one-node scene at <scratch>/<id>/<id>.tscn, the stand-in for the imported .glb scene, and returns
## its path (the package's ext_resource must resolve to a real file when it loads).
func _save_visual_stand_in() -> String:
	var dir: String = _scratch.path_join(TF.TRACK_ID)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var root: Node3D = Node3D.new()
	root.name = "visual"
	var scene: PackedScene = PackedScene.new()
	scene.pack(root)
	root.free()
	var path: String = dir.path_join(TF.TRACK_ID + ".tscn")
	assert_int(ResourceSaver.save(scene, path)).is_equal(OK)
	return path


# --- Deterministic bake ---------------------------------------------------------------------------------------

func test_bake_twice_gives_identical_arrays() -> void:
	var a: Package = _package(auto_free(TF.good_scene()))
	var b: Package = _package(auto_free(TF.good_scene()))
	assert_str(_dump(a)).is_equal(_dump(b))
	assert_int(a.collision.ground_faces.size()).is_greater(0)


## Two movers, two ground nodes of different surfaces and two walls of different wall attributes, so a reversed
## tree order permutes the movers and both layers' concatenation (story 039 review QL1).
func _determinism_scene() -> Node3D:
	var root: Node3D = auto_free(TF.good_scene())
	TF.add_mover(root, "mover_2", TF.MOVER_ID + 1)
	TF.add_second_ground_and_wall(root)
	return root


func test_shuffled_node_order_gives_identical_arrays() -> void:
	var root: Node3D = _determinism_scene()
	var shuffled: Node3D = _determinism_scene()
	var count: int = shuffled.get_child_count()
	for i: int in count:  # reverse the tree order
		shuffled.move_child(shuffled.get_child(count - 1), i)
	assert_str(shuffled.get_child(0).name).is_not_equal(root.get_child(0).name)
	var a: Package = _package(root)
	assert_int(a.collision.wall_attr_ids.size()).is_equal(2)
	# Shapes are ordered by wall-attribute id, not by node path: "wall_b" (rough) sorts before "wall_outer"
	# (standard) by path, but standard has the lower id.
	assert_int(a.collision.wall_attr_ids[0]).is_less(a.collision.wall_attr_ids[1])
	assert_int(a.collision.movers.size()).is_equal(2)
	var surfaces: Dictionary = {}
	for id: int in a.collision.surface_of_face:
		surfaces[id] = true
	assert_int(surfaces.size()).is_equal(2)
	assert_str(_dump(_package(shuffled))).is_equal(_dump(a))


## Engine verify (story 039 revise): two bakes saved as text (.tres) match byte for byte once the ext_resource
## ids are normalised, and every sub_resource id, nested ones included, is derived. Godot's text saver gives
## each ext_resource a fresh random suffix ("1_ab3cd") on every save, so the raw texts differ there only; the
## shipped package is binary, and two forced reimports give byte-identical binaries (gates_revise evidence).
func test_two_bakes_saved_as_text_match_with_derived_sub_resource_ids() -> void:
	var dir: String = _scratch.path_join(TF.TRACK_ID)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var texts: Array[String] = []
	for i: int in 2:
		var path: String = dir.path_join("twice_%d.tres" % i)
		assert_int(ResourceSaver.save(_package(_determinism_scene()), path)).is_equal(OK)
		texts.append(FileAccess.get_file_as_string(path))
	var ext_id: RegEx = RegEx.create_from_string("\"(\\d+)_[0-9a-z]{5}\"")
	assert_str(ext_id.sub(texts[1], "\"$1\"", true)).is_equal(ext_id.sub(texts[0], "\"$1\"", true))
	var derived: RegEx = RegEx.create_from_string("^(collision|course|course_route_\\d+|mover_\\d+)$")
	var ids: PackedStringArray = PackedStringArray()
	for m: RegExMatch in RegEx.create_from_string("\\[sub_resource type=\"[^\"]+\" id=\"([^\"]+)\"\\]").search_all(texts[0]):
		ids.append(m.get_string(1))
	assert_array(Array(ids)).contains(["collision", "course", "course_route_0", "mover_0", "mover_1"])
	for id: String in ids:
		assert_object(derived.search(id)).override_failure_message("random sub_resource id " + id).is_not_null()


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
	assert_object(pkg.visual_scene).is_not_null()
	assert_str(pkg.visual_scene.resource_path).is_equal(TF.SOURCE)
	assert_bool(_is_external(pkg.visual_scene)).is_true()
	assert_str(pkg.source_sha256).is_equal(Baker.sha256_hex(TF.GLB_TEXT.to_utf8_buffer()))
	for h: String in [pkg.source_sha256, pkg.bake_key]:
		assert_int(h.length()).is_equal(64)
		assert_str(h).is_equal(h.to_lower())
	assert_str(pkg.bake_key).is_equal(Baker.bake_key(TF.GLB_TEXT.to_utf8_buffer(), TF.ctx()[Baker.CTX_KEY_TEXTS]))
	assert_int(int(pkg.stats[Package.STAT_WALL_TRIS])).is_equal(2)


func test_saved_package_reloads_identical() -> void:
	var visual: String = _save_visual_stand_in()
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = visual
	var report: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), ctx)
	assert_bool(report["refused"]).override_failure_message("\n".join(report["lines"])).is_false()
	var pkg: Package = report["package"]
	var path: String = _scratch.path_join(TF.TRACK_ID).path_join("saved" + Package.EXTENSION)
	assert_int(ResourceSaver.save(pkg, path)).is_equal(OK)
	var loaded: Package = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Package
	assert_object(loaded).is_not_null()
	assert_str(_dump(loaded)).is_equal(_dump(pkg))


## NV-10 (owner decision 2026-12-04, story 038 record (a)): the visual scene is saved as an ext_resource to the
## source path, not embedded, and loading the package loads the scene behind that path.
func test_package_references_the_visual_scene_as_an_ext_resource() -> void:
	var visual: String = _save_visual_stand_in()
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = visual
	var pkg: Package = TF.baker().bake(auto_free(TF.good_scene()), ctx)["package"]
	assert_object(pkg).is_not_null()
	var path: String = _scratch.path_join(TF.TRACK_ID).path_join("ext" + Package.EXTENSION)
	assert_int(ResourceSaver.save(pkg, path)).is_equal(OK)
	var deps: PackedStringArray = ResourceLoader.get_dependencies(path)
	assert_str("\n".join(deps)).contains(visual)
	var loaded: Package = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Package
	assert_str(loaded.visual_scene.resource_path).is_equal(visual)
	var node: Node = auto_free(loaded.visual_scene.instantiate())
	assert_str(String(node.name)).is_equal("visual")


## NV-10 cache safety (story 039 review LP1, decision D1): a scene already loaded and cached at the source path
## stays cached, as the same instance, after a package naming that path is baked, saved and freed (the stub's
## path is set with set_path_cache, outside the resource cache), and the saved text still names it as an
## ext_resource.
func test_visual_reference_leaves_a_cached_scene_cached() -> void:
	var visual: String = _save_visual_stand_in()
	var cached: PackedScene = ResourceLoader.load(visual) as PackedScene
	assert_bool(ResourceLoader.has_cached(visual)).is_true()
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = visual
	var report: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), ctx)
	var pkg: Package = report["package"]
	assert_bool(is_same(pkg.visual_scene, cached)).is_false()
	var stub: WeakRef = weakref(pkg.visual_scene)
	var path: String = _scratch.path_join(TF.TRACK_ID).path_join("cache.tres")
	assert_int(ResourceSaver.save(pkg, path)).is_equal(OK)
	var ext_line: String = ""
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("[ext_resource type=\"PackedScene\"") and line.contains("path=\"%s\"" % visual):
			ext_line = line
	assert_str(ext_line).is_not_empty()
	report.clear()
	pkg = null
	assert_object(stub.get_ref()).override_failure_message("the stub was not freed").is_null()
	assert_bool(ResourceLoader.has_cached(visual)).is_true()
	assert_bool(is_same(ResourceLoader.load(visual), cached)).is_true()


func test_visual_reference_sets_the_path_outside_the_cache() -> void:
	assert_object(Package.visual_reference("")).is_null()
	var ref: PackedScene = Package.visual_reference(TF.SOURCE)
	assert_str(ref.resource_path).is_equal(TF.SOURCE)
	assert_bool(ResourceLoader.has_cached(TF.SOURCE)).is_false()


func test_bake_key_ignores_crlf_line_endings() -> void:
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var lf: Dictionary = {}
	var crlf: Dictionary = {}
	for name: String in Baker.KEY_TEXTS + [Baker.KEY_VEHICLE_PREFIX + "kart.tres"]:
		lf[name] = "[resource]\nvalue = 1\n%s\n" % name
		crlf[name] = (lf[name] as String).replace("\n", "\r\n")
	assert_str(Baker.bake_key(glb, crlf)).is_equal(Baker.bake_key(glb, lf))


func test_bake_key_changes_with_every_input() -> void:
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var texts: Dictionary = TF.ctx()[Baker.CTX_KEY_TEXTS]
	var base: String = Baker.bake_key(glb, texts)
	assert_str(Baker.bake_key("other glb".to_utf8_buffer(), texts)).is_not_equal(base)
	var vehicles: Array[String] = Baker.vehicle_key_names(texts)
	assert_int(vehicles.size()).is_greater(0)
	for name: String in Baker.KEY_TEXTS + vehicles:
		var changed: Dictionary = texts.duplicate()
		changed[name] = (texts[name] as String) + " "
		assert_str(Baker.bake_key(glb, changed)).override_failure_message(name).is_not_equal(base)


## Story 039 (coordinator decision D3): the core VehicleStats files are bake_key inputs by file name. I16's
## max_step_up and CourseBuilder read them, so a changed, added, removed or renamed vehicle makes the package stale.
func test_bake_key_hashes_every_core_vehicle_file_by_name() -> void:
	var texts: Dictionary = PostImport.key_texts()
	var names: Array[String] = Baker.vehicle_key_names(texts)
	var expected: Array[String] = []
	for f: String in PostImport.vehicle_files():
		expected.append(Baker.KEY_VEHICLE_PREFIX + f)
	assert_array(names).is_equal(expected)
	assert_array(names).contains([Baker.KEY_VEHICLE_PREFIX + "armored_cart.tres", Baker.KEY_VEHICLE_PREFIX + "war_bike.tres"])
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var base: String = Baker.bake_key(glb, texts)
	var renamed: Dictionary = texts.duplicate()
	renamed[Baker.KEY_VEHICLE_PREFIX + "renamed.tres"] = renamed[names[0]]
	renamed.erase(names[0])
	assert_str(Baker.bake_key(glb, renamed)).is_not_equal(base)
	var added: Dictionary = texts.duplicate()
	added[Baker.KEY_VEHICLE_PREFIX + "zz_new.tres"] = texts[names[0]]
	assert_str(Baker.bake_key(glb, added)).is_not_equal(base)
	var removed: Dictionary = texts.duplicate()
	removed.erase(names[names.size() - 1])
	assert_str(Baker.bake_key(glb, removed)).is_not_equal(base)


func test_bake_key_does_not_depend_on_dictionary_order() -> void:
	var glb: PackedByteArray = TF.GLB_TEXT.to_utf8_buffer()
	var texts: Dictionary = TF.ctx()[Baker.CTX_KEY_TEXTS]
	var reversed: Dictionary = {}
	var keys: Array = texts.keys()
	keys.reverse()
	for k: Variant in keys:
		reversed[k] = texts[k]
	assert_str(Baker.bake_key(glb, reversed)).is_equal(Baker.bake_key(glb, texts))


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
	var no_vehicles: Dictionary = TF.ctx()
	var vtexts: Dictionary = (no_vehicles[Baker.CTX_KEY_TEXTS] as Dictionary).duplicate()
	for name: String in Baker.vehicle_key_names(vtexts):
		vtexts.erase(name)
	no_vehicles[Baker.CTX_KEY_TEXTS] = vtexts
	var no_vehicle_report: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), no_vehicles)
	assert_bool(no_vehicle_report["refused"]).is_true()
	assert_str("\n".join(no_vehicle_report["lines"])).contains("VehicleStats bake_key input")
	var empty_vehicle: Dictionary = TF.ctx()
	var etexts: Dictionary = (empty_vehicle[Baker.CTX_KEY_TEXTS] as Dictionary).duplicate()
	etexts[Baker.vehicle_key_names(etexts)[0]] = ""
	empty_vehicle[Baker.CTX_KEY_TEXTS] = etexts
	assert_bool(TF.baker().bake(auto_free(TF.good_scene()), empty_vehicle)["refused"]).is_true()


## Story 039 review LP6: a missing bake_key input is printed as its own NOT_ASSESSED line of I2.
func test_missing_bake_key_input_prints_its_not_assessed_line() -> void:
	var ctx: Dictionary = TF.ctx()
	var texts: Dictionary = (ctx[Baker.CTX_KEY_TEXTS] as Dictionary).duplicate()
	texts.erase(Baker.KEY_TEXTS[0])
	ctx[Baker.CTX_KEY_TEXTS] = texts
	var lines: PackedStringArray = TF.baker().bake(auto_free(TF.good_scene()), ctx)["lines"]
	assert_array(Array(lines)).contains(["TRACK_IMPORT NOT_ASSESSED I2 Schema: bake_key input %s did not load" % Baker.KEY_TEXTS[0]])
	var none: Dictionary = TF.ctx()
	var vtexts: Dictionary = (none[Baker.CTX_KEY_TEXTS] as Dictionary).duplicate()
	for name: String in Baker.vehicle_key_names(vtexts):
		vtexts.erase(name)
	none[Baker.CTX_KEY_TEXTS] = vtexts
	var none_lines: PackedStringArray = TF.baker().bake(auto_free(TF.good_scene()), none)["lines"]
	assert_array(Array(none_lines)).contains(["TRACK_IMPORT NOT_ASSESSED I2 Schema: no VehicleStats bake_key input (%s*.tres) loaded" % Baker.KEY_VEHICLE_PREFIX])


# --- post-import: save, stale delete, strip -------------------------------------------------------------------

## A package that does not save adds "FAIL Package" and a RESULT line rebuilt from the counts (story 039 review:
## not a text replace of the PASS line). The folder of the source does not exist, so the save fails.
func test_failed_package_save_adds_a_package_fail_and_recounts_the_result() -> void:
	var source: String = _scratch.path_join("no_such_dir").path_join(TF.TRACK_ID).path_join(TF.TRACK_ID + ".glb")
	var ctx: Dictionary = TF.ctx()
	ctx[Checks.CTX_SOURCE] = source
	var out: Dictionary = PostImport.import_track(auto_free(TF.good_scene()), source, ctx)
	var lines: PackedStringArray = out["lines"]
	assert_object(out["scene"]).is_null()
	assert_str(lines[lines.size() - 2]).starts_with("TRACK_IMPORT FAIL Package: ResourceSaver.save(")
	assert_str(lines[lines.size() - 1]).is_equal("TRACK_IMPORT RESULT FAIL 1 fail, 0 not assessed, 0 warn")
	var results: int = 0
	for line: String in lines:
		results += 1 if line.begins_with("TRACK_IMPORT RESULT") else 0
	assert_int(results).is_equal(1)
	assert_bool(FileAccess.file_exists(out["package_path"])).is_false()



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
