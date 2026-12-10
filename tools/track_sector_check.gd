extends SceneTree
## Sector coverage and course-distance metricity of a baked track (core-rebuild story 050, decision D6; ADR-0004
## CourseProgress assumes sectors that cover the road and a near-metric s). DEBUG TOOL, not game code.
##
## Loads the track package with TrackLoader, builds its CourseRuntime and samples the main route: the centre line
## (the route's own samples) and both road edges (mitred offsets of the centre line at --half-width), each every
## --step metres along its own length, lifted --lift metres above the route (a kart body, inside the gate boxes).
## Per sample it takes the full-search sector (CourseRuntime.sector_of) and that sector's outside distance; along the
## centre line it also takes s (gate_s lerped by sector_fraction; the end gate counts as lap_length when it is in
## the lap group) and the ratio of course distance to world distance between consecutive samples.
##
## Output: one "TRACK_SECTOR gate" line per gate, one "TRACK_SECTOR sector" line per sector (s span, world length of
## centre samples in it, metric min/max, outside max on centre/left/right), one "TRACK_SECTOR grid" line per grid
## pose (its baked sector's outside), then "TRACK_SECTOR totals ..." and the last line
##   TRACK_SECTOR RESULT PASS|FAIL <track> metric [lo, hi] outside_max <m> lost_distance <m>
## PASS when every centre metric ratio lies in [--metric-lo, --metric-hi] and every sample's and grid pose's
## outside is <= --outside-max (bounds from decision D6: [0.9, 1.1]; outside 0, here 0.1 m of float slack).
## Exit: 0 PASS, 1 FAIL or the track does not load, 2 bad usage.
## Run (inside the Godot lock):
##   godot --headless --path . -s res://tools/track_sector_check.gd -- --track=test_track [--half-width=7.0]
##        [--step=0.5] [--lift=0.5] [--metric-lo=0.9] [--metric-hi=1.1] [--outside-max=0.1] [--restore-corners=1]
## --restore-corners=1 measures along the authored centre line of a polyline track (sharp corners) instead of the
## baked route, whose 1 m samples cut each sharp corner with a chord (see _restore_corners).

const EXIT_PASS: int = 0
const EXIT_FAIL: int = 1
const EXIT_USAGE: int = 2
## Two route points closer than this (m) are one point (float noise, not tuning).
const SAME_POINT_M: float = 1e-4
## --restore-corners: a turn under this (degrees) is a straight (float noise of the route samples, not tuning).
const COLLINEAR_DEG: float = 0.5
## --restore-corners: a segment shorter than this (m) between two turns is a chord across a corner (just over the
## route sample spacing, CourseBuildSettings.sample_spacing_m 1.0; a measurement setting, not tuning).
const CHAMFER_MAX_M: float = 1.5
const _Loaded = preload("res://src/pipeline/loaded_track.gd")

var _course: CourseData = null
var _rt: CourseRuntime = null


func _init() -> void:
	var args: Dictionary = {"track": "", "half-width": 7.0, "step": 0.5, "lift": 0.5, "metric-lo": 0.9, "metric-hi": 1.1,
			"outside-max": 0.1, "restore-corners": 0.0}
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		if not a.begins_with("--") or kv.size() != 2 or not args.has(kv[0]):
			print("TRACK_SECTOR RESULT FAIL usage: unknown argument %s" % a)
			quit(EXIT_USAGE)
			return
		if kv[0] == "track":
			args["track"] = kv[1]
		elif kv[1].is_valid_float():
			args[kv[0]] = kv[1].to_float()
		else:
			print("TRACK_SECTOR RESULT FAIL usage: %s is not a number" % a)
			quit(EXIT_USAGE)
			return
	if String(args["track"]).is_empty() or float(args["step"]) <= 0.0:
		print("TRACK_SECTOR RESULT FAIL usage: --track=<id> is required and --step > 0")
		quit(EXIT_USAGE)
		return
	quit(_run(args))


func _run(args: Dictionary) -> int:
	var track: String = args["track"]
	var loaded: _Loaded = _Loaded.new()
	var err: Error = TrackLoader.new().load_track(StringName(track), false, loaded)
	if err != OK:
		print("TRACK_SECTOR RESULT FAIL %s does not load: %s" % [track, loaded.problem])
		return EXIT_FAIL
	_course = loaded.course
	_rt = CourseRuntime.create(_course.pack_native())
	if _rt == null:
		print("TRACK_SECTOR RESULT FAIL %s: CourseRuntime.create refused the course (see the error above)" % track)
		loaded.dispose()
		return EXIT_FAIL
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	var code: int = _report(track, args, tuning.lost_distance if tuning != null else NAN)
	_rt.dispose()
	_rt = null
	loaded.dispose()
	return code


func _report(track: String, args: Dictionary, lost: float) -> int:
	var c: CourseData = _course
	var lap: float = c.lap_length
	var gates: int = c.gate_s.size()
	print("TRACK_SECTOR track %s lap_length %.3f gates %d lost_distance %.3f step %.2f lift %.2f half_width %.2f"
			% [track, lap, gates, lost, args["step"], args["lift"], args["half-width"]])
	for g in gates:
		var fwd: Vector3 = -c.gate_xform[g].basis.z.normalized()
		print("TRACK_SECTOR gate %d origin (%.2f, %.2f, %.2f) fwd (%.3f, %.3f) width %.3f group %d s %.3f respawn %d"
				% [g, c.gate_xform[g].origin.x, c.gate_xform[g].origin.y, c.gate_xform[g].origin.z, fwd.x, fwd.z,
				2.0 * c.gate_half[g].x, c.gate_group[g], c.gate_s[g], c.gate_respawn[g]])
	var main: CourseRoute = null
	for r in c.routes:
		if r.kind == CourseRoute.KIND_MAIN:
			main = r
			break
	if main == null or main.pos.size() < 3:
		print("TRACK_SECTOR RESULT FAIL %s has no main route" % track)
		return EXIT_FAIL
	var lift: Vector3 = Vector3.UP * float(args["lift"])
	var step: float = args["step"]
	var hw: float = args["half-width"]
	var line_pts: PackedVector3Array = _distinct(main.pos)
	if float(args["restore-corners"]) != 0.0:
		line_pts = _restore_corners(line_pts)
	print("TRACK_SECTOR centre line %d point(s)%s" % [line_pts.size(), " (corners restored)" if float(args["restore-corners"]) != 0.0 else ""])
	if float(args["restore-corners"]) != 0.0:
		for p in line_pts:
			print("TRACK_SECTOR centre point (%.3f, %.3f, %.3f)" % [p.x, p.y, p.z])
	var centre: PackedVector3Array = _resample(line_pts, step)
	var left: PackedVector3Array = _resample(_offset(line_pts, hw), step)
	var right: PackedVector3Array = _resample(_offset(line_pts, -hw), step)
	var pts_line: PackedVector3Array = line_pts
	# Per sector key "g>b": [s_a, s_b, world m, metric min, metric max, out c, out l, out r, samples]
	var stats: Dictionary = {}
	var worst: Dictionary = {"centre": 0.0, "left_edge": 0.0, "right_edge": 0.0}
	var over: Dictionary = {"centre": 0, "left_edge": 0, "right_edge": 0}
	var lost_count: int = 0
	var metric_lo: float = INF
	var metric_hi: float = -INF
	var at_lo: Vector3 = Vector3.ZERO
	var at_hi: Vector3 = Vector3.ZERO
	var prev_s: float = NAN
	var prev_key: String = ""
	var prev_p: Vector3 = Vector3.ZERO
	for line in [["centre", centre], ["left_edge", left], ["right_edge", right]]:
		var name: String = line[0]
		var pts: PackedVector3Array = line[1]
		for i in pts.size() + (1 if name == "centre" else 0):
			var p: Vector3 = pts[i % pts.size()] + lift
			var sec: Vector2i = _rt.sector_of(p)
			if sec.x < 0:
				worst[name] = INF
				over[name] += 1
				continue
			var b: int = c.gate_next[c.gate_next_start[sec.x] + sec.y]
			var key: String = "%d>%d" % [sec.x, b]
			var out: float = _rt.sector_outside(sec.x, sec.y, p)
			if not stats.has(key):
				var sb: float = lap if c.gate_group[b] == CourseData.LAP_GROUP else c.gate_s[b]
				stats[key] = [c.gate_s[sec.x], sb, 0.0, INF, -INF, 0.0, 0.0, 0.0, 0]
			var st: Array = stats[key]
			var col: int = {"centre": 5, "left_edge": 6, "right_edge": 7}[name]
			st[col] = maxf(st[col], out)
			worst[name] = maxf(worst[name], out)
			if out > float(args["outside-max"]):
				over[name] += 1
			if out > lost:
				lost_count += 1
			if name != "centre":
				continue
			var t: float = _rt.sector_fraction(sec.x, sec.y, p)
			var s: float = st[0] + (st[1] - st[0]) * t
			if i > 0:
				var ds: float = fposmod(s - prev_s + lap / 2.0, lap) - lap / 2.0
				# Along the line, not the chord: two samples astride a sharp corner are closer than step.
				var dw: float = step if i < pts.size() else _closed_length(pts_line) - step * (pts.size() - 1)
				if dw > 1e-6:
					var m: float = ds / dw
					var pst: Array = stats[prev_key]
					pst[2] += dw
					pst[3] = minf(pst[3], m)
					pst[4] = maxf(pst[4], m)
					pst[8] += 1
					if m < metric_lo:
						metric_lo = m
						at_lo = prev_p
					if m > metric_hi:
						metric_hi = m
						at_hi = prev_p
			prev_s = s
			prev_key = key
			prev_p = p
	var keys: Array = stats.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return stats[a][0] < stats[b][0])
	for k in keys:
		var st: Array = stats[k]
		print("TRACK_SECTOR sector %s s %.3f..%.3f ds %.3f world %.3f metric %.4f..%.4f outside centre %.4f left %.4f right %.4f"
				% [k, st[0], st[1], st[1] - st[0], st[2], st[3], st[4], st[5], st[6], st[7]])
	var grid_worst: float = 0.0
	for slot in c.grid_pose.size():
		var gp: Vector3 = c.grid_pose[slot].origin
		var go: float = _rt.sector_outside(c.grid_sector_gate[slot], c.grid_sector_link[slot], gp)
		grid_worst = maxf(grid_worst, go)
		print("TRACK_SECTOR grid %d pose (%.2f, %.2f, %.2f) sector %d/%d outside %.4f"
				% [slot, gp.x, gp.y, gp.z, c.grid_sector_gate[slot], c.grid_sector_link[slot], go])
	print("TRACK_SECTOR totals samples centre %d left %d right %d" % [centre.size(), left.size(), right.size()])
	print("TRACK_SECTOR totals metric_min %.4f at (%.2f, %.2f) metric_max %.4f at (%.2f, %.2f)"
			% [metric_lo, at_lo.x, at_lo.z, metric_hi, at_hi.x, at_hi.z])
	print("TRACK_SECTOR totals outside_max centre %.4f left %.4f right %.4f grid %.4f; samples over %.2f m: centre %d left %d right %d; over lost_distance: %d"
			% [worst["centre"], worst["left_edge"], worst["right_edge"], grid_worst, args["outside-max"], over["centre"], over["left_edge"],
			over["right_edge"], lost_count])
	var ok: bool = (metric_lo >= float(args["metric-lo"]) and metric_hi <= float(args["metric-hi"])
			and over["centre"] + over["left_edge"] + over["right_edge"] == 0 and grid_worst <= float(args["outside-max"]))
	print("TRACK_SECTOR RESULT %s %s metric [%.4f, %.4f] outside_max %.4f lost_distance %.3f"
			% ["PASS" if ok else "FAIL", track, metric_lo, metric_hi, maxf(maxf(worst["centre"], worst["left_edge"]),
			maxf(worst["right_edge"], grid_worst)), lost])
	return EXIT_PASS if ok else EXIT_FAIL


## [param pts] without points that repeat the one before (a closed route may repeat its first point at its end).
static func _distinct(pts: PackedVector3Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for p in pts:
		if out.is_empty() or p.distance_to(out[out.size() - 1]) > SAME_POINT_M:
			out.append(p)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= SAME_POINT_M:
		out.resize(out.size() - 1)
	return out


## The closed polyline [param pts] with its corners restored: points where it does not turn are dropped, and a
## segment shorter than CHAMFER_MAX_M (the route sampler's chord across a sharp corner of the authored centre line)
## becomes the point where the lines of its two neighbours meet.
static func _restore_corners(pts: PackedVector3Array) -> PackedVector3Array:
	var verts: PackedVector3Array = PackedVector3Array()
	var n: int = pts.size()
	for i in n:
		var d0: Vector2 = Vector2(pts[i].x - pts[posmod(i - 1, n)].x, pts[i].z - pts[posmod(i - 1, n)].z).normalized()
		var d1: Vector2 = Vector2(pts[(i + 1) % n].x - pts[i].x, pts[(i + 1) % n].z - pts[i].z).normalized()
		if d0.dot(d1) < cos(deg_to_rad(COLLINEAR_DEG)):
			verts.append(pts[i])
	# A corner can be cut by more than one short chord: repeat until none is left (each pass removes a point).
	var changed: bool = true
	while changed and verts.size() > 3:
		var before: int = verts.size()
		verts = _chamfer_pass(verts)
		changed = verts.size() < before
	return verts


## One pass of _restore_corners over the turning points [param verts]: each chord shorter than CHAMFER_MAX_M
## becomes the meeting point of its neighbours' lines.
static func _chamfer_pass(verts: PackedVector3Array) -> PackedVector3Array:
	var m: int = verts.size()
	var removed: PackedByteArray = PackedByteArray()
	removed.resize(m)
	for i in m:
		var j: int = (i + 1) % m
		if removed[i] == 1 or j == 0 or verts[i].distance_to(verts[j]) >= CHAMFER_MAX_M:
			continue
		var a: Vector3 = verts[posmod(i - 1, m)]
		var b: Vector3 = verts[(j + 1) % m]
		var d0: Vector2 = Vector2(verts[i].x - a.x, verts[i].z - a.z).normalized()
		var d1: Vector2 = Vector2(b.x - verts[j].x, b.z - verts[j].z).normalized()
		var den: float = d0.cross(d1)
		if absf(den) < 1e-9:
			continue
		var q: Vector2 = Vector2(verts[j].x - verts[i].x, verts[j].z - verts[i].z)
		var t: float = q.cross(d1) / den
		verts[i] = Vector3(verts[i].x + d0.x * t, (verts[i].y + verts[j].y) / 2.0, verts[i].z + d0.y * t)
		removed[j] = 1
	var out: PackedVector3Array = PackedVector3Array()
	for i in m:
		if removed[i] == 0:
			out.append(verts[i])
	return out


## The closed polyline [param pts] offset by [param d] to the left of travel (mitred, in the XZ plane; y kept).
static func _offset(pts: PackedVector3Array, d: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var n: int = pts.size()
	for i in n:
		var p: Vector3 = pts[i]
		var d0: Vector2 = Vector2(p.x - pts[posmod(i - 1, n)].x, p.z - pts[posmod(i - 1, n)].z).normalized()
		var d1: Vector2 = Vector2(pts[(i + 1) % n].x - p.x, pts[(i + 1) % n].z - p.z).normalized()
		# Left of travel in Godot's XZ (travel d, up +Y): (d.y, -d.x).
		var n0: Vector2 = Vector2(d0.y, -d0.x)
		var n1: Vector2 = Vector2(d1.y, -d1.x)
		var m: Vector2 = (n0 + n1).normalized()
		var o: Vector2 = m * (d / m.dot(n0))
		out.append(Vector3(p.x + o.x, p.y, p.z + o.y))
	return out


## The length (m) of the closed polyline [param pts].
static func _closed_length(pts: PackedVector3Array) -> float:
	var total: float = 0.0
	for i in pts.size():
		total += pts[i].distance_to(pts[(i + 1) % pts.size()])
	return total


## Points every [param step] metres along the closed polyline [param pts], from its first point.
static func _resample(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var n: int = pts.size()
	var carry: float = 0.0
	for i in n:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % n]
		var seg: float = a.distance_to(b)
		var at: float = carry
		while at < seg:
			out.append(a.lerp(b, at / seg))
			at += step
		carry = at - seg
	return out
