extends SceneTree
const AP = preload("res://tests/integration/race/race_autopilot.gd")
var pilots := []

func _run(label: String, mirror: bool, branch: int, cap: float, look: int, max_ticks: int) -> void:
	var race := RaceMain.new()
	race.setup_race(&"castle_circuit", mirror, PackedInt32Array([RaceLayout.ROLE_LOCAL]), 51)
	var c: CourseData = race.loaded.course
	var line: PackedVector3Array = AP.line_through(c, PackedInt32Array([branch]))
	var prof: Dictionary = AP.profile(&"castle_circuit").duplicate()
	prof["look_ahead"] = look
	var pilot = AP.new(c, PackedInt32Array([0]), prof, line, true)
	pilots.append(pilot)
	var rt: CourseRoute = c.route_at(branch)
	var main: CourseRoute = c.main_route()
	var fork_i: int = roundi(rt.fork_along / main.spacing)
	var br_from: int = fork_i + 1
	var br_to: int = fork_i + rt.pos.size()
	var sim: RaceSim = race.sim
	race.input_source = func(t: int, rows: PackedFloat32Array) -> void:
		pilot.fill(t, rows, race)
		var n: int = pilot._nearest[0]
		if cap > 0.0 and n >= br_from - 30 and n <= br_to and sim.snapshot_velocity(0).length() > cap:
			rows[RaceLayout.DRIVER_THROTTLE] = 0.0
	race.run_tick(0)
	var prev_d: float = sim.progress_distance(0)
	var maxdrop := 0.0
	var laps := [sim.progress_lap(0)]
	var gates := {}
	var t_in := -1
	var t_out := -1
	var minv := 99.0
	var t := 1
	while t < max_ticks and laps[laps.size() - 1] < 2:
		race.run_tick(t)
		var p: CourseProgress = sim.debug_course_progress(0)
		var d: float = sim.progress_distance(0)
		maxdrop = maxf(maxdrop, prev_d - d)
		prev_d = d
		var lap := sim.progress_lap(0)
		if lap != laps[laps.size() - 1]: laps.append(lap)
		var n: int = pilot._nearest[0]
		if n >= br_from and n <= br_to:
			if t_in < 0: t_in = t
			gates[p.get_gate()] = true
			minv = minf(minv, sim.snapshot_velocity(0).length())
			if t % 15 == 0:
				var pos := sim.snapshot_position(0)
				print("%s t=%d n=%d pos=(%.1f,%.2f,%.1f) v=%.1f gate=%d off=%s" % [label, t, n - fork_i, pos.x, pos.y, pos.z, sim.snapshot_velocity(0).length(), p.get_gate(), p.is_off_course()])
		elif t_in > 0 and t_out < 0:
			t_out = t
		t += 1
	var p2: CourseProgress = sim.debug_course_progress(0)
	print("%s END ticks=%d laps=%s maxdrop=%.4f in=%d out=%d minv=%.1f rej=%d wraps=%d gates=%s" % [label, t, laps, maxdrop, t_in, t_out, minv, p2.get_rejected_crossings(), p2.get_invalid_wraps(), gates.keys()])
	race.input_source = Callable()
	race.dispose_race()
	race.free()

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var which: String = a[0] if a.size() > 0 else "sp"
	if which == "sp":
		_run("SP_L10", false, 2, 0.0, 10, 6000)
		_run("SP_L5_C12", false, 2, 12.0, 5, 6000)
	elif which == "dv":
		_run("DB_L10", false, 0, 0.0, 10, 6000)
		_run("VL_L10", false, 3, 0.0, 10, 6000)
	pilots.clear()
	quit(0)
