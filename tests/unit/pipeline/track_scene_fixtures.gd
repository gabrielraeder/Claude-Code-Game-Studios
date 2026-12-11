extends RefCounted
## Track scenes built in code for the core-rebuild story 039 suites: the nodes an imported track .glb gives
## (meta "extras" with kk_* fields, ArrayMesh surfaces named surf_* / wall_*), made from the story 030
## CourseBuilder fixture course (tests/unit/course/course_builder_fixtures.gd, contiguous gate indices), so
## the good scene passes I1-I16 and bakes. No file I/O beyond loading the shipped inputs; no randomness.
## [codeblock]
## const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
## var root: Node3D = TF.good_scene()
## var report: Dictionary = TF.baker().bake(root, TF.ctx())
## [/codeblock]

const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Bake = preload("res://src/pipeline/track_checks_bake.gd")
const Baker = preload("res://src/pipeline/track_baker.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const Schema = preload("res://src/pipeline/track_schema.gd")

const TRACK_ID: String = "test_track"
const SOURCE: String = "res://assets/tracks/core/test_track/test_track.glb"
## Stand-in .glb bytes (the bake hashes them; no file is read).
const GLB_TEXT: String = "glb bytes of the story 039 test track"
## The outer wall: radius (m) of its bottom edge, its main-polyline vertices and height (m).
const WALL_RADIUS: float = 92.0
const WALL_FROM_VERTEX: int = 3
const WALL_TO_VERTEX: int = 5
const WALL_HEIGHT: float = 1.5
## The probe stands this far (m) above the road at this main vertex.
const PROBE_LIFT: float = 0.5
const PROBE_VERTEX: int = 2
## The mover: id, Godot position (the ring's centre, off the road), box size (m), period (s), rise (m).
const MOVER_ID: int = 1
const MOVER_POS: Vector3 = Vector3(0.0, 2.5, 0.0)
const MOVER_SIZE: float = 2.0
const MOVER_PERIOD: float = 4.0
const MOVER_RISE: float = 1.0
## The item box's main vertex.
const BOX_VERTEX: int = 6
## The ledge patch of the I16 fixtures: main vertex and half size (m).
const LEDGE_VERTEX: int = 20
const LEDGE_HALF: float = 10.0


## The baker under test.
static func baker() -> Baker:
	return Baker.new()


## The shipped inputs (schema, limits, registries, settings, physics settings, bake_key texts) with one
## fixture vehicle and the stand-in .glb bytes.
## I18 bounds of ctx() for the fixture ring (measured 2026-12-11: outside <= 30.96 m, metric 0.9423..1.1025,
## edge ratio <= 1.77); fixture values, not tuning.
const I18_RING_OUTSIDE_M: float = 40.0
const I18_RING_METRIC_MIN: float = 0.5
const I18_RING_METRIC_MAX: float = 2.0
const I18_RING_EDGE_WARN: float = 3.0
## The vertex the fixture's last respawn (kk_index 40) moves to: in the ring's last sector, behind the line
## (the native course runtime refuses a line-gate respawn elsewhere; BF puts it on vertex 24).
const LAST_RESPAWN_VERTEX: int = 30


static func ctx() -> Dictionary:
	var c: Dictionary = PostImport.load_context(SOURCE)
	c[Bake.CTX_VEHICLES] = [BF.vehicle(BF.KART_RADIUS)]
	c[Baker.CTX_SOURCE_BYTES] = GLB_TEXT.to_utf8_buffer()
	# Story 069 AC6: the fixture ring (8 gates on an 80 m circle over an unbounded road plane, so 30 m baked half
	# widths) is not an I18-clean course; I18 has its own fixtures (import_check_i18_test.gd). A copy of the limits
	# with I18 bounds wide enough for the ring keeps every other check's fixture a full PASS.
	var limits: Resource = (c[Checks.CTX_LIMITS] as Resource).duplicate()
	limits.set("sector_outside_max_m", I18_RING_OUTSIDE_M)
	limits.set("sector_metric_min", I18_RING_METRIC_MIN)
	limits.set("sector_metric_max", I18_RING_METRIC_MAX)
	limits.set("sector_edge_metric_warn", I18_RING_EDGE_WARN)
	c[Checks.CTX_LIMITS] = limits
	# The shipped I18 legacy rows (sector_outside_max_m, ADR-0004 s14 v3.6) sit below the fixture bound above, so
	# I2 would read them as lowering it: ctx() carries the shipped waivers without those rows (story 069 D9).
	var shipped: Resource = c.get(Bake.CTX_WAIVERS) as Resource
	if shipped != null:
		var waivers: Resource = shipped.duplicate()
		var kept: Array = []
		for w: Resource in shipped.entries:
			if w.field != &"sector_outside_max_m":
				kept.append(w)
		waivers.entries.assign(kept)
		c[Bake.CTX_WAIVERS] = waivers
	return c


## A material carrying only its name (the importer keeps the Blender material name as resource_name).
static func mat(name: String) -> Material:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = name
	return m


## An ArrayMesh with one triangle surface of [param faces] (3 vertices per triangle) and material [param m].
static func mesh(faces: PackedVector3Array, m: String) -> ArrayMesh:
	var am: ArrayMesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	am.surface_set_material(0, mat(m))
	return am


## Adds a mesh node of [param layer] under [param root].
static func mesh_node(root: Node, name: String, layer: String, m: Mesh) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = name
	mi.mesh = m
	mi.set_meta("extras", {"kk_layer": layer})
	root.add_child(mi)
	return mi


## Adds a course empty with extras [param e] (kk_layer course added) at [param xf].
static func empty(root: Node, name: String, e: Dictionary, xf: Transform3D = Transform3D.IDENTITY) -> Node3D:
	var n: Node3D = Node3D.new()
	n.name = name
	n.transform = xf
	var extras: Dictionary = {"kk_layer": "course"}
	extras.merge(e)
	n.set_meta("extras", extras)
	root.add_child(n)
	return n


## Up-facing ground quad faces centred on [param centre] (half size [param half], height centre.y).
static func ground_quad(centre: Vector3, half: float) -> PackedVector3Array:
	var data: TrackCollisionData = TrackCollisionData.new()
	BF.add_patch(data, centre, Vector3.BACK, half, half, 0.0, 0.0, BF.ROAD_ID)
	return data.ground_faces


## The second wall (a second wall attribute, the determinism fixture): its main-polyline vertices.
const WALL_B_FROM_VERTEX: int = 12
const WALL_B_TO_VERTEX: int = 14
## The off-route ground node of the determinism fixture: this far (m) under the road at the ring's centre (no
## ground cast from above the road reaches it), half size (m).
const UNDER_ROAD_DROP: float = 3.0
const UNDER_ROAD_HALF: float = 5.0


## The outer wall's faces, facing the route ([param inward] false flips it to face away).
static func wall_faces(inward: bool, from_vertex: int = WALL_FROM_VERTEX, to_vertex: int = WALL_TO_VERTEX) -> PackedVector3Array:
	var data: TrackCollisionData = TrackCollisionData.new()
	var a: Vector3 = BF.vertex_point(WALL_RADIUS, from_vertex)
	var b: Vector3 = BF.vertex_point(WALL_RADIUS, to_vertex)
	var mid: Vector3 = (a + b) * 0.5
	var facing: Vector3 = Vector3(-mid.x, 0.0, -mid.z) if inward else Vector3(mid.x, 0.0, mid.z)
	BF.add_wall(data, a, b, WALL_HEIGHT, facing)
	return data.wall_faces[0]


## The mover's kk_keys (Blender space) for a node at MOVER_POS: rises MOVER_RISE at mid-period.
static func mover_keys(pos: Vector3 = MOVER_POS) -> String:
	var b: Vector3 = Vector3(pos.x, -pos.z, pos.y)
	return "0,%s,%s,%s,0,0,0,1;%s,%s,%s,%s,0,0,0,1" % [b.x, b.y, b.z, MOVER_PERIOD * 0.5, b.x, b.y, b.z + MOVER_RISE]


## The good scene: the fixture course (8 gates, 4 respawns, 12 grid slots, closed main route), one item box,
## a road plane, one outer wall facing the route, a probe over road and one mover.
static func good_scene() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = TRACK_ID
	var a: CourseAuthoring = BF._base(1)
	for r: CourseAuthoring.Respawn in a.respawns:
		if r.index == BF.RESPAWN_INDICES.max():
			r.pose = BF.vertex_pose(BF.R_MAIN, LAST_RESPAWN_VERTEX)
	empty(root, "track", {"kk_type": "track", "kk_schema": float(Schema.load_file()["schema"]), "kk_track_id": TRACK_ID})
	empty(root, "probe", {"kk_type": "probe", "kk_surface": "road"},
			Transform3D(Basis.IDENTITY, BF.vertex_point(BF.R_MAIN, PROBE_VERTEX) + Vector3.UP * PROBE_LIFT))
	mesh_node(root, "ground", "ground", mesh(BF.ground().ground_faces, "surf_road"))
	mesh_node(root, "wall_outer", "walls", mesh(wall_faces(true), "wall_standard"))
	for g: CourseAuthoring.Gate in a.gates:
		var e: Dictionary = {"kk_type": "checkpoint", "kk_index": float(g.index), "kk_group": float(g.group),
				"kk_width": g.width, "kk_height": g.height, "kk_key": g.key}
		empty(root, "cp_%d" % g.index, e, g.pose)
	for r: CourseAuthoring.Respawn in a.respawns:
		empty(root, "respawn_%d" % r.index, {"kk_type": "respawn", "kk_index": float(r.index)}, r.pose)
	for gp: CourseAuthoring.GridPose in a.grid:
		empty(root, "grid_%d" % gp.slot, {"kk_type": "grid", "kk_slot": float(gp.slot)}, gp.pose)
	empty(root, "box_0", {"kk_type": "item_box", "kk_index": 0.0}, BF.vertex_pose(BF.R_MAIN, BOX_VERTEX))
	var points: PackedVector3Array = a.routes[0].points
	for i: int in points.size():
		var e: Dictionary = {"kk_type": "route_point", "kk_route": "main", "kk_route_kind": "main", "kk_index": float(i)}
		if i == 0:
			e["kk_closed"] = true
		empty(root, "main_%02d" % i, e, Transform3D(Basis.IDENTITY, points[i]))
	add_mover(root, "mover_1", MOVER_ID)
	return root


## The nodes of good_scene() (track, probe, road plane, outer wall, item box, mover) carrying the course of
## [param a] instead of the ring: every gate with its kk_next (comma-separated) and kk_respawn, every respawn
## (the one of the largest fixture index on LAST_RESPAWN_VERTEX, as good_scene() puts it), the grid, and every
## route as route points (kk_closed on a main route's first point, kk_branch_type on a branch's). [param a] is
## not changed. Story 069 review fix 3: the lane fixtures of course_builder_fixtures.gd through the whole bake.
static func scene_of(a: CourseAuthoring) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = TRACK_ID
	empty(root, "track", {"kk_type": "track", "kk_schema": float(Schema.load_file()["schema"]), "kk_track_id": TRACK_ID})
	empty(root, "probe", {"kk_type": "probe", "kk_surface": "road"},
			Transform3D(Basis.IDENTITY, BF.vertex_point(BF.R_MAIN, PROBE_VERTEX) + Vector3.UP * PROBE_LIFT))
	mesh_node(root, "ground", "ground", mesh(BF.ground().ground_faces, "surf_road"))
	mesh_node(root, "wall_outer", "walls", mesh(wall_faces(true), "wall_standard"))
	for g: CourseAuthoring.Gate in a.gates:
		var e: Dictionary = {"kk_type": "checkpoint", "kk_index": float(g.index), "kk_group": float(g.group),
				"kk_width": g.width, "kk_height": g.height, "kk_key": g.key}
		if not g.next.is_empty():
			e["kk_next"] = ",".join(Array(g.next).map(func(i: int) -> String: return str(i)))
		if g.respawn != CourseAuthoring.NONE:
			e["kk_respawn"] = float(g.respawn)
		empty(root, "cp_%d" % g.index, e, g.pose)
	for r: CourseAuthoring.Respawn in a.respawns:
		var pose: Transform3D = BF.vertex_pose(BF.R_MAIN, LAST_RESPAWN_VERTEX) if r.index == BF.RESPAWN_INDICES.max() else r.pose
		empty(root, "respawn_%d" % r.index, {"kk_type": "respawn", "kk_index": float(r.index)}, pose)
	for gp: CourseAuthoring.GridPose in a.grid:
		empty(root, "grid_%d" % gp.slot, {"kk_type": "grid", "kk_slot": float(gp.slot)}, gp.pose)
	empty(root, "box_0", {"kk_type": "item_box", "kk_index": 0.0}, BF.vertex_pose(BF.R_MAIN, BOX_VERTEX))
	for route: CourseAuthoring.Route in a.routes:
		for i: int in route.points.size():
			var e: Dictionary = {"kk_type": "route_point", "kk_route": String(route.id), "kk_route_kind": String(route.kind),
					"kk_index": float(i)}
			if i == 0 and (route.closed or route.kind == CourseRoute.KIND_MAIN):
				e["kk_closed"] = true
			if i == 0 and not String(route.branch_type).is_empty():
				e["kk_branch_type"] = String(route.branch_type)
			empty(root, "%s_%02d" % [route.id, i], e, Transform3D(Basis.IDENTITY, route.points[i]))
	add_mover(root, "mover_1", MOVER_ID)
	return root


## Adds a box mover empty with id [param id] at MOVER_POS (keys from mover_keys()).
static func add_mover(root: Node, name: String, id: int) -> Node3D:
	return empty(root, name, {"kk_type": "mover", "kk_mover_id": float(id), "kk_shape": "box",
			"kk_size_x": MOVER_SIZE, "kk_size_y": MOVER_SIZE, "kk_size_z": MOVER_SIZE,
			"kk_period": MOVER_PERIOD, "kk_keys": mover_keys()}, Transform3D(Basis.IDENTITY, MOVER_POS))


## Adds a raised road patch [param rise] m above the road on the main route (the I16 ledge).
static func add_ledge(root: Node, rise: float) -> void:
	var c: Vector3 = BF.vertex_point(BF.R_MAIN, LEDGE_VERTEX) + Vector3.UP * rise
	mesh_node(root, "ground_ledge", "ground", mesh(ground_quad(c, LEDGE_HALF), "surf_road"))


## The node [param name] under [param root].
static func node(root: Node, name: String) -> Node:
	return root.get_node(NodePath(name))


## Sets one extras field of node [param name].
static func set_extra(root: Node, name: String, key: String, value: Variant) -> void:
	var e: Dictionary = node(root, name).get_meta("extras")
	e[key] = value
	node(root, name).set_meta("extras", e)


## Adds a second ground node of another surface (grass, off every route: under the road at the ring's
## centre) and a second wall of another wall attribute (rough, facing the route), appended after the good
## scene's nodes, so a reversed tree order permutes both layers' concatenation (story 039 review QL1).
static func add_second_ground_and_wall(root: Node) -> void:
	var c: Vector3 = Vector3(0.0, BF.ROAD_Y - UNDER_ROAD_DROP, 0.0)
	mesh_node(root, "ground_b", "ground", mesh(ground_quad(c, UNDER_ROAD_HALF), "surf_grass"))
	mesh_node(root, "wall_b", "walls", mesh(wall_faces(true, WALL_B_FROM_VERTEX, WALL_B_TO_VERTEX), "wall_rough"))
