extends GdUnitTestSuite
## Core-rebuild story 038: the tools/core_greps.sh rules of the post-import checks (ADR-0005 Validation
## Criteria "Grep"; story 038 note (c)), run through Git Bash on the repo and on scratch trees with planted
## lines. Moved out of tests/unit/pipeline/import_checks_i1_i8_test.gd by the story 038 review (L8): these
## write files and run a shell. Each test's scratch tree is under a per-process user:// path and is removed
## in after_test().
##
## Story criteria -> tests:
##   Grep (get_faces, src/legacy)  test_grep_rules_pass_on_the_repo, test_grep_rules_fail_on_planted_lines
##   Note (c) restatement          test_grep_rules_fail_on_planted_lines,
##                                 test_grep_restatement_allows_single_names_comments_and_separate_expressions,
##                                 test_grep_restatement_rule_is_not_run_without_the_schema,
##                                 test_grep_restatement_rule_is_not_run_when_an_enum_spans_lines
##   TD-028 (Blender .py, src/core/course, the allow-list)
##                                 test_grep_restatement_scans_blender_python_and_the_course_builder,
##                                 test_grep_restatement_allows_exactly_the_known_restatements,
##                                 test_grep_restatement_fails_a_further_span_of_an_allowed_restatement,
##                                 test_grep_restatement_fails_an_allow_entry_that_matches_fewer_spans

const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")

## Rule names in tools/core_greps.sh.
const RULE_FACES: String = "no get_faces() in src/pipeline/ (ADR-0005 Validation Criteria, story 038)"
const RULE_LEGACY: String = "no src/legacy/ reference in src/pipeline/ (ADR-0005 Validation Criteria, story 038)"
const RULE_RESTATE: String = "no kk_* key list or schema enum restated outside the two schema readers (story 038 note (c))"
const SCHEMA_PATH: String = "res://src/pipeline/track_schema.json"
const GREP_TIMEOUT_MS: int = 120000

var _scratch: String = ""


func before_test() -> void:
	_scratch = "user://import_checks_grep_%d" % OS.get_process_id()
	_remove_tree(_scratch)


func after_test() -> void:
	_remove_tree(_scratch)


func _greps(root: String) -> Dictionary:
	return Tools.run(Tools.git_bash(), PackedStringArray([ProjectSettings.globalize_path("res://tools/core_greps.sh"), root]), GREP_TIMEOUT_MS)


static func _line_of(lines: PackedStringArray, rule: String) -> String:
	for l: String in lines:
		if l.contains(rule):
			return l
	return ""


func _write(rel: String, text: String) -> void:
	var path: String = _scratch.path_join(rel)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _write_schema() -> void:
	_write("src/pipeline/track_schema.json", FileAccess.get_file_as_string(SCHEMA_PATH))


static func _remove_tree(path: String) -> void:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return
	for d: String in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(d))
	for f: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


func _run_scratch() -> PackedStringArray:
	var run: Dictionary = _greps(ProjectSettings.globalize_path(_scratch))
	assert_bool(run["timed_out"]).is_false()
	return run["lines"]


func test_grep_rules_pass_on_the_repo() -> void:
	var run: Dictionary = _greps(ProjectSettings.globalize_path("res://"))
	assert_bool(run["timed_out"]).is_false()
	for rule: String in [RULE_FACES, RULE_LEGACY, RULE_RESTATE]:
		assert_str(_line_of(run["lines"], rule)).override_failure_message("\n".join(run["lines"])).starts_with("PASS ")


func test_grep_rules_fail_on_planted_lines() -> void:
	_write_schema()
	_write("src/pipeline/track_schema.gd", "const K = [\"kk_index\", \"kk_group\"]\n")
	_write("src/pipeline/faces.gd", "var f = mesh." + "get_faces()\n")
	_write("src/pipeline/legacy.gd", "const L = preload(\"res://src/" + "legacy/x.gd\")\n")
	_write("tools/keys.gd", "const KEYS = [\"kk_" + "index\", 'kk_" + "group']\n")
	_write("src/pipeline/enum.gd", "const KINDS = [&\"cpu\", &\"main\"]\n")
	_write("src/pipeline/multi.gd", "const M = {\n\t\"kk_" + "index\": 1,\n\t\"kk_" + "group\": [2],\n}\n")
	var lines: PackedStringArray = _run_scratch()
	var all: String = "\n".join(lines)
	assert_str(_line_of(lines, RULE_FACES)).override_failure_message(all).starts_with("FAIL ")
	assert_str(_line_of(lines, RULE_LEGACY)).override_failure_message(all).starts_with("FAIL ")
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message(all).starts_with("FAIL " + RULE_RESTATE + " (3 lines")
	assert_bool(all.contains("tools/keys.gd:1: 2 kk_* names in one literal")).override_failure_message(all).is_true()
	assert_bool(all.contains("src/pipeline/enum.gd:1: 2 values of kk_route_kind in one literal")).override_failure_message(all).is_true()
	assert_bool(all.contains("src/pipeline/multi.gd:1: 2 kk_* names in one literal")).override_failure_message(all).is_true()
	assert_bool(all.contains("track_schema.gd:")).override_failure_message(all).is_false()


func test_grep_restatement_allows_single_names_comments_and_separate_expressions() -> void:
	_write_schema()
	_write("src/pipeline/ok.gd", "\n".join(PackedStringArray([
		"## [\"kk_a\", \"kk_b\"] in a doc comment",
		"var x = 1  # [\"kk_a\", \"kk_b\"] in a trailing comment",
		"if a == \"kk_x\" or b == \"kk_y\":",
		"\tpass",
		"const ONE = [\"kk_x\"]",
		"const SAME = [\"kk_x\", \"kk_x\"]",
		"const MIXED = [\"left\", \"box\"]",
		"var s = \"[kk_q, kk_r]\"",
	])) + "\n")
	var lines: PackedStringArray = _run_scratch()
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message("\n".join(lines)).starts_with("PASS ")


func test_grep_restatement_rule_is_not_run_without_the_schema() -> void:
	_write("src/pipeline/ok.gd", "var x = 1\n")
	var lines: PackedStringArray = _run_scratch()
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message("\n".join(lines)).starts_with("FAIL " + RULE_RESTATE + " (NOT RUN")


func test_grep_restatement_rule_is_not_run_when_an_enum_spans_lines() -> void:
	var text: String = FileAccess.get_file_as_string(SCHEMA_PATH)
	var one_line: String = "\"kk_hint_lane_hold\": [\"left\", \"right\"]"
	assert_bool(text.contains(one_line)).is_true()
	_write("src/pipeline/track_schema.json", text.replace(one_line, "\"kk_hint_lane_hold\": [\n\t\t\t\"left\", \"right\"]"))
	_write("src/pipeline/ok.gd", "var x = 1\n")
	var lines: PackedStringArray = _run_scratch()
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message("\n".join(lines)).contains("(NOT RUN: src/pipeline/track_schema.json has 6 enum lists, 5 read")


# --- TD-028: the restatement rule over tools/blender/*.py and src/core/course/ ---------------------------------

## Planted restatements a Python file and the course builder's folder can hold: a tuple of two layers and a tuple of
## two kk_* names in a new tools/blender script, and two kk_area values in a src/core/course script, FAIL; a
## docstring, a comment, a one-name tuple and a read with a default do not; the exporter-side schema reader and an
## authoring writer (make_fixtures.py) are not scanned.
func test_grep_restatement_scans_blender_python_and_the_course_builder() -> void:
	# Arrange
	_write_schema()
	_write("tools/blender/new_tool.py", "\n".join(PackedStringArray([
		'"""Docstring naming (\'kk_index\', \'kk_group\') and [\'ground\', \'walls\']."""',
		'# ("kk_index", "kk_group") in a comment',
		'LAYERS = ("ground", "walls")',
		'for k in ("kk_type", "kk_route"):',
		'    pass',
		'ONE = ("kk_index",)',
		'x = d.get("kk_index", "main")',
	])) + "\n")
	_write("tools/blender/track_schema.py", 'KEYS = ["kk_index", "kk_group"]\n')
	_write("tools/blender/make_fixtures.py", 'e = {"kk_type": "checkpoint", "kk_index": 0}\n')
	_write("src/core/course/area_kinds.gd", 'const KINDS = [&"hazard_static", &"fall_boundary"]\n')
	# Act
	var lines: PackedStringArray = _run_scratch()
	var all: String = "\n".join(lines)
	# Assert
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message(all).starts_with("FAIL " + RULE_RESTATE + " (3 lines")
	assert_bool(all.contains("tools/blender/new_tool.py:3: 2 values of layers in one literal")).override_failure_message(all).is_true()
	assert_bool(all.contains("tools/blender/new_tool.py:4: 2 kk_* names in one literal")).override_failure_message(all).is_true()
	assert_bool(all.contains("src/core/course/area_kinds.gd:1: 2 values of kk_area in one literal")).override_failure_message(all).is_true()
	for absent: String in ["new_tool.py:1:", "new_tool.py:2:", "new_tool.py:6:", "new_tool.py:7:", "track_schema.py:1:", "make_fixtures.py:1:"]:
		assert_bool(all.contains(absent)).override_failure_message(absent + " in\n" + all).is_false()


## The known TD-028 restatements as the scratch tree's export_track.py, course_builder.gd and legacy_blend_audit.py:
## the layer map, the MATERIAL_PREFIX keys, the route-key tuple, [param loops] ("ground", "walls") loops (the repo
## has 3), AREA_KIND_NAMES and the audit's % tuple.
func _write_known(loops: int) -> void:
	var py: PackedStringArray = PackedStringArray([
		'KNOWN_COLLECTIONS = {"Ground": "ground", "Walls": "walls", "Visual": "visual", "Course": "course"}',
		'MATERIAL_PREFIX = {"ground": "surf_", "walls": "wall_"}',
		'props = {k: head[k] for k in ("kk_type", "kk_route_kind", "kk_route")}',
	])
	for i in loops:
		py.append('for layer in ("ground", "walls"):')
		py.append('    pass')
	_write("tools/blender/export_track.py", "\n".join(py) + "\n")
	_write("tools/blender/legacy_blend_audit.py", 'routes.append("%s(%s)" % (o["kk_route"], o.get("kk_route_kind", "?")))\n')
	_write("src/core/course/course_builder.gd",
			'const AREA_KIND_NAMES: Array[StringName] = [&"hazard_static", &"hazard_speed_gated", &"cannon_trigger", &"fall_boundary"]\n')


func test_grep_restatement_allows_exactly_the_known_restatements() -> void:
	# Arrange
	_write_schema()
	_write_known(3)
	# Act
	var lines: PackedStringArray = _run_scratch()
	var line: String = _line_of(lines, RULE_RESTATE)
	# Assert: a PASS that names every allowed span.
	assert_str(line).override_failure_message("\n".join(lines)).starts_with("PASS ")
	assert_str(line).contains("; allowed by TD-028: src/core/course/course_builder.gd:1 tools/blender/export_track.py:1 "
			+ "tools/blender/export_track.py:2 tools/blender/export_track.py:3 tools/blender/export_track.py:4 "
			+ "tools/blender/export_track.py:6 tools/blender/export_track.py:8 tools/blender/legacy_blend_audit.py:1)")


func test_grep_restatement_fails_a_further_span_of_an_allowed_restatement() -> void:
	# Arrange: a fourth ("ground", "walls") loop, the fifth span of those names (line 10).
	_write_schema()
	_write_known(4)
	# Act
	var lines: PackedStringArray = _run_scratch()
	var all: String = "\n".join(lines)
	# Assert
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message(all).starts_with("FAIL " + RULE_RESTATE + " (1 lines")
	assert_bool(all.contains("tools/blender/export_track.py:10: 2 values of layers in one literal")).override_failure_message(all).is_true()


func test_grep_restatement_fails_an_allow_entry_that_matches_fewer_spans() -> void:
	# Arrange: one ("ground", "walls") loop gone (the entry counts 4 spans: MATERIAL_PREFIX and three loops).
	_write_schema()
	_write_known(2)
	# Act
	var lines: PackedStringArray = _run_scratch()
	var all: String = "\n".join(lines)
	# Assert
	assert_str(_line_of(lines, RULE_RESTATE)).override_failure_message(all).starts_with("FAIL " + RULE_RESTATE + " (1 lines")
	assert_bool(all.contains("tools/blender/export_track.py: allow-list entry {ground,walls} x 4 (TD-028) matched 3 spans")) \
			.override_failure_message(all).is_true()
