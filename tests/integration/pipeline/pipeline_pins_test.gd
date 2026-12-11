extends GdUnitTestSuite
## Core-rebuild story 036: the track pipeline's pins, repo guards, limits and schema (ADR-0005 Migration
## Plan steps 1-2; I12; ADR-0004 section 14). Reads the committed files (project.godot, .gitignore,
## art_src/.gdignore, the limits .tres, track_schema.json) and drives tools/track_import_preset.gd on a
## scratch .glb under user://. The exporter (story 037) and the post-import script (later story) do not
## exist yet, so the single-source criterion is tested on the two shared readers they will call:
## src/pipeline/track_schema.gd (Godot) and tools/blender/track_schema.py (Python, run as a process).

const Preset = preload("res://tools/track_import_preset.gd")
const Schema = preload("res://src/pipeline/track_schema.gd")
const Limits = preload("res://src/pipeline/track_import_limits.gd")
const CourseDataScript = preload("res://src/core/course/course_data.gd")

## The ADR-0005 section 4 preset, restated here so a drift in the tool's PRESET is caught, plus the three
## options the owner pinned on 2026-12-05 (OWNER_PINS).
const ADR_PRESET: Dictionary = {
	"import_script/path": "res://src/pipeline/track_post_import.gd",
	"nodes/use_name_suffixes": false,
	"nodes/use_node_type_suffixes": false,
	"meshes/force_disable_compression": true,
	"meshes/generate_lods": false,
	"meshes/create_shadow_meshes": false,
	"animation/import": false,
	"gltf/naming_version": 2,
	"nodes/root_scale": 1.0,
	"nodes/apply_root_scale": true,
}
## The import options the owner pinned on 2026-12-05 (core-rebuild story 037), with their values.
const OWNER_PINS: Dictionary = {"gltf/naming_version": 2, "nodes/root_scale": 1.0, "nodes/apply_root_scale": true}
## The documented values of assets/data/core/track_import_limits.tres (ADR-0005 I12 and the field docs).
const DOCUMENTED_LIMITS: Dictionary = {
	"collision_tris_fail": 160000, "collision_tris_warn": 120000, "min_extent_m": 10.0,
	"degenerate_area_m2": 0.000001, "wall_route_max_dist_m": 30.0, "wall_route_max_dy_m": 5.0,
	"wall_flat_normal_y": 0.5, "probe_max_drop_m": 2.0, "visual_gap_max_m": 0.1, "identity_tol": 0.00001,
	"pose_scale_tol": 0.0001, "int_integral_tol": 0.000001, "mover_key_pos_tol_m": 0.001,
	"mover_key_rot_tol_deg": 0.1,
	# ADR-0005 v3.4 s5 I16 and ADR-0003 v5 s5 (story 069 AC4, AC5).
	"i16_cast_offset_m": 0.001, "ground_max_slope_deg": 26.5,
	# ADR-0005 v3.4 s5 I18 (story 069 AC6).
	"sector_sample_step_m": 0.5, "sector_sample_lift_m": 0.5, "sector_outside_max_m": 0.5,
	"sector_metric_min": 0.9, "sector_metric_max": 1.1, "sector_edge_metric_warn": 1.7,
	# ADR-0005 v3.6 s5 I18 corner window (story 069 AC6, owner decision 2026-12-11; value measured, ac6_corner/).
	"sector_corner_turn_deg": 45.0,
}
## Every kk_type of ADR-0005 section 2 with its required keys.
const ADR_TYPES: Dictionary = {
	"track": ["kk_schema", "kk_track_id"], "probe": ["kk_surface"],
	"checkpoint": ["kk_index", "kk_group", "kk_width", "kk_height"], "respawn": ["kk_index"],
	"grid": ["kk_slot"], "item_box": ["kk_index"], "route_point": ["kk_route_kind", "kk_route", "kk_index"],
	"route_header": ["kk_route"], "area": ["kk_area"], "mover": ["kk_mover_id", "kk_shape"],
}
## ADR-0005 section 2 restated: the optional keys of each kk_type.
const ADR_OPTIONAL: Dictionary = {
	"track": ["kk_render_collision"], "probe": [], "checkpoint": ["kk_next", "kk_key", "kk_respawn"],
	"respawn": [], "grid": [], "item_box": [],
	"route_point": ["kk_closed", "kk_branch_type", "kk_min_speed", "kk_min_boost", "kk_lanes", "kk_hint_no_drift",
		"kk_hint_speed_cap", "kk_hint_lane_hold", "kk_hint_item_hold"],
	"route_header": ["kk_closed", "kk_branch_type", "kk_min_speed", "kk_min_boost", "kk_lanes"],
	"area": ["kk_area_shape", "kk_size_x", "kk_size_y", "kk_size_z", "kk_radius", "kk_height", "kk_min_speed",
		"kk_cannon_id", "kk_hazard_id"],
	"mover": ["kk_solid", "kk_size_x", "kk_size_y", "kk_size_z", "kk_radius", "kk_height"],
}
## ADR-0005 section 2 restated: the enums, patterns, layers, defaults and shape-dependent sizes.
const ADR_ENUMS: Dictionary = {
	"kk_route_kind": ["main", "branch", "cpu", "item", "cut"],
	"kk_area": ["hazard_static", "hazard_speed_gated", "cannon_trigger", "fall_boundary"],
	"kk_area_shape": ["box", "cylinder"], "kk_shape": ["box", "capsule", "cylinder"],
	"kk_hint_lane_hold": ["left", "right"],
}
const ADR_PATTERNS: Dictionary = {
	"material": "^(surf|wall)_[a-z0-9_]+$", "kk_track_id": "^[a-z0-9_]+$", "kk_route": "^[a-z0-9_]+$",
}
const ADR_LAYERS: Array = ["ground", "walls", "visual", "course"]
const ADR_DEFAULTS: Dictionary = {
	"track": {"kk_render_collision": false}, "checkpoint": {"kk_key": false}, "route_point": {"kk_closed": false},
	"route_header": {"kk_closed": false}, "area": {"kk_area_shape": "box"}, "mover": {"kk_solid": true},
}
const ADR_BY_SHAPE: Dictionary = {
	"area": {"box": ["kk_size_x", "kk_size_y", "kk_size_z"], "cylinder": ["kk_radius", "kk_height"]},
	"mover": {"box": ["kk_size_x", "kk_size_y", "kk_size_z"], "capsule": ["kk_radius", "kk_height"],
		"cylinder": ["kk_radius", "kk_height"]},
}
const SCRATCH_DIR: String = "user://pipeline_pins_test"
const SCRATCH_GLB: String = "user://pipeline_pins_test/t.glb"
const MISSING_SCRIPT: String = "res://src/pipeline/__no_such_script__.gd"
## Any script that exists, standing in for the post-import script.
const STAND_IN_SCRIPT: String = "res://tools/track_import_preset.gd"
## The CLI tests' track root and track (glb at CLI_ROOT/t1/t1.glb).
const CLI_ROOT: String = "user://pipeline_pins_cli"
const CLI_TRACK: String = "t1"
const CLI_GLB: String = "user://pipeline_pins_cli/t1/t1.glb"
## The Python reader's scratch folder and files.
const PY_DIR: String = "user://pipeline_pins_py"
const PY_FILES: PackedStringArray = ["nan_schema.json", "inf_spacing.json", "type_not_object.json", "not_json.json"]
## The interpreters tried in order for the Python reader, each with its prefix arguments.
const PYTHONS: Array = [["python"], ["python3"], ["py", "-3"]]


func after_test() -> void:
	var files: Array[String] = [SCRATCH_GLB, SCRATCH_GLB + ".import", SCRATCH_GLB + ".import.tmp",
			CLI_GLB, CLI_GLB + ".import", CLI_GLB + ".import.tmp"]
	for f: String in PY_FILES:
		files.append(PY_DIR + "/" + f)
	for f: String in files:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	for d: String in [SCRATCH_GLB + ".import", SCRATCH_DIR, CLI_ROOT + "/" + CLI_TRACK, CLI_ROOT, PY_DIR]:
		if DirAccess.dir_exists_absolute(d):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(d))


func _project_cfg() -> ConfigFile:
	var cfg: ConfigFile = ConfigFile.new()
	assert_int(cfg.load("res://project.godot")).is_equal(OK)
	return cfg


func _make_scratch_glb() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH_DIR))
	var f: FileAccess = FileAccess.open(SCRATCH_GLB, FileAccess.WRITE)
	f.store_string("glTF")
	f.close()


# --- Pins ---------------------------------------------------------------------------------------

func test_project_godot_blender_import_disabled_is_pinned() -> void:
	# Arrange / Act
	var cfg: ConfigFile = _project_cfg()
	# Assert: the file and the running settings (NV-1)
	assert_bool(cfg.has_section_key("filesystem", "import/blender/enabled")).is_true()
	assert_bool(cfg.get_value("filesystem", "import/blender/enabled")).is_false()
	assert_bool(ProjectSettings.get_setting("filesystem/import/blender/enabled", true)).is_false()


func test_project_godot_face_index_is_pinned_for_import() -> void:
	# NV-16 gotcha 1: override.cfg is ignored by editor --import, so the key must be in project.godot.
	var cfg: ConfigFile = _project_cfg()
	assert_bool(cfg.get_value("physics", "jolt_physics_3d/queries/enable_ray_cast_face_index", false)).is_true()


func test_project_godot_has_no_project_wide_import_script() -> void:
	# The track post-import script is a per-file preset key; a project-wide scene default would run it
	# on every .glb (dog and vehicle models included).
	var cfg: ConfigFile = _project_cfg()
	var found: PackedStringArray = PackedStringArray()
	if cfg.has_section("importer_defaults"):
		for key: String in cfg.get_section_keys("importer_defaults"):
			if str(cfg.get_value("importer_defaults", key)).contains("import_script"):
				found.append(key)
	assert_array(Array(found)).is_empty()


func test_preset_pins_every_adr_key_and_value() -> void:
	# Arrange / Act / Assert: same keys, same values, same types
	assert_array(Preset.PRESET.keys()).contains_exactly_in_any_order(ADR_PRESET.keys())
	for key: String in ADR_PRESET:
		assert_int(typeof(Preset.PRESET[key])).is_equal(typeof(ADR_PRESET[key]))
		assert_that(Preset.PRESET[key]).is_equal(ADR_PRESET[key])
	assert_str(Preset.POST_IMPORT_PATH).is_equal("res://src/pipeline/track_post_import.gd")


func test_preset_pins_the_owner_naming_and_root_scale_options() -> void:
	# Arrange
	var cfg: ConfigFile = ConfigFile.new()
	# Act
	Preset.apply(cfg)
	# Assert: in PRESET with value and type, and written by apply()
	for key: String in OWNER_PINS:
		assert_bool(Preset.PRESET.has(key)).override_failure_message("PRESET does not pin %s" % key).is_true()
		assert_int(typeof(Preset.PRESET.get(key))).override_failure_message(key).is_equal(typeof(OWNER_PINS[key]))
		assert_that(Preset.PRESET.get(key)).override_failure_message(key).is_equal(OWNER_PINS[key])
		assert_that(cfg.get_value("params", key, null)).override_failure_message("apply() did not write %s" % key).is_equal(OWNER_PINS[key])


func test_preset_apply_on_empty_config_matches() -> void:
	# Arrange
	var cfg: ConfigFile = ConfigFile.new()
	# Act
	Preset.apply(cfg)
	# Assert
	assert_array(Array(Preset.mismatches(cfg))).is_empty()
	assert_str(cfg.get_value("remap", "importer")).is_equal("scene")


func test_preset_mismatches_names_a_changed_and_a_missing_key() -> void:
	# Arrange
	var cfg: ConfigFile = ConfigFile.new()
	Preset.apply(cfg)
	cfg.set_value("params", "meshes/force_disable_compression", false)
	cfg.erase_section_key("params", "nodes/use_name_suffixes")
	# Act
	var found: PackedStringArray = Preset.mismatches(cfg)
	# Assert
	assert_int(found.size()).is_equal(2)
	assert_str(found[0]).contains("nodes/use_name_suffixes is missing")
	assert_str(found[1]).contains("meshes/force_disable_compression is false")


func test_preset_mismatches_flags_int_for_bool() -> void:
	# A hand-written 0 is not the pinned false.
	var cfg: ConfigFile = ConfigFile.new()
	Preset.apply(cfg)
	cfg.set_value("params", "animation/import", 0)
	assert_int(Preset.mismatches(cfg).size()).is_equal(1)


func test_preset_write_refuses_while_post_import_script_missing() -> void:
	# Arrange
	_make_scratch_glb()
	# Act
	var problem: String = Preset.write_preset(SCRATCH_GLB, MISSING_SCRIPT)
	# Assert: refused, nothing written
	assert_str(problem).contains(MISSING_SCRIPT)
	assert_bool(FileAccess.file_exists(SCRATCH_GLB + ".import")).is_false()


func test_preset_write_creates_import_with_preset() -> void:
	# Arrange: any existing script stands in for the post-import script
	_make_scratch_glb()
	# Act
	var problem: String = Preset.write_preset(SCRATCH_GLB, "res://tools/track_import_preset.gd")
	# Assert
	assert_str(problem).is_empty()
	var cfg: ConfigFile = ConfigFile.new()
	assert_int(cfg.load(SCRATCH_GLB + ".import")).is_equal(OK)
	assert_array(Array(Preset.mismatches(cfg))).is_empty()
	assert_bool(FileAccess.file_exists(SCRATCH_GLB + ".import.tmp")).is_false()


func test_preset_write_keeps_existing_remap_keys() -> void:
	# Arrange: an editor-written .import with a uid and a stale param
	_make_scratch_glb()
	var old: ConfigFile = ConfigFile.new()
	old.set_value("remap", "importer", "scene")
	old.set_value("remap", "uid", "uid://keepme")
	old.set_value("params", "meshes/generate_lods", true)
	old.save(SCRATCH_GLB + ".import")
	# Act
	var problem: String = Preset.write_preset(SCRATCH_GLB, "res://tools/track_import_preset.gd")
	# Assert
	assert_str(problem).is_empty()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(SCRATCH_GLB + ".import")
	assert_str(cfg.get_value("remap", "uid", "")).is_equal("uid://keepme")
	assert_array(Array(Preset.mismatches(cfg))).is_empty()


func test_preset_track_id_rule_rejects_upper_case_and_path() -> void:
	assert_bool(Preset.is_track_id("castle_01")).is_true()
	assert_bool(Preset.is_track_id("Castle")).is_false()
	assert_bool(Preset.is_track_id("../x")).is_false()
	assert_bool(Preset.is_track_id("")).is_false()
	assert_str(Preset.glb_path("t1")).is_equal("res://assets/tracks/core/t1/t1.glb")


# --- Repo guards ----------------------------------------------------------------------------------

func test_art_src_gdignore_exists() -> void:
	assert_bool(FileAccess.file_exists("res://art_src/.gdignore")).is_true()


func test_gitignore_has_track_res_line() -> void:
	# Arrange
	var lines: PackedStringArray = FileAccess.get_file_as_string("res://.gitignore").split("\n")
	var found: bool = false
	# Act
	for line: String in lines:
		if line.strip_edges() == "*.track.res":
			found = true
	# Assert
	assert_bool(found).is_true()


func test_limits_tres_loads_with_documented_values() -> void:
	# Arrange / Act
	var limits: Resource = load(Limits.CORE_PATH)
	# Assert
	assert_object(limits).is_not_null()
	assert_object(limits.get_script()).is_same(Limits)
	assert_array(Array(limits.validate())).is_empty()
	for field: String in DOCUMENTED_LIMITS:
		assert_float(float(limits.get(field))).is_equal_approx(float(DOCUMENTED_LIMITS[field]), 1e-12)
	assert_int(limits.collision_tris_fail).is_equal(160000)


func test_limits_every_export_has_doc_comment() -> void:
	# Arrange
	var lines: PackedStringArray = FileAccess.get_file_as_string(Limits.resource_path).split("\n")
	var undocumented: Array[String] = []
	var exports: int = 0
	# Act
	for i: int in lines.size():
		if lines[i].begins_with("@export"):
			exports += 1
			if i == 0 or not lines[i - 1].begins_with("##"):
				undocumented.append(lines[i])
	# Assert
	assert_int(exports).is_equal(DOCUMENTED_LIMITS.size())
	assert_array(undocumented).is_empty()


func test_limits_validate_rejects_warn_at_fail_and_nonpositive_float() -> void:
	# Arrange
	var limits: Resource = Limits.new()
	limits.collision_tris_warn = 160000
	limits.probe_max_drop_m = 0.0
	limits.wall_flat_normal_y = 1.0
	# Act
	var found: String = "\n".join(limits.validate())
	# Assert
	assert_str(found).contains("collision_tris_fail")
	assert_str(found).contains("probe_max_drop_m")
	assert_str(found).contains("wall_flat_normal_y is 1")


func test_limits_build_settings_from_returns_unchanged_copy() -> void:
	# Arrange
	var base: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var limits: Resource = load(Limits.CORE_PATH)
	# Act
	var filled: CourseBuildSettings = limits.build_settings_from(base)
	# Assert: a copy, every field equal while no threshold is shared (BUILDER_FIELDS empty)
	assert_object(filled).is_not_same(base)
	assert_dict(Limits.BUILDER_FIELDS).is_empty()
	for field: StringName in [&"sample_spacing_m", &"lateral_scan_range_m", &"respawn_drop_max_m"]:
		assert_float(float(filled.get(field))).is_equal(float(base.get(field)))
	assert_object(limits.build_settings_from(null)).is_null()


func test_limits_validate_flags_field_shared_with_builder_but_unlisted() -> void:
	# Arrange: a limits subclass that grows a field named like a CourseBuildSettings field
	var script: GDScript = GDScript.new()
	script.source_code = "extends \"res://src/pipeline/track_import_limits.gd\"\n@export var sample_spacing_m: float = 1.0\n"
	assert_int(script.reload()).is_equal(OK)
	var limits: Resource = script.new()
	# Act
	var found: String = "\n".join(limits.validate())
	# Assert
	assert_str(found).contains("sample_spacing_m is also a CourseBuildSettings field")


# --- Schema ---------------------------------------------------------------------------------------

func test_schema_file_parses_without_problems() -> void:
	# Arrange / Act
	var schema: Dictionary = Schema.load_file()
	# Assert
	assert_dict(schema).is_not_empty()
	assert_array(Array(Schema.problems(schema))).is_empty()
	assert_int(int(schema["schema"])).is_equal(1)
	assert_float(float(schema["curve_expand_spacing_m"])).is_greater(0.0)


func test_schema_defines_every_adr_type_with_required_keys() -> void:
	# Arrange
	var types: Dictionary = Schema.load_file()["types"]
	# Act / Assert
	assert_array(types.keys()).contains_exactly_in_any_order(ADR_TYPES.keys())
	for type_name: String in ADR_TYPES:
		assert_array(types[type_name]["required"].keys()).contains_exactly_in_any_order(ADR_TYPES[type_name])
	assert_int(int(types["grid"]["count_min"])).is_equal(12)
	assert_int(int(types["grid"]["count_max"])).is_equal(12)
	assert_array(types["mover"]["exporter_written"].keys()).contains_exactly_in_any_order(["kk_keys", "kk_period"])


func test_schema_problems_catch_broken_schemas() -> void:
	# Arrange: three independent breaks on copies of the shipped schema
	var no_prefix: Dictionary = Schema.load_file().duplicate(true)
	no_prefix["types"]["probe"]["required"]["surface"] = "string"
	var bad_type: Dictionary = Schema.load_file().duplicate(true)
	bad_type["types"]["track"]["optional"]["kk_x"] = "vector"
	var bad_schema: Dictionary = Schema.load_file().duplicate(true)
	bad_schema["schema"] = 1.5
	# Act / Assert
	assert_str("\n".join(Schema.problems(no_prefix))).contains("does not start with kk_")
	assert_str("\n".join(Schema.problems(bad_type))).contains("unknown value type vector")
	assert_str("\n".join(Schema.problems(bad_schema))).contains("schema is 1.5")
	assert_array(Array(Schema.problems(Schema.parse("[1]")))).is_not_empty()


func test_schema_python_and_godot_readers_agree_on_the_one_file() -> void:
	# Arrange: the exporter-side reader, run on its default path (resolved from its own location)
	var python: PackedStringArray = _python()
	assert_array(Array(python)).override_failure_message(
			"no Python interpreter runs: tried python, python3 and py -3").is_not_empty()
	if python.is_empty():
		return
	# Act
	var run: Dictionary = _run_python(python, PackedStringArray())
	# Assert: exit 0, OK line, then the same canonical text as the Godot reader
	assert_int(run["code"]).is_equal(0)
	var py_lines: PackedStringArray = run["lines"]
	assert_int(py_lines.size()).is_greater(1)
	if py_lines.size() < 2:
		return
	assert_str(py_lines[py_lines.size() - 1]).is_equal("TRACK_SCHEMA OK %d" % (py_lines.size() - 1))
	py_lines.remove_at(py_lines.size() - 1)
	var gd_lines: PackedStringArray = Schema.canonical_lines(Schema.load_file())
	assert_int(gd_lines.size()).is_greater(50)
	assert_array(Array(py_lines)).is_equal(Array(gd_lines))


func test_schema_python_reader_refuses_bad_files_without_traceback() -> void:
	# Arrange: four broken copies of the shipped file
	var python: PackedStringArray = _python()
	assert_array(Array(python)).override_failure_message(
			"no Python interpreter runs: tried python, python3 and py -3").is_not_empty()
	if python.is_empty():
		return
	var text: String = FileAccess.get_file_as_string(Schema.PATH)
	var not_object: Dictionary = Schema.load_file()
	not_object["types"]["probe"] = 5
	var cases: Dictionary = {
		"nan_schema.json": [text.replace("\"schema\": 1,", "\"schema\": NaN,"), "schema: schema is nan"],
		"inf_spacing.json": [text.replace("\"curve_expand_spacing_m\": 1.0,", "\"curve_expand_spacing_m\": Infinity,"),
				"schema: curve_expand_spacing_m is inf"],
		"type_not_object.json": [JSON.stringify(not_object), "schema: types.probe is not an object"],
		"not_json.json": ["{", "TRACK_SCHEMA FAIL"],
	}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PY_DIR))
	for name: String in cases:
		var f: FileAccess = FileAccess.open(PY_DIR + "/" + name, FileAccess.WRITE)
		f.store_string(cases[name][0])
		f.close()
	# Act / Assert: exit 1, the named FAIL line, no traceback
	for name: String in cases:
		var run: Dictionary = _run_python(python, PackedStringArray([ProjectSettings.globalize_path(PY_DIR + "/" + name)]))
		var all: String = "\n".join(run["lines"])
		assert_int(run["code"]).override_failure_message("%s exit %d" % [name, run["code"]]).is_equal(1)
		assert_str(all).contains(cases[name][1])
		assert_str(all).not_contains("Traceback")


func test_schema_python_reader_two_arguments_exit_2() -> void:
	var python: PackedStringArray = _python()
	assert_array(Array(python)).override_failure_message(
			"no Python interpreter runs: tried python, python3 and py -3").is_not_empty()
	if python.is_empty():
		return
	var run: Dictionary = _run_python(python, PackedStringArray(["a.json", "b.json"]))
	assert_int(run["code"]).is_equal(2)


## The first interpreter of PYTHONS that runs and prints, as exe + prefix args; empty when none does.
func _python() -> PackedStringArray:
	for candidate: Array in PYTHONS:
		var out: Array = []
		var args: PackedStringArray = PackedStringArray(candidate.slice(1))
		args.append_array(["-I", "-c", "print('py-ok')"])
		var code: int = OS.execute(candidate[0], args, out, false)
		if code == 0 and out.size() > 0 and str(out[0]).contains("py-ok"):
			return PackedStringArray(candidate)
	return PackedStringArray()


## Runs tools/blender/track_schema.py with [param args]; {code, lines} (stdout only, CR stripped).
func _run_python(python: PackedStringArray, args: PackedStringArray) -> Dictionary:
	var full: PackedStringArray = python.slice(1)
	full.append_array(["-I", ProjectSettings.globalize_path("res://tools/blender/track_schema.py")])
	full.append_array(args)
	var out: Array = []
	var code: int = OS.execute(python[0], full, out, false)
	var lines: PackedStringArray = PackedStringArray()
	if out.size() > 0:
		for line: String in str(out[0]).replace("\r", "").split("\n", false):
			lines.append(line)
	return {"code": code, "lines": lines}


# --- Schema: shapes the reader must survive, and the cross-checks --------------------------------

## A deep copy of the shipped schema with [param path] (keys, outermost first) set to [param value], or
## erased when [param value] is the string "<erase>".
func _broken(path: Array, value: Variant) -> Dictionary:
	var schema: Dictionary = Schema.load_file().duplicate(true)
	var node: Dictionary = schema
	for i: int in path.size() - 1:
		node = node[path[i]]
	if value is String and value == "<erase>":
		node.erase(path[path.size() - 1])
	else:
		node[path[path.size() - 1]] = value
	return schema


func _problems_text(schema: Dictionary) -> String:
	return "\n".join(Schema.problems(schema))


func test_schema_problems_report_wrong_top_level_containers() -> void:
	# Arrange / Act / Assert: each wrong container gives its line, never a runtime error
	assert_str(_problems_text(_broken(["value_types"], "int"))).contains("value_types must be a non-empty array of strings")
	assert_str(_problems_text(_broken(["layers"], {}))).contains("layers must be a non-empty array of strings")
	assert_str(_problems_text(_broken(["common_keys"], []))).contains("common_keys must be an object")
	assert_str(_problems_text(_broken(["patterns"], []))).contains("patterns must be an object")
	assert_str(_problems_text(_broken(["enums"], "x"))).contains("enums must be an object")
	assert_str(_problems_text(_broken(["types"], []))).contains("types must be an object")
	assert_str(_problems_text(_broken(["types"], {}))).contains("types must list at least one kk_type")


func test_schema_problems_report_wrong_enum_and_type_entries() -> void:
	assert_str(_problems_text(_broken(["enums", "kk_shape"], "box"))).contains("enums.kk_shape must be a non-empty array of strings")
	assert_str(_problems_text(_broken(["enums", "kk_shape"], [1]))).contains("enums.kk_shape must be a non-empty array of strings")
	assert_str(_problems_text(_broken(["types", "track"], 5))).contains("types.track is not an object")
	assert_str(_problems_text(_broken(["types", "track", "required"], []))).contains("types.track.required must be an object")
	assert_str(_problems_text(_broken(["types", "track", "optional"], "x"))).contains("types.track.optional must be an object")


func test_schema_problems_report_pattern_that_does_not_compile() -> void:
	assert_str(_problems_text(_broken(["patterns", "kk_route"], "[a-"))).contains("patterns.kk_route is not a regular expression that compiles")
	assert_str(_problems_text(_broken(["patterns", "kk_route"], 5))).contains("patterns.kk_route is not a regular expression that compiles")


func test_schema_problems_report_default_of_wrong_type_or_outside_enum() -> void:
	assert_str(_problems_text(_broken(["types", "track", "defaults", "kk_render_collision"], "no"))).contains(
			"default kk_render_collision = no is not a bool")
	assert_str(_problems_text(_broken(["types", "area", "defaults", "kk_area_shape"], "sphere"))).contains(
			"default kk_area_shape = sphere is not one of enums.kk_area_shape")


func test_schema_problems_report_shapes_that_differ_from_enum() -> void:
	assert_str(_problems_text(_broken(["types", "mover", "required_by_shape", "capsule"], "<erase>"))).contains(
			"types.mover required_by_shape shapes")


func test_schema_problems_report_enum_key_not_declared() -> void:
	assert_str(_problems_text(_broken(["enums", "kk_nope"], ["a"]))).contains("enums.kk_nope is not a declared key")


func test_schema_matches_adr_section_2_optional_keys_enums_and_shapes() -> void:
	# Arrange
	var schema: Dictionary = Schema.load_file()
	var types: Dictionary = schema["types"]
	# Act / Assert: optional keys, defaults and shape sizes per type
	for type_name: String in ADR_OPTIONAL:
		assert_array(types[type_name]["optional"].keys()).contains_exactly_in_any_order(ADR_OPTIONAL[type_name])
		assert_dict(types[type_name].get("defaults", {})).is_equal(ADR_DEFAULTS.get(type_name, {}))
		var by_shape: Dictionary = types[type_name].get("required_by_shape", {})
		assert_array(by_shape.keys()).contains_exactly_in_any_order(ADR_BY_SHAPE.get(type_name, {}).keys())
		for shape: String in by_shape:
			assert_array(by_shape[shape]).contains_exactly_in_any_order(ADR_BY_SHAPE[type_name][shape])
	# enums, patterns, layers
	assert_array(schema["enums"].keys()).contains_exactly_in_any_order(ADR_ENUMS.keys())
	for key: String in ADR_ENUMS:
		assert_array(schema["enums"][key]).contains_exactly_in_any_order(ADR_ENUMS[key])
	assert_dict(schema["patterns"]).is_equal(ADR_PATTERNS)
	assert_array(schema["layers"]).contains_exactly_in_any_order(ADR_LAYERS)


func test_schema_grid_count_equals_course_data_grid_slots() -> void:
	var grid: Dictionary = Schema.load_file()["types"]["grid"]
	assert_int(int(grid["count_min"])).is_equal(CourseDataScript.GRID_SLOTS)
	assert_int(int(grid["count_max"])).is_equal(CourseDataScript.GRID_SLOTS)


func test_schema_full_match_refuses_trailing_newline() -> void:
	assert_bool(Schema.full_match("^[a-z0-9_]+$", "abc")).is_true()
	assert_bool(Schema.full_match("^[a-z0-9_]+$", "abc\n")).is_false()
	assert_bool(Schema.full_match("[a-z]+", "abc1")).is_false()
	assert_bool(Schema.full_match("[a-", "abc")).is_false()


# --- Limits reach CourseBuildSettings by path ---------------------------------------------------

func test_limits_script_reaches_course_build_settings_by_path() -> void:
	# Arrange: the code lines (comments dropped, string literals blanked)
	var strings: RegEx = RegEx.create_from_string("\"[^\"]*\"")
	var code: Array[String] = []
	var source: String = FileAccess.get_file_as_string(Limits.resource_path)
	for line: String in source.split("\n"):
		if not line.strip_edges().begins_with("#"):
			code.append(strings.sub(line, "\"\"", true))
	# Act / Assert: no class_name use; the preload is there
	assert_str("\n".join(code)).not_contains("CourseBuildSettings")
	assert_str(source).contains("preload(\"res://src/core/course/course_build_settings.gd\")")


# --- Preset tool: the rename failure and the process exit paths ---------------------------------

func test_preset_write_keeps_tmp_and_names_it_when_rename_fails() -> void:
	# Arrange: a directory where the .import should go makes the rename fail
	_make_scratch_glb()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH_GLB + ".import"))
	# Act
	var problem: String = Preset.write_preset(SCRATCH_GLB, STAND_IN_SCRIPT)
	# Assert
	assert_str(problem).contains("cannot rename")
	assert_str(problem).contains(SCRATCH_GLB + ".import.tmp")
	assert_bool(FileAccess.file_exists(SCRATCH_GLB + ".import.tmp")).is_true()


## Runs the preset tool headless in this project with [param args]; {code, text}.
func _run_preset(args: PackedStringArray) -> Dictionary:
	var full: PackedStringArray = PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "res://tools/track_import_preset.gd", "--"])
	full.append_array(args)
	var out: Array = []
	var code: int = OS.execute(OS.get_executable_path(), full, out, true)
	return {"code": code, "text": "\n".join(out)}


func _make_cli_glb() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CLI_ROOT + "/" + CLI_TRACK))
	var f: FileAccess = FileAccess.open(CLI_GLB, FileAccess.WRITE)
	f.store_string("glTF")
	f.close()


func test_preset_cli_bad_track_id_exits_2() -> void:
	var run: Dictionary = _run_preset(PackedStringArray(["--track=Bad!"]))
	assert_int(run["code"]).is_equal(2)
	assert_str(run["text"]).contains("TRACK_PRESET FAIL track id 'Bad!'")


func test_preset_cli_unknown_argument_exits_2() -> void:
	var run: Dictionary = _run_preset(PackedStringArray(["--track=t1", "--nope=1"]))
	assert_int(run["code"]).is_equal(2)
	assert_str(run["text"]).contains("TRACK_PRESET FAIL unknown argument --nope=1")


func test_preset_cli_missing_post_import_script_exits_1() -> void:
	_make_cli_glb()
	var run: Dictionary = _run_preset(PackedStringArray(["--track=" + CLI_TRACK, "--root=" + CLI_ROOT,
			"--post-import=" + MISSING_SCRIPT]))
	assert_int(run["code"]).is_equal(1)
	assert_str(run["text"]).contains("TRACK_PRESET FAIL " + MISSING_SCRIPT + " does not exist")
	assert_bool(FileAccess.file_exists(CLI_GLB + ".import")).is_false()


func test_preset_cli_missing_glb_refused_and_writes_nothing() -> void:
	var run: Dictionary = _run_preset(PackedStringArray(["--track=" + CLI_TRACK, "--root=" + CLI_ROOT,
			"--post-import=" + STAND_IN_SCRIPT]))
	assert_int(run["code"]).is_equal(1)
	assert_str(run["text"]).contains("TRACK_PRESET FAIL " + CLI_GLB + " does not exist")
	assert_bool(FileAccess.file_exists(CLI_GLB + ".import")).is_false()


func test_preset_cli_unparseable_import_refused_and_left_unchanged() -> void:
	# Arrange
	_make_cli_glb()
	var garbage: String = "[remap\nimporter=\"scene"
	var f: FileAccess = FileAccess.open(CLI_GLB + ".import", FileAccess.WRITE)
	f.store_string(garbage)
	f.close()
	# Act
	var run: Dictionary = _run_preset(PackedStringArray(["--track=" + CLI_TRACK, "--root=" + CLI_ROOT,
			"--post-import=" + STAND_IN_SCRIPT]))
	# Assert
	assert_int(run["code"]).is_equal(1)
	assert_str(run["text"]).contains("TRACK_PRESET FAIL " + CLI_GLB + ".import does not parse")
	assert_str(FileAccess.get_file_as_string(CLI_GLB + ".import")).is_equal(garbage)


func test_preset_cli_writes_preset_and_exits_0() -> void:
	_make_cli_glb()
	var run: Dictionary = _run_preset(PackedStringArray(["--track=" + CLI_TRACK, "--root=" + CLI_ROOT,
			"--post-import=" + STAND_IN_SCRIPT]))
	assert_int(run["code"]).is_equal(0)
	assert_str(run["text"]).contains("TRACK_PRESET WRITTEN " + CLI_GLB + ".import")
	var cfg: ConfigFile = ConfigFile.new()
	assert_int(cfg.load(CLI_GLB + ".import")).is_equal(OK)
	assert_array(Array(Preset.mismatches(cfg))).is_empty()


func test_preset_track_id_refuses_trailing_newline() -> void:
	assert_bool(Preset.is_track_id("abc")).is_true()
	assert_bool(Preset.is_track_id("abc\n")).is_false()
