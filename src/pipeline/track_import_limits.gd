@tool
class_name TrackImportLimits
extends Resource
## The thresholds of the track import checks (ADR-0005 section 5, I1-I16) and of the mesh track_check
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

## The float fields that must be finite and > 0 (every float field).
const _POSITIVE_FLOATS: Array[StringName] = [&"min_extent_m", &"degenerate_area_m2", &"wall_route_max_dist_m",
		&"wall_route_max_dy_m", &"wall_flat_normal_y", &"probe_max_drop_m", &"visual_gap_max_m", &"identity_tol",
		&"pose_scale_tol", &"int_integral_tol", &"mover_key_pos_tol_m", &"mover_key_rot_tol_deg"]


## The problems of these limits, one line each naming the field; empty when every value is usable:
## collision_tris_warn > 0 and below collision_tris_fail; every float finite and > 0;
## wall_flat_normal_y < 1; every BUILDER_FIELDS pair names a field of both classes; and no field shares a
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
