extends GdUnitTestSuite
## Core-rebuild story 037: round trips of the committed exporter fixtures (ADR-0005 Validation Criteria,
## "Integration tests" and "Grep"; ADR-0001 Validation Criteria, axes). The fixtures in
## tests/integration/pipeline/fixtures/ are built by tools/blender/make_fixtures.py through
## tools/blender/export_track.py and imported by `godot --headless --path . --import` with the story 036
## import preset minus import_script/path (the post-import script is story 038's), so these tests read the
## imported scene: node transforms, glTF extras (meta "extras") and mesh arrays. fixtures.json holds
## Blender's own values in Blender axes; this suite converts them with its own basis change (Blender
## (x, y, z) -> Godot (x, z, -y)), so an exporter axis bug would have to be repeated here to hide. Literal
## ADR values (G4) are checked as well. Runs that need Blender live in blender_export_test.gd.
##
## Story criteria -> tests:
##   Exporter (kk_* per schema; axes; 1:1)
##     test_fixture_imports_use_the_preset_without_post_import_script,
##     test_every_exported_node_carries_the_kk_layer_of_its_collection,
##     test_object_facing_blender_plus_y_faces_godot_minus_z_at_one_to_one,
##     test_pose_empties_face_godot_minus_z_with_plus_y_up,
##     test_every_recorded_node_round_trips_its_blender_transform,
##     test_route_curve_is_expanded_at_curve_expand_spacing, test_scratch_and_curve_objects_are_not_exported,
##     test_extras_carry_the_schema_and_kk_values
##   Fixtures: test_manifest_lists_the_four_fixtures
##   Round trips
##     test_asymmetric_track_g4_positions_reproduce, test_far_vertex_round_trips_within_1mm,
##     test_mover_t0_key_equals_its_node, test_mover_pose_at_half_period_matches_blender_sample,
##     test_mover_pose_between_keys_matches_blender_subframe_sample,
##     test_mover_pose_is_continuous_across_the_full_turn_wrap,
##     test_mover_exports_no_animation_and_keeps_its_visual_child,
##     test_failing_fixture_differs_from_its_twin_only_by_its_named_reason
##   Grep: test_grep_rule_passes_on_the_repo_and_fails_on_a_call_outside_tools_blender

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Tools = preload("res://tests/integration/pipeline/pipeline_test_tools.gd")
const Preset = preload("res://tools/track_import_preset.gd")
const Schema = preload("res://src/pipeline/track_schema.gd")
const FIXTURES: String = "res://tests/integration/pipeline/fixtures"
const MANIFEST: String = "res://tests/integration/pipeline/fixtures/fixtures.json"
const LIMITS_PATH: String = "res://assets/data/core/track_import_limits.tres"
const SURFACES_PATH: String = "res://assets/data/core/surface_set.tres"
const NAMES: Array[String] = ["asymmetric_track", "far_vertex", "mover_track", "failing_unknown_surface"]
## ADR-0005 NV-4 and the mover criterion: within 1 mm.
const ROUND_TRIP_TOL_M: float = 0.001
## Float32 comparison tolerance for poses and unit vectors near the origin.
const POSE_TOL: float = 0.0001
## Fewest pose empties the asymmetric track records (track, probe, 4 gates, respawn, 12 grid, item box, area).
const MIN_COURSE_EMPTIES: int = 20
## The grep rule's name in tools/core_greps.sh, split so this file does not trip the rule it tests.
const GREP_RULE: String = "no export_scene" + ".gltf call outside tools/blender/ (ADR-0005, story 037)"
const GREP_SCRATCH: String = "user://exporter_round_trip_grep"
const GREP_TIMEOUT_MS: int = 120000

var _manifest: Dictionary = {}


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	assert_bool(parsed is Dictionary).override_failure_message("%s does not parse" % MANIFEST).is_true()
	_manifest = parsed if parsed is Dictionary else {}


func after() -> void:
	Tools.remove_tree(ProjectSettings.globalize_path(GREP_SCRATCH))


# --- helpers -------------------------------------------------------------------------------------------

## Blender (x, y, z) -> Godot (x, z, -y) as a basis (columns), ADR-0001 section 2.
static func _c() -> Basis:
	return Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))


## A Blender vector in Godot axes.
static func _v(b: Array) -> Vector3:
	return _c() * Vector3(b[0], b[1], b[2])


## A row-major Blender matrix_world (16 numbers) as a Godot transform: C * M * C^-1.
static func _pose(m: Array) -> Transform3D:
	var b: Basis = Basis(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]))
	return Transform3D(_c() * b * _c().inverse(), _c() * Vector3(m[3], m[7], m[11]))


## A Blender key (position, quaternion x y z w) as a Godot transform.
static func _key_pose(p: Vector3, q: Quaternion) -> Transform3D:
	return Transform3D(_c() * Basis(q) * _c().inverse(), _c() * p)


## The node's transform in the scene root's space (the scene is not in the tree).
static func _global(node: Node) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Angle between two bases' rotations, degrees; sign-safe (q and -q are the same rotation) and precise
## near zero: 2 atan2(|v|, |w|) of qa^-1 qb.
static func _angle_deg(a: Basis, b: Basis) -> float:
	var qa: Quaternion = a.orthonormalized().get_rotation_quaternion()
	var qb: Quaternion = b.orthonormalized().get_rotation_quaternion()
	var d: Quaternion = qa.inverse() * qb
	return rad_to_deg(2.0 * atan2(Vector3(d.x, d.y, d.z).length(), absf(d.w)))


func _scene(fixture: String) -> Node:
	var packed: PackedScene = load("%s/%s.glb" % [FIXTURES, fixture]) as PackedScene
	assert_object(packed).override_failure_message(
			"%s.glb is not imported: run godot --headless --path . --import first" % fixture).is_not_null()
	return auto_free(packed.instantiate()) if packed != null else null


## The node called [param node_name] under [param root]; a missing node FAILS (never a silent identity).
func _node(root: Node, node_name: String) -> Node:
	var n: Node = root.find_child(node_name, true, false) if root != null else null
	assert_object(n).override_failure_message("node %s is missing" % node_name).is_not_null()
	return n if n != null else auto_free(Node3D.new())


func _entry(fixture: String) -> Dictionary:
	return _manifest.get("fixtures", {}).get(fixture, {})


func _limits() -> TrackImportLimits:
	var limits: TrackImportLimits = load(LIMITS_PATH) as TrackImportLimits
	assert_object(limits).override_failure_message("%s does not load as TrackImportLimits" % LIMITS_PATH).is_not_null()
	return limits if limits != null else TrackImportLimits.new()


static func _extras(node: Node) -> Dictionary:
	var e: Variant = node.get_meta("extras", {})
	return e if e is Dictionary else {}


## Every node of root carrying glTF extras, by name.
static func _extra_nodes(root: Node) -> Dictionary[String, Node]:
	var out: Dictionary[String, Node] = {}
	for n: Node in root.find_children("*", "", true, false):
		if not _extras(n).is_empty():
			out[String(n.name)] = n
	return out


## The global vertex positions of a MeshInstance3D's surfaces.
static func _global_vertices(node: Node) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var mi: MeshInstance3D = node as MeshInstance3D
	if mi == null or mi.mesh == null:
		return out
	var t: Transform3D = _global(node)
	for s: int in mi.mesh.get_surface_count():
		for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			out.append(t * v)
	return out


static func _nearest(points: PackedVector3Array, target: Vector3) -> float:
	var best: float = INF
	for p: Vector3 in points:
		best = minf(best, p.distance_to(target))
	return best


static func _materials(node: Node) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var mi: MeshInstance3D = node as MeshInstance3D
	if mi != null and mi.mesh != null:
		for s: int in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			out.append(m.resource_name if m != null else "")
	return out


## kk_keys parsed: [t, Vector3 position, Quaternion] per key, in Blender axes.
static func _keys(text: String) -> Array[Array]:
	var out: Array[Array] = []
	for key: String in text.split(";", false):
		var f: PackedFloat64Array = key.split_floats(",", false)
		if f.size() == 8:
			out.append([f[0], Vector3(f[1], f[2], f[3]), Quaternion(f[4], f[5], f[6], f[7])])
	return out


## The closed route polyline of the asymmetric track in Godot axes, and its length.
func _route() -> Array:
	var poly: Array[Vector3] = []
	for p: Array in _entry("asymmetric_track")["routes"]["main"]["points"]:
		poly.append(_v(p))
	var length: float = 0.0
	for i: int in poly.size():
		length += poly[i].distance_to(poly[(i + 1) % poly.size()])
	return [poly, length]



## The number of route points the exporter makes of the asymmetric_track POLY route: round(length / spacing) >= 1
## per segment, a point on every vertex (ADR-0005 s3 Curves v3.4, story 069 AC7).
func _route_point_count(spacing: float) -> int:
	var poly: Array[Vector3] = _route()[0]
	var count: int = 0
	for k: int in poly.size():
		count += maxi(1, roundi(poly[k].distance_to(poly[(k + 1) % poly.size()]) / spacing))
	return count

## The MoverDef of a mover node's extras, converted to Godot axes by this suite.
static func _mover_def(e: Dictionary) -> MoverDef:
	var def: MoverDef = MoverDef.new()
	def.id = int(e["kk_mover_id"])
	def.shape = MoverDef.Shape.BOX
	def.half_extents = Vector3(float(e["kk_size_x"]) / 2.0, float(e["kk_size_z"]) / 2.0, float(e["kk_size_y"]) / 2.0)
	def.period = float(e["kk_period"])
	for key: Array in _keys(str(e["kk_keys"])):
		var pose: Transform3D = _key_pose(key[1], key[2])
		var q: Quaternion = pose.basis.get_rotation_quaternion()
		def.key_t.append(key[0])
		def.key_pos.append(pose.origin)
		def.key_rot.append(Vector4(q.x, q.y, q.z, q.w))
	return def


## mover_pose of [param def] at each time in [param times], through the native CollisionQuery.
func _mover_poses(def: MoverDef, times: Array[float]) -> Array[Transform3D]:
	assert_str(def.layout_error()).is_empty()
	var data: TrackCollisionData = TrackCollisionData.new()
	var movers: Array[MoverDef] = [def]
	data.movers = movers
	var query: CollisionQuery = CollisionQuery.create(data.pack_native())
	assert_object(query).override_failure_message("CollisionQuery.create refused the mover").is_not_null()
	var out: Array[Transform3D] = []
	if query == null:
		return out
	for t: float in times:
		out.append(query.mover_pose(def.id, t))
	query.dispose()
	return out


# --- exporter: preset, layers, axes, kk_* --------------------------------------------------------------

func test_manifest_lists_the_four_fixtures() -> void:
	assert_array(_manifest.get("fixtures", {}).keys()).contains_exactly_in_any_order(NAMES)
	assert_str(str(_manifest.get("blender", ""))).starts_with("5.3")
	for fixture: String in NAMES:
		assert_bool(FileAccess.file_exists("%s/%s.glb" % [FIXTURES, fixture])).is_true()
	assert_str(_entry("failing_unknown_surface").get("expect", "")).is_equal("fail")
	for fixture: String in ["asymmetric_track", "far_vertex", "mover_track"]:
		assert_str(_entry(fixture).get("expect", "")).is_equal("pass")


func test_fixture_imports_use_the_preset_without_post_import_script() -> void:
	for fixture: String in NAMES:
		var cfg: ConfigFile = ConfigFile.new()
		assert_int(cfg.load("%s/%s.glb.import" % [FIXTURES, fixture])).is_equal(OK)
		assert_str(str(cfg.get_value("remap", "importer", ""))).is_equal(Preset.IMPORTER)
		for key: String in Preset.PRESET:
			if key == "import_script/path":
				assert_str(str(cfg.get_value("params", key, ""))).override_failure_message(
						"%s names a post-import script (story 038 adds it)" % fixture).is_empty()
				continue
			assert_that(cfg.get_value("params", key)).override_failure_message(
					"%s.glb.import %s differs from the preset" % [fixture, key]).is_equal(Preset.PRESET[key])


func test_every_exported_node_carries_the_kk_layer_of_its_collection() -> void:
	var layers: Array = Schema.load_file()["layers"]
	var route_points: int = _route_point_count(float(Schema.load_file()["curve_expand_spacing_m"]))
	for fixture: String in NAMES:
		var nodes: Dictionary[String, Node] = _extra_nodes(_scene(fixture))
		var recorded: Dictionary = _entry(fixture)["nodes"]
		for node_name: String in recorded:
			assert_bool(nodes.has(node_name)).override_failure_message("%s: node %s missing" % [fixture, node_name]).is_true()
			if nodes.has(node_name):
				assert_str(str(_extras(nodes[node_name]).get("kk_layer", ""))).is_equal(recorded[node_name]["layer"])
		for node_name: String in nodes:
			assert_bool(layers.has(_extras(nodes[node_name]).get("kk_layer", ""))).override_failure_message(
					"%s: node %s has no valid kk_layer" % [fixture, node_name]).is_true()
		# Exactly the recorded objects plus the expanded route points: nothing extra, nothing lost.
		assert_int(nodes.size()).override_failure_message(fixture).is_equal(recorded.size() + route_points)


func test_object_facing_blender_plus_y_faces_godot_minus_z_at_one_to_one() -> void:
	var root: Node = _scene("asymmetric_track")
	var g4: Dictionary = _entry("asymmetric_track")["g4"]
	var marker: Node = _node(root, g4["marker"])
	var origin: Vector3 = _global(marker).origin
	var verts: PackedVector3Array = _global_vertices(marker)
	# Tip (Blender local +Y, 2 m) lands 2 m along Godot -Z; the mast (local +Z, 1 m) 1 m along +Y.
	assert_float(_nearest(verts, origin + Vector3(0, 0, -2))).is_less_equal(POSE_TOL)
	assert_float(_nearest(verts, origin + Vector3(0, 1, 0))).is_less_equal(POSE_TOL)
	var turned: Node = _node(root, g4["turned"])
	var yaw: float = deg_to_rad(g4["turned_yaw_deg"])
	var t: Transform3D = _global(turned)
	var tip_dir: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw))
	assert_float(_nearest(_global_vertices(turned), t.origin + tip_dir * 2.0)).is_less_equal(POSE_TOL)
	assert_float((-t.basis.z).distance_to(tip_dir)).is_less_equal(POSE_TOL)
	assert_float(t.basis.y.distance_to(Vector3.UP)).is_less_equal(POSE_TOL)
	assert_float(t.basis.get_scale().distance_to(Vector3.ONE)).is_less_equal(POSE_TOL)


func test_pose_empties_face_godot_minus_z_with_plus_y_up() -> void:
	var root: Node = _scene("asymmetric_track")
	var recorded: Dictionary = _entry("asymmetric_track")["nodes"]
	var checked: int = 0
	for node_name: String in recorded:
		if recorded[node_name]["layer"] != "course":
			continue
		var m: Array = recorded[node_name]["matrix"]
		var t: Transform3D = _global(_node(root, node_name))
		# Blender local +Y (column 1) is the travel direction; local +Z (column 2) is up.
		assert_float((-t.basis.z).distance_to(_v([m[1], m[5], m[9]]))).override_failure_message(node_name).is_less_equal(POSE_TOL)
		assert_float(t.basis.y.distance_to(_v([m[2], m[6], m[10]]))).override_failure_message(node_name).is_less_equal(POSE_TOL)
		assert_float(t.basis.get_scale().distance_to(Vector3.ONE)).is_less_equal(POSE_TOL)
		checked += 1
	assert_int(checked).is_greater_equal(MIN_COURSE_EMPTIES)
	var gate: Transform3D = _global(_node(root, "cp_0"))
	assert_float((-gate.basis.z).distance_to(Vector3.FORWARD)).is_less_equal(POSE_TOL)
	assert_float(gate.basis.y.distance_to(Vector3.UP)).is_less_equal(POSE_TOL)


func test_every_recorded_node_round_trips_its_blender_transform() -> void:
	for fixture: String in NAMES:
		var root: Node = _scene(fixture)
		var recorded: Dictionary = _entry(fixture)["nodes"]
		for node_name: String in recorded:
			var want: Transform3D = _pose(recorded[node_name]["matrix"])
			var got: Transform3D = _global(_node(root, node_name))
			assert_float(got.origin.distance_to(want.origin)).override_failure_message("%s %s" % [fixture, node_name]).is_less_equal(POSE_TOL)
			for axis: int in 3:
				assert_float(got.basis[axis].distance_to(want.basis[axis])).override_failure_message(
						"%s %s axis %d" % [fixture, node_name, axis]).is_less_equal(POSE_TOL)


func test_route_curve_is_expanded_at_curve_expand_spacing() -> void:
	var root: Node = _scene("asymmetric_track")
	var route: Array = _route()
	var poly: Array[Vector3] = route[0]
	var spacing: float = Schema.load_file()["curve_expand_spacing_m"]
	var points: Array[Node] = []
	for n: Node in _extra_nodes(root).values():
		if _extras(n).get("kk_type") == "route_point" and _extras(n).get("kk_route") == "main":
			points.append(n)
	points.sort_custom(func(a: Node, b: Node) -> bool: return _extras(a)["kk_index"] < _extras(b)["kk_index"])
	# A POLY route (ADR-0005 s3 Curves v3.4, story 069 AC7): a point on every vertex, each segment split into
	# round(length / spacing) >= 1 equal steps. first[k] is the index of vertex k's point, steps[k] its segment's step.
	var first: Array[int] = []
	var steps: Array[float] = []
	var count: int = 0
	for k: int in poly.size():
		var seg: float = poly[k].distance_to(poly[(k + 1) % poly.size()])
		var n: int = maxi(1, roundi(seg / spacing))
		first.append(count)
		steps.append(seg / n)
		count += n
	assert_int(points.size()).is_equal(count)
	assert_int(count).is_equal(_route_point_count(spacing))
	for k: int in poly.size():
		assert_float(_global(points[first[k]]).origin.distance_to(poly[k])) \
			.override_failure_message("POLY vertex %d is not route point %d" % [k, first[k]]).is_less_equal(ROUND_TRIP_TOL_M)
	var seg_of: int = 0
	for i: int in points.size():
		if seg_of + 1 < first.size() and i >= first[seg_of + 1]:
			seg_of += 1
		var e: Dictionary = _extras(points[i])
		assert_int(int(e["kk_index"])).is_equal(i)
		assert_str(str(e["kk_route_kind"])).is_equal("main")
		assert_str(str(e["kk_layer"])).is_equal("course")
		var t: Transform3D = _global(points[i])
		# On its own segment of the authored route, facing along that segment's travel direction.
		var a: Vector3 = poly[seg_of]
		var b: Vector3 = poly[(seg_of + 1) % poly.size()]
		var on_line: float = t.origin.distance_to(Geometry3D.get_closest_point_to_segment(t.origin, a, b))
		assert_float(on_line).override_failure_message("point %d off its segment %d" % [i, seg_of]).is_less_equal(ROUND_TRIP_TOL_M)
		assert_float((-t.basis.z).distance_to((b - a).normalized())) \
			.override_failure_message("point %d does not face along its segment" % i).is_less_equal(POSE_TOL)
		# One step of its own segment to the next point (the last step of a segment ends on the next vertex).
		var gap: float = t.origin.distance_to(_global(points[(i + 1) % points.size()]).origin)
		assert_float(absf(gap - steps[seg_of])).override_failure_message(
			"points %d and %d are %.4f m apart, segment %d step %.4f m" % [i, i + 1, gap, seg_of, steps[seg_of]]).is_less_equal(ROUND_TRIP_TOL_M)
		assert_float(t.basis.y.distance_to(Vector3.UP)).is_less_equal(POSE_TOL)
	var head: Dictionary = _extras(points[0])
	assert_bool(head.get("kk_closed", false)).is_true()
	assert_float(_global(points[0]).origin.distance_to(poly[0])).is_less_equal(ROUND_TRIP_TOL_M)
	assert_bool(_extras(points[1]).has("kk_closed")).is_false()


func test_scratch_and_curve_objects_are_not_exported() -> void:
	for fixture: String in NAMES:
		var root: Node = _scene(fixture)
		for node_name: String in _entry(fixture).get("scratch", []):
			assert_object(root.find_child(node_name, true, false)).is_null()
		assert_object(root.find_child(_entry(fixture)["routes"]["main"]["curve"], true, false)).is_null()


func test_extras_carry_the_schema_and_kk_values() -> void:
	var root: Node = _scene("asymmetric_track")
	var track: Dictionary = _extras(_node(root, "track"))
	assert_int(int(track["kk_schema"])).is_equal(int(Schema.load_file()["schema"]))
	assert_str(str(track["kk_track_id"])).is_equal("asymmetric_track")
	assert_bool(track["kk_render_collision"]).is_true()
	var gate: Dictionary = _extras(_node(root, "cp_2"))
	assert_str(str(gate["kk_type"])).is_equal("checkpoint")
	assert_float(float(gate["kk_index"])).is_equal(2.0)
	assert_float(float(gate["kk_width"])).is_equal(8.0)
	assert_str(str(_extras(_node(root, "probe"))["kk_surface"])).is_equal("road")
	var grid: int = 0
	for n: Node in _extra_nodes(root).values():
		if _extras(n).get("kk_type") == "grid":
			grid += 1
	assert_int(grid).is_equal(int(Schema.load_file()["types"]["grid"]["count_max"]))


# --- round trips ---------------------------------------------------------------------------------------

func test_asymmetric_track_g4_positions_reproduce() -> void:
	var root: Node = _scene("asymmetric_track")
	# ADR-0005 G4, restated: world (5, 20, 1) -> (5, 1, -20); tip (0, 2, 0) -> (0, 0, -2).
	var marker: Node = _node(root, "g4_marker")
	assert_vector(_global(marker).origin).is_equal_approx(Vector3(5, 1, -20), Vector3.ONE * POSE_TOL)
	assert_float(_nearest(_global_vertices(marker), Vector3(5, 1, -22))).is_less_equal(POSE_TOL)
	# Asymmetric points: a swapped or mirrored axis moves each of them.
	var expect: Dictionary[String, Vector3] = {"grid_00": Vector3(-1.5, 0, 3), "grid_11": Vector3(1.5, 0, 23),
		"probe": Vector3(0, 0.5, -10), "item_box_0": Vector3(0, 0.5, -20), "respawn_0": Vector3(0, 0, 15), "cp_0": Vector3.ZERO}
	for node_name: String in expect:
		assert_vector(_global(_node(root, node_name)).origin).override_failure_message(node_name).is_equal_approx(
				expect[node_name], Vector3.ONE * POSE_TOL)
	var grass: PackedVector3Array = _global_vertices(_node(root, "ground_grass"))
	assert_int(grass.size()).is_greater(0)
	for v: Vector3 in grass:
		assert_float(v.x).is_less_equal(-4.0 + POSE_TOL)


func test_far_vertex_round_trips_within_1mm() -> void:
	var verts: PackedVector3Array = _global_vertices(_node(_scene("far_vertex"), "ground_far"))
	var far: Dictionary = _entry("far_vertex")["far_vertices"]
	for key: String in ["x", "y"]:
		var want: Vector3 = _v(far[key])
		assert_float(maxf(absf(want.x), absf(want.z))).is_greater(1899.0)
		var d: float = _nearest(verts, want)
		assert_float(d).override_failure_message("far vertex %s off by %.6f m" % [key, d]).is_less_equal(ROUND_TRIP_TOL_M)


func test_mover_t0_key_equals_its_node() -> void:
	var root: Node = _scene("mover_track")
	var limits: TrackImportLimits = _limits()
	for entry_key: String in ["mover", "spinner"]:
		var info: Dictionary = _entry("mover_track")[entry_key]
		var node: Node = _node(root, info["node"])
		var e: Dictionary = _extras(node)
		var keys: Array[Array] = _keys(str(e.get("kk_keys", "")))
		assert_int(keys.size()).is_equal(int(info["frame_end"]) - int(info["frame_start"]))
		assert_float(float(e.get("kk_period", 0.0))).is_equal_approx(float(info["period"]), 1e-9)
		for k: int in keys.size():
			assert_float(keys[k][0]).is_equal_approx(k / float(info["fps"]), 1e-6)
		var key0: Transform3D = _key_pose(keys[0][1], keys[0][2])
		var got: Transform3D = _global(node)
		assert_float(got.origin.distance_to(key0.origin)).is_less_equal(limits.mover_key_pos_tol_m)
		assert_float(_angle_deg(got.basis, key0.basis)).is_less_equal(limits.mover_key_rot_tol_deg)
		assert_float(got.origin.distance_to(_pose(info["matrix_t0"]).origin)).is_less_equal(limits.mover_key_pos_tol_m)


func test_mover_pose_at_half_period_matches_blender_sample() -> void:
	var info: Dictionary = _entry("mover_track")["mover"]
	var def: MoverDef = _mover_def(_extras(_node(_scene("mover_track"), info["node"])))
	var times: Array[float] = [def.period * 0.5]
	var got: Array[Transform3D] = _mover_poses(def, times)
	var want: Transform3D = _pose(info["matrix_half"])
	assert_int(got.size()).is_equal(1)
	if got.size() == 1:
		assert_float(got[0].origin.distance_to(want.origin)).is_less_equal(ROUND_TRIP_TOL_M)
		assert_float(_angle_deg(got[0].basis, want.basis)).is_less_equal(_limits().mover_key_rot_tol_deg)
	# The pose really moved: t = period / 2 is not the t = 0 pose.
	assert_float(want.origin.distance_to(_pose(info["matrix_t0"]).origin)).is_greater(1.0)


func test_mover_pose_between_keys_matches_blender_subframe_sample() -> void:
	# The spinner's keys are LINEAR in Blender, so its subframe pose is exactly what piecewise-linear /
	# slerp key evaluation must give (the Bezier gate deviates within a frame, as ADR-0005 accepts).
	var info: Dictionary = _entry("mover_track")["spinner"]
	var def: MoverDef = _mover_def(_extras(_node(_scene("mover_track"), info["node"])))
	var times: Array[float] = [float(info["between_time"])]
	var got: Array[Transform3D] = _mover_poses(def, times)
	var want: Transform3D = _pose(info["matrix_between"])
	assert_int(got.size()).is_equal(1)
	if got.size() == 1:
		assert_float(got[0].origin.distance_to(want.origin)).is_less_equal(ROUND_TRIP_TOL_M)
		assert_float(_angle_deg(got[0].basis, want.basis)).is_less_equal(_limits().mover_key_rot_tol_deg)


func test_mover_pose_is_continuous_across_the_full_turn_wrap() -> void:
	# The spinner turns 360 degrees per period: its last key is 7.5 degrees short of key 0 (= 360). Half a
	# frame into the wrap segment the pose must sit halfway between them, not swing the long way round.
	var info: Dictionary = _entry("mover_track")["spinner"]
	var def: MoverDef = _mover_def(_extras(_node(_scene("mover_track"), info["node"])))
	var frame: float = 1.0 / float(info["fps"])
	var times: Array[float] = [def.period - frame, def.period - frame * 0.5, def.period, def.period + frame * 0.5]
	var got: Array[Transform3D] = _mover_poses(def, times)
	assert_int(got.size()).is_equal(4)
	if got.size() != 4:
		return
	var step_deg: float = 360.0 / (def.key_t.size())
	assert_float(_angle_deg(got[1].basis, got[0].basis)).is_equal_approx(step_deg * 0.5, 0.1)
	assert_float(_angle_deg(got[1].basis, got[2].basis)).is_equal_approx(step_deg * 0.5, 0.1)
	assert_float(_angle_deg(got[3].basis, got[2].basis)).is_equal_approx(step_deg * 0.5, 0.1)
	assert_float(got[1].origin.distance_to((got[0].origin + got[2].origin) * 0.5)).is_less_equal(ROUND_TRIP_TOL_M)


func test_mover_exports_no_animation_and_keeps_its_visual_child() -> void:
	var root: Node = _scene("mover_track")
	assert_array(root.find_children("*", "AnimationPlayer", true, false)).is_empty()
	var mover: Node = _node(root, _entry("mover_track")["mover"]["node"])
	var child: Node = _node(mover, "mover_gate_visual")
	assert_object(child.get_parent()).is_same(mover)
	assert_str(str(_extras(child).get("kk_layer", ""))).is_equal("visual")


func test_failing_fixture_differs_from_its_twin_only_by_its_named_reason() -> void:
	var failure: Dictionary = _entry("failing_unknown_surface")["failure"]
	assert_str(str(failure["check"])).is_equal("I5")
	var bad_nodes: Dictionary[String, Node] = _extra_nodes(_scene("failing_unknown_surface"))
	var twin_nodes: Dictionary[String, Node] = _extra_nodes(_scene("asymmetric_track"))
	var extra: Array[String] = []
	for node_name: String in bad_nodes:
		if not twin_nodes.has(node_name):
			extra.append(node_name)
			continue
		var a: Dictionary = _extras(bad_nodes[node_name]).duplicate()
		var b: Dictionary = _extras(twin_nodes[node_name]).duplicate()
		a.erase("kk_track_id")
		b.erase("kk_track_id")
		assert_dict(a).override_failure_message("node %s differs from its twin" % node_name).is_equal(b)
	assert_array(extra).contains_exactly([failure["node"]])
	assert_int(bad_nodes.size()).is_equal(twin_nodes.size() + 1)
	var surfaces: SurfaceSet = load(SURFACES_PATH) as SurfaceSet
	assert_object(surfaces).is_not_null()
	var registered: PackedStringArray = PackedStringArray()
	for t: SurfaceType in (surfaces.types if surfaces != null else []):
		registered.append("surf_" + String(t.kind))
	assert_array(_materials(bad_nodes.get(failure["node"]))).contains_exactly([failure["material"]])
	assert_bool(registered.has(failure["material"])).is_false()
	for node_name: String in twin_nodes:
		if _extras(twin_nodes[node_name]).get("kk_layer") == "ground":
			for m: String in _materials(twin_nodes[node_name]):
				assert_bool(registered.has(m)).override_failure_message("twin uses unregistered %s" % m).is_true()


# --- grep ----------------------------------------------------------------------------------------------

func _run_greps(root: String) -> PackedStringArray:
	var args: PackedStringArray = [ProjectSettings.globalize_path("res://tools/core_greps.sh")]
	if not root.is_empty():
		args.append(root)
	var run: Dictionary = Tools.run(Tools.git_bash(), args, GREP_TIMEOUT_MS)
	assert_int(run["code"]).override_failure_message("%s did not run core_greps.sh: %s" % [Tools.git_bash(), run["error"]]).is_not_equal(-1)
	return run["lines"]


static func _rule_line(lines: PackedStringArray) -> String:
	for line: String in lines:
		if line.contains(GREP_RULE):
			return line
	return ""


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert_object(f).override_failure_message("cannot write %s" % path).is_not_null()
	if f != null:
		f.store_string(text)
		f.close()


func test_grep_rule_passes_on_the_repo_and_fails_on_a_call_outside_tools_blender() -> void:
	assert_str(_rule_line(_run_greps(""))).starts_with("PASS ")
	var call: String = "bpy.ops.export_scene" + ".gltf(filepath='x')\n"
	var root: String = "%s/%d" % [GREP_SCRATCH, Time.get_ticks_usec()]
	_write(root + "/tools/blender/ok.py", call)
	_write(root + "/prototypes/spike.py", call)
	_write(root + "/src/note.py", "# " + call)
	assert_str(_rule_line(_run_greps(ProjectSettings.globalize_path(root)))).starts_with("PASS ")
	_write(root + "/tools/other.py", call)
	var lines: PackedStringArray = _run_greps(ProjectSettings.globalize_path(root))
	assert_str(_rule_line(lines)).starts_with("FAIL ")
	assert_str("\n".join(lines)).contains("tools/other.py")
