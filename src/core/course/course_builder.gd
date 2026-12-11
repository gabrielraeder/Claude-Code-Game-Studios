@tool
class_name CourseBuilder
extends RefCounted
## Bakes a CourseData from a neutral CourseAuthoring (ADR-0004 sections 3, 9, 13 and 14; design/gdd/course-data.md
## 3.1.1-3.1.4). Import time only: ADR-0005's post-import script runs it at every import as check I15, and no
## run-time code calls it (ADR-0007 section 1). Pure: no file I/O, no state between calls, deterministic (gates
## and respawns sorted by kk_index, links in authored order). It never references TrackImportLimits or any
## src/pipeline/ class: the pipeline loads CourseBuildSettings and passes it in (ADR-0004 section 14).
##
## Story 029 bakes the gates: the lift, the next links (default: the next kk_index, the last wrapping to the
## first) and the derived previous links, the key flags and key groups, gate_s and lap_length from the main
## polyline, and the per-gate respawn (default: the nearest respawn behind the gate). Every check emits one
## CourseCheckLine, in CHECK_ORDER; a check whose input is missing is NOT_ASSESSED, never PASS.
##
## Story 030 adds the routes (main restarted at gate 0's projection so along = s; fork and merge; s_main; the
## per-sample tables from lateral ground casts and wall sweeps; PAD, RAMP, HAZARD, OPEN_EDGE and WALL_OPENING
## spans), gate_s from s_main on the gate's route, gate 0's wrapped default respawn (ADR-0004 v3.1 section 9),
## the structure line with reachability, the respawn and grid invariants (GDD AC2, AC6-AC9), and the respawn
## and grid sectors and respawn_fallback. A CourseBuildContext (ADR-0004 v3.2) brings the SurfaceSet, the
## vehicles and the movers.
##
## Structure: build() only sequences the checks and assembles the CourseData. Each check is one private _check_*
## method that returns its line and writes what it derives into the per-call BuildState, which the later checks
## and _assemble() read.
## [codeblock]
## var result: CourseBuildResult = CourseBuilder.new().build(authoring, query, settings, context)
## if result.ok():
##     ResourceSaver.save(result.course, path)  # the pipeline saves; the builder never does
## [/codeblock]

## Bumped on any change to the builder's output (ADR-0004 section 14; ADR-0005 bake_key). 2: story 030 (routes,
## gate_s from s_main, gate 0's wrapped respawn, sectors, fallback, grid).
const BUILDER_VERSION: int = 2

## Check: a CourseAuthoring was passed.
const CHECK_INPUT_AUTHORING: StringName = &"input_authoring"
## Check: a CollisionQuery was passed (story 030's route and pose checks cast against it).
const CHECK_INPUT_QUERY: StringName = &"input_query"
## Check: CourseBuildSettings was passed and CourseBuildSettings.validate() is empty.
const CHECK_INPUT_SETTINGS: StringName = &"input_settings"
## Check: every gate has kk_index >= 0 and unique, group >= 0, finite width and height > 0, and a finite pose
## whose basis is invertible, conformal and not mirrored (ADR-0004 section 3; GDD 3.1.1; ADR-0001 section 2).
const CHECK_GATE_FIELDS: StringName = &"gate_fields"
## Check: every next link, authored or default, names an existing gate, not the gate itself, and not twice
## (ADR-0004 section 13).
const CHECK_NEXT_LINKS: StringName = &"next_links"
## Check: respawn kk_index values are unique and >= 0, and every kk_respawn names one (ADR-0004 section 14).
const CHECK_RESPAWN_LINKS: StringName = &"respawn_links"
## Check: groups are non-decreasing along every next link, except into group 0 (ADR-0004 sections 3, 13).
const CHECK_GROUP_ORDER: StringName = &"group_order"
## Check: the key flag agrees across every group (ADR-0004 sections 3, 13; GDD E7).
const CHECK_KEY_AGREEMENT: StringName = &"key_agreement"
## Check: every lap path, from a group-0 gate along next links back to group 0, crosses each key group exactly
## once (ADR-0004 sections 3, 13; GDD AC3, E5).
const CHECK_KEY_COVERAGE: StringName = &"key_coverage"
## Check: the gate sector rule, every corner of b in front of a's plane and every corner of a behind b's
## plane, within CourseBuildSettings.gate_sector_tolerance_m (ADR-0004 sections 3, 13).
const CHECK_GATE_SECTORS: StringName = &"gate_sectors"
## Check: every gate without kk_respawn has a respawn behind it, largest respawn s <= gate_s; gate 0's default
## wraps to the last respawn of the lap (ADR-0004 section 9, v3.1).
const CHECK_RESPAWN_DEFAULT: StringName = &"respawn_default"
## Check: a CourseBuildContext was passed with a SurfaceSet, at least one vehicle and the movers (ADR-0004 v3.2).
const CHECK_INPUT_CONTEXT: StringName = &"input_context"
## Check: exactly one main route, closed; gate 0 in group 0; exactly 12 grid poses, slots 0 ... 11 once each;
## every gate on a lap path (reached from group 0 and reaching group 0) (GDD AC2; ADR-0004 v3.1 section 13).
const CHECK_STRUCTURE: StringName = &"structure"
## Check: every area has a known shape and kind, a finite pose and finite extents > 0 (ADR-0004 section 13).
const CHECK_AREAS: StringName = &"areas"
## Check: every route has >= 2 finite points and a known kind, every open branch or cut route has its fork
## and merge within fork_merge_tolerance_m, and every s_main resolves; the routes are sampled at
## sample_spacing_m with their tables and spans (ADR-0004 sections 2, 14).
const CHECK_ROUTES: StringName = &"routes"
## Check: no respawn is ahead of a gate that uses it (it never gains progress) (GDD AC6; ADR-0004 section 9).
const CHECK_RESPAWN_PROGRESS: StringName = &"respawn_progress"
## Check: no respawn lies across the line from a gate that uses it (it never changes lap); group-0 gates may
## use a respawn behind the line (GDD AC6; ADR-0004 section 9, v3.1).
const CHECK_RESPAWN_LINE: StringName = &"respawn_line"
## Check: every respawn stands on road ground (neutral surfaces) and on no boost pad or trick ramp (GDD AC6;
## ADR-0004 section 9).
const CHECK_RESPAWN_GROUND: StringName = &"respawn_ground"
## Check: no respawn is inside a hazard area or a mover's swept volume (GDD AC6, E8; ADR-0004 section 9).
const CHECK_RESPAWN_CLEAR: StringName = &"respawn_clear"
## Check: every gate on a min_speed branch uses a respawn on main, and every respawn has a main-route
## respawn_fallback (GDD AC8; ADR-0004 section 9).
const CHECK_RESPAWN_MAIN: StringName = &"respawn_main"
## Check: on a route with a DROP edge or an OPEN_EDGE span, no gate is more than respawn_drop_max_m from its
## respawn (GDD AC7).
const CHECK_RESPAWN_DROP: StringName = &"respawn_drop"
## Check: every grid pose is behind gate 0 (GDD AC9; ADR-0004 section 10).
const CHECK_GRID_BEHIND: StringName = &"grid_behind"
## Check: every grid pose stands on road ground (GDD AC9; ADR-0004 section 10).
const CHECK_GRID_GROUND: StringName = &"grid_ground"
## Check: every two grid poses are at least 2 x the largest kart radius + grid_spacing_margin_m apart (GDD AC9).
const CHECK_GRID_SPACING: StringName = &"grid_spacing"
## Check: the first gate turning more than first_corner_angle_deg from gate 0, on every path, is at least
## first_corner_min_m after the line (GDD AC9).
const CHECK_FIRST_CORNER: StringName = &"first_corner"
## Check (ADR-0004 v3.5 section 13, story 069): every key gate on a fork lane, its quad moved back along its
## forward normal by lane_key_margin_m, has outside > 0 against every in-span sector of the fork's other lanes.
const CHECK_LANE_KEY_SEPARATION: StringName = &"lane_key_separation"
## Check (WARN; ADR-0004 v3.5 sections 4 and 13): a fork with no merge before group 0 has no lanes.
const CHECK_FORK_LANES: StringName = &"fork_lanes"
## Every line build() emits, in order: one line per id, always.
const CHECK_ORDER: Array[StringName] = [
	CHECK_INPUT_AUTHORING, CHECK_INPUT_QUERY, CHECK_INPUT_SETTINGS, CHECK_INPUT_CONTEXT, CHECK_GATE_FIELDS,
	CHECK_NEXT_LINKS, CHECK_RESPAWN_LINKS, CHECK_GROUP_ORDER, CHECK_KEY_AGREEMENT, CHECK_KEY_COVERAGE,
	CHECK_GATE_SECTORS, CHECK_RESPAWN_DEFAULT, CHECK_STRUCTURE, CHECK_AREAS, CHECK_ROUTES, CHECK_RESPAWN_PROGRESS,
	CHECK_RESPAWN_LINE, CHECK_RESPAWN_GROUND, CHECK_RESPAWN_CLEAR, CHECK_RESPAWN_MAIN, CHECK_RESPAWN_DROP,
	CHECK_GRID_BEHIND, CHECK_GRID_GROUND, CHECK_GRID_SPACING, CHECK_FIRST_CORNER, CHECK_LANE_KEY_SEPARATION,
	CHECK_FORK_LANES,
]
## How many offenders a message names before "and N more"; the key walk also keeps at most MAX_LISTED + 1
## distinct key sequences per gate (enough to tell PASS from FAIL). A report format value, not tuning.
const MAX_LISTED: int = 5
## Tolerance (m) of s and distance comparisons (float noise of along sums). A numerical epsilon, not tuning.
const S_EPSILON: float = 0.001
## Bake time (s) of every collision query: movers at their t = 0 pose, as the load probe. A convention, not tuning.
const BAKE_T: float = 0.0
## Most solid-mover hits a bake cast or sweep steps past to reach static geometry. A loop bound, not tuning.
const MAX_MOVER_SKIPS: int = 8
## Step (m) a bake cast takes past a mover hit before it casts again. A numerical epsilon, not tuning.
const SKIP_EPSILON: float = 0.001
## Surface kind of a boost pad and of a trick ramp (SurfaceType.kind; ADR-0002 core set). Format names.
const KIND_BOOST_PAD: StringName = &"boost_pad"
const KIND_TRICK_RAMP: StringName = &"trick_ramp"
## Authored area kinds (CourseAuthoring.Area.kind) and their CourseData.AREA_* values, in that order.
const AREA_KIND_NAMES: Array[StringName] = [&"hazard_static", &"hazard_speed_gated", &"cannon_trigger", &"fall_boundary"]

## _respawn_verdict codes: the pair is fine, the respawn is ahead of the gate, or across the line from it.
const _PAIR_OK: int = 0
const _PAIR_AHEAD: int = 1
const _PAIR_ACROSS: int = 2
## Span-run key of a sample in no run.
const _NO_RUN: int = -2
## Turn (rad) of a gate whose forward lies along gate 0's up (no heading in gate 0's ground plane): a right angle.
## Geometry, not tuning.
const _VERTICAL_TURN: float = PI * 0.5
## Half a lap, as a fraction of lap_length: the bound of "the shorter way round" for wrapped s (respawn pairs, the
## projection unwrap, grid_behind). Geometry, not tuning.
const HALF_LAP_FRACTION: float = 0.5
## Columns of a span row in _collect_spans (written to the CourseRoute span arrays in this order).
const _COL_FROM: int = 0
const _COL_TO: int = 1
const _COL_LAT_LO: int = 2
const _COL_LAT_HI: int = 3
const _COL_VALUE: int = 4
const _COL_KIND: int = 5
const _COL_REF: int = 6
const _COL_SIDE: int = 7
## Span sort order: from, then kind, then side, then ref.
const _SPAN_SORT_COLS: Array[int] = [_COL_FROM, _COL_KIND, _COL_SIDE, _COL_REF]

const _PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const _WARN: CourseCheckLine.Verdict = CourseCheckLine.Verdict.WARN
const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const _FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL


## What one build() call's checks share: the inputs, the sorted gates and respawns, and what each check derives
## for the later checks and for _assemble(). Made per call; nothing survives it.
class BuildState extends RefCounted:
	## The authoring being baked.
	var authoring: CourseAuthoring = null
	## The settings passed in (may be null).
	var settings: CourseBuildSettings = null
	## settings is non-null and CourseBuildSettings.validate() is empty.
	var settings_ok: bool = false
	## The gates sorted by kk_index; equal indices keep their authored order; null entries last.
	var gates: Array[CourseAuthoring.Gate] = []
	## Null gate entries seen by gate_fields.
	var null_gates: int = 0
	## Every kk_index is >= 0 and unique.
	var index_ok: bool = false
	## Every gate pose is finite with an invertible basis (its origin is usable).
	var poses_ok: bool = false
	## gate_fields passed.
	var fields_ok: bool = false
	## Per gate: next-link gate positions, in authored order (complete only when links_ok).
	var links: Array[PackedInt32Array] = []
	## next_links passed.
	var links_ok: bool = false
	## The respawns sorted by kk_index; equal indices keep their authored order; null entries last.
	var respawns: Array[CourseAuthoring.Respawn] = []
	## No respawn entry is null, every respawn kk_index is >= 0 and unique, every pose is finite.
	var respawn_map_ok: bool = false
	## Per gate: respawn position (named or default), -1 while unresolved.
	var gate_respawn: PackedInt32Array = PackedInt32Array()
	## Per gate: group id.
	var group_ids: PackedInt32Array = PackedInt32Array()
	## Per gate: 1 when a key gate, else 0.
	var gate_key: PackedInt32Array = PackedInt32Array()
	## Key group ids (groups other than 0 with a key gate), sorted.
	var key_groups: PackedInt32Array = PackedInt32Array()
	## Per gate: the lifted pose.
	var xform: Array[Transform3D] = []
	## Per gate: half width and half height (m).
	var half: PackedVector2Array = PackedVector2Array()
	## Length (m) of the main polyline.
	var lap_length: float = 0.0
	## Per gate: lap-reference distance (m), 32-bit, for CourseData.gate_s; filled only when respawn_default is
	## assessed.
	var gate_s: PackedFloat32Array = PackedFloat32Array()
	## Per gate: the same s in 64 bits, which every check compares (no float32 squeeze).
	var gate_s64: PackedFloat64Array = PackedFloat64Array()
	## The query passed in (may be null).
	var query: CollisionQuery = null
	## The context passed in (may be null).
	var context: CourseBuildContext = null
	## Surface id -> SurfaceType, from the context's SurfaceSet; empty when it is missing.
	var surface_of: Dictionary = {}
	## The context's SurfaceSet was given and has no null entry.
	var surfaces_ok: bool = false
	## The largest kart radius (m, VehicleStats.radius), or NAN when the vehicles are missing or unusable.
	var r_max: float = NAN
	## The largest kart-to-kart capsule radius (m, VehicleStats.bump_radius), or NAN.
	var bump_r: float = NAN
	## The largest kart-to-kart capsule half length (m, VehicleStats.bump_half_length), or NAN.
	var bump_hl: float = NAN
	## The context's movers were given and every one has a valid layout.
	var movers_ok: bool = false
	## Per authored route: its geometry (null for a null or unusable entry).
	var geos: Array[RouteGeo] = []
	## Position of the main route in authoring.routes, or -1.
	var main_index: int = -1
	## The main route and gate 0 are usable, so every route's s_main and every point's s are defined.
	var geo_ok: bool = false
	## Per gate: the route it lies on (nearest main or branch, ties to the lowest index).
	var gate_route: PackedInt32Array = PackedInt32Array()
	## Per gate: its along (m) on gate_route.
	var gate_along: PackedFloat64Array = PackedFloat64Array()
	## Per respawn: the route it lies on (as gate_route).
	var respawn_route: PackedInt32Array = PackedInt32Array()
	## Per respawn: its along (m) on respawn_route.
	var respawn_along: PackedFloat64Array = PackedFloat64Array()
	## Per respawn: its s (m) in [0, lap_length).
	var respawn_s: PackedFloat64Array = PackedFloat64Array()
	## Every area entry is usable (areas passed).
	var areas_ok: bool = false
	## The hazard areas (hazard_static, hazard_speed_gated) by area index, with their cached frames (areas passed).
	var hazard_area: PackedInt32Array = PackedInt32Array()
	## Per hazard_area entry: the area pose's inverse (world to area frame).
	var hazard_inv: Array[Transform3D] = []
	## Per hazard_area entry: the lengths of the pose's basis columns (world metres per local unit, per axis).
	var hazard_scale: PackedVector3Array = PackedVector3Array()
	## Per hazard_area entry: the world AABB of the shape, for an early out.
	var hazard_aabb: Array[AABB] = []
	## The grid poses sorted by slot (only when the grid part of structure passed).
	var grid: Array[Transform3D] = []
	## The grid has exactly GRID_SLOTS usable poses, slots 0 ... 11.
	var grid_ok: bool = false
	## The baked routes, in authored order (only when routes passed).
	var routes: Array[CourseRoute] = []
	## routes passed.
	var routes_ok: bool = false
	## Per authored route: the along (m) of its first sample whose centre ground cast misses (a gap: the speed
	## check of a min_speed branch), INF when none (only when routes passed).
	var route_gap: PackedFloat64Array = PackedFloat64Array()
	## Per respawn: a main-route respawn at or behind it (respawn_main).
	var respawn_fallback: PackedInt32Array = PackedInt32Array()
	## Scratch cursor of the bake casts and sweeps (one per build() call).
	var cursor: QueryCursor = null
	## Scratch hit of the bake ground casts.
	var ground_hit: GroundHit = null
	## Scratch hit of the bake wall sweeps.
	var wall_hit: WallHit = null


## A point located on a route by RouteGeo.locate(): the route, the along and squared distance of the nearest
## point, and its segment. 64-bit floats throughout (ADR-0004 section 3 precision; no Vector packing).
class Spot extends RefCounted:
	## Position of the route in authoring.routes, or CourseRoute.NO_ROUTE.
	var route: int = CourseRoute.NO_ROUTE
	## Along (m) of the nearest point.
	var along: float = 0.0
	## Squared 3D distance (m^2) from the located point to it; INF when nothing was located.
	var d2: float = INF
	## Its segment.
	var seg: int = 0


## One route's scratch while _sample_route bakes it (story 030 review F1): the sample alongs and what the scans
## record per sample, read by _collect_spans. Made per route.
class SampleScratch extends RefCounted:
	## Sample alongs (m): i x sample_spacing_m below the length, then the length.
	var alongs: PackedFloat64Array = PackedFloat64Array()
	## Per sample: the boost pad surface id on the road run through the line, or -1.
	var pad_ref: PackedInt32Array = PackedInt32Array()
	## Per sample: the trick ramp surface id on that road run, or -1.
	var ramp_ref: PackedInt32Array = PackedInt32Array()
	## Per sample: the highest trick ramp ground point along the sample's up (the sample point when none).
	var ramp_top: PackedVector3Array = PackedVector3Array()
	## Low end (m, + right) of the lateral range per run kind and sample, keyed "kind:sample".
	var lat_lo: Dictionary = {}
	## High end of the same ranges.
	var lat_hi: Dictionary = {}
	## Per area index: per sample, the area index when a scan point lies in that hazard area, else -1.
	var hazard_runs: Array[PackedInt32Array] = []
	## Per side (0 left, 1 right): per sample, that side's EDGE_* flags.
	var side_flags: Array[PackedInt32Array] = []
	## Along (m) of the first sample whose centre ground cast misses (a gap), INF when none.
	var first_gap: float = INF
	## The route being written.
	var out: CourseRoute = null


## One authored route's polyline for the bake: the main route restarted at gate 0's projection (so along = s),
## cumulative along per point, and how its s_main is defined. Made per build() call.
class RouteGeo extends RefCounted:
	## Position in authoring.routes.
	var index: int = -1
	## The authored route.
	var src: CourseAuthoring.Route = null
	## The polyline (main: restarted at the line).
	var points: PackedVector3Array = PackedVector3Array()
	## Treated as closed (main always is).
	var closed: bool = false
	## Per segment start: along (m); one more entry than segments (the last is length).
	var cum: PackedFloat64Array = PackedFloat64Array()
	## Length (m).
	var length: float = 0.0
	## >= 2 finite points and a finite length > 0.
	var usable: bool = false
	## Fork / merge: the parent route index and along on it, and the 3D distance to it (INF when none).
	var fork_route: int = CourseRoute.NO_ROUTE
	var fork_along: float = -1.0
	var fork_dist: float = INF
	var merge_route: int = CourseRoute.NO_ROUTE
	var merge_along: float = -1.0
	var merge_dist: float = INF
	## s_main: true when interpolated from fork to merge, false when along (main) or the projection table.
	var by_fork: bool = false
	## s at the fork and at the merge (unwrapped, merge >= fork) when by_fork.
	var s_fork: float = 0.0
	var s_merge: float = 0.0
	## Per segment end point (cum's indices: a closed route repeats its first point at the end): s (unwrapped,
	## non-decreasing) when neither main nor by_fork.
	var proj_s: PackedFloat64Array = PackedFloat64Array()
	## s_main is defined.
	var s_ok: bool = false
	## Is the main route.
	var is_main: bool = false

	## Number of segments.
	func segment_count() -> int:
		return points.size() if closed else points.size() - 1

	## End point of segment [param j].
	func seg_end(j: int) -> Vector3:
		return points[(j + 1) % points.size()]

	## The nearest point to [param p] by 3D distance (a Spot on this route); ties go to the lowest segment.
	func locate(p: Vector3) -> Spot:
		var best: Spot = Spot.new()
		best.route = index
		for j in segment_count():
			var a: Vector3 = points[j]
			var ab: Vector3 = seg_end(j) - a
			var len2: float = ab.length_squared()
			var t: float = 0.0
			if len2 > 0.0:
				t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d2: float = p.distance_squared_to(a + ab * t)
			if d2 < best.d2:
				best.d2 = d2
				best.along = cum[j] + sqrt(len2) * t
				best.seg = j
		return best

	## Segment index holding [param along] (clamped to the route).
	func segment_at(along: float) -> int:
		var j: int = cum.bsearch(clampf(along, 0.0, length), true) - 1
		return clampi(j, 0, segment_count() - 1)

	## The point at [param along].
	func point_at(along: float) -> Vector3:
		var j: int = segment_at(along)
		var seg: float = cum[j + 1] - cum[j]
		var t: float = 0.0 if seg <= 0.0 else clampf((along - cum[j]) / seg, 0.0, 1.0)
		return points[j].lerp(seg_end(j), t)

	## The unit direction of the segment holding [param along].
	func dir_at(along: float) -> Vector3:
		var j: int = segment_at(along)
		return (seg_end(j) - points[j]).normalized()

	## s_main (unwrapped) at [param along]; only meaningful when s_ok.
	func s_at(along: float) -> float:
		if is_main:
			return along
		if by_fork:
			return s_fork + (along / length) * (s_merge - s_fork) if length > 0.0 else s_fork
		var j: int = segment_at(along)
		var seg: float = cum[j + 1] - cum[j]
		var t: float = 0.0 if seg <= 0.0 else clampf((along - cum[j]) / seg, 0.0, 1.0)
		return lerpf(proj_s[j], proj_s[j + 1], t)


## Walks the gate link graph for CHECK_KEY_COVERAGE: per gate, the distinct sequences of key groups crossed from
## it to the next group-0 gate (at most MAX_LISTED + 1), each with one example path. Iterative (an explicit stack),
## so no call-depth limit applies. Made per build() call.
class KeyWalk extends RefCounted:
	## Per gate: next-link gate positions.
	var links: Array[PackedInt32Array] = []
	## Per gate: group id.
	var group: PackedInt32Array = PackedInt32Array()
	## Per gate: 1 when a key gate.
	var key: PackedInt32Array = PackedInt32Array()
	## Per gate: 0 not visited, 1 on the current walk, 2 done.
	var state: PackedInt32Array = PackedInt32Array()
	## Per gate: Dictionary sequence (String "2,4") -> example path (PackedInt32Array of positions).
	var memo: Array[Dictionary] = []
	## A gate on a link cycle that never reaches group 0, or -1.
	var cycle_gate: int = -1

	## Sequences from gate [param root] (inclusive) to the next group-0 gate. A gate reached again while it is
	## still on the walk is a cycle: it is recorded in cycle_gate and contributes no sequence.
	func walk(root: int) -> Dictionary:
		if state[root] == 2:
			return memo[root]
		var stack: PackedInt32Array = PackedInt32Array([root])
		var next_link: PackedInt32Array = PackedInt32Array([0])
		state[root] = 1
		while not stack.is_empty():
			var top: int = stack.size() - 1
			var g: int = stack[top]
			var li: int = next_link[top]
			if li < links[g].size():
				next_link[top] = li + 1
				var nx: int = links[g][li]
				if group[nx] == CourseData.LAP_GROUP or state[nx] == 2:
					continue
				if state[nx] == 1:
					if cycle_gate < 0:
						cycle_gate = nx
					continue
				state[nx] = 1
				stack.append(nx)
				next_link.append(0)
			else:
				memo[g] = _combine(g)
				state[g] = 2
				stack.resize(top)
				next_link.resize(top)
		return memo[root]

	## The sequences of gate [param g] once every next gate is done (or on the walk: a cycle, no sequence).
	func _combine(g: int) -> Dictionary:
		var own: String = str(group[g]) if key[g] == 1 and group[g] != CourseData.LAP_GROUP else ""
		var out: Dictionary = {}
		for n in links[g]:
			if group[n] == CourseData.LAP_GROUP:
				_put(out, own, "", PackedInt32Array([g, n]))
				continue
			if state[n] != 2:
				continue
			var sub: Dictionary = memo[n]
			for seq in sub:
				var path: PackedInt32Array = PackedInt32Array([g])
				path.append_array(sub[seq])
				_put(out, own, seq, path)
		return out

	func _put(out: Dictionary, head: String, tail: String, path: PackedInt32Array) -> void:
		var seq: String = head if tail.is_empty() else (tail if head.is_empty() else head + "," + tail)
		if not out.has(seq) and out.size() <= CourseBuilder.MAX_LISTED:
			out[seq] = path


## Bakes [param authoring] (ADR-0004 section 14). [param query] is the CollisionQuery built from the track's
## TrackCollisionData; [param settings] the CourseBuildSettings the pipeline passes in; [param context] the
## SurfaceSet, vehicles and movers (ADR-0004 v3.2; null = missing, so every line that needs it is
## NOT_ASSESSED). Returns every check line in CHECK_ORDER and, when no line is FAIL or NOT_ASSESSED, the
## CourseData (lap_length, the gate tables, key_groups, routes, respawn poses, sectors and fallback, grid poses
## and sectors).
func build(authoring: CourseAuthoring, query: CollisionQuery, settings: CourseBuildSettings,
		context: CourseBuildContext = null) -> CourseBuildResult:
	var result: CourseBuildResult = CourseBuildResult.new()
	var st: BuildState = BuildState.new()
	st.authoring = authoring
	st.settings = settings
	st.query = query
	st.context = context
	result.lines.append(_check_input_authoring(st))
	result.lines.append(_check_input_query(query))
	result.lines.append(_check_input_settings(st))
	result.lines.append(_check_input_context(st))
	if authoring == null or authoring.gates.is_empty():
		_not_assessed_from(result.lines, CHECK_GATE_FIELDS,
				"no CourseAuthoring was passed" if authoring == null else "no gate is authored")
		return result
	st.gates = _sorted_gates(authoring.gates)
	st.respawns = _sorted_respawns(authoring.respawns)
	var fields: CourseCheckLine = _check_gate_fields(st)
	result.lines.append(fields)
	if st.null_gates > 0:
		_not_assessed_from(result.lines, CHECK_NEXT_LINKS, "gate_fields failed: " + fields.message)
		return result
	result.lines.append(_check_next_links(st))
	result.lines.append(_check_respawn_links(st))
	result.lines.append(_check_group_order(st))
	result.lines.append(_check_key_agreement(st))
	result.lines.append(_check_key_coverage(st))
	result.lines.append(_check_gate_sectors(st))
	result.lines.append(_check_respawn_default(st))
	result.lines.append(_check_structure(st))
	result.lines.append(_check_areas(st))
	result.lines.append(_check_routes(st))
	result.lines.append(_check_respawn_progress(st))
	result.lines.append(_check_respawn_line(st))
	result.lines.append(_check_respawn_ground(st))
	result.lines.append(_check_respawn_clear(st))
	result.lines.append(_check_respawn_main(st))
	result.lines.append(_check_respawn_drop(st))
	result.lines.append(_check_grid_behind(st))
	result.lines.append(_check_grid_ground(st))
	result.lines.append(_check_grid_spacing(st))
	result.lines.append(_check_first_corner(st))
	result.lines.append(_check_lane_key_separation(st))
	result.lines.append(_check_fork_lanes(st))
	if result.ok():
		result.course = _assemble(st)
	return result


## The gate quad's pose after the lift (ADR-0004 section 3): the authored [param pose] with its origin raised by
## [param height] / 2 along its own up axis (basis.y, normalised), so the quad stands on the road. The basis is
## unchanged.
## [codeblock]
## var t: Transform3D = CourseBuilder.lifted_pose(Transform3D(Basis.IDENTITY, Vector3(2, 1, -5)), 4.0)  # origin (2, 3, -5)
## [/codeblock]
static func lifted_pose(pose: Transform3D, height: float) -> Transform3D:
	return Transform3D(pose.basis, pose.origin + pose.basis.y.normalized() * (height / 2.0))


## The lap-reference distance of [param along] on a closed main polyline of [param lap_length] whose line lies at
## [param origin_along]: fposmod of the difference, in [0, lap_length). A result within S_EPSILON of the line,
## of 0 or of lap_length (float noise of the projection either side of it), is the line, 0.0, so a point on the
## line never reads as a full lap and gate 0 always has s 0.0 exactly (story 030 review F4).
## [codeblock]
## CourseBuilder.wrap_s(10.0, 30.0, 100.0)  # 80.0
## CourseBuilder.wrap_s(99.9995, 0.0, 100.0)  # 0.0
## CourseBuilder.wrap_s(0.0005, 0.0, 100.0)  # 0.0
## [/codeblock]
static func wrap_s(along: float, origin_along: float, lap_length: float) -> float:
	var s: float = fposmod(along - origin_along, lap_length)
	if s >= lap_length - S_EPSILON or s < S_EPSILON:
		s = 0.0
	return s


# --- checks: each returns its line and writes what it derives into st ---------------------------------------

func _check_input_authoring(st: BuildState) -> CourseCheckLine:
	if st.authoring == null:
		return CourseCheckLine.make(CHECK_INPUT_AUTHORING, _NA, "no CourseAuthoring was passed")
	return CourseCheckLine.make(CHECK_INPUT_AUTHORING, _PASS, "%d gate(s), %d route(s), %d respawn(s)"
			% [st.authoring.gates.size(), st.authoring.routes.size(), st.authoring.respawns.size()])


func _check_input_query(query: CollisionQuery) -> CourseCheckLine:
	if query == null:
		return CourseCheckLine.make(CHECK_INPUT_QUERY, _NA, "no CollisionQuery was passed")
	return CourseCheckLine.make(CHECK_INPUT_QUERY, _PASS, "a CollisionQuery was passed")


func _check_input_settings(st: BuildState) -> CourseCheckLine:
	if st.settings == null:
		return CourseCheckLine.make(CHECK_INPUT_SETTINGS, _NA, "no CourseBuildSettings was passed")
	var problems: PackedStringArray = st.settings.validate()
	st.settings_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_INPUT_SETTINGS, _PASS if st.settings_ok else _FAIL,
			"valid" if st.settings_ok else "; ".join(problems))


## Derives surface_of, r_max and movers_ok. A missing piece is NOT_ASSESSED; a null or unusable entry FAILs.
func _check_input_context(st: BuildState) -> CourseCheckLine:
	var ctx: CourseBuildContext = st.context
	if ctx == null:
		return CourseCheckLine.make(CHECK_INPUT_CONTEXT, _NA, "no CourseBuildContext was passed")
	var problems: PackedStringArray = PackedStringArray()
	var missing: PackedStringArray = PackedStringArray()
	_context_surfaces(st, problems, missing)
	_context_vehicles(st, problems, missing)
	_context_movers(st, problems, missing)
	if not problems.is_empty():
		return CourseCheckLine.make(CHECK_INPUT_CONTEXT, _FAIL, _listed(problems))
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_INPUT_CONTEXT, _NA, "; ".join(missing))
	return CourseCheckLine.make(CHECK_INPUT_CONTEXT, _PASS,
			"%d surface type(s), %d vehicle(s) (largest radius %.3f m, bump capsule %.3f / %.3f m), %d mover(s)"
			% [ctx.surfaces.types.size(), ctx.vehicles.size(), st.r_max, st.bump_r, st.bump_hl, ctx.movers.size()])


## The context's SurfaceSet into st.surface_of (first entry of an id wins); a null entry is a problem.
func _context_surfaces(st: BuildState, problems: PackedStringArray, missing: PackedStringArray) -> void:
	if st.context.surfaces == null:
		missing.append("no SurfaceSet")
		return
	st.surfaces_ok = true
	for t in st.context.surfaces.types:
		if t == null:
			st.surfaces_ok = false
			problems.append("a SurfaceSet entry is null")
		elif not st.surface_of.has(t.id):
			st.surface_of[t.id] = t


## The largest kart radius and bump capsule; a null vehicle or an unusable value is a problem.
func _context_vehicles(st: BuildState, problems: PackedStringArray, missing: PackedStringArray) -> void:
	if st.context.vehicles.is_empty():
		missing.append("no vehicle")
		return
	st.r_max = st.context.largest_kart_radius()
	st.bump_r = st.context.largest_bump_radius()
	st.bump_hl = st.context.largest_bump_half_length()
	if is_nan(st.r_max):
		problems.append("a vehicle entry is null or its radius is not finite and > 0")
	if is_nan(st.bump_r) or is_nan(st.bump_hl):
		problems.append("a vehicle entry is null, or its bump_radius is not finite and > 0, or its bump_half_length is not finite and >= 0")


## The movers; a null mover or one whose layout_error() is not empty is a problem.
func _context_movers(st: BuildState, problems: PackedStringArray, missing: PackedStringArray) -> void:
	if not st.context.movers_given:
		missing.append("no movers (set CourseBuildContext.movers_given for a track without movers)")
		return
	st.movers_ok = true
	for m in st.context.movers:
		if m == null or not m.layout_error().is_empty():
			st.movers_ok = false
			problems.append("a mover entry is null or its layout is not valid")
			return


func _check_gate_fields(st: BuildState) -> CourseCheckLine:
	var problems: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	st.index_ok = true
	st.poses_ok = true
	for g in st.gates:
		if g == null:
			st.null_gates += 1
			continue
		if g.index < 0 or seen.has(g.index):
			st.index_ok = false
			problems.append("gate kk_index %d is negative or not unique" % g.index)
		seen[g.index] = true
		if g.group < 0:
			problems.append("gate %d: group %d is negative" % [g.index, g.group])
		if not (is_finite(g.width) and g.width > 0.0 and is_finite(g.height) and g.height > 0.0):
			problems.append("gate %d: width %s and height %s must be finite and > 0" % [g.index, g.width, g.height])
		if not (g.pose.is_finite() and not is_zero_approx(g.pose.basis.determinant())):
			st.poses_ok = false
			problems.append("gate %d: the pose is not finite or its basis is not invertible" % g.index)
		elif not g.pose.basis.is_conformal():
			problems.append("gate %d: the basis is not conformal (its axes are not orthogonal or not of equal length)"
					% g.index)
		elif g.pose.basis.determinant() <= 0.0:
			problems.append("gate %d: the basis is mirrored (determinant <= 0)" % g.index)
	if st.null_gates > 0:
		return CourseCheckLine.make(CHECK_GATE_FIELDS, _FAIL, "%d gate entr(ies) are null" % st.null_gates)
	st.fields_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_GATE_FIELDS, _PASS if st.fields_ok else _FAIL,
			"%d gate(s)" % st.gates.size() if st.fields_ok else _listed(problems))


## Next links by position; an empty kk_next is the default, the next position, the last wrapping to the first.
func _check_next_links(st: BuildState) -> CourseCheckLine:
	if not st.index_ok:
		return CourseCheckLine.make(CHECK_NEXT_LINKS, _NA, "gate kk_index values are not unique (gate_fields)")
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var n: int = gates.size()
	var pos_of: Dictionary = {}
	for i in n:
		pos_of[gates[i].index] = i
	var problems: PackedStringArray = PackedStringArray()
	for i in n:
		var out: PackedInt32Array = PackedInt32Array()
		if gates[i].next.is_empty():
			var d: int = (i + 1) % n
			if d == i:
				problems.append("gate %d: next links to itself" % gates[i].index)
			else:
				out.append(d)
		for target in gates[i].next:
			if not pos_of.has(target):
				problems.append("gate %d: next %d is not a gate" % [gates[i].index, target])
			elif target == gates[i].index:
				problems.append("gate %d: next links to itself" % target)
			else:
				var p: int = pos_of[target]
				if out.has(p):
					problems.append("gate %d: next %d is listed twice" % [gates[i].index, target])
				else:
					out.append(p)
		st.links.append(out)
	st.links_ok = problems.is_empty()
	return CourseCheckLine.make(CHECK_NEXT_LINKS, _PASS if st.links_ok else _FAIL,
			"%d link(s)" % _link_count(st.links) if st.links_ok else _listed(problems))


func _check_respawn_links(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	st.gate_respawn.resize(gates.size())
	st.gate_respawn.fill(-1)
	st.respawn_map_ok = true
	var problems: PackedStringArray = PackedStringArray()
	var rpos_of: Dictionary = {}
	for k in st.respawns.size():
		var r: CourseAuthoring.Respawn = st.respawns[k]
		if r == null or r.index < 0 or rpos_of.has(r.index) or not r.pose.is_finite():
			st.respawn_map_ok = false
			problems.append("respawn entry %d is null, or its kk_index %d is negative or not unique, or its pose is not finite"
					% [k, -1 if r == null else r.index])
			continue
		rpos_of[r.index] = k
	var named: int = 0
	for i in gates.size():
		if gates[i].respawn == CourseAuthoring.NONE:
			continue
		named += 1
		if rpos_of.has(gates[i].respawn):
			var p: int = rpos_of[gates[i].respawn]
			st.gate_respawn[i] = p
		else:
			problems.append("gate %d: kk_respawn %d is not a respawn" % [gates[i].index, gates[i].respawn])
	return CourseCheckLine.make(CHECK_RESPAWN_LINKS, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) name a respawn, %d respawn(s)" % [named, st.respawns.size()] if problems.is_empty() else _listed(problems))


func _check_group_order(st: BuildState) -> CourseCheckLine:
	if not st.links_ok:
		return CourseCheckLine.make(CHECK_GROUP_ORDER, _NA, "the next links are not usable (gate_fields / next_links)")
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var problems: PackedStringArray = PackedStringArray()
	for a in gates.size():
		for b in st.links[a]:
			if gates[b].group != CourseData.LAP_GROUP and gates[b].group < gates[a].group:
				problems.append("link %d > %d goes from group %d down to group %d"
						% [gates[a].index, gates[b].index, gates[a].group, gates[b].group])
	return CourseCheckLine.make(CHECK_GROUP_ORDER, _PASS if problems.is_empty() else _FAIL,
			"groups never decrease along a link" if problems.is_empty() else _listed(problems))


func _check_key_agreement(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var first_of_group: Dictionary = {}
	var problems: PackedStringArray = PackedStringArray()
	for i in gates.size():
		var grp: int = gates[i].group
		if not first_of_group.has(grp):
			first_of_group[grp] = i
			continue
		var first: int = first_of_group[grp]
		if gates[first].key != gates[i].key:
			problems.append("group %d: gate %d is key %s, gate %d is key %s"
					% [grp, gates[first].index, gates[first].key, gates[i].index, gates[i].key])
	return CourseCheckLine.make(CHECK_KEY_AGREEMENT, _PASS if problems.is_empty() else _FAIL,
			"%d group(s) agree" % first_of_group.size() if problems.is_empty() else _listed(problems))


## Derives gate_key, group_ids and key_groups, then walks every lap path from each group-0 gate and compares the
## key groups it crosses (per gate key flag, in path order) with key_groups.
func _check_key_coverage(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	var key_set: Dictionary = {}
	var starts: PackedInt32Array = PackedInt32Array()
	for i in gates.size():
		st.gate_key.append(1 if gates[i].key else 0)
		st.group_ids.append(gates[i].group)
		if gates[i].key and gates[i].group != CourseData.LAP_GROUP:
			key_set[gates[i].group] = true
		if gates[i].group == CourseData.LAP_GROUP:
			starts.append(i)
	st.key_groups = PackedInt32Array(key_set.keys())
	st.key_groups.sort()
	if not st.links_ok:
		return CourseCheckLine.make(CHECK_KEY_COVERAGE, _NA, "the next links are not usable (gate_fields / next_links)")
	if starts.is_empty():
		return CourseCheckLine.make(CHECK_KEY_COVERAGE, _NA, "no gate is in group 0, so no lap path starts")
	var walk: KeyWalk = KeyWalk.new()
	walk.links = st.links
	walk.group = st.group_ids
	walk.key = st.gate_key
	walk.state.resize(gates.size())
	walk.memo.resize(gates.size())
	var expected_parts: PackedStringArray = PackedStringArray()
	for k in st.key_groups:
		expected_parts.append(str(k))
	var expected: String = ",".join(expected_parts)
	var problems: PackedStringArray = PackedStringArray()
	var distinct_sequences: int = 0
	for z in starts:
		for nx in st.links[z]:
			var found: Dictionary = {}
			if st.group_ids[nx] == CourseData.LAP_GROUP:
				found[""] = PackedInt32Array([nx])
			else:
				found = walk.walk(nx)
			for seq in found:
				distinct_sequences += 1
				if seq != expected:
					var names: PackedStringArray = PackedStringArray([str(gates[z].index)])
					for p in found[seq]:
						names.append(str(gates[p].index))
					problems.append("path %s crosses key groups [%s], expected [%s]"
							% [" > ".join(names), seq.replace(",", ", "), expected.replace(",", ", ")])
	if walk.cycle_gate >= 0:
		problems.append("link cycle through gate %d not passing through group 0" % gates[walk.cycle_gate].index)
	return CourseCheckLine.make(CHECK_KEY_COVERAGE, _PASS if problems.is_empty() else _FAIL,
			"every lap path (%d distinct key sequence(s)) crosses key groups [%s] once each"
			% [distinct_sequences, expected.replace(",", ", ")] if problems.is_empty() else _listed(problems))


## Lifts every gate (ADR-0004 section 3), then checks the sector rule on every link.
func _check_gate_sectors(st: BuildState) -> CourseCheckLine:
	var gates: Array[CourseAuthoring.Gate] = st.gates
	for g in gates:
		st.xform.append(lifted_pose(g.pose, g.height))
		st.half.append(Vector2(g.width / 2.0, g.height / 2.0))
	if not st.links_ok or not st.fields_ok:
		return CourseCheckLine.make(CHECK_GATE_SECTORS, _NA, "the gates or links are not usable (gate_fields / next_links)")
	if not st.settings_ok:
		return CourseCheckLine.make(CHECK_GATE_SECTORS, _NA, "no valid CourseBuildSettings (gate_sector_tolerance_m)")
	var tol: float = st.settings.gate_sector_tolerance_m
	var problems: PackedStringArray = PackedStringArray()
	for a in gates.size():
		var fa: Vector3 = -st.xform[a].basis.z.normalized()
		for b in st.links[a]:
			var fb: Vector3 = -st.xform[b].basis.z.normalized()
			var front: float = INF
			for c in _corners(st.xform[b], st.half[b]):
				front = minf(front, (c - st.xform[a].origin).dot(fa))
			var back: float = -INF
			for c in _corners(st.xform[a], st.half[a]):
				back = maxf(back, (c - st.xform[b].origin).dot(fb))
			if front < -tol:
				problems.append("sector %d > %d: a corner of gate %d lies %.3f m behind gate %d's plane"
						% [gates[a].index, gates[b].index, gates[b].index, -front, gates[a].index])
			if back > tol:
				problems.append("sector %d > %d: a corner of gate %d lies %.3f m in front of gate %d's plane"
						% [gates[a].index, gates[b].index, gates[a].index, back, gates[b].index])
	return CourseCheckLine.make(CHECK_GATE_SECTORS, _PASS if problems.is_empty() else _FAIL,
			"%d sector(s) within %.3f m" % [_link_count(st.links), tol] if problems.is_empty() else _listed(problems))


## Builds the route geometry (main restarted at gate 0's projection; fork, merge and s_main of every route),
## measures lap_length and gate_s (s_main at the gate on its route, wrapped to [0, lap_length)), then gives
## every gate without kk_respawn the respawn with the largest s <= its gate_s (ties: the lowest respawn
## position). Gate 0's default wraps to the last respawn of the lap (the largest s; ADR-0004 v3.1 section 9).
func _check_respawn_default(st: BuildState) -> CourseCheckLine:
	for i in st.authoring.routes.size():
		var r: CourseAuthoring.Route = st.authoring.routes[i]
		if r != null and r.kind == CourseRoute.KIND_MAIN:
			st.main_index = i
			st.lap_length = _closed_length(r.points)
			break
	if not (st.main_index >= 0 and st.authoring.routes[st.main_index].points.size() >= 2
			and is_finite(st.lap_length) and st.lap_length > 0.0):
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "no main route with a finite length > 0, so gate_s is unknown")
	if not st.poses_ok:
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "a gate pose is not usable (gate_fields)")
	_build_geometry(st)
	_place_gates(st)
	if st.respawns.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "no respawn is authored")
	if not st.respawn_map_ok:
		return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _NA, "the respawns are not usable (respawn_links)")
	_place_respawns(st)
	var problems: PackedStringArray = PackedStringArray()
	var defaulted: int = 0
	for i in st.gates.size():
		if st.gates[i].respawn != CourseAuthoring.NONE:
			continue
		defaulted += 1
		var best: int = -1
		for k in st.respawn_s.size():
			if (i == 0 or st.respawn_s[k] <= st.gate_s64[i]) and (best < 0 or st.respawn_s[k] > st.respawn_s[best]):
				best = k
		st.gate_respawn[i] = best
		if best < 0:
			problems.append("gate %d (s %.3f m): no respawn has s <= the gate's s; author kk_respawn"
					% [st.gates[i].index, st.gate_s64[i]])
	return CourseCheckLine.make(CHECK_RESPAWN_DEFAULT, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) take the nearest respawn behind them (gate 0 wraps)" % defaulted if problems.is_empty() else _listed(problems))


## Per gate: its route, along and s (gate_s64 and the 32-bit gate_s).
func _place_gates(st: BuildState) -> void:
	for g in st.gates:
		var at: Spot = _place(st, g.pose.origin)
		st.gate_route.append(at.route)
		st.gate_along.append(at.along)
		var s_val: float = _s_of(st, at.route, at.along)
		st.gate_s64.append(s_val)
		st.gate_s.append(s_val)


## Per respawn: its route, along and s.
func _place_respawns(st: BuildState) -> void:
	for r in st.respawns:
		var at: Spot = _place(st, r.pose.origin)
		st.respawn_route.append(at.route)
		st.respawn_along.append(at.along)
		st.respawn_s.append(_s_of(st, at.route, at.along))


## GDD AC2 and reachability (ADR-0004 v3.1 section 13). Also validates the grid entries and fills st.grid.
func _check_structure(st: BuildState) -> CourseCheckLine:
	var problems: PackedStringArray = PackedStringArray()
	var mains: int = 0
	for r in st.authoring.routes:
		if r != null and r.kind == CourseRoute.KIND_MAIN:
			mains += 1
			if not r.closed:
				problems.append("main route %s is not closed (kk_closed)" % r.id)
	if mains != 1:
		problems.append("%d main route(s); exactly 1 is required" % mains)
	if st.gates[0].group != CourseData.LAP_GROUP:
		problems.append("gate %d (gate 0, the line) is in group %d, not %d" % [st.gates[0].index, st.gates[0].group, CourseData.LAP_GROUP])
	_check_grid_entries(st, problems)
	if not st.links_ok:
		if problems.is_empty():
			return CourseCheckLine.make(CHECK_STRUCTURE, _NA, "the next links are not usable (gate_fields / next_links), so reachability is unknown")
	else:
		var off: PackedStringArray = PackedStringArray()
		var on_path: PackedByteArray = _on_lap_path(st)
		for i in st.gates.size():
			if on_path[i] == 0:
				off.append(str(st.gates[i].index))
		if not off.is_empty():
			problems.append("gate(s) %s lie on no lap path (not reached from group 0, or never reaching it)" % _listed(off))
	return CourseCheckLine.make(CHECK_STRUCTURE, _PASS if problems.is_empty() else _FAIL,
			"one closed main route, gate 0 in group 0, %d grid poses, every gate on a lap path" % CourseData.GRID_SLOTS
			if problems.is_empty() else _listed(problems))


## Validates the grid entries (exactly GRID_SLOTS, slots 0 ... GRID_SLOTS - 1 once each, finite poses with an
## invertible basis) into [param problems]; when they pass, fills st.grid sorted by slot.
func _check_grid_entries(st: BuildState, problems: PackedStringArray) -> void:
	var grid: Array[CourseAuthoring.GridPose] = st.authoring.grid
	var by_slot: Array[Transform3D] = []
	by_slot.resize(CourseData.GRID_SLOTS)
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(CourseData.GRID_SLOTS)
	var before: int = problems.size()
	if grid.size() != CourseData.GRID_SLOTS:
		problems.append("%d grid pose(s); exactly %d are required" % [grid.size(), CourseData.GRID_SLOTS])
	for k in grid.size():
		var gp: CourseAuthoring.GridPose = grid[k]
		if gp == null:
			problems.append("grid entry %d is null" % k)
		elif gp.slot < 0 or gp.slot >= CourseData.GRID_SLOTS or seen[gp.slot] == 1:
			problems.append("grid slot %d is out of 0 ... %d or not unique" % [gp.slot, CourseData.GRID_SLOTS - 1])
		elif not (gp.pose.is_finite() and not is_zero_approx(gp.pose.basis.determinant())):
			problems.append("grid slot %d: the pose is not finite or its basis is not invertible" % gp.slot)
		else:
			seen[gp.slot] = 1
			by_slot[gp.slot] = gp.pose
	if problems.size() == before:
		st.grid = by_slot
		st.grid_ok = true


## Per gate: 1 when it is reached from a group-0 gate along next links and reaches a group-0 gate.
func _on_lap_path(st: BuildState) -> PackedByteArray:
	var n: int = st.gates.size()
	var prevs: Array[PackedInt32Array] = []
	prevs.resize(n)
	for a in n:
		for b in st.links[a]:
			prevs[b].append(a)
	var fwd: PackedByteArray = _reach(st, st.links)
	var back: PackedByteArray = _reach(st, prevs)
	var out: PackedByteArray = PackedByteArray()
	out.resize(n)
	for i in n:
		out[i] = 1 if fwd[i] == 1 and back[i] == 1 else 0
	return out


## Gates reached from the group-0 gates (inclusive) along [param adj].
func _reach(st: BuildState, adj: Array[PackedInt32Array]) -> PackedByteArray:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(st.gates.size())
	var stack: PackedInt32Array = PackedInt32Array()
	for i in st.gates.size():
		if st.gates[i].group == CourseData.LAP_GROUP:
			seen[i] = 1
			stack.append(i)
	while not stack.is_empty():
		var g: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		for nx in adj[g]:
			if seen[nx] == 0:
				seen[nx] = 1
				stack.append(nx)
	return seen


func _check_areas(st: BuildState) -> CourseCheckLine:
	var problems: PackedStringArray = PackedStringArray()
	for k in st.authoring.areas.size():
		var a: CourseAuthoring.Area = st.authoring.areas[k]
		if a == null:
			problems.append("area %d is null" % k)
			continue
		if not AREA_KIND_NAMES.has(a.kind):
			problems.append("area %d: kind %s is not one of %s" % [k, a.kind, AREA_KIND_NAMES])
		if not (a.pose.is_finite() and not is_zero_approx(a.pose.basis.determinant()) and is_finite(a.param)):
			problems.append("area %d: the pose or param is not finite, or the basis is not invertible" % k)
		if a.shape == CourseAuthoring.AREA_SHAPE_BOX:
			var h: Vector3 = a.half_extents
			if not (h.is_finite() and h.x > 0.0 and h.y > 0.0 and h.z > 0.0):
				problems.append("area %d: box half extents %s must be finite and > 0" % [k, h])
		elif a.shape == CourseAuthoring.AREA_SHAPE_CYLINDER:
			if not (is_finite(a.radius) and a.radius > 0.0 and is_finite(a.half_height) and a.half_height > 0.0):
				problems.append("area %d: cylinder radius %s and half height %s must be finite and > 0" % [k, a.radius, a.half_height])
		else:
			problems.append("area %d: shape %d is unknown" % [k, a.shape])
	st.areas_ok = problems.is_empty()
	if st.areas_ok:
		_cache_hazards(st)
	return CourseCheckLine.make(CHECK_AREAS, _PASS if st.areas_ok else _FAIL,
			"%d area(s)" % st.authoring.areas.size() if st.areas_ok else _listed(problems))


## Route problems that need no input first (a FAIL is never hidden), then the fork / merge tolerance, then the
## bake of every route's tables and spans. WARN (still ok) when a cpu or item route strays off main's road
## (_projection_warnings).
func _check_routes(st: BuildState) -> CourseCheckLine:
	var problems: PackedStringArray = _route_problems(st)
	if not problems.is_empty():
		return CourseCheckLine.make(CHECK_ROUTES, _FAIL, _listed(problems))
	var missing: PackedStringArray = _missing(st, true, true, true, true)
	if not st.geo_ok:
		missing.append("no usable main route and gate 0")
	if not st.areas_ok:
		missing.append("the areas are not usable (areas)")
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_ROUTES, _NA, "; ".join(missing))
	_ensure_scratch(st)
	st.route_gap.resize(st.geos.size())
	st.route_gap.fill(INF)
	var samples: int = 0
	var spans: int = 0
	for geo in st.geos:
		var baked: CourseRoute = _sample_route(st, geo)
		st.routes.append(baked)
		samples += baked.sample_count()
		spans += baked.span_count()
	st.routes_ok = true
	var summary: String = "%d route(s), %d sample(s) every %.3f m, %d span(s)" % [st.routes.size(), samples,
			st.settings.sample_spacing_m, spans]
	var warns: PackedStringArray = _projection_warnings(st)
	if not warns.is_empty():
		return CourseCheckLine.make(CHECK_ROUTES, _WARN, summary + "; " + _listed(warns))
	return CourseCheckLine.make(CHECK_ROUTES, _PASS, summary)


## The route FAILs: null entries, unknown kinds, unusable geometry, an s_main that does not resolve, and a fork or
## merge farther than fork_merge_tolerance_m from any other route.
func _route_problems(st: BuildState) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var kinds: Array[StringName] = [CourseRoute.KIND_MAIN, CourseRoute.KIND_BRANCH, CourseRoute.KIND_CPU,
			CourseRoute.KIND_ITEM, CourseRoute.KIND_CUT]
	for i in st.authoring.routes.size():
		var r: CourseAuthoring.Route = st.authoring.routes[i]
		if r == null:
			problems.append("route entry %d is null" % i)
			continue
		if not kinds.has(r.kind):
			problems.append("route %s: kind %s is unknown" % [r.id, r.kind])
		if not st.geo_ok:
			continue
		var geo: RouteGeo = st.geos[i]
		if not geo.usable:
			problems.append("route %s: fewer than 2 points, a point not finite, or length 0" % r.id)
		elif not geo.s_ok:
			problems.append("route %s: s_main does not resolve (its fork / merge parents form a cycle)" % r.id)
		elif _has_fork(geo) and st.settings_ok:
			var tol: float = st.settings.fork_merge_tolerance_m
			if geo.fork_dist > tol:
				problems.append("route %s: no route within %.3f m of its first point (fork; nearest %.3f m)" % [r.id, tol, geo.fork_dist])
			if geo.merge_dist > tol:
				problems.append("route %s: no route within %.3f m of its last point (merge; nearest %.3f m)" % [r.id, tol, geo.merge_dist])
	return problems


## cpu and item routes whose s_main is read off main where main has no road: per route, its first sample lying
## farther from main's point at that s_main than main's half width on that side (story 030 review F7).
func _projection_warnings(st: BuildState) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var main: CourseRoute = st.routes[st.main_index]
	var main_geo: RouteGeo = st.geos[st.main_index]
	for r in st.routes:
		if r.kind != CourseRoute.KIND_CPU and r.kind != CourseRoute.KIND_ITEM:
			continue
		for s in r.sample_count():
			var along: float = fposmod(r.s_main[s], st.lap_length)
			var k: int = clampi(roundi(along / main.spacing), 0, main.sample_count() - 1)
			var off: Vector3 = r.pos[s] - main_geo.point_at(along)
			var lat: float = off.dot(main.tangent[k].cross(main.up[k]))
			var half: float = main.half_right[k] if lat > 0.0 else main.half_left[k]
			if off.length() > half + S_EPSILON:
				out.append("route %s sample %d lies %.3f m from main at its s_main, past main's %.3f m half width"
						% [r.id, s, off.length(), half])
				break
	return out


## Respawn pairs: per gate with a resolved respawn, 0 = fine, 1 = ahead of the gate (gains progress), 2 = across
## the line. A group-0 gate may use a respawn behind the line (ADR-0004 v3.1 section 9); a respawn that breaks
## the rule is "ahead" when the way forward from the gate to it is no longer than the way back over the line.
func _respawn_verdict(st: BuildState, g: int, r: int) -> PackedFloat64Array:
	var lap: float = st.lap_length
	var sg: float = st.gate_s64[g]
	var sr: float = st.respawn_s[r]
	if st.group_ids[g] == CourseData.LAP_GROUP:
		var ahead_line: float = fposmod(sr - sg, lap)
		var code: int = _PAIR_AHEAD if ahead_line > S_EPSILON and ahead_line <= lap * HALF_LAP_FRACTION else _PAIR_OK
		return PackedFloat64Array([code, ahead_line, lap - ahead_line])
	if sr <= sg + S_EPSILON:
		return PackedFloat64Array([_PAIR_OK, 0.0, 0.0])
	var ahead: float = sr - sg
	return PackedFloat64Array([_PAIR_AHEAD if ahead <= lap * HALF_LAP_FRACTION else _PAIR_ACROSS, ahead, lap - ahead])


## Why the respawn-pair lines cannot be assessed, or "".
func _respawn_pairs_missing(st: BuildState) -> String:
	if st.respawns.is_empty():
		return "no respawn is authored"
	if st.respawn_s.size() != st.respawns.size():
		return "respawn s is unknown (respawn_default)"
	return ""


func _check_respawn_progress(st: BuildState) -> CourseCheckLine:
	var why: String = _respawn_pairs_missing(st)
	if not why.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_PROGRESS, _NA, why)
	var problems: PackedStringArray = PackedStringArray()
	var pairs: int = 0
	for g in st.gates.size():
		var r: int = st.gate_respawn[g]
		if r < 0:
			continue
		pairs += 1
		var v: PackedFloat64Array = _respawn_verdict(st, g, r)
		if int(v[0]) == _PAIR_AHEAD:
			problems.append("gate %d (s %.3f m) uses respawn %d (s %.3f m), %.3f m ahead of it: it gains progress"
					% [st.gates[g].index, st.gate_s64[g], st.respawns[r].index, st.respawn_s[r], v[1]])
	return CourseCheckLine.make(CHECK_RESPAWN_PROGRESS, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s): no respawn is ahead of its gate" % pairs if problems.is_empty() else _listed(problems))


func _check_respawn_line(st: BuildState) -> CourseCheckLine:
	var why: String = _respawn_pairs_missing(st)
	if not why.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_LINE, _NA, why)
	var problems: PackedStringArray = PackedStringArray()
	var pairs: int = 0
	for g in st.gates.size():
		var r: int = st.gate_respawn[g]
		if r < 0:
			continue
		pairs += 1
		var v: PackedFloat64Array = _respawn_verdict(st, g, r)
		if int(v[0]) == _PAIR_ACROSS:
			problems.append("gate %d (s %.3f m) uses respawn %d (s %.3f m), %.3f m behind it across the line: it changes lap"
					% [st.gates[g].index, st.gate_s64[g], st.respawns[r].index, st.respawn_s[r], v[2]])
	return CourseCheckLine.make(CHECK_RESPAWN_LINE, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s): no respawn lies across the line from its gate" % pairs if problems.is_empty() else _listed(problems))


func _check_respawn_ground(st: BuildState) -> CourseCheckLine:
	var missing: PackedStringArray = _missing(st, true, true, true, true)
	if st.respawns.is_empty() or not st.respawn_map_ok:
		missing.append("no usable respawn (respawn_links)")
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_GROUND, _NA, "; ".join(missing))
	_ensure_scratch(st)
	var problems: PackedStringArray = PackedStringArray()
	for r in st.respawns:
		var what: String = _footprint_problem(st, r.pose, true)
		if not what.is_empty():
			problems.append("respawn %d %s" % [r.index, what])
	return CourseCheckLine.make(CHECK_RESPAWN_GROUND, _PASS if problems.is_empty() else _FAIL,
			"%d respawn(s) on road ground, none on a pad or ramp" % st.respawns.size() if problems.is_empty() else _listed(problems))


func _check_respawn_clear(st: BuildState) -> CourseCheckLine:
	var missing: PackedStringArray = PackedStringArray()
	if st.context == null:
		missing.append("no CourseBuildContext")
	else:
		if not st.movers_ok:
			missing.append("no usable movers (input_context)")
		if is_nan(st.r_max):
			missing.append("no usable vehicle radius (input_context)")
	if not st.areas_ok:
		missing.append("the areas are not usable (areas)")
	if st.respawns.is_empty() or not st.respawn_map_ok:
		missing.append("no usable respawn (respawn_links)")
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_CLEAR, _NA, "; ".join(missing))
	var problems: PackedStringArray = PackedStringArray()
	for r in st.respawns:
		var p: Vector3 = r.pose.origin
		for h in st.hazard_area.size():
			if _hazard_holds(st, h, p, st.r_max):
				var k: int = st.hazard_area[h]
				problems.append("respawn %d is within %.3f m of hazard area %d (%s)" % [r.index, st.r_max, k, st.authoring.areas[k].kind])
		for m in st.context.movers:
			if m.sweeps_point(p, st.r_max):
				problems.append("respawn %d is inside mover %d's swept volume (within %.3f m)" % [r.index, m.id, st.r_max])
	return CourseCheckLine.make(CHECK_RESPAWN_CLEAR, _PASS if problems.is_empty() else _FAIL,
			"%d respawn(s) clear of %d area(s) and %d mover(s)" % [st.respawns.size(), st.authoring.areas.size(), st.context.movers.size()]
			if problems.is_empty() else _listed(problems))


## GDD AC8 and respawn_fallback. A gate on a min_speed branch before its speed check (the branch's first gap:
## its first sample whose centre ground cast misses; the whole branch when it has none) is in the run-up and
## must use a respawn on main; a gate past the gap may use one after it (owner decision 2026-12-04).
func _check_respawn_main(st: BuildState) -> CourseCheckLine:
	var why: String = _respawn_pairs_missing(st)
	if not why.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_MAIN, _NA, why)
	var problems: PackedStringArray = PackedStringArray()
	var gated: int = 0
	for g in st.gates.size():
		var route: int = st.gate_route[g]
		var src: CourseAuthoring.Route = st.geos[route].src
		if src.kind != CourseRoute.KIND_BRANCH or not (src.min_speed > 0.0):
			continue
		if not st.routes_ok:
			return CourseCheckLine.make(CHECK_RESPAWN_MAIN, _NA, "gate %d is on min_speed branch %s, whose speed check (its first gap) is unknown: the route tables are not baked (routes)"
					% [st.gates[g].index, src.id])
		if st.gate_along[g] >= st.route_gap[route] - S_EPSILON:
			continue
		gated += 1
		var r: int = st.gate_respawn[g]
		if r >= 0 and st.respawn_route[r] != st.main_index:
			problems.append("gate %d is in the run-up of min_speed branch %s but uses respawn %d on route %s, not main"
					% [st.gates[g].index, src.id, st.respawns[r].index, st.geos[st.respawn_route[r]].src.id])
	_fill_fallback(st, problems)
	return CourseCheckLine.make(CHECK_RESPAWN_MAIN, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) in min_speed run-ups use a main respawn; every respawn has a main fallback" % gated
			if problems.is_empty() else _listed(problems))


## st.respawn_fallback: itself on main; otherwise the largest main s <= its s, wrapping to the largest main s;
## ties to the lowest position. A respawn with no main respawn at all is a problem.
func _fill_fallback(st: BuildState, problems: PackedStringArray) -> void:
	st.respawn_fallback.resize(st.respawns.size())
	for k in st.respawns.size():
		var fb: int = k if st.respawn_route[k] == st.main_index else -1
		if fb < 0:
			var wrap_best: int = -1
			for j in st.respawns.size():
				if st.respawn_route[j] != st.main_index:
					continue
				if st.respawn_s[j] <= st.respawn_s[k] and (fb < 0 or st.respawn_s[j] > st.respawn_s[fb]):
					fb = j
				if wrap_best < 0 or st.respawn_s[j] > st.respawn_s[wrap_best]:
					wrap_best = j
			if fb < 0:
				fb = wrap_best
		st.respawn_fallback[k] = fb
		if fb < 0:
			problems.append("respawn %d has no respawn on main for respawn_fallback" % st.respawns[k].index)


func _check_respawn_drop(st: BuildState) -> CourseCheckLine:
	var why: String = _respawn_pairs_missing(st)
	if not why.is_empty():
		return CourseCheckLine.make(CHECK_RESPAWN_DROP, _NA, why)
	if not st.routes_ok:
		return CourseCheckLine.make(CHECK_RESPAWN_DROP, _NA, "the route tables are not baked (routes), so DROP edges are unknown")
	var max_m: float = st.settings.respawn_drop_max_m
	var problems: PackedStringArray = PackedStringArray()
	var checked: int = 0
	for g in st.gates.size():
		var route: int = st.gate_route[g]
		var r: int = st.gate_respawn[g]
		if r < 0 or not _has_drop(st.routes[route]):
			continue
		checked += 1
		var d: float = 0.0
		if st.respawn_route[r] == route:
			var geo: RouteGeo = st.geos[route]
			d = st.gate_along[g] - st.respawn_along[r]
			d = fposmod(d, geo.length) if geo.closed else absf(d)
		else:
			d = fposmod(st.gate_s64[g] - st.respawn_s[r], st.lap_length)
		if d > max_m + S_EPSILON:
			problems.append("gate %d on route %s (a DROP / OPEN_EDGE route) is %.3f m from respawn %d (max %.3f m)"
					% [st.gates[g].index, st.geos[route].src.id, d, st.respawns[r].index, max_m])
	return CourseCheckLine.make(CHECK_RESPAWN_DROP, _PASS if problems.is_empty() else _FAIL,
			"%d gate(s) on DROP / OPEN_EDGE routes within %.3f m of their respawn" % [checked, max_m]
			if problems.is_empty() else _listed(problems))


func _check_grid_behind(st: BuildState) -> CourseCheckLine:
	if not st.grid_ok:
		return CourseCheckLine.make(CHECK_GRID_BEHIND, _NA, "the grid poses are not usable (structure)")
	if not st.geo_ok:
		return CourseCheckLine.make(CHECK_GRID_BEHIND, _NA, "no usable main route and gate 0")
	var o0: Vector3 = st.gates[0].pose.origin
	var fwd0: Vector3 = -st.gates[0].pose.basis.z.normalized()
	var problems: PackedStringArray = PackedStringArray()
	for slot in st.grid.size():
		var p: Vector3 = st.grid[slot].origin
		var plane: float = (p - o0).dot(fwd0)
		var at: Spot = _place(st, p)
		var to_line: float = fposmod(st.lap_length - _s_of(st, at.route, at.along), st.lap_length)
		if not (plane < 0.0 and to_line <= st.lap_length * HALF_LAP_FRACTION):
			problems.append("grid slot %d is not behind gate 0 (%.3f m from its plane, %.3f m before the line)" % [slot, plane, to_line])
	return CourseCheckLine.make(CHECK_GRID_BEHIND, _PASS if problems.is_empty() else _FAIL,
			"%d grid pose(s) behind gate 0" % st.grid.size() if problems.is_empty() else _listed(problems))


func _check_grid_ground(st: BuildState) -> CourseCheckLine:
	var missing: PackedStringArray = _missing(st, true, true, true, true)
	if not st.grid_ok:
		missing.append("the grid poses are not usable (structure)")
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_GRID_GROUND, _NA, "; ".join(missing))
	_ensure_scratch(st)
	var problems: PackedStringArray = PackedStringArray()
	for slot in st.grid.size():
		var what: String = _footprint_problem(st, st.grid[slot], false)
		if not what.is_empty():
			problems.append("grid slot %d %s" % [slot, what])
	return CourseCheckLine.make(CHECK_GRID_GROUND, _PASS if problems.is_empty() else _FAIL,
			"%d grid pose(s) on road ground" % st.grid.size() if problems.is_empty() else _listed(problems))


## Every two grid poses keep the largest kart-to-kart capsules apart (owner decision 2026-12-04): along slot i's
## heading at least 2 x (bump_radius + bump_half_length) + grid_spacing_margin_m, or across it at least
## 2 x bump_radius + grid_spacing_margin_m.
func _check_grid_spacing(st: BuildState) -> CourseCheckLine:
	var missing: PackedStringArray = _missing(st, false, true, false, false)
	if st.context == null:
		missing.append("no CourseBuildContext")
	elif is_nan(st.bump_r) or is_nan(st.bump_hl):
		missing.append("no usable vehicle bump capsule (input_context)")
	if not st.grid_ok:
		missing.append("the grid poses are not usable (structure)")
	if not missing.is_empty():
		return CourseCheckLine.make(CHECK_GRID_SPACING, _NA, "; ".join(missing))
	var margin: float = st.settings.grid_spacing_margin_m
	var need_along: float = 2.0 * (st.bump_r + st.bump_hl) + margin
	var need_across: float = 2.0 * st.bump_r + margin
	var problems: PackedStringArray = PackedStringArray()
	for i in st.grid.size():
		var fwd: Vector3 = -st.grid[i].basis.z.normalized()
		for j in range(i + 1, st.grid.size()):
			var d: Vector3 = st.grid[j].origin - st.grid[i].origin
			var along: float = absf(d.dot(fwd))
			var across: float = (d - fwd * d.dot(fwd)).length()
			if along < need_along - S_EPSILON and across < need_across - S_EPSILON:
				problems.append("grid slots %d and %d are %.3f m apart along slot %d's heading and %.3f m across (need %.3f m along or %.3f m across)"
						% [i, j, along, i, across, need_along, need_across])
	return CourseCheckLine.make(CHECK_GRID_SPACING, _PASS if problems.is_empty() else _FAIL,
			"every two grid poses at least %.3f m apart along or %.3f m across (bump capsule %.3f / %.3f m, margin %.3f m)"
			% [need_along, need_across, st.bump_r, st.bump_hl, margin] if problems.is_empty() else _listed(problems))


## On every path from gate 0, the first gate whose forward direction turns more than first_corner_angle_deg
## from gate 0's (measured in gate 0's ground plane) must have gate_s >= first_corner_min_m. The walk stops at
## that gate and at group-0 gates.
func _check_first_corner(st: BuildState) -> CourseCheckLine:
	if not st.settings_ok:
		return CourseCheckLine.make(CHECK_FIRST_CORNER, _NA, "no valid CourseBuildSettings (first_corner_*)")
	if not st.links_ok or not st.poses_ok:
		return CourseCheckLine.make(CHECK_FIRST_CORNER, _NA, "the gates or links are not usable (gate_fields / next_links)")
	if st.gate_s64.size() != st.gates.size():
		return CourseCheckLine.make(CHECK_FIRST_CORNER, _NA, "gate_s is unknown (respawn_default)")
	var limit: float = deg_to_rad(st.settings.first_corner_angle_deg)
	var min_s: float = st.settings.first_corner_min_m
	var up0: Vector3 = st.gates[0].pose.basis.y.normalized()
	var f0: Vector3 = _flat(-st.gates[0].pose.basis.z, up0)
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(st.gates.size())
	seen[0] = 1
	var stack: PackedInt32Array = PackedInt32Array(st.links[0])
	var problems: PackedStringArray = PackedStringArray()
	var corners: int = 0
	while not stack.is_empty():
		var b: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		if seen[b] == 1 or st.gates[b].group == CourseData.LAP_GROUP:
			continue
		seen[b] = 1
		var fb: Vector3 = _flat(-st.gates[b].pose.basis.z, up0)
		var turn: float = _VERTICAL_TURN if fb.length_squared() == 0.0 else f0.angle_to(fb)
		if turn > limit:
			corners += 1
			if st.gate_s64[b] < min_s - S_EPSILON:
				problems.append("gate %d turns %.1f deg from gate 0 at s %.3f m, under %.3f m after the line"
						% [st.gates[b].index, rad_to_deg(turn), st.gate_s64[b], min_s])
			continue
		for nx in st.links[b]:
			stack.append(nx)
	return CourseCheckLine.make(CHECK_FIRST_CORNER, _PASS if problems.is_empty() else _FAIL,
			"%d first corner(s), each at least %.3f m after the line" % [corners, min_s] if problems.is_empty() else _listed(problems))


## Fails a key gate on a fork lane (ADR-0004 v3.5 sections 4 "Lanes" and 13) whose quad, moved back along its
## forward normal by lane_key_margin_m, still overlaps (outside 0) an in-span sector of another lane of the same
## fork: the kart could cross it while its cursor is on the other lane and lose the key. A gate is on lane k of a
## fork when it starts a sector of lane k and of no other lane of that fork (the fork gate itself starts a sector
## of every lane and is crossed before any lane choice). The moved quad is sampled every sample_spacing_m across
## its width and height, edges included.
func _check_lane_key_separation(st: BuildState) -> CourseCheckLine:
	if not st.links_ok or not st.fields_ok:
		return CourseCheckLine.make(CHECK_LANE_KEY_SEPARATION, _NA, "the gates or links are not usable (gate_fields / next_links)")
	if not st.settings_ok:
		return CourseCheckLine.make(CHECK_LANE_KEY_SEPARATION, _NA, "no valid CourseBuildSettings (lane_key_margin_m)")
	var margin: float = st.settings.lane_key_margin_m
	var problems: PackedStringArray = PackedStringArray()
	var checked: int = 0
	for f: Dictionary in fork_lanes(st.links, _groups(st)):
		var lanes: Array = f["lanes"]
		var gate_lanes: Dictionary = {}  # gate position -> lane indices of the sectors it starts
		for li in lanes.size():
			for sec: Vector2i in lanes[li]:
				var on: Array = gate_lanes.get(sec.x, [])
				if not on.has(li):
					on.append(li)
				gate_lanes[sec.x] = on
		var keys: Array = gate_lanes.keys()
		keys.sort()
		for g: int in keys:
			if g == int(f["fork"]) or (gate_lanes[g] as Array).size() != 1 or not st.gates[g].key:
				continue
			checked += 1
			var own: int = gate_lanes[g][0]
			var xf: Transform3D = st.xform[g]
			var moved: Transform3D = Transform3D(xf.basis, xf.origin + xf.basis.z.normalized() * margin)
			var hit: String = _lane_overlap(st, moved, st.half[g], lanes, own)
			if hit != "":
				problems.append("key gate %d on lane %d of fork %d, moved back %.3f m, overlaps %s"
						% [st.gates[g].index, own, st.gates[int(f["fork"])].index, margin, hit])
	return CourseCheckLine.make(CHECK_LANE_KEY_SEPARATION, _PASS if problems.is_empty() else _FAIL,
			"%d key gate(s) on fork lanes clear of the other lanes %.3f m before the gate" % [checked, margin]
			if problems.is_empty() else _listed(problems))


## WARNs every fork with no merge before group 0 (ADR-0004 v3.5 section 4 "Lanes"): it has no lanes, so lane
## re-assignment never runs there.
func _check_fork_lanes(st: BuildState) -> CourseCheckLine:
	if not st.links_ok or not st.fields_ok:
		return CourseCheckLine.make(CHECK_FORK_LANES, _NA, "the gates or links are not usable (gate_fields / next_links)")
	var table: Array = fork_lanes(st.links, _groups(st))
	var problems: PackedStringArray = PackedStringArray()
	for f: Dictionary in table:
		if int(f["merge"]) < 0:
			problems.append("fork at gate %d has no merge before group 0: no lanes" % st.gates[int(f["fork"])].index)
	return CourseCheckLine.make(CHECK_FORK_LANES, _PASS if problems.is_empty() else _WARN,
			"%d fork(s), each with a merge" % table.size() if problems.is_empty() else _listed(problems))


## The fork / merge / lane table of a next-link graph (ADR-0004 v3.5 section 4 "Lanes"), the derivation of the
## native CourseRuntime.fork_lanes() (native/src/course/course_tables.cpp derive_lanes). [param next] holds each
## gate's next links (gate positions; an Array or PackedInt32Array per gate), [param group] each gate's group. A
## fork is a gate with two or more links. Its merge is the first gate, in breadth-first order of the links from
## the fork (paths stopped at group-0 gates), that every path reaches; a group-0 gate is the merge when every path
## reaches it, and -1 means no merge and no lanes. Lane k is every sector (gate, link) reachable from (fork, k)
## without starting at the merge or at a group-0 gate. Forks ascending, lanes in link order, sectors ascending.
## [codeblock]
## CourseBuilder.fork_lanes([[1], [2, 3], [0], [0]], [0, 1, 2, 2])
## # [{"fork": 1, "merge": 0, "lanes": [[Vector2i(1, 0), Vector2i(2, 0)], [Vector2i(1, 1), Vector2i(3, 0)]]}]
## [/codeblock]
static func fork_lanes(next: Array, group: Array) -> Array:
	var out: Array = []
	for f in next.size():
		var links: PackedInt32Array = PackedInt32Array(next[f])
		if links.size() < 2:
			continue
		var merge: int = _merge_of(next, group, f)
		var lanes: Array = []
		for k in (links.size() if merge >= 0 else 0):
			var in_lane: Dictionary = {Vector2i(f, k): true}
			var stack: Array[Vector2i] = [Vector2i(f, k)]
			while not stack.is_empty():
				var sec: Vector2i = stack.pop_back()
				var b: int = PackedInt32Array(next[sec.x])[sec.y]
				if b == merge or int(group[b]) == CourseData.LAP_GROUP:
					continue
				for i in PackedInt32Array(next[b]).size():
					if not in_lane.has(Vector2i(b, i)):
						in_lane[Vector2i(b, i)] = true
						stack.append(Vector2i(b, i))
			var lane: Array = in_lane.keys()
			lane.sort()
			lanes.append(lane)
		out.append({"fork": f, "merge": merge, "lanes": lanes})
	return out


## The merge of fork [param fork] (fork_lanes()): the first gate in breadth-first order of the links from the fork,
## paths stopped at group-0 gates, that no path from the fork avoids; -1 when none.
static func _merge_of(next: Array, group: Array, fork: int) -> int:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(next.size())
	seen[fork] = 1
	var order: PackedInt32Array = PackedInt32Array([fork])
	var q: int = 0
	while q < order.size():
		var g: int = order[q]
		q += 1
		if g != fork:
			if not _path_escapes(next, group, fork, g):
				return g
			if int(group[g]) == CourseData.LAP_GROUP:
				continue
		for n in PackedInt32Array(next[g]):
			if seen[n] == 0:
				seen[n] = 1
				order.append(n)
	return -1


## True when some path from [param fork], never entering [param avoid], reaches a path end: a group-0 gate other
## than the fork, or a gate with no next link.
static func _path_escapes(next: Array, group: Array, fork: int, avoid: int) -> bool:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(next.size())
	seen[fork] = 1
	var stack: PackedInt32Array = PackedInt32Array([fork])
	while not stack.is_empty():
		var g: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var links: PackedInt32Array = PackedInt32Array(next[g])
		if g != fork and (int(group[g]) == CourseData.LAP_GROUP or links.is_empty()):
			return true
		for n in links:
			if n != avoid and seen[n] == 0:
				seen[n] = 1
				stack.append(n)
	return false


## Each sorted gate's group, by position (the fork_lanes() group input).
static func _groups(st: BuildState) -> Array:
	var out: Array = []
	for g in st.gates:
		out.append(g.group)
	return out


## The first overlap of the quad [param xf] / [param h] (sampled every sample_spacing_m, edges included) with an
## in-span sector of a lane of [param lanes] other than [param own] (a sector also on lane own is skipped):
## "sector A > B of lane L at (x, y, z)" by kk_index, or "" when every sample is outside every such sector.
func _lane_overlap(st: BuildState, xf: Transform3D, h: Vector2, lanes: Array, own: int) -> String:
	var step: float = st.settings.sample_spacing_m
	var nx: int = maxi(1, ceili(2.0 * h.x / step))
	var ny: int = maxi(1, ceili(2.0 * h.y / step))
	var r: Vector3 = xf.basis.x.normalized()
	var u: Vector3 = xf.basis.y.normalized()
	for li in lanes.size():
		if li == own:
			continue
		for sec: Vector2i in lanes[li]:
			if (lanes[own] as Array).has(sec):
				continue
			for i in nx + 1:
				for j in ny + 1:
					var p: Vector3 = xf.origin + r * h.x * (2.0 * i / nx - 1.0) + u * h.y * (2.0 * j / ny - 1.0)
					if _in_span_outside(st, sec.x, sec.y, p) == 0.0:
						return "sector %d > %d of lane %d at (%.3f, %.3f, %.3f)" % [st.gates[sec.x].index,
								st.gates[st.links[sec.x][sec.y]].index, li, p.x, p.y, p.z]
	return ""


## The lateral plus vertical outside distance (m) of [param p] from sector ([param a], link [param k]), the
## _sector_of() measure without its along terms, when p lies between the sector's two planes (0 <= t <= 1);
## -1.0 when p is outside the span or the sector is degenerate at p.
func _in_span_outside(st: BuildState, a: int, k: int, p: Vector3) -> float:
	var xa: Transform3D = st.xform[a]
	var xb: Transform3D = st.xform[st.links[a][k]]
	var da: float = (p - xa.origin).dot(-xa.basis.z.normalized())
	var db: float = (p - xb.origin).dot(-xb.basis.z.normalized())
	if da < 0.0 or db > 0.0 or is_zero_approx(da - db):
		return -1.0
	var tc: float = da / (da - db)
	var o: Vector3 = xa.origin.lerp(xb.origin, tc)
	var right: Vector3 = xa.basis.x.normalized().lerp(xb.basis.x.normalized(), tc).normalized()
	var up: Vector3 = xa.basis.y.normalized().lerp(xb.basis.y.normalized(), tc).normalized()
	var hh: Vector2 = st.half[a].lerp(st.half[st.links[a][k]], tc)
	return maxf(0.0, absf((p - o).dot(right)) - hh.x) + maxf(0.0, absf((p - o).dot(up)) - hh.y)


# --- bake helpers: geometry, casts, sampling --------------------------------------------------------------

## What a collision-backed line lacks: the query, valid settings, the SurfaceSet, the vehicle radius (each
## asked for by its flag).
func _missing(st: BuildState, need_query: bool, need_settings: bool, need_surfaces: bool, need_radius: bool) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if need_query and st.query == null:
		out.append("no CollisionQuery")
	if need_settings and not st.settings_ok:
		out.append("no valid CourseBuildSettings")
	if st.context == null and (need_surfaces or need_radius):
		out.append("no CourseBuildContext")
		return out
	if need_surfaces and not st.surfaces_ok:
		out.append("no usable SurfaceSet (input_context)")
	if need_radius and is_nan(st.r_max):
		out.append("no usable vehicle radius (input_context)")
	return out


func _ensure_scratch(st: BuildState) -> void:
	if st.cursor == null:
		st.cursor = QueryCursor.new()
		st.ground_hit = GroundHit.new()
		st.wall_hit = WallHit.new()


## Builds st.geos: every route's polyline (main restarted at gate 0's projection), fork and merge of open branch
## and cut routes (nearest point on any other usable route, ties to the lowest route index, then segment), and
## s_main (main: along; fork-merge routes: interpolated, resolved parent first; the rest: the projection onto
## main, unwrapped and made non-decreasing). A fork-merge route whose parents never resolve falls back to the
## projection and keeps s_ok false (routes FAILs).
func _build_geometry(st: BuildState) -> void:
	var routes: Array[CourseAuthoring.Route] = st.authoring.routes
	st.geos.resize(routes.size())
	for i in routes.size():
		var r: CourseAuthoring.Route = routes[i]
		if r == null:
			continue
		var geo: RouteGeo = RouteGeo.new()
		geo.index = i
		geo.src = r
		geo.is_main = i == st.main_index
		geo.closed = r.closed or geo.is_main
		geo.points = _restart_at(r.points, st.gates[0].pose.origin) if geo.is_main else r.points.duplicate()
		_measure(geo)
		st.geos[i] = geo
	var main_geo: RouteGeo = st.geos[st.main_index]
	if not main_geo.usable:
		return
	st.geo_ok = true
	main_geo.s_ok = true
	_resolve_s(st)


## s_main of every route but main: fork-merge routes interpolated (their parents resolved first), the rest
## projected onto main; a fork-merge route whose parents never resolve falls back to the projection with s_ok
## false.
func _resolve_s(st: BuildState) -> void:
	var pending: Array[RouteGeo] = []
	for geo in st.geos:
		if geo == null or not geo.usable or geo.is_main:
			continue
		if _has_fork(geo):
			var f: Spot = _nearest_other(st, geo.index, geo.points[0])
			var m: Spot = _nearest_other(st, geo.index, geo.points[geo.points.size() - 1])
			geo.fork_route = f.route
			geo.fork_along = f.along
			geo.fork_dist = sqrt(f.d2)
			geo.merge_route = m.route
			geo.merge_along = m.along
			geo.merge_dist = sqrt(m.d2)
			if geo.fork_route >= 0 and geo.merge_route >= 0:
				geo.by_fork = true
				pending.append(geo)
				continue
		_project_s(st, geo)
		geo.s_ok = true
	for _pass in pending.size():
		for geo in pending:
			if geo.s_ok:
				continue
			var fork_parent: RouteGeo = st.geos[geo.fork_route]
			var merge_parent: RouteGeo = st.geos[geo.merge_route]
			if not (fork_parent.s_ok and merge_parent.s_ok):
				continue
			geo.s_fork = fork_parent.s_at(geo.fork_along)
			geo.s_merge = merge_parent.s_at(geo.merge_along)
			while geo.s_merge < geo.s_fork:
				geo.s_merge += st.lap_length
			geo.s_ok = true
	for geo in pending:
		if not geo.s_ok:
			geo.by_fork = false
			_project_s(st, geo)


## An open branch or cut route: it has a fork and a merge (ADR-0004 section 2).
static func _has_fork(geo: RouteGeo) -> bool:
	return not geo.closed and (geo.src.kind == CourseRoute.KIND_BRANCH or geo.src.kind == CourseRoute.KIND_CUT)


## The closed polyline [param points] restarted at the point nearest to [param p] (ties to the lowest
## segment), dropping points that coincide with it.
static func _restart_at(points: PackedVector3Array, p: Vector3) -> PackedVector3Array:
	var n: int = points.size()
	if n < 2 or not p.is_finite():
		return points.duplicate()
	var best_d2: float = INF
	var best_j: int = 0
	var best_q: Vector3 = points[0]
	for j in n:
		var a: Vector3 = points[j]
		var ab: Vector3 = points[(j + 1) % n] - a
		var len2: float = ab.length_squared()
		var t: float = 0.0
		if len2 > 0.0:
			t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		var q: Vector3 = a + ab * t
		var d2: float = p.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best_j = j
			best_q = q
	if not best_q.is_finite():
		return points.duplicate()
	var out: PackedVector3Array = PackedVector3Array([best_q])
	for k in n:
		var v: Vector3 = points[(best_j + 1 + k) % n]
		if v.distance_to(out[out.size() - 1]) > S_EPSILON and v.distance_to(best_q) > S_EPSILON:
			out.append(v)
	return out


## Fills cum and length and decides usable.
static func _measure(geo: RouteGeo) -> void:
	var finite: bool = geo.points.size() >= 2
	for v in geo.points:
		if not v.is_finite():
			finite = false
	if not finite:
		return
	var acc: float = 0.0
	for j in geo.segment_count():
		geo.cum.append(acc)
		acc += geo.points[j].distance_to(geo.seg_end(j))
	geo.cum.append(acc)
	geo.length = acc
	geo.usable = is_finite(acc) and acc > 0.0


## The nearest point to [param p] on any usable route but [param self_index] (a Spot; ties to the lowest route
## index). Its route is NO_ROUTE and d2 INF when there is none.
func _nearest_other(st: BuildState, self_index: int, p: Vector3) -> Spot:
	var best: Spot = Spot.new()
	for geo in st.geos:
		if geo == null or not geo.usable or geo.index == self_index:
			continue
		var at: Spot = geo.locate(p)
		if at.d2 < best.d2:
			best = at
	return best


## Per segment end point: the projection onto main as s, unwrapped (each step within half a lap) and made
## non-decreasing by a running maximum.
func _project_s(st: BuildState, geo: RouteGeo) -> void:
	var main_geo: RouteGeo = st.geos[st.main_index]
	var lap: float = st.lap_length
	geo.proj_s.clear()
	var offset: float = 0.0
	var prev: float = 0.0
	for k in geo.cum.size():
		var raw: float = wrap_s(main_geo.locate(geo.points[k % geo.points.size()]).along, 0.0, lap)
		var v: float = raw + offset
		if k > 0:
			while v < prev - lap * HALF_LAP_FRACTION:
				offset += lap
				v += lap
			while v > prev + lap * HALF_LAP_FRACTION:
				offset -= lap
				v -= lap
			v = maxf(v, prev)
		geo.proj_s.append(v)
		prev = v


## The route a point lies on (the nearest usable main or branch route, ties to the lowest index) and its along
## there, as a Spot (main at along 0 when no route is usable).
func _place(st: BuildState, p: Vector3) -> Spot:
	var best: Spot = Spot.new()
	best.route = st.main_index
	for geo in st.geos:
		if geo == null or not geo.usable or not (geo.is_main or geo.src.kind == CourseRoute.KIND_BRANCH):
			continue
		var at: Spot = geo.locate(p)
		if at.d2 < best.d2:
			best = at
	return best


## s in [0, lap_length) at [param along] on route [param route].
func _s_of(st: BuildState, route: int, along: float) -> float:
	return wrap_s(st.geos[route].s_at(along), 0.0, st.lap_length)


## The surface type of [param id], or null when the SurfaceSet has none.
func _surface(st: BuildState, id: int) -> SurfaceType:
	return st.surface_of.get(id, null) as SurfaceType


## Casts down along -[param up] from [param at] + up x ground_cast_up_m for ground_cast_up_m +
## ground_cast_down_m, stepping past solid-mover hits (the bake reads static ground). Writes st.ground_hit.
func _ground(st: BuildState, at: Vector3, up: Vector3) -> bool:
	var cast_up: float = st.settings.ground_cast_up_m
	var from: Vector3 = at + up * cast_up
	var remaining: float = cast_up + st.settings.ground_cast_down_m
	for _k in MAX_MOVER_SKIPS:
		if not st.query.cast_ground(st.cursor, from, -up, remaining, BAKE_T, st.ground_hit):
			return false
		if st.ground_hit.collider_id == 0:
			return true
		var used: float = (from - st.ground_hit.point).dot(up) + SKIP_EPSILON
		from = st.ground_hit.point - up * SKIP_EPSILON
		remaining -= used
		if remaining <= 0.0:
			return false
	return false


## Lateral distance (m) along [param dir] from [param p] to the first static wall within the scan range, by a
## sweep of the largest kart sphere resting on the road at [param base] (the centre ground hit when there is one,
## else p); after a solid-mover hit the sweep restarts r + SKIP_EPSILON past the hit; INF when clear.
func _wall_distance(st: BuildState, base: Vector3, p: Vector3, up: Vector3, dir: Vector3) -> float:
	var r: float = st.r_max
	var scan: float = st.settings.lateral_scan_range_m
	var centre: Vector3 = base + up * r
	var start: float = 0.0
	for _k in MAX_MOVER_SKIPS:
		var from: Vector3 = centre + dir * start
		var to: Vector3 = centre + dir * scan
		if not st.query.sweep_walls(st.cursor, from, to, r, BAKE_T, st.wall_hit):
			return INF
		if st.wall_hit.collider_id == 0:
			return maxf(0.0, (st.wall_hit.point - p).dot(dir))
		start += (scan - start) * st.wall_hit.fraction + r + SKIP_EPSILON
		if start >= scan:
			return INF
	return INF


## Why the kart footprint at [param pose] (origin and the four points the largest kart radius away along its
## right and forward axes) is not on road ground, or (when [param no_pad_ramp]) is on a boost pad or trick
## ramp; "" when it is fine.
func _footprint_problem(st: BuildState, pose: Transform3D, no_pad_ramp: bool) -> String:
	var up: Vector3 = pose.basis.y.normalized()
	var right: Vector3 = pose.basis.x.normalized() * st.r_max
	var fwd: Vector3 = -pose.basis.z.normalized() * st.r_max
	for q in [pose.origin, pose.origin + right, pose.origin - right, pose.origin + fwd, pose.origin - fwd]:
		if not _ground(st, q, up):
			return "has no ground under its footprint at %s" % q
		var t: SurfaceType = _surface(st, st.ground_hit.surface_id)
		if t == null or not t.neutral:
			return "stands on surface id %d (%s), not road ground" % [st.ground_hit.surface_id, t.kind if t != null else &"unknown"]
		if no_pad_ramp and (t.kind == KIND_BOOST_PAD or t.kind == KIND_TRICK_RAMP):
			return "stands on a %s (surface id %d)" % [t.kind, t.id]
	return ""


## A HAZARD_STATIC or HAZARD_SPEED_GATED area.
static func _is_hazard(a: CourseAuthoring.Area) -> bool:
	return a.kind == AREA_KIND_NAMES[CourseData.AREA_HAZARD_STATIC] or a.kind == AREA_KIND_NAMES[CourseData.AREA_HAZARD_SPEED_GATED]


## Caches each hazard area's inverse pose, basis column lengths and world AABB (areas passed; story 030 review F3).
func _cache_hazards(st: BuildState) -> void:
	for k in st.authoring.areas.size():
		var a: CourseAuthoring.Area = st.authoring.areas[k]
		if not _is_hazard(a):
			continue
		var lo: Vector3 = -a.half_extents
		var hi: Vector3 = a.half_extents
		if a.shape == CourseAuthoring.AREA_SHAPE_CYLINDER:
			lo = Vector3(-a.radius, 0.0, -a.radius)
			hi = Vector3(a.radius, 2.0 * a.half_height, a.radius)
		var box: AABB = AABB(a.pose * lo, Vector3.ZERO)
		for c in 8:
			box = box.expand(a.pose * Vector3(hi.x if c & 1 else lo.x, hi.y if c & 2 else lo.y, hi.z if c & 4 else lo.z))
		st.hazard_area.append(k)
		st.hazard_inv.append(a.pose.affine_inverse())
		st.hazard_scale.append(Vector3(a.pose.basis.x.length(), a.pose.basis.y.length(), a.pose.basis.z.length()))
		st.hazard_aabb.append(box)


## Hazard entry [param h] (of st.hazard_area) holds [param p] with its shape grown by [param inflate] m: box half
## extents + inflate per axis; cylinder radius + inflate, height from -inflate to 2 x half_height + inflate. The
## route scan passes 0; respawn_clear passes the largest kart radius (owner decision 2026-12-04, as for movers).
## The growth is converted to the area's local units per axis (its basis may be scaled).
func _hazard_holds(st: BuildState, h: int, p: Vector3, inflate: float) -> bool:
	if not st.hazard_aabb[h].grow(inflate + S_EPSILON).has_point(p):
		return false
	var a: CourseAuthoring.Area = st.authoring.areas[st.hazard_area[h]]
	var local: Vector3 = st.hazard_inv[h] * p
	var g: Vector3 = Vector3(inflate, inflate, inflate) / st.hazard_scale[h]
	if a.shape == CourseAuthoring.AREA_SHAPE_BOX:
		var e: Vector3 = a.half_extents + g
		return absf(local.x) <= e.x and absf(local.y) <= e.y and absf(local.z) <= e.z
	return Vector2(local.x, local.z).length() <= a.radius + g.x and local.y >= -g.y and local.y <= 2.0 * a.half_height + g.y


## Samples [param geo] every sample_spacing_m (the last sample at its length) into a CourseRoute: position,
## tangent (the segment direction flattened against up), up (the ground normal under the sample, world up on a
## miss), s_main, and per side a lateral scan (ground casts every sample_spacing_m out to lateral_scan_range_m,
## stopped by the first wall or drop): half width = the last scan point of unbroken road ground from the line
## (so widths are floor-quantised to sample_spacing_m), clear = the first wall or drop (or the scan range), edge
## flags WALL (a wall within the scan), OFFROAD (non-road ground before it) and DROP (no ground). Spans: PAD / RAMP
## from the surface kinds of road scan points, HAZARD from hazard areas holding a scan point, OPEN_EDGE from DROP
## edges, WALL_OPENING from runs without a wall but with off-road, bounded by walled samples; spans never cross a
## closed route's seam. Records the route's first gap in st.route_gap. Lanes and CPU hints are not baked here.
func _sample_route(st: BuildState, geo: RouteGeo) -> CourseRoute:
	var sc: SampleScratch = _new_scratch(st, geo)
	_sample_points(st, geo, sc)
	_write_spans(sc.out, _collect_spans(st, geo, sc))
	_span_next_table(sc.out, sc.alongs)
	st.route_gap[geo.index] = sc.first_gap
	return sc.out


## A SampleScratch for [param geo]: the route header, the sample alongs and empty per-sample tables.
func _new_scratch(st: BuildState, geo: RouteGeo) -> SampleScratch:
	var src: CourseAuthoring.Route = geo.src
	var sp: float = st.settings.sample_spacing_m
	var sc: SampleScratch = SampleScratch.new()
	sc.out = CourseRoute.new()
	sc.out.id = src.id
	sc.out.kind = src.kind
	sc.out.branch_type = src.branch_type
	sc.out.closed = geo.closed
	sc.out.length = geo.length
	sc.out.spacing = sp
	if geo.by_fork:
		sc.out.fork_route = geo.fork_route
		sc.out.fork_along = geo.fork_along
		sc.out.merge_route = geo.merge_route
		sc.out.merge_along = geo.merge_along
	sc.out.min_speed = src.min_speed
	sc.out.min_boost = src.min_boost
	var i: int = 0
	while i * sp < geo.length - S_EPSILON:
		sc.alongs.append(i * sp)
		i += 1
	sc.alongs.append(geo.length)
	sc.hazard_runs.resize(st.authoring.areas.size())
	for k in sc.hazard_runs.size():
		sc.hazard_runs[k].resize(sc.alongs.size())
		sc.hazard_runs[k].fill(-1)
	sc.side_flags = [PackedInt32Array(), PackedInt32Array()]
	return sc


## Every sample's position, frame, s_main, lateral scans and run marks.
func _sample_points(st: BuildState, geo: RouteGeo, sc: SampleScratch) -> void:
	for s in sc.alongs.size():
		_sample_one(st, geo, sc, s)


## Sample [param s]: the centre ground cast (re-cast along the ground normal), the frame, then both side scans.
func _sample_one(st: BuildState, geo: RouteGeo, sc: SampleScratch, s: int) -> void:
	var a: float = sc.alongs[s]
	var p: Vector3 = geo.point_at(a)
	var up: Vector3 = Vector3.UP
	var centre_hit: bool = _ground(st, p, up)
	if centre_hit and st.ground_hit.normal.is_finite() and st.ground_hit.normal.length_squared() > 0.0:
		up = st.ground_hit.normal.normalized()
		centre_hit = _ground(st, p, up)
	var base: Vector3 = st.ground_hit.point if centre_hit else p
	var tangent: Vector3 = _flat(geo.dir_at(a), up)
	if tangent.length_squared() == 0.0:
		tangent = geo.dir_at(a)
	var right: Vector3 = tangent.cross(up).normalized()
	sc.out.pos.append(p)
	sc.out.tangent.append(tangent)
	sc.out.up.append(up)
	sc.out.s_main.append(geo.s_at(a))
	sc.pad_ref.append(-1)
	sc.ramp_ref.append(-1)
	sc.ramp_top.append(p)
	var centre_road: bool = false
	if centre_hit:
		centre_road = _mark_point(st, sc, s, 0.0, base, up, true)
	else:
		if is_inf(sc.first_gap):
			sc.first_gap = a
		_mark_hazards(st, sc, s, 0.0, p)
	_scan_sides(st, sc, s, p, base, up, right, centre_road)


## Both side scans of sample [param s] into the half / clear tables, side_flags and edge_flags.
func _scan_sides(st: BuildState, sc: SampleScratch, s: int, p: Vector3, base: Vector3, up: Vector3, right: Vector3,
		centre_road: bool) -> void:
	var flags: int = 0
	for side_i in 2:
		var side: float = -1.0 if side_i == 0 else 1.0
		var scan: PackedFloat64Array = _scan_side(st, sc, s, p, base, up, right * side, side, centre_road)
		if side_i == 0:
			sc.out.half_left.append(scan[0])
			sc.out.clear_left.append(scan[1])
			flags |= int(scan[2])
		else:
			sc.out.half_right.append(scan[0])
			sc.out.clear_right.append(scan[1])
			flags |= int(scan[2]) << CourseRoute.EDGE_RIGHT_SHIFT
		sc.side_flags[side_i].append(int(scan[2]))
	sc.out.edge_flags.append(flags)


## Scans one side of sample [param s] along [param dir] from [param p] (walls swept from [param base]); returns
## [half, clear, edge flags of that side].
func _scan_side(st: BuildState, sc: SampleScratch, s: int, p: Vector3, base: Vector3, up: Vector3, dir: Vector3,
		side: float, centre_road: bool) -> PackedFloat64Array:
	var sp: float = st.settings.sample_spacing_m
	var scan: float = st.settings.lateral_scan_range_m
	var wall_d: float = _wall_distance(st, base, p, up, dir)
	var half: float = 0.0
	var clear: float = scan
	var flags: int = 0
	var road_run: bool = centre_road
	var steps: int = floori(scan / sp + S_EPSILON)
	for j in range(1, steps + 1):
		var d: float = j * sp
		if d >= wall_d:
			break
		var q: Vector3 = p + dir * d
		if not _ground(st, q, up):
			flags |= CourseRoute.EDGE_DROP
			clear = d
			_mark_hazards(st, sc, s, d * side, q)
			break
		var road: bool = _mark_point(st, sc, s, d * side, st.ground_hit.point, up, road_run)
		if road and road_run:
			half = d
		elif not road:
			road_run = false
			flags |= CourseRoute.EDGE_OFFROAD
	if wall_d < INF:
		flags |= CourseRoute.EDGE_WALL
		clear = minf(clear, wall_d)
	return PackedFloat64Array([half, clear, flags])


## Records the ground point [param hit] at signed lateral [param lat] of sample [param s]: hazard areas holding
## it, and (when [param in_road] and it is a boost pad or trick ramp) the pad / ramp run. True when road ground.
func _mark_point(st: BuildState, sc: SampleScratch, s: int, lat: float, hit: Vector3, up: Vector3, in_road: bool) -> bool:
	_mark_hazards(st, sc, s, lat, hit)
	var t: SurfaceType = _surface(st, st.ground_hit.surface_id)
	var road: bool = t != null and t.neutral
	if road and in_road:
		if t.kind == KIND_BOOST_PAD and sc.pad_ref[s] < 0:
			sc.pad_ref[s] = t.id
		if t.kind == KIND_TRICK_RAMP:
			if sc.ramp_ref[s] < 0:
				sc.ramp_ref[s] = t.id
				sc.ramp_top[s] = hit
			elif hit.dot(up) > sc.ramp_top[s].dot(up):
				sc.ramp_top[s] = hit
		if t.kind == KIND_BOOST_PAD or t.kind == KIND_TRICK_RAMP:
			_widen(sc, StringName("pad" if t.kind == KIND_BOOST_PAD else "ramp"), s, lat)
	return road


## Marks every hazard area holding [param q] at lateral [param lat] of sample [param s] (no inflation).
func _mark_hazards(st: BuildState, sc: SampleScratch, s: int, lat: float, q: Vector3) -> void:
	for h in st.hazard_area.size():
		if _hazard_holds(st, h, q, 0.0):
			var k: int = st.hazard_area[h]
			sc.hazard_runs[k][s] = k
			_widen(sc, StringName("hazard%d" % k), s, lat)


## Widens the lateral range of run kind [param key] at sample [param s] to hold [param lat].
static func _widen(sc: SampleScratch, key: StringName, s: int, lat: float) -> void:
	var id: String = "%s:%d" % [key, s]
	sc.lat_lo[id] = minf(sc.lat_lo.get(id, lat), lat)
	sc.lat_hi[id] = maxf(sc.lat_hi.get(id, lat), lat)


## Every span row of the route, sorted by from, kind, side, ref (_SPAN_SORT_COLS).
func _collect_spans(st: BuildState, geo: RouteGeo, sc: SampleScratch) -> Array:
	var rows: Array = []
	_runs_to_spans(rows, sc, sc.pad_ref, CourseRoute.SPAN_PAD, &"pad", 0.0)
	_runs_to_spans(rows, sc, sc.ramp_ref, CourseRoute.SPAN_RAMP, &"ramp", 0.0)
	for k in st.hazard_area:
		var area: CourseAuthoring.Area = st.authoring.areas[k]
		var gated: bool = area.kind == AREA_KIND_NAMES[CourseData.AREA_HAZARD_SPEED_GATED]
		_runs_to_spans(rows, sc, sc.hazard_runs[k], CourseRoute.SPAN_HAZARD, StringName("hazard%d" % k),
				area.param if gated else 0.0)
	for side_i in 2:
		_side_edge_spans(rows, sc, side_i, geo.closed)
	rows.sort_custom(func(x: Array, y: Array) -> bool:
		for c in _SPAN_SORT_COLS:
			if x[c] != y[c]:
				return x[c] < y[c]
		return false)
	return rows


## OPEN_EDGE rows (DROP runs) and WALL_OPENING rows (wall-bounded off-road runs) of side [param side_i].
func _side_edge_spans(rows: Array, sc: SampleScratch, side_i: int, closed: bool) -> void:
	var side: int = CourseRoute.SIDE_LEFT if side_i == 0 else CourseRoute.SIDE_RIGHT
	var f: PackedInt32Array = sc.side_flags[side_i]
	var bounded: PackedByteArray = _wall_bounded(f, closed)
	var drop_key: PackedInt32Array = PackedInt32Array()
	var open_key: PackedInt32Array = PackedInt32Array()
	for s in f.size():
		drop_key.append(CourseRoute.NO_ROUTE if (f[s] & CourseRoute.EDGE_DROP) != 0 else _NO_RUN)
		open_key.append(CourseRoute.NO_ROUTE if bounded[s] == 1 else _NO_RUN)
	_edge_spans(rows, sc, drop_key, CourseRoute.SPAN_OPEN_EDGE, side)
	_edge_spans(rows, sc, open_key, CourseRoute.SPAN_WALL_OPENING, side)


## A span row in _COL_* order.
static func _span_row(from: float, to: float, lo: float, hi: float, value: float, kind: int, ref: int, side: int) -> Array:
	return [from, to, lo, hi, value, kind, ref, side]


## Writes the sorted [param rows] into [param out]'s span arrays.
static func _write_spans(out: CourseRoute, rows: Array) -> void:
	for row in rows:
		out.span_from.append(row[_COL_FROM])
		out.span_to.append(row[_COL_TO])
		out.span_lat_lo.append(row[_COL_LAT_LO])
		out.span_lat_hi.append(row[_COL_LAT_HI])
		out.span_value.append(row[_COL_VALUE])
		out.span_kind.append(row[_COL_KIND])
		out.span_ref.append(row[_COL_REF])
		out.span_side.append(row[_COL_SIDE])


## span_next per sample: the first span whose span_to >= the sample's along (span_count when none). One pass: that
## first index never decreases as along grows.
static func _span_next_table(out: CourseRoute, alongs: PackedFloat64Array) -> void:
	var k: int = 0
	var count: int = out.span_count()
	for s in alongs.size():
		while k < count and out.span_to[k] < alongs[s] - S_EPSILON:
			k += 1
		out.span_next.append(k)


## Per sample of one side's flags [param f]: 1 when it is off-road without a wall and the nearest samples past its
## run of such samples, on both sides, are walled (wrapping on a closed route). Two passes, O(n) (2n when closed;
## story 030 review F2).
static func _wall_bounded(f: PackedInt32Array, closed: bool) -> PackedByteArray:
	var before: PackedByteArray = _walled_behind(f, closed, 1)
	var after: PackedByteArray = _walled_behind(f, closed, -1)
	var out: PackedByteArray = PackedByteArray()
	out.resize(f.size())
	for s in f.size():
		var open: bool = (f[s] & CourseRoute.EDGE_WALL) == 0 and (f[s] & CourseRoute.EDGE_OFFROAD) != 0
		if open and before[s] == 1 and after[s] == 1:
			out[s] = 1
	return out


## Per sample, walking in direction [param step]: 1 when the samples passed since the last walled one were all
## off-road without a wall (a walled sample ends a run; a road sample breaks it). A closed route walks twice
## round so the wrap is seen.
static func _walled_behind(f: PackedInt32Array, closed: bool, step: int) -> PackedByteArray:
	var n: int = f.size()
	var out: PackedByteArray = PackedByteArray()
	out.resize(n)
	var walled: bool = false
	for i in (2 * n if closed else n):
		var k: int = i % n if step > 0 else n - 1 - (i % n)
		out[k] = 1 if walled else 0
		if (f[k] & CourseRoute.EDGE_WALL) != 0:
			walled = true
		elif (f[k] & CourseRoute.EDGE_OFFROAD) == 0:
			walled = false
	return out


## Appends one span row per run of equal non-negative [param key] values (pads and ramps: ref = surface id, ramp
## value = the rise of the ramp's top point from the run's first to its last sample, along the approach road's up
## (the sample before the run); hazards: ref = area index, value = [param fixed_value], the area's minimum crossing
## speed for a speed-gated hazard, else 0).
func _runs_to_spans(rows: Array, sc: SampleScratch, key: PackedInt32Array, kind: int, lat_key: StringName,
		fixed_value: float) -> void:
	var n: int = key.size()
	var s: int = 0
	while s < n:
		if key[s] < 0:
			s += 1
			continue
		var e: int = s
		while e + 1 < n and key[e + 1] == key[s]:
			e += 1
		var lo: float = INF
		var hi: float = -INF
		for k in range(s, e + 1):
			var id: String = "%s:%d" % [lat_key, k]
			lo = minf(lo, sc.lat_lo.get(id, INF))
			hi = maxf(hi, sc.lat_hi.get(id, -INF))
		var value: float = fixed_value
		if kind == CourseRoute.SPAN_RAMP:
			value = (sc.ramp_top[e] - sc.ramp_top[s]).dot(sc.out.up[maxi(s - 1, 0)])
		rows.append(_span_row(sc.alongs[s], sc.alongs[e], lo, hi, value, kind, key[s], CourseRoute.SIDE_NONE))
		s = e + 1


## Appends one span row per run of OPEN_EDGE / WALL_OPENING samples on [param side]: the lateral range runs from
## the road edge to the clear distance on that side; ref = NO_ROUTE.
func _edge_spans(rows: Array, sc: SampleScratch, key: PackedInt32Array, kind: int, side: int) -> void:
	var n: int = key.size()
	var s: int = 0
	while s < n:
		if key[s] == _NO_RUN:
			s += 1
			continue
		var e: int = s
		while e + 1 < n and key[e + 1] != _NO_RUN:
			e += 1
		var lo: float = INF
		var hi: float = -INF
		for k in range(s, e + 1):
			if side == CourseRoute.SIDE_LEFT:
				lo = minf(lo, -sc.out.clear_left[k])
				hi = maxf(hi, -sc.out.half_left[k])
			else:
				lo = minf(lo, sc.out.half_right[k])
				hi = maxf(hi, sc.out.clear_right[k])
		rows.append(_span_row(sc.alongs[s], sc.alongs[e], lo, hi, 0.0, kind, CourseRoute.NO_ROUTE, side))
		s = e + 1


## [param v] projected onto the plane normal to [param up], normalised (zero when v is along up).
static func _flat(v: Vector3, up: Vector3) -> Vector3:
	return (v - up * v.dot(up)).normalized()


## The route has a DROP edge on either side at some sample (where OPEN_EDGE spans come from).
static func _has_drop(r: CourseRoute) -> bool:
	for f in r.edge_flags:
		if (f & CourseRoute.EDGE_DROP) != 0 or ((f >> CourseRoute.EDGE_RIGHT_SHIFT) & CourseRoute.EDGE_DROP) != 0:
			return true
	return false


# --- assembly and helpers ------------------------------------------------------------------------------------

## The CourseData of a build whose every line passed: the gate tables in CSR form, key groups, the routes, the
## respawn poses with their sectors and fallback, and the grid poses with their sectors.
func _assemble(st: BuildState) -> CourseData:
	var n: int = st.gates.size()
	var course: CourseData = CourseData.new()
	course.lap_length = st.lap_length
	course.gate_xform = st.xform
	course.gate_half = st.half
	course.gate_group = st.group_ids
	course.gate_s = st.gate_s
	course.gate_respawn = st.gate_respawn
	course.gate_key = st.gate_key
	course.key_groups = st.key_groups
	var next_start: PackedInt32Array = PackedInt32Array([0])
	var next_flat: PackedInt32Array = PackedInt32Array()
	var prevs: Array[PackedInt32Array] = []
	prevs.resize(n)
	for a in n:
		next_flat.append_array(st.links[a])
		next_start.append(next_flat.size())
		for b in st.links[a]:
			prevs[b].append(a)
	var prev_start: PackedInt32Array = PackedInt32Array([0])
	var prev_flat: PackedInt32Array = PackedInt32Array()
	for b in n:
		prev_flat.append_array(prevs[b])
		prev_start.append(prev_flat.size())
	course.gate_next_start = next_start
	course.gate_next = next_flat
	course.gate_prev_start = prev_start
	course.gate_prev = prev_flat
	var respawn_pose: Array[Transform3D] = []
	var respawn_gate: PackedInt32Array = PackedInt32Array()
	var respawn_link: PackedInt32Array = PackedInt32Array()
	for r in st.respawns:
		respawn_pose.append(r.pose)
		var sec: Vector2i = _sector_of(st, r.pose.origin)
		respawn_gate.append(sec.x)
		respawn_link.append(sec.y)
	course.respawn_pose = respawn_pose
	course.respawn_sector_gate = respawn_gate
	course.respawn_sector_link = respawn_link
	course.respawn_fallback = st.respawn_fallback
	course.routes = st.routes
	course.grid_pose = st.grid
	var grid_gate: PackedInt32Array = PackedInt32Array()
	var grid_link: PackedInt32Array = PackedInt32Array()
	for pose in st.grid:
		var sec: Vector2i = _sector_of(st, pose.origin)
		grid_gate.append(sec.x)
		grid_link.append(sec.y)
	course.grid_sector_gate = grid_gate
	course.grid_sector_link = grid_link
	return course


## The sector (gate, link index) holding [param p] by a full search (ADR-0004 section 3): the smallest outside
## distance (lateral and vertical beyond the half extents interpolated at t, plus the distance behind the
## first plane or past the second), ties to the lowest gate, then the lowest link. (-1, -1) when every sector
## is degenerate at p.
func _sector_of(st: BuildState, p: Vector3) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_out: float = INF
	for a in st.gates.size():
		var xa: Transform3D = st.xform[a]
		var fa: Vector3 = -xa.basis.z.normalized()
		var da: float = (p - xa.origin).dot(fa)
		for k in st.links[a].size():
			var b: int = st.links[a][k]
			var xb: Transform3D = st.xform[b]
			var db: float = (p - xb.origin).dot(-xb.basis.z.normalized())
			if is_zero_approx(da - db):
				continue
			# The distance beyond [0, 1] in metres is measured per plane (behind a, past b): with gates that are not
			# parallel, a point past both planes gives da - db < 0 and a negative t, which is not "behind a".
			var denom: float = da - db
			var tc: float = clampf(da / denom, 0.0, 1.0) if denom > 0.0 else (1.0 if db > 0.0 else 0.0)
			var o: Vector3 = xa.origin.lerp(xb.origin, tc)
			var right: Vector3 = xa.basis.x.normalized().lerp(xb.basis.x.normalized(), tc).normalized()
			var up: Vector3 = xa.basis.y.normalized().lerp(xb.basis.y.normalized(), tc).normalized()
			var h: Vector2 = st.half[a].lerp(st.half[b], tc)
			var outside: float = maxf(0.0, absf((p - o).dot(right)) - h.x) + maxf(0.0, absf((p - o).dot(up)) - h.y)
			outside += maxf(0.0, -da) + maxf(0.0, db)
			if outside < best_out:
				best_out = outside
				best = Vector2i(a, k)
	return best


## Appends a NOT_ASSESSED line with [param why] for every id of CHECK_ORDER from [param first] on.
static func _not_assessed_from(lines: Array[CourseCheckLine], first: StringName, why: String) -> void:
	for id in CHECK_ORDER.slice(CHECK_ORDER.find(first)):
		lines.append(CourseCheckLine.make(id, _NA, why))


## Length (m) of the closed polyline [param points] (0 for fewer than 2 points).
static func _closed_length(points: PackedVector3Array) -> float:
	if points.size() < 2:
		return 0.0
	var total: float = 0.0
	for i in points.size():
		total += points[i].distance_to(points[(i + 1) % points.size()])
	return total


## The four corners of the quad [param xf] with half extents [param h] (x along right, y along up).
static func _corners(xf: Transform3D, h: Vector2) -> PackedVector3Array:
	var r: Vector3 = xf.basis.x.normalized() * h.x
	var u: Vector3 = xf.basis.y.normalized() * h.y
	var o: Vector3 = xf.origin
	return PackedVector3Array([o - r - u, o + r - u, o + r + u, o - r + u])


## The first MAX_LISTED of [param items] joined by "; ", then "and N more".
static func _listed(items: PackedStringArray) -> String:
	var shown: String = "; ".join(items.slice(0, MAX_LISTED))
	if items.size() > MAX_LISTED:
		shown += "; and %d more" % (items.size() - MAX_LISTED)
	return shown


static func _link_count(links: Array[PackedInt32Array]) -> int:
	var total: int = 0
	for l in links:
		total += l.size()
	return total


## [param gates] sorted by kk_index; equal indices keep their authored order; null entries go last.
static func _sorted_gates(gates: Array[CourseAuthoring.Gate]) -> Array[CourseAuthoring.Gate]:
	var order: Array = range(gates.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var ga: CourseAuthoring.Gate = gates[a]
		var gb: CourseAuthoring.Gate = gates[b]
		if ga == null or gb == null:
			return gb == null and (ga != null or a < b)
		return ga.index < gb.index or (ga.index == gb.index and a < b))
	var out: Array[CourseAuthoring.Gate] = []
	for i in order:
		out.append(gates[i])
	return out


## [param respawns] sorted by kk_index; equal indices keep their authored order; null entries go last.
static func _sorted_respawns(respawns: Array[CourseAuthoring.Respawn]) -> Array[CourseAuthoring.Respawn]:
	var order: Array = range(respawns.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var ra: CourseAuthoring.Respawn = respawns[a]
		var rb: CourseAuthoring.Respawn = respawns[b]
		if ra == null or rb == null:
			return rb == null and (ra != null or a < b)
		return ra.index < rb.index or (ra.index == rb.index and a < b))
	var out: Array[CourseAuthoring.Respawn] = []
	for i in order:
		out.append(respawns[i])
	return out
