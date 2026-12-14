extends RefCounted
## Fixtures for the course schema 3 route and box pack (core-rebuild story 054 Part A; ADR-0007 v2.3 section 1,
## docs/architecture/proposals/adr-0007-s3-native-bots.md Part A, adr-0007-s3-native-items.md section A). Built in code, no
## file I/O, no randomness: five routes, one of each kind (main, branch, cpu, item, cut), and three item boxes. Every
## left value differs from its right partner and every route's values differ from every other route's, so a field packed from
## the wrong source, or a CSR slice off by one route, changes what the native course runtime reads back. Every value satisfies the
## loader's route checks (forks and merges inside their route, span_next in range, JUNCTION refs to routes).
## [codeblock]
## const RP = preload("res://tests/unit/course/route_pack_fixtures.gd")
## RP.attach(course)  # course.routes = the five routes, course.box_* = the three boxes
## [/codeblock]

## Sample spacing (m) of every fixture route; route r's sample i lies at along = i x SPACING.
const SPACING: float = 2.0
## Route indices.
const MAIN: int = 0
const BRANCH: int = 1
const CPU: int = 2
const ITEM: int = 3
const CUT: int = 4
## Samples per route, by route index.
const SAMPLES: Array[int] = [5, 4, 3, 2, 3]
## Lanes on the main route; sample 0's offsets left to right, later samples add LANE_STEP x sample index.
const MAIN_LANES: int = 2
const LANE_BASE: Array[float] = [-1.75, 2.25]
const LANE_STEP: float = 0.125
## Fork and merge alongs (m): the branch leaves main at BRANCH_FORK and rejoins at BRANCH_MERGE; the cut leaves main at
## CUT_FORK and joins the branch at CUT_MERGE.
const BRANCH_FORK: float = 2.0
const BRANCH_MERGE: float = 6.0
const CUT_FORK: float = 1.0
const CUT_MERGE: float = 5.0
## Entry requirements.
const BRANCH_MIN_SPEED: float = 12.5
const BRANCH_MIN_BOOST: float = 0.5
const CUT_MIN_BOOST: float = 1.0
## Width bases (m) and the per-route and per-sample steps; left and right bases differ.
const HALF_LEFT: float = 3.0
const HALF_RIGHT: float = 4.5
const CLEAR_LEFT: float = 7.25
const CLEAR_RIGHT: float = 9.5
const ROUTE_STEP: float = 0.5
const SAMPLE_STEP: float = 0.25
## Item boxes: route and along (m) per box.
const BOX_ROUTE: Array[int] = [MAIN, BRANCH, CUT]
const BOX_ALONG: Array[float] = [1.0, 3.0, 0.5]
## Box pose rotation axis (not along a basis axis) and angles.
const BOX_AXIS: Vector3 = Vector3(0.3, 0.8, 0.5)
const BOX_ANGLE: float = 0.4
const BOX_ANGLE_STEP: float = 0.15
const BOX_ORIGIN: Vector3 = Vector3(1.5, 0.75, -4.0)
const BOX_ORIGIN_STEP: Vector3 = Vector3(2.25, 0.125, -3.5)


## Route [param index] of kind [param kind] with SAMPLES[index] samples and no spans; values shifted by the index.
static func sampled(kind: StringName, index: int) -> CourseRoute:
	var r: CourseRoute = CourseRoute.new()
	r.id = StringName("%s_%d" % [kind, index])
	r.kind = kind
	r.spacing = SPACING
	r.length = SPACING * float(SAMPLES[index] - 1)
	var shift: float = ROUTE_STEP * float(index)
	for i in SAMPLES[index]:
		r.pos.append(Vector3(1.5 + 10.0 * index + SPACING * i, 0.25 * index, -3.0 - 1.5 * i))
		r.tangent.append(Vector3(0.6, 0.0, -0.8).rotated(Vector3.UP, 0.1 * float(index + i)))
		r.up.append(Vector3(0.1 * float(index + 1), 0.99, 0.05 * float(i)).normalized())
		r.half_left.append(HALF_LEFT + shift + SAMPLE_STEP * i)
		r.half_right.append(HALF_RIGHT + shift + SAMPLE_STEP * i)
		r.clear_left.append(CLEAR_LEFT + shift + SAMPLE_STEP * i)
		r.clear_right.append(CLEAR_RIGHT + shift + SAMPLE_STEP * i)
		r.edge_flags.append((CourseRoute.EDGE_WALL << (i % 4)) | (CourseRoute.EDGE_DROP << CourseRoute.EDGE_RIGHT_SHIFT) | (index << 8))
		r.s_main.append(SPACING * float(i) + 0.75 * float(index))
		r.span_next.append(0)
	return r


## Appends one span to [param r].
static func add_span(r: CourseRoute, from: float, to: float, lo: float, hi: float, value: float, kind: int, ref: int, side: int) -> void:
	r.span_from.append(from)
	r.span_to.append(to)
	r.span_lat_lo.append(lo)
	r.span_lat_hi.append(hi)
	r.span_value.append(value)
	r.span_kind.append(kind)
	r.span_ref.append(ref)
	r.span_side.append(side)


## Sets [param r]'s span_next per sample: the first span whose span_to >= that sample's along (span count when none).
static func index_spans(r: CourseRoute) -> void:
	for i in r.sample_count():
		var along: float = SPACING * float(i)
		var k: int = 0
		while k < r.span_count() and r.span_to[k] < along:
			k += 1
		r.span_next[i] = k


## The five fixture routes, in index order (MAIN, BRANCH, CPU, ITEM, CUT).
static func routes() -> Array[CourseRoute]:
	var main: CourseRoute = sampled(CourseRoute.KIND_MAIN, MAIN)
	main.closed = true
	main.lane_count = MAIN_LANES
	for i in SAMPLES[MAIN]:
		for lane in MAIN_LANES:
			main.lane_offset.append(LANE_BASE[lane] + LANE_STEP * i)
	add_span(main, 0.0, 2.0, -3.0, 0.5, 0.0, CourseRoute.SPAN_SURFACE, 3, CourseRoute.SIDE_NONE)
	add_span(main, 2.0, 4.0, -4.5, -2.0, 0.0, CourseRoute.SPAN_JUNCTION, BRANCH, CourseRoute.SIDE_LEFT)
	add_span(main, 4.5, 6.0, 1.0, 2.5, 0.0, CourseRoute.SPAN_PAD, 0, CourseRoute.SIDE_NONE)
	index_spans(main)
	var branch: CourseRoute = sampled(CourseRoute.KIND_BRANCH, BRANCH)
	branch.branch_type = &"shortcut"
	branch.fork_route = MAIN
	branch.fork_along = BRANCH_FORK
	branch.merge_route = MAIN
	branch.merge_along = BRANCH_MERGE
	branch.min_speed = BRANCH_MIN_SPEED
	branch.min_boost = BRANCH_MIN_BOOST
	branch.hint_flags = PackedInt32Array([CourseRoute.HINT_LANE_HOLD_LEFT | CourseRoute.HINT_NO_DRIFT,
		CourseRoute.HINT_ITEM_HOLD, CourseRoute.HINT_LANE_HOLD_RIGHT, 0])
	branch.speed_cap = PackedFloat32Array([0.0, 18.5, 17.25, 0.0])
	add_span(branch, 0.0, 1.0, -2.0, 2.0, 0.0, CourseRoute.SPAN_JUNCTION, MAIN, CourseRoute.SIDE_RIGHT)
	add_span(branch, 2.5, 4.0, -1.0, 1.5, 20.0, CourseRoute.SPAN_HAZARD, 1, CourseRoute.SIDE_NONE)
	index_spans(branch)
	var cpu: CourseRoute = sampled(CourseRoute.KIND_CPU, CPU)
	cpu.hint_flags = PackedInt32Array([CourseRoute.HINT_NO_DRIFT, CourseRoute.HINT_LANE_HOLD_RIGHT, CourseRoute.HINT_ITEM_HOLD])
	cpu.speed_cap = PackedFloat32Array([21.0, 0.0, 19.75])
	var item: CourseRoute = sampled(CourseRoute.KIND_ITEM, ITEM)
	# Caps without hints, so the hint and cap CSR tables differ (a cap table built from the hint counts reads wrong).
	item.speed_cap = PackedFloat32Array([16.5, 15.25])
	var cut: CourseRoute = sampled(CourseRoute.KIND_CUT, CUT)
	cut.fork_route = MAIN
	cut.fork_along = CUT_FORK
	cut.merge_route = BRANCH
	cut.merge_along = CUT_MERGE
	cut.min_boost = CUT_MIN_BOOST
	add_span(cut, 1.0, 3.0, 0.5, 3.5, 0.0, CourseRoute.SPAN_OPEN_EDGE, -1, CourseRoute.SIDE_RIGHT)
	index_spans(cut)
	var out: Array[CourseRoute] = [main, branch, cpu, item, cut]
	return out


## Sets [param c]'s routes to routes() and its item boxes to the three fixture boxes (non-trivial poses).
static func attach(c: CourseData) -> void:
	c.routes = routes()
	var poses: Array[Transform3D] = []
	for b in BOX_ROUTE.size():
		poses.append(Transform3D(Basis(BOX_AXIS.normalized(), BOX_ANGLE + BOX_ANGLE_STEP * b), BOX_ORIGIN + BOX_ORIGIN_STEP * b))
	c.box_pose = poses
	c.box_route = PackedInt32Array(BOX_ROUTE)
	c.box_along = PackedFloat32Array(BOX_ALONG)
