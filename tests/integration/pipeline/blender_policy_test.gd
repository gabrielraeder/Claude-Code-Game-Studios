extends GdUnitTestSuite
## Core-rebuild story 037, owner decision 2026-12-05: the Blender-missing policy of the Blender suites,
## decided in one place (pipeline_test_tools.gd blender_decision()). On CI (CI set and non-empty) a missing
## Blender fails; on a dev machine it skips with a warning naming the missing executable; a present
## Blender runs. The environment and the file lookup are injected, so these tests never read the real
## environment or the disk. Lives beside the helper it tests (tests/unit/pipeline/ is story 038's folder).

const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")
## A Blender path that only the injected lookups below know about.
const FAKE_BLENDER: String = "D:/fake/blender.exe"


## An env lookup that answers from [param vars] and "" for anything else (an unset variable).
func _env(vars: Dictionary) -> Callable:
	return _env_value.bind(vars)


## A file lookup that finds exactly the paths in [param present].
func _files(present: Array) -> Callable:
	return _file_present.bind(present)


func _env_value(name: String, vars: Dictionary) -> String:
	return str(vars.get(name, ""))


func _file_present(path: String, present: Array) -> bool:
	return present.has(path)


func test_ci_set_and_blender_missing_fails_naming_the_path() -> void:
	# Arrange
	var env: Callable = _env({"CI": "true"})
	# Act
	var d: Dictionary = Tools.blender_decision(env, _files([]))
	# Assert
	assert_int(d["policy"]).is_equal(Tools.BlenderPolicy.FAIL)
	assert_str(d["path"]).is_equal(Tools.DEFAULT_BLENDER)
	assert_str(d["message"]).contains(Tools.DEFAULT_BLENDER)
	assert_str(d["message"]).contains("fails")


func test_ci_unset_and_blender_missing_skips_with_a_warning_naming_the_path() -> void:
	# Arrange
	var env: Callable = _env({"BLENDER": FAKE_BLENDER})
	# Act
	var d: Dictionary = Tools.blender_decision(env, _files([]))
	# Assert
	assert_int(d["policy"]).is_equal(Tools.BlenderPolicy.SKIP)
	assert_str(d["message"]).starts_with("WARNING: Blender not found at '%s'" % FAKE_BLENDER)
	assert_str(d["message"]).contains("SKIPPED")


func test_ci_empty_string_counts_as_unset_and_skips() -> void:
	# Arrange: set but empty is not a CI run
	var env: Callable = _env({"CI": ""})
	# Act
	var d: Dictionary = Tools.blender_decision(env, _files([]))
	# Assert
	assert_int(d["policy"]).is_equal(Tools.BlenderPolicy.SKIP)


func test_blender_present_runs_on_ci_and_on_a_dev_machine() -> void:
	# Arrange
	var present: Callable = _files([FAKE_BLENDER])
	# Act
	var on_ci: Dictionary = Tools.blender_decision(_env({"CI": "1", "BLENDER": FAKE_BLENDER}), present)
	var on_dev: Dictionary = Tools.blender_decision(_env({"BLENDER": FAKE_BLENDER}), present)
	# Assert
	assert_int(on_ci["policy"]).is_equal(Tools.BlenderPolicy.RUN)
	assert_int(on_dev["policy"]).is_equal(Tools.BlenderPolicy.RUN)
	assert_str(on_ci["message"]).is_empty()
	assert_str(on_dev["path"]).is_equal(FAKE_BLENDER)


func test_default_path_is_looked_up_when_blender_env_is_unset() -> void:
	# Arrange
	var env: Callable = _env({"CI": "1"})
	# Act
	var d: Dictionary = Tools.blender_decision(env, _files([Tools.DEFAULT_BLENDER]))
	# Assert
	assert_int(d["policy"]).is_equal(Tools.BlenderPolicy.RUN)
	assert_str(d["path"]).is_equal(Tools.DEFAULT_BLENDER)
