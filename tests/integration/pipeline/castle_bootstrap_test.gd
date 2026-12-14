extends GdUnitTestSuite
## Core-rebuild story 042: the Castle Circuit .blend bootstrap (ADR-0004 section 15 consumer 2; ADR-0005 Migration
## Plan "Legacy tracks"; Course Data AC1).
##
## AC -> tests:
##   AC1 Bootstrap: test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit,
##       test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source,
##       test_ac1_resave_check_refuses_absent_hashes_that_compare_equal (TD-042)
##   AC2 Through the pipeline (story 069 AC9): test_ac2_import_passes_under_the_accepted_rules_with_no_fail_or_not_assessed,
##       test_ac2_package_loads_unmirrored_and_mirrored_through_track_loader
##   AC3 Matches the generator course (on the imported package, owner decision 2026-12-11):
##       test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output,
##       test_ac3_collision_is_the_generator_bake_minus_the_82_vertical_trick_ramp_faces,
##       test_ac3_shipped_settings_without_the_waiver_build_no_course,
##       test_ac3_compare_result_counts_a_mesh_slope_not_assessed_line_as_a_failure
##   AC4 Boundary: test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_import_file_and_package,
##       test_ac4_live_glb_json_chunk_names_no_src_legacy,
##       test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3
##
## AC2 was blocked on three ADR amendment proposals (docs/architecture/proposals/): adr-0004-per-track-first-corner.md
## (I15.first_corner), adr-0005-i9-wall-route-distance.md (I9) and adr-0005-i16-shared-edge-miss.md (I16). The ADRs
## accepted them on 2026-12-10; story 069 implemented the rules (AC1-AC8), re-ran the run of record (AC9) and, in the
## same commit, set the three proposals to Accepted and turned the blocked test into the PASS test. Story 069 D11: the
## mesh.slope run's drop face (generator ground 30899, main sample 767, 9.620 m tall) is a wall in walls_standard_wide,
## the mesh the I9 legacy waiver names (its nearest front route sample is 69.515 m away, inside the 70.511 m measured).
##
## Real-track runs (the .blend, the export and import, the compare) take minutes and need Blender, so (story 026,
## 034 and 035 precedent) they run outside gdUnit inside the Godot lock
## (production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh) and this suite reads the retained
## outputs. Each one carries a "# stamp" line; the suite recomputes it and fails "stale evidence" when the .blend,
## the .glb or a tool changed since the run of record. The blend-source JSON and generator course under
## build/legacy_tracks/ are gitignored (absent on a fresh clone): when missing they are reported, not compared.
## So is the package (assets/tracks/core/castle_circuit/castle_circuit.track.res, written by a passing import); the
## compares stamp it (package=) as the audit does. Review fixes 2026-12-11: AC1 reads resave_export.txt (the export of
## the .blend the bootstrap just saved, before the run restores the committed .blend); AC4 reads the planted package
## copy (audit_planted.txt) and a non-RSRC copy (audit_rscc.txt), both under build/legacy_tracks/.
##
## Since 2026-12-11 AC3 reads compare_accepted.txt: the shipped settings with the accepted legacy waivers applied as the
## import applies them, plus the package itself loaded through TrackLoader (unmirrored and mirrored), its course
## compared with the generator course and the mesh checks run on it. compare_waived.txt (the story-034 legacy copy)
## stays an observation; the frozen generator bake's own tools/track_check_mesh.gd mesh.slope FAIL at main sample 767
## (story 069 D11 moved that face to a wall in the .blend and package only) is regression.sh's deliberate tripwire.

const Compare = preload("res://tools/legacy_blend_compare.gd")

const RUN_DIR: String = "res://production/qa/evidence/core-rebuild-story-042/run_of_record"
const BLEND: String = "res://art_src/tracks/castle_circuit.blend"
const GLB: String = "res://assets/tracks/core/castle_circuit/castle_circuit.glb"
const PACKAGE: String = "res://assets/tracks/core/castle_circuit/castle_circuit.track.res"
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
const ACCEPTED_WORD: String = "Accepted"

## The run of record's counts (the blend source of the story-034 generator course; see the evidence README).
## Story 069: two road faces left the ground for the wall layer (D9 I16 face -> walls_standard_slope, D10/D11 mesh.slope
## face -> walls_standard_wide), and the AC3 split moved the I9 wide-opening walls to walls_standard_wide.
const GROUND_LINE: String = "OBSERVE inventory.mesh.ground 60147 triangles: ground_boost_pad[surf_boost_pad]=454 ground_grass[surf_grass]=313 ground_mud[surf_mud]=108 ground_road[surf_road]=58314 ground_shallows[surf_shallows]=467 ground_slick[surf_slick]=171 ground_trick_ramp[surf_trick_ramp]=320"
const WALLS_LINE: String = "OBSERVE inventory.mesh.walls 27204 triangles: walls_rough[wall_rough]=686 walls_standard[wall_standard]=25014 walls_standard_slope[wall_standard]=1 walls_standard_wide[wall_standard]=1503"
const VISUAL_LINE: String = "OBSERVE inventory.mesh.visual 82 triangles: visual_trick_ramp_vertical_faces[visual_trick_ramp_vertical_faces]=82"
## No item_box: the frozen Castle has none (the blend source lists 0; the import WARNs I10).
const EMPTIES_LINE: String = "OBSERVE inventory.empties checkpoint=253 grid=12 mover=5 probe=1 respawn=229 track=1"
const ROUTES_LINE: String = "OBSERVE inventory.routes 4: drawbridge(kind=branch,POLY,open,469 points) main(kind=main,POLY,cyclic,922 points) secret_passage(kind=branch,POLY,open,109 points) village_lane(kind=branch,POLY,open,161 points)"
const SAVED_COUNTS: String = "ground_tris=60147 wall_tris=27204 visual_tris=82 movers=5 gates=253 respawns=229 grid=12 item_boxes=0 routes=4"
## The generator bake's ground triangles: the package's plus the 82 exactly vertical faces moved to Visual.
const GENERATOR_GROUND: int = 60231
const VERTICAL_FACES: int = 82
const GENERATOR_WALLS: int = 27202
## The import of record (story 069 AC9): the first corner under the legacy waiver, I16 with the slope clause, the
## result. I9 and I18 print WARN lines only (no FAIL): a check with a WARN prints no PASS summary line.
const FIRST_CORNER_LINE: String = "TRACK_IMPORT PASS I15.first_corner 1 first corner(s), each at least 35.000 m after the line"
const I16_LINE: String = "TRACK_IMPORT PASS I16 Climbable: 2564 sample steps on drivable routes rise at most 0.130 m (max_step_up 0.5 m, five casts 0.001 m apart); 3 ground triangles over ground_max_slope_deg 26.5 deg and taller than a step, none in a route corridor"
const IMPORT_RESULT: String = "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed,"
## Checks that must each print a PASS line (ADR-0005 I1-I16 bar I9 / I10, which WARN on Castle; I15 per sub-check).
const IMPORT_PASS: Array[String] = ["I8", "I15.first_corner", "I15.lane_key_separation", "I15.fork_lanes", "I15.gate_sectors", "I16"]
## Checks whose lines on Castle are WARN only: no FAIL, no NOT_ASSESSED (story 069 AC9).
const IMPORT_WARN_ONLY: Array[String] = ["I9", "I18"]
## The compare lines that decide AC3 (story 042 tool), and the tolerance key it reads (story 034).
const COMPARE_LINES: Array[String] = ["compare.gates", "compare.routes", "compare.surface_spans", "compare.poses",
		"compare.surfaces", "compare.geometry", "compare.movers", "compare.collision_vs_generator"]
const MESH_PASS: Array[String] = ["mesh.load", "mesh.route_tables", "mesh.span_next", "mesh.hint_arrays", "mesh.step_up",
		"mesh.key_groups", "mesh.main_gate_turn"]
## Story 069 AC7: the exporter puts a route point on every POLY vertex, so main's corners are kept and the lap length
## matches the generator's (story 042 measured -0.1458 m under the old uniform re-sampling).
const LAP_LENGTH_DELTA: String = "lap_length +0.0000 m"
## The run of record's measured differences (story 042 revise, 2026-12-06; re-measured story 069 AC9 after the AC7
## exporter change), pinned exactly: gates (origin, axis,
## half-size, s, basis angle), routes (sample position / span end, s_main) and their attributes, poses (origin, basis),
## movers (size, key position, key rotation). Gate / pose basis limit 0.10 deg (the compare's BASIS_ANGLE_LIMIT_DEG),
## mover limits ADR-0005 I13's.
const MEASURED: Array[String] = [
	"origin 0.0000 m, axis 0.0000, half-size 0.0000 m, s 0.0000 m (tolerance 3.22 m), basis 0.0280 deg (limit 0.10 deg)",
	"largest sample position / span end difference 0.0000 m, s_main difference 0.0000 m (tolerance 3.22 m); kind, closed, branch_type, min_speed, min_boost, lane_count and lane offsets identical",
	"largest origin difference 0.0000 m (tolerance 3.22 m), basis respawn 0.0198 deg, grid 0.0000 deg (limit 0.10 deg)",
	"largest size difference 0.000000 m, key position difference 0.000602 m (limit 0.001 m), key rotation difference 0.0560 deg (limit 0.10 deg",
]
const RETIRED_TOOLS: Array[String] = ["tools/legacy_blend_source.gd", "tools/blender/legacy_to_blend.py",
		"tools/legacy_blend_compare.gd", "tools/blender/legacy_blend_audit.py",
		"tests/integration/pipeline/castle_bootstrap_test.gd"]
const FORBIDDEN: String = "src/legacy"
## What _resave_field (and the SAVED-line parse) returns for an absent field (TD-042).
const NO_FIELD: String = "none"
## What Compare.raw_sha256 returns for an absent file, and run_of_record.sh writes as resave_glb for a failed export.
const NO_FILE: String = "missing"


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
		if str(now[key]) == "missing" and key in ["source", "generator_course", "generator_collision", "package"]:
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


## Fails unless the proposal at [param path] reads Accepted (story 069 AC9 landed the decided rules; a later status
## change means the rule the import passes under is no longer the decided one).
func _assert_accepted(check: String, path: String) -> void:
	var status: String = _status_of(path)
	assert_str(status).override_failure_message("proposal for %s (%s) is '%s', not Accepted: the Castle import of record passes under that rule" % [check, path, status]).is_equal(ACCEPTED_WORD)


func _audit() -> String:
	var out: String = _read(RUN_DIR.path_join("audit.txt"))
	_assert_fresh("audit.txt", out, {"tool": Compare.lf_sha256(AUDIT_TOOL), "blend": Compare.raw_sha256(BLEND), "glb": Compare.raw_sha256(GLB),
			"package": Compare.raw_sha256(PACKAGE)})
	return out


func _compare(settings: String) -> String:
	var out: String = _read(RUN_DIR.path_join("compare_%s.txt" % settings))
	_assert_fresh("compare_%s.txt" % settings, out, {"tool": Compare.lf_sha256(COMPARE_TOOL), "glb": Compare.raw_sha256(GLB),
			"source": Compare.lf_sha256(SOURCE_JSON), "generator_course": Compare.raw_sha256(GENERATOR_COURSE),
			"generator_collision": Compare.raw_sha256(GENERATOR_COLLISION), "package": Compare.raw_sha256(PACKAGE),
			"inputs": Compare.inputs_sha256(), "settings": settings})
	return out


## The value of the "<key>=<value>" line of resave_export.txt ("none" when there is none).
func _resave_field(key: String) -> String:
	for line in _read(RUN_DIR.path_join("resave_export.txt")).split("\n"):
		if line.begins_with(key + "="):
			return line.substr(key.length() + 1)
	return "none"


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
	# Arrange
	var saved_lines: PackedStringArray = _lines_starting(saved, "LEGACY_TO_BLEND SAVED ")
	var build_stamp: Dictionary = _stamp_of(_read(RUN_DIR.path_join("track_build.txt")))
	# Assert
	assert_int(saved_lines.size()).override_failure_message("legacy_to_blend.txt has no single SAVED line").is_equal(1)
	assert_str(saved_lines[0] if saved_lines.size() == 1 else "").contains(" " + SAVED_COUNTS + " ")
	# Blender saves are not byte-deterministic (owner decision 2026-12-11): re-saving the same scene gives a .blend
	# with a new sha256, so the SAVED line's .blend hash is not a stable fact and is not compared with the committed
	# .blend. What the save must reproduce is its content: the SAVED counts above, and the .glb exported from THAT
	# freshly saved .blend before the run restores the committed one (resave_export.txt), which must be byte-identical
	# to the committed .glb.
	var saved_sha: String = saved_lines[0].get_slice(" sha256=", 1).get_slice(" ", 0) if saved_lines.size() == 1 else NO_FIELD
	assert_str(resave_problem(saved_sha, _resave_field("resave_blend"), _resave_field("resave_glb"), Compare.raw_sha256(GLB))).is_empty()
	assert_str(_exit_code("blend_source")).is_equal("0")
	assert_str(_exit_code("legacy_to_blend")).is_equal("0")
	assert_str(_exit_code("resave_export")).is_equal("0")
	assert_str(_exit_code("restore_blend")).is_equal("0")
	# TD-044: Blender's backup of the re-save was removed (0) or never written (absent); a failed rm is neither.
	var blend1: String = _exit_code("remove_blend1")
	assert_bool(blend1 in ["0", "absent"]).override_failure_message(
			"remove_blend1 is '%s' in exit_codes.txt, not 0 or absent: Blender's backup of the re-save may be left in art_src/tracks/" % blend1).is_true()
	# After the restore, track_build and the audit read the committed .blend (not the one the bootstrap saved): the
	# same .blend in both stamps, and track_build's export of it is the committed .glb too.
	assert_str(_stamp_of(_read(RUN_DIR.path_join("audit.txt"))).get("blend", "none")).is_equal(str(build_stamp.get("blend", "x")))
	assert_str(str(build_stamp.get("glb", "none"))).override_failure_message(
			"track_build's export of the restored .blend differs from the committed %s" % GLB).is_equal(Compare.raw_sha256(GLB))


## TD-042: absent values compare equal to each other ("none" for a missing SAVED line or resave field, "missing" for
## an absent .glb or a failed export), so the re-save check must refuse them before it compares.
func test_ac1_resave_check_refuses_absent_hashes_that_compare_equal() -> void:
	# Arrange
	var sha: String = "ab".repeat(32)
	var other: String = "cd".repeat(32)
	var cases: Array = [
		[NO_FIELD, NO_FIELD, sha, sha, "no single SAVED line"],
		[sha, sha, NO_FILE, NO_FILE, "no committed "],
		[sha, sha, NO_FILE, sha, "the export of the freshly saved .blend failed"],
		[sha, other, sha, sha, "did not export the .blend legacy_to_blend.py saved"],
		[sha, sha, other, sha, "differs from the committed"],
	]
	for c: Array in cases:
		# Act
		var problem: String = resave_problem(c[0], c[1], c[2], c[3])
		# Assert
		assert_str(problem).override_failure_message("case %s: got '%s'" % [str(c), problem]).contains(c[4])
	assert_str(resave_problem(sha, sha, sha, sha)).is_empty()


## The AC1 re-save check: "" when resave_export.txt exported the .blend legacy_to_blend.py saved ([param saved_sha]
## from its SAVED line, [param resave_blend]) and that export ([param resave_glb]) is byte-identical to the committed
## .glb ([param committed_glb]); otherwise the problem. NO_FIELD and NO_FILE never count as a match (TD-042).
static func resave_problem(saved_sha: String, resave_blend: String, resave_glb: String, committed_glb: String) -> String:
	if saved_sha == NO_FIELD:
		return "legacy_to_blend.txt has no single SAVED line, so there is no saved .blend sha256 to compare"
	if resave_blend != saved_sha:
		return "resave_export.txt did not export the .blend legacy_to_blend.py saved (SAVED sha256=%s, exported %s)" % [saved_sha, resave_blend]
	if committed_glb == NO_FILE:
		return "no committed %s to compare the re-save's export with" % GLB
	if resave_glb == NO_FILE or resave_glb == NO_FIELD:
		return "the export of the freshly saved .blend failed (resave_glb=%s in resave_export.txt)" % resave_glb
	if resave_glb != committed_glb:
		return "the .glb exported from the freshly saved .blend differs from the committed %s" % GLB
	return ""


# --- AC2: through the pipeline (story 069 AC9) ---------------------------------------------------------------

func test_ac2_import_passes_under_the_accepted_rules_with_no_fail_or_not_assessed() -> void:
	for check: String in PROPOSALS:
		_assert_accepted(check, PROPOSALS[check])
	var build: String = _read(RUN_DIR.path_join("track_build.txt"))
	_assert_fresh("track_build.txt", build, {"blend": Compare.raw_sha256(BLEND), "glb": Compare.raw_sha256(GLB), "inputs": Compare.inputs_sha256()})
	assert_str(build).contains("TRACK_BUILD RESULT PASS castle_circuit: " + IMPORT_RESULT)
	assert_str(_exit_code("track_build")).is_equal("0")
	var import_log: String = _read(RUN_DIR.path_join("castle_circuit.import.log"))
	assert_int(_lines_starting(import_log, "TRACK_IMPORT FAIL ").size()).override_failure_message(
			"\n".join(_lines_starting(import_log, "TRACK_IMPORT FAIL ").slice(0, 30))).is_equal(0)
	assert_int(_lines_starting(import_log, "TRACK_IMPORT NOT_ASSESSED ").size()).is_equal(0)
	for id: String in IMPORT_PASS:
		assert_int(_lines_starting(import_log, "TRACK_IMPORT PASS %s " % id).size()).override_failure_message("no PASS %s" % id).is_equal(1)
	for id: String in IMPORT_WARN_ONLY:
		assert_int(_lines_starting(import_log, "TRACK_IMPORT WARN %s " % id).size()).override_failure_message("no WARN %s" % id).is_greater(0)
	assert_bool(import_log.contains("\n" + FIRST_CORNER_LINE + "\n")).is_true()
	assert_bool(import_log.contains("\n" + I16_LINE)).is_true()
	assert_str(import_log).contains(IMPORT_RESULT)


# --- AC3: matches the generator course --------------------------------------------------------------------------

## The package the import wrote loads through the runtime loader both ways (Course Data AC1).
func test_ac2_package_loads_unmirrored_and_mirrored_through_track_loader() -> void:
	var out: String = _compare("accepted")
	for side: String in ["unmirrored", "mirrored"]:
		assert_int(_lines_starting(out, "PASS package.load %s " % side).size()).override_failure_message("no PASS package.load %s" % side).is_equal(1)
	assert_int(_lines_starting(out, "FAIL package.").size()).override_failure_message("\n".join(_lines_starting(out, "FAIL package."))).is_equal(0)


func test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output() -> void:
	var out: String = _compare("accepted")
	assert_str(_exit_code("compare_accepted")).is_equal("0")
	assert_str(out).contains("PASS measure settings accepted: first_corner_min_m 35.000")
	assert_str(out).contains("\nPASS measure waivers ")
	# The package's own course against the generator course, and the mesh checks on the package (owner 2026-12-11).
	for id: String in COMPARE_LINES.slice(0, 4):
		assert_int(_lines_starting(out, "PASS %s " % id.replace("compare.", "compare.package.")).size()).override_failure_message("no PASS package %s" % id).is_equal(1)
	for id: String in MESH_PASS + ["mesh.slope"]:
		for side: String in ["unmirrored", "mirrored"]:
			assert_int(_lines_starting(out, "PASS package.%s.%s " % [side, id]).size()).override_failure_message("no PASS package.%s.%s" % [side, id]).is_equal(1)
	assert_str(out).contains("\nRESULT PASS: 0 fail, 0 not assessed")
	for id: String in COMPARE_LINES:
		assert_int(_lines_starting(out, "PASS %s " % id).size()).override_failure_message("no PASS %s" % id).is_equal(1)
	for id: String in MESH_PASS:
		for side: String in ["unmirrored", "mirrored"]:
			assert_int(_lines_starting(out, "PASS %s.%s " % [side, id]).size()).override_failure_message("no PASS %s.%s" % [side, id]).is_equal(1)
	# Story 069 D10/D11: mesh.slope has a limit and a height test now; no compare or mesh line FAILs or is NOT_ASSESSED.
	for verdict: String in ["FAIL ", "NOT_ASSESSED "]:
		assert_int(_lines_starting(out, verdict).size()).override_failure_message("\n".join(_lines_starting(out, verdict))).is_equal(0)
	for side: String in ["unmirrored", "mirrored"]:
		assert_int(_lines_starting(out, "PASS %s.mesh.slope " % side).size()).override_failure_message("no PASS %s.mesh.slope" % side).is_equal(1)
	assert_str(out).contains(LAP_LENGTH_DELTA)
	assert_str(out).contains("(tolerance 3.22 m)")
	# The run of record's own figures (QL G4 / LP7): a regression inside the 3.22 m tolerance still changes them.
	for pinned: String in MEASURED:
		assert_str(out).override_failure_message("compare_accepted.txt no longer measures: %s" % pinned).contains(pinned)
	# The package's own lines carry the same figures (a contains() on the whole output would find them on the
	# compare.* line alone): gates MEASURED[0], routes MEASURED[1], poses MEASURED[2].
	var package_pins: Dictionary = {"compare.package.gates": MEASURED[0], "compare.package.routes": MEASURED[1], "compare.package.poses": MEASURED[2]}
	for id: String in package_pins:
		var got: PackedStringArray = _lines_starting(out, "PASS %s " % id)
		assert_str(got[0] if got.size() == 1 else "").override_failure_message("%s no longer measures: %s" % [id, package_pins[id]]).contains(package_pins[id])


func test_ac3_collision_is_the_generator_bake_minus_the_82_vertical_trick_ramp_faces() -> void:
	var out: String = _compare("accepted")
	# Measured, not summed (QL G3): the package's collision plus the Visual faces is the generator bake, triangle for triangle.
	assert_str(out).contains("PASS compare.collision_vs_generator the generator bake's %d triangles (ground %d, walls %d) == the package's %d ground + wall triangles + %d Visual vertical faces"
			% [GENERATOR_GROUND + GENERATOR_WALLS, GENERATOR_GROUND, GENERATOR_WALLS, GENERATOR_GROUND - VERTICAL_FACES + GENERATOR_WALLS, VERTICAL_FACES])
	assert_str(out).contains("; 0 unmatched, 0 generator triangles left over")
	assert_str(out).contains("PASS compare.geometry 87351 ground + wall triangles identical to the blend source")
	assert_str(out).contains("OBSERVE bake.TRACK_IMPORT PASS I8 Ground winding: 60147 ground triangles face up")
	# Story 069 D9-D11: exactly the blend source's two moved faces are accepted as ground-to-wall differences.
	assert_str(out).contains("2 generator ground faces expected on the wall layer")
	assert_str(_audit()).contains(VISUAL_LINE)


## Under the shipped settings without the waiver (first_corner_min_m 60 m) the compare's own CourseBuilder still
## refuses Castle and builds no course: the first corner sits at 35 m, which is why the accepted per-track waiver
## (adr-0004-per-track-first-corner.md) exists. The import inside the same run applies the waiver and passes.
func test_ac3_shipped_settings_without_the_waiver_build_no_course() -> void:
	_assert_accepted("I15.first_corner", PROPOSALS["I15.first_corner"])
	var out: String = _compare("shipped")
	assert_str(_exit_code("compare_shipped")).is_equal("1")
	assert_str(out).contains("PASS measure settings shipped: first_corner_min_m 60.000")
	assert_str(out).contains("\nFAIL parse the CourseBuilder built no CourseData from the .glb authoring")
	assert_str(out).contains("\nRESULT FAIL: 1 fail, 0 not assessed")
	assert_str(out).contains("OBSERVE bake." + FIRST_CORNER_LINE)
	assert_str(out).contains("OBSERVE bake." + I16_LINE)


## Story 042 D9 tolerated a mesh.slope NOT_ASSESSED line; story 069 gave the check its limit, so the compare's result
## now counts one like any other NOT_ASSESSED line.
func test_ac3_compare_result_counts_a_mesh_slope_not_assessed_line_as_a_failure() -> void:
	# Arrange
	var lines: PackedStringArray = PackedStringArray(["PASS unmirrored.mesh.load fixture", "NOT_ASSESSED unmirrored.mesh.slope fixture"])
	# Act
	var r: Dictionary = Compare.finish(lines, {})
	# Assert
	assert_int(int(r["exit"])).is_equal(1)
	assert_str(r["lines"][-1]).is_equal("RESULT FAIL: 0 fail, 1 not assessed")


# --- AC4: boundary ----------------------------------------------------------------------------------------------

func test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_import_file_and_package() -> void:
	var out: String = _audit()
	assert_str(_exit_code("audit")).is_equal("0")
	assert_str(out).contains("\nAUDIT RESULT PASS: 0 boundary FAIL line(s)")
	for label: String in ["blend_file_zstd", "blend_ids", "glb", "glb_import", "package"]:
		assert_int(_lines_starting(out, "PASS boundary.%s " % label).size()).override_failure_message("no PASS boundary.%s" % label).is_equal(1)
	assert_int(_lines_starting(out, "FAIL ").size()).is_equal(0)
	# The planted copies (a src/legacy custom property on the track empty; a package copy ending in a src/legacy
	# path, under build/legacy_tracks/) must FAIL: the audit can see one in each.
	var planted: String = _read(RUN_DIR.path_join("audit_planted.txt"))
	assert_str(_exit_code("planted_package")).is_equal("0")
	assert_str(planted).contains("FAIL boundary.blend_file_zstd ")
	assert_str(planted).contains("FAIL boundary.blend_ids ")
	var planted_package: PackedStringArray = _lines_starting(planted, "FAIL boundary.package ")
	assert_int(planted_package.size()).override_failure_message(
			"the planted package copy was not seen failing: audit_planted.txt has no FAIL boundary.package line").is_equal(1)
	# TD-044: the FAIL is the planted src/legacy hit itself, not another package failure (an unreadable copy).
	assert_str(planted_package[0] if planted_package.size() == 1 else "").override_failure_message(
			"audit_planted.txt's FAIL boundary.package line does not name the planted %s hit" % FORBIDDEN).contains(" hold '%s' x" % FORBIDDEN)
	assert_str(planted).contains("AUDIT RESULT FAIL")
	assert_str(_exit_code("audit_planted")).is_equal("1")
	# A package that does not start with RSRC (a compressed RSCC resource) cannot be scanned: FAIL, not PASS.
	var rscc: String = _read(RUN_DIR.path_join("audit_rscc.txt"))
	assert_str(_exit_code("rscc_package")).is_equal("0")
	assert_int(_lines_starting(rscc, "FAIL boundary.package ").size()).override_failure_message(
			"the RSCC package copy was not seen failing: audit_rscc.txt has no single FAIL boundary.package line").is_equal(1)
	assert_str(rscc).contains(" not an uncompressed RSRC resource, cannot scan ")
	assert_str(rscc).contains("\nAUDIT RESULT FAIL: 1 boundary FAIL line(s)")
	assert_str(_exit_code("audit_rscc")).is_equal("1")
	# TD-044: both negatives ran the audit tool audit.txt ran (whose freshness _audit() checked above).
	var audit_tool: String = str(_stamp_of(out).get("tool", NO_FIELD))
	assert_str(audit_tool).override_failure_message("audit.txt has no tool= stamp").is_not_equal(NO_FIELD)
	for label: String in ["audit_planted.txt", "audit_rscc.txt"]:
		assert_str(str(_stamp_of(_read(RUN_DIR.path_join(label))).get("tool", NO_FIELD))).override_failure_message(
				"%s was not made with audit.txt's audit tool (tool=%s): re-run run_of_record.sh" % [label, audit_tool]).is_equal(audit_tool)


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
