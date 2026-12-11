extends SceneTree
## Generator-course equivalence oracle (core-rebuild story 034; ADR-0004 section 15 consumer 1 and Validation Criteria
## "Equivalence"; design/gdd/course-data.md section 8 AC1). DEBUG TOOL, not game code. Retired with the bake at A3.
##
## For each track: bakes the extractor JSON (tools/legacy_test_bake.gd), builds the query through
## CollisionBootCheck.checked_query, authors and builds the course (legacy_test_bake.gd build_course), saves it as
## <in>/<track>_course.res, then drives the native CourseProgress over every golden trace of the track
## (production/qa/evidence/core-rebuild-story-001/golden/*<track>*.csv, kart k on grid slot k): one
## CourseRuntime.progress per tick at (x, height, z), relocate_search on a golden teleport (a step over TELEPORT_M).
## Per tick it records the raw error |wrap(s - track_s)| and the normalised error (s scaled by the golden main length
## over the built lap_length: the frozen s is 2D arc length, the builder's is 3D), the lap against the golden lap, and
## the frozen road the kart is nearest to (by the bake's frozen nearest query), for the branch diagnosis.
##
## Run (inside the Godot lock; about 2 minutes per track, the collision bake):
##   godot --headless --path . -s res://tools/course_equivalence.gd -- --out=DIR [--tracks=a,b] [--in=DIR]
##        [--golden=DIR] [--measure-despite=first_corner,lane_key_separation]
## The run of record needs no --measure-despite: the legacy tracks' first_corner waiver (tolerance file legacy_waivers,
## coordinator decision 2026-12-05) is read by the bake.
## --measure-despite=first_corner,lane_key_separation rebuilds with the listed checks relaxed (first_corner_min_m,
## lane_key_margin_m set to 0.001 m, recorded as measured_with) so equivalence can be measured while they FAIL (the run
## still fails).
## Writes DIR/<track>_build.txt (the builder lines), DIR/<trace>.json (per kart: error statistics overall and per
## frozen road and cursor road, laps), DIR/<trace>_ticks.csv (every tick of the solo traces; for the bots traces the
## ticks whose normalised error is over the tolerance), DIR/summary.json and prints one line per trace. The gate is
## tools/parity/course_equivalence.json: solo traces' max normalised error <= its tolerance, every trace's laps
## exact. Exit 0 when every build and gate passes, else 1. Every exit path quits.
##
## Course Data AC10 (three laps of the main line), two more modes:
##   -- --make-main-line=OUT.csv --track=T : a golden-format trace of T's main centre line (the story-025 pilot's
##      input): MAIN_LINE_HOLD_TICKS at s = L - grid behind, then MAIN_LINE_SPEED along the line for MAIN_LINE_LAPS
##      laps; OUT.log is written empty (no takeoff, no event).
##   -- --three-laps=RUN.csv --track=T --out=DIR : CourseProgress (on <in>/T_course.res, saved by the oracle run) over
##      the pilot's run trace up to TAIL_TICKS after the frozen lap counter reaches THREE_LAPS_FINAL: the lap at each
##      line crossing, rejected_crossings and whether distance ever decreases. Writes DIR/three_laps_T.json.

const Bake = preload("res://tools/legacy_test_bake.gd")

const DEFAULT_GOLDEN: String = "res://production/qa/evidence/core-rebuild-story-001/golden"
## The tolerance file (data, not a literal).
const TOLERANCE_PATH: String = "res://tools/parity/course_equivalence.json"
## A golden step longer than this (m per tick) is a teleport (respawn): relocate_search instead of progress.
const TELEPORT_M: float = 10.0
## Main-line trace: hold ticks (the countdown), speed (m/s), laps of rows (the run stops at the pilot's own lap count).
const MAIN_LINE_HOLD_TICKS: int = 180
const MAIN_LINE_SPEED: float = 25.0
const MAIN_LINE_LAPS: float = 5.5
## Ticks per second (ADR-0001).
const TICKS_PER_S: float = 60.0
## AC10: the lap after three laps from the grid (crossings give 1, 2, 3, 4) and the ticks analysed after it.
const THREE_LAPS_FINAL: int = 4
const TAIL_TICKS: int = 120
## --measure-despite=first_corner: the first-corner distance (m) of the measuring rebuild (> 0, CourseBuildSettings.validate).
const MEASURE_FIRST_CORNER_M: float = 0.001
## --measure-despite=lane_key_separation: the lane key margin (m) of the measuring rebuild, the smallest valid value
## (> 0, CourseBuildSettings.validate; story 034 coordinator decision D6).
const MEASURE_LANE_KEY_MARGIN_M: float = 0.001
## Check ids --measure-despite may relax.
const RELAXABLE: PackedStringArray = ["first_corner", "lane_key_separation"]
## Percentiles reported.
## Freshness stamp (story 034 coordinator decision D8 Q1): every file in these directories (with these extensions) and
## these files are the inputs of a run; stamp() hashes them into summary.json and three_laps_<track>.json, and the
## equivalence suite fails "stale evidence" when one changed since the run.
const STAMP_DIRS: Dictionary = {"res://native/src/course": ["h", "cpp"], "res://src/core/course": ["gd"]}
const STAMP_FILES: PackedStringArray = ["res://tools/course_equivalence.gd", "res://tools/legacy_test_bake.gd", TOLERANCE_PATH,
		"res://assets/data/core/course_build_settings.tres"]
const P95: float = 0.95
const P99: float = 0.99


func _initialize() -> void:
	var code: int = 1
	code = _run()
	quit(code)


func _run() -> int:
	var in_dir: String = Bake.DEFAULT_IN
	var tracks: PackedStringArray = Bake.DEFAULT_TRACKS
	var golden_dir: String = DEFAULT_GOLDEN
	var out_dir: String = ""
	var main_line_out: String = ""
	var three_laps: String = ""
	var track: String = ""
	var allow: PackedStringArray = PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--in="):
			in_dir = arg.substr(5)
		elif arg.begins_with("--tracks="):
			tracks = arg.substr(9).split(",", false)
		elif arg.begins_with("--golden="):
			golden_dir = arg.substr(9)
		elif arg.begins_with("--out="):
			out_dir = arg.substr(6)
		elif arg.begins_with("--make-main-line="):
			main_line_out = arg.substr(17)
		elif arg.begins_with("--three-laps="):
			three_laps = arg.substr(13)
		elif arg.begins_with("--track="):
			track = arg.substr(8)
		elif arg.begins_with("--measure-despite="):
			allow = arg.substr(18).split(",", false)
	if not main_line_out.is_empty():
		return make_main_line(in_dir, track, main_line_out)
	if not three_laps.is_empty():
		return run_three_laps(in_dir, track, three_laps, out_dir)
	if out_dir.is_empty():
		print("FAIL course_equivalence: --out=DIR is required")
		return 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var tol_doc: Dictionary = Bake.load_doc(TOLERANCE_PATH)
	var tolerance: float = float(tol_doc.get("solo_norm_error_max_m", NAN))
	# The legacy first_corner waiver (D1) is applied inside Bake.build_course for the listed tracks (track id passed below).
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	if surfaces == null or walls == null or tuning == null:
		print("FAIL course_equivalence: core registries or CourseTuning do not load")
		return 1
	var failures: int = 0
	var summary: Dictionary = {"tolerance_m": tolerance, "stamp": stamp(), "tracks": {}}
	for id in tracks:
		var doc: Dictionary = Bake.load_doc(in_dir.path_join("%s.json" % id))
		if doc.is_empty():
			print("FAIL %s: no JSON" % id)
			failures += 1
			continue
		var baked: Bake.BakeResult = Bake.bake_doc(doc, surfaces, walls)
		if not baked.problem.is_empty():
			print("FAIL %s bake: %s" % [id, baked.problem])
			failures += 1
			continue
		print("MESH HASH %s: %s" % [id, Bake.mesh_hash(baked)])
		var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, Bake.PROBE_MAX_DROP)
		if not checked.problem.is_empty():
			print("FAIL %s query: %s" % [id, checked.problem])
			failures += 1
			continue
		var cb: Bake.CourseBuild = Bake.build_course(doc, baked, checked.query, surfaces, null, id)
		var track_sum: Dictionary = {"build_ok": false, "stats": cb.stats, "traces": {}}
		summary["tracks"][id] = track_sum
		if not cb.problem.is_empty():
			print("FAIL %s course: %s" % [id, cb.problem])
			failures += 1
			continue
		var lines: PackedStringArray = PackedStringArray(["stats %s" % JSON.stringify(cb.stats)])
		for line in cb.result.lines:
			lines.append(line.text())
		_write_text(out_dir.path_join("%s_build.txt" % id), "\n".join(lines) + "\n")
		var bad: int = 0
		var waived: PackedStringArray = PackedStringArray()
		for line in cb.result.lines:
			if line.verdict == CourseCheckLine.Verdict.FAIL or line.verdict == CourseCheckLine.Verdict.NOT_ASSESSED:
				print("COURSE %s %s" % [id, line.text()])
				bad += 1
				if allow.has(String(line.check_id)):
					waived.append(String(line.check_id))
		track_sum["build_ok"] = bad == 0 and cb.result.ok()
		if bad > 0:
			print("FAIL %s course: %d CourseBuilder line(s) FAIL or NOT_ASSESSED" % [id, bad])
			failures += 1
			if waived.size() < bad or not _relaxable(waived):
				checked.query.dispose()
				continue
			# --measure-despite: every bad line is listed there and relaxable, so the course is rebuilt with that
			# setting relaxed (the builder assembles only on ok()) to measure equivalence; build_ok stays false and the
			# run fails.
			# The relaxed copy starts from the track's own settings (its legacy first_corner waiver, if listed) and relaxes
			# only the waived checks' settings.
			var relaxed: CourseBuildSettings = Bake.legacy_settings(id).duplicate() as CourseBuildSettings
			var measured_with: Dictionary = {}
			if waived.has("first_corner"):
				relaxed.first_corner_min_m = MEASURE_FIRST_CORNER_M
				measured_with["first_corner_min_m"] = MEASURE_FIRST_CORNER_M
			if waived.has("lane_key_separation"):
				relaxed.lane_key_margin_m = MEASURE_LANE_KEY_MARGIN_M
				measured_with["lane_key_margin_m"] = MEASURE_LANE_KEY_MARGIN_M
			cb = Bake.build_course(doc, baked, checked.query, surfaces, relaxed, id)
			track_sum["measured_despite"] = waived
			track_sum["measured_with"] = measured_with
			if cb.result == null or not cb.result.ok():
				print("FAIL %s: the relaxed build is not ok either" % id)
				if cb.result != null:
					for line in cb.result.lines:
						if line.verdict == CourseCheckLine.Verdict.FAIL or line.verdict == CourseCheckLine.Verdict.NOT_ASSESSED:
							print("COURSE %s relaxed %s" % [id, line.text()])
				checked.query.dispose()
				continue
			print("WARN %s: measuring on a course built with %s (--measure-despite)" % [id, JSON.stringify(measured_with)])
		else:
			print("PASS %s course: %d CourseBuilder lines, none FAIL or NOT_ASSESSED; %s" % [id, cb.result.lines.size(), JSON.stringify(cb.stats)])
		checked.query.dispose()
		var course: CourseData = cb.result.course
		if course == null:
			print("FAIL %s: the builder assembled no course" % id)
			continue
		var save_err: Error = ResourceSaver.save(course, in_dir.path_join("%s_course.res" % id))
		if save_err != OK:
			print("WARN %s: course not saved (error %d)" % [id, save_err])
		var runtime: CourseRuntime = CourseRuntime.create(course.pack_native())
		if runtime == null or not runtime.reload_config(tuning.pack_native()).is_empty():
			print("FAIL %s: CourseRuntime refused the course or the tuning: %s" % [id, CourseRuntime.validate_packed(course.pack_native())])
			failures += 1
			continue
		track_sum["lap_length_built"] = runtime.lap_length()
		track_sum["lap_length_golden"] = float(doc["main_length"])
		# ADR-0004 v3.5 section 4 Lanes: the native lane table, [gate, link] pairs (tests/unit/course/fork_lane_fixtures.gd).
		track_sum["fork_lanes"] = plain_lanes(runtime.fork_lanes())
		var dir: DirAccess = DirAccess.open(golden_dir)
		var files: PackedStringArray = dir.get_files() if dir != null else PackedStringArray()
		for f in files:
			if not (f.ends_with(".csv") and f.contains(id)):
				continue
			var trace: String = f.get_basename()
			var res: Dictionary = run_trace(runtime, cb, baked, doc, golden_dir.path_join(f), trace.begins_with("solo"), tolerance,
					out_dir.path_join("%s_ticks.csv" % trace))
			_write_text(out_dir.path_join("%s.json" % trace), JSON.stringify(res, "  ", false) + "\n")
			var gate_ok: bool = bool(res["laps_exact"]) and (not trace.begins_with("solo") or float(res["max_norm_m"]) <= tolerance)
			if not gate_ok:
				failures += 1
			track_sum["traces"][trace] = {"max_raw_m": res["max_raw_m"], "max_norm_m": res["max_norm_m"],
					"p99_norm_m": res["p99_norm_m"], "laps_exact": res["laps_exact"], "gate": "PASS" if gate_ok else "FAIL"}
			print("%s %s: max raw %.3f m, max normalised %.3f m (p99 %.3f m, tolerance %.3f m, gated %s), laps exact %s" % [
					"PASS" if gate_ok else "FAIL", trace, float(res["max_raw_m"]), float(res["max_norm_m"]), float(res["p99_norm_m"]),
					tolerance, trace.begins_with("solo"), res["laps_exact"]])
		runtime.dispose()
	_write_text(out_dir.path_join("summary.json"), JSON.stringify(summary, "  ", false) + "\n")
	print("%s course_equivalence: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	return 0 if failures == 0 else 1


## CourseRuntime.fork_lanes() with every sector as a [gate, link] pair (JSON-friendly; the as_plain shape of
## tests/unit/course/fork_lane_fixtures.gd).
static func plain_lanes(table: Array) -> Array:
	var out: Array = []
	for f: Dictionary in table:
		var lanes: Array = []
		for lane: Array in f["lanes"]:
			var l: Array = []
			for v: Vector2i in lane:
				l.append([v.x, v.y])
			lanes.append(l)
		out.append({"fork": int(f["fork"]), "merge": int(f["merge"]), "lanes": lanes})
	return out


## True when every id of [param ids] is in RELAXABLE.
## The input stamp of a run: res:// path -> SHA-256 of the file's text with carriage returns removed (a CRLF and an LF
## checkout of the same source stamp alike), for every STAMP_DIRS file and every STAMP_FILES file ("missing" when absent).
## [codeblock]
## var now: Dictionary = Oracle.stamp()
## var stale: bool = now != recorded_stamp
## [/codeblock]
static func stamp() -> Dictionary:
	var paths: PackedStringArray = STAMP_FILES.duplicate()
	for dir_path: String in STAMP_DIRS.keys():
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			paths.append(dir_path)
			continue
		for f in dir.get_files():
			if (STAMP_DIRS[dir_path] as Array).has(f.get_extension()):
				paths.append(dir_path.path_join(f))
	paths.sort()
	var out: Dictionary = {}
	for p in paths:
		out[p] = FileAccess.get_file_as_string(p).replace("\r", "").sha256_text() if FileAccess.file_exists(p) else "missing"
	return out


static func _relaxable(ids: PackedStringArray) -> bool:
	for i in ids:
		if not RELAXABLE.has(i):
			return false
	return true


## Drives one CourseProgress per kart of the golden CSV at [param path] and returns the statistics (see the header).
static func run_trace(runtime: CourseRuntime, cb: Bake.CourseBuild, baked: Bake.BakeResult, doc: Dictionary, path: String,
		all_ticks: bool, tolerance: float, ticks_out: String) -> Dictionary:
	var rows: Dictionary = parse_golden(path)
	var lap_golden: float = float(doc["main_length"])
	var scale: float = lap_golden / runtime.lap_length()
	var sep: float = float(doc["level_separation"])
	var out_lines: PackedStringArray = PackedStringArray(["tick,kart,x,z,height,track_s,s,s_norm,err_raw,err_norm,golden_lap,lap,gate,link,cursor_road,frozen_road,off_course"])
	var karts: Dictionary = {}
	var all_raw: PackedFloat64Array = PackedFloat64Array()
	var all_norm: PackedFloat64Array = PackedFloat64Array()
	var laps_exact: bool = true
	var worst: Dictionary = {}
	for kart in rows.keys():
		var r: Dictionary = rows[kart]
		var p: CourseProgress = CourseProgress.new()
		if not runtime.init_grid_progress(p, int(kart)):
			return {"error": "init_grid_progress refused kart %d" % kart, "laps_exact": false, "max_raw_m": INF, "max_norm_m": INF, "p99_norm_m": INF}
		var raw: PackedFloat64Array = PackedFloat64Array()
		var norm: PackedFloat64Array = PackedFloat64Array()
		var by_frozen: Dictionary = {}
		var by_cursor: Dictionary = {}
		var g_laps: PackedInt32Array = PackedInt32Array()
		var o_laps: PackedInt32Array = PackedInt32Array()
		var g_lap_ticks: PackedInt32Array = PackedInt32Array()
		var o_lap_ticks: PackedInt32Array = PackedInt32Array()
		var off_ticks: int = 0
		var teleports: int = 0
		var lap_mismatch_ticks: int = 0
		var last: Vector3 = Vector3.INF
		var k_worst: Dictionary = {"err_norm": -1.0}
		var n: int = (r["tick"] as PackedInt32Array).size()
		for i in n:
			var pos: Vector3 = Vector3(r["x"][i], r["height"][i], r["z"][i])
			var tick: int = r["tick"][i]
			var moved: float = 0.0 if last == Vector3.INF else pos.distance_to(last)
			if moved > TELEPORT_M:
				runtime.relocate_search(p, pos)
				teleports += 1
			else:
				runtime.progress(p, pos, moved, true, tick, int(kart))
			last = pos
			var ts: float = r["track_s"][i]
			var e_raw: float = absf(wrap_m(p.get_s() - ts, lap_golden))
			var s_norm: float = p.get_s() * scale
			var e_norm: float = absf(wrap_m(s_norm - ts, lap_golden))
			raw.append(e_raw)
			norm.append(e_norm)
			var froad: String = frozen_road(baked, Vector2(pos.x, pos.z), pos.y, sep)
			var croad: String = cursor_road(cb, p)
			if p.is_off_course():
				off_ticks += 1
				croad = "off_course"
			_acc(by_frozen, froad, e_norm)
			_acc(by_cursor, "%s|%s" % [froad, croad], e_norm)
			var gl: int = r["lap"][i]
			if g_laps.is_empty() or g_laps[g_laps.size() - 1] != gl:
				g_laps.append(gl)
				g_lap_ticks.append(tick)
			if o_laps.is_empty() or o_laps[o_laps.size() - 1] != p.get_lap():
				o_laps.append(p.get_lap())
				o_lap_ticks.append(tick)
			if gl != p.get_lap():
				lap_mismatch_ticks += 1
			if e_norm > float(k_worst["err_norm"]):
				k_worst = {"err_norm": e_norm, "err_raw": e_raw, "tick": tick, "x": pos.x, "z": pos.z, "height": pos.y, "track_s": ts,
						"s": p.get_s(), "gate": p.get_gate(), "link": p.get_link(), "frozen_road": froad, "cursor_road": croad}
			if all_ticks or e_norm > tolerance:
				out_lines.append("%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.4f,%.4f,%d,%d,%d,%d,%s,%s,%d" % [tick, kart, pos.x, pos.z, pos.y, ts,
						p.get_s(), s_norm, e_raw, e_norm, gl, p.get_lap(), p.get_gate(), p.get_link(), croad, froad, 1 if p.is_off_course() else 0])
		var exact: bool = g_laps == o_laps
		laps_exact = laps_exact and exact
		all_raw.append_array(raw)
		all_norm.append_array(norm)
		var shifts: PackedInt32Array = PackedInt32Array()
		if exact:
			for j in g_lap_ticks.size():
				shifts.append(o_lap_ticks[j] - g_lap_ticks[j])
		karts[str(kart)] = {"ticks": n, "max_raw_m": _max(raw), "max_norm_m": _max(norm), "p99_norm_m": _pct(norm, P99),
				"p95_norm_m": _pct(norm, P95), "mean_norm_m": _mean(norm), "golden_laps": g_laps, "laps": o_laps,
				"golden_lap_ticks": g_lap_ticks, "lap_ticks": o_lap_ticks, "lap_tick_shift": shifts, "laps_exact": exact,
				"lap_mismatch_ticks": lap_mismatch_ticks, "off_course_ticks": off_ticks, "teleports": teleports,
				"rejected_crossings": p.get_rejected_crossings(), "by_frozen_road": _finish(by_frozen), "by_frozen_and_cursor_road": _finish(by_cursor),
				"worst": k_worst}
		if k_worst["err_norm"] > float(worst.get("err_norm", -1.0)):
			worst = k_worst.duplicate()
			worst["kart"] = kart
	_write_text(ticks_out, "\n".join(out_lines) + "\n")
	return {"trace": path.get_file(), "scale": scale, "lap_length_built": runtime.lap_length(), "lap_length_golden": lap_golden,
			"ticks": all_norm.size(), "max_raw_m": _max(all_raw), "max_norm_m": _max(all_norm), "p99_norm_m": _pct(all_norm, P99),
			"p95_norm_m": _pct(all_norm, P95), "p99_raw_m": _pct(all_raw, P99), "mean_norm_m": _mean(all_norm),
			"laps_exact": laps_exact, "worst": worst, "karts": karts}


## Writes the main-line trace of [param track] (see the header) to [param out_path] and an empty log beside it.
static func make_main_line(in_dir: String, track: String, out_path: String) -> int:
	var doc: Dictionary = Bake.load_doc(in_dir.path_join("%s.json" % track))
	var main: Bake.BakePath = null
	for pd in doc.get("paths", []):
		if int(pd["index"]) < 0:
			main = Bake._path_from(pd)
	if main == null:
		print("FAIL main line: no main path for %s" % track)
		return 1
	var lap: float = main.length
	var start: float = lap - Bake.COURSE_GRID_BEHIND_M
	var lines: PackedStringArray = PackedStringArray(["tick,kart,race_time,x,z,height,speed,yaw,track_s,drifting,drift_dir,drift_tier,boost,lap,lap_times"])
	var step: float = MAIN_LINE_SPEED / TICKS_PER_S
	var moving: int = int(ceil(MAIN_LINE_LAPS * lap / step))
	for t in MAIN_LINE_HOLD_TICKS + moving:
		var d: float = start + step * float(maxi(t - MAIN_LINE_HOLD_TICKS, 0))
		var at: Vector2 = main.seg_t_at(d)
		var seg: int = int(at.x)
		var c: Vector2 = main.center(seg, at.y)
		var dir: Vector2 = (main.points[main.nxt(seg)] - main.points[seg]).normalized()
		var race_time: float = float(maxi(t - MAIN_LINE_HOLD_TICKS, 0)) / TICKS_PER_S
		var speed: float = MAIN_LINE_SPEED if t >= MAIN_LINE_HOLD_TICKS else 0.0
		var laps_done: int = int(floor(d / lap))
		lines.append("%d,0,%.6f,%.6f,%.6f,%.6f,%.6f,%.9f,%.6f,0,0,0,0,%d," % [t, race_time, c.x, c.y, main.centre_height(seg, at.y), speed,
				atan2(-dir.x, -dir.y), fposmod(d, lap), laps_done])
	_write_text(out_path, "\n".join(lines) + "\n")
	_write_text(out_path.get_basename() + ".log", "")
	print("PASS main line: %s, %d rows from s %.3f, %.1f laps at %.1f m/s" % [out_path, lines.size() - 1, start, MAIN_LINE_LAPS, MAIN_LINE_SPEED])
	return 0


## Course Data AC10 over the pilot's run trace [param run_path] (see the header). Exit code 0 when the laps at the
## crossings are 1 ... THREE_LAPS_FINAL, rejected_crossings is 0 and distance never decreases.
static func run_three_laps(in_dir: String, track: String, run_path: String, out_dir: String) -> int:
	var course: CourseData = load(in_dir.path_join("%s_course.res" % track)) as CourseData
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	if course == null or tuning == null:
		print("FAIL three laps: no course at %s (run the oracle first) or no CourseTuning" % in_dir.path_join("%s_course.res" % track))
		return 1
	var runtime: CourseRuntime = CourseRuntime.create(course.pack_native())
	if runtime == null or not runtime.reload_config(tuning.pack_native()).is_empty():
		print("FAIL three laps: CourseRuntime refused the course or the tuning")
		return 1
	var rows: Dictionary = parse_golden(run_path)
	var r: Dictionary = rows.get(0, {})
	var p: CourseProgress = CourseProgress.new()
	runtime.init_grid_progress(p, 0)
	var crossings: Array = []
	var frozen_crossings: Array = []
	var decreases: int = 0
	var worst_drop: float = 0.0
	var last: Vector3 = Vector3.INF
	var prev_d: float = p.get_distance()
	var prev_lap: int = p.get_lap()
	var prev_frozen: int = 0
	var end_tick: int = -1
	var n: int = (r.get("tick", PackedInt32Array()) as PackedInt32Array).size()
	var used: int = 0
	for i in n:
		var pos: Vector3 = Vector3(r["x"][i], r["height"][i], r["z"][i])
		var tick: int = r["tick"][i]
		runtime.progress(p, pos, 0.0 if last == Vector3.INF else pos.distance_to(last), true, tick, 0)
		last = pos
		used += 1
		if p.get_distance() < prev_d:
			decreases += 1
			worst_drop = maxf(worst_drop, prev_d - p.get_distance())
		prev_d = p.get_distance()
		if p.get_lap() != prev_lap:
			crossings.append({"tick": tick, "lap": p.get_lap()})
			prev_lap = p.get_lap()
		var fl: int = r["lap"][i]
		if fl != prev_frozen:
			frozen_crossings.append({"tick": tick, "lap": fl})
			prev_frozen = fl
			if fl == THREE_LAPS_FINAL and end_tick < 0:
				end_tick = tick + TAIL_TICKS
		if end_tick >= 0 and tick >= end_tick:
			break
	var laps: Array = crossings.map(func(c: Dictionary) -> int: return int(c["lap"]))
	var ok: bool = laps == [1, 2, 3, 4] and p.get_rejected_crossings() == 0 and decreases == 0 and end_tick >= 0
	var res: Dictionary = {"track": track, "run": run_path.get_file(), "rows_used": used, "rows": n, "crossings": crossings,
			"frozen_crossings": frozen_crossings, "rejected_crossings": p.get_rejected_crossings(), "invalid_wraps": p.get_invalid_wraps(),
			"distance_decreases": decreases, "worst_distance_drop_m": worst_drop, "final_distance_m": p.get_distance(),
			"reached_frozen_lap_4": end_tick >= 0, "result": "PASS" if ok else "FAIL", "stamp": stamp()}
	runtime.dispose()
	if not out_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
		_write_text(out_dir.path_join("three_laps_%s.json" % track), JSON.stringify(res, "  ", false) + "\n")
	print("%s three laps %s: laps at crossings %s, rejected_crossings %d, distance decreases %d" % [res["result"], track, laps,
			p.get_rejected_crossings(), decreases])
	return 0 if ok else 1


## The golden CSV at [param path] as kart -> {tick, x, z, height, track_s, lap} arrays in file order.
static func parse_golden(path: String) -> Dictionary:
	var cols: Dictionary = {}
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.READ)
	if f == null:
		return {}
	var header: PackedStringArray = f.get_csv_line()
	var col: Dictionary = {}
	for i in header.size():
		col[header[i].strip_edges()] = i
	while not f.eof_reached():
		var c: PackedStringArray = f.get_csv_line()
		if c.size() < header.size():
			continue
		var kart: int = int(c[col["kart"]])
		if not cols.has(kart):
			cols[kart] = {"tick": [], "x": [], "z": [], "height": [], "track_s": [], "lap": []}
		var d: Dictionary = cols[kart]
		for key in ["tick", "lap"]:
			(d[key] as Array).append(int(c[col[key]]))
		for key in ["x", "z", "height", "track_s"]:
			(d[key] as Array).append(float(c[col[key]]))
	var out: Dictionary = {}
	for kart in cols.keys():
		var d: Dictionary = cols[kart]
		out[kart] = {"tick": PackedInt32Array(d["tick"]), "lap": PackedInt32Array(d["lap"]), "x": PackedFloat64Array(d["x"]),
				"z": PackedFloat64Array(d["z"]), "height": PackedFloat64Array(d["height"]), "track_s": PackedFloat64Array(d["track_s"])}
	return out


## [param d] wrapped into [-lap / 2, lap / 2).
static func wrap_m(d: float, lap: float) -> float:
	return fposmod(d + lap * 0.5, lap) - lap * 0.5


## The frozen road nearest to [param p] at height [param y] (paths whose centre line is within level_separation / 2
## of y), by the bake's whole-path nearest query; "none" when no road is at that level.
static func frozen_road(baked: Bake.BakeResult, p: Vector2, y: float, sep: float) -> String:
	var best: String = "none"
	var best_d: float = INF
	for bp in baked.paths:
		var h: PackedFloat32Array = bp.nearest(p, -1, -1, y - sep * 0.5, y + sep * 0.5)
		if h[0] >= 0.0 and h[2] < best_d:
			best_d = h[2]
			best = bp.id
	return best


## The road of [param p]'s cursor sector: the route of the sector's next gate when it is a branch gate, else of its
## first gate.
static func cursor_road(cb: Bake.CourseBuild, p: CourseProgress) -> String:
	var g: int = p.get_gate()
	if g < 0 or g >= cb.authoring.gates.size():
		return "?"
	var nx: PackedInt32Array = cb.authoring.gates[g].next
	var link: int = p.get_link()
	var b: int = nx[link] if link >= 0 and link < nx.size() else g
	return cb.gate_route[b] if cb.gate_route[b] != "main" else cb.gate_route[g]


static func _acc(d: Dictionary, key: String, e: float) -> void:
	if not d.has(key):
		d[key] = []
	(d[key] as Array).append(e)


static func _finish(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in d.keys():
		var a: PackedFloat64Array = PackedFloat64Array(d[k])
		out[k] = {"ticks": a.size(), "max_norm_m": _max(a), "p99_norm_m": _pct(a, P99), "mean_norm_m": _mean(a)}
	return out


static func _max(a: PackedFloat64Array) -> float:
	var m: float = 0.0
	for v in a:
		m = maxf(m, v)
	return m


static func _pct(a: PackedFloat64Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var s: PackedFloat64Array = a.duplicate()
	s.sort()
	return s[mini(int(q * float(s.size())), s.size() - 1)]


static func _mean(a: PackedFloat64Array) -> float:
	if a.is_empty():
		return 0.0
	var t: float = 0.0
	for v in a:
		t += v
	return t / float(a.size())


static func _write_text(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
