@tool
class_name LegacyTrackWaivers
extends Resource
## The per-track waivers of the frozen legacy tracks (ADR-0004 section 14 v3.5, "Legacy track waivers";
## ADR-0005 section 5 I9 and section 6 v3.4). One shipped instance, assets/data/core/legacy_track_waivers.tres.
## The pipeline is its only reader: it checks the entries (problems(), an I2 FAIL line per bad entry), applies
## a track's CourseBuildSettings entries after TrackImportLimits.build_settings_from() (apply_settings()), lets
## I9 raise wall_route_max_dist_m for one named wall mesh (limit_for()), and hashes only the values applied to
## the baked track into its bake_key (key_text()). The builder never sees this class (ADR-0004 section 14).
## Loaded by preload path, never by class_name (ADR-0005 NV-7). Core-rebuild story 069.
## [codeblock]
## var w: Resource = load(LegacyTrackWaivers.CORE_PATH)
## var problems: PackedStringArray = w.problems(build_settings, limits)  # empty = usable
## var settings: Resource = w.apply_settings(limits.build_settings_from(build_settings), &"castle_circuit")
## [/codeblock]

const _Waiver = preload("res://src/pipeline/legacy_track_waiver.gd")

## Resource path of the shipped instance.
const CORE_PATH: String = "res://assets/data/core/legacy_track_waivers.tres"
## The only track ids an entry may name (ADR-0004 section 14: the pipeline's fixed legacy list).
const LEGACY_TRACK_IDS: Array[StringName] = [&"castle_circuit", &"dungeon_depths"]
## Direction of an allow-list row: the waiver may only lower the shared value.
const LOWER: int = -1
## Direction of an allow-list row: the waiver may only raise the shared value.
const RAISE: int = 1
## ALLOW_LIST owner: CourseBuildSettings (applied by apply_settings()).
const OWNER_SETTINGS: String = "CourseBuildSettings"
## ALLOW_LIST owner: TrackImportLimits (read by the check through limit_for()).
const OWNER_LIMITS: String = "TrackImportLimits"
## The allow-list (ADR-0004 section 14 v3.5, sector_outside_max_m added by v3.6 (story 069 D9, I18 (a) coverage,
## read through track_limit()); a new row is an ADR amendment, never a code-only change):
## field -> {owner: the class holding the shared value, direction: LOWER or RAISE (measured is rounded down
## for LOWER, up for RAISE), per_mesh: the waiver names one wall mesh (required) instead of the whole track}.
const ALLOW_LIST: Dictionary = {
	&"first_corner_min_m": {"owner": OWNER_SETTINGS, "direction": LOWER, "per_mesh": false},
	&"wall_route_max_dist_m": {"owner": OWNER_LIMITS, "direction": RAISE, "per_mesh": true},
	&"sector_outside_max_m": {"owner": OWNER_LIMITS, "direction": RAISE, "per_mesh": false},
}
## The rounding step of every waiver value (ADR-0004 section 14: "rounded ... to 0.1 m"); an ADR rule, not tuning.
const ROUND_STEP_M: float = 0.1
## Float tolerance of the rounding and direction compares (not tuning).
const EPS: float = 1e-6

## The waivers, at most one per (track_id, field, mesh).
@export var entries: Array[_Waiver] = []


## The problems of the entries, one line each naming the entry (index, track and field); empty when every
## entry is usable. [param settings] (CourseBuildSettings) and [param limits] (TrackImportLimits) hold the
## shared values the direction is judged against; a missing one is a problem for the rows it owns.
func problems(settings: Object, limits: Object) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	for i: int in entries.size():
		var w: _Waiver = entries[i]
		if w == null:
			out.append("legacy_track_waivers entry %d is empty" % i)
			continue
		var label: String = "legacy_track_waivers entry %d (%s %s)" % [i, w.track_id, w.field]
		if not LEGACY_TRACK_IDS.has(w.track_id):
			out.append("%s: track id %s is not a legacy track (only %s may carry a waiver)" % [label, w.track_id, LEGACY_TRACK_IDS])
		if not ALLOW_LIST.has(w.field):
			out.append("%s: field %s is not on the allow-list %s (a new row is an ADR amendment)" % [label, w.field, ALLOW_LIST.keys()])
			continue
		var row: Dictionary = ALLOW_LIST[w.field]
		if w.reason.strip_edges().is_empty():
			out.append("%s: the reason is empty (name the story and the evidence)" % label)
		if bool(row["per_mesh"]) and w.mesh == &"":
			out.append("%s: %s is per mesh; name the one wall mesh it raises" % [label, w.field])
		elif not bool(row["per_mesh"]) and w.mesh != &"":
			out.append("%s: mesh %s set on %s, which is not a per-mesh field" % [label, w.mesh, w.field])
		var key: String = "%s/%s/%s" % [w.track_id, w.field, w.mesh]
		if seen.has(key):
			out.append("%s: a second entry for the same track, field and mesh (entry %d)" % [label, seen[key]])
		seen[key] = i
		out.append_array(_value_problems(label, w, row, settings, limits))
	return out


## The entries of [param track_id], in file order.
func for_track(track_id: StringName) -> Array[_Waiver]:
	var out: Array[_Waiver] = []
	for w: _Waiver in entries:
		if w != null and w.track_id == track_id:
			out.append(w)
	return out


## The bake_key text of [param track_id] (ADR-0004 section 14, ADR-0005 section 6): its applied waivers as
## "field=value" lines ("field@mesh=value" for a per-mesh entry), sorted, joined by LF; "" with no entry, so a
## track without one keeps its bake_key.
func key_text(track_id: StringName) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for w: _Waiver in for_track(track_id):
		var name: String = String(w.field) if w.mesh == &"" else "%s@%s" % [w.field, w.mesh]
		lines.append("%s=%s" % [name, w.value])
	lines.sort()
	return "\n".join(lines)


## A copy of [param settings] (CourseBuildSettings) with the whole-track OWNER_SETTINGS waivers of
## [param track_id] applied; [param settings] is not changed. Call it on the result of
## TrackImportLimits.build_settings_from(), so the builder still sees one CourseBuildSettings. null gives null.
func apply_settings(settings: Resource, track_id: StringName) -> Resource:
	if settings == null:
		return null
	var out: Resource = settings.duplicate()
	for w: _Waiver in for_track(track_id):
		if ALLOW_LIST.has(w.field) and ALLOW_LIST[w.field]["owner"] == OWNER_SETTINGS and w.mesh == &"" and w.field in out:
			out.set(w.field, w.value)
	return out


## The value of [param field] for the wall mesh [param mesh] of [param track_id]: the waiver scoped to that
## mesh, else [param shared] (every other mesh and every other track keeps the shared limit).
func limit_for(track_id: StringName, field: StringName, mesh: StringName, shared: float) -> float:
	for w: _Waiver in for_track(track_id):
		if w.field == field and w.mesh != &"" and w.mesh == mesh:
			return w.value
	return shared


## The value of the whole-track [param field] (an OWNER_LIMITS row that is not per mesh, e.g.
## sector_outside_max_m for I18 (a)) for [param track_id]: its waiver, else [param shared] (every other track
## keeps the shared limit).
func track_limit(track_id: StringName, field: StringName, shared: float) -> float:
	for w: _Waiver in for_track(track_id):
		if w.field == field and w.mesh == &"" and ALLOW_LIST.has(field) and ALLOW_LIST[field]["owner"] == OWNER_LIMITS \
				and not bool(ALLOW_LIST[field]["per_mesh"]):
			return w.value
	return shared


## The direction and rounding problems of one entry.
static func _value_problems(label: String, w: _Waiver, row: Dictionary, settings: Object, limits: Object) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not (is_finite(w.measured) and w.measured > 0.0) or not is_finite(w.value):
		out.append("%s: value %s and measured %s must be finite, measured > 0" % [label, w.value, w.measured])
		return out
	var lower: bool = int(row["direction"]) == LOWER
	var steps: float = w.measured / ROUND_STEP_M
	var rounded: float = (floorf(steps + EPS) if lower else ceilf(steps - EPS)) * ROUND_STEP_M
	if absf(w.value - rounded) > EPS:
		out.append("%s: value %s is not measured %s rounded %s to %s m (expected %s)" % [
				label, w.value, w.measured, "down" if lower else "up", ROUND_STEP_M, snappedf(rounded, ROUND_STEP_M)])
	var holder: Object = settings if row["owner"] == OWNER_SETTINGS else limits
	if holder == null or not (w.field in holder):
		out.append("%s: no %s to judge the direction against" % [label, row["owner"]])
		return out
	var shared: float = float(holder.get(w.field))
	if (lower and w.value > shared + EPS) or (not lower and w.value < shared - EPS):
		out.append("%s: value %s %s the shared %s %s; this field may only be %s" % [
				label, w.value, "raises" if lower else "lowers", w.field, shared, "lowered" if lower else "raised"])
	return out
