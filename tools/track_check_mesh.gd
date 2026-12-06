extends SceneTree
## Mesh track_check (core-rebuild story 035; ADR-0004 section 13 and Migration Plan step 1; ADR-0003 section 5
## step-up contract; design/gdd/course-data.md section 8 AC4, AC5). DEBUG TOOL, not game code.
##
## Checks a baked track by sampling, never by driving karts: it prints one line per check,
##   <PASS|WARN|NOT_ASSESSED|FAIL> <check id> <message>
## then "RESULT PASS|FAIL: ..." and exits 1 when any line is FAIL, else 0.
##   - builder.<id>: every CourseBuilder check line (ADR-0004 section 13, run on the track's CourseAuthoring and
##     CollisionQuery; the line set is CourseBuilder.CHECK_ORDER, reused, not re-implemented).
##   - mesh.load: the load checks (format_version, then the native loader's CourseRuntime.validate_packed).
##   - mesh.route_tables, mesh.span_next, mesh.hint_arrays: the baked per-route tables are consistent.
##   - mesh.step_up: ADR-0003 section 5. Along every drivable route (every kind but item), on the route line, the
##     static ground (first hit of a cast along the sample's -up from ground_cast_up_m above) must not rise more
##     than max_step_up between two consecutive samples (ADR-0005 I16's line, on the baked course). max_step_up is
##     the smallest VehicleStats.probe_lift of the vehicles (data, not a literal). Such a rise must be wall. FAIL.
##   - mesh.step_up_road: the same rise test on lanes every spacing metres across the rest of the road surface
##     (half_left / half_right). WARN only: the frozen 2.5D tracks have ground steps off the line (deck folds,
##     stacked decks) that the frozen kart's height spring hid; a WARN lists them for the author.
##   - mesh.slope: the slope half of the same rule. It reads the optional field SLOPE_FIELD of TrackImportLimits
##     (the field docs/architecture/proposals/adr-0003-slope-limit.md proposes, not approved); while the field does
##     not exist or holds no value, the line is NOT_ASSESSED and names the missing value (story 039 decision D5).
##   - mesh.key_groups, mesh.main_gate_gap, mesh.main_gate_turn: the GDD proposal lines (AC4, AC5), WARN only;
##     thresholds from CONFIG_PATH.
##
## The generator-baked tracks (ADR-0004 section 15): the track is the extractor JSON build/legacy_tracks/<id>.json,
## baked by tools/legacy_test_bake.gd (collision, about 100 s per track) and authored and built by its
## build_course (the story-034 path, with its legacy first_corner waiver).
## Run (inside the Godot lock):
##   godot --headless --path . -s res://tools/track_check_mesh.gd -- --track=castle_circuit [--in=DIR]
##        [--remove-gate=KK_INDEX] [--ledge=ROUTE:ALONG:HEIGHT[:LENGTH]]
## --remove-gate and --ledge check a broken copy (AC3 of the story): the authoring without that gate, or the
## collision with a flat ground slab HEIGHT m above the road from half a sample after ALONG, LENGTH m long
## (default LEDGE_LENGTH_M), across the road.
## From code:
## [codeblock]
## const Check = preload("res://tools/track_check_mesh.gd")
## var report: Check.Report = Check.check_doc(doc, "castle_circuit", surfaces, walls, {})
## print("\n".join(report.lines))  # report.exit_code(): 1 on any FAIL
## var lines: Array[CourseCheckLine] = Check.run_checks(course, query, Check.Limits.from_data(vehicles, cfg, import_limits), settings)
## [/codeblock]

const Bake = preload("res://tools/legacy_test_bake.gd")

## The proposal thresholds (data, not literals).
const CONFIG_PATH: String = "res://tools/track_check_mesh.json"
## Optional TrackImportLimits field holding the steepest drivable ground slope in degrees (the name proposed by
## docs/architecture/proposals/adr-0003-slope-limit.md). It does not exist yet (story 039 D5); once it holds a
## value, mesh.slope checks it with no code change.
const SLOPE_FIELD: StringName = &"ground_max_slope_deg"
## The vehicle field holding ADR-0003's max step-up (probe_lift).
const STEP_FIELD: StringName = &"probe_lift"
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

	## EXIT_FAIL when any line is FAIL, else EXIT_PASS.
	func exit_code() -> int:
		return EXIT_FAIL if int(counts["FAIL"]) > 0 else EXIT_PASS


func _initialize() -> void:
	var in_dir: String = Bake.DEFAULT_IN
	var track: String = ""
	var breaks: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--in="):
			in_dir = arg.substr(5)
		elif arg.begins_with("--track="):
			track = arg.substr(8)
		elif arg.begins_with("--remove-gate="):
			breaks["remove_gate"] = int(arg.substr(14))
		elif arg.begins_with("--ledge="):
			breaks["ledge"] = arg.substr(8)
	var report: Report = Report.new()
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var doc: Dictionary = Bake.load_doc(in_dir.path_join("%s.json" % track)) if not track.is_empty() else {}
	if track.is_empty():
		report.add_line(&"input", _FAIL, "--track=ID is required")
	elif surfaces == null or walls == null:
		report.add_line(&"input", _FAIL, "the core SurfaceSet or WallAttrSet does not load")
	elif doc.is_empty():
		report.add_line(&"input", _FAIL, "no JSON at %s (run tools/legacy_track_export.gd first)" % in_dir.path_join("%s.json" % track))
	else:
		report = check_doc(doc, track, surfaces, walls, breaks)
	report.finish("track_check_mesh %s%s" % [track, describe_breaks(breaks)])
	print("\n".join(report.lines))
	quit(report.exit_code())


## " (copy: ...)" naming the broken-copy options, or "" for the track itself.
static func describe_breaks(breaks: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if breaks.has("remove_gate"):
		parts.append("gate %d removed" % int(breaks["remove_gate"]))
	if breaks.has("ledge"):
		parts.append("ledge %s" % breaks["ledge"])
	return "" if parts.is_empty() else " (copy: %s)" % ", ".join(parts)


## Checks the generator track [param doc] (extractor JSON) with id [param track_id] (the legacy waiver key, "" for a
## fixture). [param breaks] may hold "remove_gate" (a kk_index) and "ledge" ("ROUTE:ALONG:HEIGHT[:LENGTH]") to check
## a broken copy. Bakes, builds, runs every check and disposes every query it made.
static func check_doc(doc: Dictionary, track_id: String, surfaces: SurfaceSet, walls: WallAttrSet, breaks: Dictionary) -> Report:
	var report: Report = Report.new()
	var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
	if not baked.problem.is_empty():
		report.add_line(&"input", _FAIL, "collision bake: %s" % baked.problem)
		return report
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		report.add_line(&"input", _FAIL, "checked_query: %s" % checked.problem)
		return report
	var query: CollisionQuery = checked.query
	var cb: Bake.CourseBuild = Bake.build_course(doc, baked, query, surfaces, null, track_id)
	var vehicles: Array[VehicleStats] = load_vehicles()
	var settings: CourseBuildSettings = Bake.legacy_settings(track_id)
	if not cb.problem.is_empty() or settings == null or vehicles.is_empty():
		report.add_line(&"input", _FAIL, "course authoring: %s" % (cb.problem if not cb.problem.is_empty() else "no CourseBuildSettings or vehicles"))
		query.dispose()
		return report
	var movers: Array[MoverDef] = []
	movers.assign(baked.data.movers)
	var ctx: CourseBuildContext = CourseBuildContext.make(surfaces, vehicles, movers)
	var result: CourseBuildResult = cb.result
	var course: CourseData = result.course
	if breaks.has("remove_gate"):
		var kk: int = int(breaks["remove_gate"])
		var at: int = -1
		for i in cb.authoring.gates.size():
			if cb.authoring.gates[i].index == kk:
				at = i
		if at < 0:
			report.add_line(&"input", _FAIL, "--remove-gate=%d names no gate" % kk)
			query.dispose()
			return report
		cb.authoring.gates.remove_at(at)
		result = CourseBuilder.new().build(cb.authoring, query, settings, ctx)
		course = result.course
	if breaks.has("ledge"):
		var ledge: Dictionary = with_ledge(baked.data, course, query, String(breaks["ledge"]))
		if not String(ledge["problem"]).is_empty():
			report.add_line(&"input", _FAIL, "--ledge: %s" % ledge["problem"])
			query.dispose()
			return report
		var checked2: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(ledge["data"], surfaces, walls, Bake.PROBE_MAX_DROP)
		if not checked2.problem.is_empty():
			report.add_line(&"input", _FAIL, "checked_query of the ledge copy: %s" % checked2.problem)
			query.dispose()
			return report
		query.dispose()
		query = checked2.query
		report.lines.append("NOTE %s" % ledge["note"])
		result = CourseBuilder.new().build(cb.authoring, query, settings, ctx)
		# The sampled checks run on the track's baked course against the ledge collision; the rebuilt course is used
		# when the builder still accepts it.
		if result.course != null:
			course = result.course
	for line in result.lines:
		report.add(line, BUILDER_PREFIX)
	var limits: Limits = Limits.from_data(vehicles, Bake.load_doc(CONFIG_PATH), load(TrackImportLimits.CORE_PATH))
	for line in run_checks(course, query, limits, settings):
		report.add(line)
	query.dispose()
	return report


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
## other lanes), CHECK_SLOPE (every lane)]. Lanes every spacing metres from the route line, kept where both samples
## of a pair are on the road (within half_left / half_right). A lane
## point is the first hit of a cast along -up from settings.ground_cast_up_m above, ground_cast_up_m +
## ground_cast_down_m long, at CourseBuilder.BAKE_T; a mover hit or a miss gives no point. The rise of a pair is
## the hit-to-hit offset along the pair's mean up.
static func check_ground(course: CourseData, query: Object, limits: Limits, settings: CourseBuildSettings) -> Array[CourseCheckLine]:
	var step_na: String = ""
	if query == null or settings == null:
		step_na = "no CollisionQuery or CourseBuildSettings"
	elif not (limits.max_step_up >= 0.0):
		step_na = "no vehicle %s, so ADR-0003 max_step_up is unknown" % STEP_FIELD
	var slope_on: bool = step_na.is_empty() and is_finite(limits.slope_limit_deg)
	var slope_na: String = ""
	if not slope_on:
		slope_na = step_na if not step_na.is_empty() else ("no slope limit in data/ADR: TrackImportLimits has no %s and ADR-0003 section 5 gives no drivable slope value (story 039 decision D5); the step-height half is checked by %s" % [SLOPE_FIELD, CHECK_STEP_UP])
	if not step_na.is_empty():
		return [CourseCheckLine.make(CHECK_STEP_UP, _NA, step_na), CourseCheckLine.make(CHECK_STEP_UP_ROAD, _NA, step_na),
				CourseCheckLine.make(CHECK_SLOPE, _NA, slope_na)] as Array[CourseCheckLine]
	var cursor: Object = QueryCursor.new()
	var hit: Object = GroundHit.new()
	var steps: PackedStringArray = PackedStringArray()
	var road_steps: PackedStringArray = PackedStringArray()
	var road_pairs: int = 0
	var worst_road: float = 0.0
	var slopes: PackedStringArray = PackedStringArray()
	var pairs: int = 0
	var hits: int = 0
	var routes: int = 0
	var worst_rise: float = 0.0
	var worst_slope: float = 0.0
	var reach: float = settings.ground_cast_up_m + settings.ground_cast_down_m
	for r in course.routes:
		if r.kind == CourseRoute.KIND_ITEM or r.sample_count() < 2 or not (r.spacing > 0.0):
			continue
		routes += 1
		var n: int = r.sample_count()
		var widest: float = 0.0
		for i in n:
			widest = maxf(widest, maxf(r.half_left[i], r.half_right[i]))
		var k_max: int = int(ceil(widest / r.spacing))
		var lanes: int = 2 * k_max + 1
		var prev: PackedVector3Array = PackedVector3Array()
		var prev_ok: PackedByteArray = PackedByteArray()
		prev.resize(lanes)
		prev_ok.resize(lanes)
		for i in n:
			var up_i: Vector3 = r.up[i].normalized()
			var right: Vector3 = r.tangent[i].cross(up_i).normalized()
			for li in lanes:
				var lat: float = float(li - k_max) * r.spacing
				var on_road: bool = lat >= -r.half_left[i] - CourseBuilder.S_EPSILON and lat <= r.half_right[i] + CourseBuilder.S_EPSILON
				var ok: bool = false
				var point: Vector3 = Vector3.ZERO
				if on_road:
					var from: Vector3 = r.pos[i] + right * lat + up_i * settings.ground_cast_up_m
					if query.cast_ground(cursor, from, -up_i, reach, CourseBuilder.BAKE_T, hit) and hit.collider_id == 0:
						ok = true
						point = hit.point
						hits += 1
						if slope_on:
							var angle: float = rad_to_deg(acos(clampf(hit.normal.normalized().dot(Vector3.UP), -1.0, 1.0)))
							worst_slope = maxf(worst_slope, angle)
							if angle > limits.slope_limit_deg:
								slopes.append("route %s sample %d lateral %+.1f m: ground %.1f deg steep" % [r.id, i, lat, angle])
				if i > 0 and ok and prev_ok[li] == 1:
					var u: Vector3 = (r.up[i - 1].normalized() + up_i).normalized()
					var rise: float = (point - prev[li]).dot(u)
					var line_lane: bool = li == k_max
					if line_lane:
						pairs += 1
						worst_rise = maxf(worst_rise, rise)
					else:
						road_pairs += 1
						worst_road = maxf(worst_road, rise)
					if rise > limits.max_step_up:
						(steps if line_lane else road_steps).append("route %s sample %d lateral %+.1f m at %s: the ground rises %.3f m within one sample" % [r.id, i, lat, point, rise])
				prev[li] = point
				prev_ok[li] = 1 if ok else 0
	var out: Array[CourseCheckLine] = []
	if not steps.is_empty():
		out.append(CourseCheckLine.make(CHECK_STEP_UP, _FAIL, "%s (over max_step_up %.3f m, the smallest vehicle %s, ADR-0003 section 5); put the step on the wall layer" % [_listed(steps), limits.max_step_up, STEP_FIELD]))
	elif pairs == 0:
		out.append(CourseCheckLine.make(CHECK_STEP_UP, _NA, "no sample pair with ground on both samples (%d routes)" % routes))
	else:
		out.append(CourseCheckLine.make(CHECK_STEP_UP, _PASS, "%d sample steps on the lines of %d drivable routes rise at most %.3f m (max_step_up %.3f m, the smallest vehicle %s)" % [pairs, routes, worst_rise, limits.max_step_up, STEP_FIELD]))
	if not road_steps.is_empty():
		out.append(CourseCheckLine.make(CHECK_STEP_UP_ROAD, _WARN, "%d of %d off-line road sample steps rise over max_step_up %.3f m: %s; on an authored track put them on the wall layer" % [road_steps.size(), road_pairs, limits.max_step_up, _listed(road_steps)]))
	else:
		out.append(CourseCheckLine.make(CHECK_STEP_UP_ROAD, _PASS, "%d off-line road sample steps rise at most %.3f m (max_step_up %.3f m)" % [road_pairs, worst_road, limits.max_step_up]))
	if not slope_on:
		out.append(CourseCheckLine.make(CHECK_SLOPE, _NA, slope_na))
	elif not slopes.is_empty():
		out.append(CourseCheckLine.make(CHECK_SLOPE, _FAIL, "%s (over the slope limit %.1f deg, TrackImportLimits.%s); put it on the wall layer" % [_listed(slopes), limits.slope_limit_deg, SLOPE_FIELD]))
	else:
		out.append(CourseCheckLine.make(CHECK_SLOPE, _PASS, "%d ground hits are at most %.1f deg steep (limit %.1f deg)" % [hits, worst_slope, limits.slope_limit_deg]))
	return out


## Course Data AC4 (proposal 3.5.2): WARN when the course has fewer than limits.min_key_groups key groups besides
## group 0.
static func check_key_groups(course: CourseData, limits: Limits) -> CourseCheckLine:
	if limits.min_key_groups < 0:
		return CourseCheckLine.make(CHECK_KEY_GROUPS, _NA, "no min_key_groups in %s" % CONFIG_PATH)
	var n: int = course.key_groups.size()
	if n < limits.min_key_groups:
		return CourseCheckLine.make(CHECK_KEY_GROUPS, _WARN, "%d key groups besides group 0 %s; the proposal asks for at least %d (Course Data AC4, proposal 3.5.2)" % [n, course.key_groups, limits.min_key_groups])
	return CourseCheckLine.make(CHECK_KEY_GROUPS, _PASS, "%d key groups besides group 0 %s (at least %d)" % [n, course.key_groups, limits.min_key_groups])


## The main gates in lap order: from gate 0, at each gate the next link whose gate stands nearest the main route
## (its authored origin, the centre less half its height along its up, to the nearest main sample; ties to the
## first link), until the chain returns to gate 0 (closed: the last gate links to gate 0) or meets a gate twice.
## Empty without a main route or gates.
static func main_gate_chain(course: CourseData) -> PackedInt32Array:
	var chain: PackedInt32Array = PackedInt32Array()
	var main: CourseRoute = course.main_route()
	var g_count: int = course.gate_count()
	if main == null or g_count == 0 or main.sample_count() == 0:
		return chain
	var dist: PackedFloat64Array = PackedFloat64Array()
	dist.resize(g_count)
	for g in g_count:
		var xf: Transform3D = course.gate_xform[g]
		var foot: Vector3 = xf.origin - xf.basis.y.normalized() * course.gate_half[g].y
		var best: float = INF
		for i in main.sample_count():
			var d: float = foot.distance_squared_to(main.pos[i])
			if d < best:
				best = d
		dist[g] = sqrt(best)
	chain.append(0)
	var g: int = 0
	for _step in g_count:
		var pick: int = -1
		for k in range(course.gate_next_start[g], course.gate_next_start[g + 1]):
			var t: int = course.gate_next[k]
			if pick < 0 or dist[t] < dist[pick]:
				pick = t
		if pick < 0 or pick == 0 or chain.has(pick):
			break
		chain.append(pick)
		g = pick
	return chain


## Course Data AC5 (proposal 3.5.1): [CHECK_MAIN_GATE_GAP, CHECK_MAIN_GATE_TURN] over consecutive main gates
## (main_gate_chain, closing back to gate 0). The gap is the lap distance between them (gate_s, wrapped by
## lap_length); the turn is the 3D angle between their forward directions (-basis.z). WARN past the CONFIG_PATH
## thresholds, naming the gates.
static func check_main_gates(course: CourseData, limits: Limits) -> Array[CourseCheckLine]:
	var out: Array[CourseCheckLine] = []
	var chain: PackedInt32Array = main_gate_chain(course)
	if chain.size() < 2 or not (course.lap_length > 0.0) or limits.max_main_gate_gap_m < 0.0 or limits.max_main_gate_turn_deg < 0.0:
		var why: String = "fewer than 2 main gates or no lap length" if chain.size() < 2 or not (course.lap_length > 0.0) else "no max_main_gate_gap_m / max_main_gate_turn_deg in %s" % CONFIG_PATH
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_GAP, _NA, why))
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_TURN, _NA, why))
		return out
	var gaps: PackedStringArray = PackedStringArray()
	var turns: PackedStringArray = PackedStringArray()
	var worst_gap: float = 0.0
	var worst_turn: float = 0.0
	var last: int = chain[chain.size() - 1]
	var closed: bool = false
	for k in range(course.gate_next_start[last], course.gate_next_start[last + 1]):
		closed = closed or course.gate_next[k] == 0
	for k in chain.size() if closed else chain.size() - 1:
		var a: int = chain[k]
		var b: int = chain[(k + 1) % chain.size()]
		var gap: float = fposmod(course.gate_s[b] - course.gate_s[a], course.lap_length)
		var fa: Vector3 = -course.gate_xform[a].basis.z.normalized()
		var fb: Vector3 = -course.gate_xform[b].basis.z.normalized()
		var turn: float = rad_to_deg(fa.angle_to(fb))
		worst_gap = maxf(worst_gap, gap)
		worst_turn = maxf(worst_turn, turn)
		if gap > limits.max_main_gate_gap_m:
			gaps.append("gates %d -> %d %.1f m apart" % [a, b, gap])
		if turn > limits.max_main_gate_turn_deg:
			turns.append("gates %d -> %d turn %.1f deg" % [a, b, turn])
	if not closed:
		gaps.append("the main gate chain stops at gate %d (no link back to gate 0); the pairs after it are not checked" % last)
	if gaps.is_empty():
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_GAP, _PASS, "%d main gates, consecutive gates at most %.1f m apart (limit %.1f m)" % [chain.size(), worst_gap, limits.max_main_gate_gap_m]))
	else:
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_GAP, _WARN, "%s; the proposal asks for at most %.1f m (Course Data AC5, proposal 3.5.1)" % [_listed(gaps), limits.max_main_gate_gap_m]))
	if turns.is_empty():
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_TURN, _PASS, "%d main gates, consecutive gates turn at most %.1f deg (limit %.1f deg)" % [chain.size(), worst_turn, limits.max_main_gate_turn_deg]))
	else:
		out.append(CourseCheckLine.make(CHECK_MAIN_GATE_TURN, _WARN, "%s; the proposal asks for at most %.1f deg (Course Data AC5, proposal 3.5.1)" % [_listed(turns), limits.max_main_gate_turn_deg]))
	return out


## A copy of [param data] with a flat ground slab on route ROUTE of [param course] (spec "ROUTE:ALONG:HEIGHT[:LENGTH]"):
## from half a sample past ALONG for LENGTH m, LEDGE_MARGIN_M past the widest road edge, its top HEIGHT m above the
## ground under the first sample it covers (cast on [param query]), wound like the bake's up-facing ground. Returns
## {"data": TrackCollisionData or null, "problem": String, "note": String}.
static func with_ledge(data: TrackCollisionData, course: CourseData, query: CollisionQuery, spec: String) -> Dictionary:
	var out: Dictionary = {"data": null, "problem": "", "note": ""}
	var parts: PackedStringArray = spec.split(":")
	if parts.size() < 3 or course == null:
		out["problem"] = "spec '%s' is not ROUTE:ALONG:HEIGHT[:LENGTH], or there is no course" % spec
		return out
	var r: CourseRoute = null
	for route in course.routes:
		if String(route.id) == parts[0]:
			r = route
	var along: float = float(parts[1])
	var height: float = float(parts[2])
	var length: float = float(parts[3]) if parts.size() > 3 else LEDGE_LENGTH_M
	if r == null or r.sample_count() < 2:
		out["problem"] = "no route %s" % parts[0]
		return out
	var sp: float = r.spacing
	var i0: int = int(floor(along / sp))
	var a0: float = (float(i0) + 0.5) * sp
	var a1: float = a0 + length
	if i0 < 0 or a1 > float(r.sample_count() - 1) * sp:
		out["problem"] = "along %.1f + %.1f m is off route %s" % [along, length, r.id]
		return out
	var cursor: QueryCursor = QueryCursor.new()
	var hit: GroundHit = GroundHit.new()
	var first: Vector3 = r.pos[i0 + 1]
	var probe: float = absf(height) + LEDGE_PROBE_M
	if not query.cast_ground(cursor, first + Vector3.UP * probe, Vector3.DOWN, 2.0 * probe, CourseBuilder.BAKE_T, hit):
		out["problem"] = "no ground under route %s sample %d" % [r.id, i0 + 1]
		return out
	var top_y: float = hit.point.y + height
	var sid: int = hit.surface_id
	var alongs: PackedFloat64Array = PackedFloat64Array([a0])
	var widest: float = 0.0
	for i in range(i0, int(ceil(a1 / sp)) + 1):
		widest = maxf(widest, maxf(r.half_left[i], r.half_right[i]))
		if float(i) * sp > a0 and float(i) * sp < a1:
			alongs.append(float(i) * sp)
	alongs.append(a1)
	var w: float = widest + LEDGE_MARGIN_M
	var up_sign: float = _up_winding(data)
	var faces: PackedVector3Array = data.ground_faces.duplicate()
	var face_ids: PackedInt32Array = data.surface_of_face.duplicate()
	var prev_l: Vector3 = Vector3.ZERO
	var prev_r: Vector3 = Vector3.ZERO
	for k in alongs.size():
		var f: float = alongs[k] / sp
		var i: int = mini(int(floor(f)), r.sample_count() - 2)
		var t: float = f - float(i)
		var p: Vector3 = r.pos[i].lerp(r.pos[i + 1], t)
		var right: Vector3 = r.tangent[i].lerp(r.tangent[i + 1], t).cross(r.up[i].lerp(r.up[i + 1], t)).normalized()
		var lp: Vector3 = p - right * w
		var rp: Vector3 = p + right * w
		lp.y = top_y
		rp.y = top_y
		if k > 0:
			for tri in [[prev_l, prev_r, rp], [prev_l, rp, lp]]:
				var a: Vector3 = tri[0]
				var b: Vector3 = tri[1]
				var c: Vector3 = tri[2]
				if signf((b - a).cross(c - a).y) != up_sign:
					var swap: Vector3 = b
					b = c
					c = swap
				faces.append_array(PackedVector3Array([a, b, c]))
				face_ids.append(sid)
		prev_l = lp
		prev_r = rp
	var copy: TrackCollisionData = data.duplicate() as TrackCollisionData
	copy.ground_faces = faces
	copy.surface_of_face = face_ids
	out["data"] = copy
	out["note"] = "ledge copy: route %s along %.2f - %.2f m, top y %.3f (%.3f m over the ground at sample %d), %d m wide, surface %d" % [
			r.id, a0, a1, top_y, height, i0 + 1, int(2.0 * w), sid]
	return out


## The sign of (b - a) x (c - a).y the bake's ground faces have when they face up (the majority over the first
## WINDING_SAMPLE faces that are not steep).
static func _up_winding(data: TrackCollisionData) -> float:
	var votes: int = 0
	for f in mini(WINDING_SAMPLE, data.ground_faces.size() / 3):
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
