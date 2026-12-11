@tool
class_name TrackImportLimits
extends Resource
## The thresholds of the track import checks (ADR-0005 section 5, I1-I18) and of the mesh track_check
## (ADR-0005 section 7), shared by both. Owned by the track pipeline; instance
## assets/data/core/track_import_limits.tres. Core-rebuild story 036.
##
## Not here, on purpose: the +-2 km bound (ADR-0001 section 1 constant, not a tunable), the kart step-up
## limit of I16 (ADR-0003 probe_lift, owned by kart physics), the route sample spacing (ADR-0004
## CourseBuildSettings.sample_spacing_m) and the exporter-side numbers (src/pipeline/track_schema.json,
## which the Python exporter reads instead of a .tres).
##
## Where a pipeline threshold and a builder threshold coincide, the pipeline fills the builder's
## CourseBuildSettings field from these limits (ADR-0004 section 14) through build_settings_from(); the
## pairs are listed in BUILDER_FIELDS. None coincide today.
##
## Values marked "Provisional" have no number in ADR-0005; they were chosen for story 036 and are
## reviewed by the check stories (038-039).
## [codeblock]
## var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
## var problems: PackedStringArray = limits.validate()  # empty = ok
## var settings: Resource = limits.build_settings_from(load("res://assets/data/core/course_build_settings.tres"))
## [/codeblock]

## CourseBuildSettings by path, not by class_name: import-time code must not rely on the script class
## cache (ADR-0005 NV-7 / NV-15, fresh clone).
const _BuildSettings = preload("res://src/core/course/course_build_settings.gd")

## Resource path of the shipped instance.
const CORE_PATH: String = "res://assets/data/core/track_import_limits.tres"

## Limits field -> CourseBuildSettings field, for each threshold the pipeline and the builder share
## (ADR-0004 section 14). Empty: no ADR-0005 threshold coincides with a builder threshold today. A field
## added to both classes under the same name must be listed here, or validate() reports it.
const BUILDER_FIELDS: Dictionary = {}

## Upper bound of ground_max_slope_deg in validate() (geometry: a slope is below vertical), not tuning.
const RIGHT_ANGLE_DEG: float = 90.0
## Upper bound of sector_corner_turn_deg in validate() (geometry: a polyline vertex turns at most 180 degrees, so
## 180 disables the I18 corner window), not tuning.
const STRAIGHT_ANGLE_DEG: float = 180.0

## I12 FAIL: ground + wall triangles above this refuse the file. ADR-0005 I12: ADR-0002 measured a flat
## query cost up to 154k triangles, so 160,000.
@export var collision_tris_fail: int = 160000
## I12 WARN: ground + wall triangles above this warn. ADR-0005 I12: 120,000.
@export var collision_tris_warn: int = 120000
## I4 FAIL: a collision extent (largest axis of the ground + wall bounds, m) under this refuses the file;
## catches a centimetre-unit export. Provisional.
@export var min_extent_m: float = 10.0
## I8 WARN: a ground triangle with an area (m^2) under this is degenerate (Jolt drops it, ADR-0002
## Verified 1). Provisional.
@export var degenerate_area_m2: float = 0.000001
## I9: a route sample counts for a wall triangle only within this distance (m). Provisional.
@export var wall_route_max_dist_m: float = 30.0
## I9: a route sample counts for a wall triangle only within this height difference (m). Provisional.
@export var wall_route_max_dy_m: float = 5.0
## I9 WARN: a wall triangle whose |normal.y| is above this is too flat to be a wall (ground rays do not see
## walls, ADR-0002). In (0, 1). Provisional.
@export var wall_flat_normal_y: float = 0.5
## I11: the probe ray is cast down this far (m) from the probe empty; also the probe cast length of
## CollisionBootCheck.load_error (ADR-0002 "Boot and load checks"). Provisional.
@export var probe_max_drop_m: float = 2.0
## Mesh track_check: the largest visual-versus-collision height gap (m) along the routes (ADR-0005
## section 7). Provisional.
@export var visual_gap_max_m: float = 0.1
## I6: a Ground or Walls node's global transform differs from identity by more than this (per component)
## refuses the file. ADR-0005 I6: 1e-5.
@export var identity_tol: float = 0.00001
## I7: a pose empty whose basis column length differs from 1 (or whose columns are not orthogonal) by more
## than this refuses the file. ADR-0005 section 2 and I7: 1e-4.
@export var pose_scale_tol: float = 0.0001
## I3: an int kk_* field whose float value differs from its rounded value by more than this refuses the
## file (glTF extras deliver ints as float, G1). ADR-0005 section 2: 1e-6.
@export var int_integral_tol: float = 0.000001
## I13: the mover key at t = 0 must equal the imported mover node's position within this (m). ADR-0005
## section 2: 1 mm.
@export var mover_key_pos_tol_m: float = 0.001
## I13: the mover key at t = 0 must equal the imported mover node's rotation within this (degrees).
## ADR-0005 section 2: 0.1 degrees.
@export var mover_key_rot_tol_deg: float = 0.1

## I16: horizontal offset (m, Godot x and z) of the four extra ground casts per route sample; must be far
## above the float32 step at track coordinates (about 1e-5 m at 100 m) and far below a real step. ADR-0005
## I16 v3.4: 1 mm.
@export var i16_cast_offset_m: float = 0.001
## I16 slope clause: a ground triangle in a drivable route corridor steeper than this (degrees, normal . up <
## cos of it) and taller than max_step_up must be on the wall layer. ADR-0003 section 5 v5: 26.5; must stay
## below the ray-reach bound (min over the core vehicles of atan(probe_lift / (max_speed x boost_speed_mult x
## SIM_DT)), 40.5 today) and below acos(wall_flat_normal_y), else the import is NOT ASSESSED under I2.
@export var ground_max_slope_deg: float = 26.5
## I18: the distance (m) between two coverage and metric samples along a route line. ADR-0005 I18 v3.4: 0.5.
@export var sector_sample_step_m: float = 0.5
## I18: the height (m) each sample is lifted above the route before its sector is looked up. ADR-0005 I18
## v3.4: 0.5.
@export var sector_sample_lift_m: float = 0.5
## I18 FAIL: a sample (or a grid pose) more than this (m) outside its sector. ADR-0005 I18 v3.4: 0.5.
@export var sector_outside_max_m: float = 0.5
## I18 FAIL: the lowest allowed main-line ratio of s change to world distance. ADR-0005 I18 v3.4: 0.9.
@export var sector_metric_min: float = 0.9
## I18 FAIL: the highest allowed main-line ratio of s change to world distance; x 2 x the largest vehicle
## reach must stay within the ADR-0003 section 7 contact window (1.1 x 2.7 = 2.97 <= 4.7 m). ADR-0005 I18
## v3.4: 1.1.
@export var sector_metric_max: float = 1.1
## I18 WARN: a main road-edge ratio over this (the window allows 4.7 / 2.7 = 1.74 at full reach). ADR-0005
## I18 v3.4: 1.7.
@export var sector_edge_metric_warn: float = 1.7
## I18 corner window (ADR-0005 I18 v3.6, owner decision 2026-12-11, story 069 AC6): a main metric step (b) is
## skipped when either of its two authored-line samples lies within one road half width of a main polyline vertex
## whose horizontal turn exceeds this (degrees); coverage (a) and grid (c) still run there. In (0, 180]; 180
## disables the window. Measured (story 069 AC6, evidence ac6_corner/; regular POLY polygons of 120 m sides, four gate
## layouts, window off): with the best layout (side-mid gates, gates 10 m before and after each vertex and one on its
## bisector) a vertex turn up to 45 deg keeps the metric in [0.9, 1.1] (0.9274..1.0780) and 51.4 deg does not
## (0.9054..1.1039; analytically the fraction between a square gate and a bisector gate runs cos(turn / 2) ..
## 1 / cos(turn / 2), out of bounds past 49.2 deg). Stadium arcs (11.25 deg) and Castle and Dungeon (no main vertex
## over 15 deg) are never windowed.
@export var sector_corner_turn_deg: float = 45.0

## The float fields that must be finite and > 0 (every float field).
const _POSITIVE_FLOATS: Array[StringName] = [&"min_extent_m", &"degenerate_area_m2", &"wall_route_max_dist_m",
		&"wall_route_max_dy_m", &"wall_flat_normal_y", &"probe_max_drop_m", &"visual_gap_max_m", &"identity_tol",
		&"pose_scale_tol", &"int_integral_tol", &"mover_key_pos_tol_m", &"mover_key_rot_tol_deg", &"i16_cast_offset_m",
		&"ground_max_slope_deg", &"sector_sample_step_m", &"sector_sample_lift_m", &"sector_outside_max_m",
		&"sector_metric_min", &"sector_metric_max", &"sector_edge_metric_warn", &"sector_corner_turn_deg"]


## The problems of these limits, one line each naming the field; empty when every value is usable:
## collision_tris_warn > 0 and below collision_tris_fail; every float finite and > 0;
## wall_flat_normal_y < 1; ground_max_slope_deg < 90; sector_corner_turn_deg <= 180; sector_metric_min < 1 <
## sector_metric_max (the
## vehicle-dependent slope bounds are the baker's I2 line, track_checks_bake.gd slope_limit_problem); every BUILDER_FIELDS pair names a field of both classes; and no field shares a
## name with a CourseBuildSettings field unless BUILDER_FIELDS lists it (ADR-0004 section 14).
func validate() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if collision_tris_warn <= 0:
		out.append("TrackImportLimits.collision_tris_warn is %d (must be > 0)" % collision_tris_warn)
	if collision_tris_fail <= collision_tris_warn:
		out.append("TrackImportLimits.collision_tris_fail is %d (must be above collision_tris_warn %d)"
				% [collision_tris_fail, collision_tris_warn])
	for field: StringName in _POSITIVE_FLOATS:
		if not (field in self):
			out.append("TrackImportLimits.%s is not a field (a typo in _POSITIVE_FLOATS)" % field)
			continue
		var v: float = float(get(field))
		if not (is_finite(v) and v > 0.0):
			out.append("TrackImportLimits.%s is %s (must be finite and > 0)" % [field, v])
	if is_finite(wall_flat_normal_y) and wall_flat_normal_y >= 1.0:
		out.append("TrackImportLimits.wall_flat_normal_y is %s (must be < 1)" % wall_flat_normal_y)
	if is_finite(ground_max_slope_deg) and ground_max_slope_deg >= RIGHT_ANGLE_DEG:
		out.append("TrackImportLimits.ground_max_slope_deg is %s (must be < %s)" % [ground_max_slope_deg, RIGHT_ANGLE_DEG])
	if is_finite(sector_corner_turn_deg) and sector_corner_turn_deg > STRAIGHT_ANGLE_DEG:
		out.append("TrackImportLimits.sector_corner_turn_deg is %s (must be <= %s)" % [sector_corner_turn_deg, STRAIGHT_ANGLE_DEG])
	if is_finite(sector_metric_min) and is_finite(sector_metric_max) and not (sector_metric_min < 1.0 and 1.0 < sector_metric_max):
		out.append("TrackImportLimits.sector_metric_min %s and sector_metric_max %s must bracket 1" % [sector_metric_min, sector_metric_max])
	out.append_array(_builder_field_problems(_BuildSettings.new()))
	return out


## A copy of [param base] with every BUILDER_FIELDS field filled from these limits (ADR-0004 section 14:
## the pipeline fills the builder's field where the thresholds coincide). [param base] is not changed;
## null gives null.
func build_settings_from(base: _BuildSettings) -> _BuildSettings:
	if base == null:
		return null
	var out: _BuildSettings = base.duplicate() as _BuildSettings
	for limits_field: StringName in BUILDER_FIELDS:
		out.set(BUILDER_FIELDS[limits_field], get(limits_field))
	return out


## The BUILDER_FIELDS and shared-name problems against [param settings].
func _builder_field_problems(settings: _BuildSettings) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var mapped: Dictionary = {}
	for limits_field: StringName in BUILDER_FIELDS:
		var settings_field: StringName = BUILDER_FIELDS[limits_field]
		mapped[limits_field] = true
		if not (limits_field in self) or not (settings_field in settings):
			out.append("TrackImportLimits.BUILDER_FIELDS %s -> %s names a missing field" % [limits_field, settings_field])
	for prop: Dictionary in get_property_list():
		if not (prop["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var name: StringName = prop["name"]
		if name in settings and not mapped.has(name):
			out.append(("TrackImportLimits.%s is also a CourseBuildSettings field; list it in BUILDER_FIELDS so the "
					+ "pipeline fills the builder from it (ADR-0004 section 14)") % name)
	return out
