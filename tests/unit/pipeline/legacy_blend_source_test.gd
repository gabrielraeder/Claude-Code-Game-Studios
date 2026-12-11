extends GdUnitTestSuite
## Unit tests of tools/legacy_blend_source.gd build_source (core-rebuild story 042 revise, LP5 / QL G3): the pure
## step that turns the generator bake and course authoring into the blend source. Synthetic in-memory fixtures only
## (no file I/O: the json_path is absent, so extractor_sha256 is ""). Retired at A3 with the tool (story 065).

const Source = preload("res://tools/legacy_blend_source.gd")

## The import's degenerate_area_m2 (TrackImportLimits default); the boundary under test, so the number is the point.
const MIN_AREA: float = 0.000001
const ROAD_ID: int = 0
const RAMP_ID: int = 8
const WALL_ID: int = 0
const UNKNOWN_ID: int = 99


func _surfaces() -> SurfaceSet:
	var s: SurfaceSet = SurfaceSet.new()
	for pair: Array in [[&"road", ROAD_ID], [&"trick_ramp", RAMP_ID]]:
		var t: SurfaceType = SurfaceType.new()
		t.kind = pair[0]
		t.id = pair[1]
		s.types.append(t)
	return s


func _walls() -> WallAttrSet:
	var w: WallAttrSet = WallAttrSet.new()
	var a: WallAttr = WallAttr.new()
	a.name = &"standard"
	a.id = WALL_ID
	w.attrs.append(a)
	return w


## A ground triangle (Godot winding: front = (c - a) x (b - a)) on [param surface].
func _add_ground(d: TrackCollisionData, a: Vector3, b: Vector3, c: Vector3, surface: int) -> void:
	d.ground_faces.append_array(PackedVector3Array([a, b, c]))
	d.surface_of_face.append(surface)


## One up-facing road triangle, one wall, probe on road; no movers.
func _data() -> TrackCollisionData:
	var d: TrackCollisionData = TrackCollisionData.new()
	_add_ground(d, Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), ROAD_ID)
	d.wall_faces.append(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]))
	d.wall_attr_ids.append(WALL_ID)
	d.probe_point = Vector3(0.2, 0.0, 0.2)
	d.probe_surface_id = ROAD_ID
	return d


func _authoring() -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	var r: CourseAuthoring.Route = CourseAuthoring.Route.new()
	r.id = &"main"
	r.kind = &"main"
	r.points = PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)])
	a.routes.append(r)
	return a


func _build(d: TrackCollisionData, a: CourseAuthoring) -> Array:
	var out: Dictionary = {}
	var problem: String = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", d, a, _surfaces(), _walls(), MIN_AREA)
	return [problem, out]


func test_build_source_up_facing_ground_keeps_its_float_corners_under_its_surface_name() -> void:
	# Arrange
	var d: TrackCollisionData = _data()
	# Act
	var r: Array = _build(d, _authoring())
	# Assert
	assert_str(r[0]).is_empty()
	var ground: Array = r[1]["ground"]
	assert_int(ground.size()).is_equal(1)
	assert_str(ground[0]["surface"]).is_equal("road")
	assert_array(ground[0]["tris"]).is_equal([0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	assert_str(r[1]["walls"][0]["wall"]).is_equal("standard")
	assert_int(r[1]["visual_vertical_tris"]).is_equal(0)


func test_build_source_exactly_vertical_ground_goes_to_visual_not_ground() -> void:
	# Arrange: front normal (0, 0, -1), area 0.5 m^2
	var d: TrackCollisionData = _data()
	_add_ground(d, Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), RAMP_ID)
	# Act
	var r: Array = _build(d, _authoring())
	# Assert
	assert_str(r[0]).is_empty()
	assert_int(r[1]["visual_vertical_tris"]).is_equal(1)
	assert_str(r[1]["visual"][0]["name"]).is_equal("trick_ramp_vertical_faces")
	assert_int((r[1]["ground"] as Array).size()).is_equal(1)
	assert_str(r[1]["ground"][0]["surface"]).is_equal("road")


func test_build_source_down_facing_ground_at_min_area_refuses_as_a_winding_fault() -> void:
	# Arrange: front normal (0, -1, 0), area 0.5 m^2
	var d: TrackCollisionData = _data()
	_add_ground(d, Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 0), ROAD_ID)
	# Act
	var r: Array = _build(d, _authoring())
	# Assert
	assert_str(r[0]).contains("faces down")
	assert_str(r[0]).contains("a winding fault, not a vertical face")


func test_build_source_down_facing_sliver_under_min_area_stays_ground() -> void:
	# Arrange: front normal down, area 0.5e-8 m^2 < MIN_AREA (the import's I8 skips it too)
	var d: TrackCollisionData = _data()
	_add_ground(d, Vector3(0, 0, 0), Vector3(0, 0, 0.0001), Vector3(0.0001, 0, 0), ROAD_ID)
	# Act
	var r: Array = _build(d, _authoring())
	# Assert
	assert_str(r[0]).is_empty()
	assert_int((r[1]["ground"][0]["tris"] as Array).size()).is_equal(18)
	assert_int(r[1]["visual_vertical_tris"]).is_equal(0)


func test_build_source_unknown_surface_id_refuses() -> void:
	var d: TrackCollisionData = _data()
	d.surface_of_face[0] = UNKNOWN_ID
	assert_str(_build(d, _authoring())[0]).contains("not in the core SurfaceSet")


func test_build_source_unknown_wall_attribute_refuses() -> void:
	var d: TrackCollisionData = _data()
	d.wall_attr_ids[0] = UNKNOWN_ID
	assert_str(_build(d, _authoring())[0]).contains("not in the core WallAttrSet")


func test_build_source_unknown_probe_surface_refuses() -> void:
	var d: TrackCollisionData = _data()
	d.probe_surface_id = UNKNOWN_ID
	assert_str(_build(d, _authoring())[0]).contains("probe surface id 99")


func test_build_source_mover_with_surface_or_wall_ids_refuses() -> void:
	var d: TrackCollisionData = _data()
	var m: MoverDef = MoverDef.new()
	m.id = 1
	m.surface_id = RAMP_ID
	d.movers.append(m)
	assert_str(_build(d, _authoring())[0]).contains("the pipeline gives every mover 0")


func test_build_source_route_with_hints_refuses() -> void:
	var a: CourseAuthoring = _authoring()
	a.routes[0].hint_flags = PackedInt32Array([1, 0])
	assert_str(_build(_data(), a)[0]).contains("carries per-point hints")


func test_build_source_route_with_speed_caps_refuses() -> void:
	var a: CourseAuthoring = _authoring()
	a.routes[0].speed_cap = PackedFloat32Array([10.0, 10.0])
	assert_str(_build(_data(), a)[0]).contains("carries per-point hints")


func test_build_source_areas_refuse() -> void:
	var a: CourseAuthoring = _authoring()
	a.areas.append(CourseAuthoring.Area.new())
	assert_str(_build(_data(), a)[0]).contains("does not carry areas yet")


func test_build_source_route_attributes_are_written() -> void:
	var a: CourseAuthoring = _authoring()
	a.routes[0].kind = &"branch"
	a.routes[0].branch_type = &"shortcut"
	a.routes[0].min_speed = 12.5
	a.routes[0].lanes = 2
	var route: Dictionary = _build(_data(), a)[1]["routes"][0]
	assert_str(route["branch_type"]).is_equal("shortcut")
	assert_float(route["min_speed"]).is_equal(12.5)
	assert_int(route["lanes"]).is_equal(2)
	assert_array(route["points"]).is_equal([0.0, 0.0, 0.0, 10.0, 0.0, 0.0])


func test_pose12_is_basis_columns_x_y_z_then_origin() -> void:
	# Arrange
	var t: Transform3D = Transform3D(Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9)), Vector3(10, 11, 12))
	# Act
	var p: Array = Source.pose12(t)
	# Assert
	assert_array(p).is_equal([1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0])


# --- story 069 AC3: the I9 wide-wall split --------------------------------------------------------------------

## The importer's I9 sample spacing (CourseBuildSettings.sample_spacing_m default).
const SPACING: float = 1.0


func test_wall_facing_away_from_every_route_goes_to_the_wide_mesh() -> void:
	# Arrange: _data()'s wall faces -x; the route runs along +x from its edge, so no sample is in front of it.
	var out: Dictionary = {}
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	# Act
	var problem: String = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", _data(), _authoring(),
			_surfaces(), _walls(), MIN_AREA, limits, SPACING)
	# Assert: the triangle moves, with the same wall attribute, into walls_standard_wide; the plain entry keeps none.
	assert_str(problem).is_empty()
	assert_int(int(out["wide_wall_tris"])).is_equal(1)
	assert_int(out["walls"].size()).is_equal(2)
	assert_array(out["walls"][0]["tris"]).is_empty()
	assert_str(out["walls"][1]["wall"]).is_equal("standard")
	assert_str(out["walls"][1]["mesh"]).is_equal("walls_standard_wide")
	assert_array(out["walls"][1]["tris"]).is_equal([0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0])


func test_wall_facing_the_route_stays_in_its_mesh() -> void:
	# Arrange: the same wall wound the other way faces +x, towards the route.
	var d: TrackCollisionData = _data()
	d.wall_faces[0] = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)])
	var out: Dictionary = {}
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	# Act
	var problem: String = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", d, _authoring(),
			_surfaces(), _walls(), MIN_AREA, limits, SPACING)
	# Assert
	assert_str(problem).is_empty()
	assert_int(int(out["wide_wall_tris"])).is_equal(0)
	assert_int(out["walls"].size()).is_equal(1)
	assert_bool(out["walls"][0].has("mesh")).is_false()


# --- story 069 D9: the I16 slope face to the wall layer -------------------------------------------------------

const Compare = preload("res://tools/legacy_blend_compare.gd")
## max_step_up passed to build_source (the shipped probe_lift is 0.5 m); the boundary under test, so the number is
## the point: the steep fixture faces are 1.0 m (over it) and 0.3 m (under it) tall.
const STEP: float = 0.5
## Fixture route: main along +x at y 0, a sample every metre, 5 m half widths.
const ROUTE_SAMPLES: int = 11
const HALF_WIDTH: float = 5.0
## Steep (45 deg), 1 m tall, up-facing triangle whose vertex a sits on sample 4 of the fixture route.
const STEEP_IN: Array[Vector3] = [Vector3(4, 0, -1), Vector3(5, 1, 0), Vector3(4, 0, 1)]
## The same shape 0.3 m tall (a kerb: steep but under a step).
const KERB: Array[Vector3] = [Vector3(6, 0, -1), Vector3(6.3, 0.3, 0), Vector3(6, 0, 1)]
## The steep 1 m face 20 m to the side of the route (outside its 5 m corridor).
const STEEP_OUT: Array[Vector3] = [Vector3(4, 0, 19), Vector3(5, 1, 20), Vector3(4, 0, 21)]


func _slope_course() -> CourseData:
	var c: CourseData = CourseData.new()
	var r: CourseRoute = CourseRoute.new()
	r.id = &"main"
	r.kind = CourseRoute.KIND_MAIN
	r.spacing = 1.0
	for i in ROUTE_SAMPLES:
		r.pos.append(Vector3(i, 0, 0))
		r.tangent.append(Vector3.RIGHT)
		r.up.append(Vector3.UP)
		r.half_left.append(HALF_WIDTH)
		r.half_right.append(HALF_WIDTH)
	c.routes.append(r)
	return c


## _data() plus [param faces] (each an up-facing road triangle).
func _slope_data(faces: Array) -> TrackCollisionData:
	var d: TrackCollisionData = _data()
	for f: Array in faces:
		_add_ground(d, f[0], f[1], f[2], ROAD_ID)
	return d


func _slope_build(d: TrackCollisionData, with_slope: bool) -> Array:
	var out: Dictionary = {}
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	var settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var problem: String
	if with_slope:
		problem = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", d, _authoring(), _surfaces(), _walls(),
				MIN_AREA, limits, SPACING, _slope_course(), settings, STEP)
	else:
		problem = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", d, _authoring(), _surfaces(), _walls(),
				MIN_AREA, limits, SPACING)
	return [problem, out]


func _nine(f: Array) -> Array:
	return [float(f[0].x), float(f[0].y), float(f[0].z), float(f[1].x), float(f[1].y), float(f[1].z), float(f[2].x), float(f[2].y), float(f[2].z)]


func test_steep_tall_ground_face_in_a_route_corridor_moves_to_the_slope_wall_mesh() -> void:
	# Arrange: ground 0 flat, 1 steep and tall in the corridor, 2 a kerb, 3 steep and tall outside the corridor.
	var d: TrackCollisionData = _slope_data([STEEP_IN, KERB, STEEP_OUT])
	# Act
	var r: Array = _slope_build(d, true)
	# Assert: exactly ground triangle 1 moves, corners and winding kept, to walls_standard_slope (wall standard).
	assert_str(r[0]).is_empty()
	var out: Dictionary = r[1]
	assert_int(int(out["slope_wall_tris"])).is_equal(1)
	var moved: Dictionary = out["slope_walls"][0]
	assert_int(int(moved["ground_index"])).is_equal(1)
	assert_str(moved["surface"]).is_equal("road")
	assert_str(moved["wall"]).is_equal("standard")
	assert_str(moved["route"]).is_equal("main")
	assert_int(int(moved["sample"])).is_equal(4)
	assert_array(moved["tri"]).is_equal(_nine(STEEP_IN))
	var last: Dictionary = out["walls"][out["walls"].size() - 1]
	assert_str(last["wall"]).is_equal("standard")
	assert_str(last["mesh"]).is_equal("walls_standard_slope")
	assert_array(last["tris"]).is_equal(_nine(STEEP_IN))
	var ground: Array = out["ground"][0]["tris"]
	assert_int(ground.size()).is_equal(27)
	assert_array(ground.slice(9, 18)).is_equal(_nine(KERB))
	assert_array(ground.slice(18, 27)).is_equal(_nine(STEEP_OUT))


func test_without_the_slope_inputs_no_ground_face_moves() -> void:
	var r: Array = _slope_build(_slope_data([STEEP_IN, KERB, STEEP_OUT]), false)
	assert_str(r[0]).is_empty()
	assert_int(int(r[1]["slope_wall_tris"])).is_equal(0)
	assert_array(r[1]["slope_walls"]).is_empty()
	assert_int(r[1]["ground"][0]["tris"].size()).is_equal(36)


func test_mesh_slope_run_moves_the_steep_face_it_hit_and_names_its_sample() -> void:
	# Arrange: story 069 D10. A mesh.slope FAIL run (track_check_mesh.gd slope_fail_runs) whose steep hit lies on
	# STEEP_OUT, the steep face the I16 corridor test does not move (outside the corridor), and a run point on the
	# flat ground just off it (on no fixture triangle's plane): only STEEP_OUT moves, named by the run.
	var d: TrackCollisionData = _slope_data([STEEP_IN, KERB, STEEP_OUT])
	var on_face: Vector3 = (STEEP_OUT[0] + STEEP_OUT[1] + STEEP_OUT[2]) / 3.0
	var runs: Array = [{"route": "main", "sample": 7, "lateral": 0.0, "height": 1.0, "points": [on_face, Vector3(8, 0.5, 30)]}]
	var out: Dictionary = {}
	# Act
	var problem: String = Source.build_source(out, "unit_track", "res://build/legacy_tracks/absent.json", d, _authoring(), _surfaces(),
			_walls(), MIN_AREA, load(TrackImportLimits.CORE_PATH), SPACING, _slope_course(), load(CourseBuildSettings.CORE_PATH), STEP, runs)
	# Assert: STEEP_IN (I16) and STEEP_OUT (the run) move; the kerb and the flat ground stay.
	assert_str(problem).is_empty()
	assert_int(int(out["slope_wall_tris"])).is_equal(2)
	var moved: Dictionary = out["slope_walls"][1]
	assert_int(int(moved["ground_index"])).is_equal(3)
	assert_str(moved["route"]).is_equal("main")
	assert_int(int(moved["sample"])).is_equal(7)
	assert_array(moved["tri"]).is_equal(_nine(STEEP_OUT))
	var ground: Array = out["ground"][0]["tris"]
	assert_int(ground.size()).is_equal(18)
	assert_array(ground.slice(9, 18)).is_equal(_nine(KERB))
	# Assert (story 069 D11): the run's face goes to walls_standard_wide (the mesh the I9 waiver names), the I16 face
	# stays in walls_standard_slope; each entry names its mesh. The fixture's own I9 wide triangle comes first in the
	# wide mesh, the run's face after it, and wide_wall_tris still counts only the I9 triangles.
	assert_str(moved["mesh"]).is_equal("walls_standard_wide")
	assert_str(out["slope_walls"][0]["mesh"]).is_equal("walls_standard_slope")
	var by_mesh: Dictionary = {}
	for w: Dictionary in out["walls"]:
		by_mesh[String(w.get("mesh", "walls_" + String(w["wall"])))] = w["tris"]
	var wide: Array = by_mesh["walls_standard_wide"]
	assert_int(int(out["wide_wall_tris"])).is_equal(1)
	assert_int(wide.size()).is_equal(18)
	assert_array(wide.slice(9, 18)).is_equal(_nine(STEEP_OUT))
	assert_array(by_mesh["walls_standard_slope"]).is_equal(_nine(STEEP_IN))


func test_mesh_slope_run_point_must_be_on_the_triangle() -> void:
	var a: Vector3 = STEEP_OUT[0]
	var b: Vector3 = STEEP_OUT[1]
	var c: Vector3 = STEEP_OUT[2]
	var mid: Vector3 = (a + b + c) / 3.0
	var n: Vector3 = (b - a).cross(c - a).normalized()
	assert_bool(Source.point_on_triangle(mid, a, b, c, Source.MESH_SLOPE_MATCH_M)).is_true()
	assert_bool(Source.point_on_triangle(mid + n * 0.01, a, b, c, Source.MESH_SLOPE_MATCH_M)).is_false()
	assert_bool(Source.point_on_triangle(a + (a - mid) * 0.1, a, b, c, Source.MESH_SLOPE_MATCH_M)).is_false()


## A generator collision: _data() plus the steep face, both on the ground layer, and the one wall.
func _gen() -> TrackCollisionData:
	return _slope_data([STEEP_IN])


## A package collision: the generator's ground except the faces at [param to_walls] (ground indices), which are
## added to the wall layer as a second standard wall shape.
func _package(gen: TrackCollisionData, to_walls: Array) -> TrackCollisionData:
	var d: TrackCollisionData = TrackCollisionData.new()
	var extra: PackedVector3Array = PackedVector3Array()
	for t in gen.surface_of_face.size():
		var f: PackedVector3Array = gen.ground_faces.slice(t * 3, t * 3 + 3)
		if t in to_walls:
			extra.append_array(f)
		else:
			d.ground_faces.append_array(f)
			d.surface_of_face.append(gen.surface_of_face[t])
	d.wall_faces = gen.wall_faces.duplicate()
	d.wall_attr_ids = gen.wall_attr_ids.duplicate()
	if not extra.is_empty():
		d.wall_faces.append(extra)
		d.wall_attr_ids.append(WALL_ID)
	return d


func _compare_line(gen: TrackCollisionData, data: TrackCollisionData, source: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	Compare.compare_collision_vs_generator(gen, data, source, lines, {})
	assert_int(lines.size()).is_equal(1)
	return lines[0]


func _moved_source() -> Dictionary:
	return {"slope_walls": [{"surface": "road", "wall": "standard", "ground_index": 1, "tri": _nine(STEEP_IN)}]}


func test_compare_accepts_exactly_the_listed_moved_face() -> void:
	var gen: TrackCollisionData = _gen()
	var line: String = _compare_line(gen, _package(gen, [1]), _moved_source())
	assert_str(line).starts_with("PASS compare.collision_vs_generator the generator bake's 3 triangles (ground 2, walls 1) == the package's 3 ground + wall triangles + 0 Visual vertical faces")
	assert_str(line).contains("; 0 unmatched, 0 generator triangles left over; 1 generator ground faces expected on the wall layer")


func test_compare_fails_a_moved_face_the_blend_source_does_not_list() -> void:
	var gen: TrackCollisionData = _gen()
	assert_str(_compare_line(gen, _package(gen, [1]), {})).starts_with("FAIL compare.collision_vs_generator")


func test_compare_fails_a_planted_extra_moved_face_beside_the_listed_one() -> void:
	# Arrange: the package also moves the flat ground triangle 0, which slope_walls does not list.
	var gen: TrackCollisionData = _gen()
	# Act
	var line: String = _compare_line(gen, _package(gen, [0, 1]), _moved_source())
	# Assert
	assert_str(line).starts_with("FAIL compare.collision_vs_generator")
	assert_str(line).contains("1 unmatched")


func test_compare_fails_a_listed_face_the_package_left_on_the_ground() -> void:
	var gen: TrackCollisionData = _gen()
	assert_str(_compare_line(gen, _package(gen, []), _moved_source())).starts_with("FAIL compare.collision_vs_generator")


func test_compare_fails_a_listed_face_that_is_not_a_generator_ground_face() -> void:
	var gen: TrackCollisionData = _gen()
	var source: Dictionary = {"slope_walls": [{"surface": "road", "wall": "standard", "ground_index": 9, "tri": _nine(KERB)}]}
	var line: String = _compare_line(gen, _package(gen, []), source)
	assert_str(line).starts_with("FAIL compare.collision_vs_generator")
	assert_str(line).contains("is not a generator ground face")
