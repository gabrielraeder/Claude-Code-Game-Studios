@tool
class_name CourseRoute
extends Resource
## One route of a CourseData (ADR-0004 section 2 "CourseRoute" table and section 6; design/gdd/course-data.md
## 3.1.3): a polyline sampled every `spacing` metres with baked per-sample tables (position, frame, road and
## clearance widths, edge flags, lap-reference distance, lanes, CPU hints) and a span table. Core-rebuild
## story 028.
##
## Filled only by CourseBuilder (stories 029-030). Run-time route reads go through the native CourseRuntime
## after packing (ADR-0007 sections 1-2), so this script only stores the tables and mirrors them.
## Every stored field is @export: a plain var is not saved (ADR-0004 Implementation Guidelines). The packed
## arrays have no property setters. Lateral values are positive to the right, where right = tangent x up.
## [codeblock]
## var r: CourseRoute = course.main_route()
## var lanes_mirrored: CourseRoute = r.mirrored()  # new object; r is untouched
## [/codeblock]

## Route kind of the lap reference; exactly one route per course has it (ADR-0004 section 2).
const KIND_MAIN: StringName = &"main"
## Route kind of an alternative road: shortcut, lane split, deck.
const KIND_BRANCH: StringName = &"branch"
## Route kind of an authored enemy line.
const KIND_CPU: StringName = &"cpu"
## Route kind of a projectile line.
const KIND_ITEM: StringName = &"item"
## Route kind of an off-road boost-cut line.
const KIND_CUT: StringName = &"cut"

## route_kind code of KIND_MAIN in CourseData.pack_native() (schema 3; the native CourseRuntime.ROUTE_KIND_MAIN). The codes
## are format values: main 0, branch 1, cpu 2, item 3, cut 4, so no StringName reaches native code.
const KIND_CODE_MAIN: int = 0
## route_kind code of KIND_BRANCH.
const KIND_CODE_BRANCH: int = 1
## route_kind code of KIND_CPU.
const KIND_CODE_CPU: int = 2
## route_kind code of KIND_ITEM.
const KIND_CODE_ITEM: int = 3
## route_kind code of KIND_CUT.
const KIND_CODE_CUT: int = 4
## route_kind code of a kind that is none of the five (the native loader refuses it).
const KIND_CODE_UNKNOWN: int = -1

## Value of fork_route / merge_route (and, as -1.0, fork_along / merge_along) when the route has no
## fork or merge: closed routes and open cpu / item routes (ADR-0004 section 2).
const NO_ROUTE: int = -1

## edge_flags bit, per side: a wall lies past the road edge. Bits 0-3 are the left side, bits 4-7 the
## right side (ADR-0004 section 2). Format values, not tuning.
const EDGE_WALL: int = 1
## edge_flags bit, per side: off-road lies past the road edge.
const EDGE_OFFROAD: int = 2
## edge_flags bit, per side: a drop (a rail-less edge) lies past the road edge.
const EDGE_DROP: int = 4
## edge_flags bit, per side: the edge is open to another route.
const EDGE_ROUTE: int = 8
## Mask of one side's nibble of edge_flags.
const EDGE_SIDE_MASK: int = 0xF
## Shift of the right side's nibble of edge_flags.
const EDGE_RIGHT_SHIFT: int = 4

## span_kind: a non-road surface on the road; span_ref is the surface id (ADR-0004 section 2 "Span kinds").
## A kind_mask selects kind k with the bit 1 << k.
const SPAN_SURFACE: int = 0
## span_kind: a crossing of a HAZARD_STATIC or HAZARD_SPEED_GATED area; span_ref is the area index and
## span_value its minimum crossing speed (0 for an ordinary hazard).
const SPAN_HAZARD: int = 1
## span_kind: a moving collider meeting the route; span_ref is the ADR-0002 mover id.
const SPAN_MOVER: int = 2
## span_kind: a trick ramp; the lip is at span_to and span_value is the lip height.
const SPAN_RAMP: int = 3
## span_kind: a boost pad.
const SPAN_PAD: int = 4
## span_kind: a rail-less edge; span_side says which.
const SPAN_OPEN_EDGE: int = 5
## span_kind: a gap in the wall onto off-road; span_side says which.
const SPAN_WALL_OPENING: int = 6
## span_kind: a fork or merge mouth; span_ref is the other route.
const SPAN_JUNCTION: int = 7

## span_side: the span is on the left side.
const SIDE_LEFT: int = -1
## span_side: the span has no side.
const SIDE_NONE: int = 0
## span_side: the span is on the right side.
const SIDE_RIGHT: int = 1

## hint_flags bit: the bot does not drift here (ADR-0004 section 6 "CPU hints").
const HINT_NO_DRIFT: int = 1
## hint_flags bit: the bot holds its item here.
const HINT_ITEM_HOLD: int = 2
## hint_flags bit: the bot holds the left lane. Swapped with HINT_LANE_HOLD_RIGHT by mirrored().
const HINT_LANE_HOLD_LEFT: int = 4
## hint_flags bit: the bot holds the right lane. Swapped with HINT_LANE_HOLD_LEFT by mirrored().
const HINT_LANE_HOLD_RIGHT: int = 8

## Stable id from Blender, also used in logs. Never encodes left or right (GDD 3.3.7 author rule).
@export var id: StringName = &""
## One of KIND_MAIN, KIND_BRANCH, KIND_CPU, KIND_ITEM, KIND_CUT.
@export var kind: StringName = KIND_MAIN
## Authored branch type, for example &"shortcut", &"lane_split", &"deck"; bots weight plans by it.
@export var branch_type: StringName = &""
## True for loops. main is always closed.
@export var closed: bool = false
## Route length (m). The last sample is at this along.
@export var length: float = 0.0
## Sample spacing (m), copied from CourseBuildSettings.sample_spacing_m: sample i lies at along = i x spacing.
@export var spacing: float = 0.0
## Index of the route this open route forks from, or NO_ROUTE.
@export var fork_route: int = NO_ROUTE
## Along (m) of the fork on fork_route, or -1.0.
@export var fork_along: float = -1.0
## Index of the route this open route merges into, or NO_ROUTE.
@export var merge_route: int = NO_ROUTE
## Along (m) of the merge on merge_route, or -1.0.
@export var merge_along: float = -1.0
## Entry requirement: minimum speed (m/s) for a speed-gated jump; 0 means none. Authored on the route header.
@export var min_speed: float = 0.0
## Entry requirement: minimum boost for a boost-cut; 0 means none. Authored on the route header.
@export var min_boost: float = 0.0
## Optional per-sample CPU hint bits (HINT_*) on cpu routes; empty means "derive from the tables".
@export var hint_flags: PackedInt32Array = PackedInt32Array()
## Optional per-sample CPU speed cap (m/s) on cpu routes; 0 means none; empty means "derive".
@export var speed_cap: PackedFloat32Array = PackedFloat32Array()
## Per sample: the position on the line.
@export var pos: PackedVector3Array = PackedVector3Array()
## Per sample: the unit travel direction.
@export var tangent: PackedVector3Array = PackedVector3Array()
## Per sample: the unit up direction.
@export var up: PackedVector3Array = PackedVector3Array()
## Per sample: lateral distance (m) from the line to the end of the road surface on the left.
@export var half_left: PackedFloat32Array = PackedFloat32Array()
## Per sample: lateral distance (m) from the line to the end of the road surface on the right.
@export var half_right: PackedFloat32Array = PackedFloat32Array()
## Per sample: lateral distance (m) to the first wall or drop on the left within the bake's scan range,
## or the scan range when the side is clear.
@export var clear_left: PackedFloat32Array = PackedFloat32Array()
## Per sample: the same as clear_left, on the right.
@export var clear_right: PackedFloat32Array = PackedFloat32Array()
## Per sample: what lies past each road edge, EDGE_* bits; left nibble bits 0-3, right nibble bits 4-7.
@export var edge_flags: PackedInt32Array = PackedInt32Array()
## Per sample: the lap-reference distance (m); equals along on main; non-decreasing on every route.
@export var s_main: PackedFloat32Array = PackedFloat32Array()
## Number of baked lanes; 0 when the route has none.
@export var lane_count: int = 0
## lane_count x sample-count lateral offsets (m), sample-major (index = sample x lane_count + lane), each
## sample's lanes ordered left to right.
@export var lane_offset: PackedFloat32Array = PackedFloat32Array()
## Per sample: the first span whose span_to >= that sample's along.
@export var span_next: PackedInt32Array = PackedInt32Array()
## Per span, sorted by span_from: start along (m).
@export var span_from: PackedFloat32Array = PackedFloat32Array()
## Per span: end along (m).
@export var span_to: PackedFloat32Array = PackedFloat32Array()
## Per span: low end of the signed lateral range (m, + right).
@export var span_lat_lo: PackedFloat32Array = PackedFloat32Array()
## Per span: high end of the signed lateral range (m, + right).
@export var span_lat_hi: PackedFloat32Array = PackedFloat32Array()
## Per span: kind-specific value (HAZARD: minimum crossing speed; RAMP: lip height).
@export var span_value: PackedFloat32Array = PackedFloat32Array()
## Per span: SPAN_* kind.
@export var span_kind: PackedInt32Array = PackedInt32Array()
## Per span: surface id, area index, mover id or route index, by kind.
@export var span_ref: PackedInt32Array = PackedInt32Array()
## Per span: SIDE_LEFT, SIDE_NONE or SIDE_RIGHT.
@export var span_side: PackedInt32Array = PackedInt32Array()


## The route_kind code (KIND_CODE_*) of [param route_kind]; KIND_CODE_UNKNOWN for any other value.
## [codeblock]
## CourseRoute.kind_code_of(CourseRoute.KIND_CUT)  # 4
## [/codeblock]
static func kind_code_of(route_kind: StringName) -> int:
	match route_kind:
		KIND_MAIN:
			return KIND_CODE_MAIN
		KIND_BRANCH:
			return KIND_CODE_BRANCH
		KIND_CPU:
			return KIND_CODE_CPU
		KIND_ITEM:
			return KIND_CODE_ITEM
		KIND_CUT:
			return KIND_CODE_CUT
	return KIND_CODE_UNKNOWN


## Number of samples (the size of pos).
func sample_count() -> int:
	return pos.size()


## Number of spans (the size of span_from).
func span_count() -> int:
	return span_from.size()


## A new CourseRoute that is this route mirrored by x -> -x (ADR-0004 section 11; ADR-0001 section 7).
## Never mutates this route: every array is a fresh copy. Positions, tangents and ups have x negated;
## half_left / half_right and clear_left / clear_right swap; the edge_flags nibbles swap (bits above 7 are
## kept); span lateral ranges become [-hi, -lo] and span_side is negated; each sample's lanes are reversed
## and negated; HINT_LANE_HOLD_LEFT and HINT_LANE_HOLD_RIGHT swap. Ids, kinds, order, along, s and lengths
## are unchanged. Load time only (allocates).
## [codeblock]
## var m: CourseRoute = route.mirrored()
## assert(m.half_left == route.half_right)
## [/codeblock]
func mirrored() -> CourseRoute:
	var out: CourseRoute = CourseRoute.new()
	_copy_header_into(out)
	out.hint_flags = mirror_hint_array(hint_flags)
	out.speed_cap = speed_cap.duplicate()
	out.pos = mirror_vectors(pos)
	out.tangent = mirror_vectors(tangent)
	out.up = mirror_vectors(up)
	out.half_left = half_right.duplicate()
	out.half_right = half_left.duplicate()
	out.clear_left = clear_right.duplicate()
	out.clear_right = clear_left.duplicate()
	out.edge_flags = mirror_edge_array(edge_flags)
	out.s_main = s_main.duplicate()
	out.lane_count = lane_count
	out.lane_offset = mirror_lanes(lane_offset, lane_count)
	_mirror_spans_into(out)
	return out


## Copies the route header (id, kind, branch type, closed, length, spacing, fork / merge, entry
## requirements) into [param out] unchanged: none of it is a left/right fact.
func _copy_header_into(out: CourseRoute) -> void:
	out.id = id
	out.kind = kind
	out.branch_type = branch_type
	out.closed = closed
	out.length = length
	out.spacing = spacing
	out.fork_route = fork_route
	out.fork_along = fork_along
	out.merge_route = merge_route
	out.merge_along = merge_along
	out.min_speed = min_speed
	out.min_boost = min_boost


## Writes the mirrored span table into [param out]: lateral ranges become [-hi, -lo] and span_side is
## negated; order, along range, value, kind and ref are copied unchanged.
func _mirror_spans_into(out: CourseRoute) -> void:
	out.span_next = span_next.duplicate()
	out.span_from = span_from.duplicate()
	out.span_to = span_to.duplicate()
	out.span_lat_lo = negated_floats(span_lat_hi)
	out.span_lat_hi = negated_floats(span_lat_lo)
	out.span_value = span_value.duplicate()
	out.span_kind = span_kind.duplicate()
	out.span_ref = span_ref.duplicate()
	out.span_side = negated_ints(span_side)


## A copy of [param flags] with mirror_edge_flags() applied to every entry.
static func mirror_edge_array(flags: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = flags.duplicate()
	for i in out.size():
		out[i] = mirror_edge_flags(out[i])
	return out


## A copy of [param flags] with mirror_hint_flags() applied to every entry.
static func mirror_hint_array(flags: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = flags.duplicate()
	for i in out.size():
		out[i] = mirror_hint_flags(out[i])
	return out


## A copy of [param values] with every entry negated (exact, so negating twice gives back the same bits).
static func negated_floats(values: PackedFloat32Array) -> PackedFloat32Array:
	var out: PackedFloat32Array = values.duplicate()
	for i in out.size():
		out[i] = -out[i]
	return out


## A copy of [param values] with every entry negated.
static func negated_ints(values: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = values.duplicate()
	for i in out.size():
		out[i] = -out[i]
	return out


## [param flags] with its left (bits 0-3) and right (bits 4-7) nibbles swapped; bits above 7 are kept.
## [codeblock]
## CourseRoute.mirror_edge_flags(CourseRoute.EDGE_WALL)  # EDGE_WALL << EDGE_RIGHT_SHIFT
## [/codeblock]
static func mirror_edge_flags(flags: int) -> int:
	var left: int = flags & EDGE_SIDE_MASK
	var right: int = (flags >> EDGE_RIGHT_SHIFT) & EDGE_SIDE_MASK
	var rest: int = flags & ~(EDGE_SIDE_MASK | (EDGE_SIDE_MASK << EDGE_RIGHT_SHIFT))
	return rest | (left << EDGE_RIGHT_SHIFT) | right


## [param flags] with HINT_LANE_HOLD_LEFT and HINT_LANE_HOLD_RIGHT swapped; every other bit is kept.
static func mirror_hint_flags(flags: int) -> int:
	var out: int = flags & ~(HINT_LANE_HOLD_LEFT | HINT_LANE_HOLD_RIGHT)
	if (flags & HINT_LANE_HOLD_LEFT) != 0:
		out |= HINT_LANE_HOLD_RIGHT
	if (flags & HINT_LANE_HOLD_RIGHT) != 0:
		out |= HINT_LANE_HOLD_LEFT
	return out


## A copy of [param v] with the x component of every vector negated.
static func mirror_vectors(v: PackedVector3Array) -> PackedVector3Array:
	var out: PackedVector3Array = v.duplicate()
	for i in out.size():
		var c: Vector3 = out[i]
		out[i] = Vector3(-c.x, c.y, c.z)
	return out


## A copy of the sample-major lane table [param offsets] ([param count] lanes per sample, left to right)
## with each sample's lanes reversed and negated, so they stay ordered left to right. A trailing partial
## group (a malformed table) is negated in place. count <= 0 negates every entry.
static func mirror_lanes(offsets: PackedFloat32Array, count: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = offsets.duplicate()
	@warning_ignore("integer_division")
	var groups: int = offsets.size() / count if count > 0 else 0
	for g in groups:
		var base: int = g * count
		for k in count:
			out[base + k] = -offsets[base + count - 1 - k]
	for i in range(groups * maxi(count, 0), out.size()):
		out[i] = -offsets[i]
	return out
