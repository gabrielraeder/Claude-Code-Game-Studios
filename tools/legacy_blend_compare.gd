extends SceneTree
## Castle .blend bootstrap, the generator-course comparison (core-rebuild story 042 AC3; ADR-0004 section 15 consumer
## 2). DEBUG TOOL, not game code. Retired at A3 with the bootstrap (story 065).
##
## Reads the exported track .glb (tools/track_build.sh, from the .blend that tools/blender/legacy_to_blend.py wrote)
## with the runtime GLTFDocument, mesh compression off as the import preset sets it (tools/track_import_preset.gd
## meshes/force_disable_compression; without it positions are quantised and I8 / I11 judge different triangles), and
## runs the pipeline's own TrackBaker on it with the import's own inputs (TrackPostImport.load_context) except one,
## named on the MEASURE line: --settings=waived replaces the shipped CourseBuildSettings with the story-034 legacy
## copy (tools/legacy_test_bake.gd legacy_settings: first_corner_min_m from tools/parity/course_equivalence.json
## legacy_waivers), the settings the generator course was built with. This is a measurement, never a package:
## nothing is saved, the shipped limits are unchanged, and the import itself (tools/track_build.sh) still uses the
## shipped settings. --settings=shipped (the default) bakes exactly as the import does.
## The bake's own lines are printed as "OBSERVE bake.<line>" (AC2 is tools/track_build.sh's verdict, not this
## tool's). Then, whether or not the bake refused, it parses the collision and authoring with the baker's own
## functions (TrackBaker.parse_collision / parse_authoring, TrackChecksBake.check_i15_course) and compares them with
## the generator course (tools/legacy_blend_source.gd saved it) and the blend source (geometry triangle for
## triangle, surface ids, movers), and runs the mesh track_check's drive-free checks (tools/track_check_mesh.gd
## run_checks), unmirrored and mirrored. Only the compare.* and mesh.* lines decide RESULT (story 042 AC3).
##
## Run (inside the Godot lock; about 1 minute):
##   godot --headless --path . -s res://tools/legacy_blend_compare.gd -- [--track=castle_circuit] [--settings=waived|shipped]
## Prints a "# stamp" line (LF-normalised sha256 of this script, the .glb, the blend source and the generator course),
## then "<PASS|WARN|NOT_ASSESSED|FAIL|OBSERVE> <check> <message>" lines, then "RESULT PASS|FAIL: ...". Exit 0 when no
## compare.* or mesh.* line FAILs or is NOT_ASSESSED except mesh.slope (story 035: NOT_ASSESSED by design until
## docs/architecture/proposals/adr-0003-slope-limit.md is decided), 1 otherwise, 2 on bad usage.
## [codeblock]
## const Compare = preload("res://tools/legacy_blend_compare.gd")
## var r: Dictionary = Compare.run("castle_circuit", true)  # {lines: PackedStringArray, exit: int, measured: {...}}
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")
const Check = preload("res://tools/track_check_mesh.gd")
const _PostImport = preload("res://src/pipeline/track_post_import.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _BakeChecks = preload("res://src/pipeline/track_checks_bake.gd")

const DEFAULT_TRACK: String = "castle_circuit"
const TRACKS_ROOT: String = "res://assets/tracks/core"
const SOURCE_DIR: String = "res://build/legacy_tracks"
const SELF_PATH: String = "res://tools/legacy_blend_compare.gd"
## Story 034's tolerance file; AC3 compares "within that story's tolerance": solo_norm_error_max_m (m).
const TOLERANCE_PATH: String = "res://tools/parity/course_equivalence.json"
const TOLERANCE_KEY: String = "solo_norm_error_max_m"
## The only NOT_ASSESSED line the result tolerates (story 035 design, recorded as a story 042 deviation).
const TOLERATED_NA: StringName = &"mesh.slope"
const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2


func _initialize() -> void:
	var track: String = DEFAULT_TRACK
	var waived: bool = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			track = arg.substr(8)
		elif arg == "--settings=waived":
			waived = true
		elif arg == "--settings=shipped":
			waived = false
		else:
			print("FAIL usage unknown argument %s (-- [--track=ID] [--settings=waived|shipped])" % arg)
			quit(EXIT_USAGE)
			return
	var r: Dictionary = run(track, waived)
	print("\n".join(r["lines"]))
	quit(int(r["exit"]))


## The whole comparison of [param track]; [param waived] bakes with the story-034 legacy settings. Returns
## {lines, exit, measured: {gate_max_m, route_max_m, s_max_m, lap_length_delta_m, tolerance_m, ...}}.
static func run(track: String, waived: bool) -> Dictionary:
	var lines: PackedStringArray = PackedStringArray()
	var measured: Dictionary = {}
	var glb: String = TRACKS_ROOT.path_join(track).path_join("%s.glb" % track)
	var source_path: String = SOURCE_DIR.path_join("%s_blend_source.json" % track)
	var course_path: String = SOURCE_DIR.path_join("%s_blend_source_course.res" % track)
	lines.append("# stamp tool=%s glb=%s source=%s generator_course=%s settings=%s" % [lf_sha256(SELF_PATH), raw_sha256(glb),
			lf_sha256(source_path), raw_sha256(course_path), "waived" if waived else "shipped"])
	var source: Dictionary = Bake.load_doc(source_path)
	var gen: CourseData = load(course_path) as CourseData if ResourceLoader.exists(course_path) else null
	var tol: float = float(Bake.load_doc(TOLERANCE_PATH).get(TOLERANCE_KEY, -1.0))
	measured["tolerance_m"] = tol
	if source.is_empty() or gen == null or not FileAccess.file_exists(glb) or not (tol > 0.0):
		lines.append("FAIL input missing: glb %s, blend source %s, generator course %s, tolerance %s (run tools/legacy_blend_source.gd, then legacy_to_blend.py and tools/track_build.sh)"
				% [FileAccess.file_exists(glb), not source.is_empty(), gen != null, tol])
		return _finish(lines, measured)
	var root: Node = load_glb(glb)
	if root == null:
		lines.append("FAIL input GLTFDocument could not read %s" % glb)
		return _finish(lines, measured)
	var ctx: Dictionary = _PostImport.load_context(glb)
	if waived:
		ctx[_BakeChecks.CTX_BUILD_SETTINGS] = Bake.legacy_settings(track)
	lines.append("PASS measure settings %s: first_corner_min_m %.3f (MEASUREMENT, no package is written)" % ["waived" if waived else "shipped",
			(ctx[_BakeChecks.CTX_BUILD_SETTINGS] as CourseBuildSettings).first_corner_min_m])
	var report: Dictionary = _Baker.new().bake(root, ctx)
	for line: String in report["lines"]:
		lines.append("OBSERVE bake.%s" % line)
	# The baker's own parse, independent of the refusal: what the package would hold.
	var data: TrackCollisionData = _Baker.parse_collision(root, ctx)
	var authoring: CourseAuthoring = _Baker.parse_authoring(root)
	root.free()
	if data == null or authoring == null:
		lines.append("FAIL parse TrackBaker.parse_collision / parse_authoring returned null")
		return _finish(lines, measured)
	var probe: Dictionary = _BakeChecks.check_i11_probe(ctx, data, "")
	var query: Object = probe["query"]
	if query == null:
		lines.append("FAIL parse no CollisionQuery from the baker's I11 probe: %s" % JSON.stringify(probe["result"]))
		return _finish(lines, measured)
	var course: Dictionary = _BakeChecks.check_i15_course(ctx, authoring, query, data.movers, "")
	query.dispose()
	var got: CourseData = course["course"] as CourseData
	if got == null:
		lines.append("FAIL parse the CourseBuilder built no CourseData from the .glb authoring (see OBSERVE bake.TRACK_IMPORT ... I15 lines)")
		return _finish(lines, measured)
	compare_course(gen, got, tol, lines, measured)
	compare_collision(source, data, lines, measured)
	mesh_checks(data, got, ctx, lines)
	return _finish(lines, measured)


## The scene of the .glb at [param path] through the runtime GLTFDocument (ADR-0005 section 1: the baker takes a
## scene root, whichever front end made it), mesh compression off like the import preset; null when it does not
## read. The caller frees it.
static func load_glb(path: String) -> Node:
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), state, GLTFDocument.IMPORT_FLAG_FORCE_DISABLE_MESH_COMPRESSION) != OK:
		return null
	return doc.generate_scene(state)


## Gate poses and links, route samples and s, and surface spans of [param got] against the generator course [param gen].
## Positions within [param tol] (story 034's tolerance); links, groups, keys, respawns, span kinds and surface ids exact.
static func compare_course(gen: CourseData, got: CourseData, tol: float, lines: PackedStringArray, measured: Dictionary) -> void:
	# Gates (by index: the pipeline keeps kk_index).
	var bad: PackedStringArray = PackedStringArray()
	var gmax: Dictionary = {"origin": 0.0, "axis": 0.0, "half": 0.0, "s": 0.0}
	if gen.gate_count() != got.gate_count():
		bad.append("%d gates, generator %d" % [got.gate_count(), gen.gate_count()])
	else:
		for i in gen.gate_count():
			gmax["origin"] = maxf(gmax["origin"], gen.gate_xform[i].origin.distance_to(got.gate_xform[i].origin))
			gmax["axis"] = maxf(gmax["axis"], (gen.gate_xform[i].basis.z - got.gate_xform[i].basis.z).length())
			gmax["half"] = maxf(gmax["half"], (gen.gate_half[i] - got.gate_half[i]).length())
			gmax["s"] = maxf(gmax["s"], absf(gen.gate_s[i] - got.gate_s[i]))
			if gen.gate_group[i] != got.gate_group[i] or gen.gate_key[i] != got.gate_key[i] or gen.gate_respawn[i] != got.gate_respawn[i]:
				bad.append("gate %d: group/key/respawn %d/%d/%d, generator %d/%d/%d" % [i, got.gate_group[i], got.gate_key[i],
						got.gate_respawn[i], gen.gate_group[i], gen.gate_key[i], gen.gate_respawn[i]])
		if gen.gate_next != got.gate_next or gen.gate_next_start != got.gate_next_start:
			bad.append("next links differ")
	var gate_max: float = maxf(maxf(gmax["origin"], gmax["axis"]), maxf(gmax["half"], gmax["s"]))
	measured["gate_max_m"] = gate_max
	measured["gate_parts_m"] = gmax
	measured["lap_length_delta_m"] = got.lap_length - gen.lap_length
	if gate_max > tol:
		bad.append("largest gate difference %.4f m over %.2f m" % [gate_max, tol])
	lines.append(("PASS" if bad.is_empty() else "FAIL") + " compare.gates %d gates: largest difference origin %.4f m, axis %.4f, half-size %.4f m, s %.4f m (tolerance %.2f m); groups, keys, respawns and links identical%s; lap_length %+.4f m"
			% [got.gate_count(), gmax["origin"], gmax["axis"], gmax["half"], gmax["s"], tol, "" if bad.is_empty() else ": " + "; ".join(bad.slice(0, 5)), got.lap_length - gen.lap_length])
	# Routes, matched by id: the pipeline orders routes by id (TrackBaker._parse_routes sorts them), the generator in
	# authoring order, so a junction span's span_ref (the other route's index) is compared through the route ids.
	bad = PackedStringArray()
	var route_max: float = 0.0
	var s_max: float = 0.0
	var span_bad: PackedStringArray = PackedStringArray()
	var spans: int = 0
	var per_route: PackedStringArray = PackedStringArray()
	var got_index: Dictionary = {}
	for k in got.route_count():
		got_index[got.routes[k].id] = k
	if gen.route_count() != got.route_count():
		bad.append("%d routes, generator %d" % [got.route_count(), gen.route_count()])
	for k in gen.route_count():
		var a: CourseRoute = gen.routes[k]
		if not got_index.has(a.id):
			bad.append("route %s missing" % a.id)
			continue
		var b: CourseRoute = got.routes[got_index[a.id]]
		if a.kind != b.kind or a.closed != b.closed:
			bad.append("route %s is %s closed %s, generator %s closed %s" % [a.id, b.kind, b.closed, a.kind, a.closed])
			continue
		if a.sample_count() != b.sample_count():
			bad.append("route %s has %d samples, generator %d" % [a.id, b.sample_count(), a.sample_count()])
			continue
		var r_max: float = 0.0
		var r_at: int = -1
		var rs_max: float = 0.0
		for i in a.sample_count():
			var d: float = a.pos[i].distance_to(b.pos[i])
			if d > r_max:
				r_max = d
				r_at = i
			rs_max = maxf(rs_max, absf(a.s_main[i] - b.s_main[i]))
		route_max = maxf(route_max, r_max)
		s_max = maxf(s_max, rs_max)
		per_route.append("%s %d samples: position %.4f m (sample %d), s_main %.4f m" % [a.id, a.sample_count(), r_max, r_at, rs_max])
		if a.span_count() != b.span_count():
			span_bad.append("route %s has %d spans, generator %d" % [a.id, b.span_count(), a.span_count()])
			continue
		for j in a.span_count():
			spans += 1
			var ref_a: Variant = a.span_ref[j]
			var ref_b: Variant = b.span_ref[j]
			if a.span_kind[j] == CourseRoute.SPAN_JUNCTION:
				ref_a = gen.routes[a.span_ref[j]].id if a.span_ref[j] >= 0 and a.span_ref[j] < gen.route_count() else a.span_ref[j]
				ref_b = got.routes[b.span_ref[j]].id if b.span_ref[j] >= 0 and b.span_ref[j] < got.route_count() else b.span_ref[j]
			if a.span_kind[j] != b.span_kind[j] or ref_a != ref_b:
				span_bad.append("route %s span %d is kind %d ref %s, generator kind %d ref %s" % [a.id, j, b.span_kind[j], ref_b, a.span_kind[j], ref_a])
			route_max = maxf(route_max, maxf(absf(a.span_from[j] - b.span_from[j]), absf(a.span_to[j] - b.span_to[j])))
	measured["route_max_m"] = route_max
	measured["s_max_m"] = s_max
	measured["spans"] = spans
	if route_max > tol or s_max > tol:
		bad.append("largest sample / span position difference %.4f m, s difference %.4f m, over %.2f m" % [route_max, s_max, tol])
	lines.append(("PASS" if bad.is_empty() else "FAIL") + " compare.routes %d routes matched by id: largest sample position / span end difference %.4f m, s_main difference %.4f m (tolerance %.2f m); %s%s"
			% [got.route_count(), route_max, s_max, tol, "; ".join(per_route), "" if bad.is_empty() else ": " + "; ".join(bad.slice(0, 5))])
	lines.append(("PASS" if span_bad.is_empty() and spans > 0 else "FAIL") + " compare.surface_spans %d spans: kinds and surface ids (span_ref) identical%s"
			% [spans, "" if span_bad.is_empty() else ": " + "; ".join(span_bad.slice(0, 5))])
	# Poses.
	var pose_max: float = 0.0
	var pose_bad: String = ""
	if gen.respawn_pose.size() != got.respawn_pose.size() or gen.grid_pose.size() != got.grid_pose.size():
		pose_bad = "respawns %d (generator %d), grid %d (generator %d)" % [got.respawn_pose.size(), gen.respawn_pose.size(), got.grid_pose.size(), gen.grid_pose.size()]
	else:
		for i in gen.respawn_pose.size():
			pose_max = maxf(pose_max, gen.respawn_pose[i].origin.distance_to(got.respawn_pose[i].origin))
		for i in gen.grid_pose.size():
			pose_max = maxf(pose_max, gen.grid_pose[i].origin.distance_to(got.grid_pose[i].origin))
	measured["pose_max_m"] = pose_max
	lines.append(("PASS" if pose_bad.is_empty() and pose_max <= tol else "FAIL") + " compare.poses %d respawns, %d grid poses: largest origin difference %.4f m (tolerance %.2f m)%s"
			% [got.respawn_pose.size(), got.grid_pose.size(), pose_max, tol, "" if pose_bad.is_empty() else ": " + pose_bad])


## Ground and wall triangle counts, the per-triangle surface histogram, the probe and the mover keys of [param data]
## against the blend source [param source] (the generator bake's collision).
static func compare_collision(source: Dictionary, data: TrackCollisionData, lines: PackedStringArray, measured: Dictionary) -> void:
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var want: Dictionary = {}
	var want_tris: int = 0
	for g: Dictionary in source.get("ground", []):
		var n: int = (g["tris"] as Array).size() / 9
		want[String(g["surface"])] = n
		want_tris += n
	var got: Dictionary = {}
	for id in data.surface_of_face:
		var kind: String = ""
		for t in surfaces.types:
			if t.id == id:
				kind = String(t.kind)
		got[kind] = int(got.get(kind, 0)) + 1
	var wall_want: int = 0
	for w: Dictionary in source.get("walls", []):
		wall_want += (w["tris"] as Array).size() / 9
	var wall_got: int = 0
	for f in data.wall_faces:
		wall_got += f.size() / 3
	var same: bool = want == got and wall_want == wall_got
	var moved: int = int(source.get("visual_vertical_tris", 0))
	lines.append(("PASS" if same else "FAIL") + " compare.surfaces ground %d triangles (blend source %d; the generator bake %d = these + %d exactly vertical ground faces moved to Visual), per surface %s (blend source %s); walls %d triangles (blend source %d)"
			% [data.surface_of_face.size(), want_tris, want_tris + moved, moved, JSON.stringify(got, "", true), JSON.stringify(want, "", true), wall_got, wall_want])
	# Triangle for triangle: every pipeline triangle (float32 corners, winding kept, surface or wall name) is a blend
	# source triangle, as a multiset; proves the Blender round trip changed no position, winding or id.
	var pool: Dictionary = {}
	for g: Dictionary in source.get("ground", []):
		_pool_add(pool, "g:" + String(g["surface"]), g["tris"])
	for w: Dictionary in source.get("walls", []):
		_pool_add(pool, "w:" + String(w["wall"]), w["tris"])
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var unmatched: PackedStringArray = PackedStringArray()
	var matched: int = 0
	for t in data.surface_of_face.size():
		var kind: String = ""
		for st in surfaces.types:
			if st.id == data.surface_of_face[t]:
				kind = String(st.kind)
		var f: PackedVector3Array = data.ground_faces.slice(t * 3, t * 3 + 3)
		matched += _pool_take(pool, "g:" + kind, f, unmatched)
	for w in data.wall_faces.size():
		var wname: String = ""
		for wa in walls.attrs:
			if wa.id == data.wall_attr_ids[w]:
				wname = String(wa.name)
		var faces: PackedVector3Array = data.wall_faces[w]
		for t in faces.size() / 3:
			matched += _pool_take(pool, "w:" + wname, faces.slice(t * 3, t * 3 + 3), unmatched)
	var left: int = 0
	for k in pool:
		left += int(pool[k])
	measured["triangles_matched"] = matched
	lines.append(("PASS" if unmatched.is_empty() and left == 0 else "FAIL") + " compare.geometry %d ground + wall triangles identical to the blend source (float32 corners, winding and surface / wall name); %d unmatched in the package%s, %d blend-source triangles left over"
			% [matched, unmatched.size(), "" if unmatched.is_empty() else " (first: " + ", ".join(unmatched.slice(0, 3)) + ")", left])
	# Movers: keys within float32 of the generator's.
	var key_max: float = 0.0
	var mbad: String = ""
	var movers: Array = source.get("movers", [])
	if movers.size() != data.movers.size():
		mbad = "%d movers, blend source %d" % [data.movers.size(), movers.size()]
	else:
		for i in movers.size():
			var m: Dictionary = movers[i]
			var d: MoverDef = data.movers[i]
			if int(m["id"]) != d.id or absf(float(m["period"]) - d.period) > 1e-4:
				mbad = "mover %d: id %d period %.4f, blend source id %d period %.4f" % [i, d.id, d.period, int(m["id"]), float(m["period"])]
				break
			var keys: Array = m["keys"]
			for k in keys.size():
				var t: float = float(keys[k][0])
				var p: Vector3 = Vector3(keys[k][1], keys[k][2], keys[k][3])
				var e: int = _key_index(d.key_t, t)
				if e < 0:
					mbad = "mover %d has no key at t %.4f" % [d.id, t]
					break
				key_max = maxf(key_max, p.distance_to(d.key_pos[e]))
	measured["mover_key_max_m"] = key_max
	lines.append(("PASS" if mbad.is_empty() and key_max <= 0.001 else "FAIL") + " compare.movers %d movers: largest key position difference %.6f m at the generator's key times (limit 0.001 m, ADR-0005 I13's 1 mm)%s"
			% [data.movers.size(), key_max, "" if mbad.is_empty() else ": " + mbad])


## Adds the triangles of the flat 9-number list [param tris] to [param pool] under [param tag] (a multiset).
static func _pool_add(pool: Dictionary, tag: String, tris: Array) -> void:
	for i in range(0, tris.size() - 8, 9):
		var f: PackedVector3Array = PackedVector3Array([Vector3(tris[i], tris[i + 1], tris[i + 2]),
				Vector3(tris[i + 3], tris[i + 4], tris[i + 5]), Vector3(tris[i + 6], tris[i + 7], tris[i + 8])])
		var key: String = tri_key(tag, f)
		pool[key] = int(pool.get(key, 0)) + 1


## Takes triangle [param f] out of [param pool]; 1 when it was there, else 0 and its key is listed in [param unmatched].
static func _pool_take(pool: Dictionary, tag: String, f: PackedVector3Array, unmatched: PackedStringArray) -> int:
	var key: String = tri_key(tag, f)
	if int(pool.get(key, 0)) > 0:
		pool[key] = int(pool[key]) - 1
		return 1
	if unmatched.size() < 3:
		unmatched.append("%s %s" % [tag, f])
	return 0


## A triangle's identity: [param tag] and its three float32 corners, rotated to start at the smallest so the cyclic
## order (the winding) is kept but the start vertex does not matter.
static func tri_key(tag: String, f: PackedVector3Array) -> String:
	var hex: PackedStringArray = PackedStringArray()
	for v in f:
		hex.append(PackedFloat32Array([v.x, v.y, v.z]).to_byte_array().hex_encode())
	var best: String = ""
	for r in 3:
		var k: String = "%s|%s|%s" % [hex[r], hex[(r + 1) % 3], hex[(r + 2) % 3]]
		if best.is_empty() or k < best:
			best = k
	return tag + "|" + best


static func _key_index(key_t: PackedFloat32Array, t: float) -> int:
	for e in key_t.size():
		if absf(key_t[e] - t) < 1e-4:
			return e
	return -1


## The mesh track_check's drive-free checks (story 035, tools/track_check_mesh.gd run_checks) on the parsed course and
## collision, unmirrored and mirrored (ADR-0005 section 7), with the import's vehicles, limits and settings.
static func mesh_checks(collision: TrackCollisionData, course_data: CourseData, ctx: Dictionary, lines: PackedStringArray) -> void:
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var import_limits: Object = load(TrackImportLimits.CORE_PATH)
	var limits: Check.Limits = Check.Limits.from_data(_PostImport.load_vehicles(), Bake.load_doc(Check.CONFIG_PATH), import_limits)
	var settings: CourseBuildSettings = ctx[_BakeChecks.CTX_BUILD_SETTINGS]
	for mirrored in [false, true]:
		var data: TrackCollisionData = collision.mirrored() if mirrored else collision
		var course: CourseData = course_data.mirrored() if mirrored else course_data
		var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, surfaces, walls, import_limits.get(&"probe_max_drop_m"))
		var tag: String = "mirrored" if mirrored else "unmirrored"
		if checked.query == null:
			lines.append("FAIL mesh.%s checked_query: %s" % [tag, checked.problem])
			continue
		for l: CourseCheckLine in Check.run_checks(course, checked.query, limits, settings):
			lines.append("%s %s.%s" % [CourseCheckLine.Verdict.keys()[l.verdict], tag, l.text().substr(l.text().find(" ") + 1)])
		checked.query.dispose()


## Adds the RESULT line and the exit code.
static func _finish(lines: PackedStringArray, measured: Dictionary) -> Dictionary:
	var fails: int = 0
	var na: int = 0
	var tolerated: int = 0
	for line in lines:
		if line.begins_with("FAIL "):
			fails += 1
		elif line.begins_with("NOT_ASSESSED "):
			var id: String = line.get_slice(" ", 1)
			if id.ends_with("." + String(TOLERATED_NA)):
				tolerated += 1
			else:
				na += 1
	lines.append("RESULT %s: %d fail, %d not assessed (%d tolerated %s line(s), story 035 design)" % ["PASS" if fails + na == 0 else "FAIL", fails, na, tolerated, TOLERATED_NA])
	return {"lines": lines, "exit": EXIT_PASS if fails + na == 0 else EXIT_FAIL, "measured": measured}


## The verdict word of a "TRACK_IMPORT <verdict> ..." line ("PASS" for a line without one).
static func _verdict_of(line: String) -> String:
	var v: String = line.get_slice(" ", 1)
	return v if v in ["PASS", "WARN", "NOT_ASSESSED", "FAIL"] else "PASS"


## LF-normalised SHA-256 (lowercase hex) of a text file; "missing" when absent.
static func lf_sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_string(path).replace("\r", "").to_utf8_buffer())
	return ctx.finish().hex_encode()


## SHA-256 (lowercase hex) of a binary file's bytes; "missing" when absent.
static func raw_sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	return FileAccess.get_sha256(path)
