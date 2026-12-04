extends RefCounted
## Fixture CourseAuthoring courses for the core-rebuild story 029 CourseBuilder tests, built in code (no file I/O,
## no randomness). Every gate stands on a circle around the y axis at ROAD_Y, facing the tangent of increasing
## angle, so every gate plane contains the y axis and the sector rule holds for any two gates less than 180
## degrees apart. The main polyline is a MAIN_POINTS-gon of radius R_MAIN; gates and respawns sit exactly on its
## vertices (same expression), so their along values are exact and ties (respawn s == gate s) are real ties.
## [codeblock]
## const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
## var a: CourseAuthoring = BF.shortcut()
## [/codeblock]

## Radius (m) of the main circle and of the shortcut circle.
const R_MAIN: float = 50.0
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
const SHORTCUT_GATE_RESPAWN: Array[int] = [0, 0, 1, 1, 2, 2, 3, 3, 1, 1, 1]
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
const PERMUTED_RESPAWN: Array[int] = [0, 0, 1, 2, 2, 3, 1, 3]
## Main-polyline vertex of each permuted_ring() position (gate_s = vertex x chord).
const PERMUTED_VERTEX: Array[int] = [0, 4, 12, 16, 20, 24, 8, 28]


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


## Main gates, main route and respawns; main gate k has kk_index k x [param index_step], group k, and no kk_next.
static func _base(index_step: int) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	@warning_ignore("integer_division")
	var per_gate: int = MAIN_POINTS / MAIN_GATES
	for k in MAIN_GATES:
		a.add_gate(vertex_pose(R_MAIN, k * per_gate), k * index_step, k, GATE_WIDTH, GATE_HEIGHT,
				PackedInt32Array(), MAIN_KEYS.has(k))
	a.add_route(&"main", CourseRoute.KIND_MAIN, main_points())
	for r in RESPAWN_INDICES.size():
		a.add_respawn(vertex_pose(R_MAIN, RESPAWN_VERTICES[r]), RESPAWN_INDICES[r])
	return a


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


## [param count] gates evenly round the R_MAIN circle (gate k: kk_index k, group k, only gate 0 a key, default
## links), the main polyline and one respawn on the line.
static func big_ring(count: int) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	for k in count:
		var ang: float = k * TAU / count
		var at: Vector3 = Vector3(R_MAIN * cos(ang), ROAD_Y, R_MAIN * sin(ang))
		a.add_gate(Transform3D(Basis.looking_at(Vector3(-sin(ang), 0.0, cos(ang)), Vector3.UP), at), k, k,
				GATE_WIDTH, GATE_HEIGHT, PackedInt32Array(), k == 0)
	a.add_route(&"main", CourseRoute.KIND_MAIN, main_points())
	a.add_respawn(vertex_pose(R_MAIN, 0), 0)
	return a


## The gate of [param a] with kk_index [param index], or null.
static func gate(a: CourseAuthoring, index: int) -> CourseAuthoring.Gate:
	for g in a.gates:
		if g.index == index:
			return g
	return null
