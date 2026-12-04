extends RefCounted
## Fixtures for the core-rebuild story 028 Course Data schema tests. Everything is built in code: no file I/O,
## no randomness. Every left value differs from its right partner, every pose has a basis with no zero
## element, the edge flags use both nibbles and a bit above 7, and the lanes are asymmetric, so a skipped
## swap or sign flip in mirrored() changes the result.
## [codeblock]
## const Fixtures = preload("res://tests/unit/course/course_fixtures.gd")
## var course: CourseData = Fixtures.course()
## [/codeblock]

## ADR-0004 section 2 / GDD section 7: the frozen progress_rate_cap.
const ADR_PROGRESS_RATE_CAP: float = 1.95
## ADR-0004 section 2 / GDD section 7: the frozen progress_slack (m).
const ADR_PROGRESS_SLACK: float = 0.03
## ADR-0004 section 14: the sample_spacing_m default (m).
const ADR_SAMPLE_SPACING_M: float = 1.0

## design/gdd/course-data.md section 7 safe ranges [low, high] of the CourseTuning fields (all proposals).
const GDD_TUNING_SAFE_RANGES: Dictionary = {
	"progress_rate_cap": [1.5, 2.5], "progress_slack": [0.01, 0.1], "lost_distance": [2.0, 6.0],
	"wrong_way_distance": [5.0, 20.0], "wrong_way_clear": [2.0, 10.0], "offcourse_search_interval_ticks": [4, 15],
	"locate_window_m": [10.0, 40.0],
}
## design/gdd/course-data.md section 7 safe ranges [low, high] of the CourseBuildSettings fields the GDD lists.
const GDD_SETTINGS_SAFE_RANGES: Dictionary = {"sample_spacing_m": [0.5, 2.0], "fork_merge_tolerance_m": [0.5, 2.0]}

## Gates in the fixture course (a ring: gate g links to g + 1, the last to 0).
const GATE_COUNT: int = 4
## Samples per fixture route.
const SAMPLE_COUNT: int = 3
## Lanes on the main route.
const LANE_COUNT: int = 3
## Sample spacing (m) of the fixture routes.
const SPACING: float = 2.0
## Lap length (m) of the fixture course.
const LAP_LENGTH: float = 40.0
## Base and per-index step (m) of the fixture road widths; left and right bases differ.
const HALF_LEFT_BASE: float = 3.0
const HALF_RIGHT_BASE: float = 5.5
const CLEAR_LEFT_BASE: float = 7.25
const CLEAR_RIGHT_BASE: float = 11.5
const WIDTH_STEP: float = 0.5
## Lateral lane offsets (m) of sample 0, left to right; later samples add LANE_STEP x sample index.
const LANE_BASE: Array[float] = [-2.5, 0.25, 3.0]
const LANE_STEP: float = 0.125
## A bit above the two edge nibbles; mirrored() must keep it.
const EDGE_HIGH_BIT: int = 1 << 8
## Rotation (rad) of fixture pose 0 and the step per pose index, about AXIS.
const POSE_ANGLE: float = 0.4
const POSE_ANGLE_STEP: float = 0.15
## Fixture rotation axis: not along any basis axis, so every basis element is non-zero.
const AXIS: Vector3 = Vector3(0.3, 0.8, 0.5)
## Origin of fixture pose 0 (m) and the step per pose index.
const ORIGIN: Vector3 = Vector3(1.5, 0.75, -4.0)
const ORIGIN_STEP: Vector3 = Vector3(2.25, 0.125, -3.5)
## Branch-route header values.
const BRANCH_FORK_ALONG: float = 6.0
const BRANCH_MERGE_ALONG: float = 14.0
const BRANCH_MIN_SPEED: float = 24.0
const BRANCH_SPEED_CAP: float = 18.5
## Area values.
const AREA_HALF: Vector3 = Vector3(2.0, 1.5, 3.0)
const AREA_MIN_SPEED: float = 24.0
const AREA_HAZARD_REF: int = 5


## A pose with a non-trivial basis and origin, different for every [param i].
static func pose(i: int) -> Transform3D:
	return Transform3D(Basis(AXIS.normalized(), POSE_ANGLE + i * POSE_ANGLE_STEP), ORIGIN + ORIGIN_STEP * i)


## [param count] poses starting at index [param first].
static func poses(first: int, count: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for k in count:
		out.append(pose(first + k))
	return out


## A route of [param kind] with SAMPLE_COUNT samples; [param seed_index] shifts every value so two routes differ.
static func route(kind: StringName, seed_index: int) -> CourseRoute:
	var r: CourseRoute = CourseRoute.new()
	r.id = StringName("%s_%d" % [kind, seed_index])
	r.kind = kind
	r.spacing = SPACING
	r.length = SPACING * (SAMPLE_COUNT - 1)
	for i in SAMPLE_COUNT:
		var k: int = i + seed_index
		r.pos.append(ORIGIN + ORIGIN_STEP * k)
		r.tangent.append(Vector3(0.6, 0.0, -0.8).rotated(Vector3.UP, POSE_ANGLE_STEP * k))
		r.up.append(Vector3(0.1, 0.99, 0.05).normalized())
		r.half_left.append(HALF_LEFT_BASE + WIDTH_STEP * k)
		r.half_right.append(HALF_RIGHT_BASE + WIDTH_STEP * k)
		r.clear_left.append(CLEAR_LEFT_BASE + WIDTH_STEP * k)
		r.clear_right.append(CLEAR_RIGHT_BASE + WIDTH_STEP * k)
		r.s_main.append(SPACING * i)
		r.span_next.append(0 if i == 0 else 1)
	r.edge_flags = PackedInt32Array([
		CourseRoute.EDGE_WALL | (CourseRoute.EDGE_DROP << CourseRoute.EDGE_RIGHT_SHIFT),
		CourseRoute.EDGE_OFFROAD | (CourseRoute.EDGE_ROUTE << CourseRoute.EDGE_RIGHT_SHIFT) | EDGE_HIGH_BIT,
		CourseRoute.EDGE_WALL | CourseRoute.EDGE_DROP,
	])
	# Two spans: an off-centre surface patch with no side, and an open edge on the right.
	r.span_from = PackedFloat32Array([0.0, SPACING * 0.5])
	r.span_to = PackedFloat32Array([SPACING, r.length])
	r.span_lat_lo = PackedFloat32Array([-HALF_LEFT_BASE, HALF_RIGHT_BASE * 0.5])
	r.span_lat_hi = PackedFloat32Array([WIDTH_STEP, HALF_RIGHT_BASE])
	r.span_value = PackedFloat32Array([0.0, AREA_MIN_SPEED])
	r.span_kind = PackedInt32Array([CourseRoute.SPAN_SURFACE, CourseRoute.SPAN_OPEN_EDGE])
	r.span_ref = PackedInt32Array([AREA_HAZARD_REF, -1])
	r.span_side = PackedInt32Array([CourseRoute.SIDE_NONE, CourseRoute.SIDE_RIGHT])
	return r


## The fixture course: GATE_COUNT gates in a ring (gate 0 in group 0, gate 2 a key gate), a closed main
## route with LANE_COUNT lanes, an open branch with CPU hints, 2 item boxes, 2 respawns, 12 grid poses,
## 2 areas and 1 cannon target pose.
static func course() -> CourseData:
	var c: CourseData = CourseData.new()
	c.lap_length = LAP_LENGTH
	c.gate_xform = poses(0, GATE_COUNT)
	for g in GATE_COUNT:
		c.gate_half.append(Vector2(HALF_RIGHT_BASE + g, HALF_LEFT_BASE + g))
		c.gate_group.append(g)
		c.gate_s.append(LAP_LENGTH * g / GATE_COUNT)
		c.gate_next_start.append(g)
		c.gate_next.append((g + 1) % GATE_COUNT)
		c.gate_prev_start.append(g)
		c.gate_prev.append((g + GATE_COUNT - 1) % GATE_COUNT)
		c.gate_respawn.append(g % 2)
		c.gate_key.append(1 if g == 2 else 0)
	c.gate_next_start.append(GATE_COUNT)
	c.gate_prev_start.append(GATE_COUNT)
	c.key_groups = PackedInt32Array([2])
	var main: CourseRoute = route(CourseRoute.KIND_MAIN, 0)
	main.closed = true
	main.lane_count = LANE_COUNT
	for i in SAMPLE_COUNT:
		for lane in LANE_COUNT:
			main.lane_offset.append(LANE_BASE[lane] + LANE_STEP * i)
	var branch: CourseRoute = route(CourseRoute.KIND_BRANCH, 1)
	branch.branch_type = &"shortcut"
	branch.fork_route = 0
	branch.fork_along = BRANCH_FORK_ALONG
	branch.merge_route = 0
	branch.merge_along = BRANCH_MERGE_ALONG
	branch.min_speed = BRANCH_MIN_SPEED
	branch.hint_flags = PackedInt32Array([
		CourseRoute.HINT_LANE_HOLD_LEFT | CourseRoute.HINT_NO_DRIFT,
		CourseRoute.HINT_LANE_HOLD_RIGHT | CourseRoute.HINT_ITEM_HOLD,
		CourseRoute.HINT_LANE_HOLD_LEFT | CourseRoute.HINT_LANE_HOLD_RIGHT,
	])
	branch.speed_cap = PackedFloat32Array([0.0, BRANCH_SPEED_CAP, 0.0])
	var rs: Array[CourseRoute] = [main, branch]
	c.routes = rs
	c.box_pose = poses(10, 2)
	c.box_route = PackedInt32Array([0, 1])
	c.box_along = PackedFloat32Array([SPACING, SPACING * 0.5])
	c.respawn_pose = poses(20, 2)
	c.respawn_sector_gate = PackedInt32Array([0, 2])
	c.respawn_sector_link = PackedInt32Array([0, 0])
	c.respawn_fallback = PackedInt32Array([0, 1])
	c.grid_pose = poses(30, CourseData.GRID_SLOTS)
	for slot in CourseData.GRID_SLOTS:
		c.grid_sector_gate.append(GATE_COUNT - 1)
		c.grid_sector_link.append(0)
	c.area_xform = poses(50, 2)
	c.area_half = PackedVector3Array([AREA_HALF, AREA_HALF * 2.0])
	c.area_kind = PackedInt32Array([CourseData.AREA_HAZARD_SPEED_GATED, CourseData.AREA_CANNON_TRIGGER])
	c.area_param = PackedFloat32Array([AREA_MIN_SPEED, 0.0])
	c.area_ref = PackedInt32Array([AREA_HAZARD_REF, 0])
	c.cannon_target_pose = poses(60, 1)
	return c


## Every stored field of [param obj] (PROPERTY_USAGE_STORAGE, without script and resource_* fields) as
## var_to_str text, recursing into arrays of objects. Two dumps are equal when the stored data is.
static func dump(obj: Object) -> Dictionary:
	var d: Dictionary = {}
	for p in obj.get_property_list():
		var name: String = p["name"]
		if (int(p["usage"]) & PROPERTY_USAGE_STORAGE) == 0 or name == "script" or name.begins_with("resource_"):
			continue
		var v: Variant = obj.get(name)
		if v is Array:
			var items: Array = []
			for e in v:
				items.append(dump(e) if e is Object else var_to_str(e))
			d[name] = items
		else:
			d[name] = var_to_str(v)
	return d


## The names of the stored fields of [param obj] (the keys of dump()), sorted.
static func stored_fields(obj: Object) -> Array:
	var keys: Array = dump(obj).keys()
	keys.sort()
	return keys


## M.B.M with M = diag(-1, 1, 1) as a real matrix product, and origin x -> -x: the reference the
## sign-flip form in CourseData.mirror_pose() is checked against.
static func reference_mirror(t: Transform3D) -> Transform3D:
	var m: Basis = Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 1.0))
	return Transform3D(m * t.basis * m, Vector3(-t.origin.x, t.origin.y, t.origin.z))
