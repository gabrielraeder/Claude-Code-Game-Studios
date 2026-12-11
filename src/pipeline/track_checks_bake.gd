@tool
extends RefCounted
## The post-import checks I9-I16 of the Blender track pipeline (ADR-0005 section 5), the ones that need the
## parsed CourseAuthoring, the baked TrackCollisionData or a CollisionQuery. Pure static functions: no file
## I/O, no state between calls. track_baker.gd runs them after I1-I8 (track_checks.gd) and prints every
## check through track_checks.gd's summarize(), so the output format, the 20-line cap, the escaping and the
## NOT_ASSESSED semantics are story 038's. Core-rebuild story 039.
##
## Loaded by preload path, never by class_name (ADR-0005 NV-7). Inputs arrive in the same context
## Dictionary as I1-I8 (the CTX_* keys of track_checks.gd plus the ones below).
## [codeblock]
## const Bake = preload("res://src/pipeline/track_checks_bake.gd")
## var r: Dictionary = Bake.check_i14_no_collision_nodes(scene_root)
## [/codeblock]

const _Checks = preload("res://src/pipeline/track_checks.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")
const _BootCheck = preload("res://src/core/collision/collision_boot_check.gd")
const _CollisionData = preload("res://src/core/collision/track_collision_data.gd")
const _MoverDef = preload("res://src/core/collision/mover_def.gd")
const _Authoring = preload("res://src/core/course/course_authoring.gd")
const _Builder = preload("res://src/core/course/course_builder.gd")
const _BuildContext = preload("res://src/core/course/course_build_context.gd")
const _BuildSettings = preload("res://src/core/course/course_build_settings.gd")
const _CheckLine = preload("res://src/core/course/course_check_line.gd")
const _Route = preload("res://src/core/course/course_route.gd")
const _CourseData = preload("res://src/core/course/course_data.gd")
const _SurfaceSet = preload("res://src/data/surface_set.gd")
const _WallAttrSet = preload("res://src/core/collision/wall_attr_set.gd")
const _VehicleStats = preload("res://src/data/vehicle_stats.gd")
const _Waivers = preload("res://src/pipeline/legacy_track_waivers.gd")

## Context keys added by story 039 (track_checks.gd holds the I1-I8 ones).
## The SurfaceSet instance (assets/data/core/surface_set.tres).
const CTX_SURFACE_SET: String = "surface_set"
## The WallAttrSet instance (assets/data/core/wall_attr_set.tres).
const CTX_WALL_SET: String = "wall_attr_set"
## Array of the VehicleStats the CourseBuilder context and I16 read (assets/data/core/vehicles/).
const CTX_VEHICLES: String = "vehicles"
## The CourseBuildSettings instance (assets/data/core/course_build_settings.tres).
const CTX_BUILD_SETTINGS: String = "build_settings"
## Dictionary setting path -> value of the project's physics settings (CollisionBootCheck.current_settings()).
const CTX_PHYSICS: String = "physics_settings"
## Context key: the LegacyTrackWaivers instance (assets/data/core/legacy_track_waivers.tres). Absent: no waiver
## applies (the strict rules); present but null: the file did not load, an I2 NOT_ASSESSED line (TrackBaker).
const CTX_WAIVERS: String = "legacy_waivers"
## Context key: the kk_track_id of the track being baked (StringName), set by TrackBaker for the waivers.
const CTX_TRACK_ID: String = "track_id"
## The simulation tick (s), ADR-0001 (60 Hz; RaceClock.SIM_DT), for the I16 slope ray-reach bound. Not tuning.
const SIM_DT: float = 1.0 / 60.0

## The checks of this file in print order, id -> name (ADR-0005 section 5).
const CHECKS: Dictionary = {
	"I9": "Wall normals", "I10": "Required empties", "I11": "Probe", "I12": "Triangle budget",
	"I13": "Movers", "I14": "No collision nodes", "I15": "Course", "I16": "Climbable",
	"I18": "Sector coverage and metric",
}
## I10: fewest points of the main route (ADR-0005 I10). A format rule, not tuning.
const MIN_MAIN_POINTS: int = 3
## Smallest wall triangle normal length treated as a triangle (cross product, m^2); below it the triangle
## has no direction and I9 skips it (Jolt drops it, ADR-0002 Verified 1). An epsilon, not tuning.
const NORMAL_EPSILON: float = 1e-12
## I18: two points closer than this (m) are one point, and a piece of line shorter than this gives no metric
## ratio (float noise, not tuning).
const I18_MIN_PIECE_M: float = 1e-4
## The node classes I14 refuses (ADR-0002: no collision nodes; NV-3).
const FORBIDDEN_CLASSES: Array[String] = ["CollisionShape3D", "CollisionObject3D", "NavigationRegion3D"]

## The keys and values the I10, I13 and parse rules name (each defined in the schema).
const TYPE_CHECKPOINT: String = "checkpoint"
const TYPE_GRID: String = "grid"
const TYPE_ITEM_BOX: String = "item_box"
const TYPE_AREA: String = "area"
const LAYER_VISUAL: String = "visual"
const KEY_SLOT: String = "kk_slot"
const KEY_MOVER_ID: String = "kk_mover_id"
const KEY_SHAPE: String = "kk_shape"
const KEY_PERIOD: String = "kk_period"
const KEY_SOLID: String = "kk_solid"
const KEY_SIZE_X: String = "kk_size_x"
const KEY_SIZE_Y: String = "kk_size_y"
const KEY_SIZE_Z: String = "kk_size_z"
const KEY_RADIUS: String = "kk_radius"
const KEY_HEIGHT: String = "kk_height"
const SHAPE_BOX: String = "box"
const SHAPE_CAPSULE: String = "capsule"
const SHAPE_CYLINDER: String = "cylinder"


# --- conversions (ADR-0005 section 2, Movers) ---------------------------------------------------------------

## A Blender-space position as Godot: (x, y, z) -> (x, z, -y), the glTF basis change.
static func godot_position(b: Vector3) -> Vector3:
	return Vector3(b.x, b.z, -b.y)


## A Blender-space rotation as Godot: basis B -> C.B.C^-1 with C (x, y, z) -> (x, z, -y), a proper rotation,
## so the quaternion's vector part maps like a position.
static func godot_rotation(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, q.z, -q.y, q.w)


## The MoverDef shape of a kk_shape value, or -1 for an unknown one.
static func mover_shape(kk_shape: Variant) -> int:
	if kk_shape == SHAPE_BOX:
		return _MoverDef.Shape.BOX
	if kk_shape == SHAPE_CAPSULE:
		return _MoverDef.Shape.CAPSULE
	if kk_shape == SHAPE_CYLINDER:
		return _MoverDef.Shape.CYLINDER
	return -1


## The MoverDef of mover extras [param e] (ADR-0005 section 2): id, shape and size converted (box full size
## (sx, sy, sz) in Blender axes -> half extents (sx/2, sz/2, sy/2); cylinder half_height = kk_height / 2;
## capsule half_height = (kk_height - 2 kk_radius) / 2), kk_solid (schema default when absent), period and the
## kk_keys converted to Godot space. Surface and wall-attribute ids stay at MoverDef's defaults (no kk_ key
## sets them). Null when kk_keys does not parse. The caller checks layout_error().
static func mover_def(e: Dictionary, solid_default: bool) -> _MoverDef:
	var parsed: Dictionary = _Checks.parse_mover_keys(str(e.get(_Checks.KEY_KEYS, "")))
	if not (parsed["problem"] as String).is_empty():
		return null
	var m: _MoverDef = _MoverDef.new()
	m.id = int(round(float(e.get(KEY_MOVER_ID, 0))))
	m.shape = maxi(mover_shape(e.get(KEY_SHAPE)), 0) as _MoverDef.Shape
	m.solid = bool(e.get(KEY_SOLID, solid_default))
	m.period = float(e.get(KEY_PERIOD, 0.0)) if _Checks.is_number(e.get(KEY_PERIOD)) else 0.0
	if e.get(KEY_SHAPE) == SHAPE_BOX:
		m.half_extents = Vector3(_num(e, KEY_SIZE_X), _num(e, KEY_SIZE_Z), _num(e, KEY_SIZE_Y)) * 0.5
	else:
		m.radius = _num(e, KEY_RADIUS)
		var height: float = _num(e, KEY_HEIGHT)
		m.half_height = (height - 2.0 * m.radius) * 0.5 if e.get(KEY_SHAPE) == SHAPE_CAPSULE else height * 0.5
	var t: PackedFloat32Array = PackedFloat32Array()
	var pos: PackedVector3Array = PackedVector3Array()
	var rot: PackedVector4Array = PackedVector4Array()
	for key: Array in parsed["keys"]:
		var q: Quaternion = godot_rotation(key[2])
		t.append(key[0])
		pos.append(godot_position(key[1]))
		rot.append(Vector4(q.x, q.y, q.z, q.w))
	m.key_t = t
	m.key_pos = pos
	m.key_rot = rot
	return m


## The polyline [param points] resampled every [param spacing] m along its length (closing back to the
## first point when [param closed]); every authored point is kept. Pure geometry.
static func densify(points: PackedVector3Array, closed: bool, spacing: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var n: int = points.size()
	if n == 0 or not (spacing > 0.0):
		return points
	var segs: int = n if closed and n > 1 else n - 1
	for i: int in segs:
		var a: Vector3 = points[i]
		var b: Vector3 = points[(i + 1) % n]
		var steps: int = maxi(1, ceili(a.distance_to(b) / spacing))
		for k: int in steps:
			out.append(a.lerp(b, float(k) / float(steps)))
	if not closed or n == 1:
		out.append(points[n - 1])
	return out


## Every route of [param authoring] densified at [param spacing] (main routes and kk_closed routes closed).
static func route_samples(authoring: _Authoring, spacing: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for route: _Authoring.Route in authoring.routes:
		out.append_array(densify(route.points, route.closed or route.kind == _Route.KIND_MAIN, spacing))
	return out


# --- I9 Wall normals ------------------------------------------------------------------------------------------

## I9 (runs after the CourseAuthoring parse): every wall triangle's front half-space (Godot front face,
## normal = (c - a) x (b - a)) holds a route sample (all routes densified to sample_spacing_m) within
## wall_route_max_dist_m and with |dy| <= wall_route_max_dy_m, else FAIL "faces away from every route" (G9).
## WARN when the nearest such sample is behind it, and when |normal.y| > wall_flat_normal_y. A track with no
## wall triangle PASSes (walls are optional). NOT_ASSESSED without limits, settings, a parsed authoring or
## any route point.
static func check_i9_wall_normals(root: Node, ctx: Dictionary, authoring: _Authoring) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = _Checks.limits_problem(ctx) + settings_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	if authoring == null:
		return _na(r, "the CourseAuthoring parse did not run (I1 or I3 failed), so there are no routes")
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var samples: PackedVector3Array = route_samples(authoring, (ctx[CTX_BUILD_SETTINGS] as _BuildSettings).sample_spacing_m)
	if samples.is_empty():
		return _na(r, "no route point, so wall facing cannot be judged")
	var cell: float = limits.wall_route_max_dist_m
	var buckets: Dictionary = {}
	for s: Vector3 in samples:
		var k: Vector2i = Vector2i(floori(s.x / cell), floori(s.z / cell))
		if not buckets.has(k):
			buckets[k] = PackedVector3Array()
		buckets[k].append(s)
	var tested: int = 0
	var waived: Array[String] = []
	for n: Node in _Checks.nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or _Checks.extras_of(n).get(_Checks.KEY_LAYER) != _Checks.LAYER_WALLS:
			continue
		var max_dist: float = wall_route_limit(ctx, StringName(n.name))
		if max_dist != limits.wall_route_max_dist_m:
			waived.append("%s %s m" % [n.name, max_dist])
		var xf: Transform3D = _Checks.global_xform(root, n)
		for s: int in mi.mesh.get_surface_count():
			var tri: PackedVector3Array = _Checks.surface_triangles(mi.mesh, s, xf)
			for i: int in range(0, tri.size() - 2, 3):
				@warning_ignore("integer_division")
				tested += _wall_triangle(r, buckets, limits, max_dist, "%s surface %d triangle %d" % [_Checks.node_name(root, n), s, i / 3], tri[i], tri[i + 1], tri[i + 2])
	r[_Checks.PASS] = "%d wall triangles face a route sample (%d samples)%s" % [tested, samples.size(),
			"" if waived.is_empty() else "; legacy waiver wall_route_max_dist_m: " + ", ".join(waived)]
	return r


## I9's wall_route_max_dist_m for the wall mesh [param mesh] (the imported node name): the legacy waiver
## scoped to that mesh of the baked track (ADR-0005 I9 v3.4), else the shared TrackImportLimits value.
static func wall_route_limit(ctx: Dictionary, mesh: StringName) -> float:
	var shared: float = (ctx[_Checks.CTX_LIMITS] as _Limits).wall_route_max_dist_m
	var waivers: _Waivers = ctx.get(CTX_WAIVERS) as _Waivers
	if waivers == null:
		return shared
	return waivers.limit_for(StringName(str(ctx.get(CTX_TRACK_ID, ""))), &"wall_route_max_dist_m", mesh, shared)


## One wall triangle against the bucketed samples; returns 1 when it was tested (0 when degenerate).
static func _wall_triangle(r: Dictionary, buckets: Dictionary, limits: _Limits, max_dist: float, label: String, a: Vector3, b: Vector3, c: Vector3) -> int:
	var nrm: Vector3 = (c - a).cross(b - a)
	if not (nrm.length() > NORMAL_EPSILON):
		return 0
	nrm = nrm.normalized()
	var centre: Vector3 = (a + b + c) / 3.0
	var cell: float = limits.wall_route_max_dist_m
	var home: Vector2i = Vector2i(floori(centre.x / cell), floori(centre.z / cell))
	var reach: int = maxi(1, ceili(max_dist / cell))
	var front: bool = false
	var nearest: float = INF
	var nearest_front: bool = false
	for dx: int in range(-reach, reach + 1):
		for dz: int in range(-reach, reach + 1):
			for p: Vector3 in buckets.get(home + Vector2i(dx, dz), PackedVector3Array()):
				var d: Vector3 = p - centre
				var dist: float = d.length()
				if not (absf(d.y) <= limits.wall_route_max_dy_m and dist <= max_dist):
					continue
				front = front or d.dot(nrm) > 0.0
				if dist < nearest:
					nearest = dist
					nearest_front = d.dot(nrm) > 0.0
	if not front:
		r[_Checks.FAIL].append("%s at %s (Blender) faces away from every route (no route sample within %s m and %s m height in front of it; flip its normal)" % [
				label, _Checks.blender(centre), max_dist, limits.wall_route_max_dy_m])
	elif not nearest_front:
		r[_Checks.WARN].append("%s at %s (Blender): the nearest route sample is behind it (a possibly flipped median face)" % [label, _Checks.blender(centre)])
	if not (absf(nrm.y) <= limits.wall_flat_normal_y):
		r[_Checks.WARN].append("%s at %s (Blender) has |normal.y| %.3f > wall_flat_normal_y %s (too flat for a wall; ground rays do not see walls)" % [
				label, _Checks.blender(centre), absf(nrm.y), limits.wall_flat_normal_y])
	return 1


# --- I10 Required empties -------------------------------------------------------------------------------------

## I10: the empty counts of the schema (count_min, count_max per kk_type: track 1, probe 1, checkpoints >= 3,
## grid 12, respawn >= 1); checkpoint kk_index values 0 ... n-1, each once; grid kk_slot values 0 ... 11, each
## once; at least one main route, each with >= MIN_MAIN_POINTS points with kk_index 0 ... n-1; no repeated
## kk_mover_id. WARN with no item_box. Values that are not numbers are left to I3. NOT_ASSESSED without a
## usable schema.
static func check_i10_required(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = _Checks.schema_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var types: Dictionary = ctx[_Checks.CTX_SCHEMA]["types"]
	for kk_type: String in types:
		var count: int = _Checks.course_nodes_of_type(root, kk_type).size()
		var lo: int = int(types[kk_type]["count_min"])
		var hi: int = int(types[kk_type]["count_max"])
		if count < lo:
			r[_Checks.FAIL].append("%d %s empties (at least %d)" % [count, kk_type, lo])
		elif hi >= 0 and count > hi:
			r[_Checks.FAIL].append("%d %s empties (at most %d)" % [count, kk_type, hi])
	_contiguous(r, "%s %s" % [TYPE_CHECKPOINT, _Checks.KEY_INDEX], _ints(root, TYPE_CHECKPOINT, _Checks.KEY_INDEX), 0)
	_contiguous(r, "%s %s" % [TYPE_GRID, KEY_SLOT], _ints(root, TYPE_GRID, KEY_SLOT), _CourseData.GRID_SLOTS)
	_main_route_problems(r, root)
	for dup: String in _duplicates(_ints(root, _Checks.TYPE_MOVER, KEY_MOVER_ID)):
		r[_Checks.FAIL].append("%s %s is used by more than one mover" % [KEY_MOVER_ID, dup])
	if _Checks.course_nodes_of_type(root, TYPE_ITEM_BOX).is_empty():
		r[_Checks.WARN].append("no %s empty" % TYPE_ITEM_BOX)
	r[_Checks.PASS] = "every required empty is present, with contiguous indices"
	return r


## The numeric [param key] of every course empty of [param kk_type], rounded, sorted.
static func _ints(root: Node, kk_type: String, key: String) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for n: Node in _Checks.course_nodes_of_type(root, kk_type):
		var v: Variant = _Checks.extras_of(n).get(key)
		if _Checks.is_number(v) and is_finite(float(v)):
			out.append(int(round(float(v))))
	out.sort()
	return out


## A FAIL unless [param values] (sorted) are 0 ... n-1 each once; [param expect] > 0 also fixes n.
static func _contiguous(r: Dictionary, label: String, values: PackedInt32Array, expect: int) -> void:
	var n: int = expect if expect > 0 else values.size()
	var wanted: PackedInt32Array = PackedInt32Array(range(n))
	if values != wanted:
		r[_Checks.FAIL].append("%s values are %s (must be 0 ... %d, each once)" % [label, str(Array(values)), n - 1])


## The repeated values of sorted [param values], as text.
static func _duplicates(values: PackedInt32Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for i: int in range(1, values.size()):
		if values[i] == values[i - 1] and not out.has(str(values[i])):
			out.append(str(values[i]))
	return out


## At least one main route; each main route has MIN_MAIN_POINTS or more points, kk_index 0 ... n-1.
static func _main_route_problems(r: Dictionary, root: Node) -> void:
	var mains: Dictionary = {}
	for n: Node in _Checks.course_nodes_of_type(root, _Checks.TYPE_ROUTE_POINT):
		var e: Dictionary = _Checks.extras_of(n)
		if e.get(_Checks.KEY_ROUTE_KIND) != _Checks.ROUTE_MAIN or not (e.get(_Checks.KEY_ROUTE) is String):
			continue
		if not mains.has(e[_Checks.KEY_ROUTE]):
			mains[e[_Checks.KEY_ROUTE]] = PackedInt32Array()
		if _Checks.is_number(e.get(_Checks.KEY_INDEX)) and is_finite(float(e[_Checks.KEY_INDEX])):
			mains[e[_Checks.KEY_ROUTE]].append(int(round(float(e[_Checks.KEY_INDEX]))))
	if mains.is_empty():
		r[_Checks.FAIL].append("no %s route (%s = %s)" % [_Checks.ROUTE_MAIN, _Checks.KEY_ROUTE_KIND, _Checks.ROUTE_MAIN])
	for id: Variant in mains:
		var idx: PackedInt32Array = mains[id]
		idx.sort()
		if idx.size() < MIN_MAIN_POINTS:
			r[_Checks.FAIL].append("%s route %s has %d points (at least %d)" % [_Checks.ROUTE_MAIN, id, idx.size(), MIN_MAIN_POINTS])
		_contiguous(r, "%s route %s %s" % [_Checks.ROUTE_MAIN, id, _Checks.KEY_INDEX], idx, 0)


# --- I11 Probe ------------------------------------------------------------------------------------------------

## I11 (with I17): a CollisionQuery built from the just-baked [param data] by CollisionBootCheck.checked_query
## (the code the game runs): the probe ray down probe_max_drop_m must hit static ground of the probe's surface
## with an upward normal, and every id must be registered. Also checks the project's face-index setting
## (ctx physics settings against CollisionBootCheck's pinned value). Returns {result, query}: the query is
## kept (the caller disposes it) only on a PASS. NOT_ASSESSED when [param blocked] names a failed earlier
## check, or without data, limits, registries or physics settings.
static func check_i11_probe(ctx: Dictionary, data: _CollisionData, blocked: String) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = blocked
	if why.is_empty():
		why = _Checks.limits_problem(ctx) + _registry_instances_problem(ctx)
	if why.is_empty() and data == null:
		why = "no TrackCollisionData was baked"
	var physics: Variant = ctx.get(CTX_PHYSICS)
	if why.is_empty() and not (physics is Dictionary and (physics as Dictionary).has(_BootCheck.FACE_INDEX_SETTING)):
		why = "no project physics settings, so %s is unknown" % _BootCheck.FACE_INDEX_SETTING
	if not why.is_empty():
		return {"result": _na(r, why), "query": null}
	var expected: Variant = _BootCheck.PINNED_SETTINGS[_BootCheck.FACE_INDEX_SETTING]
	if physics[_BootCheck.FACE_INDEX_SETTING] != expected:
		r[_Checks.FAIL].append("project setting %s is %s (must be %s: ground hits need the face index)" % [
				_BootCheck.FACE_INDEX_SETTING, str(physics[_BootCheck.FACE_INDEX_SETTING]), str(expected)])
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var checked: _BootCheck.CheckedQuery = _BootCheck.checked_query(data, ctx[CTX_SURFACE_SET], ctx[CTX_WALL_SET], limits.probe_max_drop_m)
	if not checked.problem.is_empty():
		r[_Checks.FAIL].append("probe at %s (Blender): %s" % [_Checks.blender(data.probe_point), checked.problem])
	r[_Checks.PASS] = "probe at %s (Blender) hits surface id %d within %s m" % [_Checks.blender(data.probe_point), data.probe_surface_id, limits.probe_max_drop_m]
	if not (r[_Checks.FAIL] as PackedStringArray).is_empty():
		if checked.query != null:
			checked.query.dispose()
		return {"result": r, "query": null}
	return {"result": r, "query": checked.query}


# --- I12 Triangle budget --------------------------------------------------------------------------------------

## The triangle count of every mesh node of [param layer] under [param root].
static func layer_triangles(root: Node, layer: String) -> int:
	var count: int = 0
	for n: Node in _Checks.nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or _Checks.extras_of(n).get(_Checks.KEY_LAYER) != layer:
			continue
		for s: int in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			var size: int = (index as PackedInt32Array).size() if index != null and not (index as PackedInt32Array).is_empty() else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			@warning_ignore("integer_division")
			count += size / 3
	return count


## I12: ground + wall triangles above collision_tris_fail FAIL, above collision_tris_warn WARN (ADR-0002
## measured a flat query cost up to 154k). The Visual count is printed as an observation. NOT_ASSESSED
## without usable limits.
static func check_i12_budget(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = _Checks.limits_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var ground: int = layer_triangles(root, _Checks.LAYER_GROUND)
	var walls: int = layer_triangles(root, _Checks.LAYER_WALLS)
	var total: int = ground + walls
	var text: String = "%d collision triangles (ground %d, walls %d); visual %d (observation; its budget is Track Art's)" % [
			total, ground, walls, layer_triangles(root, LAYER_VISUAL)]
	if total > limits.collision_tris_fail:
		r[_Checks.FAIL].append("%s, over collision_tris_fail %d" % [text, limits.collision_tris_fail])
	elif total > limits.collision_tris_warn:
		r[_Checks.WARN].append("%s, over collision_tris_warn %d" % [text, limits.collision_tris_warn])
	r[_Checks.PASS] = text
	return r


# --- I13 Movers -----------------------------------------------------------------------------------------------

## I13: every mover empty has a shape of the three, sizes > 0 (a capsule's kk_height >= 2 kk_radius),
## exporter-written kk_keys that parse (the one parser, parse_mover_keys) with >= MoverDef.MIN_KEYS records
## whose times start at 0 and strictly increase, kk_period > 0 and above the last key time, and its t = 0
## key, converted to Godot space, equal to the imported node's transform within mover_key_pos_tol_m and
## mover_key_rot_tol_deg; ids are unique; the converted MoverDef passes its layout check. A track without
## movers PASSes. NOT_ASSESSED without usable limits or schema.
static func check_i13_movers(root: Node, ctx: Dictionary) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = _Checks.limits_problem(ctx) + _Checks.schema_problem(ctx)
	if not why.is_empty():
		return _na(r, why)
	var movers: Array[Node] = _Checks.course_nodes_of_type(root, _Checks.TYPE_MOVER)
	for n: Node in movers:
		_mover_problems(r, _Checks.node_name(root, n), _Checks.extras_of(n), _Checks.global_xform(root, n), ctx)
	for dup: String in _duplicates(_ints(root, _Checks.TYPE_MOVER, KEY_MOVER_ID)):
		r[_Checks.FAIL].append("%s %s is used by more than one mover" % [KEY_MOVER_ID, dup])
	r[_Checks.PASS] = "%d movers have valid shapes and keys" % movers.size()
	return r


static func _mover_problems(r: Dictionary, name: String, e: Dictionary, xf: Transform3D, ctx: Dictionary) -> void:
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var shape: Variant = e.get(KEY_SHAPE)
	if mover_shape(shape) < 0:
		r[_Checks.FAIL].append("%s %s is %s (must be %s, %s or %s)" % [name, KEY_SHAPE, str(shape), SHAPE_BOX, SHAPE_CAPSULE, SHAPE_CYLINDER])
		return
	var sizes: Array = [KEY_SIZE_X, KEY_SIZE_Y, KEY_SIZE_Z] if shape == SHAPE_BOX else [KEY_RADIUS, KEY_HEIGHT]
	for key: String in sizes:
		if not (_num(e, key) > 0.0):
			r[_Checks.FAIL].append("%s %s is %s (must be > 0)" % [name, key, str(e.get(key))])
	if shape == SHAPE_CAPSULE and not (_num(e, KEY_HEIGHT) >= 2.0 * _num(e, KEY_RADIUS)):
		r[_Checks.FAIL].append("%s capsule %s %s is under 2 x %s %s" % [name, KEY_HEIGHT, str(e.get(KEY_HEIGHT)), KEY_RADIUS, str(e.get(KEY_RADIUS))])
	if not (e.get(_Checks.KEY_KEYS) is String):
		r[_Checks.FAIL].append("%s has no %s (export it with tools/blender/export_track.py)" % [name, _Checks.KEY_KEYS])
		return
	var parsed: Dictionary = _Checks.parse_mover_keys(e[_Checks.KEY_KEYS])
	if not (parsed["problem"] as String).is_empty():
		r[_Checks.FAIL].append("%s %s: %s" % [name, _Checks.KEY_KEYS, parsed["problem"]])
		return
	var keys: Array = parsed["keys"]
	if keys.size() < _MoverDef.MIN_KEYS:
		r[_Checks.FAIL].append("%s has %d keys (at least %d)" % [name, keys.size(), _MoverDef.MIN_KEYS])
		return
	if not (float(keys[0][0]) == 0.0):
		r[_Checks.FAIL].append("%s first key is at t = %s (must be 0)" % [name, keys[0][0]])
	for i: int in range(1, keys.size()):
		if not (float(keys[i][0]) > float(keys[i - 1][0])):
			r[_Checks.FAIL].append("%s key %d time %s is not after key %d time %s" % [name, i, keys[i][0], i - 1, keys[i - 1][0]])
			break
	var period: Variant = e.get(KEY_PERIOD)
	if not (_Checks.is_number(period) and float(period) > 0.0):
		r[_Checks.FAIL].append("%s %s is %s (must be > 0, written by the exporter)" % [name, KEY_PERIOD, str(period)])
	_first_key_problem(r, name, keys[0], xf, limits)
	if (r[_Checks.FAIL] as PackedStringArray).is_empty():
		var def: _MoverDef = mover_def(e, true)
		var layout: String = def.layout_error() if def != null else "kk_keys did not parse"
		if not layout.is_empty():
			r[_Checks.FAIL].append("%s: %s" % [name, layout])


## The t = 0 key, converted to Godot space, against the imported node transform (ADR-0005 section 2 cross-check).
static func _first_key_problem(r: Dictionary, name: String, key: Array, xf: Transform3D, limits: _Limits) -> void:
	var pos: Vector3 = godot_position(key[1])
	var q: Quaternion = godot_rotation(key[2])
	var gap: float = pos.distance_to(xf.origin)
	if not (gap <= limits.mover_key_pos_tol_m):
		r[_Checks.FAIL].append("%s t = 0 key position %s (Blender) is %.4f m from the node (over %s m)" % [name, _Checks.blender(pos), gap, limits.mover_key_pos_tol_m])
	var angle: float = rotation_gap_deg(xf.basis.orthonormalized().get_rotation_quaternion(), q)
	if not (angle <= limits.mover_key_rot_tol_deg):
		r[_Checks.FAIL].append("%s t = 0 key rotation is %.3f degrees from the node (over %s)" % [name, angle, limits.mover_key_rot_tol_deg])


## The angle (degrees) between rotations [param a] and [param b], from the relative quaternion's vector part
## (2 atan2(|v|, |w|): exact near 0, unlike acos); INF when [param b] is not finite or zero.
static func rotation_gap_deg(a: Quaternion, b: Quaternion) -> float:
	if not b.is_finite() or not (b.length() > 0.0):
		return INF
	var rel: Quaternion = a.normalized().inverse() * b.normalized()
	return rad_to_deg(2.0 * atan2(Vector3(rel.x, rel.y, rel.z).length(), absf(rel.w)))


# --- I14 No collision nodes -----------------------------------------------------------------------------------

## I14: no CollisionShape3D, CollisionObject3D or NavigationRegion3D (or a subclass) anywhere in the scene,
## the root included (ADR-0002: no collision nodes; NV-3). Never NOT_ASSESSED: an empty scene has none.
static func check_i14_no_collision_nodes(root: Node) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var nodes: Array[Node] = []
	if root != null:
		nodes.append(root)
	nodes.append_array(_Checks.nodes_of(root))
	for n: Node in nodes:
		for cls: String in FORBIDDEN_CLASSES:
			if n.is_class(cls):
				r[_Checks.FAIL].append("%s is a %s (no collision nodes in a track: collision is baked, ADR-0002)" % [
						"." if n == root else _Checks.node_name(root, n), n.get_class()])
				break
	r[_Checks.PASS] = "%d nodes, none a collision or navigation node" % nodes.size()
	return r


# --- I15 Course -----------------------------------------------------------------------------------------------

## I15: CourseBuilder.build (ADR-0004 section 14) on [param authoring] with [param query], the build settings
## and a CourseBuildContext of the SurfaceSet, the vehicles and [param movers]. The builder's lines are printed
## and counted by builder_lines(). Returns {result, course} (course null unless every line passed).
## NOT_ASSESSED when [param blocked] names a failed earlier check (I5, I11) or without an authoring.
static func check_i15_course(ctx: Dictionary, authoring: _Authoring, query: Object, movers: Array[_MoverDef], blocked: String) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var why: String = blocked if not blocked.is_empty() else ("" if authoring != null else "the CourseAuthoring parse did not run")
	if not why.is_empty():
		_na(r, why)
		r[_Checks.LINES] = _Checks.format_lines("I15", r, CHECKS["I15"])
		return {"result": r, "course": null}
	var vehicles: Array[_VehicleStats] = []
	vehicles.assign(ctx.get(CTX_VEHICLES, []) if ctx.get(CTX_VEHICLES) is Array else [])
	var surfaces: _SurfaceSet = ctx.get(CTX_SURFACE_SET) as _SurfaceSet
	var context: _BuildContext = _BuildContext.make(surfaces, vehicles, movers) if surfaces != null else null
	var result: RefCounted = _Builder.new().build(authoring, query, ctx.get(CTX_BUILD_SETTINGS) as _BuildSettings, context)
	var lines: PackedStringArray = builder_lines(r, result.lines)
	if lines.is_empty():
		_na(r, "CourseBuilder returned no line")
		lines = _Checks.format_lines("I15", r, CHECKS["I15"])
	r[_Checks.LINES] = lines
	return {"result": r, "course": result.course}


## The printed I15 lines of CourseBuilder's [param check_lines], and their count into [param r], from one
## walk of one list (so what is counted and what is printed cannot disagree): each line is
## "TRACK_IMPORT <verdict> I15.<check_id> <message>" (escaped by printable()) in the builder's order, at most
## track_checks.gd MAX_LINES per FAIL, NOT_ASSESSED and WARN verdict, then one "TRACK_IMPORT <verdict> I15
## Course: ... and N more" per verdict with lines left out, as format_lines() caps every other check (story
## 038's 20-line cap). PASS lines are not capped: CourseBuilder prints one line per check of its CHECK_ORDER,
## a fixed number, and format_lines() caps only the ranked verdicts. Every FAIL, NOT_ASSESSED and WARN line is
## appended to r[verdict], printed or not, so the RESULT counts hold all of them. Pure.
static func builder_lines(r: Dictionary, check_lines: Array) -> PackedStringArray:
	var verdicts: Array = _CheckLine.Verdict.keys()
	var shown: Dictionary = {}
	var hidden: Dictionary = {}
	var out: PackedStringArray = PackedStringArray()
	for line: _CheckLine in check_lines:
		var v: String = verdicts[line.verdict]
		var text: String = "%s %s" % [_Checks.printable(String(line.check_id)), _Checks.printable(line.message)]
		if v != _Checks.PASS and r.has(v):
			r[v].append(text)
		if v == _Checks.PASS or int(shown.get(v, 0)) < _Checks.MAX_LINES:
			out.append("%s %s I15.%s" % [_Checks.PREFIX, v, text])
			shown[v] = int(shown.get(v, 0)) + 1
		else:
			hidden[v] = int(hidden.get(v, 0)) + 1
	for v: String in verdicts:
		if hidden.has(v):
			out.append("%s %s I15 %s: ... and %d more" % [_Checks.PREFIX, v, CHECKS["I15"], hidden[v]])
	return out


# --- I16 Climbable --------------------------------------------------------------------------------------------

## I16 (ADR-0003 step-up rule): along every drivable route (every kind but item), densified at
## sample_spacing_m, static ground cast straight down at t = 0 (from ground_cast_up_m above, ground_cast_up_m +
## ground_cast_down_m long, the builder's cast) must not rise more than max_step_up between two consecutive
## samples; max_step_up is ADR-0003's probe_lift, the smallest of the vehicles'. A FAIL names the route, the
## sample and the height; such a step must be on the wall layer. Samples without ground are left to
## CourseBuilder's route checks. Wall faces are not ground (cast_ground sees the ground layer only), so a
## rise built from wall faces passes. NOT_ASSESSED when [param blocked] names a failed earlier check, or
## without a query, authoring, settings or vehicles.
## Each sample's height is the highest hit of five straight-down casts, at the sample and
## TrackImportLimits.i16_cast_offset_m off in +x, -x, +z and -z (ADR-0005 I16 v3.4: one ray can miss at an
## isolated float32 point beside a welded edge and read the floor below a deck).
## With [param root], the slope clause also runs (ADR-0003 section 5 v5, ADR-0005 I16 v3.4; slope_problems()):
## it needs the baked [param course] for the corridor half widths and is NOT_ASSESSED without it. Without
## [param root] (direct calls) only the step part runs.
static func check_i16_climbable(ctx: Dictionary, authoring: _Authoring, query: Object, blocked: String, root: Node = null,
		course: _CourseData = null) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var step: float = max_step_up(ctx)
	var why: String = _i16_problem(ctx, authoring, query, blocked, step)
	if not why.is_empty():
		return _na(r, why)
	var settings: _BuildSettings = ctx[CTX_BUILD_SETTINGS]
	var off: float = (ctx[_Checks.CTX_LIMITS] as _Limits).i16_cast_offset_m
	var cast: Dictionary = {"query": query, "cursor": QueryCursor.new(), "hit": GroundHit.new(), "settings": settings,
			"offsets": [Vector3.ZERO, Vector3(off, 0.0, 0.0), Vector3(-off, 0.0, 0.0), Vector3(0.0, 0.0, off), Vector3(0.0, 0.0, -off)]}
	var tested: int = 0
	var worst: float = 0.0
	for route: _Authoring.Route in authoring.routes:
		if route.kind == _Route.KIND_ITEM:
			continue
		var closed: bool = route.closed or route.kind == _Route.KIND_MAIN
		var samples: PackedVector3Array = densify(route.points, closed, settings.sample_spacing_m)
		var got: Array = _i16_route_steps(r, route.id, samples, _i16_heights(cast, samples), closed, step)
		tested += int(got[0])
		worst = maxf(worst, float(got[1]))
	var slope_text: String = ""
	if root != null:
		if course == null:
			r[_Checks.NOT_ASSESSED].append("slope clause: no baked course (I15 did not pass), so the route corridors are unknown")
		else:
			slope_text = slope_problems(r, root, ctx, course, step)
	r[_Checks.PASS] = "%d sample steps on drivable routes rise at most %.3f m (max_step_up %s m, five casts %s m apart)%s" % [
			tested, worst, step, off, slope_text]
	return r


## Why I16 cannot run, or "": [param blocked], the settings and limits problems, no authoring or query, and no
## vehicle (a negative [param step], max_step_up()), in that order.
static func _i16_problem(ctx: Dictionary, authoring: _Authoring, query: Object, blocked: String, step: float) -> String:
	var why: String = blocked + settings_problem(ctx) + _Checks.limits_problem(ctx)
	if why.is_empty() and (authoring == null or query == null):
		why = "no CourseAuthoring or CollisionQuery"
	if why.is_empty() and not (step >= 0.0):
		why = "no vehicle, so ADR-0003 probe_lift (max_step_up) is unknown"
	return why


## The ground height under each of [param samples]: the highest static hit of the five straight-down casts of
## [param cast] ({query, cursor, hit, settings, offsets}), or NAN where none of the five hits static ground.
static func _i16_heights(cast: Dictionary, samples: PackedVector3Array) -> PackedFloat64Array:
	var settings: _BuildSettings = cast["settings"]
	var hit: Object = cast["hit"]
	var heights: PackedFloat64Array = PackedFloat64Array()
	for p: Vector3 in samples:
		var best: float = NAN
		for o: Vector3 in cast["offsets"]:
			var from: Vector3 = p + o + Vector3.UP * settings.ground_cast_up_m
			var got: bool = cast["query"].cast_ground(cast["cursor"], from, Vector3.DOWN, settings.ground_cast_up_m + settings.ground_cast_down_m, _Builder.BAKE_T, hit)
			if got and hit.collider_id == 0 and (is_nan(best) or hit.point.y > best):
				best = hit.point.y
		heights.append(best)
	return heights


## I16's step test along one route: each pair of consecutive samples (wrapping when [param closed]) whose ground
## rises more than [param step] is a FAIL line in [param r]. Returns [pairs tested, largest rise].
static func _i16_route_steps(r: Dictionary, route: StringName, samples: PackedVector3Array, heights: PackedFloat64Array,
		closed: bool, step: float) -> Array:
	var tested: int = 0
	var worst: float = 0.0
	var pairs: int = samples.size() if closed else samples.size() - 1
	for i: int in pairs:
		var j: int = (i + 1) % samples.size()
		if is_nan(heights[i]) or is_nan(heights[j]):
			continue
		tested += 1
		var rise: float = heights[j] - heights[i]
		worst = maxf(worst, rise)
		if rise > step:
			r[_Checks.FAIL].append("route %s sample %d at %s (Blender): the ground rises %.3f m within one sample (over max_step_up %s m, ADR-0003 probe_lift); put the step on the wall layer" % [
					route, j, _Checks.blender(samples[j]), rise, step])
	return [tested, worst]


## The I16 slope clause (ADR-0003 section 5 v5; ADR-0005 I16 v3.4): a ground-layer triangle with
## |normal . up| < cos(ground_max_slope_deg) and a vertical extent (its own) above [param step] FAILs when a
## point of it (a vertex or the centre) lies in a drivable route's corridor: within half a sample spacing along
## a baked sample, between its baked half_right and half_left across (left = up x tangent), and within the
## builder's ground cast band (ground_cast_down_m below to ground_cast_up_m above the sample). Wall-layer
## triangles are never ground, so a steep face on the wall layer passes. Appends FAIL lines to [param r];
## returns the PASS text part.
static func slope_problems(r: Dictionary, root: Node, ctx: Dictionary, course: _CourseData, step: float) -> String:
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var settings: _BuildSettings = ctx[CTX_BUILD_SETTINGS]
	var cos_limit: float = cos(deg_to_rad(limits.ground_max_slope_deg))
	var cell: float = settings.lateral_scan_range_m
	var buckets: Dictionary = slope_buckets(course, cell)
	var steep: int = 0
	for n: Node in _Checks.nodes_of(root):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or _Checks.extras_of(n).get(_Checks.KEY_LAYER) != _Checks.LAYER_GROUND:
			continue
		var xf: Transform3D = _Checks.global_xform(root, n)
		for s: int in mi.mesh.get_surface_count():
			var tri: PackedVector3Array = _Checks.surface_triangles(mi.mesh, s, xf)
			for i: int in range(0, tri.size() - 2, 3):
				var a: Vector3 = tri[i]
				var b: Vector3 = tri[i + 1]
				var c: Vector3 = tri[i + 2]
				if not slope_steep(cos_limit, step, a, b, c):
					continue
				steep += 1
				var ny: float = absf((c - a).cross(b - a).normalized().y)
				var extent: float = maxf(a.y, maxf(b.y, c.y)) - minf(a.y, minf(b.y, c.y))
				var hit: Vector2i = _in_corridor(course, buckets, cell, settings, [a, b, c, (a + b + c) / 3.0])
				if hit.x >= 0:
					@warning_ignore("integer_division")
					r[_Checks.FAIL].append("%s surface %d triangle %d at %s (Blender): ground slope %.1f deg over ground_max_slope_deg %s and %.3f m tall (over max_step_up %s m) inside the corridor of route %s at sample %d; put it on the wall layer" % [
							_Checks.node_name(root, n), s, i / 3, _Checks.blender((a + b + c) / 3.0), rad_to_deg(acos(clampf(ny, 0.0, 1.0))),
							limits.ground_max_slope_deg, extent, step, course.routes[hit.x].id, hit.y])
	return "; %d ground triangles over ground_max_slope_deg %s deg and taller than a step, none in a route corridor" % [steep, limits.ground_max_slope_deg]


## The I16 slope clause's route-sample buckets of [param course] (every route but item routes, cells of
## [param cell] m, lateral_scan_range_m in the check): Vector2i(cell x, cell z) -> [Vector2i(route, sample)].
static func slope_buckets(course: _CourseData, cell: float) -> Dictionary:
	var buckets: Dictionary = {}
	for ri: int in course.routes.size():
		var route: _Route = course.routes[ri]
		if route.kind == _Route.KIND_ITEM:
			continue
		for i: int in route.pos.size():
			var k: Vector2i = Vector2i(floori(route.pos[i].x / cell), floori(route.pos[i].z / cell))
			if not buckets.has(k):
				buckets[k] = []
			buckets[k].append(Vector2i(ri, i))
	return buckets


## True when the ground triangle a, b, c is steeper than acos([param cos_limit]) and taller than [param step]
## (the I16 slope clause's per-triangle test before the corridor test). Pure.
static func slope_steep(cos_limit: float, step: float, a: Vector3, b: Vector3, c: Vector3) -> bool:
	var nrm: Vector3 = (c - a).cross(b - a)
	if not (nrm.length() > NORMAL_EPSILON):
		return false
	var extent: float = maxf(a.y, maxf(b.y, c.y)) - minf(a.y, minf(b.y, c.y))
	return not (absf(nrm.normalized().y) >= cos_limit or extent <= step)


## The importer's I16 slope verdict on one ground triangle (story 069 D9, used by tools/legacy_blend_source.gd):
## the first (route, sample) whose corridor holds the steep, tall triangle a, b, c, or (-1, -1) when it passes.
## [param buckets] from slope_buckets(course, settings.lateral_scan_range_m).
static func slope_fail_at(course: _CourseData, buckets: Dictionary, settings: _BuildSettings, cos_limit: float, step: float,
		a: Vector3, b: Vector3, c: Vector3) -> Vector2i:
	if not slope_steep(cos_limit, step, a, b, c):
		return Vector2i(-1, -1)
	return _in_corridor(course, buckets, settings.lateral_scan_range_m, settings, [a, b, c, (a + b + c) / 3.0])


## The first (route, sample) whose corridor holds one of [param points], or (-1, -1).
static func _in_corridor(course: _CourseData, buckets: Dictionary, cell: float, settings: _BuildSettings, points: Array) -> Vector2i:
	for q: Vector3 in points:
		var home: Vector2i = Vector2i(floori(q.x / cell), floori(q.z / cell))
		for dx: int in [-1, 0, 1]:
			for dz: int in [-1, 0, 1]:
				for at: Vector2i in buckets.get(home + Vector2i(dx, dz), []):
					var route: _Route = course.routes[at.x]
					var p: Vector3 = route.pos[at.y]
					var t: Vector3 = route.tangent[at.y]
					var d: Vector3 = q - p
					if absf(d.dot(t)) > route.spacing * 0.5 or d.y > settings.ground_cast_up_m or -d.y > settings.ground_cast_down_m:
						continue
					var side: float = d.dot(route.up[at.y].cross(t))
					if side <= route.half_left[at.y] and -side <= route.half_right[at.y]:
						return at
	return Vector2i(-1, -1)


## Why the limits cannot judge the I16 slope clause (ADR-0003 section 5 v5), or "": ground_max_slope_deg at or
## above the ray-reach bound (min over the vehicles of atan(probe_lift / (max_speed x boost_speed_mult x
## SIM_DT))) or at or above acos(wall_flat_normal_y). The baker adds it to I2 as NOT_ASSESSED.
static func slope_limit_problem(ctx: Dictionary) -> String:
	var limits: _Limits = ctx.get(_Checks.CTX_LIMITS) as _Limits
	if limits == null or not (ctx.get(CTX_VEHICLES) is Array):
		return ""
	var bound: float = INF
	for v: Variant in ctx[CTX_VEHICLES]:
		var stats: _VehicleStats = v as _VehicleStats
		if stats != null:
			bound = minf(bound, rad_to_deg(atan(stats.probe_lift / (stats.max_speed * stats.boost_speed_mult * SIM_DT))))
	var wall: float = rad_to_deg(acos(clampf(limits.wall_flat_normal_y, -1.0, 1.0)))
	if limits.ground_max_slope_deg >= bound:
		return "TrackImportLimits.ground_max_slope_deg %s is at or above the ray-reach bound %.2f deg (ADR-0003 section 5)" % [limits.ground_max_slope_deg, bound]
	if limits.ground_max_slope_deg >= wall:
		return "TrackImportLimits.ground_max_slope_deg %s is at or above acos(wall_flat_normal_y) %.2f deg (ADR-0003 section 5)" % [limits.ground_max_slope_deg, wall]
	return ""


## ADR-0003's max step-up: the smallest probe_lift of the context's vehicles, or -1 with none.
static func max_step_up(ctx: Dictionary) -> float:
	var out: float = -1.0
	var vehicles: Variant = ctx.get(CTX_VEHICLES)
	if not (vehicles is Array):
		return out
	for v: Variant in vehicles:
		var stats: _VehicleStats = v as _VehicleStats
		if stats != null and (out < 0.0 or stats.probe_lift < out):
			out = stats.probe_lift
	return out


# --- I18 Sector coverage and metric ---------------------------------------------------------------------------

## I18 (ADR-0005 section 5 I18 v3.4): sector coverage and course-distance metric of the course I15 built.
## Samples every sector_sample_step_m along the main route and every branch route: the route line (the
## CourseAuthoring polyline, corners kept) and both road edges (the baked CourseRoute line offset by its baked
## half_left / half_right along up x tangent), each lifted sector_sample_lift_m (world up). Each sample takes
## the full-search sector (CourseRuntime.sector_of) and that sector's outside distance. FAIL (a) a sample outside
## every sector or more than sector_outside_max_m outside its sector; (b) a main-line ratio of s change
## (lap-wrapped; gate_s lerped by sector_fraction, the lap-line end gate at lap_length) to the world distance along
## the authored line outside [sector_metric_min, sector_metric_max]; (c) a grid pose more than
## sector_outside_max_m outside its baked sector (grid_sector_gate / grid_sector_link). WARN a ratio along either
## main road edge over sector_edge_metric_warn. Branch routes are exempt from the metric. At a fork, a main
## centre sample whose full-search sector lies on a lane main does not run through is located for the metric in
## main's own lane (i18_off_main_sectors(); amended v3.5, story 069 D9); coverage keeps the full search. (a) reads
## sector_outside_max_m through the legacy waiver of the baked track (i18_outside_limit(), ADR-0004 s14 v3.6);
## (c) keeps the shared value. An edge sample counts for (a) only where ground cast straight down at it (the
## I16 cast: from ground_cast_up_m above, ground_cast_up_m + ground_cast_down_m long, BAKE_T) lands on road
## ground: a static hit on a surface whose SurfaceType is neutral, the builder's rule that ends the baked
## half_left / half_right (story 069 D12); a mover hit counts. An edge sample off the road (non-road ground or no
## ground, e.g. an inner-corner edge projected past the road) is not tested for (a) and is counted in the PASS
## line; its metric ratio is still measured. The road test needs [param query], the context's SurfaceSet and
## CourseBuildSettings; without them every edge sample counts (the PASS line says so). Sharp corners (amended
## v3.6, owner decision 2026-12-11, story 069 AC6): a main metric step (b) whose either authored-line sample lies in
## a corner window (i18_corner_windows(): within one road half width of a main vertex turning more than
## sector_corner_turn_deg) is skipped and counted in the I18 line; (a) and (c) still run there. NOT_ASSESSED when
## [param blocked] names a failed check (I15 did not pass), without a course or authoring main route, without
## limits, or when CourseRuntime refuses the course. Import only (not track_check P4).
static func check_i18_sector_metric(ctx: Dictionary, authoring: _Authoring, course: _CourseData, blocked: String,
		query: Object = null) -> Dictionary:
	var r: Dictionary = _Checks.new_result()
	var main_line: PackedVector3Array = _i18_main_line(authoring)
	var why: String = _i18_problem(ctx, authoring, course, blocked, main_line)
	if not why.is_empty():
		return _na(r, why)
	var rt: CourseRuntime = CourseRuntime.create(course.pack_native())
	if rt == null:
		return _na(r, "CourseRuntime.create refused the baked course (see the error above)")
	var limits: _Limits = ctx[_Checks.CTX_LIMITS]
	var stats: Dictionary = {"lo": INF, "hi": -INF, "edge_hi": -INF, "out": 0.0, "grid": 0.0, "samples": 0,
			"out_max": i18_outside_limit(ctx), "off_main": i18_off_main_sectors(course, main_line), "relocated": 0,
			"off_road": 0, "road": i18_road_probe(ctx, query), "corner_skipped": 0,
			"corners": i18_corner_windows(main_line, _main_baked(course), limits.sector_corner_turn_deg)}
	_i18_routes(r, rt, course, limits, stats, authoring)
	_i18_grid(r, rt, course, limits, stats)
	rt.dispose()
	_i18_pass(r, limits, stats)
	return r


## The distinct points of [param authoring]'s main route (closed; the last main route when there are several),
## or an empty array without an authoring or a main route.
static func _i18_main_line(authoring: _Authoring) -> PackedVector3Array:
	var main_line: PackedVector3Array = PackedVector3Array()
	if authoring == null:
		return main_line
	for route: _Authoring.Route in authoring.routes:
		if route.kind == _Route.KIND_MAIN:
			main_line = i18_distinct(route.points, true)
	return main_line


## Why I18 cannot run, or "": [param blocked] and the limits problem, no course or authoring, then fewer than
## MIN_MAIN_POINTS distinct points in [param main_line] (_i18_main_line()), in that order.
static func _i18_problem(ctx: Dictionary, authoring: _Authoring, course: _CourseData, blocked: String,
		main_line: PackedVector3Array) -> String:
	var why: String = blocked + _Checks.limits_problem(ctx)
	if why.is_empty() and (course == null or authoring == null):
		why = "no baked course (I15 did not pass)"
	if why.is_empty() and main_line.size() < MIN_MAIN_POINTS:
		why = "no authored main route"
	return why


## I18's three lines (centre, left and right road edge) of every main and branch route of [param authoring], each
## through _i18_line(); a route with no baked twin in [param course] is a FAIL (its edges are unknown).
static func _i18_routes(r: Dictionary, rt: CourseRuntime, course: _CourseData, limits: _Limits, stats: Dictionary,
		authoring: _Authoring) -> void:
	for route: _Authoring.Route in authoring.routes:
		if route.kind != _Route.KIND_MAIN and route.kind != _Route.KIND_BRANCH:
			continue
		var is_main: bool = route.kind == _Route.KIND_MAIN
		var line: PackedVector3Array = i18_distinct(route.points, is_main)
		_i18_line(r, rt, course, limits, stats, route.id, "centre", line, is_main, is_main)
		var baked: _Route = _baked_route(course, route.id)
		if baked == null:
			r[_Checks.FAIL].append("route %s: no baked route of that id, so its road edges are unknown" % route.id)
			continue
		var edges: Array = i18_edges(baked)
		_i18_line(r, rt, course, limits, stats, route.id, "left", i18_distinct(edges[0], is_main), is_main, is_main)
		_i18_line(r, rt, course, limits, stats, route.id, "right", i18_distinct(edges[1], is_main), is_main, is_main)


## I18 (c): each grid pose of [param course] more than the shared sector_outside_max_m outside its baked sector is a
## FAIL; the largest distance goes to stats["grid"].
static func _i18_grid(r: Dictionary, rt: CourseRuntime, course: _CourseData, limits: _Limits, stats: Dictionary) -> void:
	for slot: int in course.grid_pose.size():
		var gp: Vector3 = course.grid_pose[slot].origin
		var g: int = course.grid_sector_gate[slot]
		var link: int = course.grid_sector_link[slot]
		var go: float = rt.sector_outside(g, link, gp)
		stats["grid"] = maxf(stats["grid"], go)
		if not (go <= limits.sector_outside_max_m):
			r[_Checks.FAIL].append("grid slot %d at %s (Blender): %.3f m outside its baked sector %s (over sector_outside_max_m %s m)" % [
					slot, _Checks.blender(gp), go, _sector_name(course, g, link), limits.sector_outside_max_m])


## I18's PASS text from [param stats], and the same road-test and corner-window totals appended to the first FAIL
## line.
static func _i18_pass(r: Dictionary, limits: _Limits, stats: Dictionary) -> void:
	var probe: Dictionary = stats["road"]
	var road_text: String = ("%d edge samples off the road not tested for (a)" % stats["off_road"]) if probe.has("query") \
			else "edge road test off (%s), every edge sample tested for (a)" % probe["why"]
	road_text += "; %d main steps skipped in %d sharp-corner windows (turn over %s deg)" % [stats["corner_skipped"],
			(stats["corners"] as Array).size(), limits.sector_corner_turn_deg]
	r[_Checks.PASS] = "%d samples; main metric %.4f..%.4f (bounds %s..%s, along the authored line; %d main samples located in main's lane at a fork); outside max %.4f m (max %s m%s; %s), grid %.4f m (max %s m); main edge ratio max %.4f (warn over %s)" % [
			stats["samples"], stats["lo"], stats["hi"], limits.sector_metric_min, limits.sector_metric_max, stats["relocated"],
			stats["out"], stats["out_max"], ", legacy waiver" if stats["out_max"] != limits.sector_outside_max_m else "", road_text,
			stats["grid"], limits.sector_outside_max_m, stats["edge_hi"], limits.sector_edge_metric_warn]
	if not r[_Checks.FAIL].is_empty():
		r[_Checks.FAIL][0] = "%s [I18 total: %s]" % [r[_Checks.FAIL][0], road_text]


## I18's edge road test inputs: {"query", "cursor", "hit", "road" (neutral surface id -> true), "up", "len"}, or
## {"why": reason} when [param query], the context's SurfaceSet or CourseBuildSettings is missing.
static func i18_road_probe(ctx: Dictionary, query: Object) -> Dictionary:
	var surfaces: _SurfaceSet = ctx.get(CTX_SURFACE_SET) as _SurfaceSet
	var settings: _BuildSettings = ctx.get(CTX_BUILD_SETTINGS) as _BuildSettings
	if query == null or surfaces == null or settings == null:
		return {"why": "no %s" % ("CollisionQuery" if query == null else "SurfaceSet" if surfaces == null else "CourseBuildSettings")}
	var road: Dictionary = {}
	for t: SurfaceType in surfaces.types:
		if t != null and t.neutral:
			road[t.id] = true
	return {"query": query, "cursor": QueryCursor.new(), "hit": GroundHit.new(), "road": road,
			"up": settings.ground_cast_up_m, "len": settings.ground_cast_up_m + settings.ground_cast_down_m}


## Whether ground cast straight down at [param p] (the I16 cast) lands on road ground (a neutral surface, or a
## mover) per [param probe] (i18_road_probe(); true when the probe is off).
static func i18_on_road(probe: Dictionary, p: Vector3) -> bool:
	if not probe.has("query"):
		return true
	var hit: Object = probe["hit"]
	if not probe["query"].cast_ground(probe["cursor"], p + Vector3.UP * float(probe["up"]), Vector3.DOWN, float(probe["len"]), _Builder.BAKE_T, hit):
		return false
	return hit.collider_id != 0 or (probe["road"] as Dictionary).has(int(hit.surface_id))


## One I18 line: samples [param pts] every sector_sample_step_m (closed when [param closed]), checks coverage and,
## when [param metric], the s-to-world ratio (FAIL bounds on the centre line, the WARN bound on an edge).
static func _i18_line(r: Dictionary, rt: CourseRuntime, course: _CourseData, limits: _Limits, stats: Dictionary, route: StringName,
		line: String, pts: PackedVector3Array, closed: bool, metric: bool) -> void:
	var step: float = limits.sector_sample_step_m
	var samples: PackedVector3Array = i18_resample(pts, step, closed)
	var lift: Vector3 = Vector3.UP * limits.sector_sample_lift_m
	var walk: Dictionary = {"route": route, "line": line, "step": step, "n": samples.size(), "total": i18_length(pts, closed),
			"prev_s": NAN, "prev_p": Vector3.ZERO}
	var count: int = samples.size() + (1 if closed and metric else 0)
	for i: int in count:
		var p: Vector3 = samples[i % samples.size()] + lift
		var sec: Vector2i = _i18_cover(r, rt, course, stats, walk, i, p, samples[i % samples.size()])
		if sec.x < 0:
			walk["prev_s"] = NAN
			continue
		if metric:
			_i18_metric(r, rt, course, limits, stats, walk, i, p, sec)


## I18 coverage of the lifted sample [param p] (index [param i] of the line [param walk] describes; [param ground] is
## the sample before the lift): its full-search sector, and FAILs (a) for a tested sample outside every sector or
## more than stats["out_max"] outside its sector. An edge sample is tested only on road ground (D12); the wrap-around
## repeat (i == walk["n"]) is not counted twice. Returns the sector (x < 0: none).
static func _i18_cover(r: Dictionary, rt: CourseRuntime, course: _CourseData, stats: Dictionary, walk: Dictionary, i: int,
		p: Vector3, ground: Vector3) -> Vector2i:
	var sec: Vector2i = rt.sector_of(p)
	var n: int = walk["n"]
	stats["samples"] += 1 if i < n else 0
	var tested: bool = walk["line"] == "centre" or i18_on_road(stats["road"], ground)
	if not tested and i < n:
		stats["off_road"] += 1
	if sec.x < 0:
		if tested:
			r[_Checks.FAIL].append("route %s line %s at %s (Blender): outside every sector" % [walk["route"], walk["line"], _Checks.blender(p)])
		return sec
	var out: float = rt.sector_outside(sec.x, sec.y, p)
	if tested:
		stats["out"] = maxf(stats["out"], out)
	if tested and out > stats["out_max"]:
		r[_Checks.FAIL].append("route %s line %s at %s (Blender): %.3f m outside sector %s (over sector_outside_max_m %s m)" % [
				walk["route"], walk["line"], _Checks.blender(p), out, _sector_name(course, sec.x, sec.y), stats["out_max"]])
	return sec


## I18 metric at sample [param i] of [param walk] in sector [param sec]: a centre sample in a lane main does not run
## through is located in main's own lane first (FAIL when none); then the s of [param p] (lap-wrapped) against the
## previous sample's, over the distance along the line, goes to _i18_ratio(), unless the step is a centre step in
## a sharp-corner window (i18_in_corner_window() of either sample; counted in stats["corner_skipped"]). Updates
## walk["prev_s"] and walk["prev_p"].
static func _i18_metric(r: Dictionary, rt: CourseRuntime, course: _CourseData, limits: _Limits, stats: Dictionary,
		walk: Dictionary, i: int, p: Vector3, sec: Vector2i) -> void:
	if walk["line"] == "centre" and (stats["off_main"] as Dictionary).has(sec):
		sec = i18_main_lane_sector(rt, course, stats["off_main"], p)
		stats["relocated"] += 1
		if sec.x < 0:
			r[_Checks.FAIL].append("route %s line %s at %s (Blender): outside every sector of main's lanes" % [walk["route"], walk["line"], _Checks.blender(p)])
			walk["prev_s"] = NAN
			return
	var lap: float = course.lap_length
	var b: int = course.gate_next[course.gate_next_start[sec.x] + sec.y]
	var sb: float = lap if course.gate_group[b] == _CourseData.LAP_GROUP else course.gate_s[b]
	var s: float = course.gate_s[sec.x] + (sb - course.gate_s[sec.x]) * rt.sector_fraction(sec.x, sec.y, p)
	var prev_s: float = walk["prev_s"]
	if i > 0 and not is_nan(prev_s):
		var ds: float = fposmod(s - prev_s + lap / 2.0, lap) - lap / 2.0
		# Along the line, not the chord: two samples astride a corner are closer than step.
		var step: float = walk["step"]
		var n: int = walk["n"]
		var dw: float = step if i < n else float(walk["total"]) - step * (n - 1)
		if dw > I18_MIN_PIECE_M:
			if _i18_in_corner_step(stats, walk, p):
				stats["corner_skipped"] += 1
			else:
				_i18_ratio(r, course, limits, stats, walk, p, sec, ds / dw)
	walk["prev_s"] = s
	walk["prev_p"] = p


## Whether the I18 metric step of [param walk] ending at [param p] is skipped as a sharp-corner step: a centre
## step whose end [param p] or start walk["prev_p"] lies in a window of stats["corners"] (i18_in_corner_window()).
## Edge steps are never skipped.
static func _i18_in_corner_step(stats: Dictionary, walk: Dictionary, p: Vector3) -> bool:
	return walk["line"] == "centre" and (i18_in_corner_window(stats["corners"], p)
			or i18_in_corner_window(stats["corners"], walk["prev_p"]))


## One I18 metric ratio [param m] at [param p] in sector [param sec]: on the centre line it widens the main metric
## range and FAILs outside [sector_metric_min, sector_metric_max] (b); on an edge it widens the edge maximum and
## WARNs over sector_edge_metric_warn.
static func _i18_ratio(r: Dictionary, course: _CourseData, limits: _Limits, stats: Dictionary, walk: Dictionary, p: Vector3,
		sec: Vector2i, m: float) -> void:
	if walk["line"] == "centre":
		stats["lo"] = minf(stats["lo"], m)
		stats["hi"] = maxf(stats["hi"], m)
		if m < limits.sector_metric_min or m > limits.sector_metric_max:
			r[_Checks.FAIL].append("route %s line %s at %s (Blender): sector %s metric %.4f outside [%s, %s]" % [
					walk["route"], walk["line"], _Checks.blender(p), _sector_name(course, sec.x, sec.y), m, limits.sector_metric_min,
					limits.sector_metric_max])
	else:
		stats["edge_hi"] = maxf(stats["edge_hi"], m)
		if m > limits.sector_edge_metric_warn:
			r[_Checks.WARN].append("route %s line %s at %s (Blender): sector %s edge ratio %.4f (over sector_edge_metric_warn %s)" % [
					walk["route"], walk["line"], _Checks.blender(p), _sector_name(course, sec.x, sec.y), m, limits.sector_edge_metric_warn])


## The sharp-corner windows of the authored main polyline [param main_line] (closed; ADR-0005 I18 v3.6): for each
## vertex whose horizontal turn (i18_vertex_turn_deg()) exceeds [param turn_deg], Vector3(x, z, radius) with the
## vertex's Godot x and z and the radius one road half width there: the larger of half_left / half_right at the
## baked sample of [param baked] nearest the vertex (0 without a baked main route: no window). Pure.
static func i18_corner_windows(main_line: PackedVector3Array, baked: _Route, turn_deg: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for i: int in main_line.size():
		if i18_vertex_turn_deg(main_line, i) > turn_deg:
			var c: Vector3 = main_line[i]
			out.append(Vector3(c.x, c.z, i18_half_width_at(baked, c)))
	return out


## The horizontal turn (degrees, 0..180) of the closed polyline [param pts] at vertex [param i]: the angle between
## the XZ directions into and out of it; 0 when either piece has no horizontal length. Pure.
static func i18_vertex_turn_deg(pts: PackedVector3Array, i: int) -> float:
	var n: int = pts.size()
	var a: Vector3 = pts[i] - pts[posmod(i - 1, n)]
	var b: Vector3 = pts[(i + 1) % n] - pts[i]
	var d0: Vector2 = Vector2(a.x, a.z)
	var d1: Vector2 = Vector2(b.x, b.z)
	if d0.length() <= I18_MIN_PIECE_M or d1.length() <= I18_MIN_PIECE_M:
		return 0.0
	return rad_to_deg(absf(d0.angle_to(d1)))


## One road half width at [param p]: the larger of half_left / half_right at the sample of [param baked] nearest
## [param p] (3D distance, ties to the lowest sample); 0 without a route or samples. Pure.
static func i18_half_width_at(baked: _Route, p: Vector3) -> float:
	if baked == null:
		return 0.0
	var best: float = INF
	var hw: float = 0.0
	for s: int in baked.pos.size():
		var d: float = baked.pos[s].distance_squared_to(p)
		if d < best:
			best = d
			hw = maxf(baked.half_left[s], baked.half_right[s])
	return hw


## Whether [param p] lies in one of [param windows] (i18_corner_windows()): its horizontal distance to a window's
## vertex is at most that window's radius. Pure.
static func i18_in_corner_window(windows: PackedVector3Array, p: Vector3) -> bool:
	for w: Vector3 in windows:
		if Vector2(p.x - w.x, p.z - w.y).length() <= w.z:
			return true
	return false


## The baked main route of [param course] (the last one of kind main), or null.
static func _main_baked(course: _CourseData) -> _Route:
	var out: _Route = null
	for route: _Route in course.routes:
		if route.kind == _Route.KIND_MAIN:
			out = route
	return out


## I18 (a)'s sector_outside_max_m: the whole-track legacy waiver of the baked track (ADR-0004 s14 v3.6,
## LegacyTrackWaivers.track_limit()), else the shared TrackImportLimits value.
static func i18_outside_limit(ctx: Dictionary) -> float:
	var shared: float = (ctx[_Checks.CTX_LIMITS] as _Limits).sector_outside_max_m
	var waivers: _Waivers = ctx.get(CTX_WAIVERS) as _Waivers
	if waivers == null:
		return shared
	return waivers.track_limit(StringName(str(ctx.get(CTX_TRACK_ID, ""))), &"sector_outside_max_m", shared)


## The sectors (Vector2i(gate, link) -> true) of every fork lane that main does not run through (ADR-0005 I18
## amended v3.5): per fork of CourseBuilder.fork_lanes(), main's lane is the one whose sectors' end gates lie
## closest to the authored main polyline [param main_line] (the largest such distance per lane, smallest wins,
## ties to the lowest lane); every other lane of that fork is off main. Empty without forks. Pure.
static func i18_off_main_sectors(course: _CourseData, main_line: PackedVector3Array) -> Dictionary:
	var next: Array = []
	var group: Array = []
	for g: int in course.gate_group.size():
		next.append(Array(course.gate_next.slice(course.gate_next_start[g], course.gate_next_start[g + 1]
				if g + 1 < course.gate_next_start.size() else course.gate_next.size())))
		group.append(course.gate_group[g])
	var off: Dictionary = {}
	for fork: Dictionary in _Builder.fork_lanes(next, group):
		var lanes: Array = fork["lanes"]
		var best: int = -1
		var best_d: float = INF
		for k: int in lanes.size():
			var d: float = 0.0
			for sec: Vector2i in lanes[k]:
				var b: int = course.gate_next[course.gate_next_start[sec.x] + sec.y]
				d = maxf(d, i18_polyline_distance(course.gate_xform[b].origin, main_line, true))
			if d < best_d:
				best_d = d
				best = k
		for k: int in lanes.size():
			if k != best:
				for sec: Vector2i in lanes[k]:
					off[sec] = true
	return off


## The sector of [param p] among the sectors not in [param off_main]: the smallest outside distance, ties to the
## lowest gate, then the lowest link (the full search's rule, ADR-0004 s3); (-1, -1) when none measures.
static func i18_main_lane_sector(rt: CourseRuntime, course: _CourseData, off_main: Dictionary, p: Vector3) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_out: float = INF
	for g: int in course.gate_group.size():
		var links: int = (course.gate_next_start[g + 1] if g + 1 < course.gate_next_start.size() else course.gate_next.size()) - course.gate_next_start[g]
		for k: int in links:
			if off_main.has(Vector2i(g, k)):
				continue
			var o: float = rt.sector_outside(g, k, p)
			if o >= 0.0 and o < best_out:
				best_out = o
				best = Vector2i(g, k)
	return best


## Distance (m) from [param p] to the polyline [param pts] (closing back to its first point when [param closed]). Pure.
static func i18_polyline_distance(p: Vector3, pts: PackedVector3Array, closed: bool) -> float:
	var best: float = INF
	var segs: int = pts.size() if closed else pts.size() - 1
	for i: int in segs:
		var a: Vector3 = pts[i]
		var ab: Vector3 = pts[(i + 1) % pts.size()] - a
		var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0) if ab.length_squared() > 0.0 else 0.0
		best = minf(best, p.distance_to(a + ab * t))
	return best


## "gate>next gate" of sector ([param gate], [param link]) of [param course].
static func _sector_name(course: _CourseData, gate: int, link: int) -> String:
	if gate < 0 or link < 0 or course.gate_next_start[gate] + link >= course.gate_next.size():
		return "%d/%d" % [gate, link]
	return "%d>%d" % [gate, course.gate_next[course.gate_next_start[gate] + link]]


## The baked route of id [param id] in [param course], or null.
static func _baked_route(course: _CourseData, id: StringName) -> _Route:
	for route: _Route in course.routes:
		if route.id == id:
			return route
	return null


## [left edge, right edge] of [param route]: each baked sample offset by its half_left / half_right along
## up x tangent (left of travel). Pure geometry.
static func i18_edges(route: _Route) -> Array:
	var left: PackedVector3Array = PackedVector3Array()
	var right: PackedVector3Array = PackedVector3Array()
	for i: int in route.pos.size():
		var side: Vector3 = route.up[i].cross(route.tangent[i]).normalized()
		left.append(route.pos[i] + side * route.half_left[i])
		right.append(route.pos[i] - side * route.half_right[i])
	return [left, right]


## [param pts] without a point that repeats the one before (and, when [param closed], without an end point that
## repeats the first). Pure.
static func i18_distinct(pts: PackedVector3Array, closed: bool) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for p: Vector3 in pts:
		if out.is_empty() or p.distance_to(out[out.size() - 1]) > I18_MIN_PIECE_M:
			out.append(p)
	if closed and out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= I18_MIN_PIECE_M:
		out.resize(out.size() - 1)
	return out


## The length (m) of the polyline [param pts] (closing back to its first point when [param closed]). Pure.
static func i18_length(pts: PackedVector3Array, closed: bool) -> float:
	var total: float = 0.0
	var segs: int = pts.size() if closed else pts.size() - 1
	for i: int in segs:
		total += pts[i].distance_to(pts[(i + 1) % pts.size()])
	return total


## Points every [param step] m along the polyline [param pts] from its first point, along its length (corners
## kept in the distance, so two points astride a corner are closer than step as a chord); an open line also
## gets its last point. Pure.
static func i18_resample(pts: PackedVector3Array, step: float, closed: bool) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var n: int = pts.size()
	if n == 0 or not (step > 0.0):
		return out
	var carry: float = 0.0
	var segs: int = n if closed else n - 1
	for i: int in segs:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n]
		var seg: float = a.distance_to(b)
		var at: float = carry
		while at < seg:
			out.append(a.lerp(b, at / seg))
			at += step
		carry = at - seg
	if not closed and (out.is_empty() or out[out.size() - 1].distance_to(pts[n - 1]) > I18_MIN_PIECE_M):
		out.append(pts[n - 1])
	return out


# --- helpers --------------------------------------------------------------------------------------------------

## Why the context's CourseBuildSettings is missing, or "".
static func settings_problem(ctx: Dictionary) -> String:
	if not (ctx.get(CTX_BUILD_SETTINGS) is _BuildSettings):
		return "no CourseBuildSettings (assets/data/core/course_build_settings.tres did not load)"
	return ""


static func _registry_instances_problem(ctx: Dictionary) -> String:
	if not (ctx.get(CTX_SURFACE_SET) is _SurfaceSet) or not (ctx.get(CTX_WALL_SET) is _WallAttrSet):
		return "no SurfaceSet or WallAttrSet instance (assets/data/core/ did not load)"
	return ""


static func _num(e: Dictionary, key: String) -> float:
	return float(e[key]) if _Checks.is_number(e.get(key)) else 0.0


static func _na(r: Dictionary, why: String) -> Dictionary:
	r[_Checks.NOT_ASSESSED].append(why)
	return r
