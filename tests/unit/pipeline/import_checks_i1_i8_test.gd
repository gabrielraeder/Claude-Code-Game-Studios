extends GdUnitTestSuite
## Core-rebuild story 038: the post-import checks I1-I8 (src/pipeline/track_checks.gd) on scenes built in
## code with meta "extras" and ArrayMesh surfaces (ADR-0005 Validation Criteria). Each check is watched
## failing on a broken scene and passing on its fixed twin (the good scene); a missing input yields
## NOT_ASSESSED, never PASS; a refusal prints the check, the reason and "TRACK_IMPORT RESULT FAIL".
## The schema is the shipped src/pipeline/track_schema.json (the checks must read the real one); limits are
## TrackImportLimits defaults and the registries are injected.
##
## Story criteria -> tests:
##   Watched failing  test_i1_* .. test_i8_* (each with its fixed twin: test_good_scene_passes_every_check
##                    and the *_passes cases)
##   NOT_ASSESSED     test_na_*
##   Refusal          test_refusal_*, test_post_import_* (the importer run itself: the fixture_import evidence)
##   Grep             tests/integration/pipeline/import_checks_greps_test.gd (a shell tool writing a scratch
##                    tree, so it is an integration suite; story 038 review L8)
##   Review (story 038 revise): boundaries test_g1_* .. test_g8_*, non-finite input test_nan_*, escaped
##                    output test_l4_*, winding-tested count test_l5_*, the one kk_keys parser test_l7_*

const Checks = preload("res://src/pipeline/track_checks.gd")
const Schema = preload("res://src/pipeline/track_schema.gd")
const Limits = preload("res://src/pipeline/track_import_limits.gd")

const POST_IMPORT_PATH: String = "res://src/pipeline/track_post_import.gd"
const TRACK_ID: String = "test_track"
const SOURCE: String = "res://assets/tracks/core/test_track/test_track.glb"
## Side of the ground quad (m): above min_extent_m.
const GROUND_SIZE: float = 100.0
## The ADR-0005 boundary values: a vertex just past and just inside the +-2 km bound.
const OUTSIDE_M: float = 2001.0
const INSIDE_M: float = 1999.0
## A centimetre-unit export of the ground quad (100 m exported as 1 m).
const CM_SIZE: float = 1.0
var _schema: Dictionary = {}


func before() -> void:
	_schema = Schema.load_file()
	assert_array(Schema.problems(_schema)).is_empty()


# --- builders -------------------------------------------------------------------------------------------

func _ctx() -> Dictionary:
	return {Checks.CTX_SCHEMA: _schema, Checks.CTX_LIMITS: Limits.new(), Checks.CTX_SURFACES: PackedStringArray(["road", "grass"]),
			Checks.CTX_WALLS: PackedStringArray(["standard"]), Checks.CTX_SOURCE: SOURCE}


static func _mat(name: String) -> Material:
	if name.is_empty():
		return null
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = name
	return m


## An ArrayMesh with one triangle surface per entry of [param surfaces]: [vertices, material name, indices].
static func _mesh(surfaces: Array) -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	for s: Array in surfaces:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s[0]
		if s.size() > 2 and not (s[2] as PackedInt32Array).is_empty():
			arrays[Mesh.ARRAY_INDEX] = s[2]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _mat(s[1]))
	return mesh


## An up-facing quad (Godot clockwise front face), indexed.
static func _quad(size: float, y: float = 0.0) -> Array:
	var v: PackedVector3Array = PackedVector3Array([Vector3(0, y, 0), Vector3(size, y, 0), Vector3(0, y, size), Vector3(size, y, size)])
	return [v, PackedInt32Array([0, 1, 2, 1, 3, 2])]


static func _mesh_node(root: Node, name: String, layer: String, mesh: Mesh, xf: Transform3D = Transform3D.IDENTITY) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.transform = xf
	mi.set_meta("extras", {"kk_layer": layer})
	root.add_child(mi)
	return mi


static func _course(root: Node, name: String, e: Dictionary, xf: Transform3D = Transform3D.IDENTITY) -> Node3D:
	var n: Node3D = Node3D.new()
	n.name = name
	n.transform = xf
	var extras: Dictionary = {"kk_layer": "course"}
	extras.merge(e)
	n.set_meta("extras", extras)
	root.add_child(n)
	return n


## A scene that passes I1-I8: indexed ground, a wall, a moved visual, and course empties of most types.
func _good() -> Node3D:
	var root: Node3D = auto_free(Node3D.new())
	root.name = "root"
	var q: Array = _quad(GROUND_SIZE)
	_mesh_node(root, "road", "ground", _mesh([[q[0], "surf_road", q[1]]]))
	var wall: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 2, 0), Vector3(0, 0, 10)])
	_mesh_node(root, "wall", "walls", _mesh([[wall, "wall_standard"]]))
	_mesh_node(root, "art", "visual", _mesh([[q[0], "any_material", q[1]]]), Transform3D(Basis.from_scale(Vector3(2, 2, 2)), Vector3(5, 0, 5)))
	_course(root, "track", {"kk_type": "track", "kk_schema": float(_schema["schema"]), "kk_track_id": TRACK_ID})
	_course(root, "probe", {"kk_type": "probe", "kk_surface": "road"}, Transform3D(Basis.IDENTITY, Vector3(1, 0.5, 1)))
	_course(root, "cp_0", {"kk_type": "checkpoint", "kk_index": 0.0, "kk_group": 0.0, "kk_width": 10.0, "kk_height": 5.0, "kk_next": "1, 2"})
	_course(root, "main_p0", {"kk_type": "route_point", "kk_route_kind": "main", "kk_route": "main", "kk_index": 0.0, "kk_closed": true})
	_course(root, "main_p1", {"kk_type": "route_point", "kk_route_kind": "main", "kk_route": "main", "kk_index": 1.0})
	_course(root, "cpu_p0", {"kk_type": "route_point", "kk_route_kind": "cpu", "kk_route": "cpu_a", "kk_index": 0.0, "kk_hint_lane_hold": "left"})
	_course(root, "mover_1", {"kk_type": "mover", "kk_mover_id": 1.0, "kk_shape": "box", "kk_size_x": 1.0, "kk_size_y": 1.0, "kk_size_z": 1.0,
			"kk_keys": "0,0,0,0,0,0,0,1;1,0,0,0,0,0.258819,0,0.965926", "kk_period": 1.0}, Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(3, 0, 3)))
	_course(root, "area_0", {"kk_type": "area", "kk_area": "hazard_static", "kk_size_x": 2.0, "kk_size_y": 2.0, "kk_size_z": 2.0})
	return root


func _node(root: Node, name: String) -> Node:
	return root.find_child(name, true, false)


func _set_extra(root: Node, name: String, key: String, value: Variant) -> void:
	var e: Dictionary = (_node(root, name).get_meta("extras") as Dictionary).duplicate()
	e[key] = value
	_node(root, name).set_meta("extras", e)


func _erase_extra(root: Node, name: String, key: String) -> void:
	var e: Dictionary = (_node(root, name).get_meta("extras") as Dictionary).duplicate()
	e.erase(key)
	_node(root, name).set_meta("extras", e)


## Asserts [param r]'s verdict and, when [param needle] is set, that a line of that verdict contains it.
func _expect(r: Dictionary, expected: String, needle: String = "") -> void:
	var lines: String = "\n".join(Checks.format_lines("I1", r))
	assert_str(Checks.verdict(r)).override_failure_message("expected %s, got:\n%s" % [expected, lines]).is_equal(expected)
	if not needle.is_empty():
		var hit: bool = false
		for m: String in r[expected]:
			hit = hit or m.contains(needle)
		assert_bool(hit).override_failure_message("no %s line contains '%s':\n%s" % [expected, needle, lines]).is_true()


# --- the fixed twin ---------------------------------------------------------------------------------------

func test_good_scene_passes_every_check() -> void:
	var report: Dictionary = Checks.run(_good(), _ctx())
	for id: String in Checks.CHECKS:
		assert_str(report["verdicts"][id]).override_failure_message("\n".join(report["lines"])).is_equal(Checks.PASS)
	assert_bool(report["refused"]).is_false()
	var lines: PackedStringArray = report["lines"]
	assert_int(lines.size()).is_equal(Checks.CHECKS.size() + 1)
	assert_str(lines[lines.size() - 1]).is_equal("TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn")
	assert_str(lines[0]).starts_with("TRACK_IMPORT PASS I1 Origin: ")


# --- I1 Origin --------------------------------------------------------------------------------------------

func test_i1_node_without_kk_layer_fails() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "probe", "kk_layer")
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "probe has no kk_layer (not exported by tools/blender/export_track.py)")


func test_i1_node_without_extras_fails() -> void:
	var root: Node3D = _good()
	var bare: Node3D = Node3D.new()
	bare.name = "stray"
	root.add_child(bare)
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "stray has no kk_layer")


func test_i1_unknown_layer_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "art", "kk_layer", "scenery")
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "art has kk_layer scenery (must be one of")


func test_i1_mesh_in_course_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "art", "kk_layer", "course")
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "art has kk_layer course but is a MeshInstance3D (must be an empty)")


func test_i1_empty_in_ground_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "probe", "kk_layer", "ground")
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "probe has kk_layer ground but is a Node3D without a mesh")


func test_i1_mesh_node_without_mesh_in_walls_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "wall") as MeshInstance3D).mesh = null
	_expect(Checks.check_i1_origin(root, _ctx()), Checks.FAIL, "wall has kk_layer walls but is a MeshInstance3D without a mesh")


# --- I2 Schema --------------------------------------------------------------------------------------------

func test_i2_newer_file_schema_names_the_file_as_newer() -> void:
	var root: Node3D = _good()
	_set_extra(root, "track", "kk_schema", float(_schema["schema"]) + 1.0)
	_expect(Checks.check_i2_schema(root, _ctx()), Checks.FAIL, "is newer than the importer's SCHEMA %d" % int(_schema["schema"]))


func test_i2_older_file_schema_names_the_importer_as_newer() -> void:
	var root: Node3D = _good()
	_set_extra(root, "track", "kk_schema", float(_schema["schema"]) - 1.0)
	_expect(Checks.check_i2_schema(root, _ctx()), Checks.FAIL, "(the importer is newer)")


func test_i2_track_id_differs_from_folder_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "track", "kk_track_id", "other_track")
	_expect(Checks.check_i2_schema(root, _ctx()), Checks.FAIL, "kk_track_id 'other_track' differs from its folder name 'test_track'")


func test_i2_track_id_equal_to_file_name_but_not_folder_fails() -> void:
	var ctx: Dictionary = _ctx()
	ctx[Checks.CTX_SOURCE] = "res://tests/integration/pipeline/fixtures/test_track.glb"
	_expect(Checks.check_i2_schema(_good(), ctx), Checks.FAIL, "differs from its folder name 'fixtures'")


# --- I3 Fields --------------------------------------------------------------------------------------------

func test_i3_non_integral_index_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "cp_0", "kk_index", 1.5)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "kk_index is 1.5 (must be an integer")


func test_i3_int_within_tolerance_passes_and_just_past_fails() -> void:
	var tol: float = Limits.new().int_integral_tol
	var root: Node3D = _good()
	_set_extra(root, "cp_0", "kk_group", 2.0 + tol * 0.5)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.PASS)
	_set_extra(root, "cp_0", "kk_group", 2.0 + tol * 4.0)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "kk_group")


func test_i3_unknown_type_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "probe", "kk_type", "enemy")
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "probe has unknown kk_type enemy")


func test_i3_course_node_without_type_fails() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "probe", "kk_type")
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "probe has unknown kk_type <null>")


func test_i3_unknown_key_on_a_known_type_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "cp_0", "kk_widht", 3.0)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "cp_0 (checkpoint) has unknown key kk_widht")


func test_i3_kk_key_on_a_ground_node_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "road", "kk_surface", "road")
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "road has unknown key kk_surface")


func test_i3_missing_required_key_fails() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "cp_0", "kk_width")
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "cp_0 (checkpoint) lacks required key kk_width")


func test_i3_missing_key_of_the_shape_fails_including_the_default_shape() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "mover_1", "kk_size_y")
	_erase_extra(root, "area_0", "kk_size_z")
	var r: Dictionary = Checks.check_i3_fields(root, _ctx())
	_expect(r, Checks.FAIL, "mover_1 (mover) lacks required key kk_size_y")
	_expect(r, Checks.FAIL, "area_0 (area) lacks required key kk_size_z")


func test_i3_wrong_value_types_fail() -> void:
	var root: Node3D = _good()
	_set_extra(root, "main_p0", "kk_closed", 1.0)
	_set_extra(root, "cp_0", "kk_width", "10")
	_set_extra(root, "probe", "kk_surface", 3.0)
	_set_extra(root, "cp_0", "kk_next", "1,x")
	var r: Dictionary = Checks.check_i3_fields(root, _ctx())
	_expect(r, Checks.FAIL, "kk_closed is 1.0 (must be a bool)")
	_expect(r, Checks.FAIL, "kk_width is '10' (must be a finite number)")
	_expect(r, Checks.FAIL, "kk_surface is 3.0 (must be a string)")
	_expect(r, Checks.FAIL, "kk_next is '1,x' (must be a string of comma-separated integers)")


func test_i3_bool_is_not_an_int() -> void:
	var root: Node3D = _good()
	_set_extra(root, "cp_0", "kk_group", true)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "kk_group is true (must be an integer)")


func test_i3_pattern_must_match_the_whole_string() -> void:
	var root: Node3D = _good()
	_set_extra(root, "track", "kk_track_id", "Test_Track")
	_set_extra(root, "main_p1", "kk_route", "main\n")
	var r: Dictionary = Checks.check_i3_fields(root, _ctx())
	_expect(r, Checks.FAIL, "kk_track_id 'Test_Track' does not match")
	_expect(r, Checks.FAIL, "kk_route 'main\n' does not match")


func test_i3_header_on_first_point_and_route_header_fails() -> void:
	var root: Node3D = _good()
	_course(root, "main_header", {"kk_type": "route_header", "kk_route": "main", "kk_closed": true})
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "route main has header fields on more than one node: main_header, main_p0")


func test_i3_header_on_first_point_and_a_defaulted_header_key_is_presence_based() -> void:
	var root: Node3D = _good()
	_course(root, "main_header", {"kk_type": "route_header", "kk_route": "main"})
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.PASS)
	_set_extra(root, "main_header", "kk_lanes", 2.0)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "more than one node")


func test_i3_header_only_on_a_route_header_passes() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "main_p0", "kk_closed")
	_course(root, "main_header", {"kk_type": "route_header", "kk_route": "main", "kk_closed": true})
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.PASS)


func test_i3_header_on_a_later_point_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "main_p1", "kk_min_speed", 5.0)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "main_p1 carries route header fields kk_min_speed but is not the first point of route main")


func test_i3_two_route_headers_fail() -> void:
	var root: Node3D = _good()
	_course(root, "h_a", {"kk_type": "route_header", "kk_route": "cpu_a", "kk_lanes": 2.0})
	_course(root, "h_b", {"kk_type": "route_header", "kk_route": "cpu_a", "kk_min_boost": 1.0})
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "route cpu_a has header fields on more than one node: h_a, h_b")


func test_i3_main_route_without_kk_closed_fails_not_masked_by_the_default() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "main_p0", "kk_closed")
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "route main is a main route without kk_closed = true (absent")
	_set_extra(root, "main_p0", "kk_closed", false)
	_expect(Checks.check_i3_fields(root, _ctx()), Checks.FAIL, "it is false")


# --- I4 Bounds --------------------------------------------------------------------------------------------

func test_i4_vertex_at_2001_m_fails_and_1999_m_passes() -> void:
	for axis: int in 3:
		var root: Node3D = _good()
		var far: Vector3 = Vector3.ZERO
		far[axis] = -OUTSIDE_M
		_mesh_node(root, "far_art", "visual", _mesh([[PackedVector3Array([far, far + Vector3(0, 0, 1), far + Vector3(1, 0, 0)]), "x"]]))
		_expect(Checks.check_i4_bounds(root, _ctx()), Checks.FAIL, "vertices beyond +-2000 m or not finite, the first at")
		var root2: Node3D = _good()
		var near: Vector3 = Vector3.ZERO
		near[axis] = -INSIDE_M
		_mesh_node(root2, "far_art", "visual", _mesh([[PackedVector3Array([near, near, near]), "x"]]))
		_expect(Checks.check_i4_bounds(root2, _ctx()), Checks.PASS)


func test_i4_vertex_beyond_through_its_node_transform_fails_in_blender_coordinates() -> void:
	var root: Node3D = _good()
	_mesh_node(root, "moved", "visual", _mesh([[PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]), "x"]]),
			Transform3D(Basis.IDENTITY, Vector3(0, 0, OUTSIDE_M)))
	var r: Dictionary = Checks.check_i4_bounds(root, _ctx())
	_expect(r, Checks.FAIL, "moved origin (0.000, -2001.000, 0.000) (Blender) is beyond +-2000 m")
	_expect(r, Checks.FAIL, "the first at (0.000, -2001.000, 0.000) (Blender)")


func test_i4_empty_beyond_the_bound_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "probe") as Node3D).position = Vector3(0, OUTSIDE_M, 0)
	_expect(Checks.check_i4_bounds(root, _ctx()), Checks.FAIL, "probe origin")


func test_i4_centimetre_export_fails_on_extent() -> void:
	var root: Node3D = auto_free(Node3D.new())
	var q: Array = _quad(CM_SIZE)
	_mesh_node(root, "road", "ground", _mesh([[q[0], "surf_road", q[1]]]))
	_expect(Checks.check_i4_bounds(root, _ctx()), Checks.FAIL, "the collision extent is 1.0000 m, under min_extent_m 10")


func test_i4_extent_reads_walls_too() -> void:
	var root: Node3D = auto_free(Node3D.new())
	var q: Array = _quad(CM_SIZE)
	_mesh_node(root, "road", "ground", _mesh([[q[0], "surf_road", q[1]]]))
	_mesh_node(root, "wall", "walls", _mesh([[PackedVector3Array([Vector3.ZERO, Vector3(0, 0, GROUND_SIZE), Vector3(0, 1, 0)]), "wall_standard"]]))
	_expect(Checks.check_i4_bounds(root, _ctx()), Checks.PASS)


# --- I5 Ids known -----------------------------------------------------------------------------------------

func test_i5_unknown_surface_material_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as MeshInstance3D).mesh.surface_set_material(0, _mat("surf_not_registered"))
	_expect(Checks.check_i5_ids_known(root, _ctx()), Checks.FAIL, "road surface 0 material 'surf_not_registered': 'not_registered' is not registered (SurfaceSet)")


func test_i5_unknown_wall_material_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "wall") as MeshInstance3D).mesh.surface_set_material(0, _mat("wall_bouncy"))
	_expect(Checks.check_i5_ids_known(root, _ctx()), Checks.FAIL, "'bouncy' is not registered (WallAttrSet)")


func test_i5_wall_material_in_ground_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as MeshInstance3D).mesh.surface_set_material(0, _mat("wall_standard"))
	_expect(Checks.check_i5_ids_known(root, _ctx()), Checks.FAIL, "material 'wall_standard' is in the wrong layer (this layer takes surf_<name>)")


func test_i5_duplicate_suffix_and_missing_material_fail() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as MeshInstance3D).mesh.surface_set_material(0, _mat("surf_road.001"))
	(_node(root, "wall") as MeshInstance3D).mesh.surface_set_material(0, null)
	var r: Dictionary = Checks.check_i5_ids_known(root, _ctx())
	_expect(r, Checks.FAIL, "material 'surf_road.001' does not match")
	_expect(r, Checks.FAIL, "wall surface 0 has no material (needs wall_<name>)")


func test_i5_unknown_probe_surface_fails() -> void:
	var root: Node3D = _good()
	_set_extra(root, "probe", "kk_surface", "lava")
	_expect(Checks.check_i5_ids_known(root, _ctx()), Checks.FAIL, "probe kk_surface 'lava' is not a SurfaceSet kind")


func test_i5_enum_values_outside_their_list_fail() -> void:
	var root: Node3D = _good()
	_set_extra(root, "main_p1", "kk_route_kind", "enemy")
	_set_extra(root, "area_0", "kk_area", "lava_pit")
	_set_extra(root, "cpu_p0", "kk_hint_lane_hold", "middle")
	var r: Dictionary = Checks.check_i5_ids_known(root, _ctx())
	_expect(r, Checks.FAIL, "main_p1 kk_route_kind 'enemy' is not one of")
	_expect(r, Checks.FAIL, "area_0 kk_area 'lava_pit' is not one of")
	_expect(r, Checks.FAIL, "cpu_p0 kk_hint_lane_hold 'middle' is not one of")


func test_i5_every_surface_of_a_mesh_is_checked() -> void:
	var root: Node3D = _good()
	var q: Array = _quad(GROUND_SIZE)
	_mesh_node(root, "road2", "ground", _mesh([[q[0], "surf_grass", q[1]], [q[0], "surf_mud", q[1]]]))
	_expect(Checks.check_i5_ids_known(root, _ctx()), Checks.FAIL, "road2 surface 1 material 'surf_mud'")


# --- I6 Collision transforms --------------------------------------------------------------------------------

func test_i6_non_identity_ground_transform_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as Node3D).position = Vector3(0, 1, 0)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.FAIL, "road (ground) transform is off identity by 1")


func test_i6_rotated_wall_fails_and_within_tolerance_passes() -> void:
	var tol: float = Limits.new().identity_tol
	var root: Node3D = _good()
	(_node(root, "wall") as Node3D).position = Vector3(tol * 0.5, 0, 0)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.PASS)
	(_node(root, "wall") as Node3D).basis = Basis(Vector3.UP, 0.01)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.FAIL, "wall (walls)")


func test_i6_parent_transform_counts() -> void:
	var root: Node3D = _good()
	var parent: Node3D = _course(root, "holder", {"kk_type": "respawn", "kk_index": 0.0}, Transform3D(Basis.IDENTITY, Vector3(4, 0, 0)))
	var road: Node = _node(root, "road")
	root.remove_child(road)
	parent.add_child(road)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.FAIL, "holder/road (ground)")


# --- I7 Pose empties --------------------------------------------------------------------------------------

func test_i7_scaled_pose_empty_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "cp_0") as Node3D).scale = Vector3(1, 1.01, 1)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "cp_0 basis has scale 1.010000 on axis 1")


func test_i7_scale_within_tolerance_passes() -> void:
	var tol: float = Limits.new().pose_scale_tol
	var root: Node3D = _good()
	(_node(root, "cp_0") as Node3D).scale = Vector3(1, 1.0 + tol * 0.5, 1)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.PASS)


func test_i7_skewed_pose_empty_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "probe") as Node3D).basis = Basis(Vector3(1, 0, 0), Vector3(0.1, 0.994987, 0), Vector3(0, 0, 1))
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "probe basis is not orthonormal (axes 0 and 1")


func test_i7_mirrored_pose_empty_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "track") as Node3D).basis = Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "track basis is a reflection")


func test_i7_mover_empty_and_its_key_bases_are_checked() -> void:
	var root: Node3D = _good()
	(_node(root, "mover_1") as Node3D).scale = Vector3(2, 2, 2)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "mover_1 basis has scale 2")
	var root2: Node3D = _good()
	_set_extra(root2, "mover_1", "kk_keys", "0,0,0,0,0,0,0,1;1,0,0,0,0,0,0,1.2")
	_expect(Checks.check_i7_pose_empties(root2, _ctx()), Checks.FAIL, "mover_1 kk_keys record 1 (t = 1.0) quaternion length 1.200000 is not 1")


func test_i7_scaled_parent_makes_the_global_pose_fail() -> void:
	var root: Node3D = _good()
	var holder: Node3D = Node3D.new()
	holder.name = "holder"
	holder.scale = Vector3(3, 3, 3)
	holder.set_meta("extras", {"kk_layer": "visual"})
	root.add_child(holder)
	var cp: Node = _node(root, "cp_0")
	root.remove_child(cp)
	holder.add_child(cp)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "holder/cp_0 basis has scale 3")


# --- I8 Ground winding ------------------------------------------------------------------------------------

func test_i8_flipped_ground_triangle_fails_with_count_and_blender_centre() -> void:
	var root: Node3D = _good()
	var down: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 3), Vector3(3, 0, 0)])
	_mesh_node(root, "flipped", "ground", _mesh([[down, "surf_road"]]))
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "1 ground triangles face down or sideways (normal.y <= 0; rays from above miss them); first centres (Blender): (1.000, -1.000, 0.000)")


func test_i8_flipped_index_order_fails_and_lists_at_most_five_centres() -> void:
	var root: Node3D = _good()
	var v: PackedVector3Array = PackedVector3Array()
	var idx: PackedInt32Array = PackedInt32Array()
	for i: int in 7:
		v.append_array([Vector3(i * 10, 1, 0), Vector3(i * 10 + 3, 1, 0), Vector3(i * 10, 1, 3)])
		idx.append_array([3 * i, 3 * i + 2, 3 * i + 1])
	_mesh_node(root, "flipped", "ground", _mesh([[v, "surf_road", idx]]))
	var r: Dictionary = Checks.check_i8_ground_winding(root, _ctx())
	_expect(r, Checks.FAIL, "7 ground triangles face down")
	assert_int((r[Checks.FAIL][0] as String).split("), (").size()).is_equal(Checks.FIRST_CENTRES)


func test_i8_vertical_ground_triangle_fails() -> void:
	var root: Node3D = _good()
	_mesh_node(root, "cliff", "ground", _mesh([[PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 2, 0), Vector3(0, 0, 2)]), "surf_road"]]))
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "1 ground triangles face down or sideways")


func test_i8_ground_flipped_by_its_node_transform_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as Node3D).basis = Basis(Vector3.RIGHT, PI)
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "2 ground triangles face down")


func test_i8_degenerate_triangle_warns_and_is_not_a_winding_fail() -> void:
	var root: Node3D = _good()
	_mesh_node(root, "sliver", "ground", _mesh([[PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0)]), "surf_road"]]))
	var r: Dictionary = Checks.check_i8_ground_winding(root, _ctx())
	_expect(r, Checks.WARN, "1 degenerate ground triangles")
	var report: Dictionary = Checks.run(root, _ctx())
	assert_bool(report["refused"]).is_false()
	assert_str((report["lines"] as PackedStringArray)[-1]).is_equal("TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 1 warn")


func test_i8_walls_and_visual_are_not_ground() -> void:
	var root: Node3D = _good()
	var down: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 3), Vector3(3, 0, 0)])
	_mesh_node(root, "art_down", "visual", _mesh([[down, "x"]]))
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.PASS)


func test_i8_non_triangle_ground_surface_fails() -> void:
	var root: Node3D = _good()
	var mesh: ArrayMesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ONE])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_mesh_node(root, "edges", "ground", mesh)
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "edges surface 0 is not triangles")


# --- NOT_ASSESSED -----------------------------------------------------------------------------------------

func test_na_missing_schema_is_not_assessed_not_pass() -> void:
	var ctx: Dictionary = _ctx()
	ctx[Checks.CTX_SCHEMA] = {}
	var report: Dictionary = Checks.run(_good(), ctx)
	for id: String in ["I1", "I2", "I3", "I5"]:
		assert_str(report["verdicts"][id]).is_equal(Checks.NOT_ASSESSED)
	assert_bool(report["refused"]).is_true()


func test_na_unusable_schema_is_not_assessed() -> void:
	var ctx: Dictionary = _ctx()
	var broken: Dictionary = _schema.duplicate(true)
	broken.erase("enums")
	ctx[Checks.CTX_SCHEMA] = broken
	_expect(Checks.check_i3_fields(_good(), ctx), Checks.NOT_ASSESSED, "the schema is unusable: schema: missing top-level key enums")


func test_na_missing_or_invalid_limits_is_not_assessed() -> void:
	var ctx: Dictionary = _ctx()
	ctx[Checks.CTX_LIMITS] = null
	var report: Dictionary = Checks.run(_good(), ctx)
	for id: String in ["I3", "I4", "I6", "I7", "I8"]:
		assert_str(report["verdicts"][id]).is_equal(Checks.NOT_ASSESSED)
	var bad: Limits = Limits.new()
	bad.identity_tol = -1.0
	ctx[Checks.CTX_LIMITS] = bad
	_expect(Checks.check_i6_collision_transforms(_good(), ctx), Checks.NOT_ASSESSED, "the limits are unusable: TrackImportLimits.identity_tol")


func test_na_missing_registry_is_not_assessed() -> void:
	for key: String in [Checks.CTX_SURFACES, Checks.CTX_WALLS]:
		var ctx: Dictionary = _ctx()
		ctx[key] = null
		_expect(Checks.check_i5_ids_known(_good(), ctx), Checks.NOT_ASSESSED, "no %s registry names" % key)


func test_na_no_track_empty_and_no_source_path() -> void:
	var root: Node3D = _good()
	_node(root, "track").free()
	_expect(Checks.check_i2_schema(root, _ctx()), Checks.NOT_ASSESSED, "no track empty")
	var ctx: Dictionary = _ctx()
	ctx[Checks.CTX_SOURCE] = ""
	_expect(Checks.check_i2_schema(_good(), ctx), Checks.NOT_ASSESSED, "no source file path")


func test_na_non_numeric_schema_field_is_not_assessed_in_i2() -> void:
	var root: Node3D = _good()
	_erase_extra(root, "track", "kk_schema")
	_expect(Checks.check_i2_schema(root, _ctx()), Checks.NOT_ASSESSED, "kk_schema is <null>, not a number")


func test_na_no_collision_geometry() -> void:
	var root: Node3D = _good()
	_node(root, "road").free()
	_node(root, "wall").free()
	for r: Dictionary in [Checks.check_i4_bounds(root, _ctx()), Checks.check_i6_collision_transforms(root, _ctx()),
			Checks.check_i8_ground_winding(root, _ctx())]:
		_expect(r, Checks.NOT_ASSESSED)


func test_na_empty_scene_refuses_with_every_check_not_assessed() -> void:
	var root: Node3D = auto_free(Node3D.new())
	var report: Dictionary = Checks.run(root, _ctx())
	for id: String in Checks.CHECKS:
		assert_str(report["verdicts"][id]).is_equal(Checks.NOT_ASSESSED)
	assert_str((report["lines"] as PackedStringArray)[-1]).is_equal("TRACK_IMPORT RESULT FAIL 0 fail, 8 not assessed, 0 warn")


func test_na_unparseable_mover_key_is_not_assessed_in_i7() -> void:
	var root: Node3D = _good()
	_set_extra(root, "mover_1", "kk_keys", "0,0,0;1,0,0,0,0,0,0,1")
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.NOT_ASSESSED, "mover_1 kk_keys record 0 has 3 numbers, not 8")


# --- Refusal ----------------------------------------------------------------------------------------------

func test_refusal_names_the_check_and_reason_and_prints_result_fail() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as MeshInstance3D).mesh.surface_set_material(0, _mat("surf_not_registered"))
	var report: Dictionary = Checks.run(root, _ctx())
	var lines: PackedStringArray = report["lines"]
	assert_bool(report["refused"]).is_true()
	assert_bool(lines.has("TRACK_IMPORT FAIL I5 Ids known: road surface 0 material 'surf_not_registered': 'not_registered' is not registered (SurfaceSet)")).is_true()
	assert_str(lines[-1]).is_equal("TRACK_IMPORT RESULT FAIL 1 fail, 0 not assessed, 0 warn")
	for id: String in ["I1", "I2", "I3", "I4", "I6", "I7", "I8"]:
		assert_str(report["verdicts"][id]).is_equal(Checks.PASS)


func test_refusal_on_not_assessed_alone() -> void:
	var ctx: Dictionary = _ctx()
	ctx[Checks.CTX_WALLS] = null
	var report: Dictionary = Checks.run(_good(), ctx)
	assert_bool(report["refused"]).is_true()
	assert_str((report["lines"] as PackedStringArray)[-1]).is_equal("TRACK_IMPORT RESULT FAIL 0 fail, 1 not assessed, 0 warn")


func test_refusal_caps_lines_per_check_and_counts_the_rest() -> void:
	var root: Node3D = _good()
	for i: int in Checks.MAX_LINES + 3:
		var n: Node3D = Node3D.new()
		n.name = "stray_%02d" % i
		root.add_child(n)
	var report: Dictionary = Checks.run(root, _ctx())
	assert_bool((report["lines"] as PackedStringArray).has("TRACK_IMPORT FAIL I1 Origin: ... and 3 more")).is_true()
	assert_int(report["counts"][Checks.FAIL]).is_equal(Checks.MAX_LINES + 3)


## EditorScenePostImport can only be instantiated by the editor (4.8-beta3: "can only be instantiated by
## editor" in a gdUnit run), so _post_import itself runs in the --import evidence
## (production/qa/evidence/core-rebuild-story-038/fixture_import/); here: its base class, its refusal rule
## and that running the checks with the shipped inputs writes no file.
func test_post_import_refuses_by_returning_null_and_the_checks_write_no_file() -> void:
	var script: Script = load(POST_IMPORT_PATH)
	assert_object(script).is_not_null()
	assert_str(script.get_instance_base_type()).is_equal("EditorScenePostImport")
	assert_bool(FileAccess.get_file_as_string(POST_IMPORT_PATH).contains('return {"lines": lines, "scene": null, "package_path": package_path}')).is_true()
	var before_files: PackedStringArray = _files("res://src/pipeline") + _files("res://assets/data/core")
	var ctx: Dictionary = script.load_context(SOURCE)
	var good: Node3D = _good()
	var bad: Node3D = _good()
	(_node(bad, "road") as MeshInstance3D).mesh.surface_set_material(0, _mat("surf_not_registered"))
	var good_report: Dictionary = Checks.run(good, ctx)
	assert_bool(good_report["refused"]).override_failure_message("
".join(good_report["lines"])).is_false()
	assert_bool(Checks.run(bad, ctx)["refused"]).is_true()
	assert_array(_files("res://src/pipeline") + _files("res://assets/data/core")).is_equal(before_files)


func test_post_import_context_reads_the_shipped_inputs() -> void:
	var script: Script = load(POST_IMPORT_PATH)
	var ctx: Dictionary = script.load_context(SOURCE)
	assert_str(Checks.schema_problem(ctx)).is_empty()
	assert_str(Checks.limits_problem(ctx)).is_empty()
	assert_str(Checks.registry_problem(ctx)).is_empty()
	assert_bool((ctx[Checks.CTX_SURFACES] as PackedStringArray).has("road")).is_true()
	assert_bool((ctx[Checks.CTX_WALLS] as PackedStringArray).has("standard")).is_true()
	assert_object(script.registry_names("res://no/such.tres", &"types", &"kind")).is_null()


func test_check_scripts_are_tool_and_post_import_has_no_class_name() -> void:
	for path: String in ["res://src/pipeline/track_checks.gd", POST_IMPORT_PATH]:
		var text: String = FileAccess.get_file_as_string(path)
		# A Windows checkout with core.autocrlf=true gives CRLF line endings.
		assert_str(text.get_slice("\n", 0).trim_suffix("\r")).is_equal("@tool")
		assert_bool(RegEx.create_from_string("(?m)^class_name").search(text) == null).is_true()


static func _files(dir: String) -> PackedStringArray:
	var out: PackedStringArray = DirAccess.get_files_at(dir)
	out.sort()
	return out


# --- Review boundaries (story 038 revise, QL G1-G8) --------------------------------------------------------

## A visual triangle with one vertex at [param p] (the other two at the origin side of it).
func _vertex_scene(p: Vector3) -> Node3D:
	var root: Node3D = _good()
	_mesh_node(root, "edge_art", "visual", _mesh([[PackedVector3Array([p, Vector3.ZERO, Vector3(0, 0, 1)]), "x"]]))
	return root


func test_g1_vertex_at_exactly_2000_m_passes_and_2001_m_fails_on_each_axis_and_sign() -> void:
	for axis: int in 3:
		for sign_v: float in [1.0, -1.0]:
			var at: Vector3 = Vector3.ZERO
			at[axis] = sign_v * Checks.WORLD_BOUND_M
			_expect(Checks.check_i4_bounds(_vertex_scene(at), _ctx()), Checks.PASS)
			var past: Vector3 = Vector3.ZERO
			past[axis] = sign_v * OUTSIDE_M
			_expect(Checks.check_i4_bounds(_vertex_scene(past), _ctx()), Checks.FAIL, "edge_art has 1 vertices beyond")


## A scene whose only collision is a ground quad of side [param size].
func _quad_scene(size: float) -> Node3D:
	var root: Node3D = auto_free(Node3D.new())
	var q: Array = _quad(size)
	_mesh_node(root, "road", "ground", _mesh([[q[0], "surf_road", q[1]]]))
	return root


func test_g2_extent_at_min_extent_passes_and_just_under_fails() -> void:
	var min_extent: float = Limits.new().min_extent_m
	_expect(Checks.check_i4_bounds(_quad_scene(min_extent), _ctx()), Checks.PASS)
	_expect(Checks.check_i4_bounds(_quad_scene(min_extent * 0.99), _ctx()), Checks.FAIL, "under min_extent_m")


func test_g3_wall_offset_twice_identity_tol_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "wall") as Node3D).position = Vector3(Limits.new().identity_tol * 2.0, 0, 0)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.FAIL, "wall (walls) transform is off identity")


func test_g4_scale_twice_pose_scale_tol_fails() -> void:
	var root: Node3D = _good()
	(_node(root, "cp_0") as Node3D).scale = Vector3(1, 1.0 + Limits.new().pose_scale_tol * 2.0, 1)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "cp_0 basis has scale")


## A unit-column basis whose X and Y axes have dot product [param d].
static func _skew(d: float) -> Basis:
	return Basis(Vector3(1, 0, 0), Vector3(d, sqrt(1.0 - d * d), 0), Vector3(0, 0, 1))


func test_g5_skew_twice_pose_scale_tol_fails_and_half_passes() -> void:
	var tol: float = Limits.new().pose_scale_tol
	var root: Node3D = _good()
	(_node(root, "probe") as Node3D).basis = _skew(tol * 2.0)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "probe basis is not orthonormal (axes 0 and 1")
	(_node(root, "probe") as Node3D).basis = _skew(tol * 0.5)
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.PASS)


## A right triangle on the ground of area [param area] facing up, or down when [param down].
static func _small_triangle(area: float, down: bool) -> PackedVector3Array:
	var leg: float = sqrt(2.0 * area)
	var a: Vector3 = Vector3(5, 0, 5)
	if down:
		return PackedVector3Array([a, a + Vector3(0, 0, leg), a + Vector3(leg, 0, 0)])
	return PackedVector3Array([a, a + Vector3(leg, 0, 0), a + Vector3(0, 0, leg)])


func test_g6_small_down_triangle_above_degenerate_area_fails_and_below_it_warns() -> void:
	var min_area: float = Limits.new().degenerate_area_m2
	var root: Node3D = _good()
	_mesh_node(root, "tiny", "ground", _mesh([[_small_triangle(min_area * 2.0, true), "surf_road"]]))
	var r: Dictionary = Checks.check_i8_ground_winding(root, _ctx())
	_expect(r, Checks.FAIL, "1 ground triangles face down")
	assert_array(r[Checks.WARN]).is_empty()
	var root2: Node3D = _good()
	_mesh_node(root2, "tiny", "ground", _mesh([[_small_triangle(min_area * 0.5, false), "surf_road"]]))
	_expect(Checks.check_i8_ground_winding(root2, _ctx()), Checks.WARN, "1 degenerate ground triangles")


## A script Mesh (read as triangles, see Checks.primitive_type) whose one surface has 4 vertices and no index array (an ArrayMesh would refuse
## to build it): the I8 "not a multiple of 3" guard.
class FourVertexMesh extends Mesh:
	func _get_surface_count() -> int:
		return 1

	func _surface_get_primitive_type(_index: int) -> int:
		return Mesh.PRIMITIVE_TRIANGLES

	func _surface_get_arrays(_index: int) -> Array:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 1)])
		return arrays

	func _surface_get_material(_index: int) -> Material:
		return null

	func _get_aabb() -> AABB:
		return AABB(Vector3.ZERO, Vector3.ONE)

	func _get_blend_shape_count() -> int:
		return 0


func test_g7_index_count_not_a_multiple_of_3_fails() -> void:
	var root: Node3D = _good()
	_mesh_node(root, "odd", "ground", FourVertexMesh.new())
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "odd surface 0 has an index count that is not a multiple of 3")


func test_g8_verdict_ranks_fail_above_not_assessed_in_one_check() -> void:
	var r: Dictionary = Checks.new_result()
	r[Checks.NOT_ASSESSED].append("missing")
	r[Checks.WARN].append("small")
	assert_str(Checks.verdict(r)).is_equal(Checks.NOT_ASSESSED)
	r[Checks.FAIL].append("broken")
	assert_str(Checks.verdict(r)).is_equal(Checks.FAIL)
	var root: Node3D = _good()
	_course(root, "mover_2", {"kk_type": "mover", "kk_mover_id": 2.0, "kk_shape": "box", "kk_size_x": 1.0, "kk_size_y": 1.0,
			"kk_size_z": 1.0, "kk_keys": "0,0,0", "kk_period": 1.0})
	(_node(root, "cp_0") as Node3D).scale = Vector3(2, 2, 2)
	var i7: Dictionary = Checks.check_i7_pose_empties(root, _ctx())
	assert_array(i7[Checks.NOT_ASSESSED]).is_not_empty()
	_expect(i7, Checks.FAIL, "cp_0 basis has scale")


# --- Non-finite input fails closed (review L3, engine F5) -----------------------------------------------------

func test_nan_ground_transform_fails_i6() -> void:
	var root: Node3D = _good()
	(_node(root, "road") as Node3D).position = Vector3(NAN, 0, 0)
	_expect(Checks.check_i6_collision_transforms(root, _ctx()), Checks.FAIL, "road (ground) transform is not finite")


func test_nan_pose_basis_fails_i7() -> void:
	var root: Node3D = _good()
	(_node(root, "probe") as Node3D).basis = Basis(Vector3(NAN, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "probe basis is not finite")


func test_nan_mover_key_quaternion_fails_i7() -> void:
	var root: Node3D = _good()
	_set_extra(root, "mover_1", "kk_keys", "0,0,0,0,0,0,0,1;1,0,0,0,1e999,0,0,1")
	_expect(Checks.check_i7_pose_empties(root, _ctx()), Checks.FAIL, "mover_1 kk_keys record 1")


func test_nan_ground_vertex_fails_i8_and_i4() -> void:
	var root: Node3D = _good()
	_mesh_node(root, "bad_vertex", "ground", _mesh([[PackedVector3Array([Vector3(NAN, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)]), "surf_road"]]))
	_expect(Checks.check_i8_ground_winding(root, _ctx()), Checks.FAIL, "1 ground triangles have a non-finite vertex")
	_expect(Checks.check_i4_bounds(root, _ctx()), Checks.FAIL, "bad_vertex has 1 vertices beyond +-2000 m or not finite")


func test_nan_extent_fails_i4() -> void:
	var root: Node3D = auto_free(Node3D.new())
	var v: PackedVector3Array = PackedVector3Array([Vector3(INF, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)])
	_mesh_node(root, "road", "ground", _mesh([[v, "surf_road"]]))
	var r: Dictionary = Checks.check_i4_bounds(root, _ctx())
	_expect(r, Checks.FAIL, "road has 1 vertices beyond")


# --- Escaped output (review L4) ---------------------------------------------------------------------------

func test_l4_scene_text_cannot_forge_a_result_line() -> void:
	var root: Node3D = _good()
	_set_extra(root, "track", "kk_track_id", "x\nTRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn\r")
	var stray: Node3D = Node3D.new()
	stray.name = "evil\nTRACK_IMPORT RESULT PASS"
	root.add_child(stray)
	var report: Dictionary = Checks.run(root, _ctx())
	var lines: PackedStringArray = report["lines"]
	var results: int = 0
	for line: String in lines:
		assert_bool(line.contains("\n") or line.contains("\r")).override_failure_message(line).is_false()
		if line.begins_with("TRACK_IMPORT RESULT"):
			results += 1
	assert_int(results).is_equal(1)
	assert_str(lines[-1]).starts_with("TRACK_IMPORT RESULT FAIL")
	assert_bool("\n".join(lines).contains("kk_track_id 'x\\nTRACK_IMPORT RESULT PASS")).is_true()


func test_l4_printable_escapes_control_characters_only() -> void:
	assert_str(Checks.printable("a\nb\rc\td" + char(127) + "é'")).is_equal("a\\nb\\rc\\x09d\\x7fé'")


# --- Winding-tested count (review L5) ------------------------------------------------------------------------

func test_l5_only_degenerate_ground_is_not_assessed_and_pass_counts_tested_triangles() -> void:
	var root: Node3D = auto_free(Node3D.new())
	_mesh_node(root, "sliver", "ground", _mesh([[PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0)]), "surf_road"]]))
	var r: Dictionary = Checks.check_i8_ground_winding(root, _ctx())
	_expect(r, Checks.NOT_ASSESSED, "no ground triangle was winding-tested")
	var good: Node3D = _good()
	_mesh_node(good, "sliver", "ground", _mesh([[PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0)]), "surf_road"]]))
	assert_str(Checks.check_i8_ground_winding(good, _ctx())[Checks.PASS]).is_equal("2 ground triangles face up")


# --- The one kk_keys parser (review L7) ----------------------------------------------------------------------

func test_l7_parse_mover_keys_reads_records_in_blender_axes() -> void:
	var parsed: Dictionary = Checks.parse_mover_keys("0,1,2,3,0,0,0,1;0.5,4,5,6,0,0,0.258819,0.965926")
	assert_str(parsed["problem"]).is_empty()
	assert_int(parsed["record"]).is_equal(-1)
	var keys: Array = parsed["keys"]
	assert_int(keys.size()).is_equal(2)
	assert_float(keys[1][0]).is_equal(0.5)
	assert_vector(keys[1][1]).is_equal(Vector3(4, 5, 6))
	assert_float((keys[1][2] as Quaternion).z).is_equal_approx(0.258819, 1e-6)


func test_l7_parse_mover_keys_names_the_first_bad_record() -> void:
	var parsed: Dictionary = Checks.parse_mover_keys("0,0,0,0,0,0,0,1;1,2;3,0,0,0,0,0,0,1")
	assert_int(parsed["record"]).is_equal(1)
	assert_str(parsed["problem"]).is_equal("record 1 has 2 numbers, not 8")
