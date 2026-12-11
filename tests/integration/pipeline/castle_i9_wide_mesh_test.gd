extends GdUnitTestSuite
## Core-rebuild story 069 AC3 (review fix 1): the committed Castle .glb's `walls_standard_wide` mesh holds exactly the
## wall triangles the importer's I9 FAILs at the shared 30 m with the legacy waiver off: no wall hidden by the waiver
## that would pass at 30 m, none of the 30 m FAILs left in another mesh. The importer's own check runs here
## (track_checks_bake.gd check_i9_wall_normals, called), on the .glb read in process (no editor import).
##
## Why 1 503 and not the 1 511 the AC first named (production/qa/evidence/core-rebuild-story-069/review_fixes/):
## the blend source selects 1 502 wall triangles with the importer's predicate (BLEND_SOURCE WRITTEN
## wide_wall_tris=1502), and D11 adds the one mesh.slope drop face (route main sample 767, 9.620 m tall), which also
## FAILs at 30 m: 1 502 + 1 = 1 503. Story 042's 1 511 counted 9 more on the .glb of that time, whose exporter
## re-sampled the routes (the importer densified 1 639 samples); story 069 AC7's POLY exporter writes the authored
## route points, so the importer now densifies the same 2 569 samples as the blend source, and those 9 walls (story
## 042: 30.009-30.242 m) have a front sample at 29.77-29.95 m: they pass at 30 m and stay in walls_standard.

const Compare = preload("res://tools/legacy_blend_compare.gd")
const _PostImport = preload("res://src/pipeline/track_post_import.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _Bake = preload("res://src/pipeline/track_checks_bake.gd")
const _Checks = preload("res://src/pipeline/track_checks.gd")

const GLB: String = "res://assets/tracks/core/castle_circuit/castle_circuit.glb"
const WIDE: String = "walls_standard_wide"
## The blend source's I9 selection on the generator bake (story-042 run_of_record/blend_source.txt
## wide_wall_tris=1502) plus the D11 mesh.slope drop face: the size of the 30 m FAIL set and of the wide mesh.
const SELECTED_BY_I9: int = 1502
const DROP_FACES: int = 1
const WIDE_TRIANGLES: int = SELECTED_BY_I9 + DROP_FACES

var _root: Node = null
var _ctx: Dictionary = {}
var _authoring: CourseAuthoring = null


func before() -> void:
	_root = Compare.load_glb(GLB)
	_ctx = _PostImport.load_context(GLB)
	_authoring = _Baker.parse_authoring(_root) if _root != null else null


func after() -> void:
	if _root != null:
		_root.free()


## The number of triangles of the wall mesh node [param mesh_name].
func _triangles_of(mesh_name: String) -> int:
	var count: int = 0
	for n: Node in _Checks.nodes_of(_root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi != null and mi.mesh != null and String(n.name) == mesh_name:
			for s: int in mi.mesh.get_surface_count():
				@warning_ignore("integer_division")
				count +=_Checks.surface_triangles(mi.mesh, s, Transform3D.IDENTITY).size() / 3
	return count


func test_unwaived_i9_fail_set_is_exactly_the_wide_mesh() -> void:
	# Arrange: the import's context without the legacy waivers, so every wall mesh is judged at 30 m.
	assert_object(_root).override_failure_message("%s did not load" % GLB).is_not_null()
	var off: Dictionary = _ctx.duplicate()
	off.erase(_Bake.CTX_WAIVERS)
	# Act
	var r: Dictionary = _Bake.check_i9_wall_normals(_root, off, _authoring)
	# Assert: as many FAILs as wide triangles, each one in the wide mesh (so the two sets are equal).
	var fails: Array = r[_Checks.FAIL]
	var outside: Array = fails.filter(func(line: String) -> bool: return not line.begins_with(WIDE + " surface "))
	assert_int(fails.size()).is_equal(WIDE_TRIANGLES)
	assert_int(_triangles_of(WIDE)).is_equal(WIDE_TRIANGLES)
	assert_array(outside).override_failure_message("30 m FAILs outside %s:\n%s" % [WIDE, "\n".join(outside.slice(0, 5))]).is_empty()


func test_waived_i9_passes_the_wide_mesh_and_names_its_waiver() -> void:
	# Arrange: the import's own context (waivers on) for the track the .glb names.
	var on: Dictionary = _ctx.duplicate()
	on[_Bake.CTX_TRACK_ID] = _Baker.track_id_of(_root)
	# Act
	var r: Dictionary = _Bake.check_i9_wall_normals(_root, on, _authoring)
	# Assert
	assert_array(r[_Checks.FAIL]).is_empty()
	assert_str(str(r.get(_Checks.PASS, ""))).contains("legacy waiver wall_route_max_dist_m: %s 70.6 m" % WIDE)
