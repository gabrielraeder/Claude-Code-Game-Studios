extends SceneTree
## Castle / Dungeon .blend bootstrap, Godot half (core-rebuild story 042; ADR-0004 section 15 consumer 2, ADR-0005
## Migration Plan "Legacy tracks"; ADR-0001 section 9 as amended 2026-11-22). DEBUG TOOL, not game code. Retired at
## A3 with the extractor and the bake (story 065).
##
## Reads the extractor's neutral JSON (tools/legacy_track_export.gd), runs the story-034 generator-course path on it
## (tools/legacy_test_bake.gd: bake_doc for the collision, CollisionBootCheck.checked_query, build_course for the
## CourseAuthoring with its legacy first_corner waiver and native respawn repairs) and writes what that path produced
## as a second neutral JSON, the "blend source", which tools/blender/legacy_to_blend.py turns into the .blend. The
## collision triangles, mover keys and course poses are the generator course's own values, so the .blend reproduces
## the generator course (story 042 AC3) instead of re-deriving the frozen geometry in Python. The blend source names
## no script, no resource path and no src/legacy file (FORBIDDEN_OUTPUT, checked before writing).
## It also saves the generator CourseData and TrackCollisionData beside it (<out>/<track>_blend_source_course.res,
## <out>/<track>_blend_source_collision.res), the references tools/legacy_blend_compare.gd compares the package with
## (compare.gates / routes / poses, and compare.collision_vs_generator triangle for triangle).
##
## Run (inside the Godot lock; about 2 minutes for Castle, the collision bake):
##   godot --headless --path . -s res://tools/legacy_blend_source.gd -- [--track=castle_circuit] [--in=DIR] [--out=DIR]
## DIR defaults to res://build/legacy_tracks (gitignored, with a .gdignore). Prints one line per step, then
## "BLEND_SOURCE WRITTEN <path> ..." last, and exits 0; or "BLEND_SOURCE FAIL <reason>" and exits 1.
## [codeblock]
## # Output: build/legacy_tracks/castle_circuit_blend_source.json
## # { "format": "dogworks-legacy-blend-source", "version": 1, "track_id": "castle_circuit",
## #   "extractor_sha256": "...", "axes": "godot", "ground": [{"surface": "road", "tris": [x, y, z, ...]}], "walls": [...],
## #   "probe": {...}, "movers": [...], "gates": [...], "respawns": [...], "grid": [...], "item_boxes": [...],
## #   "routes": [...], "areas": [] }
## [/codeblock]
## Poses are 12 numbers in Godot axes: basis x, basis y, basis z (columns), origin. Triangles are 9 numbers each, in
## TrackCollisionData order (Godot front face (c - a) x (b - a)).
## Vertical ground (story 042 own call): a generator ground triangle with normal.y <= 0 and an area of at least the
## import's degenerate_area_m2 (exactly what ADR-0005 I8 FAILs) must be exactly vertical (|normal.y| <=
## VERTICAL_EPS |normal|; anything else is a real winding fault and refuses the source). It goes to "visual", not
## "ground": on Castle these are the 82 side and lip faces of the one trick_ramp wedge, which no straight-down ground
## ray can hit (rays never hit back faces, native QueryCursor) and the wall sweep never sees (walls layer only), so
## they carry nothing in the generator course; ADR-0005 section 2 ("Collision may be simplified") lets collision be
## simpler than the visual.

const Bake = preload("res://tools/legacy_test_bake.gd")

## Blend-source format name and version; bumped on any change of the document's shape. A format number, not tuning.
const FORMAT_NAME: String = "dogworks-legacy-blend-source"
## v2 (story 069 AC3): a wall entry may carry "mesh", the Blender wall mesh name (default "walls_<wall>").
## v3 (story 069 D9): "slope_wall_tris" and "slope_walls", and a wall entry "walls_standard_slope" (I16 slope faces).
## v4 (story 069 D11): each "slope_walls" entry names its wall "mesh"; mesh.slope run faces go to "walls_standard_wide".
const FORMAT_VERSION: int = 4
## Suffix of the wall mesh that holds a wall attribute's I9-FAIL triangles (story 069 AC3, ADR-0005 I9 v3.4: Castle's
## "walls_standard_wide", the mesh the legacy waiver names). A mesh name, not tuning.
const WIDE_SUFFIX: String = "_wide"
## Wall attribute and mesh suffix of the ground triangles the importer's I16 slope clause FAILs (story 069, decision D9:
## "the blend source moves that one face to the wall layer"; Castle's triangle 29231). "standard" is the default wall
## attribute (story 069 own call: D9 names the layer, not the attribute). Names, not tuning.
const SLOPE_WALL: String = "standard"
const SLOPE_SUFFIX: String = "_slope"
## How far (m) a mesh.slope steep hit may lie from a ground triangle's plane and edges and still be on it (story 069
## D10). A float match of a ray hit to the triangle it hit, not tuning.
const MESH_SLOPE_MATCH_M: float = 0.001
const Check = preload("res://tools/track_check_mesh.gd")
const _PostImport = preload("res://src/pipeline/track_post_import.gd")
const _ImportBake = preload("res://src/pipeline/track_checks_bake.gd")
const _ImportChecks = preload("res://src/pipeline/track_checks.gd")
const DEFAULT_TRACK: String = "castle_circuit"
## Strings the output must not contain (ADR-0004 section 15: no src/legacy reference; the extractor's own list).
const FORBIDDEN_OUTPUT: PackedStringArray = ["src/legacy", "res://", ".gd", ".tres"]
## |normal.y| / |normal| at or under which a ground triangle counts as exactly vertical (the Castle ramp faces have
## normal.y == 0.0 exactly). An epsilon, not tuning.
const VERTICAL_EPS: float = 1e-6


func _initialize() -> void:
	var code: int = _run()
	quit(code)


func _run() -> int:
	var track: String = DEFAULT_TRACK
	var in_dir: String = Bake.DEFAULT_IN
	var out_dir: String = Bake.DEFAULT_IN
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			track = arg.substr(8)
		elif arg.begins_with("--in="):
			in_dir = arg.substr(5)
		elif arg.begins_with("--out="):
			out_dir = arg.substr(6)
		else:
			return _fail("unknown argument %s (usage: -- [--track=ID] [--in=DIR] [--out=DIR])" % arg)
	var json_path: String = in_dir.path_join("%s.json" % track)
	var doc: Dictionary = Bake.load_doc(json_path)
	if doc.is_empty():
		return _fail("no extractor JSON at %s (run tools/legacy_track_export.gd first)" % json_path)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	if surfaces == null or walls == null:
		return _fail("the core SurfaceSet / WallAttrSet do not load")
	var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
	if not baked.problem.is_empty():
		return _fail("bake: %s" % baked.problem)
	print("BLEND_SOURCE baked %s: %s" % [track, JSON.stringify(baked.stats)])
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		return _fail("checked_query: %s" % checked.problem)
	var cb: Bake.CourseBuild = Bake.build_course(doc, baked, checked.query, surfaces, null, track)
	# Story 069 D10: the mesh track_check's mesh.slope FAILs (steep runs taller than max_step_up) on the generator
	# course, measured before the query goes; build_source moves the ground faces they hit to the wall layer.
	var mesh_runs: Array = []
	var core_limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	if cb.problem.is_empty() and core_limits != null:
		var mesh_settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
		var mesh_limits: Check.Limits = Check.Limits.from_data(_PostImport.load_vehicles(), Bake.load_doc(Check.CONFIG_PATH), core_limits)
		mesh_runs = Check.slope_fail_runs(cb.result.course, checked.query, mesh_limits, mesh_settings)
		for run: Dictionary in mesh_runs:
			print("BLEND_SOURCE MESH_SLOPE_RUN %s route %s sample %d lateral %+.1f m: steep run %.3f m tall, %d steep hits" % [track,
					run["route"], int(run["sample"]), float(run["lateral"]), float(run["height"]), (run["points"] as Array).size()])
	checked.query.dispose()
	if not cb.problem.is_empty():
		return _fail("course: %s" % cb.problem)
	for line in cb.result.lines:
		print("BLEND_SOURCE COURSE %s" % line.text())
	if not cb.result.ok():
		return _fail("the generator course has a FAIL or NOT_ASSESSED CourseBuilder line (see above)")
	var source: Dictionary = {}
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	if limits == null:
		return _fail("the core TrackImportLimits does not load (%s)" % TrackImportLimits.CORE_PATH)
	var settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	if settings == null:
		return _fail("the core CourseBuildSettings does not load (%s)" % CourseBuildSettings.CORE_PATH)
	# The I16 slope verdict's max_step_up: the import's own (smallest probe_lift of the shipped vehicles).
	var step: float = _ImportBake.max_step_up({_ImportBake.CTX_VEHICLES: _PostImport.load_vehicles()})
	if not (step >= 0.0):
		return _fail("no shipped vehicle loads, so the I16 slope clause's max_step_up is unknown")
	var problem: String = build_source(source, track, json_path, baked.data, cb.authoring, surfaces, walls, limits.degenerate_area_m2,
			limits, settings.sample_spacing_m, cb.result.course, settings, step, mesh_runs)
	if not problem.is_empty():
		return _fail(problem)
	var text: String = JSON.stringify(source, "", true, true)
	for bad in FORBIDDEN_OUTPUT:
		if text.contains(bad):
			return _fail("the blend source would contain the forbidden string '%s'" % bad)
	var abs_dir: String = ProjectSettings.globalize_path(out_dir)
	if DirAccess.make_dir_recursive_absolute(abs_dir) != OK:
		return _fail("cannot create %s" % abs_dir)
	var out_path: String = abs_dir.path_join("%s_blend_source.json" % track)
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return _fail("cannot write %s" % out_path)
	f.store_string(text + "\n")
	f.close()
	var course_path: String = out_dir.path_join("%s_blend_source_course.res" % track)
	var err: Error = ResourceSaver.save(cb.result.course, course_path)
	if err != OK:
		return _fail("cannot save %s (error %d)" % [course_path, err])
	var collision_path: String = out_dir.path_join("%s_blend_source_collision.res" % track)
	err = ResourceSaver.save(baked.data, collision_path)
	if err != OK:
		return _fail("cannot save %s (error %d)" % [collision_path, err])
	for moved: Dictionary in source["slope_walls"]:
		print("BLEND_SOURCE SLOPE_WALL %s ground triangle %d (%s) at %s (Blender): route %s sample %d of the generator course -> mesh %s" % [track,
				int(moved["ground_index"]), moved["surface"], moved["blender"], moved["route"], int(moved["sample"]), moved["mesh"]])
	print("BLEND_SOURCE WRITTEN %s ground_tris=%d visual_vertical_tris=%d wall_tris=%d wide_wall_tris=%d slope_wall_tris=%d movers=%d gates=%d respawns=%d routes=%d course=%s" % [out_path,
			int(baked.data.ground_faces.size() / 3.0) - int(source["visual_vertical_tris"]) - int(source["slope_wall_tris"]), int(source["visual_vertical_tris"]),
			_wall_tris(baked.data) + int(source["slope_wall_tris"]), int(source["wide_wall_tris"]), int(source["slope_wall_tris"]),
			baked.data.movers.size(), cb.authoring.gates.size(),
			cb.authoring.respawns.size(), cb.authoring.routes.size(), ProjectSettings.globalize_path(course_path)])
	return 0


## Fills [param out] with the blend source of [param data] and [param a]; returns "" or the reason it cannot. Pure:
## no file I/O except hashing [param json_path]. Every surface and wall id is written as its registry name (the
## Blender material name without its surf_ / wall_ prefix). Vertical ground triangles of at least
## [param min_area] m^2 go to "visual" (see the file comment); "visual_vertical_tris" counts them.
## With [param limits] (story 069 AC3), each wall shape's triangles that the importer's own I9 predicate
## (track_checks_bake.gd _wall_triangle, at the shared wall_route_max_dist_m, against [param a]'s routes densified at
## [param spacing] as I9 densifies them) FAILs go to a second entry of the same wall attribute with "mesh"
## "walls_<wall>_wide"; "wide_wall_tris" counts them. The collision is unchanged triangle for triangle: same
## triangles, same attribute, only the Blender mesh differs.
## With [param limits], [param course] (the generator CourseData), [param settings] and [param step] (max_step_up,
## >= 0) as well (story 069 D9), each non-vertical ground triangle that the importer's own I16 slope verdict
## (track_checks_bake.gd slope_fail_at, called, not copied) FAILs leaves the ground: it goes, corners and winding
## unchanged, to the wall entry {"wall": SLOPE_WALL, "mesh": "walls_<SLOPE_WALL>_slope"}; "slope_wall_tris" counts
## them and "slope_walls" lists each (surface, ground index, the 9 floats, route and sample of the verdict), the list
## tools/legacy_blend_compare.gd accepts as the only ground-to-wall difference from the generator bake.
## [param mesh_slope_runs] (story 069 D10: track_check_mesh.gd slope_fail_runs on the generator course, the mesh.slope
## FAILs, steep runs taller than max_step_up) moves the same way, to the same list, every other non-vertical
## ground triangle steeper than ground_max_slope_deg against the run's route up that holds one of a run's steep hits
## (within MESH_SLOPE_MATCH_M); its list entry names the run's route and sample. Needs slope_on as well. Those faces
## go to the SLOPE_WALL wide entry "walls_<SLOPE_WALL>_wide" after its I9 triangles (story 069 D11: a drop face as a
## wall can face away from every route within the shared limit; the wide mesh is the one the I9 waiver names), and
## are not counted in "wide_wall_tris". Every "slope_walls" entry names its "mesh".
static func build_source(out: Dictionary, track: String, json_path: String, data: TrackCollisionData, a: CourseAuthoring,
		surfaces: SurfaceSet, walls: WallAttrSet, min_area: float, limits: TrackImportLimits = null, spacing: float = 0.0,
		course: CourseData = null, settings: CourseBuildSettings = null, step: float = -1.0, mesh_slope_runs: Array = []) -> String:
	out["format"] = FORMAT_NAME
	out["version"] = FORMAT_VERSION
	out["track_id"] = track
	out["extractor_sha256"] = lf_sha256(json_path)
	out["axes"] = "godot"
	# Ground, grouped by surface name in first-seen order.
	var by_surface: Dictionary = {}
	var order: PackedStringArray = PackedStringArray()
	var vertical: Dictionary = {}
	var vertical_order: PackedStringArray = PackedStringArray()
	var vertical_count: int = 0
	var slope_on: bool = limits != null and course != null and settings != null and step >= 0.0
	if slope_on and _wall_attr_named(walls, SLOPE_WALL) == null:
		return "the I16 slope wall attribute '%s' is not in the core WallAttrSet" % SLOPE_WALL
	var slope_buckets: Dictionary = _ImportBake.slope_buckets(course, settings.lateral_scan_range_m) if slope_on else {}
	var cos_limit: float = cos(deg_to_rad(limits.ground_max_slope_deg)) if slope_on else 1.0
	var slope_tris: PackedFloat64Array = PackedFloat64Array()
	# Story 069 D11: a mesh.slope run's face (a drop face, which as a wall may face away from every route within the
	# shared wall_route_max_dist_m) joins the wall attribute's wide mesh, the mesh the I9 legacy waiver names.
	var run_tris: PackedFloat64Array = PackedFloat64Array()
	var slope_list: Array = []
	for t in data.surface_of_face.size():
		var kind: String = _surface_name(surfaces, data.surface_of_face[t])
		if kind.is_empty():
			return "ground triangle %d has surface id %d, not in the core SurfaceSet" % [t, data.surface_of_face[t]]
		var fa: Vector3 = data.ground_faces[t * 3]
		var fb: Vector3 = data.ground_faces[t * 3 + 1]
		var fc: Vector3 = data.ground_faces[t * 3 + 2]
		var nrm: Vector3 = (fc - fa).cross(fb - fa)
		var is_vertical: bool = false
		if nrm.y <= 0.0 and nrm.length() * 0.5 >= min_area:
			if absf(nrm.y) > VERTICAL_EPS * nrm.length():
				return "ground triangle %d (%s) at %s (Godot) faces down (normal.y %.6f): a winding fault, not a vertical face" % [t, kind, (fa + fb + fc) / 3.0, nrm.normalized().y]
			is_vertical = true
			vertical_count += 1
		if slope_on and not is_vertical:
			var at: Vector2i = _ImportBake.slope_fail_at(course, slope_buckets, settings, cos_limit, step, fa, fb, fc)
			if at.x >= 0:
				var nine: PackedFloat64Array = PackedFloat64Array([fa.x, fa.y, fa.z, fb.x, fb.y, fb.z, fc.x, fc.y, fc.z])
				slope_tris.append_array(nine)
				var mid: Vector3 = (fa + fb + fc) / 3.0
				slope_list.append({"surface": kind, "wall": SLOPE_WALL, "mesh": "walls_%s%s" % [SLOPE_WALL, SLOPE_SUFFIX], "ground_index": t,
						"tri": Array(nine), "route": String(course.routes[at.x].id),
						"sample": at.y, "blender": "(%.3f, %.3f, %.3f)" % [mid.x, -mid.z, mid.y]})
				continue
			var run: Dictionary = mesh_slope_run_of(course, mesh_slope_runs, cos_limit, fa, fb, fc)
			if not run.is_empty():
				var nine2: PackedFloat64Array = PackedFloat64Array([fa.x, fa.y, fa.z, fb.x, fb.y, fb.z, fc.x, fc.y, fc.z])
				run_tris.append_array(nine2)
				var mid2: Vector3 = (fa + fb + fc) / 3.0
				slope_list.append({"surface": kind, "wall": SLOPE_WALL, "mesh": "walls_%s%s" % [SLOPE_WALL, WIDE_SUFFIX], "ground_index": t,
						"tri": Array(nine2), "route": String(run["route"]),
						"sample": int(run["sample"]), "blender": "(%.3f, %.3f, %.3f)" % [mid2.x, -mid2.z, mid2.y]})
				continue
		var bucket: Dictionary = vertical if is_vertical else by_surface  # shared by reference
		if not bucket.has(kind):
			bucket[kind] = PackedFloat64Array()
			if is_vertical:
				vertical_order.append(kind)
			else:
				order.append(kind)
		var arr: PackedFloat64Array = bucket[kind]
		for v: Vector3 in [fa, fb, fc]:
			arr.append_array(PackedFloat64Array([v.x, v.y, v.z]))
		bucket[kind] = arr
	var ground: Array = []
	for kind in order:
		ground.append({"surface": kind, "tris": Array(by_surface[kind])})
	out["ground"] = ground
	var visual: Array = []
	for kind in vertical_order:
		visual.append({"name": "%s_vertical_faces" % kind, "tris": Array(vertical[kind])})
	out["visual"] = visual
	out["visual_vertical_tris"] = vertical_count
	var wall_list: Array = []
	var buckets: Dictionary = wide_buckets(a, limits, spacing) if limits != null else {}
	var wide_count: int = 0
	# One wide entry per wall attribute, after the plain ones: two Blender objects of one name would export as
	# "walls_<wall>_wide.001", a mesh the waiver does not name.
	var wide_by_wall: Dictionary = {}
	for w in data.wall_faces.size():
		var attr: WallAttr = _wall_attr(walls, data.wall_attr_ids[w])
		if attr == null:
			return "wall shape %d has wall attribute id %d, not in the core WallAttrSet" % [w, data.wall_attr_ids[w]]
		var tris: PackedFloat64Array = PackedFloat64Array()
		var wide: PackedFloat64Array = wide_by_wall.get(String(attr.name), PackedFloat64Array())
		var faces: PackedVector3Array = data.wall_faces[w]
		for i in range(0, faces.size() - 2, 3):
			var is_wide: bool = limits != null and fails_i9(buckets, limits, faces[i], faces[i + 1], faces[i + 2])
			var dst: PackedFloat64Array = PackedFloat64Array()
			for v: Vector3 in [faces[i], faces[i + 1], faces[i + 2]]:
				dst.append_array(PackedFloat64Array([v.x, v.y, v.z]))
			if is_wide:
				wide.append_array(dst)
				wide_count += 1
			else:
				tris.append_array(dst)
		wall_list.append({"wall": String(attr.name), "tris": Array(tris)})
		if not wide.is_empty():
			wide_by_wall[String(attr.name)] = wide
	if not run_tris.is_empty():
		var joined: PackedFloat64Array = wide_by_wall.get(SLOPE_WALL, PackedFloat64Array())
		joined.append_array(run_tris)
		wide_by_wall[SLOPE_WALL] = joined
	for wall: String in wide_by_wall:
		wall_list.append({"wall": wall, "mesh": "walls_%s%s" % [wall, WIDE_SUFFIX], "tris": Array(wide_by_wall[wall])})
	if not slope_tris.is_empty():
		wall_list.append({"wall": SLOPE_WALL, "mesh": "walls_%s%s" % [SLOPE_WALL, SLOPE_SUFFIX], "tris": Array(slope_tris)})
	out["walls"] = wall_list
	out["wide_wall_tris"] = wide_count
	out["slope_wall_tris"] = slope_list.size()
	out["slope_walls"] = slope_list
	var probe_kind: String = _surface_name(surfaces, data.probe_surface_id)
	if probe_kind.is_empty():
		return "probe surface id %d is not in the core SurfaceSet" % data.probe_surface_id
	out["probe"] = {"point": _v3(data.probe_point), "surface": probe_kind}
	var movers: Array = []
	for m in data.movers:
		if m.surface_id != 0 or m.wall_attr_id != 0:
			return "mover %d has surface id %d / wall attribute id %d; the pipeline gives every mover 0 (no kk_ key sets them)" % [m.id, m.surface_id, m.wall_attr_id]
		var keys: Array = []
		for k in m.key_t.size():
			var r: Vector4 = m.key_rot[k]
			keys.append([m.key_t[k], m.key_pos[k].x, m.key_pos[k].y, m.key_pos[k].z, r.x, r.y, r.z, r.w])
		movers.append({"id": m.id, "shape": String(MoverDef.Shape.keys()[m.shape]).to_lower(), "solid": m.solid, "half_extents": _v3(m.half_extents),
				"radius": m.radius, "half_height": m.half_height, "period": m.period, "keys": keys})
	out["movers"] = movers
	var gates: Array = []
	for g in a.gates:
		gates.append({"index": g.index, "group": g.group, "width": g.width, "height": g.height, "next": Array(g.next),
				"key": g.key, "respawn": g.respawn, "pose": pose12(g.pose)})
	out["gates"] = gates
	var respawns: Array = []
	for r in a.respawns:
		respawns.append({"index": r.index, "pose": pose12(r.pose)})
	out["respawns"] = respawns
	var grid: Array = []
	for gp in a.grid:
		grid.append({"slot": gp.slot, "pose": pose12(gp.pose)})
	out["grid"] = grid
	var boxes: Array = []
	for b in a.item_boxes:
		boxes.append({"index": b.index, "pose": pose12(b.pose)})
	out["item_boxes"] = boxes
	var routes: Array = []
	for r in a.routes:
		if not r.hint_flags.is_empty() or not r.speed_cap.is_empty():
			return "route %s carries per-point hints; the blend source has no field for them yet" % r.id
		var pts: PackedFloat64Array = PackedFloat64Array()
		for p in r.points:
			pts.append_array(PackedFloat64Array([p.x, p.y, p.z]))
		routes.append({"id": String(r.id), "kind": String(r.kind), "closed": r.closed, "branch_type": String(r.branch_type),
				"min_speed": r.min_speed, "min_boost": r.min_boost, "lanes": r.lanes, "points": Array(pts)})
	out["routes"] = routes
	if not a.areas.is_empty():
		return "%d area(s): the blend source does not carry areas yet (Castle has none; story 061 adds them for Dungeon)" % a.areas.size()
	out["areas"] = []
	return ""


## The first run of [param runs] (track_check_mesh.gd slope_fail_runs) that has a steep hit on the ground triangle
## a, b, c, when the triangle is steeper than acos([param cos_limit]) against that run's route up at its sample; {}
## otherwise (story 069 D10). Pure.
static func mesh_slope_run_of(course: CourseData, runs: Array, cos_limit: float, a: Vector3, b: Vector3, c: Vector3) -> Dictionary:
	if runs.is_empty() or course == null:
		return {}
	var nrm: Vector3 = (c - a).cross(b - a)
	if not (nrm.length() > 0.0):
		return {}
	var n: Vector3 = nrm.normalized()
	var box: AABB = AABB(a, Vector3.ZERO).expand(b).expand(c).grow(MESH_SLOPE_MATCH_M)
	for run: Dictionary in runs:
		var route: CourseRoute = null
		for r: CourseRoute in course.routes:
			if String(r.id) == String(run["route"]):
				route = r
		if route == null or int(run["sample"]) >= route.up.size():
			continue
		if absf(n.dot(route.up[int(run["sample"])].normalized())) >= cos_limit:
			continue
		for q: Vector3 in run["points"]:
			if box.has_point(q) and point_on_triangle(q, a, b, c, MESH_SLOPE_MATCH_M):
				return run
	return {}


## True when [param q] lies within [param eps] m of the plane of a, b, c and inside the triangle (each edge's
## outward distance at most eps). Pure.
static func point_on_triangle(q: Vector3, a: Vector3, b: Vector3, c: Vector3, eps: float) -> bool:
	var n: Vector3 = (b - a).cross(c - a)
	if not (n.length() > 0.0):
		return false
	n = n.normalized()
	if absf((q - a).dot(n)) > eps:
		return false
	for e: Array in [[a, b], [b, c], [c, a]]:
		var p0: Vector3 = e[0]
		var p1: Vector3 = e[1]
		var out_dir: Vector3 = (p1 - p0).cross(n).normalized()
		if (q - p0).dot(out_dir) > eps:
			return false
	return true


## I9's route-sample buckets for [param a] (track_checks_bake.gd check_i9_wall_normals: every route densified at
## [param spacing], cells of wall_route_max_dist_m).
static func wide_buckets(a: CourseAuthoring, limits: TrackImportLimits, spacing: float) -> Dictionary:
	var cell: float = limits.wall_route_max_dist_m
	var buckets: Dictionary = {}
	for s: Vector3 in _ImportBake.route_samples(a, spacing):
		var k: Vector2i = Vector2i(floori(s.x / cell), floori(s.z / cell))
		if not buckets.has(k):
			buckets[k] = PackedVector3Array()
		buckets[k].append(s)
	return buckets


## True when the importer's I9 predicate (_wall_triangle, called, not copied) FAILs the wall triangle a, b, c at the
## shared wall_route_max_dist_m.
static func fails_i9(buckets: Dictionary, limits: TrackImportLimits, a: Vector3, b: Vector3, c: Vector3) -> bool:
	var r: Dictionary = _ImportChecks.new_result()
	_ImportBake._wall_triangle(r, buckets, limits, limits.wall_route_max_dist_m, "", a, b, c)
	return not r[_ImportChecks.FAIL].is_empty()


## [param t] as 12 numbers: basis x, y, z (columns), origin.
static func pose12(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z,
			t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]


## SHA-256 (lowercase hex) of the file at [param path] with every carriage return removed; "" when it is missing.
static func lf_sha256(path: String) -> String:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return ""
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(abs_path)
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes.get_string_from_utf8().replace("\r", "").to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func _surface_name(surfaces: SurfaceSet, id: int) -> String:
	for t in surfaces.types:
		if t.id == id:
			return String(t.kind)
	return ""


static func _wall_attr(walls: WallAttrSet, id: int) -> WallAttr:
	for w in walls.attrs:
		if w.id == id:
			return w
	return null


static func _wall_attr_named(walls: WallAttrSet, wall_name: String) -> WallAttr:
	for w in walls.attrs:
		if String(w.name) == wall_name:
			return w
	return null


static func _wall_tris(data: TrackCollisionData) -> int:
	var n: int = 0
	for f in data.wall_faces:
		n += int(f.size() / 3.0)
	return n


func _fail(why: String) -> int:
	print("BLEND_SOURCE FAIL %s" % why)
	return 1
