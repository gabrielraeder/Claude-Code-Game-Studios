extends SceneTree
const AP = preload("res://tests/integration/race/race_autopilot.gd")
var pilots := []
var line_trace_from := -1

func _main_gates(c: CourseData) -> Dictionary:
	var out := {}
	var g := 0
	while not out.has(g):
		out[g] = true
		g = c.gate_next[c.gate_next_start[g]]
	return out

func _left(rt: CourseRoute, i: int) -> Vector3:
	return rt.up[i].normalized().cross(rt.tangent[i].normalized()).normalized()

func _run(label: String, mirror: bool, line_fn: Callable, closed: bool, max_ticks: int, stop_after_respawn: bool) -> void:
	var race := RaceMain.new()
	var err: String = race.setup_race(&"castle_circuit", mirror, PackedInt32Array([RaceLayout.ROLE_LOCAL]), 51)
	if err != "":
		print(label, " SETUP ", err); return
	var c: CourseData = race.loaded.course
	var line: PackedVector3Array = line_fn.call(c)
	var pilot = AP.new(c, PackedInt32Array([0]), AP.profile(&"castle_circuit"), line, closed)
	pilots.append(pilot)
	race.input_source = pilot.fill.bind(race)
	var mg := _main_gates(c)
	var sim: RaceSim = race.sim
	race.run_tick(0)
	var prev_d: float = sim.progress_distance(0)
	var prev_pos: Vector3 = sim.snapshot_position(0)
	var lap_prev := sim.progress_lap(0)
	var maxdrop := 0.0
	var maxover := -1.0
	var gates_seen := {}
	var off_prev := false
	var fr_prev := 0
	var resp_at := -1
	for t in range(1, max_ticks):
		race.run_tick(t)
		var p: CourseProgress = sim.debug_course_progress(0)
		var d: float = sim.progress_distance(0)
		var pos: Vector3 = sim.snapshot_position(0)
		var moved: float = pos.distance_to(prev_pos)
		var fr: PackedInt32Array = sim.debug_respawn_state(0)
		var flags: int = int(sim.progress()[RaceLayout.PROG_FLAGS])
		if not mg.has(p.get_gate()):
			gates_seen[p.get_gate()] = true
		maxdrop = maxf(maxdrop, prev_d - d)
		if fr[0] == 0 and (flags & RaceLayout.PROG_FLAG_RESPAWNED) == 0:
			maxover = maxf(maxover, absf(d - prev_d) - (1.95 * moved + 0.03))
		var lap := sim.progress_lap(0)
		if lap != lap_prev or p.is_off_course() != off_prev or fr[0] != fr_prev or (flags & (16 | 32 | 64)) != 0 or p.is_crossing_rejected():
			print("%s t=%d pos=(%.1f,%.2f,%.1f) lap=%d max=%d gate=%d safe=%d key_next=%d off=%s fr=%d flags=%d rej=%d wraps=%d crej=%s d=%.2f speed=%.1f" % [label, t, pos.x, pos.y, pos.z, lap, p.get_max_lap(), p.get_gate(), p.get_safe_gate(), p.get_key_next(), p.is_off_course(), fr[0], flags, p.get_rejected_crossings(), p.get_invalid_wraps(), p.is_crossing_rejected(), d, sim.snapshot_velocity(0).length()])
		if (flags & 64) != 0 and resp_at < 0:
			resp_at = t
		lap_prev = lap; off_prev = p.is_off_course(); fr_prev = fr[0]
		if t % 600 == 0 or (t % 20 == 0 and resp_at < 0 and pilot._nearest[0] >= line_trace_from and line_trace_from >= 0):
			print("%s trace t=%d pos=(%.1f,%.2f,%.1f) near=%d gate=%d lap=%d d=%.1f v=%.1f off=%s air=%d" % [label, t, pos.x, pos.y, pos.z, pilot._nearest[0], p.get_gate(), lap, d, sim.snapshot_velocity(0).length(), p.is_off_course(), fr[3]])
		prev_d = d; prev_pos = pos
		if stop_after_respawn and resp_at > 0 and t > resp_at + 120:
			break
		if lap >= 2 and not stop_after_respawn and t > 200 and p.get_max_lap() >= 2 and lap_prev == lap and pilot._nearest[0] > 50 and pilot._nearest[0] < 60:
			break
	print("%s END maxdrop=%.4f maxover=%.4f branch_gates=%s" % [label, maxdrop, maxover, gates_seen.keys()])
	race.input_source = Callable()
	race.dispose_race()
	race.free()

func _off_left(c: CourseData, at: int) -> PackedVector3Array:
	var m: CourseRoute = c.main_route()
	var out := PackedVector3Array()
	for i in at + 1:
		out.append(m.pos[i])
	var l := _left(m, at)
	for k in range(1, 40):
		out.append(m.pos[at] + m.tangent[at].normalized() * k * 0.7 + l * k)
	return out


func _off(c: CourseData, rt_idx: int, at: int, side: float, lat_per_m: float, prefix_main_to: int) -> PackedVector3Array:
	var m: CourseRoute = c.main_route()
	var rt: CourseRoute = c.route_at(rt_idx)
	var out := PackedVector3Array()
	for i in prefix_main_to + 1:
		out.append(m.pos[i])
	var from: int = 0 if rt_idx != 1 else prefix_main_to + 1
	for i in range(from, at + 1):
		out.append(rt.pos[i])
	var l := _left(rt, at) * side
	for k in range(1, 80):
		out.append(rt.pos[at] + rt.tangent[at].normalized() * k + l * k * lat_per_m)
	return out

func _init() -> void:
	var which: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "all"
	if which in ["all", "short"]:
		_run("SHORT", false, func(c): return AP.line_through(c, PackedInt32Array([0, 2, 3])), true, 7000, false)
		_run("SHORTM", true, func(c): return AP.line_through(c, PackedInt32Array([0, 2, 3])), true, 7000, false)
	if which in ["all", "edge"]:
		line_trace_from = 725
		_run("EDGE735S", false, func(c): return _off(c, 1, 735, 1.0, 0.25, 0), false, 4000, true)
		_run("EDGE740S", false, func(c): return _off(c, 1, 740, 1.0, 0.6, 0), false, 4000, true)
		line_trace_from = -1
		_run("SP19", false, func(c): return _off(c, 2, 17, 1.0, 1.0, roundi(c.route_at(2).fork_along / c.main_route().spacing)), false, 4000, true)
		_run("SP19M", true, func(c): return _off(c, 2, 17, -1.0, 1.0, roundi(c.route_at(2).fork_along / c.main_route().spacing)), false, 4000, true)
	if which in ["all", "cut"]:
		_run("CUT", false, func(c):
			var m: CourseRoute = c.main_route()
			var db: CourseRoute = c.route_at(0)
			var out := PackedVector3Array()
			for i in 181: out.append(m.pos[i])
			var a: Vector3 = m.pos[180]
			var b: Vector3 = db.pos[64] + (db.pos[64] - db.pos[63]).normalized().cross(db.up[64]).normalized() * 14.0
			for k in range(1, 30): out.append(a.lerp(b, k / 30.0))
			for i in range(64, db.pos.size()): out.append(db.pos[i])
			for i in range(roundi(db.merge_along) + 1, m.pos.size()): out.append(m.pos[i])
			return out, true, 7000, false)
	pilots.clear()
	quit(0)
