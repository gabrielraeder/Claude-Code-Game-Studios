extends GdUnitTestSuite
## Core-rebuild story 050 review G5 (decision D6, review LP4): on each core track package measured here, the sectors cover
## the road and the course distance is near metric, so the contact broadphase (keyed by course distance, ADR-0003 section 7)
## cannot miss a contact the way it did on the old four-gate test track (about 2.4 m of key per world metre).
## Since story 069 (AC6, D13) tools/track_sector_check.gd runs the import check I18 (check_i18_sector_metric) on the
## loaded package with the import's inputs (shipped TrackImportLimits, SurfaceSet, CourseBuildSettings, legacy waivers
## and the package's CollisionQuery for the D12 edge road test), so this gate and the import share one implementation and
## one verdict. The tool runs as a process (as mesh_track_check_cli_test.gd runs its tool). The package keeps the baked
## routes, not the authored polylines, so the tool reads them from the track's .glb as the import does (tool header).
## Run inside the Godot lock like every suite.

const Check = preload("res://tools/track_sector_check.gd")

## The control run's band: valid (brackets 1, as TrackImportLimits.validate() requires) but narrower than any real
## track's course distance per world metre, so the tool must FAIL the metric (not tuning: the control's input).
const IMPOSSIBLE_METRIC_MIN: float = 0.9999
const IMPOSSIBLE_METRIC_MAX: float = 1.0001
## Where the control run's TrackImportLimits copy is written (removed after the test).
const CONTROL_LIMITS_PATH: String = "user://course_sector_coverage_control_limits.tres"
## Story 042's Castle Circuit package (gitignored; tools/track_build.sh castle_circuit builds it).
const CASTLE_PACKAGE: String = "res://assets/tracks/core/castle_circuit/castle_circuit.track.res"


func after_test() -> void:
	if FileAccess.file_exists(CONTROL_LIMITS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CONTROL_LIMITS_PATH))


## Runs the tool on [param track] with [param extra] arguments; {"code", "text", "result"} (result: the RESULT line).
func _run(track: String, extra: PackedStringArray = PackedStringArray()) -> Dictionary:
	var args: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s",
			"res://tools/track_sector_check.gd", "--", "--track=%s" % track]
	args.append_array(extra)
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, output, true)
	var text: String = "\n".join(PackedStringArray(output)).replace("\r", "")
	print("track_sector_check %s -> exit %d\n%s" % [" ".join(args.slice(6)), code, text])
	var result: String = ""
	for line in text.split("\n"):
		if line.begins_with("TRACK_SECTOR RESULT"):
			result = line
	return {"code": code, "text": text, "result": result}


func test_test_track_sectors_cover_the_road_and_course_distance_is_near_metric() -> void:
	# Act
	var run: Dictionary = _run("test_track")
	# Assert: the import's verdict on the package: PASS, every edge sample on the road inside its sector.
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_PASS)
	assert_str(run["result"]).starts_with("TRACK_SECTOR RESULT PASS test_track")
	assert_str(run["result"]).contains("edge samples off the road not tested for (a)")
	assert_str(run["text"]).not_contains("TRACK_SECTOR I18 FAIL")
	assert_str(run["text"]).contains("TRACK_SECTOR authored lines from res://assets/tracks/core/test_track/test_track.glb")


## Story 050's Castle half (Held at Blocked "To finish"): the same verdict on story 042's Castle package, with the import's
## accepted legacy waivers for castle_circuit (ADR-0004 v3.6 I18 (a) row). The package is gitignored: without it the case
## skips (build it with tools/track_build.sh castle_circuit).
func test_castle_circuit_sectors_cover_the_road_and_course_distance_is_near_metric(do_skip := not FileAccess.file_exists(CASTLE_PACKAGE), skip_reason := "the Castle package is not on this machine (gitignored): build it with tools/track_build.sh castle_circuit (story 042)") -> void:
	# Act
	var run: Dictionary = _run("castle_circuit")
	# Assert
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_PASS)
	assert_str(run["result"]).starts_with("TRACK_SECTOR RESULT PASS castle_circuit")
	assert_str(run["text"]).not_contains("TRACK_SECTOR I18 FAIL")
	assert_str(run["text"]).contains("TRACK_SECTOR authored lines from res://assets/tracks/core/castle_circuit/castle_circuit.glb")


func test_track_sector_check_fails_a_band_the_track_cannot_meet() -> void:
	# Arrange: a copy of the shipped limits with a band no real track meets.
	var limits: TrackImportLimits = (load(TrackImportLimits.CORE_PATH) as TrackImportLimits).duplicate() as TrackImportLimits
	limits.sector_metric_min = IMPOSSIBLE_METRIC_MIN
	limits.sector_metric_max = IMPOSSIBLE_METRIC_MAX
	assert_int(ResourceSaver.save(limits, CONTROL_LIMITS_PATH)).is_equal(OK)
	# Act: control run, so the PASS above is not a tool that cannot fail.
	var run: Dictionary = _run("test_track", PackedStringArray(["--limits=%s" % CONTROL_LIMITS_PATH]))
	# Assert
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_FAIL)
	assert_str(run["result"]).starts_with("TRACK_SECTOR RESULT FAIL test_track")
	assert_str(run["text"]).contains("TRACK_SECTOR I18 %s" % "FAIL")
	assert_str(run["text"]).contains("metric")
	assert_str(run["text"]).contains("outside [%s, %s]" % [IMPOSSIBLE_METRIC_MIN, IMPOSSIBLE_METRIC_MAX])


func test_track_sector_check_refuses_limits_that_do_not_validate() -> void:
	# Arrange: a band that does not bracket 1 (TrackImportLimits.validate refuses it).
	var limits: TrackImportLimits = (load(TrackImportLimits.CORE_PATH) as TrackImportLimits).duplicate() as TrackImportLimits
	limits.sector_metric_min = IMPOSSIBLE_METRIC_MAX
	assert_int(ResourceSaver.save(limits, CONTROL_LIMITS_PATH)).is_equal(OK)
	# Act
	var run: Dictionary = _run("test_track", PackedStringArray(["--limits=%s" % CONTROL_LIMITS_PATH]))
	# Assert
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_USAGE)
	assert_str(run["result"]).contains("does not validate")
