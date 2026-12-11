extends SceneTree
## Mesh track_check (core-rebuild story 035; ADR-0004 section 13 and Migration Plan step 1; ADR-0003 section 5
## step-up contract; design/gdd/course-data.md section 8 AC4, AC5). DEBUG TOOL, not game code.
##
## Checks a baked track by sampling, never by driving karts. It prints a "# stamp" line (STAMP_KEYS: LF-normalised
## sha256 of this script, CONFIG_PATH, tools/legacy_test_bake.gd, the BUILDER_DIR sources and the input JSON, so a
## retained output names the sources it ran on), then one line per check,
##   <PASS|WARN|NOT_ASSESSED|FAIL> <check id> <message>
## then "RESULT PASS|FAIL: ...". Exit codes: EXIT_PASS 0 (no FAIL line), EXIT_FAIL 1 (a check FAILs, or the input
## cannot be baked, or --remove-gate names no gate), EXIT_USAGE 2 (a bad command line: no --track, an unknown
## argument, a non-integer --remove-gate, a malformed --ledge; nothing is baked).
##   - builder.<id>: every CourseBuilder check line (ADR-0004 section 13, run on the track's CourseAuthoring and
##     CollisionQuery; the line set is CourseBuilder.CHECK_ORDER, reused, not re-implemented).
##   - mesh.load: the load checks (format_version, then the native loader's CourseRuntime.validate_packed).
##   - mesh.route_tables, mesh.span_next, mesh.hint_arrays: the baked per-route tables are consistent.
##   - mesh.step_up: ADR-0003 section 5. Along every drivable route (every kind but item), on the route line, the
##     static ground (first hit of a cast along the sample's -up from ground_cast_up_m above) must not rise more
##     than max_step_up between two consecutive samples (ADR-0005 I16's line, on the baked course). max_step_up is
##     the smallest VehicleStats.probe_lift of the vehicles (data, not a literal). Such a rise must be wall. FAIL.
##   - mesh.step_up_road: the same rise test on lanes every spacing metres across the rest of the road surface
##     (half_left / half_right). Its verdict over the limit is the CONFIG_PATH key ROAD_VERDICT_KEY, "WARN" or
##     "FAIL": WARN for the frozen 2.5D tracks, which have ground steps off the line (deck folds, stacked decks) that
##     the frozen kart's height spring hid; FAIL is meant for authored tracks (story 042). Any other value FAILs.
##   - mesh.slope: the slope half of the same rule, measured against the route's up at the sample. It reads the
##     optional field SLOPE_FIELD of TrackImportLimits (the field docs/architecture/proposals/adr-0003-slope-limit.md
##     proposes, not approved); while the field does not exist or holds no value, the line is NOT_ASSESSED and names
##     the missing value (story 039 decision D5). A hit steeper than the limit FAILs only when the steep run through
##     it is taller than max_step_up (ADR-0003 section 5 as worded 2026-12-11, the height test of ADR-0005 I16 v3.4,
##     story 069 decision D10): a steep riser no taller than probe_lift is a kerb the step-up climbs and stays ground.
##     The run's height is measured by steep_run_height (casts walking down and up the slope).
##   - mesh.key_groups, mesh.main_gate_gap, mesh.main_gate_turn: the GDD proposal lines (AC4, AC5), WARN only;
##     thresholds from CONFIG_PATH.
##
## The generator-baked tracks (ADR-0004 section 15): the track is the extractor JSON build/legacy_tracks/<id>.json,
## baked by tools/legacy_test_bake.gd (collision, about 100 s per track) and authored and built by its
## build_course (the story-034 path, with its legacy first_corner waiver).
## Run (inside the Godot lock):
##   godot --headless --path . -s res://tools/track_check_mesh.gd -- --track=castle_circuit [--in=DIR]
##        [--remove-gate=KK_INDEX | --remove-gate-stripped=KK_INDEX] [--ledge=ROUTE:ALONG:HEIGHT[:LENGTH]]
## --remove-gate, --remove-gate-stripped and --ledge check a broken copy (AC3 of the story): the authoring without
## that gate, its next links left naming it (--remove-gate, the AC3 copy: builder.next_links FAILs), or with it also
## stripped from every next list (--remove-gate-stripped: what an author gets by deleting the gate; the builder
## accepts it when the remaining gates still cover the lap, so it need not FAIL); or the collision with a flat ground slab HEIGHT m above the road from half a sample
## after ALONG, LENGTH m long (default LEDGE_LENGTH_M), across the road.
## From code:
## [codeblock]
## const Check = preload("res://tools/track_check_mesh.gd")
## var report: Check.Report = Check.check_doc(doc, "castle_circuit", surfaces, walls, {})
## print("\n".join(report.lines))  # report.exit_code(): 1 on any FAIL
## var lines: Array[CourseCheckLine] = Check.run_checks(course, query, Check.Limits.from_data(vehicles, cfg, import_limits), settings)
## var args: Dictionary = Check.parse_args(PackedStringArray(["--track=castle_circuit"]))  # args["problem"]: "" when valid
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")

## The proposal thresholds and the step_up_road verdict (data, not literals).
const CONFIG_PATH: String = "res://tools/track_check_mesh.json"
## CONFIG_PATH key of mesh.step_up_road's verdict over max_step_up: "WARN" (the default when absent) or "FAIL".
const ROAD_VERDICT_KEY: String = "step_up_road_verdict"
## Optional TrackImportLimits field holding the steepest drivable ground slope in degrees (the name proposed by
## docs/architecture/proposals/adr-0003-slope-limit.md). It does not exist yet (story 039 D5); once it holds a
## value, mesh.slope checks it with no code change.
const SLOPE_FIELD: StringName = &"ground_max_slope_deg"
## Step (m) of mesh.slope's walk along a steep hit's slope (steep_run_height). A sampling resolution, not tuning: a
## face steeper than atan((ground_cast_up_m + max_step_up) / SLOPE_WALK_STEP_M) (88.6 deg with the shipped 2 m and
## 0.5 m) can be climbed past in one step and under-measured.
const SLOPE_WALK_STEP_M: float = 0.05
## Shortest normal (its part across the route up) that still gives a slope direction. A float guard, not tuning.
const SLOPE_ACROSS_EPSILON: float = 1e-6
## The vehicle field holding ADR-0003's max step-up (probe_lift).
const STEP_FIELD: StringName = &"probe_lift"
## GroundHit.collider_id of the static world (ADR-0002; course_builder.gd reads it the same way). A mover hit carries
## the mover's id and is not ground.
const STATIC_COLLIDER_ID: int = 0
## Check ids of the drive-free checks.
const CHECK_LOAD: StringName = &"mesh.load"
const CHECK_ROUTE_TABLES: StringName = &"mesh.route_tables"
const CHECK_SPAN_NEXT: StringName = &"mesh.span_next"
const CHECK_HINT_ARRAYS: StringName = &"mesh.hint_arrays"
const CHECK_STEP_UP: StringName = &"mesh.step_up"
const CHECK_STEP_UP_ROAD: StringName = &"mesh.step_up_road"
const CHECK_SLOPE: StringName = &"mesh.slope"
const CHECK_KEY_GROUPS: StringName = &"mesh.key_groups"
const CHECK_MAIN_GATE_GAP: StringName = &"mesh.main_gate_gap"
const CHECK_MAIN_GATE_TURN: StringName = &"mesh.main_gate_turn"
## Prefix of the reused CourseBuilder lines.
const BUILDER_PREFIX: String = "builder."
## The sources the "# stamp" line hashes, in STAMP_KEYS order (input: the track JSON read).
const STAMP_KEYS: PackedStringArray = ["tool", "config", "bake", "builder", "input"]
const STAMP_TOOL_PATH: String = "res://tools/track_check_mesh.gd"
const STAMP_BAKE_PATH: String = "res://tools/legacy_test_bake.gd"
## The CourseBuilder sources (every .gd here) the stamp's "builder" field hashes.
const BUILDER_DIR: String = "res://src/core/course"
## The usage text of a bad command line.
const USAGE: String = "usage: -- --track=ID [--in=DIR] [--remove-gate=KK | --remove-gate-stripped=KK] [--ledge=ROUTE:ALONG:HEIGHT[:LENGTH]]"
## Offenders a message names before "and N more". A report format value, not tuning.
const MAX_LISTED: int = 5
## Default length (m) of a --ledge slab, and how far (m) it reaches past the widest road edge. Test-copy geometry.
const LEDGE_LENGTH_M: float = 4.0
const LEDGE_MARGIN_M: float = 1.0
## How far (m) above the ledge height the ground probe under the ledge starts (it reaches as far below). Test-copy geometry.
const LEDGE_PROBE_M: float = 1.0
## Faces sampled to learn the bake's up-facing winding. A loop bound, not tuning.
const WINDING_SAMPLE: int = 200
## Exit codes.
const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2

const _PASS: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS
const _WARN: CourseCheckLine.Verdict = CourseCheckLine.Verdict.WARN
const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED
const _FAIL: CourseCheckLine.Verdict = CourseCheckLine.Verdict.FAIL


## The limits the checks compare against, all from data. A negative or NAN field means "unknown": its check is
## NOT_ASSESSED.
class Limits:
	extends RefCounted
	## ADR-0003 max step-up (m): the smallest probe_lift of the vehicles; -1 with none.
	var max_step_up: float = -1.0
	## Steepest drivable slope (degrees) from the optional TrackImportLimits SLOPE_FIELD; NAN while it has none.
	var slope_limit_deg: float = NAN
	## Proposal thresholds (CONFIG_PATH); -1 when the config lacks them.
	var min_key_groups: int = -1
	var max_main_gate_gap_m: float = -1.0
	var max_main_gate_turn_deg: float = -1.0
	## mesh.step_up_road's verdict over max_step_up (CONFIG_PATH ROAD_VERDICT_KEY), and why the key is unusable ("" if usable).
	var road_verdict: CourseCheckLine.Verdict = CourseCheckLine.Verdict.WARN
	var road_verdict_problem: String = ""

	## Limits from [param vehicles] (VehicleStats, or any object with probe_lift), the parsed CONFIG_PATH
	## [param config] and [param import_limits] (TrackImportLimits, or any object; null: none). An import_limits
	## without SLOPE_FIELD, or with a value that is not finite and > 0, gives no slope limit.
	static func from_data(vehicles: Array, config: Dictionary, import_limits: Object = null) -> Limits:
		var out: Limits = Limits.new()
		for v: Variant in vehicles:
			if not (v is Object) or v == null:
				continue
			var step: Variant = (v as Object).get(STEP_FIELD)
			if (step is float or step is int) and float(step) >= 0.0 and (out.max_step_up < 0.0 or float(step) < out.max_step_up):
				out.max_step_up = float(step)
		var slope: Variant = import_limits.get(SLOPE_FIELD) if import_limits != null else null
		if (slope is float or slope is int) and is_finite(float(slope)) and float(slope) > 0.0:
			out.slope_limit_deg = float(slope)
		out.min_key_groups = int(config.get("min_key_groups", -1))
		out.max_main_gate_gap_m = float(config.get("max_main_gate_gap_m", -1.0))
		out.max_main_gate_turn_deg = float(config.get("max_main_gate_turn_deg", -1.0))
		var road: String = str(config.get(ROAD_VERDICT_KEY, "WARN"))
		if road == "FAIL":
			out.road_verdict = CourseCheckLine.Verdict.FAIL
		elif road != "WARN":
			out.road_verdict_problem = "%s is '%s' in %s; it must be WARN or FAIL" % [ROAD_VERDICT_KEY, road, CONFIG_PATH]
		return out


## One run's printed lines and verdict counts.
class Report:
	extends RefCounted
	## Every printed line, in order, the RESULT line last (after finish()).
	var lines: PackedStringArray = PackedStringArray()
	## Lines per verdict name (PASS, WARN, NOT_ASSESSED, FAIL).
	var counts: Dictionary = {"PASS": 0, "WARN": 0, "NOT_ASSESSED": 0, "FAIL": 0}
	## The verdict name of each check id seen.
	var verdicts: Dictionary = {}
	## True when the command line was refused (exit_code() is EXIT_USAGE).
	var usage: bool = false

	## Adds [param line], its check id prefixed with [param prefix].
	func add(line: CourseCheckLine, prefix: String = "") -> void:
		var v: String = CourseCheckLine.Verdict.keys()[line.verdict]
		var id: String = prefix + String(line.check_id)
		counts[v] = int(counts[v]) + 1
		verdicts[id] = v
		lines.append("%s %s %s" % [v, id, line.message])

	## Adds a line of verdict [param v] for check [param id].
	func add_line(id: StringName, v: CourseCheckLine.Verdict, msg: String) -> void:
		add(CourseCheckLine.make(id, v, msg))

	## Appends the RESULT line.
	func finish(what: String) -> void:
		lines.append("RESULT %s: %s, %d PASS, %d WARN, %d NOT_ASSESSED, %d FAIL" % ["FAIL" if int(counts["FAIL"]) > 0 else "PASS",
				what, counts["PASS"], counts["WARN"], counts["NOT_ASSESSED"], counts["FAIL"]])

	## EXIT_USAGE for a refused command line, else EXIT_FAIL when any line is FAIL, else EXIT_PASS.
	func exit_code() -> int:
		if usage:
			return EXIT_USAGE
		return EXIT_FAIL if int(counts["FAIL"]) > 0 else EXIT_PASS


## The baked track, its query and its built course while check_doc runs. dispose() frees the query.
class Built:
	extends RefCounted
	var problem: String = ""
	var data: TrackCollisionData = null
	var query: CollisionQuery = null
	var authoring: CourseAuthoring = null
	var result: CourseBuildResult = null
	var course: CourseData = null
	var settings: CourseBuildSettings = null
	var ctx: CourseBuildContext = null
	var vehicles: Array[VehicleStats] = []

	## Frees the native query (safe to call twice).
	func dispose() -> void:
		if query != null:
			query.dispose()
			query = null


## The per-run state of check_ground's sampling pass (Arrays, not packed arrays: shared by reference).
class GroundScan:
	extends RefCounted
	var query: Object = null
	var limits: Limits = null
	var settings: CourseBuildSettings = null
	var cursor: Object = null
	var hit: Object = null
	## mesh.slope's walk: its own cursor and hit, so the lane scan's cursor and hit are untouched.
	var walk_cursor: Object = null
	var walk_hit: Object = null
	var slope_on: bool = false
	## Steep hits whose steep run is no taller than max_step_up (kerbs), and the tallest of those runs (m).
	var kerbs: int = 0
	var tallest_kerb: float = 0.0
	## Each mesh.slope FAIL as {"route": String, "sample": int, "lateral": float, "height": float, "points": Array of
	## Vector3 (the steep hits of the run, the lane hit first)}; read by slope_fail_runs.
	var slope_runs: Array = []
	var steps: Array[String] = []
	var road_steps: Array[String] = []
	var slopes: Array[String] = []
	var pairs: int = 0
	var road_pairs: int = 0
	var hits: int = 0
	var routes: int = 0
	var worst_rise: float = 0.0
	var worst_road: float = 0.0
	var worst_slope: float = 0.0


func _initialize() -> void:
	var args: Dictionary = parse_args(OS.get_cmdline_user_args())
	var track: String = String(args["track"])
	var input_path: String = String(args["in_dir"]).path_join("%s.json" % track)
	print(stamp_line(input_path))
	var report: Report = run_cli(args, input_path)
	report.finish("track_check_mesh %s%s" % [track, describe_breaks(args["breaks"])])
	print("\n".join(report.lines))
	quit(report.exit_code())


## The command line [param args] (OS.get_cmdline_user_args()) as {"in_dir", "track", "breaks", "problem"}. Strict:
## an unknown argument, a missing --track, a --remove-gate value that is not an integer or a malformed --ledge spec
## gives a non-empty "problem" (the tool then exits EXIT_USAGE without baking).
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"in_dir": Bake.DEFAULT_IN, "track": "", "breaks": {}, "problem": ""}
	var problems: PackedStringArray = PackedStringArray()
	for arg in args:
		var eq: int = arg.find("=")
		var key: String = arg if eq < 0 else arg.substr(0, eq)
		var value: String = "" if eq < 0 else arg.substr(eq + 1)
		var gate_key: bool = key == "--remove-gate" or key == "--remove-gate-stripped"
		if key == "--in" and eq > 0:
			out["in_dir"] = value
		elif key == "--track" and eq > 0:
			out["track"] = value
		elif gate_key and value.is_valid_int():
			out["breaks"]["remove_gate"] = int(value)
			out["breaks"]["stripped"] = key == "--remove-gate-stripped"
		elif gate_key:
			problems.append("%s=%s is not an integer gate index" % [key, value])
		elif key == "--ledge" and ledge_spec_problem(value).is_empty():
			out["breaks"]["ledge"] = value
		elif key == "--ledge":
			problems.append(ledge_spec_problem(value))
		else:
			problems.append("unknown argument '%s'" % arg)
	if String(out["track"]).is_empty():
		problems.append("--track=ID is required")
	out["problem"] = "; ".join(problems)
	return out


## Why [param spec] is not "ROUTE:ALONG:HEIGHT[:LENGTH]" with numeric ALONG, HEIGHT and LENGTH ("" when it is).
static func ledge_spec_problem(spec: String) -> String:
	var parts: PackedStringArray = spec.split(":")
	if parts.size() < 3 or parts.size() > 4 or parts[0].is_empty():
		return "--ledge=%s is not ROUTE:ALONG:HEIGHT[:LENGTH]" % spec
	for k in range(1, parts.size()):
		if not parts[k].is_valid_float():
			return "--ledge=%s: '%s' is not a number" % [spec, parts[k]]
	return ""


## The report of a tool run on parsed [param args] (parse_args) reading [param input_path].
static func run_cli(args: Dictionary, input_path: String) -> Report:
	var report: Report = Report.new()
	if not String(args["problem"]).is_empty():
		report.usage = true
		report.add_line(&"input", _FAIL, "%s (%s)" % [args["problem"], USAGE])
		return report
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var doc: Dictionary = Bake.load_doc(input_path)
	if surfaces == null or walls == null:
		report.add_line(&"input", _FAIL, "the core SurfaceSet or WallAttrSet does not load")
	elif doc.is_empty():
		report.add_line(&"input", _FAIL, "no JSON at %s (run tools/legacy_track_export.gd first)" % input_path)
	else:
		report = check_doc(doc, String(args["track"]), surfaces, walls, args["breaks"])
	return report


## sha256 of the text of [param path] with every CR removed (the same on a CRLF and an LF checkout; core.autocrlf),
## or "missing" when there is no such file.
static func text_sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	return FileAccess.get_file_as_string(path).replace("\r", "").sha256_text()


## The STAMP_KEYS fields of a run reading [param input_path]: text_sha256 of each source; "builder" is the sha256 of
## the sorted "<file> <text_sha256>" lines of every .gd in BUILDER_DIR.
static func stamp_fields(input_path: String) -> Dictionary:
	var names: PackedStringArray = DirAccess.get_files_at(BUILDER_DIR)
	names.sort()
	var builder: PackedStringArray = PackedStringArray()
	for n in names:
		if n.get_extension() == "gd":
			builder.append("%s %s" % [n, text_sha256(BUILDER_DIR.path_join(n))])
	return {"tool": text_sha256(STAMP_TOOL_PATH), "config": text_sha256(CONFIG_PATH), "bake": text_sha256(STAMP_BAKE_PATH),
			"builder": "\n".join(builder).sha256_text(), "input": text_sha256(ProjectSettings.globalize_path(input_path))}


## "# stamp tool=<sha> config=<sha> bake=<sha> builder=<sha> input=<sha>" for a run reading [param input_path].
static func stamp_line(input_path: String) -> String:
	var fields: Dictionary = stamp_fields(input_path)
	var parts: PackedStringArray = PackedStringArray()
	for key in STAMP_KEYS:
		parts.append("%s=%s" % [key, fields[key]])
	return "# stamp " + " ".join(parts)


## " (copy: ...)" naming the broken-copy options, or "" for the track itself.
static func describe_breaks(breaks: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if breaks.has("remove_gate"):
		parts.append("gate %d removed%s" % [int(breaks["remove_gate"]), ", stripped from every next list" if breaks.get("stripped", false) else ""])
	if breaks.has("ledge"):
		parts.append("ledge %s" % breaks["ledge"])
	return "" if parts.is_empty() else " (copy: %s)" % ", ".join(parts)


## Checks the generator track [param doc] (extractor JSON) with id [param track_id] (the legacy waiver key, "" for a
## fixture). [param breaks] may hold "remove_gate" (a kk_index; with "stripped": true it is also stripped from every next list)
## and "ledge" ("ROUTE:ALONG:HEIGHT[:LENGTH]") to check a broken copy. Bakes, builds, runs every check and disposes
## every query it made.
static func check_doc(doc: Dictionary, track_id: String, surfaces: SurfaceSet, walls: WallAttrSet, breaks: Dictionary) -> Report:
	var report: Report = Report.new()
	var b: Built = _build(doc, track_id, surfaces, walls)
	if b.problem.is_empty():
		b.problem = _break_copy(b, breaks, surfaces, walls, report)
	if not b.problem.is_empty():
		report.add_line(&"input", _FAIL, b.problem)
		b.dispose()
		return report
	for line in b.result.lines:
		report.add(line, BUILDER_PREFIX)
	var limits: Limits = Limits.from_data(b.vehicles, Bake.load_doc(CONFIG_PATH), load(TrackImportLimits.CORE_PATH))
	for line in run_checks(b.course, b.query, limits, b.settings):
		report.add(line)
	b.dispose()
	return report


## Bakes [param doc], makes its checked query and builds its course (Built.problem names the first failure).
static func _build(doc: Dictionary, track_id: String, surfaces: SurfaceSet, walls: WallAttrSet) -> Built:
	var b: Built = Built.new()
	var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
	if not baked.problem.is_empty():
		b.problem = "collision bake: %s" % baked.problem
		return b
	b.data = baked.data
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		b.problem = "checked_query: %s" % checked.problem
		return b
	b.query = checked.query
	var cb: Bake.CourseBuild = Bake.build_course(doc, baked, b.query, surfaces, null, track_id)
	b.vehicles = load_vehicles()
	b.settings = Bake.legacy_settings(track_id)
	if not cb.problem.is_empty() or b.settings == null or b.vehicles.is_empty():
		b.problem = "course authoring: %s" % (cb.problem if not cb.problem.is_empty() else "no CourseBuildSettings or vehicles")
		return b
	var movers: Array[MoverDef] = []
	movers.assign(baked.data.movers)
	b.ctx = CourseBuildContext.make(surfaces, b.vehicles, movers)
	b.authoring = cb.authoring
	b.result = cb.result
	b.course = cb.result.course
	return b


## Applies [param breaks] to [param b] (rebuilding its course); "" or the problem that stops the copy.
static func _break_copy(b: Built, breaks: Dictionary, surfaces: SurfaceSet, walls: WallAttrSet, report: Report) -> String:
	if breaks.has("remove_gate"):
		var why: String = _remove_gate(b, int(breaks["remove_gate"]), bool(breaks.get("stripped", false)))
		if not why.is_empty():
			return why
	if breaks.has("ledge"):
		var ledge: Dictionary = with_ledge(b.data, b.course, b.query, String(breaks["ledge"]))
		if not String(ledge["problem"]).is_empty():
			return "--ledge: %s" % ledge["problem"]
		var checked2: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(ledge["data"], surfaces, walls, Bake.PROBE_MAX_DROP)
		if not checked2.problem.is_empty():
			return "checked_query of the ledge copy: %s" % checked2.problem
		b.dispose()
		b.query = checked2.query
		report.lines.append("NOTE %s" % ledge["note"])
		var rebuilt: CourseBuildResult = CourseBuilder.new().build(b.authoring, b.query, b.settings, b.ctx)
		# The builder lines are the rebuilt ones; the sampled checks run on the rebuilt course when the builder still
		# accepts it, else on the track's course, against the ledge collision.
		b.result = rebuilt
		if rebuilt.course != null:
			b.course = rebuilt.course
	return ""


## Removes gate [param kk] from [param b]'s authoring and rebuilds. With [param stripped], kk is also stripped from
## every gate's next list (the copy an author makes by deleting the gate); "" or "--remove-gate=kk names no gate".
static func _remove_gate(b: Built, kk: int, stripped: bool) -> String:
	var at: int = -1
	for i in b.authoring.gates.size():
		if b.authoring.gates[i].index == kk:
			at = i
	if at < 0:
		return "--remove-gate=%d names no gate" % kk
	b.authoring.gates.remove_at(at)
	if stripped:
		for g in b.authoring.gates:
			var kept: PackedInt32Array = PackedInt32Array()
			for t in g.next:
				if t != kk:
					kept.append(t)
			g.next = kept
	b.result = CourseBuilder.new().build(b.authoring, b.query, b.settings, b.ctx)
	b.course = b.result.course
	return ""


## The core vehicles (cart and bike), loaded as the course bake loads them; empty when one does not load.
static func load_vehicles() -> Array[VehicleStats]:
	var out: Array[VehicleStats] = []
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		var v: VehicleStats = KartDataLoader.load_vehicle(path, config)
		if v == null:
			return [] as Array[VehicleStats]
		out.append(v)
	return out


## Every drive-free check on [param course] (null: each line NOT_ASSESSED) sampled against [param query] (a
## CollisionQuery, or any object with its cast_ground; null: the ground lines NOT_ASSESSED), in a fixed order.
static func run_checks(course: CourseData, query: Object, limits: Limits, settings: CourseBuildSettings) -> Array[CourseCheckLine]:
	var out: Array[CourseCheckLine] = []
	if course == null:
		for id in [CHECK_LOAD, CHECK_ROUTE_TABLES, CHECK_SPAN_NEXT, CHECK_HINT_ARRAYS, CHECK_STEP_UP, CHECK_STEP_UP_ROAD, CHECK_SLOPE,
				CHECK_KEY_GROUPS, CHECK_MAIN_GATE_GAP, CHECK_MAIN_GATE_TURN]:
			out.append(CourseCheckLine.make(id, _NA, "no course: CourseBuilder refused the track (see the builder lines)"))
		return out
	out.append(check_load(course))
	out.append(check_route_tables(course))
	out.append(check_span_next(course))
	out.append(check_hint_arrays(course))
	out.append_array(check_ground(course, query, limits, settings))
	out.append(check_key_groups(course, limits))
	out.append_array(check_main_gates(course, limits))
	return out


## ADR-0004 section 13 "At load": format_version, then the native loader's own checks (array lengths, one main route,
## gate 0 in group 0, 12 grid poses, link indices in range).
static func check_load(course: CourseData) -> CourseCheckLine:
	if course.format_version != CourseData.FORMAT_VERSION:
		return CourseCheckLine.make(CHECK_LOAD, _FAIL, "format_version %d, the loader expects %d" % [course.format_version, CourseData.FORMAT_VERSION])
	var why: String = CourseRuntime.validate_packed(course.pack_native())
	if not why.is_empty():
		return CourseCheckLine.make(CHECK_LOAD, _FAIL, "the loader refuses the course: %s" % why)
	return CourseCheckLine.make(CHECK_LOAD, _PASS, "format_version %d; CourseRuntime.validate_packed accepts %d gates, %d routes, %d grid poses" % [
			course.format_version, course.gate_count(), course.route_count(), course.grid_pose.size()])


## Per route: at least 2 samples, spacing > 0, every per-sample table sized to the samples (lane_offset to
## lane_count x samples) and s_main non-decreasing (ADR-0004 sections 2, 13).
static func check_route_tables(course: CourseData) -> CourseCheckLine:
	var bad: PackedStringArray = PackedStringArray()
	for r in course.routes:
		var n: int = r.sample_count()
		var why: String = ""
		if n < 2 or not (r.spacing > 0.0):
			why = "%d samples, spacing %s" % [n, r.spacing]
		else:
			var sizes: Dictionary = {"tangent": r.tangent.size(), "up": r.up.size(), "half_left": r.half_left.size(),
					"half_right": r.half_right.size(), "clear_left": r.clear_left.size(), "clear_right": r.clear_right.size(),
					"edge_flags": r.edge_flags.size(), "s_main": r.s_main.size(), "span_next": r.span_next.size()}
			for key: String in sizes:
				if int(sizes[key]) != n and why.is_empty():
					why = "%s has %d entries for %d samples" % [key, sizes[key], n]
			if why.is_empty() and r.lane_offset.size() != r.lane_count * n:
				why = "lane_offset has %d entries for %d lanes x %d samples" % [r.lane_offset.size(), r.lane_count, n]
			if why.is_empty():
				for i in range(1, n):
					if r.s_main[i] < r.s_main[i - 1] - CourseBuilder.S_EPSILON:
						why = "s_main decreases at sample %d (%.3f after %.3f)" % [i, r.s_main[i], r.s_main[i - 1]]
						break
		if not why.is_empty():
			bad.append("route %s: %s" % [r.id, why])
	if not bad.is_empty():
		return CourseCheckLine.make(CHECK_ROUTE_TABLES, _FAIL, _listed(bad))
	return CourseCheckLine.make(CHECK_ROUTE_TABLES, _PASS, "%d routes: tables sized to their samples, s_main non-decreasing" % course.route_count())


## Per route: spans sorted by span_from, and span_next[i] = the first span whose span_to >= sample i's along
## (span_count when none; sample i at i x spacing, the last at length; ADR-0004 section 2).
static func check_span_next(course: CourseData) -> CourseCheckLine:
	var bad: PackedStringArray = PackedStringArray()
	for r in course.routes:
		var n: int = r.sample_count()
		var count: int = r.span_count()
		var why: String = ""
		for k in range(1, count):
			if r.span_from[k] < r.span_from[k - 1]:
				why = "span %d starts at %.3f, before span %d (%.3f)" % [k, r.span_from[k], k - 1, r.span_from[k - 1]]
				break
		if why.is_empty() and r.span_next.size() == n:
			for i in n:
				var along: float = r.length if i == n - 1 else float(i) * r.spacing
				var k: int = 0
				while k < count and r.span_to[k] < along - CourseBuilder.S_EPSILON:
					k += 1
				if r.span_next[i] != k:
					why = "span_next[%d] is %d, the first span ending at or after along %.3f is %d" % [i, r.span_next[i], along, k]
					break
		if not why.is_empty():
			bad.append("route %s: %s" % [r.id, why])
	if not bad.is_empty():
		return CourseCheckLine.make(CHECK_SPAN_NEXT, _FAIL, _listed(bad))
	return CourseCheckLine.make(CHECK_SPAN_NEXT, _PASS, "every route's span_next matches its spans")


## Per route: hint_flags and speed_cap are each empty or sized to the samples (ADR-0004 section 13).
static func check_hint_arrays(course: CourseData) -> CourseCheckLine:
	var bad: PackedStringArray = PackedStringArray()
	for r in course.routes:
		var n: int = r.sample_count()
		if r.hint_flags.size() not in [0, n] or r.speed_cap.size() not in [0, n]:
			bad.append("route %s: hint_flags %d, speed_cap %d for %d samples" % [r.id, r.hint_flags.size(), r.speed_cap.size(), n])
	if not bad.is_empty():
		return CourseCheckLine.make(CHECK_HINT_ARRAYS, _FAIL, _listed(bad))
	return CourseCheckLine.make(CHECK_HINT_ARRAYS, _PASS, "every route's hint arrays are empty or sized to its samples")


## ADR-0003 section 5, both halves, in one sampling pass: [CHECK_STEP_UP (the route line), CHECK_STEP_UP_ROAD (the
## other lanes), CHECK_SLOPE (every lane)]. Lanes every spacing metres from the route line, kept where the sample is
## on the road (within half_left / half_right). A lane point is the first hit of a cast along -up from
## settings.ground_cast_up_m above, ground_cast_up_m + ground_cast_down_m long, at CourseBuilder.BAKE_T; a mover hit
## or a miss gives no point. The rise of a pair is the hit-to-hit offset along the pair's mean up; the slope of a hit
## is the angle between its normal and the sample's up.
static func check_ground(course: CourseData, query: Object, limits: Limits, settings: CourseBuildSettings) -> Array[CourseCheckLine]:
	var step_na: String = ""
	if query == null or settings == null:
		step_na = "no CollisionQuery or CourseBuildSettings"
	elif not (limits.max_step_up >= 0.0):
		step_na = "no vehicle %s, so ADR-0003 max_step_up is unknown" % STEP_FIELD
	if not step_na.is_empty():
		return [CourseCheckLine.make(CHECK_STEP_UP, _NA, step_na), CourseCheckLine.make(CHECK_STEP_UP_ROAD, _NA, step_na),
				CourseCheckLine.make(CHECK_SLOPE, _NA, step_na)] as Array[CourseCheckLine]
	var scan: GroundScan = _scan(course, query, limits, settings)
	return [_step_line(scan), _road_line(scan), _slope_line(scan)] as Array[CourseCheckLine]


## The mesh.slope FAILs of check_ground's pass over [param course] (GroundScan.slope_runs), for the Castle blend
## source (tools/legacy_blend_source.gd, story 069 D10), which moves the ground faces they hit to the wall layer.
## Empty when check_ground would not assess mesh.slope (no query or settings, no max_step_up, no slope limit).
static func slope_fail_runs(course: CourseData, query: Object, limits: Limits, settings: CourseBuildSettings) -> Array:
	if query == null or settings == null or not (limits.max_step_up >= 0.0) or not is_finite(limits.slope_limit_deg):
		return []
	return _scan(course, query, limits, settings).slope_runs


## One sampling pass of check_ground over every drivable route of [param course].
static func _scan(course: CourseData, query: Object, limits: Limits, settings: CourseBuildSettings) -> GroundScan:
	var scan: GroundScan = GroundScan.new()
	scan.query = query
	scan.limits = limits
	scan.settings = settings
	scan.cursor = QueryCursor.new()
	scan.hit = GroundHit.new()
	scan.walk_cursor = QueryCursor.new()
	scan.walk_hit = GroundHit.new()
	scan.slope_on = is_finite(limits.slope_limit_deg)
	for r in course.routes:
		if r.kind != CourseRoute.KIND_ITEM and r.sample_count() >= 2 and r.spacing > 0.0:
			_scan_route(scan, r)
	return scan


## Samples every lane of route [param r] into [param scan].
static func _scan_route(scan: GroundScan, r: CourseRoute) -> void:
	scan.routes += 1
	var n: int = r.sample_count()
	var widest: float = 0.0
	for i in n:
		widest = maxf(widest, maxf(r.half_left[i], r.half_right[i]))
	var k_max: int = int(ceil(widest / r.spacing))
	var prev: PackedVector3Array = PackedVector3Array()
	var prev_ok: PackedByteArray = PackedByteArray()
	prev.resize(2 * k_max + 1)
	prev_ok.resize(2 * k_max + 1)
	for i in n:
		var up_i: Vector3 = r.up[i].normalized()
		var right: Vector3 = r.tangent[i].cross(up_i).normalized()
		for li in prev.size():
			var lat: float = float(li - k_max) * r.spacing
			var ok: bool = _lane_hit(scan, r, i, lat, up_i, right)
			var point: Vector3 = scan.hit.point if ok else Vector3.ZERO
			if i > 0 and ok and prev_ok[li] == 1:
				var u: Vector3 = (r.up[i - 1].normalized() + up_i).normalized()
				_record_rise(scan, r, i, lat, li == k_max, (point - prev[li]).dot(u), point)
			prev[li] = point
			prev_ok[li] = 1 if ok else 0


## Casts lane [param lat] (m right of the line) of sample [param i] of [param r] into scan.hit; true when it is a
## static ground point on the road. Records its slope against [param up_i] when a slope limit is set: a hit over the
## limit FAILs when steep_run_height of it is over max_step_up, else counts as a kerb.
static func _lane_hit(scan: GroundScan, r: CourseRoute, i: int, lat: float, up_i: Vector3, right: Vector3) -> bool:
	if lat < -r.half_left[i] - CourseBuilder.S_EPSILON or lat > r.half_right[i] + CourseBuilder.S_EPSILON:
		return false
	var from: Vector3 = r.pos[i] + right * lat + up_i * scan.settings.ground_cast_up_m
	var reach: float = scan.settings.ground_cast_up_m + scan.settings.ground_cast_down_m
	if not scan.query.cast_ground(scan.cursor, from, -up_i, reach, CourseBuilder.BAKE_T, scan.hit) or scan.hit.collider_id != STATIC_COLLIDER_ID:
		return false
	scan.hits += 1
	if scan.slope_on:
		var angle: float = rad_to_deg(acos(clampf(scan.hit.normal.normalized().dot(up_i), -1.0, 1.0)))
		scan.worst_slope = maxf(scan.worst_slope, angle)
		if angle > scan.limits.slope_limit_deg:
			var p0: Vector3 = scan.hit.point
			var points: Array = [p0]
			var height: float = steep_run_height(scan, p0, scan.hit.normal.normalized(), up_i, points)
			if height > scan.limits.max_step_up:
				scan.slope_runs.append({"route": String(r.id), "sample": i, "lateral": lat, "height": height, "points": points})
				scan.slopes.append("route %s sample %d lateral %+.1f m: ground %.1f deg steep, the steep run %.3f m tall" % [r.id, i, lat, angle, height])
			else:
				scan.kerbs += 1
				scan.tallest_kerb = maxf(scan.tallest_kerb, height)
	return true


## mesh.slope's height test (ADR-0003 section 5, the height test of ADR-0005 I16 v3.4; story 069 D10): the height
## along [param up_i] of the steep ground run through the steep hit [param p0] (normal [param n0]). Casts walk from p0
## down the slope and up it (the direction of n0's part across up_i), SLOPE_WALK_STEP_M apart, each along -up_i from
## ground_cast_up_m + max_step_up above the last hit, ground_cast_up_m + max_step_up + ground_cast_down_m long. A side
## ends at its first hit that is not steeper than the limit (the run's foot or top, counted), at a miss or a mover hit
## (not counted), or past walk_reach_m(limits) (a run steep that far is taller than max_step_up). Returns the spread
## of the counted hits' heights along up_i, p0 included; 0 when n0 gives no slope direction. Appends each steep hit of
## the walk to [param steep_points].
static func steep_run_height(scan: GroundScan, p0: Vector3, n0: Vector3, up_i: Vector3, steep_points: Array = []) -> float:
	var across: Vector3 = n0 - up_i * n0.dot(up_i)
	if across.length() <= SLOPE_ACROSS_EPSILON:
		return 0.0
	var downhill: Vector3 = across.normalized()
	var lift: float = scan.settings.ground_cast_up_m + scan.limits.max_step_up
	var reach: float = lift + scan.settings.ground_cast_down_m
	var walk_max: float = walk_reach_m(scan.limits)
	var cos_limit: float = cos(deg_to_rad(scan.limits.slope_limit_deg))
	var lo: float = 0.0
	var hi: float = 0.0
	for sgn: float in [1.0, -1.0]:
		var last: float = 0.0
		var d: float = SLOPE_WALK_STEP_M
		while d <= walk_max:
			var from: Vector3 = p0 + downhill * (sgn * d) + up_i * (last + lift)
			if not scan.query.cast_ground(scan.walk_cursor, from, -up_i, reach, CourseBuilder.BAKE_T, scan.walk_hit) \
					or scan.walk_hit.collider_id != STATIC_COLLIDER_ID:
				break
			last = (scan.walk_hit.point - p0).dot(up_i)
			lo = minf(lo, last)
			hi = maxf(hi, last)
			if scan.walk_hit.normal.normalized().dot(up_i) >= cos_limit:
				break
			steep_points.append(scan.walk_hit.point)
			d += SLOPE_WALK_STEP_M
	return hi - lo


## How far (m) steep_run_height walks each way: max_step_up / tan(slope limit) plus one step. Ground steeper than the
## limit all that way rises more than max_step_up along it, so a longer walk cannot change the verdict.
static func walk_reach_m(limits: Limits) -> float:
	return limits.max_step_up / tan(deg_to_rad(limits.slope_limit_deg)) + SLOPE_WALK_STEP_M


## Counts the rise [param rise] (m) into sample [param i] at lateral [param lat] of [param r]; [param line_lane]: on the
## route line.
static func _record_rise(scan: GroundScan, r: CourseRoute, i: int, lat: float, line_lane: bool, rise: float, point: Vector3) -> void:
	if line_lane:
		scan.pairs += 1
		scan.worst_rise = maxf(scan.worst_rise, rise)
	else:
		scan.road_pairs += 1
		scan.worst_road = maxf(scan.worst_road, rise)
	if rise > scan.limits.max_step_up:
		var msg: String = "route %s sample %d lateral %+.1f m at %s: the ground rises %.3f m within one sample" % [r.id, i, lat, point, rise]
		if line_lane:
			scan.steps.append(msg)
		else:
			scan.road_steps.append(msg)


## The CHECK_STEP_UP line of [param scan].
static func _step_line(scan: GroundScan) -> CourseCheckLine:
	if not scan.steps.is_empty():
		return CourseCheckLine.make(CHECK_STEP_UP, _FAIL, "%s (over max_step_up %.3f m, the smallest vehicle %s, ADR-0003 section 5); put the step on the wall layer" % [_listed(PackedStringArray(scan.steps)), scan.limits.max_step_up, STEP_FIELD])
	if scan.pairs == 0:
		return CourseCheckLine.make(CHECK_STEP_UP, _NA, "no sample pair with ground on both samples (%d routes)" % scan.routes)
	return CourseCheckLine.make(CHECK_STEP_UP, _PASS, "%d sample steps on the lines of %d drivable routes rise at most %.3f m (max_step_up %.3f m, the smallest vehicle %s)" % [scan.pairs, scan.routes, scan.worst_rise, scan.limits.max_step_up, STEP_FIELD])


## The CHECK_STEP_UP_ROAD line of [param scan]: over the limit, the CONFIG_PATH ROAD_VERDICT_KEY verdict.
static func _road_line(scan: GroundScan) -> CourseCheckLine:
	var l: Limits = scan.limits
	if not l.road_verdict_problem.is_empty():
		return CourseCheckLine.make(CHECK_STEP_UP_ROAD, _FAIL, l.road_verdict_problem)
	if not scan.road_steps.is_empty():
		var what: String = "on an authored track put them on the wall layer" if l.road_verdict == _WARN else "put them on the wall layer (%s is FAIL)" % ROAD_VERDICT_KEY
		return CourseCheckLine.make(CHECK_STEP_UP_ROAD, l.road_verdict, "%d of %d off-line road sample steps rise over max_step_up %.3f m: %s; %s" % [scan.road_steps.size(), scan.road_pairs, l.max_step_up, _listed(PackedStringArray(scan.road_steps)), what])
	return CourseCheckLine.make(CHECK_STEP_UP_ROAD, _PASS, "%d off-line road sample steps rise at most %.3f m (max_step_up %.3f m)" % [scan.road_pairs, scan.worst_road, l.max_step_up])


## The CHECK_SLOPE line of [param scan].
static func _slope_line(scan: GroundScan) -> CourseCheckLine:
	if not scan.slope_on:
		return CourseCheckLine.make(CHECK_SLOPE, _NA, "no slope limit in data/ADR: TrackImportLimits has no %s and ADR-0003 section 5 gives no drivable slope value (story 039 decision D5); the step-height half is checked by %s" % [SLOPE_FIELD, CHECK_STEP_UP])
	if not scan.slopes.is_empty():
		return CourseCheckLine.make(CHECK_SLOPE, _FAIL, "%s (over the slope limit %.1f deg, TrackImportLimits.%s, and taller than max_step_up %.3f m, ADR-0003 section 5); put it on the wall layer" % [_listed(PackedStringArray(scan.slopes)), scan.limits.slope_limit_deg, SLOPE_FIELD, scan.limits.max_step_up])
	return CourseCheckLine.make(CHECK_SLOPE, _PASS, "%d ground hits are at most %.1f deg steep against the route up (limit %.1f deg); %d steeper hits are on risers no taller than max_step_up %.3f m (kerbs, tallest %.3f m)" % [scan.hits, scan.worst_slope, scan.limits.slope_limit_deg, scan.kerbs, scan.limits.max_step_up, scan.tallest_kerb])


## Course Data AC4 (proposal 3.5.2): WARN when the course has fewer than limits.min_key_groups key groups besides
## group 0.
static func check_key_groups(course: CourseData, limits: Limits) -> CourseCheckLine:
	if limits.min_key_groups < 0:
		return CourseCheckLine.make(CHECK_KEY_GROUPS, _NA, "no min_key_groups in %s" % CONFIG_PATH)
	var n: int = course.key_groups.size()
	if n < limits.min_key_groups:
		return CourseCheckLine.make(CHECK_KEY_GROUPS, _WARN, "%d key groups besides group 0 %s; the proposal asks for at least %d (Course Data AC4, proposal 3.5.2)" % [n, course.key_groups, limits.min_key_groups])
	return CourseCheckLine.make(CHECK_KEY_GROUPS, _PASS, "%d key groups besides group 0 %s (at least %d)" % [n, course.key_groups, limits.min_key_groups])


## The main gates in lap order: from gate 0, at each gate the next link that moves forward in lap distance (gate_s
## from gate 0, wrapped by lap_length; gate 0 itself closes the lap) and whose gate stands nearest the main route
## (gate_main_dist; ties to the smaller lap distance, then the first link), until the chain returns to gate 0 or
## has no such link. Empty without a main route or gates.
static func main_gate_chain(course: CourseData) -> PackedInt32Array:
	var chain: PackedInt32Array = PackedInt32Array()
	var dist: PackedFloat64Array = gate_main_dist(course)
	if dist.is_empty():
		return chain
	chain.append(0)
	var g: int = 0
	for _step in course.gate_count():
		var pick: int = _next_main(course, g, dist)
		if pick <= 0 or chain.has(pick):
			break
		chain.append(pick)
		g = pick
	return chain


## Per gate, the distance (m) from its foot (the authored origin: the centre less half its height along its up) to
## the nearest main sample; empty without a main route or gates.
static func gate_main_dist(course: CourseData) -> PackedFloat64Array:
	var dist: PackedFloat64Array = PackedFloat64Array()
	var main: CourseRoute = course.main_route()
	if main == null or course.gate_count() == 0 or main.sample_count() == 0:
		return dist
	dist.resize(course.gate_count())
	for g in course.gate_count():
		var xf: Transform3D = course.gate_xform[g]
		var foot: Vector3 = xf.origin - xf.basis.y.normalized() * course.gate_half[g].y
		var best: float = INF
		for i in main.sample_count():
			best = minf(best, foot.distance_squared_to(main.pos[i]))
		dist[g] = sqrt(best)
	return dist


## Lap distance (m) of gate [param g] from gate 0, wrapped to [0, lap_length).
static func _lap_s(course: CourseData, g: int) -> float:
	if not (course.lap_length > 0.0):
		return course.gate_s[g]
	return fposmod(course.gate_s[g] - course.gate_s[0], course.lap_length)


## The next link of gate [param g] main_gate_chain takes (-1: none): forward in lap distance or gate 0, nearest main.
static func _next_main(course: CourseData, g: int, dist: PackedFloat64Array) -> int:
	var pick: int = -1
	for k in range(course.gate_next_start[g], course.gate_next_start[g + 1]):
		var t: int = course.gate_next[k]
		if t != 0 and not (_lap_s(course, t) > _lap_s(course, g)):
			continue
		if pick < 0 or dist[t] < dist[pick] or (dist[t] == dist[pick] and _lap_s(course, t) < _lap_s(course, pick)):
			pick = t
	return pick


## Gates standing on the main line: their foot within one main sample spacing of a main sample (gate_main_dist).
static func main_line_gate_count(course: CourseData) -> int:
	var dist: PackedFloat64Array = gate_main_dist(course)
	var n: int = 0
	for g in dist.size():
		if dist[g] <= course.main_route().spacing:
			n += 1
	return n


## The 3D angle (degrees) between the forward directions (-basis.z) of gates [param a] and [param b].
static func gate_turn_deg(course: CourseData, a: int, b: int) -> float:
	var fa: Vector3 = -course.gate_xform[a].basis.z.normalized()
	var fb: Vector3 = -course.gate_xform[b].basis.z.normalized()
	return rad_to_deg(fa.angle_to(fb))


## Course Data AC5 (proposal 3.5.1): [CHECK_MAIN_GATE_GAP, CHECK_MAIN_GATE_TURN] over consecutive main gates
## (main_gate_chain, closing back to gate 0). The gap is the lap distance between them (gate_s, wrapped by
## lap_length); the turn is gate_turn_deg. WARN past the CONFIG_PATH thresholds, naming the gates; the gap line also
## WARNs when the chain does not close or is shorter than main_line_gate_count (gates it does not check).
static func check_main_gates(course: CourseData, limits: Limits) -> Array[CourseCheckLine]:
	var chain: PackedInt32Array = main_gate_chain(course)
	if chain.size() < 2 or not (course.lap_length > 0.0) or limits.max_main_gate_gap_m < 0.0 or limits.max_main_gate_turn_deg < 0.0:
		var why: String = "fewer than 2 main gates or no lap length" if chain.size() < 2 or not (course.lap_length > 0.0) else "no max_main_gate_gap_m / max_main_gate_turn_deg in %s" % CONFIG_PATH
		return [CourseCheckLine.make(CHECK_MAIN_GATE_GAP, _NA, why), CourseCheckLine.make(CHECK_MAIN_GATE_TURN, _NA, why)] as Array[CourseCheckLine]
	var gaps: PackedStringArray = PackedStringArray()
	var turns: PackedStringArray = PackedStringArray()
	var worst_gap: float = 0.0
	var worst_turn: float = 0.0
	var closed: bool = _links_to(course, chain[chain.size() - 1], 0)
	for k in chain.size() if closed else chain.size() - 1:
		var a: int = chain[k]
		var b: int = chain[(k + 1) % chain.size()]
		var gap: float = fposmod(course.gate_s[b] - course.gate_s[a], course.lap_length)
		var turn: float = gate_turn_deg(course, a, b)
		worst_gap = maxf(worst_gap, gap)
		worst_turn = maxf(worst_turn, turn)
		if gap > limits.max_main_gate_gap_m:
			gaps.append("gates %d -> %d %.1f m apart" % [a, b, gap])
		if turn > limits.max_main_gate_turn_deg:
			turns.append("gates %d -> %d turn %.1f deg" % [a, b, turn])
	gaps.append_array(_chain_gaps(course, chain, closed))
	var gap_pass: String = "%d main gates, consecutive gates at most %.1f m apart (limit %.1f m)" % [chain.size(), worst_gap, limits.max_main_gate_gap_m]
	var turn_pass: String = "%d main gates, consecutive gates turn at most %.1f deg (limit %.1f deg)" % [chain.size(), worst_turn, limits.max_main_gate_turn_deg]
	return [_proposal_line(CHECK_MAIN_GATE_GAP, gaps, gap_pass, "%.1f m" % limits.max_main_gate_gap_m),
			_proposal_line(CHECK_MAIN_GATE_TURN, turns, turn_pass, "%.1f deg" % limits.max_main_gate_turn_deg)] as Array[CourseCheckLine]


## True when gate [param g] has a next link to gate [param to].
static func _links_to(course: CourseData, g: int, to: int) -> bool:
	for k in range(course.gate_next_start[g], course.gate_next_start[g + 1]):
		if course.gate_next[k] == to:
			return true
	return false


## The chain's own gap WARN items: it stops before gate 0, or it is shorter than main_line_gate_count.
static func _chain_gaps(course: CourseData, chain: PackedInt32Array, closed: bool) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not closed:
		out.append("the main gate chain stops at gate %d (no forward link back to gate 0); the pairs after it are not checked" % chain[chain.size() - 1])
	var on_line: int = main_line_gate_count(course)
	if chain.size() < on_line:
		out.append("the main gate chain has %d gates but %d gates stand on the main line; %d are not checked" % [chain.size(), on_line, on_line - chain.size()])
	return out


## A proposal line for [param id]: PASS with [param pass_msg] when [param items] is empty, else WARN listing them
## against the limit text [param limit].
static func _proposal_line(id: StringName, items: PackedStringArray, pass_msg: String, limit: String) -> CourseCheckLine:
	if items.is_empty():
		return CourseCheckLine.make(id, _PASS, pass_msg)
	return CourseCheckLine.make(id, _WARN, "%s; the proposal asks for at most %s (Course Data AC5, proposal 3.5.1)" % [_listed(items), limit])


## A copy of [param data] with a flat ground slab on route ROUTE of [param course] (spec "ROUTE:ALONG:HEIGHT[:LENGTH]",
## ledge_spec_problem): from half a sample past ALONG for LENGTH m, LEDGE_MARGIN_M past the widest road edge, its top
## HEIGHT m above the ground under the first sample it covers (cast on [param query]), wound like the bake's up-facing
## ground. Returns {"data": TrackCollisionData or null, "problem": String, "note": String}.
static func with_ledge(data: TrackCollisionData, course: CourseData, query: CollisionQuery, spec: String) -> Dictionary:
	var out: Dictionary = {"data": null, "problem": ledge_spec_problem(spec), "note": ""}
	if not String(out["problem"]).is_empty():
		return out
	var parts: PackedStringArray = spec.split(":")
	var r: CourseRoute = _route_named(course, parts[0])
	if r == null or r.sample_count() < 2 or not (r.spacing > 0.0):
		out["problem"] = "no route %s (or no course)" % parts[0]
		return out
	var height: float = float(parts[2])
	var length: float = float(parts[3]) if parts.size() > 3 else LEDGE_LENGTH_M
	var i0: int = int(floor(float(parts[1]) / r.spacing))
	var a0: float = (float(i0) + 0.5) * r.spacing
	if i0 < 0 or a0 + length > float(r.sample_count() - 1) * r.spacing:
		out["problem"] = "along %.1f + %.1f m is off route %s" % [float(parts[1]), length, r.id]
		return out
	var hit: GroundHit = GroundHit.new()
	var probe: float = absf(height) + LEDGE_PROBE_M
	if not query.cast_ground(QueryCursor.new(), r.pos[i0 + 1] + Vector3.UP * probe, Vector3.DOWN, 2.0 * probe, CourseBuilder.BAKE_T, hit):
		out["problem"] = "no ground under route %s sample %d" % [r.id, i0 + 1]
		return out
	var top_y: float = hit.point.y + height
	var w: float = _ledge_half_width(r, i0, a0 + length)
	out["data"] = _with_slab(data, r, _ledge_alongs(r, a0, a0 + length), w, top_y, hit.surface_id)
	out["note"] = "ledge copy: route %s along %.2f - %.2f m, top y %.3f (%.3f m over the ground at sample %d), %d m wide, surface %d" % [
			r.id, a0, a0 + length, top_y, height, i0 + 1, int(2.0 * w), hit.surface_id]
	return out


## The route of [param course] with id [param id], or null (also for a null course).
static func _route_named(course: CourseData, id: String) -> CourseRoute:
	if course == null:
		return null
	for route in course.routes:
		if String(route.id) == id:
			return route
	return null


## The slab's alongs (m): [param a0], every sample along strictly between, [param a1].
static func _ledge_alongs(r: CourseRoute, a0: float, a1: float) -> PackedFloat64Array:
	var alongs: PackedFloat64Array = PackedFloat64Array([a0])
	for i in range(int(floor(a0 / r.spacing)), int(ceil(a1 / r.spacing)) + 1):
		if float(i) * r.spacing > a0 and float(i) * r.spacing < a1:
			alongs.append(float(i) * r.spacing)
	alongs.append(a1)
	return alongs


## The slab's half width (m): the widest road edge of samples [param i0] to just past [param a1], plus LEDGE_MARGIN_M.
static func _ledge_half_width(r: CourseRoute, i0: int, a1: float) -> float:
	var widest: float = 0.0
	for i in range(i0, mini(int(ceil(a1 / r.spacing)) + 1, r.sample_count())):
		widest = maxf(widest, maxf(r.half_left[i], r.half_right[i]))
	return widest + LEDGE_MARGIN_M


## A copy of [param data] plus the slab over [param alongs] of [param r], [param w] m each side, top at [param top_y],
## surface [param sid], wound like the bake's up-facing ground (_up_winding).
static func _with_slab(data: TrackCollisionData, r: CourseRoute, alongs: PackedFloat64Array, w: float, top_y: float, sid: int) -> TrackCollisionData:
	var up_sign: float = _up_winding(data)
	var faces: PackedVector3Array = data.ground_faces.duplicate()
	var face_ids: PackedInt32Array = data.surface_of_face.duplicate()
	var prev_l: Vector3 = Vector3.ZERO
	var prev_r: Vector3 = Vector3.ZERO
	for k in alongs.size():
		var f: float = alongs[k] / r.spacing
		var i: int = mini(int(floor(f)), r.sample_count() - 2)
		var t: float = f - float(i)
		var p: Vector3 = r.pos[i].lerp(r.pos[i + 1], t)
		var right: Vector3 = r.tangent[i].lerp(r.tangent[i + 1], t).cross(r.up[i].lerp(r.up[i + 1], t)).normalized()
		var lp: Vector3 = Vector3((p - right * w).x, top_y, (p - right * w).z)
		var rp: Vector3 = Vector3((p + right * w).x, top_y, (p + right * w).z)
		if k > 0:
			faces.append_array(_wound(prev_l, prev_r, rp, up_sign))
			faces.append_array(_wound(prev_l, rp, lp, up_sign))
			face_ids.append_array(PackedInt32Array([sid, sid]))
		prev_l = lp
		prev_r = rp
	var copy: TrackCollisionData = data.duplicate() as TrackCollisionData
	copy.ground_faces = faces
	copy.surface_of_face = face_ids
	return copy


## Triangle [param a], [param b], [param c], its winding flipped when its (b - a) x (c - a).y sign is not [param up_sign].
static func _wound(a: Vector3, b: Vector3, c: Vector3, up_sign: float) -> PackedVector3Array:
	if signf((b - a).cross(c - a).y) != up_sign:
		return PackedVector3Array([a, c, b])
	return PackedVector3Array([a, b, c])


## The sign of (b - a) x (c - a).y the bake's ground faces have when they face up (the majority over the first
## WINDING_SAMPLE faces that are not steep).
static func _up_winding(data: TrackCollisionData) -> float:
	var votes: int = 0
	for f in mini(WINDING_SAMPLE, int(data.ground_faces.size() / 3.0)):
		var a: Vector3 = data.ground_faces[3 * f]
		var n: Vector3 = (data.ground_faces[3 * f + 1] - a).cross(data.ground_faces[3 * f + 2] - a)
		if absf(n.normalized().y) > 0.5:
			votes += 1 if n.y > 0.0 else -1
	return 1.0 if votes >= 0 else -1.0


## The first MAX_LISTED of [param items], then "and N more".
static func _listed(items: PackedStringArray) -> String:
	var shown: PackedStringArray = items.slice(0, MAX_LISTED)
	var text: String = "; ".join(shown)
	if items.size() > MAX_LISTED:
		text += "; and %d more" % (items.size() - MAX_LISTED)
	return text
