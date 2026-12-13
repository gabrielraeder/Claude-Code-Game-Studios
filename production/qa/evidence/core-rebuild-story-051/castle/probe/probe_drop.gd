extends SceneTree
const AP = preload("res://tests/integration/race/race_autopilot.gd")
var pilots := []
func _init() -> void:
	var race := RaceMain.new()
	var roles := PackedInt32Array()
	for i in 12: roles.append(RaceLayout.ROLE_LOCAL if i == 0 else RaceLayout.ROLE_BOT)
	race.setup_race(&"castle_circuit", false, roles, 51)
	var c: CourseData = race.loaded.course
	for g in 4:
		print("GRID %d pose=%s" % [g, c.grid_pose_at(g).origin])
	var pilot = AP.new(c, PackedInt32Array([0]), AP.profile(&"castle_circuit"))
	pilots.append(pilot)
	race.input_source = pilot.fill.bind(race)
	var sim: RaceSim = race.sim
	race.run_tick(0)
	var dd := PackedStringArray()
	for s in 4: dd.append("%d:%.6f/%.6f" % [s, sim.progress_distance(s), sim.debug_progress_double(s, RaceLayout.PROG_DISTANCE)])
	print("T0 dist ", dd, " ranks ", [sim.progress_rank(0), sim.progress_rank(1), sim.progress_rank(2), sim.progress_rank(3)], " pos0=", sim.snapshot_position(0), " pos1=", sim.snapshot_position(1))
	var prev: float = sim.progress_distance(0)
	var prevd: float = sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE)
	var prevpos: Vector3 = sim.snapshot_position(0)
	for t in range(1, 8600):
		race.run_tick(t)
		var d: float = sim.progress_distance(0)
		var dd2: float = sim.debug_progress_double(0, RaceLayout.PROG_DISTANCE)
		var pos: Vector3 = sim.snapshot_position(0)
		if d < prev or dd2 < prevd:
			var p: CourseProgress = sim.debug_course_progress(0)
			print("DROP t=%d go=%d f32 %.6f->%.6f f64 %.9f->%.9f lap=%d gate=%d pos=%s moved=%s speed=%.3f vel=%s off=%s" % [t, race.go_tick, prev, d, prevd, dd2, sim.progress_lap(0), p.get_gate(), pos, pos - prevpos, sim.snapshot_velocity(0).length(), sim.snapshot_velocity(0), p.is_off_course()])
		prev = d; prevd = dd2; prevpos = pos
	race.input_source = Callable(); race.dispose_race(); race.free(); pilots.clear()
	quit(0)
