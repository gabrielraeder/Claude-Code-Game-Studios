extends SceneTree
## Castle .blend bootstrap, the generator-course comparison (core-rebuild story 042 AC3; ADR-0004 section 15 consumer
## 2). DEBUG TOOL, not game code. Retired at A3 with the bootstrap (story 065).
##
## Reads the exported track .glb (tools/track_build.sh, from the .blend that tools/blender/legacy_to_blend.py wrote)
## with the runtime GLTFDocument, mesh compression off as the import preset sets it (tools/track_import_preset.gd
## meshes/force_disable_compression; without it positions are quantised and I8 / I11 judge different triangles), and
## runs the pipeline's own TrackBaker on it with the import's own inputs (TrackPostImport.load_context) except one,
## named on the MEASURE line, chosen by --settings:
## [br]- accepted (story 042 AC3 since 2026-12-11): the shipped settings with the accepted legacy waivers applied the
##   way the import applies them (TrackBaker.with_waivers: assets/data/core/legacy_track_waivers.tres, ADR-0004
##   section 14 v3.5), for the bake and for this tool's own CourseBuilder pass and mesh checks. It also loads the
##   package the import wrote (TrackLoader.load_track, unmirrored and mirrored: "package.load" lines), compares its
##   course with the generator course ("compare.package.*") and runs the mesh checks on it ("package.<side>.mesh.*").
## [br]- shipped (the default): the shipped settings without any waiver for this tool's own CourseBuilder pass, so
##   Castle builds no course (first corner 35 m < 60 m): why the waiver exists. The bake inside still applies them.
## [br]- waived: the story-034 legacy copy (tools/legacy_test_bake.gd legacy_settings: first_corner_min_m from
##   tools/parity/course_equivalence.json legacy_waivers), the settings the generator course was built with.
## None of them writes a package: nothing is saved and the shipped limits are unchanged.
## The bake's own lines are printed as "OBSERVE bake.<line>" (AC2 is tools/track_build.sh's verdict, not this
## tool's). Then, whether or not the bake refused, it parses the collision and authoring with the baker's own
## functions (TrackBaker.parse_collision / parse_authoring, TrackChecksBake.check_i15_course) and compares them with
## the generator course (tools/legacy_blend_source.gd saved it) and the blend source (geometry triangle for
## triangle, surface ids, movers), and runs the mesh track_check's drive-free checks (tools/track_check_mesh.gd
## run_checks), unmirrored and mirrored. Only the compare.* and mesh.* lines decide RESULT (story 042 AC3).
##
## The scene import differs from tools/track_build.sh's in the preset options GLTFDocument does not apply here
## (gltf/naming_version, nodes/root_scale, nodes/apply_root_scale, nodes/use_name_suffixes): the baker inputs are the
## import's, the scene front end is the runtime one. Castle's node names are plain, so the parse is the same
## (compare.geometry proves the triangles are).
##
## Run (inside the Godot lock; about 1 minute):
##   godot --headless --path . -s res://tools/legacy_blend_compare.gd -- [--track=castle_circuit] [--settings=accepted|shipped|waived] [--glb=PATH]
## --glb reads another .glb (the mutation pass exports mutated producers to build/legacy_tracks/mutants/).
## Prints a "# stamp" line (LF-normalised sha256 of this script, the .glb, the blend source, the generator course and
## collision, the package <track>.track.res the import wrote ("missing" when absent: gitignored, like the blend source),
## and "inputs": one sha256 over every importer / builder / producer / checker input, see INPUT_GLOBS),
## then "<PASS|WARN|NOT_ASSESSED|FAIL|OBSERVE> <check> <message>" lines, then "RESULT PASS|FAIL: ...". Exit 0 when no
## line FAILs or is NOT_ASSESSED, 1 otherwise, 2 on bad usage. (Story 042 D9 tolerated a mesh.slope NOT_ASSESSED line
## until ground_max_slope_deg existed; story 069 added it, so mesh.slope is judged like every other line.)
## [codeblock]
## const Compare = preload("res://tools/legacy_blend_compare.gd")
## var r: Dictionary = Compare.run("castle_circuit", Compare.SETTINGS_ACCEPTED)  # {lines, exit, measured}
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")
const Check = preload("res://tools/track_check_mesh.gd")
const _PostImport = preload("res://src/pipeline/track_post_import.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _BakeChecks = preload("res://src/pipeline/track_checks_bake.gd")
const _Checks = preload("res://src/pipeline/track_checks.gd")
const _Loader = preload("res://src/pipeline/track_loader.gd")
const _Loaded = preload("res://src/pipeline/loaded_track.gd")

const DEFAULT_TRACK: String = "castle_circuit"
const TRACKS_ROOT: String = "res://assets/tracks/core"
const SOURCE_DIR: String = "res://build/legacy_tracks"
const SELF_PATH: String = "res://tools/legacy_blend_compare.gd"
## Story 034's tolerance file; AC3 compares "within that story's tolerance": solo_norm_error_max_m (m).
const TOLERANCE_PATH: String = "res://tools/parity/course_equivalence.json"
const TOLERANCE_KEY: String = "solo_norm_error_max_m"
## The --settings values (see the header).
const SETTINGS_ACCEPTED: String = "accepted"
const SETTINGS_SHIPPED: String = "shipped"
const SETTINGS_WAIVED: String = "waived"
const SETTINGS: Array[String] = [SETTINGS_ACCEPTED, SETTINGS_SHIPPED, SETTINGS_WAIVED]
## How far (degrees) a gate, respawn or grid basis column may turn between the generator course and the package.
## Float32 and export round-off only (the run of record measured 0.0000); a tool epsilon, not tuning. A reversed gate
## or an identity-rotated pose turns by 90-180 degrees.
const BASIS_ANGLE_LIMIT_DEG: float = 0.1
## Mover period and key time agreement (s): float32 round-off of a JSON number; an epsilon, not tuning.
const TIME_EPS: float = 1e-4
## The generator's collision (tools/legacy_blend_source.gd saves it beside the blend source).
const COLLISION_SUFFIX: String = "_blend_source_collision.res"
## The files whose LF-normalised sha256 make up the "inputs" stamp (story 042 revise, QL G2 / G6): everything the
## import, the course build, the export and the two producer tools read besides the .blend / .glb, plus the accepted
## legacy waivers and the mesh checks the accepted compare applies (story 042 review 2026-12-11). A path ending in
## "/*.EXT" means every such file directly in that folder. Sorted by path before hashing.
const INPUT_GLOBS: Array[String] = ["src/pipeline/*.gd", "src/pipeline/track_schema.json", "src/core/course/*.gd",
		"assets/data/core/track_import_limits.tres", "assets/data/core/course_build_settings.tres",
		"assets/data/core/legacy_track_waivers.tres", "tools/track_check_mesh.gd",
		"tools/blender/common.py", "tools/blender/export_track.py", "tools/blender/track_schema.py",
		"tools/blender/legacy_to_blend.py", "tools/legacy_blend_source.gd", "tools/legacy_test_bake.gd",
		"tools/parity/course_equivalence.json", "tools/track_build.sh"]
const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2


func _initialize() -> void:
	var track: String = DEFAULT_TRACK
	var settings: String = SETTINGS_SHIPPED
	var glb_override: String = ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			track = arg.substr(8)
		elif arg.begins_with("--settings=") and arg.substr(11) in SETTINGS:
			settings = arg.substr(11)
		elif arg.begins_with("--glb="):
			glb_override = arg.substr(6)
		else:
			print("FAIL usage unknown argument %s (-- [--track=ID] [--settings=accepted|shipped|waived])" % arg)
			quit(EXIT_USAGE)
			return
	var r: Dictionary = run(track, settings, glb_override)
	print("\n".join(r["lines"]))
	quit(int(r["exit"]))


## The whole comparison of [param track] under [param settings] (SETTINGS_*, see the header). Returns
## {lines, exit, measured: {gate_max_m, route_max_m, s_max_m, lap_length_delta_m, tolerance_m, ...}}.
static func run(track: String, settings: String, glb_override: String = "") -> Dictionary:
	var lines: PackedStringArray = PackedStringArray()
	var measured: Dictionary = {}
	var glb: String = TRACKS_ROOT.path_join(track).path_join("%s.glb" % track) if glb_override.is_empty() else glb_override
	var source_path: String = SOURCE_DIR.path_join("%s_blend_source.json" % track)
	var course_path: String = SOURCE_DIR.path_join("%s_blend_source_course.res" % track)
	var collision_path: String = SOURCE_DIR.path_join(track + COLLISION_SUFFIX)
	lines.append("# stamp tool=%s glb=%s source=%s generator_course=%s generator_collision=%s package=%s inputs=%s settings=%s" % [
			lf_sha256(SELF_PATH), raw_sha256(glb), lf_sha256(source_path), raw_sha256(course_path), raw_sha256(collision_path),
			raw_sha256(_Loader.new().package_path(StringName(track))), inputs_sha256(), settings])
	var source: Dictionary = Bake.load_doc(source_path)
	var gen: CourseData = load(course_path) as CourseData if ResourceLoader.exists(course_path) else null
	var tol: float = float(Bake.load_doc(TOLERANCE_PATH).get(TOLERANCE_KEY, -1.0))
	measured["tolerance_m"] = tol
	if source.is_empty() or gen == null or not FileAccess.file_exists(glb) or not (tol > 0.0):
		lines.append("FAIL input missing: glb %s, blend source %s, generator course %s, tolerance %s (run tools/legacy_blend_source.gd, then legacy_to_blend.py and tools/track_build.sh)"
				% [FileAccess.file_exists(glb), not source.is_empty(), gen != null, tol])
		return finish(lines, measured)
	var root: Node = load_glb(glb)
	if root == null:
		lines.append("FAIL input GLTFDocument could not read %s" % glb)
		return finish(lines, measured)
	var ctx: Dictionary = _PostImport.load_context(glb)
	if settings == SETTINGS_WAIVED:
		ctx[_BakeChecks.CTX_BUILD_SETTINGS] = Bake.legacy_settings(track)
	# The bake takes the import's context as is: it applies the waivers itself (TrackBaker.bake).
	var report: Dictionary = _Baker.new().bake(root, ctx)
	for line: String in report["lines"]:
		lines.append("OBSERVE bake.%s" % line)
	if settings == SETTINGS_ACCEPTED:
		if not accept_waivers(root, ctx, lines):
			root.free()
			return finish(lines, measured)
		ctx = _Baker.with_waivers(ctx, _Baker.track_id_of(root), _Checks.new_result())
	lines.append("PASS measure settings %s: first_corner_min_m %.3f (MEASUREMENT, no package is written)" % [settings,
			(ctx[_BakeChecks.CTX_BUILD_SETTINGS] as CourseBuildSettings).first_corner_min_m])
	# The baker's own parse, independent of the refusal: what the package would hold.
	var data: TrackCollisionData = _Baker.parse_collision(root, ctx)
	var authoring: CourseAuthoring = _Baker.parse_authoring(root)
	root.free()
	if data == null or authoring == null:
		lines.append("FAIL parse TrackBaker.parse_collision / parse_authoring returned null")
		return finish(lines, measured)
	var probe: Dictionary = _BakeChecks.check_i11_probe(ctx, data, "")
	var query: CollisionQuery = probe["query"] as CollisionQuery
	if query == null:
		lines.append("FAIL parse no CollisionQuery from the baker's I11 probe: %s" % JSON.stringify(probe["result"]))
		return finish(lines, measured)
	var course: Dictionary = _BakeChecks.check_i15_course(ctx, authoring, query, data.movers, "")
	query.dispose()
	var got: CourseData = course["course"] as CourseData
	if got == null:
		lines.append("FAIL parse the CourseBuilder built no CourseData from the .glb authoring (see OBSERVE bake.TRACK_IMPORT ... I15 lines)")
		return finish(lines, measured)
	compare_course(gen, got, tol, lines, measured)
	compare_collision(source, data, lines, measured)
	var gen_data: TrackCollisionData = load(collision_path) as TrackCollisionData if ResourceLoader.exists(collision_path) else null
	compare_collision_vs_generator(gen_data, data, source, lines, measured)
	mesh_checks(data, got, ctx, lines)
	if settings == SETTINGS_ACCEPTED:
		package_checks(StringName(track), gen, tol, ctx, lines)
	return finish(lines, measured)


## Checks that the accepted legacy waivers of [param root]'s track apply cleanly to [param ctx]
## (TrackBaker.with_waivers adds no I2 FAIL or NOT_ASSESSED line). Adds a "PASS|FAIL measure waivers" line.
static func accept_waivers(root: Node, ctx: Dictionary, lines: PackedStringArray) -> bool:
	var i2: Dictionary = _Checks.new_result()
	_Baker.with_waivers(ctx, _Baker.track_id_of(root), i2)
	var bad: PackedStringArray = (i2[_Checks.FAIL] as PackedStringArray) + (i2[_Checks.NOT_ASSESSED] as PackedStringArray)
	if not ctx.has(_BakeChecks.CTX_WAIVERS) or not bad.is_empty():
		lines.append("FAIL measure waivers the accepted legacy waivers do not apply: %s" % ("no %s in the import context" % _BakeChecks.CTX_WAIVERS if bad.is_empty() else "; ".join(bad)))
		return false
	lines.append("PASS measure waivers the accepted legacy waivers of %s apply as the import applies them (TrackBaker.with_waivers)" % _Baker.track_id_of(root))
	return true


## The package the import wrote for [param track] (TrackLoader.load_track, the race's own load, unmirrored and
## mirrored): "package.load" lines, its course against the generator course [param gen] ("compare.package.*", the
## same checks and tolerance as the .glb parse) and the mesh checks on its own collision and course
## ("package.<side>.mesh.*").
static func package_checks(track: StringName, gen: CourseData, tol: float, ctx: Dictionary, lines: PackedStringArray) -> void:
	var loader: _Loader = _Loader.new()
	var loaded: _Loaded = _Loaded.new()
	for mirrored: bool in [false, true]:
		var side: String = "mirrored" if mirrored else "unmirrored"
		if loader.load_track(track, mirrored, loaded) != OK:
			lines.append("FAIL package.load %s %s: %s" % [side, loader.package_path(track), loaded.problem])
			loaded.dispose()
			return
		lines.append("PASS package.load %s %s loads through TrackLoader.load_track: %d ground triangles, %d wall shapes, %d gates, bake_key %s" % [side,
				loaded.package_path, loaded.collision.ground_triangle_count(), loaded.collision.wall_faces.size(), loaded.course.gate_count(),
				loaded.package.bake_key.left(16)])
	var pkg_course: CourseData = loaded.package.course
	var pkg_collision: TrackCollisionData = loaded.package.collision
	loaded.dispose()
	var pkg_lines: PackedStringArray = PackedStringArray()
	compare_course(gen, pkg_course, tol, pkg_lines, {})
	for line: String in pkg_lines:
		lines.append(line.replace(" compare.", " compare.package."))
	var mesh_lines: PackedStringArray = PackedStringArray()
	mesh_checks(pkg_collision, pkg_course, ctx, mesh_lines)
	for line: String in mesh_lines:
		lines.append(line.replace(" unmirrored.", " package.unmirrored.").replace(" mirrored.", " package.mirrored."))


## The scene of the .glb at [param path] through the runtime GLTFDocument (ADR-0005 section 1: the baker takes a
## scene root, whichever front end made it), mesh compression off like the import preset; null when it does not
## read. The caller frees it.
static func load_glb(path: String) -> Node:
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	# The flag is GLTFDocument's own (IMPORT_FLAG_FORCE_DISABLE_MESH_COMPRESSION, bound in modules/gltf/gltf_document.cpp of
	# 4.8-beta3 c51ff06e8; not in docs/engine-reference); compare.geometry proves it took effect.
	if doc.append_from_file(ProjectSettings.globalize_path(path), state, GLTFDocument.IMPORT_FLAG_FORCE_DISABLE_MESH_COMPRESSION) != OK:
		return null
	return doc.generate_scene(state)


## Gate poses and links, route samples and s, and surface spans of [param got] against the generator course [param gen].
## Positions within [param tol] (story 034's tolerance); links, groups, keys, respawns, span kinds and surface ids exact.
static func compare_course(gen: CourseData, got: CourseData, tol: float, lines: PackedStringArray, measured: Dictionary) -> void:
	# Gates (by index: the pipeline keeps kk_index).
	var bad: PackedStringArray = PackedStringArray()
	var gmax: Dictionary = {"origin": 0.0, "axis": 0.0, "half": 0.0, "s": 0.0}
	var gate_deg: float = 0.0
	if gen.gate_count() != got.gate_count():
		bad.append("%d gates, generator %d" % [got.gate_count(), gen.gate_count()])
	else:
		for i in gen.gate_count():
			gmax["origin"] = maxf(gmax["origin"], gen.gate_xform[i].origin.distance_to(got.gate_xform[i].origin))
			gmax["axis"] = maxf(gmax["axis"], (gen.gate_xform[i].basis.z - got.gate_xform[i].basis.z).length())
			gate_deg = maxf(gate_deg, basis_angle_deg(gen.gate_xform[i].basis, got.gate_xform[i].basis))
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
	measured["gate_basis_deg"] = gate_deg
	if gate_max > tol:
		bad.append("largest gate difference %.4f m over %.2f m" % [gate_max, tol])
	if gate_deg > BASIS_ANGLE_LIMIT_DEG:
		bad.append("a gate basis column turns %.4f deg, over %.2f deg (a reversed or rotated gate)" % [gate_deg, BASIS_ANGLE_LIMIT_DEG])
	lines.append(("PASS" if bad.is_empty() else "FAIL") + " compare.gates %d gates: largest difference origin %.4f m, axis %.4f, half-size %.4f m, s %.4f m (tolerance %.2f m), basis %.4f deg (limit %.2f deg); groups, keys, respawns and links identical%s; lap_length %+.4f m"
			% [got.gate_count(), gmax["origin"], gmax["axis"], gmax["half"], gmax["s"], tol, gate_deg, BASIS_ANGLE_LIMIT_DEG, "" if bad.is_empty() else ": " + "; ".join(bad.slice(0, 5)), got.lap_length - gen.lap_length])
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
		var attr: String = route_attr_difference(a, b)
		if not attr.is_empty():
			bad.append(attr)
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
	lines.append(("PASS" if bad.is_empty() else "FAIL") + " compare.routes %d routes matched by id: largest sample position / span end difference %.4f m, s_main difference %.4f m (tolerance %.2f m); kind, closed, branch_type, min_speed, min_boost, lane_count and lane offsets identical; %s%s"
			% [got.route_count(), route_max, s_max, tol, "; ".join(per_route), "" if bad.is_empty() else ": " + "; ".join(bad.slice(0, 5))])
	lines.append(("PASS" if span_bad.is_empty() and spans > 0 else "FAIL") + " compare.surface_spans %d spans: kinds and surface ids (span_ref) identical%s"
			% [spans, "" if span_bad.is_empty() else ": " + "; ".join(span_bad.slice(0, 5))])
	# Poses.
	var pose_max: float = 0.0
	var respawn_deg: float = 0.0
	var grid_deg: float = 0.0
	var pose_bad: String = ""
	if gen.respawn_pose.size() != got.respawn_pose.size() or gen.grid_pose.size() != got.grid_pose.size():
		pose_bad = "respawns %d (generator %d), grid %d (generator %d)" % [got.respawn_pose.size(), gen.respawn_pose.size(), got.grid_pose.size(), gen.grid_pose.size()]
	else:
		for i in gen.respawn_pose.size():
			pose_max = maxf(pose_max, gen.respawn_pose[i].origin.distance_to(got.respawn_pose[i].origin))
			respawn_deg = maxf(respawn_deg, basis_angle_deg(gen.respawn_pose[i].basis, got.respawn_pose[i].basis))
		for i in gen.grid_pose.size():
			pose_max = maxf(pose_max, gen.grid_pose[i].origin.distance_to(got.grid_pose[i].origin))
			grid_deg = maxf(grid_deg, basis_angle_deg(gen.grid_pose[i].basis, got.grid_pose[i].basis))
	measured["pose_max_m"] = pose_max
	measured["respawn_basis_deg"] = respawn_deg
	measured["grid_basis_deg"] = grid_deg
	var pose_ok: bool = pose_bad.is_empty() and pose_max <= tol and respawn_deg <= BASIS_ANGLE_LIMIT_DEG and grid_deg <= BASIS_ANGLE_LIMIT_DEG
	lines.append(("PASS" if pose_ok else "FAIL") + " compare.poses %d respawns, %d grid poses: largest origin difference %.4f m (tolerance %.2f m), basis respawn %.4f deg, grid %.4f deg (limit %.2f deg)%s"
			% [got.respawn_pose.size(), got.grid_pose.size(), pose_max, tol, respawn_deg, grid_deg, BASIS_ANGLE_LIMIT_DEG, "" if pose_bad.is_empty() else ": " + pose_bad])


## Ground and wall triangle counts, the per-triangle surface histogram, the probe and the mover keys of [param data]
## against the blend source [param source] (the generator bake's collision).
static func compare_collision(source: Dictionary, data: TrackCollisionData, lines: PackedStringArray, measured: Dictionary) -> void:
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var want: Dictionary = {}
	var want_tris: int = 0
	for g: Dictionary in source.get("ground", []):
		var n: int = int((g["tris"] as Array).size() / 9.0)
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
		wall_want += int((w["tris"] as Array).size() / 9.0)
	var wall_got: int = 0
	for f in data.wall_faces:
		wall_got += int(f.size() / 3.0)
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
		for t in int(faces.size() / 3.0):
			matched += _pool_take(pool, "w:" + wname, faces.slice(t * 3, t * 3 + 3), unmatched)
	var left: int = 0
	for k in pool:
		left += int(pool[k])
	measured["triangles_matched"] = matched
	lines.append(("PASS" if unmatched.is_empty() and left == 0 else "FAIL") + " compare.geometry %d ground + wall triangles identical to the blend source (float32 corners, winding and surface / wall name); %d unmatched in the package%s, %d blend-source triangles left over"
			% [matched, unmatched.size(), "" if unmatched.is_empty() else " (first: " + ", ".join(unmatched.slice(0, 3)) + ")", left])
	compare_movers(source.get("movers", []), data.movers, lines, measured)


## Every mover of [param want] (the blend source, Godot axes) against the package's [param got]: id, period, shape,
## solid, size (half extents, radius, half height) and, at every generator key time, the key position and rotation.
## Limits are ADR-0005 I13's own (TrackImportLimits mover_key_pos_tol_m and mover_key_rot_tol_deg).
static func compare_movers(want: Array, got: Array[MoverDef], lines: PackedStringArray, measured: Dictionary) -> void:
	var limits: TrackImportLimits = load(TrackImportLimits.CORE_PATH) as TrackImportLimits
	var pos_tol: float = limits.mover_key_pos_tol_m
	var rot_tol: float = limits.mover_key_rot_tol_deg
	var worst: Dictionary = {"pos": 0.0, "deg": 0.0, "size": 0.0}
	var bad: PackedStringArray = PackedStringArray()
	if want.size() != got.size():
		bad.append("%d movers, blend source %d" % [got.size(), want.size()])
	else:
		for i in want.size():
			var problem: String = _mover_difference(want[i], got[i], worst)
			if not problem.is_empty():
				bad.append(problem)
	measured["mover_key_max_m"] = worst["pos"]
	measured["mover_rot_max_deg"] = worst["deg"]
	measured["mover_size_max_m"] = worst["size"]
	var ok: bool = bad.is_empty() and worst["pos"] <= pos_tol and worst["size"] <= pos_tol and worst["deg"] <= rot_tol
	lines.append(("PASS" if ok else "FAIL") + " compare.movers %d movers: id, period, shape and solid identical; largest size difference %.6f m, key position difference %.6f m (limit %.3f m), key rotation difference %.4f deg (limit %.2f deg; ADR-0005 I13 limits) at the generator's key times%s"
			% [got.size(), worst["size"], worst["pos"], pos_tol, worst["deg"], rot_tol, "" if bad.is_empty() else ": " + "; ".join(bad.slice(0, 5))])


## "" when blend-source mover [param m] has the id, period, shape and solid of [param d]; folds the size, key position
## and key rotation differences into [param worst].
static func _mover_difference(m: Dictionary, d: MoverDef, worst: Dictionary) -> String:
	var shape: String = String(MoverDef.Shape.keys()[d.shape]).to_lower()
	if int(m["id"]) != d.id or absf(float(m["period"]) - d.period) > TIME_EPS or String(m["shape"]) != shape or bool(m["solid"]) != d.solid:
		return "mover %d: id %d period %.4f shape %s solid %s, blend source id %d period %.4f shape %s solid %s" % [d.id, d.id, d.period, shape,
				d.solid, int(m["id"]), float(m["period"]), m["shape"], m["solid"]]
	var he: Array = m["half_extents"]
	var size_d: float = maxf((Vector3(he[0], he[1], he[2]) - d.half_extents).length(),
			maxf(absf(float(m["radius"]) - d.radius), absf(float(m["half_height"]) - d.half_height)))
	worst["size"] = maxf(worst["size"], size_d)
	var keys: Array = m["keys"]
	for k in keys.size():
		var e: int = _key_index(d.key_t, float(keys[k][0]))
		if e < 0:
			return "mover %d has no key at t %.4f" % [d.id, float(keys[k][0])]
		worst["pos"] = maxf(worst["pos"], Vector3(keys[k][1], keys[k][2], keys[k][3]).distance_to(d.key_pos[e]))
		var qa: Quaternion = Quaternion(keys[k][4], keys[k][5], keys[k][6], keys[k][7]).normalized()
		var r: Vector4 = d.key_rot[e]
		var qb: Quaternion = Quaternion(r.x, r.y, r.z, r.w).normalized()
		worst["deg"] = maxf(worst["deg"], rad_to_deg(2.0 * acos(clampf(absf(qa.dot(qb)), 0.0, 1.0))))
	return ""


## The generator bake's own collision [param gen] (tools/legacy_blend_source.gd saved it) against the package's
## [param data] plus the blend source's Visual faces (the exactly vertical ground decision D6 moved out of Ground):
## triangle for triangle, as multisets tagged by surface / wall name. This measures "package collision + the 82 visual
## faces == generator bake" instead of summing counts, so a producer that moves, drops or re-tags a triangle FAILs.
static func compare_collision_vs_generator(gen: TrackCollisionData, data: TrackCollisionData, source: Dictionary, lines: PackedStringArray,
		measured: Dictionary) -> void:
	if gen == null:
		lines.append("FAIL compare.collision_vs_generator no generator collision under %s (re-run tools/legacy_blend_source.gd)" % SOURCE_DIR)
		return
	var pool: Dictionary = {}
	_pool_collision(pool, gen, false, [])
	var unmatched: Array = []
	var moved: int = accept_moved_faces(pool, source, unmatched)
	var matched: int = _pool_collision(pool, data, true, unmatched)
	var visual: int = 0
	for v: Dictionary in source.get("visual", []):
		var kind: String = String(v["name"]).trim_suffix("_vertical_faces")
		var tris: Array = v["tris"]
		for i in range(0, tris.size() - 8, 9):
			var f: PackedVector3Array = PackedVector3Array([Vector3(tris[i], tris[i + 1], tris[i + 2]),
					Vector3(tris[i + 3], tris[i + 4], tris[i + 5]), Vector3(tris[i + 6], tris[i + 7], tris[i + 8])])
			visual += _pool_put_or_take(pool, "g:" + kind, f, true, unmatched)
	var left: int = 0
	for k in pool:
		left += int(pool[k])
	var gen_tris: int = gen.surface_of_face.size() + _wall_tri_count(gen)
	measured["generator_tris"] = gen_tris
	measured["generator_ground_tris"] = gen.surface_of_face.size()
	lines.append(("PASS" if unmatched.is_empty() and left == 0 else "FAIL") + " compare.collision_vs_generator the generator bake's %d triangles (ground %d, walls %d) == the package's %d ground + wall triangles + %d Visual vertical faces, triangle for triangle (float32 corners, winding, surface / wall name); %d unmatched%s, %d generator triangles left over; %d generator ground faces expected on the wall layer (the blend source's slope_walls, I16 slope, story 069 D9)"
			% [gen_tris, gen.surface_of_face.size(), _wall_tri_count(gen), matched, visual, unmatched.size(),
			"" if unmatched.is_empty() else " (first: " + ", ".join(PackedStringArray(unmatched.slice(0, 3))) + ")", left, moved])


## Story 069 D9: re-tags in [param pool] (the generator bake's triangles) each face of the blend source's
## "slope_walls" list from ground "g:<surface>" to wall "w:<wall>", corners and winding unchanged, so the package is
## expected to hold exactly those faces on the wall layer and nothing else moved. A listed face that is not a
## generator ground face of that surface goes to [param unmatched] (the compare FAILs). Returns how many moved.
static func accept_moved_faces(pool: Dictionary, source: Dictionary, unmatched: Array) -> int:
	var moved: int = 0
	for m: Dictionary in source.get("slope_walls", []):
		var tri: Array = m.get("tri", [])
		if tri.size() != 9:
			unmatched.append("slope_walls entry %s has %d numbers, not 9" % [m.get("ground_index", "?"), tri.size()])
			continue
		var f: PackedVector3Array = PackedVector3Array([Vector3(tri[0], tri[1], tri[2]), Vector3(tri[3], tri[4], tri[5]),
				Vector3(tri[6], tri[7], tri[8])])
		if _pool_put_or_take(pool, "g:" + String(m.get("surface", "")), f, true, []) == 0:
			unmatched.append("slope_walls %s %s is not a generator ground face" % [m.get("surface", ""), f])
			continue
		_pool_put_or_take(pool, "w:" + String(m.get("wall", "")), f, false, [])
		moved += 1
	return moved


## Adds ([param take] false) or takes every ground and wall triangle of [param d] to / from [param pool]; returns how
## many were taken; the first few untaken ones go to [param unmatched].
static func _pool_collision(pool: Dictionary, d: TrackCollisionData, take: bool, unmatched: Array) -> int:
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var kinds: Dictionary = {}
	for t in surfaces.types:
		if not kinds.has(t.id):
			kinds[t.id] = String(t.kind)
	var names: Dictionary = {}
	for w in walls.attrs:
		names[w.id] = String(w.name)
	var taken: int = 0
	for t in d.surface_of_face.size():
		var f: PackedVector3Array = d.ground_faces.slice(t * 3, t * 3 + 3)
		taken += _pool_put_or_take(pool, "g:" + String(kinds.get(d.surface_of_face[t], "?")), f, take, unmatched)
	for w in d.wall_faces.size():
		var faces: PackedVector3Array = d.wall_faces[w]
		for t in int(faces.size() / 3.0):
			taken += _pool_put_or_take(pool, "w:" + String(names.get(d.wall_attr_ids[w], "?")), faces.slice(t * 3, t * 3 + 3), take, unmatched)
	return taken


## Adds triangle [param f] to [param pool] under [param tag], or ([param take]) takes it out: 1 when it was there,
## else 0 and (the first three) listed in [param unmatched].
static func _pool_put_or_take(pool: Dictionary, tag: String, f: PackedVector3Array, take: bool, unmatched: Array) -> int:
	var key: String = tri_key(tag, f)
	if not take:
		pool[key] = int(pool.get(key, 0)) + 1
		return 0
	if int(pool.get(key, 0)) > 0:
		pool[key] = int(pool[key]) - 1
		return 1
	if unmatched.size() < 3:
		unmatched.append("%s %s" % [tag, f])
	return 0


static func _wall_tri_count(d: TrackCollisionData) -> int:
	var n: int = 0
	for f in d.wall_faces:
		n += int(f.size() / 3.0)
	return n


## The largest angle (degrees) between matching columns of [param a] and [param b], each normalised (gate bases carry
## no scale, but a pose's might).
static func basis_angle_deg(a: Basis, b: Basis) -> float:
	var worst: float = 0.0
	for c in 3:
		var u: Vector3 = a[c].normalized()
		var v: Vector3 = b[c].normalized()
		worst = maxf(worst, rad_to_deg(acos(clampf(u.dot(v), -1.0, 1.0))))
	return worst


## "" when routes [param a] (generator) and [param b] (package) agree on branch_type, min_speed, min_boost, lane_count
## and lane offsets (exact: the same authored values), else the difference.
static func route_attr_difference(a: CourseRoute, b: CourseRoute) -> String:
	if a.branch_type != b.branch_type or not is_equal_approx(a.min_speed, b.min_speed) or not is_equal_approx(a.min_boost, b.min_boost) \
			or a.lane_count != b.lane_count or a.lane_offset != b.lane_offset:
		return "route %s: branch_type %s min_speed %.3f min_boost %.3f lanes %d %s, generator %s %.3f %.3f %d %s" % [a.id, b.branch_type, b.min_speed,
				b.min_boost, b.lane_count, b.lane_offset, a.branch_type, a.min_speed, a.min_boost, a.lane_count, a.lane_offset]
	return ""


## One sha256 (lowercase hex) over "<LF sha256> <path>\n" for every INPUT_GLOBS file, sorted by path; the run of record's
## bash stamp computes the same (production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh).
static func inputs_sha256() -> String:
	var paths: PackedStringArray = PackedStringArray()
	for g in INPUT_GLOBS:
		if g.contains("/*."):
			var dir: String = g.get_base_dir()
			var ext: String = g.get_extension()
			for f in DirAccess.get_files_at("res://" + dir):
				if f.get_extension() == ext:
					paths.append(dir.path_join(f))
		else:
			paths.append(g)
	paths.sort()
	var text: String = ""
	for p in paths:
		text += "%s %s\n" % [lf_sha256("res://" + p), p]
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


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
		if absf(key_t[e] - t) < TIME_EPS:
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


## Adds the RESULT line and the exit code: PASS only when no line FAILs or is NOT_ASSESSED (none is tolerated).
static func finish(lines: PackedStringArray, measured: Dictionary) -> Dictionary:
	var fails: int = 0
	var na: int = 0
	for line in lines:
		if line.begins_with("FAIL "):
			fails += 1
		elif line.begins_with("NOT_ASSESSED "):
			na += 1
	lines.append("RESULT %s: %d fail, %d not assessed" % ["PASS" if fails + na == 0 else "FAIL", fails, na])
	return {"lines": lines, "exit": EXIT_PASS if fails + na == 0 else EXIT_FAIL, "measured": measured}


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
