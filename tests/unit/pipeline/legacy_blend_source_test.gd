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
