extends GdUnitTestSuite
## Core-rebuild story 050 review G5 (decision D6, review LP4): on each core track package measured here, the sectors cover
## the road and the course distance is near metric, so the contact broadphase (keyed by course distance, ADR-0003 section 7)
## cannot miss a contact the way it did on the old four-gate test track (about 2.4 m of key per world metre).
## The measurement is tools/track_sector_check.gd run as a process (as mesh_track_check_cli_test.gd runs its tool), so the
## tool and this gate share one implementation: per centre-line sample the ratio of course distance to world distance
## between consecutive samples, and the outside distance of every centre/edge sample and grid pose from its sector.
## The test track is measured along its restored authored centre line (--restore-corners=1, correct for its POLY corners).
## Castle (story 042) is NOT covered as is: the exporter resamples routes at 1 m and _restore_corners gives false corners on
## smooth curves under ~115 m radius. Castle's version of this test follows the owner's decision on
## docs/architecture/proposals/adr-0005-sector-coverage-and-metric.md (item I18: exporter route points on POLY vertices).
## Run inside the Godot lock like every suite.

const Check = preload("res://tools/track_sector_check.gd")

## Course distance per world metre along the centre line must stay inside [METRIC_MIN, METRIC_MAX] (decision D6 band).
const METRIC_MIN: float = 0.9
const METRIC_MAX: float = 1.1
## Largest outside distance (m) allowed for a road sample or a grid pose: 0 by design, plus float slack (not tuning).
const OUTSIDE_TOLERANCE_M: float = 0.1
## A band no real track meets (an exact metre per metre): the control run that proves the tool can fail.
const IMPOSSIBLE_METRIC: float = 1.0


## Runs the tool on [param track] with the band and tolerance; {"code", "text", "result"} (result: the RESULT line).
func _run(track: String, lo: float, hi: float) -> Dictionary:
	var args: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s",
			"res://tools/track_sector_check.gd", "--", "--track=%s" % track, "--restore-corners=1",
			"--metric-lo=%s" % lo, "--metric-hi=%s" % hi, "--outside-max=%s" % OUTSIDE_TOLERANCE_M]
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
	var run: Dictionary = _run("test_track", METRIC_MIN, METRIC_MAX)
	# Assert: PASS, and the reported band and outside maximum are inside the named bounds.
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_PASS)
	var parts: PackedStringArray = String(run["result"]).replace("[", "").replace("]", "").replace(",", "").split(" ", false)
	# TRACK_SECTOR RESULT PASS <track> metric <lo> <hi> outside_max <m> lost_distance <m>
	assert_str(parts[2]).is_equal("PASS")
	assert_float(parts[5].to_float()).is_greater_equal(METRIC_MIN)
	assert_float(parts[6].to_float()).is_less_equal(METRIC_MAX)
	assert_float(parts[8].to_float()).is_less_equal(OUTSIDE_TOLERANCE_M)


func test_track_sector_check_fails_a_band_the_track_cannot_meet() -> void:
	# Act: control run, so the PASS above is not a tool that cannot fail.
	var run: Dictionary = _run("test_track", IMPOSSIBLE_METRIC, IMPOSSIBLE_METRIC)
	# Assert
	assert_int(int(run["code"])).override_failure_message(run["text"]).is_equal(Check.EXIT_FAIL)
	assert_str(run["result"]).starts_with("TRACK_SECTOR RESULT FAIL test_track metric")
