extends GdUnitTestSuite
## Core-rebuild story 039: the post-import checks I9-I16 (src/pipeline/track_checks_bake.gd, run by
## src/pipeline/track_baker.gd) on scenes built in code (tests/unit/pipeline/track_scene_fixtures.gd). Each
## check is watched failing on a broken scene and passing on the fixed one (the good scene, or the named twin).
##
## Story criteria -> tests:
##   Watched failing  test_i9_* .. test_i16_* (fixed twin: test_good_scene_passes_every_check_and_bakes and
##                    the *_passes twins); I16 boundary and wall exemption
##                    test_i16_rise_equal_to_max_step_up_passes_and_just_above_fails,
##                    test_i16_rise_made_of_wall_faces_passes; the I15 20-line cap
##                    test_i15_caps_builder_lines_at_20_per_verdict_and_counts_them_all
##   Import refusals  test_ac19_* (Track Collision AC-19: x = 2000.5, surf_lava2, a wall facing away, a 0.6 m
##                    ledge, 160,001 triangles, each refused with its I4 / I5 / I9 / I16 / I12 line)
##   (Deterministic bake and Package: tests/unit/pipeline/track_bake_test.gd)

const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Bake = preload("res://src/pipeline/track_checks_bake.gd")
const Limits = preload("res://src/pipeline/track_import_limits.gd")
const BootCheck = preload("res://src/core/collision/collision_boot_check.gd")
const Route = preload("res://src/core/course/course_route.gd")
const CheckLine = preload("res://src/core/course/course_check_line.gd")
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

## The I16 boundary: ADR-0003 probe_lift (max_step_up, m) of the stand-in vehicle, and a rise one float32 step
## class above it (2^-20 m; 0.5 and 0.5 + 2^-20 are both exact in float32 and float64).
const STEP_UP: float = 0.5
const JUST_ABOVE: float = 0.5 + 1.0 / 1048576.0
## The I16 stand-in route: an open branch from x = 0 to x = ROUTE_END_X (m), the ground stepping up at STEP_X.
const ROUTE_END_X: float = 10.0
const STEP_X: float = 4.5
## The I9 back-half-space case: a wall facing +x at the origin, a route sample BEHIND_X m behind it (the
## nearest) and one FRONT_X m in front.
const BEHIND_X: float = -3.0
const FRONT_X: float = 8.0
## The I15 cap case: builder FAIL lines and PASS lines, both over MAX_LINES 20 (PASS lines are not capped).
const MANY_FAILS: int = 25
const MANY_PASSES: int = 22


## A stand-in CollisionQuery for I16 (duck-typed, as check_i16_climbable calls it): the ground is at [member low]
## before x = [member step_x] and at [member high] from it, so the heights are exact.
class StepGround extends RefCounted:
	var step_x: float = 0.0
	var low: float = 0.0
	var high: float = 0.0

	func _init(at_x: float, low_y: float, high_y: float) -> void:
		step_x = at_x
		low = low_y
		high = high_y

	func cast_ground(_cursor: Object, from: Vector3, _dir: Vector3, _max_dist: float, _t: float, hit: Object) -> bool:
		hit.set_point(Vector3(from.x, low if from.x < step_x else high, from.z))
		hit.set_collider_id(0)
		return true


## The suite builds native course and collision objects: refuse to run on a stale DLL (story 067 guard).
func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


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


## Story 039 review QL3: a wall whose front half-space holds a route sample, but whose nearest sample is behind
## it, WARNs (a possibly flipped median face) and does not FAIL.
func test_i9_nearest_route_sample_behind_the_wall_warns() -> void:
	var root: Node3D = auto_free(Node3D.new())
	# Front face (c - a) x (b - a) = +x.
	var faces: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 1), Vector3(0, 1, 0)])
	TF.mesh_node(root, "wall_median", "walls", TF.mesh(faces, "wall_standard"))
	var a: CourseAuthoring = CourseAuthoring.new()
	a.add_route(&"behind", Route.KIND_ITEM, PackedVector3Array([Vector3(BEHIND_X, 0, 0)]))
	a.add_route(&"front", Route.KIND_ITEM, PackedVector3Array([Vector3(FRONT_X, 0, 0)]))
	var r: Dictionary = Bake.check_i9_wall_normals(root, TF.ctx(), a)
	assert_str(Checks.verdict(r)).override_failure_message(str(r)).is_equal(Checks.WARN)
	assert_str("\n".join(r[Checks.WARN])).contains("the nearest route sample is behind it")
	assert_int((r[Checks.FAIL] as PackedStringArray).size()).is_equal(0)
	var front_only: CourseAuthoring = CourseAuthoring.new()
	front_only.add_route(&"front", Route.KIND_ITEM, PackedVector3Array([Vector3(FRONT_X, 0, 0)]))
	assert_str(Checks.verdict(Bake.check_i9_wall_normals(root, TF.ctx(), front_only))).is_equal(Checks.PASS)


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


## Story 039 review LP2 and LP5: I15 prints at most MAX_LINES FAIL, NOT_ASSESSED and WARN lines each with
## "... and N more", like format_lines() for every other check, and counts every builder line (printed or not)
## from the same walk. PASS lines, one per CourseBuilder check, are all printed.
func test_i15_caps_builder_lines_at_20_per_verdict_and_counts_them_all() -> void:
	var builder: Array = []
	for i: int in MANY_FAILS:
		builder.append(CheckLine.make(StringName("check_%02d" % i), CheckLine.Verdict.FAIL, "problem %d" % i))
	for i: int in MANY_PASSES:
		builder.append(CheckLine.make(StringName("fine_%d" % i), CheckLine.Verdict.PASS, "ok"))
	var r: Dictionary = Checks.new_result()
	var lines: PackedStringArray = Bake.builder_lines(r, builder)
	var fails: int = 0
	var passes: int = 0
	for line: String in lines:
		fails += 1 if line.begins_with("TRACK_IMPORT FAIL I15.") else 0
		passes += 1 if line.begins_with("TRACK_IMPORT PASS I15.") else 0
	assert_int(fails).is_equal(Checks.MAX_LINES)
	assert_int(passes).is_equal(MANY_PASSES)
	assert_array(Array(lines)).contains(["TRACK_IMPORT FAIL I15 Course: ... and %d more" % (MANY_FAILS - Checks.MAX_LINES)])
	assert_int(lines.size()).is_equal(Checks.MAX_LINES + 1 + MANY_PASSES)
	assert_int((r[Checks.FAIL] as PackedStringArray).size()).is_equal(MANY_FAILS)
	r[Checks.LINES] = lines
	var report: Dictionary = Checks.summarize({"I15": r}, {"I15": Bake.CHECKS["I15"]})
	assert_str(report["lines"][report["lines"].size() - 1]).is_equal("TRACK_IMPORT RESULT FAIL %d fail, 0 not assessed, 0 warn" % MANY_FAILS)


# --- I16 Climbable ------------------------------------------------------------------------------------------

## I16 on an open branch over StepGround (exact heights), with one vehicle of probe_lift STEP_UP.
func _i16_over_step(rise: float) -> Dictionary:
	var ctx: Dictionary = TF.ctx()
	var v: VehicleStats = BF.vehicle(BF.KART_RADIUS)
	v.probe_lift = STEP_UP
	ctx[Bake.CTX_VEHICLES] = [v]
	var a: CourseAuthoring = CourseAuthoring.new()
	a.add_route(&"branch", Route.KIND_BRANCH, PackedVector3Array([Vector3.ZERO, Vector3(ROUTE_END_X, 0, 0)]))
	return Bake.check_i16_climbable(ctx, a, StepGround.new(STEP_X, 0.0, rise), "")


## Story 039 review LP4 and QL2: the boundary on exactly representable heights: a rise equal to max_step_up
## passes, one float step above it fails.
func test_i16_rise_equal_to_max_step_up_passes_and_just_above_fails() -> void:
	var at: Dictionary = _i16_over_step(STEP_UP)
	assert_str(Checks.verdict(at)).override_failure_message(str(at)).is_equal(Checks.PASS)
	assert_str(at[Checks.PASS]).contains("rise at most 0.500 m")
	var above: Dictionary = _i16_over_step(JUST_ABOVE)
	assert_str(Checks.verdict(above)).is_equal(Checks.FAIL)
	assert_int((above[Checks.FAIL] as PackedStringArray).size()).is_equal(1)
	assert_str((above[Checks.FAIL] as PackedStringArray)[0]).contains("route branch sample 5")


## Story 039 review QL4: a 0.6 m rise made of wall faces is not ground, so I16 passes (the ground twin,
## test_i16_ledge_of_0_6_m_fails_and_0_4_m_passes, refuses). The level wall patch also fails I9 (it faces away
## from the route below it), which does not block I16.
func test_i16_rise_made_of_wall_faces_passes() -> void:
	var root: Node3D = _good()
	var c: Vector3 = BF.vertex_point(BF.R_MAIN, TF.LEDGE_VERTEX) + Vector3.UP * 0.6
	TF.mesh_node(root, "wall_ledge", "walls", TF.mesh(TF.ground_quad(c, TF.LEDGE_HALF), "wall_standard"))
	_expect(_bake(root), "I16", Checks.PASS)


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


# --- story 069: I9 mesh-scoped waiver, I16 five casts and slope (ADR-0005 I9, I16 v3.4; ADR-0003 s5 v5) -------

const _Waivers = preload("res://src/pipeline/legacy_track_waivers.gd")
const _CourseData = preload("res://src/core/course/course_data.gd")
## The story 069 AC3 boundary: the Castle waiver 70.6 m; a wall 70.5 m from its route passes, 70.7 m fails.
const WIDE_NEAR: float = 70.5
const WIDE_FAR: float = 70.7
## The AC4 stand-in: the single-ray miss at one exact sample reads the floor this far (m) below the deck.
const MISS_X: float = 4.0
const MISS_DROP: float = 5.8
## The miss window (m) around MISS_X: covers float rounding of the densified sample, far inside the 1 mm offset.
const MISS_TOL: float = 0.0001
## An i16_cast_offset_m inside the miss window: the five casts collapse onto the missing point (the "offset 0"
## case of the story; 0 itself is refused by TrackImportLimits.validate, so I16 would be NOT_ASSESSED).
const COLLAPSED_OFFSET: float = 0.00001
## The AC5 ramps: slope (deg) and height (m); the corridor half width (m) of the stand-in route.
const STEEP_DEG: float = 30.0
const GENTLE_DEG: float = 20.0
const RAMP_TALL: float = 1.0
const KERB_TALL: float = 0.3
const CORRIDOR_HALF: float = 5.0
const OUTSIDE_Z: float = 20.0
const RAMP_X: float = 2.0


## A stand-in query whose ground is a flat deck at y = 0, except a ray from exactly (MISS_X, *, 0), which misses
## the deck and reads the floor MISS_DROP below (story 042 D8's isolated float32 miss).
class PointMissGround extends RefCounted:
	func cast_ground(_cursor: Object, from: Vector3, _dir: Vector3, _max_dist: float, _t: float, hit: Object) -> bool:
		var miss: bool = absf(from.x - MISS_X) < MISS_TOL and absf(from.z) < MISS_TOL
		hit.set_point(Vector3(from.x, -MISS_DROP if miss else 0.0, from.z))
		hit.set_collider_id(0)
		return true


## One wall triangle facing +x at the origin in mesh [param mesh] and an open branch route whose first sample
## is [param dist] m in front of the triangle centre; I9 run as track [param track] with the shipped waivers.
func _i9_wide(mesh: StringName, track: StringName, dist: float) -> Dictionary:
	var root: Node3D = auto_free(Node3D.new())
	var a: Vector3 = Vector3(0, 0, 1)
	var b: Vector3 = Vector3(0, 2, 0)
	var c: Vector3 = Vector3(0, 0, -1)
	TF.mesh_node(root, String(mesh), "walls", TF.mesh(PackedVector3Array([a, b, c]), "wall_standard"))
	var centre: Vector3 = (a + b + c) / 3.0
	var authoring: CourseAuthoring = CourseAuthoring.new()
	authoring.add_route(&"branch", Route.KIND_BRANCH, PackedVector3Array([centre + Vector3(dist, 0, 0), centre + Vector3(dist + 1.0, 0, 0)]))
	var ctx: Dictionary = TF.ctx()
	ctx[Bake.CTX_WAIVERS] = load(_Waivers.CORE_PATH)
	ctx[Bake.CTX_TRACK_ID] = track
	return Bake.check_i9_wall_normals(root, ctx, authoring)


func test_i9_waived_mesh_passes_at_70_5_and_fails_at_70_7() -> void:
	var near: Dictionary = _i9_wide(&"walls_standard_wide", &"castle_circuit", WIDE_NEAR)
	assert_str(Checks.verdict(near)).override_failure_message(str(near)).is_equal(Checks.PASS)
	assert_str(near[Checks.PASS]).contains("legacy waiver wall_route_max_dist_m: walls_standard_wide 70.6 m")
	var far: Dictionary = _i9_wide(&"walls_standard_wide", &"castle_circuit", WIDE_FAR)
	assert_str(Checks.verdict(far)).is_equal(Checks.FAIL)
	assert_str((far[Checks.FAIL] as PackedStringArray)[0]).contains("within 70.6 m")


func test_i9_waiver_does_not_reach_another_mesh_or_track() -> void:
	assert_str(Checks.verdict(_i9_wide(&"walls_standard", &"castle_circuit", WIDE_NEAR))).is_equal(Checks.FAIL)
	assert_str(Checks.verdict(_i9_wide(&"walls_standard_wide", &"test_track", WIDE_NEAR))).is_equal(Checks.FAIL)
	assert_str(Checks.verdict(_i9_wide(&"walls_standard_wide", &"dungeon_depths", WIDE_NEAR))).is_equal(Checks.FAIL)


func test_i9_flipped_wall_in_another_mesh_of_the_waived_track_still_fails() -> void:
	var root: Node3D = _good()
	(TF.node(root, "wall_outer") as MeshInstance3D).mesh = TF.mesh(TF.wall_faces(false), "wall_standard")
	var ctx: Dictionary = TF.ctx()
	ctx[Bake.CTX_WAIVERS] = load(_Waivers.CORE_PATH)
	ctx[Bake.CTX_TRACK_ID] = &"castle_circuit"
	var r: Dictionary = Bake.check_i9_wall_normals(root, ctx, TF.baker().parse_authoring(root))
	assert_str(Checks.verdict(r)).is_equal(Checks.FAIL)
	assert_str((r[Checks.FAIL] as PackedStringArray)[0]).contains("within 30.0 m")


## I16 over PointMissGround on an open branch from x = 0 to ROUTE_END_X, with i16_cast_offset_m [param offset].
func _i16_point_miss(offset: float) -> Dictionary:
	var ctx: Dictionary = TF.ctx()
	var limits: Limits = (ctx[Checks.CTX_LIMITS] as Limits).duplicate()
	limits.i16_cast_offset_m = offset
	ctx[Checks.CTX_LIMITS] = limits
	var v: VehicleStats = BF.vehicle(BF.KART_RADIUS)
	v.probe_lift = STEP_UP
	ctx[Bake.CTX_VEHICLES] = [v]
	var a: CourseAuthoring = CourseAuthoring.new()
	a.add_route(&"branch", Route.KIND_BRANCH, PackedVector3Array([Vector3.ZERO, Vector3(ROUTE_END_X, 0, 0)]))
	return Bake.check_i16_climbable(ctx, a, PointMissGround.new(), "")


func test_i16_five_casts_pass_a_single_point_miss_that_one_cast_fails() -> void:
	var five: Dictionary = _i16_point_miss((TF.ctx()[Checks.CTX_LIMITS] as Limits).i16_cast_offset_m)
	assert_str(Checks.verdict(five)).override_failure_message(str(five)).is_equal(Checks.PASS)
	var one: Dictionary = _i16_point_miss(COLLAPSED_OFFSET)
	assert_str(Checks.verdict(one)).is_equal(Checks.FAIL)
	assert_str((one[Checks.FAIL] as PackedStringArray)[0]).contains("route branch sample 5").contains("rises 5.800 m")


## A stand-in baked course: one open branch along +x from 0 to ROUTE_END_X, half widths CORRIDOR_HALF.
func _corridor() -> _CourseData:
	var rt: Route = Route.new()
	rt.id = &"branch"
	rt.kind = Route.KIND_BRANCH
	rt.spacing = 1.0
	var pos: PackedVector3Array = PackedVector3Array()
	var tan: PackedVector3Array = PackedVector3Array()
	var up: PackedVector3Array = PackedVector3Array()
	var half: PackedFloat32Array = PackedFloat32Array()
	for i: int in int(ROUTE_END_X) + 1:
		pos.append(Vector3(i, 0, 0))
		tan.append(Vector3.RIGHT)
		up.append(Vector3.UP)
		half.append(CORRIDOR_HALF)
	rt.pos = pos
	rt.tangent = tan
	rt.up = up
	rt.half_left = half
	rt.half_right = half
	var cd: _CourseData = _CourseData.new()
	cd.routes.append(rt)
	return cd


## I16 with the slope clause on one ramp triangle of slope [param deg] and height [param tall] at z [param z] on
## layer [param layer], over a flat StepGround and the _corridor() course.
func _i16_ramp(deg: float, tall: float, z: float = 0.0, layer: String = "ground", ctx: Dictionary = TF.ctx()) -> Dictionary:
	var root: Node3D = auto_free(Node3D.new())
	var run: float = tall / tan(deg_to_rad(deg))
	var tri: PackedVector3Array = PackedVector3Array([Vector3(RAMP_X, 0, z - 1), Vector3(RAMP_X + run, tall, z), Vector3(RAMP_X, 0, z + 1)])
	TF.mesh_node(root, "ramp", layer, TF.mesh(tri, "wall_standard" if layer == "walls" else "road"))
	var v: VehicleStats = BF.vehicle(BF.KART_RADIUS)
	v.probe_lift = STEP_UP
	ctx[Bake.CTX_VEHICLES] = [v]
	var a: CourseAuthoring = CourseAuthoring.new()
	a.add_route(&"branch", Route.KIND_BRANCH, PackedVector3Array([Vector3.ZERO, Vector3(ROUTE_END_X, 0, 0)]))
	return Bake.check_i16_climbable(ctx, a, StepGround.new(STEP_X, 0.0, 0.0), "", root, _corridor())


func test_i16_slope_30_deg_ramp_1_m_tall_in_the_corridor_fails() -> void:
	var r: Dictionary = _i16_ramp(STEEP_DEG, RAMP_TALL)
	assert_str(Checks.verdict(r)).override_failure_message(str(r)).is_equal(Checks.FAIL)
	assert_str((r[Checks.FAIL] as PackedStringArray)[0]).contains("ground slope 30.0 deg").contains("route branch")


func test_i16_slope_passes_gentle_ramp_kerb_wall_layer_and_outside_corridor() -> void:
	for r: Dictionary in [_i16_ramp(GENTLE_DEG, RAMP_TALL), _i16_ramp(STEEP_DEG, KERB_TALL),
			_i16_ramp(STEEP_DEG, RAMP_TALL, 0.0, "walls"), _i16_ramp(STEEP_DEG, RAMP_TALL, OUTSIDE_Z)]:
		assert_str(Checks.verdict(r)).override_failure_message(str(r)).is_equal(Checks.PASS)


func test_i16_slope_without_a_baked_course_is_not_assessed() -> void:
	var ctx: Dictionary = TF.ctx()
	var a: CourseAuthoring = CourseAuthoring.new()
	a.add_route(&"branch", Route.KIND_BRANCH, PackedVector3Array([Vector3.ZERO, Vector3(ROUTE_END_X, 0, 0)]))
	var r: Dictionary = Bake.check_i16_climbable(ctx, a, StepGround.new(STEP_X, 0.0, 0.0), "", auto_free(Node3D.new()), null)
	assert_str(Checks.verdict(r)).is_equal(Checks.NOT_ASSESSED)


func test_slope_limit_at_or_over_the_ray_reach_bound_is_not_assessed_under_i2() -> void:
	var ctx: Dictionary = TF.ctx()
	assert_str(Bake.slope_limit_problem(ctx)).is_empty()
	var limits: Limits = (ctx[Checks.CTX_LIMITS] as Limits).duplicate()
	limits.ground_max_slope_deg = 41.0
	ctx[Checks.CTX_LIMITS] = limits
	assert_str(Bake.slope_limit_problem(ctx)).contains("ray-reach bound")
	var report: Dictionary = _bake(_good(), ctx)
	_expect(report, "I2", Checks.NOT_ASSESSED, "ray-reach bound")
	assert_bool(report["refused"]).is_true()


# --- story 069 review fixes: AC5 wall bound of the slope limit, AC8 lane lines through the bake ---------------

## A wall_flat_normal_y whose acos (about 18.19 deg) lies under the shipped ground_max_slope_deg and the ray-reach
## bound, so only the wall clause of slope_limit_problem() can speak. Fixture value, not tuning.
const STEEP_WALL_NORMAL_Y: float = 0.95
## A slope limit under acos(STEEP_WALL_NORMAL_Y) (the ctx stays judgeable).
const SLOPE_UNDER_WALL_DEG: float = 18.0
## The radius (m) that puts the shortcut's key gate 9 inside main's corridor (course_builder_lane_key_test.gd
## R_KEY_OVERLAP: main spans 75-85 m, a 10 m gate at 72 m spans 67-77 m).
const KEY_OVERLAP_R: float = 72.0


## TF.ctx() with wall_flat_normal_y and ground_max_slope_deg replaced (the shipped limits are copied).
func _slope_ctx(wall_normal_y: float, slope_deg: float) -> Dictionary:
	var ctx: Dictionary = TF.ctx()
	var limits: Limits = (ctx[Checks.CTX_LIMITS] as Limits).duplicate()
	limits.wall_flat_normal_y = wall_normal_y
	limits.ground_max_slope_deg = slope_deg
	ctx[Checks.CTX_LIMITS] = limits
	return ctx


func test_slope_limit_above_acos_wall_flat_normal_y_is_not_assessed_under_i2() -> void:
	# Arrange: acos(0.95) = 18.19 deg; the shipped 26.5 deg limit is above it (and below the ray-reach bound).
	var ctx: Dictionary = _slope_ctx(STEEP_WALL_NORMAL_Y, (TF.ctx()[Checks.CTX_LIMITS] as Limits).ground_max_slope_deg)
	# Act
	var why: String = Bake.slope_limit_problem(ctx)
	var report: Dictionary = _bake(_good(), ctx)
	# Assert
	assert_str(why).contains("at or above acos(wall_flat_normal_y) 18.19 deg")
	_expect(report, "I2", Checks.NOT_ASSESSED, "acos(wall_flat_normal_y)")
	assert_bool(report["refused"]).is_true()


func test_slope_limit_exactly_at_acos_wall_flat_normal_y_is_not_assessed_and_just_under_it_is_judged() -> void:
	# Arrange: the bound computed as the check computes it (an exact float equality is the boundary itself).
	var bound: float = rad_to_deg(acos(STEEP_WALL_NORMAL_Y))
	# Act
	var at: String = Bake.slope_limit_problem(_slope_ctx(STEEP_WALL_NORMAL_Y, bound))
	var under: String = Bake.slope_limit_problem(_slope_ctx(STEEP_WALL_NORMAL_Y, SLOPE_UNDER_WALL_DEG))
	# Assert
	assert_str(at).contains("at or above acos(wall_flat_normal_y)")
	assert_str(under).is_empty()


func test_lane_key_separation_fail_arrives_as_an_i15_import_line() -> void:
	# Arrange: the shortcut with its key gate 9 inside main's corridor, as a scene through the whole bake.
	var a: CourseAuthoring = BF.shortcut()
	BF.gate(a, BF.SHORT_KEY_INDEX).pose = BF.vertex_pose(KEY_OVERLAP_R, BF.SHORT_VERTICES[1])
	# Act
	var report: Dictionary = _bake(auto_free(TF.scene_of(a)))
	# Assert
	_refused_by(report, "I15", "key gate 9 on lane 1 of fork 2, moved back 2.000 m, overlaps sector ")
	var lines: Array = Array(report["lines"]).filter(func(l: String) -> bool: return l.begins_with("TRACK_IMPORT FAIL I15.lane_key_separation "))
	assert_array(lines).override_failure_message("\n".join(report["lines"])).has_size(1)


func test_fork_lanes_warn_arrives_as_an_i15_import_line_and_is_counted() -> void:
	# Arrange: gate 7 links to two group-0 gates, so its fork has no merge (fork_lanes WARN, not a FAIL). The scene
	# also FAILs I10 (the second line gate's kk_index 50 breaks 0 ... n-1) and CourseRuntime refuses it for I18 (the
	# second line gate's respawn); neither is an I15 line, so I15's own verdict stays WARN.
	var root: Node3D = auto_free(TF.scene_of(BF.two_line_gates()))
	# Act
	var report: Dictionary = _bake(root)
	# Assert
	_expect(report, "I15", Checks.WARN, "I15.fork_lanes fork at gate 7 has no merge before group 0: no lanes")
	var result: String = report["lines"][report["lines"].size() - 1]
	assert_str(result).ends_with(" 1 warn")
