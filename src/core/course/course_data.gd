@tool
class_name CourseData
extends Resource
## The course of one track (ADR-0004 sections 1-2, 8-11; design/gdd/course-data.md 3.1): checkpoint gates
## (oriented quads with group ids and next links) plus key groups for laps, routes with baked per-sample and
## span tables, item-box poses, respawn poses, exactly 12 grid poses and oriented areas. Saved as a binary
## .res inside the TrackPackage (ADR-0005). Core-rebuild story 028.
##
## Filled only by CourseBuilder.build() (stories 029-030); no other code writes its fields. Per-tick reads run
## in the native CourseRuntime built from this data (ADR-0007 sections 1-2); this script keeps mirrored() and
## the accessors tools and tests use. Large per-element data is stored as packed arrays (structure of arrays).
## Every stored field is @export (a plain var is not saved) and the packed arrays have no property setters
## (ADR-0004 Implementation Guidelines). The loaded instance is shared through the resource cache: treat it
## as read-only and mirror with mirrored(), never in place.
## [codeblock]
## var mirror: CourseData = course.mirrored()  # new object, new routes; course is untouched
## var lap_line: CourseGate = CourseGate.new()
## mirror.checkpoint_into(0, lap_line)
## [/codeblock]

## Schema version; the loader refuses any other format_version (ADR-0004 Key Interfaces). A format value.
const FORMAT_VERSION: int = 1
## Number of grid poses: exactly 12, slot 0 is pole position (ADR-0004 section 10). A rule of the format.
const GRID_SLOTS: int = 12
## Group id of the lap line (ADR-0004 section 2).
const LAP_GROUP: int = 0
## area_kind: a static hazard; area_ref is the hazard binding id (Track Hazards).
const AREA_HAZARD_STATIC: int = 0
## area_kind: a speed-gated hazard; area_param is the minimum crossing speed (m/s).
const AREA_HAZARD_SPEED_GATED: int = 1
## area_kind: a cannon trigger; area_ref is the cannon id (an index into cannon_target_pose).
const AREA_CANNON_TRIGGER: int = 2
## area_kind: a fall boundary; area_param and area_ref are unused.
const AREA_FALL_BOUNDARY: int = 3

## Must equal FORMAT_VERSION; the loader refuses any other value.
@export var format_version: int = FORMAT_VERSION
## Length (m) of the main route. Progress s lies in [0, lap_length).
@export var lap_length: float = 0.0

@export_group("Gates")
## Per gate: centre and frame; basis.x = right, basis.y = up, -basis.z = travel (the forward normal).
@export var gate_xform: Array[Transform3D] = []
## Per gate: half width (x, along right) and half height (y, along up), in metres.
@export var gate_half: PackedVector2Array = PackedVector2Array()
## Per gate: group id. Group 0 (LAP_GROUP) is the lap line.
@export var gate_group: PackedInt32Array = PackedInt32Array()
## Per gate: lap-reference distance (m). Gate 0 has s = 0.
@export var gate_s: PackedFloat32Array = PackedFloat32Array()
## Next links in CSR form: gate g's links are gate_next[gate_next_start[g] .. gate_next_start[g + 1]),
## so this holds gate_count() + 1 entries.
@export var gate_next_start: PackedInt32Array = PackedInt32Array()
## Next-link gate indices, in authored order (see gate_next_start).
@export var gate_next: PackedInt32Array = PackedInt32Array()
## Previous links in CSR form, derived at bake (gate_count() + 1 entries).
@export var gate_prev_start: PackedInt32Array = PackedInt32Array()
## Previous-link gate indices (see gate_prev_start).
@export var gate_prev: PackedInt32Array = PackedInt32Array()
## Per gate: respawn index (the authored kk_respawn, or the nearest respawn behind the gate).
@export var gate_respawn: PackedInt32Array = PackedInt32Array()
## Per gate: 1 when the gate is a key gate, else 0. Agrees across a group.
@export var gate_key: PackedInt32Array = PackedInt32Array()
## Key group ids in lap order, excluding group 0. Derived from gate_key.
@export var key_groups: PackedInt32Array = PackedInt32Array()

@export_group("Routes")
## The routes; exactly one has kind CourseRoute.KIND_MAIN.
@export var routes: Array[CourseRoute] = []

@export_group("Poses")
## Per item box: origin on the ground, Y = ground normal, -Z = travel.
@export var box_pose: Array[Transform3D] = []
## Per item box: the route it sits on.
@export var box_route: PackedInt32Array = PackedInt32Array()
## Per item box: the along (m) on box_route.
@export var box_along: PackedFloat32Array = PackedFloat32Array()
## Per respawn: origin on the ground, Y = up, -Z = travel.
@export var respawn_pose: Array[Transform3D] = []
## Per respawn: the gate of the sector that holds it.
@export var respawn_sector_gate: PackedInt32Array = PackedInt32Array()
## Per respawn: the link of the sector that holds it.
@export var respawn_sector_link: PackedInt32Array = PackedInt32Array()
## Per respawn: a respawn on the main route at or behind this one (itself for main-route respawns).
@export var respawn_fallback: PackedInt32Array = PackedInt32Array()
## Exactly GRID_SLOTS poses; slot 0 is pole position.
@export var grid_pose: Array[Transform3D] = []
## Per grid slot: the gate of the sector that holds it.
@export var grid_sector_gate: PackedInt32Array = PackedInt32Array()
## Per grid slot: the link of the sector that holds it.
@export var grid_sector_link: PackedInt32Array = PackedInt32Array()

@export_group("Areas")
## Per area: oriented box centre and frame.
@export var area_xform: Array[Transform3D] = []
## Per area: half extents (m): x right, y up, z along -forward.
@export var area_half: PackedVector3Array = PackedVector3Array()
## Per area: AREA_* kind.
@export var area_kind: PackedInt32Array = PackedInt32Array()
## Per area: kind-specific float (AREA_HAZARD_SPEED_GATED: minimum crossing speed, m/s).
@export var area_param: PackedFloat32Array = PackedFloat32Array()
## Per area: kind-specific int (AREA_CANNON_TRIGGER: cannon id; AREA_HAZARD_STATIC: hazard binding id).
@export var area_ref: PackedInt32Array = PackedInt32Array()
## Reserved: empty at MVP; indexed by a cannon trigger's area_ref once Track Features defines cannons.
@export var cannon_target_pose: Array[Transform3D] = []


## Number of gates.
func gate_count() -> int:
	return gate_xform.size()


## Fills [param out] with gate [param index]: frame, half extents, group, s and next links. For tools,
## tests and the HUD, not per-tick loops (it allocates the next-link array). An index out of range, or
## gate tables too short for it, leaves [param out] unchanged and pushes an error.
## [codeblock]
## var g: CourseGate = CourseGate.new()
## course.checkpoint_into(0, g)  # g.group == CourseData.LAP_GROUP
## [/codeblock]
func checkpoint_into(index: int, out: CourseGate) -> void:
	if index < 0 or index >= gate_xform.size() or index >= gate_half.size() or index >= gate_group.size() \
			or index >= gate_s.size() or index + 1 >= gate_next_start.size():
		push_error("CourseData.checkpoint_into: gate %d is out of range or the gate tables are short" % index)
		return
	var from: int = gate_next_start[index]
	var to: int = gate_next_start[index + 1]
	if from < 0 or to < from or to > gate_next.size():
		push_error("CourseData.checkpoint_into: gate %d has next links [%d, %d) outside gate_next" % [index, from, to])
		return
	out.xform = gate_xform[index]
	out.half = gate_half[index]
	out.group = gate_group[index]
	out.s = gate_s[index]
	out.next = gate_next.slice(from, to)


## The route of kind CourseRoute.KIND_MAIN with the lowest index, or null when there is none.
func main_route() -> CourseRoute:
	for r in routes:
		if r != null and r.kind == CourseRoute.KIND_MAIN:
			return r
	return null


## Number of routes.
func route_count() -> int:
	return routes.size()


## Route [param i], or null (after an error) when i is out of range.
func route_at(i: int) -> CourseRoute:
	if i < 0 or i >= routes.size():
		push_error("CourseData.route_at: route %d is out of range (count %d)" % [i, routes.size()])
		return null
	return routes[i]


## Number of item boxes.
func item_box_count() -> int:
	return box_pose.size()


## Pose of item box [param i]; Transform3D.IDENTITY (after an error) when i is out of range.
func item_box_pose(i: int) -> Transform3D:
	if i < 0 or i >= box_pose.size():
		push_error("CourseData.item_box_pose: box %d is out of range (count %d)" % [i, box_pose.size()])
		return Transform3D.IDENTITY
	return box_pose[i]


## Pose of grid slot [param slot] (0 is pole position); Transform3D.IDENTITY (after an error) when the
## slot is out of range.
func grid_pose_at(slot: int) -> Transform3D:
	if slot < 0 or slot >= grid_pose.size():
		push_error("CourseData.grid_pose_at: slot %d is out of range (count %d)" % [slot, grid_pose.size()])
		return Transform3D.IDENTITY
	return grid_pose[slot]


## A new CourseData mirrored by x -> -x (ADR-0004 section 11; ADR-0001 section 7), built once at load.
## Never mutates this resource or its routes (the loaded one is shared through the resource cache): every
## route is a new CourseRoute from CourseRoute.mirrored(), and every array is a fresh copy. Gate, box,
## respawn, grid, area and cannon-target poses follow mirror_pose(); gate and area extents, groups, links,
## keys, sectors, indices, s, along and lengths are unchanged, and so is the order of everything. Load time
## only (allocates).
## [codeblock]
## var mirror: CourseData = course.mirrored()
## assert(mirror.routes[0] != course.routes[0])
## [/codeblock]
func mirrored() -> CourseData:
	var out: CourseData = CourseData.new()
	out.format_version = format_version
	out.lap_length = lap_length
	out.gate_xform = mirror_poses(gate_xform)
	out.gate_half = gate_half.duplicate()
	out.gate_group = gate_group.duplicate()
	out.gate_s = gate_s.duplicate()
	out.gate_next_start = gate_next_start.duplicate()
	out.gate_next = gate_next.duplicate()
	out.gate_prev_start = gate_prev_start.duplicate()
	out.gate_prev = gate_prev.duplicate()
	out.gate_respawn = gate_respawn.duplicate()
	out.gate_key = gate_key.duplicate()
	out.key_groups = key_groups.duplicate()
	var routes_out: Array[CourseRoute] = []
	for r in routes:
		routes_out.append(r.mirrored() if r != null else null)
	out.routes = routes_out
	out.box_pose = mirror_poses(box_pose)
	out.box_route = box_route.duplicate()
	out.box_along = box_along.duplicate()
	out.respawn_pose = mirror_poses(respawn_pose)
	out.respawn_sector_gate = respawn_sector_gate.duplicate()
	out.respawn_sector_link = respawn_sector_link.duplicate()
	out.respawn_fallback = respawn_fallback.duplicate()
	out.grid_pose = mirror_poses(grid_pose)
	out.grid_sector_gate = grid_sector_gate.duplicate()
	out.grid_sector_link = grid_sector_link.duplicate()
	out.area_xform = mirror_poses(area_xform)
	out.area_half = area_half.duplicate()
	out.area_kind = area_kind.duplicate()
	out.area_param = area_param.duplicate()
	out.area_ref = area_ref.duplicate()
	out.cannon_target_pose = mirror_poses(cannon_target_pose)
	return out


## [param t] mirrored by M = diag(-1, 1, 1): basis M.B.M, origin x -> -x (ADR-0004 section 11). Element
## (i, j) of M.B.M is m_i x B_ij x m_j, so it is written as sign flips rather than a matrix product: exact,
## and mirroring twice gives back the same bits.
## [codeblock]
## var m: Transform3D = CourseData.mirror_pose(Transform3D(Basis.IDENTITY, Vector3(2, 0, 5)))  # origin (-2, 0, 5)
## [/codeblock]
static func mirror_pose(t: Transform3D) -> Transform3D:
	var bx: Vector3 = t.basis.x
	var by: Vector3 = t.basis.y
	var bz: Vector3 = t.basis.z
	var b: Basis = Basis(Vector3(bx.x, -bx.y, -bx.z), Vector3(-by.x, by.y, by.z), Vector3(-bz.x, bz.y, bz.z))
	return Transform3D(b, Vector3(-t.origin.x, t.origin.y, t.origin.z))


## A new array holding mirror_pose() of every pose in [param poses], in order.
static func mirror_poses(poses: Array[Transform3D]) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for t in poses:
		out.append(mirror_pose(t))
	return out


## Schema version of pack_native(); the native CourseRuntime asserts it (ADR-0007 section 2). Core-rebuild story 031;
## version 2 (story 032) adds the respawn and grid tables; version 3 (story 054 Part A, the one bump shared with story 053)
## adds every route table, route_kind and the item-box tables.
const NATIVE_SCHEMA_VERSION: int = 3


## The schema-3 route keys of pack_native(), in packing order (story 054 Part A, then story 053's route_kind). The box keys
## follow them.
const NATIVE_ROUTE_KEYS: Array[String] = ["route_closed", "route_length", "route_spacing", "route_fork", "route_merge",
	"route_fork_along", "route_merge_along", "route_min_speed", "route_min_boost", "route_lane_count", "route_sample_start",
	"route_pos", "route_tangent", "route_up", "route_half_left", "route_half_right", "route_clear_left", "route_clear_right",
	"route_edge_flags", "route_s_main", "route_span_next", "route_lane_start", "route_lane_offset", "route_hint_start",
	"route_hint_flags", "route_cap_start", "route_speed_cap", "route_span_start", "span_from", "span_to", "span_lat_lo",
	"span_lat_hi", "span_value", "span_kind", "span_ref", "span_side", "route_kind"]


## Plain data for the native CourseRuntime (ADR-0007 section 2, core-rebuild story 031): the gate tables the progress
## rule reads. Keys, in order: schema_version (int), lap_length (float, m), gate_origin, gate_right, gate_up, gate_fwd
## (PackedVector3Array: the lifted centre in m, then the unit axes basis.x, basis.y and -basis.z), gate_half
## (PackedVector2Array, m), gate_s (PackedFloat32Array, m), gate_group, gate_next_start, gate_next, gate_prev_start,
## gate_prev and key_groups (PackedInt32Array); then (story 032) gate_respawn (PackedInt32Array), respawn_origin, respawn_x,
## respawn_y and respawn_z (PackedVector3Array: respawn_pose origin in m and basis.x, basis.y, basis.z as stored),
## respawn_sector_gate, respawn_sector_link and respawn_fallback (PackedInt32Array), grid_origin (PackedVector3Array, m),
## grid_sector_gate and grid_sector_link (PackedInt32Array); then (schema 3, story 054 Part A; ADR-0007 v2.3 section 1) the
## routes in routes order, read by _pack_routes_into(), and the item boxes, read by _pack_boxes_into(). Pinned by
## tests/unit/course/course_progress_test.gd, tests/unit/course/course_laps_respawn_test.gd and
## tests/unit/course/course_route_pack_test.gd.
## [codeblock]
## var runtime: CourseRuntime = CourseRuntime.create(course.pack_native())  # null when the data is refused
## [/codeblock]
func pack_native() -> Dictionary:
	var origin: PackedVector3Array = PackedVector3Array()
	var right: PackedVector3Array = PackedVector3Array()
	var up: PackedVector3Array = PackedVector3Array()
	var fwd: PackedVector3Array = PackedVector3Array()
	for x: Transform3D in gate_xform:
		origin.append(x.origin)
		right.append(x.basis.x.normalized())
		up.append(x.basis.y.normalized())
		fwd.append(-x.basis.z.normalized())
	var r_origin: PackedVector3Array = PackedVector3Array()
	var r_x: PackedVector3Array = PackedVector3Array()
	var r_y: PackedVector3Array = PackedVector3Array()
	var r_z: PackedVector3Array = PackedVector3Array()
	for x: Transform3D in respawn_pose:
		r_origin.append(x.origin)
		r_x.append(x.basis.x)
		r_y.append(x.basis.y)
		r_z.append(x.basis.z)
	var g_origin: PackedVector3Array = PackedVector3Array()
	for x: Transform3D in grid_pose:
		g_origin.append(x.origin)
	var packed: Dictionary = {
		"schema_version": NATIVE_SCHEMA_VERSION,
		"lap_length": lap_length,
		"gate_origin": origin,
		"gate_right": right,
		"gate_up": up,
		"gate_fwd": fwd,
		"gate_half": gate_half.duplicate(),
		"gate_s": gate_s.duplicate(),
		"gate_group": gate_group.duplicate(),
		"gate_next_start": gate_next_start.duplicate(),
		"gate_next": gate_next.duplicate(),
		"gate_prev_start": gate_prev_start.duplicate(),
		"gate_prev": gate_prev.duplicate(),
		"key_groups": key_groups.duplicate(),
		"gate_respawn": gate_respawn.duplicate(),
		"respawn_origin": r_origin,
		"respawn_x": r_x,
		"respawn_y": r_y,
		"respawn_z": r_z,
		"respawn_sector_gate": respawn_sector_gate.duplicate(),
		"respawn_sector_link": respawn_sector_link.duplicate(),
		"respawn_fallback": respawn_fallback.duplicate(),
		"grid_origin": g_origin,
		"grid_sector_gate": grid_sector_gate.duplicate(),
		"grid_sector_link": grid_sector_link.duplicate(),
	}
	_pack_routes_into(packed)
	_pack_boxes_into(packed)
	return packed


## Appends the schema-3 route keys to [param out], every route in routes order (ADR-0004 section 2 "CourseRoute" except
## id and branch_type; kind as route_kind). Per route: route_closed (0/1), route_length, route_spacing, route_fork,
## route_merge, route_fork_along, route_merge_along, route_min_speed, route_min_boost, route_lane_count. Per sample, CSR over
## routes by route_sample_start (routes + 1 entries, the last = the sample total): route_pos, route_tangent, route_up
## (PackedVector3Array), route_half_left, route_half_right, route_clear_left, route_clear_right, route_edge_flags,
## route_s_main, route_span_next (local to its route). Then route_lane_start / route_lane_offset (lane_count x samples,
## sample-major), route_hint_start / route_hint_flags and route_cap_start / route_speed_cap (0 or one per sample),
## route_span_start and the span_* tables, and route_kind (CourseRoute.kind_code_of; -1 for a null route, which the native
## loader refuses). Every float is widened to PackedFloat64Array (exact); ints and bools are PackedInt32Array. Load time
## only (allocates).
func _pack_routes_into(out: Dictionary) -> void:
	var kind: PackedInt32Array = PackedInt32Array()
	var closed: PackedInt32Array = PackedInt32Array()
	var length: PackedFloat64Array = PackedFloat64Array()
	var spacing: PackedFloat64Array = PackedFloat64Array()
	var fork: PackedInt32Array = PackedInt32Array()
	var merge: PackedInt32Array = PackedInt32Array()
	var fork_along: PackedFloat64Array = PackedFloat64Array()
	var merge_along: PackedFloat64Array = PackedFloat64Array()
	var min_speed: PackedFloat64Array = PackedFloat64Array()
	var min_boost: PackedFloat64Array = PackedFloat64Array()
	var lane_count: PackedInt32Array = PackedInt32Array()
	var sample_start: PackedInt32Array = PackedInt32Array([0])
	var pos: PackedVector3Array = PackedVector3Array()
	var tangent: PackedVector3Array = PackedVector3Array()
	var up: PackedVector3Array = PackedVector3Array()
	var half_left: PackedFloat64Array = PackedFloat64Array()
	var half_right: PackedFloat64Array = PackedFloat64Array()
	var clear_left: PackedFloat64Array = PackedFloat64Array()
	var clear_right: PackedFloat64Array = PackedFloat64Array()
	var edge_flags: PackedInt32Array = PackedInt32Array()
	var s_main: PackedFloat64Array = PackedFloat64Array()
	var span_next: PackedInt32Array = PackedInt32Array()
	var lane_start: PackedInt32Array = PackedInt32Array([0])
	var lane_offset: PackedFloat64Array = PackedFloat64Array()
	var hint_start: PackedInt32Array = PackedInt32Array([0])
	var hint_flags: PackedInt32Array = PackedInt32Array()
	var cap_start: PackedInt32Array = PackedInt32Array([0])
	var speed_cap: PackedFloat64Array = PackedFloat64Array()
	var span_start: PackedInt32Array = PackedInt32Array([0])
	var s_from: PackedFloat64Array = PackedFloat64Array()
	var s_to: PackedFloat64Array = PackedFloat64Array()
	var s_lat_lo: PackedFloat64Array = PackedFloat64Array()
	var s_lat_hi: PackedFloat64Array = PackedFloat64Array()
	var s_value: PackedFloat64Array = PackedFloat64Array()
	var s_kind: PackedInt32Array = PackedInt32Array()
	var s_ref: PackedInt32Array = PackedInt32Array()
	var s_side: PackedInt32Array = PackedInt32Array()
	for route: CourseRoute in routes:
		var r: CourseRoute = route if route != null else CourseRoute.new()
		kind.append(CourseRoute.kind_code_of(r.kind) if route != null else CourseRoute.KIND_CODE_UNKNOWN)
		closed.append(1 if r.closed else 0)
		length.append(r.length)
		spacing.append(r.spacing)
		fork.append(r.fork_route)
		merge.append(r.merge_route)
		fork_along.append(r.fork_along)
		merge_along.append(r.merge_along)
		min_speed.append(r.min_speed)
		min_boost.append(r.min_boost)
		lane_count.append(r.lane_count)
		pos.append_array(r.pos)
		tangent.append_array(r.tangent)
		up.append_array(r.up)
		half_left.append_array(widened(r.half_left))
		half_right.append_array(widened(r.half_right))
		clear_left.append_array(widened(r.clear_left))
		clear_right.append_array(widened(r.clear_right))
		edge_flags.append_array(r.edge_flags)
		s_main.append_array(widened(r.s_main))
		span_next.append_array(r.span_next)
		lane_offset.append_array(widened(r.lane_offset))
		hint_flags.append_array(r.hint_flags)
		speed_cap.append_array(widened(r.speed_cap))
		s_from.append_array(widened(r.span_from))
		s_to.append_array(widened(r.span_to))
		s_lat_lo.append_array(widened(r.span_lat_lo))
		s_lat_hi.append_array(widened(r.span_lat_hi))
		s_value.append_array(widened(r.span_value))
		s_kind.append_array(r.span_kind)
		s_ref.append_array(r.span_ref)
		s_side.append_array(r.span_side)
		sample_start.append(pos.size())
		lane_start.append(lane_offset.size())
		hint_start.append(hint_flags.size())
		cap_start.append(speed_cap.size())
		span_start.append(s_from.size())
	out["route_closed"] = closed
	out["route_length"] = length
	out["route_spacing"] = spacing
	out["route_fork"] = fork
	out["route_merge"] = merge
	out["route_fork_along"] = fork_along
	out["route_merge_along"] = merge_along
	out["route_min_speed"] = min_speed
	out["route_min_boost"] = min_boost
	out["route_lane_count"] = lane_count
	out["route_sample_start"] = sample_start
	out["route_pos"] = pos
	out["route_tangent"] = tangent
	out["route_up"] = up
	out["route_half_left"] = half_left
	out["route_half_right"] = half_right
	out["route_clear_left"] = clear_left
	out["route_clear_right"] = clear_right
	out["route_edge_flags"] = edge_flags
	out["route_s_main"] = s_main
	out["route_span_next"] = span_next
	out["route_lane_start"] = lane_start
	out["route_lane_offset"] = lane_offset
	out["route_hint_start"] = hint_start
	out["route_hint_flags"] = hint_flags
	out["route_cap_start"] = cap_start
	out["route_speed_cap"] = speed_cap
	out["route_span_start"] = span_start
	out["span_from"] = s_from
	out["span_to"] = s_to
	out["span_lat_lo"] = s_lat_lo
	out["span_lat_hi"] = s_lat_hi
	out["span_value"] = s_value
	out["span_kind"] = s_kind
	out["span_ref"] = s_ref
	out["span_side"] = s_side
	out["route_kind"] = kind


## Appends the schema-3 item-box keys to [param out] (story 053's keys): box_origin, box_x, box_y, box_z
## (PackedVector3Array: box_pose origin and basis columns as stored, the respawn layout), box_route (PackedInt32Array) and
## box_along (PackedFloat64Array, widened). Packs what this CourseData holds (zero boxes until CourseBuilder fills them).
func _pack_boxes_into(out: Dictionary) -> void:
	var b_origin: PackedVector3Array = PackedVector3Array()
	var b_x: PackedVector3Array = PackedVector3Array()
	var b_y: PackedVector3Array = PackedVector3Array()
	var b_z: PackedVector3Array = PackedVector3Array()
	for x: Transform3D in box_pose:
		b_origin.append(x.origin)
		b_x.append(x.basis.x)
		b_y.append(x.basis.y)
		b_z.append(x.basis.z)
	out["box_origin"] = b_origin
	out["box_x"] = b_x
	out["box_y"] = b_y
	out["box_z"] = b_z
	out["box_route"] = box_route.duplicate()
	out["box_along"] = widened(box_along)


## A new PackedFloat64Array holding every value of [param src], widened from float32 to double (exact). Load time only.
## [codeblock]
## var d: PackedFloat64Array = CourseData.widened(PackedFloat32Array([0.1]))  # d[0] == float32(0.1) exactly
## [/codeblock]
static func widened(src: PackedFloat32Array) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(src.size())
	for i in src.size():
		out[i] = src[i]
	return out
