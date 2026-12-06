extends GdUnitTestSuite
## Core-rebuild story 042: the Castle Circuit .blend bootstrap (ADR-0004 section 15 consumer 2; ADR-0005 Migration
## Plan "Legacy tracks"; Course Data AC1).
##
## AC -> tests:
##   AC1 Bootstrap: test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit,
##       test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source
##   AC2 Through the pipeline (BLOCKED: asserted as its current FAIL, see below):
##       test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open
##   AC3 Matches the generator course: test_ac3_waived_compare_passes_every_compare_and_mesh_line_in_fresh_output,
##       test_ac3_collision_is_the_generator_bake_minus_the_82_vertical_trick_ramp_faces,
##       test_ac3_shipped_settings_build_no_course_while_the_first_corner_proposal_is_open
##   AC4 Boundary: test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_and_import_file,
##       test_ac4_live_glb_json_chunk_names_no_src_legacy,
##       test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3
##
## AC2 is blocked on three ADR amendment proposals (docs/architecture/proposals/): adr-0004-per-track-first-corner.md
## (I15.first_corner), adr-0005-i9-wall-route-distance.md (I9) and adr-0005-i16-shared-edge-miss.md (I16). The AC2
## test asserts today's refusal exactly (those three checks FAIL, nothing else, no NOT_ASSESSED) and that each
## proposal still reads "Proposed": when the owner decides one, the test FAILS by name, telling whoever lands it to
## re-run the import and turn this test into the AC2 PASS test.
##
## Real-track runs (the .blend, the export and import, the compare) take minutes and need Blender, so (story 026,
## 034 and 035 precedent) they run outside gdUnit inside the Godot lock
## (production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh) and this suite reads the retained
## outputs. Each one carries a "# stamp" line; the suite recomputes it and fails "stale evidence" when the .blend,
## the .glb or a tool changed since the run of record. The blend-source JSON and generator course under
## build/legacy_tracks/ are gitignored (absent on a fresh clone): when missing they are reported, not compared.

const Compare = preload("res://tools/legacy_blend_compare.gd")

const RUN_DIR: String = "res://production/qa/evidence/core-rebuild-story-042/run_of_record"
const BLEND: String = "res://art_src/tracks/castle_circuit.blend"
const GLB: String = "res://assets/tracks/core/castle_circuit/castle_circuit.glb"
const AUDIT_TOOL: String = "res://tools/blender/legacy_blend_audit.py"
const COMPARE_TOOL: String = "res://tools/legacy_blend_compare.gd"
const SOURCE_JSON: String = "res://build/legacy_tracks/castle_circuit_blend_source.json"
const GENERATOR_COURSE: String = "res://build/legacy_tracks/castle_circuit_blend_source_course.res"
const GENERATOR_COLLISION: String = "res://build/legacy_tracks/castle_circuit_blend_source_collision.res"
const RETIRE_STORY: String = "res://production/epics/core-rebuild/story-065-legacy-retirement.md"
const PROPOSALS: Dictionary = {
	"I15.first_corner": "res://docs/architecture/proposals/adr-0004-per-track-first-corner.md",
	"I9": "res://docs/architecture/proposals/adr-0005-i9-wall-route-distance.md",
	"I16": "res://docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md",
}
const STATUS_PREFIX: String = "**Status:** "
const PROPOSED_WORD: String = "Proposed"

## The run of record's counts (the blend source of the story-034 generator course; see the evidence README).
const GROUND_LINE: String = "OBSERVE inventory.mesh.ground 60149 triangles: ground_boost_pad[surf_boost_pad]=454 ground_grass[surf_grass]=313 ground_mud[surf_mud]=108 ground_road[surf_road]=58316 ground_shallows[surf_shallows]=467 ground_slick[surf_slick]=171 ground_trick_ramp[surf_trick_ramp]=320"
const WALLS_LINE: String = "OBSERVE inventory.mesh.walls 27202 triangles: walls_rough[wall_rough]=686 walls_standard[wall_standard]=26516"
const VISUAL_LINE: String = "OBSERVE inventory.mesh.visual 82 triangles: visual_trick_ramp_vertical_faces[visual_trick_ramp_vertical_faces]=82"
## No item_box: the frozen Castle has none (the blend source lists 0; the import WARNs I10).
const EMPTIES_LINE: String = "OBSERVE inventory.empties checkpoint=253 grid=12 mover=5 probe=1 respawn=229 track=1"
const ROUTES_LINE: String = "OBSERVE inventory.routes 4: drawbridge(kind=branch,POLY,open,469 points) main(kind=main,POLY,cyclic,922 points) secret_passage(kind=branch,POLY,open,109 points) village_lane(kind=branch,POLY,open,161 points)"
const SAVED_COUNTS: String = "ground_tris=60149 wall_tris=27202 visual_tris=82 movers=5 gates=253 respawns=229 grid=12 item_boxes=0 routes=4"
## The generator bake's ground triangles: the package's plus the 82 exactly vertical faces moved to Visual.
const GENERATOR_GROUND: int = 60231
const VERTICAL_FACES: int = 82
const GENERATOR_WALLS: int = 27202
## The import's refusal of record: I9 FAIL lines (20 printed plus "... and N more"), the first-corner gate and s,
## the I16 sample and rise.
const I9_FAILS: int = 1511
const I9_PRINTED: int = 20
const FIRST_CORNER_LINE: String = "TRACK_IMPORT FAIL I15.first_corner gate 7 turns 20.1 deg from gate 0 at s 35.014 m, under 60.000 m after the line"
const I16_LINE: String = "TRACK_IMPORT FAIL I16 Climbable: route main sample 972 at (-20.070, -76.945, 5.777) (Blender): the ground rises 5.827 m within one sample"
const IMPORT_RESULT: String = "TRACK_IMPORT RESULT FAIL 1513 fail, 0 not assessed,"
## The compare lines that decide AC3 (story 042 tool), and the tolerance key it reads (story 034).
const COMPARE_LINES: Array[String] = ["compare.gates", "compare.routes", "compare.surface_spans", "compare.poses",
		"compare.surfaces", "compare.geometry", "compare.movers", "compare.collision_vs_generator"]
const MESH_PASS: Array[String] = ["mesh.load", "mesh.route_tables", "mesh.span_next", "mesh.hint_arrays", "mesh.step_up",
		"mesh.key_groups", "mesh.main_gate_turn"]
## The exporter's uniform re-sampling of main (curve_expand_spacing_m 1.0) cuts the 922-point polyline's corners:
## 1145.8748 m -> 1145.7290 m (story 042 progress, py/lap_resample.py). Not a fault; well inside the tolerance.
const LAP_LENGTH_DELTA: String = "lap_length -0.1458 m"
## The run of record's measured differences (story 042 revise, 2026-12-06), pinned exactly: gates (origin, axis,
## half-size, s, basis angle), routes (sample position / span end, s_main) and their attributes, poses (origin, basis),
## movers (size, key position, key rotation). Gate / pose basis limit 0.10 deg (the compare's BASIS_ANGLE_LIMIT_DEG),
## mover limits ADR-0005 I13's.
const MEASURED: Array[String] = [
	"origin 0.0000 m, axis 0.0000, half-size 0.0000 m, s 0.5222 m (tolerance 3.22 m), basis 0.0280 deg (limit 0.10 deg)",
	"largest sample position / span end difference 1.0000 m, s_main difference 1.0128 m (tolerance 3.22 m); kind, closed, branch_type, min_speed, min_boost, lane_count and lane offsets identical",
	"largest origin difference 0.0000 m (tolerance 3.22 m), basis respawn 0.0198 deg, grid 0.0000 deg (limit 0.10 deg)",
	"largest size difference 0.000000 m, key position difference 0.000602 m (limit 0.001 m), key rotation difference 0.0560 deg (limit 0.10 deg",
]
const RETIRED_TOOLS: Array[String] = ["tools/legacy_blend_source.gd", "tools/blender/legacy_to_blend.py",
		"tools/legacy_blend_compare.gd", "tools/blender/legacy_blend_audit.py",
		"tests/integration/pipeline/castle_bootstrap_test.gd"]
const FORBIDDEN: String = "src/legacy"


func _read(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	return "" if f == null else f.get_as_text().replace("\r", "")


## The "# stamp" fields of retained output [param out].
func _stamp_of(out: String) -> Dictionary:
	var fields: Dictionary = {}
	for line in out.split("\n"):
		if line.begins_with("# stamp "):
			for part in line.substr(8).split(" "):
				var kv: PackedStringArray = part.split("=")
				if kv.size() == 2:
					fields[kv[0]] = kv[1]
	return fields


## Fails "stale evidence" unless every key of [param now] equals the stamp of [param out]; a "missing" gitignored
## input is reported and skipped.
func _assert_fresh(label: String, out: String, now: Dictionary) -> void:
	var stamp: Dictionary = _stamp_of(out)
	assert_bool(stamp.is_empty()).override_failure_message("%s: no retained output or no # stamp line under %s" % [label, RUN_DIR]).is_false()
	for key: String in now:
		if str(now[key]) == "missing" and key in ["source", "generator_course", "generator_collision"]:
			print("%s: %s is not on this machine (gitignored build/legacy_tracks/); its stamp %s is not compared" % [label, key, stamp.get(key, "none")])
			continue
		assert_str(str(stamp.get(key, "none"))).override_failure_message(
				"stale evidence: %s: %s changed since the run of record; re-run run_of_record.sh (see the story-042 evidence README)" % [label, key]).is_equal(str(now[key]))


## The word after "**Status:** " in [param path] ("" when there is none).
func _status_of(path: String) -> String:
	for line in _read(path).split("\n"):
		if line.begins_with(STATUS_PREFIX):
			return line.substr(STATUS_PREFIX.length()).get_slice(" ", 0)
	return ""


## Fails, naming the new status, once the proposal at [param path] is no longer Proposed: Accepted means re-run with
## the decided rule and turn the blocked test into the PASS test; anything else (Rejected) means the import keeps
## refusing and the story needs a new plan from the owner.
func _assert_still_proposed(check: String, path: String) -> void:
	var status: String = _status_of(path)
	var what: String = ("re-run run_of_record.sh with the decided rule and turn this test into the PASS test (no FAIL, no NOT_ASSESSED, the package loads)"
			if status == "Accepted" else "the import still refuses %s: the story needs the owner's new plan before this test changes" % check)
	assert_str(status).override_failure_message("proposal for %s (%s) is now '%s', not Proposed: %s" % [check, path, status, what]).is_equal(PROPOSED_WORD)


func _audit() -> String:
	var out: String = _read(RUN_DIR.path_join("audit.txt"))
	_assert_fresh("audit.txt", out, {"tool": Compare.lf_sha256(AUDIT_TOOL), "blend": Compare.raw_sha256(BLEND), "glb": Compare.raw_sha256(GLB)})
	return out


func _compare(settings: String) -> String:
	var out: String = _read(RUN_DIR.path_join("compare_%s.txt" % settings))
	_assert_fresh("compare_%s.txt" % settings, out, {"tool": Compare.lf_sha256(COMPARE_TOOL), "glb": Compare.raw_sha256(GLB),
			"source": Compare.lf_sha256(SOURCE_JSON), "generator_course": Compare.raw_sha256(GENERATOR_COURSE),
			"generator_collision": Compare.raw_sha256(GENERATOR_COLLISION), "inputs": Compare.inputs_sha256(), "settings": settings})
	return out


func _lines_starting(out: String, prefix: String) -> PackedStringArray:
	var got: PackedStringArray = PackedStringArray()
	for line in out.split("\n"):
		if line.begins_with(prefix):
			got.append(line)
	return got


func _exit_code(step: String) -> String:
	for line in _read(RUN_DIR.path_join("exit_codes.txt")).split("\n"):
		if line.begins_with(step + " "):
			return line.get_slice(" ", 1)
	return "none"


# --- AC1: bootstrap ---------------------------------------------------------------------------------------------

func test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit() -> void:
	var out: String = _audit()
	for line: String in [GROUND_LINE, WALLS_LINE, VISUAL_LINE, EMPTIES_LINE, ROUTES_LINE]:
		assert_bool(out.contains("\n" + line + "\n")).override_failure_message("audit.txt has no line: %s" % line).is_true()
	assert_bool(out.contains("\nOBSERVE inventory.texts 0 text datablock(s)\n")).is_true()


func test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source() -> void:
	var source: String = _read(RUN_DIR.path_join("blend_source.txt"))
	var saved: String = _read(RUN_DIR.path_join("legacy_to_blend.txt"))
	assert_str(source).contains("BLEND_SOURCE WRITTEN ")
	assert_str(saved).contains("LEGACY_TO_BLEND SAVED ")
	assert_str(saved).contains(SAVED_COUNTS)
	# The SAVED line names the .blend it wrote by hash: the committed one (QL G6).
	assert_str(saved).contains(" sha256=" + Compare.raw_sha256(BLEND))
	assert_str(_exit_code("blend_source")).is_equal("0")
	assert_str(_exit_code("legacy_to_blend")).is_equal("0")
	# The .blend that run saved is the committed one: its hash is the audit's stamp (checked fresh above).
	assert_str(_stamp_of(_read(RUN_DIR.path_join("audit.txt"))).get("blend", "none")).is_equal(_stamp_of(_read(RUN_DIR.path_join("track_build.txt"))).get("blend", "x"))


# --- AC2: through the pipeline (blocked) ------------------------------------------------------------------------

func test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open() -> void:
	for check: String in PROPOSALS:
		_assert_still_proposed(check, PROPOSALS[check])
	var build: String = _read(RUN_DIR.path_join("track_build.txt"))
	_assert_fresh("track_build.txt", build, {"blend": Compare.raw_sha256(BLEND), "glb": Compare.raw_sha256(GLB), "inputs": Compare.inputs_sha256()})
	assert_str(build).contains("TRACK_BUILD RESULT FAIL castle_circuit: " + IMPORT_RESULT)
	assert_str(_exit_code("track_build")).is_equal("1")
	var import_log: String = _read(RUN_DIR.path_join("castle_circuit.import.log"))
	var fails: PackedStringArray = _lines_starting(import_log, "TRACK_IMPORT FAIL ")
	var i9: PackedStringArray = _lines_starting(import_log, "TRACK_IMPORT FAIL I9 Wall normals: walls_standard ")
	assert_int(i9.size()).override_failure_message("I9 lines: %d" % i9.size()).is_equal(I9_PRINTED)
	for line in i9:
		assert_str(line).contains("faces away from every route (no route sample within 30.0 m and 5.0 m height in front of it")
	assert_bool(import_log.contains("\nTRACK_IMPORT FAIL I9 Wall normals: ... and %d more\n" % (I9_FAILS - I9_PRINTED))).is_true()
	assert_bool(import_log.contains("\n" + FIRST_CORNER_LINE + "\n")).is_true()
	assert_bool(import_log.contains("\n" + I16_LINE)).is_true()
	# Nothing else refuses the file: 20 + 1 ("and N more") I9 lines, one first-corner line, one I16 line.
	assert_int(fails.size()).override_failure_message("\n".join(fails.slice(0, 30))).is_equal(I9_PRINTED + 3)
	assert_int(_lines_starting(import_log, "TRACK_IMPORT NOT_ASSESSED ").size()).is_equal(0)
	assert_str(import_log).contains(IMPORT_RESULT)


# --- AC3: matches the generator course --------------------------------------------------------------------------

func test_ac3_waived_compare_passes_every_compare_and_mesh_line_in_fresh_output() -> void:
	var out: String = _compare("waived")
	assert_str(_exit_code("compare_waived")).is_equal("0")
	assert_str(out).contains("\nRESULT PASS: 0 fail, 0 not assessed")
	for id: String in COMPARE_LINES:
		assert_int(_lines_starting(out, "PASS %s " % id).size()).override_failure_message("no PASS %s" % id).is_equal(1)
	for id: String in MESH_PASS:
		for side: String in ["unmirrored", "mirrored"]:
			assert_int(_lines_starting(out, "PASS %s.%s " % [side, id]).size()).override_failure_message("no PASS %s.%s" % [side, id]).is_equal(1)
	for verdict: String in ["FAIL ", "NOT_ASSESSED "]:
		for line in _lines_starting(out, verdict):
			assert_str(line).override_failure_message(line).contains(".mesh.slope no slope limit in data/ADR")
	assert_str(out).contains(LAP_LENGTH_DELTA)
	assert_str(out).contains("(tolerance 3.22 m)")
	# The run of record's own figures (QL G4 / LP7): a regression inside the 3.22 m tolerance still changes them.
	for pinned: String in MEASURED:
		assert_str(out).override_failure_message("compare_waived.txt no longer measures: %s" % pinned).contains(pinned)


func test_ac3_collision_is_the_generator_bake_minus_the_82_vertical_trick_ramp_faces() -> void:
	var out: String = _compare("waived")
	# Measured, not summed (QL G3): the package's collision plus the Visual faces is the generator bake, triangle for triangle.
	assert_str(out).contains("PASS compare.collision_vs_generator the generator bake's %d triangles (ground %d, walls %d) == the package's %d ground + wall triangles + %d Visual vertical faces"
			% [GENERATOR_GROUND + GENERATOR_WALLS, GENERATOR_GROUND, GENERATOR_WALLS, GENERATOR_GROUND - VERTICAL_FACES + GENERATOR_WALLS, VERTICAL_FACES])
	assert_str(out).contains("; 0 unmatched, 0 generator triangles left over")
	assert_str(out).contains("PASS compare.geometry 87351 ground + wall triangles identical to the blend source")
	assert_str(out).contains("OBSERVE bake.TRACK_IMPORT PASS I8 Ground winding: 60149 ground triangles face up")
	assert_str(_audit()).contains(VISUAL_LINE)


## Under the shipped settings (first_corner_min_m 60 m) the CourseBuilder refuses Castle and builds no course, so
## nothing can be compared: the AC3 comparison needs the story-034 waiver until adr-0004-per-track-first-corner.md is
## decided (then this test fails by name, like the AC2 one).
func test_ac3_shipped_settings_build_no_course_while_the_first_corner_proposal_is_open() -> void:
	_assert_still_proposed("I15.first_corner", PROPOSALS["I15.first_corner"])
	var out: String = _compare("shipped")
	assert_str(_exit_code("compare_shipped")).is_equal("1")
	assert_str(out).contains("PASS measure settings shipped: first_corner_min_m 60.000")
	assert_str(out).contains("\nFAIL parse the CourseBuilder built no CourseData from the .glb authoring")
	assert_str(out).contains("\nRESULT FAIL: 1 fail, 0 not assessed")
	assert_str(out).contains("OBSERVE bake." + FIRST_CORNER_LINE)
	assert_str(out).contains("OBSERVE bake." + I16_LINE)


# --- AC4: boundary ----------------------------------------------------------------------------------------------

func test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_and_import_file() -> void:
	var out: String = _audit()
	assert_str(_exit_code("audit")).is_equal("0")
	assert_str(out).contains("\nAUDIT RESULT PASS: 0 boundary FAIL line(s)")
	for label: String in ["blend_file_zstd", "blend_ids", "glb", "glb_import"]:
		assert_int(_lines_starting(out, "PASS boundary.%s " % label).size()).override_failure_message("no PASS boundary.%s" % label).is_equal(1)
	assert_int(_lines_starting(out, "FAIL ").size()).is_equal(0)
	# The planted copy (a src/legacy custom property on the track empty) must FAIL: the audit can see one.
	var planted: String = _read(RUN_DIR.path_join("audit_planted.txt"))
	assert_str(planted).contains("FAIL boundary.blend_file_zstd ")
	assert_str(planted).contains("FAIL boundary.blend_ids ")
	assert_str(planted).contains("AUDIT RESULT FAIL")
	assert_str(_exit_code("audit_planted")).is_equal("1")


func test_ac4_live_glb_json_chunk_names_no_src_legacy() -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(GLB)
	assert_int(bytes.size()).override_failure_message("no %s" % GLB).is_greater(20)
	# glTF binary: 12-byte header, then chunk 0 = JSON (length, type "JSON", data).
	assert_str(bytes.slice(0, 4).get_string_from_ascii()).is_equal("glTF")
	var json_len: int = bytes.decode_u32(12)
	assert_str(bytes.slice(16, 20).get_string_from_ascii()).is_equal("JSON")
	var text: String = bytes.slice(20, 20 + json_len).get_string_from_utf8()
	assert_bool(text.contains("\"kk_track_id\":\"castle_circuit\"")).override_failure_message("not the Castle .glb").is_true()
	assert_bool(text.contains(FORBIDDEN)).is_false()
	assert_bool(text.contains("res://")).is_false()


func test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3() -> void:
	var story: String = _read(RETIRE_STORY)
	var section: String = story.get_slice("### Retire at A3", 1).get_slice("\n---", 0)
	for path: String in RETIRED_TOOLS:
		assert_bool(section.contains("`%s` (story 042)" % path)).override_failure_message("%s not in story 065's Retire at A3 list" % path).is_true()
