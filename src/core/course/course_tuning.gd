@tool
class_name CourseTuning
extends Resource
## Progress tuning of the course (ADR-0004 section 2 "Tuning"; design/gdd/course-data.md section 7). One
## shared instance, assets/data/core/course_tuning.tres; a per-track override can come later only through the
## TrackDef catalog entry (Race Flow). Read by CourseProgress (stories 031-032). Core-rebuild story 028.
##
## progress_rate_cap and progress_slack are ported from the frozen game. The other five are provisional:
## ADR-0004 leaves them to the course progress story, from playtest values; the shipped values sit inside
## the GDD section 7 safe ranges.
## [codeblock]
## var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
## var problems: PackedStringArray = tuning.validate()  # empty = ok
## [/codeblock]

## Resource path of the shared instance.
const CORE_PATH: String = "res://assets/data/core/course_tuning.tres"

## Cap on how fast the smoothed race distance may move, as a multiple of the distance driven (GDD 4.3;
## frozen value 1.95; safe range 1.5 - 2.5).
@export var progress_rate_cap: float = 1.95
## Distance (m) the smoothed race distance may move while standing still (frozen const 0.03; safe range
## 0.01 - 0.1 m).
@export var progress_slack: float = 0.03
## An off-course kart runs the full search at most once every this many ticks, staggered by registry slot
## (ADR-0004 section 4). Provisional (GDD safe range 4 - 15 ticks).
@export var offcourse_search_interval_ticks: int = 8
## Backward distance (m) that sets the wrong-way flag. Provisional (GDD safe range 5 - 20 m).
@export var wrong_way_distance: float = 10.0
## Forward distance (m) that clears the wrong-way flag. Provisional (GDD safe range 2 - 10 m).
@export var wrong_way_clear: float = 5.0
## Outside distance (m) beyond which the kart is off course and progress is held. Provisional (GDD safe
## range 2 - 6 m).
@export var lost_distance: float = 4.0
## Search window (m, each way) of RouteCursor's windowed locate. Provisional (GDD safe range 10 - 40 m).
@export var locate_window_m: float = 20.0


## The problems of this tuning, one line each naming the field; empty when every value is usable:
## every float finite and > 0, offcourse_search_interval_ticks >= 1. Safe ranges are proposals and are
## not refused.
func validate() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for field in [&"progress_rate_cap", &"progress_slack", &"wrong_way_distance", &"wrong_way_clear", &"lost_distance", &"locate_window_m"]:
		if not (field in self):
			out.append("CourseTuning.%s is not a field (a typo in validate())" % field)
			continue
		var v: float = float(get(field))
		if not (is_finite(v) and v > 0.0):
			out.append("CourseTuning.%s is %s (must be finite and > 0)" % [field, v])
	if offcourse_search_interval_ticks < 1:
		out.append("CourseTuning.offcourse_search_interval_ticks is %d (must be >= 1)" % offcourse_search_interval_ticks)
	return out


## Schema version of pack_native(); the native CourseRuntime asserts it (ADR-0007 section 2). Core-rebuild story 031.
const NATIVE_SCHEMA_VERSION: int = 1


## Plain data for CourseRuntime.reload_config (ADR-0007 section 2, core-rebuild story 031). Keys, in order:
## schema_version (int), progress_rate_cap (float, ratio), progress_slack (float, m), offcourse_search_interval_ticks
## (int, ticks), wrong_way_distance, wrong_way_clear, lost_distance and locate_window_m (float, m). Pinned by
## tests/unit/course/course_progress_test.gd.
func pack_native() -> Dictionary:
	return {
		"schema_version": NATIVE_SCHEMA_VERSION,
		"progress_rate_cap": progress_rate_cap,
		"progress_slack": progress_slack,
		"offcourse_search_interval_ticks": offcourse_search_interval_ticks,
		"wrong_way_distance": wrong_way_distance,
		"wrong_way_clear": wrong_way_clear,
		"lost_distance": lost_distance,
		"locate_window_m": locate_window_m,
	}
