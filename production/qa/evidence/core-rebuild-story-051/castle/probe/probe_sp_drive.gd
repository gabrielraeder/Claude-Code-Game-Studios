extends SceneTree
## Story 051 round 2 probe (2026-12-13): Castle gate tables (main chain = link 0), the secret_passage left side around
## sample 19 (fine survey), and driven drive-off attempts there.
const AP = preload("res://tests/integration/race/race_autopilot.gd")
var pilots := []
var q
var cur
var gh
var wh

func _left(rt: CourseRoute, i: int) -> Vector3:
	return rt.up[i].normalized().cross(rt.tangent[i].normalized()).normalized()

func _gy(p: Vector3) -> float:
	if q.cast_ground(cur, p + Vector3(0, 6, 0), Vector3.DOWN, 60.0, 0.0, gh):
		return gh.get_point().y
	return -INF

func _sp(c: CourseData) -> int:
	for r in c.route_count():
		if c.route_at(r).id == &"secret_passage":
			return r
	return -1

func _tables(c: CourseData) -> void:
	var mainc := {}
	var g := 0
	while not mainc.has(g):
		mainc[g] = true
		g = c.gate_next[c.gate_next_start[g]]
	print("GATES n=%d key_groups=%s main_chain=%d lap_length=%.2f" % [c.gate_group.size(), c.key_groups, mainc.size(), c.lap_length])
	for i in c.gate_group.size():
		var links: PackedInt32Array = c.gate_next.slice(c.gate_next_start[i], c.gate_next_start[i + 1])
		if not mainc.has(i) or links.size() > 1 or c.gate_key[i] == 1:
			print("GATE %d main=%s group=%d key=%d s=%.2f next=%s" % [i, mainc.has(i), c.gate_group[i], c.gate_key[i], c.gate_s[i], links])

func _survey(c: CourseData) -> void:
	var sp: CourseRoute = c.route_at(_sp(c))
	print("SP n=%d spacing=%.3f fork_along=%.2f merge_along=%.2f" % [sp.pos.size(), sp.spacing, sp.fork_along, sp.merge_along])
	for i in range(12, 27):
		var l: Vector3 = _left(sp, i)
		var h: float = sp.half_left[i]
		var ey: float = _gy(sp.pos[i] + l * maxf(h - 1.0, 0.5))
		print("SP %d pos=%s s_main=%.2f half_l=%.2f clear_l=%.2f edge=%d road_y=%.2f edge_y=%.2f y+2=%.2f y+4=%.2f y+8=%.2f" % [i, sp.pos[i], sp.s_main[i], h,
				sp.clear_left[i], sp.edge_flags[i], sp.pos[i].y, ey, _gy(sp.pos[i] + l * (h + 2.0)), _gy(sp.pos[i] + l * (h + 4.0)), _gy(sp.pos[i] + l * (h + 8.0))])
	# Fine: every 0.25 m from sample 15 to 23, wall sweep from 1 m inside the edge to 8 m out at edge height + 0.6.
	var x: float = 15.0
	while x <= 23.0:
		var i := int(floor(x))
		var f := x - i
		var p: Vector3 = sp.pos[i].lerp(sp.pos[i + 1], f)
		var l: Vector3 = _left(sp, i)
		var h: float = lerpf(sp.half_left[i], sp.half_left[i + 1], f)
		var e: Vector3 = p + l * maxf(h - 1.0, 0.5)
		var ey: float = _gy(e)
		var a := e; a.y = ey + 0.6
		var b: Vector3 = p + l * (h + 8.0); b.y = ey + 0.6
		var blocked: bool = q.sweep_walls(cur, a, b, 0.5, 0.0, wh)
		var hit: Vector3 = wh.get_point() if blocked else Vector3.INF
		print("FINE x=%.2f blocked=%s wall_at_lat=%.2f beyond_y=%.2f" % [x, blocked, (hit - p).dot(l) if blocked else -1.0, _gy(p + l * (h + 4.0))])
		x += 0.25

func _drive(label: String, depart: int, lat: float, cap: float, max_ticks: int) -> void:
	var race := RaceMain.new()
	var err: String = race.setup_race(&"castle_circuit", false, PackedInt32Array([RaceLayout.ROLE_LOCAL]), 51)
	if err != "":
		print(label, " SETUP ", err); return
	var c: CourseData = race.loaded.course
	var sp: CourseRoute = c.route_at(_sp(c))
	var main: CourseRoute = c.main_route()
	var fork: int = roundi(sp.fork_along / main.spacing)
	var line := PackedVector3Array()
	for i in fork + 1:
		line.append(main.pos[i])
	for j in depart + 1:
		line.append(sp.pos[j])
	var l: Vector3 = _left(sp, depart)
	var t: Vector3 = sp.tangent[depart].normalized()
	for k in range(1, 40):
		line.append(sp.pos[depart] + t * 0.7 * k + l * lat * k)
	var pilot = AP.new(c, PackedInt32Array([0]), AP.profile(&"castle_circuit").merged({"look_ahead": 5}, true), line, false)
	pilot.speed_cap.resize(line.size())
	pilot.speed_cap.fill(0.0)
	for i in range(fork - 30, line.size()):
		pilot.speed_cap[i] = cap
	pilots.append(pilot)
	race.input_source = pilot.fill.bind(race)
	var sim: RaceSim = race.sim
	var reached := -1
	var fall := -1
	var resp := -1
	var low := INF
	var depart_i: int = fork + 1 + depart
	var fall_rec := ""
	for tk in max_ticks:
		race.run_tick(tk)
		var p: CourseProgress = sim.debug_course_progress(0)
		var fr: PackedInt32Array = sim.debug_respawn_state(0)
		var pos: Vector3 = sim.snapshot_position(0)
		var flags: int = int(sim.progress()[RaceLayout.PROG_FLAGS])
		if reached < 0 and pilot._nearest[0] >= depart_i:
			reached = tk
			print("%s reached t=%d pos=%s speed=%.1f gate=%d d=%.2f" % [label, tk, pos, sim.snapshot_velocity(0).length(), p.get_gate(), sim.progress_distance(0)])
		if reached >= 0:
			low = minf(low, pos.y)
			if tk % 20 == 0 and fall < 0:
				print("%s trace t=%d pos=%s v=%.1f off=%s air=%d fr=%d gate=%d d=%.2f" % [label, tk, pos, sim.snapshot_velocity(0).length(), p.is_off_course(), fr[3], fr[0], p.get_gate(), sim.progress_distance(0)])
		if fall < 0 and fr[0] != 0:
			fall = tk
			var safe: int = p.get_safe_gate()
			fall_rec = "pos=%s off=%s safe=%d safe_s=%.2f lap=%d max=%d d=%.3f" % [pos, p.is_off_course(), safe, c.gate_s[safe], sim.progress_lap(0), p.get_max_lap(), sim.progress_distance(0)]
			print("%s FALL t=%d %s" % [label, tk, fall_rec])
		if resp < 0 and (flags & RaceLayout.PROG_FLAG_RESPAWNED) != 0:
			resp = tk
			print("%s RESPAWN t=%d pos=%s lap=%d max=%d d=%.3f" % [label, tk, pos, sim.progress_lap(0), p.get_max_lap(), sim.progress_distance(0)])
		if resp >= 0 and tk > resp + 30:
			break
	print("%s END reached=%d fall=%d resp=%d low_y=%.2f end=%s" % [label, reached, fall, resp, low, sim.snapshot_position(0)])
	race.input_source = Callable()
	race.dispose_race()
	race.free()

func _init() -> void:
	var L = load("res://src/pipeline/loaded_track.gd").new()
	TrackLoader.new().load_track(&"castle_circuit", false, L)
	q = L.query; cur = QueryCursor.new(); gh = GroundHit.new(); wh = WallHit.new()
	_tables(L.course)
	_survey(L.course)
	L.dispose()
	for d in [16, 17, 18]:
		for lat in [1.0, 0.5]:
			_drive("SPOFF_d%d_lat%.1f" % [d, lat], d, lat, 12.0, 4000)
	quit(0)
