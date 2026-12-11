extends SceneTree
## Sector coverage and course-distance metric of a baked track (core-rebuild story 050 D6; since story 069 AC6 a
## diagnostic around the import check I18, ADR-0005 section 5 I18 v3.4). DEBUG TOOL, not game code.
##
## Loads the track package with TrackLoader, prints one "TRACK_SECTOR gate" line per gate, and runs
## track_checks_bake.gd check_i18_sector_metric on the baked course with the import's inputs (story 069 D13): the
## shipped TrackImportLimits (or --limits), the import context (TrackPostImport.load_context: SurfaceSet,
## CourseBuildSettings, legacy waivers) put through TrackBaker.with_waivers for the track id, and the loaded
## package's CollisionQuery, so the D12 edge road test runs as at import. The package keeps the baked routes, not
## the authored polylines, so the authored lines are read from the track's committed .glb
## (TrackLoader.TRACKS_ROOT/<id>/<id>.glb, parsed by TrackBaker.parse_authoring as at import): the metric is
## measured along the same authored line as at import. Without that .glb the baked CourseRoute samples stand in
## (sharp POLY corners then read as chords and the metric can read higher than at import; the output says so).
## The heuristic corner restoration of story 050 is gone (ADR-0005 rejected it in favour of POLY vertices in the
## exporter, section 3 Curves).
##
## Output: the gate lines, every I18 line ("TRACK_SECTOR I18 <verdict> <message>", uncapped), then last
##   TRACK_SECTOR RESULT PASS|FAIL <track> <the I18 PASS text>
## PASS when the check has no FAIL and no NOT_ASSESSED line (WARN lines are printed and do not fail).
## Exit: 0 PASS, 1 FAIL or the track does not load, 2 bad usage.
## Options: --track=<id> (required); --limits=<res:// or user:// path> runs the check with that TrackImportLimits
## instead of the shipped one (a control run: a copy with an impossible band must FAIL; it must load as a
## TrackImportLimits and pass its validate()).
## Run (inside the Godot lock):
##   godot --headless --path . -s res://tools/track_sector_check.gd -- --track=test_track [--limits=user://x.tres]

const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2
const _Loaded = preload("res://src/pipeline/loaded_track.gd")
const _Bake = preload("res://src/pipeline/track_checks_bake.gd")
const _Checks = preload("res://src/pipeline/track_checks.gd")
const _PostImport = preload("res://src/pipeline/track_post_import.gd")
const _Baker = preload("res://src/pipeline/track_baker.gd")
const _Compare = preload("res://tools/legacy_blend_compare.gd")

const USAGE: String = "usage: -- --track=<id> [--limits=<TrackImportLimits path>]"


func _init() -> void:
	var track: String = ""
	var limits_path: String = TrackImportLimits.CORE_PATH
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="):
			track = a.substr(8)
		elif a.begins_with("--limits="):
			limits_path = a.substr(9)
		else:
			print("TRACK_SECTOR RESULT FAIL usage: unknown argument %s (%s)" % [a, USAGE])
			quit(EXIT_USAGE)
			return
	if track.is_empty():
		print("TRACK_SECTOR RESULT FAIL usage: --track=<id> is required (%s)" % USAGE)
		quit(EXIT_USAGE)
		return
	var limits: TrackImportLimits = load(limits_path) as TrackImportLimits if ResourceLoader.exists(limits_path) else null
	if limits == null:
		print("TRACK_SECTOR RESULT FAIL usage: --limits %s is not a TrackImportLimits (%s)" % [limits_path, USAGE])
		quit(EXIT_USAGE)
		return
	var problems: PackedStringArray = limits.validate()
	if not problems.is_empty():
		print("TRACK_SECTOR RESULT FAIL usage: --limits %s does not validate: %s" % [limits_path, "; ".join(problems)])
		quit(EXIT_USAGE)
		return
	if limits_path != TrackImportLimits.CORE_PATH:
		print("TRACK_SECTOR limits %s (not the shipped file)" % limits_path)
	quit(_run(track, limits))


## The import's I18 context for [param track] (story 069 D13): load_context's shipped inputs with [param limits],
## put through TrackBaker.with_waivers as the bake does.
static func import_ctx(track: String, limits: TrackImportLimits) -> Dictionary:
	var ctx: Dictionary = _PostImport.load_context("")
	ctx[_Checks.CTX_LIMITS] = limits
	return _Baker.with_waivers(ctx, StringName(track), _Checks.new_result())


func _run(track: String, limits: TrackImportLimits) -> int:
	var loaded: _Loaded = _Loaded.new()
	var err: Error = TrackLoader.new().load_track(StringName(track), false, loaded)
	if err != OK:
		print("TRACK_SECTOR RESULT FAIL %s does not load: %s" % [track, loaded.problem])
		return EXIT_FAIL
	var c: CourseData = loaded.course
	print("TRACK_SECTOR track %s lap_length %.3f gates %d" % [track, c.lap_length, c.gate_s.size()])
	for g in c.gate_s.size():
		var fwd: Vector3 = -c.gate_xform[g].basis.z.normalized()
		print("TRACK_SECTOR gate %d origin (%.2f, %.2f, %.2f) fwd (%.3f, %.3f) width %.3f group %d s %.3f respawn %d"
				% [g, c.gate_xform[g].origin.x, c.gate_xform[g].origin.y, c.gate_xform[g].origin.z, fwd.x, fwd.z,
				2.0 * c.gate_half[g].x, c.gate_group[g], c.gate_s[g], c.gate_respawn[g]])
	var authoring: CourseAuthoring = authored_lines(track)
	if authoring == null:
		print("TRACK_SECTOR authored lines: no %s, the baked routes stand in (chords at POLY corners)" % glb_of(track))
		authoring = baked_authoring(c)
	else:
		print("TRACK_SECTOR authored lines from %s (as at import)" % glb_of(track))
	var r: Dictionary = _Bake.check_i18_sector_metric(import_ctx(track, limits), authoring, c, "", loaded.query)
	loaded.dispose()
	for v: String in [_Checks.FAIL, _Checks.NOT_ASSESSED, _Checks.WARN]:
		for m: String in r[v]:
			print("TRACK_SECTOR I18 %s %s" % [v, m])
	var ok: bool = r[_Checks.FAIL].is_empty() and r[_Checks.NOT_ASSESSED].is_empty()
	print("TRACK_SECTOR RESULT %s %s %s" % ["PASS" if ok else "FAIL", track, r[_Checks.PASS]])
	return EXIT_PASS if ok else EXIT_FAIL


## The committed .glb of [param track].
static func glb_of(track: String) -> String:
	return TrackLoader.TRACKS_ROOT.path_join(track).path_join("%s.glb" % track)


## The CourseAuthoring the import parses from [param track]'s .glb, or null without the file or a parseable scene.
static func authored_lines(track: String) -> CourseAuthoring:
	if not FileAccess.file_exists(glb_of(track)):
		return null
	var root: Node = _Compare.load_glb(glb_of(track))
	if root == null:
		return null
	var a: CourseAuthoring = _Baker.parse_authoring(root)
	root.free()
	return a


## A CourseAuthoring holding [param c]'s baked main and branch routes (the route samples as the polyline), the stand-in
## for the authored lines a package does not keep.
static func baked_authoring(c: CourseData) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	for route: CourseRoute in c.routes:
		if route.kind == CourseRoute.KIND_MAIN or route.kind == CourseRoute.KIND_BRANCH:
			a.add_route(route.id, route.kind, route.pos).closed = route.closed
	return a
