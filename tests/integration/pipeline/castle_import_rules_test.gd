extends GdUnitTestSuite
## Core-rebuild story 069 AC9: Castle Circuit imports under the accepted import rules (legacy waivers, I16 five casts
## and slope clause, I18 sector coverage with the D12 edge road test, lane separation) with no FAIL and no
## NOT_ASSESSED, and its package loads.
##
## The run of record is story 042's (production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh: the
## .blend, the export and the import take minutes and need Blender, so they run outside gdUnit inside the Godot lock).
## This suite reads its retained track_build.txt and castle_circuit.import.log; track_build.txt carries the "# stamp"
## line (blend, glb and the importer inputs hash of tools/legacy_blend_compare.gd inputs_sha256()), recomputed here: a
## changed .blend, .glb or importer input fails "stale evidence" until the run of record is re-run. The package load
## runs in process on the package the editor import wrote (TrackLoader refuses a package stale against the .glb).
## castle_bootstrap_test.gd (story 042) asserts the same RESULT line for its AC2; this suite adds the per-rule lines.

const Compare = preload("res://tools/legacy_blend_compare.gd")
const _Loaded = preload("res://src/pipeline/loaded_track.gd")

const RUN_DIR: String = "res://production/qa/evidence/core-rebuild-story-042/run_of_record"
const BLEND: String = "res://art_src/tracks/castle_circuit.blend"
const GLB: String = "res://assets/tracks/core/castle_circuit/castle_circuit.glb"
const TRACK_ID: StringName = &"castle_circuit"
const LINE_PREFIX: String = "TRACK_IMPORT "
const RESULT_PASS: String = "TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed,"
const BUILD_RESULT: String = "TRACK_BUILD RESULT PASS castle_circuit: " + RESULT_PASS
## Checks that must PASS outright, each with exactly one line (the story 069 rules and the checks they feed).
const PASS_ONCE: Array[String] = ["I2", "I8", "I15.first_corner", "I15.lane_key_separation", "I15.fork_lanes",
		"I15.gate_sectors", "I16"]
## Checks whose verdict is WARN (the legacy waiver mesh's possibly-flipped faces for I9, edge ratio WARNs for I18):
## at least one WARN line and no PASS line for them.
const WARN_ONLY: Array[String] = ["I9", "I18"]
## The accepted rules' own words in the PASS lines.
const RULE_TEXTS: Dictionary = {
	"I15.first_corner": "each at least 35.000 m after the line",
	"I15.lane_key_separation": "clear of the other lanes 2.000 m before the gate",
	"I15.fork_lanes": "3 fork(s), each with a merge",
	"I16": "five casts",
}
const I16_SLOPE_TEXT: String = "none in a route corridor"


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


func _lines_starting(out: String, prefix: String) -> PackedStringArray:
	var got: PackedStringArray = PackedStringArray()
	for line in out.split("\n"):
		if line.begins_with(prefix):
			got.append(line)
	return got


## The retained import log, after checking track_build.txt's stamp against the current .blend, .glb and inputs.
func _fresh_import_log() -> String:
	var build: String = _read(RUN_DIR.path_join("track_build.txt"))
	var stamp: Dictionary = _stamp_of(build)
	assert_bool(stamp.is_empty()).override_failure_message("no track_build.txt or no # stamp line under %s" % RUN_DIR).is_false()
	var now: Dictionary = {"blend": Compare.raw_sha256(BLEND), "glb": Compare.raw_sha256(GLB), "inputs": Compare.inputs_sha256()}
	for key: String in now:
		assert_str(str(stamp.get(key, "none"))).override_failure_message(
				"stale evidence: track_build.txt: %s changed since the run of record; re-run run_of_record.sh (story-042 evidence README)" % key).is_equal(str(now[key]))
	assert_str(build).contains(BUILD_RESULT)
	return _read(RUN_DIR.path_join("castle_circuit.import.log"))


func test_ac9_run_of_record_result_is_pass_with_no_fail_or_not_assessed() -> void:
	var text: String = _fresh_import_log()
	assert_int(_lines_starting(text, "TRACK_IMPORT RESULT ").size()).is_equal(1)
	assert_str(text).contains(RESULT_PASS)
	var bad: PackedStringArray = _lines_starting(text, "TRACK_IMPORT FAIL ")
	bad.append_array(_lines_starting(text, "TRACK_IMPORT NOT_ASSESSED "))
	assert_int(bad.size()).override_failure_message("\n".join(bad.slice(0, 30))).is_equal(0)
	# Every TRACK_IMPORT line is a PASS, a WARN or the RESULT.
	for line: String in _lines_starting(text, LINE_PREFIX):
		var verdict: String = line.get_slice(" ", 1)
		assert_bool(verdict in ["PASS", "WARN", "RESULT"]).override_failure_message("unexpected line: %s" % line).is_true()


func test_ac9_each_accepted_rule_has_its_pass_line() -> void:
	var text: String = _fresh_import_log()
	for id: String in PASS_ONCE:
		assert_int(_lines_starting(text, "TRACK_IMPORT PASS %s " % id).size()).override_failure_message("no single PASS %s line" % id).is_equal(1)
	for id: String in RULE_TEXTS:
		assert_str(_lines_starting(text, "TRACK_IMPORT PASS %s " % id)[0]).contains(RULE_TEXTS[id])
	assert_str(_lines_starting(text, "TRACK_IMPORT PASS I16 ")[0]).contains(I16_SLOPE_TEXT)
	for id: String in WARN_ONLY:
		assert_int(_lines_starting(text, "TRACK_IMPORT WARN %s " % id).size()).override_failure_message("no WARN %s" % id).is_greater(0)
		assert_int(_lines_starting(text, "TRACK_IMPORT PASS %s " % id).size()).is_equal(0)


func test_ac9_castle_package_loads() -> void:
	var loaded: _Loaded = _Loaded.new()
	var err: Error = TrackLoader.new().load_track(TRACK_ID, false, loaded)
	assert_int(err).override_failure_message("castle_circuit package does not load: %s" % loaded.problem).is_equal(OK)
	assert_object(loaded.course).is_not_null()
	assert_object(loaded.query).is_not_null()
	loaded.dispose()
