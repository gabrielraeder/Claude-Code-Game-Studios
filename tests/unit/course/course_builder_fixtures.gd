extends RefCounted
## Fixture CourseAuthoring courses for the core-rebuild story 029 and 030 CourseBuilder tests, built in code (no
## file I/O, no randomness). Every gate stands on a circle around the y axis at ROAD_Y, facing the tangent of
## increasing angle, so every gate plane contains the y axis and the sector rule holds for any two gates less
## than 180 degrees apart. The main polyline is a MAIN_POINTS-gon of radius R_MAIN; gates and respawns sit
## exactly on its vertices (same expression), so their along values are exact and ties (respawn s == gate s) are
## real ties.
##
## Story 030 (owner decision 2026-12-04): every course is complete and legal: the main route is closed, 12 grid
## poses stand behind gate 0, the shortcut has its branch route, R_MAIN is 80 m so the first corner (gate 1,
## 45 degrees, 4 chords = 62.7 m) is past the 60 m rule, and ground() is a road plane wide enough for every
## lateral scan. context() gives the CourseBuildContext the builder needs; the suites build the query from ground()
## themselves (a file naming a native class must call the native guard in before(), tools/core_greps.sh).
## [codeblock]
## const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
## var a: CourseAuthoring = BF.shortcut()
## [/codeblock]

## Radius (m) of the main circle and of the shortcut circle (R_MAIN: 4 chords of the 32-gon, the first corner,
## are 62.7 m, past first_corner_min_m 60).
const R_MAIN: float = 80.0
const R_SHORT: float = 30.0
## Height (m) of the road.
const ROAD_Y: float = 1.5
## Vertices of the main polyline.
const MAIN_POINTS: int = 32
## Main gates, one every MAIN_POINTS / MAIN_GATES vertices (every 45 degrees).
const MAIN_GATES: int = 8
## Gate width and height (m).
const GATE_WIDTH: float = 10.0
const GATE_HEIGHT: float = 4.0
## Main gate groups are their position; these positions are key gates (group 0 is the line).
const MAIN_KEYS: Array[int] = [0, 2, 4, 6]
## Key groups the shortcut fixture yields, in lap order.
const KEY_GROUPS: Array[int] = [2, 4, 6]
## Respawn kk_index values and their vertices, authored out of order (sorted by the builder).
const RESPAWN_INDICES: Array[int] = [30, 10, 40, 20]
const RESPAWN_VERTICES: Array[int] = [16, 0, 24, 8]
## Shortcut gates: kk_index, vertex (angle), group, key; they leave main gate 2 and rejoin at main gate 6.
const SHORT_INDICES: Array[int] = [8, 9, 10]
const SHORT_VERTICES: Array[int] = [12, 16, 20]
const SHORT_GROUPS: Array[int] = [3, 4, 5]
const SHORT_KEY_INDEX: int = 9
## The respawn kk_index every shortcut gate names (kk_respawn).
const SHORT_RESPAWN: int = 20
## Expected gate_respawn of shortcut(): main gates take the nearest respawn behind them, shortcut gates
## the named one (respawn position 1 = kk_index 20).
## Gate 0 wraps to the last respawn of the lap (kk 40, position 3; ADR-0004 v3.1 section 9).
const SHORTCUT_GATE_RESPAWN: Array[int] = [3, 0, 1, 1, 2, 2, 3, 3, 1, 1, 1]
## The ring() fixture's kk_index step (non-contiguous indices).
const RING_INDEX_STEP: int = 10
## permuted_ring(): gate kk_index PERMUTED_FROM is renamed PERMUTED_TO; PERMUTED_LAP is the lap order by kk_index.
const PERMUTED_FROM: int = 20
const PERMUTED_TO: int = 65
const PERMUTED_LAP: Array[int] = [0, 10, 65, 30, 40, 50, 60, 70]
## Expected permuted_ring() tables, by position after the kk_index sort (0, 10, 30, 40, 50, 60, 65, 70).
const PERMUTED_NEXT: Array[int] = [1, 6, 3, 4, 5, 7, 2, 0]
const PERMUTED_PREV: Array[int] = [7, 0, 6, 2, 3, 4, 1, 5]
const PERMUTED_GROUP: Array[int] = [0, 1, 3, 4, 5, 6, 2, 7]
const PERMUTED_KEY: Array[int] = [1, 0, 0, 1, 0, 1, 1, 0]
const PERMUTED_RESPAWN: Array[int] = [3, 0, 1, 2, 2, 3, 1, 3]
## Main-polyline vertex of each permuted_ring() position (gate_s = vertex x chord).
const PERMUTED_VERTEX: Array[int] = [0, 4, 12, 16, 20, 24, 8, 28]
## The shortcut's branch route: it leaves main at vertex SHORT_FORK_VERTEX, runs through the R_SHORT vertices of
## SHORT_VERTICES and rejoins main at SHORT_MERGE_VERTEX.
const SHORT_ROUTE_ID: StringName = &"shortcut"
const SHORT_FORK_VERTEX: int = 8
const SHORT_MERGE_VERTEX: int = 24
## big_ring(): radius (m) large enough that its first gate turning more than 15 degrees is past 60 m.
const R_BIG: float = 240.0
## Grid (GDD 3.4.4 frozen values): the front row this far (m) behind the line, rows this far apart, karts this far
## either side of the line (even slots outward, odd slots inward).
const GRID_FRONT: float = 6.0
const GRID_ROW: float = 8.0
const GRID_LATERAL: float = 2.5
## Half size (m) of the road plane of ground(), centred on the origin.
const GROUND_HALF: float = 300.0
## Fixture surface ids (the core set's ids, ADR-0002 v5.1): road, grass, boost pad, trick ramp.
const ROAD_ID: int = 0
const GRASS_ID: int = 1
const PAD_ID: int = 7
const RAMP_ID: int = 8
## Collision radius (m) of the fixture kart (VehicleStats.radius default).
const KART_RADIUS: float = 1.0
## Kart-to-kart capsule of the fixture vehicles (VehicleStats.bump_radius / bump_half_length), set explicitly so
## the grid spacing tests do not lean on VehicleStats defaults.
const BUMP_RADIUS: float = 0.85
const BUMP_HALF_LENGTH: float = 0.5
## A second group-0 gate (owner decision 2026-12-04: the wrap allowance covers every group-0 gate): its kk_index
## and its radial offset (m) outward from main's line (a parallel lane through the line).
const SECOND_LINE_INDEX: int = 50
const SECOND_LINE_OFFSET: float = 8.0


## The point at [param vertex] of a MAIN_POINTS-gon of [param radius] at ROAD_Y.
static func vertex_point(radius: float, vertex: int) -> Vector3:
	var a: float = vertex * TAU / MAIN_POINTS
	return Vector3(radius * cos(a), ROAD_Y, radius * sin(a))


## A pose at [param vertex] of the [param radius] circle, -Z along the tangent of increasing angle, Y up.
static func vertex_pose(radius: float, vertex: int) -> Transform3D:
	var a: float = vertex * TAU / MAIN_POINTS
	return Transform3D(Basis.looking_at(Vector3(-sin(a), 0.0, cos(a)), Vector3.UP), vertex_point(radius, vertex))


## The main polyline: MAIN_POINTS vertices of the R_MAIN circle, starting at the line (vertex 0).
static func main_points() -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for j in MAIN_POINTS:
		out.append(vertex_point(R_MAIN, j))
	return out


## The main polyline of [param radius]: MAIN_POINTS vertices, starting at the line (vertex 0).
static func circle_points(radius: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for j in MAIN_POINTS:
		out.append(vertex_point(radius, j))
	return out


## Main gates, the closed main route, respawns and the grid; main gate k has kk_index k x [param index_step],
## group k, and no kk_next.
static func _base(index_step: int) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	@warning_ignore("integer_division")
	var per_gate: int = MAIN_POINTS / MAIN_GATES
	for k in MAIN_GATES:
		a.add_gate(vertex_pose(R_MAIN, k * per_gate), k * index_step, k, GATE_WIDTH, GATE_HEIGHT,
				PackedInt32Array(), MAIN_KEYS.has(k))
	a.add_route(&"main", CourseRoute.KIND_MAIN, main_points()).closed = true
	for r in RESPAWN_INDICES.size():
		a.add_respawn(vertex_pose(R_MAIN, RESPAWN_VERTICES[r]), RESPAWN_INDICES[r])
	add_grid(a, R_MAIN)
	return a


## The pose of grid slot [param slot] on the [param radius] circle (GDD 3.4.4): GRID_FRONT + floor(slot / 2) x
## GRID_ROW behind the line along the arc, GRID_LATERAL outward (even slot) or inward (odd slot), facing the
## tangent.
static func grid_pose(radius: float, slot: int) -> Transform3D:
	@warning_ignore("integer_division")
	var back: float = GRID_FRONT + (slot / 2) * GRID_ROW
	var ang: float = -back / radius
	var r: float = radius + (GRID_LATERAL if slot % 2 == 0 else -GRID_LATERAL)
	return Transform3D(Basis.looking_at(Vector3(-sin(ang), 0.0, cos(ang)), Vector3.UP), Vector3(r * cos(ang), ROAD_Y, r * sin(ang)))


## Appends the 12 grid poses of [param radius] (slots 0 ... 11, authored in reverse slot order).
static func add_grid(a: CourseAuthoring, radius: float) -> void:
	for k in CourseData.GRID_SLOTS:
		var gp: CourseAuthoring.GridPose = CourseAuthoring.GridPose.new()
		gp.slot = CourseData.GRID_SLOTS - 1 - k
		gp.pose = grid_pose(radius, gp.slot)
		a.grid.append(gp)


## The shortcut's branch polyline: main vertex SHORT_FORK_VERTEX, the R_SHORT vertices, main vertex
## SHORT_MERGE_VERTEX.
static func short_points() -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array([vertex_point(R_MAIN, SHORT_FORK_VERTEX)])
	for v in SHORT_VERTICES:
		out.append(vertex_point(R_SHORT, v))
	out.append(vertex_point(R_MAIN, SHORT_MERGE_VERTEX))
	return out


## A main-only ring with kk_index 0, 10, ... 70 and no kk_next anywhere: every link is the default.
static func ring() -> CourseAuthoring:
	return _base(RING_INDEX_STEP)


## The legal shortcut course: main gates 0 ... 7 (gate 2 forks to [3, 8], gate 7 links to [0]) plus shortcut
## gates 8 > 9 > 10 > main gate 6 on the R_SHORT circle; gate 9 carries key group 4 like main gate 4.
static func shortcut() -> CourseAuthoring:
	var a: CourseAuthoring = _base(1)
	gate(a, 2).next = PackedInt32Array([3, SHORT_INDICES[0]])
	gate(a, MAIN_GATES - 1).next = PackedInt32Array([0])
	for k in SHORT_INDICES.size():
		var g: CourseAuthoring.Gate = a.add_gate(vertex_pose(R_SHORT, SHORT_VERTICES[k]), SHORT_INDICES[k], SHORT_GROUPS[k],
				GATE_WIDTH, GATE_HEIGHT, PackedInt32Array(), SHORT_INDICES[k] == SHORT_KEY_INDEX, SHORT_RESPAWN)
		if k == SHORT_INDICES.size() - 1:
			g.next = PackedInt32Array([6])
	a.add_route(SHORT_ROUTE_ID, CourseRoute.KIND_BRANCH, short_points()).branch_type = &"shortcut"
	return a


## ring() with gate kk_index 20 renamed 65 and every kk_next authored by kk_index around the circle
## (0 > 10 > 65 > 30 > ... > 70 > 0), so kk_index order is not the lap order; [param reversed] reverses the
## authored gate array.
static func permuted_ring(reversed: bool) -> CourseAuthoring:
	var a: CourseAuthoring = ring()
	gate(a, PERMUTED_FROM).index = PERMUTED_TO
	for k in PERMUTED_LAP.size():
		gate(a, PERMUTED_LAP[k]).next = PackedInt32Array([PERMUTED_LAP[(k + 1) % PERMUTED_LAP.size()]])
	if reversed:
		a.gates.reverse()
	return a


## [param a] with its main route's points rotated so they start at vertex [param by] (the line is then mid-route).
static func rotate_main(a: CourseAuthoring, by: int) -> CourseAuthoring:
	var pts: PackedVector3Array = PackedVector3Array()
	for j in MAIN_POINTS:
		pts.append(vertex_point(R_MAIN, (j + by) % MAIN_POINTS))
	a.routes[0].points = pts
	return a


## [param count] gates evenly round the R_BIG circle (gate k: kk_index k, group k, only gate 0 a key, default
## links), the closed main polyline, one respawn on the line and the grid.
static func big_ring(count: int) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	for k in count:
		var ang: float = k * TAU / count
		var at: Vector3 = Vector3(R_BIG * cos(ang), ROAD_Y, R_BIG * sin(ang))
		a.add_gate(Transform3D(Basis.looking_at(Vector3(-sin(ang), 0.0, cos(ang)), Vector3.UP), at), k, k,
				GATE_WIDTH, GATE_HEIGHT, PackedInt32Array(), k == 0)
	a.add_route(&"main", CourseRoute.KIND_MAIN, circle_points(R_BIG)).closed = true
	a.add_respawn(vertex_pose(R_BIG, 0), 0)
	add_grid(a, R_BIG)
	return a


## The gate of [param a] with kk_index [param index], or null.
static func gate(a: CourseAuthoring, index: int) -> CourseAuthoring.Gate:
	for g in a.gates:
		if g.index == index:
			return g
	return null


# --- story 030: ground, query and context --------------------------------------------------------------------

## A SurfaceSet built in code: road (ROAD_ID), boost pad (PAD_ID) and trick ramp (RAMP_ID) neutral (road ground),
## grass (GRASS_ID) not.
static func surfaces() -> SurfaceSet:
	var out: SurfaceSet = SurfaceSet.new()
	for row in [[&"road", ROAD_ID, true], [&"grass", GRASS_ID, false], [&"boost_pad", PAD_ID, true], [&"trick_ramp", RAMP_ID, true]]:
		var t: SurfaceType = SurfaceType.new()
		t.kind = row[0]
		t.id = row[1]
		t.neutral = row[2]
		out.types.append(t)
	return out


## A VehicleStats with collision radius [param radius] and the BUMP_RADIUS / BUMP_HALF_LENGTH capsule.
static func vehicle(radius: float) -> VehicleStats:
	var v: VehicleStats = VehicleStats.new()
	v.radius = radius
	v.bump_radius = BUMP_RADIUS
	v.bump_half_length = BUMP_HALF_LENGTH
	return v


## A complete context: surfaces(), one vehicle of KART_RADIUS (or [param radii]) and [param movers].
static func context(radii: Array[float] = [KART_RADIUS], movers: Array[MoverDef] = []) -> CourseBuildContext:
	var vehicles: Array[VehicleStats] = []
	for r in radii:
		vehicles.append(vehicle(r))
	return CourseBuildContext.make(surfaces(), vehicles, movers)


## A road plane at ROAD_Y over x, z in [-GROUND_HALF, GROUND_HALF].
static func ground() -> TrackCollisionData:
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = PackedVector3Array()
	data.surface_of_face = PackedInt32Array()
	add_patch(data, Vector3(0.0, ROAD_Y, 0.0), Vector3.BACK, GROUND_HALF, GROUND_HALF, 0.0, 0.0, ROAD_ID)
	return data


## A road plane like ground() with no ground in the rectangle x in [lo.x, hi.x], z in [lo.y, hi.y] (four road
## rectangles around it; an empty one is skipped).
static func ground_with_hole(lo: Vector2, hi: Vector2) -> TrackCollisionData:
	var data: TrackCollisionData = TrackCollisionData.new()
	data.ground_faces = PackedVector3Array()
	data.surface_of_face = PackedInt32Array()
	var h: float = GROUND_HALF
	for rect in [[Vector2(-h, -h), Vector2(h, lo.y)], [Vector2(-h, hi.y), Vector2(h, h)],
			[Vector2(-h, lo.y), Vector2(lo.x, hi.y)], [Vector2(hi.x, lo.y), Vector2(h, hi.y)]]:
		var a: Vector2 = rect[0]
		var b: Vector2 = rect[1]
		if b.x > a.x and b.y > a.y:
			add_patch(data, Vector3((a.x + b.x) / 2.0, ROAD_Y, (a.y + b.y) / 2.0), Vector3.RIGHT, (b.x - a.x) / 2.0,
					(b.y - a.y) / 2.0, 0.0, 0.0, ROAD_ID)
	return data


## The shortcut course plus a second group-0 gate, SECOND_LINE_INDEX, SECOND_LINE_OFFSET m outward of the line on a
## parallel lane: gate 7 links to [0, SECOND_LINE_INDEX] and the second line gate links to gate 1. Every line passes
## but fork_lanes, which WARNs: gate 7's two roads end at two group-0 gates, so the fork has no merge (story 069 AC8).
static func two_line_gates() -> CourseAuthoring:
	var a: CourseAuthoring = shortcut()
	gate(a, MAIN_GATES - 1).next = PackedInt32Array([0, SECOND_LINE_INDEX])
	a.add_gate(vertex_pose(R_MAIN + SECOND_LINE_OFFSET, 0), SECOND_LINE_INDEX, CourseData.LAP_GROUP, GATE_WIDTH, GATE_HEIGHT,
			PackedInt32Array([1]), MAIN_KEYS.has(0))
	return a


## Adds an up-facing quad to [param data]: centred on [param centre], [param half_len] along the horizontal
## [param along], [param half_w] across it; its height above centre.y rises from [param rise_back] at the back
## end to [param rise_front] at the front end (a flat patch when both are equal). Two triangles of [param id].
static func add_patch(data: TrackCollisionData, centre: Vector3, along: Vector3, half_len: float, half_w: float,
		rise_back: float, rise_front: float, id: int) -> void:
	var t: Vector3 = Vector3(along.x, 0.0, along.z).normalized()
	var r: Vector3 = t.cross(Vector3.UP)
	var bl: Vector3 = centre - t * half_len - r * half_w + Vector3.UP * rise_back
	var br: Vector3 = centre - t * half_len + r * half_w + Vector3.UP * rise_back
	var fl: Vector3 = centre + t * half_len - r * half_w + Vector3.UP * rise_front
	var fr: Vector3 = centre + t * half_len + r * half_w + Vector3.UP * rise_front
	for tri in [[bl, br, fr], [bl, fr, fl]]:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		if (c - a).cross(b - a).y > 0.0:
			data.ground_faces.append_array([a, b, c])
		else:
			data.ground_faces.append_array([a, c, b])
		data.surface_of_face.append(id)


## Adds a vertical wall quad (bottom edge [param from] -> [param to], [param height] tall)
## facing [param facing] as its own wall shape (wall attribute id 0).
static func add_wall(data: TrackCollisionData, from: Vector3, to: Vector3, height: float, facing: Vector3) -> void:
	var faces: PackedVector3Array = PackedVector3Array()
	var corners: Array[Vector3] = [from, to, to + Vector3.UP * height, from + Vector3.UP * height]
	for tri in [[corners[0], corners[1], corners[2]], [corners[0], corners[2], corners[3]]]:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		if (c - a).cross(b - a).dot(facing) > 0.0:
			faces.append_array([a, b, c])
		else:
			faces.append_array([a, c, b])
	var shapes: Array[PackedVector3Array] = data.wall_faces
	shapes.append(faces)
	data.wall_faces = shapes
	var ids: PackedInt32Array = data.wall_attr_ids
	ids.append(0)
	data.wall_attr_ids = ids
