@tool
class_name LegacyTrackWaiver
extends Resource
## One per-track waiver of a frozen legacy track (ADR-0004 section 14 v3.5, "Legacy track waivers"; ADR-0005
## section 5 I9 v3.4). An entry of LegacyTrackWaivers.entries; the rules an entry must meet (known track id,
## allow-listed field, direction, rounding, reason, mesh) are checked by LegacyTrackWaivers.problems().
## Its own file on purpose: Godot 4.8 refuses a script that inherits its own inner class, and the importer
## loads it by preload path (ADR-0005 NV-7). Core-rebuild story 069.

## The kk_track_id of the waived track; must be in LegacyTrackWaivers.LEGACY_TRACK_IDS.
@export var track_id: StringName = &""
## The waived field; must be a row of LegacyTrackWaivers.ALLOW_LIST.
@export var field: StringName = &""
## The waived value; moves the rule only in the allowed direction and equals [member measured] rounded in
## that direction to LegacyTrackWaivers.ROUND_STEP_M.
@export var value: float = 0.0
## The measured value the waiver is rounded from (the track's own figure, from the named evidence).
@export var measured: float = 0.0
## Why the track needs it; required, names the story and the evidence.
@export var reason: String = ""
## The one wall mesh (Blender object name, the imported node name) the waiver is scoped to; only a per-mesh
## field (ALLOW_LIST per_mesh) may set it, and a per-mesh field requires it. Empty: the whole track.
@export var mesh: StringName = &""
