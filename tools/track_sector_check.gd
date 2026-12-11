extends SceneTree
## Sector coverage and course-distance metric of a baked track (core-rebuild story 050 D6; since story 069 AC6 a
## diagnostic around the import check I18, ADR-0005 section 5 I18 v3.4). DEBUG TOOL, not game code.
##
## Loads the track package with TrackLoader, prints one "TRACK_SECTOR gate" line per gate, and runs
## track_checks_bake.gd check_i18_sector_metric on the baked course, with the shipped TrackImportLimits. The package
## keeps the baked routes, not the authored polylines, so the routes the check walks here are the baked CourseRoute
## samples (main and branch): sharp POLY corners read as chords, and the metric can read higher than at import,
## which measures the authored line (ADR-0005 I18 rejected measuring the baked route as the gate; this tool is the
## diagnostic view, the import check is the gate). The heuristic corner restoration of story 050 is gone (ADR-0005
## rejected it in favour of POLY vertices in the exporter, section 3 Curves).
##
## Output: the gate lines, every I18 line ("TRACK_SECTOR I18 <verdict> <message>", uncapped), then last
##   TRACK_SECTOR RESULT PASS|FAIL <track> <the I18 PASS text>
## PASS when the check has no FAIL and no NOT_ASSESSED line (WARN lines are printed and do not fail).
## Exit: 0 PASS, 1 FAIL or the track does not load, 2 bad usage.
## Run (inside the Godot lock):
##   godot --headless --path . -s res://tools/track_sector_check.gd -- --track=test_track

const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2
const _Loaded = preload("res://src/pipeline/loaded_track.gd")
const _Bake = preload("res://src/pipeline/track_checks_bake.gd")
const _Checks = preload("res://src/pipeline/track_checks.gd")


func _init() -> void:
	var track: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="):
			track = a.substr(8)
		else:
			print("TRACK_SECTOR RESULT FAIL usage: unknown argument %s (usage: -- --track=<id>)" % a)
			quit(EXIT_USAGE)
			return
	if track.is_empty():
		print("TRACK_SECTOR RESULT FAIL usage: --track=<id> is required")
		quit(EXIT_USAGE)
		return
	quit(_run(track))


func _run(track: String) -> int:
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
	var r: Dictionary = _Bake.check_i18_sector_metric({_Checks.CTX_LIMITS: load(TrackImportLimits.CORE_PATH)}, baked_authoring(c), c, "")
	loaded.dispose()
	for v: String in [_Checks.FAIL, _Checks.NOT_ASSESSED, _Checks.WARN]:
		for m: String in r[v]:
			print("TRACK_SECTOR I18 %s %s" % [v, m])
	var ok: bool = r[_Checks.FAIL].is_empty() and r[_Checks.NOT_ASSESSED].is_empty()
	print("TRACK_SECTOR RESULT %s %s %s" % ["PASS" if ok else "FAIL", track, r[_Checks.PASS]])
	return EXIT_PASS if ok else EXIT_FAIL


## A CourseAuthoring holding [param c]'s baked main and branch routes (the route samples as the polyline), the stand-in
## for the authored lines a package does not keep.
static func baked_authoring(c: CourseData) -> CourseAuthoring:
	var a: CourseAuthoring = CourseAuthoring.new()
	for route: CourseRoute in c.routes:
		if route.kind == CourseRoute.KIND_MAIN or route.kind == CourseRoute.KIND_BRANCH:
			a.add_route(route.id, route.kind, route.pos).closed = route.closed
	return a
