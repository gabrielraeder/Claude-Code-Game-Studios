extends SceneTree
## Story 051 round 2 probe 2 (2026-12-13): a ground cast from 2 m above the road (under any overhead) and wall sweeps at
## road height around secret_passage left 19, the same survey of every Castle route and side, and a kart driven straight
## at the left side from secret_passage sample 19 (placed there facing left after GO, full throttle, no steer).
var q
var cur
var gh
var wh

func _left(rt: CourseRoute, i: int) -> Vector3:
	return rt.up[i].normalized().cross(rt.tangent[i].normalized()).normalized()

func _gy(p: Vector3, above: float) -> float:
	if q.cast_ground(cur, p + Vector3(0, above, 0), Vector3.DOWN, 60.0, 0.0, gh):
		return gh.get_point().y
	return -INF

func _open(rt: CourseRoute, i: int, side: int) -> float:
	var l: Vector3 = _left(rt, i) * side
	var h: float = rt.half_left[i] if side == 1 else rt.half_right[i]
	var e: Vector3 = rt.pos[i] + l * maxf(h - 1.0, 0.5)
	var ey: float = _gy(e, 2.0)
	if ey == -INF:
		return 0.0
	var a := e; a.y = ey + 0.6
	var b: Vector3 = rt.pos[i] + l * (h + 8.0); b.y = ey + 0.6
	if q.sweep_walls(cur, a, b, 0.5, 0.0, wh):
		return 0.0
	var beyond: float = _gy(rt.pos[i] + l * (h + 4.0) + Vector3(0, ey - rt.pos[i].y, 0), 2.0)
	return ey - beyond if beyond > -INF else 999.0

func _init() -> void:
	var L = load("res://src/pipeline/loaded_track.gd").new()
	TrackLoader.new().load_track(&"castle_circuit", false, L)
	q = L.query; cur = QueryCursor.new(); gh = GroundHit.new(); wh = WallHit.new()
	var c: CourseData = L.course
	var sp: CourseRoute
	for r in c.route_count():
		if c.route_at(r).id == &"secret_passage":
			sp = c.route_at(r)
	for i in [18, 19, 20]:
		var p: Vector3 = sp.pos[i]
		var l: Vector3 = _left(sp, i)
		print("SP19 sample=%d ground_from_6m_at_lat1=%.2f ground_from_2m_at_lat1=%.2f collider_from_6m=%d" % [i, _gy(p + l, 6.0), _gy(p + l, 2.0), gh.collider_id if _gy(p + l, 6.0) > -INF else -1])
		for hgt in [0.3, 0.6, 1.5, 3.0]:
			var a: Vector3 = p + l * 1.0 + Vector3(0, hgt, 0)
			var b: Vector3 = p + l * 10.0 + Vector3(0, hgt, 0)
			var blocked: bool = q.sweep_walls(cur, a, b, 0.5, 0.0, wh)
			print("SP19 sample=%d sweep_at_road+%.1f blocked=%s wall_lat=%.2f" % [i, hgt, blocked, (wh.get_point() - p).dot(l) if blocked else -1.0])
	for r in c.route_count():
		var rt: CourseRoute = c.route_at(r)
		for side in [1, -1]:
			var runs := []
			for i in rt.pos.size():
				var d: float = _open(rt, i, side)
				if d > 2.5:
					runs.append("%d(drop=%.1f)" % [i, d])
			print("SURVEY2 route=%s side=%s physically_open=%s" % [rt.id, "L" if side == 1 else "R", runs])
	L.dispose()
	# Straight at the left side from sample 19.
	var race := RaceMain.new()
	print("SETUP ", race.setup_race(&"castle_circuit", false, PackedInt32Array([RaceLayout.ROLE_LOCAL]), 51))
	var sim: RaceSim = race.sim
	var c2: CourseData = race.loaded.course
	var sp2: CourseRoute
	for r in c2.route_count():
		if c2.route_at(r).id == &"secret_passage":
			sp2 = c2.route_at(r)
	race.input_source = func(_t: int, rows: PackedFloat32Array) -> void:
		rows.fill(0.0)
		rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	var placed_at: int = race.go_tick + 1
	for t in placed_at + 300:
		race.run_tick(t)
		if t == placed_at:
			var l: Vector3 = _left(sp2, 19)
			sim.place(0, RaceMain.pose_packed(Transform3D(Basis.looking_at(l, Vector3.UP), sp2.pos[19] + Vector3(0, 0.5, 0))))
		if t >= placed_at and (t - placed_at) % 30 == 0:
			var fr: PackedInt32Array = sim.debug_respawn_state(0)
			print("STRAIGHT t=+%d pos=%s lat=%.2f fr=%d off=%s speed=%.1f" % [t - placed_at, sim.snapshot_position(0), (sim.snapshot_position(0) - sp2.pos[19]).dot(_left(sp2, 19)), fr[0], sim.debug_course_progress(0).is_off_course(), sim.snapshot_velocity(0).length()])
	race.input_source = Callable()
	race.dispose_race()
	race.free()
	quit(0)
