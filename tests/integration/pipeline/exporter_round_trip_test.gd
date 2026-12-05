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
##     test_mover_exports_no_animation_and_keeps_its_visual_child,
##     test_failing_fixture_differs_from_its_twin_only_by_its_named_reason
##   Grep: test_grep_rule_passes_on_the_repo_and_fails_on_a_call_outside_tools_blender

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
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
## The grep rule's name in tools/core_greps.sh, split so this file does not trip the rule it tests.
const GREP_RULE: String = "no export_scene" + ".gltf call outside tools/blender/ (ADR-0005, story 037)"
const GREP_SCRATCH: String = "user://exporter_round_trip_grep"
const GIT_BASH_ENV: String = "GIT_BASH"
const DEFAULT_GIT_BASH: String = "C:/Program Files/Git/bin/bash.exe"

var _manifest: Dictionary = {}


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	var text: String = FileAccess.get_file_as_string(MANIFEST)
	var parsed: Variant = JSON.parse_string(text)
	_manifest = parsed if parsed is Dictionary else {}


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


## Angle between two bases' rotations, degrees.
static func _angle_deg(a: Basis, b: Basis) -> float:
	var qa: Quaternion = a.orthonormalized().get_rotation_quaternion()
	var qb: Quaternion = b.orthonormalized().get_rotation_quaternion()
	return rad_to_deg((qa.inverse() * qb).normalized().get_angle()) if not qa.is_equal_approx(qb) else 0.0


func _scene(fixture: String) -> Node:
	var packed: PackedScene = load("%s/%s.glb" % [FIXTURES, fixture]) as PackedScene
	assert_object(packed).override_failure_message(
			"%s.glb is not imported: run godot --headless --path . --import first" % fixture).is_not_null()
	return auto_free(packed.instantiate()) if packed != null else null


func _entry(fixture: String) -> Dictionary:
	return _manifest.get("fixtures", {}).get(fixture, {})


static func _extras(node: Node) -> Dictionary:
	var e: Variant = node.get_meta("extras", {})
	return e if e is Dictionary else {}


## Every node of root carrying glTF extras, by name.
static func _extra_nodes(root: Node) -> Dictionary:
	var out: Dictionary = {}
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


## kk_keys parsed: Array of [t, Vector3 position, Quaternion] in Blender axes.
static func _keys(text: String) -> Array:
	var out: Array = []
	for key: String in text.split(";", false):
		var f: PackedFloat64Array = key.split_floats(",", false)
		if f.size() == 8:
			out.append([f[0], Vector3(f[1], f[2], f[3]), Quaternion(f[4], f[5], f[6], f[7])])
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
	for fixture: String in NAMES:
		var root: Node = _scene(fixture)
		var nodes: Dictionary = _extra_nodes(root)
		var recorded: Dictionary = _entry(fixture)["nodes"]
		for name: String in recorded:
			assert_bool(nodes.has(name)).override_failure_message("%s: node %s missing" % [fixture, name]).is_true()
			if nodes.has(name):
				assert_str(str(_extras(nodes[name]).get("kk_layer", ""))).is_equal(recorded[name]["layer"])
		for name: String in nodes:
			assert_bool(layers.has(_extras(nodes[name]).get("kk_layer", ""))).override_failure_message(
					"%s: node %s has no valid kk_layer" % [fixture, name]).is_true()


func test_object_facing_blender_plus_y_faces_godot_minus_z_at_one_to_one() -> void:
	var root: Node = _scene("asymmetric_track")
	var g4: Dictionary = _entry("asymmetric_track")["g4"]
	var marker: Node = root.find_child(g4["marker"], true, false)
	var origin: Vector3 = _global(marker).origin
	var verts: PackedVector3Array = _global_vertices(marker)
	# Tip (Blender local +Y, 2 m) lands 2 m along Godot -Z; the mast (local +Z, 1 m) 1 m along +Y.
	assert_float(_nearest(verts, origin + Vector3(0, 0, -2))).is_less_equal(POSE_TOL)
	assert_float(_nearest(verts, origin + Vector3(0, 1, 0))).is_less_equal(POSE_TOL)
	var turned: Node = root.find_child(g4["turned"], true, false)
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
	for name: String in recorded:
		if recorded[name]["layer"] != "course":
			continue
		var m: Array = recorded[name]["matrix"]
		var t: Transform3D = _global(root.find_child(name, true, false))
		# Blender local +Y (column 1) is the travel direction; local +Z (column 2) is up.
		assert_float((-t.basis.z).distance_to(_v([m[1], m[5], m[9]]))).override_failure_message(name).is_less_equal(POSE_TOL)
		assert_float(t.basis.y.distance_to(_v([m[2], m[6], m[10]]))).override_failure_message(name).is_less_equal(POSE_TOL)
		assert_float(t.basis.get_scale().distance_to(Vector3.ONE)).is_less_equal(POSE_TOL)
		checked += 1
	assert_int(checked).is_greater_equal(20)
	var gate: Transform3D = _global(root.find_child("cp_0", true, false))
	assert_float((-gate.basis.z).distance_to(Vector3.FORWARD)).is_less_equal(POSE_TOL)
	assert_float(gate.basis.y.distance_to(Vector3.UP)).is_less_equal(POSE_TOL)


func test_every_recorded_node_round_trips_its_blender_transform() -> void:
	for fixture: String in NAMES:
		var root: Node = _scene(fixture)
		var recorded: Dictionary = _entry(fixture)["nodes"]
		for name: String in recorded:
			var want: Transform3D = _pose(recorded[name]["matrix"])
			var got: Transform3D = _global(root.find_child(name, true, false))
			assert_float(got.origin.distance_to(want.origin)).override_failure_message("%s %s" % [fixture, name]).is_less_equal(POSE_TOL)
			for axis: int in 3:
				assert_float(got.basis[axis].distance_to(want.basis[axis])).override_failure_message(
						"%s %s axis %d" % [fixture, name, axis]).is_less_equal(POSE_TOL)


func test_route_curve_is_expanded_at_curve_expand_spacing() -> void:
	var root: Node = _scene("asymmetric_track")
	var route: Dictionary = _entry("asymmetric_track")["routes"]["main"]
	var poly: Array[Vector3] = []
	for p: Array in route["points"]:
		poly.append(_v(p))
	var length: float = 0.0
	for i: int in poly.size():
		length += poly[i].distance_to(poly[(i + 1) % poly.size()])
	var spacing: float = Schema.load_file()["curve_expand_spacing_m"]
	var points: Array = []
	for n: Node in _extra_nodes(root).values():
		if _extras(n).get("kk_type") == "route_point" and _extras(n).get("kk_route") == "main":
			points.append(n)
	points.sort_custom(func(a: Node, b: Node) -> bool: return _extras(a)["kk_index"] < _extras(b)["kk_index"])
	var count: int = roundi(length / spacing)
	assert_int(points.size()).is_equal(count)
	var step: float = length / count
	for i: int in points.size():
		var e: Dictionary = _extras(points[i])
		assert_int(int(e["kk_index"])).is_equal(i)
		assert_str(str(e["kk_route_kind"])).is_equal("main")
		assert_str(str(e["kk_layer"])).is_equal("course")
		var t: Transform3D = _global(points[i])
		# On a segment of the authored route, facing along that segment's travel direction (at a corner,
		# either of its two segments).
		var on_line: float = INF
		var faces_segment: bool = false
		for j: int in poly.size():
			var a: Vector3 = poly[j]
			var b: Vector3 = poly[(j + 1) % poly.size()]
			var d: float = t.origin.distance_to(Geometry3D.get_closest_point_to_segment(t.origin, a, b))
			on_line = minf(on_line, d)
			if d <= ROUND_TRIP_TOL_M and (-t.basis.z).distance_to((b - a).normalized()) <= POSE_TOL:
				faces_segment = true
		assert_float(on_line).override_failure_message("point %d off the route" % i).is_less_equal(ROUND_TRIP_TOL_M)
		assert_bool(faces_segment).override_failure_message("point %d does not face along its segment" % i).is_true()
		var next: Vector3 = _global(points[(i + 1) % points.size()]).origin
		assert_float(t.origin.distance_to(next)).is_less_equal(step + ROUND_TRIP_TOL_M)
		assert_float(t.basis.y.distance_to(Vector3.UP)).is_less_equal(POSE_TOL)
	var head: Dictionary = _extras(points[0])
	assert_bool(head.get("kk_closed", false)).is_true()
	assert_float(_global(points[0]).origin.distance_to(poly[0])).is_less_equal(ROUND_TRIP_TOL_M)
	assert_bool(_extras(points[1]).has("kk_closed")).is_false()


func test_scratch_and_curve_objects_are_not_exported() -> void:
	for fixture: String in NAMES:
		var root: Node = _scene(fixture)
		for name: String in _entry(fixture).get("scratch", []):
			assert_object(root.find_child(name, true, false)).is_null()
		assert_object(root.find_child(_entry(fixture)["routes"]["main"]["curve"], true, false)).is_null()


func test_extras_carry_the_schema_and_kk_values() -> void:
	var root: Node = _scene("asymmetric_track")
	var track: Dictionary = _extras(root.find_child("track", true, false))
	assert_int(int(track["kk_schema"])).is_equal(int(Schema.load_file()["schema"]))
	assert_str(str(track["kk_track_id"])).is_equal("asymmetric_track")
	assert_bool(track["kk_render_collision"]).is_true()
	var gate: Dictionary = _extras(root.find_child("cp_2", true, false))
	assert_str(str(gate["kk_type"])).is_equal("checkpoint")
	assert_float(float(gate["kk_index"])).is_equal(2.0)
	assert_float(float(gate["kk_width"])).is_equal(8.0)
	assert_str(str(_extras(root.find_child("probe", true, false))["kk_surface"])).is_equal("road")
	assert_int(_extras_count(root, "grid")).is_equal(int(Schema.load_file()["types"]["grid"]["count_max"]))


static func _extras_count(root: Node, kk_type: String) -> int:
	var n: int = 0
	for node: Node in _extra_nodes(root).values():
		if _extras(node).get("kk_type") == kk_type:
			n += 1
	return n


# --- round trips ---------------------------------------------------------------------------------------

func test_asymmetric_track_g4_positions_reproduce() -> void:
	var root: Node = _scene("asymmetric_track")
	# ADR-0005 G4, restated: world (5, 20, 1) -> (5, 1, -20); tip (0, 2, 0) -> (0, 0, -2).
	var marker: Node = root.find_child("g4_marker", true, false)
	assert_vector(_global(marker).origin).is_equal_approx(Vector3(5, 1, -20), Vector3.ONE * POSE_TOL)
	assert_float(_nearest(_global_vertices(marker), Vector3(5, 1, -22))).is_less_equal(POSE_TOL)
	# Asymmetric points: a swapped or mirrored axis moves each of them.
	var expect: Dictionary = {"grid_00": Vector3(-1.5, 0, 3), "grid_11": Vector3(1.5, 0, 18), "probe": Vector3(0, 0.5, -10),
		"item_box_0": Vector3(0, 0.5, -20), "respawn_0": Vector3(0, 0, -5), "cp_0": Vector3.ZERO}
	for name: String in expect:
		assert_vector(_global(root.find_child(name, true, false)).origin).override_failure_message(name).is_equal_approx(
				expect[name], Vector3.ONE * POSE_TOL)
	var grass: PackedVector3Array = _global_vertices(root.find_child("ground_grass", true, false))
	for v: Vector3 in grass:
		assert_float(v.x).is_less_equal(-4.0 + POSE_TOL)


func test_far_vertex_round_trips_within_1mm() -> void:
	var root: Node = _scene("far_vertex")
	var verts: PackedVector3Array = _global_vertices(root.find_child("ground_far", true, false))
	var far: Dictionary = _entry("far_vertex")["far_vertices"]
	for key: String in ["x", "y"]:
		var want: Vector3 = _v(far[key])
		assert_float(maxf(absf(want.x), absf(want.z))).is_greater(1899.0)
		var d: float = _nearest(verts, want)
		assert_float(d).override_failure_message("far vertex %s off by %.6f m" % [key, d]).is_less_equal(ROUND_TRIP_TOL_M)


func test_mover_t0_key_equals_its_node() -> void:
	var root: Node = _scene("mover_track")
	var info: Dictionary = _entry("mover_track")["mover"]
	var node: Node = root.find_child(info["node"], true, false)
	var e: Dictionary = _extras(node)
	var keys: Array = _keys(str(e.get("kk_keys", "")))
	assert_int(keys.size()).is_equal(int(info["frame_end"]) - int(info["frame_start"]))
	assert_float(float(e.get("kk_period", 0.0))).is_equal_approx(float(info["period"]), 1e-9)
	for k: int in keys.size():
		assert_float(keys[k][0]).is_equal_approx(k / float(info["fps"]), 1e-6)
	var limits: TrackImportLimits = load(LIMITS_PATH)
	var key0: Transform3D = _key_pose(keys[0][1], keys[0][2])
	var got: Transform3D = _global(node)
	assert_float(got.origin.distance_to(key0.origin)).is_less_equal(limits.mover_key_pos_tol_m)
	assert_float(_angle_deg(got.basis, key0.basis)).is_less_equal(limits.mover_key_rot_tol_deg)
	assert_float(got.origin.distance_to(_pose(info["matrix_t0"]).origin)).is_less_equal(limits.mover_key_pos_tol_m)


func test_mover_pose_at_half_period_matches_blender_sample() -> void:
	var root: Node = _scene("mover_track")
	var info: Dictionary = _entry("mover_track")["mover"]
	var e: Dictionary = _extras(root.find_child(info["node"], true, false))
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
	assert_str(def.layout_error()).is_empty()
	var data: TrackCollisionData = TrackCollisionData.new()
	var movers: Array[MoverDef] = [def]
	data.movers = movers
	var query: CollisionQuery = CollisionQuery.create(data.pack_native())
	var got: Transform3D = query.mover_pose(def.id, def.period * 0.5)
	query.dispose()
	var want: Transform3D = _pose(info["matrix_half"])
	var limits: TrackImportLimits = load(LIMITS_PATH)
	assert_float(got.origin.distance_to(want.origin)).is_less_equal(ROUND_TRIP_TOL_M)
	assert_float(_angle_deg(got.basis, want.basis)).is_less_equal(limits.mover_key_rot_tol_deg)
	# The pose really moved: t = period / 2 is not the t = 0 pose.
	assert_float(want.origin.distance_to(_pose(info["matrix_t0"]).origin)).is_greater(1.0)


func test_mover_exports_no_animation_and_keeps_its_visual_child() -> void:
	var root: Node = _scene("mover_track")
	assert_array(root.find_children("*", "AnimationPlayer", true, false)).is_empty()
	var mover: Node = root.find_child(_entry("mover_track")["mover"]["node"], true, false)
	var child: Node = mover.find_child("mover_gate_visual", false, false)
	assert_object(child).is_not_null()
	assert_str(str(_extras(child).get("kk_layer", ""))).is_equal("visual")


func test_failing_fixture_differs_from_its_twin_only_by_its_named_reason() -> void:
	var failure: Dictionary = _entry("failing_unknown_surface")["failure"]
	assert_str(str(failure["check"])).is_equal("I5")
	var bad_nodes: Dictionary = _extra_nodes(_scene("failing_unknown_surface"))
	var twin_nodes: Dictionary = _extra_nodes(_scene("asymmetric_track"))
	var extra: Array = []
	for name: String in bad_nodes:
		if not twin_nodes.has(name):
			extra.append(name)
			continue
		var a: Dictionary = _extras(bad_nodes[name]).duplicate()
		var b: Dictionary = _extras(twin_nodes[name]).duplicate()
		a.erase("kk_track_id")
		b.erase("kk_track_id")
		assert_dict(a).override_failure_message("node %s differs from its twin" % name).is_equal(b)
	assert_array(extra).contains_exactly([failure["node"]])
	assert_int(bad_nodes.size()).is_equal(twin_nodes.size() + 1)
	var registered: PackedStringArray = PackedStringArray()
	for t: SurfaceType in (load(SURFACES_PATH) as SurfaceSet).types:
		registered.append("surf_" + String(t.kind))
	assert_array(_materials(bad_nodes[failure["node"]])).contains_exactly([failure["material"]])
	assert_bool(registered.has(failure["material"])).is_false()
	for name: String in twin_nodes:
		if _extras(twin_nodes[name]).get("kk_layer") == "ground":
			for m: String in _materials(twin_nodes[name]):
				assert_bool(registered.has(m)).override_failure_message("twin uses unregistered %s" % m).is_true()


# --- grep ----------------------------------------------------------------------------------------------

## Git Bash: the GIT_BASH environment variable, else DEFAULT_GIT_BASH. A plain "bash" on Windows can be
## WSL's, which cannot open C:/ paths.
func _bash() -> String:
	var path: String = OS.get_environment(GIT_BASH_ENV)
	return path if not path.is_empty() else DEFAULT_GIT_BASH


func _run_greps(root: String) -> PackedStringArray:
	var out: Array = []
	var args: PackedStringArray = [ProjectSettings.globalize_path("res://tools/core_greps.sh")]
	if not root.is_empty():
		args.append(root)
	assert_bool(FileAccess.file_exists(_bash())).override_failure_message(
			"Git Bash not found at '%s': set %s to bash.exe" % [_bash(), GIT_BASH_ENV]).is_true()
	OS.execute(_bash(), args, out, true)
	return PackedStringArray(str(out[0]).replace("\r", "").split("\n", false)) if out.size() > 0 else PackedStringArray()


static func _rule_line(lines: PackedStringArray) -> String:
	for line: String in lines:
		if line.contains(GREP_RULE):
			return line
	return ""


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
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
	for f: String in ["/tools/blender/ok.py", "/prototypes/spike.py", "/src/note.py", "/tools/other.py"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(root + f))
