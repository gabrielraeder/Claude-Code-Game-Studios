extends GdUnitTestSuite
## Core-rebuild story 035 revise (review LP6, QL G2): tools/track_check_mesh.gd run as a process. The shared stadium
## fixture (course_fixture_docs.gd) is written to user:// as <FIXTURE_ID>.json and the tool runs on it with --in=DIR
## through OS.execute (a nested headless Godot on this project), so the process exit code, the argument parsing and
## the RESULT line are checked on every suite pass. A baking run takes about the fixture bake (10 to 30 s); the
## usage runs do not bake. Run inside the Godot lock like every suite.

const Check = preload("res://tools/track_check_mesh.gd")
const Docs = preload("res://tests/integration/course/course_fixture_docs.gd")

## The fixture's track id (its JSON file name) and the user:// folder it is written to.
const FIXTURE_ID: String = "cli_fixture"
const FIXTURE_DIR: String = "user://track_check_mesh_cli"
## The broken copies the CLI runs: the fixture gate the removed-gate copy drops, and the 0.6 m ledge spec.
const REMOVED_GATE: int = 2
const LEDGE_SPEC: String = "main:10:0.6"
## A kk_index no fixture gate has.
const NO_GATE: int = 999

var _dir: String = ""


func before() -> void:
	_dir = ProjectSettings.globalize_path(FIXTURE_DIR)
	DirAccess.make_dir_recursive_absolute(_dir)
	var f: FileAccess = FileAccess.open(_dir.path_join("%s.json" % FIXTURE_ID), FileAccess.WRITE)
	f.store_string(JSON.stringify(Docs.fixture_doc()))
	f.close()


## Runs the tool with [param extra] user args; {"code": exit code, "text": stdout and stderr, CR removed}.
func _run(extra: Array) -> Dictionary:
	var args: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "res://tools/track_check_mesh.gd", "--"]
	for a: String in extra:
		args.append(a)
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, output, true)
	var text: String = "\n".join(PackedStringArray(output)).replace("\r", "")
	print("track_check_mesh %s -> exit %d\n%s" % [" ".join(PackedStringArray(extra)), code, text])
	return {"code": code, "text": text}


func _fixture_args(extra: Array) -> Array:
	return ["--in=%s" % _dir, "--track=%s" % FIXTURE_ID] + extra


func test_clean_fixture_run_exits_0_with_a_stamp_and_result_pass() -> void:
	var run: Dictionary = _run(_fixture_args([]))
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_PASS)
	assert_str(run["text"]).contains("# stamp tool=")
	assert_str(run["text"]).contains("RESULT PASS: track_check_mesh %s," % FIXTURE_ID)


func test_broken_copies_exit_1_with_result_fail() -> void:
	var removed: Dictionary = _run(_fixture_args(["--remove-gate=%d" % REMOVED_GATE]))
	assert_int(int(removed["code"])).override_failure_message(removed["text"]).is_equal(Check.EXIT_FAIL)
	assert_str(removed["text"]).contains("RESULT FAIL: track_check_mesh %s (copy: gate %d removed)," % [FIXTURE_ID, REMOVED_GATE])
	var ledge: Dictionary = _run(_fixture_args(["--ledge=%s" % LEDGE_SPEC]))
	assert_int(int(ledge["code"])).override_failure_message(ledge["text"]).is_equal(Check.EXIT_FAIL)
	assert_str(ledge["text"]).contains("RESULT FAIL: track_check_mesh %s (copy: ledge %s)," % [FIXTURE_ID, LEDGE_SPEC])
	assert_str(ledge["text"]).contains("\nFAIL %s route main sample" % Check.CHECK_STEP_UP)


func test_a_gate_the_track_lacks_exits_1() -> void:
	var run: Dictionary = _run(_fixture_args(["--remove-gate=%d" % NO_GATE]))
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_FAIL)
	assert_str(run["text"]).contains("FAIL input --remove-gate=%d names no gate" % NO_GATE)


func test_bad_command_lines_exit_2_without_baking() -> void:
	var cases: Array = [
		[["--in=%s" % _dir], "--track=ID is required"],
		[_fixture_args(["--remove-gate=abc"]), "--remove-gate=abc is not an integer gate index"],
		[_fixture_args(["--legde=x"]), "unknown argument '--legde=x'"],
		[_fixture_args(["--ledge=main:ten:0.6"]), "--ledge=main:ten:0.6: 'ten' is not a number"],
	]
	for c: Array in cases:
		var run: Dictionary = _run(c[0])
		assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_USAGE)
		assert_str(run["text"]).contains("FAIL input %s" % c[1])
		assert_str(run["text"]).not_contains("builder.")
