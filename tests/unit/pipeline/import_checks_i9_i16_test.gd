extends GdUnitTestSuite
## Core-rebuild story 039: the post-import checks I9-I16 (src/pipeline/track_checks_bake.gd, run by
## src/pipeline/track_baker.gd) on scenes built in code (tests/unit/pipeline/track_scene_fixtures.gd). Each
## check is watched failing on a broken scene and passing on the fixed one (the good scene, or the named twin).
##
## Story criteria -> tests:
##   Watched failing  test_i9_* .. test_i16_* (fixed twin: test_good_scene_passes_every_check_and_bakes and
##                    the *_passes twins)
##   Import refusals  test_ac19_* (Track Collision AC-19: x = 2000.5, surf_lava2, a wall facing away, a 0.6 m
##                    ledge, 160,001 triangles, each refused with its I4 / I5 / I9 / I16 / I12 line)
##   (Deterministic bake and Package: tests/unit/pipeline/track_bake_test.gd)

const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Bake = preload("res://src/pipeline/track_checks_bake.gd")
const Limits = preload("res://src/pipeline/track_import_limits.gd")
const BootCheck = preload("res://src/core/collision/collision_boot_check.gd")


func _bake(root: Node3D, ctx: Dictionary = TF.ctx()) -> Dictionary:
	return TF.baker().bake(root, ctx)


func _good() -> Node3D:
	return auto_free(TF.good_scene())


## Asserts check [param id] has verdict [param expected] and, when given, a printed line holding [param needle].
func _expect(report: Dictionary, id: String, expected: String, needle: String = "") -> void:
	var text: String = "\n".join(report["lines"])
	assert_str(report["verdicts"][id]).override_failure_message("%s: expected %s\n%s" % [id, expected, text]).is_equal(expected)
	if not needle.is_empty():
		var found: bool = false
		for line: String in report["lines"]:
			if line.begins_with("TRACK_IMPORT %s %s" % [expected, id]) and line.contains(needle):
				found = true
		assert_bool(found).override_failure_message("no %s %s line with '%s' in\n%s" % [expected, id, needle, text]).is_true()


## Asserts the file is refused with a FAIL line of check [param id] holding [param needle].
func _refused_by(report: Dictionary, id: String, needle: String = "") -> void:
	assert_bool(report["refused"]).is_true()
	assert_object(report["package"]).is_null()
	assert_str(report["lines"][report["lines"].size() - 1]).starts_with("TRACK_IMPORT RESULT FAIL")
	_expect(report, id, Checks.FAIL, needle)


# --- the fixed scene ----------------------------------------------------------------------------------------

func test_good_scene_passes_every_check_and_bakes() -> void:
	var report: Dictionary = _bake(_good())
	for id: String in TF.Baker.ORDER:
		_expect(report, id, Checks.PASS)
	assert_bool(report["refused"]).is_false()
	assert_object(report["package"]).is_not_null()
	assert_str(report["lines"][report["lines"].size() - 1]).is_equal("TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn")


# --- I9 Wall normals ----------------------------------------------------------------------------------------

func test_i9_flipped_wall_fails() -> void:
	var root: Node3D = _good()
	(TF.node(root, "wall_outer") as MeshInstance3D).mesh = TF.mesh(TF.wall_faces(false), "wall_standard")
	_refused_by(_bake(root), "I9", "faces away from every route")


func test_i9_wall_out_of_reach_fails_and_route_within_reach_passes() -> void:
	# The good wall stands 12 m outside the route: passing within wall_route_max_dist_m; at 10 m limit it fails.
	var ctx: Dictionary = TF.ctx()
	var limits: Limits = (ctx[Checks.CTX_LIMITS] as Limits).duplicate()
	limits.wall_route_max_dist_m = 10.0
	ctx[Checks.CTX_LIMITS] = limits
	var authoring: CourseAuthoring = TF.baker().parse_authoring(_good())
	var r: Dictionary = Bake.check_i9_wall_normals(_good(), ctx, authoring)
	assert_str(Checks.verdict(r)).is_equal(Checks.FAIL)
	assert_str(Checks.verdict(Bake.check_i9_wall_normals(_good(), TF.ctx(), authoring))).is_equal(Checks.PASS)


func test_i9_flat_wall_warns() -> void:
	var root: Node3D = _good()
	# A level wall 1 m under the road: the route is in front of it, and its normal is straight up.
	var c: Vector3 = BF.vertex_point(TF.WALL_RADIUS, TF.WALL_FROM_VERTEX) + Vector3.DOWN
	(TF.node(root, "wall_outer") as MeshInstance3D).mesh = TF.mesh(TF.ground_quad(c, 2.0), "wall_standard")
	var r: Dictionary = Bake.check_i9_wall_normals(root, TF.ctx(), TF.baker().parse_authoring(root))
	assert_str(Checks.verdict(r)).is_equal(Checks.WARN)
	assert_str((r[Checks.WARN] as PackedStringArray)[0]).contains("too flat for a wall")


func test_i9_without_authoring_or_routes_is_not_assessed() -> void:
	var r: Dictionary = Bake.check_i9_wall_normals(_good(), TF.ctx(), null)
	assert_str(Checks.verdict(r)).is_equal(Checks.NOT_ASSESSED)
	var empty: CourseAuthoring = CourseAuthoring.new()
	assert_str(Checks.verdict(Bake.check_i9_wall_normals(_good(), TF.ctx(), empty))).is_equal(Checks.NOT_ASSESSED)


# --- I10 Required empties -----------------------------------------------------------------------------------

func test_i10_missing_grid_slot_fails() -> void:
	var root: Node3D = _good()
	TF.node(root, "grid_5").free()
	_refused_by(_bake(root), "I10", "grid empties")


func test_i10_repeated_grid_slot_and_checkpoint_gap_fail() -> void:
	var root: Node3D = _good()
	TF.set_extra(root, "grid_5", "kk_slot", 4.0)
	TF.set_extra(root, "cp_7", "kk_index", 9.0)
	var r: Dictionary = Bake.check_i10_required(root, TF.ctx())
	var text: String = "\n".join(r[Checks.FAIL])
	assert_str(text).contains("grid kk_slot values")
	assert_str(text).contains("checkpoint kk_index values")


func test_i10_duplicate_mover_id_fails_and_no_item_box_warns() -> void:
	var root: Node3D = _good()
	TF.add_mover(root, "mover_2", TF.MOVER_ID)
	assert_str("\n".join(Bake.check_i10_required(root, TF.ctx())[Checks.FAIL])).contains("kk_mover_id 1 is used by more than one mover")
	var no_box: Node3D = _good()
	TF.node(no_box, "box_0").free()
	assert_str(Checks.verdict(Bake.check_i10_required(no_box, TF.ctx()))).is_equal(Checks.WARN)


func test_i10_short_main_route_fails() -> void:
	var root: Node3D = _good()
	for i: int in range(2, BF.MAIN_POINTS):
		TF.node(root, "main_%02d" % i).free()
	assert_str("\n".join(Bake.check_i10_required(root, TF.ctx())[Checks.FAIL])).contains("has 2 points (at least 3)")


# --- I11 Probe ----------------------------------------------------------------------------------------------

func test_i11_probe_over_grass_fails() -> void:
	var root: Node3D = _good()
	var c: Vector3 = BF.vertex_point(BF.R_MAIN, TF.PROBE_VERTEX) + Vector3.UP * 0.05
	TF.mesh_node(root, "ground_grass", "ground", TF.mesh(TF.ground_quad(c, 2.0), "surf_grass"))
	_refused_by(_bake(root), "I11", "probe")


func test_i11_face_index_setting_off_fails() -> void:
	var ctx: Dictionary = TF.ctx()
	var physics: Dictionary = (ctx[Bake.CTX_PHYSICS] as Dictionary).duplicate()
	physics[BootCheck.FACE_INDEX_SETTING] = not BootCheck.PINNED_SETTINGS[BootCheck.FACE_INDEX_SETTING]
	ctx[Bake.CTX_PHYSICS] = physics
	_refused_by(_bake(_good(), ctx), "I11", BootCheck.FACE_INDEX_SETTING)


func test_i11_and_i15_not_assessed_when_i5_failed() -> void:
	var root: Node3D = _good()
	(TF.node(root, "ground") as MeshInstance3D).mesh.surface_get_material(0).resource_name = "surf_lava2"
	var report: Dictionary = _bake(root)
	_expect(report, "I11", Checks.NOT_ASSESSED, "I5")
	_expect(report, "I15", Checks.NOT_ASSESSED, "I5")
	_expect(report, "I16", Checks.NOT_ASSESSED)


# --- I12 Triangle budget ------------------------------------------------------------------------------------

## A ground node of [param count] identical up-facing triangles 5 m under the road (rays from above hit the road).
func _dense(root: Node3D, count: int) -> void:
	var a: Vector3 = Vector3(0.0, BF.ROAD_Y - 5.0, 0.0)
	var tri: PackedVector3Array = PackedVector3Array([a, a + Vector3(1, 0, 0), a + Vector3(0, 0, 1)])
	var faces: PackedVector3Array = PackedVector3Array()
	faces.resize(count * 3)
	for i: int in count:
		faces[i * 3] = tri[0]
		faces[i * 3 + 1] = tri[2]
		faces[i * 3 + 2] = tri[1]
	TF.mesh_node(root, "ground_dense", "ground", TF.mesh(faces, "surf_road"))


func test_i12_budget_boundaries() -> void:
	var limits: Limits = Limits.new()
	var base: int = 4  # the good scene: 2 ground + 2 wall triangles
	for case: Array in [[limits.collision_tris_fail, Checks.WARN], [limits.collision_tris_fail + 1, Checks.FAIL],
			[limits.collision_tris_warn, Checks.PASS], [limits.collision_tris_warn + 1, Checks.WARN]]:
		var root: Node3D = _good()
		_dense(root, int(case[0]) - base)
		assert_str(Checks.verdict(Bake.check_i12_budget(root, TF.ctx()))).override_failure_message(str(case)).is_equal(case[1])


# --- I13 Movers ---------------------------------------------------------------------------------------------

func test_i13_duplicate_mover_id_fails() -> void:
	var root: Node3D = _good()
	TF.add_mover(root, "mover_2", TF.MOVER_ID)
	_refused_by(_bake(root), "I13", "kk_mover_id 1 is used by more than one mover")


func test_i13_bad_keys_fail() -> void:
	var cases: Dictionary = {
		"kk_period": [0.0, "kk_period is 0"],
		"kk_keys": ["0,0,0,2.5,0,0,0,1", "has 1 keys"],
		"kk_size_x": [0.0, "kk_size_x is 0"],
		"kk_shape": ["cone", "kk_shape is cone"],
	}
	for key: String in cases:
		var root: Node3D = _good()
		TF.set_extra(root, "mover_1", key, cases[key][0])
		var r: Dictionary = Bake.check_i13_movers(root, TF.ctx())
		assert_str("\n".join(r[Checks.FAIL])).override_failure_message(key).contains(cases[key][1])


func test_i13_times_not_increasing_and_t0_key_off_node_fail() -> void:
	var root: Node3D = _good()
	TF.set_extra(root, "mover_1", "kk_keys", "0,0,0,2.5,0,0,0,1;0,0,0,2.5,0,0,0,1")
	assert_str("\n".join(Bake.check_i13_movers(root, TF.ctx())[Checks.FAIL])).contains("is not after key 0")
	var moved: Node3D = _good()
	(TF.node(moved, "mover_1") as Node3D).position += Vector3(0.01, 0.0, 0.0)
	assert_str("\n".join(Bake.check_i13_movers(moved, TF.ctx())[Checks.FAIL])).contains("from the node")
	var turned: Node3D = _good()
	(TF.node(turned, "mover_1") as Node3D).rotate_y(deg_to_rad(1.0))
	assert_str("\n".join(Bake.check_i13_movers(turned, TF.ctx())[Checks.FAIL])).contains("degrees from the node")


func test_i13_key_conversion_matches_adr_axes() -> void:
	# Blender (x, y, z) -> Godot (x, z, -y); a Blender +90 degree turn about z is a Godot turn about +y.
	assert_vector(Bake.godot_position(Vector3(1, 2, 3))).is_equal(Vector3(1, 3, -2))
	var qb: Quaternion = Quaternion(Vector3(0, 0, 1), PI / 2)
	var qg: Quaternion = Bake.godot_rotation(qb)
	assert_float(Bake.rotation_gap_deg(qg, Quaternion(Vector3(0, 1, 0), PI / 2))).is_less(1e-4)
	var def: MoverDef = Bake.mover_def({"kk_mover_id": 3.0, "kk_shape": "box", "kk_size_x": 2.0, "kk_size_y": 4.0,
			"kk_size_z": 6.0, "kk_period": 2.0, "kk_keys": "0,0,0,0,0,0,0,1;1,0,0,1,0,0,0,1"}, true)
	assert_vector(def.half_extents).is_equal(Vector3(1, 3, 2))
	var cap: MoverDef = Bake.mover_def({"kk_shape": "capsule", "kk_radius": 0.5, "kk_height": 3.0, "kk_period": 2.0,
			"kk_keys": "0,0,0,0,0,0,0,1;1,0,0,1,0,0,0,1"}, true)
	assert_float(cap.half_height).is_equal(1.0)


# --- I14 No collision nodes ---------------------------------------------------------------------------------

func test_i14_collision_shape_node_fails() -> void:
	var root: Node3D = _good()
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.name = "stray_shape"
	TF.node(root, "box_0").add_child(shape)
	_refused_by(_bake(root), "I14", "is a CollisionShape3D")
	var body: StaticBody3D = StaticBody3D.new()
	var r: Node3D = _good()
	r.add_child(body)
	assert_str("\n".join(Bake.check_i14_no_collision_nodes(r)[Checks.FAIL])).contains("StaticBody3D")


# --- I15 Course ---------------------------------------------------------------------------------------------

func test_i15_course_builder_fail_refuses_with_an_i15_line() -> void:
	var root: Node3D = _good()
	(TF.node(root, "grid_0") as Node3D).position = Vector3(BF.GROUND_HALF * 2.0, BF.ROAD_Y, 0.0)
	var report: Dictionary = _bake(root)
	assert_bool(report["refused"]).is_true()
	assert_str(report["verdicts"]["I15"]).is_equal(Checks.FAIL)
	var found: bool = false
	for line: String in report["lines"]:
		found = found or line.begins_with("TRACK_IMPORT FAIL I15.")
	assert_bool(found).override_failure_message("\n".join(report["lines"])).is_true()


func test_i15_prints_one_line_per_builder_check() -> void:
	var report: Dictionary = _bake(_good())
	var count: int = 0
	for line: String in report["lines"]:
		if line.begins_with("TRACK_IMPORT PASS I15."):
			count += 1
	assert_int(count).is_equal(CourseBuilder.CHECK_ORDER.size())


# --- I16 Climbable ------------------------------------------------------------------------------------------

func test_i16_ledge_of_0_6_m_fails_and_0_4_m_passes() -> void:
	var root: Node3D = _good()
	TF.add_ledge(root, 0.6)
	_refused_by(_bake(root), "I16", "rises 0.600 m")
	var low: Node3D = _good()
	TF.add_ledge(low, 0.4)
	_expect(_bake(low), "I16", Checks.PASS)


func test_i16_max_step_up_is_the_smallest_probe_lift() -> void:
	var a: VehicleStats = BF.vehicle(BF.KART_RADIUS)
	var b: VehicleStats = BF.vehicle(BF.KART_RADIUS)
	b.probe_lift = 0.3
	assert_float(Bake.max_step_up({Bake.CTX_VEHICLES: [a, b]})).is_equal(0.3)
	assert_float(Bake.max_step_up({})).is_equal(-1.0)


# --- Track Collision AC-19 (import refusals) ----------------------------------------------------------------

func test_ac19_vertex_at_2000_5_refuses_with_i4() -> void:
	var root: Node3D = _good()
	var c: Vector3 = Vector3(2000.5, BF.ROAD_Y, 0.0)
	TF.mesh_node(root, "ground_far", "ground", TF.mesh(PackedVector3Array([c, c + Vector3(0, 0, 1), c + Vector3(-1, 0, 0)]), "surf_road"))
	_refused_by(_bake(root), "I4", "beyond +-2000 m")


func test_ac19_unknown_surf_lava2_refuses_with_i5() -> void:
	var root: Node3D = _good()
	(TF.node(root, "ground") as MeshInstance3D).mesh.surface_get_material(0).resource_name = "surf_lava2"
	_refused_by(_bake(root), "I5", "surf_lava2")


func test_ac19_wall_facing_away_refuses_with_i9() -> void:
	var root: Node3D = _good()
	(TF.node(root, "wall_outer") as MeshInstance3D).mesh = TF.mesh(TF.wall_faces(false), "wall_standard")
	_refused_by(_bake(root), "I9", "faces away from every route")


func test_ac19_ground_ledge_of_0_6_m_refuses_with_i16() -> void:
	var root: Node3D = _good()
	TF.add_ledge(root, 0.6)
	_refused_by(_bake(root), "I16", "route main")


func test_ac19_160001_triangles_refuse_with_i12() -> void:
	var root: Node3D = _good()
	_dense(root, Limits.new().collision_tris_fail + 1 - 4)
	_refused_by(_bake(root), "I12", "160001 collision triangles")
