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
## Largest along distance (m) from a gate to its respawn on a route with a DROP edge or an OPEN_EDGE span;
## a gate further from its respawn FAILs the bake (GDD AC7, 3.5.4 rule 1). Owner decision 2026-12-04
## (core-rebuild story 030).
@export var respawn_drop_max_m: float = 40.0
## Shortest distance (m) from the line to the first corner; a nearer first corner FAILs the grid check
## (GDD AC9, 3.5.5 rule 2). Owner decision 2026-12-04 (core-rebuild story 030).
@export var first_corner_min_m: float = 60.0
## The first corner is the first gate after the line whose forward direction turns more than this angle
## (degrees) from gate 0's (GDD AC9). Owner decision 2026-12-04 (core-rebuild story 030).
@export var first_corner_angle_deg: float = 15.0
## Margin (m) added to 2 x the largest kart radius for the smallest allowed distance between two grid poses
## (GDD AC9; ADR-0004 section 10). Owner decision 2026-12-04 (core-rebuild story 030).
@export var grid_spacing_margin_m: float = 0.5
## Distance (m) a key gate on a fork lane is moved back along its forward normal before CourseBuilder's
## lane_key_separation check (ADR-0004 v3.5 section 13): the moved quad must lie outside every in-span sector of
## the fork's other lanes, so lane re-assignment (section 4 step 2b) has moved the kart onto the gate's lane
## before it crosses the gate. Default 2.0 m, more than 3 ticks at the boosted kart's 35.1 m/s (ADR-0004 v3.5
## section 14; docs/architecture/proposals/adr-0004-s4-fork-lane.md). Core-rebuild story 069.
@export var lane_key_margin_m: float = 2.0


## The problems of these settings, one line each naming the field; empty when every value is usable:
## gate_sector_tolerance_m and grid_spacing_margin_m finite and >= 0, first_corner_angle_deg finite and in
## (0, 180), every other field finite and > 0; and lateral_scan_range_m >= sample_spacing_m (the lateral scan
## steps by sample_spacing_m, so a shorter range scans nothing; story 030 review).
func validate() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for field in [&"sample_spacing_m", &"fork_merge_tolerance_m", &"lateral_scan_range_m", &"ground_cast_up_m",
			&"ground_cast_down_m", &"respawn_drop_max_m", &"first_corner_min_m", &"lane_key_margin_m"]:
		if not (field in self):
			out.append("CourseBuildSettings.%s is not a field (a typo in validate())" % field)
			continue
		var v: float = float(get(field))
		if not (is_finite(v) and v > 0.0):
			out.append("CourseBuildSettings.%s is %s (must be finite and > 0)" % [field, v])
	for field in [&"gate_sector_tolerance_m", &"grid_spacing_margin_m"]:
		var v: float = float(get(field))
		if not (is_finite(v) and v >= 0.0):
			out.append("CourseBuildSettings.%s is %s (must be finite and >= 0)" % [field, v])
	if not (is_finite(first_corner_angle_deg) and first_corner_angle_deg > 0.0 and first_corner_angle_deg < 180.0):
		out.append("CourseBuildSettings.first_corner_angle_deg is %s (must be finite and in (0, 180))" % first_corner_angle_deg)
	if is_finite(lateral_scan_range_m) and is_finite(sample_spacing_m) and lateral_scan_range_m < sample_spacing_m:
		out.append("CourseBuildSettings.lateral_scan_range_m is %s, under sample_spacing_m %s (the scan steps by it)"
				% [lateral_scan_range_m, sample_spacing_m])
	return out
