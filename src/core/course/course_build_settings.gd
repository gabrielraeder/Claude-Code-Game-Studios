@tool
class_name CourseBuildSettings
extends Resource
## What CourseBuilder needs to bake a course (ADR-0004 section 14; design/gdd/course-data.md section 7):
## sample spacing, fork/merge tolerance, the lateral scan range, the ground-cast limits and the gate-sector
## tolerance. Owned by Course Data; instance assets/data/core/course_build_settings.tres. The pipeline
## loads it and passes it to CourseBuilder.build() (stories 029-030), filling a field from its own limits
## where a pipeline threshold and a builder threshold coincide. Core-rebuild story 028.
##
## Only sample_spacing_m has a value in ADR-0004 (1.0 m). The others are provisional, chosen for story 028
## and reviewed by the builder stories.
## [codeblock]
## var settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
## var problems: PackedStringArray = settings.validate()  # empty = ok
## [/codeblock]

## Resource path of the shipped instance.
const CORE_PATH: String = "res://assets/data/core/course_build_settings.tres"

## Route sample spacing (m), copied into CourseRoute.spacing; also the spacing of ADR-0005's wall check I9
## (ADR-0004 section 14; safe range 0.5 - 2.0 m).
@export var sample_spacing_m: float = 1.0
## Largest 3D distance (m) from an open branch or cut route's first / last sample to the nearest point of
## another route for the fork / merge to be found; beyond it the bake FAILs (GDD E6; safe range 0.5 - 2.0 m).
## Provisional.
@export var fork_merge_tolerance_m: float = 1.0
## Lateral scan range (m) of the bake's clearance sweeps on each side of a route sample; clear_left /
## clear_right equal it when the side is clear. Provisional.
@export var lateral_scan_range_m: float = 30.0
## Height (m) above a sample or pose that a bake ground cast starts from. Provisional.
@export var ground_cast_up_m: float = 2.0
## Length (m) below a sample or pose that a bake ground cast reaches; a ground point further down is a miss.
## Provisional.
@export var ground_cast_down_m: float = 10.0
## Gate-sector rule tolerance (m): a corner of the next gate may lie this far behind the previous gate's
## plane (and the reverse) and the sector still passes (ADR-0004 section 3 "Bake rule"). Provisional.
@export var gate_sector_tolerance_m: float = 0.01


## The problems of these settings, one line each naming the field; empty when every value is usable:
## gate_sector_tolerance_m finite and >= 0, every other field finite and > 0.
func validate() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for field in [&"sample_spacing_m", &"fork_merge_tolerance_m", &"lateral_scan_range_m", &"ground_cast_up_m", &"ground_cast_down_m"]:
		if not (field in self):
			out.append("CourseBuildSettings.%s is not a field (a typo in validate())" % field)
			continue
		var v: float = float(get(field))
		if not (is_finite(v) and v > 0.0):
			out.append("CourseBuildSettings.%s is %s (must be finite and > 0)" % [field, v])
	if not (is_finite(gate_sector_tolerance_m) and gate_sector_tolerance_m >= 0.0):
		out.append("CourseBuildSettings.gate_sector_tolerance_m is %s (must be finite and >= 0)" % gate_sector_tolerance_m)
	return out
