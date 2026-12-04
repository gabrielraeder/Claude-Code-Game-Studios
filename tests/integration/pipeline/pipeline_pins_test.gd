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

## The ADR-0005 section 4 preset, restated here so a drift in the tool's PRESET is caught.
const ADR_PRESET: Dictionary = {
	"import_script/path": "res://src/pipeline/track_post_import.gd",
	"nodes/use_name_suffixes": false,
	"nodes/use_node_type_suffixes": false,
	"meshes/force_disable_compression": true,
	"meshes/generate_lods": false,
	"meshes/create_shadow_meshes": false,
	"animation/import": false,
}
## The documented values of assets/data/core/track_import_limits.tres (ADR-0005 I12 and the field docs).
const DOCUMENTED_LIMITS: Dictionary = {
	"collision_tris_fail": 160000, "collision_tris_warn": 120000, "min_extent_m": 10.0,
	"degenerate_area_m2": 0.000001, "wall_route_max_dist_m": 30.0, "wall_route_max_dy_m": 5.0,
	"wall_flat_normal_y": 0.5, "probe_max_drop_m": 2.0, "visual_gap_max_m": 0.1, "identity_tol": 0.00001,
	"pose_scale_tol": 0.0001, "int_integral_tol": 0.000001, "mover_key_pos_tol_m": 0.001,
	"mover_key_rot_tol_deg": 0.1,
}
## Every kk_type of ADR-0005 section 2 with its required keys.
const ADR_TYPES: Dictionary = {
	"track": ["kk_schema", "kk_track_id"], "probe": ["kk_surface"],
	"checkpoint": ["kk_index", "kk_group", "kk_width", "kk_height"], "respawn": ["kk_index"],
	"grid": ["kk_slot"], "item_box": ["kk_index"], "route_point": ["kk_route_kind", "kk_route", "kk_index"],
	"route_header": ["kk_route"], "area": ["kk_area"], "mover": ["kk_mover_id", "kk_shape"],
}
const SCRATCH_DIR: String = "user://pipeline_pins_test"
const SCRATCH_GLB: String = "user://pipeline_pins_test/t.glb"
const MISSING_SCRIPT: String = "res://src/pipeline/__no_such_script__.gd"


func after_test() -> void:
	for f: String in [SCRATCH_GLB, SCRATCH_GLB + ".import", SCRATCH_GLB + ".import.tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	if DirAccess.dir_exists_absolute(SCRATCH_DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_DIR))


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
	var out: Array = []
	var script: String = ProjectSettings.globalize_path("res://tools/blender/track_schema.py")
	# Act
	var code: int = OS.execute("python", PackedStringArray(["-I", script]), out, true)
	var py_lines: PackedStringArray = PackedStringArray()
	for line: String in str(out[0]).replace("\r", "").split("\n", false):
		py_lines.append(line)
	# Assert: exit 0, OK line, then the same canonical text as the Godot reader
	assert_int(code).is_equal(0)
	assert_str(py_lines[py_lines.size() - 1]).is_equal("TRACK_SCHEMA OK %d" % (py_lines.size() - 1))
	py_lines.remove_at(py_lines.size() - 1)
	var gd_lines: PackedStringArray = Schema.canonical_lines(Schema.load_file())
	assert_int(gd_lines.size()).is_greater(50)
	assert_array(Array(py_lines)).is_equal(Array(gd_lines))
